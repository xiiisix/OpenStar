#ifndef OPENSTAR_SHADERS_TYPES_PART3_H
#define OPENSTAR_SHADERS_TYPES_PART3_H

#include "OpenStarShadersTypesPart2.h"

// #40 Kuwahara Oil Paint (16 bytes)
struct KuwaharaOilPaintUniforms {
    uint32_t radius;
    float sharpness;
    float saturationBoost;
    float mixAmount;
};

// #41 Thermal Infrared (16 bytes)
struct ThermalInfraredUniforms {
    uint32_t palette; // 0=ironbow, 1=predator, 2=nightVision, 3=plasma
    float contrast;
    float heatShift;
    float mixAmount;
};

// #42 Pencil Sketch & Charcoal (48 bytes)
struct PencilSketchUniforms {
    float4 paperTint;
    float4 inkColor;
    float strokeDensity;
    float edgeStrength;
    float colorBlend;
    float mixAmount;
};

// #43 Emboss & Metallic Relief (32 bytes)
struct EmbossReliefUniforms {
    float angleRadians;
    float depth;
    float ambient;
    float mixAmount;
    uint32_t metallic;
    uint32_t _pad0;
    uint32_t _pad1;
    uint32_t _pad2;
};

// #44 Tilt-Shift Miniature Blur (32 bytes)
struct TiltShiftBlurUniforms {
    float2 focusCenter;
    float focusWidth;
    float angleRadians;
    float blurStrength;
    float saturationBoost;
    float mixAmount;
    float aspectRatio;
};

// #45 Bokeh Blur (32 bytes)
struct BokehBlurUniforms {
    float radius;
    float highlightBoost;
    float threshold;
    float mixAmount;
    uint32_t apertureBlades;
    float aspectRatio;
    float _pad0;
    float _pad1;
};

// #46 Hyper Kaleido Tunnel (32 bytes)
struct KaleidoTunnelUniforms {
    float2 center;
    float zoomSpeed;
    float twist;
    float depthFog;
    float timeSeconds;
    uint32_t segments;
    float mixAmount;
};

// #47 Laser Scan & Cyber Grid (48 bytes)
struct LaserScanSweepUniforms {
    float4 laserColor;
    uint32_t mode; // 0=horizontalScan, 1=verticalScan, 2=cyberGrid, 3=radarRing
    float speed;
    float lineWidth;
    float glowIntensity;
    float timeSeconds;
    float mixAmount;
    float aspectRatio;
    float _pad0;
};

// #48 Rain Glass & Condensation (32 bytes)
struct RainGlassUniforms {
    float dropDensity;
    float dropSize;
    float streakSpeed;
    float refraction;
    float fogBlur;
    float timeSeconds;
    float mixAmount;
    float aspectRatio;
};

// #49 Anime / Cartoon Cel Shader (48 bytes)
struct CartoonCelUniforms {
    float4 outlineColor;
    uint32_t colorBands;
    float outlineThreshold;
    float outlineThickness;
    float saturationBoost;
    float mixAmount;
    float _pad0;
    float _pad1;
    float _pad2;
};

// #50 Chromatic Ghost Echo (64 bytes)
struct GhostColorEchoUniforms {
    float4 tintStart;
    float4 tintEnd;
    float2 offset;
    float decay;
    float mixAmount;
    uint32_t echoLayers;
    uint32_t _pad0;
    uint32_t _pad1;
    uint32_t _pad2;
};

#endif // OPENSTAR_SHADERS_TYPES_PART3_H
