import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - WKWebView 封装

struct WebViewContainer: UIViewRepresentable {

    let model: BrowserModel
    let loadToken: Int
    let pendingURL: URL?

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.applicationNameForUserAgent = "WorkBuddyWeb/1.0 iOS"

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .systemBackground
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.scrollView.keyboardDismissMode = .interactive
        #if DEBUG
        webView.isInspectable = true   // Xcode 里可用 Safari 开发者工具调试页面
        #endif

        let refreshControl = UIRefreshControl()
        refreshControl.tintColor = .secondaryLabel
        refreshControl.addTarget(context.coordinator,
                                 action: #selector(Coordinator.refreshPulled(_:)),
                                 for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        context.coordinator.attach(webView: webView)
        model.webView = webView
        model.applySettingsToRuntime()

        if let pendingURL {
            context.coordinator.markLoaded(token: loadToken)
            webView.load(URLRequest(url: pendingURL))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        model.webView = webView
        context.coordinator.applySettings()
        if context.coordinator.lastLoadedToken != loadToken, let pendingURL {
            context.coordinator.markLoaded(token: loadToken)
            webView.load(URLRequest(url: pendingURL))
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, UIDocumentPickerDelegate {

        private let model: BrowserModel
        private weak var webView: WKWebView?
        private var observations: [NSKeyValueObservation] = []
        private var uploadCompletion: (([URL]?) -> Void)?
        private var downloadDestinations: [WKDownload: URL] = [:]

        var lastLoadedToken = -1

        init(model: BrowserModel) {
            self.model = model
        }

        func attach(webView: WKWebView) {
            self.webView = webView
            observations = [
                webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] view, _ in
                    self?.model.progress = view.estimatedProgress
                },
                webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] view, _ in
                    self?.model.isLoading = view.isLoading
                    if !view.isLoading {
                        self?.model.progress = 0
                        view.scrollView.refreshControl?.endRefreshing()
                    }
                },
                webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] view, _ in
                    self?.model.canGoBack = view.canGoBack
                },
                webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] view, _ in
                    self?.model.canGoForward = view.canGoForward
                },
                webView.observe(\.title, options: [.initial, .new]) { [weak self] view, _ in
                    self?.model.pageTitle = view.title ?? ""
                },
                webView.observe(\.url, options: [.initial, .new]) { [weak self] view, _ in
                    self?.model.currentURLString = view.url?.absoluteString ?? ""
                }
            ]
        }

        func markLoaded(token: Int) {
            lastLoadedToken = token
        }

        func applySettings() {
            guard let webView else { return }
            let desired = model.settings.desktopMode ? BrowserModel.desktopUserAgent : nil
            if webView.customUserAgent != desired {
                webView.customUserAgent = desired
            }
        }

        @objc func refreshPulled(_ sender: UIRefreshControl) {
            guard let webView else { return }
            if webView.url != nil {
                webView.reload()
            } else if let home = model.homeURL {
                webView.load(URLRequest(url: home))
            }
        }

        // MARK: 导航

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.isLoading = false
            model.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                     completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                  model.settings.trustSelfSigned,
                  let trust = challenge.protectionSpace.serverTrust
            else {
                completionHandler(.performDefaultHandling, nil)
                return
            }
            completionHandler(.useCredential, URLCredential(trust: trust))
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            switch (url.scheme ?? "").lowercased() {
            case "http", "https", "about", "data", "blob", "file":
                if navigationAction.shouldPerformDownload {
                    decisionHandler(.download)
                } else {
                    decisionHandler(.allow)
                }
            case "javascript":
                decisionHandler(.allow)
            default:
                Task { @MainActor in
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if navigationResponse.canShowMIMEType {
                decisionHandler(.allow)
            } else {
                decisionHandler(.download)
            }
        }

        // MARK: 新窗口 / OAuth 弹窗

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let url = navigationAction.request.url else { return nil }
            let scheme = (url.scheme ?? "").lowercased()
            if scheme == "http" || scheme == "https" {
                let sameHost = url.host == webView.url?.host || webView.url == nil
                if model.settings.openExternalLinksInSafari && !sameHost {
                    Task { @MainActor in
                        UIApplication.shared.open(url, options: [:], completionHandler: nil)
                    }
                } else {
                    // 保持同一个 WebView：OAuth 回跳会回到本机网关，会话/Cookie 才能续上
                    webView.load(navigationAction.request)
                }
            } else {
                Task { @MainActor in
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }
            return nil
        }

        // MARK: JS 弹窗

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
            Task { @MainActor in
                if !UIKitPod.present(alert) { completionHandler() }
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            Task { @MainActor in
                if !UIKitPod.present(alert) { completionHandler(false) }
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void) {
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { field in field.text = defaultText }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            Task { @MainActor in
                if !UIKitPod.present(alert) { completionHandler(nil) }
            }
        }

        // MARK: 文件上传（控制台的导入按钮）

        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
            uploadCompletion = completionHandler
            Task { @MainActor in
                let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
                picker.allowsMultipleSelection = parameters.allowsMultipleSelection
                picker.delegate = self
                if !UIKitPod.present(picker) {
                    self.uploadCompletion = nil
                    completionHandler(nil)
                }
            }
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            uploadCompletion?(urls)
            uploadCompletion = nil
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            uploadCompletion?(nil)
            uploadCompletion = nil
        }

        // MARK: 下载

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let fileManager = FileManager.default
            guard let base = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
                completionHandler(nil)
                return
            }
            let folder = base.appendingPathComponent("Downloads", isDirectory: true)
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

            let rawName = suggestedFilename.isEmpty ? "workbuddy-download" : suggestedFilename
            let safeName = rawName.replacingOccurrences(of: "/", with: "-")
            let ext = (safeName as NSString).pathExtension
            let stem = (safeName as NSString).deletingPathExtension

            var target = folder.appendingPathComponent(safeName)
            var counter = 1
            while fileManager.fileExists(atPath: target.path) {
                let name = ext.isEmpty ? "\(stem)-\(counter)" : "\(stem)-\(counter).\(ext)"
                target = folder.appendingPathComponent(name)
                counter += 1
            }

            downloadDestinations[download] = target
            completionHandler(target)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let url = downloadDestinations.removeValue(forKey: download) else { return }
            Task { @MainActor in
                UIKitPod.share(url)
            }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            downloadDestinations.removeValue(forKey: download)
            model.errorMessage = "下载失败：\(error.localizedDescription)"
        }

        // MARK: 错误提示

        private func report(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
            if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
            model.isLoading = false
            model.errorMessage = Self.friendlyMessage(for: nsError)
        }

        static func friendlyMessage(for error: NSError) -> String {
            if error.domain == NSURLErrorDomain {
                switch error.code {
                case NSURLErrorCannotConnectToHost:
                    return "连不上服务器。请确认网关已启动（start-wb-proxy-lan），地址和端口填的是运行网关那台电脑的 IP。"
                case NSURLErrorTimedOut:
                    return "连接超时。请确认手机与电脑在同一个 Wi-Fi，且系统防火墙放行了 8788 端口。"
                case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                    return "找不到这个主机名，请检查地址是否填写正确。"
                case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                    return "网络不可用，请检查 Wi-Fi / VPN 连接。"
                case NSURLErrorServerCertificateUntrusted, NSURLErrorSecureConnectionFailed:
                    return "HTTPS 证书不被信任。如果这是自建网关，可在设置中开启“信任自签名证书”。"
                default:
                    break
                }
            }
            return error.localizedDescription
        }
    }
}
