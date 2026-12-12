import Foundation
import SwiftUI
import UIKit
@preconcurrency import WebKit
import OpenStarStudio

/// Edge-to-edge Video Star–style iOS editor powered by OpenStar's native Metal GPU shaders,
/// 2,738-effect `MegaEffectLibrary`, `OSQR1` QR engine, Vision AI Rotoscoping, and FFmpeg 9.0.3.
public struct OpenStarEditorView: UIViewControllerRepresentable {
    public nonisolated static var resourceBundle: Bundle { Bundle.module }

    public init() {}

    public func makeUIViewController(context: Context) -> UIViewController {
        OpenStarEditorController()
    }

    public func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

/// Alias preserving compatibility with standalone `VideoEditorUI` embedding snippets.
public typealias VideoEditorView = OpenStarEditorView

// MARK: - Swift 6 WKWebView Message Bridges

@MainActor
private final class ExportMessageHandler: NSObject, WKScriptMessageHandler {
    weak var controller: OpenStarEditorController?

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.isFileURL == true,
              let payload = message.body as? [String: String],
              let fileName = payload["name"],
              let dataURL = payload["data"],
              let comma = dataURL.firstIndex(of: ","),
              let bytes = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else {
            return
        }
        controller?.handleExportedBytes(bytes, named: fileName)
    }
}

@MainActor
private final class PersonMaskMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    private let bridge: OpenStarWebBridge?
    private let queue = DispatchQueue(label: "org.openstar.ui.personMask", qos: .userInitiated)

    init(bridge: OpenStarWebBridge?) {
        self.bridge = bridge
        super.init()
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor (Any?, String?) -> Void
    ) {
        guard message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.isFileURL == true,
              let encoded = message.body as? String,
              let bridge else {
            replyHandler(nil, "Choose an image layer.")
            return
        }
        let replyBox = ReplyHandlerBox(replyHandler)
        queue.async {
            do {
                let result = try bridge.segmentPersonMask(fromBase64: encoded)
                let sendableResult = SendableDictBox(result)
                Task { @MainActor in
                    replyBox.invoke(sendableResult.value, nil)
                }
            } catch {
                let msg = error.localizedDescription
                Task { @MainActor in
                    replyBox.invoke(nil, msg)
                }
            }
        }
    }
}

@MainActor
private final class NativeBridgeMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    private let bridge: OpenStarWebBridge?

    init(bridge: OpenStarWebBridge?) {
        self.bridge = bridge
        super.init()
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor (Any?, String?) -> Void
    ) {
        guard message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.isFileURL == true,
              let dict = message.body as? [String: Any],
              let action = dict["action"] as? String,
              let bridge else {
            replyHandler(nil, "OpenStar native engine is unavailable.")
            return
        }

        let payloadBox = SendableDictBox((dict["payload"] as? [String: Any]) ?? [:])
        let replyBox = ReplyHandlerBox(replyHandler)

        Task.detached(priority: .userInitiated) {
            do {
                let response = try await bridge.handleCommand(action, payload: payloadBox.value)
                let responseBox = SendableDictBox(response)
                await MainActor.run {
                    replyBox.invoke(responseBox.value, nil)
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run {
                    replyBox.invoke(nil, msg)
                }
            }
        }
    }
}

private final class ReplyHandlerBox: @unchecked Sendable {
    private let handler: @MainActor (Any?, String?) -> Void
    init(_ handler: @escaping @MainActor (Any?, String?) -> Void) { self.handler = handler }
    @MainActor func invoke(_ value: Any?, _ error: String?) { handler(value, error) }
}

private final class SendableDictBox: @unchecked Sendable {
    let value: [String: Any]
    init(_ value: [String: Any]) { self.value = value }
}

private final class ObserverTokenHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var token: (any NSObjectProtocol)?

    func set(_ newToken: any NSObjectProtocol) {
        lock.lock()
        let old = token
        token = newToken
        lock.unlock()
        if let old {
            NotificationCenter.default.removeObserver(old)
        }
    }

    func clear() {
        lock.lock()
        let old = token
        token = nil
        lock.unlock()
        if let old {
            NotificationCenter.default.removeObserver(old)
        }
    }

    deinit {
        clear()
    }
}

// MARK: - Hosting ViewController

@MainActor
private final class OpenStarEditorController: UIViewController, WKNavigationDelegate {
    private let bridge: OpenStarWebBridge? = try? OpenStarWebBridge()
    private let exportHandler = ExportMessageHandler()
    private let observerHolder = ObserverTokenHolder()
    private var webView: WKWebView?

    override var prefersStatusBarHidden: Bool { true }

    deinit {
        observerHolder.clear()
    }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        exportHandler.controller = self
        config.userContentController.add(exportHandler, name: "editorExport")
        config.userContentController.addScriptMessageHandler(
            PersonMaskMessageHandler(bridge: bridge),
            contentWorld: .page,
            name: "personMask"
        )
        config.userContentController.addScriptMessageHandler(
            NativeBridgeMessageHandler(bridge: bridge),
            contentWorld: .page,
            name: "openstarNative"
        )

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.bounces = false
        wv.isOpaque = true
        wv.backgroundColor = .white
        self.webView = wv
        self.view = wv
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let bridgeRef = bridge
        let token = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { _ in
            bridgeRef?.purgeMemoryCaches()
        }
        observerHolder.set(token)

        guard let page = Bundle.module.url(forResource: "index", withExtension: "html", subdirectory: "Editor") else {
            let label = UILabel()
            label.text = "The OpenStar editor interface could not be loaded."
            label.textAlignment = .center
            view = label
            return
        }
        webView?.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        let local = navigationAction.request.url?.isFileURL == true
        decisionHandler(local ? .allow : .cancel)
    }

    func handleExportedBytes(_ bytes: Data, named name: String) {
        let bridgeRef = bridge
        Task { [weak self] in
            guard let self else { return }
            let finalBytes: Data
            let finalName: String
            if let bridgeRef {
                if let converted = try? await bridgeRef.ensureIOSCompatibleVideo(bytes, named: name) {
                    finalBytes = converted.data
                    finalName = converted.fileName
                } else {
                    finalBytes = bytes
                    finalName = name
                }
            } else {
                finalBytes = bytes
                finalName = name
            }
            self.presentShareSheet(finalBytes, named: finalName)
        }
    }

    private func presentShareSheet(_ bytes: Data, named name: String) {
        guard presentedViewController == nil else { return }
        let fileManager = FileManager.default
        let folder = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileName = (name as NSString).lastPathComponent
        guard !fileName.isEmpty, fileName != ".", fileName != ".." else { return }
        let url = folder.appendingPathComponent(fileName)
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try bytes.write(to: url, options: .atomic)
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = CGRect(
                x: view.bounds.midX,
                y: view.bounds.maxY - 48,
                width: 1,
                height: 1
            )
            sheet.completionWithItemsHandler = { _, _, _, _ in
                try? fileManager.removeItem(at: folder)
            }
            present(sheet, animated: true)
        } catch {
            try? fileManager.removeItem(at: folder)
            let alert = UIAlertController(title: "Export", message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }
}
