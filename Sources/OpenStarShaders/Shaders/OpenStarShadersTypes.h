#ifndef OPENSTAR_SHADERS_TYPES_H
#define OPENSTAR_SHADERS_TYPES_H

#include <metal_stdlib>
using namespace metal;

struct OpenStarFXVertexOut {
    float4 position [[position]];
    float2 uv;
};

// #1 Motion Tile (32 bytes)
struct MotionTileUniforms {
    float tileWidth;
    float tileHeight;
    float phaseRadians;
    float mixAmount;
    float2 center;
    uint32_t mirrorEdges;
    float aspectRatio;
};

// #2 Camera Shake (48 bytes)
struct CameraShakeUniforms {
    float frequency;
    float amplitude;
    float xWeight;
    float yWeight;
    float rotWeight;
    float zoomWeight;
    float skewWeight;
    float timeSeconds;
    uint32_t seed;
    uint32_t motionBlurSamples;
    float mixAmount;
    float aspectRatio;
};

// #3 Twitch / Jitter (48 bytes)
struct TwitchJitterUniforms {
    float speed;
    float amount;
    float scaleSpike;
    float positionSpike;
    float exposureFlash;
    float rgbSplit;
    float timeSeconds;
    float mixAmount;
    uint32_t seed;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #4 Directional Motion Blur & Radial Zoom Blur (32 bytes)
struct MotionZoomBlurUniforms {
    uint32_t mode; // 0=directional, 1=radialZoom
    uint32_t samples;
    float angleRadians;
    float distance;
    float2 center;
    float mixAmount;
    float aspectRatio;
};

// #5 Spin / Swirl Transition (32 bytes)
struct SpinSwirlUniforms {
    float angleRadians;
    float swirlStrength;
    float radialBlur;
    float mixAmount;
    float2 center;
    uint32_t mirrorEdges;
    float aspectRatio;
};

// #6 3D Cube / 3D Box (96 bytes)
struct Cube3DUniforms {
    float4x4 invRotMatrix;
    float perspectiveFOVRadians;
    float spacing;
    float lightIntensity;
    float shadowStrength;
    float mixAmount;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #7 3D Flip / Page Curl / Card Fold (32 bytes)
struct FlipPageCurl3DUniforms {
    uint32_t style; // 0=cardFlip, 1=pageCurl, 2=cardFold
    uint32_t axis;  // 0=horizontal, 1=vertical, 2=diagonal
    float progress;
    float curlRadius;
    float perspectiveFOVRadians;
    float specularStrength;
    float mixAmount;
    float aspectRatio;
};

// #8 Split Screen / Grid / Multi-Clone (64 bytes)
struct SplitScreenGridUniforms {
    uint32_t layout; // 0=1x2, 1=2x1, 2=2x2, 3=3x3, 4=4x4, 5=diagonal, 6=radial
    uint32_t historyCount;
    uint32_t currentSlice;
    uint32_t ringCapacity;
    float cellDelay;
    float dividerWidth;
    float cellScale;
    float phase;
    float4 dividerColor;
    float mixAmount;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #9 Echo / Ghost Trail / Motion Strobe (32 bytes)
struct EchoGhostTrailUniforms {
    uint32_t echoCount;
    uint32_t frameDelay;
    uint32_t blendMode; // 0=add, 1=screen, 2=normal, 3=lighten
    uint32_t historyCount;
    uint32_t currentSlice;
    uint32_t ringCapacity;
    float decay;
    float mixAmount;
};

// #10 Slit-Scan / Time Displacement (32 bytes)
struct SlitScanUniforms {
    uint32_t pattern; // 0=vertical, 1=horizontal, 2=radial, 3=luminance
    uint32_t maxFrameOffset;
    uint32_t historyCount;
    uint32_t currentSlice;
    uint32_t ringCapacity;
    float waveFrequency;
    float phase;
    float mixAmount;
};

// #11 Wave Warp (48 bytes)
struct WaveWarpUniforms {
    uint32_t waveType; // 0=sine, 1=square, 2=triangle, 3=sawtooth
    uint32_t pinEdges;
    float height;
    float width;
    float directionRadians;
    float speed;
    float phase;
    float timeSeconds;
    float mixAmount;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #12 Ripple (48 bytes)
struct RippleUniforms {
    float2 center;
    float radius;
    float amplitude;
    float frequency;
    float damping;
    float speed;
    float timeSeconds;
    float mixAmount;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #13 Turbulent Displace (32 bytes)
struct TurbulentDisplaceUniforms {
    float2 offset;
    float amount;
    float size;
    float evolution;
    float mixAmount;
    uint32_t complexity;
    float aspectRatio;
};

// #14 Pinch / Bulge & Twirl / Vortex (32 bytes)
struct PinchBulgeTwirlUniforms {
    uint32_t mode; // 0=pinchBulge, 1=twirlVortex
    float radius;
    float strength;
    float angleRadians;
    float2 center;
    float mixAmount;
    float aspectRatio;
};

// #15 Fisheye / Optical Lens Distortion (32 bytes)
struct FisheyeLensUniforms {
    float fov;
    float chromaticFringe;
    float zoom;
    float mixAmount;
    float2 center;
    float aspectRatio;
    float _pad0;
};

// #16 Perspective Corner Pin / 4-Point Warp (96 bytes)
struct CornerPinUniforms {
    float4 invHomographyCol0;
    float4 invHomographyCol1;
    float4 invHomographyCol2;
    float4 corners01; // (tl.x, tl.y, tr.x, tr.y)
    float4 corners23; // (bl.x, bl.y, br.x, br.y)
    uint32_t perspectiveCorrect;
    float mixAmount;
    float _pad0;
    float _pad1;
};

// #17 Liquify / Smudge Mesh (16 bytes)
struct LiquifyMeshUniforms {
    float intensity;
    float mixAmount;
    uint32_t smoothEdges;
    float _pad0;
};

// #18 Mirror & Kaleidoscope (32 bytes)
struct MirrorKaleidoscopeUniforms {
    uint32_t mode; // 0=mirrorH, 1=mirrorV, 2=mirrorQuad, 3=kaleidoscope
    uint32_t segments;
    float angleRadians;
    float zoom;
    float2 center;
    float mixAmount;
    float aspectRatio;
};

// #19 Spherize / Cylinder Wrap (32 bytes)
struct SpherizeCylinderUniforms {
    uint32_t shape; // 0=sphere, 1=cylinderV, 2=cylinderH
    float radius;
    float rotXRadians;
    float rotYRadians;
    float shading;
    float mixAmount;
    float aspectRatio;
    float _pad0;
};

// MARK: - Shared MSL Helpers

static inline float2 openstar_fxMirrorUV(float2 uv) {
    float2 t = fmod(abs(uv), 2.0f);
    return float2(
        t.x > 1.0f ? (2.0f - t.x) : t.x,
        t.y > 1.0f ? (2.0f - t.y) : t.y
    );
}

static inline float2 openstar_fxRepeatUV(float2 uv) {
    return fract(uv);
}

static inline float4 openstar_fxSampleUV(
    texture2d<float, access::sample> tex,
    sampler samp,
    float2 uv,
    uint32_t mirrorEdges
) {
    float2 wrapped = (mirrorEdges != 0u) ? openstar_fxMirrorUV(uv) : openstar_fxRepeatUV(uv);
    return tex.sample(samp, wrapped);
}

static inline float openstar_fxHash11(float p) {
    p = fract(p * 0.1031f);
    p *= p + 33.33f;
    p *= p + p;
    return fract(p);
}

static inline float openstar_fxSmoothNoise1D(float x) {
    float i = floor(x);
    float f = fract(x);
    float u = f * f * (3.0f - 2.0f * f);
    float a = openstar_fxHash11(i) * 2.0f - 1.0f;
    float b = openstar_fxHash11(i + 1.0f) * 2.0f - 1.0f;
    return mix(a, b, u);
}

static inline float3 openstar_fxMod289_3(float3 x) {
    return x - floor(x * (1.0f / 289.0f)) * 289.0f;
}

static inline float4 openstar_fxMod289_4(float4 x) {
    return x - floor(x * (1.0f / 289.0f)) * 289.0f;
}

static inline float4 openstar_fxPermute(float4 x) {
    return openstar_fxMod289_4(((x * 34.0f) + 1.0f) * x);
}

static inline float4 openstar_fxTaylorInvSqrt(float4 r) {
    return 1.79284291400159f - 0.85373472095314f * r;
}

// 3D Simplex Noise (Ashima/Gustavson procedural implementation)
static inline float openstar_fxSimplex3D(float3 v) {
    const float2 C = float2(1.0f / 6.0f, 1.0f / 3.0f);
    const float4 D = float4(0.0f, 0.5f, 1.0f, 2.0f);

    float3 i = floor(v + dot(v, C.yyy));
    float3 x0 = v - i + dot(i, C.xxx);

    float3 g = step(x0.yzx, x0.xyz);
    float3 l = 1.0f - g;
    float3 i1 = min(g.xyz, l.zxy);
    float3 i2 = max(g.xyz, l.zxy);

    float3 x1 = x0 - i1 + C.xxx;
    float3 x2 = x0 - i2 + C.yyy;
    float3 x3 = x0 - D.yyy;

    i = openstar_fxMod289_3(i);
    float4 p = openstar_fxPermute(
        openstar_fxPermute(
            openstar_fxPermute(i.z + float4(0.0f, i1.z, i2.z, 1.0f))
            + i.y + float4(0.0f, i1.y, i2.y, 1.0f)
        )
        + i.x + float4(0.0f, i1.x, i2.x, 1.0f)
    );

    float n_ = 0.142857142857f;
    float3 ns = n_ * D.wyz - D.xzx;

    float4 j = p - 49.0f * floor(p * ns.z * ns.z);
    float4 x_ = floor(j * ns.z);
    float4 y_ = floor(j - 7.0f * x_);

    float4 x = x_ * ns.x + ns.yyyy;
    float4 y = y_ * ns.x + ns.yyyy;
    float4 h = 1.0f - abs(x) - abs(y);

    float4 b0 = float4(x.xy, y.xy);
    float4 b1 = float4(x.zw, y.zw);

    float4 s0 = floor(b0) * 2.0f + 1.0f;
    float4 s1 = floor(b1) * 2.0f + 1.0f;
    float4 sh = -step(h, float4(0.0f));

    float4 a0 = b0.xzyw + s0.xzyw * sh.xxyy;
    float4 a1 = b1.xzyw + s1.xzyw * sh.zzww;

    float3 p0 = float3(a0.xy, h.x);
    float3 p1 = float3(a0.zw, h.y);
    float3 p2 = float3(a1.xy, h.z);
    float3 p3 = float3(a1.zw, h.w);

    float4 norm = openstar_fxTaylorInvSqrt(float4(dot(p0, p0), dot(p1, p1), dot(p2, p2), dot(p3, p3)));
    p0 *= norm.x;
    p1 *= norm.y;
    p2 *= norm.z;
    p3 *= norm.w;

    float4 m = max(0.6f - float4(dot(x0, x0), dot(x1, x1), dot(x2, x2), dot(x3, x3)), 0.0f);
    m = m * m;
    return 42.0f * dot(m * m, float4(dot(p0, x0), dot(p1, x1), dot(p2, x2), dot(p3, x3)));
}

static inline uint32_t openstar_fxRingSlice(
    uint32_t currentSlice,
    uint32_t frameBackOffset,
    uint32_t historyCount,
    uint32_t ringCapacity
) {
    uint32_t cap = max(1u, ringCapacity);
    uint32_t availableBack = (historyCount > 0u) ? (historyCount - 1u) : 0u;
    uint32_t clampedOffset = min(frameBackOffset, availableBack);
    return (currentSlice + cap - (clampedOffset % cap)) % cap;
}

static inline float2 openstar_fxRotate2D(float2 p, float angleRad, float aspect) {
    float c = cos(angleRad);
    float s = sin(angleRad);
    float2 scaled = float2(p.x * aspect, p.y);
    float2 rotated = float2(c * scaled.x - s * scaled.y, s * scaled.x + c * scaled.y);
    return float2(rotated.x / max(1e-4f, aspect), rotated.y);
}

#endif // OPENSTAR_SHADERS_TYPES_H
