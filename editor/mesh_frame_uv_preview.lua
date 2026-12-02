--[[
-------------------------------------------------------------------------------------------------------------------------|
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
|------------------------------------------------------------------------------------------------------------------------|

   Mesh Frame Editor realtime UV preview shader.

]]--

local M = {}

M.NAME = 'mesh_frame_uv_preview.ps'

local function shaderCode()
    if mbm.get('USE_METAL') then
        return [=[
fragment float4 frag_main(VOut in [[stage_in]],
    texture2d<float> TextureDiffuse [[texture(0)]],
    sampler samp [[sampler(0)]],
    constant float* f [[buffer(2)]])
{
    float2 uv = in.uv;
    uv = float2(uv.x * f[0] + uv.y * f[1] + f[4],
                uv.x * f[2] + uv.y * f[3] + f[5]);
    return TextureDiffuse.sample(samp, uv);
}
]=]
    end
    if mbm.get('USE_DIRECTX11') then
        return [[
Texture2D TextureDiffuse : register(t0);
SamplerState DiffuseSampler : register(s0);
cbuffer UvPreviewValues : register(b0)
{
    float4 uvMatrix;
    float2 uvTranslation;
};
float4 main(float2 texCoord : TEXCOORD0) : SV_TARGET
{
    float2 uv = texCoord;
    uv = float2(uv.x * uvMatrix.x + uv.y * uvMatrix.y + uvTranslation.x,
                uv.x * uvMatrix.z + uv.y * uvMatrix.w + uvTranslation.y);
    return TextureDiffuse.Sample(DiffuseSampler, uv);
}
]]
    end
    if mbm.get('USE_DIRECTX9') then
        return [[
sampler2D TextureDiffuse : register(s0);
float4 uvMatrix;
float2 uvTranslation;
float4 main(float2 texCoord : TEXCOORD0) : COLOR0
{
    float2 uv = texCoord;
    uv = float2(uv.x * uvMatrix.x + uv.y * uvMatrix.y + uvTranslation.x,
                uv.x * uvMatrix.z + uv.y * uvMatrix.w + uvTranslation.y);
    return tex2D(TextureDiffuse, uv);
}
]]
    end
    return [[
precision mediump float;
uniform sampler2D TextureDiffuse;
uniform vec4 uvMatrix;
uniform vec2 uvTranslation;
varying vec2 vTexCoord;
void main()
{
    vec2 uv = vTexCoord;
    uv = vec2(uv.x * uvMatrix.x + uv.y * uvMatrix.y + uvTranslation.x,
              uv.x * uvMatrix.z + uv.y * uvMatrix.w + uvTranslation.y);
    gl_FragColor = texture2D(TextureDiffuse, uv);
}
]]
end

function M.ensure(dpCall)
    if mbm.existShader(M.NAME) then return true end
    local ok, result = dpCall(function()
        return mbm.addShader({
            name = M.NAME,
            code = shaderCode(),
            var = {
                uvMatrix = {1, 0, 0, 1}, uvTranslation = {0, 0},
            },
            min = {
                uvMatrix = {-100, -100, -100, -100}, uvTranslation = {-100, -100},
            },
            max = {
                uvMatrix = {100, 100, 100, 100}, uvTranslation = {100, 100},
            },
        })
    end)
    return ok and result ~= false
end

local function values(options)
    local matrix = options.matrix or {}
    return {
        a11 = matrix.a11 or 1,
        a12 = matrix.a12 or 0,
        a21 = matrix.a21 or 0,
        a22 = matrix.a22 or 1,
        b1 = matrix.b1 or 0,
        b2 = matrix.b2 or 0,
    }
end

function M.set(shader, options, dpCall)
    local value = values(options or {})
    local ok, uploaded = dpCall(function()
        local matrixOk = shader:setPSall('uvMatrix', value.a11, value.a12, value.a21, value.a22)
        local translationOk = shader:setPSall('uvTranslation', value.b1, value.b2)
        return matrixOk ~= false and translationOk ~= false
    end)
    if ok and uploaded ~= true then
        print('[mesh_frame_editor] UV preview uniform upload returned false')
    end
    return ok and uploaded == true
end

function M.load(object, options, dpCall)
    if not M.ensure(dpCall) then
        print('[mesh_frame_editor] UV preview shader is not registered')
        return nil
    end
    local okShader, shader = dpCall(function() return object:getShader() end)
    if not okShader or not shader then
        print('[mesh_frame_editor] UV preview could not get the mesh shader')
        return nil
    end
    local okLoad, loaded = dpCall(function() return shader:load(M.NAME, nil) end)
    if not okLoad or loaded == false then
        print('[mesh_frame_editor] UV preview shader load returned false')
        return nil
    end
    if not M.set(shader, options, dpCall) then
        print('[mesh_frame_editor] UV preview uniform upload failed')
        return nil
    end
    return shader
end

function M.clear(object, dpCall)
    local okShader, shader = dpCall(function() return object:getShader() end)
    if not okShader or not shader then return false end
    local okLoad, loaded = dpCall(function() return shader:load(nil, nil) end)
    return okLoad and loaded ~= false
end

return M
