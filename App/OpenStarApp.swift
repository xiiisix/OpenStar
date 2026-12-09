import SwiftUI
import Metal
import OpenStarCore
import OpenStarQR
import OpenStarMetal
import OpenStarShaders
import OpenStarMotion
import OpenStarVision
import OpenStarFFmpeg
import OpenStarAudio

@main
struct OpenStarApp: App {
    var body: some Scene {
        WindowGroup {
            BootstrapStatusView()
        }
    }
}

struct BootstrapStatusView: View {
    @State private var qrRoundTripStatus: String = "Verifying..."
    @State private var metalPipelineStatus: String = "Verifying..."
    @State private var ffmpegStatus: String = "Verifying..."

    private let effectCount = EffectCatalog.allDescriptors.count
    private let presetCount = GraphPresetLibrary.builtInPresets.count

    var body: some View {
        NavigationStack {
            List {
                Section("Architecture") {
                    LabeledContent("Engine", value: "OpenStar Hybrid DAG")
                    LabeledContent("Schema Version", value: OpenStarSchemaVersion.current.semanticString)
                    LabeledContent("Target", value: "iOS 17.0+ (Swift 6 Strict)")
                }

                Section("Registered Catalogs") {
                    LabeledContent("Atomic Metal Shaders", value: "\(effectCount) / 50")
                    LabeledContent("Named Effects Library", value: "\(MegaEffectLibrary.totalCount)")
                    LabeledContent("Built-in Bezier Graphs", value: "\(presetCount)")
                    LabeledContent("Blend Modes", value: "\(BlendMode.allCases.count)")
                }

                Section("GPU & Shader Runtime") {
                    LabeledContent("Metal Compositor & FX", value: metalPipelineStatus)
                }

                Section("QR Preset Engine (OSQR1 / LZFSE)") {
                    LabeledContent("Codec Self-Check", value: qrRoundTripStatus)
                }

                Section("FFmpeg Media Engine") {
                    LabeledContent("FFmpeg Runtime", value: ffmpegStatus)
                }
            }
            .navigationTitle("OpenStar")
            .task {
                metalPipelineStatus = runMetalSelfCheck()
                qrRoundTripStatus = runQRSelfCheck()
                ffmpegStatus = await runFFmpegSelfCheck()
            }
        }
    }

    private func runMetalSelfCheck() -> String {
        do {
            let context = try MetalDeviceContext()
            let fxPipeline = try OpenStarEffectPipeline(deviceContext: context)
            _ = try MetalTransitionRenderer(deviceContext: context)
            _ = try OpticalFlowInterpolator(deviceContext: context)
            _ = try MetalMaskPipeline(deviceContext: context)
            _ = OverlayLayerRenderer(deviceContext: context)
            return "\(context.device.name) (\(fxPipeline.supportedEffects.count) shaders + Motion, Vision & Audio/3D Text GPU ready)"
        } catch {
            return "Unavailable: \(error.localizedDescription)"
        }
    }

    private func runFFmpegSelfCheck() async -> String {
        guard FFmpegEngine.isLinked else { return "Not linked" }
        do {
            let result = try await FFmpegEngine.run(["-hide_banner", "-version"])
            return result.succeeded ? "Ready (FFmpeg \(FFmpegEngine.ffmpegVersion))" : "Error \(result.returnCode)"
        } catch {
            return "Error: \(error.localizedDescription)"
        }
    }

    private func runQRSelfCheck() -> String {
        do {
            let sampleEffect = EffectCatalog.makeInstance(of: .motionTile)
            let preset = OpenStarQRPreset.effectChain(
                name: "Motion Tile Check",
                author: "OpenStar",
                effects: [sampleEffect]
            )
            let encoded = try QRCodeCodec.encode(preset)
            let decoded = try QRCodeCodec.decode(encoded.qrString)
            if decoded.name == preset.name {
                return "Ready (\(encoded.framedByteCount) B framed)"
            }
            return "Mismatch"
        } catch {
            return "Error: \(error.localizedDescription)"
        }
    }
}
