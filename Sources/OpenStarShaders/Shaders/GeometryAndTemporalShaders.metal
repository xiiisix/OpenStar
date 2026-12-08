#include "OpenStarShadersTypes.h"

// #6 3D Cube / 3D Box (ray-casted 6-face textured perspective cube with lighting & shadow)
fragment float4 openstar_cube3D(
    OpenStarFXVertexOut in [[stage_in]],
    constant Cube3DUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> faceFront [[texture(0)]],
    texture2d<float, access::sample> faceBack [[texture(1)]],
    texture2d<float, access::sample> faceLeft [[texture(2)]],
    texture2d<float, access::sample> faceRight [[texture(3)]],
    texture2d<float, access::sample> faceTop [[texture(4)]],
    texture2d<float, access::sample> faceBottom [[texture(5)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = faceFront.sample(samp, in.uv);

    float camDist = 1.0f / tan(clamp(u.perspectiveFOVRadians, 0.25f, 2.2f) * 0.5f);
    float3 roWorld = float3(0.0f, 0.0f, camDist);
    float3 rdWorld = normalize(float3(
        (in.uv.x - 0.5f) * 2.0f * u.aspectRatio,
        (0.5f - in.uv.y) * 2.0f,
        -camDist
    ));

    float3 ro = (u.invRotMatrix * float4(roWorld, 1.0f)).xyz;
    float3 rd = normalize((u.invRotMatrix * float4(rdWorld, 0.0f)).xyz);

    float h = 0.52f * min(u.aspectRatio, 1.0f);
    float d = h * max(0.25f, u.spacing);

    const float3 normals[6] = {
        float3( 0,  0,  1), // 0 front
        float3( 0,  0, -1), // 1 back
        float3(-1,  0,  0), // 2 left
        float3( 1,  0,  0), // 3 right
        float3( 0,  1,  0), // 4 top
        float3( 0, -1,  0)  // 5 bottom
    };
    const float3 uAxes[6] = {
        float3( 1,  0,  0),
        float3(-1,  0,  0),
        float3( 0,  0,  1),
        float3( 0,  0, -1),
        float3( 1,  0,  0),
        float3( 1,  0,  0)
    };
    const float3 vAxes[6] = {
        float3( 0,  1,  0),
        float3( 0,  1,  0),
        float3( 0,  1,  0),
        float3( 0,  1,  0),
        float3( 0,  0, -1),
        float3( 0,  0,  1)
    };

    float bestT = 1e9f;
    int hitFace = -1;
    float2 hitUV = float2(0.0f);

    for (int f = 0; f < 6; ++f) {
        float denom = dot(rd, normals[f]);
        if (denom >= -1e-5f) {
            continue; // back-facing or parallel
        }
        float t = (d - dot(ro, normals[f])) / denom;
        if (t <= 0.0f || t >= bestT) {
            continue;
        }
        float3 p = ro + rd * t;
        float pu = dot(p, uAxes[f]);
        float pv = dot(p, vAxes[f]);
        if (abs(pu) <= h && abs(pv) <= h) {
            bestT = t;
            hitFace = f;
            hitUV = float2(pu / (2.0f * h) + 0.5f, 0.5f - pv / (2.0f * h));
        }
    }

    if (hitFace < 0) {
        return mix(orig, float4(0.0f), clamp(u.mixAmount, 0.0f, 1.0f));
    }

    float4 faceSample;
    switch (hitFace) {
        case 0: faceSample = faceFront.sample(samp, hitUV); break;
        case 1: faceSample = faceBack.sample(samp, hitUV); break;
        case 2: faceSample = faceLeft.sample(samp, hitUV); break;
        case 3: faceSample = faceRight.sample(samp, hitUV); break;
        case 4: faceSample = faceTop.sample(samp, hitUV); break;
        default: faceSample = faceBottom.sample(samp, hitUV); break;
    }

    // Directional lighting & edge ambient occlusion
    float3 worldNormal = normalize(float3(
        dot(normals[hitFace], u.invRotMatrix[0].xyz),
        dot(normals[hitFace], u.invRotMatrix[1].xyz),
        dot(normals[hitFace], u.invRotMatrix[2].xyz)
    ));
    float3 lightDir = normalize(float3(0.35f, 0.6f, 0.72f));
    float ndotl = max(0.0f, dot(worldNormal, lightDir));
    float edgeDist = min(min(hitUV.x, 1.0f - hitUV.x), min(hitUV.y, 1.0f - hitUV.y));
    float edgeAO = mix(1.0f - u.shadowStrength * 0.45f, 1.0f, smoothstep(0.0f, 0.14f, edgeDist));

    float shade = mix(1.0f, 0.45f + 0.75f * ndotl, clamp(u.lightIntensity, 0.0f, 2.0f) * 0.5f) * edgeAO;
    float4 shaded = float4(clamp(faceSample.rgb * shade, 0.0f, 1.0f), faceSample.a);
    return mix(orig, shaded, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #7 3D Flip / Page Curl / Card Fold
fragment float4 openstar_flipPageCurl3D(
    OpenStarFXVertexOut in [[stage_in]],
    constant FlipPageCurl3DUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> frontTex [[texture(0)]],
    texture2d<float, access::sample> backfaceTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = frontTex.sample(samp, in.uv);
    float prog = clamp(u.progress, 0.0f, 1.0f);

    if (u.style == 1u) { // Cylindrical Page Curl
        float coord = (u.axis == 0u) ? in.uv.x : (u.axis == 1u ? in.uv.y : (in.uv.x + in.uv.y) * 0.5f);
        float curlLine = 1.0f - prog * 1.35f;
        float r = max(0.02f, u.curlRadius);

        if (coord > curlLine + r) {
            float4 under = backfaceTex.sample(samp, in.uv);
            float shadow = smoothstep(curlLine + r, curlLine + r * 2.2f, coord);
            float3 rgb = under.rgb * mix(0.45f, 1.0f, shadow);
            return mix(orig, float4(rgb, under.a), clamp(u.mixAmount, 0.0f, 1.0f));
        } else if (coord > curlLine - r) {
            float d = coord - (curlLine - r);
            float theta = asin(clamp((d - r) / r, -1.0f, 1.0f));
            float curlOffset = (theta + 1.5707963f) * r;
            float2 curledUV = in.uv;
            if (u.axis == 0u) {
                curledUV.x = clamp(curlLine - r + curlOffset, 0.0f, 1.0f);
            } else if (u.axis == 1u) {
                curledUV.y = clamp(curlLine - r + curlOffset, 0.0f, 1.0f);
            } else {
                curledUV = clamp(in.uv - float2(curlOffset * 0.25f), 0.0f, 1.0f);
            }
            float4 backSample = backfaceTex.sample(samp, float2(1.0f - curledUV.x, curledUV.y));
            float sheen = pow(max(0.0f, cos(theta)), 4.0f) * u.specularStrength * 0.45f;
            float3 rgb = clamp(backSample.rgb * 0.85f + sheen, 0.0f, 1.0f);
            return mix(orig, float4(rgb, backSample.a), clamp(u.mixAmount, 0.0f, 1.0f));
        }
        return orig;
    }

    if (u.style == 2u) { // Card Fold (bi-fold crease)
        float angle = prog * 3.14159265f * 0.92f;
        float c = max(0.08f, abs(cos(angle)));
        float2 foldedUV = in.uv;
        if (u.axis == 0u && in.uv.x > 0.5f) {
            foldedUV.x = 0.5f + (in.uv.x - 0.5f) / c;
            if (foldedUV.x > 1.0f) {
                float4 under = backfaceTex.sample(samp, in.uv);
                return mix(orig, under, clamp(u.mixAmount, 0.0f, 1.0f));
            }
            float4 front = frontTex.sample(samp, foldedUV);
            float foldShadow = mix(1.0f, 0.45f, prog);
            return mix(orig, float4(front.rgb * foldShadow, front.a), clamp(u.mixAmount, 0.0f, 1.0f));
        } else if (u.axis == 1u && in.uv.y > 0.5f) {
            foldedUV.y = 0.5f + (in.uv.y - 0.5f) / c;
            if (foldedUV.y > 1.0f) {
                float4 under = backfaceTex.sample(samp, in.uv);
                return mix(orig, under, clamp(u.mixAmount, 0.0f, 1.0f));
            }
            float4 front = frontTex.sample(samp, foldedUV);
            float foldShadow = mix(1.0f, 0.45f, prog);
            return mix(orig, float4(front.rgb * foldShadow, front.a), clamp(u.mixAmount, 0.0f, 1.0f));
        }
        return orig;
    }

    // style == 0u: 3D Perspective Card Flip
    float angle = prog * 3.14159265f;
    float cosA = cos(angle);
    float sinA = sin(angle);
    bool showBack = cosA < 0.0f;
    float denom = max(0.03f, abs(cosA));

    float2 p = in.uv - 0.5f;
    float perspScale = 1.0f / (1.0f + sinA * p.x * (1.2f / max(0.5f, u.perspectiveFOVRadians)));
    float2 cardUV;
    if (u.axis == 0u) { // horizontal flip around Y axis
        cardUV = float2(p.x / denom, p.y * perspScale) + 0.5f;
    } else if (u.axis == 1u) { // vertical flip around X axis
        cardUV = float2(p.x * perspScale, p.y / denom) + 0.5f;
    } else { // diagonal
        float2 rot = openstar_fxRotate2D(p, 0.785398f, u.aspectRatio);
        rot.x /= denom;
        cardUV = openstar_fxRotate2D(rot, -0.785398f, u.aspectRatio) + 0.5f;
    }

    if (cardUV.x < 0.0f || cardUV.x > 1.0f || cardUV.y < 0.0f || cardUV.y > 1.0f) {
        return mix(orig, float4(0.0f), clamp(u.mixAmount, 0.0f, 1.0f));
    }

    float4 sampled = showBack
        ? backfaceTex.sample(samp, float2(1.0f - cardUV.x, cardUV.y))
        : frontTex.sample(samp, cardUV);
    float spec = pow(sinA, 3.0f) * u.specularStrength * 0.28f;
    float3 lit = clamp(sampled.rgb * (0.7f + 0.3f * abs(cosA)) + spec, 0.0f, 1.0f);
    return mix(orig, float4(lit, sampled.a), clamp(u.mixAmount, 0.0f, 1.0f));
}

// #8 Split Screen / Grid / Multi-Clone
fragment float4 openstar_splitScreenGrid(
    OpenStarFXVertexOut in [[stage_in]],
    constant SplitScreenGridUniforms &u [[buffer(0)]],
    texture2d_array<float, access::sample> historyRing [[texture(0)]],
    texture2d<float, access::sample> currentTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = currentTex.sample(samp, in.uv);

    float cols = 2.0f;
    float rows = 2.0f;
    float2 cellUV = in.uv;
    int cellIndex = 0;
    bool onDivider = false;

    if (u.layout == 0u) { cols = 2.0f; rows = 1.0f; }       // 1x2
    else if (u.layout == 1u) { cols = 1.0f; rows = 2.0f; }  // 2x1
    else if (u.layout == 2u) { cols = 2.0f; rows = 2.0f; }  // 2x2
    else if (u.layout == 3u) { cols = 3.0f; rows = 3.0f; }  // 3x3
    else if (u.layout == 4u) { cols = 4.0f; rows = 4.0f; }  // 4x4

    if (u.layout == 5u) { // Diagonal split
        float d = (in.uv.x - 0.5f) + (in.uv.y - 0.5f) + u.phase * 0.25f;
        onDivider = abs(d) < u.dividerWidth;
        cellIndex = (d >= 0.0f) ? 1 : 0;
        cellUV = (in.uv - 0.5f) / max(0.2f, u.cellScale) + 0.5f;
    } else if (u.layout == 6u) { // Radial 4-wedge split
        float2 p = in.uv - 0.5f;
        float theta = atan2(p.y, p.x) + u.phase * 3.14159265f;
        float sector = floor(fract(theta / 6.2831853f) * 4.0f);
        cellIndex = int(sector);
        float wedgeFract = fract(fract(theta / 6.2831853f) * 4.0f);
        onDivider = (min(wedgeFract, 1.0f - wedgeFract) * length(p)) < u.dividerWidth;
        cellUV = (in.uv - 0.5f) / max(0.2f, u.cellScale) + 0.5f;
    } else {
        float2 grid = in.uv * float2(cols, rows);
        float2 cellCoord = floor(grid);
        float2 localUV = fract(grid);
        cellIndex = int(cellCoord.y * cols + cellCoord.x);

        float2 edgeDist = min(localUV, 1.0f - localUV);
        bool internalBorder = (edgeDist.x < u.dividerWidth * cols * 0.5f) || (edgeDist.y < u.dividerWidth * rows * 0.5f);
        onDivider = u.dividerWidth > 0.0001f && internalBorder;
        cellUV = (localUV - 0.5f) / max(0.2f, u.cellScale) + 0.5f + float2(u.phase * 0.1f, 0.0f);
    }

    if (onDivider) {
        return mix(orig, u.dividerColor, clamp(u.mixAmount * u.dividerColor.a, 0.0f, 1.0f));
    }

    uint32_t backOffset = uint32_t(max(0.0f, round(float(cellIndex) * u.cellDelay)));
    float4 sampled;
    if (u.historyCount > 0u && backOffset > 0u) {
        uint32_t slice = openstar_fxRingSlice(u.currentSlice, backOffset, u.historyCount, u.ringCapacity);
        sampled = historyRing.sample(samp, fract(cellUV), slice);
    } else {
        sampled = currentTex.sample(samp, fract(cellUV));
    }
    return mix(orig, sampled, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #9 Echo / Ghost Trail / Motion Strobe
fragment float4 openstar_echoGhostTrail(
    OpenStarFXVertexOut in [[stage_in]],
    constant EchoGhostTrailUniforms &u [[buffer(0)]],
    texture2d_array<float, access::sample> historyRing [[texture(0)]],
    texture2d<float, access::sample> currentTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = currentTex.sample(samp, in.uv);
    if (u.historyCount <= 1u || u.echoCount == 0u) {
        return orig;
    }

    uint32_t count = clamp(u.echoCount, 1u, 16u);
    uint32_t stepFrames = max(1u, u.frameDelay);
    float weight = clamp(u.decay, 0.05f, 0.98f);

    float4 accum = orig;
    for (uint32_t i = 1u; i <= count; ++i) {
        uint32_t backFrames = i * stepFrames;
        if (backFrames >= u.historyCount) {
            break;
        }
        uint32_t slice = openstar_fxRingSlice(u.currentSlice, backFrames, u.historyCount, u.ringCapacity);
        float4 echoSample = historyRing.sample(samp, in.uv, slice);

        if (u.blendMode == 0u) { // add
            accum.rgb = clamp(accum.rgb + echoSample.rgb * weight, 0.0f, 1.0f);
        } else if (u.blendMode == 1u) { // screen
            float3 s = echoSample.rgb * weight;
            accum.rgb = accum.rgb + s - accum.rgb * s;
        } else if (u.blendMode == 3u) { // lighten
            accum.rgb = max(accum.rgb, echoSample.rgb * weight);
        } else { // normal
            accum.rgb = mix(accum.rgb, echoSample.rgb, weight * 0.5f);
        }
        accum.a = max(accum.a, echoSample.a * weight);
        weight *= clamp(u.decay, 0.05f, 0.98f);
    }

    return mix(orig, accum, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #10 Slit-Scan / Time Displacement
fragment float4 openstar_slitScanTimeDisplacement(
    OpenStarFXVertexOut in [[stage_in]],
    constant SlitScanUniforms &u [[buffer(0)]],
    texture2d_array<float, access::sample> historyRing [[texture(0)]],
    texture2d<float, access::sample> currentTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = currentTex.sample(samp, in.uv);
    if (u.historyCount <= 1u) {
        return orig;
    }

    float tVal = 0.0f;
    if (u.pattern == 0u) { // vertical gradient
        tVal = fract(in.uv.y * u.waveFrequency + u.phase);
    } else if (u.pattern == 1u) { // horizontal gradient
        tVal = fract(in.uv.x * u.waveFrequency + u.phase);
    } else if (u.pattern == 2u) { // radial
        float r = length(in.uv - 0.5f) * 2.0f;
        tVal = fract(r * u.waveFrequency + u.phase);
    } else { // luminance map
        float luma = dot(orig.rgb, float3(0.2126f, 0.7152f, 0.0722f));
        tVal = fract(luma * u.waveFrequency + u.phase);
    }

    float maxAvail = float(min(u.maxFrameOffset, u.historyCount - 1u));
    float fOffset = clamp(tVal, 0.0f, 1.0f) * maxAvail;
    uint32_t backA = uint32_t(floor(fOffset));
    uint32_t backB = min(uint32_t(ceil(fOffset)), uint32_t(maxAvail));
    float fracT = fract(fOffset);

    uint32_t sliceA = openstar_fxRingSlice(u.currentSlice, backA, u.historyCount, u.ringCapacity);
    uint32_t sliceB = openstar_fxRingSlice(u.currentSlice, backB, u.historyCount, u.ringCapacity);
    float4 sampleA = historyRing.sample(samp, in.uv, sliceA);
    float4 sampleB = historyRing.sample(samp, in.uv, sliceB);
    float4 effected = mix(sampleA, sampleB, fracT);

    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}
