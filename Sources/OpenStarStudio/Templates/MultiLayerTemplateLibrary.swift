import Foundation
import OpenStarCore
import OpenStarQR

/// Browsable categories for OpenStar's built-in Multi-Layer & QR Preset Templates.
public enum StudioTemplateCategory: String, Sendable, Codable, Hashable, CaseIterable {
    case cameraTransitions = "3D Camera Transitions"
    case beatDropAMV = "Beat-Drop & AMV"
    case kinetic3DTitles = "Kinetic 3D Titles"
    case aestheticRetro = "Aesthetic & Retro"
    case splitClones = "Split & Clones"
    case audioReactive = "Audio-Reactive"
}

/// Output produced when instantiating a `MultiLayerTemplate` onto a subject asset or canvas.
public struct InstantiatedTemplateResult: Sendable, Equatable {
    public var templateID: String
    public var composition: MultiLayerComposition
    public var audioModifiers: [AudioReactiveModifier]

    public init(
        templateID: String,
        composition: MultiLayerComposition,
        audioModifiers: [AudioReactiveModifier] = []
    ) {
        self.templateID = templateID
        self.composition = composition
        self.audioModifiers = audioModifiers
    }
}

/// Metadata & procedural builder descriptor for a shareable Video Star-style Multi-Layer template.
public struct MultiLayerTemplate: Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var category: StudioTemplateCategory
    public var tags: [String]
    public var defaultDurationSeconds: Double
    public var summary: String

    public init(
        id: String,
        name: String,
        category: StudioTemplateCategory,
        tags: [String],
        defaultDurationSeconds: Double,
        summary: String
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.tags = tags
        self.defaultDurationSeconds = defaultDurationSeconds
        self.summary = summary
    }
}

/// Authoritative library of 60+ built-in Video Star-style Multi-Layer, 3D Transition, Kinetic Title,
/// Retro, Split-Clone, and Audio-Reactive templates — all GPU-ready and exportable as `OSQR1:` QR cards.
public enum MultiLayerTemplateLibrary {
    public static let allTemplates: [MultiLayerTemplate] = buildCatalog()

    public static var totalCount: Int { allTemplates.count }

    public static func templates(in category: StudioTemplateCategory) -> [MultiLayerTemplate] {
        allTemplates.filter { $0.category == category }
    }

    public static func search(_ query: String, category: StudioTemplateCategory? = nil) -> [MultiLayerTemplate] {
        let pool = category.map { templates(in: $0) } ?? allTemplates
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return pool }
        return pool.filter { item in
            item.name.lowercased().contains(q)
                || item.summary.lowercased().contains(q)
                || item.tags.contains(where: { $0.lowercased().contains(q) })
        }
    }

    /// Instantiates any template ID into a live GPU-ready `MultiLayerComposition` + optional
    /// FFT `AudioReactiveModifier` bindings, injecting `subjectAssetID` (or a procedural gradient fallback).
    public static func instantiate(
        templateID: String,
        subjectAssetID: AssetID? = nil,
        duration: MediaTime? = nil,
        headlineText: String = "OPENSTAR"
    ) -> InstantiatedTemplateResult? {
        guard let template = allTemplates.first(where: { $0.id == templateID }) else {
            return nil
        }
        let dur = duration ?? MediaTime(seconds: template.defaultDurationSeconds)
        let range = MediaTimeRange(start: .zero, duration: dur)
        let subjectKind: LayerKind = subjectAssetID.map { .photo(assetID: $0) } ?? .generator(.gradient(GradientSpec()))

        let easeSnap = EasingKind.cubicBezier(CubicBezierCurve(x1: 0.14, y1: 0.94, x2: 0.26, y2: 1.0))
        let easeOvershoot = EasingKind.cubicBezier(CubicBezierCurve(x1: 0.22, y1: 1.32, x2: 0.36, y2: 1.0))
        let midTime = MediaTime(seconds: dur.seconds * 0.5)

        var layers: [Layer] = []
        var modifiers: [AudioReactiveModifier] = []

        switch template.category {
        case .cameraTransitions:
            var subject = Layer(name: "Subject", zIndex: 0, kind: subjectKind, timeRange: range)
            subject.effects.append(EffectCatalog.makeInstance(of: .motionTile))

            if template.id.contains("zoom_in") {
                subject.transform.scaleX = AnimatableProperty(baseValue: 1.0, keyframes: [
                    Keyframe(time: .zero, value: 0.45, easingOut: easeOvershoot),
                    Keyframe(time: dur, value: 1.0, easingOut: .linear)
                ])
                subject.transform.scaleY = subject.transform.scaleX
                subject.effects.append(EffectCatalog.makeInstance(of: .directionalRadialBlur))
            } else if template.id.contains("zoom_out") {
                subject.transform.scaleX = AnimatableProperty(baseValue: 1.0, keyframes: [
                    Keyframe(time: .zero, value: 2.35, easingOut: easeSnap),
                    Keyframe(time: dur, value: 1.0, easingOut: .linear)
                ])
                subject.transform.scaleY = subject.transform.scaleX
                subject.effects.append(EffectCatalog.makeInstance(of: .directionalRadialBlur))
            } else if template.id.contains("spin") {
                let spinDir: Double = template.id.contains("ccw") ? -360.0 : 360.0
                subject.transform.rotationZ = AnimatableProperty(baseValue: 0.0, keyframes: [
                    Keyframe(time: .zero, value: spinDir, easingOut: easeOvershoot),
                    Keyframe(time: dur, value: 0.0, easingOut: .linear)
                ])
                subject.effects.append(EffectCatalog.makeInstance(of: .spinSwirlTransition))
            } else if template.id.contains("cube") {
                subject.transform.rotationY = AnimatableProperty(baseValue: 0.0, keyframes: [
                    Keyframe(time: .zero, value: -85.0, easingOut: easeOvershoot),
                    Keyframe(time: dur, value: 0.0, easingOut: .linear)
                ])
                subject.effects.append(EffectCatalog.makeInstance(of: .cube3D))
            } else if template.id.contains("flip") {
                subject.transform.rotationX = AnimatableProperty(baseValue: 0.0, keyframes: [
                    Keyframe(time: .zero, value: 90.0, easingOut: easeOvershoot),
                    Keyframe(time: dur, value: 0.0, easingOut: .linear)
                ])
                subject.effects.append(EffectCatalog.makeInstance(of: .flipPageCurl3D))
            } else {
                let sign: Double = template.id.contains("left") ? -1.4 : 1.4
                subject.transform.positionX = AnimatableProperty(baseValue: 0.0, keyframes: [
                    Keyframe(time: .zero, value: sign, easingOut: easeOvershoot),
                    Keyframe(time: dur, value: 0.0, easingOut: .linear)
                ])
                subject.transform.skewX = AnimatableProperty(baseValue: 0.0, keyframes: [
                    Keyframe(time: .zero, value: sign * 12.0, easingOut: easeSnap),
                    Keyframe(time: dur, value: 0.0, easingOut: .linear)
                ])
            }
            layers.append(subject)

        case .beatDropAMV:
            var subject = Layer(name: "AMV Subject", zIndex: 0, kind: subjectKind, timeRange: range)
            subject.transform.scaleX = AnimatableProperty(baseValue: 1.0, keyframes: [
                Keyframe(time: .zero, value: 1.24, easingOut: easeSnap),
                Keyframe(time: midTime, value: 1.0, easingOut: .cubicBezier(.easeInOut)),
                Keyframe(time: dur, value: 1.05, easingOut: .linear)
            ])
            subject.transform.scaleY = subject.transform.scaleX

            var fxList: [EffectInstance] = [EffectCatalog.makeInstance(of: .cameraShake)]
            if template.id.contains("glitch") {
                fxList.append(EffectCatalog.makeInstance(of: .digitalGlitchDatamosh))
            } else if template.id.contains("prism") {
                fxList.append(EffectCatalog.makeInstance(of: .prismSpectral))
            } else if template.id.contains("echo") {
                fxList.append(EffectCatalog.makeInstance(of: .ghostColorEcho))
            } else if template.id.contains("strobe") {
                fxList.append(EffectCatalog.makeInstance(of: .beatFlashStrobe))
            } else {
                fxList.append(EffectCatalog.makeInstance(of: .rgbSplitChromatic))
            }
            fxList.append(EffectCatalog.makeInstance(of: .dualKawaseGlow))
            subject.effects = fxList
            layers.append(subject)

        case .kinetic3DTitles:
            let bg = Layer(name: "Backdrop", zIndex: 0, kind: subjectKind, timeRange: range)
            let animKind: TextAnimatorKind
            if template.id.contains("typewriter") {
                animKind = .typewriter
            } else if template.id.contains("wave") {
                animKind = .wave
            } else if template.id.contains("bounce") {
                animKind = .bounce
            } else if template.id.contains("rotation") {
                animKind = .rotation
            } else if template.id.contains("blur") {
                animKind = .blur
            } else {
                animKind = .scale
            }

            let arcVal: Double = template.id.contains("arc") ? 0.45 : 0.0
            let spec = TypographySpec(
                text: headlineText,
                fontName: "HelveticaNeue-Bold",
                fontSize: AnimatableProperty(baseValue: 56.0),
                fill: .gradient(GradientSpec(stops: [
                    GradientStop(position: 0.0, color: .white),
                    GradientStop(position: 0.55, color: .neonCyan),
                    GradientStop(position: 1.0, color: .neonMagenta)
                ])),
                outlines: [TextOutlineLayer(color: .black, width: 4.0)],
                dropShadow: TextShadowSpec(color: ColorRGBA(r: 0, g: 0, b: 0, a: 0.8), offset: Vector2D(x: 0, y: 0.02), blurRadius: 10.0),
                extrusionDepth3D: template.id.contains("extrude") ? 6.0 : 3.0,
                arcCurvature: AnimatableProperty(baseValue: arcVal),
                perCharacterAnimators: [
                    TextCharacterAnimator(
                        kind: animKind,
                        progress: AnimatableProperty(baseValue: 0.0, keyframes: [
                            Keyframe(time: .zero, value: 0.0, easingOut: easeSnap),
                            Keyframe(time: dur, value: 1.0, easingOut: .linear)
                        ]),
                        amplitude: 1.0,
                        frequency: 2.2
                    )
                ]
            )
            var titleLayer = Layer(name: "3D Title", zIndex: 1, kind: .text3D(spec), timeRange: range)
            titleLayer.effects.append(EffectCatalog.makeInstance(of: .dualKawaseGlow))
            layers.append(contentsOf: [bg, titleLayer])

        case .aestheticRetro:
            var subject = Layer(name: "Retro Clip", zIndex: 0, kind: subjectKind, timeRange: range)
            if template.id.contains("vhs") {
                subject.effects = [EffectCatalog.makeInstance(of: .vhsAnalogTape), EffectCatalog.makeInstance(of: .filmGrainDust)]
            } else if template.id.contains("crt") {
                subject.effects = [EffectCatalog.makeInstance(of: .crtMonitor), EffectCatalog.makeInstance(of: .vignetteBorder)]
            } else if template.id.contains("thermal") {
                subject.effects = [EffectCatalog.makeInstance(of: .thermalInfrared)]
            } else if template.id.contains("oil") {
                subject.effects = [EffectCatalog.makeInstance(of: .kuwaharaOilPaint), EffectCatalog.makeInstance(of: .vignetteBorder)]
            } else if template.id.contains("cel") {
                subject.effects = [EffectCatalog.makeInstance(of: .cartoonCelShader), EffectCatalog.makeInstance(of: .halftoneComicCrosshatch)]
            } else {
                subject.effects = [EffectCatalog.makeInstance(of: .dualKawaseGlow), EffectCatalog.makeInstance(of: .filmGrainDust), EffectCatalog.makeInstance(of: .vignetteBorder)]
            }
            layers.append(subject)

        case .splitClones:
            var subject = Layer(name: "Clone Layout", zIndex: 0, kind: subjectKind, timeRange: range)
            if template.id.contains("kaleido") {
                subject.effects = [EffectCatalog.makeInstance(of: .kaleidoTunnel), EffectCatalog.makeInstance(of: .dualKawaseGlow)]
            } else if template.id.contains("mirror") {
                subject.effects = [EffectCatalog.makeInstance(of: .mirrorKaleidoscope), EffectCatalog.makeInstance(of: .neonEdgeDetect)]
            } else {
                subject.effects = [EffectCatalog.makeInstance(of: .splitScreenGrid), EffectCatalog.makeInstance(of: .rgbSplitChromatic)]
            }
            layers.append(subject)

        case .audioReactive:
            var subject = Layer(name: "Audio Reactive Subject", zIndex: 0, kind: subjectKind, timeRange: range)
            let glowFX = EffectCatalog.makeInstance(of: .dualKawaseGlow)
            let shakeFX = EffectCatalog.makeInstance(of: .cameraShake)
            subject.effects = [glowFX, shakeFX]
            layers.append(subject)

            let band: FrequencyBand
            if template.id.contains("subbass") {
                band = .subBass
            } else if template.id.contains("treble") {
                band = .highTreble
            } else if template.id.contains("mid") {
                band = .mid
            } else {
                band = .bass
            }

            modifiers.append(AudioReactiveModifier(
                band: band,
                target: .layerTransform(subject.id, .scaleX),
                minOutput: 1.0,
                maxOutput: 1.22,
                attackMs: 10.0,
                releaseMs: 110.0
            ))
            modifiers.append(AudioReactiveModifier(
                band: band,
                target: .layerTransform(subject.id, .scaleY),
                minOutput: 1.0,
                maxOutput: 1.22,
                attackMs: 10.0,
                releaseMs: 110.0
            ))
            modifiers.append(AudioReactiveModifier(
                band: band,
                target: .effectMix(glowFX.id),
                minOutput: 0.15,
                maxOutput: 1.0,
                attackMs: 8.0,
                releaseMs: 140.0
            ))
        }

        let comp = MultiLayerComposition(name: template.name, duration: dur, layers: layers)
        return InstantiatedTemplateResult(templateID: template.id, composition: comp, audioModifiers: modifiers)
    }

    /// Exports any built-in template directly into a scannable `OSQR1:` shareable QR Card PNG.
    public static func exportTemplateAsQRCard(
        templateID: String,
        author: String = "OpenStar Studio",
        headlineText: String = "OPENSTAR"
    ) throws -> RenderedQRCard {
        guard let built = instantiate(templateID: templateID, headlineText: headlineText) else {
            throw OpenStarQRError.corruptPresetPayload("Unknown template ID '\(templateID)'.")
        }
        let preset = OpenStarQRPreset.multiLayer(
            name: built.composition.name,
            author: author,
            composition: built.composition
        )
        return try QRCardRenderer.renderPresetCard(for: preset)
    }

    // MARK: - Deterministic 60-Template Catalog

    private static func buildCatalog() -> [MultiLayerTemplate] {
        var list: [MultiLayerTemplate] = []

        let camSpecs: [(String, String, String)] = [
            ("tpl.cam.zoom_in_punch", "Zoom In Whip Punch", "Elastic zoom-in transition with motion tile & radial blur"),
            ("tpl.cam.zoom_in_elastic", "Elastic Zoom Pop", "Bouncy overshoot zoom-in ideal for beat drops"),
            ("tpl.cam.zoom_out_slam", "Zoom Out Slam", "High-energy pull-back slam with zoom blur"),
            ("tpl.cam.zoom_out_smooth", "Smooth Pull Out", "Silky pull-out zoom transition"),
            ("tpl.cam.spin_cw_360", "360° Spin Whip CW", "Full clockwise 360-degree swirl transition"),
            ("tpl.cam.spin_ccw_360", "360° Spin Whip CCW", "Full counter-clockwise 360-degree swirl transition"),
            ("tpl.cam.cube_turn_right", "3D Cube Turn Right", "Perspective 3D cube turn with motion tile edge fill"),
            ("tpl.cam.cube_turn_left", "3D Cube Turn Left", "Reverse 3D cube perspective rotation"),
            ("tpl.cam.flip_3d_vertical", "3D Page Flip Vertical", "Perspective X-axis 3D page flip"),
            ("tpl.cam.slide_left_skew", "Skew Slide Whip Left", "High-velocity skewed slide whip left"),
            ("tpl.cam.slide_right_skew", "Skew Slide Whip Right", "High-velocity skewed slide whip right")
        ]
        for (id, name, desc) in camSpecs {
            list.append(MultiLayerTemplate(id: id, name: name, category: .cameraTransitions, tags: ["transition", "3d", "whip", "camera"], defaultDurationSeconds: 0.65, summary: desc))
        }

        let amvSpecs: [(String, String, String)] = [
            ("tpl.amv.bass_pump_glow", "Hard Bass Pump + Glow", "Zoom punch with Dual-Kawase bloom and camera shake"),
            ("tpl.amv.glitch_datamosh_drop", "Glitch Datamosh Drop", "Heavy digital glitch hit synced to beat drop"),
            ("tpl.amv.prism_flash_hit", "Spectral Prism Hit", "Chromatic spectral dispersion with beat shake"),
            ("tpl.amv.echo_ghost_slam", "Ghost Echo Slam", "Multi-color ghost trail slam with glow"),
            ("tpl.amv.strobe_flash_drop", "Beat Strobe Flash", "High-contrast beat strobe + camera shake"),
            ("tpl.amv.rgb_split_snap", "RGB Chromatic Snap", "Crisp red/cyan split with zoom recoil"),
            ("tpl.amv.cyber_glitch_overdrive", "Cyber Glitch Overdrive", "Stacked datamosh glitch + neon Kawase glow"),
            ("tpl.amv.velocity_prism_bounce", "Velocity Prism Bounce", "Overshoot zoom + rainbow prism dispersion"),
            ("tpl.amv.heavy_strobe_impact", "Heavy Strobe Impact", "Hard flash strobe impact frame"),
            ("tpl.amv.neon_echo_burst", "Neon Echo Burst", "Trailing color echo burst with bloom")
        ]
        for (id, name, desc) in amvSpecs {
            list.append(MultiLayerTemplate(id: id, name: name, category: .beatDropAMV, tags: ["amv", "beat", "drop", "shake", "edit"], defaultDurationSeconds: 1.0, summary: desc))
        }

        let titleSpecs: [(String, String, String)] = [
            ("tpl.title.extrude_scale_pop", "3D Extruded Pop Title", "Deep 3D extruded gradient text with staggered scale pop"),
            ("tpl.title.arc_wave_neon", "Curved Arc Neon Wave", "Arc-curved glowing headline with continuous wave motion"),
            ("tpl.title.typewriter_cyber", "Cyber Typewriter Reveal", "Character-by-character typewriter intro with glow"),
            ("tpl.title.bounce_extrude_hero", "3D Bouncing Hero Title", "Staggered playful character bounce with 3D extrusion"),
            ("tpl.title.rotation_spin_card", "Kinetic Spin Title Card", "Per-character rotational reveal with neon outline"),
            ("tpl.title.blur_dream_fade", "Dreamy Blur-In Title", "Soft Gaussian blur-to-sharp title reveal"),
            ("tpl.title.arc_bounce_intro", "Curved Arc Bounce", "Arched text path with staggered character bounce"),
            ("tpl.title.extrude_wave_banner", "3D Extruded Wave Banner", "3D extruded banner with rolling sine wave"),
            ("tpl.title.typewriter_arc_badge", "Arched Typewriter Badge", "Curved typewriter stamp reveal"),
            ("tpl.title.scale_glow_outro", "Neon Glow Scale Outro", "Gradient scale reveal with Dual-Kawase bloom")
        ]
        for (id, name, desc) in titleSpecs {
            list.append(MultiLayerTemplate(id: id, name: name, category: .kinetic3DTitles, tags: ["text", "3d", "title", "typography", "kinetic"], defaultDurationSeconds: 2.0, summary: desc))
        }

        let retroSpecs: [(String, String, String)] = [
            ("tpl.retro.vhs_1994", "1994 VHS Camcorder", "Authentic tracking scanlines, chroma bleed & analog grain"),
            ("tpl.retro.vhs_midnight", "Midnight VHS Lo-Fi", "Moody VHS tape look with soft dust specks"),
            ("tpl.retro.crt_arcade", "CRT Arcade Monitor", "Curved phosphor scanlines & vignette border"),
            ("tpl.retro.crt_cyberpunk", "Cyberpunk CRT Scan", "Retro cathode-ray display look"),
            ("tpl.retro.thermal_acid", "Thermal Infrared Acid", "Heat-map infrared false color palette"),
            ("tpl.retro.oil_paint_gallery", "Kuwahara Oil Painting", "Painterly Kuwahara brushstrokes with soft vignette"),
            ("tpl.retro.cel_anime_comic", "Anime Cel + Halftone", "Toon cel-shading paired with comic halftone dots"),
            ("tpl.retro.dream_kawase_film", "Dreamy 35mm Bloom", "Halation Kawase bloom, 35mm film grain & vignette"),
            ("tpl.retro.soft_glow_aesthetic", "Soft Aesthetic Glow", "Pastel glow bloom with organic grain"),
            ("tpl.retro.vintage_cinema_border", "Vintage Cinema Frame", "Filmic bloom, subtle dust & dark vignette")
        ]
        for (id, name, desc) in retroSpecs {
            list.append(MultiLayerTemplate(id: id, name: name, category: .aestheticRetro, tags: ["retro", "vhs", "crt", "film", "aesthetic"], defaultDurationSeconds: 2.5, summary: desc))
        }

        let splitSpecs: [(String, String, String)] = [
            ("tpl.split.grid_2x2_rgb", "2×2 Split Grid + RGB", "Classic Video Star 4-way clone grid with chromatic pop"),
            ("tpl.split.grid_3x3_wall", "3×3 Multi-Clone Wall", "9-cell tiled video wall"),
            ("tpl.split.mirror_neon_edge", "Mirror + Neon Edge", "Symmetrical mirror split with glowing Sobel outlines"),
            ("tpl.split.mirror_quad_cyber", "Quad Mirror Cyber", "4-quadrant kaleidoscope mirror symmetry"),
            ("tpl.split.kaleido_tunnel_hyper", "Hyper Kaleido Tunnel", "Infinite hypnotic kaleidoscope tunnel + bloom"),
            ("tpl.split.kaleido_prism_vortex", "Kaleido Prism Vortex", "Spinning radial kaleidoscope with Kawase glow"),
            ("tpl.split.clone_delayed_beats", "Delayed Clone Grid", "Time-staggered clone tiles"),
            ("tpl.split.mirror_outline_pop", "Neon Mirror Outline", "Symmetrical neon contour reflection"),
            ("tpl.split.kaleido_dream_loop", "Dreamy Kaleido Loop", "Smooth looping kaleidoscope bloom")
        ]
        for (id, name, desc) in splitSpecs {
            list.append(MultiLayerTemplate(id: id, name: name, category: .splitClones, tags: ["split", "clone", "mirror", "kaleidoscope"], defaultDurationSeconds: 2.0, summary: desc))
        }

        let audioSpecs: [(String, String, String)] = [
            ("tpl.audio.bass_scale_glow", "Bass Scale + Glow Pulse", "Live 60–250Hz FFT bass drives layer zoom and Kawase bloom"),
            ("tpl.audio.subbass_earthquake", "Sub-Bass Earthquake", "20–60Hz sub-bass drives heavy scale punch and camera shake"),
            ("tpl.audio.treble_shimmer_glow", "Treble Shimmer Glow", "4–20kHz hi-hats trigger crystalline bloom bursts"),
            ("tpl.audio.mid_vocal_pulse", "Vocal Midrange Pulse", "250Hz–4kHz vocals drive smooth breathing zoom"),
            ("tpl.audio.bass_club_strobe", "Club Bass Visualizer", "Beat-reactive bass bloom & zoom pumping"),
            ("tpl.audio.subbass_amv_hit", "Sub-Bass AMV Punch", "Sub-bass drop-reactive zoom and glow"),
            ("tpl.audio.treble_sparkle_react", "Treble Sparkle Pulse", "High-frequency shimmer modulation"),
            ("tpl.audio.mid_melody_float", "Melody Reactive Float", "Mid-band melody-driven motion and glow"),
            ("tpl.audio.bass_heavy_vibe", "Heavy Bass Vibe", "Punchy bass-linked transform + glow"),
            ("tpl.audio.subbass_neon_wave", "Sub-Bass Neon Wave", "Sub-bass linked scale and neon bloom")
        ]
        for (id, name, desc) in audioSpecs {
            list.append(MultiLayerTemplate(id: id, name: name, category: .audioReactive, tags: ["audio", "fft", "reactive", "bass", "visualizer"], defaultDurationSeconds: 3.0, summary: desc))
        }

        return list
    }
}
