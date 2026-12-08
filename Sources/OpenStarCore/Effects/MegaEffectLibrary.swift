import Foundation

/// Browsable categories organizing OpenStar's 2,500+ named effects in the Effect Browser.
public enum MegaEffectCategory: String, Sendable, Codable, Hashable, CaseIterable {
    case shakesWiggles = "Shakes & Wiggles"
    case transitionsWhips = "Transitions & Whips"
    case geometry3D = "3D Cubes, Flips & Tunnels"
    case blursMotion = "Motion, Zoom & Bokeh Blurs"
    case glowsBlooms = "Glows & Blooms"
    case lightRaysFlares = "Light Rays & Lens Flares"
    case rgbPrism = "RGB Split & Spectral Prism"
    case flashesStrobes = "Beat Flashes & Strobes"
    case cinemaGrades = "Cinema Color Grades"
    case retroFilm = "Film Stocks & Grain"
    case duotonesTritones = "Duotones, Tritones & Maps"
    case colorSplash = "Selective Color Splash"
    case vhsCamcorder = "VHS & Analog Tape"
    case crtArcade = "CRT & Cyber Displays"
    case glitchDatamosh = "Glitch & Datamosh"
    case animeComic = "Anime, Comic & Halftone"
    case artPainterly = "Oil Paint, Sketch & Emboss"
    case warpsLiquids = "Wave, Ripple & Liquid Warps"
    case mirrorsKaleidoscope = "Mirrors & Kaleidoscopes"
    case splitsClones = "Split Grids & Multi-Clones"
    case timeEcho = "Echo Trails & Slit-Scan"
    case sparklesWeather = "Sparkles, Lasers & Rain"
    case proComboPacks = "Pro Multi-Effect Combos"
}

/// Parameter value override supporting both static presets and duration-normalized keyframe animations.
public enum EffectParameterOverride: Sendable, Hashable {
    case `static`(EffectParameterValue)
    case ramp(start: EffectParameterValue, end: EffectParameterValue, easing: EasingKind)
    case pulse(
        low: EffectParameterValue,
        peak: EffectParameterValue,
        peakPosition: Double,
        easingIn: EasingKind,
        easingOut: EasingKind
    )
}

/// One GPU shader pass inside an `EffectLibraryEntry` recipe.
public struct EffectStageTemplate: Sendable, Hashable {
    public var effectID: EffectIdentifier
    public var mix: Double
    public var overrides: [String: EffectParameterOverride]

    public init(
        effectID: EffectIdentifier,
        mix: Double = 1.0,
        overrides: [String: EffectParameterOverride] = [:]
    ) {
        self.effectID = effectID
        self.mix = min(max(mix, 0.0), 1.0)
        self.overrides = overrides
    }
}

/// Searchable, instantiable effect preset backed by 1 to 4 atomic Metal GPU shaders.
public struct EffectLibraryEntry: Sendable, Hashable {
    public var id: String
    public var displayName: String
    public var category: MegaEffectCategory
    public var tags: [String]
    public var stages: [EffectStageTemplate]

    public init(
        id: String,
        displayName: String,
        category: MegaEffectCategory,
        tags: [String],
        stages: [EffectStageTemplate]
    ) {
        self.id = id
        self.displayName = displayName
        self.category = category
        self.tags = tags
        self.stages = stages
    }

    public var isMultiStage: Bool {
        stages.count > 1
    }

    public var hasAnimatedKeyframes: Bool {
        stages.contains { stage in
            stage.overrides.values.contains {
                if case .static = $0 { return false }
                return true
            }
        }
    }

    public var shaderIdentifiers: [EffectIdentifier] {
        stages.map(\.effectID)
    }

    /// Instantiates this preset into live `EffectInstance` nodes ready for timeline/layer attachment.
    public func instantiate(duration: MediaTime = MediaTime(seconds: 2.0)) -> [EffectInstance] {
        let safeDuration = duration > .zero ? duration : MediaTime(seconds: 2.0)
        return stages.map { stage in
            let descriptor = EffectCatalog.descriptor(for: stage.effectID)
            var instance = EffectCatalog.makeInstance(of: stage.effectID)
            instance.mix = AnimatableProperty(baseValue: stage.mix)

            let paramMap = Dictionary(uniqueKeysWithValues: descriptor.parameters.map { ($0.id, $0) })

            for (paramID, override) in stage.overrides {
                guard let paramDesc = paramMap[paramID] else { continue }
                switch override {
                case .static(let value):
                    let clamped = Self.clampValue(value, to: paramDesc.type)
                    instance.parameters[paramID] = AnimatableProperty(baseValue: clamped)

                case .ramp(let start, let end, let easing):
                    let cStart = Self.clampValue(start, to: paramDesc.type)
                    let cEnd = Self.clampValue(end, to: paramDesc.type)
                    if paramDesc.isKeyframeable {
                        instance.parameters[paramID] = AnimatableProperty(
                            baseValue: cStart,
                            keyframes: [
                                Keyframe(time: .zero, value: cStart, easingOut: easing),
                                Keyframe(time: safeDuration, value: cEnd, easingOut: .linear)
                            ]
                        )
                    } else {
                        instance.parameters[paramID] = AnimatableProperty(baseValue: cStart)
                    }

                case .pulse(let low, let peak, let peakPosition, let easingIn, let easingOut):
                    let cLow = Self.clampValue(low, to: paramDesc.type)
                    let cPeak = Self.clampValue(peak, to: paramDesc.type)
                    let peakTime = MediaTime(seconds: safeDuration.seconds * min(max(peakPosition, 0.05), 0.95))
                    if paramDesc.isKeyframeable {
                        instance.parameters[paramID] = AnimatableProperty(
                            baseValue: cLow,
                            keyframes: [
                                Keyframe(time: .zero, value: cLow, easingOut: easingIn),
                                Keyframe(time: peakTime, value: cPeak, easingOut: easingOut),
                                Keyframe(time: safeDuration, value: cLow, easingOut: .linear)
                            ]
                        )
                    } else {
                        instance.parameters[paramID] = AnimatableProperty(baseValue: cPeak)
                    }
                }
            }
            return instance
        }
    }

    private static func clampValue(_ value: EffectParameterValue, to type: EffectParameterType) -> EffectParameterValue {
        switch (type, value) {
        case (.float(let minV, let maxV, _, _), .float(let v)):
            return .float(min(max(v, minV), maxV))
        case (.int(let minV, let maxV), .int(let v)):
            return .int(min(max(v, minV), maxV))
        default:
            return value
        }
    }
}

/// Authoritative library of 2,700+ named, searchable, GPU-accelerated OpenStar effects
/// built atop the 50 atomic Metal shaders in `EffectCatalog`.
public enum MegaEffectLibrary {
    public static let allEffects: [EffectLibraryEntry] = buildLibrary()

    public static var totalCount: Int {
        allEffects.count
    }

    private static let entryIndex: [String: EffectLibraryEntry] = Dictionary(
        uniqueKeysWithValues: allEffects.map { ($0.id, $0) }
    )

    public static func entry(id: String) -> EffectLibraryEntry? {
        entryIndex[id]
    }

    public static func effects(in category: MegaEffectCategory) -> [EffectLibraryEntry] {
        allEffects.filter { $0.category == category }
    }

    public static func search(
        _ query: String,
        category: MegaEffectCategory? = nil,
        limit: Int = 100
    ) -> [EffectLibraryEntry] {
        let pool = category.map { effects(in: $0) } ?? allEffects
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty {
            return Array(pool.prefix(max(1, limit)))
        }
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var scored: [(entry: EffectLibraryEntry, score: Int)] = []

        for entry in pool {
            let nameLower = entry.displayName.lowercased()
            let catLower = entry.category.rawValue.lowercased()
            let tagString = entry.tags.joined(separator: " ").lowercased()

            var matchedAll = true
            var score = 0
            for token in tokens {
                if nameLower.hasPrefix(token) {
                    score += 10
                } else if nameLower.contains(token) {
                    score += 6
                } else if tagString.contains(token) {
                    score += 4
                } else if catLower.contains(token) {
                    score += 2
                } else {
                    matchedAll = false
                    break
                }
            }
            if matchedAll {
                if !entry.isMultiStage { score += 1 }
                scored.append((entry, score))
            }
        }

        scored.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.entry.displayName < $1.entry.displayName
        }
        return Array(scored.prefix(max(1, limit)).map(\.entry))
    }

    public static func instantiate(
        entryID: String,
        duration: MediaTime = MediaTime(seconds: 2.0)
    ) -> [EffectInstance] {
        guard let item = entry(id: entryID) else { return [] }
        return item.instantiate(duration: duration)
    }

    // MARK: - Deterministic Generator (~2,770 Validated Effects)

    private static func buildLibrary() -> [EffectLibraryEntry] {
        var list: [EffectLibraryEntry] = []
        list.reserveCapacity(2900)

        appendAtomicEntries(into: &list)         // 50
        appendShakeAndTwitch(into: &list)        // 216
        appendTransitionsAnd3D(into: &list)      // 240
        appendSplitsAndTemporal(into: &list)     // 215
        appendWarpsAndKaleidos(into: &list)      // 288
        appendGlowRaysAndPrism(into: &list)      // 324
        appendColorGradesAndMaps(into: &list)    // 504
        appendRetroGlitchArtWeather(into: &list) // 360
        appendProComboPacks(into: &list)         // 576

        return list
    }

    // MARK: - 1. Atomic Studio Effects (50)

    private static func appendAtomicEntries(into list: inout [EffectLibraryEntry]) {
        for desc in EffectCatalog.allDescriptors {
            let category = defaultCategory(for: desc.identifier)
            list.append(EffectLibraryEntry(
                id: "atomic.\(desc.identifier.rawValue)",
                displayName: desc.displayName,
                category: category,
                tags: ["atomic", desc.identifier.rawValue, desc.category.rawValue.lowercased()],
                stages: [EffectStageTemplate(effectID: desc.identifier)]
            ))
        }
    }

    private static func defaultCategory(for id: EffectIdentifier) -> MegaEffectCategory {
        switch id {
        case .motionTile, .cameraShake, .twitchJitter, .ghostColorEcho: return .shakesWiggles
        case .directionalRadialBlur, .tiltShiftMiniature, .bokehBlur: return .blursMotion
        case .spinSwirlTransition: return .transitionsWhips
        case .cube3D, .flipPageCurl3D, .spherizeCylinderWrap: return .geometry3D
        case .splitScreenGrid: return .splitsClones
        case .echoGhostTrail, .slitScanTimeDisplacement: return .timeEcho
        case .waveWarp, .ripple, .turbulentDisplace, .pinchBulgeTwirl, .fisheyeLens, .perspectiveCornerPin, .liquifyMesh:
            return .warpsLiquids
        case .mirrorKaleidoscope, .kaleidoTunnel: return .mirrorsKaleidoscope
        case .dualKawaseGlow: return .glowsBlooms
        case .volumetricLightRays, .lensFlareAnamorphic: return .lightRaysFlares
        case .rgbSplitChromatic, .prismSpectral: return .rgbPrism
        case .beatFlashStrobe: return .flashesStrobes
        case .colorGradingSuite, .lut3DImporter, .thermalInfrared, .invertSolarizePosterize: return .cinemaGrades
        case .colorizeDuotoneTritone: return .duotonesTritones
        case .selectiveColorIsolation: return .colorSplash
        case .vhsAnalogTape: return .vhsCamcorder
        case .crtMonitor: return .crtArcade
        case .digitalGlitchDatamosh: return .glitchDatamosh
        case .pixelateMosaicHex, .halftoneComicCrosshatch, .neonEdgeDetect, .cartoonCelShader: return .animeComic
        case .kuwaharaOilPaint, .pencilSketchCharcoal, .embossMetallicRelief: return .artPainterly
        case .filmGrainDust, .vignetteBorder: return .retroFilm
        case .sparkleGlitterStarburst, .laserScanSweep, .rainGlassCondensation: return .sparklesWeather
        }
    }

    // MARK: - 2. Shakes, Wiggles & Twitch (216)

    private static func appendShakeAndTwitch(into list: inout [EffectLibraryEntry]) {
        struct ShakeArchetype {
            let name: String
            let freq: Double
            let amp: Double
            let xW: Double
            let yW: Double
            let rotW: Double
            let zoomW: Double
            let skewW: Double
            let seed: Int
            let twitchAmount: Double
        }

        let archetypes: [ShakeArchetype] = [
            ShakeArchetype(name: "Sub-Bass Punch", freq: 14, amp: 0.45, xW: 0.4, yW: 1.5, rotW: 0.3, zoomW: 0.8, skewW: 0.1, seed: 101, twitchAmount: 0.0),
            ShakeArchetype(name: "Vertical Trap Bounce", freq: 10, amp: 0.40, xW: 0.1, yW: 1.8, rotW: 0.1, zoomW: 0.4, skewW: 0.0, seed: 102, twitchAmount: 0.0),
            ShakeArchetype(name: "Horizontal Whip Jolt", freq: 12, amp: 0.42, xW: 1.8, yW: 0.15, rotW: 0.2, zoomW: 0.2, skewW: 0.5, seed: 103, twitchAmount: 0.0),
            ShakeArchetype(name: "Handheld Cinema Drift", freq: 2.2, amp: 0.16, xW: 0.9, yW: 0.8, rotW: 0.5, zoomW: 0.1, skewW: 0.0, seed: 104, twitchAmount: 0.0),
            ShakeArchetype(name: "Earthquake Rumble", freq: 22, amp: 0.60, xW: 1.4, yW: 1.4, rotW: 0.7, zoomW: 0.6, skewW: 0.3, seed: 105, twitchAmount: 0.0),
            ShakeArchetype(name: "Dutch Tilt Wobble", freq: 5.5, amp: 0.30, xW: 0.3, yW: 0.3, rotW: 1.7, zoomW: 0.2, skewW: 0.2, seed: 106, twitchAmount: 0.0),
            ShakeArchetype(name: "Shear Skew Slam", freq: 11, amp: 0.38, xW: 0.7, yW: 0.2, rotW: 0.3, zoomW: 0.3, skewW: 1.6, seed: 107, twitchAmount: 0.0),
            ShakeArchetype(name: "Pump Zoom Throb", freq: 8.5, amp: 0.35, xW: 0.2, yW: 0.2, rotW: 0.1, zoomW: 1.8, skewW: 0.0, seed: 108, twitchAmount: 0.0),
            ShakeArchetype(name: "AMV Impact Tremor", freq: 18, amp: 0.50, xW: 1.2, yW: 1.1, rotW: 0.8, zoomW: 0.9, skewW: 0.4, seed: 109, twitchAmount: 0.35),
            ShakeArchetype(name: "808 Kick Jitter", freq: 16, amp: 0.40, xW: 0.5, yW: 1.3, rotW: 0.4, zoomW: 0.7, skewW: 0.2, seed: 110, twitchAmount: 0.25),
            ShakeArchetype(name: "Swaying Pendulum", freq: 1.8, amp: 0.24, xW: 0.8, yW: 0.2, rotW: 1.2, zoomW: 0.0, skewW: 0.1, seed: 111, twitchAmount: 0.0),
            ShakeArchetype(name: "Micro Nervous Buzz", freq: 26, amp: 0.22, xW: 1.0, yW: 1.0, rotW: 0.2, zoomW: 0.1, skewW: 0.2, seed: 112, twitchAmount: 0.0),
            ShakeArchetype(name: "Cyber Glitch Twitch", freq: 15, amp: 0.32, xW: 1.1, yW: 0.6, rotW: 0.4, zoomW: 0.5, skewW: 0.6, seed: 113, twitchAmount: 0.65),
            ShakeArchetype(name: "Flashbang Shockwave", freq: 20, amp: 0.55, xW: 1.0, yW: 1.0, rotW: 0.9, zoomW: 1.4, skewW: 0.2, seed: 114, twitchAmount: 0.75),
            ShakeArchetype(name: "Diagonal Snap Shake", freq: 13, amp: 0.42, xW: 1.4, yW: 1.4, rotW: 0.5, zoomW: 0.4, skewW: 0.8, seed: 115, twitchAmount: 0.0),
            ShakeArchetype(name: "FPV Drone Hover", freq: 3.4, amp: 0.20, xW: 0.7, yW: 0.6, rotW: 0.8, zoomW: 0.3, skewW: 0.1, seed: 116, twitchAmount: 0.0),
            ShakeArchetype(name: "Heavy Metal Drop", freq: 24, amp: 0.65, xW: 1.5, yW: 1.5, rotW: 1.1, zoomW: 1.2, skewW: 0.7, seed: 117, twitchAmount: 0.50),
            ShakeArchetype(name: "Smooth Lyric Bob", freq: 4.0, amp: 0.22, xW: 0.2, yW: 1.1, rotW: 0.3, zoomW: 0.5, skewW: 0.0, seed: 118, twitchAmount: 0.0)
        ]

        let levels: [(label: String, scale: Double, blurSamples: Int)] = [
            ("Micro", 0.35, 4),
            ("Light", 0.55, 6),
            ("Medium", 0.85, 8),
            ("Heavy", 1.15, 12),
            ("Extreme", 1.45, 16),
            ("Hyper", 1.75, 24)
        ]
        let envelopes = ["Continuous Loop", "Beat Impact Decay"]

        for arch in archetypes {
            for level in levels {
                for env in envelopes {
                    let isDecay = (env == "Beat Impact Decay")
                    let peakAmp = min(arch.amp * level.scale, 1.0)
                    let ampOverride: EffectParameterOverride = isDecay
                        ? .ramp(start: .float(peakAmp), end: .float(0.0), easing: .cubicBezier(CubicBezierCurve(x1: 0.16, y1: 1.0, x2: 0.30, y2: 1.0)))
                        : .static(.float(peakAmp))

                    var stages: [EffectStageTemplate] = [
                        EffectStageTemplate(effectID: .cameraShake, overrides: [
                            "frequency": .static(.float(arch.freq)),
                            "amplitude": ampOverride,
                            "xWeight": .static(.float(arch.xW)),
                            "yWeight": .static(.float(arch.yW)),
                            "rotWeight": .static(.float(arch.rotW)),
                            "zoomWeight": .static(.float(arch.zoomW)),
                            "skewWeight": .static(.float(arch.skewW)),
                            "seed": .static(.int(arch.seed + level.blurSamples)),
                            "motionBlurSamples": .static(.int(level.blurSamples))
                        ])
                    ]

                    if arch.twitchAmount > 0.01 {
                        let tAmt = min(arch.twitchAmount * level.scale, 1.0)
                        stages.append(EffectStageTemplate(effectID: .twitchJitter, overrides: [
                            "speed": .static(.float(arch.freq)),
                            "amount": isDecay
                                ? .ramp(start: .float(tAmt), end: .float(0.0), easing: .cubicBezier(.easeOut))
                                : .static(.float(tAmt)),
                            "rgbSplit": .static(.float(min(0.85, tAmt))),
                            "exposureFlash": .static(.float(min(1.6, tAmt * 1.3)))
                        ]))
                    }

                    let title = "\(arch.name) (\(level.label) \(env))"
                    list.append(EffectLibraryEntry(
                        id: slug("shake", title),
                        displayName: title,
                        category: .shakesWiggles,
                        tags: ["shake", "wiggle", level.label.lowercased(), isDecay ? "beat" : "loop"],
                        stages: stages
                    ))
                }
            }
        }
    }

    // MARK: - 3. Transitions, Whips, Blurs & 3D Geometry (240)

    private static func appendTransitionsAnd3D(into list: inout [EffectLibraryEntry]) {
        // 60 Directional & Zoom Blur Whips
        let blurAxes: [(String, String, Double)] = [
            ("Whip Pan Right", "directional", 0),
            ("Whip Pan Left", "directional", 180),
            ("Whip Tilt Up", "directional", -90),
            ("Whip Tilt Down", "directional", 90),
            ("Diagonal Slash 45", "directional", 45),
            ("Diagonal Slash 135", "directional", 135),
            ("Hyper Zoom Out", "radialZoom", 0),
            ("Hyper Zoom In", "radialZoom", 0),
            ("Center Tunnel Burst", "radialZoom", 0),
            ("Edge Speed Streaking", "directional", 15)
        ]
        let blurStrengths: [(String, Double, Int)] = [
            ("Soft", 0.15, 8), ("Snappy", 0.35, 12), ("Fast", 0.55, 16),
            ("Ultra", 0.75, 24), ("Warp Speed", 0.95, 32), ("Pulse Hit", 0.65, 20)
        ]
        for (bName, mode, angle) in blurAxes {
            for (sName, dist, samples) in blurStrengths {
                let isPulse = (sName == "Pulse Hit")
                let distOverride: EffectParameterOverride = isPulse
                    ? .pulse(low: .float(0.0), peak: .float(dist), peakPosition: 0.5, easingIn: .cubicBezier(.easeIn), easingOut: .cubicBezier(.easeOut))
                    : .ramp(start: .float(dist), end: .float(0.0), easing: .cubicBezier(.easeOut))

                let title = "\(bName) Blur — \(sName)"
                list.append(EffectLibraryEntry(
                    id: slug("blur", title),
                    displayName: title,
                    category: .blursMotion,
                    tags: ["blur", "whip", "motion", mode.lowercased()],
                    stages: [EffectStageTemplate(effectID: .directionalRadialBlur, overrides: [
                        "mode": .static(.enumOption(mode)),
                        "angle": .static(.float(angle)),
                        "distance": distOverride,
                        "samples": .static(.int(samples))
                    ])]
                ))
            }
        }

        // 60 Spin & Swirl Transitions
        let spinNames: [(String, Double, Double)] = [
            ("Clockwise 180 Spin", 180, 0.0),
            ("Counter-Clockwise 180 Spin", -180, 0.0),
            ("Full 360 Spin Whip", 360, 0.0),
            ("Double 720 Hyper Spin", 720, 0.0),
            ("Triple 1080 Tornado", 1080, 0.25),
            ("Reverse 360 Spin", -360, 0.0),
            ("Vortex Swirl Right", 90, 1.35),
            ("Vortex Swirl Left", -90, -1.35),
            ("Psycho Barrel Twirl", 540, 1.8),
            ("Soft Orbit Drift", 45, 0.45)
        ]
        let spinCurves: [(String, Double, Bool)] = [
            ("Clean", 0.0, true), ("Motion Blur", 0.5, true), ("Heavy Blur", 0.9, true),
            ("Repeat Edge", 0.4, false), ("Snap In", 0.6, true), ("Bounce Out", 0.45, true)
        ]
        for (sName, angle, swirl) in spinNames {
            for (cName, blur, mirror) in spinCurves {
                let title = "\(sName) (\(cName))"
                let easing: EasingKind = cName == "Bounce Out"
                    ? .cubicBezier(CubicBezierCurve(x1: 0.34, y1: 1.45, x2: 0.64, y2: 1.0))
                    : .cubicBezier(CubicBezierCurve(x1: 0.08, y1: 0.96, x2: 0.14, y2: 1.0))

                list.append(EffectLibraryEntry(
                    id: slug("spin", title),
                    displayName: title,
                    category: .transitionsWhips,
                    tags: ["spin", "swirl", "transition", "whip"],
                    stages: [
                        EffectStageTemplate(effectID: .motionTile, overrides: ["mirrorEdges": .static(.bool(mirror))]),
                        EffectStageTemplate(effectID: .spinSwirlTransition, overrides: [
                            "angle": .ramp(start: .float(angle), end: .float(0.0), easing: easing),
                            "swirlStrength": .ramp(start: .float(swirl), end: .float(0.0), easing: easing),
                            "radialBlur": .static(.float(blur)),
                            "mirrorEdges": .static(.bool(mirror))
                        ])
                    ]
                ))
            }
        }

        // 60 3D Cube, Page Curl, Flip, Fold & Spherize Presets
        let cubeStyles: [(String, Double, Double, Double, Double)] = [
            ("Cube Left Turn", 0, 90, 0, 55),
            ("Cube Right Turn", 0, -90, 0, 55),
            ("Cube Flip Up", 90, 0, 0, 55),
            ("Cube Flip Down", -90, 0, 0, 55),
            ("Cube Diagonal Spin", 180, 360, 45, 65),
            ("Cube Wide Box Orbit", 25, 180, 15, 85),
            ("Exploded 3D Cube", 30, 45, 0, 60),
            ("Tight Macro Cube", -20, -40, 10, 35)
        ]
        for (cName, rx, ry, rz, fov) in cubeStyles {
            for (vIdx, spacing) in [0.85, 1.0, 1.25, 1.6, 2.1].enumerated() {
                let title = "\(cName) Spacing v\(vIdx + 1)"
                list.append(EffectLibraryEntry(
                    id: slug("3dcube", title),
                    displayName: title,
                    category: .geometry3D,
                    tags: ["3d", "cube", "box", "transition"],
                    stages: [EffectStageTemplate(effectID: .cube3D, overrides: [
                        "rotX": .ramp(start: .float(0.0), end: .float(rx), easing: .cubicBezier(.easeInOut)),
                        "rotY": .ramp(start: .float(0.0), end: .float(ry), easing: .cubicBezier(.easeInOut)),
                        "rotZ": .ramp(start: .float(0.0), end: .float(rz), easing: .cubicBezier(.easeInOut)),
                        "perspectiveFOV": .static(.float(fov)),
                        "spacing": .static(.float(spacing))
                    ])]
                ))
            }
        }
        // Plus 20 Flip/PageCurl/Fold/Sphere presets -> 60 total 3D Geometry + 60 Kaleido Tunnel/Bokeh/TiltShift
        let flipSpecs: [(String, String, String)] = [
            ("Card Flip Horizontal", "cardFlip", "horizontal"),
            ("Card Flip Vertical", "cardFlip", "vertical"),
            ("Card Flip Diagonal", "cardFlip", "diagonal"),
            ("Book Page Curl", "pageCurl", "horizontal"),
            ("Top Page Peel", "pageCurl", "vertical"),
            ("Corner Diagonal Curl", "pageCurl", "diagonal"),
            ("Origami Card Fold H", "cardFold", "horizontal"),
            ("Origami Card Fold V", "cardFold", "vertical")
        ]
        for (fName, style, axis) in flipSpecs {
            for (i, fov) in [40.0, 70.0, 100.0].enumerated() {
                if list.count >= 600 { break }
                let title = "\(fName) FOV \(Int(fov))° #\(i + 1)"
                list.append(EffectLibraryEntry(
                    id: slug("flip3d", title),
                    displayName: title,
                    category: .geometry3D,
                    tags: ["3d", "flip", "page curl", "fold"],
                    stages: [EffectStageTemplate(effectID: .flipPageCurl3D, overrides: [
                        "style": .static(.enumOption(style)),
                        "axis": .static(.enumOption(axis)),
                        "progress": .ramp(start: .float(0.0), end: .float(1.0), easing: .cubicBezier(.easeInOut)),
                        "perspectiveFOV": .static(.float(fov))
                    ])]
                ))
            }
        }
        // Remaining 56 Kaleido Tunnels, Tilt-Shifts & Bokeh presets
        let tunnelSegs = [4, 6, 8, 12, 16, 20]
        let tunnelSpeeds = [1.0, 2.5, -2.0, 4.0, -4.0]
        for seg in tunnelSegs {
            for spd in tunnelSpeeds {
                let dirLabel = spd >= 0 ? "Forward" : "Reverse"
                let title = "Kaleido Tunnel \(seg)-Way \(dirLabel) (\(abs(spd))x)"
                list.append(EffectLibraryEntry(
                    id: slug("tunnel", title),
                    displayName: title,
                    category: .geometry3D,
                    tags: ["tunnel", "kaleidoscope", "3d", "psychedelic"],
                    stages: [EffectStageTemplate(effectID: .kaleidoTunnel, overrides: [
                        "segments": .static(.int(seg)),
                        "zoomSpeed": .static(.float(spd)),
                        "twist": .static(.float(spd * 0.4))
                    ])]
                ))
            }
        }
        for (idx, (blades, rad, boost)) in [
            (5, 0.35, 1.0), (5, 0.65, 2.0), (6, 0.45, 1.4), (6, 0.85, 2.4),
            (7, 0.50, 1.6), (8, 0.60, 1.8), (8, 0.90, 2.6), (9, 0.70, 2.2),
            (6, 0.30, 0.8), (7, 0.75, 2.5), (5, 0.80, 2.8), (9, 0.55, 1.7)
        ].enumerated() {
            let title = "Cinema Bokeh \(blades)-Blade (\(Int(rad * 100))% Glow #\(idx + 1))"
            list.append(EffectLibraryEntry(
                id: slug("bokeh", title),
                displayName: title,
                category: .blursMotion,
                tags: ["bokeh", "blur", "lens", "cinema"],
                stages: [EffectStageTemplate(effectID: .bokehBlur, overrides: [
                    "radius": .static(.float(rad)),
                    "apertureBlades": .static(.int(blades)),
                    "highlightBoost": .static(.float(boost))
                ])]
            ))
        }
        for (idx, angle) in [-45.0, -15.0, 0.0, 15.0, 45.0, 90.0].enumerated() {
            for width in [0.16, 0.34] {
                let title = "Tilt-Shift Miniature \(Int(angle))° Band \(idx + 1) (\(Int(width * 100))%)"
                list.append(EffectLibraryEntry(
                    id: slug("tiltshift", title),
                    displayName: title,
                    category: .blursMotion,
                    tags: ["tilt-shift", "miniature", "blur", "focus"],
                    stages: [EffectStageTemplate(effectID: .tiltShiftMiniature, overrides: [
                        "angle": .static(.float(angle)),
                        "focusWidth": .static(.float(width)),
                        "blurStrength": .static(.float(0.75)),
                        "saturationBoost": .static(.float(1.4))
                    ])]
                ))
            }
        }
    }

    // MARK: - 4. Split Grids, Echo Trails & Slit-Scan Time Warps (215)

    private static func appendSplitsAndTemporal(into list: inout [EffectLibraryEntry]) {
        let layouts = ["1x2", "2x1", "2x2", "3x3", "4x4", "diagonal", "radial"]
        let delays = [0.0, 1.5, 4.0, 8.0]
        let borderColors: [(String, ColorRGBA, Double)] = [
            ("Seamless", .clear, 0.0),
            ("White Thin", .white, 0.005),
            ("Neon Cyan", .neonCyan, 0.008),
            ("Hot Pink", .neonMagenta, 0.008)
        ]

        for layout in layouts {
            for delay in delays {
                for (bName, bCol, bWidth) in borderColors {
                    let delayLabel = delay == 0 ? "Sync" : "\(Int(delay))f Delay"
                    let title = "Split Grid \(layout.uppercased()) • \(delayLabel) (\(bName))"
                    list.append(EffectLibraryEntry(
                        id: slug("split", title),
                        displayName: title,
                        category: .splitsClones,
                        tags: ["split", "grid", "clone", layout],
                        stages: [EffectStageTemplate(effectID: .splitScreenGrid, overrides: [
                            "layout": .static(.enumOption(layout)),
                            "cellDelay": .static(.float(delay)),
                            "dividerWidth": .static(.float(bWidth)),
                            "dividerColor": .static(.color(bCol))
                        ])]
                    ))
                }
            }
        }

        // Echo Ghost Trails (64)
        for blend in ["add", "screen", "normal", "lighten"] {
            for count in [3, 6, 10, 16] {
                for delay in [1, 2, 4, 7] {
                    let title = "Ghost Echo \(count)x (\(blend.capitalized), \(delay)f)"
                    list.append(EffectLibraryEntry(
                        id: slug("echo", title),
                        displayName: title,
                        category: .timeEcho,
                        tags: ["echo", "ghost", "trail", "strobe", blend],
                        stages: [EffectStageTemplate(effectID: .echoGhostTrail, overrides: [
                            "echoCount": .static(.int(count)),
                            "frameDelay": .static(.int(delay)),
                            "blendMode": .static(.enumOption(blend)),
                            "decay": .static(.float(0.68))
                        ])]
                    ))
                }
            }
        }

        // Slit-Scan Time Warps (39)
        for pattern in ["vertical", "horizontal", "radial", "luminance"] {
            for freq in [0.5, 1.5, 3.5] {
                for offset in [6, 15, 28] {
                    let title = "Slit-Scan \(pattern.capitalized) (Freq \(freq), \(offset)f)"
                    list.append(EffectLibraryEntry(
                        id: slug("slit", title),
                        displayName: title,
                        category: .timeEcho,
                        tags: ["slit-scan", "time", "jelly", "warp", pattern],
                        stages: [EffectStageTemplate(effectID: .slitScanTimeDisplacement, overrides: [
                            "pattern": .static(.enumOption(pattern)),
                            "waveFrequency": .static(.float(freq)),
                            "maxFrameOffset": .static(.int(offset))
                        ])]
                    ))
                }
            }
        }
    }

    // MARK: - 5. Warps, Ripples, Turbulent, Pinch/Twirl, Fisheye, Mirrors & Kaleidoscopes (288)

    private static func appendWarpsAndKaleidos(into list: inout [EffectLibraryEntry]) {
        // 72 Wave Warps
        for wave in ["sine", "square", "triangle", "sawtooth"] {
            for dir in [0.0, 45.0, 90.0, 135.0, 180.0, -45.0] {
                for (hName, hVal, spd) in [("Gentle", 0.03, 1.0), ("Fluid", 0.08, 2.2), ("Extreme", 0.18, 4.0)] {
                    let title = "Wave Warp \(wave.capitalized) \(Int(dir))° (\(hName))"
                    list.append(EffectLibraryEntry(
                        id: slug("wave", title),
                        displayName: title,
                        category: .warpsLiquids,
                        tags: ["wave", "warp", "liquid", wave],
                        stages: [EffectStageTemplate(effectID: .waveWarp, overrides: [
                            "waveType": .static(.enumOption(wave)),
                            "direction": .static(.float(dir)),
                            "height": .static(.float(hVal)),
                            "speed": .static(.float(spd))
                        ])]
                    ))
                }
            }
        }

        // 60 Water Ripples
        let centers: [(String, NormalizedPoint)] = [
            ("Center", .center), ("Top", NormalizedPoint(x: 0.5, y: 0.2)),
            ("Bottom", NormalizedPoint(x: 0.5, y: 0.8)), ("Left", NormalizedPoint(x: 0.2, y: 0.5)),
            ("Right", NormalizedPoint(x: 0.8, y: 0.5)), ("Top-Left", NormalizedPoint(x: 0.25, y: 0.25)),
            ("Bottom-Right", NormalizedPoint(x: 0.75, y: 0.75)), ("Upper-Right", NormalizedPoint(x: 0.75, y: 0.25)),
            ("Lower-Left", NormalizedPoint(x: 0.25, y: 0.75)), ("Bass Ring", .center)
        ]
        for (cName, pt) in centers {
            for (idx, freq) in [8.0, 14.0, 22.0, 32.0, 44.0, 18.0].enumerated() {
                let amp = 0.02 + Double(idx) * 0.015
                let title = "Water Ripple \(cName) \(Int(freq))Hz (#\(idx + 1))"
                list.append(EffectLibraryEntry(
                    id: slug("ripple", title),
                    displayName: title,
                    category: .warpsLiquids,
                    tags: ["ripple", "water", "drop", "shockwave"],
                    stages: [EffectStageTemplate(effectID: .ripple, overrides: [
                        "center": .static(.point2D(pt)),
                        "frequency": .static(.float(freq)),
                        "amplitude": .static(.float(min(0.24, amp))),
                        "radius": .static(.float(0.65))
                    ])]
                ))
            }
        }

        // 60 Turbulent Displace
        for octaves in [1, 2, 4, 6, 8] {
            for size in [0.12, 0.32, 0.65] {
                for amt in [0.1, 0.25, 0.45, 0.75] {
                    let title = "Turbulent Liquid O\(octaves) • Size \(Int(size * 100)) • Amt \(Int(amt * 100))%"
                    list.append(EffectLibraryEntry(
                        id: slug("turb", title),
                        displayName: title,
                        category: .warpsLiquids,
                        tags: ["turbulent", "displace", "noise", "liquid", "heat"],
                        stages: [EffectStageTemplate(effectID: .turbulentDisplace, overrides: [
                            "complexity": .static(.int(octaves)),
                            "size": .static(.float(size)),
                            "amount": .static(.float(amt)),
                            "evolution": .ramp(start: .float(0.0), end: .float(4.0), easing: .linear)
                        ])]
                    ))
                }
            }
        }

        // 96 Mirrors, Kaleidoscopes, Pinch/Bulge & Fisheye
        for segs in [2, 3, 4, 5, 6, 8, 10, 12, 16, 24, 32] {
            for angle in [0.0, 45.0, 180.0, 360.0] {
                let title = "Kaleidoscope \(segs)-Fold (Spin \(Int(angle))°)"
                list.append(EffectLibraryEntry(
                    id: slug("kaleido", title),
                    displayName: title,
                    category: .mirrorsKaleidoscope,
                    tags: ["kaleidoscope", "mirror", "symmetry"],
                    stages: [EffectStageTemplate(effectID: .mirrorKaleidoscope, overrides: [
                        "mode": .static(.enumOption("kaleidoscope")),
                        "segments": .static(.int(segs)),
                        "angle": angle == 0 ? .static(.float(0)) : .ramp(start: .float(0), end: .float(angle), easing: .linear)
                    ])]
                ))
            }
        }
        for (mName, mID) in [("Mirror Horizontal", "mirrorH"), ("Mirror Vertical", "mirrorV"), ("Quad Mirror", "mirrorQuad")] {
            for zoom in [0.6, 1.0, 1.5, 2.0] {
                let title = "\(mName) (Zoom \(zoom)x)"
                list.append(EffectLibraryEntry(
                    id: slug("mirror", title),
                    displayName: title,
                    category: .mirrorsKaleidoscope,
                    tags: ["mirror", "symmetry"],
                    stages: [EffectStageTemplate(effectID: .mirrorKaleidoscope, overrides: [
                        "mode": .static(.enumOption(mID)),
                        "zoom": .static(.float(zoom))
                    ])]
                ))
            }
        }
        for (pName, mode, str, ang) in [
            ("Bulge Pop", "pinchBulge", -1.2, 0.0),
            ("Pinch Suck", "pinchBulge", 1.3, 0.0),
            ("Vortex Twirl CW", "twirlVortex", 0.5, 360.0),
            ("Vortex Twirl CCW", "twirlVortex", 0.5, -360.0)
        ] {
            for rad in [0.3, 0.55, 0.85, 1.15, 1.4] {
                let title = "\(pName) (Radius \(Int(rad * 100))%)"
                list.append(EffectLibraryEntry(
                    id: slug("pinch", title),
                    displayName: title,
                    category: .warpsLiquids,
                    tags: ["pinch", "bulge", "twirl", "vortex"],
                    stages: [EffectStageTemplate(effectID: .pinchBulgeTwirl, overrides: [
                        "mode": .static(.enumOption(mode)),
                        "strength": .static(.float(str)),
                        "angle": .static(.float(ang)),
                        "radius": .static(.float(rad))
                    ])]
                ))
            }
        }
        for fov in [-1.2, -0.7, -0.35, 0.35, 0.7, 1.1, 1.45] {
            for fringe in [0.0, 0.45, 0.9] {
                let kind = fov >= 0 ? "Barrel Fisheye" : "Pincushion Scope"
                let title = "\(kind) \(Int(abs(fov) * 100))% (Fringe \(Int(fringe * 100))%)"
                list.append(EffectLibraryEntry(
                    id: slug("fish", title),
                    displayName: title,
                    category: .warpsLiquids,
                    tags: ["fisheye", "lens", "wide-angle", "optical"],
                    stages: [EffectStageTemplate(effectID: .fisheyeLens, overrides: [
                        "fov": .static(.float(fov)),
                        "chromaticFringe": .static(.float(fringe))
                    ])]
                ))
            }
        }
    }

    // MARK: - 6. Glows, Light Rays, Flares, RGB Split, Prism & Flashes (324)

    private static func appendGlowRaysAndPrism(into list: inout [EffectLibraryEntry]) {
        let neonPalette: [(String, ColorRGBA)] = [
            ("Pure White", .white),
            ("Neon Cyan", .neonCyan),
            ("Hot Magenta", .neonMagenta),
            ("Electric Violet", .neonViolet),
            ("Solar Gold", ColorRGBA(r: 1.0, g: 0.82, b: 0.25, a: 1.0)),
            ("Crimson Laser", ColorRGBA(r: 1.0, g: 0.12, b: 0.2, a: 1.0)),
            ("Emerald Mint", ColorRGBA(r: 0.15, g: 1.0, b: 0.6, a: 1.0)),
            ("Ice Blue", ColorRGBA(r: 0.45, g: 0.80, b: 1.0, a: 1.0)),
            ("Peach Rose", ColorRGBA(r: 1.0, g: 0.62, b: 0.68, a: 1.0)),
            ("Sunset Amber", ColorRGBA(r: 1.0, g: 0.46, b: 0.12, a: 1.0)),
            ("Acid Lime", ColorRGBA(r: 0.72, g: 1.0, b: 0.12, a: 1.0)),
            ("Lavender Dream", ColorRGBA(r: 0.78, g: 0.62, b: 1.0, a: 1.0))
        ]

        // 96 Dual-Kawase Glows
        for (cName, col) in neonPalette {
            for (idx, (thresh, rad, inten, inner, blend)) in [
                (0.75, 0.35, 1.0, false, "add"),
                (0.55, 0.55, 1.6, false, "screen"),
                (0.35, 0.85, 2.2, false, "add"),
                (0.20, 0.95, 3.0, false, "screen"),
                (0.60, 0.45, 1.3, false, "softLight"),
                (0.45, 0.50, 1.8, true, "add"),
                (0.65, 0.75, 2.4, false, "add"),
                (0.40, 0.65, 2.8, true, "screen")
            ].enumerated() {
                let kind = inner ? "Inner Glow" : "Bloom"
                let title = "\(cName) \(kind) #\(idx + 1) (\(blend.capitalized))"
                list.append(EffectLibraryEntry(
                    id: slug("glow", title),
                    displayName: title,
                    category: .glowsBlooms,
                    tags: ["glow", "bloom", "kawase", cName.lowercased()],
                    stages: [EffectStageTemplate(effectID: .dualKawaseGlow, overrides: [
                        "threshold": .static(.float(thresh)),
                        "radius": .static(.float(rad)),
                        "intensity": .static(.float(inten)),
                        "tintColor": .static(.color(col)),
                        "innerGlow": .static(.bool(inner)),
                        "blendMode": .static(.enumOption(blend))
                    ])]
                ))
            }
        }

        // 72 Volumetric Light Rays & Anamorphic Flares
        for (cName, col) in neonPalette {
            for (rName, len, bright) in [("Soft Rays", 0.4, 1.1), ("God Rays", 0.9, 2.1), ("Blinding Shine", 1.5, 3.2)] {
                let title = "\(cName) \(rName)"
                list.append(EffectLibraryEntry(
                    id: slug("rays", title),
                    displayName: title,
                    category: .lightRaysFlares,
                    tags: ["rays", "shine", "volumetric", cName.lowercased()],
                    stages: [EffectStageTemplate(effectID: .volumetricLightRays, overrides: [
                        "rayColor": .static(.color(col)),
                        "rayLength": .static(.float(len)),
                        "brightness": .static(.float(bright)),
                        "shimmer": .static(.float(0.4))
                    ])]
                ))
            }
            for (angleLabel, angle) in [("Anamorphic 0°", 0.0), ("Slash Flare 35°", 35.0), ("Vertical Beam 90°", 90.0)] {
                let title = "\(cName) \(angleLabel)"
                list.append(EffectLibraryEntry(
                    id: slug("flare", title),
                    displayName: title,
                    category: .lightRaysFlares,
                    tags: ["flare", "anamorphic", "streak", cName.lowercased()],
                    stages: [EffectStageTemplate(effectID: .lensFlareAnamorphic, overrides: [
                        "color": .static(.color(col)),
                        "angle": .static(.float(angle)),
                        "intensity": .static(.float(1.8)),
                        "streakLength": .static(.float(0.75))
                    ])]
                ))
            }
        }

        // 84 RGB Splits & Prisms
        for mode in ["linear", "radial", "barrel"] {
            for angle in [0.0, 45.0, 90.0, 135.0] {
                for (sName, off) in [("Subtle", 0.008), ("Punch", 0.024), ("Heavy", 0.055), ("Extreme", 0.11)] {
                    let title = "RGB Split \(mode.capitalized) \(Int(angle))° (\(sName))"
                    list.append(EffectLibraryEntry(
                        id: slug("rgb", title),
                        displayName: title,
                        category: .rgbPrism,
                        tags: ["rgb", "split", "chromatic", mode],
                        stages: [EffectStageTemplate(effectID: .rgbSplitChromatic, overrides: [
                            "mode": .static(.enumOption(mode)),
                            "angle": .static(.float(angle)),
                            "redOffset": .static(.float(off)),
                            "blueOffset": .static(.float(-off))
                        ])]
                    ))
                }
            }
        }
        for samples in [4, 8, 12, 16] {
            for angle in [0.0, 30.0, 90.0] {
                for disp in [0.25, 0.65, 0.95] {
                    let title = "Spectral Prism \(samples)-Band \(Int(angle))° (\(Int(disp * 100))%)"
                    list.append(EffectLibraryEntry(
                        id: slug("prism", title),
                        displayName: title,
                        category: .rgbPrism,
                        tags: ["prism", "rainbow", "spectral", "dispersion"],
                        stages: [EffectStageTemplate(effectID: .prismSpectral, overrides: [
                            "samples": .static(.int(samples)),
                            "angle": .static(.float(angle)),
                            "dispersion": .static(.float(disp))
                        ])]
                    ))
                }
            }
        }

        // 72 Beat Flashes & Strobes
        for (cName, col) in neonPalette {
            for (bMode, inten, decay) in [
                ("add", 1.2, 3.0), ("add", 2.4, 5.5), ("screen", 1.6, 2.5),
                ("screen", 2.8, 7.0), ("normal", 1.0, 4.0), ("add", 2.9, 9.0)
            ] {
                let title = "\(cName) Beat Flash (\(bMode.capitalized) • Decay \(Int(decay)))"
                list.append(EffectLibraryEntry(
                    id: slug("flash", title),
                    displayName: title,
                    category: .flashesStrobes,
                    tags: ["flash", "beat", "strobe", cName.lowercased()],
                    stages: [EffectStageTemplate(effectID: .beatFlashStrobe, overrides: [
                        "flashColor": .static(.color(col)),
                        "blendMode": .static(.enumOption(bMode)),
                        "intensity": .ramp(start: .float(inten), end: .float(0.0), easing: .cubicBezier(.easeOut)),
                        "decayCurve": .static(.float(decay))
                    ])]
                ))
            }
        }
    }

    // MARK: - 7. Cinema Color Grades, Film Stocks, Duotones, Color Splash & Tone Looks (504)

    private static func appendColorGradesAndMaps(into list: inout [EffectLibraryEntry]) {
        struct GradeRecipe {
            let name: String
            let exp: Double
            let contrast: Double
            let sat: Double
            let vib: Double
            let temp: Double
            let tint: Double
            let hue: Double
            let gamma: Double
            let shadows: Double
            let highlights: Double
        }

        let recipes: [GradeRecipe] = [
            GradeRecipe(name: "Teal & Orange Blockbuster", exp: 0.1, contrast: 1.25, sat: 1.15, vib: 0.35, temp: 0.25, tint: -0.1, hue: -6, gamma: 0.95, shadows: -0.15, highlights: 0.1),
            GradeRecipe(name: "Euphoria Neon Nights", exp: 0.0, contrast: 1.35, sat: 1.45, vib: 0.45, temp: -0.35, tint: 0.4, hue: 12, gamma: 0.9, shadows: -0.25, highlights: 0.2),
            GradeRecipe(name: "Bleach Bypass Grit", exp: -0.1, contrast: 1.6, sat: 0.45, vib: -0.2, temp: -0.1, tint: 0.05, hue: 0, gamma: 0.88, shadows: -0.3, highlights: 0.25),
            GradeRecipe(name: "Golden Hour Sunbeam", exp: 0.25, contrast: 1.1, sat: 1.25, vib: 0.3, temp: 0.55, tint: 0.1, hue: 4, gamma: 1.05, shadows: 0.15, highlights: -0.1),
            GradeRecipe(name: "Kodak Portra Warmth", exp: 0.15, contrast: 1.05, sat: 1.1, vib: 0.2, temp: 0.22, tint: 0.08, hue: 0, gamma: 1.08, shadows: 0.2, highlights: -0.15),
            GradeRecipe(name: "Fuji Velvia Vivid", exp: 0.05, contrast: 1.3, sat: 1.55, vib: 0.4, temp: -0.05, tint: -0.08, hue: 0, gamma: 0.94, shadows: -0.15, highlights: 0.1),
            GradeRecipe(name: "Silver Noir High-Contrast", exp: 0.0, contrast: 1.85, sat: 0.0, vib: 0.0, temp: 0.0, tint: 0.0, hue: 0, gamma: 0.85, shadows: -0.35, highlights: 0.3),
            GradeRecipe(name: "Pastel Milk Dream", exp: 0.35, contrast: 0.82, sat: 0.85, vib: 0.25, temp: 0.1, tint: 0.2, hue: 8, gamma: 1.22, shadows: 0.45, highlights: -0.2),
            GradeRecipe(name: "Ice Tundra Blue", exp: 0.1, contrast: 1.2, sat: 0.85, vib: 0.1, temp: -0.65, tint: -0.1, hue: -8, gamma: 1.0, shadows: 0.0, highlights: 0.2),
            GradeRecipe(name: "Matrix Emerald Tint", exp: -0.1, contrast: 1.35, sat: 0.8, vib: 0.0, temp: -0.2, tint: 0.55, hue: -12, gamma: 0.92, shadows: -0.2, highlights: 0.05),
            GradeRecipe(name: "Matte Vintage Fade", exp: 0.0, contrast: 0.85, sat: 0.78, vib: -0.1, temp: 0.18, tint: 0.05, hue: 0, gamma: 1.18, shadows: 0.35, highlights: -0.25),
            GradeRecipe(name: "Tokyo Rain Cyber", exp: -0.15, contrast: 1.4, sat: 1.35, vib: 0.3, temp: -0.45, tint: 0.28, hue: -15, gamma: 0.9, shadows: -0.2, highlights: 0.15),
            GradeRecipe(name: "Cherry Blossom Soft", exp: 0.2, contrast: 0.95, sat: 1.2, vib: 0.35, temp: 0.12, tint: 0.45, hue: 14, gamma: 1.12, shadows: 0.2, highlights: 0.0),
            GradeRecipe(name: "Desert Amber Chrome", exp: 0.15, contrast: 1.4, sat: 1.15, vib: 0.15, temp: 0.65, tint: -0.05, hue: -5, gamma: 0.92, shadows: -0.2, highlights: 0.15),
            GradeRecipe(name: "Deep Midnight Crush", exp: -0.45, contrast: 1.5, sat: 1.1, vib: 0.2, temp: -0.35, tint: 0.0, hue: 0, gamma: 0.82, shadows: -0.45, highlights: 0.1),
            GradeRecipe(name: "Vibrant Pop Music Video", exp: 0.12, contrast: 1.28, sat: 1.6, vib: 0.55, temp: 0.05, tint: 0.1, hue: 0, gamma: 0.96, shadows: 0.05, highlights: 0.15),
            GradeRecipe(name: "Sepia Archive 1920", exp: 0.0, contrast: 1.25, sat: 0.35, vib: 0.0, temp: 0.75, tint: 0.15, hue: 10, gamma: 1.05, shadows: 0.1, highlights: -0.1),
            GradeRecipe(name: "Clean Commercial Punch", exp: 0.1, contrast: 1.18, sat: 1.18, vib: 0.3, temp: 0.05, tint: 0.0, hue: 0, gamma: 1.0, shadows: 0.1, highlights: 0.05),
            GradeRecipe(name: "Acid Psychedelic Shift", exp: 0.0, contrast: 1.45, sat: 2.1, vib: 0.6, temp: 0.0, tint: 0.2, hue: 115, gamma: 0.95, shadows: -0.1, highlights: 0.15),
            GradeRecipe(name: "Infrared Foliage Pop", exp: 0.05, contrast: 1.35, sat: 1.75, vib: 0.4, temp: -0.15, tint: 0.5, hue: -145, gamma: 0.98, shadows: 0.0, highlights: 0.2),
            GradeRecipe(name: "Monochrome Documentary", exp: 0.0, contrast: 1.35, sat: 0.0, vib: 0.0, temp: 0.0, tint: 0.0, hue: 0, gamma: 1.0, shadows: -0.1, highlights: 0.1),
            GradeRecipe(name: "Warm Bronze Editorial", exp: 0.05, contrast: 1.22, sat: 0.92, vib: 0.15, temp: 0.42, tint: 0.05, hue: -4, gamma: 0.96, shadows: -0.12, highlights: -0.08),
            GradeRecipe(name: "Cobalt Steel Thriller", exp: -0.1, contrast: 1.42, sat: 0.75, vib: 0.1, temp: -0.55, tint: -0.15, hue: -10, gamma: 0.90, shadows: -0.25, highlights: 0.15),
            GradeRecipe(name: "Sunset Miami Vapor", exp: 0.15, contrast: 1.25, sat: 1.5, vib: 0.5, temp: 0.25, tint: 0.6, hue: 18, gamma: 1.02, shadows: 0.05, highlights: 0.15)
        ]

        let variants: [(String, Double)] = [
            ("25% Subtle", 0.25), ("50% Balanced", 0.50), ("75% Strong", 0.75),
            ("100% Pure", 1.0), ("Bright +0.4EV", 0.9), ("Moody -0.4EV", 0.95)
        ]

        for r in recipes {
            for (vLabel, mixVal) in variants {
                let expMod = vLabel.contains("+0.4EV") ? 0.4 : (vLabel.contains("-0.4EV") ? -0.4 : 0.0)
                let title = "\(r.name) (\(vLabel))"
                list.append(EffectLibraryEntry(
                    id: slug("grade", title),
                    displayName: title,
                    category: .cinemaGrades,
                    tags: ["color", "grade", "lut", "cinema", r.name.lowercased()],
                    stages: [EffectStageTemplate(effectID: .colorGradingSuite, mix: mixVal, overrides: [
                        "exposure": .static(.float(r.exp + expMod)),
                        "contrast": .static(.float(r.contrast)),
                        "saturation": .static(.float(r.sat)),
                        "vibrance": .static(.float(r.vib)),
                        "temperature": .static(.float(r.temp)),
                        "tint": .static(.float(r.tint)),
                        "hueShift": .static(.float(r.hue)),
                        "gamma": .static(.float(r.gamma)),
                        "shadows": .static(.float(r.shadows)),
                        "highlights": .static(.float(r.highlights))
                    ])]
                ))
            }
        }

        // 120 Duotone / Tritone / Colorize Gradient Maps
        let mapPalettes: [(String, ColorRGBA, ColorRGBA, ColorRGBA)] = [
            ("Cyber Violet Cyan", ColorRGBA(r: 0.05, g: 0.01, b: 0.16), .neonViolet, .neonCyan),
            ("Spotify Neon Lime", ColorRGBA(r: 0.04, g: 0.08, b: 0.18), ColorRGBA(r: 0.0, g: 0.8, b: 0.4), ColorRGBA(r: 0.85, g: 1.0, b: 0.3)),
            ("Miami Sunset", ColorRGBA(r: 0.12, g: 0.02, b: 0.22), .neonMagenta, ColorRGBA(r: 1.0, g: 0.85, b: 0.2)),
            ("Inferno Ember", ColorRGBA(r: 0.08, g: 0.0, b: 0.02), ColorRGBA(r: 0.95, g: 0.15, b: 0.05), ColorRGBA(r: 1.0, g: 0.95, b: 0.4)),
            ("Deep Ocean", ColorRGBA(r: 0.01, g: 0.04, b: 0.15), ColorRGBA(r: 0.0, g: 0.45, b: 0.85), ColorRGBA(r: 0.6, g: 1.0, b: 1.0)),
            ("Rose Gold", ColorRGBA(r: 0.18, g: 0.04, b: 0.08), ColorRGBA(r: 0.85, g: 0.42, b: 0.5), ColorRGBA(r: 1.0, g: 0.92, b: 0.85)),
            ("Emerald Matrix", ColorRGBA(r: 0.0, g: 0.04, b: 0.02), ColorRGBA(r: 0.0, g: 0.65, b: 0.25), ColorRGBA(r: 0.65, g: 1.0, b: 0.72)),
            ("Blood Moon", ColorRGBA(r: 0.04, g: 0.0, b: 0.02), ColorRGBA(r: 0.68, g: 0.0, b: 0.12), ColorRGBA(r: 1.0, g: 0.55, b: 0.55)),
            ("Arctic Mint", ColorRGBA(r: 0.05, g: 0.12, b: 0.2), ColorRGBA(r: 0.2, g: 0.85, b: 0.75), .white),
            ("Electric Indigo", ColorRGBA(r: 0.02, g: 0.0, b: 0.18), ColorRGBA(r: 0.35, g: 0.15, b: 1.0), ColorRGBA(r: 0.82, g: 0.78, b: 1.0)),
            ("Sakura Peach", ColorRGBA(r: 0.16, g: 0.04, b: 0.1), ColorRGBA(r: 1.0, g: 0.48, b: 0.65), ColorRGBA(r: 1.0, g: 0.94, b: 0.88)),
            ("Acid Yellow", ColorRGBA(r: 0.05, g: 0.05, b: 0.05), ColorRGBA(r: 0.8, g: 0.9, b: 0.0), ColorRGBA(r: 1.0, g: 1.0, b: 0.75)),
            ("Cobalt Amber", ColorRGBA(r: 0.02, g: 0.08, b: 0.28), ColorRGBA(r: 0.15, g: 0.55, b: 0.95), ColorRGBA(r: 1.0, g: 0.78, b: 0.28)),
            ("Toxic Acid", ColorRGBA(r: 0.08, g: 0.0, b: 0.14), ColorRGBA(r: 0.5, g: 1.0, b: 0.0), ColorRGBA(r: 0.9, g: 1.0, b: 0.65)),
            ("Royal Gold", ColorRGBA(r: 0.08, g: 0.04, b: 0.0), ColorRGBA(r: 0.75, g: 0.52, b: 0.1), ColorRGBA(r: 1.0, g: 0.94, b: 0.6)),
            ("Cotton Candy", ColorRGBA(r: 0.12, g: 0.08, b: 0.28), ColorRGBA(r: 1.0, g: 0.55, b: 0.85), ColorRGBA(r: 0.55, g: 0.92, b: 1.0)),
            ("Crimson Cyan", ColorRGBA(r: 0.18, g: 0.0, b: 0.04), .red, .neonCyan),
            ("Obsidian Silver", .black, ColorRGBA(r: 0.45, g: 0.48, b: 0.55), .white),
            ("Lavender Mint", ColorRGBA(r: 0.12, g: 0.06, b: 0.22), ColorRGBA(r: 0.65, g: 0.5, b: 1.0), ColorRGBA(r: 0.55, g: 1.0, b: 0.85)),
            ("Solar Ultraviolet", ColorRGBA(r: 0.05, g: 0.0, b: 0.2), .neonMagenta, .white)
        ]
        let mapModes: [(String, String, Double)] = [
            ("Duotone", "duotone", 1.0),
            ("Tritone", "tritone", 1.0),
            ("Colorize", "colorize", 0.85),
            ("Subtle Tint", "tritone", 0.45),
            ("Vivid Duotone", "duotone", 0.75),
            ("Split Tone", "tritone", 0.60)
        ]
        for (pName, sCol, mCol, hCol) in mapPalettes {
            for (mName, mID, mixVal) in mapModes {
                let title = "\(pName) — \(mName)"
                list.append(EffectLibraryEntry(
                    id: slug("map", title),
                    displayName: title,
                    category: .duotonesTritones,
                    tags: ["duotone", "tritone", "colorize", "gradient map", pName.lowercased()],
                    stages: [EffectStageTemplate(effectID: .colorizeDuotoneTritone, mix: mixVal, overrides: [
                        "mode": .static(.enumOption(mID)),
                        "shadowColor": .static(.color(sCol)),
                        "midtoneColor": .static(.color(mCol)),
                        "highlightColor": .static(.color(hCol))
                    ])]
                ))
            }
        }

        // 108 Selective Color Splashes (18 hues x 6 tolerances)
        let hues: [(String, Double)] = [
            ("Crimson Red", 0), ("Coral Orange", 20), ("Amber Gold", 40), ("Canary Yellow", 60),
            ("Lime Green", 90), ("Emerald Green", 130), ("Mint Teal", 165), ("Electric Cyan", 185),
            ("Sky Blue", 205), ("Cobalt Blue", 225), ("Royal Indigo", 250), ("Neon Violet", 275),
            ("Orchid Purple", 295), ("Hot Magenta", 318), ("Rose Pink", 338), ("Ruby", 350),
            ("Warm Skin", 26), ("Neon Aqua", 175)
        ]
        for (hName, deg) in hues {
            for (tName, tol, desat) in [
                ("Tight", 14.0, 1.0), ("Standard", 26.0, 1.0), ("Wide", 45.0, 1.0),
                ("Muted BG", 28.0, 0.7), ("Soft Pop", 32.0, 0.85), ("Ultra Isolate", 10.0, 1.0)
            ] {
                let title = "Color Splash: \(hName) (\(tName))"
                list.append(EffectLibraryEntry(
                    id: slug("splash", title),
                    displayName: title,
                    category: .colorSplash,
                    tags: ["color splash", "selective color", hName.lowercased()],
                    stages: [EffectStageTemplate(effectID: .selectiveColorIsolation, overrides: [
                        "targetHue": .static(.float(deg)),
                        "hueTolerance": .static(.float(tol)),
                        "backgroundDesaturation": .static(.float(desat))
                    ])]
                ))
            }
        }

        // 96 Invert / Solarize / Posterize / Threshold / Thermal Looks
        let toneModes: [(String, String, Int, Double)] = [
            ("Negative Invert", "invert", 6, 0.5),
            ("Psychedelic Solarize Low", "solarize", 6, 0.25),
            ("Psychedelic Solarize Mid", "solarize", 6, 0.5),
            ("Psychedelic Solarize High", "solarize", 6, 0.75),
            ("Posterize 3-Tone", "posterize", 3, 0.5),
            ("Posterize 5-Tone", "posterize", 5, 0.5),
            ("Posterize 8-Tone", "posterize", 8, 0.5),
            ("High-Contrast Ink Stencil", "threshold", 6, 0.5)
        ]
        for (tName, mID, levels, thresh) in toneModes {
            for (idx, mixVal) in [0.4, 0.65, 0.85, 1.0].enumerated() {
                let title = "\(tName) (\(Int(mixVal * 100))% #\(idx + 1))"
                list.append(EffectLibraryEntry(
                    id: slug("tone", title),
                    displayName: title,
                    category: .cinemaGrades,
                    tags: ["invert", "solarize", "posterize", "threshold"],
                    stages: [EffectStageTemplate(effectID: .invertSolarizePosterize, mix: mixVal, overrides: [
                        "mode": .static(.enumOption(mID)),
                        "posterizeLevels": .static(.int(levels)),
                        "solarizeThreshold": .static(.float(thresh)),
                        "inkThreshold": .static(.float(thresh))
                    ])]
                ))
            }
        }
        // Plus 24 Thermal Infrared variants & 40 Film Grain stocks
        for pal in ["ironbow", "predator", "nightVision", "plasma"] {
            for (idx, contrast) in [0.9, 1.3, 1.8, 2.5].enumerated() {
                for shift in [-0.2, 0.0, 0.2] {
                    let title = "Thermal \(pal.capitalized) (C\(idx + 1) Shift \(Int(shift * 100)))"
                    list.append(EffectLibraryEntry(
                        id: slug("thermal", title),
                        displayName: title,
                        category: .cinemaGrades,
                        tags: ["thermal", "infrared", "night vision", pal],
                        stages: [EffectStageTemplate(effectID: .thermalInfrared, overrides: [
                            "palette": .static(.enumOption(pal)),
                            "contrast": .static(.float(contrast)),
                            "heatShift": .static(.float(shift))
                        ])]
                    ))
                }
            }
        }
        for gauge in ["16mm", "35mm"] {
            for (idx, (grain, scratch, dust)) in [
                (0.15, 0.0, 0.0), (0.35, 0.05, 0.05), (0.55, 0.2, 0.15),
                (0.75, 0.45, 0.35), (0.95, 0.8, 0.65)
            ].enumerated() {
                for weave in [0.0, 0.35] {
                    let title = "Kodak \(gauge) Grain Preset #\(idx + 1) (Weave \(Int(weave * 100))%)"
                    list.append(EffectLibraryEntry(
                        id: slug("film", title),
                        displayName: title,
                        category: .retroFilm,
                        tags: ["film", "grain", "dust", "scratches", gauge],
                        stages: [EffectStageTemplate(effectID: .filmGrainDust, overrides: [
                            "gauge": .static(.enumOption(gauge)),
                            "grainAmount": .static(.float(grain)),
                            "scratchDensity": .static(.float(scratch)),
                            "dustAmount": .static(.float(dust)),
                            "gateWeave": .static(.float(weave))
                        ])]
                    ))
                }
            }
        }
    }

    // MARK: - 8. Retro VHS, CRT, Glitch, Anime, Painterly, Lasers & Rain (360)

    private static func appendRetroGlitchArtWeather(into list: inout [EffectLibraryEntry]) {
        // 72 VHS Analog Tape looks
        let vhsNames = ["1989 Home Video", "1994 Skate Cam", "Late Night Broadcast", "Worn Rental Tape", "Horror Found Footage", "Bootleg Concert", "Vaporwave Tracking", "Analog Dropout", "Lo-Fi Diary", "Distorted VCR Pause", "Crisp Camcorder", "Static Snow Storm"]
        for (idx, baseName) in vhsNames.enumerated() {
            for osd in [true, false] {
                for (wIdx, mult) in [0.5, 1.0, 1.6].enumerated() {
                    let title = "VHS \(baseName) (Wear \(wIdx + 1)\(osd ? " + OSD" : ""))"
                    list.append(EffectLibraryEntry(
                        id: slug("vhs", title),
                        displayName: title,
                        category: .vhsCamcorder,
                        tags: ["vhs", "retro", "tape", "analog", "camcorder"],
                        stages: [EffectStageTemplate(effectID: .vhsAnalogTape, overrides: [
                            "scanlineIntensity": .static(.float(min(1.0, (0.2 + Double(idx % 4) * 0.15) * mult))),
                            "trackingDistortion": .static(.float(min(1.0, (0.15 + Double(idx % 5) * 0.12) * mult))),
                            "chromaBleed": .static(.float(min(1.0, (0.3 + Double(idx % 3) * 0.15) * mult))),
                            "tapeJitter": .static(.float(min(1.0, 0.2 * mult))),
                            "staticSnow": .static(.float(min(1.0, 0.15 * mult))),
                            "showOSD": .static(.bool(osd))
                        ])]
                    ))
                }
            }
        }

        // 48 CRT & 48 Datamosh Glitch
        for curv in [0.0, 0.35, 0.7, 1.0] {
            for phos in [0.25, 0.65, 1.0] {
                for scan in [0.2, 0.5, 0.8, 1.0] {
                    let title = "CRT Arcade Curve \(Int(curv * 100))% • Grille \(Int(phos * 100))% • Scan \(Int(scan * 100))%"
                    list.append(EffectLibraryEntry(
                        id: slug("crt", title),
                        displayName: title,
                        category: .crtArcade,
                        tags: ["crt", "tv", "arcade", "scanlines", "retro"],
                        stages: [EffectStageTemplate(effectID: .crtMonitor, overrides: [
                            "curvature": .static(.float(curv)),
                            "phosphorGrille": .static(.float(phos)),
                            "scanlines": .static(.float(scan))
                        ])]
                    ))
                }
            }
        }
        for speed in [4.0, 10.0, 18.0, 28.0] {
            for slice in [0.2, 0.55, 0.9] {
                for block in [0.15, 0.45, 0.8, 1.0] {
                    let title = "Datamosh Glitch \(Int(speed))Hz • Slice \(Int(slice * 100))% • Block \(Int(block * 100))%"
                    list.append(EffectLibraryEntry(
                        id: slug("glitch", title),
                        displayName: title,
                        category: .glitchDatamosh,
                        tags: ["glitch", "datamosh", "corruption", "digital"],
                        stages: [EffectStageTemplate(effectID: .digitalGlitchDatamosh, overrides: [
                            "speed": .static(.float(speed)),
                            "sliceDisplacement": .static(.float(slice)),
                            "macroblockCorruption": .static(.float(block)),
                            "channelDesync": .static(.float(min(1.0, slice * 0.9)))
                        ])]
                    ))
                }
            }
        }

        // 48 Mosaic/Halftone + 48 Anime Cel & Neon Edge + 48 Oil/Sketch/Emboss + 48 Lasers/Rain/Sparkle/GhostEcho
        for shape in ["square", "hexagonal"] {
            for px in [8.0, 16.0, 32.0, 64.0, 110.0, 160.0] {
                for sharp in [0.5, 1.0] {
                    let title = "Mosaic \(shape.capitalized) \(Int(px))px (Sharp \(Int(sharp * 100))%)"
                    list.append(EffectLibraryEntry(
                        id: slug("mosaic", title),
                        displayName: title,
                        category: .animeComic,
                        tags: ["pixelate", "mosaic", "hex", shape],
                        stages: [EffectStageTemplate(effectID: .pixelateMosaicHex, overrides: [
                            "gridShape": .static(.enumOption(shape)),
                            "blockSize": .static(.float(px)),
                            "sharpness": .static(.float(sharp))
                        ])]
                    ))
                }
            }
        }
        for style in ["cmykHalftone", "monoDots", "crosshatch"] {
            for dot in [4.0, 8.0, 14.0, 24.0] {
                for contrast in [1.0, 2.0] {
                    let title = "Comic \(style) \(Int(dot))px (Ink \(contrast)x)"
                    list.append(EffectLibraryEntry(
                        id: slug("comic", title),
                        displayName: title,
                        category: .animeComic,
                        tags: ["comic", "halftone", "dots", "crosshatch"],
                        stages: [EffectStageTemplate(effectID: .halftoneComicCrosshatch, overrides: [
                            "style": .static(.enumOption(style)),
                            "dotSize": .static(.float(dot)),
                            "inkContrast": .static(.float(contrast))
                        ])]
                    ))
                }
            }
        }
        for bands in [2, 3, 5, 8] {
            for thick in [0.8, 1.8, 3.2] {
                for sat in [1.1, 1.7] {
                    let title = "Anime Cel \(bands)-Band Ink \(thick)px (Pop \(sat)x)"
                    list.append(EffectLibraryEntry(
                        id: slug("anime", title),
                        displayName: title,
                        category: .animeComic,
                        tags: ["anime", "cartoon", "cel", "outline"],
                        stages: [EffectStageTemplate(effectID: .cartoonCelShader, overrides: [
                            "colorBands": .static(.int(bands)),
                            "outlineThickness": .static(.float(thick)),
                            "saturationBoost": .static(.float(sat))
                        ])]
                    ))
                }
            }
        }
        for (nName, nCol) in [
            ("Cyan", ColorRGBA.neonCyan), ("Magenta", ColorRGBA.neonMagenta),
            ("Violet", ColorRGBA.neonViolet), ("Lime", ColorRGBA(r: 0.3, g: 1.0, b: 0.2)),
            ("Gold", ColorRGBA(r: 1.0, g: 0.85, b: 0.15)), ("White", ColorRGBA.white)
        ] {
            for bg in [0.0, 0.25, 0.65, 1.0] {
                let title = "Neon Sobel Outline \(nName) (BG \(Int(bg * 100))%)"
                list.append(EffectLibraryEntry(
                    id: slug("neonedge", title),
                    displayName: title,
                    category: .animeComic,
                    tags: ["neon", "edge", "sobel", "outline", nName.lowercased()],
                    stages: [EffectStageTemplate(effectID: .neonEdgeDetect, overrides: [
                        "neonColor": .static(.color(nCol)),
                        "bgOpacity": .static(.float(bg))
                    ])]
                ))
            }
        }

        // Oil Paint, Pencil Sketch, Emboss (48)
        for radius in [2, 4, 6, 8] {
            for sharp in [0.25, 0.65, 0.95] {
                for sat in [1.0, 1.5] {
                    let title = "Oil Paint Kuwahara R\(radius) (Sharp \(Int(sharp * 100))%, Sat \(sat)x)"
                    list.append(EffectLibraryEntry(
                        id: slug("oil", title),
                        displayName: title,
                        category: .artPainterly,
                        tags: ["oil paint", "kuwahara", "art", "painterly"],
                        stages: [EffectStageTemplate(effectID: .kuwaharaOilPaint, overrides: [
                            "radius": .static(.int(radius)),
                            "sharpness": .static(.float(sharp)),
                            "saturationBoost": .static(.float(sat))
                        ])]
                    ))
                }
            }
        }
        for wash in [0.0, 0.35, 0.75] {
            for density in [0.6, 1.2, 1.8] {
                let title = "Pencil Sketch Crosshatch (Wash \(Int(wash * 100))%, Density \(density))"
                list.append(EffectLibraryEntry(
                    id: slug("sketch", title),
                    displayName: title,
                    category: .artPainterly,
                    tags: ["pencil", "sketch", "charcoal", "drawing"],
                    stages: [EffectStageTemplate(effectID: .pencilSketchCharcoal, overrides: [
                        "colorBlend": .static(.float(wash)),
                        "strokeDensity": .static(.float(density))
                    ])]
                ))
            }
        }
        for metallic in [false, true] {
            for depth in [0.4, 0.9, 1.4, 1.9] {
                for ang in [0.0, 45.0] {
                    let finish = metallic ? "Liquid Chrome" : "Stone Emboss"
                    let title = "\(finish) Relief \(Int(ang))° (Depth \(depth))"
                    list.append(EffectLibraryEntry(
                        id: slug("emboss", title),
                        displayName: title,
                        category: .artPainterly,
                        tags: ["emboss", "chrome", "metallic", "relief"],
                        stages: [EffectStageTemplate(effectID: .embossMetallicRelief, overrides: [
                            "metallic": .static(.bool(metallic)),
                            "depth": .static(.float(depth)),
                            "angle": .static(.float(ang))
                        ])]
                    ))
                }
            }
        }

        // Lasers, Rain Glass, Sparkles & Ghost Color Echoes (48)
        for mode in ["horizontalScan", "verticalScan", "cyberGrid", "radarRing"] {
            for (cName, col) in [("Cyan", ColorRGBA.neonCyan), ("Magenta", ColorRGBA.neonMagenta), ("Crimson", ColorRGBA.red)] {
                let title = "Laser \(mode) — \(cName)"
                list.append(EffectLibraryEntry(
                    id: slug("laser", title),
                    displayName: title,
                    category: .sparklesWeather,
                    tags: ["laser", "scan", "cyber", "grid", mode],
                    stages: [EffectStageTemplate(effectID: .laserScanSweep, overrides: [
                        "mode": .static(.enumOption(mode)),
                        "laserColor": .static(.color(col))
                    ])]
                ))
            }
        }
        for dens in [0.4, 0.9, 1.5, 2.0] {
            for fog in [0.1, 0.45, 0.85] {
                let title = "Rain Glass Drops (Density \(dens), Fog \(Int(fog * 100))%)"
                list.append(EffectLibraryEntry(
                    id: slug("rain", title),
                    displayName: title,
                    category: .sparklesWeather,
                    tags: ["rain", "water", "drops", "glass", "weather"],
                    stages: [EffectStageTemplate(effectID: .rainGlassCondensation, overrides: [
                        "dropDensity": .static(.float(dens)),
                        "fogBlur": .static(.float(fog))
                    ])]
                ))
            }
        }
        for pts in ["fourPoint", "sixPoint"] {
            for (cName, col) in [("Diamond", ColorRGBA.white), ("Gold", ColorRGBA(r: 1, g: 0.85, b: 0.3)), ("Aqua", ColorRGBA.neonCyan)] {
                for inten in [0.9, 2.2] {
                    let title = "Starburst Glint \(pts == "sixPoint" ? "6-Pt" : "4-Pt") \(cName) (\(inten)x)"
                    list.append(EffectLibraryEntry(
                        id: slug("sparkle", title),
                        displayName: title,
                        category: .sparklesWeather,
                        tags: ["sparkle", "glitter", "starburst", "glint"],
                        stages: [EffectStageTemplate(effectID: .sparkleGlitterStarburst, overrides: [
                            "starPoints": .static(.enumOption(pts)),
                            "tintColor": .static(.color(col)),
                            "intensity": .static(.float(inten))
                        ])]
                    ))
                }
            }
        }
        for (idx, (ox, oy)) in [(0.04, 0.0), (-0.04, 0.0), (0.03, 0.03), (-0.03, -0.03), (0.06, -0.02), (-0.06, 0.02)].enumerated() {
            for layers in [3, 6] {
                let title = "Chromatic Ghost Echo \(layers)-Layer Vector #\(idx + 1)"
                list.append(EffectLibraryEntry(
                    id: slug("ghostecho", title),
                    displayName: title,
                    category: .sparklesWeather,
                    tags: ["ghost", "echo", "chromatic", "trail"],
                    stages: [EffectStageTemplate(effectID: .ghostColorEcho, overrides: [
                        "offsetX": .static(.float(ox)),
                        "offsetY": .static(.float(oy)),
                        "echoLayers": .static(.int(layers))
                    ])]
                ))
            }
        }
    }

    // MARK: - 9. Pro Multi-Stage Video Star Combo Packs (576)

    private static func appendProComboPacks(into list: inout [EffectLibraryEntry]) {
        let genres: [(name: String, gradeTemp: Double, gradeContrast: Double, gradeSat: Double, accent: ColorRGBA)] = [
            ("AMV Velocity", -0.1, 1.35, 1.4, .neonCyan),
            ("Cyberpunk 2099", -0.45, 1.45, 1.5, .neonMagenta),
            ("Euphoria Haze", -0.2, 1.2, 1.4, .neonViolet),
            ("Dreamcore Pastel", 0.15, 0.9, 1.15, ColorRGBA(r: 1.0, g: 0.72, b: 0.88)),
            ("Horror VHS Tape", -0.35, 1.65, 0.55, ColorRGBA(r: 0.9, g: 0.12, b: 0.15)),
            ("Y2K Camcorder", 0.1, 1.15, 1.25, ColorRGBA(r: 0.45, g: 0.9, b: 1.0)),
            ("Trap Bass Drop", 0.0, 1.4, 1.3, .white),
            ("Anime Sakuga", 0.05, 1.3, 1.6, ColorRGBA(r: 1.0, g: 0.5, b: 0.2)),
            ("Glamour Diamond", 0.2, 1.1, 1.1, ColorRGBA(r: 1.0, g: 0.92, b: 0.75)),
            ("Psychedelic Acid", 0.0, 1.4, 1.9, ColorRGBA(r: 0.4, g: 1.0, b: 0.3)),
            ("Midnight Drift", -0.5, 1.35, 1.2, ColorRGBA(r: 0.25, g: 0.55, b: 1.0)),
            ("Golden Sunset Pop", 0.55, 1.2, 1.35, ColorRGBA(r: 1.0, g: 0.75, b: 0.25)),
            ("Phonk Distortion", -0.2, 1.75, 0.7, ColorRGBA(r: 0.8, g: 0.1, b: 1.0)),
            ("K-Pop Neon Stage", -0.15, 1.25, 1.45, .neonMagenta),
            ("Lo-Fi Rainy Study", -0.1, 1.0, 0.85, ColorRGBA(r: 0.65, g: 0.82, b: 1.0)),
            ("Hyperpop Glitch", 0.0, 1.45, 1.7, ColorRGBA(r: 0.2, g: 1.0, b: 0.65)),
            ("Editorial Runway", 0.05, 1.3, 0.9, .white),
            ("Arcade Retro CRT", -0.25, 1.35, 1.35, .neonCyan),
            ("Synthwave Grid", -0.3, 1.4, 1.55, .neonMagenta),
            ("Grunge Film Dirt", 0.1, 1.5, 0.65, ColorRGBA(r: 0.95, g: 0.75, b: 0.45)),
            ("Solar Flare Concert", 0.35, 1.25, 1.3, ColorRGBA(r: 1.0, g: 0.88, b: 0.4)),
            ("Ice Queen Frost", -0.65, 1.2, 0.95, ColorRGBA(r: 0.7, g: 0.95, b: 1.0)),
            ("Manga Ink Zine", 0.0, 1.7, 0.0, .white),
            ("Crystal Prism Studio", 0.05, 1.2, 1.25, .neonCyan)
        ]

        let comboPatterns: [(name: String, builder: (ColorRGBA, Double, Double, Double) -> [EffectStageTemplate])] = [
            ("Tile + Shake + Flash + RGB", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .motionTile, overrides: ["mirrorEdges": .static(.bool(true))]),
                EffectStageTemplate(effectID: .cameraShake, overrides: ["amplitude": .ramp(start: .float(0.55), end: .float(0.0), easing: .cubicBezier(.easeOut))]),
                EffectStageTemplate(effectID: .rgbSplitChromatic, overrides: ["redOffset": .ramp(start: .float(0.04), end: .float(0.0), easing: .cubicBezier(.easeOut))]),
                EffectStageTemplate(effectID: .beatFlashStrobe, overrides: ["flashColor": .static(.color(col)), "intensity": .ramp(start: .float(1.5), end: .float(0.0), easing: .cubicBezier(.easeOut))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Zoom Whip + Glow + Grade", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .directionalRadialBlur, overrides: ["mode": .static(.enumOption("radialZoom")), "distance": .ramp(start: .float(0.65), end: .float(0.0), easing: .cubicBezier(.easeOut))]),
                EffectStageTemplate(effectID: .dualKawaseGlow, overrides: ["tintColor": .static(.color(col)), "intensity": .static(.float(1.8))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Spin + Prism + Vignette", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .spinSwirlTransition, overrides: ["angle": .ramp(start: .float(360), end: .float(0), easing: .cubicBezier(.easeOut)), "radialBlur": .static(.float(0.5))]),
                EffectStageTemplate(effectID: .prismSpectral, overrides: ["dispersion": .static(.float(0.45))]),
                EffectStageTemplate(effectID: .vignetteBorder, overrides: ["color": .static(.color(.black)), "size": .static(.float(0.75))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Neon Edge + Kaleido + Glow", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .neonEdgeDetect, overrides: ["neonColor": .static(.color(col)), "bgOpacity": .static(.float(0.25))]),
                EffectStageTemplate(effectID: .mirrorKaleidoscope, overrides: ["mode": .static(.enumOption("kaleidoscope")), "segments": .static(.int(6))]),
                EffectStageTemplate(effectID: .dualKawaseGlow, overrides: ["tintColor": .static(.color(col)), "intensity": .static(.float(1.5))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Twitch + Glitch + Chromatic", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .twitchJitter, overrides: ["amount": .static(.float(0.5)), "rgbSplit": .static(.float(0.6))]),
                EffectStageTemplate(effectID: .digitalGlitchDatamosh, overrides: ["sliceDisplacement": .static(.float(0.45))]),
                EffectStageTemplate(effectID: .dualKawaseGlow, overrides: ["tintColor": .static(.color(col)), "intensity": .static(.float(1.1))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("VHS + Film Grain + Light Rays", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .vhsAnalogTape, overrides: ["scanlineIntensity": .static(.float(0.35)), "chromaBleed": .static(.float(0.5))]),
                EffectStageTemplate(effectID: .filmGrainDust, overrides: ["grainAmount": .static(.float(0.35))]),
                EffectStageTemplate(effectID: .volumetricLightRays, overrides: ["rayColor": .static(.color(col)), "brightness": .static(.float(1.4))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Anime Cel + Ghost Echo + Sparkle", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .cartoonCelShader, overrides: ["colorBands": .static(.int(5)), "saturationBoost": .static(.float(1.4))]),
                EffectStageTemplate(effectID: .ghostColorEcho, overrides: ["tintStart": .static(.color(col)), "echoLayers": .static(.int(4))]),
                EffectStageTemplate(effectID: .sparkleGlitterStarburst, overrides: ["tintColor": .static(.color(col)), "intensity": .static(.float(1.4))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Bokeh + Rain Glass + Glow", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .bokehBlur, overrides: ["radius": .static(.float(0.35))]),
                EffectStageTemplate(effectID: .rainGlassCondensation, overrides: ["dropDensity": .static(.float(1.1)), "fogBlur": .static(.float(0.35))]),
                EffectStageTemplate(effectID: .dualKawaseGlow, overrides: ["tintColor": .static(.color(col)), "intensity": .static(.float(1.2))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Laser Grid + CRT + Split Echo", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .laserScanSweep, overrides: ["mode": .static(.enumOption("cyberGrid")), "laserColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .crtMonitor, overrides: ["curvature": .static(.float(0.35)), "scanlines": .static(.float(0.45))]),
                EffectStageTemplate(effectID: .echoGhostTrail, overrides: ["echoCount": .static(.int(4))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Turbulent Liquid + Tritone + Ray", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .turbulentDisplace, overrides: ["amount": .static(.float(0.22)), "evolution": .ramp(start: .float(0), end: .float(3), easing: .linear)]),
                EffectStageTemplate(effectID: .colorizeDuotoneTritone, mix: 0.65, overrides: ["midtoneColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .volumetricLightRays, overrides: ["rayColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Fisheye + Shake + Chromatic", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .fisheyeLens, overrides: ["fov": .static(.float(0.65)), "chromaticFringe": .static(.float(0.4))]),
                EffectStageTemplate(effectID: .cameraShake, overrides: ["amplitude": .static(.float(0.28))]),
                EffectStageTemplate(effectID: .rgbSplitChromatic, overrides: ["redOffset": .static(.float(0.018)), "blueOffset": .static(.float(-0.018))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Ripple + Prism + Sparkle + Grade", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .ripple, overrides: ["amplitude": .static(.float(0.035))]),
                EffectStageTemplate(effectID: .prismSpectral, overrides: ["dispersion": .static(.float(0.4))]),
                EffectStageTemplate(effectID: .sparkleGlitterStarburst, overrides: ["tintColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("3D Cube + Motion Blur + Strobe", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .cube3D, overrides: ["rotY": .ramp(start: .float(0), end: .float(90), easing: .cubicBezier(.easeInOut))]),
                EffectStageTemplate(effectID: .directionalRadialBlur, overrides: ["mode": .static(.enumOption("directional")), "distance": .pulse(low: .float(0), peak: .float(0.35), peakPosition: 0.5, easingIn: .cubicBezier(.easeIn), easingOut: .cubicBezier(.easeOut))]),
                EffectStageTemplate(effectID: .beatFlashStrobe, overrides: ["flashColor": .static(.color(col)), "intensity": .static(.float(0.6))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Tilt-Shift + Flare + Film Grain", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .tiltShiftMiniature, overrides: ["blurStrength": .static(.float(0.6))]),
                EffectStageTemplate(effectID: .lensFlareAnamorphic, overrides: ["color": .static(.color(col))]),
                EffectStageTemplate(effectID: .filmGrainDust, overrides: ["grainAmount": .static(.float(0.25))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Oil Paint + Vignette + Warm Ray", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .kuwaharaOilPaint, overrides: ["radius": .static(.int(4))]),
                EffectStageTemplate(effectID: .volumetricLightRays, overrides: ["rayColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .vignetteBorder, overrides: ["size": .static(.float(0.8))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Comic Halftone + RGB + Shake", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .halftoneComicCrosshatch, overrides: ["dotSize": .static(.float(8.0))]),
                EffectStageTemplate(effectID: .rgbSplitChromatic, overrides: ["redOffset": .static(.float(0.015)), "blueOffset": .static(.float(-0.015))]),
                EffectStageTemplate(effectID: .cameraShake, overrides: ["amplitude": .static(.float(0.2))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Kaleido Tunnel + Glow + Strobe", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .kaleidoTunnel, overrides: ["segments": .static(.int(8)), "zoomSpeed": .static(.float(2.0))]),
                EffectStageTemplate(effectID: .dualKawaseGlow, overrides: ["tintColor": .static(.color(col)), "intensity": .static(.float(1.6))]),
                EffectStageTemplate(effectID: .beatFlashStrobe, overrides: ["flashColor": .static(.color(col)), "intensity": .static(.float(0.8))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Split 2x2 + Delay + VHS + Grade", { _, temp, cont, sat in [
                EffectStageTemplate(effectID: .splitScreenGrid, overrides: ["layout": .static(.enumOption("2x2")), "cellDelay": .static(.float(3.0))]),
                EffectStageTemplate(effectID: .vhsAnalogTape, overrides: ["scanlineIntensity": .static(.float(0.3))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Wave Warp + Mirror + Thermal", { _, temp, cont, sat in [
                EffectStageTemplate(effectID: .waveWarp, overrides: ["height": .static(.float(0.05))]),
                EffectStageTemplate(effectID: .mirrorKaleidoscope, overrides: ["mode": .static(.enumOption("mirrorQuad"))]),
                EffectStageTemplate(effectID: .thermalInfrared, mix: 0.75, overrides: ["palette": .static(.enumOption("plasma"))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Pencil Sketch + Emboss + Vignette", { _, temp, cont, sat in [
                EffectStageTemplate(effectID: .pencilSketchCharcoal, overrides: ["colorBlend": .static(.float(0.3))]),
                EffectStageTemplate(effectID: .embossMetallicRelief, mix: 0.45, overrides: ["depth": .static(.float(0.7))]),
                EffectStageTemplate(effectID: .vignetteBorder, overrides: ["size": .static(.float(0.75))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Slit-Scan + Chromatic + Sparkle", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .slitScanTimeDisplacement, overrides: ["pattern": .static(.enumOption("vertical")), "maxFrameOffset": .static(.int(14))]),
                EffectStageTemplate(effectID: .rgbSplitChromatic, overrides: ["redOffset": .static(.float(0.02)), "blueOffset": .static(.float(-0.02))]),
                EffectStageTemplate(effectID: .sparkleGlitterStarburst, overrides: ["tintColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Pinch Vortex + Zoom Blur + Glow", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .pinchBulgeTwirl, overrides: ["mode": .static(.enumOption("twirlVortex")), "angle": .static(.float(180))]),
                EffectStageTemplate(effectID: .directionalRadialBlur, overrides: ["mode": .static(.enumOption("radialZoom")), "distance": .static(.float(0.3))]),
                EffectStageTemplate(effectID: .dualKawaseGlow, overrides: ["tintColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Color Splash + Glow + Film Grain", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .selectiveColorIsolation, overrides: ["targetHue": .static(.float(330)), "hueTolerance": .static(.float(35))]),
                EffectStageTemplate(effectID: .dualKawaseGlow, overrides: ["tintColor": .static(.color(col)), "intensity": .static(.float(1.1))]),
                EffectStageTemplate(effectID: .filmGrainDust, overrides: ["grainAmount": .static(.float(0.25))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] }),
            ("Spherize + Laser + Echo + Grade", { col, temp, cont, sat in [
                EffectStageTemplate(effectID: .spherizeCylinderWrap, overrides: ["shape": .static(.enumOption("sphere")), "radius": .static(.float(0.9))]),
                EffectStageTemplate(effectID: .laserScanSweep, overrides: ["mode": .static(.enumOption("radarRing")), "laserColor": .static(.color(col))]),
                EffectStageTemplate(effectID: .echoGhostTrail, overrides: ["echoCount": .static(.int(3))]),
                EffectStageTemplate(effectID: .colorGradingSuite, overrides: ["temperature": .static(.float(temp)), "contrast": .static(.float(cont)), "saturation": .static(.float(sat))])
            ] })
        ]

        for genre in genres {
            for pattern in comboPatterns {
                let title = "\(genre.name): \(pattern.name)"
                let stages = pattern.builder(genre.accent, genre.gradeTemp, genre.gradeContrast, genre.gradeSat)
                list.append(EffectLibraryEntry(
                    id: slug("combo", title),
                    displayName: title,
                    category: .proComboPacks,
                    tags: ["combo", "preset", "pro", genre.name.lowercased(), pattern.name.lowercased()],
                    stages: stages
                ))
            }
        }
    }

    private static func slug(_ prefix: String, _ title: String) -> String {
        var cleaned = ""
        cleaned.reserveCapacity(title.count + 8)
        for ch in title.lowercased() {
            if ch == "-" {
                cleaned.append("_neg_")
            } else if ch == "+" {
                cleaned.append("_pos_")
            } else if ch.isLetter || ch.isNumber {
                cleaned.append(ch)
            } else {
                cleaned.append("_")
            }
        }
        let collapsed = cleaned
            .split(separator: "_")
            .joined(separator: "_")
        return "\(prefix).\(collapsed)"
    }
}
