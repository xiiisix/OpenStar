import XCTest
@testable import OpenStarCore

final class ProjectSerializationTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSince1970: 1_733_600_000)

    func testFullHybridProjectRoundTrip() throws {
        var project = OpenStarProject(
            name: "Neon Velocity Edit",
            createdAt: fixedDate,
            updatedAt: fixedDate,
            canvas: CanvasSettings(
                aspectRatio: .portrait9x16,
                resolution: AspectRatioPreset.portrait9x16.resolvedPixelSize(shortEdge: 1080),
                frameRate: .fps120,
                backgroundFill: .blurredMirrorFill(blurRadius: 24.0)
            )
        )

        // Register all 6 asset kinds
        let videoAsset = MediaAsset(
            kind: .video,
            relativePath: "Media/clip_01.mov",
            originalFilename: "clip_01.mov",
            pixelSize: .hd1080Portrait,
            duration: MediaTime(seconds: 12.0),
            frameRate: .fps60,
            createdAt: fixedDate
        )
        let photoAsset = MediaAsset(
            kind: .photo,
            relativePath: "Media/overlay.png",
            originalFilename: "overlay.png",
            pixelSize: .square1080,
            hasAlpha: true,
            createdAt: fixedDate
        )
        let audioAsset = MediaAsset(
            kind: .audio,
            relativePath: "Audio/song.m4a",
            originalFilename: "song.m4a",
            duration: MediaTime(seconds: 45.0),
            createdAt: fixedDate
        )
        let fontAsset = MediaAsset(
            kind: .font,
            relativePath: "Fonts/CustomDisplay.otf",
            originalFilename: "CustomDisplay.otf",
            createdAt: fixedDate
        )
        let lutAsset = MediaAsset(
            kind: .lut3D,
            relativePath: "LUTs/CyberTeal.cube",
            originalFilename: "CyberTeal.cube",
            createdAt: fixedDate
        )
        let bakedAsset = MediaAsset(
            kind: .bakedClip,
            relativePath: "Baked/baked_01.mov",
            originalFilename: "baked_01.mov",
            pixelSize: .hd1080Portrait,
            duration: MediaTime(seconds: 4.0),
            frameRate: .fps120,
            hasAlpha: true,
            createdAt: fixedDate
        )

        for asset in [videoAsset, photoAsset, audioAsset, fontAsset, lutAsset, bakedAsset] {
            project.registerAsset(asset)
        }

        // Build a 16-layer MultiLayerComposition exercising all 8 LayerKinds, parenting, masks, mattes & tracking
        let nullRigID = LayerID()
        let matteSourceID = LayerID()
        let videoLayerID = LayerID()
        let glowID = EffectInstanceID()

        var lutFX = EffectCatalog.makeInstance(of: .lut3DImporter)
        lutFX.parameters["lutAsset"] = AnimatableProperty(baseValue: .lutReference(lutAsset.id))

        let glowFX = EffectInstance(
            id: glowID,
            descriptor: EffectCatalog.descriptor(for: .dualKawaseGlow)
        )

        let nullLayer = Layer(
            id: nullRigID,
            name: "Camera Rig Null",
            zIndex: 0,
            kind: .nullController,
            transform: Transform3D(
                rotationZ: AnimatableProperty(
                    baseValue: 0.0,
                    keyframes: [
                        Keyframe(time: .zero, value: 0.0, easingOut: .cubicBezier(CubicBezierCurve(x1: 0.34, y1: 1.45, x2: 0.64, y2: 1.0))),
                        Keyframe(time: MediaTime(seconds: 2.0), value: 720.0, easingOut: .cubicBezier(.easeOut))
                    ]
                )
            ),
            gyroParallax: GyroParallaxLink(isEnabled: true, xSensitivity: 0.2, ySensitivity: 0.2)
        )

        let matteGeneratorLayer = Layer(
            id: matteSourceID,
            name: "Star Matte",
            zIndex: 1,
            isVisible: false,
            kind: .generator(.shape(kind: .star(points: 5, innerRadiusRatio: 0.45), fillColor: .white, strokeColor: nil, strokeWidth: 0))
        )

        let aiMask = LayerMask(
            name: "AI Person Roto",
            mode: .add,
            kind: .aiRotoscope(AIRotoscopeMaskConfig(
                quality: .accurate,
                choke: AnimatableProperty(baseValue: -0.05),
                feather: AnimatableProperty(baseValue: 0.03),
                neonOutlineEnabled: true
            ))
        )

        let penMask = LayerMask(
            name: "Bezier Pen Mask",
            mode: .subtract,
            kind: .bezierPen(BezierPenMaskConfig(
                path: AnimatableProperty(
                    baseValue: BezierPenPathSnapshot(
                        vertices: [
                            BezierMaskVertex(position: NormalizedPoint(x: 0.2, y: 0.2), outTangent: Vector2D(x: 0.1, y: 0.0)),
                            BezierMaskVertex(position: NormalizedPoint(x: 0.8, y: 0.2)),
                            BezierMaskVertex(position: NormalizedPoint(x: 0.5, y: 0.8))
                        ],
                        isClosed: true
                    )
                )
            ))
        )

        let motionTrack = MotionTrackData(
            name: "Subject Face Track",
            sourceLayerID: videoLayerID,
            samples: [
                MotionTrackSample(time: .zero, position: .center, scale: 1.0, rotationDegrees: 0.0, confidence: 0.99),
                MotionTrackSample(time: MediaTime(seconds: 1.0), position: NormalizedPoint(x: 0.54, y: 0.47), scale: 1.08, rotationDegrees: 4.5, confidence: 0.96)
            ]
        )

        let primaryVideoLayer = Layer(
            id: videoLayerID,
            name: "Main Performer",
            zIndex: 2,
            kind: .video(assetID: videoAsset.id, sourceOffset: MediaTime(seconds: 1.5)),
            parentLayerID: nullRigID,
            blendMode: .chromaKey,
            chromaKey: ChromaKeyConfig(keyColor: .green),
            masks: [aiMask, penMask],
            trackMatte: TrackMatteSpec(mode: .alpha, sourceLayerID: matteSourceID),
            effects: [glowFX, lutFX],
            motionTrackBinding: motionTrack.id
        )

        let photoLayer = Layer(
            name: "PNG Sticker",
            zIndex: 3,
            kind: .photo(assetID: photoAsset.id),
            parentLayerID: nullRigID,
            blendMode: .screen
        )

        let liveCameraLayer = Layer(
            name: "Live Cam PiP",
            zIndex: 4,
            kind: .liveCamera,
            blendMode: .normal
        )

        let textLayer = Layer(
            name: "3D Lyric Title",
            zIndex: 5,
            kind: .text3D(TypographySpec(
                text: "OPENSTAR",
                customFontAssetID: fontAsset.id,
                fill: .gradient(GradientSpec()),
                outlines: [TextOutlineLayer(color: .neonMagenta, width: 6.0)],
                dropShadow: TextShadowSpec(),
                extrusionDepth3D: 12.0,
                perCharacterAnimators: [
                    TextCharacterAnimator(kind: .wave, amplitude: 1.2, frequency: 3.0)
                ]
            )),
            blendMode: .linearDodgeAdd
        )

        let paintLayer = Layer(
            name: "Neon Scribble",
            zIndex: 6,
            kind: .neonPaint(NeonPaintSpec(
                strokes: [
                    PaintStroke(
                        brushStyle: .glowingNeon,
                        color: .white,
                        glowColor: .neonCyan,
                        points: [
                            PaintControlPoint(position: NormalizedPoint(x: 0.1, y: 0.5), pressure: 0.8),
                            PaintControlPoint(position: NormalizedPoint(x: 0.9, y: 0.5), pressure: 1.0, timeOffsetSeconds: 0.25)
                        ],
                        frameIndex: 12
                    )
                ],
                isFrameByFrameScribble: true
            ))
        )

        let adjustmentLayer = Layer(
            name: "Master Grade Adjustment",
            zIndex: 7,
            kind: .adjustment,
            effects: [EffectCatalog.makeInstance(of: .colorGradingSuite)]
        )

        var layers: [Layer] = [
            nullLayer, matteGeneratorLayer, primaryVideoLayer, photoLayer,
            liveCameraLayer, textLayer, paintLayer, adjustmentLayer
        ]
        for z in 8..<16 {
            layers.append(Layer(
                name: "Extra Clone \(z)",
                zIndex: z,
                kind: .generator(.solidColor(.clear)),
                parentLayerID: nullRigID,
                blendMode: .overlay
            ))
        }

        let composition = MultiLayerComposition(
            name: "16-Layer Master Comp",
            duration: MediaTime(seconds: 4.0),
            layers: layers,
            motionTracks: [motionTrack]
        )

        let multiNode = RecipeNode(label: "Multi-Layer Comp", kind: .multiLayerComposite(composition: composition))
        let recipe = BakeRecipe(
            name: "Bake #1",
            createdAt: fixedDate,
            updatedAt: fixedDate,
            outputNodeID: multiNode.id,
            nodes: [multiNode.id: multiNode],
            bakedAssetID: bakedAsset.id,
            bakeState: .fresh,
            sourceDigest: "sha256:demo"
        )
        project.registerRecipe(recipe)

        // Audio Track, DSP effects, Beat Markers, FFT Modifier, and Velocity Clip
        let audioTrackID = AudioTrackID()
        let audioTrack = AudioTrack(
            id: audioTrackID,
            name: "Main Song",
            role: .music,
            clips: [
                AudioClip(
                    name: "Song Cut",
                    assetID: audioAsset.id,
                    sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 4.0)),
                    effects: [
                        AudioEffectInstance(kind: .pitchShifter(semitones: AnimatableProperty(baseValue: 2.0))),
                        AudioEffectInstance(kind: .reverb(wetDryMix: AnimatableProperty(baseValue: 25.0), preset: .plate))
                    ]
                )
            ]
        )

        let clip = TimelineClip(
            name: "Drop Clip",
            sourceAssetID: videoAsset.id,
            bakedAssetID: bakedAsset.id,
            recipeID: recipe.id,
            bakeState: .fresh,
            timelineStart: .zero,
            sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 4.0)),
            directionMode: .forward,
            velocityCurve: VelocityCurve(
                isEnabled: true,
                interpolation: .opticalFlow,
                points: [
                    VelocityControlPoint(time: .zero, speedMultiplier: 0.4),
                    VelocityControlPoint(time: MediaTime(seconds: 1.5), speedMultiplier: 4.5),
                    VelocityControlPoint(time: MediaTime(seconds: 4.0), speedMultiplier: 1.0)
                ]
            ),
            freezeFrame: FreezeFrameSpec(holdSourceTime: MediaTime(seconds: 1.0), holdDuration: MediaTime(seconds: 0.5)),
            transitionOut: ClipTransition(kind: .cubeFlip3D(axis: .horizontal), duration: MediaTime(seconds: 0.4)),
            onionSkinConfig: OnionSkinOverlayConfig(isEnabled: true, reference: .previousClipEnd, opacity: 0.45)
        )

        let fftModifier = AudioReactiveModifier(
            sourceAudioTrackID: audioTrackID,
            band: .bass,
            target: .effectParameter(glowID, parameterID: "intensity"),
            minOutput: 0.8,
            maxOutput: 2.8,
            attackMs: 12.0,
            releaseMs: 110.0
        )

        project.timeline = Timeline(
            clips: [clip],
            audioTracks: [audioTrack],
            beatMarkers: [
                BeatMarker(time: MediaTime(seconds: 0.5), label: "1", source: .transientAuto, strength: 0.92),
                BeatMarker(time: MediaTime(seconds: 1.0), label: "2", source: .manualTap, strength: 1.0)
            ],
            sections: [
                TimelineSection(name: "Chorus Drop", range: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 4.0)))
            ],
            audioModifiers: [fftModifier]
        )

        project.exportSettings = ExportSettings(
            resolutionPreset: .k4,
            frameRate: .fps60,
            codec: .proRes4444Alpha,
            bitrateMbps: 80.0
        )

        project.updatedAt = fixedDate

        let store = ProjectStore()
        let encodedData = try store.encode(project, prettyPrinted: true)
        let decoded = try store.decode(encodedData)
        XCTAssertEqual(decoded, project)
        XCTAssertEqual(decoded.recipes[recipe.id]?.bakeState, .fresh)

        // Atomic save / load round-trip on disk
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileURL = tempDir.appendingPathComponent("test_project.\(ProjectStore.fileExtension)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try store.save(project, to: fileURL)
        let loaded = try store.load(from: fileURL)
        XCTAssertEqual(loaded, project)
    }

    func testUnsupportedSchemaVersionRejected() throws {
        var project = OpenStarProject(createdAt: fixedDate, updatedAt: fixedDate)
        project.schemaVersion = OpenStarSchemaVersion(major: 99, minor: 0, patch: 0)
        let store = ProjectStore()
        let data = try store.encode(project)

        XCTAssertThrowsError(try store.decode(data)) { error in
            XCTAssertEqual(
                error as? OpenStarError,
                .unsupportedSchemaVersion(
                    found: OpenStarSchemaVersion(major: 99, minor: 0, patch: 0),
                    supportedMajor: OpenStarSchemaVersion.current.major
                )
            )
        }
    }

    func testMediaTimeExactRationalComparisonAndHashing() {
        let halfA = MediaTime(value: 1, timescale: 2)
        let halfB = MediaTime(value: 30_000, timescale: 60_000)
        XCTAssertEqual(halfA, halfB)
        XCTAssertEqual(halfA.hashValue, halfB.hashValue)

        let negFast = MediaTime(value: -1, timescale: 2)
        let negSlow = MediaTime(value: -1, timescale: 3)
        XCTAssertLessThan(negFast, negSlow)

        for fps in FrameRate.allCases {
            let oneFrame = MediaTime(frameIndex: 1, frameRate: fps)
            let twoFrames = oneFrame.stepping(frames: 1, at: fps)
            XCTAssertEqual(twoFrames, MediaTime(frameIndex: 2, frameRate: fps))
            XCTAssertEqual(twoFrames.frameIndex(at: fps), 2)
        }
    }
}
