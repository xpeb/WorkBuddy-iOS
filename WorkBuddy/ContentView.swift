import SwiftUI

struct ContentView: View {

    @Bindable var model: BrowserModel

    @State private var showSettings = false
    @State private var showScanner = false

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()

            if model.hasServer {
                browser
            } else {
                ServerSetupView(model: model, showScanner: $showScanner)
            }
        }
        .overlay {
            gatewayOverlay
        }
        .animation(.easeInOut(duration: 0.25), value: model.hasServer)
        .sheet(isPresented: $showSettings) {
            SettingsView(model: model)
        }
        .sheet(isPresented: $showScanner) {
            QRScannerView { code in
                handleScanned(code)
            }
        }
        .onAppear {
            model.bootstrap()
        }
        .onChange(of: model.settings.keepScreenOn) { _, _ in
            model.applyKeepAwake()
        }
        .onChange(of: model.settings.desktopMode) { _, _ in
            model.reload()
        }
    }

    // MARK: 本机网关遮罩

    @ViewBuilder
    private var gatewayOverlay: some View {
        if model.settings.useLocalGateway {
            switch model.gatewayState {
            case .starting:
                GatewayStartingOverlay()
                    .transition(.opacity)
            case .failed(let message):
                GatewayFailureOverlay(message: message,
                                      retry: { model.startLocalGateway(force: true) },
                                      useRemote: { showSettings = true })
                    .transition(.opacity)
            default:
                EmptyView()
            }
        }
    }

    // MARK: 主体

    private var browser: some View {
        WebViewContainer(model: model, loadToken: model.loadToken, pendingURL: model.pendingURL)
            .overlay(alignment: .top) { progressBar }
            .overlay {
                if let message = model.errorMessage {
                    ErrorOverlay(message: message,
                                 retry: { model.retry() },
                                 openSettings: { showSettings = true })
                        .transition(.opacity)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: 50)
            }
            .overlay(alignment: .bottom) {
                toolbar
                    .padding(.horizontal, 28)
                    .padding(.bottom, 4)
            }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: proxy.size.width * max(0.02, model.progress), height: 2.5)
                .opacity(model.isLoading ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: model.progress)
        }
        .frame(height: 2.5)
        .allowsHitTesting(false)
    }

    private var toolbar: some View {
        HStack(spacing: 2) {
            toolButton("chevron.left", enabled: model.canGoBack) { model.goBack() }
            toolButton("chevron.right", enabled: model.canGoForward) { model.goForward() }
            toolButton("arrow.clockwise", enabled: true) { model.reload() }
            toolButton("house", enabled: true) { model.goHome() }
            toolButton("gearshape", enabled: true) { showSettings = true }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
    }

    private func toolButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.3))
                .frame(width: 42, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 扫码

    private func handleScanned(_ code: String) {
        var text = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if let components = URLComponents(string: text),
           components.scheme?.lowercased() == "workbuddy",
           let target = components.queryItems?.first(where: { $0.name == "url" })?.value {
            text = target
        }
        _ = model.connect(to: text)
    }
}

// MARK: - 错误覆盖层

private struct ErrorOverlay: View {

    let message: String
    let retry: () -> Void
    let openSettings: () -> Void

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .opacity(0.96)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.secondary)

                Text("无法打开控制台")
                    .font(.headline)

                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    Button {
                        openSettings()
                    } label: {
                        Text("服务器设置")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        retry()
                    } label: {
                        Text("重试")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: 360)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.12), radius: 24, y: 10)
            .padding(24)
        }
    }
}

#Preview {
    ContentView(model: BrowserModel())
}

// MARK: - 本机网关启动中

private struct GatewayStartingOverlay: View {

    @State private var spinning = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.accentColor.opacity(0.16), Color(uiColor: .systemBackground)],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Image("AppLogo")
                    .resizable()
                    .frame(width: 74, height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .shadow(color: Color.accentColor.opacity(0.3), radius: 16, y: 8)

                ProgressView()
                    .controlSize(.regular)

                VStack(spacing: 6) {
                    Text("正在启动本机网关")
                        .font(.headline)
                    Text("首次启动要初始化内嵌的 Python 运行时\n和网关模块，大约 10–40 秒")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(28)
            .frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
            .padding(24)
        }
    }
}

// MARK: - 本机网关启动失败

private struct GatewayFailureOverlay: View {

    let message: String
    let retry: () -> Void
    let useRemote: () -> Void

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .opacity(0.97)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.orange)

                Text("本机网关没能启动")
                    .font(.headline)

                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    Button {
                        useRemote()
                    } label: {
                        Text("改用远程地址").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        retry()
                    } label: {
                        Text("重试").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: 360)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(24)
        }
    }
}
