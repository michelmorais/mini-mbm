/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to    |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------*/

#ifndef MBM_MESH_TRANSITION_INFO_H
#define MBM_MESH_TRANSITION_INFO_H

#include <core_mbm/core-exports.h>

namespace mbm
{
    // Non-owning view of the optional runtime transition descriptor stored in MSH V11 section 52.
    // Input strings are copied by MESH_MBM_DEBUG::setMorphTransitionInfo. Getter string pointers
    // remain valid until the descriptor is changed, the mesh is reloaded, or the mesh is destroyed.
    struct MESH_MORPH_TRANSITION_INFO
    {
        bool pairedMeshMode = false;
        const char *name = nullptr;
        const char *forwardCarrierPath = nullptr;
        const char *reverseCarrierPath = nullptr;
        const char *destinationPath = nullptr;
        const char *forwardTargetName = nullptr;
        const char *reverseTargetName = nullptr;
        const char *forwardTextureAtlasPath = nullptr;
        const char *reverseTextureAtlasPath = nullptr;
        const char *sourceAnimationName = nullptr;
        const char *destinationAnimationName = nullptr;
        float crossoverProgress = 0.5f;
        float defaultDuration = 2.0f;
        float sourceHandoffTime = 0.0f;
        float destinationStartTime = 0.0f;
    };
}

#endif
