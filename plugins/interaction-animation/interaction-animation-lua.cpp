/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation        |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|-----------------------------------------------------------------------------------------------------------------------*/

#include "interaction-animation-lua.h"

#include <plugin-helper/plugin-helper.h>
#include <core_mbm/animation.h>
#include <core_mbm/camera.h>
#include <core_mbm/device.h>
#include <core_mbm/plugin-callback.h>
#include <core_mbm/util-interface.h>
#include <render/mesh.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstddef>
#include <limits>
#include <list>
#include <string>
#include <unordered_set>
#include <unordered_map>
#include <utility>
#include <vector>

namespace
{

constexpr const char *INSTANCE_METATABLE = "_mbmInteractionAnimation";
constexpr const char *PLUGIN_METATABLE = "_mbmInteractionAnimationPlugin";
constexpr float PI = 3.14159265358979323846f;
constexpr float DEG_TO_RAD = PI / 180.0f;

int PLUGIN_IDENTIFIER = 1;

void pushLuaNumber(lua_State *lua, const double value)
{
    lua_pushnumber(lua, static_cast<lua_Number>(value));
}

struct VEC3D
{
    double x = 0.0;
    double y = 0.0;
    double z = 0.0;
};

struct MATRIX3
{
    double value[3][3] = {};
};

struct TRANSFORM
{
    VEC3D position;
    VEC3D angle;
    VEC3D scale{1.0, 1.0, 1.0};
    bool visible = true;
};

struct CAMERA_STATE
{
    VEC3D position;
    VEC3D focus;
    VEC3D up{0.0, 1.0, 0.0};
    double fieldOfView = 110.0;
    double nearPlane = 1.0;
    double farPlane = 1000.0;
};

enum class ACTION : uint8_t
{
    TRANSFORM,
    PLAY,
    STOP,
    STOP_ALL,
    NOTIFY,
    FINISH,
    VISIBILITY,
    CONDITIONAL,
    CAMERA,
    INITIAL_DISTANCE,
};

struct EVENT
{
    std::string id;
    std::string timeline = "main";
    std::string target;
    std::string clipKey;
    std::string condition;
    std::string onTrue;
    std::string onFalse;
    std::string cameraOperation;
    std::string snapshot;
    std::string positionActor;
    std::string lookAtActor;
    std::string actorA;
    std::string actorB;
    std::string offsetSpace = "actor";
    std::string effect;
    std::string effectAxis = "up";
    std::string playAs = "base";
    std::string weightProfile;
    double layerWeight = 1.0;
    std::string transition = "instant";
    ACTION action = ACTION::NOTIFY;
    double time = 0.0;
    double transitionStart = 0.0;
    double transitionEnd = 0.0;
    double x = 0.0;
    double y = 0.0;
    double z = 0.0;
    double rx = 0.0;
    double ry = 0.0;
    double rz = 0.0;
    double sx = 1.0;
    double sy = 1.0;
    double sz = 1.0;
    VEC3D bezierP1;
    VEC3D bezierP2;
    VEC3D positionOffset;
    VEC3D focusOffset;
    double fieldOfView = 110.0;
    double effectDuration = 0.0;
    double effectAmplitude = 0.0;
    double effectFrequency = 1.0;
    double minDistance = 0.0;
    double maxDistance = 100.0;
    double actualDistance = 0.0;
    bool visible = true;
    bool hasFieldOfView = false;
    bool restoreOnFinish = true;
    bool hasActualDistance = false;
    bool conditionMet = false;
};

struct ACTIVE_CLIP
{
    std::string key;
    std::string playAs = "base";
};

struct ACTOR_DEFINITION
{
    std::string id;
    std::string name;
    std::string kind = "mesh";
    std::string clipKey;
    std::string weightProfile = "default";
    TRANSFORM base;
};

struct DEFINITION
{
    std::vector<ACTOR_DEFINITION> actors;
    std::unordered_map<std::string, std::size_t> actorIndex;
    std::vector<EVENT> events;
    std::vector<std::size_t> schedule;
    std::vector<std::size_t> heldCameraEffectSchedulePositions;
    std::string anchorActor;
    bool hasCameraRig = false;
    double duration = 0.0;
    bool continueClipsAfterTimeline = false;
};

struct ACTOR_INSTANCE
{
    ACTOR_DEFINITION definition;
    mbm::MESH *mesh = nullptr;
    TRANSFORM base;
    TRANSFORM initialBase;
    TRANSFORM current;
    int luaReference = LUA_NOREF;
    std::vector<ACTIVE_CLIP> activeClips;
};

class INTERACTION_ANIMATION_PLUGIN;

MATRIX3 identityMatrix()
{
    MATRIX3 result;
    result.value[0][0] = 1.0;
    result.value[1][1] = 1.0;
    result.value[2][2] = 1.0;
    return result;
}

MATRIX3 multiply(const MATRIX3 &a, const MATRIX3 &b)
{
    MATRIX3 result;
    for (int row = 0; row < 3; ++row)
    {
        for (int column = 0; column < 3; ++column)
        {
            result.value[row][column] =
                a.value[row][0] * b.value[0][column] +
                a.value[row][1] * b.value[1][column] +
                a.value[row][2] * b.value[2][column];
        }
    }
    return result;
}

MATRIX3 transpose(const MATRIX3 &matrix)
{
    MATRIX3 result;
    for (int row = 0; row < 3; ++row)
    {
        for (int column = 0; column < 3; ++column)
            result.value[row][column] = matrix.value[column][row];
    }
    return result;
}

VEC3D transformVector(const MATRIX3 &matrix, const VEC3D &vector)
{
    return {
        matrix.value[0][0] * vector.x + matrix.value[1][0] * vector.y +
            matrix.value[2][0] * vector.z,
        matrix.value[0][1] * vector.x + matrix.value[1][1] * vector.y +
            matrix.value[2][1] * vector.z,
        matrix.value[0][2] * vector.x + matrix.value[1][2] * vector.y +
            matrix.value[2][2] * vector.z,
    };
}

MATRIX3 axisRotation(const VEC3D &axis, const double angle)
{
    const double cosine = std::cos(angle);
    const double sine = std::sin(angle);
    const double complement = 1.0 - cosine;
    MATRIX3 result;
    result.value[0][0] = complement * axis.x * axis.x + cosine;
    result.value[0][1] = complement * axis.x * axis.y + sine * axis.z;
    result.value[0][2] = complement * axis.x * axis.z - sine * axis.y;
    result.value[1][0] = complement * axis.y * axis.x - sine * axis.z;
    result.value[1][1] = complement * axis.y * axis.y + cosine;
    result.value[1][2] = complement * axis.y * axis.z + sine * axis.x;
    result.value[2][0] = complement * axis.z * axis.x + sine * axis.y;
    result.value[2][1] = complement * axis.z * axis.y - sine * axis.x;
    result.value[2][2] = complement * axis.z * axis.z + cosine;
    return result;
}

MATRIX3 eulerRotation(const VEC3D &angle)
{
    const MATRIX3 xRotation = axisRotation({1.0, 0.0, 0.0}, angle.x);
    const MATRIX3 yRotation = axisRotation({0.0, 1.0, 0.0}, angle.y);
    const MATRIX3 zRotation = axisRotation({0.0, 0.0, 1.0}, angle.z);
    return multiply(zRotation, multiply(yRotation, xRotation));
}

bool isIdentity(const MATRIX3 &matrix)
{
    constexpr double EPSILON = 0.000001;
    return std::abs(matrix.value[0][0] - 1.0) < EPSILON &&
        std::abs(matrix.value[1][1] - 1.0) < EPSILON &&
        std::abs(matrix.value[2][2] - 1.0) < EPSILON &&
        std::abs(matrix.value[0][1]) < EPSILON && std::abs(matrix.value[0][2]) < EPSILON &&
        std::abs(matrix.value[1][0]) < EPSILON && std::abs(matrix.value[1][2]) < EPSILON &&
        std::abs(matrix.value[2][0]) < EPSILON && std::abs(matrix.value[2][1]) < EPSILON;
}

VEC3D rotationToEuler(const MATRIX3 &matrix)
{
    const double value = std::max(-1.0, std::min(1.0, matrix.value[2][0]));
    const double y = std::asin(value);
    double x = 0.0;
    double z = 0.0;
    if (std::abs(matrix.value[2][0]) > 0.999999)
    {
        x = 0.0;
        z = std::atan2(matrix.value[0][1], matrix.value[1][1]);
    }
    else
    {
        x = std::atan2(-matrix.value[2][1], matrix.value[2][2]);
        z = std::atan2(-matrix.value[1][0], matrix.value[0][0]);
    }
    return {x, y, z};
}

VEC3D row(const MATRIX3 &matrix, const int index)
{
    return {matrix.value[index][0], matrix.value[index][1], matrix.value[index][2]};
}

MATRIX3 anchorRotation(const std::array<VEC3D, 3> &axes, const EVENT &event,
                       const double progress)
{
    const MATRIX3 xRotation = axisRotation(axes[0], event.rx * DEG_TO_RAD * progress);
    const MATRIX3 yRotation = axisRotation(axes[1], event.ry * DEG_TO_RAD * progress);
    const MATRIX3 zRotation = axisRotation(axes[2], event.rz * DEG_TO_RAD * progress);
    return multiply(zRotation, multiply(yRotation, xRotation));
}

double clamp(const double value, const double minimum, const double maximum)
{
    return std::max(minimum, std::min(maximum, value));
}

double transitionParameter(const EVENT &event, const double time)
{
    if (event.transition == "instant") return time >= event.time ? 1.0 : 0.0;
    if (time < event.transitionStart) return 0.0;
    if (event.transitionEnd <= event.transitionStart)
        return time >= event.transitionEnd ? 1.0 : 0.0;
    return clamp((time - event.transitionStart) /
                     (event.transitionEnd - event.transitionStart),
                 0.0, 1.0);
}

VEC3D bezierPosition(const EVENT &event, const double parameter)
{
    const double inverse = 1.0 - parameter;
    const double weight1 = 3.0 * inverse * inverse * parameter;
    const double weight2 = 3.0 * inverse * parameter * parameter;
    const double weight3 = parameter * parameter * parameter;
    return {
        weight1 * event.bezierP1.x + weight2 * event.bezierP2.x + weight3 * event.x,
        weight1 * event.bezierP1.y + weight2 * event.bezierP2.y + weight3 * event.y,
        weight1 * event.bezierP1.z + weight2 * event.bezierP2.z + weight3 * event.z,
    };
}

double eventTriggerTime(const EVENT &event)
{
    if (event.action == ACTION::TRANSFORM && event.transition != "instant")
        return event.transitionStart;
    if (event.action == ACTION::CAMERA &&
        (event.cameraOperation == "transform" || event.cameraOperation == "restore") &&
        event.transition != "instant")
        return event.transitionStart;
    return event.time;
}

double eventEndTime(const EVENT &event)
{
    if (event.action == ACTION::TRANSFORM && event.transition != "instant")
        return event.transitionEnd;
    if (event.action == ACTION::CAMERA)
    {
        if ((event.cameraOperation == "transform" || event.cameraOperation == "restore") &&
            event.transition != "instant")
            return event.transitionEnd;
        if (event.cameraOperation == "effect")
            return event.time + event.effectDuration;
    }
    return event.time;
}

const char *actionName(const ACTION action)
{
    switch (action)
    {
        case ACTION::TRANSFORM: return "transform";
        case ACTION::PLAY: return "play";
        case ACTION::STOP: return "stop";
        case ACTION::STOP_ALL: return "stop_all";
        case ACTION::NOTIFY: return "notify";
        case ACTION::FINISH: return "finish";
        case ACTION::VISIBILITY: return "visibility";
        case ACTION::CONDITIONAL: return "conditional";
        case ACTION::CAMERA: return "camera";
        case ACTION::INITIAL_DISTANCE: return "initial_distance";
    }
    return "unknown";
}

VEC3D addVector(const VEC3D &left, const VEC3D &right)
{
    return {left.x + right.x, left.y + right.y, left.z + right.z};
}

VEC3D subtractVector(const VEC3D &left, const VEC3D &right)
{
    return {left.x - right.x, left.y - right.y, left.z - right.z};
}

VEC3D scaleVector(const VEC3D &value, const double scale)
{
    return {value.x * scale, value.y * scale, value.z * scale};
}

VEC3D normalizedVector(const VEC3D &value, const VEC3D &fallback)
{
    const double length = std::sqrt(value.x * value.x + value.y * value.y + value.z * value.z);
    if (length <= 0.000001) return fallback;
    return scaleVector(value, 1.0 / length);
}

VEC3D rotateVector(const VEC3D &value, const VEC3D &axis, const double radians)
{
    const VEC3D safeAxis = normalizedVector(axis, {0.0, 1.0, 0.0});
    return transformVector(axisRotation(safeAxis, radians), value);
}

CAMERA_STATE readCameraState()
{
    mbm::DEVICE *device = mbm::DEVICE::getInstance();
    mbm::CAMERA &camera = device->getCamera();
    return {
        {camera.position.x, camera.position.y, camera.position.z},
        {camera.focus.x, camera.focus.y, camera.focus.z},
        {camera.up.x, camera.up.y, camera.up.z},
        camera.getAngleOfView(),
        camera.getNearPlane(),
        camera.getFarPlane(),
    };
}

void writeCameraState(const CAMERA_STATE &state)
{
    mbm::DEVICE *device = mbm::DEVICE::getInstance();
    mbm::CAMERA &camera = device->getCamera();
    camera.position = mbm::VEC3(static_cast<float>(state.position.x),
                                static_cast<float>(state.position.y),
                                static_cast<float>(state.position.z));
    camera.focus = mbm::VEC3(static_cast<float>(state.focus.x),
                              static_cast<float>(state.focus.y),
                              static_cast<float>(state.focus.z));
    camera.up = mbm::VEC3(static_cast<float>(state.up.x),
                          static_cast<float>(state.up.y),
                          static_cast<float>(state.up.z));
    camera.setAngleOfView(static_cast<float>(state.fieldOfView));
    camera.setNearPlane(static_cast<float>(state.nearPlane));
    camera.setFarPlane(static_cast<float>(state.farPlane));
}

CAMERA_STATE interpolateCameraState(const CAMERA_STATE &start, const CAMERA_STATE &end,
                                    const double progress)
{
    const double amount = std::max(0.0, std::min(1.0, progress));
    const auto interpolateVector = [amount](const VEC3D &left, const VEC3D &right)
    {
        return addVector(left, scaleVector(subtractVector(right, left), amount));
    };
    CAMERA_STATE result;
    result.position = interpolateVector(start.position, end.position);
    result.focus = interpolateVector(start.focus, end.focus);
    result.up = normalizedVector(interpolateVector(start.up, end.up), start.up);
    result.fieldOfView = start.fieldOfView + (end.fieldOfView - start.fieldOfView) * amount;
    result.nearPlane = start.nearPlane + (end.nearPlane - start.nearPlane) * amount;
    result.farPlane = start.farPlane + (end.farPlane - start.farPlane) * amount;
    return result;
}

void setTransform(mbm::MESH *mesh, const TRANSFORM &transform)
{
    if (!mesh || !mbm::RENDERIZABLE::isAlive(mesh)) return;
    mesh->setPosition({static_cast<float>(transform.position.x),
                       static_cast<float>(transform.position.y),
                       static_cast<float>(transform.position.z)});
    mesh->setAngle({static_cast<float>(transform.angle.x),
                    static_cast<float>(transform.angle.y),
                    static_cast<float>(transform.angle.z)});
    mesh->setScale({static_cast<float>(transform.scale.x),
                    static_cast<float>(transform.scale.y),
                    static_cast<float>(transform.scale.z)});
    mesh->setEnableRender(transform.visible);
}

bool isLiveMesh(const mbm::MESH *mesh) noexcept
{
    return mesh != nullptr && mbm::RENDERIZABLE::isAlive(mesh);
}

bool applyWeightProfile(mbm::MESH *mesh, const std::string &requested)
{
    if (!isLiveMesh(mesh)) return false;
    const uint32_t total = mesh->getTotalSkeletalWeightProfiles();
    if (total == 0) return requested.empty() || requested == "default";
    for (uint32_t index = 0; index < total; ++index)
    {
        const char *name = mesh->getSkeletalWeightProfileName(index);
        if (name && requested == name) return mesh->setSkeletalWeightProfile(index);
    }
    return false;
}

TRANSFORM readTransform(const mbm::MESH *mesh)
{
    const mbm::VEC3 &position = mesh->getPosition();
    const mbm::VEC3 &angle = mesh->getAngle();
    const mbm::VEC3 &scale = mesh->getScale();
    return {{position.x, position.y, position.z},
            {angle.x, angle.y, angle.z},
            {scale.x, scale.y, scale.z},
            mesh->isRenderEnabled()};
}

void convertAngleToRadians(TRANSFORM &transform)
{
    transform.angle.x *= DEG_TO_RAD;
    transform.angle.y *= DEG_TO_RAD;
    transform.angle.z *= DEG_TO_RAD;
}

class INTERACTION_INSTANCE
{
  public:
    explicit INTERACTION_INSTANCE(lua_State *lua, INTERACTION_ANIMATION_PLUGIN *runtime)
        : lua(lua), runtime(runtime)
    {
    }
    ~INTERACTION_INSTANCE();

    void update(const double delta);
    bool restart();
    void stop();
    bool isFinished() const noexcept { return finished; }
    bool initialDistanceSatisfied(double *actualDistance = nullptr) const;
    void reportInitialDistance(bool conditionMet, double actualDistance);

    lua_State *lua = nullptr;
    int weakInstanceReference = LUA_NOREF;
    int onStartReference = LUA_NOREF;
    int onEventReference = LUA_NOREF;
    int onFinishReference = LUA_NOREF;
    int onUpdateReference = LUA_NOREF;
    DEFINITION definition;
    std::vector<ACTOR_INSTANCE> actors;
    std::unordered_map<std::string, std::size_t> actorIndex;
    std::array<VEC3D, 3> axes{};
    double time = 0.0;
    bool finished = false;
    bool running = true;
    bool deferInitialFinish = false;
    std::vector<bool> fired;
    std::vector<bool> notified;
    std::vector<int8_t> conditionResults;
    std::unordered_map<std::string, bool> conditions;
    std::vector<std::string> activeTimelinePath{"main"};
    CAMERA_STATE initialCamera;
    std::vector<CAMERA_STATE> cameraEventStartStates;
    std::vector<bool> cameraEventStartCaptured;
    std::vector<CAMERA_STATE> cameraEffectTerminalStates;
    std::vector<bool> cameraEffectTerminalStateCaptured;
    std::unordered_map<std::string, CAMERA_STATE> cameraSnapshots;
    bool cameraOwnershipActive = false;

    INTERACTION_ANIMATION_PLUGIN *runtime = nullptr;
    bool destroyedByRuntime = false;

    void initializeAxes();
    void playClip(ACTOR_INSTANCE &actor, const std::string &key, const std::string &playAs,
                  double layerWeight, const std::string &weightProfile);
    void stopClip(ACTOR_INSTANCE &actor, const std::string &key, const std::string &playAs);
    void stopAllClips(ACTOR_INSTANCE &actor);
    void pauseAllClips(ACTOR_INSTANCE &actor);
    void pauseClip(ACTOR_INSTANCE &actor, const std::string &key, const std::string &playAs);
    void applyTransforms();
    void applyVisibility();
    void applyCamera();
    void applyCamera(std::size_t effectScheduleLimit, bool captureTerminalStates);
    void restoreInitialCamera();
    void rebaseToAnchor(bool applyPosition, bool applyRotation);
    void processEvents(double previousTime, double currentTime, bool includeInitial);
    bool isTimelineActive(const std::string &timeline) const noexcept;
    void selectTimeline(const EVENT &event, std::size_t eventIndex);
    void resetInstance();
    void finish();
    void finishInitialDistanceFailure(double actualDistance);
    void releaseCameraOwnership();
    void callCallback(int reference, const EVENT *event, std::size_t eventIndex);
    void callUpdateCallback(double delta);
    void pushInstanceTable();
    void shutdownForScene();
    void releaseLuaReferences();
    bool invalidateDeadActors();
};

bool INTERACTION_INSTANCE::invalidateDeadActors()
{
    bool invalidated = false;
    for (ACTOR_INSTANCE &actor : actors)
    {
        if (!actor.mesh || isLiveMesh(actor.mesh)) continue;
        actor.mesh = nullptr;
        if (lua && actor.luaReference != LUA_NOREF)
        {
            luaL_unref(lua, LUA_REGISTRYINDEX, actor.luaReference);
            actor.luaReference = LUA_NOREF;
        }
        invalidated = true;
    }
    return invalidated;
}

void INTERACTION_INSTANCE::initializeAxes()
{
    const std::size_t anchorIndex = actorIndex.at(definition.anchorActor);
    const MATRIX3 matrix = eulerRotation(actors[anchorIndex].base.angle);
    axes[0] = row(matrix, 0);
    axes[1] = row(matrix, 1);
    axes[2] = row(matrix, 2);
}

bool INTERACTION_INSTANCE::isTimelineActive(const std::string &timeline) const noexcept
{
    return std::find(activeTimelinePath.begin(), activeTimelinePath.end(), timeline) !=
        activeTimelinePath.end();
}

void INTERACTION_INSTANCE::selectTimeline(const EVENT &event, const std::size_t eventIndex)
{
    const bool value = conditions.find(event.condition) != conditions.end() &&
        conditions.at(event.condition);
    conditionResults[eventIndex] = value ? 1 : 0;
    const std::string &selected = value ? event.onTrue : event.onFalse;
    if (!isTimelineActive(selected)) activeTimelinePath.push_back(selected);
}

void INTERACTION_INSTANCE::playClip(ACTOR_INSTANCE &actor, const std::string &key,
                                    const std::string &playAs, const double layerWeight,
                                    const std::string &weightProfile)
{
    if (!isLiveMesh(actor.mesh)) return;
    const std::size_t separator = key.find(':');
    if (separator == std::string::npos || separator + 1 >= key.size()) return;
    const std::string kind = key.substr(0, separator);
    const char *name = key.c_str() + separator + 1;
    if (kind != "frame" && kind != "static" && kind != "skeletal" &&
        kind != "morph" && kind != "articulated") return;
    bool started = true;
    if (kind == "frame" || kind == "static")
    {
        actor.mesh->setAnimation(name);
        actor.activeClips.erase(std::remove_if(actor.activeClips.begin(), actor.activeClips.end(),
            [](const ACTIVE_CLIP &active)
            {
                return active.key.rfind("frame:", 0) == 0 || active.key.rfind("static:", 0) == 0;
            }), actor.activeClips.end());
    }
    else if (kind == "skeletal")
    {
        if (!weightProfile.empty() && !applyWeightProfile(actor.mesh, weightProfile)) return;
        const bool layer = playAs == "absolute" || playAs == "additive";
        if (layer)
        {
            if (playAs == "absolute")
                started = actor.mesh->playSkeletalAnimationAbsoluteLayer(name,
                    static_cast<float>(layerWeight));
            else
                started = actor.mesh->playSkeletalAnimationAdditiveLayer(name,
                    static_cast<float>(layerWeight));
            if (!started) return;
            actor.activeClips.erase(std::remove_if(actor.activeClips.begin(), actor.activeClips.end(),
                [](const ACTIVE_CLIP &active)
                {
                    return active.key.rfind("skeletal:", 0) == 0 && active.playAs != "base";
                }), actor.activeClips.end());
        }
        else
        {
            started = actor.mesh->playSkeletalAnimation(name);
            if (!started) return;
            actor.activeClips.erase(std::remove_if(actor.activeClips.begin(), actor.activeClips.end(),
                [](const ACTIVE_CLIP &active)
                {
                    return active.key.rfind("skeletal:", 0) == 0 && active.playAs == "base";
                }), actor.activeClips.end());
        }
    }
    else if (kind == "morph")
    {
        started = actor.mesh->playMorphAnimation(name);
        if (!started) return;
        actor.activeClips.erase(std::remove_if(actor.activeClips.begin(), actor.activeClips.end(),
            [](const ACTIVE_CLIP &active)
            {
                return active.key.rfind("morph:", 0) == 0;
            }), actor.activeClips.end());
    }
    else if (kind == "articulated")
        started = actor.mesh->playArticulatedAnimation(name, 0, 0.0f, 1.0f);
    if (!started) return;
    const auto active = std::find_if(actor.activeClips.begin(), actor.activeClips.end(),
        [&key, &playAs](const ACTIVE_CLIP &candidate)
        {
            return candidate.key == key && candidate.playAs == playAs;
        });
    if (active == actor.activeClips.end())
        actor.activeClips.push_back({key, playAs});
}

void INTERACTION_INSTANCE::stopClip(ACTOR_INSTANCE &actor, const std::string &key,
                                    const std::string &playAs)
{
    if (!isLiveMesh(actor.mesh)) return;
    const auto active = std::find_if(actor.activeClips.begin(), actor.activeClips.end(),
        [&key, &playAs](const ACTIVE_CLIP &candidate)
        {
            return candidate.key == key && candidate.playAs == playAs;
        });
    if (active == actor.activeClips.end()) return;
    const std::size_t separator = key.find(':');
    if (separator == std::string::npos || separator + 1 >= key.size()) return;
    const std::string kind = key.substr(0, separator);
    const char *name = key.c_str() + separator + 1;
    if (kind == "frame" || kind == "static")
    {
        if (mbm::ANIMATION *animation = actor.mesh->getAnimation())
            animation->setType(mbm::TYPE_ANIMATION_PAUSED);
    }
    else if (kind == "skeletal")
    {
        if (playAs == "absolute" || playAs == "additive")
            actor.mesh->stopSkeletalAnimationAbsoluteLayer();
        else
            actor.mesh->stopSkeletalAnimation();
    }
    else if (kind == "morph") actor.mesh->stopMorphAnimation();
    else if (kind == "articulated") actor.mesh->disableArticulatedAnimation(name);
    actor.activeClips.erase(active);
    if (kind == "skeletal" && playAs == "base")
    {
        actor.activeClips.erase(std::remove_if(actor.activeClips.begin(), actor.activeClips.end(),
            [](const ACTIVE_CLIP &candidate)
            {
                return candidate.key.rfind("skeletal:", 0) == 0 && candidate.playAs != "base";
            }), actor.activeClips.end());
    }
}

void INTERACTION_INSTANCE::stopAllClips(ACTOR_INSTANCE &actor)
{
    while (!actor.activeClips.empty())
    {
        const ACTIVE_CLIP active = actor.activeClips.back();
        stopClip(actor, active.key, active.playAs);
    }
}

void INTERACTION_INSTANCE::pauseAllClips(ACTOR_INSTANCE &actor)
{
    for (const ACTIVE_CLIP &active : actor.activeClips)
        pauseClip(actor, active.key, active.playAs);
}

void INTERACTION_INSTANCE::pauseClip(ACTOR_INSTANCE &actor, const std::string &key,
                                     const std::string &playAs)
{
    if (!isLiveMesh(actor.mesh)) return;
    const std::size_t separator = key.find(':');
    if (separator == std::string::npos || separator + 1 >= key.size()) return;
    const std::string kind = key.substr(0, separator);
    const char *name = key.c_str() + separator + 1;
    if (kind == "frame" || kind == "static")
    {
        if (mbm::ANIMATION *animation = actor.mesh->getAnimation())
            animation->setType(mbm::TYPE_ANIMATION_PAUSED);
    }
    else if (kind == "skeletal")
    {
        if (playAs == "absolute" || playAs == "additive")
            actor.mesh->pauseSkeletalAnimationLayer();
        else
            actor.mesh->pauseSkeletalAnimation();
    }
    else if (kind == "morph") actor.mesh->pauseMorphAnimation();
    else if (kind == "articulated") actor.mesh->pauseArticulatedAnimation(name);
}

void INTERACTION_INSTANCE::applyTransforms()
{
    std::vector<VEC3D> positions(actors.size());
    std::vector<MATRIX3> rotations(actors.size(), identityMatrix());
    std::vector<VEC3D> scales(actors.size(), {1.0, 1.0, 1.0});
    for (const EVENT &event : definition.events)
    {
        if (event.action != ACTION::TRANSFORM) continue;
        if (!isTimelineActive(event.timeline)) continue;
        const auto found = actorIndex.find(event.target);
        if (found == actorIndex.end()) continue;
        const double parameter = transitionParameter(event, time);
        if (parameter <= 0.0) continue;
        const double progress = event.transition == "smooth"
            ? parameter * parameter * (3.0 - 2.0 * parameter) : parameter;
        const VEC3D translation = event.transition == "bezier"
            ? bezierPosition(event, parameter)
            : VEC3D{event.x * progress, event.y * progress, event.z * progress};
        const std::size_t index = found->second;
        positions[index].x += axes[0].x * translation.x +
            axes[1].x * translation.y + axes[2].x * translation.z;
        positions[index].y += axes[0].y * translation.x +
            axes[1].y * translation.y + axes[2].y * translation.z;
        positions[index].z += axes[0].z * translation.x +
            axes[1].z * translation.y + axes[2].z * translation.z;
        rotations[index] = multiply(rotations[index], anchorRotation(axes, event, progress));
        scales[index].x *= 1.0 + (event.sx - 1.0) * progress;
        scales[index].y *= 1.0 + (event.sy - 1.0) * progress;
        scales[index].z *= 1.0 + (event.sz - 1.0) * progress;
    }
    for (std::size_t index = 0; index < actors.size(); ++index)
    {
        ACTOR_INSTANCE &actor = actors[index];
        TRANSFORM result = actor.base;
        result.position.x += positions[index].x;
        result.position.y += positions[index].y;
        result.position.z += positions[index].z;
        result.scale.x *= scales[index].x;
        result.scale.y *= scales[index].y;
        result.scale.z *= scales[index].z;
        if (!isIdentity(rotations[index]))
        {
            result.angle = rotationToEuler(multiply(eulerRotation(actor.base.angle), rotations[index]));
        }
        actor.current = result;
        setTransform(actor.mesh, actor.current);
    }
}

void INTERACTION_INSTANCE::applyVisibility()
{
    for (ACTOR_INSTANCE &actor : actors)
    {
        actor.current.visible = actor.base.visible;
        if (isLiveMesh(actor.mesh)) actor.mesh->setEnableRender(actor.current.visible);
    }
    for (const EVENT &event : definition.events)
    {
        if (event.action != ACTION::VISIBILITY || event.time > time ||
            !isTimelineActive(event.timeline)) continue;
        const auto found = actorIndex.find(event.target);
        if (found != actorIndex.end())
        {
            ACTOR_INSTANCE &actor = actors[found->second];
            actor.current.visible = event.visible;
            if (isLiveMesh(actor.mesh)) actor.mesh->setEnableRender(actor.current.visible);
        }
    }
}

void INTERACTION_INSTANCE::applyCamera()
{
    applyCamera(definition.schedule.size(), true);
}

void INTERACTION_INSTANCE::applyCamera(const std::size_t effectScheduleLimit,
                                       const bool captureTerminalStates)
{
    if (!definition.hasCameraRig || !cameraOwnershipActive) return;
    const std::size_t effectLimit = std::min(effectScheduleLimit, definition.schedule.size());
    if (captureTerminalStates)
    {
        const double evaluationTime = time;
        for (const std::size_t schedulePosition : definition.heldCameraEffectSchedulePositions)
        {
            if (schedulePosition >= effectLimit) break;
            const std::size_t index = definition.schedule[schedulePosition];
            const EVENT &event = definition.events[index];
            if (!isTimelineActive(event.timeline) || !fired[index] ||
                cameraEffectTerminalStateCaptured[index])
                continue;
            const double effectEnd = event.time + event.effectDuration;
            if (evaluationTime <= effectEnd) continue;

            time = effectEnd;
            applyTransforms();
            applyCamera(schedulePosition + 1, false);
            cameraEffectTerminalStates[index] = readCameraState();
            cameraEffectTerminalStateCaptured[index] = true;
            time = evaluationTime;
            applyTransforms();
        }
    }

    CAMERA_STATE result = initialCamera;
    std::size_t latestCameraStateSchedulePosition = 0;
    bool hasStartedCameraStateEvent = false;
    for (std::size_t schedulePosition = 0;
         schedulePosition < definition.schedule.size(); ++schedulePosition)
    {
        const std::size_t index = definition.schedule[schedulePosition];
        const EVENT &event = definition.events[index];
        if (event.action != ACTION::CAMERA || !isTimelineActive(event.timeline) ||
            !fired[index] || eventTriggerTime(event) > time) continue;
        if (event.cameraOperation != "transform" && event.cameraOperation != "restore") continue;
        latestCameraStateSchedulePosition = schedulePosition;
        hasStartedCameraStateEvent = true;

        const CAMERA_STATE &start = cameraEventStartCaptured[index]
            ? cameraEventStartStates[index] : result;
        CAMERA_STATE target = start;
        if (event.cameraOperation == "restore")
        {
            if (event.snapshot == "initial")
                target = initialCamera;
            else
            {
                const auto snapshot = cameraSnapshots.find(event.snapshot);
                if (snapshot != cameraSnapshots.end()) target = snapshot->second;
            }
        }
        else
        {
            const auto positionFound = actorIndex.find(event.positionActor);
            const auto focusFound = actorIndex.find(event.lookAtActor);
            if (positionFound == actorIndex.end() || focusFound == actorIndex.end()) continue;
            const ACTOR_INSTANCE &positionActor = actors[positionFound->second];
            const ACTOR_INSTANCE &focusActor = actors[focusFound->second];
            MATRIX3 offsetBasis = identityMatrix();
            if (event.offsetSpace == "actor")
                offsetBasis = eulerRotation(positionActor.current.angle);
            else if (event.offsetSpace == "anchor")
            {
                const auto anchorFound = actorIndex.find(definition.anchorActor);
                if (anchorFound != actorIndex.end())
                    offsetBasis = eulerRotation(actors[anchorFound->second].current.angle);
            }
            const VEC3D worldPositionOffset = transformVector(offsetBasis, event.positionOffset);
            const VEC3D worldFocusOffset = transformVector(offsetBasis, event.focusOffset);
            target.position = addVector(positionActor.current.position, worldPositionOffset);
            target.focus = addVector(focusActor.current.position, worldFocusOffset);
            if (event.hasFieldOfView) target.fieldOfView = event.fieldOfView;
        }

        double progress = transitionParameter(event, time);
        if (event.transition == "smooth") progress = progress * progress * (3.0 - 2.0 * progress);
        result = interpolateCameraState(start, target, progress);
    }

    for (std::size_t schedulePosition = 0; schedulePosition < effectLimit; ++schedulePosition)
    {
        const std::size_t index = definition.schedule[schedulePosition];
        const EVENT &event = definition.events[index];
        if (event.action != ACTION::CAMERA || event.cameraOperation != "effect" ||
            !isTimelineActive(event.timeline) || !fired[index] || time < event.time)
            continue;
        const double effectEnd = event.time + event.effectDuration;
        bool effectActive = time < effectEnd;
        if (!event.restoreOnFinish && time == effectEnd &&
            (!hasStartedCameraStateEvent || latestCameraStateSchedulePosition <= schedulePosition))
            effectActive = true;
        const bool holdTerminalPose = !event.restoreOnFinish && time > effectEnd &&
            (!hasStartedCameraStateEvent ||
             latestCameraStateSchedulePosition <= schedulePosition);
        if (!effectActive && !holdTerminalPose) continue;
        if (holdTerminalPose)
        {
            if (cameraEffectTerminalStateCaptured[index])
                result = cameraEffectTerminalStates[index];
            continue;
        }
        const double effectTime = std::min(time, effectEnd);
        const double parameter = clamp((effectTime - event.time) / event.effectDuration, 0.0, 1.0);
        const CAMERA_STATE &start = cameraEventStartCaptured[index]
            ? cameraEventStartStates[index] : result;
        if (event.effect == "shake")
        {
            const VEC3D forward = normalizedVector(subtractVector(result.focus, result.position),
                                                   {0.0, 0.0, 1.0});
            const VEC3D up = normalizedVector(result.up, {0.0, 1.0, 0.0});
            const VEC3D right = normalizedVector({up.y * forward.z - up.z * forward.y,
                                                   up.z * forward.x - up.x * forward.z,
                                                   up.x * forward.y - up.y * forward.x},
                                                  {1.0, 0.0, 0.0});
            const double envelope = std::sin(PI * parameter);
            const double elapsed = effectTime - event.time;
            const double horizontal = std::sin(2.0 * PI * event.effectFrequency * elapsed) *
                event.effectAmplitude * envelope;
            const double vertical = std::sin(2.0 * PI * event.effectFrequency * 1.37 * elapsed + 0.9) *
                event.effectAmplitude * envelope;
            const VEC3D offset = addVector(scaleVector(right, horizontal), scaleVector(up, vertical));
            result.position = addVector(result.position, offset);
            result.focus = addVector(result.focus, offset);
            continue;
        }

        if (event.effect == "orbit360")
        {
            const auto centerFound = actorIndex.find(event.positionActor);
            if (centerFound == actorIndex.end()) continue;
            const VEC3D center = actors[centerFound->second].current.position;
            const VEC3D initialOffset = subtractVector(start.position, center);
            const VEC3D axis = event.effectAxis == "forward"
                ? normalizedVector(subtractVector(start.focus, start.position), {0.0, 0.0, 1.0})
                : VEC3D{0.0, 1.0, 0.0};
            result.position = addVector(center, rotateVector(initialOffset, axis, 2.0 * PI * parameter));
            result.focus = center;
            result.up = start.up;
            continue;
        }

        if (event.effect == "spin360")
        {
            result = start;
            const double angle = 2.0 * PI * parameter;
            if (event.effectAxis == "forward")
            {
                const VEC3D forward = normalizedVector(
                    subtractVector(start.focus, start.position), {0.0, 0.0, 1.0});
                result.up = rotateVector(start.up, forward, angle);
            }
            else
            {
                const VEC3D up = normalizedVector(start.up, {0.0, 1.0, 0.0});
                const VEC3D direction = rotateVector(
                    subtractVector(start.focus, start.position), up, angle);
                result.focus = addVector(start.position, direction);
            }
        }
    }
    writeCameraState(result);
}

void INTERACTION_INSTANCE::restoreInitialCamera()
{
    if (definition.hasCameraRig && cameraOwnershipActive)
        writeCameraState(initialCamera);
}

void INTERACTION_INSTANCE::rebaseToAnchor(const bool applyPosition,
                                          const bool applyRotation)
{
    const auto anchorFound = actorIndex.find(definition.anchorActor);
    if (anchorFound == actorIndex.end()) return;
    const std::size_t anchorIndex = anchorFound->second;
    const ACTOR_INSTANCE &anchor = actors[anchorIndex];
    const TRANSFORM &authoredAnchor = anchor.definition.base;
    const TRANSFORM &runtimeAnchor = anchor.initialBase;
    const VEC3D authoredAngle{
        authoredAnchor.angle.x * DEG_TO_RAD,
        authoredAnchor.angle.y * DEG_TO_RAD,
        authoredAnchor.angle.z * DEG_TO_RAD,
    };
    const MATRIX3 authoredRotation = eulerRotation(authoredAngle);
    const MATRIX3 runtimeRotation = eulerRotation(runtimeAnchor.angle);
    const MATRIX3 rebaseRotation = applyRotation
        ? multiply(transpose(authoredRotation), runtimeRotation)
        : identityMatrix();

    for (std::size_t index = 0; index < actors.size(); ++index)
    {
        ACTOR_INSTANCE &actor = actors[index];
        actor.base = actor.initialBase;
        if (index == anchorIndex) continue;
        if (applyPosition)
        {
            VEC3D relative{
                actor.definition.base.position.x - authoredAnchor.position.x,
                actor.definition.base.position.y - authoredAnchor.position.y,
                actor.definition.base.position.z - authoredAnchor.position.z,
            };
            if (applyRotation) relative = transformVector(rebaseRotation, relative);
            actor.base.position = {
                runtimeAnchor.position.x + relative.x,
                runtimeAnchor.position.y + relative.y,
                runtimeAnchor.position.z + relative.z,
            };
        }
        if (applyRotation)
        {
            const VEC3D authoredActorAngle{
                actor.definition.base.angle.x * DEG_TO_RAD,
                actor.definition.base.angle.y * DEG_TO_RAD,
                actor.definition.base.angle.z * DEG_TO_RAD,
            };
            actor.base.angle = rotationToEuler(
                multiply(eulerRotation(authoredActorAngle), rebaseRotation));
        }
        actor.current = actor.base;
    }
    applyTransforms();
    applyVisibility();
}

void INTERACTION_INSTANCE::processEvents(const double previousTime, const double currentTime,
                                         const bool includeInitial)
{
    if (!running || finished) return;
    bool repeat = true;
    while (repeat)
    {
        repeat = false;
        for (const std::size_t index : definition.schedule)
        {
            const EVENT &event = definition.events[index];
            if (!isTimelineActive(event.timeline)) continue;
            const double triggerTime = eventTriggerTime(event);
            const bool reached = includeInitial ? triggerTime <= currentTime
                : triggerTime > previousTime && triggerTime <= currentTime;
            if (!reached) continue;

            if (event.action == ACTION::FINISH)
            {
                if (fired[index]) continue;
                if (deferInitialFinish && event.time <= 0.0) continue;
                fired[index] = true;
                notified[index] = true;
                time = event.time;
                applyTransforms();
                applyVisibility();
                applyCamera();
                callCallback(onEventReference, &event, index);
                finish();
                return;
            }

            if (event.action == ACTION::CONDITIONAL)
            {
                if (fired[index]) continue;
                selectTimeline(event, index);
                fired[index] = true;
                repeat = true;
                if (!notified[index])
                {
                    notified[index] = true;
                    callCallback(onEventReference, &event, index);
                }
                continue;
            }

            if (event.action == ACTION::INITIAL_DISTANCE)
            {
                if (fired[index]) continue;
                fired[index] = true;
                continue;
            }

            if (event.action == ACTION::CAMERA && !fired[index])
            {
                const double evaluationTime = time;
                time = triggerTime;
                applyTransforms();
                applyCamera();
                if (event.cameraOperation == "capture")
                {
                    cameraSnapshots[event.snapshot] = readCameraState();
                }
                else
                {
                    cameraEventStartStates[index] = readCameraState();
                    cameraEventStartCaptured[index] = true;
                }
                time = evaluationTime;
                applyTransforms();
                fired[index] = true;
                applyCamera();
                repeat = true;
            }

            if ((event.action == ACTION::PLAY || event.action == ACTION::STOP ||
                 event.action == ACTION::STOP_ALL) && !fired[index])
            {
                const auto found = actorIndex.find(event.target);
                if (found != actorIndex.end())
                {
                    if (event.action == ACTION::PLAY)
                        playClip(actors[found->second], event.clipKey, event.playAs,
                                 event.layerWeight, event.weightProfile);
                    else if (event.action == ACTION::STOP)
                        stopClip(actors[found->second], event.clipKey, event.playAs);
                    else
                        stopAllClips(actors[found->second]);
                }
                fired[index] = true;
                repeat = true;
            }

            if (!notified[index])
            {
                notified[index] = true;
                repeat = true;
                callCallback(onEventReference, &event, index);
            }
        }
    }
}

void INTERACTION_INSTANCE::callCallback(const int reference, const EVENT *event,
                                        const std::size_t eventIndex)
{
    if (reference == LUA_NOREF) return;
    lua_rawgeti(lua, LUA_REGISTRYINDEX, reference);
    pushInstanceTable();
    int arguments = 1;
    if (event)
    {
        lua_newtable(lua);
        lua_pushstring(lua, event->id.c_str()); lua_setfield(lua, -2, "id");
        lua_pushstring(lua, event->timeline.c_str()); lua_setfield(lua, -2, "timeline");
        pushLuaNumber(lua, event->time); lua_setfield(lua, -2, "time");
        lua_pushstring(lua, actionName(event->action)); lua_setfield(lua, -2, "action");
        lua_pushstring(lua, event->target.c_str()); lua_setfield(lua, -2, "target");
        lua_pushstring(lua, event->clipKey.c_str()); lua_setfield(lua, -2, "clipKey");
        lua_pushstring(lua, event->cameraOperation.c_str()); lua_setfield(lua, -2, "operation");
        lua_pushstring(lua, event->snapshot.c_str()); lua_setfield(lua, -2, "snapshot");
        lua_pushstring(lua, event->positionActor.c_str()); lua_setfield(lua, -2, "positionActor");
        lua_pushstring(lua, event->positionActor.c_str()); lua_setfield(lua, -2, "centerActor");
        lua_pushstring(lua, event->lookAtActor.c_str()); lua_setfield(lua, -2, "lookAtActor");
        lua_pushstring(lua, event->offsetSpace.c_str()); lua_setfield(lua, -2, "offsetSpace");
        lua_pushstring(lua, event->effect.c_str()); lua_setfield(lua, -2, "effect");
        if (event->action == ACTION::CAMERA && event->cameraOperation == "effect")
        {
            lua_pushboolean(lua, event->restoreOnFinish); lua_setfield(lua, -2, "restoreOnFinish");
        }
        lua_pushstring(lua, event->effectAxis.c_str()); lua_setfield(lua, -2, "axis");
        pushLuaNumber(lua, event->effectDuration); lua_setfield(lua, -2, "duration");
        pushLuaNumber(lua, event->effectAmplitude); lua_setfield(lua, -2, "amplitude");
        pushLuaNumber(lua, event->effectFrequency); lua_setfield(lua, -2, "frequency");
        if (event->hasFieldOfView)
        {
            pushLuaNumber(lua, event->fieldOfView);
            lua_setfield(lua, -2, "fieldOfView");
        }
        lua_newtable(lua);
        pushLuaNumber(lua, event->positionOffset.x); lua_setfield(lua, -2, "x");
        pushLuaNumber(lua, event->positionOffset.y); lua_setfield(lua, -2, "y");
        pushLuaNumber(lua, event->positionOffset.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "positionOffset");
        lua_newtable(lua);
        pushLuaNumber(lua, event->focusOffset.x); lua_setfield(lua, -2, "x");
        pushLuaNumber(lua, event->focusOffset.y); lua_setfield(lua, -2, "y");
        pushLuaNumber(lua, event->focusOffset.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "focusOffset");
        lua_pushstring(lua, event->playAs.c_str()); lua_setfield(lua, -2, "playAs");
        lua_pushstring(lua, event->weightProfile.c_str()); lua_setfield(lua, -2, "weightProfile");
        pushLuaNumber(lua, event->layerWeight); lua_setfield(lua, -2, "layerWeight");
        lua_pushstring(lua, event->transition.c_str()); lua_setfield(lua, -2, "transition");
        pushLuaNumber(lua, event->transitionStart); lua_setfield(lua, -2, "transitionStart");
        pushLuaNumber(lua, event->transitionEnd); lua_setfield(lua, -2, "transitionEnd");
        pushLuaNumber(lua, event->x); lua_setfield(lua, -2, "x");
        pushLuaNumber(lua, event->y); lua_setfield(lua, -2, "y");
        pushLuaNumber(lua, event->z); lua_setfield(lua, -2, "z");
        pushLuaNumber(lua, event->rx); lua_setfield(lua, -2, "rx");
        pushLuaNumber(lua, event->ry); lua_setfield(lua, -2, "ry");
        pushLuaNumber(lua, event->rz); lua_setfield(lua, -2, "rz");
        pushLuaNumber(lua, event->sx); lua_setfield(lua, -2, "sx");
        pushLuaNumber(lua, event->sy); lua_setfield(lua, -2, "sy");
        pushLuaNumber(lua, event->sz); lua_setfield(lua, -2, "sz");
        lua_pushboolean(lua, event->visible); lua_setfield(lua, -2, "visible");
        if (event->action == ACTION::INITIAL_DISTANCE)
        {
            lua_pushstring(lua, event->actorA.c_str()); lua_setfield(lua, -2, "actorA");
            lua_pushstring(lua, event->actorB.c_str()); lua_setfield(lua, -2, "actorB");
            pushLuaNumber(lua, event->minDistance); lua_setfield(lua, -2, "minDistance");
            pushLuaNumber(lua, event->maxDistance); lua_setfield(lua, -2, "maxDistance");
            lua_pushboolean(lua, event->conditionMet); lua_setfield(lua, -2, "conditionMet");
            if (event->hasActualDistance)
            {
                pushLuaNumber(lua, event->actualDistance);
                lua_setfield(lua, -2, "actualDistance");
            }
        }
        lua_newtable(lua);
        for (std::size_t pathIndex = 0; pathIndex < activeTimelinePath.size(); ++pathIndex)
        {
            lua_pushstring(lua, activeTimelinePath[pathIndex].c_str());
            lua_rawseti(lua, -2, static_cast<lua_Integer>(pathIndex + 1));
        }
        lua_setfield(lua, -2, "branchPath");
        if (event->action == ACTION::CONDITIONAL)
        {
            lua_pushstring(lua, event->condition.c_str());
            lua_setfield(lua, -2, "condition");
            const bool conditionValue = eventIndex < conditionResults.size() &&
                conditionResults[eventIndex] == 1;
            lua_pushboolean(lua, conditionValue);
            lua_setfield(lua, -2, "conditionValue");
            const std::string &selectedTimeline = conditionValue ? event->onTrue : event->onFalse;
            lua_pushstring(lua, selectedTimeline.c_str());
            lua_setfield(lua, -2, "selectedTimeline");
        }
        if (event->transition == "bezier")
        {
            lua_newtable(lua);
            lua_newtable(lua);
            pushLuaNumber(lua, event->bezierP1.x); lua_setfield(lua, -2, "x");
            pushLuaNumber(lua, event->bezierP1.y); lua_setfield(lua, -2, "y");
            pushLuaNumber(lua, event->bezierP1.z); lua_setfield(lua, -2, "z");
            lua_setfield(lua, -2, "p1");
            lua_newtable(lua);
            pushLuaNumber(lua, event->bezierP2.x); lua_setfield(lua, -2, "x");
            pushLuaNumber(lua, event->bezierP2.y); lua_setfield(lua, -2, "y");
            pushLuaNumber(lua, event->bezierP2.z); lua_setfield(lua, -2, "z");
            lua_setfield(lua, -2, "p2");
            lua_setfield(lua, -2, "bezier");
        }
        lua_pushinteger(lua, static_cast<lua_Integer>(eventIndex + 1));
        arguments = 3;
    }
    if (lua_pcall(lua, arguments, 0, 0) != LUA_OK)
    {
        mbm::lua_print_line(lua, TYPE_LOG_ERROR, "interaction_animation callback failed: %s",
                            lua_tostring(lua, -1));
        lua_pop(lua, 1);
    }
}

void INTERACTION_INSTANCE::callUpdateCallback(const double delta)
{
    if (onUpdateReference == LUA_NOREF) return;
    lua_rawgeti(lua, LUA_REGISTRYINDEX, onUpdateReference);
    pushInstanceTable();
    pushLuaNumber(lua, delta);
    if (lua_pcall(lua, 2, 0, 0) != LUA_OK)
    {
        mbm::lua_print_line(lua, TYPE_LOG_ERROR,
                            "interaction_animation onUpdate callback failed: %s",
                            lua_tostring(lua, -1));
        lua_pop(lua, 1);
    }
}

void INTERACTION_INSTANCE::pushInstanceTable()
{
    lua_rawgeti(lua, LUA_REGISTRYINDEX, weakInstanceReference);
    lua_pushlightuserdata(lua, this);
    lua_rawget(lua, -2);
    lua_remove(lua, -2);
}

void INTERACTION_INSTANCE::resetInstance()
{
    cameraSnapshots.clear();
    cameraEventStartStates.assign(definition.events.size(), initialCamera);
    cameraEventStartCaptured.assign(definition.events.size(), false);
    cameraEffectTerminalStates.assign(definition.events.size(), initialCamera);
    cameraEffectTerminalStateCaptured.assign(definition.events.size(), false);
    if (definition.hasCameraRig && cameraOwnershipActive)
        writeCameraState(initialCamera);
    for (ACTOR_INSTANCE &actor : actors)
    {
        stopAllClips(actor);
        actor.base = actor.initialBase;
        actor.current = actor.base;
        setTransform(actor.mesh, actor.base);
    }
    time = 0.0;
    fired.assign(definition.events.size(), false);
    notified.assign(definition.events.size(), false);
    conditionResults.assign(definition.events.size(), -1);
    activeTimelinePath.clear();
    activeTimelinePath.push_back("main");
    finished = false;
    running = true;
    for (ACTOR_INSTANCE &actor : actors)
    {
        applyWeightProfile(actor.mesh, actor.definition.weightProfile);
        if (!actor.definition.clipKey.empty())
            playClip(actor, actor.definition.clipKey, "base", 1.0, "");
    }
    deferInitialFinish = true;
    processEvents(-0.0001, 0.0, true);
    deferInitialFinish = false;
    applyTransforms();
    applyVisibility();
    applyCamera();
}

bool INTERACTION_INSTANCE::initialDistanceSatisfied(double *actualDistance) const
{
    if (actualDistance) *actualDistance = std::numeric_limits<double>::quiet_NaN();
    for (const EVENT &event : definition.events)
    {
        if (event.action != ACTION::INITIAL_DISTANCE) continue;
        const auto firstFound = actorIndex.find(event.actorA);
        const auto secondFound = actorIndex.find(event.actorB);
        if (firstFound == actorIndex.end() || secondFound == actorIndex.end()) return false;
        const ACTOR_INSTANCE &first = actors[firstFound->second];
        const ACTOR_INSTANCE &second = actors[secondFound->second];
        VEC3D firstPosition = first.current.position;
        VEC3D secondPosition = second.current.position;
        if (first.mesh)
        {
            if (!isLiveMesh(first.mesh)) return false;
            firstPosition = readTransform(first.mesh).position;
        }
        if (second.mesh)
        {
            if (!isLiveMesh(second.mesh)) return false;
            secondPosition = readTransform(second.mesh).position;
        }
        const double x = secondPosition.x - firstPosition.x;
        const double y = secondPosition.y - firstPosition.y;
        const double z = secondPosition.z - firstPosition.z;
        const double distance = std::sqrt(x * x + y * y + z * z);
        if (actualDistance && std::isfinite(distance)) *actualDistance = distance;
        return std::isfinite(distance) && distance >= event.minDistance &&
            distance <= event.maxDistance;
    }
    return true;
}

void INTERACTION_INSTANCE::reportInitialDistance(const bool conditionMet,
                                                 const double actualDistance)
{
    for (std::size_t index = 0; index < definition.events.size(); ++index)
    {
        const EVENT &condition = definition.events[index];
        if (condition.action != ACTION::INITIAL_DISTANCE) continue;
        EVENT report = condition;
        report.conditionMet = conditionMet;
        report.hasActualDistance = std::isfinite(actualDistance);
        report.actualDistance = actualDistance;
        callCallback(onEventReference, &report, index);
        return;
    }
}

void INTERACTION_INSTANCE::finishInitialDistanceFailure(const double actualDistance)
{
    time = 0.0;
    finished = true;
    running = false;
    activeTimelinePath.assign(1, "main");
    releaseCameraOwnership();
    reportInitialDistance(false, actualDistance);
    callCallback(onFinishReference, nullptr, 0);
}

void INTERACTION_INSTANCE::update(const double delta)
{
    if (!running || finished) return;
    if (invalidateDeadActors())
    {
        if (cameraOwnershipActive)
        {
            restoreInitialCamera();
            releaseCameraOwnership();
        }
        running = false;
        finished = true;
        return;
    }
    const double previousTime = time;
    const double amount = std::max(0.0, delta);
    time = std::min(definition.duration, previousTime + amount);
    processEvents(previousTime, time, false);
    if (finished) return;
    applyTransforms();
    applyVisibility();
    callUpdateCallback(amount);
    applyCamera();
    if (time >= definition.duration)
    {
        finish();
    }
}

class INTERACTION_ANIMATION_PLUGIN final : public PLUGIN
{
  public:
    INTERACTION_ANIMATION_PLUGIN() noexcept = default;

    ~INTERACTION_ANIMATION_PLUGIN() override
    {
        onDestroy();
    }

    void onSubscribe(int, int, void *, void *) override
    {
        active = true;
    }

    void onResizeWindow(int, int) override {}
    void onTouchDown(int, float, float) override {}
    void onTouchUp(int, float, float) override {}
    void onTouchMove(int, float, float) override {}
    void onTouchZoom(float) override {}
    void onKeyDown(int) override {}
    void onKeyUp(int) override {}
    void onDoubleClick(float, float, int) override {}
    void onKeyDownJoystick(int, int) override {}
    void onKeyUpJoystick(int, int) override {}
    void onMoveJoystick(int, float, float, float, float) override {}
    void onInfoDeviceJoystick(int, int, const char *, const char *) override {}
    void onPrepare() override {}

    void onLoop(float delta) override
    {
        if (!active) return;
        for (auto it = instances.begin(); it != instances.end();)
        {
            INTERACTION_INSTANCE *instance = *it;
            ++it;
            if (instance) instance->update(delta);
        }
    }

    void onRender() override {}

    void onDestroy() override
    {
        if (destroying) return;
        destroying = true;
        active = false;
        for (INTERACTION_INSTANCE *instance : instances)
        {
            if (instance) instance->shutdownForScene();
        }
        instances.clear();
        cameraOwner = nullptr;
        destroying = false;
    }

    bool isActive() const noexcept
    {
        return active;
    }

    bool acquireCamera(INTERACTION_INSTANCE *instance) noexcept;
    void releaseCamera(INTERACTION_INSTANCE *instance) noexcept;

    void addInstance(INTERACTION_INSTANCE *instance)
    {
        if (!active || !instance) return;
        instances.push_back(instance);
    }

    void removeInstance(INTERACTION_INSTANCE *instance) noexcept
    {
        if (destroying) return;
        for (auto it = instances.begin(); it != instances.end(); ++it)
        {
            if (*it == instance)
            {
                instances.erase(it);
                return;
            }
        }
    }

  private:
    std::list<INTERACTION_INSTANCE *> instances;
    INTERACTION_INSTANCE *cameraOwner = nullptr;
    bool active = false;
    bool destroying = false;
};

bool INTERACTION_ANIMATION_PLUGIN::acquireCamera(INTERACTION_INSTANCE *instance) noexcept
{
    if (!active || !instance || (cameraOwner && cameraOwner != instance)) return false;
    cameraOwner = instance;
    return true;
}

void INTERACTION_ANIMATION_PLUGIN::releaseCamera(INTERACTION_INSTANCE *instance) noexcept
{
    if (cameraOwner == instance) cameraOwner = nullptr;
}

INTERACTION_INSTANCE::~INTERACTION_INSTANCE()
{
    if (runtime)
    {
        if (cameraOwnershipActive)
        {
            restoreInitialCamera();
            runtime->releaseCamera(this);
        }
        runtime->removeInstance(this);
    }
    releaseLuaReferences();
}

void INTERACTION_INSTANCE::releaseLuaReferences()
{
    if (lua)
    {
        for (ACTOR_INSTANCE &actor : actors)
        {
            if (actor.luaReference != LUA_NOREF)
                luaL_unref(lua, LUA_REGISTRYINDEX, actor.luaReference);
        }
        if (weakInstanceReference != LUA_NOREF)
            luaL_unref(lua, LUA_REGISTRYINDEX, weakInstanceReference);
        if (onStartReference != LUA_NOREF)
            luaL_unref(lua, LUA_REGISTRYINDEX, onStartReference);
        if (onEventReference != LUA_NOREF)
            luaL_unref(lua, LUA_REGISTRYINDEX, onEventReference);
        if (onFinishReference != LUA_NOREF)
            luaL_unref(lua, LUA_REGISTRYINDEX, onFinishReference);
        if (onUpdateReference != LUA_NOREF)
            luaL_unref(lua, LUA_REGISTRYINDEX, onUpdateReference);
    }
    for (ACTOR_INSTANCE &actor : actors) actor.luaReference = LUA_NOREF;
    weakInstanceReference = LUA_NOREF;
    onStartReference = LUA_NOREF;
    onEventReference = LUA_NOREF;
    onFinishReference = LUA_NOREF;
    onUpdateReference = LUA_NOREF;
}

void INTERACTION_INSTANCE::shutdownForScene()
{
    if (destroyedByRuntime) return;
    cameraOwnershipActive = false;
    releaseLuaReferences();
    lua = nullptr;
    runtime = nullptr;
    running = false;
    finished = true;
    destroyedByRuntime = true;
}

void INTERACTION_INSTANCE::finish()
{
    if (finished) return;
    if (!definition.continueClipsAfterTimeline)
    {
        for (ACTOR_INSTANCE &actor : actors)
            pauseAllClips(actor);
    }
    finished = true;
    running = false;
    if (cameraOwnershipActive && runtime)
    {
        runtime->releaseCamera(this);
        cameraOwnershipActive = false;
    }
    callCallback(onFinishReference, nullptr, 0);
}

void INTERACTION_INSTANCE::releaseCameraOwnership()
{
    if (!cameraOwnershipActive) return;
    if (runtime) runtime->releaseCamera(this);
    cameraOwnershipActive = false;
}

bool INTERACTION_INSTANCE::restart()
{
    double actualDistance = std::numeric_limits<double>::quiet_NaN();
    if (!initialDistanceSatisfied(&actualDistance))
    {
        finishInitialDistanceFailure(actualDistance);
        return true;
    }
    reportInitialDistance(true, actualDistance);
    if (definition.hasCameraRig && !cameraOwnershipActive)
    {
        if (!runtime || !runtime->acquireCamera(this)) return false;
        cameraOwnershipActive = true;
    }
    resetInstance();
    callCallback(onStartReference, nullptr, 0);
    processEvents(-0.0001, 0.0, true);
    return true;
}

void INTERACTION_INSTANCE::stop()
{
    if (cameraOwnershipActive) restoreInitialCamera();
    for (ACTOR_INSTANCE &actor : actors)
    {
        stopAllClips(actor);
        actor.base = actor.initialBase;
        actor.current = actor.base;
        setTransform(actor.mesh, actor.base);
    }
    if (cameraOwnershipActive && runtime)
    {
        runtime->releaseCamera(this);
        cameraOwnershipActive = false;
    }
    finish();
}

double numberField(lua_State *lua, const int table, const char *field, const double fallback)
{
    lua_getfield(lua, table, field);
    if (lua_isnil(lua, -1))
    {
        lua_pop(lua, 1);
        return fallback;
    }
    const double value = luaL_checknumber(lua, -1);
    lua_pop(lua, 1);
    if (!std::isfinite(value)) luaL_error(lua, "Interaction field '%s' must be finite", field);
    return value;
}

std::string stringField(lua_State *lua, const int table, const char *field,
                        const char *fallback = "")
{
    lua_getfield(lua, table, field);
    if (lua_isnil(lua, -1))
    {
        lua_pop(lua, 1);
        return fallback;
    }
    const char *value = luaL_checkstring(lua, -1);
    std::string result(value);
    lua_pop(lua, 1);
    return result;
}

bool booleanField(lua_State *lua, const int table, const char *field, const bool fallback)
{
    lua_getfield(lua, table, field);
    if (lua_isnil(lua, -1))
    {
        lua_pop(lua, 1);
        return fallback;
    }
    const bool result = lua_toboolean(lua, -1) != 0;
    lua_pop(lua, 1);
    return result;
}

VEC3D pointField(lua_State *lua, const int table, const char *field,
                 const VEC3D &fallback)
{
    lua_getfield(lua, table, field);
    if (lua_isnil(lua, -1))
    {
        lua_pop(lua, 1);
        return fallback;
    }
    const int pointTable = lua_absindex(lua, -1);
    luaL_checktype(lua, pointTable, LUA_TTABLE);
    const VEC3D result{
        numberField(lua, pointTable, "x", fallback.x),
        numberField(lua, pointTable, "y", fallback.y),
        numberField(lua, pointTable, "z", fallback.z),
    };
    lua_pop(lua, 1);
    return result;
}

TRANSFORM transformTable(lua_State *lua, const int transformTable,
                         const TRANSFORM &fallback)
{
    luaL_checktype(lua, transformTable, LUA_TTABLE);
    TRANSFORM result = fallback;
    result.position = {
        numberField(lua, transformTable, "x", fallback.position.x),
        numberField(lua, transformTable, "y", fallback.position.y),
        numberField(lua, transformTable, "z", fallback.position.z),
    };
    result.angle = {
        numberField(lua, transformTable, "rx", fallback.angle.x),
        numberField(lua, transformTable, "ry", fallback.angle.y),
        numberField(lua, transformTable, "rz", fallback.angle.z),
    };
    result.scale = {
        numberField(lua, transformTable, "sx", fallback.scale.x),
        numberField(lua, transformTable, "sy", fallback.scale.y),
        numberField(lua, transformTable, "sz", fallback.scale.z),
    };
    result.visible = booleanField(lua, transformTable, "visible", fallback.visible);
    return result;
}

TRANSFORM transformField(lua_State *lua, const int table, const char *field,
                         const TRANSFORM &fallback)
{
    lua_getfield(lua, table, field);
    if (lua_isnil(lua, -1))
    {
        lua_pop(lua, 1);
        return fallback;
    }
    const int poseTable = lua_absindex(lua, -1);
    TRANSFORM result = transformTable(lua, poseTable, fallback);
    lua_pop(lua, 1);
    return result;
}

std::size_t findActor(const DEFINITION &definition, const std::string &id)
{
    const auto found = definition.actorIndex.find(id);
    return found == definition.actorIndex.end() ? std::numeric_limits<std::size_t>::max() : found->second;
}

void parseEvent(lua_State *lua, const int table, const double duration, EVENT &event)
{
    const std::string action = stringField(lua, table, "action");
    if (action == "transform") event.action = ACTION::TRANSFORM;
    else if (action == "play") event.action = ACTION::PLAY;
    else if (action == "stop") event.action = ACTION::STOP;
    else if (action == "stop_all") event.action = ACTION::STOP_ALL;
    else if (action == "notify") event.action = ACTION::NOTIFY;
    else if (action == "finish") event.action = ACTION::FINISH;
    else if (action == "visibility") event.action = ACTION::VISIBILITY;
    else if (action == "conditional") event.action = ACTION::CONDITIONAL;
    else if (action == "camera") event.action = ACTION::CAMERA;
    else if (action == "initial_distance") event.action = ACTION::INITIAL_DISTANCE;
    else luaL_error(lua, "Unknown interaction event action: %s", action.c_str());
    event.id = stringField(lua, table, "id");
    event.timeline = stringField(lua, table, "timeline", "main");
    if (event.timeline.empty())
        luaL_error(lua, "Interaction event '%s' has an empty timeline", event.id.c_str());
    event.target = stringField(lua, table, "target");
    event.clipKey = stringField(lua, table, "clipKey");
    event.playAs = stringField(lua, table, "playAs", "base");
    event.weightProfile = stringField(lua, table, "weightProfile");
    event.layerWeight = numberField(lua, table, "layerWeight", 1.0);
    event.transition = stringField(lua, table, "transition", "instant");
    event.time = numberField(lua, table, "time", 0.0);
    if (event.time < 0.0 || event.time > duration)
        luaL_error(lua, "Interaction event '%s' has an invalid time", event.id.c_str());
    if (event.action == ACTION::TRANSFORM)
    {
        event.x = numberField(lua, table, "x", 0.0);
        event.y = numberField(lua, table, "y", 0.0);
        event.z = numberField(lua, table, "z", 0.0);
        event.rx = numberField(lua, table, "rx", 0.0);
        event.ry = numberField(lua, table, "ry", 0.0);
        event.rz = numberField(lua, table, "rz", 0.0);
        event.sx = numberField(lua, table, "sx", 1.0);
        event.sy = numberField(lua, table, "sy", 1.0);
        event.sz = numberField(lua, table, "sz", 1.0);
        if (event.transition != "instant" && event.transition != "smooth" &&
            event.transition != "bezier")
            luaL_error(lua, "Interaction event '%s' has an invalid transition", event.id.c_str());
        event.transitionEnd = numberField(lua, table, "transitionEnd", event.time);
        event.transitionStart = numberField(lua, table, "transitionStart",
                                            event.transitionEnd - 0.2);
        if (event.transition == "instant")
        {
            event.transitionStart = event.time;
            event.transitionEnd = event.time;
        }
        if (event.transition == "bezier")
        {
            const VEC3D defaultP1{event.x / 3.0, event.y / 3.0, event.z / 3.0};
            const VEC3D defaultP2{event.x * 2.0 / 3.0, event.y * 2.0 / 3.0,
                                  event.z * 2.0 / 3.0};
            lua_getfield(lua, table, "bezier");
            if (lua_isnil(lua, -1))
            {
                lua_pop(lua, 1);
                event.bezierP1 = defaultP1;
                event.bezierP2 = defaultP2;
            }
            else
            {
                const int bezierTable = lua_absindex(lua, -1);
                luaL_checktype(lua, bezierTable, LUA_TTABLE);
                event.bezierP1 = pointField(lua, bezierTable, "p1", defaultP1);
                event.bezierP2 = pointField(lua, bezierTable, "p2", defaultP2);
                lua_pop(lua, 1);
            }
        }
        if (event.transitionStart < 0.0 || event.transitionEnd < event.transitionStart ||
            event.transitionEnd > duration)
            luaL_error(lua, "Interaction event '%s' has an invalid transition interval", event.id.c_str());
    }
    if (event.action == ACTION::VISIBILITY)
        event.visible = booleanField(lua, table, "visible", true);
    if (event.action == ACTION::CAMERA)
    {
        event.cameraOperation = stringField(lua, table, "operation");
        event.snapshot = stringField(lua, table, "snapshot");
        event.transition = stringField(lua, table, "transition", "instant");
        if (event.cameraOperation == "capture")
        {
            if (event.snapshot.empty())
                luaL_error(lua, "Interaction camera capture event '%s' has no snapshot name",
                           event.id.c_str());
        }
        else if (event.cameraOperation == "transform" || event.cameraOperation == "restore")
        {
            if (event.transition != "instant" && event.transition != "smooth")
                luaL_error(lua, "Interaction camera event '%s' has an invalid transition",
                           event.id.c_str());
            event.transitionEnd = numberField(lua, table, "transitionEnd", event.time);
            event.transitionStart = numberField(lua, table, "transitionStart",
                                                event.transitionEnd);
            if (event.transition == "instant")
            {
                event.transitionStart = event.time;
                event.transitionEnd = event.time;
            }
            else
            {
                event.time = event.transitionEnd;
                if (event.transitionStart < 0.0 ||
                    event.transitionEnd < event.transitionStart ||
                    event.transitionEnd > duration)
                    luaL_error(lua, "Interaction camera event '%s' has an invalid transition interval",
                               event.id.c_str());
            }
            if (event.cameraOperation == "transform")
            {
                event.positionActor = stringField(lua, table, "positionActor");
                event.lookAtActor = stringField(lua, table, "lookAtActor");
                event.offsetSpace = stringField(lua, table, "offsetSpace", "actor");
                event.positionOffset = pointField(lua, table, "positionOffset", {});
                event.focusOffset = pointField(lua, table, "focusOffset", {});
                lua_getfield(lua, table, "fieldOfView");
                event.hasFieldOfView = !lua_isnil(lua, -1);
                lua_pop(lua, 1);
                if (event.hasFieldOfView)
                {
                    event.fieldOfView = numberField(lua, table, "fieldOfView", 110.0);
                    if (event.fieldOfView <= 0.0 || event.fieldOfView >= 179.0)
                        luaL_error(lua, "Interaction camera event '%s' has an invalid field of view",
                                   event.id.c_str());
                }
                if (event.offsetSpace != "actor" && event.offsetSpace != "anchor" &&
                    event.offsetSpace != "world")
                    luaL_error(lua, "Interaction camera event '%s' has an invalid offset space",
                               event.id.c_str());
            }
            else if (event.snapshot.empty())
            {
                event.snapshot = "initial";
            }
        }
        else if (event.cameraOperation == "effect")
        {
            event.effect = stringField(lua, table, "effect");
            event.effectDuration = numberField(lua, table, "duration", 0.0);
            event.effectAmplitude = numberField(lua, table, "amplitude", 10.0);
            event.effectFrequency = numberField(lua, table, "frequency", 8.0);
            event.effectAxis = stringField(lua, table, "axis", "up");
            event.restoreOnFinish = booleanField(lua, table, "restoreOnFinish", true);
            event.positionActor = stringField(lua, table, "centerActor");
            if (event.effectDuration <= 0.0 || event.time + event.effectDuration > duration)
                luaL_error(lua, "Interaction camera effect '%s' has an invalid duration",
                           event.id.c_str());
            if (event.effect != "shake" && event.effect != "orbit360" &&
                event.effect != "spin360")
                luaL_error(lua, "Interaction camera event '%s' has an invalid effect",
                           event.id.c_str());
            if (event.effectAmplitude < 0.0 || event.effectFrequency <= 0.0)
                luaL_error(lua, "Interaction camera effect '%s' has invalid parameters",
                           event.id.c_str());
            if (event.effectAxis != "up" && event.effectAxis != "forward")
                luaL_error(lua, "Interaction camera effect '%s' has an invalid axis",
                           event.id.c_str());
        }
        else
        {
            luaL_error(lua, "Interaction camera event '%s' has an invalid operation",
                       event.id.c_str());
        }
    }
    if (event.action == ACTION::CONDITIONAL)
    {
        event.condition = stringField(lua, table, "condition");
        event.onTrue = stringField(lua, table, "onTrue");
        event.onFalse = stringField(lua, table, "onFalse");
        if (event.condition.empty() || event.onTrue.empty() || event.onFalse.empty())
            luaL_error(lua, "Interaction conditional event '%s' is incomplete", event.id.c_str());
    }
    if (event.action == ACTION::INITIAL_DISTANCE)
    {
        event.actorA = stringField(lua, table, "actorA");
        event.actorB = stringField(lua, table, "actorB");
        event.minDistance = numberField(lua, table, "minDistance", 0.0);
        event.maxDistance = numberField(lua, table, "maxDistance", 100.0);
    }
}

DEFINITION parseDefinition(lua_State *lua, const int table)
{
    DEFINITION definition;
    const int definitionTable = lua_absindex(lua, table);
    luaL_checktype(lua, definitionTable, LUA_TTABLE);
    const double version = numberField(lua, definitionTable, "version", -1.0);
    if (version != 16.0 && version != 17.0 && version != 18.0 && version != 19.0 &&
        version != 20.0)
        luaL_error(lua, "Unsupported interaction definition version: %g", version);
    lua_getfield(lua, definitionTable, "cameraRig");
    if (!lua_isnil(lua, -1))
    {
        luaL_checktype(lua, -1, LUA_TTABLE);
        definition.hasCameraRig = true;
    }
    lua_pop(lua, 1);
    if (version < 17.0 && definition.hasCameraRig)
        luaL_error(lua, "Interaction camera rigs require definition version 17");
    lua_getfield(lua, definitionTable, "actors");
    const int actorsTable = lua_absindex(lua, -1);
    luaL_checktype(lua, actorsTable, LUA_TTABLE);
    lua_getfield(lua, definitionTable, "actorOrder");
    const int orderTable = lua_absindex(lua, -1);
    if (lua_istable(lua, orderTable) && lua_rawlen(lua, orderTable) > 0)
    {
        const std::size_t count = lua_rawlen(lua, orderTable);
        for (std::size_t index = 1; index <= count; ++index)
        {
            lua_rawgeti(lua, orderTable, static_cast<lua_Integer>(index));
            const char *idValue = luaL_checkstring(lua, -1);
            const std::string id(idValue);
            lua_pop(lua, 1);
            lua_getfield(lua, actorsTable, id.c_str());
            const int actorTable = lua_absindex(lua, -1);
            luaL_checktype(lua, actorTable, LUA_TTABLE);
            ACTOR_DEFINITION actor;
            actor.id = id;
            actor.name = stringField(lua, actorTable, "name", id.c_str());
            actor.kind = stringField(lua, actorTable, "kind", "mesh");
            actor.clipKey = stringField(lua, actorTable, "clipKey");
            actor.weightProfile = stringField(lua, actorTable, "weightProfile", "default");
            actor.base = transformField(lua, actorTable, "base", actor.base);
            if (actor.kind != "mesh" && actor.kind != "placeholder")
                luaL_error(lua, "Interaction actor '%s' has an invalid kind", actor.id.c_str());
            if (actor.kind == "placeholder" && !actor.clipKey.empty())
                luaL_error(lua, "Interaction placeholder '%s' cannot have an animation clip",
                           actor.id.c_str());
            definition.actorIndex.emplace(actor.id, definition.actors.size());
            definition.actors.push_back(std::move(actor));
            lua_pop(lua, 1);
        }
    }
    else
    {
        lua_pushnil(lua);
        while (lua_next(lua, actorsTable) != 0)
        {
            const char *idValue = luaL_checkstring(lua, -2);
            const std::string id(idValue);
            luaL_checktype(lua, -1, LUA_TTABLE);
            ACTOR_DEFINITION actor;
            actor.id = id;
            actor.name = stringField(lua, -1, "name", id.c_str());
            actor.kind = stringField(lua, -1, "kind", "mesh");
            actor.clipKey = stringField(lua, -1, "clipKey");
            actor.weightProfile = stringField(lua, -1, "weightProfile", "default");
            actor.base = transformField(lua, -1, "base", actor.base);
            if (actor.kind != "mesh" && actor.kind != "placeholder")
                luaL_error(lua, "Interaction actor '%s' has an invalid kind", actor.id.c_str());
            if (actor.kind == "placeholder" && !actor.clipKey.empty())
                luaL_error(lua, "Interaction placeholder '%s' cannot have an animation clip",
                           actor.id.c_str());
            definition.actorIndex.emplace(actor.id, definition.actors.size());
            definition.actors.push_back(std::move(actor));
            lua_pop(lua, 1);
        }
    }
    lua_pop(lua, 2);
    if (definition.actors.empty()) luaL_error(lua, "Interaction definition has no actors");
    definition.anchorActor = stringField(lua, definitionTable, "anchorActor", definition.actors[0].id.c_str());
    definition.continueClipsAfterTimeline = booleanField(
        lua, definitionTable, "continueClipsAfterTimeline", false);
    const double requestedDuration = numberField(
        lua, definitionTable, "duration", -1.0);
    if (requestedDuration <= 0.0 || !std::isfinite(requestedDuration))
        luaL_error(lua, "Interaction definition requires a finite positive duration");
    lua_getfield(lua, definitionTable, "events");
    const int eventsTable = lua_absindex(lua, -1);
    if (!lua_isnil(lua, eventsTable)) luaL_checktype(lua, eventsTable, LUA_TTABLE);
    const std::size_t eventCount = lua_istable(lua, eventsTable) ? lua_rawlen(lua, eventsTable) : 0;
    for (std::size_t index = 1; index <= eventCount; ++index)
    {
        lua_rawgeti(lua, eventsTable, static_cast<lua_Integer>(index));
        luaL_checktype(lua, -1, LUA_TTABLE);
        EVENT event;
        parseEvent(lua, -1, std::numeric_limits<double>::infinity(), event);
        definition.events.push_back(std::move(event));
        lua_pop(lua, 1);
    }
    lua_pop(lua, 1);
    definition.duration = requestedDuration;
    if (findActor(definition, definition.anchorActor) == std::numeric_limits<std::size_t>::max())
        luaL_error(lua, "Interaction anchor actor does not exist: %s", definition.anchorActor.c_str());

    const EVENT *initialDistanceCondition = nullptr;
    for (const EVENT &event : definition.events)
    {
        if (event.action != ACTION::INITIAL_DISTANCE) continue;
        if (version < 20.0)
            luaL_error(lua, "Initial distance conditions require interaction definition version 20");
        if (initialDistanceCondition)
            luaL_error(lua, "Interaction definition can contain only one initial distance condition");
        if (event.timeline != "main" || std::abs(event.time) > 1e-6)
            luaL_error(lua, "Initial distance condition '%s' must be on the main timeline at time 0",
                       event.id.c_str());
        if (event.actorA.empty() || event.actorB.empty() || event.actorA == event.actorB ||
            findActor(definition, event.actorA) == std::numeric_limits<std::size_t>::max() ||
            findActor(definition, event.actorB) == std::numeric_limits<std::size_t>::max())
            luaL_error(lua, "Initial distance condition '%s' requires two different valid actors",
                       event.id.c_str());
        if (event.minDistance < 0.0 || event.maxDistance < event.minDistance)
            luaL_error(lua, "Initial distance condition '%s' has an invalid distance range",
                       event.id.c_str());
        initialDistanceCondition = &event;
    }

    std::unordered_map<std::string, std::size_t> finishEventByTimeline;
    for (std::size_t index = 0; index < definition.events.size(); ++index)
    {
        const EVENT &event = definition.events[index];
        if (event.action != ACTION::FINISH) continue;
        const auto previous = finishEventByTimeline.emplace(event.timeline, index);
        if (!previous.second)
            luaL_error(lua, "Timeline '%s' has more than one finish event",
                       event.timeline.c_str());
    }
    for (const auto &finishEntry : finishEventByTimeline)
    {
        const std::string &timeline = finishEntry.first;
        const std::size_t finishIndex = finishEntry.second;
        const EVENT &finishEvent = definition.events[finishIndex];
        for (std::size_t index = 0; index < definition.events.size(); ++index)
        {
            if (index == finishIndex) continue;
            const EVENT &event = definition.events[index];
            if (event.timeline != timeline) continue;
            if (event.action == ACTION::CONDITIONAL)
                luaL_error(lua, "Timeline '%s' cannot combine a conditional event with a finish event",
                           timeline.c_str());
            const double eventStart = eventTriggerTime(event);
            const double eventEnd = eventEndTime(event);
            const double finishTime = finishEvent.time;
            if (eventStart > finishTime + 1e-6 || eventEnd > finishTime + 1e-6 ||
                (std::abs(eventStart - finishTime) <= 1e-6 && index > finishIndex))
                luaL_error(lua, "Interaction event '%s' occurs after the finish event on timeline '%s'",
                           event.id.c_str(), timeline.c_str());
        }
    }

    std::unordered_set<std::string> timelines;
    timelines.insert("main");
    for (const EVENT &event : definition.events)
    {
        timelines.insert(event.timeline);
        if (event.action == ACTION::CAMERA && !definition.hasCameraRig)
            luaL_error(lua, "Interaction camera event '%s' requires a camera rig",
                       event.id.c_str());
        if (event.action == ACTION::CONDITIONAL)
        {
            timelines.insert(event.onTrue);
            timelines.insert(event.onFalse);
        }
    }

    std::unordered_map<std::string, double> timelineEntryTime;
    std::unordered_map<std::string, std::string> timelineParent;
    std::unordered_set<std::string> visitedTimelines;
    std::vector<std::string> pendingTimelines{"main"};
    while (!pendingTimelines.empty())
    {
        const std::string timeline = pendingTimelines.back();
        pendingTimelines.pop_back();
        if (!visitedTimelines.insert(timeline).second) continue;
        const auto parent = timelineEntryTime.find(timeline);
        const double entryTime = parent == timelineEntryTime.end() ? 0.0 : parent->second;
        const EVENT *conditional = nullptr;
        for (const EVENT &event : definition.events)
        {
            if (event.timeline != timeline) continue;
            const double eventStart = eventTriggerTime(event);
            if (eventStart < entryTime || event.time > definition.duration)
                luaL_error(lua, "Interaction event '%s' is outside timeline '%s'",
                           event.id.c_str(), timeline.c_str());
            if (event.action != ACTION::CONDITIONAL) continue;
            if (conditional)
                luaL_error(lua, "Timeline '%s' has more than one conditional event",
                           timeline.c_str());
            conditional = &event;
            const char *destinations[2] = {event.onTrue.c_str(), event.onFalse.c_str()};
            for (const char *destination : destinations)
            {
                if (std::string(destination) == timeline ||
                    destination == std::string("main"))
                    luaL_error(lua, "Interaction timeline graph contains a cycle");
                if (visitedTimelines.find(destination) != visitedTimelines.end() ||
                    timelineEntryTime.find(destination) != timelineEntryTime.end())
                    luaL_error(lua, "Interaction timeline '%s' has multiple incoming branches or a cycle",
                               destination);
                timelineEntryTime.emplace(destination, event.time);
                timelineParent.emplace(destination, timeline);
                pendingTimelines.emplace_back(destination);
            }
        }
        if (conditional)
        {
            for (const EVENT &event : definition.events)
            {
                if (event.timeline == timeline && &event != conditional &&
                    event.time >= conditional->time)
                    luaL_error(lua, "Timeline '%s' continues after its conditional event",
                               timeline.c_str());
            }
        }
    }

    if (visitedTimelines.size() != timelines.size())
        luaL_error(lua, "Interaction definition contains an unreachable timeline");

    std::unordered_map<std::string, const EVENT *> cameraCaptures;
    for (const EVENT &event : definition.events)
    {
        if (event.action != ACTION::CAMERA || event.cameraOperation != "capture") continue;
        if (event.snapshot == "initial" || !cameraCaptures.emplace(event.snapshot, &event).second)
            luaL_error(lua, "Interaction camera snapshot name '%s' is reserved or duplicated",
                       event.snapshot.c_str());
    }

    for (EVENT &event : definition.events)
    {
        if (event.time > definition.duration ||
            ((event.action == ACTION::TRANSFORM ||
              (event.action == ACTION::CAMERA &&
               (event.cameraOperation == "transform" || event.cameraOperation == "restore"))) &&
             event.transitionEnd > definition.duration))
            luaL_error(lua, "Interaction event '%s' is outside the interaction timeline", event.id.c_str());
        if (event.action == ACTION::TRANSFORM || event.action == ACTION::PLAY ||
            event.action == ACTION::STOP || event.action == ACTION::STOP_ALL ||
            event.action == ACTION::VISIBILITY)
        {
            const std::size_t targetIndex = findActor(definition, event.target);
            if (targetIndex == std::numeric_limits<std::size_t>::max())
                luaL_error(lua, "Interaction event '%s' references an invalid actor", event.id.c_str());
            if ((event.action == ACTION::PLAY || event.action == ACTION::STOP ||
                 event.action == ACTION::STOP_ALL) &&
                definition.actors[targetIndex].kind == "placeholder")
                luaL_error(lua, "Interaction event '%s' targets a placeholder", event.id.c_str());
        }
        if (event.action == ACTION::CAMERA)
        {
            if (!definition.hasCameraRig)
                luaL_error(lua, "Interaction camera event '%s' requires a camera rig",
                           event.id.c_str());
            if (event.cameraOperation == "effect" &&
                event.time + event.effectDuration > definition.duration)
                luaL_error(lua, "Interaction camera effect '%s' ends outside the interaction timeline",
                           event.id.c_str());
            if (event.cameraOperation == "transform")
            {
                if (findActor(definition, event.positionActor) ==
                        std::numeric_limits<std::size_t>::max() ||
                    findActor(definition, event.lookAtActor) ==
                        std::numeric_limits<std::size_t>::max())
                    luaL_error(lua, "Interaction camera event '%s' references an invalid actor",
                               event.id.c_str());
            }
            else if (event.cameraOperation == "effect" && event.effect == "orbit360" &&
                     findActor(definition, event.positionActor) ==
                         std::numeric_limits<std::size_t>::max())
            {
                luaL_error(lua, "Interaction camera effect '%s' references an invalid center actor",
                           event.id.c_str());
            }
            else if (event.cameraOperation == "restore" && event.snapshot != "initial")
            {
                const auto captured = cameraCaptures.find(event.snapshot);
                if (captured == cameraCaptures.end())
                    luaL_error(lua, "Interaction camera restore '%s' references an unknown snapshot '%s'",
                               event.id.c_str(), event.snapshot.c_str());
                const EVENT *capture = captured->second;
                std::string timeline = event.timeline;
                bool reachable = false;
                while (true)
                {
                    if (timeline == capture->timeline)
                    {
                        const double restoreStart = eventTriggerTime(event);
                        reachable = capture->time < restoreStart;
                        break;
                    }
                    const auto parent = timelineParent.find(timeline);
                    if (parent == timelineParent.end()) break;
                    const std::string parentTimeline = parent->second;
                    if (parentTimeline == capture->timeline)
                    {
                        const EVENT *branch = nullptr;
                        for (const EVENT &candidate : definition.events)
                        {
                            if (candidate.timeline == parentTimeline &&
                                candidate.action == ACTION::CONDITIONAL)
                            {
                                branch = &candidate;
                                break;
                            }
                        }
                        reachable = branch && capture->time < branch->time;
                        break;
                    }
                    timeline = parentTimeline;
                }
                if (!reachable)
                    luaL_error(lua, "Interaction camera restore '%s' cannot reach snapshot '%s' on timeline '%s'",
                               event.id.c_str(), event.snapshot.c_str(), event.timeline.c_str());
            }
        }
        if (event.action == ACTION::PLAY || event.action == ACTION::STOP)
        {
            if (event.clipKey.empty())
                luaL_error(lua, "Interaction event '%s' has no animation clip", event.id.c_str());
            if (event.playAs != "base" && event.playAs != "absolute" && event.playAs != "additive")
                luaL_error(lua, "Interaction event '%s' has an invalid playAs mode", event.id.c_str());
            if (!event.weightProfile.empty())
            {
                const std::size_t separator = event.clipKey.find(':');
                if (separator == std::string::npos || event.clipKey.substr(0, separator) != "skeletal")
                    luaL_error(lua, "Interaction event '%s' uses a weight profile for a non-skeletal clip",
                               event.id.c_str());
            }
            if (event.playAs != "base")
            {
                const std::size_t separator = event.clipKey.find(':');
                if (separator == std::string::npos || event.clipKey.substr(0, separator) != "skeletal")
                    luaL_error(lua, "Interaction event '%s' uses a layer mode for a non-skeletal clip",
                               event.id.c_str());
            }
            if (event.action == ACTION::PLAY && event.playAs != "base" &&
                (event.layerWeight < 0.0 || event.layerWeight > 1.0))
                luaL_error(lua, "Interaction event '%s' has an invalid layerWeight", event.id.c_str());
        }
    }
    for (std::size_t index = 0; index < definition.events.size(); ++index)
        definition.schedule.push_back(index);
    std::stable_sort(definition.schedule.begin(), definition.schedule.end(),
        [&definition](const std::size_t left, const std::size_t right)
        {
            const EVENT &leftEvent = definition.events[left];
            const EVENT &rightEvent = definition.events[right];
            const double leftTrigger = eventTriggerTime(leftEvent);
            const double rightTrigger = eventTriggerTime(rightEvent);
            if (leftTrigger != rightTrigger)
                return leftTrigger < rightTrigger;
            const bool leftConditional = leftEvent.action == ACTION::CONDITIONAL;
            const bool rightConditional = rightEvent.action == ACTION::CONDITIONAL;
            const bool leftInitialDistance = leftEvent.action == ACTION::INITIAL_DISTANCE;
            const bool rightInitialDistance = rightEvent.action == ACTION::INITIAL_DISTANCE;
            if (leftInitialDistance != rightInitialDistance) return leftInitialDistance;
            if (leftConditional != rightConditional) return leftConditional;
            return left < right;
        });
    for (std::size_t schedulePosition = 0;
         schedulePosition < definition.schedule.size(); ++schedulePosition)
    {
        const EVENT &event = definition.events[definition.schedule[schedulePosition]];
        if (event.action == ACTION::CAMERA && event.cameraOperation == "effect" &&
            !event.restoreOnFinish)
            definition.heldCameraEffectSchedulePositions.push_back(schedulePosition);
    }
    return definition;
}

bool getBinding(lua_State *lua, const int bindingsTable, const std::string &name,
                const std::string &fixedName, int &objectReference, mbm::MESH *&mesh)
{
    const char *names[2] = {name.c_str(), fixedName.c_str()};
    for (const char *candidate : names)
    {
        lua_getfield(lua, bindingsTable, candidate);
        if (lua_isnil(lua, -1))
        {
            lua_pop(lua, 1);
            continue;
        }
        const int objectTable = lua_absindex(lua, -1);
        mbm::RENDERIZABLE *renderizable = mbm::getRenderizableFromRawTable(lua, 1, objectTable);
        if (!mbm::RENDERIZABLE::isAlive(renderizable) ||
            renderizable->getTypeClass() != mbm::TYPE_CLASS_MESH)
            luaL_error(lua, "Interaction actor '%s' must be a mesh", name.c_str());
        mesh = static_cast<mbm::MESH *>(renderizable);
        lua_pushvalue(lua, objectTable);
        objectReference = luaL_ref(lua, LUA_REGISTRYINDEX);
        lua_pop(lua, 1);
        return true;
    }
    return false;
}

std::string alternateActorId(const std::string &id)
{
    if (id.size() > 6 && id.compare(0, 6, "actor_") == 0)
        return "actor" + id.substr(6);
    if (id.size() > 5 && id.compare(0, 5, "actor") == 0)
        return "actor_" + id.substr(5);
    return id;
}

bool getPlaceholderPose(lua_State *lua, const int bindingsTable,
                        const std::string &name, const std::string &fixedName,
                        TRANSFORM &pose)
{
    const char *names[2] = {name.c_str(), fixedName.c_str()};
    for (const char *candidate : names)
    {
        lua_getfield(lua, bindingsTable, candidate);
        if (lua_isnil(lua, -1))
        {
            lua_pop(lua, 1);
            continue;
        }
        const int poseTable = lua_absindex(lua, -1);
        luaL_checktype(lua, poseTable, LUA_TTABLE);
        const std::string kind = stringField(lua, poseTable, "kind", "placeholder");
        if (kind != "placeholder")
            luaL_error(lua, "Placeholder actor '%s' has an invalid binding kind", name.c_str());
        pose = transformTable(lua, poseTable, pose);
        lua_pop(lua, 1);
        return true;
    }
    return false;
}

void pushTransform(lua_State *lua, const TRANSFORM &transform)
{
    lua_newtable(lua);
    pushLuaNumber(lua, transform.position.x); lua_setfield(lua, -2, "x");
    pushLuaNumber(lua, transform.position.y); lua_setfield(lua, -2, "y");
    pushLuaNumber(lua, transform.position.z); lua_setfield(lua, -2, "z");
    pushLuaNumber(lua, transform.angle.x); lua_setfield(lua, -2, "rx");
    pushLuaNumber(lua, transform.angle.y); lua_setfield(lua, -2, "ry");
    pushLuaNumber(lua, transform.angle.z); lua_setfield(lua, -2, "rz");
    pushLuaNumber(lua, transform.scale.x); lua_setfield(lua, -2, "sx");
    pushLuaNumber(lua, transform.scale.y); lua_setfield(lua, -2, "sy");
    pushLuaNumber(lua, transform.scale.z); lua_setfield(lua, -2, "sz");
    lua_pushboolean(lua, transform.visible); lua_setfield(lua, -2, "visible");
}

INTERACTION_INSTANCE *getInstance(lua_State *lua)
{
    void *raw = mbm::plugin_check_userdata(lua, 1, 1, PLUGIN_IDENTIFIER,
                                           "InteractionAnimationInstance");
    auto **instance = static_cast<INTERACTION_INSTANCE **>(raw);
    if (!instance || !*instance) luaL_error(lua, "Invalid interaction animation instance");
    if ((*instance)->destroyedByRuntime)
        luaL_error(lua, "Interaction animation plugin is no longer active");
    return *instance;
}

int onInstanceGc(lua_State *lua)
{
    auto **instance = static_cast<INTERACTION_INSTANCE **>(lua_touserdata(lua, 1));
    if (instance && *instance)
    {
        delete *instance;
        *instance = nullptr;
    }
    return 0;
}

int onInstanceRestart(lua_State *lua)
{
    INTERACTION_INSTANCE *instance = getInstance(lua);
    if (!instance->restart())
        return luaL_error(lua, "Another interaction is already controlling the camera");
    lua_pushvalue(lua, 1);
    return 1;
}

int onInstanceStop(lua_State *lua)
{
    INTERACTION_INSTANCE *instance = getInstance(lua);
    instance->stop();
    lua_pushvalue(lua, 1);
    return 1;
}

int onInstanceSetConditionLua(lua_State *lua)
{
    INTERACTION_INSTANCE *instance = getInstance(lua);
    const char *name = luaL_checkstring(lua, 2);
    luaL_checktype(lua, 3, LUA_TBOOLEAN);
    instance->conditions[name] = lua_toboolean(lua, 3) != 0;
    lua_pushvalue(lua, 1);
    return 1;
}

int onInstanceGetConditionLua(lua_State *lua)
{
    INTERACTION_INSTANCE *instance = getInstance(lua);
    const char *name = luaL_checkstring(lua, 2);
    const auto found = instance->conditions.find(name);
    lua_pushboolean(lua, found != instance->conditions.end() && found->second);
    return 1;
}

int onInstanceIsFinished(lua_State *lua)
{
    lua_pushboolean(lua, getInstance(lua)->isFinished());
    return 1;
}

int onInstanceGetFlowLua(lua_State *lua)
{
    const INTERACTION_INSTANCE *instance = getInstance(lua);
    std::string flow;
    for (std::size_t index = 0; index < instance->activeTimelinePath.size(); ++index)
    {
        if (index > 0) flow.push_back(':');
        flow += instance->activeTimelinePath[index];
    }
    lua_pushlstring(lua, flow.data(), flow.size());
    return 1;
}

int onInstanceGetActorPoseLua(lua_State *lua)
{
    INTERACTION_INSTANCE *instance = getInstance(lua);
    const char *id = luaL_checkstring(lua, 2);
    auto found = instance->actorIndex.find(id);
    if (found == instance->actorIndex.end())
        found = instance->actorIndex.find(alternateActorId(id));
    if (found == instance->actorIndex.end())
        return luaL_error(lua, "Unknown interaction actor: %s", id);
    pushTransform(lua, instance->actors[found->second].current);
    return 1;
}

int onInstanceRebaseToAnchorLua(lua_State *lua)
{
    INTERACTION_INSTANCE *instance = getInstance(lua);
    bool applyPosition = true;
    bool applyRotation = true;
    if (!lua_isnoneornil(lua, 2))
    {
        const int options = lua_absindex(lua, 2);
        luaL_checktype(lua, options, LUA_TTABLE);
        applyPosition = booleanField(lua, options, "position", true);
        applyRotation = booleanField(lua, options, "rotation", true);
    }
    instance->rebaseToAnchor(applyPosition, applyRotation);
    lua_pushvalue(lua, 1);
    return 1;
}

INTERACTION_ANIMATION_PLUGIN *getRuntimePlugin(lua_State *lua)
{
    auto *plugin = static_cast<INTERACTION_ANIMATION_PLUGIN *>(
        lua_touserdata(lua, lua_upvalueindex(1)));
    if (!plugin || !plugin->isActive())
        luaL_error(lua, "Interaction animation plugin is no longer active");
    return plugin;
}

int onStartInteractionLua(lua_State *lua)
{
    INTERACTION_ANIMATION_PLUGIN *plugin = getRuntimePlugin(lua);
    const int config = lua_absindex(lua, 1);
    luaL_checktype(lua, config, LUA_TTABLE);
    lua_getfield(lua, config, "definition");
    const int definitionTable = lua_absindex(lua, -1);
    DEFINITION definition = parseDefinition(lua, definitionTable);
    lua_pop(lua, 1);
    lua_getfield(lua, config, "actors");
    int bindingsTable = lua_absindex(lua, -1);
    if (lua_isnil(lua, bindingsTable))
    {
        lua_pop(lua, 1);
        lua_newtable(lua);
        bindingsTable = lua_absindex(lua, -1);
    }
    else luaL_checktype(lua, bindingsTable, LUA_TTABLE);
    auto *instance = new INTERACTION_INSTANCE(mbm::getMainLuaState(lua), plugin);
    instance->definition = std::move(definition);
    lua_getfield(lua, config, "conditions");
    if (!lua_isnil(lua, -1))
    {
        const int conditions = lua_absindex(lua, -1);
        luaL_checktype(lua, conditions, LUA_TTABLE);
        lua_pushnil(lua);
        while (lua_next(lua, conditions) != 0)
        {
            const char *name = luaL_checkstring(lua, -2);
            luaL_checktype(lua, -1, LUA_TBOOLEAN);
            instance->conditions[name] = lua_toboolean(lua, -1) != 0;
            lua_pop(lua, 1);
        }
    }
    lua_pop(lua, 1);
    instance->actors.reserve(instance->definition.actors.size());
    for (const ACTOR_DEFINITION &actorDefinition : instance->definition.actors)
    {
        if (actorDefinition.kind == "placeholder")
        {
            const std::string fixedName = actorDefinition.id.substr(0, 5) == "actor" &&
                actorDefinition.id.size() > 5
                ? "actor_" + actorDefinition.id.substr(5) : actorDefinition.id;
            TRANSFORM base = actorDefinition.base;
            convertAngleToRadians(base);
            const bool found = getPlaceholderPose(
                lua, bindingsTable, actorDefinition.name, fixedName, base);
            if (!found && actorDefinition.name != actorDefinition.id)
                getPlaceholderPose(lua, bindingsTable, actorDefinition.id, fixedName, base);
            ACTOR_INSTANCE actor{actorDefinition, nullptr, base, base, base, LUA_NOREF, {}};
            instance->actors.push_back(std::move(actor));
            instance->actorIndex[actorDefinition.id] = instance->actors.size() - 1;
            continue;
        }
        const std::string fixedName = actorDefinition.id.substr(0, 5) == "actor" &&
            actorDefinition.id.size() > 5
            ? "actor_" + actorDefinition.id.substr(5) : actorDefinition.id;
        int objectReference = LUA_NOREF;
        mbm::MESH *mesh = nullptr;
        if (!getBinding(lua, bindingsTable, actorDefinition.name, fixedName,
                        objectReference, mesh) && actorDefinition.name != actorDefinition.id)
        {
            getBinding(lua, bindingsTable, actorDefinition.id, fixedName,
                       objectReference, mesh);
        }
        if (!mesh)
        {
            const std::string missingActor = actorDefinition.id;
            delete instance;
            lua_pop(lua, 1);
            return luaL_error(lua, "Missing interaction actor binding: %s", missingActor.c_str());
        }
        TRANSFORM base = readTransform(mesh);
        instance->actors.push_back({actorDefinition, mesh, base, base, base, objectReference, {}});
        instance->actorIndex[actorDefinition.id] = instance->actors.size() - 1;
    }
    lua_pop(lua, 1);
    double initialDistanceValue = std::numeric_limits<double>::quiet_NaN();
    const bool initialDistanceAccepted = instance->initialDistanceSatisfied(&initialDistanceValue);
    lua_getfield(lua, config, "callbacks");
    if (!lua_isnil(lua, -1))
    {
        const int callbacks = lua_absindex(lua, -1);
        luaL_checktype(lua, callbacks, LUA_TTABLE);
        int *references[3] = {
            &instance->onStartReference, &instance->onEventReference, &instance->onFinishReference};
        const char *names[3] = {"onStart", "onEvent", "onFinish"};
        for (int index = 0; index < 3; ++index)
        {
            lua_getfield(lua, callbacks, names[index]);
            if (!lua_isnil(lua, -1))
            {
                luaL_checktype(lua, -1, LUA_TFUNCTION);
                *references[index] = luaL_ref(lua, LUA_REGISTRYINDEX);
            }
            else lua_pop(lua, 1);
        }
        lua_getfield(lua, callbacks, "onUpdate");
        if (!lua_isnil(lua, -1))
        {
            luaL_checktype(lua, -1, LUA_TFUNCTION);
            instance->onUpdateReference = luaL_ref(lua, LUA_REGISTRYINDEX);
        }
        else lua_pop(lua, 1);
    }
    lua_pop(lua, 1);
    if (initialDistanceAccepted)
    {
        for (const ACTOR_INSTANCE &actor : instance->actors)
        {
            if (!actor.mesh || applyWeightProfile(actor.mesh, actor.definition.weightProfile)) continue;
            const std::string actorName = actor.definition.id;
            const std::string profile = actor.definition.weightProfile;
            delete instance;
            return luaL_error(lua, "Interaction actor '%s' does not provide skeletal weight profile '%s'",
                              actorName.c_str(), profile.c_str());
        }
    }
    if (initialDistanceAccepted && instance->definition.hasCameraRig)
    {
        if (!plugin->acquireCamera(instance))
        {
            delete instance;
            return luaL_error(lua, "Another interaction is already controlling the camera");
        }
        instance->cameraOwnershipActive = true;
        instance->initialCamera = readCameraState();
    }
    instance->initializeAxes();
    instance->fired.assign(instance->definition.events.size(), false);
    instance->notified.assign(instance->definition.events.size(), false);

    lua_newtable(lua);
    lua_pushcfunction(lua, onInstanceRestart); lua_setfield(lua, -2, "restart");
    lua_pushcfunction(lua, onInstanceStop); lua_setfield(lua, -2, "stop");
    lua_pushcfunction(lua, onInstanceSetConditionLua); lua_setfield(lua, -2, "setCondition");
    lua_pushcfunction(lua, onInstanceGetConditionLua); lua_setfield(lua, -2, "getCondition");
    lua_pushcfunction(lua, onInstanceIsFinished); lua_setfield(lua, -2, "isFinished");
    lua_pushcfunction(lua, onInstanceGetFlowLua); lua_setfield(lua, -2, "getFlow");
    lua_pushcfunction(lua, onInstanceGetActorPoseLua); lua_setfield(lua, -2, "getActorPose");
    lua_pushcfunction(lua, onInstanceRebaseToAnchorLua); lua_setfield(lua, -2, "rebaseToAnchor");
    const int instanceTable = lua_absindex(lua, -1);
    auto **userdata = static_cast<INTERACTION_INSTANCE **>(
        lua_newuserdata(lua, sizeof(INTERACTION_INSTANCE *)));
    *userdata = instance;
    mbm::plugin_stamp_userdata(lua, &PLUGIN_IDENTIFIER);
    luaL_getmetatable(lua, INSTANCE_METATABLE);
    lua_pushinteger(lua, PLUGIN_IDENTIFIER);
    lua_rawseti(lua, -2, 1);
    lua_setmetatable(lua, -2);
    lua_rawseti(lua, instanceTable, 1);
    lua_newtable(lua);
    lua_newtable(lua);
    lua_pushliteral(lua, "v");
    lua_setfield(lua, -2, "__mode");
    lua_setmetatable(lua, -2);
    lua_pushlightuserdata(lua, instance);
    lua_pushvalue(lua, instanceTable);
    lua_rawset(lua, -3);
    instance->weakInstanceReference = luaL_ref(lua, LUA_REGISTRYINDEX);
    plugin->addInstance(instance);
    if (!initialDistanceAccepted)
    {
        instance->finishInitialDistanceFailure(initialDistanceValue);
        return 1;
    }
    instance->reportInitialDistance(true, initialDistanceValue);
    instance->resetInstance();
    instance->callCallback(instance->onStartReference, nullptr, 0);
    instance->processEvents(-0.0001, 0.0, true);
    return 1;
}

void ensureInstanceMetatable(lua_State *lua)
{
    if (luaL_newmetatable(lua, INSTANCE_METATABLE))
    {
        lua_pushcfunction(lua, onInstanceGc);
        lua_setfield(lua, -2, "__gc");
    }
    lua_pop(lua, 1);
}

int onPluginGc(lua_State *lua)
{
    lua_rawgeti(lua, 1, 1);
    auto **plugin = static_cast<INTERACTION_ANIMATION_PLUGIN **>(lua_touserdata(lua, -1));
    lua_pop(lua, 1);
    if (plugin && *plugin)
    {
        delete *plugin;
        *plugin = nullptr;
    }
    return 0;
}

void ensurePluginMetatable(lua_State *lua)
{
    if (luaL_newmetatable(lua, PLUGIN_METATABLE))
    {
        lua_pushcfunction(lua, onPluginGc);
        lua_setfield(lua, -2, "__gc");
    }
    lua_pop(lua, 1);
}

}

extern "C" INTERACTION_ANIMATION_API int luaopen_interaction_animation(lua_State *lua)
{
    ensureInstanceMetatable(lua);
    ensurePluginMetatable(lua);
    lua_newtable(lua);
    const int module = lua_absindex(lua, -1);
    auto **userdata = static_cast<INTERACTION_ANIMATION_PLUGIN **>(
        lua_newuserdata(lua, sizeof(INTERACTION_ANIMATION_PLUGIN *)));
    *userdata = new INTERACTION_ANIMATION_PLUGIN();
    INTERACTION_ANIMATION_PLUGIN *plugin = *userdata;
    mbm::plugin_stamp_userdata(lua, &PLUGIN_IDENTIFIER);
    lua_rawseti(lua, module, 1);
    luaL_getmetatable(lua, PLUGIN_METATABLE);
    lua_setmetatable(lua, module);
    lua_pushlightuserdata(lua, plugin);
    lua_pushcclosure(lua, onStartInteractionLua, 1);
    lua_setfield(lua, module, "start");
    mbm::plugin_doSubscribe(lua, module, "interaction_animation");
    return 1;
}

extern "C" INTERACTION_ANIMATION_API int luaopen_libinteraction_animation(lua_State *lua)
{
    return luaopen_interaction_animation(lua);
}
