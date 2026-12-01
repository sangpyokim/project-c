import SwiftUI
import WebKit

/// 카드 HTML을 보여주는 WKWebView.
/// `loadHTMLString`에 file baseURL을 주면 로컬 이미지가 안 뜨므로, HTML을 Media 폴더의
/// `_card.html`로 쓰고 `loadFileURL(_:allowingReadAccessTo:)`로 연다.
struct CardWebView: UIViewRepresentable {
    /// 내용이 바뀔 때마다 달라지는 값 (같은 HTML이어도 다시 로드하려면 바꾼다)
    let pageID: String
    let html: String
    let mediaDirectory: URL
    var onSoundTap: (String) -> Void
    var onLoaded: () -> Void

    static let fileName = "_card.html"

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(WeakScriptHandler(context.coordinator), name: "sound")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.navigationDelegate = context.coordinator
        webView.accessibilityIdentifier = "cardWebView"
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSoundTap = onSoundTap
        coordinator.onLoaded = onLoaded
        guard coordinator.loadedPageID != pageID else { return }
        coordinator.loadedPageID = pageID

        let url = mediaDirectory.appendingPathComponent(Self.fileName)
        do {
            try html.write(to: url, atomically: true, encoding: .utf8)
            webView.loadFileURL(url, allowingReadAccessTo: mediaDirectory)
        } catch {
            webView.loadHTMLString("<p>카드를 표시할 수 없습니다: \(error.localizedDescription)</p>", baseURL: nil)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "sound")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var loadedPageID: String?
        var onSoundTap: ((String) -> Void)?
        var onLoaded: (() -> Void)?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "sound", let name = message.body as? String else { return }
            onSoundTap?(name)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoaded?()
        }

        /// 카드 안 링크는 Safari로 연다. 카드 파일 자체만 웹뷰에서 연다.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { return decisionHandler(.cancel) }
            if url.isFileURL && url.lastPathComponent == CardWebView.fileName {
                return decisionHandler(.allow)
            }
            if navigationAction.navigationType == .linkActivated, let scheme = url.scheme, ["http", "https"].contains(scheme) {
                UIApplication.shared.open(url)
            }
            decisionHandler(url.scheme == "about" ? .allow : .cancel)
        }
    }

    /// WKUserContentController가 핸들러를 강하게 잡아서 생기는 순환 참조를 끊는다.
    final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(_ target: WKScriptMessageHandler) { self.target = target }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }
}
