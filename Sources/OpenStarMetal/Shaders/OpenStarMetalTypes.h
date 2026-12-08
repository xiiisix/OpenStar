#ifndef OPENSTAR_METAL_TYPES_H
#define OPENSTAR_METAL_TYPES_H

#include <metal_stdlib>
using namespace metal;

struct OpenStarFullscreenVertexOut {
    float4 position [[position]];
    float2 uv;
};

struct OpenStarLayerVertexOut {
    float4 position [[position]];
    float2 uv;
    float2 rawUV;
};

// Matches Swift `BackgroundUniforms` (224 bytes)
struct BackgroundUniforms {
    uint32_t mode;          // 0=transparent, 1=solid, 2=gradient, 3=checkerboard, 4=blurredMirror
    uint32_t gradientKind;  // 0=linear, 1=radial, 2=angular
    uint32_t stopCount;
    float blurRadius;
    float angleRadians;
    float checkerSize;
    float viewportAspect;
    float _pad0;
    float4 solidColor;      // straight RGBA
    float2 gradientCenter;
    float2 _pad1;
    float4 stopColors[8];   // straight RGBA
    float4 stopPositions[2];
};

// Matches Swift `GeneratorUniforms` (96 bytes)
struct GeneratorUniforms {
    uint32_t generatorKind; // 0=solid, 1=gradient, 2=shape, 3=fractalNoise
    uint32_t shapeKind;     // 0=circle, 1=roundedRect, 2=star, 3=heart, 4=triangle, 5=polygon, 6=linearWipe, 7=radialWipe
    uint32_t gradientKind;
    uint32_t octaves;
    float paramA;
    float paramB;
    float strokeWidth;
    float evolution;
    float angleRadians;
    float aspectRatio;
    float2 center;
    float4 colorA;          // straight RGBA
    float4 colorB;          // straight RGBA
    float4 strokeColor;     // straight RGBA
};

// Matches Swift `LayerVertexUniforms` (96 bytes)
struct LayerVertexUniforms {
    float4x4 mvpMatrix;
    float4 cropRect;        // (left, top, right, bottom)
    float2 halfExtent;      // (halfWidth, halfHeight) in canvas world units
    float layerAspect;
    float viewportAspect;
};

// Matches Swift `LayerFragmentUniforms` (64 bytes)
struct LayerFragmentUniforms {
    float4 cropRect;        // (left, top, right, bottom)
    float4 keyColor;        // straight RGBA
    float4 keyParams;       // chroma: (similarity, smoothness, spillSuppression, edgeFeather); luma: (threshold, tolerance, softness, 0)
    float opacity;
    uint32_t keyMode;       // 0=none, 1=chromaKey, 2=lumaKey
    uint32_t invertLuma;
    uint32_t inputIsPremultiplied;
};

// Matches Swift `BlendCompositeUniforms` (16 bytes)
struct BlendCompositeUniforms {
    uint32_t blendModeIndex; // 0..25
    float opacity;
    float dissolveSeed;
    float _pad0;
};

// Matches Swift `NV12ConversionUniforms` (16 bytes)
struct NV12ConversionUniforms {
    uint32_t isFullRange;
    uint32_t _pad0;
    uint32_t _pad1;
    uint32_t _pad2;
};

// MARK: - Shared Color & Keying Helpers

static inline float openstar_luminance(float3 rgb) {
    return dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
}

static inline float2 openstar_rgbToCbCr(float3 rgb) {
    float cb = -0.168736f * rgb.r - 0.331264f * rgb.g + 0.500000f * rgb.b;
    float cr =  0.500000f * rgb.r - 0.418688f * rgb.g - 0.081312f * rgb.b;
    return float2(cb, cr);
}

static inline float4 openstar_applyChromaKey(float4 straightRGBA, float4 keyColor, float4 params) {
    float similarity = max(0.001f, params.x);
    float smoothness = max(0.001f, params.y);
    float spillSuppression = clamp(params.z, 0.0f, 1.0f);
    float edgeFeather = clamp(params.w, 0.0f, 1.0f);

    float2 pixelChroma = openstar_rgbToCbCr(straightRGBA.rgb);
    float2 targetChroma = openstar_rgbToCbCr(keyColor.rgb);
    float dist = distance(pixelChroma, targetChroma);

    float low = max(0.0f, similarity - edgeFeather * 0.5f);
    float high = similarity + smoothness + edgeFeather * 0.5f;
    float alphaMask = smoothstep(low, high, dist);

    // Despill along key hue direction proportional to proximity to key chroma
    float3 rgb = straightRGBA.rgb;
    if (spillSuppression > 0.001f) {
        float spillFactor = (1.0f - smoothstep(similarity, similarity + smoothness * 2.5f + 0.05f, dist)) * spillSuppression;
        float luma = openstar_luminance(rgb);
        float3 desaturated = mix(rgb, float3(luma), spillFactor * 0.85f);
        // Attenuate dominant key component relative to secondary channel mean
        if (keyColor.g >= keyColor.r && keyColor.g >= keyColor.b) {
            float limit = max(rgb.r, rgb.b);
            rgb.g = mix(rgb.g, min(rgb.g, limit), spillFactor);
            rgb = mix(rgb, desaturated, spillFactor * 0.25f);
        } else if (keyColor.b >= keyColor.r && keyColor.b >= keyColor.g) {
            float limit = max(rgb.r, rgb.g);
            rgb.b = mix(rgb.b, min(rgb.b, limit), spillFactor);
            rgb = mix(rgb, desaturated, spillFactor * 0.25f);
        } else {
            rgb = mix(rgb, desaturated, spillFactor);
        }
    }

    return float4(rgb, straightRGBA.a * alphaMask);
}

static inline float4 openstar_applyLumaKey(float4 straightRGBA, float4 params, uint32_t invertLuma) {
    float threshold = clamp(params.x, 0.0f, 1.0f);
    float tolerance = max(0.0f, params.y);
    float softness = max(0.001f, params.z);

    float luma = openstar_luminance(straightRGBA.rgb);
    float alphaMask = smoothstep(threshold - softness, threshold + tolerance + softness, luma);
    if (invertLuma != 0u) {
        alphaMask = 1.0f - alphaMask;
    }
    return float4(straightRGBA.rgb, straightRGBA.a * alphaMask);
}

#endif // OPENSTAR_METAL_TYPES_H
