#include "OpenStarMetalTypes.h"

// Fullscreen quad vertex shader (triangle strip, vertexCount = 4)
vertex OpenStarFullscreenVertexOut openstar_fullscreenVertex(uint vid [[vertex_id]]) {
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
    OpenStarFullscreenVertexOut out;
    out.position = float4(positions[vid], 0.0f, 1.0f);
    out.uv = uvs[vid];
    return out;
}

// MARK: - Hash, Value Noise & SDF Helpers

static inline float openstar_hash21(float2 p) {
    p = fract(p * float2(123.34f, 456.21f));
    p += dot(p, p + 45.32f);
    return fract(p.x * p.y);
}

static inline float openstar_valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0f - 2.0f * f);
    float a = openstar_hash21(i);
    float b = openstar_hash21(i + float2(1.0f, 0.0f));
    float c = openstar_hash21(i + float2(0.0f, 1.0f));
    float d = openstar_hash21(i + float2(1.0f, 1.0f));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float openstar_fbm(float2 p, uint32_t octaves, float evolution) {
    float value = 0.0f;
    float amplitude = 0.5f;
    float2 shift = float2(evolution * 0.37f, evolution * 0.61f);
    uint32_t count = clamp(octaves, 1u, 8u);
    for (uint32_t i = 0u; i < count; ++i) {
        value += amplitude * openstar_valueNoise(p + shift);
        p = p * 2.03f + float2(17.1f, 31.7f);
        amplitude *= 0.5f;
    }
    return clamp(value, 0.0f, 1.0f);
}

static inline float openstar_sampleGradientT(
    float2 uv,
    uint32_t gradientKind,
    float angleRadians,
    float2 center,
    float aspectRatio
) {
    if (gradientKind == 1u) { // radial
        float2 delta = uv - center;
        delta.x *= aspectRatio;
        return clamp(length(delta) * 1.41421356f, 0.0f, 1.0f);
    } else if (gradientKind == 2u) { // angular
        float2 delta = uv - center;
        delta.x *= aspectRatio;
        float theta = atan2(delta.y, delta.x) - angleRadians;
        return fract(theta / 6.28318530718f + 0.5f);
    } else { // linear
        float2 dir = float2(cos(angleRadians), sin(angleRadians));
        float proj = dot(uv - float2(0.5f), dir) + 0.5f;
        return clamp(proj, 0.0f, 1.0f);
    }
}

static inline float4 openstar_evalStops(
    float t,
    uint32_t stopCount,
    constant float4 *stopColors,
    constant float4 *stopPositions
) {
    if (stopCount == 0u) {
        return float4(0.0f);
    }
    if (stopCount == 1u) {
        return stopColors[0];
    }
    uint32_t count = min(stopCount, 8u);
    float pos0 = stopPositions[0][0];
    if (t <= pos0) {
        return stopColors[0];
    }
    for (uint32_t i = 0u; i + 1u < count; ++i) {
        float p0 = stopPositions[i >> 2u][i & 3u];
        float p1 = stopPositions[(i + 1u) >> 2u][(i + 1u) & 3u];
        if (t <= p1) {
            float span = max(1e-5f, p1 - p0);
            return mix(stopColors[i], stopColors[i + 1u], clamp((t - p0) / span, 0.0f, 1.0f));
        }
    }
    return stopColors[count - 1u];
}

static inline float openstar_sdRoundedBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return min(max(q.x, q.y), 0.0f) + length(max(q, 0.0f)) - r;
}

static inline float openstar_sdStar(float2 p, float r, uint32_t points, float innerRatio) {
    float n = float(clamp(points, 3u, 12u));
    float an = 3.14159265359f / n;
    float en = 3.14159265359f / (n * (1.0f - clamp(innerRatio, 0.1f, 0.9f) + 1.0f));
    float2 acs = float2(cos(an), sin(an));
    float2 ecs = float2(cos(en), sin(en));
    float bn = fmod(atan2(p.x, p.y) + 6.28318530718f, 2.0f * an) - an;
    p = length(p) * float2(cos(bn), abs(sin(bn)));
    p -= r * acs;
    p += ecs * clamp(-dot(p, ecs), 0.0f, r * acs.y / ecs.y);
    return length(p) * sign(p.x);
}

static inline float openstar_sdHeart(float2 p) {
    p.x = abs(p.x);
    p.y = -p.y + 0.35f;
    if (p.y + p.x > 1.0f) {
        return sqrt(dot(p - float2(0.25f, 0.75f), p - float2(0.25f, 0.75f))) - 0.35355339f;
    }
    float2 d1 = p - float2(0.0f, 1.0f);
    float2 d2 = p - 0.5f * max(p.x + p.y, 0.0f);
    return sqrt(min(dot(d1, d1), dot(d2, d2))) * sign(p.x - p.y);
}

static inline float openstar_sdPolygon(float2 p, float r, uint32_t sides) {
    float n = float(clamp(sides, 3u, 16u));
    float an = 6.28318530718f / n;
    float angle = atan2(p.x, -p.y);
    float bn = floor(0.5f + angle / an) * an - angle;
    float d = cos(bn) * length(p) - r * cos(an * 0.5f);
    return d;
}

// MARK: - Background Fill Shader (Transparent, Solid, Gradient, Checkerboard, Blurred Mirror)

fragment float4 openstar_backgroundFragment(
    OpenStarFullscreenVertexOut in [[stage_in]],
    constant BackgroundUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> primaryMediaTex [[texture(0)]],
    sampler linearMirroredSampler [[sampler(0)]]
) {
    if (u.mode == 0u) { // transparentAlpha
        return float4(0.0f, 0.0f, 0.0f, 0.0f);
    }
    if (u.mode == 1u) { // solidColor
        float a = clamp(u.solidColor.a, 0.0f, 1.0f);
        return float4(u.solidColor.rgb * a, a);
    }
    if (u.mode == 2u) { // gradient
        float t = openstar_sampleGradientT(in.uv, u.gradientKind, u.angleRadians, u.gradientCenter, u.viewportAspect);
        float4 col = openstar_evalStops(t, u.stopCount, u.stopColors, u.stopPositions);
        float a = clamp(col.a, 0.0f, 1.0f);
        return float4(col.rgb * a, a);
    }
    if (u.mode == 3u) { // checkerboard
        float2 px = in.uv * float2(u.viewportAspect, 1.0f) * max(4.0f, u.checkerSize);
        float2 cell = floor(px);
        float parity = fmod(cell.x + cell.y, 2.0f);
        float3 c = parity < 0.5f ? float3(0.16f) : float3(0.24f);
        return float4(c, 1.0f);
    }

    // mode == 4u: blurredMirrorFill
    float2 texSize = float2(max(1u, primaryMediaTex.get_width()), max(1u, primaryMediaTex.get_height()));
    float radius = max(1.0f, u.blurRadius);
    float2 stepUV = radius / texSize;

    // Cover-scale UV so portrait/landscape fills cleanly before mirrored blur
    float2 centered = in.uv - 0.5f;
    float mediaAspect = texSize.x / texSize.y;
    if (mediaAspect > u.viewportAspect) {
        centered.x *= (u.viewportAspect / mediaAspect);
    } else {
        centered.y *= (mediaAspect / u.viewportAspect);
    }
    float2 baseUV = centered + 0.5f;

    const float2 offsets[9] = {
        float2(-1.0f, -1.0f), float2(0.0f, -1.0f), float2(1.0f, -1.0f),
        float2(-1.0f,  0.0f), float2(0.0f,  0.0f), float2(1.0f,  0.0f),
        float2(-1.0f,  1.0f), float2(0.0f,  1.0f), float2(1.0f,  1.0f)
    };
    const float weights[9] = {
        0.075f, 0.125f, 0.075f,
        0.125f, 0.200f, 0.125f,
        0.075f, 0.125f, 0.075f
    };

    float4 accum = float4(0.0f);
    for (int i = 0; i < 9; ++i) {
        accum += primaryMediaTex.sample(linearMirroredSampler, baseUV + offsets[i] * stepUV) * weights[i];
    }
    // Slight darken so foreground pops over blurred mirror background
    return float4(accum.rgb * 0.85f, 1.0f);
}

// MARK: - Generator Layer Shader (Solid, Gradient, SDF Shapes, Fractal Noise)

fragment float4 openstar_generatorFragment(
    OpenStarFullscreenVertexOut in [[stage_in]],
    constant GeneratorUniforms &u [[buffer(0)]]
) {
    if (u.generatorKind == 0u) { // solidColor
        float a = clamp(u.colorA.a, 0.0f, 1.0f);
        return float4(u.colorA.rgb * a, a);
    }
    if (u.generatorKind == 1u) { // gradient
        float t = openstar_sampleGradientT(in.uv, u.gradientKind, u.angleRadians, u.center, u.aspectRatio);
        float4 col = mix(u.colorA, u.colorB, t);
        float a = clamp(col.a, 0.0f, 1.0f);
        return float4(col.rgb * a, a);
    }
    if (u.generatorKind == 3u) { // fractalNoise
        float scale = max(0.5f, u.paramB);
        float2 p = (in.uv - 0.5f) * float2(u.aspectRatio, 1.0f) * scale;
        float n = openstar_fbm(p, u.octaves, u.evolution);
        float4 col = mix(u.colorA, u.colorB, n);
        float a = clamp(col.a, 0.0f, 1.0f);
        return float4(col.rgb * a, a);
    }

    // generatorKind == 2u: SDF Shape
    float2 p = (in.uv - 0.5f) * 2.0f;
    p.x *= u.aspectRatio;
    float minExtent = min(u.aspectRatio, 1.0f) * 0.8f;
    float sd = 1.0f;

    switch (u.shapeKind) {
        case 0u: // circle
            sd = length(p) - minExtent;
            break;
        case 1u: // roundedRect
            sd = openstar_sdRoundedBox(p, float2(minExtent), clamp(u.paramA, 0.0f, 0.5f) * minExtent);
            break;
        case 2u: // star
            sd = openstar_sdStar(p, minExtent, uint32_t(max(3.0f, round(u.paramA))), u.paramB);
            break;
        case 3u: // heart
            sd = openstar_sdHeart(p / max(0.2f, minExtent)) * minExtent;
            break;
        case 4u: // triangle
            sd = openstar_sdPolygon(p, minExtent, 3u);
            break;
        case 5u: // polygon
            sd = openstar_sdPolygon(p, minExtent, uint32_t(max(3.0f, round(u.paramA))));
            break;
        case 6u: // linearWipe
            sd = in.uv.x - clamp(u.paramA, 0.0f, 1.0f);
            break;
        case 7u: { // radialWipe
            float angle = atan2(p.x, -p.y);
            float norm = fract(angle / 6.28318530718f);
            sd = norm - clamp(u.paramA, 0.0f, 1.0f);
            break;
        }
        default:
            sd = length(p) - minExtent;
            break;
    }

    float aa = 0.008f;
    float fillMask = 1.0f - smoothstep(-aa, aa, sd);
    float4 outStraight = float4(u.colorA.rgb, u.colorA.a * fillMask);

    if (u.strokeWidth > 0.0005f) {
        float halfStroke = u.strokeWidth * 0.5f;
        float strokeMask = 1.0f - smoothstep(halfStroke - aa, halfStroke + aa, abs(sd));
        float3 blendedRGB = mix(outStraight.rgb, u.strokeColor.rgb, strokeMask * u.strokeColor.a);
        float blendedA = max(outStraight.a, strokeMask * u.strokeColor.a);
        outStraight = float4(blendedRGB, blendedA);
    }
    return float4(outStraight.rgb * outStraight.a, outStraight.a);
}

// MARK: - Zero-Copy Bi-Planar NV12 (420YpCbCr8) -> BGRA Compute Kernel

kernel void openstar_nv12ToRGBAKernel(
    texture2d<float, access::read> yTex [[texture(0)]],
    texture2d<float, access::read> cbCrTex [[texture(1)]],
    texture2d<float, access::write> outTex [[texture(2)]],
    constant NV12ConversionUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) {
        return;
    }

    float ySample = yTex.read(gid).r;
    uint2 chromaCoord = uint2(gid.x >> 1u, gid.y >> 1u);
    chromaCoord.x = min(chromaCoord.x, cbCrTex.get_width() - 1u);
    chromaCoord.y = min(chromaCoord.y, cbCrTex.get_height() - 1u);
    float2 cbCrSample = cbCrTex.read(chromaCoord).rg - float2(0.5f, 0.5f);

    float y = (u.isFullRange != 0u) ? ySample : clamp((ySample - (16.0f / 255.0f)) * (255.0f / 219.0f), 0.0f, 1.0f);
    float cb = (u.isFullRange != 0u) ? cbCrSample.x : cbCrSample.x * (255.0f / 224.0f);
    float cr = (u.isFullRange != 0u) ? cbCrSample.y : cbCrSample.y * (255.0f / 224.0f);

    // BT.709 matrix
    float r = y + 1.5748f * cr;
    float g = y - 0.187324f * cb - 0.468124f * cr;
    float b = y + 1.8556f * cb;

    float3 rgb = clamp(float3(r, g, b), 0.0f, 1.0f);
    outTex.write(float4(rgb, 1.0f), gid);
}
