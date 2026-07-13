import AppKit
import SwiftUI
import WebKit

struct MarkdownPreview: NSViewRepresentable {
    let markdown: String
    let baseURL: URL?
    let theme: AppTheme

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        context.coordinator.loadShell(baseURL: baseURL, theme: theme)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let resolvedBaseURL = baseURL?.standardizedFileURL
        if context.coordinator.baseURL != resolvedBaseURL {
            context.coordinator.loadShell(baseURL: resolvedBaseURL, theme: theme)
        }
        context.coordinator.update(markdown: markdown, theme: theme)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var baseURL: URL?
        private var ready = false
        private var pendingMarkdown = ""
        private var pendingTheme: AppTheme = .system
        private var workItem: DispatchWorkItem?
        private var scrollObserver: NSObjectProtocol?

        override init() {
            super.init()
            scrollObserver = NotificationCenter.default.addObserver(
                forName: .previewScrollToHeading,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let id = notification.userInfo?["id"] as? String else { return }
                self?.scrollToHeading(id)
            }
        }

        deinit {
            workItem?.cancel()
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        func loadShell(baseURL: URL?, theme: AppTheme) {
            self.baseURL = baseURL
            ready = false
            pendingTheme = theme
            let html = """
            <!doctype html>
            <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <style>\(MarkdownRenderer.previewCSS)</style></head>
            <body><main id="content"></main>
            <script>
            window.inkstoneRender = function(encoded, theme) {
              const bytes = Uint8Array.from(atob(encoded), c => c.charCodeAt(0));
              document.getElementById('content').innerHTML = new TextDecoder().decode(bytes);
              document.documentElement.dataset.theme = theme;
            };
            </script></body></html>
            """
            webView?.loadHTMLString(html, baseURL: baseURL)
        }

        func update(markdown: String, theme: AppTheme) {
            pendingMarkdown = markdown
            pendingTheme = theme
            workItem?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.pushUpdate() }
            workItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: item)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            pushUpdate()
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.fragment != nil, url.path.isEmpty || url.path == baseURL?.path {
                decisionHandler(.allow)
            } else {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
            }
        }

        private func pushUpdate() {
            guard ready, let webView else { return }
            let html = MarkdownRenderer.render(pendingMarkdown).html
            let encoded = Data(html.utf8).base64EncodedString()
            let theme = pendingTheme.rawValue
            webView.evaluateJavaScript("window.inkstoneRender('\(encoded)', '\(theme)')")
        }

        private func scrollToHeading(_ id: String) {
            guard ready else { return }
            let escaped = id.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            webView?.evaluateJavaScript("document.getElementById('\(escaped)')?.scrollIntoView({behavior:'smooth',block:'start'})")
        }
    }
}
