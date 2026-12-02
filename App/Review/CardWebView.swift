import SwiftUI
import WebKit
import AnkiKit
import os

/// 카드 HTML을 보여주는 WKWebView.
///
/// 셸 문서(`CardRenderer.shellDocument`)를 Media 폴더의 `_card.html`로 한 번만 열고,
/// 카드를 바꿀 때는 JavaScript로 내용만 바꾼다. 카드마다 파일을 쓰고 페이지를 새로 열면
/// 구형 iPhone에서 한 번에 수백 ms가 걸리고 화면이 깜빡인다.
/// (`loadHTMLString`에 file baseURL을 주면 로컬 이미지가 안 뜨므로 파일로 쓰고 `loadFileURL`로 연다.)
struct CardWebView: UIViewRepresentable {
    /// 보여줄 때마다 달라지는 값 (같은 내용이어도 다시 보여주려면 바꾼다)
    let pageID: Int
    let page: CardPage
    let mediaDirectory: URL
    var onSoundTap: (String) -> Void
    /// 내용이 웹뷰에 들어갔을 때
    var onShown: () -> Void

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
        context.coordinator.loadShell(in: webView, mediaDirectory: mediaDirectory)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSoundTap = onSoundTap
        coordinator.onShown = onShown
        coordinator.show(pageID: pageID, page: page, in: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "sound")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onSoundTap: ((String) -> Void)?
        var onShown: (() -> Void)?

        private var mediaDirectory: URL?
        private var shellReady = false
        /// 마지막으로 요청받은 내용 (셸이 준비되기 전이거나 웹 프로세스가 죽었을 때 다시 넣는다)
        private var latest: (id: Int, page: CardPage)?
        private var shownID: Int?
        private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "webview")

        func loadShell(in webView: WKWebView, mediaDirectory: URL) {
            self.mediaDirectory = mediaDirectory
            shellReady = false
            shownID = nil
            let url = mediaDirectory.appendingPathComponent(CardWebView.fileName)
            do {
                let current = try? String(contentsOf: url, encoding: .utf8)
                if current != CardRenderer.shellDocument {
                    try CardRenderer.shellDocument.write(to: url, atomically: true, encoding: .utf8)
                }
                webView.loadFileURL(url, allowingReadAccessTo: mediaDirectory)
            } catch {
                webView.loadHTMLString("<p>카드를 표시할 수 없습니다: \(error.localizedDescription)</p>", baseURL: nil)
            }
        }

        func show(pageID: Int, page: CardPage, in webView: WKWebView) {
            guard latest?.id != pageID else { return }
            latest = (pageID, page)
            guard shellReady else { return }
            apply(pageID: pageID, page: page, in: webView)
        }

        private func apply(pageID: Int, page: CardPage, in webView: WKWebView) {
            webView.callAsyncJavaScript(
                CardRenderer.showCardScript,
                arguments: ["page": page.scriptArgument],
                in: nil,
                in: .page
            ) { [weak self] result in
                guard let self else { return }
                if case .failure(let error) = result {
                    self.logger.error("카드 표시 실패: \(error.localizedDescription, privacy: .public)")
                }
                // 그사이 다른 카드가 요청됐으면 그 카드가 끝날 때 알린다.
                guard self.latest?.id == pageID, self.shownID != pageID else { return }
                self.shownID = pageID
                self.onShown?()
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "sound", let name = message.body as? String else { return }
            onSoundTap?(name)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            shellReady = true
            if let latest {
                apply(pageID: latest.id, page: latest.page, in: webView)
            }
        }

        /// 메모리가 부족해 웹 프로세스가 죽으면 셸을 다시 열고 마지막 카드를 다시 넣는다.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            logger.error("웹 프로세스 종료, 셸을 다시 엽니다")
            guard let mediaDirectory else { return }
            loadShell(in: webView, mediaDirectory: mediaDirectory)
        }

        /// 카드 안 링크는 Safari로 연다. 셸 파일 자체만 웹뷰에서 연다.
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
