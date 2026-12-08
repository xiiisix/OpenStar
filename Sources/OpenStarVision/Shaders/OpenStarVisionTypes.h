#ifndef OPENSTAR_VISION_TYPES_H
#define OPENSTAR_VISION_TYPES_H

#include <metal_stdlib>
using namespace metal;

struct OpenStarVisionVertexOut {
    float4 position [[position]];
    float2 uv;
};

// 48 bytes
struct ShapeMaskUniforms {
    float2 center;
    float2 scale;
    uint32_t shapeKind;
    float rotationRadians;
    float feather;
    float expansion;
    float paramA;
    float paramB;
    float aspectRatio;
    uint32_t inverted;
};

// 48 bytes
struct MaskRefineUniforms {
    float4 neonOutlineColor;
    float2 texelSize;
    float choke;
    float feather;
    float neonOutlineWidth;
    float neonOutlineGlowRadius;
    uint32_t inverted;
    uint32_t neonOutlineEnabled;
};

// 16 bytes
struct MaskCombineUniforms {
    uint32_t mode;
    float opacity;
    uint32_t isFirstMask;
    float _pad0;
};

// 16 bytes
struct MaskApplyUniforms {
    float neonIntensity;
    uint32_t hasNeonOverlay;
    float _pad0;
    float _pad1;
};

// 16 bytes
struct TrackMatteUniforms {
    uint32_t mode;
    float _pad0;
    float _pad1;
    float _pad2;
};

#endif // OPENSTAR_VISION_TYPES_H
