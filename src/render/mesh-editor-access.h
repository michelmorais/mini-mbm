/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2004-2017 by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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

#ifndef MBM_MESH_EDITOR_ACCESS_H
#define MBM_MESH_EDITOR_ACCESS_H

#include <cstdint>
#include <core_mbm/core-exports.h>

namespace mbm
{
class MESH;
struct SKELETAL_KEY_INFO;

// Internal editor bridge. Not part of the public render API.
class MESH_EDITOR_ACCESS
{
  public:
    // A null path releases the current asset, including its private buffers.
    API_IMPL static bool loadPreview(MESH &mesh, const char *fileName);
    // Loads only one zero-based frame/subset as a static preview. The source asset remains
    // authoritative and retains its animation payload outside this renderable.
    API_IMPL static bool loadPreview(MESH &mesh, const char *fileName,
                                     uint32_t frameIndex, uint32_t subsetIndex);
    // Temporarily adds one skeletal clip to the current runtime preview asset. A later call
    // replaces that clip; clear restores the animation collection that was present on load.
    API_IMPL static bool setSkeletalAnimationPreview(MESH &mesh, const char *name, float duration,
                                                     bool loop, const uint64_t *boneIds,
                                                     const uint8_t *channelMasks,
                                                     const SKELETAL_KEY_INFO *keys,
                                                     uint32_t keyCount);
    API_IMPL static bool clearSkeletalAnimationPreview(MESH &mesh);
    // Keeps the current preview clip as part of this runtime preview asset until it is reloaded.
    API_IMPL static bool commitSkeletalAnimationPreview(MESH &mesh);
};
}

#endif
