import SwiftUI

struct SettingsView: View {

    @Bindable var model: BrowserModel

    @Environment(\.dismiss) private var dismiss

    @State private var draftAddress = ""
    @State private var showScanner = false
    @State private var showResetConfirm = false
    @State private var didClearData = false

    var body: some View {
        NavigationStack {
            Form {
                localSection
                serverSection
                if !model.settings.recentURLs.isEmpty {
                    recentSection
                }
                displaySection
                connectionSection
                maintenanceSection
                aboutSection
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                draftAddress = model.settings.serverURL
            }
            .sheet(isPresented: $showScanner) {
                QRScannerView { code in
                    draftAddress = code.trimmingCharacters(in: .whitespacesAndNewlines)
                    if model.connect(to: draftAddress) {
                        dismiss()
                    }
                }
            }
            .alert("重置 App？", isPresented: $showResetConfirm) {
                Button("取消", role: .cancel) {}
                Button("重置", role: .destructive) {
                    model.resetEverything()
                    draftAddress = ""
                    dismiss()
                }
            } message: {
                Text("会清空服务器地址、偏好设置、Cookie 与网页缓存，下次打开需要重新填写地址。")
            }
        }
    }

    // MARK: 本机网关

    private var localSection: some View {
        Section {
            Toggle(isOn: $model.settings.useLocalGateway) {
                Label("使用 App 内嵌网关", systemImage: "iphone.gen3")
            }
            .onChange(of: model.settings.useLocalGateway) { _, enabled in
                if enabled {
                    model.startLocalGateway(force: true)
                }
            }

            HStack {
                Text("网关状态")
                Spacer()
                Text(gatewayStatusText)
                    .foregroundStyle(gatewayStatusColor)
            }

            if model.settings.useLocalGateway {
                HStack {
                    Text("地址")
                    Spacer()
                    Text(LocalGateway.displayAddress)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("运行方式")
        } footer: {
            Text("开启后网关（CPython + workbuddy2api-hub）直接跑在 App 进程内，不需要电脑；关闭则连接外部服务器地址。")
                .font(.caption2)
        }
    }

    private var gatewayStatusText: String {
        switch model.gatewayState {
        case .idle: return model.settings.useLocalGateway ? "未启动" : "已关闭"
        case .starting: return "启动中…"
        case .ready: return "运行中"
        case .failed: return "启动失败"
        }
    }

    private var gatewayStatusColor: Color {
        switch model.gatewayState {
        case .ready: return .green
        case .failed: return .red
        case .starting: return .orange
        case .idle: return .secondary
        }
    }

    // MARK: 服务器

    private var serverSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .foregroundStyle(.secondary)
                TextField("192.168.1.10:8788", text: $draftAddress)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Button {
                if model.connect(to: draftAddress) {
                    dismiss()
                }
            } label: {
                Label("保存并打开", systemImage: "arrow.right.circle")
            }

            Button {
                showScanner = true
            } label: {
                Label("扫描二维码", systemImage: "qrcode.viewfinder")
            }
        } header: {
            Text("服务器")
        } footer: {
            Text("当前地址：\(model.currentURLString.isEmpty ? model.serverHostLabel : model.currentURLString)")
                .font(.caption2)
                .lineLimit(2)
        }
    }

    private var recentSection: some View {
        Section("最近使用") {
            ForEach(model.settings.recentURLs, id: \.self) { url in
                Button {
                    draftAddress = url
                    if model.connect(to: url) { dismiss() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary)
                        Text(url)
                            .font(.system(.footnote, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .foregroundStyle(.primary)
            }
        }
    }

    // MARK: 显示

    private var displaySection: some View {
        Section {
            Toggle(isOn: $model.settings.desktopMode) {
                Label("桌面版网页", systemImage: "display")
            }
            Toggle(isOn: $model.settings.keepScreenOn) {
                Label("保持屏幕常亮", systemImage: "sun.max")
            }
        } header: {
            Text("显示")
        } footer: {
            Text("控制台按桌面浏览器宽度排版时，可开启“桌面版网页”，开启后会自动重新加载。")
                .font(.caption2)
        }
    }

    // MARK: 连接

    private var connectionSection: some View {
        Section {
            Toggle(isOn: $model.settings.trustSelfSigned) {
                Label("信任自签名证书", systemImage: "lock.shield")
            }
            Toggle(isOn: $model.settings.openExternalLinksInSafari) {
                Label("站外链接用 Safari 打开", systemImage: "safari")
            }
        } header: {
            Text("连接与安全")
        } footer: {
            Text("只在访问自己搭建的 HTTPS 网关时开启证书信任；OAuth 登录窗口默认留在 App 内，避免回调丢失。")
                .font(.caption2)
        }
    }

    // MARK: 维护

    private var maintenanceSection: some View {
        Section {
            Button {
                model.clearWebsiteData {
                    model.reload()
                    didClearData = true
                }
            } label: {
                Label("清除缓存与登录状态", systemImage: "trash")
            }

            Button(role: .destructive) {
                showResetConfirm = true
            } label: {
                Label("重置 App", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("维护")
        } footer: {
            if didClearData {
                Text("已清除网页数据，登录状态需要重新输入看板密码。")
                    .font(.caption2)
            } else {
                Text("清除后需要重新登录控制台（默认密码 admin）。")
                    .font(.caption2)
            }
        }
    }

    // MARK: 关于

    private var aboutSection: some View {
        Section("关于") {
            HStack {
                Text("WorkBuddy")
                Spacer()
                Text(appVersion)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("页面标题")
                Spacer()
                Text(model.pageTitle.isEmpty ? "—" : model.pageTitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Link(destination: URL(string: "https://github.com/niyouqianma/workbuddy2api-hub")!) {
                Label("项目主页", systemImage: "link")
            }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
