#include "OpenStarMotionTypes.h"

vertex OpenStarMotionVertexOut openstar_motionFullscreenVertex(uint vid [[vertex_id]]) {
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
    OpenStarMotionVertexOut out;
    out.position = float4(positions[vid & 3u], 0.0f, 1.0f);
    out.uv = uvs[vid & 3u];
    return out;
}

static inline float2 openstar_rotate2D(float2 v, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return float2(v.x * c - v.y * s, v.x * s + v.y * c);
}

static inline float4 openstar_sampleAspectRotated(
    texture2d<float, access::sample> tex,
    sampler samp,
    float2 uv,
    float angle,
    float aspect
) {
    float2 centered = uv - float2(0.5f);
    centered.x *= max(1e-4f, aspect);
    float2 rotated = openstar_rotate2D(centered, angle);
    rotated.x /= max(1e-4f, aspect);
    return openstar_motionSampleMirrored(tex, samp, rotated + float2(0.5f));
}

fragment float4 openstar_transitionFragment(
    OpenStarMotionVertexOut in [[stage_in]],
    constant ClipTransitionUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> texA [[texture(0)]],
    texture2d<float, access::sample> texB [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float p = clamp(u.progress, 0.0f, 1.0f);
    float rawP = clamp(u.rawProgress, 0.0f, 1.0f);
    float aspect = max(1e-4f, u.aspectRatio);

    // 0: crossfade
    if (u.kind == 0u) {
        float4 a = texA.sample(samp, in.uv);
        float4 b = texB.sample(samp, in.uv);
        return mix(a, b, p);
    }

    // 1: dipToBlack, 2: dipToWhite
    if (u.kind == 1u || u.kind == 2u) {
        float3 dipColor = (u.kind == 2u) ? float3(1.0f) : float3(0.0f);
        if (p < 0.5f) {
            float4 a = texA.sample(samp, in.uv);
            float t = clamp(p * 2.0f, 0.0f, 1.0f);
            return mix(a, float4(dipColor, a.a), t);
        } else {
            float4 b = texB.sample(samp, in.uv);
            float t = clamp((p - 0.5f) * 2.0f, 0.0f, 1.0f);
            return mix(float4(dipColor, b.a), b, t);
        }
    }

    // 3: directionalWipe
    if (u.kind == 3u) {
        float2 dir = float2(cos(u.angleRadians), sin(u.angleRadians));
        float halfSpan = 0.5f * (abs(dir.x) + abs(dir.y));
        float proj = dot(in.uv - float2(0.5f), dir) / max(1e-4f, halfSpan); // [-1, 1]
        float normProj = clamp(proj * 0.5f + 0.5f, 0.0f, 1.0f);
        float f = clamp(u.feather, 0.002f, 0.45f);
        float edge = mix(-f, 1.0f + f, p);
        float maskB = 1.0f - smoothstep(edge - f, edge + f, normProj);
        float4 a = texA.sample(samp, in.uv);
        float4 b = texB.sample(samp, in.uv);
        return mix(a, b, maskB);
    }

    // 4: slidePush
    if (u.kind == 4u) {
        float2 dir = float2(cos(u.angleRadians), sin(u.angleRadians));
        float blurPeak = sin(p * 3.14159265f) * u.blurStrength;
        float2 uvBaseA = in.uv - dir * p;
        float2 uvBaseB = in.uv + dir * (1.0f - p);
        float onB = (uvBaseB.x >= 0.0f && uvBaseB.x <= 1.0f && uvBaseB.y >= 0.0f && uvBaseB.y <= 1.0f) ? 1.0f : 0.0f;
        float2 sampleBaseUV = (onB > 0.5f) ? uvBaseB : uvBaseA;

        float4 accum = float4(0.0f);
        for (int i = -2; i <= 2; ++i) {
            float2 off = dir * (float(i) * blurPeak * 0.012f);
            float2 suv = clamp(sampleBaseUV + off, 0.0f, 1.0f);
            accum += (onB > 0.5f) ? texB.sample(samp, suv) : texA.sample(samp, suv);
        }
        return accum * 0.2f;
    }

    // 5: zoomBlurWhip
    if (u.kind == 5u) {
        float peak = sin(rawP * 3.14159265f);
        float scaleA = mix(1.0f, 2.35f, p);
        float scaleB = mix(0.45f, 1.0f, p);
        float2 d = in.uv - float2(0.5f);
        float radialBlur = peak * max(0.01f, u.blurStrength) * 0.09f;

        float4 sumA = float4(0.0f);
        float4 sumB = float4(0.0f);
        for (int i = 0; i < 12; ++i) {
            float frac = (float(i) / 11.0f) - 0.5f;
            float tapZoom = 1.0f + frac * radialBlur;
            float2 uvA = float2(0.5f) + (d / max(0.2f, scaleA)) * tapZoom;
            float2 uvB = float2(0.5f) + (d / max(0.2f, scaleB)) * tapZoom;
            sumA += openstar_motionSampleMirrored(texA, samp, uvA);
            sumB += openstar_motionSampleMirrored(texB, samp, uvB);
        }
        float4 avgA = sumA / 12.0f;
        float4 avgB = sumB / 12.0f;
        float crossBlend = smoothstep(0.32f, 0.68f, p);
        return mix(avgA, avgB, crossBlend);
    }

    // 6: spinWhip
    if (u.kind == 6u) {
        float dirSign = (u.flag != 0u) ? 1.0f : -1.0f;
        float peak = sin(rawP * 3.14159265f);
        float angleA = dirSign * p * 3.14159265f;
        float angleB = -dirSign * (1.0f - p) * 3.14159265f;
        float blurArc = peak * max(0.01f, u.blurStrength) * 0.22f;

        float4 sumA = float4(0.0f);
        float4 sumB = float4(0.0f);
        for (int i = 0; i < 10; ++i) {
            float frac = (float(i) / 9.0f) - 0.5f;
            float dTheta = frac * blurArc * dirSign;
            sumA += openstar_sampleAspectRotated(texA, samp, in.uv, angleA + dTheta, aspect);
            sumB += openstar_sampleAspectRotated(texB, samp, in.uv, angleB + dTheta, aspect);
        }
        float crossBlend = smoothstep(0.35f, 0.65f, p);
        return mix(sumA * 0.1f, sumB * 0.1f, crossBlend);
    }

    // 7: cubeFlip3D (flag == 0 horizontal Y-axis, flag == 1 vertical X-axis)
    if (u.kind == 7u) {
        float theta = p * 1.57079633f; // 0 .. pi/2
        float cosT = max(0.001f, cos(theta));
        float sinT = max(0.001f, sin(theta));
        bool vertical = (u.flag != 0u);

        float coord = vertical ? in.uv.y : in.uv.x;
        float ortho = vertical ? in.uv.x : in.uv.y;

        // Projected seam x_s separates shrinking face A [0, seam] and revealing face B [seam, 1].
        float seam = cosT / (cosT + sinT);
        float4 bg = float4(0.03f, 0.03f, 0.05f, 1.0f);

        if (coord <= seam) {
            float faceU = coord / max(1e-4f, seam);
            float perspectiveScale = mix(1.0f, 1.0f + 0.26f * sinT, faceU);
            float faceV = (ortho - 0.5f) * perspectiveScale + 0.5f;
            if (faceV < 0.0f || faceV > 1.0f) {
                return bg;
            }
            float2 suv = vertical ? float2(faceV, faceU) : float2(faceU, faceV);
            float4 sampled = texA.sample(samp, clamp(suv, 0.0f, 1.0f));
            float shade = 0.55f + 0.45f * cos(theta);
            return float4(sampled.rgb * shade, sampled.a);
        } else {
            float faceU = (coord - seam) / max(1e-4f, 1.0f - seam);
            float perspectiveScale = mix(1.0f + 0.26f * cosT, 1.0f, faceU);
            float faceV = (ortho - 0.5f) * perspectiveScale + 0.5f;
            if (faceV < 0.0f || faceV > 1.0f) {
                return bg;
            }
            float2 suv = vertical ? float2(faceV, faceU) : float2(faceU, faceV);
            float4 sampled = texB.sample(samp, clamp(suv, 0.0f, 1.0f));
            float shade = 0.55f + 0.45f * sin(theta);
            return float4(sampled.rgb * shade, sampled.a);
        }
    }

    // 8: flashCut
    float4 base = (rawP < 0.5f) ? texA.sample(samp, in.uv) : texB.sample(samp, in.uv);
    float distMid = abs(rawP - 0.5f) * 2.0f;
    float flashAmount = pow(max(0.0f, 1.0f - distMid), 1.8f) * clamp(u.flashColor.a, 0.0f, 1.0f);
    float3 flashed = clamp(base.rgb + u.flashColor.rgb * flashAmount * 1.35f, 0.0f, 1.0f);
    return float4(flashed, base.a);
}

kernel void openstar_frameBlendKernel(
    texture2d<float, access::read> texA [[texture(0)]],
    texture2d<float, access::read> texB [[texture(1)]],
    texture2d<float, access::write> outTex [[texture(2)]],
    constant FrameBlendUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) {
        return;
    }
    uint2 coordA = uint2(min(gid.x, max(1u, texA.get_width()) - 1u), min(gid.y, max(1u, texA.get_height()) - 1u));
    uint2 coordB = uint2(min(gid.x, max(1u, texB.get_width()) - 1u), min(gid.y, max(1u, texB.get_height()) - 1u));
    float4 a = texA.read(coordA);
    float4 b = texB.read(coordB);
    outTex.write(mix(a, b, clamp(u.alpha, 0.0f, 1.0f)), gid);
}

kernel void openstar_opticalFlowBidirectionalWarp(
    texture2d<float, access::sample> texA [[texture(0)]],
    texture2d<float, access::sample> texB [[texture(1)]],
    texture2d<float, access::sample> flowFwdTex [[texture(2)]],
    texture2d<float, access::sample> flowBwdTex [[texture(3)]],
    texture2d<float, access::write> outTex [[texture(4)]],
    sampler samp [[sampler(0)]],
    constant OpticalFlowWarpUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) {
        return;
    }

    float alpha = clamp(u.alpha, 0.0f, 1.0f);
    float2 uv = (float2(gid) + 0.5f) * u.invTextureSize;

    float2 fwd = flowFwdTex.sample(samp, uv).xy;
    fwd.y *= u.flowSignY;
    float2 fwdNorm = fwd * u.flowScale * u.invTextureSize;

    // Warp along motion vector from Frame A -> B and Frame B -> A
    float2 uvA = clamp(uv - fwdNorm * alpha, 0.0f, 1.0f);
    float4 sampleA = texA.sample(samp, uvA);

    if (u.hasBackwardFlow == 0u) {
        float2 uvBApprox = clamp(uv + fwdNorm * (1.0f - alpha), 0.0f, 1.0f);
        float4 sampleB = texB.sample(samp, uvBApprox);
        outTex.write(mix(sampleA, sampleB, alpha), gid);
        return;
    }

    float2 bwd = flowBwdTex.sample(samp, uv).xy;
    bwd.y *= u.flowSignY;
    float2 bwdNorm = bwd * u.flowScale * u.invTextureSize;

    float2 uvB = clamp(uv - bwdNorm * (1.0f - alpha), 0.0f, 1.0f);
    float4 sampleB = texB.sample(samp, uvB);

    // Forward-backward consistency at displaced position detects disocclusions
    float2 bwdAtTarget = flowBwdTex.sample(samp, clamp(uv + fwdNorm * (1.0f - alpha), 0.0f, 1.0f)).xy;
    bwdAtTarget.y *= u.flowSignY;
    float consistency = length(fwd + bwdAtTarget) * abs(u.flowScale);
    float occGate = smoothstep(u.occlusionThreshold, u.occlusionThreshold * 2.5f + 0.5f, consistency);

    float wA = (1.0f - alpha) * mix(1.0f, 0.2f, occGate * alpha);
    float wB = alpha * mix(1.0f, 0.2f, occGate * (1.0f - alpha));
    float wSum = max(1e-4f, wA + wB);
    outTex.write((sampleA * wA + sampleB * wB) / wSum, gid);
}
