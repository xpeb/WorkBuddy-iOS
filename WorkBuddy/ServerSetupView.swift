import SwiftUI

struct ServerSetupView: View {

    @Bindable var model: BrowserModel
    @Binding var showScanner: Bool

    @State private var address: String = ""
    @State private var errorText: String?
    @FocusState private var addressFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                    .padding(.top, 46)
                    .padding(.bottom, 34)

                entryCard

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.top, 10)
                        .transition(.opacity)
                }

                if !model.settings.recentURLs.isEmpty {
                    recentSection
                        .padding(.top, 26)
                }

                hintCard
                    .padding(.top, 26)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 40)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            LinearGradient(colors: [Color.accentColor.opacity(0.10), Color(uiColor: .systemBackground)],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        }
        .onAppear {
            if address.isEmpty {
                address = model.settings.serverURL.isEmpty
                    ? (model.settings.recentURLs.first ?? "")
                    : model.settings.serverURL
            }
        }
    }

    // MARK: 头部

    private var header: some View {
        VStack(spacing: 14) {
            Image("AppLogo")
                .resizable()
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                }
                .shadow(color: Color.accentColor.opacity(0.35), radius: 18, y: 10)

            VStack(spacing: 6) {
                Text("WorkBuddy")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("网关控制台 · iOS 原生外壳")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 地址输入

    private var entryCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("192.168.1.10:8788", text: $address)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($addressFocused)
                    .onSubmit { connect() }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(addressFocused ? Color.accentColor : Color.primary.opacity(0.07),
                                  lineWidth: addressFocused ? 1.5 : 0.5)
            }

            Button(action: connect) {
                Text("连接控制台")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 13))

            Button {
                addressFocused = false
                showScanner = true
            } label: {
                Label("扫描二维码配置", systemImage: "qrcode.viewfinder")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 13))

            Button {
                model.settings.useLocalGateway = true
                model.startLocalGateway(force: true)
            } label: {
                Label("用 App 内嵌的本机网关", systemImage: "iphone.gen3")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 13))
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.06), radius: 18, y: 8)
    }

    // MARK: 最近使用

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("最近使用")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                ForEach(model.settings.recentURLs, id: \.self) { url in
                    Button {
                        address = url
                        connect()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Text(url)
                                .font(.system(size: 14, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if url != model.settings.recentURLs.last {
                        Divider().padding(.leading, 38)
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: 提示

    private var hintCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("局域网连接说明", systemImage: "wifi")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)

            Text("手机与运行网关的电脑需要连同一个 Wi-Fi。在电脑上执行 start-wb-proxy-lan（Windows 用 .bat，macOS/Linux 用 .sh）后，用电脑的局域网 IP + 8788 端口访问，例如 http://192.168.1.10:8788。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: 动作

    private func connect() {
        addressFocused = false
        guard model.connect(to: address) else {
            withAnimation(.easeInOut(duration: 0.2)) {
                errorText = "地址格式不正确，示例：192.168.1.10:8788 或 http://nas.local:8788"
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            errorText = nil
        }
    }
}
