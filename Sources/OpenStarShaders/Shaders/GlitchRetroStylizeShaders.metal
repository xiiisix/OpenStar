#include "OpenStarShadersTypesPart2.h"

// Sobel Edge Extraction prefilter feeding Kawase pyramid for #36 Neon Edge Detect
fragment float4 openstar_sobelEdgePrefilter(
    OpenStarFXVertexOut in [[stage_in]],
    constant NeonEdgeDetectUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float2 t = u.texelSize;
    float tl = openstar_fxLuma(inputTex.sample(samp, in.uv + float2(-t.x, -t.y)).rgb);
    float tc = openstar_fxLuma(inputTex.sample(samp, in.uv + float2( 0.0f, -t.y)).rgb);
    float tr = openstar_fxLuma(inputTex.sample(samp, in.uv + float2( t.x, -t.y)).rgb);
    float ml = openstar_fxLuma(inputTex.sample(samp, in.uv + float2(-t.x,  0.0f)).rgb);
    float mr = openstar_fxLuma(inputTex.sample(samp, in.uv + float2( t.x,  0.0f)).rgb);
    float bl = openstar_fxLuma(inputTex.sample(samp, in.uv + float2(-t.x,  t.y)).rgb);
    float bc = openstar_fxLuma(inputTex.sample(samp, in.uv + float2( 0.0f,  t.y)).rgb);
    float br = openstar_fxLuma(inputTex.sample(samp, in.uv + float2( t.x,  t.y)).rgb);

    float gx = -tl - 2.0f * ml - bl + tr + 2.0f * mr + br;
    float gy = -tl - 2.0f * tc - tr + bl + 2.0f * bc + br;
    float mag = sqrt(gx * gx + gy * gy);
    float edge = smoothstep(u.edgeThreshold * 0.5f, max(u.edgeThreshold + 0.08f, 0.1f), mag);
    return float4(u.neonColor.rgb * edge, edge);
}

// #31 VHS / Analog Tape
fragment float4 openstar_vhsAnalogTape(
    OpenStarFXVertexOut in [[stage_in]],
    constant VHSAnalogTapeUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 uv = in.uv;

    // Horizontal tape line jitter
    float lineJitter = openstar_fxSmoothNoise1D(uv.y * 180.0f + u.timeSeconds * 42.0f) * u.tapeJitter * 0.015f;
    uv.x += lineJitter;

    // Tracking bar wave distortion & static strip
    float trackDist = abs(uv.y - u.trackingPosition);
    float trackBand = exp(-trackDist * 28.0f);
    uv.x += sin(uv.y * 80.0f + u.timeSeconds * 25.0f) * trackBand * u.trackingDistortion * 0.055f;

    // Chroma bleed (YIQ-style horizontal chroma shift)
    float bleedShift = u.chromaBleed * 0.018f;
    float3 cCenter = openstar_fxSampleUV(inputTex, samp, uv, 1u).rgb;
    float3 cLeft   = openstar_fxSampleUV(inputTex, samp, uv - float2(bleedShift, 0.0f), 1u).rgb;
    float3 cRight  = openstar_fxSampleUV(inputTex, samp, uv + float2(bleedShift, 0.0f), 1u).rgb;

    float y = openstar_fxLuma(cCenter);
    float3 chromaAvg = (cLeft + cRight) * 0.5f;
    float chromaLuma = openstar_fxLuma(chromaAvg);
    float3 vhsRGB = clamp(float3(y) + (chromaAvg - float3(chromaLuma)) * 1.15f, 0.0f, 1.0f);

    // Scanlines & static snow
    float scan = 1.0f - u.scanlineIntensity * 0.35f * (0.5f + 0.5f * sin(uv.y * 480.0f));
    float snow = (openstar_fxHash21(uv * 320.0f + fract(u.timeSeconds * 17.3f)) - 0.5f)
               * (u.staticSnow * 0.3f + trackBand * u.trackingDistortion * 0.45f);
    vhsRGB = clamp(vhsRGB * scan + snow, 0.0f, 1.0f);

    // Date/Time OSD ("PLAY 00:00:SS")
    if (u.showOSD != 0u) {
        int sec = int(floor(max(0.0f, u.timeSeconds)));
        int mm = (sec / 60) % 60;
        int ss = sec % 60;
        int digits[5] = { mm / 10, mm % 10, 10, ss / 10, ss % 10 };
        float2 osdOrigin = float2(0.08f, 0.86f);
        float2 cellSize = float2(0.032f, 0.06f);
        for (int i = 0; i < 5; ++i) {
            float2 charUV = (in.uv - (osdOrigin + float2(float(i) * cellSize.x * 1.35f, 0.0f))) / cellSize;
            float mask = openstar_fxSampleDigit3x5(digits[i], charUV);
            vhsRGB = mix(vhsRGB, float3(0.95f, 0.98f, 0.95f), mask * 0.92f);
        }
    }

    float4 effected = float4(vhsRGB, orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #32 CRT Television / Arcade Monitor
fragment float4 openstar_crtMonitor(
    OpenStarFXVertexOut in [[stage_in]],
    constant CRTMonitorUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 centered = in.uv * 2.0f - 1.0f;
    float2 offset = abs(centered.yx) / mix(12.0f, 2.2f, clamp(u.curvature, 0.0f, 1.0f));
    float2 curved = centered + centered * (offset * offset) * u.curvature;
    float2 crtUV = curved * 0.5f + 0.5f;

    if (crtUV.x < 0.0f || crtUV.x > 1.0f || crtUV.y < 0.0f || crtUV.y > 1.0f) {
        return mix(orig, float4(0.0f, 0.0f, 0.0f, orig.a), clamp(u.mixAmount, 0.0f, 1.0f));
    }

    float4 col = inputTex.sample(samp, crtUV);
    float texH = float(max(1u, inputTex.get_height()));
    float texW = float(max(1u, inputTex.get_width()));

    // Scanlines
    float scanWave = 0.5f + 0.5f * sin(crtUV.y * texH * 1.57f);
    float scanFactor = mix(1.0f, 0.45f + 0.55f * scanWave, clamp(u.scanlines, 0.0f, 1.0f));

    // RGB Phosphor aperture grille
    float phase = fract(crtUV.x * texW / 3.0f);
    float3 grille = float3(
        smoothstep(0.0f, 0.33f, phase) * (1.0f - smoothstep(0.33f, 0.5f, phase)),
        smoothstep(0.33f, 0.66f, phase) * (1.0f - smoothstep(0.66f, 0.83f, phase)),
        smoothstep(0.66f, 1.0f, phase)
    ) * 1.6f + 0.35f;
    float3 phosphorRGB = mix(col.rgb, col.rgb * grille, clamp(u.phosphorGrille, 0.0f, 1.0f));

    // Rounded screen vignette
    float vig = 1.0f - dot(centered * 0.55f, centered * 0.55f) * u.vignette * 1.6f;
    float4 effected = float4(clamp(phosphorRGB * scanFactor * max(0.0f, vig), 0.0f, 1.0f), col.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #33 Digital Glitch / Datamosh Block Shift
fragment float4 openstar_digitalGlitchDatamosh(
    OpenStarFXVertexOut in [[stage_in]],
    constant DigitalGlitchUniforms &u [[buffer(0)]],
    texture2d_array<float, access::sample> historyRing [[texture(0)]],
    texture2d<float, access::sample> currentTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = currentTex.sample(samp, in.uv);
    float bucket = floor(u.timeSeconds * max(0.1f, u.speed));
    float s = float(u.seed) * 0.13f;

    // Horizontal slice displacement
    float sliceY = floor(in.uv.y * 24.0f);
    float sliceRand = openstar_fxHash21(float2(sliceY, bucket + s));
    float sliceActive = step(0.68f, sliceRand);
    float sliceShift = (sliceRand * 2.0f - 1.0f) * sliceActive * u.sliceDisplacement * 0.14f;

    // Macroblock datamosh corruption sampling stale history frame
    float2 blockCoord = floor(in.uv * float2(12.0f, 16.0f));
    float blockRand = openstar_fxHash21(blockCoord + float2(bucket * 1.7f, s));
    bool useDatamosh = (blockRand < u.macroblockCorruption * 0.65f) && (u.historyCount > 1u);

    float2 sampleUV = float2(fract(in.uv.x + sliceShift), in.uv.y);
    float2 desync = float2(u.channelDesync * 0.025f * (sliceActive * 0.7f + 0.3f), 0.0f);

    float4 baseSample;
    if (useDatamosh) {
        uint32_t staleBack = 1u + uint32_t(floor(blockRand * 8.0f));
        uint32_t slice = openstar_fxRingSlice(u.currentSlice, staleBack, u.historyCount, u.ringCapacity);
        float2 blockShift = float2((openstar_fxHash21(blockCoord + 7.1f) - 0.5f) * 0.08f, 0.0f);
        baseSample = historyRing.sample(samp, fract(sampleUV + blockShift), slice);
    } else {
        baseSample = currentTex.sample(samp, sampleUV);
    }

    float r = openstar_fxSampleUV(currentTex, samp, sampleUV + desync, 1u).r;
    float b = openstar_fxSampleUV(currentTex, samp, sampleUV - desync, 1u).b;
    float4 effected = float4(mix(baseSample.r, r, u.channelDesync), baseSample.g, mix(baseSample.b, b, u.channelDesync), baseSample.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #34 Pixelate / Mosaic & Hexagonal Grid
fragment float4 openstar_pixelateMosaicHex(
    OpenStarFXVertexOut in [[stage_in]],
    constant PixelateMosaicHexUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 texSize = max(u.textureSize, float2(1.0f));
    float sizePx = max(2.0f, u.blockSize);
    float2 pixelPos = in.uv * texSize;

    float2 cellCenterUV;
    float cellEdgeDist = 1.0f;

    if (u.gridShape == 0u) { // Square Mosaic
        float2 cellIdx = floor(pixelPos / sizePx);
        float2 local = fract(pixelPos / sizePx) - 0.5f;
        cellCenterUV = ((cellIdx + 0.5f) * sizePx) / texSize;
        cellEdgeDist = 0.5f - max(abs(local.x), abs(local.y));
    } else { // Hexagonal Grid
        float2 r = float2(1.0f, 1.7320508f) * sizePx;
        float2 h = r * 0.5f;
        float2 a = fmod(pixelPos, r) - h;
        float2 b = fmod(pixelPos - h, r) - h;
        float2 gv = (dot(a, a) < dot(b, b)) ? a : b;
        float2 hexCenterPx = pixelPos - gv;
        cellCenterUV = hexCenterPx / texSize;
        cellEdgeDist = clamp(0.5f - length(gv) / sizePx, 0.0f, 0.5f);
    }

    float4 quantized = inputTex.sample(samp, clamp(cellCenterUV, 0.0f, 1.0f));
    float4 blended = mix(orig, quantized, clamp(u.sharpness, 0.0f, 1.0f) * smoothstep(0.0f, 0.05f, cellEdgeDist + 0.05f));
    return mix(orig, blended, clamp(u.mixAmount, 0.0f, 1.0f));
}

static inline float2 openstar_fxRotatedGrid(float2 px, float period, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    float2 rp = float2(c * px.x - s * px.y, s * px.x + c * px.y);
    return fract(rp / period) - 0.5f;
}

// #35 Halftone / Comic Dots / Crosshatch
fragment float4 openstar_halftoneComic(
    OpenStarFXVertexOut in [[stage_in]],
    constant HalftoneComicUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 px = in.uv * max(u.textureSize, float2(1.0f));
    float period = max(2.0f, u.dotSize);

    float3 outRGB;
    if (u.style == 0u) { // CMYK Halftone
        float3 cmy = clamp((1.0f - orig.rgb) * u.inkContrast, 0.0f, 1.0f);
        float cDot = 1.0f - smoothstep(cmy.x * 0.48f - 0.04f, cmy.x * 0.48f + 0.04f, length(openstar_fxRotatedGrid(px, period, u.angleRadians + 0.2618f)));
        float mDot = 1.0f - smoothstep(cmy.y * 0.48f - 0.04f, cmy.y * 0.48f + 0.04f, length(openstar_fxRotatedGrid(px, period, u.angleRadians + 1.3090f)));
        float yDot = 1.0f - smoothstep(cmy.z * 0.48f - 0.04f, cmy.z * 0.48f + 0.04f, length(openstar_fxRotatedGrid(px, period, u.angleRadians)));
        outRGB = u.paperColor.rgb * (1.0f - float3(cDot, mDot, yDot) * 0.85f);
    } else if (u.style == 1u) { // Monochrome Dots
        float ink = clamp((1.0f - openstar_fxLuma(orig.rgb)) * u.inkContrast, 0.0f, 1.0f);
        float d = length(openstar_fxRotatedGrid(px, period, u.angleRadians));
        float dotMask = 1.0f - smoothstep(ink * 0.48f - 0.04f, ink * 0.48f + 0.04f, d);
        outRGB = mix(u.paperColor.rgb, float3(0.05f), dotMask);
    } else { // Comic Crosshatch
        float luma = openstar_fxLuma(orig.rgb);
        float ink = clamp((1.0f - luma) * u.inkContrast, 0.0f, 1.0f);
        float2 g1 = openstar_fxRotatedGrid(px, period, u.angleRadians);
        float2 g2 = openstar_fxRotatedGrid(px, period, u.angleRadians + 1.5707963f);
        float h1 = (ink > 0.22f && abs(g1.y) < ink * 0.35f) ? 1.0f : 0.0f;
        float h2 = (ink > 0.55f && abs(g2.y) < (ink - 0.3f) * 0.35f) ? 1.0f : 0.0f;
        outRGB = mix(u.paperColor.rgb, float3(0.06f), max(h1, h2));
    }

    float4 effected = float4(clamp(outRGB, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #36 Neon Edge Detect / Glowing Outlines (Sobel + Dual-Kawase Halo)
fragment float4 openstar_neonEdgeDetect(
    OpenStarFXVertexOut in [[stage_in]],
    constant NeonEdgeDetectUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    texture2d<float, access::sample> edgeTex [[texture(1)]],
    texture2d<float, access::sample> glowTex [[texture(2)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float4 sharpEdge = edgeTex.sample(samp, in.uv);
    float4 glowHalo = glowTex.sample(samp, in.uv);

    float3 neon = sharpEdge.rgb * 1.15f + glowHalo.rgb * (1.5f + u.glowRadius * 2.0f);
    float3 rgb = clamp(orig.rgb * clamp(u.bgOpacity, 0.0f, 1.0f) + neon, 0.0f, 1.0f);

    float4 effected = float4(rgb, orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #37 Film Grain / Dust & Scratches
fragment float4 openstar_filmGrainDust(
    OpenStarFXVertexOut in [[stage_in]],
    constant FilmGrainDustUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float frameBucket = floor(u.timeSeconds * 24.0f) + float(u.seed);

    // Gate weave jitter
    float2 weave = float2(
        openstar_fxSmoothNoise1D(frameBucket * 0.71f),
        openstar_fxSmoothNoise1D(frameBucket * 1.13f + 33.0f)
    ) * (u.gateWeave * 0.008f);
    float2 uv = in.uv + weave;
    float4 baseCol = openstar_fxSampleUV(inputTex, samp, uv, 1u);

    // 16mm vs 35mm organic grain
    float grainScale = (u.is16mm != 0u) ? 260.0f : 480.0f;
    float grain = (openstar_fxHash21(floor(uv * grainScale) + frameBucket * 0.13f) - 0.5f) * u.grainAmount * 0.38f;

    // Vertical film scratches
    float scratchX = floor(uv.x * 160.0f);
    float scratchRand = openstar_fxHash21(float2(scratchX, frameBucket));
    float scratch = (scratchRand > (1.0f - u.scratchDensity * 0.045f)) ? 0.35f : 0.0f;

    // Dust specks
    float dustCell = openstar_fxHash21(floor(uv * 110.0f) + frameBucket * 3.1f);
    float dust = (dustCell > (1.0f - u.dustAmount * 0.006f)) ? -0.35f : 0.0f;

    float3 rgb = clamp(baseCol.rgb + grain + scratch + dust, 0.0f, 1.0f);
    return mix(orig, float4(rgb, baseCol.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #38 Vignette & Border Frame
fragment float4 openstar_vignetteBorder(
    OpenStarFXVertexOut in [[stage_in]],
    constant VignetteBorderUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 p = in.uv - 0.5f;

    float dist;
    if (u.shape == 0u) { // oval
        float2 scaled = float2(p.x * mix(1.0f, u.aspectRatio, u.roundness * 0.5f), p.y);
        dist = length(scaled) * 2.0f;
    } else { // rounded rectangle
        float2 q = abs(p) * 2.0f;
        float cornerR = u.roundness * 0.35f;
        float2 d = max(q - (1.0f - cornerR), 0.0f);
        dist = (length(d) + min(max(q.x, q.y) - 1.0f, 0.0f) + cornerR);
    }

    float radius = max(0.05f, u.size);
    float soft = max(0.01f, u.feather);
    float vigFactor = smoothstep(radius - soft * 0.5f, radius + soft * 0.5f, dist);
    float3 rgb = mix(orig.rgb, u.vignetteColor.rgb, vigFactor * u.vignetteColor.a);

    if (u.borderWidth > 0.0005f) {
        float2 edge = min(in.uv, 1.0f - in.uv);
        bool inBorder = (edge.x < u.borderWidth / max(1e-4f, u.aspectRatio)) || (edge.y < u.borderWidth);
        if (inBorder) {
            rgb = mix(rgb, u.borderColor.rgb, u.borderColor.a);
        }
    }

    float4 effected = float4(clamp(rgb, 0.0f, 1.0f), orig.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #39 Sparkle / Glitter / Starburst (singlePassCompute kernel)
kernel void openstar_sparkleGlitter(
    texture2d<float, access::sample> inputTex [[texture(0)]],
    texture2d<float, access::write> outputTex [[texture(1)]],
    sampler samp [[sampler(0)]],
    constant SparkleGlitterUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outputTex.get_width();
    uint h = outputTex.get_height();
    if (gid.x >= w || gid.y >= h) {
        return;
    }

    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float4 orig = inputTex.sample(samp, uv);

    // Search local neighborhood along 4-point (0°, 90°) or 6-point (0°, 60°, 120°) star diffraction axes
    const int kDirs = (u.sixPoint != 0u) ? 3 : 2;
    const float kAngles[3] = {
        0.78539816f,                  // 45 deg
        0.78539816f + 1.57079633f,    // 135 deg (or 105 deg for 6-point)
        0.78539816f + 2.09439510f     // +120 deg
    };
    const float kAngles6[3] = {
        0.0f,
        1.04719755f,
        2.09439510f
    };

    const int kSteps = 8;
    float3 glintAccum = float3(0.0f);

    for (int d = 0; d < kDirs; ++d) {
        float ang = (u.sixPoint != 0u) ? kAngles6[d] : kAngles[d];
        float2 axis = float2(cos(ang) / max(1e-4f, u.aspectRatio), sin(ang));
        for (int s = -kSteps; s <= kSteps; ++s) {
            if (s == 0) { continue; }
            float frac = float(s) / float(kSteps);
            float2 tapUV = uv + axis * (frac * u.rayLength * 0.5f);
            if (tapUV.x < 0.0f || tapUV.x > 1.0f || tapUV.y < 0.0f || tapUV.y > 1.0f) {
                continue;
            }
            float4 tap = inputTex.sample(samp, tapUV);
            float luma = openstar_fxLuma(tap.rgb) * tap.a;
            float spec = max(0.0f, luma - u.threshold) / max(1e-3f, 1.0f - u.threshold);
            if (spec > 0.001f) {
                float falloff = exp(-abs(frac) * 3.2f);
                float twinkle = 0.7f + 0.3f * sin(u.timeSeconds * u.twinkleSpeed * 4.0f + tapUV.x * 37.0f + tapUV.y * 53.0f);
                glintAccum += tap.rgb * spec * falloff * twinkle;
            }
        }
    }

    float3 sparkle = (glintAccum / float(kDirs * 3)) * u.intensity * u.tintColor.rgb;
    float4 effected = float4(clamp(orig.rgb + sparkle, 0.0f, 1.0f), orig.a);
    float4 finalColor = mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
    outputTex.write(finalColor, gid);
}
