#ifndef OPENSTAR_MOTION_TYPES_H
#define OPENSTAR_MOTION_TYPES_H

#include <metal_stdlib>
using namespace metal;

struct OpenStarMotionVertexOut {
    float4 position [[position]];
    float2 uv;
};

// 16 bytes
struct FrameBlendUniforms {
    float alpha;
    float _pad0;
    float _pad1;
    float _pad2;
};

// 32 bytes
struct OpticalFlowWarpUniforms {
    float alpha;
    float flowScale;
    float occlusionThreshold;
    uint32_t hasBackwardFlow;
    float2 invTextureSize;
    float flowSignY;
    float _pad0;
};

// 48 bytes
struct ClipTransitionUniforms {
    float4 flashColor;
    uint32_t kind;
    float progress;
    float rawProgress;
    float angleRadians;
    float aspectRatio;
    float feather;
    uint32_t flag;
    float blurStrength;
};

static inline float2 openstar_motionMirrorUV(float2 uv) {
    float2 m = fract(uv * 0.5f) * 2.0f;
    m.x = (m.x > 1.0f) ? (2.0f - m.x) : m.x;
    m.y = (m.y > 1.0f) ? (2.0f - m.y) : m.y;
    return clamp(m, 0.0f, 1.0f);
}

static inline float4 openstar_motionSampleMirrored(
    texture2d<float, access::sample> tex,
    sampler samp,
    float2 uv
) {
    return tex.sample(samp, openstar_motionMirrorUV(uv));
}

#endif // OPENSTAR_MOTION_TYPES_H
