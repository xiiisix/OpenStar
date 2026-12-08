#include "OpenStarShadersTypes.h"

vertex OpenStarFXVertexOut openstar_fxFullscreenVertex(uint vid [[vertex_id]]) {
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
    OpenStarFXVertexOut out;
    out.position = float4(positions[vid], 0.0f, 1.0f);
    out.uv = uvs[vid];
    return out;
}

// #1 Motion Tile (Mirrored/Repeat)
fragment float4 openstar_motionTile(
    OpenStarFXVertexOut in [[stage_in]],
    constant MotionTileUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float tw = max(0.02f, u.tileWidth);
    float th = max(0.02f, u.tileHeight);

    float2 delta = in.uv - u.center;
    delta = openstar_fxRotate2D(delta, u.phaseRadians, u.aspectRatio);
    float2 tiledUV = delta / float2(tw, th) + 0.5f;

    float4 effected = openstar_fxSampleUV(inputTex, samp, tiledUV, u.mirrorEdges);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #2 Camera Shake / Procedural Wiggle
fragment float4 openstar_cameraShake(
    OpenStarFXVertexOut in [[stage_in]],
    constant CameraShakeUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    if (u.amplitude <= 1e-5f || u.mixAmount <= 1e-5f) {
        return orig;
    }

    uint32_t sampleCount = clamp(u.motionBlurSamples, 1u, 32u);
    float shutterDuration = 1.0f / max(12.0f, u.frequency * 4.0f);
    float seedBase = float(u.seed) * 17.13f;

    float4 accum = float4(0.0f);
    for (uint32_t i = 0u; i < sampleCount; ++i) {
        float frac = (sampleCount == 1u) ? 0.0f : (float(i) / float(sampleCount - 1u) - 0.5f);
        float t = (u.timeSeconds + frac * shutterDuration) * u.frequency;

        float nx = openstar_fxSmoothNoise1D(t + seedBase + 1.1f) * 0.65f
                 + openstar_fxSmoothNoise1D(t * 2.13f + seedBase + 9.7f) * 0.35f;
        float ny = openstar_fxSmoothNoise1D(t + seedBase + 23.4f) * 0.65f
                 + openstar_fxSmoothNoise1D(t * 2.27f + seedBase + 41.2f) * 0.35f;
        float nRot = openstar_fxSmoothNoise1D(t * 1.17f + seedBase + 71.9f);
        float nZoom = openstar_fxSmoothNoise1D(t * 1.43f + seedBase + 113.5f);
        float nSkew = openstar_fxSmoothNoise1D(t * 1.31f + seedBase + 157.3f);

        float2 p = in.uv - 0.5f;
        float zoom = max(0.25f, 1.0f + nZoom * u.amplitude * u.zoomWeight * 0.35f);
        p /= zoom;

        float skewAmt = nSkew * u.amplitude * u.skewWeight * 0.18f;
        p += float2(p.y * skewAmt, p.x * skewAmt * 0.5f);

        float rotAngle = nRot * u.amplitude * u.rotWeight * 0.35f;
        p = openstar_fxRotate2D(p, rotAngle, u.aspectRatio);

        float2 shift = float2(nx * u.xWeight, ny * u.yWeight) * (u.amplitude * 0.18f);
        float2 sampleUV = p + 0.5f + shift;
        accum += openstar_fxSampleUV(inputTex, samp, sampleUV, 1u);
    }

    float4 effected = accum / float(sampleCount);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #3 Twitch / Jitter
fragment float4 openstar_twitchJitter(
    OpenStarFXVertexOut in [[stage_in]],
    constant TwitchJitterUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float bucket = floor(u.timeSeconds * max(0.1f, u.speed));
    float s = float(u.seed) * 0.37f;

    float gate = smoothstep(0.55f, 0.98f, openstar_fxHash11(bucket * 1.91f + s));
    float spike = gate * u.amount;
    if (spike <= 1e-5f) {
        return orig;
    }

    float rx = openstar_fxHash11(bucket * 3.17f + s + 5.0f) * 2.0f - 1.0f;
    float ry = openstar_fxHash11(bucket * 5.23f + s + 11.0f) * 2.0f - 1.0f;
    float rz = openstar_fxHash11(bucket * 7.41f + s + 19.0f);

    float scale = max(0.35f, 1.0f + rz * spike * u.scaleSpike * 0.45f);
    float2 baseUV = (in.uv - 0.5f) / scale + 0.5f + float2(rx, ry) * (spike * u.positionSpike * 0.16f);

    float2 splitVec = normalize(float2(rx + 0.01f, ry + 0.01f)) * (spike * u.rgbSplit * 0.035f);
    float4 rCol = openstar_fxSampleUV(inputTex, samp, baseUV + splitVec, 1u);
    float4 gCol = openstar_fxSampleUV(inputTex, samp, baseUV, 1u);
    float4 bCol = openstar_fxSampleUV(inputTex, samp, baseUV - splitVec, 1u);

    float3 rgb = float3(rCol.r, gCol.g, bCol.b);
    float flash = spike * u.exposureFlash * 0.65f;
    rgb = clamp(rgb * (1.0f + flash) + flash * 0.12f, 0.0f, 1.0f);

    float4 effected = float4(rgb, gCol.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #4 Directional Motion Blur & Radial Zoom Blur
fragment float4 openstar_directionalRadialBlur(
    OpenStarFXVertexOut in [[stage_in]],
    constant MotionZoomBlurUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    uint32_t sampleCount = clamp(u.samples, 1u, 32u);
    if (u.distance <= 1e-5f || sampleCount == 1u) {
        return orig;
    }

    float4 accum = float4(0.0f);
    if (u.mode == 0u) { // directional
        float2 dir = float2(cos(u.angleRadians), sin(u.angleRadians)) * (u.distance * 0.15f);
        dir.x /= max(1e-4f, u.aspectRatio);
        for (uint32_t i = 0u; i < sampleCount; ++i) {
            float offset = (float(i) / float(sampleCount - 1u)) - 0.5f;
            accum += openstar_fxSampleUV(inputTex, samp, in.uv + dir * offset, 1u);
        }
    } else { // radialZoom
        float2 toCenter = u.center - in.uv;
        float strength = u.distance * 0.45f;
        for (uint32_t i = 0u; i < sampleCount; ++i) {
            float t = (float(i) / float(sampleCount - 1u)) * strength;
            accum += openstar_fxSampleUV(inputTex, samp, in.uv + toCenter * t, 1u);
        }
    }

    float4 effected = accum / float(sampleCount);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #5 Spin / Swirl Transition
fragment float4 openstar_spinSwirl(
    OpenStarFXVertexOut in [[stage_in]],
    constant SpinSwirlUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    int sampleCount = (u.radialBlur > 0.01f) ? 12 : 1;

    float2 rel = in.uv - u.center;
    float2 relAspect = float2(rel.x * u.aspectRatio, rel.y);
    float dist = length(relAspect);

    float4 accum = float4(0.0f);
    for (int i = 0; i < sampleCount; ++i) {
        float blurOffset = (sampleCount == 1) ? 0.0f : ((float(i) / float(sampleCount - 1)) - 0.5f) * u.radialBlur * 0.35f;
        float theta = u.angleRadians + blurOffset + u.swirlStrength * 3.14159265f * max(0.0f, 1.0f - dist);
        float2 spun = openstar_fxRotate2D(rel, theta, u.aspectRatio) + u.center;
        accum += openstar_fxSampleUV(inputTex, samp, spun, u.mirrorEdges);
    }

    float4 effected = accum / float(sampleCount);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}
