import Foundation
import Observation
import SwiftUI
import WebKit

// MARK: - 设置

struct ServerSettings: Codable, Equatable {
    var serverURL: String = ""
    var recentURLs: [String] = []
    var desktopMode: Bool = false
    var trustSelfSigned: Bool = false
    var keepScreenOn: Bool = false
    var openExternalLinksInSafari: Bool = false
    /// 使用 App 内嵌的本机网关（127.0.0.1:8788）
    var useLocalGateway: Bool = true

    static let storageKey = "workbuddy.settings.v2"

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        serverURL = try container.decodeIfPresent(String.self, forKey: .serverURL) ?? ""
        recentURLs = try container.decodeIfPresent([String].self, forKey: .recentURLs) ?? []
        desktopMode = try container.decodeIfPresent(Bool.self, forKey: .desktopMode) ?? false
        trustSelfSigned = try container.decodeIfPresent(Bool.self, forKey: .trustSelfSigned) ?? false
        keepScreenOn = try container.decodeIfPresent(Bool.self, forKey: .keepScreenOn) ?? false
        openExternalLinksInSafari = try container.decodeIfPresent(Bool.self, forKey: .openExternalLinksInSafari) ?? false
        useLocalGateway = try container.decodeIfPresent(Bool.self, forKey: .useLocalGateway) ?? true
    }

    static func load() -> ServerSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let value = try? JSONDecoder().decode(ServerSettings.self, from: data)
        else { return ServerSettings() }
        return value
    }

    func store() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

// MARK: - 浏览器模型

@Observable
final class BrowserModel {

    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    var settings = ServerSettings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.store()
            applySettingsToRuntime()
        }
    }

    // 由 WKWebView KVO 回填的界面状态
    var progress: Double = 0
    var isLoading: Bool = false
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var pageTitle: String = ""
    var currentURLString: String = ""
    var errorMessage: String?

    /// 本机网关启动状态
    var gatewayState: GatewayState = .idle

    /// 每连一次服务器递增，WebView 据此执行一次加载
    var loadToken: Int = 0
    /// 待加载地址（与 loadToken 配套）
    @ObservationIgnored var pendingURL: URL?

    @ObservationIgnored weak var webView: WKWebView?

    // MARK: 派生状态

    var hasServer: Bool { settings.useLocalGateway || Self.parseURL(settings.serverURL) != nil }

    var homeURL: URL? {
        if settings.useLocalGateway { return LocalGateway.baseURL }
        return Self.parseURL(settings.serverURL)
    }

    var serverHostLabel: String {
        if settings.useLocalGateway { return "本机 " + LocalGateway.displayAddress }
        guard let url = Self.parseURL(settings.serverURL) else { return "未配置" }
        return url.host.map { "\($0)\(url.port.map { ":\($0)" } ?? "")" } ?? url.absoluteString
    }

    // MARK: 地址解析

    static func parseURL(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // 允许直接输入 192.168.1.10:8788
        if !text.contains("://") {
            text = "http://" + text
        }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty
        else { return nil }
        if components.path.isEmpty { components.path = "/" }
        return components.url
    }

    // MARK: 生命周期

    func bootstrap() {
        applySettingsToRuntime()
        if settings.useLocalGateway {
            startLocalGateway()
        } else if loadToken == 0, let url = homeURL {
            load(url)
        }
    }

    /// 启动 App 内嵌的 Python 网关，等它就绪后加载看板
    func startLocalGateway(force: Bool = false) {
        guard settings.useLocalGateway else { return }
        if !force {
            if case .starting = gatewayState { return }
            if case .ready = gatewayState { return }
        }
        gatewayState = .starting
        LocalGateway.start()

        Task { @MainActor in
            let ready = await LocalGateway.waitUntilReady()
            if ready {
                self.gatewayState = .ready
                self.load(LocalGateway.baseURL)
            } else {
                let detail = LocalGateway.lastError ?? "本机网关启动超时"
                self.gatewayState = .failed(detail)
            }
        }
    }

    /// 关掉内嵌网关，改用远程地址（会清掉本机服务状态）
    func switchToRemote(_ address: String? = nil) {
        settings.useLocalGateway = false
        gatewayState = .idle
        if let address, !address.isEmpty {
            _ = connect(to: address)
        } else if let url = Self.parseURL(settings.serverURL) {
            load(url)
        }
    }

    func applySettingsToRuntime() {
        applyUserAgent()
        applyKeepAwake()
    }

    func applyUserAgent() {
        guard let webView else { return }
        let desired = settings.desktopMode ? Self.desktopUserAgent : nil
        if webView.customUserAgent != desired {
            webView.customUserAgent = desired
        }
    }

    func applyKeepAwake() {
        let on = settings.keepScreenOn
        Task { @MainActor in
            UIApplication.shared.isIdleTimerDisabled = on
        }
    }

    // MARK: 连接 / 导航

    @discardableResult
    func connect(to raw: String) -> Bool {
        guard let url = Self.parseURL(raw) else { return false }
        var updated = settings
        updated.useLocalGateway = false
        updated.serverURL = url.absoluteString
        var recents = updated.recentURLs.filter { $0 != url.absoluteString }
        recents.insert(url.absoluteString, at: 0)
        updated.recentURLs = Array(recents.prefix(8))
        settings = updated
        errorMessage = nil
        load(url)
        return true
    }

    func load(_ url: URL) {
        pendingURL = url
        loadToken &+= 1
        errorMessage = nil
        isLoading = true
    }

    func reload() {
        errorMessage = nil
        guard let webView else {
            if let homeURL { load(homeURL) }
            return
        }
        if webView.url == nil, let homeURL {
            load(homeURL)
        } else {
            webView.reload()
        }
    }

    func retry() {
        errorMessage = nil
        guard let webView else {
            if let homeURL { load(homeURL) }
            return
        }
        if let url = webView.url {
            uiReload(webView, url: url)
        } else if let homeURL {
            load(homeURL)
        }
    }

    private func uiReload(_ webView: WKWebView, url: URL) {
        webView.load(URLRequest(url: url))
    }

    func goBack() {
        guard let webView, webView.canGoBack else { return }
        errorMessage = nil
        webView.goBack()
    }

    func goForward() {
        guard let webView, webView.canGoForward else { return }
        errorMessage = nil
        webView.goForward()
    }

    func goHome() {
        guard let url = homeURL else { return }
        if let webView, webView.url == url {
            webView.reload()
        } else {
            load(url)
        }
    }

    func handleDeepLink(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "workbuddy" {
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if let target = components?.queryItems?.first(where: { $0.name == "url" })?.value {
                connect(to: target)
            }
            return
        }
        if scheme == "http" || scheme == "https" {
            connect(to: url.absoluteString)
        }
    }

    // MARK: 数据清理

    func clearWebsiteData(completion: (() -> Void)? = nil) {
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                completion?()
            }
        }
    }

    func resetEverything() {
        settings = ServerSettings()
        clearWebsiteData()
    }
}

// MARK: - 本机网关状态

enum GatewayState: Equatable {
    case idle
    case starting
    case ready
    case failed(String)
}
