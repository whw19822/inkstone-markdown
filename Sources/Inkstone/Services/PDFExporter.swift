import Foundation
import WebKit

@MainActor
final class PDFExporter: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var destination: URL?
    private var completion: ((Result<Void, Error>) -> Void)?

    func export(
        html: String,
        baseURL: URL?,
        to destination: URL,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        self.destination = destination
        self.completion = completion
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 794, height: 1123))
        webView.navigationDelegate = self
        self.webView = webView
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.createPDF(configuration: WKPDFConfiguration()) { [weak self] result in
            guard let self, let destination = self.destination else { return }
            do {
                let data = try result.get()
                try data.write(to: destination, options: .atomic)
                self.finish(.success(()))
            } catch {
                self.finish(.failure(error))
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    private func finish(_ result: Result<Void, Error>) {
        completion?(result)
        completion = nil
        destination = nil
        webView = nil
    }
}
