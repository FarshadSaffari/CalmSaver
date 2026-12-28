import AppKit
import WebKit

/// Shows one of the pages in `Web/` and speaks the message protocol the Windows version uses.
final class WebPage: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let webRoot = Bundle.main.resourceURL!.appendingPathComponent("Web")
    private static let scheme = "calmsaver"

    /// Gives the pages the `chrome.webview` object they talk to on Windows. Messages wait until the page listens.
    private static let bridge = """
    (() => {
      const listeners = [], early = [];
      const deliver = (data) => listeners.forEach((listener) => listener({ data }));
      window.calmPlatform = "mac";
      window.chrome = { webview: {
        postMessage: (message) => webkit.messageHandlers.host.postMessage(message),
        addEventListener: (type, listener) => {
          if (type === "message") { listeners.push(listener); early.splice(0).forEach(deliver); }
        }
      } };
      window.calmReceive = (data) => { if (listeners.length) deliver(data); else early.push(data); };
    })();
    """

    /// The self-test sets this to see page errors and drawing.
    static var recordsProblems = false
    private static let recorder = """
    window.calmProblems = []; window.calmFrames = 0; window.calmContexts = [];
    const showError = console.error;
    console.error = (...all) => { calmProblems.push(all.map(String).join(" ")); showError(...all); };
    addEventListener("error", (e) => calmProblems.push("error: " + e.message));
    addEventListener("unhandledrejection", (e) => calmProblems.push("rejected: " + e.reason));
    addEventListener("securitypolicyviolation", (e) => calmProblems.push("blocked: " + e.violatedDirective + " " + e.blockedURI));
    const nextFrame = window.requestAnimationFrame.bind(window);
    window.requestAnimationFrame = (f) => nextFrame((t) => {
      calmFrames++; f(t);
      // Frames without drawing read as empty, so the fullest of a few frames counts.
      const canvas = window.calmWantsPicture > 0 && calmContexts[0] && calmContexts[0].canvas;
      if (canvas) {
        const picture = canvas.toDataURL("image/png");
        if (picture.length > window.calmPicture.length) window.calmPicture = picture;
        window.calmWantsPicture--;
      }
    });
    const getContext = HTMLCanvasElement.prototype.getContext;
    HTMLCanvasElement.prototype.getContext = function (...all) { const c = getContext.apply(this, all); if (this.isConnected) calmContexts.push(c); return c; };
    """

    let webView: WKWebView
    private(set) var isReady = false
    var onReady: () -> Void = {}
    var onMessage: ([String: Any]) -> Void = { _ in }

    init(path: String, frame: CGRect) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(BundledFiles(), forURLScheme: Self.scheme)
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if Self.recordsProblems {
            configuration.userContentController.addUserScript(
                WKUserScript(source: Self.recorder, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        webView = WKWebView(frame: frame, configuration: configuration)
        super.init()
        configuration.userContentController.add(WeakHandler(self), name: "host")
        webView.navigationDelegate = self
        webView.underPageBackgroundColor = .black
        webView.autoresizingMask = [.width, .height]
        webView.load(URLRequest(url: URL(string: "\(Self.scheme)://app/\(path)")!))
    }

    /// Messages sent before the page is ready are dropped. `onReady` sends the current state again.
    func post(_ message: some Encodable) {
        guard isReady, let data = try? JSONEncoder().encode(message) else { return }
        webView.evaluateJavaScript("calmReceive(\(String(decoding: data, as: UTF8.self)))")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { onMessage(body) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        onReady()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isReady = false
        webView.reload()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.request.url?.scheme == Self.scheme ? .allow : .cancel
    }

}

/// Serves the files in `Web/`. The web view keeps this alive, so it is not the page itself, which would then never go away.
private final class BundledFiles: NSObject, WKURLSchemeHandler {
    private static let mimeTypes = [
        "html": "text/html", "js": "text/javascript", "css": "text/css",
        "json": "application/json", "glsl": "text/plain",
    ]

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let root = WebPage.webRoot
        let file = root.appendingPathComponent(url.path).standardizedFileURL
        let inside = file.path.hasPrefix(root.standardizedFileURL.path + "/")
        let data = inside ? try? Data(contentsOf: file) : nil
        let type = Self.mimeTypes[file.pathExtension] ?? "application/octet-stream"
        let response = HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "\(type); charset=utf-8", "Cache-Control": "no-store"])!
        task.didReceive(response)
        task.didReceive(data ?? Data())
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// WKUserContentController keeps its handler alive, so it must not hold the page itself.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WebPage?
    init(_ target: WebPage) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
