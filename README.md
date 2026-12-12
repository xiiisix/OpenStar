# OpenStar

**OpenStar** is a 100% open-source (MIT License), native iOS video editing and music video creation application written in **Swift 6**, **AVFoundation**, **Metal**, **CoreImage**, **Vision**, **Accelerate/vDSP**, **CoreMotion**, and **SwiftUI/UIKit** — with zero third-party closed-source SDKs.

> **FFmpeg:** The `OpenStarFFmpeg` module bundles open-source **FFmpeg 9.0.3** (LGPL-3.0) via [`akashskypatel/ffmpeg-kit-builders`](https://github.com/akashskypatel/ffmpeg-kit-builders) `v0.11.3-ios` (`bundle-base-ios-universal-small-lgpl.xcframework`) for universal import (MKV/WebM/AVI/FLV/...), `ffprobe` media inspection, audio extraction, reverse, remux, and GIF export. FFmpeg is dynamically linked as `ffmpegkit.framework` under LGPL-3.0 (no GPL codecs).

---

## Hybrid Pipeline Architecture (Clip-Baking + Non-Destructive Recipe DAG)

OpenStar combines Video Star's signature iterative clip-baking workflow with a fully non-destructive JSON recipe graph (`.openstar`):

```text
  [MediaAsset / CameraCapture]
              │
              ▼
   [Trim / Slip / TimeRemap]
              │
       ┌──────┴──────────────────────────┐
       ▼                                 ▼
 [EffectChain (#1-#50 / 2,750+ FX)]  [MultiLayerComposite (≤16 Layers)]
       │                         ├─ Parenting / Null Hierarchy
       │                         ├─ 2.5D/3D Transforms & Gyro Link
       │                         ├─ AI Roto / Bezier Pen / Track Matte
       │                         └─ 26 Blend Modes + Keyers
       └──────┬──────────────────────────┘
              │
              ▼
   ┌─────────────────────┐      Bake ("Create")      ┌──────────────────────────┐
   │  BakeRecipe (DAG)   │ ────────────────────────► │  Baked Proxy Clip (.mov) │
   │  Stored in .openstar│ ◄──────────────────────── │  Retains RecipeID link   │
   └─────────────────────┘   Edit → Re-Effect /      └──────────────────────────┘
                             Re-Edit Multi-Layer /              │
                             Replace Content ("Hot-Swap")       ▼
                                                      Recursive Stacking (∞)
```

Every baked clip on the timeline points to its immutable/versioned `BakeRecipe` (`RecipeID`) and `BakeState` (`.unbaked`, `.fresh`, `.stale`).
- **Edit → Re-Effect / Re-Edit Multi-Layer** walks `BakeRecipe` to extract the editable `EffectChain` or `MultiLayerComposition` with all keyframes, Bezier graphs, masks, and shaders intact.
- **Replace Content ("Hot-Swap")** swaps `oldAssetID → newAssetID` across DAG nodes and Multi-Layer entries while keeping all animation curves, masks, effects, and beat sync intact, marking affected downstream recipes `.stale` for one-tap re-bake.

---

## Repository & Swift Package Hierarchy (Phases 1–8)

```text
OpenStar/
├── LICENSE                                  # MIT License
├── .gitignore
├── Package.swift                          # Swift 6 Package Manager manifest (.iOS 17+)
├── project.yml                              # XcodeGen project specification
├── README.md
├── App/
│   ├── Info.plist                           # ProMotion 120fps, permissions, .openstar UTI
│   └── OpenStarApp.swift                    # App bootstrap (expanded to full workspace in Phase 8)
├── Sources/
│   ├── OpenStarCore/                        # [Phase 1] Pure Swift 6 domain models, DAG, 39 effect specs
│   │   ├── OpenStarCore.swift               # Schema version & OpenStarError
│   │   ├── Common/
│   │   │   ├── Identifiers.swift            # Phantom-typed EntityID<Tag> UUID wrappers
│   │   │   ├── MediaTime.swift              # Overflow-safe 60,000-tick MediaTime, FrameRate, CMTime bridge
│   │   │   └── GeometryTypes.swift          # Aspect ratios, PixelSize, ColorRGBA, GradientSpec, CropInsets
│   │   ├── Keyframes/
│   │   │   ├── Keyframe.swift               # CubicBezierCurve (overshoot -0.5..+1.5), invert/mirror, EasingKind
│   │   │   ├── AnimatableProperty.swift     # Generic sorted keyframe track & PropertyTargetPath
│   │   │   └── GraphPresetLibrary.swift     # 19 built-in graphs + GraphClipboardOps
│   │   ├── Effects/
│   │   │   ├── EffectParameter.swift        # Typed uniforms (Float, Int, Bool, Color, Point2D, Enum, LUT)
│   │   │   ├── OpenStarEffect.swift         # OpenStarEffectDescriptor protocol, EffectInstance, LiquifyMesh
│   │   │   ├── EffectCatalog.swift          # Catalog of all 50 atomic GPU shaders (#1–#50)
│   │   │   └── MegaEffectLibrary.swift      # 2,750+ named, searchable effects across 23 categories
│   │   ├── Masking/
│   │   │   ├── MaskSpec.swift               # AI Rotoscope, Shape/Wipe masks, Cubic Bezier Pen path
│   │   │   ├── TrackMatteSpec.swift         # Alpha / Inverted Alpha / Luma / Inverted Luma mattes
│   │   │   └── MotionTrackData.swift        # 2D Point / Object tracking keyframes
│   │   ├── Layers/
│   │   │   ├── BlendMode.swift              # 24 Metal blend modes + Chroma Key & Luma Key
│   │   │   ├── Transform3D.swift            # 2.5D/3D transforms (-3600°..+3600°) & GyroParallaxLink
│   │   │   ├── GeneratorSpec.swift          # Solid, Gradient, Shape, Fractal Noise
│   │   │   ├── TypographySpec.swift         # 3D Text, custom fonts, arc path, per-char animators
│   │   │   ├── NeonPaintSpec.swift          # Metal Neon & frame-by-frame scribble strokes
│   │   │   ├── Layer.swift                  # All 8 layer types + parenting + masks + effects
│   │   │   └── MultiLayerComposition.swift  # Up to 16+ layers, camera FOV, cycle/ancestry helpers
│   │   ├── Audio/
│   │   │   ├── AudioTrack.swift             # Multi-track clips, voiceover, mixer & limiter
│   │   │   ├── AudioEffect.swift            # Pitch, tempo, reverb, echo, bass boost, radio, vocoder
│   │   │   ├── BeatMarker.swift             # Auto-transient & manual tap beat markers
│   │   │   └── AudioReactiveModifier.swift  # Sub-Bass / Bass / Mid / Treble FFT parameter linker
│   │   ├── Timeline/
│   │   │   ├── VelocityCurve.swift          # 0.0x-8.0x curve + Nearest / FrameBlend / OpticalFlow
│   │   │   ├── ClipTransition.swift         # Dissolve, Dip, Wipe, Slide, Zoom/Spin Whip, 3D Cube, Flash
│   │   │   ├── TimelineClip.swift           # Direction, freeze frame, onion-skin, bake state
│   │   │   └── TimelineTrack.swift          # Timeline container, sections & beat-snap state
│   │   ├── DAG/
│   │   │   ├── RecipeNode.swift             # 11 DAG node kinds & BakeState
│   │   │   ├── RecipeDAG.swift              # BakeRecipe graph container
│   │   │   └── DAGValidator.swift           # Cycle check, topo-sort, Re-Effect unbake, Hot-Swap
│   │   └── Project/
│   │       ├── MediaAsset.swift             # Asset registry (video, photo, audio, font, LUT, baked)
│   │       ├── OpenStarProject.swift        # Canvas, camera capture, export settings, root project
│   │       └── ProjectStore.swift           # Atomic .openstar JSON encoder/decoder & migration hook
│   ├── OpenStarQR/                          # [Phase 1] LZFSE + CoreImage QR Preset Engine
│   │   ├── OpenStarQR.swift                 # OSQR1 prefix, limits & errors
│   │   ├── LZFSECodec.swift                 # Compression.COMPRESSION_LZFSE framing + IEEE CRC32
│   │   ├── QRPayloadModels.swift            # Multi-Layer, Effect Chain, Graph, Velocity & Text payloads
│   │   ├── QRCodeCodec.swift                # Compact JSON <-> LZFSE <-> Base64 <-> OSQR1 codec
│   │   ├── QRCardRenderer.swift             # CIQRCodeGenerator + high-DPI CoreGraphics preset card PNG
│   │   └── QRCodeScanner.swift              # Photo CIDetector QR importer + iOS live camera scanner
│   ├── OpenStarMetal/                       # [Phase 2] AVVideoCompositing, MTKView & 26 blend modes
│   │   ├── OpenStarMetal.swift              # MetalDeviceContext, EffectRenderHook, OpenStarMetalError
│   │   ├── Core/
│   │   │   ├── MetalUniformStructs.swift    # 16-byte aligned Swift <-> MSL uniform structs
│   │   │   ├── ShaderLibraryLoader.swift    # default.metallib + Bundle.module source fallback
│   │   │   ├── MetalTextureCache.swift      # Zero-copy CVMetalTextureCache + NV12 bindings
│   │   │   └── PropertyEvaluator.swift      # EasingEvaluator & AnimatableProperty interpolation
│   │   ├── Math/
│   │   │   ├── TransformMath3D.swift        # 2.5D/3D perspective, movable anchor & parent inheritance
│   │   │   └── GyroParallaxController.swift # Pure gyro solver + 120Hz CMMotionManager link
│   │   ├── Compositor/
│   │   │   ├── MetalCompositorEngine.swift  # Multi-layer GPU compositor & scratch texture pool
│   │   │   └── OpenStarVideoCompositor.swift# AVVideoCompositing + custom instruction
│   │   ├── Canvas/
│   │   │   ├── CanvasGestureEngine.swift    # Simultaneous pinch/twist/pan + haptic snap detents
│   │   │   └── MetalCanvasView.swift        # 120fps ProMotion MTKView + SwiftUI representable
│   │   └── Shaders/
│   │       ├── OpenStarMetalTypes.h         # Shared uniform structs & Chroma/Luma key helpers
│   │       ├── BackgroundAndGenerators.metal# Background fills, SDF/FBM generators & NV12->BGRA
│   │       ├── BlendModes.metal             # All 24 W3C blend modes + Dissolve + Keyers
│   │       └── LayerCompositor.metal        # 3D perspective quad projection & crop/key fragment
│   ├── OpenStarShaders/                     # [Phase 3–4] 50 Atomic .metal Shaders (#1–#50), .cube LUTs & 2,750+ Presets
│   │   ├── OpenStarShaders.swift            # EffectShaderLibraryLoader & OpenStarEffectPipeline (EffectRenderHook)
│   │   ├── Core/
│   │   │   ├── EffectParameterEvaluator.swift # Keyframe evaluation for typed EffectParameterValue uniforms
│   │   │   ├── EffectUniformStructsPart1.swift# 16-byte aligned Swift <-> MSL uniform structs (#1-#19)
│   │   │   ├── EffectUniformStructsPart2.swift# 16-byte aligned Swift <-> MSL uniform structs (#20-#39)
│   │   │   ├── EffectUniformStructsPart3.swift# 16-byte aligned Swift <-> MSL uniform structs (#40-#50)
│   │   │   ├── CubeLUTParser.swift          # .cube 3D LUT parser & MTLTextureType.type3D cache
│   │   │   ├── PerspectiveHomography.swift  # 8-DOF planar homography solver for Corner Pin (#16)
│   │   │   ├── LiquifyMeshController.swift  # Interactive smudge/restore mesh + rg32Float upload (#17)
│   │   │   └── TemporalFrameHistoryRing.swift# 32-slice MTLTexture array ring for temporal FX (#8-#10)
│   │   └── Shaders/
│   │       ├── OpenStarShadersTypes.h       # Shared structs (#1-#19), Simplex 3D noise & ring helpers
│   │       ├── OpenStarShadersTypesPart2.h  # Shared structs (#20-#39), HSV & 3x5 OSD helpers
│   │       ├── OpenStarShadersTypesPart3.h  # Shared structs (#40-#50) for Painterly, Optical & Atmosphere
│   │       ├── MotionTileShakeShaders.metal # Effects #1-#5 (Tile, Shake, Twitch, Motion/Zoom Blur, Spin)
│   │       ├── GeometryAndTemporalShaders.metal# Effects #6-#10 (3D Cube, Page Curl, Split Grid, Echo, Slit-Scan)
│   │       ├── WarpsAndOpticalShaders.metal # Effects #11-#19 (Wave, Ripple, Turbulent, Pinch/Twirl, Fisheye, Pin, Liquify, Kaleidoscope, Spherize)
│   │       ├── GlowLightColorShaders.metal  # Effects #20-#30 + Dual-Kawase blur pyramid & 3D LUT lookup
│   │       ├── GlitchRetroStylizeShaders.metal# Effects #31-#39 (VHS, CRT, Glitch, Mosaic, Halftone, Sobel Neon, Film, Vignette, Compute Sparkle)
│   │       └── ArtAndAtmosphereShaders.metal# Effects #40-#50 (Kuwahara, Thermal, Sketch, Emboss, Tilt-Shift, Bokeh, Kaleido Tunnel, Laser, Rain, Cel, Ghost Echo)
│   ├── OpenStarMotion/                      # [Phase 5] Newton-Raphson Bezier solver, Velocity Optical Flow & 9 Transitions
│   │   ├── OpenStarMotion.swift             # MotionShaderLibraryLoader & OpenStarMotionError
│   │   ├── Core/
│   │   │   └── MotionUniformStructs.swift   # 16-byte aligned Swift <-> MSL structs (FrameBlend, OpticalFlow, Transitions)
│   │   ├── Bezier/
│   │   │   ├── CubicBezierSolver.swift      # Hybrid Newton-Raphson + bisection solver, slope & least-squares fitter
│   │   │   ├── GraphEditorSession.swift     # Interactive handle drag, snap, invert/mirror, clipboard & undo/redo
│   │   │   └── KeyframeTrackOps.swift       # Magnetic beat snapping, -1f/+1f stepper, reverse/scale & track eval
│   │   ├── Velocity/
│   │   │   ├── VelocityTimeMapper.swift     # 4-pt Gauss-Legendre velocity integrator & audio time-remap segments
│   │   │   └── OpticalFlowInterpolator.swift# Bidirectional VNGenerateOpticalFlowRequest + Metal warp & LRU cache
│   │   ├── Timeline/
│   │   │   └── TimelineEditEngine.swift     # Split, Beat Auto-Split, Trim/Slip/Slide, Merge, Reverse/PingPong, Freeze
│   │   ├── Transitions/
│   │   │   └── MetalTransitionRenderer.swift# GPU encoder for all 9 TransitionKind clip transitions
│   │   └── Shaders/
│   │       ├── OpenStarMotionTypes.h        # Shared structs & mirrored UV helpers for Phase 5 kernels
│   │       └── OpticalFlowAndTransitions.metal# 9 transitions fragment shader + bidirectional optical flow kernels
│   ├── OpenStarVision/                      # [Phase 6] Vision AI roto, Bezier Pen mask, Track Mattes & Object Tracker
│   │   ├── OpenStarVision.swift             # VisionShaderLibraryLoader & OpenStarVisionError
│   │   ├── Core/
│   │   │   └── VisionUniformStructs.swift   # 16-byte aligned Swift <-> MSL uniform structs (Shapes, Refine, Combine, Matte)
│   │   ├── Rotoscope/
│   │   │   └── AIRotoscopeSegmenter.swift   # VNGeneratePersonSegmentationRequest + LRU mask cache & empty-person fallback
│   │   ├── Masking/
│   │   │   ├── BezierPenMaskEngine.swift    # Arc-length resampled path morpher, Pen editor session & CG rasterizer
│   │   │   └── MetalMaskPipeline.swift      # MaskAndMatteRenderHook: AI Roto, Shape SDFs, Bezier Pen & Track Mattes
│   │   ├── Tracking/
│   │   │   └── PlanarObjectTracker.swift    # Vision coordinate bridge, VNTrackObjectRequest session & transform baker
│   │   └── Shaders/
│   │       ├── OpenStarVisionTypes.h        # Shared uniform structs for Phase 6 mask & matte kernels
│   │       └── VisionMaskAndMatteShaders.metal# 8 SDF shapes, choke/feather/neon outline, Boolean combine & Track Mattes
│   ├── OpenStarAudio/                       # [Phase 7] vDSP waveform/beat detection, 4-band FFT, mixer DSP, 3D Text & Neon Paint
│   │   ├── OpenStarAudio.swift              # OverlayLayerRenderer (OverlayLayerRenderHook) & OpenStarAudioError
│   │   ├── Waveform/
│   │   │   └── AudioWaveformAnalyzer.swift  # Accelerate/vDSP RMS/peak waveform bins & spectral-flux BPM beat detection
│   │   ├── FFT/
│   │   │   └── FFTAudioReactiveEngine.swift # 4-band FFT spectrum & attack/release envelope modulator
│   │   ├── Mixer/
│   │   │   └── MultiTrackAudioMixerEngine.swift # Multi-track stereo mixer, 7 AudioEffectKind DSPs, limiter & atomic WAV export
│   │   └── Graphics/
│   │       ├── Typography3DRenderer.swift   # CoreText/CoreGraphics 3D extrusion, arc paths & 6 per-char animators -> Metal
│   │       └── NeonPaintRenderer.swift      # Pressure-sensitive neon/calligraphic/dashed strokes & frame scribbles -> Metal
│   └── OpenStarStudio/                      # [Phase 8–12 Backend] Render stack, playback, choreography, 60+ templates, batch export & store
│       ├── OpenStarStudio.swift             # OpenStarRenderStack (Metal/Shaders/Motion/Vision/Audio/FFmpeg + memory purge)
│       ├── Choreography/
│       │   └── BeatAutoEditEngine.swift     # Beat-synced Velocity curves (5 archetypes), AMV keyframe/FX hits & beat montage builder
│       ├── Templates/
│       │   └── MultiLayerTemplateLibrary.swift # 60+ GPU-ready Multi-Layer, 3D Transition, Kinetic Title & Audio-Reactive QR templates
│       ├── Export/
│       │   ├── OpenStarVideoExporter.swift  # Hardware AVAssetWriter (H.264/HEVC/ProRes 4444) + FFmpeg audio mux & GIF export
│       │   ├── TimelineCompositionExporter.swift # Full multi-clip Timeline GPU renderer (transitions, inline FX, velocity & audio mix)
│       │   └── BatchExportQueue.swift       # Multi-aspect / multi-format batch export (9:16 + 1:1 + 16:9 + GIF)
│       ├── Playback/
│       │   ├── VideoFrameSourceCache.swift  # Thread-safe LRU AVAssetImageGenerator/CGImageSource -> Metal .private texture cache
│       │   ├── ThumbnailStripGenerator.swift# Cached timeline filmstrip thumbnails & live GPU Projects Hub cover poster renderer
│       │   └── StudioPlaybackEngine.swift   # 120fps ProMotion CADisplayLink clock, AVAudioEngine preview sync & loop ranges
│       ├── Baking/
│       │   ├── HybridClipBaker.swift        # Bake/Unbake Multi-Layer/Effects, Hot-Swap DAG invalidation & universal FFmpeg import
│       │   └── ClipMediaProcessor.swift     # FFmpeg audio separation, reversed proxy baking & GPU velocity slow-mo baking
│       ├── Capture/
│       │   ├── LiveCameraCaptureEngine.swift# Multi-lens AVCaptureSession, live Metal FX preview, stop-motion & OSQR1 scanner
│       │   └── VoiceoverRecorderEngine.swift# AVAudioEngine mic capture, vDSP VU metering, WAV writer & .voiceover track attach
│       ├── Storage/
│       │   ├── ProjectPackageManager.swift  # .openstar bundle CRUD, orphan pruning, DAG audit & iOS Photos Library export bridge
│       │   ├── AutosaveRecoveryManager.swift# Debounced crash-safe atomic .autosave.openstar recovery manager
│       │   ├── CustomAssetImporter.swift    # Custom .cube 3D LUT -> GPU cache & CoreText .ttf/.otf font asset importer
│       │   └── PortableBundleArchiver.swift # Self-contained SHA-256 verified .openstarpack AirDrop/share bundle exporter & importer
│       ├── Vision/
│       │   └── MaskAndTrackingCoordinator.swift # AI Rotoscope, Shape/Pen masks, Track Mattes & MotionTrackBaker studio bridge
│       └── Workspace/
│           ├── StudioClipboard.swift        # Power clipboard (curves, FX chains, transforms, masks, styles) with fresh ID cloning
│           └── EditorWorkspaceStore.swift   # @MainActor @Observable store (40-deep Undo/Redo, Hot-Swap, Re-Bake, QR, timeline export)
└── Tests/
    ├── OpenStarCoreTests/
    ├── OpenStarQRTests/
    ├── OpenStarMetalTests/
    ├── OpenStarShadersTests/
    ├── OpenStarMotionTests/
    ├── OpenStarVisionTests/
    ├── OpenStarFFmpegTests/
    ├── OpenStarAudioTests/
    └── OpenStarStudioTests/
```

---

## Phased Build Status

- [x] **Phase 1:** Repository Architecture, `.openstar` Hybrid Data Models & QR Code Engine
- [x] **Phase 2:** Zero-Copy Metal Compositor, 2.5D/3D Transforms, Gestures & Blend Modes
- [x] **Phase 3:** Shader Library Part 1 (Effects #1–#19)
- [x] **Phase 4:** Shader Library Part 2 & 3 (50 Atomic Metal Shaders, `.cube` 3D LUT Parser & 2,738 `MegaEffectLibrary` Presets)
- [x] **Phase 5:** Cubic-Bezier Keyframe Graph Engine & Velocity Optical-Flow Time-Remapper
- [x] **Phase 6:** Vision AI Rotoscoping, Bezier Pen Masking, Track Mattes & Planar Object Tracker
- [x] **Phase 7:** `vDSP` Audio Waveform, Beat Detection, Audio Effects Mixer, 4-Band FFT Beat Linker, 3D Text Animator & Neon Paint
- [x] **Phase 8 (Backend Engines):** Unified `OpenStarRenderStack`, Hardware `AVAssetWriter` + FFmpeg Audio/GIF Export, Hybrid Clip-Baking/Hot-Swap, Live FX/Stop-Motion Camera & `@Observable` `EditorWorkspaceStore`
- [x] **Phase 9 (Timeline Mastering, Playback Cache & Hardening):** Full Multi-Clip `TimelineCompositionExporter` (transitions + inline FX + multi-track audio mixdown), `VideoFrameSourceCache` LRU GPU decoder, one-tap `reBakeStaleClips()`, memory-warning cache purging & 1024×1024 `AppIcon` asset catalog
- [x] **Phase 10 (Live 120fps Playback, Voiceover, Project Packages & Masking Coordinator):** `StudioPlaybackEngine` (`CADisplayLink` ProMotion + `AVAudioEngine` preview), `VoiceoverRecorderEngine` (`vDSP` VU metering + WAV track attach), `ProjectPackageManager` (bundle CRUD, orphan pruning, DAG audit, iOS Photos Library export), `MaskAndTrackingCoordinator` & full-hook `OpenStarMetalCanvasView`
- [x] **Phase 11 (Studio Power Tools & Crash Recovery):** `AutosaveRecoveryManager` (crash-safe atomic recovery), `CustomAssetImporter` (`.cube` 3D LUT GPU upload + `.ttf`/`.otf` CoreText fonts), `ClipMediaProcessor` (FFmpeg audio extraction, reversed clip proxy & GPU velocity slow-mo baking), `StudioClipboard` (fresh-ID cloning), Beat Auto-Split & Clip Merge
- [x] **Phase 12 (Beat Auto-Edit Choreography, 60+ QR Templates, Thumbnails, Batch Export & Portable Bundles):** `BeatAutoEditEngine` (velocity curves, AMV choreography, beat montage), `MultiLayerTemplateLibrary` (60 GPU-ready QR templates), `ThumbnailStripGenerator` (filmstrip + live GPU posters), `BatchExportQueue` (multi-aspect social batch + GIF) & SHA-256 verified `.openstarpack` `PortableBundleArchiver`
- [x] **Phase 13 (`OpenStarUI` Full Video Star Interface + Native Metal/FFmpeg/QR/Vision Bridge):** Integrated the full portrait Video Star UI (`OpenStarEditorView`) with all bundled recorded assets, wired directly to OpenStar's native Metal GPU (`2,738` effects / `50` atomic shaders), `VNGeneratePersonSegmentationRequest` AI masking, `OSQR1` QR Card export/scan, 60+ templates, and automatic FFmpeg 9.0.3 `.mp4` conversion on export!

---

## `OSQR1` Binary Framing Specification

QR presets serialize to compact deterministic JSON (`sortedKeys`, `withoutEscapingSlashes`), compress via Apple's native `COMPRESSION_LZFSE`, wrap in a 14-byte integrity header, Base64-encode, and prefix with `OSQR1:`:

| Offset | Size | Field | Description |
| --- | --- | --- | --- |
| `0` | 4 B | Magic | ASCII `"OSQR"` (`0x4F 0x53 0x51 0x52`) |
| `4` | 1 B | Version | `0x01` |
| `5` | 1 B | Flags | Bit `0`: `1` = LZFSE compressed, `0` = raw JSON |
| `6` | 4 B | Uncompressed Size | Big-endian `UInt32` (capped at `1,048,576` B on decode) |
| `10` | 4 B | CRC-32 | Big-endian IEEE 802.3 CRC-32 of uncompressed JSON bytes |
| `14` | `N` B | Payload | LZFSE stream (or raw JSON if compression does not shrink) |

---

## Building & Testing (iOS 17+ / Xcode 16+)

```bash
# Generate the iOS Xcode project using XcodeGen
xcodegen generate
open OpenStar.xcodeproj

# Run Swift 6 package unit tests against iOS Simulator
xcodebuild test -scheme OpenStar-Package -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

## License

OpenStar is released under the [MIT License](LICENSE).
