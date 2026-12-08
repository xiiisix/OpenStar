#ifndef OPENSTAR_SHADERS_TYPES_PART2_H
#define OPENSTAR_SHADERS_TYPES_PART2_H

#include "OpenStarShadersTypes.h"

// Multi-pass Dual-Kawase helper (16 bytes)
struct KawasePassUniforms {
    float2 texelSize;
    float offset;
    float threshold;
};

// #20 Dual-Kawase Glow / Bloom (48 bytes)
struct DualKawaseGlowUniforms {
    float4 tintColor;
    float threshold;
    float radius;
    float intensity;
    float mixAmount;
    uint32_t innerGlow;
    uint32_t blendMode; // 0=add, 1=screen, 2=softLight
    uint32_t _pad0;
    uint32_t _pad1;
};

// #21 Volumetric Light Rays (48 bytes)
struct VolumetricLightRaysUniforms {
    float4 rayColor;
    float2 source;
    float rayLength;
    float brightness;
    float shimmer;
    float threshold;
    float timeSeconds;
    float mixAmount;
};

// #22 Lens Flare / Anamorphic Streak (48 bytes)
struct LensFlareAnamorphicUniforms {
    float4 color;
    float2 source;
    float intensity;
    float angleRadians;
    float threshold;
    float streakLength;
    float mixAmount;
    float aspectRatio;
};

// #23 RGB Split / Chromatic Aberration (32 bytes)
struct RGBSplitChromaticUniforms {
    uint32_t mode; // 0=linear, 1=radial, 2=barrel
    float redOffset;
    float greenOffset;
    float blueOffset;
    float angleRadians;
    float mixAmount;
    float2 center;
};

// #24 Prism / Spectral Dispersion (32 bytes)
struct PrismSpectralUniforms {
    float dispersion;
    float edgeThreshold;
    float angleRadians;
    float mixAmount;
    float2 center;
    uint32_t samples;
    float aspectRatio;
};

// #25 Beat Flash / Exposure Strobe (32 bytes)
struct BeatFlashStrobeUniforms {
    float4 flashColor;
    float intensity;
    float decayCurve;
    uint32_t blendMode; // 0=add, 1=screen, 2=normal
    float mixAmount;
};

// #26 Color Grading Suite (64 bytes)
struct ColorGradingSuiteUniforms {
    float exposure;
    float brightness;
    float contrast;
    float highlights;
    float shadows;
    float whites;
    float blacks;
    float saturation;
    float vibrance;
    float temperature;
    float tint;
    float hueShiftRadians;
    float gamma;
    float mixAmount;
    float _pad0;
    float _pad1;
};

// #27 Colorize / Duotone / Tritone / Gradient Map (64 bytes)
struct ColorizeGradientMapUniforms {
    float4 shadowColor;
    float4 midtoneColor;
    float4 highlightColor;
    uint32_t mode; // 0=colorize, 1=duotone, 2=tritone
    float mixAmount;
    float _pad0;
    float _pad1;
};

// #28 Selective Color Isolation (32 bytes)
struct SelectiveColorUniforms {
    float targetHueDegrees;
    float hueToleranceDegrees;
    float softness;
    float backgroundDesaturation;
    float mixAmount;
    float _pad0;
    float _pad1;
    float _pad2;
};

// #29 Invert / Solarize / Posterize / Threshold (32 bytes)
struct InvertSolarizePosterizeUniforms {
    uint32_t mode; // 0=invert, 1=solarize, 2=posterize, 3=threshold
    uint32_t posterizeLevels;
    float solarizeThreshold;
    float inkThreshold;
    float softness;
    float mixAmount;
    float _pad0;
    float _pad1;
};

// #30 3D LUT Importer (.cube) (48 bytes)
struct LUT3DUniforms {
    float4 domainMin;
    float4 domainMax;
    float intensity;
    float preGamma;
    float mixAmount;
    uint32_t lutSize;
};

// #31 VHS / Analog Tape (48 bytes)
struct VHSAnalogTapeUniforms {
    float scanlineIntensity;
    float trackingDistortion;
    float trackingPosition;
    float chromaBleed;
    float tapeJitter;
    float staticSnow;
    float timeSeconds;
    float mixAmount;
    uint32_t showOSD;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #32 CRT Television / Arcade Monitor (32 bytes)
struct CRTMonitorUniforms {
    float curvature;
    float phosphorGrille;
    float scanlines;
    float vignette;
    float mixAmount;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #33 Digital Glitch / Datamosh Block Shift (48 bytes)
struct DigitalGlitchUniforms {
    float sliceDisplacement;
    float macroblockCorruption;
    float channelDesync;
    float speed;
    float timeSeconds;
    float mixAmount;
    uint32_t seed;
    uint32_t historyCount;
    uint32_t currentSlice;
    uint32_t ringCapacity;
    uint32_t _pad0;
    uint32_t _pad1;
};

// #34 Pixelate / Mosaic & Hexagonal Grid (32 bytes)
struct PixelateMosaicHexUniforms {
    uint32_t gridShape; // 0=square, 1=hexagonal
    float blockSize;
    float sharpness;
    float mixAmount;
    float2 textureSize;
    float _pad0;
    float _pad1;
};

// #35 Halftone / Comic Dots / Crosshatch (48 bytes)
struct HalftoneComicUniforms {
    float4 paperColor;
    float2 textureSize;
    uint32_t style; // 0=cmykHalftone, 1=monoDots, 2=crosshatch
    float dotSize;
    float angleRadians;
    float inkContrast;
    float mixAmount;
    float _pad0;
};

// #36 Neon Edge Detect / Glowing Outlines (48 bytes)
struct NeonEdgeDetectUniforms {
    float4 neonColor;
    float2 texelSize;
    float edgeThreshold;
    float glowRadius;
    float bgOpacity;
    float mixAmount;
    float _pad0;
    float _pad1;
};

// #37 Film Grain / Dust & Scratches (32 bytes)
struct FilmGrainDustUniforms {
    uint32_t is16mm;
    uint32_t seed;
    float grainAmount;
    float scratchDensity;
    float dustAmount;
    float gateWeave;
    float timeSeconds;
    float mixAmount;
};

// #38 Vignette & Border Frame (64 bytes)
struct VignetteBorderUniforms {
    float4 vignetteColor;
    float4 borderColor;
    uint32_t shape; // 0=oval, 1=rectangle
    float size;
    float roundness;
    float feather;
    float borderWidth;
    float mixAmount;
    float aspectRatio;
    float _pad0;
};

// #39 Sparkle / Glitter / Starburst Compute Kernel (48 bytes)
struct SparkleGlitterUniforms {
    float4 tintColor;
    float threshold;
    float rayLength;
    float intensity;
    float twinkleSpeed;
    float timeSeconds;
    float mixAmount;
    uint32_t sixPoint;
    float aspectRatio;
};

// MARK: - Shared Part 2 Helpers

static inline float openstar_fxLuma(float3 rgb) {
    return dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
}

static inline float openstar_fxHash21(float2 p) {
    p = fract(p * float2(234.34f, 435.345f));
    p += dot(p, p + 34.23f);
    return fract(p.x * p.y);
}

static inline float3 openstar_fxRGBToHSV(float3 c) {
    float4 K = float4(0.0f, -1.0f / 3.0f, 2.0f / 3.0f, -1.0f);
    float4 p = mix(float4(c.bg, K.wz), float4(c.gb, K.xy), step(c.b, c.g));
    float4 q = mix(float4(p.xyw, c.r), float4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-5f;
    return float3(abs(q.z + (q.w - q.y) / (6.0f * d + e)), d / (q.x + e), q.x);
}

static inline float3 openstar_fxHSVToRGB(float3 c) {
    float4 K = float4(1.0f, 2.0f / 3.0f, 1.0f / 3.0f, 3.0f);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0f - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0f, 1.0f), c.y);
}

// Crisp 3x5 bitmap glyphs for digits 0-9 and ':' (index 10)
static constant uint16_t kOpenStarGlyphs3x5[11] = {
    0x7B6F, // 0: 111 101 101 101 111
    0x2492, // 1: 010 010 010 010 010
    0x73E7, // 2: 111 001 111 100 111
    0x73CF, // 3: 111 001 111 001 111
    0x5BC9, // 4: 101 101 111 001 001
    0x79CF, // 5: 111 100 111 001 111
    0x79EF, // 6: 111 100 111 101 111
    0x7249, // 7: 111 001 001 001 001
    0x7BEF, // 8: 111 101 111 101 111
    0x7BCF, // 9: 111 101 111 001 111
    0x0410  // :: 000 010 000 010 000
};

static inline float openstar_fxSampleDigit3x5(int glyphIndex, float2 localUV) {
    if (localUV.x < 0.0f || localUV.x > 1.0f || localUV.y < 0.0f || localUV.y > 1.0f) {
        return 0.0f;
    }
    int idx = clamp(glyphIndex, 0, 10);
    int gx = clamp(int(floor(localUV.x * 3.0f)), 0, 2);
    int gy = clamp(int(floor(localUV.y * 5.0f)), 0, 4);
    int bitIndex = 14 - (gy * 3 + gx);
    return ((kOpenStarGlyphs3x5[idx] >> bitIndex) & 1u) != 0u ? 1.0f : 0.0f;
}

#endif // OPENSTAR_SHADERS_TYPES_PART2_H
