#include "OpenStarMetalTypes.h"

// MARK: - W3C / Adobe Separable & Non-Separable Blend Math (straight [0, 1] RGB)

static inline float3 openstar_clipColor(float3 c) {
    float l = openstar_luminance(c);
    float n = min(c.r, min(c.g, c.b));
    float x = max(c.r, max(c.g, c.b));
    if (n < 0.0f) {
        c = l + (((c - l) * l) / max(1e-5f, l - n));
    }
    if (x > 1.0f) {
        c = l + (((c - l) * (1.0f - l)) / max(1e-5f, x - l));
    }
    return clamp(c, 0.0f, 1.0f);
}

static inline float3 openstar_setLum(float3 c, float l) {
    float d = l - openstar_luminance(c);
    return openstar_clipColor(c + d);
}

static inline float openstar_sat(float3 c) {
    return max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
}

static inline float3 openstar_setSat(float3 c, float s) {
    float cMin = min(c.r, min(c.g, c.b));
    float cMax = max(c.r, max(c.g, c.b));
    if (cMax <= cMin + 1e-6f) {
        return float3(0.0f);
    }
    float3 normalized = (c - cMin) / (cMax - cMin);
    return normalized * s;
}

static inline float openstar_blendOverlayChannel(float b, float s) {
    return (b <= 0.5f) ? (2.0f * b * s) : (1.0f - 2.0f * (1.0f - b) * (1.0f - s));
}

static inline float openstar_blendSoftLightChannel(float b, float s) {
    if (s <= 0.5f) {
        return b - (1.0f - 2.0f * s) * b * (1.0f - b);
    }
    float d = (b <= 0.25f) ? (((16.0f * b - 12.0f) * b + 4.0f) * b) : sqrt(b);
    return b + (2.0f * s - 1.0f) * (d - b);
}

static inline float openstar_blendColorDodgeChannel(float b, float s) {
    if (b <= 0.0f) return 0.0f;
    if (s >= 1.0f) return 1.0f;
    return min(1.0f, b / (1.0f - s));
}

static inline float openstar_blendColorBurnChannel(float b, float s) {
    if (b >= 1.0f) return 1.0f;
    if (s <= 0.0f) return 0.0f;
    return 1.0f - min(1.0f, (1.0f - b) / s);
}

static inline float openstar_blendVividLightChannel(float b, float s) {
    if (s <= 0.5f) {
        return openstar_blendColorBurnChannel(b, 2.0f * s);
    }
    return openstar_blendColorDodgeChannel(b, 2.0f * (s - 0.5f));
}

static inline float openstar_blendPinLightChannel(float b, float s) {
    if (s <= 0.5f) {
        return min(b, 2.0f * s);
    }
    return max(b, 2.0f * (s - 0.5f));
}

static inline float3 openstar_blendRGB(float3 Cb, float3 Cs, uint32_t mode) {
    switch (mode) {
        case 0u: // normal
        case 1u: // dissolve (handled via alpha stochastic mask before calling)
        case 24u: // chromaKey (already keyed in layer pass; composites via Normal)
        case 25u: // lumaKey (already keyed in layer pass; composites via Normal)
            return Cs;

        case 2u: // darken
            return min(Cb, Cs);

        case 3u: // multiply
            return Cb * Cs;

        case 4u: // colorBurn
            return float3(
                openstar_blendColorBurnChannel(Cb.r, Cs.r),
                openstar_blendColorBurnChannel(Cb.g, Cs.g),
                openstar_blendColorBurnChannel(Cb.b, Cs.b)
            );

        case 5u: // linearBurn
            return clamp(Cb + Cs - 1.0f, 0.0f, 1.0f);

        case 6u: // lighten
            return max(Cb, Cs);

        case 7u: // screen
            return Cb + Cs - (Cb * Cs);

        case 8u: // colorDodge
            return float3(
                openstar_blendColorDodgeChannel(Cb.r, Cs.r),
                openstar_blendColorDodgeChannel(Cb.g, Cs.g),
                openstar_blendColorDodgeChannel(Cb.b, Cs.b)
            );

        case 9u: // linearDodgeAdd
            return clamp(Cb + Cs, 0.0f, 1.0f);

        case 10u: // overlay
            return float3(
                openstar_blendOverlayChannel(Cb.r, Cs.r),
                openstar_blendOverlayChannel(Cb.g, Cs.g),
                openstar_blendOverlayChannel(Cb.b, Cs.b)
            );

        case 11u: // softLight
            return float3(
                openstar_blendSoftLightChannel(Cb.r, Cs.r),
                openstar_blendSoftLightChannel(Cb.g, Cs.g),
                openstar_blendSoftLightChannel(Cb.b, Cs.b)
            );

        case 12u: // hardLight
            return float3(
                openstar_blendOverlayChannel(Cs.r, Cb.r),
                openstar_blendOverlayChannel(Cs.g, Cb.g),
                openstar_blendOverlayChannel(Cs.b, Cb.b)
            );

        case 13u: // vividLight
            return float3(
                openstar_blendVividLightChannel(Cb.r, Cs.r),
                openstar_blendVividLightChannel(Cb.g, Cs.g),
                openstar_blendVividLightChannel(Cb.b, Cs.b)
            );

        case 14u: // linearLight
            return clamp(Cb + 2.0f * Cs - 1.0f, 0.0f, 1.0f);

        case 15u: // pinLight
            return float3(
                openstar_blendPinLightChannel(Cb.r, Cs.r),
                openstar_blendPinLightChannel(Cb.g, Cs.g),
                openstar_blendPinLightChannel(Cb.b, Cs.b)
            );

        case 16u: // difference
            return abs(Cb - Cs);

        case 17u: // exclusion
            return Cb + Cs - 2.0f * Cb * Cs;

        case 18u: // subtract
            return clamp(Cb - Cs, 0.0f, 1.0f);

        case 19u: // divide
            return clamp(Cb / max(Cs, float3(1e-4f)), 0.0f, 1.0f);

        case 20u: // hue
            return openstar_setLum(openstar_setSat(Cs, openstar_sat(Cb)), openstar_luminance(Cb));

        case 21u: // saturation
            return openstar_setLum(openstar_setSat(Cb, openstar_sat(Cs)), openstar_luminance(Cb));

        case 22u: // color
            return openstar_setLum(Cs, openstar_luminance(Cb));

        case 23u: // luminosity
            return openstar_setLum(Cb, openstar_luminance(Cs));

        default:
            return Cs;
    }
}

fragment float4 openstar_blendCompositeFragment(
    OpenStarFullscreenVertexOut in [[stage_in]],
    constant BlendCompositeUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> dstTex [[texture(0)]],
    texture2d<float, access::sample> srcTex [[texture(1)]],
    sampler linearSampler [[sampler(0)]]
) {
    float4 dstPremul = dstTex.sample(linearSampler, in.uv);
    float4 srcPremul = srcTex.sample(linearSampler, in.uv);

    float alphaB = clamp(dstPremul.a, 0.0f, 1.0f);
    float alphaS = clamp(srcPremul.a * u.opacity, 0.0f, 1.0f);

    if (alphaS <= 1e-6f) {
        return dstPremul;
    }

    float3 Cb = alphaB > 1e-5f ? clamp(dstPremul.rgb / alphaB, 0.0f, 1.0f) : float3(0.0f);
    float3 Cs = srcPremul.a > 1e-5f ? clamp(srcPremul.rgb / srcPremul.a, 0.0f, 1.0f) : float3(0.0f);

    // Mode 1: Dissolve (stochastic alpha dither)
    if (u.blendModeIndex == 1u) {
        float noise = fract(sin(dot(in.position.xy, float2(12.9898f, 78.233f)) + u.dissolveSeed) * 43758.5453f);
        if (noise <= alphaS) {
            return float4(Cs, 1.0f);
        }
        return dstPremul;
    }

    float3 B = openstar_blendRGB(Cb, Cs, u.blendModeIndex);
    float3 blendedRGB = (1.0f - alphaB) * Cs + alphaB * B;
    float outAlpha = alphaS + alphaB * (1.0f - alphaS);
    float3 outPremulRGB = alphaS * blendedRGB + (1.0f - alphaS) * alphaB * Cb;

    return float4(clamp(outPremulRGB, 0.0f, 1.0f), clamp(outAlpha, 0.0f, 1.0f));
}
