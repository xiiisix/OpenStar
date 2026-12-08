#include "OpenStarShadersTypes.h"

// #11 Wave Warp
fragment float4 openstar_waveWarp(
    OpenStarFXVertexOut in [[stage_in]],
    constant WaveWarpUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 dir = float2(cos(u.directionRadians), sin(u.directionRadians));
    float2 perp = float2(-dir.y, dir.x);

    float coord = dot(in.uv - 0.5f, perp) / max(0.02f, u.width) + u.timeSeconds * u.speed + u.phase;
    float wave = 0.0f;
    if (u.waveType == 0u) { // sine
        wave = sin(coord * 6.2831853f);
    } else if (u.waveType == 1u) { // square
        wave = (fract(coord) < 0.5f) ? 1.0f : -1.0f;
    } else if (u.waveType == 2u) { // triangle
        wave = 1.0f - 4.0f * abs(round(coord - 0.25f) - (coord - 0.25f));
    } else { // sawtooth
        wave = 2.0f * fract(coord) - 1.0f;
    }

    float edgePin = 1.0f;
    if (u.pinEdges != 0u) {
        float2 edge = min(in.uv, 1.0f - in.uv);
        edgePin = smoothstep(0.0f, 0.15f, min(edge.x, edge.y));
    }

    float2 shiftedUV = in.uv + dir * (wave * u.height * edgePin);
    float4 effected = openstar_fxSampleUV(inputTex, samp, shiftedUV, 1u);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #12 Ripple (Water Drop)
fragment float4 openstar_ripple(
    OpenStarFXVertexOut in [[stage_in]],
    constant RippleUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 delta = in.uv - u.center;
    float2 aspectDelta = float2(delta.x * u.aspectRatio, delta.y);
    float dist = length(aspectDelta);

    if (dist > u.radius || dist < 1e-5f) {
        return orig;
    }

    float normR = dist / max(0.02f, u.radius);
    float envelope = pow(max(0.0f, 1.0f - normR), max(0.0f, u.damping));
    float disp = sin(dist * u.frequency - u.timeSeconds * u.speed) * u.amplitude * envelope;
    float2 offset = normalize(delta) * disp;

    float4 effected = openstar_fxSampleUV(inputTex, samp, in.uv + offset, 1u);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #13 Turbulent Displace (multi-octave 3D Simplex Noise)
fragment float4 openstar_turbulentDisplace(
    OpenStarFXVertexOut in [[stage_in]],
    constant TurbulentDisplaceUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    if (u.amount <= 1e-5f) {
        return orig;
    }

    float freq = 3.0f / max(0.04f, u.size);
    float2 baseP = (in.uv - u.offset) * float2(u.aspectRatio, 1.0f) * freq;
    uint32_t octaves = clamp(u.complexity, 1u, 8u);

    float dx = 0.0f;
    float dy = 0.0f;
    float amp = 1.0f;
    float normSum = 0.0f;

    for (uint32_t i = 0u; i < octaves; ++i) {
        float f = pow(2.0f, float(i));
        dx += amp * openstar_fxSimplex3D(float3(baseP * f, u.evolution));
        dy += amp * openstar_fxSimplex3D(float3((baseP + float2(31.4f, 17.8f)) * f, u.evolution + 11.3f));
        normSum += amp;
        amp *= 0.5f;
    }

    float2 disp = float2(dx, dy) / max(1e-4f, normSum) * (u.amount * 0.25f);
    float4 effected = openstar_fxSampleUV(inputTex, samp, in.uv + disp, 1u);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #14 Pinch / Bulge & Twirl / Vortex
fragment float4 openstar_pinchBulgeTwirl(
    OpenStarFXVertexOut in [[stage_in]],
    constant PinchBulgeTwirlUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 delta = in.uv - u.center;
    float2 aspectDelta = float2(delta.x * u.aspectRatio, delta.y);
    float r = length(aspectDelta);
    float maxR = max(0.05f, u.radius);

    if (r >= maxR) {
        return orig;
    }

    float2 warpedUV = in.uv;
    if (u.mode == 0u) { // Pinch / Bulge
        float percent = r / maxR;
        float factor = (u.strength >= 0.0f)
            ? pow(percent, u.strength * 1.5f)
            : pow(percent, 1.0f / max(0.15f, 1.0f - u.strength));
        float safePercent = max(1e-5f, percent);
        warpedUV = u.center + delta * (factor / safePercent);
    } else { // Twirl / Vortex
        float percent = (maxR - r) / maxR;
        float theta = percent * percent * u.angleRadians;
        warpedUV = openstar_fxRotate2D(delta, theta, u.aspectRatio) + u.center;
    }

    float4 effected = openstar_fxSampleUV(inputTex, samp, warpedUV, 1u);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #15 Fisheye / Optical Lens Distortion
fragment float4 openstar_fisheyeLens(
    OpenStarFXVertexOut in [[stage_in]],
    constant FisheyeLensUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 delta = (in.uv - u.center) / max(0.2f, u.zoom);
    float2 aspectDelta = float2(delta.x * u.aspectRatio, delta.y);
    float r2 = dot(aspectDelta, aspectDelta);

    float k = u.fov;
    float2 rDist = delta * (1.0f + k * r2);
    float2 gDist = delta * (1.0f + k * r2 * (1.0f - u.chromaticFringe * 0.08f));
    float2 bDist = delta * (1.0f + k * r2 * (1.0f - u.chromaticFringe * 0.16f));

    float4 rSample = openstar_fxSampleUV(inputTex, samp, u.center + rDist, 1u);
    float4 gSample = openstar_fxSampleUV(inputTex, samp, u.center + gDist, 1u);
    float4 bSample = openstar_fxSampleUV(inputTex, samp, u.center + bDist, 1u);

    float4 effected = float4(rSample.r, gSample.g, bSample.b, gSample.a);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #16 Perspective Corner Pin / 4-Point Warp
fragment float4 openstar_perspectiveCornerPin(
    OpenStarFXVertexOut in [[stage_in]],
    constant CornerPinUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 srcUV = float2(-1.0f);

    if (u.perspectiveCorrect != 0u) {
        float3 col0 = u.invHomographyCol0.xyz;
        float3 col1 = u.invHomographyCol1.xyz;
        float3 col2 = u.invHomographyCol2.xyz;
        float3 p = col0 * in.uv.x + col1 * in.uv.y + col2;
        if (abs(p.z) > 1e-6f) {
            srcUV = p.xy / p.z;
        }
    } else {
        // Bilinear inverse via iterative Newton refinement on unit quad
        float2 tl = u.corners01.xy;
        float2 tr = u.corners01.zw;
        float2 bl = u.corners23.xy;
        float2 br = u.corners23.zw;
        float2 uvGuess = in.uv;
        for (int i = 0; i < 6; ++i) {
            float2 top = mix(tl, tr, uvGuess.x);
            float2 bot = mix(bl, br, uvGuess.x);
            float2 pos = mix(top, bot, uvGuess.y);
            float2 dU = mix(tr - tl, br - bl, uvGuess.y);
            float2 dV = bot - top;
            float det = dU.x * dV.y - dU.y * dV.x;
            if (abs(det) < 1e-6f) { break; }
            float2 err = in.uv - pos;
            uvGuess += float2(err.x * dV.y - err.y * dV.x, dU.x * err.y - dU.y * err.x) / det;
        }
        srcUV = uvGuess;
    }

    if (srcUV.x < 0.0f || srcUV.x > 1.0f || srcUV.y < 0.0f || srcUV.y > 1.0f) {
        return mix(orig, float4(0.0f), clamp(u.mixAmount, 0.0f, 1.0f));
    }

    float4 warped = inputTex.sample(samp, srcUV);
    return mix(orig, warped, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #17 Liquify / Smudge Mesh
fragment float4 openstar_liquifyMesh(
    OpenStarFXVertexOut in [[stage_in]],
    constant LiquifyMeshUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    texture2d<float, access::sample> displacementTex [[texture(1)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 delta = displacementTex.sample(samp, in.uv).rg * u.intensity;

    if (u.smoothEdges != 0u) {
        float2 edge = min(in.uv, 1.0f - in.uv);
        delta *= smoothstep(0.0f, 0.08f, min(edge.x, edge.y));
    }

    float4 effected = openstar_fxSampleUV(inputTex, samp, in.uv - delta, 1u);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #18 Mirror & Kaleidoscope
fragment float4 openstar_mirrorKaleidoscope(
    OpenStarFXVertexOut in [[stage_in]],
    constant MirrorKaleidoscopeUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 srcUV = in.uv;

    if (u.mode == 0u) { // mirrorH
        srcUV.x = (in.uv.x > 0.5f) ? (1.0f - in.uv.x) : in.uv.x;
    } else if (u.mode == 1u) { // mirrorV
        srcUV.y = (in.uv.y > 0.5f) ? (1.0f - in.uv.y) : in.uv.y;
    } else if (u.mode == 2u) { // mirrorQuad
        srcUV.x = (in.uv.x > 0.5f) ? (1.0f - in.uv.x) : in.uv.x;
        srcUV.y = (in.uv.y > 0.5f) ? (1.0f - in.uv.y) : in.uv.y;
    } else { // Kaleidoscope
        float2 p = (in.uv - u.center) / max(0.2f, u.zoom);
        float2 aspectP = float2(p.x * u.aspectRatio, p.y);
        float r = length(aspectP);
        float theta = atan2(aspectP.y, aspectP.x) + u.angleRadians;
        float sectorAngle = 6.28318530718f / float(clamp(u.segments, 2u, 32u));
        float a = fmod(abs(theta), sectorAngle);
        if (a > sectorAngle * 0.5f) {
            a = sectorAngle - a;
        }
        float2 folded = float2(cos(a) * r / max(1e-4f, u.aspectRatio), sin(a) * r);
        srcUV = folded + u.center;
    }

    float4 effected = openstar_fxSampleUV(inputTex, samp, srcUV, 1u);
    return mix(orig, effected, clamp(u.mixAmount, 0.0f, 1.0f));
}

// #19 Spherize / Cylinder Wrap
fragment float4 openstar_spherizeCylinderWrap(
    OpenStarFXVertexOut in [[stage_in]],
    constant SpherizeCylinderUniforms &u [[buffer(0)]],
    texture2d<float, access::sample> inputTex [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 orig = inputTex.sample(samp, in.uv);
    float2 p = (in.uv - 0.5f) * 2.0f;
    p.x *= u.aspectRatio;
    float R = max(0.1f, u.radius);

    float2 wrappedUV = in.uv;
    float diffuse = 1.0f;

    if (u.shape == 0u) { // 3D Sphere
        float r2 = dot(p, p);
        if (r2 > R * R) {
            return mix(orig, float4(0.0f), clamp(u.mixAmount, 0.0f, 1.0f));
        }
        float nz = sqrt(max(0.0f, R * R - r2)) / R;
        float3 n = normalize(float3(p.x / R, -p.y / R, nz));
        float lon = atan2(n.x, n.z) + u.rotYRadians;
        float lat = asin(clamp(n.y, -1.0f, 1.0f)) + u.rotXRadians;
        wrappedUV = float2(fract(lon / 6.2831853f + 0.5f), clamp(0.5f - lat / 3.14159265f, 0.0f, 1.0f));
        diffuse = mix(1.0f, max(0.15f, dot(n, normalize(float3(0.4f, 0.5f, 0.75f)))), u.shading);
    } else if (u.shape == 1u) { // Vertical Cylinder
        if (abs(p.x) > R) {
            return mix(orig, float4(0.0f), clamp(u.mixAmount, 0.0f, 1.0f));
        }
        float xNorm = p.x / R;
        float nz = sqrt(max(0.0f, 1.0f - xNorm * xNorm));
        float angle = atan2(xNorm, nz) + u.rotYRadians;
        wrappedUV = float2(fract(angle / 6.2831853f + 0.5f), fract(in.uv.y + u.rotXRadians / 6.2831853f));
        diffuse = mix(1.0f, max(0.18f, dot(float3(xNorm, 0.0f, nz), normalize(float3(0.45f, 0.0f, 0.89f)))), u.shading);
    } else { // Horizontal Cylinder
        if (abs(p.y) > R) {
            return mix(orig, float4(0.0f), clamp(u.mixAmount, 0.0f, 1.0f));
        }
        float yNorm = p.y / R;
        float nz = sqrt(max(0.0f, 1.0f - yNorm * yNorm));
        float angle = atan2(yNorm, nz) + u.rotXRadians;
        wrappedUV = float2(fract(in.uv.x + u.rotYRadians / 6.2831853f), fract(angle / 6.2831853f + 0.5f));
        diffuse = mix(1.0f, max(0.18f, dot(float3(0.0f, -yNorm, nz), normalize(float3(0.0f, 0.45f, 0.89f)))), u.shading);
    }

    float4 texSample = openstar_fxSampleUV(inputTex, samp, wrappedUV, 1u);
    float4 lit = float4(clamp(texSample.rgb * diffuse, 0.0f, 1.0f), texSample.a);
    return mix(orig, lit, clamp(u.mixAmount, 0.0f, 1.0f));
}
