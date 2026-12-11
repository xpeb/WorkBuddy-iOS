import Foundation

/// 进程内嵌的本机网关（CPython + workbuddy2api-hub）
enum LocalGateway {

    static let port: Int = 8788

    static var baseURL: URL {
        URL(string: "http://127.0.0.1:\(port)/")!
    }

    static var displayAddress: String {
        "127.0.0.1:\(port)"
    }

    static func start() {
        WBGateway.start(withPort: port)
    }

    static var isRuntimeReady: Bool {
        WBGateway.isInitialized()
    }

    static var lastError: String? {
        WBGateway.lastError()
    }

    /// 单次健康检查：看板首页能返回 200 即认为网关就绪
    static func checkOnce(timeout: TimeInterval = 3) async -> Bool {
        var request = URLRequest(url: baseURL)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                return true
            }
        } catch {
            return false
        }
        return false
    }

    /// 轮询直到网关可用（首次启动要导入 60+ 个 Python 模块，数十秒是正常的）
    static func waitUntilReady(timeout: TimeInterval = 180) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await checkOnce(timeout: 3) {
                return true
            }
            if let message = lastError, !message.isEmpty {
                return false
            }
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        return false
    }
}
