#include "OpenStarMetalTypes.h"

// Projects a layer quad with 2.5D/3D perspective MVP matrix and movable anchor point.
vertex OpenStarLayerVertexOut openstar_layerVertex(
    uint vid [[vertex_id]],
    constant LayerVertexUniforms &u [[buffer(0)]]
) {
    const float2 corners[4] = {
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

    float2 corner = corners[vid];
    float4 localPos = float4(corner.x * u.halfExtent.x, corner.y * u.halfExtent.y, 0.0f, 1.0f);

    OpenStarLayerVertexOut out;
    out.position = u.mvpMatrix * localPos;
    out.rawUV = uvs[vid];
    out.uv = uvs[vid];
    return out;
}

fragment float4 openstar_layerFragment(
    OpenStarLayerVertexOut in [[stage_in]],
    constant LayerFragmentUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> layerTex [[texture(0)]],
    sampler linearSampler [[sampler(0)]]
) {
    // cropRect = (left, top, right, bottom)
    if (in.rawUV.x < u.cropRect.x || in.rawUV.x > (1.0f - u.cropRect.z) ||
        in.rawUV.y < u.cropRect.y || in.rawUV.y > (1.0f - u.cropRect.w)) {
        return float4(0.0f);
    }

    float4 sampled = layerTex.sample(linearSampler, in.uv);
    float4 straight;
    if (u.inputIsPremultiplied != 0u) {
        float a = clamp(sampled.a, 0.0f, 1.0f);
        straight = a > 1e-5f ? float4(clamp(sampled.rgb / a, 0.0f, 1.0f), a) : float4(0.0f);
    } else {
        straight = clamp(sampled, 0.0f, 1.0f);
    }

    if (u.keyMode == 1u) {
        straight = openstar_applyChromaKey(straight, u.keyColor, u.keyParams);
    } else if (u.keyMode == 2u) {
        straight = openstar_applyLumaKey(straight, u.keyParams, u.invertLuma);
    }

    float finalAlpha = clamp(straight.a * u.opacity, 0.0f, 1.0f);
    return float4(straight.rgb * finalAlpha, finalAlpha);
}
