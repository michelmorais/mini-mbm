/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2015      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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

#include <background.h>
#include <texture-manager.h>
#include <mesh-manager.h>
#include <util-interface.h>
#include <util.h>
#include <header-mesh.h>
#include <font.h>
#include <core_mbm/scene.h>

namespace mbm
{
    namespace
    {
        void applyMeshRenderBounds(RENDERIZABLE &renderizable, const MESH_MBM *mesh)
        {
            if (!mesh || (mesh->getTypeMesh() != util::TYPE_MESH_3D &&
                          mesh->getTypeMesh() != util::TYPE_MESH_SPRITE))
            {
                renderizable.clearRenderBounds();
                return;
            }

            VEC3 renderBoundsMin;
            VEC3 renderBoundsMax;
            if (!mesh->getRenderBounds(renderBoundsMin, renderBoundsMax))
            {
                renderizable.clearRenderBounds();
                return;
            }

            const RENDER_BOUNDS_SOURCE source =
                mesh->getTotalSkeletalAnimations() > 0 ||
                mesh->getTotalSkeletalWeightProfiles() > 0
                ? RENDER_BOUNDS_SOURCE::POSE
                : RENDER_BOUNDS_SOURCE::GEOMETRY;
            renderizable.setRenderBounds(renderBoundsMin, renderBoundsMax, source);
        }

        bool updateBackgroundMeshBounds(CUBE &bound, const MESH_MBM *mesh)
        {
            VEC3 renderBoundsMin;
            VEC3 renderBoundsMax;
            if (!mesh || !mesh->getRenderBounds(renderBoundsMin, renderBoundsMax))
                return false;

            bound.halfDim = VEC3((renderBoundsMax.x - renderBoundsMin.x) * 0.5f,
                                 (renderBoundsMax.y - renderBoundsMin.y) * 0.5f,
                                 (renderBoundsMax.z - renderBoundsMin.z) * 0.5f);
            bound.absCenter = VEC3((renderBoundsMax.x + renderBoundsMin.x) * 0.5f,
                                   (renderBoundsMax.y + renderBoundsMin.y) * 0.5f,
                                   (renderBoundsMax.z + renderBoundsMin.z) * 0.5f);
            return true;
        }

        void setTextureRenderBounds(RENDERIZABLE &renderizable, const TEXTURE *texture)
        {
            if (!texture)
            {
                renderizable.clearRenderBounds();
                return;
            }

            const float halfWidth = static_cast<float>(texture->getWidth()) * 0.5f;
            const float halfHeight = static_cast<float>(texture->getHeight()) * 0.5f;
            renderizable.setRenderBounds(VEC3(-halfWidth, -halfHeight, 0.0f),
                                         VEC3(halfWidth, halfHeight, 0.0f),
                                         RENDER_BOUNDS_SOURCE::GEOMETRY);
        }
    }

    struct BACKGROUND::Impl
    {
        MESH_MBM *mesh;
        util::TYPE_MESH type;
        TEXTURE *texture;
        BUFFER_GL *buffer;
        uint32_t lastIndexAnimation;
        bool isFrontGround;

        Impl() noexcept
            : mesh(nullptr),
              type(util::TYPE_MESH_UNKNOWN),
              texture(nullptr),
              buffer(nullptr),
              lastIndexAnimation(0xffffffff),
              isFrontGround(false)
        {
        }
    };

    BACKGROUND::BACKGROUND(const SCENE *scene, const bool isBackGround3d)
        : RENDERIZABLE(scene->getIdScene(), TYPE_CLASS_BACKGROUND, isBackGround3d, false),
          impl(std::make_unique<Impl>())
    {
        this->isMajorScale      = true;
        this->howFar3d          = 800.0f;
        this->spaceXCharacter   = 0;
        this->spaceYCharacter   = 0;
        mbm::DEVICE* device     = mbm::DEVICE::getInstance();
        this->getPosition().z   = device->getOrderRender().getNextZOrderControl2dBackground();
        device->addRenderizable(this);
    }
    
    BACKGROUND::~BACKGROUND()
    {
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        device->removeRenderizable(this);
        this->release();
    }
    
    void BACKGROUND::release()
    {
        this->releaseAnimation();
        if (this->impl->buffer)
            delete this->impl->buffer;
        this->impl->buffer          = nullptr;
        this->impl->mesh            = nullptr;
        this->clearRenderBounds();
        this->setIndexAnimation(0);
        this->text.clear();
    }
    
    const char * BACKGROUND::getFileName()
    {
        switch (this->impl->type)
        {
            case util::TYPE_MESH_TEXTURE:
            {
                if (this->impl->texture)
                    return this->impl->texture->getFileNameTexture();
            }
            break;
            case util::TYPE_MESH_FONT:
            case util::TYPE_MESH_SPRITE:
            case util::TYPE_MESH_TILE_MAP:
            case util::TYPE_MESH_3D:
            {
                if (this->impl->mesh)
                    return this->impl->mesh->getFilenameMesh();
            }
            break;
            default: { return nullptr;
            }
        }
        return nullptr;
    }
    
    bool BACKGROUND::loadMesh(const char *fileNameMeshMbm) // sprite, mesh ou até mesmo font (para fonte utilize loadFont)
    {
        return this->load(fileNameMeshMbm);
    }
    
    bool BACKGROUND::loadFont(const char *fileNameMeshMbm, const char *newText) // font (para sprite, mesh utilize loadMesh)
    {
        if (this->load(fileNameMeshMbm) == false)
            return false;
        if (newText)
            this->text                = newText;
        std::string restoreFileName = "loadFont|";
        restoreFileName += fileNameMeshMbm;
        restoreFileName += "|";
        restoreFileName += newText ? newText : "(null)";
        this->setInternalFileName(restoreFileName);

        return true;
    }
    
    util::TYPE_MESH BACKGROUND::getType() const
    {
        return this->impl->type;
    }
    
    TEXTURE * BACKGROUND::getTexture() const
    {
        return this->impl->texture;
    }

    bool BACKGROUND::onRestoreDevice()
    {
        std::vector<std::string> result;
        util::split(result, this->getInternalFileName(), '|');
        if (result.size() <= 1)
            return false;
        if (result[0].compare("load") == 0 || result[0].compare("loadFont") == 0)
        {
			// TODO: check if this works correctly for not texture, checked only for texture
            if (result.size() < 2)
                return false;
            const bool               isFont = result[0].compare("loadFont") == 0;
            const char* fileName = result[1].c_str();
            std::vector<std::string> lsresult;
            util::split(lsresult, fileName, '.');
            if (lsresult.size() == 0)
                return false;
            //TODO: more types are needed here
            if ((lsresult[lsresult.size() - 1].compare("mbm") == 0) ||
                (lsresult[lsresult.size() - 1].compare("MBM") == 0))
            {
                this->impl->mesh = MESH_MANAGER::getInstance()->load(fileName, this);
                if (this->impl->mesh == nullptr)
                    return false;
                this->impl->type = this->impl->mesh->getTypeMesh();
                applyMeshRenderBounds(*this, this->impl->mesh);
            }
            else // Textura
            {
#if defined DEBUG
                PRINT_IF_DEBUG("Failed to restore [%s]", log_util::basename(this->getInternalFileName()));
#endif
                return false;
            }
            if (!this->setScale(this->isMajorScale))
                return false;
            // adicionamos as animações
            const uint32_t totalAnimations = this->impl->mesh->getTotalAnimations();
            for (uint32_t i = 0; i < totalAnimations; ++i)
            {
                util::INFO_ANIMATION::INFO_HEADER_ANIM* header = this->impl->mesh->getAnimationHeader(i);
                if (!this->populateAnimationFromHeader(this->impl->mesh, header->headerAnim, i))
                {
                    this->release();
                    PRINT_IF_DEBUG("error on add animation!!");
                    return false;
                }
            }
            // carregamos a TextureAnimationEffect legacy associada a esta animacao
            this->populateTextureAnimationEffectFromMesh(this->impl->mesh);
            if (isFont && this->text.size() == 0)
            {
                this->text = result[2];
            }
            if (ANIMATION *animation = this->getAnimation())
                animation->restartAnimation();
            this->updateAABB();
#if defined DEBUG
            PRINT_INFO_IF_DEBUG("background [%s] successfully restored", log_util::basename(fileName));
#endif
            // later the engine will fill in the animation state with onRestoreAnimationsState
            return true;
        }
        else if (result[0].compare("loadTexture") == 0)
        {
            if (result.size() != 3)
                return false;
            const char* fileName = result[1].c_str();
            const bool  alpha_color = result[2].compare("1") == 0;
            if (this->impl->buffer)
                delete this->impl->buffer;
            this->impl->buffer = nullptr;
            this->impl->texture = nullptr;
            this->clearRenderBounds();
#if defined DEBUG
            PRINT_INFO_IF_DEBUG("background [%s] successfully restored", log_util::basename(fileName));
#endif
            return this->loadTexture(fileName, alpha_color);
            // later the engine will fill in the animation state with onRestoreAnimationsState
        }
        return true;
    }
    
    bool BACKGROUND::loadTexture(const char *fileNameMeshMbm, const bool hasAlpha)
    {
        return this->load(fileNameMeshMbm, hasAlpha);
    }
    
    void BACKGROUND::setFrontGround(const bool enable)
    {
        this->impl->isFrontGround = enable;
        this->setScale(this->isMajorScale);
    }
    
    bool BACKGROUND::load(const char *fileName, const bool hasAlpha , const bool majorScale)
    {
        if (this->impl->mesh || this->impl->texture)
            return true;
        if (fileName == nullptr)
            return false;
        std::vector<std::string> lsresult;
        util::split(lsresult, fileName, '.');
        if (lsresult.size() == 0)
            return false;
        if ((lsresult[lsresult.size() - 1].compare("mbm") == 0) || 
            (lsresult[lsresult.size() - 1].compare("spt") == 0) ||
            (lsresult[lsresult.size() - 1].compare("msh") == 0))
        {
            this->impl->mesh = MESH_MANAGER::getInstance()->load(fileName, this);
            if (this->impl->mesh == nullptr)
                return false;
            this->impl->type = this->impl->mesh->getTypeMesh();
            applyMeshRenderBounds(*this, this->impl->mesh);
            if (!this->setScale(majorScale))
                return false;

            // adicionamos as animações
            const uint32_t totalAnimations = this->impl->mesh->getTotalAnimations();
            for (uint32_t i = 0; i < totalAnimations; ++i)
            {
                util::INFO_ANIMATION::INFO_HEADER_ANIM* header = this->impl->mesh->getAnimationHeader(i);
                if (!this->populateAnimationFromHeader(this->impl->mesh, header->headerAnim, i))
                {
                    this->release();
                    PRINT_IF_DEBUG("error on add animation!!");
                    return false;
                }
            }
            // carregamos a TextureAnimationEffect legacy associada a esta animacao
            this->populateTextureAnimationEffectFromMesh(this->impl->mesh);
            this->restartAnimation();
            std::string restoreFileName = "load|";
            restoreFileName += fileName;
            this->setInternalFileName(restoreFileName);
            this->updateAABB();
            return true;
        }
        else // Textura
        {
            if (this->impl->buffer)
                delete this->impl->buffer;
            this->impl->buffer            = nullptr;
            int                indexStart = 0;
            int                indexCount = 6;
            VEC3            _position[4];
            VEC2            uv[4];
            unsigned short int index[6] = {0, 1, 2, 2, 1, 3};
            this->impl->texture         = TEXTURE_MANAGER::getInstance()->load(fileName, hasAlpha);
            if (this->impl->texture == nullptr)
                return false;
            this->impl->buffer = new BUFFER_GL();
            mbm::fillVertexQuadTexture(_position, uv, static_cast<float>(this->impl->texture->getWidth()),
                                     static_cast<float>(this->impl->texture->getHeight()));
            this->bound.halfDim.x = static_cast<float>(this->impl->texture->getWidth()) * 0.5f;
            this->bound.halfDim.y = static_cast<float>(this->impl->texture->getHeight()) * 0.5f;
            const bool ret = this->impl->buffer->loadBuffer(_position, nullptr, uv, 4, index, 1, &indexStart, &indexCount,nullptr);
            if (ret == false)
                return false;
            setTextureRenderBounds(*this, this->impl->texture);
			this->addAnimation();
            this->impl->buffer->setTextureByStage(this->impl->texture, 0, 0);
            bool useAlpha  = this->impl->texture ? (this->impl->texture->hasAlphaChannel() ? 1 : 0) : 0;
            this->impl->type = util::TYPE_MESH_TEXTURE;
            std::string restoreFileName = "loadTexture|";
            restoreFileName += fileName;
            if (useAlpha)
                restoreFileName += "|1";
            else
                restoreFileName += "|0";
            this->setInternalFileName(restoreFileName);

            this->restartAnimation();
            this->updateAABB();
            return true;
        }
    }

    void BACKGROUND::loadAsync(const char *fileName, const bool hasAlpha, const bool majorScale, std::function<void(bool success)> callback)
    {
        if (this->impl->mesh || this->impl->texture)
        {
            if (callback)
                callback(true);
            return;
        }
        if (fileName == nullptr)
        {
            if (callback)
                callback(false);
            return;
        }
        std::vector<std::string> lsresult;
        util::split(lsresult, fileName, '.');
        if (lsresult.size() == 0)
        {
            if (callback)
                callback(false);
            return;
        }
        if ((lsresult[lsresult.size() - 1].compare("mbm") == 0) ||
            (lsresult[lsresult.size() - 1].compare("spt") == 0) ||
            (lsresult[lsresult.size() - 1].compare("msh") == 0))
        {
            const std::string fileNameCopy(fileName);
            MESH_MANAGER::getInstance()->loadAsync(fileName, [this, fileNameCopy, majorScale, callback](MESH_MBM *mesh, bool ok)
            {
                if (!RENDERIZABLE::isAlive(this))
                {
                    if (callback)
                        callback(false);
                    return;
                }
                if (!ok || !mesh)
                {
                    if (callback)
                        callback(false);
                    return;
                }
                this->impl->mesh = mesh;
                this->impl->type = this->impl->mesh->getTypeMesh();
                applyMeshRenderBounds(*this, this->impl->mesh);
                if (!this->setScale(majorScale))
                {
                    if (callback)
                        callback(false);
                    return;
                }
                const uint32_t totalAnimations = this->impl->mesh->getTotalAnimations();
                for (uint32_t i = 0; i < totalAnimations; ++i)
                {
                    util::INFO_ANIMATION::INFO_HEADER_ANIM* header = this->impl->mesh->getAnimationHeader(i);
                    if (!this->populateAnimationFromHeader(this->impl->mesh, header->headerAnim, i))
                    {
                        this->release();
                        PRINT_IF_DEBUG("error on add animation!!");
                        if (callback)
                            callback(false);
                        return;
                    }
                }
                this->populateTextureAnimationEffectFromMesh(this->impl->mesh);
                this->restartAnimation();
                std::string restoreFileName = "load|";
                restoreFileName += fileNameCopy;
                this->setInternalFileName(restoreFileName);
                this->updateAABB();
                if (callback)
                    callback(true);
            });
            return;
        }
        // Texture path: no async loading primitive exists for TEXTURE_MANAGER anywhere in the
        // engine, so this branch stays synchronous - same work as load(), just reached through this
        // callback-shaped API for a uniform call site.
        if (this->impl->buffer)
            delete this->impl->buffer;
        this->impl->buffer            = nullptr;
        int                indexStart = 0;
        int                indexCount = 6;
        VEC3            _position[4];
        VEC2            uv[4];
        unsigned short int index[6] = {0, 1, 2, 2, 1, 3};
        this->impl->texture         = TEXTURE_MANAGER::getInstance()->load(fileName, hasAlpha);
        if (this->impl->texture == nullptr)
        {
            if (callback)
                callback(false);
            return;
        }
        this->impl->buffer = new BUFFER_GL();
        mbm::fillVertexQuadTexture(_position, uv, static_cast<float>(this->impl->texture->getWidth()),
                                 static_cast<float>(this->impl->texture->getHeight()));
        this->bound.halfDim.x = static_cast<float>(this->impl->texture->getWidth()) * 0.5f;
        this->bound.halfDim.y = static_cast<float>(this->impl->texture->getHeight()) * 0.5f;
        const bool ret = this->impl->buffer->loadBuffer(_position, nullptr, uv, 4, index, 1, &indexStart, &indexCount,nullptr);
        if (ret == false)
        {
            if (callback)
                callback(false);
            return;
        }
        setTextureRenderBounds(*this, this->impl->texture);
        this->addAnimation();
        this->impl->buffer->setTextureByStage(this->impl->texture, 0, 0);
        bool useAlpha  = this->impl->texture ? (this->impl->texture->hasAlphaChannel() ? 1 : 0) : 0;
        this->impl->type = util::TYPE_MESH_TEXTURE;
        std::string restoreFileName = "loadTexture|";
        restoreFileName += fileName;
        if (useAlpha)
            restoreFileName += "|1";
        else
            restoreFileName += "|0";
        this->setInternalFileName(restoreFileName);

        this->restartAnimation();
        this->updateAABB();
        if (callback)
            callback(true);
    }
    
    bool BACKGROUND::setTexture(const MESH_MBM *_mesh,const char *fileNametexture, const unsigned int stage, const bool hasAlpha)
    {
        if (this->impl->type == util::TYPE_MESH_TEXTURE)
        {
            if (stage == 0)
            {
                mbm::TEXTURE *newTex = mbm::TEXTURE_MANAGER::getInstance()->load(fileNametexture, hasAlpha);
                if (newTex)
                {
                    this->impl->texture = newTex;
                    if (this->impl->buffer)
                        this->impl->buffer->setTextureByStage(newTex, stage, 0);
                    return true;
                }
            }
            else
            {
                return ANIMATION_MANAGER::setTexture(_mesh, fileNametexture, stage, hasAlpha);//TODO check this
            }
        }
        else if (_mesh)
        {
            return ANIMATION_MANAGER::setTexture(_mesh, fileNametexture, stage, hasAlpha);//TODO check this
        }
        return false;
    }
    
    float BACKGROUND::getValueFromMinMaxValue(const float min, const float max, const float value_0_100_percent)
    {
        const float interval = max - min;
        return ((interval * value_0_100_percent) + min);
    }
    
    bool BACKGROUND::isOnFrustum()
    {
        if (this->impl->type == util::TYPE_MESH_UNKNOWN)
            return false;
        const uint32_t indexAnimation = this->getIndexAnimation();
        if (this->impl->lastIndexAnimation != indexAnimation)
        {
            if (!this->setScale(this->isMajorScale))
                return false;
        }
        if (indexAnimation >= this->getTotalAnimation())
            return false;
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        const float w = device->getScaleBackBufferWidth() * 0.5f;
        const float h = device->getScaleBackBufferHeight() * 0.5f;
        VEC3 &position = this->getPosition();
        if (this->is3DObject())
        {
            if (this->impl->isFrontGround)
                device->transformeScreen2dToWorld3d_scaled(w, h, &position, 60);
            else
                device->transformeScreen2dToWorld3d_scaled(w, h, &position, this->howFar3d);
        }
        else
        {
            position.x = w;
            position.y = h;
            device->transformeScreen2dToWorld2d_scaled(position.x, position.y, position);
        }
        if (this->isRender2TextureEnabled())
            return false;
        return true; // always renderize
    }
    
    bool BACKGROUND::render()
    {
        if (this->isAlwaysRenderizeEnabled())
        {
            if (this->isOnFrustum() == false)
                return false;
        }
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        ANIMATION *animation = this->getAnimation();
        if (animation)
            animation->updateAnimation(device->delta, this, this->getOnEndAnimation(), this->getOnEndFx());
        else
            return false;
        const CAMERA &camera = device->getCamera();
        FX &fx = animation->getFx();
        VEC3 &position = this->getPosition();
        VEC3 &angle = this->getAngle();
        VEC3 &scale = this->getScale();
        const bool is3dObject = this->is3DObject();
        switch (this->impl->type)
        {
            case util::TYPE_MESH_TEXTURE:
            {
                if (is3dObject)
                {
                    device->setBillboard(&SHADER::modelView, &position, &scale);
                    SHADER::updateMvpAndLightMatrices(camera.matrixView, camera.matrixPerspective);
                }
                else
                {
                    const VEC3 positionWorld(position.x, position.y, position.z);
                    MatrixTranslationRotationScale(&SHADER::modelView, &positionWorld, &angle, &scale);
                    SHADER::updateMvpAndLightMatrices(camera.matrixView2d, camera.matrixPerspective2d);
                }
                this->setBlendState(animation->getBlendState());
                fx.shader.update(); // glUseProgram
                fx.setBlendOp();
                fx.bindTextureAnimationEffect(this->impl->buffer);
                if (!fx.shader.render(this->impl->buffer))
                    return false;
                return true;
            }
            case util::TYPE_MESH_TILE_MAP:
            {
                //TODO
                return false;
            }
            break;
            case util::TYPE_MESH_SPRITE:
            {
                if (is3dObject)
                {
                    device->setBillboard(&SHADER::modelView, &position, &scale);
                    SHADER::updateMvpAndLightMatrices(camera.matrixView, camera.matrixPerspective);
                }
                else
                {
                    MatrixTranslationRotationScale(&SHADER::modelView, &position, &angle, &scale);
                    SHADER::updateMvpAndLightMatrices(camera.matrixView2d, camera.matrixPerspective2d);
                }
                this->setBlendState(animation->getBlendState());
                fx.shader.update(); // glUseProgram
                fx.setBlendOp();
                BUFFER_MESH *frameBuffer = this->impl->mesh->getBuffer(static_cast<unsigned int>(animation->getIndexCurrentFrame()));
                fx.bindTextureAnimationEffect(frameBuffer ? frameBuffer->getRenderBuffer() : nullptr);
                if (!this->impl->mesh->render(static_cast<unsigned int>(animation->getIndexCurrentFrame()), &fx.shader,
                                              this))
                    return false;
                return true;
            }
            case util::TYPE_MESH_3D:
            {
                if (is3dObject)
                {
                    device->setBillboard(&SHADER::modelView, &position, &scale);
                    SHADER::updateMvpAndLightMatrices(camera.matrixView, camera.matrixPerspective);
                }
                else
                {
                    MatrixTranslationRotationScale(&SHADER::modelView, &position, &angle, &scale);
                    SHADER::updateMvpAndLightMatrices(camera.matrixView2d, camera.matrixPerspective2d);
                }
                this->setBlendState(animation->getBlendState());
                fx.shader.update(); // glUseProgram
                fx.setBlendOp();
                BUFFER_MESH *frameBuffer = this->impl->mesh->getBuffer(static_cast<unsigned int>(animation->getIndexCurrentFrame()));
                fx.bindTextureAnimationEffect(frameBuffer ? frameBuffer->getRenderBuffer() : nullptr);
                if (!this->impl->mesh->render(static_cast<unsigned int>(animation->getIndexCurrentFrame()), &fx.shader,
                                              this))
                    return false;
                return true;
            }
            case util::TYPE_MESH_FONT:
            {
                const std::string  textDraw(this->text);
                const auto s = static_cast<unsigned int>(textDraw.size());
                static VEC3     posTemp2d(0, 0, 0);

                if (is3dObject)
                    device->setBillboard(&SHADER::modelView, &posTemp2d, &scale);
                else
                    MatrixTranslationRotationScale(&SHADER::modelView, &posTemp2d, &angle, &scale);
                this->setBlendState(animation->getBlendState());
                float curWidthLetter = 0;
                const INFO_BOUND_FONT * infoFont = this->impl->mesh->getInfoFont();
                if(infoFont == nullptr)
                    return false;
                for (unsigned int i = 0; i < s; ++i)
                {
                    auto index = static_cast<unsigned char>(textDraw[i]);
                    switch (index)
                    {
                        case 194: // UTF8 - Without BOM
                        {
                            if ((i + 1) < s)
                            {
                                i++;
                                index = static_cast<unsigned char>(textDraw[i]);
                                index = TEXT_DRAW::withoutBOM2Map(index, 194);
                            }
                        }
                        break;
                        case 195: // UTF8 - Without BOM
                        {
                            if ((i + 1) < s)
                            {
                                i++;
                                index = static_cast<unsigned char>(textDraw[i]);
                                index = TEXT_DRAW::withoutBOM2Map(index, 195);
                            }
                        }
                        break;
                        default: {
                        }
                        break;
                    }
                    switch (index)
                    {
                        case '\n':
                        {
                            SHADER::modelView._41 = posTemp2d.x - (curWidthLetter * 0.5f);
                            SHADER::modelView._42 += static_cast<float>(infoFont->heightLetter + this->spaceYCharacter); // * 0.5f;
                        }
                        break;
                        case '\t': { SHADER::modelView._41 += (curWidthLetter * 8);
                        }
                        break;
                        default:
                        {
                            util::DETAIL_LETTER *detail = infoFont->letter[index].detail;
                            if (detail) // existe esta letra nesta fonte?
                            {
                                BUFFER_MESH *frame = this->impl->mesh->getBuffer(detail->indexFrame);
                                if (frame)
                                {
                                    curWidthLetter = static_cast<float>(detail->widthLetter) * 0.5f;
                                    SHADER::modelView._41 += curWidthLetter;
                                    if (is3dObject)
                                        SHADER::updateMvpAndLightMatrices(camera.matrixView, camera.matrixPerspective);
                                    else
                                        SHADER::updateMvpAndLightMatrices(camera.matrixView2d, camera.matrixPerspective2d);
                                    fx.shader.update(); // glUseProgram
                                    fx.setBlendOp();
                                    BUFFER_MESH *frameBuffer = this->impl->mesh->getBuffer(static_cast<unsigned int>(detail->indexFrame));
                                    fx.bindTextureAnimationEffect(frameBuffer ? frameBuffer->getRenderBuffer() : nullptr);
                                    if (!this->impl->mesh->render(static_cast<unsigned int>(detail->indexFrame),
                                                                  &fx.shader, this))
                                        return false;
                                }
                            }
                            SHADER::modelView._41 += curWidthLetter + this->spaceXCharacter;
                        }
                    }
                }
                return true;
            }
            case util::TYPE_MESH_USER:
            case util::TYPE_MESH_UNKNOWN: return false;
            default: { return false;
            }
        }
    }
    
    bool BACKGROUND::setScale(const bool majorScale)
    {
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        switch (this->impl->type)
        {
            // Aqui buscamos preencher baseado no maior bounding box que representa o objeto como todo.
            // Isso porque sempre vamos renderizar o objeto então só precisamos de sua maior dimensão como todo (um simple
            // cubo, esfera ou circulo... nada mais)
            // Então o bounding do objeto que sera utiliado como backGround deve ser do tamanho exato do objeto ou maior
            // sempre.
            
            case util::TYPE_MESH_3D:
            {
                if (this->impl->mesh == nullptr)
                    return false;
                if (!updateBackgroundMeshBounds(this->bound, this->impl->mesh))
                    return false;
            }
            break;
            
            case util::TYPE_MESH_FONT:
            {
                if (this->impl->mesh == nullptr)
                    return false;
                const INFO_BOUND_FONT* infoFont = this->impl->mesh->getInfoFont();
                if(infoFont == nullptr)
                    return false;
                for (auto & i : infoFont->letter)
                {
                    // encontramos a maior letra
                    util::DETAIL_LETTER *detail = i.detail;
                    if (detail)
                    {
                        if (static_cast<float>(detail->widthLetter) > this->bound.halfDim.x)
                            this->bound.halfDim.x = static_cast<float>(detail->widthLetter);
                        if (static_cast<float>(detail->heightLetter) > this->bound.halfDim.y)
                            this->bound.halfDim.y = static_cast<float>(detail->heightLetter);
                    }
                }
                this->bound.halfDim.z = 0.5f;
                this->bound.halfDim.x *= 0.5f;
                this->bound.halfDim.y *= 0.5f;
                this->spaceXCharacter = infoFont->spaceXCharacter;
                this->spaceYCharacter = infoFont->spaceYCharacter;
            }
            break;
            
            case util::TYPE_MESH_USER: { return false;}
            case util::TYPE_MESH_TILE_MAP:
            {
                //TODO
                return false;
            }
            break;
            case util::TYPE_MESH_SPRITE:
            {
                if (this->impl->mesh == nullptr)
                    return false;
                if (!updateBackgroundMeshBounds(this->bound, this->impl->mesh))
                    return false;
                unsigned int index = 0;
                // this->bound.halfDim.z    =   1.0f;
                // if(this->getIndexAnimation() < this->mesh->infoSprite.lsBounding.size())
                //  index = this->getIndexAnimation();
                // if(index < this->mesh->infoSprite.lsBounding.size())
                //{
                //  deprecated_mbm::BOUNDING_SPRITE* bounding = this->mesh->infoSprite.lsBounding[index];
                //  for(unsigned int i=0,s = bounding->lsSubset.size(); i< s; ++i)
                //  {
                //      deprecated_mbm::BOUNDING_SUBSET_SPRITE* sub =  bounding->lsSubset[i];
                //      switch(sub->typeFrame)
                //      {
                //          case deprecated_mbm::FRAME_RECTANGLE://Temos uma informação indicando a largura e altura do
                // sprite
                //          {
                //              const float x   =   sub->infoColision[0].x * 0.5f;
                //              if(x > this->bound.halfDim.x)
                //                  this->bound.halfDim.x   =   x;
                //              const float y   =   sub->infoColision[0].y * 0.5f;
                //              if(y > this->bound.halfDim.y)
                //                  this->bound.halfDim.y   =   y;
                //          }
                //          break;
                //          case deprecated_mbm::FRAME_CIRCLE://Temos uma informação indicando o raio do circulo
                //          {
                //              const float ray = sub->infoColision[0].x ;
                //              if(ray > this->bound.halfDim.x)
                //                  this->bound.halfDim.x   =   ray;
                //              if(ray > this->bound.halfDim.y)
                //                  this->bound.halfDim.y   =   ray;
                //
                //          }
                //          break;
                //          case deprecated_mbm::FRAME_TRIANGLE://Temos 3 pontos de informação indicando o triangulo.
                // porem
                // informamos o bounding que é menos calculo e mais preciso
                //          {
                //              const float x   =   sub->infoColision[sub->sizeInfoColision].x * 0.5f;
                //              const float y   =   sub->infoColision[sub->sizeInfoColision].y * 0.5f;
                //              if(x > this->bound.halfDim.x)
                //                  this->bound.halfDim.x   =   x;
                //              if(y > this->bound.halfDim.y)
                //                  this->bound.halfDim.y   =   y;
                //          }
                //          break;
                //          case deprecated_mbm::FRAME_POLYGON://Temos informações para cada coordenadas do poligono porem
                // o
                // ultimo indice no array indica a largura e altura do bounding.
                //          {
                //              const float x   =   sub->infoColision[sub->sizeInfoColision].x * 0.5f;
                //              const float y   =   sub->infoColision[sub->sizeInfoColision].y * 0.5f;
                //              if(x > this->bound.halfDim.x)
                //                  this->bound.halfDim.x   =   x;
                //              if(y > this->bound.halfDim.y)
                //                  this->bound.halfDim.y   =   y;
                //          }
                //          break;
                //      }
                //  }
                //}
                this->setIndexAnimation(index);
            }
            break;
            
            case util::TYPE_MESH_TEXTURE:
            {
                if (this->impl->texture == nullptr)
                    return false;
                this->bound.halfDim.x = static_cast<float>(this->impl->texture->getWidth()) * 0.5f;
                this->bound.halfDim.y = static_cast<float>(this->impl->texture->getHeight()) * 0.5f;
            }
            break;
            case util::TYPE_MESH_UNKNOWN: { return false;}
            default: { return false;}
                
        }
        this->impl->lastIndexAnimation = this->getIndexAnimation();
        VEC3 &scale = this->getScale();
        if (this->is3DObject())
        {
            VEC3 dimNear, dimFar;
            device->getDimFromFrustum(&dimNear, &dimFar);

            const float percX = (this->impl->isFrontGround ? dimNear.x : dimFar.x) / (this->bound.halfDim.x * 2.0f);
            const float percY = (this->impl->isFrontGround ? dimNear.y : dimFar.y) / (this->bound.halfDim.y * 2.0f);
            if (majorScale)
            {
                if (percX >= percY)
                {
                    scale.x = percX;
                    scale.y = percX; //-V537
                }
                else
                {
                    scale.x = percY; //-V537
                    scale.y = percY;
                }
            }
            else
            {
                if (percX <= percY)
                {
                    scale.x = percX;
                    scale.y = percX; //-V537
                }
                else
                {
                    scale.x = percY; //-V537
                    scale.y = percY;
                }
            }
        }
        else
        {
            const float w     = device->getScaleBackBufferWidth();
            const float h     = device->getScaleBackBufferHeight();
            const float percX = w / (this->bound.halfDim.x * 2.0f);
            const float percY = h / (this->bound.halfDim.y * 2.0f);
            if (majorScale)
            {
                if (percX >= percY)
                {
                    scale.x = percX;
                    scale.y = percX; //-V537
                }
                else
                {
                    scale.x = percY; //-V537
                    scale.y = percY;
                }
            }
            else
            {
                if (percX <= percY)
                {
                    scale.x = percX;
                    scale.y = percX; //-V537
                }
                else
                {
                    scale.x = percY; //-V537
                    scale.y = percY;
                }
            }
        }
        this->isMajorScale = majorScale;
        return true;
    }
    
    FVF_PROVIDE_BY_ENGINE BACKGROUND::getFvfFromBuffer() const noexcept
    {
        return (this->impl->buffer && this->impl->buffer->isLoadedBuffer()) ? this->impl->buffer->fvf : FVF_PROVIDE_BY_ENGINE::FVF_NONE;
    }

    const mbm::PHYSICS_COLLIDERS * BACKGROUND::getPhysicsColliders() const
    {
        if (this->impl->mesh)
            return &this->impl->mesh->getPhysicsColliders();
        return nullptr;
    }
    
    const MESH_MBM * BACKGROUND::getMesh() const 
    {
        if (this->impl->type == util::TYPE_MESH_TEXTURE)
            return nullptr;
        return this->impl->mesh;
    }

    FX*  BACKGROUND::getFx()const
    {
        auto * anim = getAnimation();
        if (anim)
            return &anim->getFx();
        return nullptr;
    }

    ANIMATION_MANAGER*  BACKGROUND::getAnimationManager()
    {
        return this;
    }
    
    bool BACKGROUND::isLoaded() const 
    {
        return this->impl->mesh != nullptr || this->impl->texture != nullptr;
    }

};
