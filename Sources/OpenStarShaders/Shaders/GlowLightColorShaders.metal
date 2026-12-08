#include "OpenStarShadersTypesPart2.h"

// MARK: - Dual-Kawase Pyramid Helper Passes

fragment float4 openstar_glowPrefilter(
    OpenStarFXVertexOut in [[stage_in]],
    constant KawasePassUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 c = inputTex.sample(samp, in.uv);
    float luma = openstar_fxLuma(c.rgb);
    float knee = 0.08f;
    float soft = clamp(luma - u.threshold + knee, 0.0f, 2.0f * knee);
    soft = (soft * soft) / max(1e-5f, 4.0f * knee);
    float contrib = max(soft, luma - u.threshold) / max(luma, 1e-4f);
    return float4(c.rgb * clamp(contrib, 0.0f, 1.0f), c.a);
}

fragment float4 openstar_kawaseDownsample(
    OpenStarFXVertexOut in [[stage_in]],
    constant KawasePassUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float2 hp = u.texelSize * (0.5f + u.offset);
    float4 sum = inputTex.sample(samp, in.uv) * 4.0f;
    sum += inputTex.sample(samp, in.uv + float2(-hp.x, -hp.y));
    sum += inputTex.sample(samp, in.uv + float2( hp.x, -hp.y));
    sum += inputTex.sample(samp, in.uv + float2(-hp.x,  hp.y));
    sum += inputTex.sample(samp, in.uv + float2( hp.x,  hp.y));
    return sum * 0.125f;
}

fragment float4 openstar_kawaseUpsample(
    OpenStarFXVertexOut in [[stage_in]],
    constant KawasePassUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float2 hp = u.texelSize * (0.5f + u.offset);
    float4 sum = float4(0.0f);
    sum += inputTex.sample(samp, in.uv + float2(-hp.x * 2.0f,  0.0f));
    sum += inputTex.sample(samp, in.uv + float2(-hp.x,  hp.y)) * 2.0f;
    sum += inputTex.sample(samp, in.uv + float2( 0.0f,  hp.y * 2.0f));
    sum += inputTex.sample(samp, in.uv + float2( hp.x,  hp.y)) * 2.0f;
    sum += inputTex.sample(samp, in.uv + float2( hp.x * 2.0f,  0.0f));
    sum += inputTex.sample(samp, in.uv + float2( hp.x, -hp.y)) * 2.0f;
    sum += inputTex.sample(samp, in.uv + float2( 0.0f, -hp.y * 2.0f));
    sum += inputTex.sample(samp, in.uv + float2(-hp.x, -hp.y)) * 2.0f;
    return sum * (1.0f / 12.0f);
}

// #20 Dual-Kawase Glow / Bloom
fragment float4 openstar_dualKawaseGlow(
    OpenStarFXVertexOut in [[stage_in]],
    constant DualKawaseGlowUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    texture2d<float, access::sample> glowTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float3 bloom = glowTex.sample(samp, in.uv).rgb * u.tintColor.rgb * u.intensity;

    float3 result;
    if (u.innerGlow != 0u) {
        float3 inv = max(float3(0.0f), u.tintColor.rgb * u.intensity - bloom);
        result = mix(orig.rgb, clamp(orig.rgb + inv * 0.5f, 0.0f, 1.0f), orig.a);
    } else if (u.blendMode == 1u) { // screen
        result = orig.rgb + bloom - orig.rgb * clamp(bloom, 0.0f, 1.0f);
    } else if (u.blendMode == 2u) { // softLight
        float3 b = clamp(bloom, 0.0f, 1.0f);
        result = mix(orig.rgb, orig.rgb + (2.0f * b - 1.0f) * (orig.rgb - orig.rgb * orig.rgb), 0.75f);
    } else { // add
        result = orig.rgb + bloom;
    }

    float4 effected = float4(clamp(result, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #21 Volumetric Light Rays (Shine)
fragment float4 openstar_volumetricLightRays(
    OpenStarFXVertexOut in [[stage_in]],
    constant VolumetricLightRaysUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    const int kSamples = 40;
    float2 delta = (in.uv - u.source) * (clamp(u.rayLength, 0.05f, 2.0f) / float(kSamples));

    float2 sampleUV = in.uv;
    float illumDecay = 1.0f;
    float3 accumRays = float3(0.0f);

    for (int i = 0; i < kSamples; ++i) {
        sampleUV -= delta;
        float4 s = inputTex.sample(samp, clamp(sampleUV, 0.0f, 1.0f));
        float luma = openstar_fxLuma(s.rgb) * s.a;
        float bright = max(0.0f, luma - u.threshold);
        accumRays += s.rgb * bright * illumDecay;
        illumDecay *= 0.945f;
    }

    float angle = atan2(in.uv.y - u.source.y, in.uv.x - u.source.x);
    float shimmerMod = 1.0f + sin(angle * 18.0f + u.timeSeconds * 6.0f) * 0.25f * u.shimmer;
    float3 rays = (accumRays / float(kSamples)) * u.brightness * shimmerMod * u.rayColor.rgb * 3.2f;

    float4 effected = float4(clamp(orig.rgb + rays, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #22 Lens Flare / Anamorphic Streak
fragment float4 openstar_lensFlareAnamorphic(
    OpenStarFXVertexOut in [[stage_in]],
    constant LensFlareAnamorphicUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 streakDir = float2(cos(u.angleRadians) / max(1e-4f, u.aspectRatio), sin(u.angleRadians));

    // Horizontal / angled streak from highlights around current fragment
    const int kTaps = 16;
    float3 streakAccum = float3(0.0f);
    for (int i = -kTaps; i <= kTaps; ++i) {
        float offset = (float(i) / float(kTaps)) * u.streakLength * 0.35f;
        float2 uvTap = clamp(in.uv + streakDir * offset, 0.0f, 1.0f);
        float3 tapRGB = inputTex.sample(samp, uvTap).rgb;
        float bright = max(0.0f, openstar_fxLuma(tapRGB) - u.threshold);
        float weight = exp(-abs(float(i)) * 0.16f);
        streakAccum += tapRGB * bright * weight;
    }
    streakAccum = (streakAccum / 6.0f) * u.color.rgb * u.intensity;

    // Optical ghost rings & starburst core relative to source center
    float2 ghostDir = float2(0.5f) - u.source;
    float3 ghosts = float3(0.0f);
    const float ghostScales[3] = { 0.6f, 1.3f, 2.1f };
    for (int g = 0; g < 3; ++g) {
        float2 gPos = u.source + ghostDir * ghostScales[g];
        float2 d = (in.uv - gPos) * float2(u.aspectRatio, 1.0f);
        float dist = length(d);
        float ring = smoothstep(0.14f, 0.08f, abs(dist - 0.05f * float(g + 1))) * 0.25f;
        ghosts += u.color.rgb * ring * u.intensity * 0.35f;
    }

    float4 effected = float4(clamp(orig.rgb + streakAccum + ghosts, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #23 RGB Split / Chromatic Aberration
fragment float4 openstar_rgbSplitChromatic(
    OpenStarFXVertexOut in [[stage_in]],
    constant RGBSplitChromaticUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 dir;
    if (u.mode == 0u) { // linear
        dir = float2(cos(u.angleRadians), sin(u.angleRadians));
    } else if (u.mode == 1u) { // radial
        dir = in.uv - u.center;
    } else { // barrel
        float2 d = in.uv - u.center;
        dir = d * dot(d, d) * 2.2f;
    }

    float r = openstar_fxSampleUV(inputTex, samp, in.uv + dir * u.redOffset, 1u).r;
    float4 gSample = openstar_fxSampleUV(inputTex, samp, in.uv + dir * u.greenOffset, 1u);
    float b = openstar_fxSampleUV(inputTex, samp, in.uv + dir * u.blueOffset, 1u).b;

    float4 effected = float4(r, gSample.g, b, gSample.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #24 Prism / Spectral Dispersion
fragment float4 openstar_prismSpectral(
    OpenStarFXVertexOut in [[stage_in]],
    constant PrismSpectralUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    uint32_t n = clamp(u.samples, 3u, 16u);
    float2 texel = 1.0f / float2(max(1u, inputTex.get_width()), max(1u, inputTex.get_height()));

    // Edge strength detector
    float lC = openstar_fxLuma(orig.rgb);
    float lR = openstar_fxLuma(inputTex.sample(samp, in.uv + float2(texel.x, 0.0f)).rgb);
    float lU = openstar_fxLuma(inputTex.sample(samp, in.uv + float2(0.0f, texel.y)).rgb);
    float edge = clamp(length(float2(lR - lC, lU - lC)) * 4.0f, 0.0f, 1.0f);
    float weight = smoothstep(u.edgeThreshold * 0.5f, max(u.edgeThreshold + 0.05f, 0.1f), edge);

    float2 dir = normalize(float2(cos(u.angleRadians), sin(u.angleRadians)) + (in.uv - u.center) * 0.5f);
    float3 accum = float3(0.0f);
    float3 spectrumNorm = float3(0.0f);

    for (uint32_t i = 0u; i < n; ++i) {
        float t = float(i) / float(n - 1u);
        float2 sampleUV = in.uv + dir * ((t - 0.5f) * u.dispersion * 0.08f * mix(0.25f, 1.0f, weight));
        float3 s = openstar_fxSampleUV(inputTex, samp, sampleUV, 1u).rgb;
        float3 hue = openstar_fxHSVToRGB(float3(t * 0.85f, 1.0f, 1.0f));
        accum += s * hue;
        spectrumNorm += hue;
    }

    float3 spectral = accum / max(spectrumNorm, float3(1e-4f));
    float4 effected = float4(clamp(mix(orig.rgb, spectral, 0.85f), 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #25 Beat Flash / Exposure Strobe
fragment float4 openstar_beatFlashStrobe(
    OpenStarFXVertexOut in [[stage_in]],
    constant BeatFlashStrobeUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float shaped = pow(clamp(u.intensity / 3.0f, 0.0f, 1.0f), max(0.1f, u.decayCurve * 0.25f)) * 3.0f;
    float3 flash = u.flashColor.rgb * shaped * u.flashColor.a;

    float3 outRGB;
    if (u.blendMode == 1u) { // screen
        float3 f = clamp(flash, 0.0f, 1.0f);
        outRGB = orig.rgb + f - orig.rgb * f;
    } else if (u.blendMode == 2u) { // normal overlay tint
        outRGB = mix(orig.rgb, u.flashColor.rgb, clamp(shaped * 0.5f, 0.0f, 1.0f));
    } else { // add
        outRGB = orig.rgb + flash;
    }

    float4 effected = float4(clamp(outRGB, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #26 Color Grading Suite (all 13 grading parameters)
fragment float4 openstar_colorGradingSuite(
    OpenStarFXVertexOut in [[stage_in]],
    constant ColorGradingSuiteUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float3 rgb = orig.rgb;

    // 1. Exposure (EV) & Brightness
    rgb *= exp2(u.exposure);
    rgb += u.brightness;

    // 2. White balance (Temperature & Tint)
    rgb.r += u.temperature * 0.14f;
    rgb.b -= u.temperature * 0.14f;
    rgb.g += u.tint * 0.12f;

    // 3. Blacks / Shadows / Highlights / Whites tonal curves
    float luma = openstar_fxLuma(clamp(rgb, 0.0f, 1.0f));
    float shadowMask = pow(1.0f - luma, 2.0f);
    float highlightMask = pow(luma, 2.0f);
    float blackMask = pow(1.0f - luma, 4.0f);
    float whiteMask = pow(luma, 4.0f);
    rgb += u.shadows * 0.35f * shadowMask;
    rgb += u.highlights * 0.35f * highlightMask;
    rgb += u.blacks * 0.25f * blackMask;
    rgb += u.whites * 0.25f * whiteMask;

    // 4. Contrast around 0.5 pivot & Gamma
    rgb = (rgb - 0.5f) * u.contrast + 0.5f;
    rgb = pow(max(rgb, float3(0.0f)), float3(1.0f / max(0.1f, u.gamma)));

    // 5. Saturation & Vibrance
    float gradedLuma = openstar_fxLuma(rgb);
    rgb = mix(float3(gradedLuma), rgb, u.saturation);
    float maxCh = max(rgb.r, max(rgb.g, rgb.b));
    float minCh = min(rgb.r, min(rgb.g, rgb.b));
    float sat = maxCh - minCh;
    float vibranceFactor = u.vibrance * (1.0f - sat);
    rgb = mix(float3(gradedLuma), rgb, 1.0f + vibranceFactor);

    // 6. Hue Shift
    if (abs(u.hueShiftRadians) > 1e-4f) {
        float3 hsv = openstar_fxRGBToHSV(clamp(rgb, 0.0f, 1.0f));
        hsv.x = fract(hsv.x + u.hueShiftRadians / 6.28318530718f);
        rgb = openstar_fxHSVToRGB(hsv);
    }

    float4 effected = float4(clamp(rgb, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #27 Colorize / Duotone / Tritone / Gradient Map
fragment float4 openstar_colorizeGradientMap(
    OpenStarFXVertexOut in [[stage_in]],
    constant ColorizeGradientMapUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float luma = clamp(openstar_fxLuma(orig.rgb), 0.0f, 1.0f);

    float3 mapped;
    if (u.mode == 0u) { // colorize (tint luminance by midtone hue)
        float3 hsvTarget = openstar_fxRGBToHSV(u.midtoneColor.rgb);
        float3 hsvOrig = openstar_fxRGBToHSV(orig.rgb);
        mapped = openstar_fxHSVToRGB(float3(hsvTarget.x, hsvTarget.y, hsvOrig.z));
    } else if (u.mode == 1u) { // duotone
        mapped = mix(u.shadowColor.rgb, u.highlightColor.rgb, luma);
    } else { // tritone
        mapped = (luma < 0.5f)
            ? mix(u.shadowColor.rgb, u.midtoneColor.rgb, luma * 2.0f)
            : mix(u.midtoneColor.rgb, u.highlightColor.rgb, (luma - 0.5f) * 2.0f);
    }

    float4 effected = float4(clamp(mapped, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #28 Selective Color Isolation (Color Splash)
fragment float4 openstar_selectiveColorIsolation(
    OpenStarFXVertexOut in [[stage_in]],
    constant SelectiveColorUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float3 hsv = openstar_fxRGBToHSV(orig.rgb);
    float pixelHueDeg = hsv.x * 360.0f;

    float diff = abs(pixelHueDeg - u.targetHueDegrees);
    diff = min(diff, 360.0f - diff);

    float tol = max(1.0f, u.hueToleranceDegrees);
    float softEdge = max(0.5f, u.softness * 45.0f);
    float keepMask = (1.0f - smoothstep(tol - softEdge, tol + softEdge, diff)) * smoothstep(0.05f, 0.2f, hsv.y);

    float3 bw = float3(openstar_fxLuma(orig.rgb));
    float3 bg = mix(orig.rgb, bw, clamp(u.backgroundDesaturation, 0.0f, 1.0f));
    float3 isolated = mix(bg, orig.rgb, keepMask);

    float4 effected = float4(clamp(isolated, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #29 Invert / Solarize / Posterize / Threshold
fragment float4 openstar_invertSolarizePosterize(
    OpenStarFXVertexOut in [[stage_in]],
    constant InvertSolarizePosterizeUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float3 rgb = orig.rgb;

    if (u.mode == 0u) { // Invert
        rgb = 1.0f - rgb;
    } else if (u.mode == 1u) { // Solarize
        float3 inv = 1.0f - rgb;
        float3 mask = smoothstep(u.solarizeThreshold - u.softness, u.solarizeThreshold + u.softness + 1e-4f, rgb);
        rgb = mix(rgb, inv, mask);
    } else if (u.mode == 2u) { // Posterize
        float levels = float(clamp(u.posterizeLevels, 2u, 32u));
        rgb = floor(rgb * (levels - 0.001f)) / (levels - 1.0f);
    } else { // Threshold (Ink)
        float luma = openstar_fxLuma(rgb);
        float bw = smoothstep(u.inkThreshold - u.softness, u.inkThreshold + u.softness + 1e-4f, luma);
        rgb = float3(bw);
    }

    float4 effected = float4(clamp(rgb, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #30 3D LUT Importer (.cube)
fragment float4 openstar_lut3D(
    OpenStarFXVertexOut in [[stage_in]],
    constant LUT3DUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    texture3d<float, access::sample> lutTex [[texture(1)]],
    sampler samp [[sampler(0)]],
    sampler lutSampler [[sampler(1)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float3 preColor = pow(clamp(orig.rgb, 0.0f, 1.0f), float3(1.0f / max(0.1f, u.preGamma)));

    float3 span = max(u.domainMax.rgb - u.domainMin.rgb, float3(1e-5f));
    float3 normRGB = clamp((preColor - u.domainMin.rgb) / span, 0.0f, 1.0f);

    float dim = float(max(2u, u.lutSize));
    float3 lutCoord = normRGB * ((dim - 1.0f) / dim) + (0.5f / dim);
    float3 graded = lutTex.sample(lutSampler, lutCoord).rgb;

    float3 blended = mix(orig.rgb, graded, clamp(u.intensity, 0.0f, 1.0f));
    float4 effected = float4(clamp(blended, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}
