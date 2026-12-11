# WorkBuddy for iOS

[![Build IPA](https://github.com/xpeb/WorkBuddy-iOS/actions/workflows/build.yml/badge.svg)](https://github.com/xpeb/WorkBuddy-iOS/actions/workflows/build.yml)

> **自动构建**：每次推送到 `main` 都会在 GitHub Actions 的 macOS 上编译并打包 **未签名 IPA**，产物在
> [Releases → latest](https://github.com/xpeb/WorkBuddy-iOS/releases/tag/latest)，
> 或从 Actions 运行的 Artifacts 下载。未签名 IPA 需要自行重签名（Sideloadly / AltStore 用 Apple ID 签，或用开发者证书重签）才能装到手机。

一个 Swift + SwiftUI + WKWebView 的原生 App，把 **workbuddy2api-hub** 整个网关（CPython 3.13 + Python 源码）**内嵌进 App**：
启动后网关直接在本机 `127.0.0.1:8788` 跑起来，控制台就在 App 里打开——**不需要电脑、不需要局域网**，飞机上也能用。
同时保留「远程模式」，可切到别处的网关地址。使用 **iOS 27 SDK** 构建，最低支持 iOS 18.4。

![App 图标](WorkBuddy/Assets.xcassets/AppIcon.appiconset/AppIcon.png)

---

## 1. 功能一览

| 能力 | 说明 |
| --- | --- |
| **本机网关（默认）** | App 进程内嵌 CPython 3.13 + 网关源码，启动即在 `127.0.0.1:8788` 服务，完全离线可用 |
| 远程模式 | 可切换到外部网关地址，支持 `192.168.1.10:8788` 简写，自动补 `http://` |
| 二维码配置 | 摄像头扫码，直接把网关地址填进去（也支持 `workbuddy://open?url=...`） |
| 最近使用 | 保存最近 8 个地址，一键切换（家里 / 公司 / 穿透地址） |
| 登录态保持 | 持久化 Cookie 与 LocalStorage，看板密码登录一次即可 |
| 导航条 | 后退 / 前进 / 刷新 / 回首页 / 设置，浮在底部，不挡内容 |
| 下拉刷新 | 原生 UIRefreshControl |
| 顶部进度条 | 跟随 `estimatedProgress` |
| 桌面版 UA | 看板按宽屏排版时可开启，自动重载 |
| 自签名 HTTPS | 设置里可信任自建网关的证书（默认关闭） |
| 弹窗兼容 | JS `alert / confirm / prompt`、`window.open`、OAuth 跳转都留在 App 内，保证回调落到本机网关 |
| 上传 | `<input type="file">` 接系统文件选择器（导入账号、订阅等） |
| 下载 | 看板导出文件走 `WKDownload`，保存到 App 的 Documents/Downloads 并弹出分享面板 |
| 外部协议 | `tel:` / `mailto:` / 其它 scheme 交给系统 |
| 屏幕常亮 | 盯任务进度时可开 |
| 断线兜底 | 连接失败显示可读原因（端口没开 / 超时 / 证书 / 无网络），一键重试或改地址 |
| 数据维护 | 清除 Cookie/缓存、重置 App |

---

## 2. 工程结构

```
WorkBuddy/
├─ WorkBuddy.xcodeproj/            # 可直接双击打开的工程（objectVersion 77，文件系统同步组）
│  └─ xcshareddata/xcschemes/WorkBuddy.xcscheme
├─ WorkBuddy-Info.plist            # ATS 允许局域网 http、相机/本地网络权限、启动屏
├─ project.yml                     # 备用：XcodeGen 生成工程（brew install xcodegen && xcodegen generate）
├─ scripts/build.sh                # 命令行构建
└─ WorkBuddy/
   ├─ WorkBuddyApp.swift           # @main，深链 workbuddy://
   ├─ ContentView.swift            # 主界面 + 悬浮工具栏 + 错误覆盖层
   ├─ WebViewContainer.swift       # WKWebView 封装：KVO、下载、上传、弹窗、证书
   ├─ BrowserModel.swift           # @Observable 状态 + 设置持久化 + 地址解析
   ├─ ServerSetupView.swift        # 首次配置页
   ├─ SettingsView.swift           # 设置页
   ├─ QRScannerView.swift          # AVFoundation 二维码扫描
   ├─ UIKitPod.swift               # 顶层控制器 / 分享面板工具
   └─ Assets.xcassets/             # AppIcon、AppLogo、AccentColor、LaunchBackground
```

---

## 3. 构建（需要一台 Mac + Xcode 27）

```bash
# 1) 打开
open WorkBuddy.xcodeproj

# 2) 选 WorkBuddy target → Signing & Capabilities
#    Team 选自己的 Apple ID / 开发者团队，Bundle Identifier 改成你自己的（默认 com.minis.workbuddy.webview）
# 3) 选真机运行（免费账号 7 天签名，付费账号 1 年）
```

命令行构建（先拉运行时，约 130 MB，不入库）：

```bash
./scripts/fetch-vendor.sh
```

```bash
# 模拟器（无需签名）
chmod +x scripts/build.sh
./scripts/build.sh simulator

# 真机（需要 DEV_TEAM）
DEVELOPMENT_TEAM=ABCDE12345 ./scripts/build.sh "你的 iPhone 名称"

# 打 IPA（可选）
xcodebuild -project WorkBuddy.xcodeproj -scheme WorkBuddy -configuration Release \
  -destination generic/platform=iOS archive -archivePath build/WorkBuddy.xcarchive
```

> 工程用的是 Xcode 16+ 的「文件系统同步组」，往 `WorkBuddy/` 里丢新 `.swift` 文件会自动进编译，不用手动 Add Files。
> 如果 Xcode 提示工程无法打开（旧版本 Xcode），用 `xcodegen generate` 依据 `project.yml` 重新生成即可。

### 3.1 用 GitHub Actions 编译（无需本地 Mac）

工作流 `.github/workflows/build.yml` 会在 `macos-latest` 上自动挑最新的 Xcode／iOS SDK，`CODE_SIGNING_ALLOWED=NO` 出未签名 archive，再打成 `WorkBuddy-unsigned.ipa`：

| 触发 | 结果 |
| --- | --- |
| push 到 `main` | 更新滚动预发布 `latest`（文件名 `WorkBuddy-unsigned.ipa`），不算正式版本 |
| 推送 `v*` 标签 | **正式 Release**：标题 `WorkBuddy v1.0.0`，资产 `WorkBuddy-1.0.0-unsigned.ipa`，`MARKETING_VERSION` 取自标签，更新日志自动从上一个标签以来的提交生成，并标记为 Latest |
| Actions 页面手动 Run | 同上，按 `main` 处理 |

发一个正式版：

```bash
git tag v1.0.0          # 版本号随意，v 前缀必须有
git push origin v1.0.0
```

推送后 Actions 里会出现名为 `Build IPA` 的运行，跑完在 [Releases](https://github.com/xpeb/WorkBuddy-iOS/releases) 就能看到正式版；滚动构建仍是预发布，不会被标成 Latest。

安装未签名 IPA 的三种方式：

1. **Sideloadly / AltStore / SideStore**：电脑或手机端用你的 Apple ID 免费签名（7 天有效期，可自动续签）
2. **开发者证书重签**：`codesign` + 描述文件，或用 Fastlane `sigh` / ReSign
3. **TrollStore**（仅支持的系统版本）或越狱设备直接安装

要出**已签名**的 IPA，需要在仓库里放证书（`p12` + `mobileprovision`）到 Actions Secrets，并改用 `-exportArchive`，这属于把签名私钥托管给 GitHub，一般不建议；用自己的 Mac/Xcode 直接装更省事。

---

## 4. 本机网关（默认模式）

启动 App → 显示「正在启动本机网关」→ 内嵌 Python 把 `wb_proxy.py` 跑起来 → WebView 打开 `http://127.0.0.1:8788/`。

- **体积**：IPA 约 22 MB（解包 ~82 MB，其中 CPython 标准库 50 MB、`Python.framework` 7.6 MB）
- **启动耗时**：模拟器实测约 2 秒；真机首次启动通常 3–10 秒（要导入 60+ 个 Python 模块）
- **数据目录**：`Documents/gateway/`，账号、用量、日志都写在这里；删除 App 会一起清掉
- **运行时**：BeeWare [Python-Apple-support](https://github.com/beeware/Python-Apple-support) 的 `Python.xcframework`（3.13-b19），CI 构建时下载到 `Vendor/`，不入库
- **限制**：iOS 会在 App 退到后台后暂停进程，回到前台自动恢复；App 被系统杀掉后，下次打开重新启动网关（数据还在）

想改成连外部网关：设置 →「使用 App 内嵌网关」关掉，填地址即可；也可以随时再打开。

> 内嵌的是**未修改的上游网关代码**（构建时从 `niyouqianma/workbuddy2api-hub` 拉取），升级网关只需重新构建 App。

## 5. 首次配置（远程模式）

1. 在电脑上启动网关，并且要**局域网可见**：
   - Windows：双击 `start-wb-proxy-lan.bat`
   - macOS / Linux：`./start-wb-proxy-lan.sh`（默认端口 8788）
   - 如果只跑了 `start-wb-proxy`，它可能只监听 127.0.0.1，手机连不上
2. 查电脑的局域网 IP（Windows `ipconfig`，macOS `ipconfig getifaddr en0`，Linux `ip addr`）。
3. App 里填 `192.168.x.x:8788` → 连接 → 输入看板密码（默认 `admin`）。
4. 手机和电脑必须在同一 Wi-Fi；手机开着 VPN 时，访问局域网 IP 可能被路由走掉，必要时在 iOS 设置里给该 Wi-Fi 关闭 VPN 或配置分流。

---

## 6. 常见问题

**连不上 / 一直转圈**
- 先用手机的 Safari 直接访问 `http://电脑IP:8788/`。Safari 也不通 → 是网关或防火墙问题，不是 App 问题。
- macOS 防火墙、Windows 防火墙要放行 Python 或 8788 端口；`start-wb-proxy-lan` 一般会帮你加规则。
- 电脑和手机不在同一个网段（比如电脑连热点、手机连公司 Wi-Fi）也不行。

**HTTPS 自建证书报错**
设置 → 连接与安全 → 打开「信任自签名证书」，然后回首页刷新。

**OAuth 添加账号时跳走了**
默认所有 `window.open` / 新窗口都留在同一个 WebView 里加载，这样授权回调还会回到本机网关。如果打开了「站外链接用 Safari 打开」，OAuth 请临时关掉它。

**上传按钮点了没反应**
看板里 `<input type="file">` 会弹系统文件选择器（从「文件」里选，不是相册）。需要传截图时先把图片存到「文件」App。

**下载的文件在哪**
App 沙盒 `Documents/Downloads/`，下载完会自动弹出分享面板，可存到「文件」或 AirDrop 到电脑。

**想改 App 名字 / 图标**
`WorkBuddy-Info.plist` 的 `CFBundleDisplayName`、`Assets.xcassets/AppIcon.appiconset/`。

---

## 7. 说明

- 这是一个**外壳**：控制台本身的界面、逻辑、接口都在 `workbuddy2api-hub` 仓库里，服务端起什么版本，App 里就是什么版本，不用跟着发版。
- 工程没有第三方依赖，纯系统框架（SwiftUI / WebKit / AVFoundation）。
- 如果后续要加「局域网自动发现网关」（Bonjour/mDNS），可以在这里接 `NWBrowser`，`Info.plist` 已经预留了 `NSBonjourServices`。
