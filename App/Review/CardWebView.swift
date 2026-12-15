import SwiftUI
import WebKit
import AnkiKit
import os

/// 카드 HTML을 보여주는 WKWebView.
///
/// 웹뷰는 앱 전체에서 하나(`CardWebHost.shared`)를 만들어 두고 공부 화면마다 다시 쓴다.
/// WKWebView를 새로 만들면 웹 프로세스를 띄우고 셸 문서를 여느라 구형 iPhone에서 1초 가까이 걸린다.
/// 덱 목록이 뜬 뒤 `prewarm()`으로 미리 만들어 두므로, 공부 화면을 열면 카드 내용만 바꿔 넣는다.
struct CardWebView: UIViewRepresentable {
    enum DisplayState: Equatable {
        case loading
        case shown(Int)
        case failed(Int)
    }

    /// 보여줄 때마다 달라지는 값 (같은 내용이어도 다시 보여주려면 바꾼다)
    let pageID: Int
    let page: CardPage
    var onSoundTap: (String) -> Void
    /// 예문 옆 스피커를 눌렀을 때 (읽을 문장)
    var onSpeak: (String) -> Void = { _ in }
    var onDisplayChange: (DisplayState) -> Void

    static let fileName = "_card.html"

    final class Coordinator {
        let id = UUID()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        CardWebHost.shared.attach(owner: context.coordinator.id)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        CardWebHost.shared.update(self, owner: context.coordinator.id)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        CardWebHost.shared.detach(owner: coordinator.id)
    }
}

/// 앱에 하나뿐인 카드 웹뷰와 그 상태.
///
/// 셸 문서(`CardRenderer.shellDocument`)를 Media 폴더의 `_card.html`로 한 번만 열고,
/// 카드를 바꿀 때는 JavaScript로 내용만 바꾼다(Anki 데스크톱 리뷰어와 같은 방식).
/// (`loadHTMLString`에 file baseURL을 주면 로컬 이미지가 안 뜨므로 파일로 쓰고 `loadFileURL`로 연다.)
@MainActor
final class CardWebHost: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = CardWebHost()

    private var onSoundTap: ((String) -> Void)?
    private var onSpeak: ((String) -> Void)?
    private var onDisplayChange: ((CardWebView.DisplayState) -> Void)?

    private var webView: WKWebView?
    private var owner: UUID?
    private var shellReady = false
    private var shellNavigation: WKNavigation?
    private var shellLoadFailed = false
    private var needsRecovery = false
    private var renderAttempt = 0
    /// 마지막으로 요청받은 내용 (셸이 준비되기 전이거나 웹 프로세스가 죽었을 때 다시 넣는다)
    private var latest: (id: Int, page: CardPage)?
    private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "webview")

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(didReceiveMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification, object: nil
        )
    }

    /// 웹뷰와 셸 문서를 미리 준비한다. 덱 목록이 뜬 뒤 한 번 부른다.
    func prewarm() {
        guard UIApplication.shared.applicationState == .active else { return }
        _ = currentWebView()
    }

    func resumeIfNeeded() {
        guard needsRecovery, owner != nil, let webView else { return }
        loadShell(in: webView)
    }

    func retry() {
        guard owner != nil, let webView else { return }
        onDisplayChange?(.loading)
        loadShell(in: webView)
    }

    /// 공부 화면에 붙일 때. 이전 공부 화면의 상태는 지운다.
    func attach(owner: UUID) -> WKWebView {
        let webView = currentWebView()
        self.owner = owner
        latest = nil
        renderAttempt += 1
        return webView
    }

    /// 공부 화면을 떠날 때. 웹뷰는 버리지 않고 내용만 비운다(다음에 열 때 이전 카드가 보이지 않게).
    func detach(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        onSoundTap = nil
        onSpeak = nil
        onDisplayChange = nil
        latest = nil
        renderAttempt += 1
        if needsRecovery {
            webView = nil
            needsRecovery = false
        }
        if shellReady {
            webView?.evaluateJavaScript("document.getElementById('qa').innerHTML = ''", completionHandler: nil)
        }
    }

    func update(_ card: CardWebView, owner: UUID) {
        guard self.owner == owner else { return }
        onSoundTap = card.onSoundTap
        onSpeak = card.onSpeak
        onDisplayChange = card.onDisplayChange
        guard latest?.id != card.pageID else { return }
        latest = (card.pageID, card.page)
        if shellLoadFailed { reportShellFailure() }
        guard shellReady, let webView else { return }
        apply(pageID: card.pageID, page: card.page, in: webView)
    }

    private func currentWebView() -> WKWebView {
        if let webView { return webView }
        let created = Perf.measure("webView.create") { makeWebView() }
        webView = created
        loadShell(in: created)
        return created
    }

    private func makeWebView() -> WKWebView {
        let controller = WKUserContentController()
        controller.add(WeakScriptHandler(self), name: "sound")
        controller.add(WeakScriptHandler(self), name: "speak")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // 카드는 로컬 파일만 쓰므로 웹 캐시·저장소를 디스크에 쓰지 않는다.
        configuration.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: .zero, configuration: configuration)
        // 불투명하게 그리면 스크롤할 때 합성 비용이 줄어든다. 배경색은 셸이 열리기 전에만 보인다.
        webView.isOpaque = true
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.allowsLinkPreview = false
        webView.navigationDelegate = self
        webView.accessibilityIdentifier = "cardWebView"
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        return webView
    }

    private func loadShell(in webView: WKWebView) {
        needsRecovery = false
        shellReady = false
        shellNavigation = nil
        shellLoadFailed = false
        renderAttempt += 1
        let directory = AppPaths.media
        let url = directory.appendingPathComponent(CardWebView.fileName)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let current = try? String(contentsOf: url, encoding: .utf8)
            if current != CardRenderer.shellDocument {
                try CardRenderer.shellDocument.write(to: url, atomically: true, encoding: .utf8)
            }
            shellNavigation = webView.loadFileURL(url, allowingReadAccessTo: directory)
            if shellNavigation == nil { shellFailed() }
        } catch {
            shellFailed(error)
        }
    }

    private func apply(pageID: Int, page: CardPage, in webView: WKWebView) {
        renderAttempt += 1
        let attempt = renderAttempt
        webView.callAsyncJavaScript(
            CardRenderer.showCardScript,
            arguments: ["page": page.scriptArgument],
            in: nil,
            in: .page
        ) { [weak self] result in
            guard let self, self.renderAttempt == attempt else { return }
            switch result {
            case .success:
                self.onDisplayChange?(.shown(pageID))
            case .failure(let error):
                self.logger.error("카드 표시 실패: \(error.localizedDescription, privacy: .public)")
                self.onDisplayChange?(.failed(pageID))
            }
        }
    }

    private func shellFailed(_ error: Error? = nil) {
        shellLoadFailed = true
        let detail = error?.localizedDescription ?? "웹뷰가 셸 문서를 열지 못했습니다."
        logger.error("셸 로드 실패: \(detail, privacy: .public)")
        reportShellFailure()
    }

    private func reportShellFailure() {
        let attempt = renderAttempt
        Task { @MainActor in
            guard renderAttempt == attempt, shellLoadFailed, let latest else { return }
            onDisplayChange?(.failed(latest.id))
        }
    }

    /// 메모리가 부족하면 공부 중이 아닐 때 웹뷰를 버린다(다음에 열 때 다시 만든다).
    @objc private func didReceiveMemoryWarning() {
        guard owner == nil, webView != nil else { return }
        webView = nil
        shellReady = false
        shellNavigation = nil
        logger.notice("메모리 부족: 카드 웹뷰를 내려놓습니다")
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard owner != nil, shellReady, UIApplication.shared.applicationState == .active,
              userContentController === webView?.configuration.userContentController,
              let text = message.body as? String, !text.isEmpty else { return }
        switch message.name {
        case "sound": onSoundTap?(text)
        case "speak": onSpeak?(text)
        default: break
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView, let shellNavigation, navigation === shellNavigation else { return }
        self.shellNavigation = nil
        shellReady = true
        Perf.log("webView.shellReady")
        if let latest {
            apply(pageID: latest.id, page: latest.page, in: webView)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView, let shellNavigation, navigation === shellNavigation else { return }
        self.shellNavigation = nil
        shellFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFail: navigation, withError: error)
    }

    /// 화면에 붙어 있으면 활성 상태에서 셸을 다시 연다. 백그라운드에서는 복귀까지 미룬다.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        shellReady = false
        shellNavigation = nil
        shellLoadFailed = false
        renderAttempt += 1
        if owner != nil {
            needsRecovery = true
            onDisplayChange?(.loading)
            if UIApplication.shared.applicationState == .active { resumeIfNeeded() }
        } else {
            self.webView = nil
        }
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

    /// WKUserContentController가 핸들러를 강하게 잡아서 생기는 순환 참조를 끊는다.
    final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(_ target: WKScriptMessageHandler) { self.target = target }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }
}
