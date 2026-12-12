#include <metal_stdlib>
using namespace metal;

// 16-byte aligned 3D vertex (strictly float4 — zero float3)
struct Vertex3D {
    float4 position; // xyz = local position, w = 1.0
    float4 normal;   // xyz = local normal, w = 0.0
    float4 uvColor;  // xy = texture UV, z = facet/tile index, w = 1.0
};

// 16-byte aligned 3D uniforms (strictly float4 / float4x4 — zero float3)
struct Uniforms3D {
    float4x4 modelMatrix;
    float4x4 viewProjectionMatrix;
    float4x4 normalMatrix;
    float4 cameraPosition;   // xyz = camera world pos, w = timeSeconds
    float4 lightDirection;   // xyz = normalized key light dir, w = lightIntensity
    float4 baseTint;         // rgba tint
    float4 rimColor;         // rgb rim light color, a = rimStrength
    float4 materialParams;   // x = shininess, y = metallic, z = ambient, w = renderMode (0=textured, 1=hologram, 2=wireframeTint, 3=chrome)
};

struct Rasterizer3DOut {
    float4 clipPosition [[position]];
    float4 worldPosition;
    float4 worldNormal;
    float2 uv;
    float facetID;
};

vertex Rasterizer3DOut openstar3d_vertex(
    const device Vertex3D* vertices [[buffer(0)]],
    constant Uniforms3D& u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    Vertex3D v = vertices[vid];
    float4 worldPos = u.modelMatrix * float4(v.position.xyz, 1.0);
    float4 worldNorm = u.normalMatrix * float4(v.normal.xyz, 0.0);

    Rasterizer3DOut out;
    out.clipPosition = u.viewProjectionMatrix * worldPos;
    out.worldPosition = worldPos;
    out.worldNormal = float4(normalize(worldNorm.xyz), 0.0);
    out.uv = v.uvColor.xy;
    out.facetID = v.uvColor.z;
    return out;
}

fragment float4 openstar3d_fragment(
    Rasterizer3DOut in [[stage_in]],
    constant Uniforms3D& u [[buffer(0)]],
    texture2d<float, access::sample> albedoTex [[texture(0)]]
) {
    constexpr sampler texSampler(
        mag_filter::linear,
        min_filter::linear,
        mip_filter::linear,
        address::repeat
    );

    float3 N = normalize(in.worldNormal.xyz);
    if (!is_null_texture(albedoTex)) {
        // Flip normal for double-sided backfaces
    }
    float3 V = normalize(u.cameraPosition.xyz - in.worldPosition.xyz);
    if (dot(N, V) < 0.0) {
        N = -N;
    }

    float3 L = normalize(u.lightDirection.xyz);
    float3 H = normalize(L + V);

    float4 texColor = albedoTex.sample(texSampler, in.uv);
    float3 albedo = texColor.rgb * u.baseTint.rgb;

    float ambient = clamp(u.materialParams.z, 0.05, 0.9);
    float ndotl = max(dot(N, L), 0.0);
    float diffuse = ndotl * u.lightDirection.w;

    float shininess = max(u.materialParams.x, 4.0);
    float spec = pow(max(dot(N, H), 0.0), shininess) * (0.35 + 0.65 * u.materialParams.y);

    // Secondary cool rim light for studio Video Star 3D pop
    float fresnel = pow(1.0 - max(dot(N, V), 0.0), 2.8);
    float3 rim = u.rimColor.rgb * (fresnel * u.rimColor.a);

    float3 lit = albedo * (ambient + diffuse) + float3(spec) + rim;

    int mode = int(round(u.materialParams.w));
    if (mode == 1) {
        // Hologram mode: iridescent scanlines + Fresnel edge glow
        float scan = 0.78 + 0.22 * sin(in.worldPosition.y * 42.0 + u.cameraPosition.w * 8.0);
        float3 holo = float3(
            0.5 + 0.5 * sin(fresnel * 6.0 + u.cameraPosition.w * 2.0),
            0.6 + 0.4 * cos(fresnel * 5.0 + 1.2),
            0.95
        );
        lit = mix(lit, holo * 1.25, 0.45 + 0.45 * fresnel) * scan;
    } else if (mode == 2) {
        // Wireframe / Neon Edge Highlight mode
        float2 grid = abs(fract(in.uv * 8.0 - 0.5) - 0.5) / max(fwidth(in.uv * 8.0), float2(0.001));
        float line = 1.0 - min(min(grid.x, grid.y), 1.0);
        lit = mix(lit * 0.55, u.rimColor.rgb * 1.4, line * 0.85 + fresnel * 0.4);
    } else if (mode == 3) {
        // Liquid Chrome Y2K reflective mode
        float3 R = reflect(-V, N);
        float2 envUV = float2(atan2(R.z, R.x) / (2.0 * 3.14159265) + 0.5, asin(clamp(R.y, -1.0, 1.0)) / 3.14159265 + 0.5);
        float3 envSample = albedoTex.sample(texSampler, envUV).rgb;
        float3 chromeGrad = mix(float3(0.18, 0.22, 0.32), float3(0.96, 0.98, 1.0), clamp(R.y * 0.5 + 0.5, 0.0, 1.0));
        lit = mix(lit, chromeGrad * (0.45 + 0.75 * envSample) + float3(spec * 1.6), 0.72) + rim;
    }

    return float4(clamp(lit, 0.0, 1.0), clamp(texColor.a * u.baseTint.a, 0.0, 1.0));
}
