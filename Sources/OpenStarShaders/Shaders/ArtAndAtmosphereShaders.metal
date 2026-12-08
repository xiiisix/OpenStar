#include "OpenStarShadersTypesPart3.h"

// #40 Kuwahara Oil Paint (4-quadrant minimum-variance painterly filter)
fragment float4 openstar_kuwaharaOilPaint(
    OpenStarFXVertexOut in [[stage_in]],
    constant KuwaharaOilPaintUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    int r = clamp(int(u.radius), 2, 8);
    float2 texel = 1.0f / float2(max(1u, inputTex.get_width()), max(1u, inputTex.get_height()));

    float3 mean[4] = { float3(0.0f), float3(0.0f), float3(0.0f), float3(0.0f) };
    float3 sqMean[4] = { float3(0.0f), float3(0.0f), float3(0.0f), float3(0.0f) };

    const int2 qMin[4] = { int2(-r, -r), int2(0, -r), int2(-r, 0), int2(0, 0) };
    const int2 qMax[4] = { int2( 0,  0), int2(r,  0), int2( 0, r), int2(r, r) };
    float nSamples = float((r + 1) * (r + 1));

    for (int q = 0; q < 4; ++q) {
        for (int j = qMin[q].y; j <= qMax[q].y; ++j) {
            for (int i = qMin[q].x; i <= qMax[q].x; ++i) {
                float3 c = inputTex.sample(samp, clamp(in.uv + float2(float(i), float(j)) * texel, 0.0f, 1.0f)).rgb;
                mean[q] += c;
                sqMean[q] += c * c;
            }
        }
        mean[q] /= nSamples;
        sqMean[q] = abs(sqMean[q] / nSamples - mean[q] * mean[q]);
    }

    float bestVar = 1e9f;
    float3 bestMean = orig.rgb;
    for (int q = 0; q < 4; ++q) {
        float v = sqMean[q].r + sqMean[q].g + sqMean[q].b;
        if (v < bestVar) {
            bestVar = v;
            bestMean = mean[q];
        }
    }

    float3 painted = mix(orig.rgb, bestMean, clamp(0.45f + u.sharpness * 0.55f, 0.0f, 1.0f));
    float luma = openstar_fxLuma(painted);
    painted = clamp(mix(float3(luma), painted, u.saturationBoost), 0.0f, 1.0f);
    return mix(orig, float4(painted, orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #41 Thermal Infrared Camera
fragment float4 openstar_thermalInfrared(
    OpenStarFXVertexOut in [[stage_in]],
    constant ThermalInfraredUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float raw = openstar_fxLuma(orig.rgb);
    float t = clamp((raw - 0.5f) * u.contrast + 0.5f + u.heatShift, 0.0f, 1.0f);

    float3 thermal;
    if (u.palette == 1u) { // Predator
        float3 c0 = float3(0.05f, 0.05f, 0.45f);
        float3 c1 = float3(0.0f, 0.85f, 0.4f);
        float3 c2 = float3(1.0f, 0.92f, 0.1f);
        float3 c3 = float3(1.0f, 0.12f, 0.08f);
        if (t < 0.33f) thermal = mix(c0, c1, t / 0.33f);
        else if (t < 0.66f) thermal = mix(c1, c2, (t - 0.33f) / 0.33f);
        else thermal = mix(c2, c3, (t - 0.66f) / 0.34f);
    } else if (u.palette == 2u) { // Night Vision
        float scan = 0.9f + 0.1f * sin(in.uv.y * 420.0f);
        thermal = float3(t * 0.18f, pow(t, 0.78f), t * 0.25f) * scan;
    } else if (u.palette == 3u) { // Plasma
        float3 c0 = float3(0.05f, 0.03f, 0.53f);
        float3 c1 = float3(0.79f, 0.28f, 0.47f);
        float3 c2 = float3(0.94f, 0.97f, 0.13f);
        thermal = (t < 0.5f) ? mix(c0, c1, t * 2.0f) : mix(c1, c2, (t - 0.5f) * 2.0f);
    } else { // Ironbow
        float3 c0 = float3(0.04f, 0.0f, 0.18f);
        float3 c1 = float3(0.55f, 0.04f, 0.52f);
        float3 c2 = float3(0.96f, 0.45f, 0.08f);
        float3 c3 = float3(1.0f, 0.98f, 0.78f);
        if (t < 0.35f) thermal = mix(c0, c1, t / 0.35f);
        else if (t < 0.72f) thermal = mix(c1, c2, (t - 0.35f) / 0.37f);
        else thermal = mix(c2, c3, (t - 0.72f) / 0.28f);
    }

    return mix(orig, float4(clamp(thermal, 0.0f, 1.0f), orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #42 Pencil Sketch & Charcoal
fragment float4 openstar_pencilSketch(
    OpenStarFXVertexOut in [[stage_in]],
    constant PencilSketchUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 texel = 1.0f / float2(max(1u, inputTex.get_width()), max(1u, inputTex.get_height()));

    float lC = openstar_fxLuma(orig.rgb);
    float lR = openstar_fxLuma(inputTex.sample(samp, in.uv + float2(texel.x, 0.0f)).rgb);
    float lU = openstar_fxLuma(inputTex.sample(samp, in.uv + float2(0.0f, texel.y)).rgb);
    float edge = clamp(length(float2(lR - lC, lU - lC)) * 4.5f * u.edgeStrength, 0.0f, 1.0f);

    float freq = 180.0f * max(0.2f, u.strokeDensity);
    float hatch1 = 0.5f + 0.5f * sin((in.uv.x + in.uv.y) * freq);
    float hatch2 = 0.5f + 0.5f * sin((in.uv.x - in.uv.y) * freq * 1.1f);
    float shadowHatch = (lC < 0.55f ? hatch1 * 0.65f : 1.0f) * (lC < 0.28f ? hatch2 * 0.7f : 1.0f);

    float inkWeight = clamp(max(edge, (1.0f - lC) * (1.0f - shadowHatch * 0.5f)), 0.0f, 1.0f);
    float3 paperWithInk = mix(u.paperTint.rgb, u.inkColor.rgb, inkWeight);
    float3 finalRGB = mix(paperWithInk, orig.rgb * paperWithInk, clamp(u.colorBlend, 0.0f, 1.0f));

    return mix(orig, float4(clamp(finalRGB, 0.0f, 1.0f), orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #43 Emboss & Metallic Relief
fragment float4 openstar_embossRelief(
    OpenStarFXVertexOut in [[stage_in]],
    constant EmbossReliefUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 texel = 1.0f / float2(max(1u, inputTex.get_width()), max(1u, inputTex.get_height()));
    float2 dir = float2(cos(u.angleRadians), sin(u.angleRadians)) * texel * max(0.5f, u.depth * 2.5f);

    float lPlus = openstar_fxLuma(inputTex.sample(samp, clamp(in.uv + dir, 0.0f, 1.0f)).rgb);
    float lMinus = openstar_fxLuma(inputTex.sample(samp, clamp(in.uv - dir, 0.0f, 1.0f)).rgb);
    float relief = 0.5f + (lPlus - lMinus) * u.depth * 3.0f;

    float3 embossRGB;
    if (u.metallic != 0u) {
        float chrome = clamp(abs(relief - 0.5f) * 2.2f + 0.25f * sin(relief * 6.28318f), 0.0f, 1.0f);
        embossRGB = float3(chrome * 0.92f, chrome * 0.96f, chrome * 1.04f);
    } else {
        embossRGB = float3(clamp(relief, 0.0f, 1.0f));
    }

    float3 blended = mix(embossRGB, orig.rgb * clamp(relief * 1.5f, 0.2f, 2.0f), clamp(u.ambient, 0.0f, 1.0f));
    return mix(orig, float4(clamp(blended, 0.0f, 1.0f), orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #44 Tilt-Shift Miniature Blur
fragment float4 openstar_tiltShiftBlur(
    OpenStarFXVertexOut in [[stage_in]],
    constant TiltShiftBlurUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 delta = in.uv - u.focusCenter;
    float2 normal = float2(-sin(u.angleRadians), cos(u.angleRadians));
    float bandDist = abs(dot(delta, normal));

    float blurMask = smoothstep(u.focusWidth * 0.4f, u.focusWidth + 0.22f, bandDist);
    float radiusUV = blurMask * u.blurStrength * 0.022f;

    float4 accum = orig;
    if (radiusUV > 1e-4f) {
        const float2 ring[8] = {
            float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1),
            float2(0.707f, 0.707f), float2(-0.707f, 0.707f), float2(0.707f, -0.707f), float2(-0.707f, -0.707f)
        };
        float4 sum = orig;
        for (int i = 0; i < 8; ++i) {
            float2 off = float2(ring[i].x / max(1e-4f, u.aspectRatio), ring[i].y) * radiusUV;
            sum += inputTex.sample(samp, clamp(in.uv + off, 0.0f, 1.0f));
        }
        accum = sum / 9.0f;
    }

    float luma = openstar_fxLuma(accum.rgb);
    float3 vivid = clamp(mix(float3(luma), accum.rgb, u.saturationBoost), 0.0f, 1.0f);
    return mix(orig, float4(vivid, orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #45 Bokeh Blur (golden-angle polygonal disc aperture)
fragment float4 openstar_bokehBlur(
    OpenStarFXVertexOut in [[stage_in]],
    constant BokehBlurUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    if (u.radius <= 1e-4f) {
        return orig;
    }

    const int kSamples = 16;
    const float kGoldenAngle = 2.39996323f;
    float maxRadius = u.radius * 0.032f;
    float blades = float(clamp(u.apertureBlades, 5u, 9u));

    float3 accumRGB = float3(0.0f);
    float weightSum = 0.0f;

    for (int i = 0; i < kSamples; ++i) {
        float frac = sqrt((float(i) + 0.5f) / float(kSamples));
        float theta = float(i) * kGoldenAngle;
        float polyMod = cos(3.14159265f / blades) / cos(fmod(theta, 6.2831853f / blades) - 3.14159265f / blades);
        float r = frac * maxRadius * clamp(polyMod, 0.8f, 1.15f);

        float2 off = float2(cos(theta) * r / max(1e-4f, u.aspectRatio), sin(theta) * r);
        float3 s = inputTex.sample(samp, clamp(in.uv + off, 0.0f, 1.0f)).rgb;
        float luma = openstar_fxLuma(s);
        float highlightW = 1.0f + max(0.0f, luma - u.threshold) * u.highlightBoost * 5.0f;
        accumRGB += s * highlightW;
        weightSum += highlightW;
    }

    float3 bokeh = accumRGB / max(1e-4f, weightSum);
    return mix(orig, float4(clamp(bokeh, 0.0f, 1.0f), orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #46 Hyper Kaleido Tunnel
fragment float4 openstar_kaleidoTunnel(
    OpenStarFXVertexOut in [[stage_in]],
    constant KaleidoTunnelUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 d = in.uv - u.center;
    float r = max(0.002f, length(d));
    float theta = atan2(d.y, d.x) + u.twist * (1.0f / (r + 0.25f));

    float segs = float(clamp(u.segments, 3u, 24u));
    float sector = 6.2831853f / segs;
    float a = fmod(abs(theta), sector);
    if (a > sector * 0.5f) {
        a = sector - a;
    }

    float depth = log(r) - u.timeSeconds * u.zoomSpeed * 0.65f;
    float2 tunnelUV = openstar_fxMirrorUV(float2(a / (sector * 0.5f), depth * 0.45f));
    float4 sampled = inputTex.sample(samp, tunnelUV);

    float fog = exp(-r * (1.5f + (1.0f - u.depthFog) * 6.0f)) * u.depthFog;
    float3 rgb = mix(sampled.rgb, float3(0.0f), clamp(fog, 0.0f, 0.92f));
    return mix(orig, float4(rgb, orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #47 Laser Scan & Cyber Grid
fragment float4 openstar_laserScanSweep(
    OpenStarFXVertexOut in [[stage_in]],
    constant LaserScanSweepUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float phase = fract(u.timeSeconds * u.speed * 0.35f);
    float width = max(0.002f, u.lineWidth);

    float beam = 0.0f;
    if (u.mode == 0u) { // horizontalScan
        float dist = abs(in.uv.y - phase);
        beam = exp(-pow(dist / width, 2.0f));
    } else if (u.mode == 1u) { // verticalScan
        float dist = abs(in.uv.x - phase);
        beam = exp(-pow(dist / width, 2.0f));
    } else if (u.mode == 2u) { // cyberGrid
        float2 g = fract(in.uv * float2(10.0f, 10.0f) + float2(0.0f, phase));
        float dx = min(g.x, 1.0f - g.x);
        float dy = min(g.y, 1.0f - g.y);
        beam = max(exp(-pow(dx / (width * 4.0f), 2.0f)), exp(-pow(dy / (width * 4.0f), 2.0f)));
    } else { // radarRing
        float r = length((in.uv - 0.5f) * float2(u.aspectRatio, 1.0f));
        float dist = abs(r - phase * 0.95f);
        beam = exp(-pow(dist / width, 2.0f));
    }

    float3 rgb = clamp(orig.rgb + u.laserColor.rgb * beam * u.glowIntensity, 0.0f, 1.0f);
    return mix(orig, float4(rgb, orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #48 Rain Glass & Condensation
fragment float4 openstar_rainGlass(
    OpenStarFXVertexOut in [[stage_in]],
    constant RainGlassUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 gridScale = float2(12.0f, 7.0f) * max(0.2f, u.dropDensity);
    float2 st = in.uv * gridScale;
    float t = u.timeSeconds * u.streakSpeed;

    float colId = floor(st.x);
    float colSeed = openstar_fxHash11(colId * 37.13f);
    st.y += t * (0.4f + colSeed * 0.8f) + colSeed * 10.0f;

    float2 cellID = floor(st);
    float2 cellUV = fract(st) - 0.5f;
    float cellSeed = openstar_fxHash21(cellID);

    float2 dropOffset = float2((cellSeed - 0.5f) * 0.45f, sin(t + cellSeed * 6.28f) * 0.18f);
    float2 d = (cellUV - dropOffset) / max(0.2f, u.dropSize);
    float dropDist = length(d * float2(1.0f, 0.72f));
    float dropMask = 1.0f - smoothstep(0.16f, 0.24f, dropDist);

    // Subtle trail above drop
    float trailMask = (1.0f - smoothstep(0.04f, 0.1f, abs(cellUV.x - dropOffset.x)))
                    * smoothstep(-0.45f, 0.1f, cellUV.y - dropOffset.y)
                    * (1.0f - step(0.0f, cellUV.y - dropOffset.y)) * 0.5f;

    float totalMask = clamp(dropMask + trailMask, 0.0f, 1.0f);
    float2 refractUV = in.uv - d * (dropMask * u.refraction * 0.045f);

    // Foggy condensation background average when outside drops
    float2 fogOff = float2(u.fogBlur * 0.008f / max(1e-4f, u.aspectRatio), u.fogBlur * 0.008f);
    float3 fogged = (
        inputTex.sample(samp, clamp(in.uv + float2(fogOff.x, 0), 0.0f, 1.0f)).rgb +
        inputTex.sample(samp, clamp(in.uv - float2(fogOff.x, 0), 0.0f, 1.0f)).rgb +
        inputTex.sample(samp, clamp(in.uv + float2(0, fogOff.y), 0.0f, 1.0f)).rgb +
        inputTex.sample(samp, clamp(in.uv - float2(0, fogOff.y), 0.0f, 1.0f)).rgb
    ) * 0.25f;

    float3 sharpDrop = openstar_fxSampleUV(inputTex, samp, refractUV, 1u).rgb;
    float3 finalRGB = mix(mix(orig.rgb, fogged, u.fogBlur * 0.85f), sharpDrop, totalMask);
    return mix(orig, float4(finalRGB, orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #49 Anime / Cartoon Cel Shader
fragment float4 openstar_cartoonCel(
    OpenStarFXVertexOut in [[stage_in]],
    constant CartoonCelUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 texel = (1.0f / float2(max(1u, inputTex.get_width()), max(1u, inputTex.get_height()))) * max(0.5f, u.outlineThickness);

    float lC = openstar_fxLuma(orig.rgb);
    float lR = openstar_fxLuma(inputTex.sample(samp, clamp(in.uv + float2(texel.x, 0), 0.0f, 1.0f)).rgb);
    float lD = openstar_fxLuma(inputTex.sample(samp, clamp(in.uv + float2(0, texel.y), 0.0f, 1.0f)).rgb);
    float edge = length(float2(lR - lC, lD - lC)) * 3.0f;
    float inkMask = smoothstep(u.outlineThreshold, u.outlineThreshold + 0.12f, edge);

    float bands = float(clamp(u.colorBands, 2u, 12u));
    float3 hsv = openstar_fxRGBToHSV(orig.rgb);
    hsv.y = clamp(hsv.y * u.saturationBoost, 0.0f, 1.0f);
    hsv.z = floor(hsv.z * (bands - 0.01f)) / max(1.0f, bands - 1.0f);
    float3 celRGB = openstar_fxHSVToRGB(hsv);

    float3 outlined = mix(celRGB, u.outlineColor.rgb, inkMask * u.outlineColor.a);
    return mix(orig, float4(clamp(outlined, 0.0f, 1.0f), orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #50 Chromatic Ghost Echo
fragment float4 openstar_ghostColorEcho(
    OpenStarFXVertexOut in [[stage_in]],
    constant GhostColorEchoUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    uint32_t layers = clamp(u.echoLayers, 2u, 8u);

    float3 accum = orig.rgb;
    float weight = clamp(u.decay, 0.2f, 0.95f) * 0.55f;

    for (uint32_t i = 1u; i <= layers; ++i) {
        float t = float(i) / float(layers);
        float2 sampleUV = in.uv - u.offset * float(i);
        float3 s = openstar_fxSampleUV(inputTex, samp, sampleUV, 1u).rgb;
        float3 tint = mix(u.tintStart.rgb, u.tintEnd.rgb, t);
        accum = max(accum, s * tint * (weight * 1.4f)) + s * tint * (weight * 0.35f);
        weight *= clamp(u.decay, 0.2f, 0.95f);
    }

    return mix(orig, float4(clamp(accum, 0.0f, 1.0f), orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
}
