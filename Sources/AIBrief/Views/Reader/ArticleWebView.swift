import SwiftUI
import WebKit
import AIBriefCore

@MainActor
@Observable
public final class WebViewController {
    public var canGoBack = false
    public var canGoForward = false
    public var loadError: String? = nil

    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored var currentURL: URL?

    public init() {}

    public func goBack() {
        webView?.goBack()
    }

    public func goForward() {
        webView?.goForward()
    }

    public func reload() {
        loadError = nil
        if webView?.url != nil {
            webView?.reload()
        } else if let currentURL, HTMLUtilities.isWebURL(currentURL) {
            webView?.load(URLRequest(url: currentURL))
        }
    }
}

public struct ArticleWebView: NSViewRepresentable {
    let url: URL
    var controller: WebViewController

    public init(url: URL, controller: WebViewController) {
        self.url = url
        self.controller = controller
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.attach(webView)
        context.coordinator.loadIfNeeded(url, on: webView)
        return webView
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.loadIfNeeded(url, on: webView)
    }

    public static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.detach(webView)
    }

    @MainActor
    public final class Coordinator: NSObject, WKNavigationDelegate {
        private let controller: WebViewController
        private var lastLoadedURL: URL?
        private var observations: [NSKeyValueObservation] = []

        init(controller: WebViewController) {
            self.controller = controller
        }

        func attach(_ webView: WKWebView) {
            controller.webView = webView
            observations = [
                webView.observe(\.canGoBack, options: [.new]) { [weak self, weak webView] _, _ in
                    Task { @MainActor in
                        guard let self, let webView else { return }
                        self.controller.canGoBack = webView.canGoBack
                    }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak self, weak webView] _, _ in
                    Task { @MainActor in
                        guard let self, let webView else { return }
                        self.controller.canGoForward = webView.canGoForward
                    }
                }
            ]
        }

        func detach(_ webView: WKWebView) {
            observations.removeAll()
            webView.navigationDelegate = nil
            webView.stopLoading()
            if controller.webView === webView {
                controller.webView = nil
            }
        }

        func loadIfNeeded(_ url: URL, on webView: WKWebView) {
            guard lastLoadedURL != url else { return }
            lastLoadedURL = url
            controller.currentURL = url
            let nextError = HTMLUtilities.isWebURL(url) ? nil : "Unsupported URL scheme."
            if controller.loadError != nextError {
                Task { @MainActor [weak controller] in
                    controller?.loadError = nextError
                }
            }
            guard nextError == nil else { return }
            webView.load(URLRequest(url: url))
        }

        public func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard let targetURL = navigationAction.request.url else {
                return .cancel
            }
            let scheme = targetURL.scheme?.lowercased() ?? ""
            if scheme == "http" || scheme == "https" || scheme == "about" {
                return .allow
            }
            return .cancel
        }

        public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            controller.loadError = nil
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller.loadError = nil
            controller.canGoBack = webView.canGoBack
            controller.canGoForward = webView.canGoForward
        }

        public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleNavigationError(error, on: webView)
        }

        public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleNavigationError(error, on: webView)
        }

        private func handleNavigationError(_ error: Error, on webView: WKWebView) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            controller.loadError = error.localizedDescription
            controller.canGoBack = webView.canGoBack
            controller.canGoForward = webView.canGoForward
        }
    }
}
