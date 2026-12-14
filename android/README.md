# AGY 远程 (`antiproxy` · Android)

基于 **Kotlin + Jetpack Compose + iOS 26/27 Liquid Glass（`io.github.kyant0:backdrop` / `shapes`）+ AndroidX WebKit (`ProxyController`) + 纯 Go 静态守护核心 (`libxraydaemon.so`) + Sherpa-ONNX 离线语音引擎** 实现的 **Antigravity 远程桌面会话接管 Android 客户端**（包名 `top.pengyg.antiproxy`，支持 Android 8.0+ / API 26+）。在不开启系统全局 VPN 的前提下，通过原生协议直连与可切换的 WebView 兜底工作台，在移动端提供接近桌面端的完整远程控制体验。

---

## 核心特性

1. **应用级免系统 VPN 独立代理隧道（零 NDK / CGO 依赖）**
   - 原生核心 `xray-daemon` 使用 `CGO_ENABLED=0 GOOS=linux` 纯 Go 静态交叉编译为 `libxraydaemon.so`（支持 `arm64-v8a` 真机与 `x86_64` 模拟器二进制），配合 `packaging.jniLibs.useLegacyPackaging = true` 解压至应用 `nativeLibraryDir`，无需申请系统 `VpnService` 权限。
   - Kotlin 侧通过 `XrayDaemonClient` 与守护进程进行单行 JSON-RPC（API v3 over `stdin`/`stdout`）通信，实时同步当前活跃网络 DNS（`AGY_DNS_SERVERS` / `updateDns`）至纯 Go `net.DefaultResolver.Dial`，并内置 `golang.org/x/crypto/x509roots/fallback` 与 Android `/system/etc/security/cacerts` 系统证书支持。
   - 借助 `androidx.webkit` 的 `ProxyController`（`setProxyOverride` / `clearProxyOverride`）与本地代理回环端口，将应用内网络与 WebView 请求收敛至 `127.0.0.1` 的本地入站端口，**完全不影响手机微信或其它应用网络流量**。

2. **全协议支持、节点解析与并发测速优选**
   - 支持单条节点与订阅链接拉取：`vless://`（含 Reality / XTLS Vision / TLS / WS / gRPC）、`vmess://`、`trojan://`、`ss://`（AEAD 算法与 SIP002 / Base64 格式）、`https://`、`socks5://` 以及 Clash YAML 配置解析。
   - 支持双引号/内联 YAML 中的 `\UXXXXXXXX` 与 `\uXXXX` Unicode 转义还原（如国旗 Emoji），并按照 Gemini 可用区自动置顶推荐区域节点、置底香港节点，结合守护核心并发 `pingBatch` 与延迟排行榜一键择优连接。

3. **原生远程工作台（HTTP 中继 + 二进制 Protobuf）与网页兜底**
   - 基于 Google Boq HTTP 中继（`webchannel`）与 `LanguageServerService` 二进制 Protobuf 协议提供原生工作台，并保留一键切换回网页工作台的兜底通道：
   - **完整交互还原**：支持零依赖原生 Markdown 渲染（标题、粗斜体、删除线、表格、引用、行内代码与可复制代码块）、轮次隔离的悬浮进度横幅（`update_steps` / `update_focus` / `TaskBoundary` / 子智能体 / 上下文占用百分比）、过程时间轴折叠卡、`AskQuestion` 交互问答表单与行级代码 `Diff` 查看。
   - **模型、附件与会话同步**：支持多级模型与思考深度选择器（正确保持 `Orchestrator` 执行期与切会话时的嵌套思考深度选项）、Gemini 与 Claude 分组额度展示、多图/相机/文件多选上传与历史附件自动拉取、图片全屏缩放预览与远端代码文件直开查看、已发消息编辑回填与撤回，以及 Antigravity 远端设置实时双向同步。
   - **动态构建版本号**：在 Gradle 构建期自动注入 `vX.X.X (build <commitHash>)` 版本标识并展示在「我的」页面注脚（点击即可复制）。

4. **全系 iOS 26/27 液态玻璃（Liquid Glass）视觉与交互体系**
   - 基于开源库 `io.github.kyant0:backdrop` 与 `io.github.kyant0:shapes` 在深浅双色模式下实现超椭圆连续曲率与真机实时折射光斑效果，包含悬浮三栏底部 `LiquidGlassTabBar`、三段式悬浮磨砂顶栏、WorkBuddy 风格一体式悬浮输入舱、`LiquidGlassButton` / `LiquidGlassIconButton` / `LiquidGlassCapsule`、`LiquidGlassSwitch` 水滴开关与 `LiquidGlassSegmentedControl` 分段切换器。
   - `LiquidGlassSegmentedControl` 与 `LiquidGlassSwitch` 均支持 **110ms 长按直接召唤悬浮色散折射棱镜飞抵指尖并跟手拖选**，同时自动让位给父级垂直滚动与抽屉手势防误触。
   - 统一封装全屏同频的 2×2 四圆点加载指示器（`AgentLoadingIndicator`，基于全局 `Choreographer` 时钟与官方关键帧曲线），替代所有传统旋转加载圈。

5. **内置 Sherpa-ONNX 离线语音与三引擎输入体系（按需下载模型）**
   - 预置 `sherpa-onnx`（`v1.13.8` 静态链接 onnxruntime）端侧推理引擎，**声学模型不打进 APK**，支持三种语音方式切换（可在「我的 → 语音识别与离线模型」配置）：
     - **Sherpa-ONNX 本地离线识别（推荐）**：首次点击语音入口时弹出按需下载引导弹窗，支持复用内置代理通道与直连自适应下载官方模型（**Paraformer 中英轻量版 ~74MB** / **SenseVoice 多语标点版 ~155MB**），下载并安全解压（含 Zip Slip 路径穿越校验）至应用私有目录后完全离线识别，随时支持取消下载或删除模型释放空间；
     - **系统语音识别**：直接调用系统 `SpeechRecognizer` 实时流式转写；
     - **原生语音消息（WAV）**：使用 `AudioRecord` 录制 16kHz 单声道 WAV 语音附件直接发送。
   - **输入模式长按快速语音填入**：即使停留在键盘输入模式下，只要当前开启语音识别功能，原地长按输入框（320ms）即可清焦收起键盘并唤起语音转写，**无论是否开启“语音松手自动发送”，结果一律仅填入/追加到输入框**以便修改后再发送。

---

## 环境要求

- **JDK**：推荐使用 Android Studio 内置 JBR（`gradle/gradle-daemon-jvm.properties` 配置 `toolchainVersion=25`，编译目标为 Java/Kotlin 17）
- **Android SDK**：`compileSdk = 37`（`android-37.0`）、`buildToolsVersion = "36.0.0"`、`minSdk = 26`、`targetSdk = 36`（无需 Android NDK / CMake）
- **Gradle 与核心依赖版本**：Gradle Wrapper `9.7.1`、AGP `9.5.3`（内置 Kotlin `2.2.10`）、Compose BOM `2026.09.00`、`androidx.webkit:webkit:1.18.0`、`io.github.kyant0:backdrop:1.0.6`、`io.github.kyant0:shapes:1.2.0`、`org.apache.commons:commons-compress:1.27.1`、`sherpa-onnx` `1.13.8`
- **Go 工具链**：Go 1.27+（国内网络建议配置 `GOPROXY=https://goproxy.cn,direct`）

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

### 2. 拉取 Sherpa-ONNX Android 运行时 AAR

预编译库 `app/libs/sherpa-onnx-static-link-onnxruntime-1.13.8.aar` 不入库，编译 APK 前请先执行脚本拉取并校验文件头：

```powershell
powershell -ExecutionPolicy Bypass -File c:\Codes\antiproxy\android\scripts\fetch-sherpa-onnx.ps1
```

### 3. 重新生成 Android 自适应图标（可选）

脚本复用 iOS 工程中的 `AppIcon-Light.png` 生成 `mipmap-anydpi-v26` 自适应分层配置与 `mdpi` 至 `xxxhdpi` 全密度桌面图标：

```powershell
powershell -ExecutionPolicy Bypass -File c:\Codes\antiproxy\android\scripts\generate-icons.ps1
```

### 4. 运行本地单元测试与构建 Debug / Release APK

在 PowerShell 中指定 `JAVA_HOME`（Android Studio JBR）与 `ANDROID_HOME` 后执行：

```powershell
Set-Location c:\Codes\antiproxy\android
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
$env:Path = "$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:Path"

# 运行全部 58 项本地 JVM 单元测试
.\gradlew.bat :app:testDebugUnitTest --no-daemon

# 构建 Debug APK
.\gradlew.bat :app:assembleDebug --no-daemon

# 构建签名 Release APK（已默认开启 R8 代码压缩/资源裁剪与 ABI 分包）
.\gradlew.bat :app:assembleRelease --no-daemon
```

Debug 产物位于 `app\build\outputs\apk\debug\app-debug.apk`；Release 构建会生成按架构分包的瘦身安装包：
- 真机推荐包：`app\build\outputs\apk\release\app-arm64-v8a-release.apk`（开启 R8 与单架构裁剪，体积约 **21.5 MB**）
- 模拟器包：`app\build\outputs\apk\release\app-x86_64-release.apk`
- 通用双架构包：`app\build\outputs\apk\release\app-universal-release.apk`

可通过 `adb install -r` 直接安装至开启 USB 调试的 Android 真机或模拟器。

### 5. GitHub Actions 自动打包与发布 Release

仓库内置工作流 [.github/workflows/android-build.yml](../.github/workflows/android-build.yml)，支持：
- **推送 `main`（改动 `android/`）**、**推送 `v*` 标签** 或 **网页手动触发（`workflow_dispatch`）**；
- 在 Ubuntu 云端自动交叉编译 `libxraydaemon.so`、下载 `sherpa-onnx` AAR（带 Actions Cache）、运行全部 58 项单元测试、精准注入当前语义化版本号与 7 位 Commit Hash 到应用内 `BuildConfig.VERSION_DISPLAY` / `versionName`，并打包输出 `arm64-v8a` 瘦身包、`universal` 通用包及 `SHA256SUMS.txt`；
- **推送 `main`（改动 `android/` 或工作流）**：自动测试打包后**滚动更新 `latest` 预发布 Release**（自动清理旧 APK 资产，始终保留最新一版构建包）；
- **推送 `v*` 标签或手动勾选 `publish_release`**：另行创建永久留存的**正式版 GitHub Release**。如需在 CI 使用正式签名证书，可在仓库 Secrets 中配置：`ANDROID_KEYSTORE_BASE64`、`ANDROID_STORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`（未配置时默认使用内置签名构建，确保流水线开箱即用）。

---

## 目录结构

```text
android/
├── app/
│   ├── build.gradle.kts                   # 应用模块构建、Compose/Backdrop 与 Sherpa-ONNX 依赖配置
│   ├── proguard-rules.pro                 # 保留 @JavascriptInterface、协议模型与 Sherpa-ONNX JNI 签名
│   ├── libs/                              # 通过 scripts/fetch-sherpa-onnx.ps1 拉取的 AAR 运行时
│   └── src/
│       ├── main/
│       │   ├── AndroidManifest.xml
│       │   ├── assets/bridge/             # hide_scrollbars.js 与跨帧 agy_bridge.js
│       │   ├── java/top/pengyg/antiproxy/
│       │   │   ├── MainActivity.kt        # 单 Activity 入口、权限/拍照/文件选择器与语音依赖装配
│       │   │   ├── common/Constants.kt    # 全局存储键、默认地址、端口探测 URL 与手势阈值常量
│       │   │   ├── core/                  # XrayDaemonClient / XrayCore / WebProxy
│       │   │   ├── model/                 # ProxyConfig / RemoteModels / TunnelStatus
│       │   │   ├── parser/                # ProxyURLParser（多协议 URI 与 Clash YAML 解析）
│       │   │   ├── protocol/              # ProtoWire / AgentCodec / AgentStateReducer / BoqCodec / MarkdownParser / TimelineGrouper / BoqHttpClient / Controller
│       │   │   ├── speech/
│       │   │   │   ├── VoiceRecognitionConfig.kt   # 语音引擎枚举、模型目录、安全解压与 PCM 归一化工具
│       │   │   │   ├── SherpaModelManager.kt       # 离线语音模型按需下载、代理通道自适应、解压校验与管理
│       │   │   │   ├── SherpaOfflineAsrEngine.kt   # Sherpa-ONNX OfflineRecognizer 懒加载推理封装
│       │   │   │   └── VoiceInputController.kt     # 三引擎（Sherpa 离线 / 系统识别 / 直发 WAV）与草稿填入控制
│       │   │   ├── state/AppState.kt      # SharedPreferences 持久化、设备记忆与全局状态
│       │   │   ├── ui/
│       │   │   │   ├── MainWorkspaceScreen.kt      # 主工作台布局、抽屉、悬浮 TabBar 与弹窗调度
│       │   │   │   ├── theme/Theme.kt              # 深浅双色主题色板
│       │   │   │   └── components/                 # 液态玻璃组件与 TabBar、原生工作台/Markdown/Diff、设置/我的页、Sherpa 弹窗及输入舱
│       │   │   ├── util/Haptics.kt        # 触觉反馈封装
│       │   │   └── web/                   # BridgeScriptLoader / WebCoordinator
│       │   └── res/                       # 字符串、主题与全密度自适应图标资源
│       └── test/java/top/pengyg/antiproxy/
│           ├── MarkdownAndTimelineTest.kt # 8 项 Markdown AST、时间轴聚合、4 点加载相位与液态触控测试
│           ├── ProxyURLParserTest.kt      # 12 项节点解析、YAML Emoji 解码与 Xray 配置测试
│           ├── RemoteProtocolTest.kt      # 31 项 Protobuf、多级模型/思考深度保持、进度组件与交互问答测试
│           └── SherpaSpeechTest.kt        # 7 项离线模型校验、路径穿越防护、PCM 归一化与草稿拼接测试
├── gradle/                                # Gradle 9.7.1 Wrapper 与 Daemon JVM 配置
├── scripts/
│   ├── build-libxray.ps1                  # 双架构纯静态 Go 守护核心交叉编译脚本
│   ├── fetch-sherpa-onnx.ps1              # Sherpa-ONNX 官方预编译运行时 AAR 拉取脚本
│   └── generate-icons.ps1                 # 自适应图标生成脚本
└── xray-daemon/                           # 纯 Go JSON-RPC 守护进程入口与 DNS/端口适配
```

---

## 三端关键技术实现对照

| 能力维度 | iOS 实现 | HarmonyOS NEXT 实现 | Android 实现与说明 |
| :--- | :--- | :--- | :--- |
| **UI 与页面框架** | SwiftUI（iOS 26/27 Liquid Glass） | ArkTS + ArkUI（状态管理 V2） | Kotlin + Jetpack Compose + `io.github.kyant0:backdrop` / `shapes`（全系 iOS 26/27 液态玻璃、长按召唤色散棱镜、深浅动态主题） |
| **WebView 与免 VPN 代理** | `WKWebView` + `WKWebsiteDataStore.proxyConfigurations` | `ArkWeb` + `webview.ProxyController.applyProxyOverride` | `android.webkit.WebView` + AndroidX `ProxyController.setProxyOverride` 与原生 HTTP 中继代理端口收敛至 `127.0.0.1` |
| **代理核心调度** | 进程内集成 `LibXray` 静态库（CGo / XCFramework） | C++ NAPI 动态加载 `libxray.so`（musl `pthread` TLS + `-tags=netcgo`） | **独立子进程运行纯 Go 静态 `libxraydaemon.so`（`CGO_ENABLED=0`）**，via JSON-RPC over `stdin`/`stdout`，零 NDK 依赖 |
| **跨帧脚本注入与 CSP** | `WKUserScript(..., forMainFrameOnly: false)` | `runJavaScriptOnDocumentEnd` + `javaScriptProxy` + 同源 iframe 递归注入 | `WebViewCompat.addDocumentStartJavaScript` 全帧闭包直注 + `evaluateJavascript` 兜底 + `agyNative`（避免 `eval()` 触发 `TrustedScript` 拦截） |
| **语音识别与输入** | `AVAudioEngine` + `SFSpeechRecognizer` | `@kit.AudioKit` (`AudioCapturer`) + `@kit.CoreSpeechKit` | **内置 Sherpa-ONNX 离线转写（模型按需下载） / 系统 `SpeechRecognizer` / 16kHz WAV 直发** 三引擎切换 + 输入框长按快速语音填词 |
| **图片与文件附件** | 触发隐藏 `<input type="file">` 调系统选择器 | `PhotoViewPicker` 选图 + `window.__agyAttachFiles` 注入 + `onShowFileSelector` | `PickMultipleVisualMedia` / `TakePicture` / `OpenMultipleDocuments` 多选与缩放全屏预览、远端文件直开、网页回填兜底 |
