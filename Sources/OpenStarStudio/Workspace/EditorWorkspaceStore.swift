import Foundation
import Observation
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarMotion
import OpenStarQR
import OpenStarShaders
import OpenStarVision

/// UI-agnostic, `@MainActor @Observable` central workspace controller powering all OpenStar
/// editing workflows (Projects, Timeline, Multi-Layer, 2,738 FX Library, Bezier Graph Editor,
/// AI Rotoscope / Pen Mask, 3D Text / Neon Paint, Audio FFT, OSQR1 QR Cards, Hybrid Baking,
/// and Export). Any SwiftUI view hierarchy binds directly to this store.
@MainActor
@Observable
public final class EditorWorkspaceStore {
    public static let maxUndoDepth: Int = 40

    // MARK: - Observable State

    public var project: OpenStarProject
    public var projectDirectory: URL
    public var activeComposition: MultiLayerComposition
    public var selectedClipID: ClipID?
    public var selectedLayerID: LayerID?
    public var playheadTime: MediaTime = .zero
    public var isPlaying: Bool = false

    public var graphSession: GraphEditorSession = GraphEditorSession()
    public var gestureEngine: CanvasGestureEngine = CanvasGestureEngine()
    public var clipboard: StudioClipboard = StudioClipboard()
    public var activeSnapGuides: [SnapGuideLine] = []

    public var isBaking: Bool = false
    public var bakeProgress: Double = 0.0
    public var isExporting: Bool = false
    public var exportProgress: Double = 0.0
    public var lastStatusMessage: String?

    public private(set) var cachedWaveforms: [AssetID: WaveformSummary] = [:]
    public private(set) var masterFFTTrack: FFTAnalysisTrack?

    // MARK: - Non-Observed Services & History

    @ObservationIgnored public let renderStack: OpenStarRenderStack
    @ObservationIgnored public let exporter: OpenStarVideoExporter
    @ObservationIgnored public let batchExporter: BatchExportQueue
    @ObservationIgnored public let timelineExporter: TimelineCompositionExporter
    @ObservationIgnored public let videoFrameCache: VideoFrameSourceCache
    @ObservationIgnored public let thumbnailGenerator: ThumbnailStripGenerator
    @ObservationIgnored public let playbackEngine: StudioPlaybackEngine
    @ObservationIgnored public let voiceoverRecorder: VoiceoverRecorderEngine
    @ObservationIgnored public let packageManager: ProjectPackageManager
    @ObservationIgnored public let bundleArchiver: PortableBundleArchiver
    @ObservationIgnored public let autosaveManager: AutosaveRecoveryManager
    @ObservationIgnored public let customAssetImporter: CustomAssetImporter
    @ObservationIgnored public let clipProcessor: ClipMediaProcessor
    @ObservationIgnored public let maskCoordinator: MaskAndTrackingCoordinator
    @ObservationIgnored public let baker: HybridClipBaker
    @ObservationIgnored public let projectStore: ProjectStore = ProjectStore()

    @ObservationIgnored private var undoStack: [WorkspaceSnapshot] = []
    @ObservationIgnored private var redoStack: [WorkspaceSnapshot] = []

    private struct WorkspaceSnapshot: Sendable {
        let project: OpenStarProject
        let composition: MultiLayerComposition
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public init(
        project: OpenStarProject = OpenStarProject(name: "Untitled OpenStar"),
        projectDirectory: URL? = nil,
        renderStack: OpenStarRenderStack
    ) {
        self.project = project
        self.projectDirectory = projectDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarProject_\(project.id.rawValue.uuidString)", isDirectory: true)
        self.renderStack = renderStack
        self.exporter = OpenStarVideoExporter(renderStack: renderStack)
        self.batchExporter = BatchExportQueue(exporter: self.exporter)
        self.timelineExporter = TimelineCompositionExporter(renderStack: renderStack)
        self.videoFrameCache = VideoFrameSourceCache(deviceContext: renderStack.deviceContext)
        self.thumbnailGenerator = ThumbnailStripGenerator(renderStack: renderStack)
        self.playbackEngine = StudioPlaybackEngine(renderStack: renderStack)
        self.voiceoverRecorder = VoiceoverRecorderEngine()
        self.packageManager = ProjectPackageManager()
        self.bundleArchiver = PortableBundleArchiver()
        self.autosaveManager = AutosaveRecoveryManager()
        self.customAssetImporter = CustomAssetImporter(renderStack: renderStack)
        self.clipProcessor = ClipMediaProcessor(renderStack: renderStack, frameCache: self.videoFrameCache)
        self.maskCoordinator = MaskAndTrackingCoordinator(renderStack: renderStack)
        self.baker = HybridClipBaker(exporter: self.exporter)
        self.activeComposition = MultiLayerComposition(
            name: "Multi-Layer 1",
            duration: MediaTime(seconds: 4.0),
            layers: [
                Layer(
                    name: "Background",
                    zIndex: 0,
                    kind: .generator(.gradient(GradientSpec()))
                )
            ]
        )
        self.selectedLayerID = self.activeComposition.layers.first?.id
        self.selectedClipID = project.timeline.clips.first?.id
    }

    // MARK: - Undo / Redo & Persistence

    private func recordUndoPoint() {
        undoStack.append(WorkspaceSnapshot(project: project, composition: activeComposition))
        if undoStack.count > Self.maxUndoDepth {
            undoStack.removeFirst(undoStack.count - Self.maxUndoDepth)
        }
        redoStack.removeAll()
    }

    @discardableResult
    public func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(WorkspaceSnapshot(project: project, composition: activeComposition))
        project = previous.project
        activeComposition = previous.composition
        lastStatusMessage = "Undid edit"
        return true
    }

    @discardableResult
    public func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(WorkspaceSnapshot(project: project, composition: activeComposition))
        project = next.project
        activeComposition = next.composition
        lastStatusMessage = "Redid edit"
        return true
    }

    public func saveProject(to fileURL: URL? = nil) throws -> URL {
        let url = fileURL ?? projectDirectory.appendingPathComponent("project.\(ProjectStore.fileExtension)")
        try projectStore.save(project, to: url)
        autosaveManager.clearAutosave(in: url.deletingLastPathComponent())
        lastStatusMessage = "Saved \(project.name)"
        return url
    }

    public func loadProject(from fileURL: URL) throws {
        recordUndoPoint()
        project = try projectStore.load(from: fileURL)
        projectDirectory = fileURL.deletingLastPathComponent()
        selectedClipID = project.timeline.clips.first?.id
        lastStatusMessage = "Loaded \(project.name)"
    }

    // MARK: - Transport & Timeline Operations

    public func stepFrame(delta: Int64) {
        let next = playheadTime.stepping(frames: delta, at: project.canvas.frameRate)
        playheadTime = next < .zero ? .zero : next
    }

    public func tapBeatMarker(label: String? = nil) {
        recordUndoPoint()
        let count = project.timeline.beatMarkers.count + 1
        let marker = BeatMarker(
            time: playheadTime,
            label: label ?? "\(count)",
            source: .manualTap,
            strength: 1.0
        )
        project.timeline.beatMarkers.append(marker)
        project.timeline.beatMarkers.sort { $0.time < $1.time }
        lastStatusMessage = "Added beat marker at \(String(format: "%.2fs", playheadTime.seconds))"
    }

    public func autoDetectBeats(from samples: [Float], sampleRate: Double) throws -> BeatDetectionResult {
        recordUndoPoint()
        let detection = try AudioWaveformAnalyzer.detectBeatMarkers(samples: samples, sampleRate: sampleRate)
        project.timeline.beatMarkers = detection.markers
        masterFFTTrack = try FFTAudioReactiveEngine.analyzeTrack(samples: samples, sampleRate: sampleRate)
        lastStatusMessage = "Detected \(detection.markers.count) beats"
        return detection
    }

    @discardableResult
    public func splitSelectedClipAtPlayhead() throws -> (left: TimelineClip, right: TimelineClip) {
        guard let clipID = selectedClipID else {
            throw OpenStarMotionError.invalidClipEdit("No clip is selected to split.")
        }
        recordUndoPoint()
        let split = try renderStack.timelineEngine.splitClip(
            in: &project.timeline,
            clipID: clipID,
            at: playheadTime,
            frameRate: project.canvas.frameRate
        )
        selectedClipID = split.right.id
        lastStatusMessage = "Split clip at \(String(format: "%.2fs", playheadTime.seconds))"
        return split
    }

    // MARK: - Multi-Layer & Direct Canvas Gestures

    @discardableResult
    public func addLayer(name: String, kind: LayerKind, blendMode: BlendMode = .normal) -> Layer {
        recordUndoPoint()
        let nextZ = (activeComposition.layers.map(\.zIndex).max() ?? -1) + 1
        let layer = Layer(
            name: name,
            zIndex: nextZ,
            kind: kind,
            timeRange: MediaTimeRange(start: .zero, duration: activeComposition.duration),
            blendMode: blendMode
        )
        activeComposition.layers.append(layer)
        selectedLayerID = layer.id
        lastStatusMessage = "Added layer '\(name)'"
        return layer
    }

    public func setBlendMode(_ mode: BlendMode, for layerID: LayerID) {
        guard let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) else { return }
        recordUndoPoint()
        activeComposition.layers[idx].blendMode = mode
    }

    public func toggleLayerVisibility(_ layerID: LayerID) {
        guard let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) else { return }
        recordUndoPoint()
        activeComposition.layers[idx].isVisible.toggle()
    }

    public func applyCanvasGesture(
        translationNormalized: Vector2D,
        scaleFactor: Double = 1.0,
        rotationDeltaDegrees: Double = 0.0
    ) -> CanvasGestureUpdate? {
        guard let layerID = selectedLayerID,
              let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) else {
            return nil
        }
        let update = gestureEngine.updateSimultaneousGesture(
            translationNormalized: translationNormalized,
            scaleFactor: scaleFactor,
            rotationDeltaDegrees: rotationDeltaDegrees
        )
        activeSnapGuides = update.activeGuides
        activeComposition.layers[idx].transform.positionX = AnimatableProperty(baseValue: update.transform.positionX)
        activeComposition.layers[idx].transform.positionY = AnimatableProperty(baseValue: update.transform.positionY)
        activeComposition.layers[idx].transform.scaleX = AnimatableProperty(baseValue: update.transform.scaleX)
        activeComposition.layers[idx].transform.scaleY = AnimatableProperty(baseValue: update.transform.scaleY)
        activeComposition.layers[idx].transform.rotationZ = AnimatableProperty(baseValue: update.transform.rotationZDegrees)
        return update
    }

    // MARK: - 2,738 Named Effects Browser

    public func searchEffects(
        query: String,
        category: MegaEffectCategory? = nil,
        limit: Int = 50
    ) -> [EffectLibraryEntry] {
        MegaEffectLibrary.search(query, category: category, limit: limit)
    }

    @discardableResult
    public func applyLibraryEffect(id: String, toLayer layerID: LayerID? = nil) throws -> [EffectInstance] {
        guard let targetID = layerID ?? selectedLayerID,
              let idx = activeComposition.layers.firstIndex(where: { $0.id == targetID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        let instances = MegaEffectLibrary.instantiate(entryID: id, duration: activeComposition.duration)
        guard !instances.isEmpty else { return [] }
        recordUndoPoint()
        activeComposition.layers[idx].effects.append(contentsOf: instances)
        lastStatusMessage = "Applied \(instances.count) effect stage(s)"
        return instances
    }

    // MARK: - Keyframe Graph & QR Preset Exchange

    public func applyGraphPreset(_ preset: GraphPreset) {
        graphSession.applyPreset(preset)
        lastStatusMessage = "Graph: \(preset.name)"
    }

    public func invertActiveGraph() {
        graphSession.invert()
    }

    public func mirrorActiveGraph() {
        graphSession.mirror()
    }

    public func exportSelectedLayerAsQRCard(name: String, author: String = "OpenStar") throws -> RenderedQRCard {
        guard let layerID = selectedLayerID,
              let layer = activeComposition.layers.first(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        let preset = OpenStarQRPreset.effectChain(name: name, author: author, effects: layer.effects)
        return try QRCardRenderer.renderPresetCard(for: preset)
    }

    @discardableResult
    public func importQRPreset(from qrString: String) throws -> OpenStarQRPreset {
        let preset = try QRCodeCodec.decode(qrString)
        recordUndoPoint()
        switch preset.body {
        case .multiLayer(let templateComp):
            activeComposition = templateComp
            selectedLayerID = activeComposition.layers.first?.id
        case .effectChain(let effects):
            if let layerID = selectedLayerID,
               let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) {
                activeComposition.layers[idx].effects.append(contentsOf: effects)
            }
        case .customGraph(let graphPreset):
            graphSession.applyPreset(graphPreset)
            project.customGraphPresets.append(graphPreset)
        case .singleEffect(let effect):
            if let layerID = selectedLayerID,
               let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) {
                activeComposition.layers[idx].effects.append(effect)
            }
        case .velocityCurve(let curve):
            if let clipID = selectedClipID,
               let idx = project.timeline.clips.firstIndex(where: { $0.id == clipID }) {
                project.timeline.clips[idx].velocityCurve = curve
            }
        case .textStyle(let typography):
            let nextZ = (activeComposition.layers.map(\.zIndex).max() ?? -1) + 1
            let textLayer = Layer(
                name: preset.name,
                zIndex: nextZ,
                kind: .text3D(typography),
                timeRange: MediaTimeRange(start: .zero, duration: activeComposition.duration)
            )
            activeComposition.layers.append(textLayer)
            selectedLayerID = textLayer.id
        case .colorGrade(let gradeEffects):
            if let layerID = selectedLayerID,
               let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) {
                activeComposition.layers[idx].effects.append(contentsOf: gradeEffects)
            }
        }
        lastStatusMessage = "Imported QR preset '\(preset.name)'"
        return preset
    }

    // MARK: - Hybrid Clip-Baking, Universal FFmpeg Import & Export

    public func bakeActiveComposition(
        sourceAssetID: AssetID = AssetID(),
        bakeSettings: ExportSettings = ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 16.0, includeAudio: false)
    ) async throws -> ClipBakeResult {
        isBaking = true
        bakeProgress = 0.0
        defer { isBaking = false }

        var workingProject = project
        let result = try await baker.bakeMultiLayer(
            composition: activeComposition,
            into: &workingProject,
            projectDirectory: projectDirectory,
            timelineStart: project.timeline.totalDuration,
            sourceAssetID: sourceAssetID,
            bakeSettings: bakeSettings,
            progress: { [weak self] p in
                Task { @MainActor in
                    self?.bakeProgress = p
                }
            }
        )
        recordUndoPoint()
        project = workingProject
        selectedClipID = result.clip.id
        bakeProgress = 1.0
        lastStatusMessage = "Baked '\(result.clip.name)'"
        return result
    }

    public func importMedia(from url: URL) async throws -> MediaImportResult {
        var workingProject = project
        let result = try await baker.importUniversalMedia(
            from: url,
            into: &workingProject,
            projectDirectory: projectDirectory
        )
        recordUndoPoint()
        project = workingProject
        lastStatusMessage = result.transcodedViaFFmpeg
            ? "Imported & transcoded '\(result.asset.originalFilename)' via FFmpeg"
            : "Imported '\(result.asset.originalFilename)'"
        return result
    }

    public func exportActiveComposition(
        to outputURL: URL,
        settings: ExportSettings? = nil,
        audioMix: StereoAudioBuffer? = nil
    ) async throws -> ExportOutputReport {
        isExporting = true
        exportProgress = 0.0
        defer { isExporting = false }

        let report = try await exporter.exportComposition(
            activeComposition,
            canvas: project.canvas,
            settings: settings ?? project.exportSettings,
            to: outputURL,
            audioMix: audioMix,
            audioModifiers: project.timeline.audioModifiers,
            masterFFT: masterFFTTrack,
            progress: { [weak self] p in
                Task { @MainActor in
                    self?.exportProgress = p
                }
            }
        )
        exportProgress = 1.0
        lastStatusMessage = "Exported \(report.frameCount) frames"
        return report
    }

    /// Exports the full multi-clip `project.timeline` with transitions, velocity curves,
    /// inline clip effects, and multi-track audio mixdown.
    public func exportTimeline(
        to outputURL: URL,
        settings: ExportSettings? = nil,
        clipFrameProvider: TimelineClipFrameProvider? = nil,
        audioAssetsByID: [AssetID: StereoAudioBuffer] = [:]
    ) async throws -> ExportOutputReport {
        isExporting = true
        exportProgress = 0.0
        defer { isExporting = false }

        let snapshotProject = project
        let snapshotDirectory = projectDirectory
        let frameCache = videoFrameCache
        let resolvedProvider: TimelineClipFrameProvider = clipFrameProvider ?? { clip, sourceTime in
            let assetID = clip.bakedAssetID ?? clip.sourceAssetID
            return try frameCache.texture(
                for: assetID,
                in: snapshotProject,
                projectDirectory: snapshotDirectory,
                at: sourceTime,
                frameRate: snapshotProject.canvas.frameRate
            )
        }

        let report = try await timelineExporter.exportTimeline(
            project.timeline,
            canvas: project.canvas,
            settings: settings ?? project.exportSettings,
            to: outputURL,
            clipFrameProvider: resolvedProvider,
            audioAssetsByID: audioAssetsByID,
            progress: { [weak self] p in
                Task { @MainActor in
                    self?.exportProgress = p
                }
            }
        )
        exportProgress = 1.0
        lastStatusMessage = "Exported timeline (\(report.frameCount) frames)"
        return report
    }

    /// Performs Video Star's **Replace Content ("Hot-Swap")** on the selected timeline clip,
    /// recording an Undo checkpoint and marking affected downstream recipes `.stale`.
    @discardableResult
    public func replaceSelectedClipContent(
        oldAssetID: AssetID,
        newAssetID: AssetID
    ) throws -> [RecipeID] {
        guard let clipID = selectedClipID else {
            throw OpenStarMotionError.invalidClipEdit("No clip is selected for Replace Content.")
        }
        var working = project
        let invalidated = try baker.hotSwapContent(
            in: &working,
            clipID: clipID,
            oldAssetID: oldAssetID,
            newAssetID: newAssetID
        )
        recordUndoPoint()
        project = working
        lastStatusMessage = "Replaced content (\(invalidated.count) recipe(s) marked stale)"
        return invalidated
    }

    /// One-tap re-bake of every `.stale` baked clip on `project.timeline` back to `.fresh`.
    @discardableResult
    public func reBakeStaleClips(
        bakeSettings: ExportSettings = ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 16.0, includeAudio: false)
    ) async throws -> [ClipBakeResult] {
        let staleClips = project.timeline.clips.filter { $0.bakeState == .stale && $0.recipeID != nil }
        guard !staleClips.isEmpty else { return [] }

        isBaking = true
        bakeProgress = 0.0
        defer { isBaking = false }

        var working = project
        var results: [ClipBakeResult] = []
        for (idx, clip) in staleClips.enumerated() {
            guard let recipeID = clip.recipeID,
                  let unbaked = try? baker.unbakeMultiLayer(clipID: clip.id, in: working) else {
                continue
            }
            let relativePath = "Baked/\(recipeID.rawValue.uuidString)_rebake_\(UUID().uuidString.prefix(8)).mov"
            let outURL = projectDirectory.appendingPathComponent(relativePath)
            let report = try await exporter.exportComposition(
                unbaked.composition,
                canvas: working.canvas,
                settings: bakeSettings,
                to: outURL
            )
            let digest = try HybridClipBaker.computeRecipeDigest(unbaked.composition)
            let bakedAsset = MediaAsset(
                kind: .bakedClip,
                relativePath: relativePath,
                originalFilename: outURL.lastPathComponent,
                pixelSize: report.pixelSize,
                duration: unbaked.composition.duration,
                frameRate: report.frameRate,
                hasAlpha: report.codec.supportsAlphaChannel,
                sha256Hex: digest
            )
            working.registerAsset(bakedAsset)
            if var recipe = working.recipes[recipeID] {
                recipe.bakedAssetID = bakedAsset.id
                recipe.bakeState = .fresh
                recipe.sourceDigest = digest
                recipe.updatedAt = Date()
                working.registerRecipe(recipe)
            }
            if let clipIdx = working.timeline.clips.firstIndex(where: { $0.id == clip.id }) {
                working.timeline.clips[clipIdx].bakedAssetID = bakedAsset.id
                working.timeline.clips[clipIdx].bakeState = .fresh
                if let freshRecipe = working.recipes[recipeID] {
                    results.append(ClipBakeResult(
                        clip: working.timeline.clips[clipIdx],
                        recipe: freshRecipe,
                        bakedAsset: bakedAsset,
                        exportReport: report
                    ))
                }
            }
            bakeProgress = Double(idx + 1) / Double(staleClips.count)
        }

        if !results.isEmpty {
            recordUndoPoint()
            project = working
            lastStatusMessage = "Re-baked \(results.count) stale clip(s)"
        }
        return results
    }

    /// Reclaims all GPU, Vision, thumbnail, and decoded video frame caches on memory pressure.
    public func purgeMemoryCaches() {
        renderStack.purgeMemoryCaches()
        videoFrameCache.purgeCache()
        thumbnailGenerator.purgeCache()
        lastStatusMessage = "Cleared GPU, thumbnail & frame caches"
    }

    // MARK: - Phase 10: Masking, Tracking, Voiceover & Package Hygiene

    @discardableResult
    public func attachAIRotoscopeToSelectedLayer(
        quality: AIRotoscopeQuality = .accurate,
        neonOutlineColor: ColorRGBA? = nil,
        outlineWidth: Double = 0.015
    ) throws -> LayerMask {
        guard let layerID = selectedLayerID else {
            throw OpenStarStudioError.missingActiveLayer
        }
        var comp = activeComposition
        let mask = try maskCoordinator.attachAIRotoscopeMask(
            to: layerID,
            in: &comp,
            quality: quality,
            neonOutlineColor: neonOutlineColor,
            outlineWidth: outlineWidth
        )
        recordUndoPoint()
        activeComposition = comp
        lastStatusMessage = "Attached AI Rotoscope mask"
        return mask
    }

    @discardableResult
    public func attachShapeMaskToSelectedLayer(
        kind: ShapeMaskKind = .circle,
        feather: Double = 0.02,
        inverted: Bool = false
    ) throws -> LayerMask {
        guard let layerID = selectedLayerID else {
            throw OpenStarStudioError.missingActiveLayer
        }
        var comp = activeComposition
        let mask = try maskCoordinator.attachShapeMask(
            to: layerID,
            in: &comp,
            kind: kind,
            feather: feather,
            inverted: inverted
        )
        recordUndoPoint()
        activeComposition = comp
        lastStatusMessage = "Attached Shape mask"
        return mask
    }

    public func setTrackMatteForSelectedLayer(_ spec: TrackMatteSpec) throws {
        guard let layerID = selectedLayerID else {
            throw OpenStarStudioError.missingActiveLayer
        }
        var comp = activeComposition
        try maskCoordinator.setTrackMatte(spec, for: layerID, in: &comp)
        recordUndoPoint()
        activeComposition = comp
        lastStatusMessage = "Updated Track Matte (\(spec.mode.rawValue))"
    }

    public func bakeMotionTrackToSelectedLayer(
        _ track: MotionTrackData,
        preserveExistingOffset: Bool = true
    ) throws {
        guard let layerID = selectedLayerID else {
            throw OpenStarStudioError.missingActiveLayer
        }
        var comp = activeComposition
        try maskCoordinator.bakeMotionTrack(
            track,
            onto: layerID,
            in: &comp,
            preserveExistingOffset: preserveExistingOffset
        )
        recordUndoPoint()
        activeComposition = comp
        lastStatusMessage = "Baked motion track '\(track.name)'"
    }

    @discardableResult
    public func attachVoiceoverTake(
        monoSamples: [Float],
        sampleRate: Double,
        clipName: String = "Voiceover"
    ) throws -> VoiceoverTakeResult {
        var working = project
        let result = try VoiceoverRecorderEngine.finalizeRecording(
            monoSamples: monoSamples,
            sampleRate: sampleRate,
            timelineStart: playheadTime,
            into: &working,
            projectDirectory: projectDirectory,
            clipName: clipName
        )
        recordUndoPoint()
        project = working
        lastStatusMessage = "Recorded voiceover (\(String(format: "%.2fs", result.durationSeconds)))"
        return result
    }

    @discardableResult
    public func pruneUnusedProjectMedia() throws -> Int {
        let count = try packageManager.pruneUnusedMedia(in: project, projectDirectory: projectDirectory)
        lastStatusMessage = "Pruned \(count) unused media file(s)"
        return count
    }

    // MARK: - Phase 11: Power Clipboard, Beat Auto-Split, Merge, Audio Separation, Reverse & Custom LUT/Fonts

    @discardableResult
    public func duplicateSelectedLayer() throws -> Layer {
        guard let layerID = selectedLayerID,
              let layer = activeComposition.layers.first(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        recordUndoPoint()
        let nextZ = (activeComposition.layers.map(\.zIndex).max() ?? -1) + 1
        let cloned = StudioClipboard.duplicateLayer(layer, nextZIndex: nextZ)
        activeComposition.layers.append(cloned)
        selectedLayerID = cloned.id
        lastStatusMessage = "Duplicated layer '\(layer.name)'"
        return cloned
    }

    public func copySelectedLayerEffects() throws {
        guard let layerID = selectedLayerID,
              let layer = activeComposition.layers.first(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        clipboard.copyEffects(layer.effects)
        lastStatusMessage = "Copied \(layer.effects.count) effect(s)"
    }

    @discardableResult
    public func pasteEffectsOntoSelectedLayer() throws -> Int {
        guard let layerID = selectedLayerID,
              let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        let pasted = clipboard.clonedEffectsForPaste()
        guard !pasted.isEmpty else { return 0 }
        recordUndoPoint()
        activeComposition.layers[idx].effects.append(contentsOf: pasted)
        lastStatusMessage = "Pasted \(pasted.count) effect(s)"
        return pasted.count
    }

    @discardableResult
    public func autoSplitSelectedClipOnBeats() throws -> [TimelineClip] {
        guard let clipID = selectedClipID else {
            throw OpenStarMotionError.invalidClipEdit("No clip selected for beat auto-split.")
        }
        recordUndoPoint()
        let splitClips = try renderStack.timelineEngine.autoSplitOnBeatMarkers(
            in: &project.timeline,
            clipID: clipID,
            frameRate: project.canvas.frameRate
        )
        selectedClipID = splitClips.first?.id
        lastStatusMessage = "Auto-split clip into \(splitClips.count) beat segment(s)"
        return splitClips
    }

    @discardableResult
    public func mergeTimelineClips(ids: [ClipID]) throws -> TimelineClip {
        recordUndoPoint()
        let merged = try renderStack.timelineEngine.mergeClips(
            in: &project.timeline,
            clipIDs: ids,
            frameRate: project.canvas.frameRate
        )
        selectedClipID = merged.id
        lastStatusMessage = "Merged \(ids.count) clip(s)"
        return merged
    }

    public func importCubeLUT(from url: URL) throws -> ImportedLUTAsset {
        var working = project
        let imported = try customAssetImporter.importCubeLUT(
            from: url,
            into: &working,
            projectDirectory: projectDirectory
        )
        recordUndoPoint()
        project = working
        lastStatusMessage = "Imported 3D LUT '\(imported.title)' (\(imported.dimension)³)"
        return imported
    }

    public func extractAudioFromSelectedClip() async throws -> ExtractedClipAudioResult {
        guard let clipID = selectedClipID else {
            throw OpenStarMotionError.invalidClipEdit("No clip selected for audio extraction.")
        }
        var working = project
        let result = try await clipProcessor.extractAudioFromClip(
            clipID: clipID,
            in: &working,
            projectDirectory: projectDirectory
        )
        recordUndoPoint()
        project = working
        cachedWaveforms[result.audioAsset.id] = result.waveform
        lastStatusMessage = "Extracted audio from clip"
        return result
    }

    public func reverseSelectedClipMedia() async throws -> ReversedClipMediaResult {
        guard let clipID = selectedClipID else {
            throw OpenStarMotionError.invalidClipEdit("No clip selected to reverse.")
        }
        var working = project
        let result = try await clipProcessor.reverseClipMedia(
            clipID: clipID,
            in: &working,
            projectDirectory: projectDirectory
        )
        recordUndoPoint()
        project = working
        lastStatusMessage = "Created reversed clip proxy"
        return result
    }

    // MARK: - Phase 12: Beat Choreography, 60+ Multi-Layer Templates, Posters, Batch Export & Portable Bundles

    /// Applies one of OpenStar's 60+ built-in Multi-Layer templates onto the active composition,
    /// registering any accompanying FFT `AudioReactiveModifier`s on the timeline.
    @discardableResult
    public func applyMultiLayerTemplate(
        id templateID: String,
        subjectAssetID: AssetID? = nil,
        headlineText: String = "OPENSTAR"
    ) throws -> InstantiatedTemplateResult {
        guard let built = MultiLayerTemplateLibrary.instantiate(
            templateID: templateID,
            subjectAssetID: subjectAssetID,
            headlineText: headlineText
        ) else {
            throw OpenStarMotionError.invalidClipEdit("Unknown Multi-Layer template '\(templateID)'.")
        }
        recordUndoPoint()
        activeComposition = built.composition
        selectedLayerID = activeComposition.layers.first?.id
        if !built.audioModifiers.isEmpty {
            project.timeline.audioModifiers.append(contentsOf: built.audioModifiers)
        }
        lastStatusMessage = "Applied template '\(built.composition.name)'"
        return built
    }

    /// Auto-choreographs keyframes & shaders on the selected layer snapped to `project.timeline.beatMarkers`.
    @discardableResult
    public func applyBeatChoreographyToSelectedLayer(
        style: BeatChoreographyStyle = .amvFullCombo,
        intensity: Double = 1.0,
        beatStride: Int = 1
    ) throws -> Int {
        guard let layerID = selectedLayerID,
              let idx = activeComposition.layers.firstIndex(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        recordUndoPoint()
        let hits = BeatAutoEditEngine.applyBeatChoreography(
            to: &activeComposition.layers[idx],
            beatMarkers: project.timeline.beatMarkers,
            style: style,
            intensity: intensity,
            beatStride: beatStride
        )
        lastStatusMessage = "Synced \(hits) beat hit(s) (\(style.displayName))"
        return hits
    }

    /// Generates and applies a beat-synced `VelocityCurve` onto the selected timeline clip.
    @discardableResult
    public func applyBeatVelocityToSelectedClip(
        style: VelocityEditStyle = .velocityPump,
        interpolation: FrameInterpolationMode = .opticalFlow
    ) throws -> VelocityCurve {
        guard let clipID = selectedClipID,
              let idx = project.timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("No clip selected for velocity curve.")
        }
        recordUndoPoint()
        let clipDur = project.timeline.clips[idx].sourceRange.duration
        let curve = BeatAutoEditEngine.generateVelocityCurve(
            beatMarkers: project.timeline.beatMarkers,
            clipDuration: clipDur,
            style: style,
            interpolation: interpolation
        )
        project.timeline.clips[idx].velocityCurve = curve
        lastStatusMessage = "Applied \(style.displayName) velocity curve"
        return curve
    }

    /// Renders and saves a live GPU cover poster (`poster.jpg`) inside `projectDirectory`.
    @discardableResult
    public func saveProjectPoster(at time: MediaTime? = nil) throws -> URL {
        let url = try thumbnailGenerator.saveProjectPoster(
            composition: activeComposition,
            canvas: project.canvas,
            to: projectDirectory,
            at: time ?? playheadTime
        )
        lastStatusMessage = "Saved project poster"
        return url
    }

    /// Exports the current project and all referenced assets into a portable `.openstarpack` file.
    @discardableResult
    public func exportPortableProjectBundle(
        to bundleURL: URL,
        includeBakedProxies: Bool = false
    ) throws -> PortableBundleReport {
        let report = try bundleArchiver.exportBundle(
            project: project,
            projectDirectory: projectDirectory,
            to: bundleURL,
            includeBakedProxies: includeBakedProxies
        )
        lastStatusMessage = "Exported portable bundle (\(report.embeddedFileCount) asset(s))"
        return report
    }
}
