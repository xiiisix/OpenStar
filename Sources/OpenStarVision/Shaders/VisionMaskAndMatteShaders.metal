#include "OpenStarVisionTypes.h"

vertex OpenStarVisionVertexOut openstar_visionFullscreenVertex(uint vid [[vertex_id]]) {
    const float2 positions[4] = {
        float2(-1.0f, -1.0f),
        float2( 1.0f, -1.0f),
        float2(-1.0f,  1.0f),
        float2( 1.0f,  1.0f)
    };
    const float2 uvs[4] = {
        float2(0.0f, 1.0f),
        float2(1.0f, 1.0f),
        float2(0.0f, 0.0f),
        float2(1.0f, 0.0f)
    };
    OpenStarVisionVertexOut out;
    out.position = float4(positions[vid & 3u], 0.0f, 1.0f);
    out.uv = uvs[vid & 3u];
    return out;
}

// MARK: - Analytical 2D SDF Primitives

static inline float openstar_sdRoundedBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + float2(r);
    return min(max(q.x, q.y), 0.0f) + length(max(q, 0.0f)) - r;
}

static inline float openstar_sdTriangle(float2 p, float r) {
    float2 q = p;
    q.y = -q.y; // Point upward in top-left UV space
    const float k = sqrt(3.0f);
    q.x = abs(q.x) - r;
    q.y = q.y + r / k;
    if (q.x + k * q.y > 0.0f) {
        q = float2(q.x - k * q.y, -k * q.x - q.y) * 0.5f;
    }
    q.x -= clamp(q.x, -2.0f * r, 0.0f);
    return -length(q) * sign(q.y);
}

static inline float openstar_sdHeart(float2 p, float size) {
    float2 q = p / max(1e-4f, size);
    q.y = -q.y + 0.55f;
    q.x = abs(q.x);
    float d;
    if (q.y + q.x > 1.0f) {
        d = sqrt(dot(q - float2(0.25f, 0.75f), q - float2(0.25f, 0.75f))) - sqrt(2.0f) * 0.25f;
    } else {
        float a = dot(q - float2(0.0f, 1.0f), q - float2(0.0f, 1.0f));
        float m = 0.5f * max(q.x + q.y, 0.0f);
        float b = dot(q - float2(m), q - float2(m));
        d = sqrt(min(a, b)) * sign(q.x - q.y);
    }
    return d * size;
}

static inline float openstar_sdRegularPolygon(float2 p, float r, float sides) {
    float n = clamp(sides, 3.0f, 24.0f);
    float an = 3.14159265f / n;
    float2 acs = float2(cos(an), sin(an));
    float bn = fmod(atan2(p.x, -p.y) + 6.2831853f, 2.0f * an) - an;
    float2 q = length(p) * float2(cos(bn), abs(sin(bn)));
    q -= r * acs;
    q.y += clamp(-q.y, 0.0f, r * acs.y);
    return length(q) * sign(q.x);
}

static inline float openstar_sdNStar(float2 p, float r, float points, float innerRatio) {
    float n = clamp(points, 3.0f, 12.0f);
    float an = 3.14159265f / n;
    float en = an * (1.0f - clamp(innerRatio, 0.1f, 0.9f) * 0.5f);
    float angle = atan2(p.x, -p.y) + 3.14159265f;
    float sector = fmod(angle, 2.0f * an) - an;
    float len = length(p);
    float2 q = len * float2(cos(sector), abs(sin(sector)));

    float2 tip = r * float2(1.0f, 0.0f);
    float2 valley = (r * clamp(innerRatio, 0.1f, 0.9f)) * float2(cos(an), sin(an));
    float2 edge = valley - tip;
    float2 rel = q - tip;
    float proj = clamp(dot(rel, edge) / max(1e-5f, dot(edge, edge)), 0.0f, 1.0f);
    float2 closest = tip + edge * proj;
    float crossSign = edge.x * rel.y - edge.y * rel.x;
    return length(q - closest) * (crossSign >= 0.0f ? -1.0f : 1.0f) + 0.0f * en;
}

// MARK: - Fragment Kernels

fragment float4 openstar_shapeMaskSDF(
    OpenStarVisionVertexOut in [[stage_in]],
    constant ShapeMaskUniforms &u [[buffer(0)]]
) {
    float aspect = max(1e-4f, u.aspectRatio);
    float2 delta = in.uv - u.center;
    delta.x *= aspect;

    float c = cos(-u.rotationRadians);
    float s = sin(-u.rotationRadians);
    float2 rotated = float2(delta.x * c - delta.y * s, delta.x * s + delta.y * c);

    float2 safeScale = max(float2(0.02f), u.scale);
    float2 p = rotated / safeScale;

    float sd = 0.0f;
    if (u.shapeKind == 0u) {
        // Circle / Ellipse
        sd = length(p) - 0.5f;
    } else if (u.shapeKind == 1u) {
        // Rounded Rectangle
        sd = openstar_sdRoundedBox(p, float2(0.5f), clamp(u.paramA, 0.0f, 0.5f));
    } else if (u.shapeKind == 2u) {
        // Star
        sd = openstar_sdNStar(p, 0.5f, u.paramA, u.paramB);
    } else if (u.shapeKind == 3u) {
        // Heart
        sd = openstar_sdHeart(p, 0.45f);
    } else if (u.shapeKind == 4u) {
        // Triangle
        sd = openstar_sdTriangle(p, 0.42f);
    } else if (u.shapeKind == 5u) {
        // Regular Polygon
        sd = openstar_sdRegularPolygon(p, 0.48f, u.paramA);
    } else if (u.shapeKind == 6u) {
        // Linear Wipe along X after rotation
        float progress = clamp(u.paramA, 0.0f, 1.0f);
        float edgeX = mix(-0.6f, 0.6f, progress);
        sd = rotated.x - edgeX;
    } else {
        // Radial Clock Wipe
        float progress = clamp(u.paramA, 0.0f, 1.0f);
        float ang = atan2(rotated.x, -rotated.y);
        if (ang < 0.0f) {
            ang += 6.2831853f;
        }
        float target = progress * 6.2831853f;
        sd = (ang - target) / 6.2831853f;
    }

    sd -= u.expansion;
    float fw = max(0.002f, abs(u.feather));
    float alpha = 1.0f - smoothstep(-fw * 0.5f, fw * 0.5f, sd);
    if (u.inverted != 0u) {
        alpha = 1.0f - alpha;
    }
    return float4(0.0f, 0.0f, 0.0f, clamp(alpha, 0.0f, 1.0f));
}

fragment float4 openstar_maskChokeFeather(
    OpenStarVisionVertexOut in [[stage_in]],
    constant MaskRefineUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> maskTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    const float2 dirs[8] = {
        float2( 1,  0), float2(-1,  0), float2( 0,  1), float2( 0, -1),
        float2( 0.707f,  0.707f), float2(-0.707f,  0.707f),
        float2( 0.707f, -0.707f), float2(-0.707f, -0.707f)
    };

    float raw = maskTex.sample(samp, in.uv).r;
    float chokeRadiusPx = clamp(u.choke, -1.0f, 1.0f) * 14.0f;

    float choked = raw;
    if (abs(chokeRadiusPx) > 0.05f) {
        float mag = abs(chokeRadiusPx);
        for (int i = 0; i < 8; ++i) {
            float2 suv = clamp(in.uv + dirs[i] * u.texelSize * mag, 0.0f, 1.0f);
            float v = maskTex.sample(samp, suv).r;
            choked = (chokeRadiusPx > 0.0f) ? max(choked, v) : min(choked, v);
        }
    }

    float feathered = choked;
    float featherPx = clamp(u.feather, 0.0f, 1.0f) * 18.0f;
    if (featherPx > 0.05f) {
        float sum = choked * 2.0f;
        for (int i = 0; i < 8; ++i) {
            float2 suv = clamp(in.uv + dirs[i] * u.texelSize * featherPx, 0.0f, 1.0f);
            sum += maskTex.sample(samp, suv).r;
        }
        feathered = sum * 0.1f;
    }

    float finalAlpha = (u.inverted != 0u) ? (1.0f - feathered) : feathered;
    finalAlpha = clamp(finalAlpha, 0.0f, 1.0f);

    float3 neonRGB = float3(0.0f);
    if (u.neonOutlineEnabled != 0u) {
        float strokePx = max(1.0f, u.neonOutlineWidth * 180.0f);
        float maxEdge = feathered;
        float minEdge = feathered;
        for (int i = 0; i < 8; ++i) {
            float2 suvOuter = clamp(in.uv + dirs[i] * u.texelSize * strokePx, 0.0f, 1.0f);
            float2 suvInner = clamp(in.uv + dirs[i] * u.texelSize * (strokePx * 0.45f), 0.0f, 1.0f);
            maxEdge = max(maxEdge, maskTex.sample(samp, suvOuter).r);
            minEdge = min(minEdge, maskTex.sample(samp, suvInner).r);
        }
        float edgeRing = clamp(maxEdge - minEdge, 0.0f, 1.0f);

        float halo = 0.0f;
        float glowPx = clamp(u.neonOutlineGlowRadius, 0.0f, 1.0f) * 28.0f;
        if (glowPx > 0.1f) {
            for (int i = 0; i < 8; ++i) {
                float2 suv = clamp(in.uv + dirs[i] * u.texelSize * glowPx, 0.0f, 1.0f);
                halo += maskTex.sample(samp, suv).r;
            }
            halo = clamp(abs(halo * 0.125f - feathered) * 2.2f, 0.0f, 1.0f);
        }
        float energy = clamp(edgeRing * 1.15f + halo * 0.65f, 0.0f, 1.5f);
        neonRGB = u.neonOutlineColor.rgb * (energy * u.neonOutlineColor.a);
    }

    return float4(neonRGB, finalAlpha);
}

fragment float4 openstar_maskCombine(
    OpenStarVisionVertexOut in [[stage_in]],
    constant MaskCombineUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> accumTex [[texture(0)]],
    texture2d<float, access::sample> newMaskTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 cur = newMaskTex.sample(samp, in.uv);
    float aNew = clamp(cur.a * clamp(u.opacity, 0.0f, 1.0f), 0.0f, 1.0f);
    float3 neonNew = cur.rgb * clamp(u.opacity, 0.0f, 1.0f);

    if (u.isFirstMask != 0u) {
        if (u.mode == 1u) { // subtract first mask from opaque coverage
            return float4(neonNew, clamp(1.0f - aNew, 0.0f, 1.0f));
        }
        return float4(neonNew, aNew);
    }

    float4 prev = accumTex.sample(samp, in.uv);
    float outAlpha;
    if (u.mode == 0u) { // add
        outAlpha = max(prev.a, aNew);
    } else if (u.mode == 1u) { // subtract
        outAlpha = clamp(prev.a * (1.0f - aNew), 0.0f, 1.0f);
    } else if (u.mode == 2u) { // intersect
        outAlpha = clamp(prev.a * aNew, 0.0f, 1.0f);
    } else { // difference
        outAlpha = abs(prev.a - aNew);
    }

    float3 outNeon = clamp(prev.rgb + neonNew, 0.0f, 2.0f);
    return float4(outNeon, clamp(outAlpha, 0.0f, 1.0f));
}

fragment float4 openstar_maskApplyToLayer(
    OpenStarVisionVertexOut in [[stage_in]],
    constant MaskApplyUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> layerTex [[texture(0)]],
    texture2d<float, access::sample> maskTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 layer = layerTex.sample(samp, in.uv);
    float4 mask = maskTex.sample(samp, in.uv);
    float mAlpha = clamp(mask.a, 0.0f, 1.0f);

    float3 neonRGB = (u.hasNeonOverlay != 0u) ? (mask.rgb * max(0.0f, u.neonIntensity)) : float3(0.0f);
    float neonLuma = max(neonRGB.r, max(neonRGB.g, neonRGB.b));
    float neonAlpha = clamp(neonLuma, 0.0f, 1.0f);

    // Output premultiplied RGB/A so OpenStarMetal projection decodes cleanly with zero dark fringes
    float outAlpha = clamp(layer.a * mAlpha + neonAlpha * (1.0f - layer.a * mAlpha), 0.0f, 1.0f);
    float3 outRGB = clamp(layer.rgb * mAlpha + neonRGB, 0.0f, 1.0f);
    return float4(outRGB, outAlpha);
}

fragment float4 openstar_trackMatteComposite(
    OpenStarVisionVertexOut in [[stage_in]],
    constant TrackMatteUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> layerTex [[texture(0)]],
    texture2d<float, access::sample> matteTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 layer = layerTex.sample(samp, in.uv);
    if (u.mode == 0u) {
        return layer;
    }

    float4 matte = matteTex.sample(samp, in.uv);
    float factor = 1.0f;
    if (u.mode == 1u) {
        // alpha
        factor = clamp(matte.a, 0.0f, 1.0f);
    } else if (u.mode == 2u) {
        // alphaInverted
        factor = 1.0f - clamp(matte.a, 0.0f, 1.0f);
    } else if (u.mode == 3u) {
        // luma (Rec.709 on premultiplied matte RGB)
        factor = clamp(dot(matte.rgb, float3(0.2126f, 0.7152f, 0.0722f)), 0.0f, 1.0f);
    } else {
        // lumaInverted
        factor = 1.0f - clamp(dot(matte.rgb, float3(0.2126f, 0.7152f, 0.0722f)), 0.0f, 1.0f);
    }
    return layer * factor;
}
