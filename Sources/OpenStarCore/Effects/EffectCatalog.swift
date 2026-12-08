import Foundation

/// Authoritative registry of all 50 atomic Metal GPU shaders (backing `MegaEffectLibrary`).
public enum EffectCatalog {
    public static func descriptor(for identifier: EffectIdentifier) -> ConcreteEffectDescriptor {
        guard let match = descriptorMap[identifier] else {
            preconditionFailure("Missing descriptor for EffectIdentifier.\(identifier.rawValue)")
        }
        return match
    }

    public static func descriptors(in category: EffectCategory) -> [ConcreteEffectDescriptor] {
        allDescriptors.filter { $0.category == category }
    }

    public static func makeInstance(of identifier: EffectIdentifier) -> EffectInstance {
        EffectInstance(descriptor: descriptor(for: identifier))
    }

    private static let descriptorMap: [EffectIdentifier: ConcreteEffectDescriptor] = Dictionary(
        uniqueKeysWithValues: allDescriptors.map { ($0.identifier, $0) }
    )

    // MARK: - Complete 39-Effect Specification

    public static let allDescriptors: [ConcreteEffectDescriptor] = [
        // =========================================================================
        // Category 1: Motion, Tile, Shake & 3D Geometry (#1 - #10)
        // =========================================================================
        ConcreteEffectDescriptor(
            identifier: .motionTile,
            number: 1,
            displayName: "Motion Tile (Mirrored/Repeat)",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_motionTile",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("tileWidth", "Tile Width", min: 0.05, max: 4.0, defaultValue: 1.0, step: 0.01),
                floatParam("tileHeight", "Tile Height", min: 0.05, max: 4.0, defaultValue: 1.0, step: 0.01),
                pointParam("center", "Center (X/Y)"),
                boolParam("mirrorEdges", "Mirror Edges", defaultValue: true),
                floatParam("phase", "Phase", min: -3600, max: 3600, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .cameraShake,
            number: 2,
            displayName: "Camera Shake / Procedural Wiggle",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_cameraShake",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("frequency", "Frequency", min: 0.1, max: 30.0, defaultValue: 6.0, step: 0.1, unit: "Hz"),
                floatParam("amplitude", "Amplitude", min: 0.0, max: 1.0, defaultValue: 0.25, step: 0.01),
                floatParam("xWeight", "X Weight", min: 0.0, max: 2.0, defaultValue: 1.0, step: 0.01),
                floatParam("yWeight", "Y Weight", min: 0.0, max: 2.0, defaultValue: 1.0, step: 0.01),
                floatParam("rotWeight", "Rotation Weight", min: 0.0, max: 2.0, defaultValue: 0.4, step: 0.01),
                floatParam("zoomWeight", "Zoom Weight", min: 0.0, max: 2.0, defaultValue: 0.2, step: 0.01),
                floatParam("skewWeight", "Skew Weight", min: 0.0, max: 2.0, defaultValue: 0.1, step: 0.01),
                intParam("seed", "Random Seed", min: 0, max: 99999, defaultValue: 42, keyframeable: false),
                intParam("motionBlurSamples", "Motion Blur Samples", min: 1, max: 32, defaultValue: 8)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .twitchJitter,
            number: 3,
            displayName: "Twitch / Jitter",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_twitchJitter",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("speed", "Speed", min: 0.1, max: 30.0, defaultValue: 8.0, step: 0.1, unit: "Hz"),
                floatParam("amount", "Amount", min: 0.0, max: 1.0, defaultValue: 0.35, step: 0.01),
                floatParam("scaleSpike", "Scale Spike", min: 0.0, max: 2.0, defaultValue: 0.4, step: 0.01),
                floatParam("positionSpike", "Position Spike", min: 0.0, max: 1.0, defaultValue: 0.25, step: 0.01),
                floatParam("exposureFlash", "Exposure Flash", min: 0.0, max: 3.0, defaultValue: 0.5, step: 0.01),
                floatParam("rgbSplit", "RGB Split", min: 0.0, max: 1.0, defaultValue: 0.3, step: 0.01),
                intParam("seed", "Random Seed", min: 0, max: 99999, defaultValue: 17, keyframeable: false)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .directionalRadialBlur,
            number: 4,
            displayName: "Directional Motion Blur & Radial Zoom Blur",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_directionalRadialBlur",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("mode", "Blur Mode", options: [
                    ("directional", "Directional Motion"),
                    ("radialZoom", "Radial Zoom")
                ], defaultID: "radialZoom", hint: .segmentedPicker),
                floatParam("angle", "Angle", min: -360.0, max: 360.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("distance", "Distance / Zoom Strength", min: 0.0, max: 1.0, defaultValue: 0.25, step: 0.01),
                pointParam("center", "Center (X/Y)"),
                intParam("samples", "Samples", min: 1, max: 32, defaultValue: 16)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .spinSwirlTransition,
            number: 5,
            displayName: "Spin / Swirl Transition",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_spinSwirl",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("angle", "Spin Angle", min: -3600.0, max: 3600.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("swirlStrength", "Swirl Strength", min: -2.0, max: 2.0, defaultValue: 0.0, step: 0.01),
                floatParam("radialBlur", "Radial Motion Blur", min: 0.0, max: 1.0, defaultValue: 0.4, step: 0.01),
                pointParam("center", "Center (X/Y)"),
                boolParam("mirrorEdges", "Mirror Edges", defaultValue: true)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .cube3D,
            number: 6,
            displayName: "3D Cube / 3D Box",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_cube3D",
            pipelineKind: .geometry3DPass,
            parameters: [
                floatParam("rotX", "Rotation X (Pitch)", min: -3600.0, max: 3600.0, defaultValue: 15.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("rotY", "Rotation Y (Yaw)", min: -3600.0, max: 3600.0, defaultValue: 35.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("rotZ", "Rotation Z (Roll)", min: -3600.0, max: 3600.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("perspectiveFOV", "Perspective FOV", min: 15.0, max: 120.0, defaultValue: 55.0, step: 0.5, unit: "°"),
                floatParam("spacing", "Face Spacing", min: 0.5, max: 2.5, defaultValue: 1.0, step: 0.01),
                floatParam("lightIntensity", "Directional Light", min: 0.0, max: 2.0, defaultValue: 0.85, step: 0.01),
                floatParam("shadowStrength", "Shadow Strength", min: 0.0, max: 1.0, defaultValue: 0.5, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .flipPageCurl3D,
            number: 7,
            displayName: "3D Flip / Page Curl / Card Fold",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_flipPageCurl3D",
            pipelineKind: .geometry3DPass,
            parameters: [
                enumParam("style", "Fold Style", options: [
                    ("cardFlip", "Card Flip"),
                    ("pageCurl", "Page Curl"),
                    ("cardFold", "Card Fold")
                ], defaultID: "cardFlip"),
                floatParam("progress", "Progress", min: 0.0, max: 1.0, defaultValue: 0.25, step: 0.01),
                enumParam("axis", "Axis", options: [
                    ("horizontal", "Horizontal"),
                    ("vertical", "Vertical"),
                    ("diagonal", "Diagonal")
                ], defaultID: "horizontal", hint: .segmentedPicker),
                floatParam("curlRadius", "Curl Radius", min: 0.02, max: 0.5, defaultValue: 0.15, step: 0.01),
                floatParam("perspectiveFOV", "Perspective FOV", min: 15.0, max: 120.0, defaultValue: 50.0, step: 0.5, unit: "°"),
                floatParam("specularStrength", "Specular Highlight", min: 0.0, max: 2.0, defaultValue: 0.6, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .splitScreenGrid,
            number: 8,
            displayName: "Split Screen / Grid / Multi-Clone",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_splitScreenGrid",
            pipelineKind: .temporalHistoryBuffer,
            requiresTemporalFrames: 16,
            parameters: [
                enumParam("layout", "Grid Layout", options: [
                    ("1x2", "1×2"),
                    ("2x1", "2×1"),
                    ("2x2", "2×2"),
                    ("3x3", "3×3"),
                    ("4x4", "4×4"),
                    ("diagonal", "Diagonal"),
                    ("radial", "Radial")
                ], defaultID: "2x2"),
                floatParam("cellDelay", "Per-Cell Frame Delay", min: 0.0, max: 15.0, defaultValue: 2.0, step: 0.5, unit: "f"),
                floatParam("dividerWidth", "Divider Width", min: 0.0, max: 0.05, defaultValue: 0.004, step: 0.001),
                colorParam("dividerColor", "Divider Color", defaultColor: .white),
                floatParam("cellScale", "Cell Zoom", min: 0.5, max: 2.0, defaultValue: 1.0, step: 0.01),
                floatParam("phase", "Grid Phase", min: -2.0, max: 2.0, defaultValue: 0.0, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .echoGhostTrail,
            number: 9,
            displayName: "Echo / Ghost Trail / Motion Strobe",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_echoGhostTrail",
            pipelineKind: .temporalHistoryBuffer,
            requiresTemporalFrames: 30,
            parameters: [
                intParam("echoCount", "Echo Count", min: 1, max: 16, defaultValue: 5),
                floatParam("decay", "Decay", min: 0.05, max: 0.98, defaultValue: 0.65, step: 0.01),
                intParam("frameDelay", "Frame Delay", min: 1, max: 10, defaultValue: 2),
                enumParam("blendMode", "Blend Mode", options: [
                    ("add", "Add"),
                    ("screen", "Screen"),
                    ("normal", "Normal"),
                    ("lighten", "Lighten")
                ], defaultID: "screen")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .slitScanTimeDisplacement,
            number: 10,
            displayName: "Slit-Scan / Time Displacement",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_slitScanTimeDisplacement",
            pipelineKind: .temporalHistoryBuffer,
            requiresTemporalFrames: 30,
            parameters: [
                enumParam("pattern", "Scan Pattern", options: [
                    ("vertical", "Vertical"),
                    ("horizontal", "Horizontal"),
                    ("radial", "Radial"),
                    ("luminance", "Luminance Gradient")
                ], defaultID: "vertical"),
                intParam("maxFrameOffset", "Max Frame Offset", min: 1, max: 30, defaultValue: 15),
                floatParam("waveFrequency", "Wave Frequency", min: 0.25, max: 8.0, defaultValue: 1.0, step: 0.05),
                floatParam("phase", "Phase", min: -10.0, max: 10.0, defaultValue: 0.0, step: 0.01)
            ]
        ),

        // =========================================================================
        // Category 2: Warps, Liquify & Optical Distortions (#11 - #19)
        // =========================================================================
        ConcreteEffectDescriptor(
            identifier: .waveWarp,
            number: 11,
            displayName: "Wave Warp",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_waveWarp",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("waveType", "Wave Type", options: [
                    ("sine", "Sine"),
                    ("square", "Square"),
                    ("triangle", "Triangle"),
                    ("sawtooth", "Sawtooth")
                ], defaultID: "sine", hint: .segmentedPicker),
                floatParam("height", "Wave Height", min: 0.0, max: 0.5, defaultValue: 0.06, step: 0.005),
                floatParam("width", "Wave Width", min: 0.02, max: 2.0, defaultValue: 0.25, step: 0.01),
                floatParam("direction", "Direction", min: -360.0, max: 360.0, defaultValue: 90.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("speed", "Speed", min: -10.0, max: 10.0, defaultValue: 1.5, step: 0.05),
                floatParam("phase", "Phase", min: -10.0, max: 10.0, defaultValue: 0.0, step: 0.01),
                boolParam("pinEdges", "Pin Edges", defaultValue: false)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .ripple,
            number: 12,
            displayName: "Ripple (Water Drop)",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_ripple",
            pipelineKind: .singlePassFragment,
            parameters: [
                pointParam("center", "Center (X/Y)"),
                floatParam("radius", "Radius", min: 0.02, max: 2.0, defaultValue: 0.45, step: 0.01),
                floatParam("amplitude", "Amplitude", min: 0.0, max: 0.25, defaultValue: 0.04, step: 0.002),
                floatParam("frequency", "Frequency", min: 1.0, max: 50.0, defaultValue: 18.0, step: 0.5),
                floatParam("damping", "Damping", min: 0.0, max: 10.0, defaultValue: 2.5, step: 0.1),
                floatParam("speed", "Speed", min: -20.0, max: 20.0, defaultValue: 4.0, step: 0.1)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .turbulentDisplace,
            number: 13,
            displayName: "Turbulent Displace",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_turbulentDisplace",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("amount", "Amount", min: 0.0, max: 1.0, defaultValue: 0.2, step: 0.01),
                floatParam("size", "Size", min: 0.05, max: 2.0, defaultValue: 0.35, step: 0.01),
                intParam("complexity", "Complexity (Octaves)", min: 1, max: 8, defaultValue: 4),
                floatParam("evolution", "Evolution", min: -100.0, max: 100.0, defaultValue: 0.0, step: 0.05),
                pointParam("offset", "Offset (X/Y)")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .pinchBulgeTwirl,
            number: 14,
            displayName: "Pinch / Bulge & Twirl / Vortex",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_pinchBulgeTwirl",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("mode", "Warp Mode", options: [
                    ("pinchBulge", "Pinch / Bulge"),
                    ("twirlVortex", "Twirl / Vortex")
                ], defaultID: "pinchBulge", hint: .segmentedPicker),
                pointParam("center", "Center (X/Y)"),
                floatParam("radius", "Radius", min: 0.05, max: 1.5, defaultValue: 0.5, step: 0.01),
                floatParam("strength", "Strength", min: -2.0, max: 2.0, defaultValue: 0.5, step: 0.01),
                floatParam("angle", "Twirl Angle", min: -1080.0, max: 1080.0, defaultValue: 180.0, step: 1.0, unit: "°", hint: .angleDial)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .fisheyeLens,
            number: 15,
            displayName: "Fisheye / Optical Lens Distortion",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_fisheyeLens",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("fov", "Lens Distortion (FOV)", min: -1.5, max: 1.5, defaultValue: 0.65, step: 0.01),
                floatParam("chromaticFringe", "Chromatic Fringe", min: 0.0, max: 1.0, defaultValue: 0.15, step: 0.01),
                floatParam("zoom", "Edge Zoom Compensation", min: 0.5, max: 2.0, defaultValue: 1.0, step: 0.01),
                pointParam("center", "Optical Center (X/Y)")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .perspectiveCornerPin,
            number: 16,
            displayName: "Perspective Corner Pin / 4-Point Warp",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_perspectiveCornerPin",
            pipelineKind: .singlePassFragment,
            parameters: [
                pointParam("topLeft", "Top-Left Corner", defaultPoint: NormalizedPoint(x: 0.0, y: 0.0)),
                pointParam("topRight", "Top-Right Corner", defaultPoint: NormalizedPoint(x: 1.0, y: 0.0)),
                pointParam("bottomLeft", "Bottom-Left Corner", defaultPoint: NormalizedPoint(x: 0.0, y: 1.0)),
                pointParam("bottomRight", "Bottom-Right Corner", defaultPoint: NormalizedPoint(x: 1.0, y: 1.0)),
                boolParam("perspectiveCorrect", "Perspective-Correct Projection", defaultValue: true)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .liquifyMesh,
            number: 17,
            displayName: "Liquify / Smudge Mesh",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_liquifyMesh",
            pipelineKind: .meshDeformation,
            parameters: [
                floatParam("brushRadius", "Brush Radius", min: 0.02, max: 0.5, defaultValue: 0.15, step: 0.01, keyframeable: false),
                floatParam("brushStrength", "Brush Strength", min: 0.0, max: 1.0, defaultValue: 0.6, step: 0.01, keyframeable: false),
                floatParam("intensity", "Mesh Warp Intensity", min: 0.0, max: 2.0, defaultValue: 1.0, step: 0.01),
                boolParam("smoothEdges", "Smooth Boundary", defaultValue: true)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .mirrorKaleidoscope,
            number: 18,
            displayName: "Mirror & Kaleidoscope",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_mirrorKaleidoscope",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("mode", "Symmetry Mode", options: [
                    ("mirrorH", "Mirror Horizontal"),
                    ("mirrorV", "Mirror Vertical"),
                    ("mirrorQuad", "Quad Mirror"),
                    ("kaleidoscope", "Kaleidoscope")
                ], defaultID: "kaleidoscope"),
                intParam("segments", "Segments", min: 2, max: 32, defaultValue: 6),
                floatParam("angle", "Angle", min: -360.0, max: 360.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                pointParam("center", "Center (X/Y)"),
                floatParam("zoom", "Zoom", min: 0.25, max: 4.0, defaultValue: 1.0, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .spherizeCylinderWrap,
            number: 19,
            displayName: "Spherize / Cylinder Wrap",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_spherizeCylinderWrap",
            pipelineKind: .geometry3DPass,
            parameters: [
                enumParam("shape", "Projection Shape", options: [
                    ("sphere", "3D Sphere"),
                    ("cylinderV", "Vertical Cylinder"),
                    ("cylinderH", "Horizontal Cylinder")
                ], defaultID: "sphere", hint: .segmentedPicker),
                floatParam("radius", "Radius", min: 0.1, max: 2.0, defaultValue: 0.85, step: 0.01),
                floatParam("rotX", "Rotation X", min: -360.0, max: 360.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("rotY", "Rotation Y", min: -360.0, max: 360.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("shading", "3D Shading", min: 0.0, max: 1.0, defaultValue: 0.35, step: 0.01)
            ]
        ),

        // =========================================================================
        // Category 3: Glow, Light, Rays & Color Grading (#20 - #30)
        // =========================================================================
        ConcreteEffectDescriptor(
            identifier: .dualKawaseGlow,
            number: 20,
            displayName: "Dual-Kawase Glow / Bloom",
            category: .glowLightColor,
            shaderFunctionName: "openstar_dualKawaseGlow",
            pipelineKind: .multiPassPyramid,
            parameters: [
                floatParam("threshold", "Luminance Threshold", min: 0.0, max: 1.0, defaultValue: 0.55, step: 0.01),
                floatParam("radius", "Glow Radius", min: 0.0, max: 1.0, defaultValue: 0.45, step: 0.01),
                floatParam("intensity", "Intensity", min: 0.0, max: 4.0, defaultValue: 1.2, step: 0.02),
                colorParam("tintColor", "Tint Color", defaultColor: .white),
                boolParam("innerGlow", "Inner Glow", defaultValue: false),
                enumParam("blendMode", "Blend Mode", options: [
                    ("add", "Linear Dodge (Add)"),
                    ("screen", "Screen"),
                    ("softLight", "Soft Light")
                ], defaultID: "add")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .volumetricLightRays,
            number: 21,
            displayName: "Volumetric Light Rays (Shine)",
            category: .glowLightColor,
            shaderFunctionName: "openstar_volumetricLightRays",
            pipelineKind: .singlePassFragment,
            parameters: [
                pointParam("source", "Source (X/Y)"),
                floatParam("rayLength", "Ray Length", min: 0.05, max: 2.0, defaultValue: 0.65, step: 0.01),
                floatParam("brightness", "Brightness", min: 0.0, max: 4.0, defaultValue: 1.4, step: 0.02),
                floatParam("shimmer", "Shimmer", min: 0.0, max: 1.0, defaultValue: 0.25, step: 0.01),
                colorParam("rayColor", "Ray Color", defaultColor: ColorRGBA(r: 1.0, g: 0.92, b: 0.72, a: 1.0)),
                floatParam("threshold", "Source Threshold", min: 0.0, max: 1.0, defaultValue: 0.5, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .lensFlareAnamorphic,
            number: 22,
            displayName: "Lens Flare / Anamorphic Streak",
            category: .glowLightColor,
            shaderFunctionName: "openstar_lensFlareAnamorphic",
            pipelineKind: .multiPassPyramid,
            parameters: [
                floatParam("intensity", "Intensity", min: 0.0, max: 4.0, defaultValue: 1.1, step: 0.02),
                floatParam("angle", "Streak Angle", min: -180.0, max: 180.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("threshold", "Highlight Threshold", min: 0.0, max: 1.0, defaultValue: 0.72, step: 0.01),
                colorParam("color", "Streak Color", defaultColor: .neonCyan),
                floatParam("streakLength", "Streak Length", min: 0.05, max: 1.0, defaultValue: 0.55, step: 0.01),
                pointParam("source", "Flare Center (X/Y)")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .rgbSplitChromatic,
            number: 23,
            displayName: "RGB Split / Chromatic Aberration",
            category: .glowLightColor,
            shaderFunctionName: "openstar_rgbSplitChromatic",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("mode", "Split Mode", options: [
                    ("linear", "Linear"),
                    ("radial", "Radial"),
                    ("barrel", "Barrel")
                ], defaultID: "radial", hint: .segmentedPicker),
                floatParam("redOffset", "Red Offset", min: -0.25, max: 0.25, defaultValue: 0.015, step: 0.001),
                floatParam("greenOffset", "Green Offset", min: -0.25, max: 0.25, defaultValue: 0.0, step: 0.001),
                floatParam("blueOffset", "Blue Offset", min: -0.25, max: 0.25, defaultValue: -0.015, step: 0.001),
                floatParam("angle", "Angle", min: -360.0, max: 360.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                pointParam("center", "Radial Center (X/Y)")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .prismSpectral,
            number: 24,
            displayName: "Prism / Spectral Dispersion",
            category: .glowLightColor,
            shaderFunctionName: "openstar_prismSpectral",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("dispersion", "Spectral Dispersion", min: 0.0, max: 1.0, defaultValue: 0.35, step: 0.01),
                intParam("samples", "Spectrum Samples", min: 3, max: 16, defaultValue: 8),
                floatParam("edgeThreshold", "Edge Threshold", min: 0.0, max: 1.0, defaultValue: 0.2, step: 0.01),
                floatParam("angle", "Dispersion Angle", min: -360.0, max: 360.0, defaultValue: 30.0, step: 1.0, unit: "°", hint: .angleDial),
                pointParam("center", "Center (X/Y)")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .beatFlashStrobe,
            number: 25,
            displayName: "Beat Flash / Exposure Strobe",
            category: .glowLightColor,
            shaderFunctionName: "openstar_beatFlashStrobe",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("intensity", "Flash Intensity", min: 0.0, max: 3.0, defaultValue: 0.85, step: 0.01),
                colorParam("flashColor", "Flash Color", defaultColor: .white),
                floatParam("decayCurve", "Exponential Decay", min: 0.1, max: 10.0, defaultValue: 3.5, step: 0.1),
                enumParam("blendMode", "Blend Mode", options: [
                    ("add", "Add"),
                    ("screen", "Screen"),
                    ("normal", "Overlay Tint")
                ], defaultID: "add")
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .colorGradingSuite,
            number: 26,
            displayName: "Color Grading Suite",
            category: .glowLightColor,
            shaderFunctionName: "openstar_colorGradingSuite",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("exposure", "Exposure", min: -4.0, max: 4.0, defaultValue: 0.0, step: 0.02, unit: "EV"),
                floatParam("brightness", "Brightness", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("contrast", "Contrast", min: 0.0, max: 3.0, defaultValue: 1.0, step: 0.01),
                floatParam("highlights", "Highlights", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("shadows", "Shadows", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("whites", "Whites", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("blacks", "Blacks", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("saturation", "Saturation", min: 0.0, max: 3.0, defaultValue: 1.0, step: 0.01),
                floatParam("vibrance", "Vibrance", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("temperature", "Temperature", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("tint", "Tint", min: -1.0, max: 1.0, defaultValue: 0.0, step: 0.01),
                floatParam("hueShift", "Hue Shift", min: -180.0, max: 180.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("gamma", "Gamma", min: 0.2, max: 3.0, defaultValue: 1.0, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .colorizeDuotoneTritone,
            number: 27,
            displayName: "Colorize / Duotone / Tritone / Gradient Map",
            category: .glowLightColor,
            shaderFunctionName: "openstar_colorizeGradientMap",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("mode", "Mapping Mode", options: [
                    ("colorize", "Colorize"),
                    ("duotone", "Duotone"),
                    ("tritone", "Tritone")
                ], defaultID: "duotone", hint: .segmentedPicker),
                colorParam("shadowColor", "Shadows Color", defaultColor: ColorRGBA(r: 0.06, g: 0.02, b: 0.18, a: 1.0)),
                colorParam("midtoneColor", "Midtones Color", defaultColor: .neonMagenta),
                colorParam("highlightColor", "Highlights Color", defaultColor: .neonCyan)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .selectiveColorIsolation,
            number: 28,
            displayName: "Selective Color Isolation (Color Splash)",
            category: .glowLightColor,
            shaderFunctionName: "openstar_selectiveColorIsolation",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("targetHue", "Target Hue", min: 0.0, max: 360.0, defaultValue: 330.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("hueTolerance", "Hue Tolerance", min: 1.0, max: 180.0, defaultValue: 28.0, step: 1.0, unit: "°"),
                floatParam("softness", "Edge Softness", min: 0.0, max: 1.0, defaultValue: 0.25, step: 0.01),
                floatParam("backgroundDesaturation", "B&W Strength", min: 0.0, max: 1.0, defaultValue: 1.0, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .invertSolarizePosterize,
            number: 29,
            displayName: "Invert / Solarize / Posterize / Threshold",
            category: .glowLightColor,
            shaderFunctionName: "openstar_invertSolarizePosterize",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("mode", "Stylize Tone Mode", options: [
                    ("invert", "Invert"),
                    ("solarize", "Solarize"),
                    ("posterize", "Posterize"),
                    ("threshold", "Ink Threshold")
                ], defaultID: "solarize", hint: .segmentedPicker),
                floatParam("solarizeThreshold", "Solarize Threshold", min: 0.0, max: 1.0, defaultValue: 0.5, step: 0.01),
                intParam("posterizeLevels", "Posterize Levels", min: 2, max: 32, defaultValue: 6),
                floatParam("inkThreshold", "Ink Threshold", min: 0.0, max: 1.0, defaultValue: 0.5, step: 0.01),
                floatParam("softness", "Edge Softness", min: 0.0, max: 0.5, defaultValue: 0.02, step: 0.005)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .lut3DImporter,
            number: 30,
            displayName: "3D LUT Importer (.cube)",
            category: .glowLightColor,
            shaderFunctionName: "openstar_lut3D",
            pipelineKind: .lut3DLookup,
            parameters: [
                EffectParameterDescriptor(
                    id: "lutAsset",
                    displayName: ".cube LUT File",
                    type: .lutReference,
                    defaultValue: .lutReference(nil),
                    uiHint: .lutImporter,
                    isKeyframeable: false
                ),
                floatParam("intensity", "LUT Intensity", min: 0.0, max: 1.0, defaultValue: 1.0, step: 0.01),
                floatParam("preGamma", "Pre-Gamma Trim", min: 0.5, max: 2.0, defaultValue: 1.0, step: 0.01)
            ]
        ),

        // =========================================================================
        // Category 4: Glitch, Retro, VHS & Stylize (#31 - #39)
        // =========================================================================
        ConcreteEffectDescriptor(
            identifier: .vhsAnalogTape,
            number: 31,
            displayName: "VHS / Analog Tape",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_vhsAnalogTape",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("scanlineIntensity", "Scanlines", min: 0.0, max: 1.0, defaultValue: 0.35, step: 0.01),
                floatParam("trackingDistortion", "Tracking Bar Distortion", min: 0.0, max: 1.0, defaultValue: 0.25, step: 0.01),
                floatParam("trackingPosition", "Tracking Bar Y", min: 0.0, max: 1.0, defaultValue: 0.82, step: 0.01),
                floatParam("chromaBleed", "Chroma Bleed", min: 0.0, max: 1.0, defaultValue: 0.45, step: 0.01),
                floatParam("tapeJitter", "Tape Jitter", min: 0.0, max: 1.0, defaultValue: 0.2, step: 0.01),
                floatParam("staticSnow", "Static Snow", min: 0.0, max: 1.0, defaultValue: 0.15, step: 0.01),
                boolParam("showOSD", "Date/Time OSD Overlay", defaultValue: true)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .crtMonitor,
            number: 32,
            displayName: "CRT Television / Arcade Monitor",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_crtMonitor",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("curvature", "Barrel Curvature", min: 0.0, max: 1.0, defaultValue: 0.35, step: 0.01),
                floatParam("phosphorGrille", "RGB Phosphor Grille", min: 0.0, max: 1.0, defaultValue: 0.5, step: 0.01),
                floatParam("scanlines", "Scanline Density", min: 0.0, max: 1.0, defaultValue: 0.45, step: 0.01),
                floatParam("vignette", "CRT Vignette", min: 0.0, max: 1.0, defaultValue: 0.4, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .digitalGlitchDatamosh,
            number: 33,
            displayName: "Digital Glitch / Datamosh Block Shift",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_digitalGlitchDatamosh",
            pipelineKind: .temporalHistoryBuffer,
            requiresTemporalFrames: 4,
            parameters: [
                floatParam("sliceDisplacement", "Horizontal Slice Shift", min: 0.0, max: 1.0, defaultValue: 0.4, step: 0.01),
                floatParam("macroblockCorruption", "Macroblock Corruption", min: 0.0, max: 1.0, defaultValue: 0.3, step: 0.01),
                floatParam("channelDesync", "Channel Desync", min: 0.0, max: 1.0, defaultValue: 0.35, step: 0.01),
                floatParam("speed", "Glitch Rate", min: 0.1, max: 30.0, defaultValue: 10.0, step: 0.1),
                intParam("seed", "Random Seed", min: 0, max: 99999, defaultValue: 77, keyframeable: false)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .pixelateMosaicHex,
            number: 34,
            displayName: "Pixelate / Mosaic & Hexagonal Grid",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_pixelateMosaicHex",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("gridShape", "Grid Shape", options: [
                    ("square", "Square Mosaic"),
                    ("hexagonal", "Hexagonal Grid")
                ], defaultID: "square", hint: .segmentedPicker),
                floatParam("blockSize", "Block Size", min: 2.0, max: 200.0, defaultValue: 24.0, step: 1.0, unit: "px"),
                floatParam("sharpness", "Cell Edge Sharpness", min: 0.0, max: 1.0, defaultValue: 0.85, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .halftoneComicCrosshatch,
            number: 35,
            displayName: "Halftone / Comic Dots / Crosshatch",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_halftoneComic",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("style", "Pattern Style", options: [
                    ("cmykHalftone", "CMYK Halftone"),
                    ("monoDots", "Monochrome Dots"),
                    ("crosshatch", "Comic Crosshatch")
                ], defaultID: "cmykHalftone"),
                floatParam("dotSize", "Dot / Hatch Size", min: 2.0, max: 64.0, defaultValue: 10.0, step: 0.5, unit: "px"),
                floatParam("angle", "Screen Angle", min: -180.0, max: 180.0, defaultValue: 45.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("inkContrast", "Ink Contrast", min: 0.5, max: 3.0, defaultValue: 1.25, step: 0.05),
                colorParam("paperColor", "Paper Color", defaultColor: .white)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .neonEdgeDetect,
            number: 36,
            displayName: "Neon Edge Detect / Glowing Outlines (Sobel)",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_neonEdgeDetect",
            pipelineKind: .multiPassPyramid,
            parameters: [
                floatParam("edgeThreshold", "Edge Threshold", min: 0.0, max: 1.0, defaultValue: 0.18, step: 0.01),
                floatParam("glowRadius", "Glow Radius", min: 0.0, max: 1.0, defaultValue: 0.45, step: 0.01),
                colorParam("neonColor", "Neon Color", defaultColor: .neonCyan),
                floatParam("bgOpacity", "Background Opacity", min: 0.0, max: 1.0, defaultValue: 0.15, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .filmGrainDust,
            number: 37,
            displayName: "Film Grain / Dust & Scratches",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_filmGrainDust",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("gauge", "Film Stock", options: [
                    ("16mm", "16mm Coarse"),
                    ("35mm", "35mm Fine")
                ], defaultID: "35mm", hint: .segmentedPicker),
                floatParam("grainAmount", "Grain Amount", min: 0.0, max: 1.0, defaultValue: 0.3, step: 0.01),
                floatParam("scratchDensity", "Vertical Scratches", min: 0.0, max: 1.0, defaultValue: 0.2, step: 0.01),
                floatParam("dustAmount", "Dust & Specks", min: 0.0, max: 1.0, defaultValue: 0.15, step: 0.01),
                floatParam("gateWeave", "Gate Weave", min: 0.0, max: 1.0, defaultValue: 0.1, step: 0.01),
                intParam("seed", "Random Seed", min: 0, max: 99999, defaultValue: 101, keyframeable: false)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .vignetteBorder,
            number: 38,
            displayName: "Vignette & Border Frame",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_vignetteBorder",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("shape", "Vignette Shape", options: [
                    ("oval", "Oval"),
                    ("rectangle", "Rectangle")
                ], defaultID: "oval", hint: .segmentedPicker),
                floatParam("size", "Vignette Size", min: 0.0, max: 1.5, defaultValue: 0.75, step: 0.01),
                floatParam("roundness", "Roundness", min: 0.0, max: 1.0, defaultValue: 0.5, step: 0.01),
                floatParam("feather", "Feather", min: 0.0, max: 1.0, defaultValue: 0.4, step: 0.01),
                colorParam("color", "Vignette Color", defaultColor: .black),
                floatParam("borderWidth", "Border Frame Width", min: 0.0, max: 0.2, defaultValue: 0.0, step: 0.002),
                colorParam("borderColor", "Border Frame Color", defaultColor: .white)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .sparkleGlitterStarburst,
            number: 39,
            displayName: "Sparkle / Glitter / Starburst",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_sparkleGlitter",
            pipelineKind: .singlePassCompute,
            parameters: [
                floatParam("threshold", "Specular Threshold", min: 0.2, max: 1.0, defaultValue: 0.78, step: 0.01),
                enumParam("starPoints", "Star Glint Points", options: [
                    ("fourPoint", "4-Point Star"),
                    ("sixPoint", "6-Point Star")
                ], defaultID: "fourPoint", hint: .segmentedPicker),
                floatParam("rayLength", "Glint Length", min: 0.01, max: 0.5, defaultValue: 0.14, step: 0.005),
                floatParam("intensity", "Sparkle Intensity", min: 0.0, max: 3.0, defaultValue: 1.1, step: 0.02),
                floatParam("twinkleSpeed", "Twinkle Speed", min: 0.0, max: 10.0, defaultValue: 2.5, step: 0.1),
                colorParam("tintColor", "Glint Color", defaultColor: .white)
            ]
        ),

        // =========================================================================
        // Extended Atomic Shaders: Painterly, Optical & Atmosphere (#40 - #50)
        // =========================================================================
        ConcreteEffectDescriptor(
            identifier: .kuwaharaOilPaint,
            number: 40,
            displayName: "Kuwahara Oil Paint",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_kuwaharaOilPaint",
            pipelineKind: .singlePassFragment,
            parameters: [
                intParam("radius", "Brush Radius", min: 2, max: 8, defaultValue: 4),
                floatParam("sharpness", "Stroke Sharpness", min: 0.0, max: 1.0, defaultValue: 0.65, step: 0.01),
                floatParam("saturationBoost", "Pigment Richness", min: 0.5, max: 2.0, defaultValue: 1.25, step: 0.02)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .thermalInfrared,
            number: 41,
            displayName: "Thermal Infrared Camera",
            category: .glowLightColor,
            shaderFunctionName: "openstar_thermalInfrared",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("palette", "Thermal Palette", options: [
                    ("ironbow", "Ironbow"),
                    ("predator", "Predator"),
                    ("nightVision", "Night Vision"),
                    ("plasma", "Plasma")
                ], defaultID: "ironbow", hint: .segmentedPicker),
                floatParam("contrast", "Thermal Contrast", min: 0.5, max: 3.0, defaultValue: 1.25, step: 0.02),
                floatParam("heatShift", "Heat Shift", min: -0.5, max: 0.5, defaultValue: 0.0, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .pencilSketchCharcoal,
            number: 42,
            displayName: "Pencil Sketch & Charcoal",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_pencilSketch",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("strokeDensity", "Stroke Density", min: 0.2, max: 2.0, defaultValue: 1.0, step: 0.02),
                floatParam("edgeStrength", "Contour Strength", min: 0.0, max: 2.0, defaultValue: 1.15, step: 0.02),
                colorParam("paperTint", "Paper Color", defaultColor: ColorRGBA(r: 0.96, g: 0.94, b: 0.88, a: 1.0)),
                colorParam("inkColor", "Graphite Color", defaultColor: ColorRGBA(r: 0.1, g: 0.1, b: 0.12, a: 1.0)),
                floatParam("colorBlend", "Wash Color Mix", min: 0.0, max: 1.0, defaultValue: 0.2, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .embossMetallicRelief,
            number: 43,
            displayName: "Emboss & Metallic Relief",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_embossRelief",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("angle", "Light Angle", min: -360.0, max: 360.0, defaultValue: 45.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("depth", "Relief Depth", min: 0.0, max: 2.0, defaultValue: 0.9, step: 0.02),
                floatParam("ambient", "Ambient Blend", min: 0.0, max: 1.0, defaultValue: 0.35, step: 0.01),
                boolParam("metallic", "Liquid Chrome Finish", defaultValue: false)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .tiltShiftMiniature,
            number: 44,
            displayName: "Tilt-Shift Miniature Blur",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_tiltShiftBlur",
            pipelineKind: .singlePassFragment,
            parameters: [
                pointParam("focusCenter", "Focus Center (X/Y)"),
                floatParam("focusWidth", "Focus Band Width", min: 0.05, max: 0.8, defaultValue: 0.28, step: 0.01),
                floatParam("angle", "Band Angle", min: -180.0, max: 180.0, defaultValue: 0.0, step: 1.0, unit: "°", hint: .angleDial),
                floatParam("blurStrength", "Blur Strength", min: 0.0, max: 1.0, defaultValue: 0.65, step: 0.01),
                floatParam("saturationBoost", "Miniature Pop", min: 0.5, max: 2.0, defaultValue: 1.35, step: 0.02)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .bokehBlur,
            number: 45,
            displayName: "Cinematic Bokeh Blur",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_bokehBlur",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("radius", "Bokeh Radius", min: 0.0, max: 1.0, defaultValue: 0.4, step: 0.01),
                intParam("apertureBlades", "Aperture Blades", min: 5, max: 9, defaultValue: 6),
                floatParam("highlightBoost", "Specular Bloom", min: 0.0, max: 3.0, defaultValue: 1.2, step: 0.02),
                floatParam("threshold", "Highlight Threshold", min: 0.2, max: 1.0, defaultValue: 0.65, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .kaleidoTunnel,
            number: 46,
            displayName: "Hyper Kaleido Tunnel",
            category: .warpsLiquifyOptical,
            shaderFunctionName: "openstar_kaleidoTunnel",
            pipelineKind: .singlePassFragment,
            parameters: [
                intParam("segments", "Tunnel Symmetry", min: 3, max: 24, defaultValue: 8),
                floatParam("zoomSpeed", "Tunnel Zoom Speed", min: -5.0, max: 5.0, defaultValue: 1.5, step: 0.05),
                floatParam("twist", "Vortex Twist", min: -4.0, max: 4.0, defaultValue: 0.8, step: 0.02),
                pointParam("center", "Tunnel Center (X/Y)"),
                floatParam("depthFog", "Core Depth Fog", min: 0.0, max: 1.0, defaultValue: 0.45, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .laserScanSweep,
            number: 47,
            displayName: "Laser Scan & Cyber Grid",
            category: .glowLightColor,
            shaderFunctionName: "openstar_laserScanSweep",
            pipelineKind: .singlePassFragment,
            parameters: [
                enumParam("mode", "Laser Pattern", options: [
                    ("horizontalScan", "Horizontal Scan"),
                    ("verticalScan", "Vertical Scan"),
                    ("cyberGrid", "Cyber Grid"),
                    ("radarRing", "Radar Pulse")
                ], defaultID: "horizontalScan", hint: .segmentedPicker),
                floatParam("speed", "Sweep Speed", min: -5.0, max: 5.0, defaultValue: 1.25, step: 0.05),
                floatParam("lineWidth", "Beam Width", min: 0.002, max: 0.1, defaultValue: 0.018, step: 0.001),
                colorParam("laserColor", "Laser Color", defaultColor: .neonCyan),
                floatParam("glowIntensity", "Beam Glow", min: 0.0, max: 3.0, defaultValue: 1.6, step: 0.02)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .rainGlassCondensation,
            number: 48,
            displayName: "Rain Glass & Condensation",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_rainGlass",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("dropDensity", "Drop Density", min: 0.1, max: 2.0, defaultValue: 1.0, step: 0.02),
                floatParam("dropSize", "Drop Size", min: 0.2, max: 2.0, defaultValue: 1.0, step: 0.02),
                floatParam("streakSpeed", "Slide Speed", min: 0.0, max: 3.0, defaultValue: 1.0, step: 0.02),
                floatParam("refraction", "Drop Refraction", min: 0.0, max: 1.0, defaultValue: 0.65, step: 0.01),
                floatParam("fogBlur", "Condensation Fog", min: 0.0, max: 1.0, defaultValue: 0.45, step: 0.01)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .cartoonCelShader,
            number: 49,
            displayName: "Anime / Cartoon Cel Shader",
            category: .glitchRetroStylize,
            shaderFunctionName: "openstar_cartoonCel",
            pipelineKind: .singlePassFragment,
            parameters: [
                intParam("colorBands", "Shading Bands", min: 2, max: 12, defaultValue: 5),
                floatParam("outlineThreshold", "Ink Threshold", min: 0.05, max: 0.8, defaultValue: 0.22, step: 0.01),
                floatParam("outlineThickness", "Ink Thickness", min: 0.5, max: 4.0, defaultValue: 1.5, step: 0.1),
                colorParam("outlineColor", "Ink Color", defaultColor: .black),
                floatParam("saturationBoost", "Color Pop", min: 0.5, max: 2.0, defaultValue: 1.3, step: 0.02)
            ]
        ),
        ConcreteEffectDescriptor(
            identifier: .ghostColorEcho,
            number: 50,
            displayName: "Chromatic Ghost Echo",
            category: .motionTileShake3D,
            shaderFunctionName: "openstar_ghostColorEcho",
            pipelineKind: .singlePassFragment,
            parameters: [
                floatParam("offsetX", "Echo Offset X", min: -0.25, max: 0.25, defaultValue: 0.035, step: 0.002),
                floatParam("offsetY", "Echo Offset Y", min: -0.25, max: 0.25, defaultValue: 0.015, step: 0.002),
                intParam("echoLayers", "Ghost Layers", min: 2, max: 8, defaultValue: 4),
                colorParam("tintStart", "Near Echo Tint", defaultColor: .neonMagenta),
                colorParam("tintEnd", "Far Echo Tint", defaultColor: .neonCyan),
                floatParam("decay", "Echo Decay", min: 0.2, max: 0.95, defaultValue: 0.72, step: 0.01)
            ]
        )
    ]

    // MARK: - Concise Parameter Builders

    private static func floatParam(
        _ id: String,
        _ name: String,
        min: Double,
        max: Double,
        defaultValue: Double,
        step: Double,
        unit: String? = nil,
        hint: EffectUIControlHint = .slider,
        keyframeable: Bool = true
    ) -> EffectParameterDescriptor {
        EffectParameterDescriptor(
            id: id,
            displayName: name,
            type: .float(min: min, max: max, step: step, unit: unit),
            defaultValue: .float(defaultValue),
            uiHint: hint,
            isKeyframeable: keyframeable
        )
    }

    private static func intParam(
        _ id: String,
        _ name: String,
        min: Int,
        max: Int,
        defaultValue: Int,
        hint: EffectUIControlHint = .stepper,
        keyframeable: Bool = true
    ) -> EffectParameterDescriptor {
        EffectParameterDescriptor(
            id: id,
            displayName: name,
            type: .int(min: min, max: max),
            defaultValue: .int(defaultValue),
            uiHint: hint,
            isKeyframeable: keyframeable
        )
    }

    private static func boolParam(
        _ id: String,
        _ name: String,
        defaultValue: Bool,
        keyframeable: Bool = true
    ) -> EffectParameterDescriptor {
        EffectParameterDescriptor(
            id: id,
            displayName: name,
            type: .bool,
            defaultValue: .bool(defaultValue),
            uiHint: .toggle,
            isKeyframeable: keyframeable
        )
    }

    private static func colorParam(
        _ id: String,
        _ name: String,
        defaultColor: ColorRGBA,
        supportsAlpha: Bool = true
    ) -> EffectParameterDescriptor {
        EffectParameterDescriptor(
            id: id,
            displayName: name,
            type: .color(supportsAlpha: supportsAlpha),
            defaultValue: .color(defaultColor),
            uiHint: .colorPicker,
            isKeyframeable: true
        )
    }

    private static func pointParam(
        _ id: String,
        _ name: String,
        defaultPoint: NormalizedPoint = .center
    ) -> EffectParameterDescriptor {
        EffectParameterDescriptor(
            id: id,
            displayName: name,
            type: .point2D,
            defaultValue: .point2D(defaultPoint),
            uiHint: .xyTouchPad,
            isKeyframeable: true
        )
    }

    private static func enumParam(
        _ id: String,
        _ name: String,
        options: [(String, String)],
        defaultID: String,
        hint: EffectUIControlHint = .menuPicker
    ) -> EffectParameterDescriptor {
        let specs = options.map { EnumOptionSpec(id: $0.0, displayName: $0.1) }
        return EffectParameterDescriptor(
            id: id,
            displayName: name,
            type: .enumOptions(specs),
            defaultValue: .enumOption(defaultID),
            uiHint: hint,
            isKeyframeable: false
        )
    }
}
