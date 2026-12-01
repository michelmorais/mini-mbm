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
    if (f[5] > 0.5f) uv.x = 1.0f - uv.x;
    if (f[6] > 0.5f) uv.y = 1.0f - uv.y;
    uv = (uv - float2(0.5f)) * float2(f[0], f[1]) + float2(0.5f);
    float c = cos(f[4]);
    float s = sin(f[4]);
    float2 centered = uv - float2(0.5f);
    uv = float2(centered.x * c - centered.y * s,
                centered.x * s + centered.y * c) + float2(0.5f);
    uv += float2(f[2], f[3]);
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
    float2 uvScale;
    float2 uvOffset;
    float uvRotation;
    float2 uvFlip;
};
float4 main(float2 texCoord : TEXCOORD0) : SV_TARGET
{
    float2 uv = texCoord;
    if (uvFlip.x > 0.5) uv.x = 1.0 - uv.x;
    if (uvFlip.y > 0.5) uv.y = 1.0 - uv.y;
    uv = (uv - float2(0.5, 0.5)) * uvScale + float2(0.5, 0.5);
    float c = cos(uvRotation);
    float s = sin(uvRotation);
    float2 centered = uv - float2(0.5, 0.5);
    uv = float2(centered.x * c - centered.y * s,
                centered.x * s + centered.y * c) + float2(0.5, 0.5);
    uv += uvOffset;
    return TextureDiffuse.Sample(DiffuseSampler, uv);
}
]]
    end
    if mbm.get('USE_DIRECTX9') then
        return [[
sampler2D TextureDiffuse : register(s0);
float2 uvScale;
float2 uvOffset;
float uvRotation;
float2 uvFlip;
float4 main(float2 texCoord : TEXCOORD0) : COLOR0
{
    float2 uv = texCoord;
    if (uvFlip.x > 0.5) uv.x = 1.0 - uv.x;
    if (uvFlip.y > 0.5) uv.y = 1.0 - uv.y;
    uv = (uv - float2(0.5, 0.5)) * uvScale + float2(0.5, 0.5);
    float c = cos(uvRotation);
    float s = sin(uvRotation);
    float2 centered = uv - float2(0.5, 0.5);
    uv = float2(centered.x * c - centered.y * s,
                centered.x * s + centered.y * c) + float2(0.5, 0.5);
    uv += uvOffset;
    return tex2D(TextureDiffuse, uv);
}
]]
    end
    return [[
precision mediump float;
uniform sampler2D TextureDiffuse;
uniform vec2 uvScale;
uniform vec2 uvOffset;
uniform float uvRotation;
uniform vec2 uvFlip;
varying vec2 vTexCoord;
void main()
{
    vec2 uv = vTexCoord;
    if (uvFlip.x > 0.5) uv.x = 1.0 - uv.x;
    if (uvFlip.y > 0.5) uv.y = 1.0 - uv.y;
    uv = (uv - vec2(0.5)) * uvScale + vec2(0.5);
    float c = cos(uvRotation);
    float s = sin(uvRotation);
    vec2 centered = uv - vec2(0.5);
    uv = vec2(centered.x * c - centered.y * s,
              centered.x * s + centered.y * c) + vec2(0.5);
    uv += uvOffset;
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
                uvScale = {1, 1}, uvOffset = {0, 0}, uvRotation = {0}, uvFlip = {0, 0},
            },
            min = {
                uvScale = {0.001, 0.001}, uvOffset = {-100, -100}, uvRotation = {-math.pi * 2},
                uvFlip = {0, 0},
            },
            max = {
                uvScale = {100, 100}, uvOffset = {100, 100}, uvRotation = {math.pi * 2},
                uvFlip = {1, 1},
            },
        })
    end)
    return ok and result ~= false
end

local function values(options)
    return {
        scaleU = options.scaleU or 1,
        scaleV = options.scaleV or 1,
        offsetU = options.offsetU or 0,
        offsetV = options.offsetV or 0,
        rotation = math.rad(options.rotation or 0),
        flipU = options.flipU and 1 or 0,
        flipV = options.flipV and 1 or 0,
    }
end

function M.set(shader, options, dpCall)
    local value = values(options or {})
    local ok = dpCall(function()
        shader:setPSall('uvScale', value.scaleU, value.scaleV)
        shader:setPSall('uvOffset', value.offsetU, value.offsetV)
        shader:setPSall('uvRotation', value.rotation)
        shader:setPSall('uvFlip', value.flipU, value.flipV)
        return true
    end)
    return ok == true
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
