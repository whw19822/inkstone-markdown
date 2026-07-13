import AppKit
import SwiftUI
import WebKit

struct MarkdownPreview: NSViewRepresentable {
    let documentID: UUID
    let markdown: String
    let baseURL: URL?
    let theme: AppTheme
    let synchronizedScrolling: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(documentID: documentID)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        configuration.userContentController.add(context.coordinator, name: Coordinator.scrollMessageName)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        context.coordinator.updateContext(
            documentID: documentID,
            synchronizedScrolling: synchronizedScrolling
        )
        context.coordinator.loadShell(baseURL: baseURL, theme: theme)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.updateContext(
            documentID: documentID,
            synchronizedScrolling: synchronizedScrolling
        )
        let resolvedBaseURL = baseURL?.standardizedFileURL
        if context.coordinator.baseURL != resolvedBaseURL {
            context.coordinator.loadShell(baseURL: resolvedBaseURL, theme: theme)
        }
        context.coordinator.update(markdown: markdown, theme: theme)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: Coordinator.scrollMessageName
        )
        webView.navigationDelegate = nil
        coordinator.webView = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        static let scrollMessageName = "inkstoneScroll"

        weak var webView: WKWebView?
        var baseURL: URL?
        private var documentID: UUID
        private var synchronizedScrolling = false
        private var ready = false
        private var pendingMarkdown = ""
        private var pendingTheme: AppTheme = .system
        private var editorSourceLocation: Int?
        private var workItem: DispatchWorkItem?
        private var headingObserver: NSObjectProtocol?
        private var editorScrollObserver: NSObjectProtocol?

        init(documentID: UUID) {
            self.documentID = documentID
            super.init()
            headingObserver = NotificationCenter.default.addObserver(
                forName: .previewScrollToHeading,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let id = notification.userInfo?["id"] as? String else { return }
                self?.scrollToHeading(id)
            }
            editorScrollObserver = NotificationCenter.default.addObserver(
                forName: .editorScrollPositionDidChange,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self,
                      self.synchronizedScrolling,
                      let location = MarkdownScrollSync.sourceLocation(
                        from: notification,
                        documentID: self.documentID
                      ) else { return }
                self.editorSourceLocation = location
                self.applyEditorScrollPosition()
            }
        }

        deinit {
            workItem?.cancel()
            if let headingObserver { NotificationCenter.default.removeObserver(headingObserver) }
            if let editorScrollObserver { NotificationCenter.default.removeObserver(editorScrollObserver) }
        }

        func updateContext(documentID: UUID, synchronizedScrolling: Bool) {
            if self.documentID != documentID {
                self.documentID = documentID
                editorSourceLocation = nil
            }
            self.synchronizedScrolling = synchronizedScrolling
            if !synchronizedScrolling {
                editorSourceLocation = nil
            }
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
            var inkstoneScrollFrame = 0;
            var inkstoneSuppressScrollUntil = 0;
            var inkstoneLastReportedLocation = -1;

            function inkstoneSourceAnchors() {
              return Array.from(document.querySelectorAll('[data-source-location]'))
                .map(element => ({
                  location: Number(element.dataset.sourceLocation),
                  y: element.getBoundingClientRect().top + window.scrollY
                }))
                .filter(anchor => Number.isFinite(anchor.location) && Number.isFinite(anchor.y));
            }

            function inkstoneSourceLocationAtViewport() {
              const anchors = inkstoneSourceAnchors();
              if (!anchors.length) return 0;
              const guideY = window.scrollY + Math.min(96, window.innerHeight * 0.2);
              let previous = anchors[0];
              let next = anchors[anchors.length - 1];
              for (let index = 0; index < anchors.length; index++) {
                if (anchors[index].y >= guideY) {
                  next = anchors[index];
                  previous = index > 0 ? anchors[index - 1] : next;
                  break;
                }
                previous = anchors[index];
              }
              const distance = next.y - previous.y;
              if (Math.abs(distance) < 1) return previous.location;
              const progress = Math.max(0, Math.min(1, (guideY - previous.y) / distance));
              return previous.location + (next.location - previous.location) * progress;
            }

            window.inkstoneScrollToSource = function(location) {
              const anchors = inkstoneSourceAnchors()
                .sort((left, right) => left.location - right.location || left.y - right.y);
              if (!anchors.length) return;
              let previous = anchors[0];
              let next = anchors[anchors.length - 1];
              for (let index = 0; index < anchors.length; index++) {
                if (anchors[index].location >= location) {
                  next = anchors[index];
                  previous = index > 0 ? anchors[index - 1] : next;
                  break;
                }
                previous = anchors[index];
              }
              const sourceDistance = next.location - previous.location;
              const progress = Math.abs(sourceDistance) < 1
                ? 0
                : Math.max(0, Math.min(1, (location - previous.location) / sourceDistance));
              const targetY = previous.y + (next.y - previous.y) * progress;
              inkstoneSuppressScrollUntil = performance.now() + 140;
              window.scrollTo(0, Math.max(0, targetY - Math.min(96, window.innerHeight * 0.2)));
            };

            window.inkstoneScrollToHeading = function(id) {
              const element = document.getElementById(id);
              if (!element) return;
              inkstoneSuppressScrollUntil = performance.now() + 520;
              element.scrollIntoView({behavior:'smooth', block:'start'});
            };

            window.addEventListener('scroll', function() {
              if (performance.now() < inkstoneSuppressScrollUntil) return;
              if (inkstoneScrollFrame) cancelAnimationFrame(inkstoneScrollFrame);
              inkstoneScrollFrame = requestAnimationFrame(function() {
                const location = Math.max(0, Math.round(inkstoneSourceLocationAtViewport()));
                if (Math.abs(location - inkstoneLastReportedLocation) < 2) return;
                inkstoneLastReportedLocation = location;
                window.webkit?.messageHandlers?.inkstoneScroll?.postMessage({location});
              });
            }, {passive:true});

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

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == Self.scrollMessageName,
                  synchronizedScrolling,
                  let body = message.body as? [String: Any],
                  let location = body["location"] as? NSNumber else { return }
            editorSourceLocation = nil
            NotificationCenter.default.post(
                name: .previewScrollPositionDidChange,
                object: nil,
                userInfo: MarkdownScrollSync.userInfo(
                    documentID: documentID,
                    sourceLocation: max(0, location.intValue)
                )
            )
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
            webView.evaluateJavaScript("window.inkstoneRender('\(encoded)', '\(theme)')") { [weak self] _, _ in
                self?.applyEditorScrollPosition()
            }
        }

        private func scrollToHeading(_ id: String) {
            guard ready else { return }
            let escaped = id.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            webView?.evaluateJavaScript("window.inkstoneScrollToHeading('\(escaped)')")
        }

        private func applyEditorScrollPosition() {
            guard ready,
                  synchronizedScrolling,
                  let location = editorSourceLocation else { return }
            webView?.evaluateJavaScript("window.inkstoneScrollToSource(\(location))")
        }
    }
}
