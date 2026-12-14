# AGY 远程 (`antiproxy` · Android)

基于 **Kotlin + Jetpack Compose + Material 3 + AndroidX WebKit (`ProxyController`) + 纯 Go 静态守护核心 (`libxraydaemon.so`)** 实现的 **Antigravity 远程桌面会话接管 Android 客户端**（包名 `top.pengyg.antiproxy`，支持 Android 8.0+ / API 26+）。在不开启系统全局 VPN 的前提下，仅接管应用内 WebView 会话流量，提供与 iOS / 鸿蒙版本一致的沉浸式远程工作台体验。

---

## 核心特性

1. **应用级免系统 VPN 独立代理隧道（零 NDK / CGO 依赖）**
   - 原生核心 `xray-daemon` 使用 `CGO_ENABLED=0 GOOS=linux` 纯 Go 静态交叉编译为 `libxraydaemon.so`（同时提供 `arm64-v8a` 真机与 `x86_64` 模拟器二进制），配合 `packaging.jniLibs.useLegacyPackaging = true` 解压至应用 `nativeLibraryDir`，无需申请系统 `VpnService` 权限。
   - Kotlin 侧通过 `XrayDaemonClient` 与守护进程进行单行 JSON-RPC（API v3 over `stdin`/`stdout`）通信，实时同步当前活跃网络 DNS（`AGY_DNS_SERVERS` / `updateDns`）至纯 Go `net.DefaultResolver.Dial`，并内置 `golang.org/x/crypto/x509roots/fallback` 与 Android `/system/etc/security/cacerts` 系统证书支持。
   - 借助 `androidx.webkit` 的 `ProxyController`（`setProxyOverride` / `clearProxyOverride`）将应用内全部 WebView 请求收敛至 `127.0.0.1` 的随机无鉴权 HTTP 入站端口，**完全不影响手机微信或其它应用网络流量**。

2. **全协议支持、节点解析与并发测速优选**
   - 支持单条节点与订阅链接拉取：`vless://`（含 Reality / XTLS Vision / TLS / WS / gRPC）、`vmess://`、`trojan://`、`ss://`（AEAD 算法与 SIP002 / Base64 格式）、`https://`、`socks5://` 以及 Clash YAML 配置解析。
   - 支持双引号/内联 YAML 中的 `\UXXXXXXXX` 与 `\uXXXX` Unicode 转义还原（如国旗 Emoji），并按照 Gemini 可用区自动置顶推荐区域节点、置底香港节点，结合守护核心并发 `pingBatch` 与延迟排行榜一键择优连接。

3. **兼容 Google CSP 的双向跨帧桥接与悬浮输入舱**
   - `WebCoordinator` 去除系统 WebView 默认 UA 中的 `; wv` 标记以保证 Google 登录风控与桌面布局正常；结合 `WebViewCompat.addDocumentStartJavaScript` 与 `evaluateJavascript` 在宿主侧直接以闭包函数执行 `hide_scrollbars.js` 和 `agy_bridge.js`，**彻底避免 `eval(string)` 触发 `antigravity.google.com` 的 `TrustedScript` CSP 拦截**。
   - 实时侦测远端页面（含同源/跨域 `iframe` 与 Shadow DOM）主输入框及 `Approve` / `Allow` 待审批状态，顶部状态栏即时呈现延迟胶囊、已记忆远程主机下拉切换与橙色待审批提醒徽标。
   - 底部原生悬浮双模输入岛支持在“按住说话”与“多行键盘输入”之间切换，提供快捷指令胶囊与多图/文件附件注入预览（兼顾系统原生 `OpenMultipleDocuments` 与 `onShowFileChooser` 兜底）。

4. **对讲机手感实时语音识别与三态视觉同步**
   - `VoiceInputController` 基于 Android `SpeechRecognizer` 实时流式识别语音并计算 7 柱动态波形能量，实现微信对讲机风格的“按住录音 · 松开直发 · 上滑染红取消”及触觉反馈；支持系统自动 / 浅色 / 深色三态外观切换并与网页智能反色同步。

5. **原生远程工作台（一期 HTTP 中继 · 类 CodeBuddy 移动端体验）**
   - 新增基于 Google Boq HTTP 中继（`webchannel`）与 `LanguageServerService` 二进制 Protobuf 协议的原生远程工作台，默认进入原生界面并保留顶栏「原生 / 网页」一键切换：
     - 传输层直接使用 JDK `HttpURLConnection` 经本地 `libxraydaemon.so` 监听的 `127.0.0.1` HTTP 代理隧道通信，复用系统 `CookieManager` 同步登录态并自动注入 `SAPISIDHASH` / `SAPISID1PHASH` / `SAPISID3PHASH`、`X-Goog-AuthUser` 与 `X-Goog-Api-Key`；
     - 完整集成零依赖原生 Markdown 渲染（标题、粗斜体、删除线、表格、引用、行内代码与可复制代码块）、Antigravity 吸顶任务进度横幅（`update_steps` / `update_focus` / `TaskBoundary` / 上下文占用百分比 / 后台任务）、乐观用户气泡与轮次自动回拉、过程时间轴折叠卡、`AskQuestion` 交互问答表单、二级联动模型与思考深度选择器、行级代码 `Diff` 查看以及悬浮对讲机输入岛。

---

## 环境要求

- **JDK**：Java 25（推荐使用 Android Studio 内置 JBR；`gradle/gradle-daemon-jvm.properties` 配置 `toolchainVersion=25`，编译目标为 Java/Kotlin 17）
- **Android SDK**：`compileSdk = 37`（`android-37.0`）、`buildToolsVersion = "36.0.0"`、`minSdk = 26`、`targetSdk = 36`（无需 Android NDK / CMake）
- **Gradle 与依赖版本**：Gradle Wrapper `9.7.1`、AGP `9.5.3`（内置 Kotlin `2.2.10`）、Compose BOM `2026.09.00`、`androidx.webkit:webkit:1.18.0`
- **Go 工具链**：Go 1.27+（本机已验证 `go1.27.4`；国内网络建议配置 `GOPROXY=https://goproxy.cn,direct`）

---

## 快速构建与测试步骤

### 1. 编译纯 Go 原生守护核心 `libxraydaemon.so`

构建脚本生成的二进制文件输出至 `app/src/main/jniLibs/<abi>/libxraydaemon.so`（已配置 `.gitignore`，不直接入库），首次编译或清理后请先运行：

```powershell
powershell -ExecutionPolicy Bypass -File c:\Codes\antiproxy\android\scripts\build-libxray.ps1
```

脚本会从同仓库 `harmonyos/.libxray-src`（或 GitHub `XTLS/libXray`）同步并切至固定提交 `69def19be2028c4f7f2b638dc46c359808bae525`，使用 `CGO_ENABLED=0 GOOS=linux` 分别为 `arm64-v8a` 与 `x86_64` 编译静态 ELF，并校对 ELF 魔数与目标机器架构（`183` / `62`）。

可选仅编译单架构：

```powershell
powershell -ExecutionPolicy Bypass -File c:\Codes\antiproxy\android\scripts\build-libxray.ps1 -Abis arm64-v8a
```

### 2. 重新生成 Android 自适应图标（可选）

脚本复用 iOS 工程中的 `AppIcon-Light.png` 生成 `mipmap-anydpi-v26` 自适应分层配置与 `mdpi` 至 `xxxhdpi` 全密度桌面图标：

```powershell
powershell -ExecutionPolicy Bypass -File c:\Codes\antiproxy\android\scripts\generate-icons.ps1
```

### 3. 运行本地单元测试与构建 Debug APK

在 PowerShell 中指定 `JAVA_HOME`（Android Studio JBR）与 `ANDROID_HOME` 后执行：

```powershell
Set-Location c:\Codes\antiproxy\android
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
$env:Path = "$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:Path"

# 运行本地 JVM 单元测试（11 项全协议与 YAML 解析测试用例）
.\gradlew.bat :app:testDebugUnitTest --no-daemon

# 构建包含双架构 libxraydaemon.so 的 Debug APK
.\gradlew.bat :app:assembleDebug --no-daemon
```

构建产物位于 `app\build\outputs\apk\debug\app-debug.apk`，可通过 `adb install -r` 直接安装至开启 USB 调试的 Android 真机或模拟器。

---

## 目录结构

```text
android/
├── app/
│   ├── build.gradle.kts                   # 应用模块构建与 Compose/WebKit 依赖配置
│   ├── proguard-rules.pro                 # 保留 @JavascriptInterface 与核心模型类签名
│   └── src/
│       ├── main/
│       │   ├── AndroidManifest.xml
│       │   ├── assets/bridge/             # hide_scrollbars.js 与跨帧 agy_bridge.js
│       │   ├── java/top/pengyg/antiproxy/
│       │   │   ├── MainActivity.kt        # 单 Activity 入口与文件/权限启动器
│       │   │   ├── common/Constants.kt    # 全局默认地址、端口探测 URL 与快捷键常量
│       │   │   ├── core/                  # XrayDaemonClient / XrayCore / WebProxy
│       │   │   ├── model/                 # ProxyConfig / RemoteModels / TunnelStatus
│       │   │   ├── parser/                # ProxyURLParser（多协议 URI 与 Clash YAML 解析）
│       │   │   ├── protocol/              # ProtoWire / AgentCodec / BoqCodec / MarkdownParser / TimelineGrouper / BoqHttpClient / Controller
│       │   │   ├── speech/                # VoiceInputController（对讲级语音与波形遥测）
│       │   │   ├── state/AppState.kt      # SharedPreferences 持久化、设备记忆与全局状态
│       │   │   ├── ui/                    # MainWorkspaceScreen、原生工作台/Markdown/二级模型/抽屉/Diff、设置与输入岛
│       │   │   ├── util/Haptics.kt        # 触觉反馈封装
│       │   │   └── web/                   # BridgeScriptLoader / WebCoordinator
│       │   └── res/                       # 字符串、主题与全密度自适应图标资源
│       └── test/java/top/pengyg/antiproxy/
│           ├── MarkdownAndTimelineTest.kt # Markdown AST 与过程时间轴聚合单测
│           ├── ProxyURLParserTest.kt      # 12 条节点解析、YAML Emoji 解码与 Xray 配置单测
│           └── RemoteProtocolTest.kt      # 13 条 Protobuf、二级模型、进度组件与问答交互单测
├── gradle/                                # Gradle 9.7.1 Wrapper 与 Daemon JVM 配置
├── scripts/
│   ├── build-libxray.ps1                  # 双架构纯静态 Go 守护核心交叉编译脚本
│   └── generate-icons.ps1                 # 自适应图标生成脚本
└── xray-daemon/                           # 纯 Go JSON-RPC 守护进程入口与 DNS/端口适配
```

---

## 三端关键技术实现对照

| 能力维度 | iOS 实现 | HarmonyOS NEXT 实现 | Android 实现与说明 |
| :--- | :--- | :--- | :--- |
| **UI 与页面框架** | SwiftUI（iOS 26/27 Liquid Glass） | ArkTS + ArkUI（状态管理 V2） | Kotlin + Jetpack Compose + Material 3（动态深浅与反色配色体系） |
| **WebView 与免 VPN 代理** | `WKWebView` + `WKWebsiteDataStore.proxyConfigurations` | `ArkWeb` + `webview.ProxyController.applyProxyOverride` | `android.webkit.WebView` + AndroidX `ProxyController.setProxyOverride` 仅路由本应用流量至 `127.0.0.1` |
| **代理核心调度** | 进程内集成 `LibXray` 静态库（CGo / XCFramework） | C++ NAPI 动态加载 `libxray.so`（musl `pthread` TLS + `-tags=netcgo`） | **独立子进程运行纯 Go 静态 `libxraydaemon.so`（`CGO_ENABLED=0`）**，via JSON-RPC over `stdin`/`stdout`，零 NDK 依赖 |
| **跨帧脚本注入与 CSP** | `WKUserScript(..., forMainFrameOnly: false)` | `runJavaScriptOnDocumentEnd` + `javaScriptProxy` + 同源 iframe 递归注入 | `WebViewCompat.addDocumentStartJavaScript` 全帧闭包直注 + `evaluateJavascript` 兜底 + `agyNative`（避免 `eval()` 触发 `TrustedScript` 拦截） |
| **实时语音转写** | `AVAudioEngine` + `SFSpeechRecognizer` | `@kit.AudioKit` (`AudioCapturer`) + `@kit.CoreSpeechKit` | `android.speech.SpeechRecognizer` 流式识别 + `onRmsChanged` 实时驱动 7 柱声波能量 |
| **图片与文件附件** | 触发隐藏 `<input type="file">` 调系统选择器 | `PhotoViewPicker` 选图 + `window.__agyAttachFiles` 注入 + `onShowFileSelector` | `ActivityResultContracts.OpenMultipleDocuments` 选图/文件写入 `window.__agyAttachFiles` + `WebChromeClient.onShowFileChooser` 兜底 |
