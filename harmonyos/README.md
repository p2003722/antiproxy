# AGY 远程 (`antiproxy` · HarmonyOS NEXT)

基于 **ArkTS + ArkUI（状态管理 V2）+ ArkWeb + 原生 NAPI (`libXray`)** 打造的 **Antigravity 远程桌面会话接管鸿蒙客户端**。沿用 iOS 版的核心交互与设计规范：免系统全局 VPN、应用级独立代理隧道、对讲机手感实时语音转写与远端待审批强提醒。

---

## 环境要求

- **DevEco Studio**：26.0+（包含 `DEVECO_SDK_HOME` 下的 OpenHarmony/HarmonyOS SDK，且自带 `jbr` 与 `ohpm`/`hvigor` 工具链）
- **目标设备**：HarmonyOS NEXT 真机或模拟器（`compatibleSdkVersion` 6.1.1(24)+，满足 ArkWeb `ProxyController` API 15+ 要求）
- **Go 工具链**：Go ≥ 1.27（用于交叉编译上游 `XTLS/libXray` 原生共享库；国内网络建议配置 `GOPROXY=https://goproxy.cn,direct`）

---

## 快速构建步骤

### 1. 编译原生代理核心 `libxray.so`

由于每个 ABI 的 `libxray.so` 体积约 33~35 MB，构建脚本生成的二进制文件保存在 `entry/libs/<abi>/libxray.so`（已加入 `.gitignore`，不入库）。首次打开或清理后请先运行编译脚本：

```powershell
powershell -ExecutionPolicy Bypass -File c:\Codes\antiproxy\harmonyos\scripts\build-libxray.ps1
```

脚本默认会：
1. 克隆并切换上游 `XTLS/libXray`（默认提交 `69def19be2028c4f7f2b638dc46c359808bae525`）到 `.libxray-src`；
2. 调用 SDK 内置 OpenHarmony Clang 编译器为 `arm64-v8a`（真机）与 `x86_64`（模拟器）交叉编译 `libxray.so`（显式写入 `SONAME=libxray.so`）；
3. 使用 `llvm-readelf` 与 `llvm-objdump` 校验 `SONAME` 与 `CGoInvoke` / `CGoFree` 导出符号；针对 `arm64-v8a` 真机，在编译期启用 `-tags=netcgo`（接入鸿蒙系统 `getaddrinfo` DNS）并通过 Go `-overlay` 自动适配鸿蒙 musl 的 `.init_array` 无参入口、`pthread_key_create` + `pthread_getspecific`/`pthread_setspecific` 动态 TLS 存储、`nodep/port.go`（改绑 `127.0.0.1:0`）与 `crypto/x509`（补充 `/etc/ssl/certs/cacert.pem` 系统根证书路径），随后执行 ELF 强校验。

常用可选参数：
- `-Abis arm64-v8a`：仅编译真机架构；
- `-SdkHome "<自定义 SDK 路径>"`：当 DevEco Studio 未安装在默认路径时指定 SDK 根目录。

### 2. 重新生成应用图标（可选）

如需更新应用图标，可直接运行脚本（默认复用 iOS 工程中的浅色图标生成 `AppScope` 与 `entry` 所需的分层前景/背景图及启动图标）：

```powershell
powershell -ExecutionPolicy Bypass -File c:\Codes\antiproxy\harmonyos\scripts\generate-icons.ps1
```

### 3. DevEco Studio 自动签名并真机运行

1. 使用 **DevEco Studio** 打开 `harmonyos/` 工程（自动识别原生 C++ NAPI 模块 `xraybridge`）。
2. 连接已开启开发者调试模式的鸿蒙真机后，打开 **File → Project Structure → Project → Signing Configs**，勾选 **Automatically generate signature** 登录华为账号生成调试签名证书。
3. 点击顶部 **Run (`entry`)** 即可直接编译打包并安装到真机。

### 4. 命令行构建与本地单元测试

在 PowerShell 中指定 DevEco 内置 `JAVA_HOME`（`jbr`）与 `DEVECO_SDK_HOME` 即可无头构建 HAP 包及运行 ArkTS 本地单测：

```powershell
Set-Location c:\Codes\antiproxy\harmonyos
$env:DEVECO_SDK_HOME = 'C:\Program Files\Huawei\DevEco Studio\sdk'
$env:JAVA_HOME = 'C:\Program Files\Huawei\DevEco Studio\jbr'
$env:PATH = "$env:JAVA_HOME\bin;C:\Program Files\Huawei\DevEco Studio\tools\node;C:\Program Files\Huawei\DevEco Studio\tools\ohpm\bin;$env:PATH"

# 安装 ohpm 依赖
ohpm.bat install --all

# 构建 Debug HAP（未签名）
node.exe 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.js' --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon

# 运行本地单元测试
node.exe 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.js' --mode module -p module=entry@default test --no-daemon
```

---

## 与 iOS 版本的关键差异说明

| 能力维度 | iOS 实现 | HarmonyOS NEXT 实现与原因 |
| :--- | :--- | :--- |
| **本地隧道接入** | `LibXray` 本地开 SOCKS5；HTTPS/SOCKS5 直连 `ProxyConfiguration` | **所有非直连协议统一交由本地 `libXray` 监听 `127.0.0.1` 无鉴权 HTTP 入站**，ArkWeb 通过 `webview.ProxyController.applyProxyOverride` 接入。规避 ArkWeb `ProxyConfig` 规则不直接支持账号密码及 `socks5://` 兼容差异。 |
| **剪贴板读取** | 直接读取 `UIPasteboard.general.string` | 遵循鸿蒙隐私规范，所有剪贴板读取（节点一键导入、输入条粘贴）均使用系统安全控件 **`PasteButton`** 授权后读取 `pasteboard`，无需申请受限权限。 |
| **实时语音转写** | `AVAudioEngine` + `SFSpeechRecognizer` | 使用 **`@kit.AudioKit` (`AudioCapturer`)** 采集 16kHz 单声道 PCM（每 1280 字节切片），实时计算 7 柱声波能量并喂入 **`@kit.CoreSpeechKit` (`speechRecognizer`)**。*注：Core Speech Kit 依赖端云语音服务，必须在鸿蒙真机体验（模拟器无此系统能力）。* |
| **多级 iframe 注入** | `WKUserScript(..., forMainFrameOnly: false)` 自动全 Frame 注入 | ArkWeb `runJavaScriptOnDocumentEnd` 仅对主文档生效。本工程结合全局生效的 `javaScriptProxy` 与主帧脚本内同源 iframe 递归注入及 `postMessage` 上报中转来实现跨帧通信。 |
| **图片 / 文件附件** | 脚本触发隐藏 `<input type="file">` 弹出系统选择器 | 悬停输入岛的 `+` 按钮直接调用 `photoAccessHelper.PhotoViewPicker` 选图，读取字节通过 `window.__agyAttachFiles` 构造 `File`/`DataTransfer` 写入输入框；页面内原生上传仍保留 `onShowFileSelector` 兜底。 |
| **Go 运行时与 musl 适配** | Apple 动态链接器直接支持 Go `c-shared` | 鸿蒙 musl 在通过 `dlopen` 加载共享库时既禁止 initial-exec TLS 重定位、调用 `.init_array` 时也不传入 `(argc, argv, envp)`，且鸿蒙 FFRT 线程池工作线程占用 `TPIDR_EL0 + 8` 槽位（初始值 `-1`），同时应用沙箱无 `/etc/hosts` 且禁止列举 `/etc/ssl/certs/`。`build-libxray.ps1` 在编译期通过 `-tags=netcgo` 与 Go `-overlay` 为 `arm64-v8a` 自动适配：注入静态伪 `argv` 表、使用 POSIX `pthread` 动态 TLS 存取 `g`、启用系统 `getaddrinfo` DNS 解析、将 `getFreePorts` 监听改绑 `127.0.0.1:0`，并向 `crypto/x509` 补充 `/etc/ssl/certs/cacert.pem` 根证书路径。*注：`x86_64` 模拟器 musl 不支持内置代理核心，请使用 `arm64` 真机。* |

---

## 原生远程工作台（一期 HTTP 中继）

针对官方远程 Web 页面在移动端加载缓慢与交互适配限制，鸿蒙端率先提供基于 Google Boq HTTP 中继（`webchannel`）与 `LanguageServerService` Protobuf 协议的原生对话工作台，并保留一键回退官方网页版的能力：

- **双模无缝切换**：顶栏提供 **「原生 / 网页」** 一键切换按钮（默认进入原生模式）。若尚未登录或遇到特殊权限交互需完整页面处理，可点击前往内置 ArkWeb 登录/操作；完成 Google 账号认证跳回 `antigravity.google` 后自动切换回原生工作台。
- **纯净代理复用与鉴权**：通过 C++ NAPI 桥接鸿蒙 NDK `libohweb.so`（`OH_ArkWeb_GetNativeAPI(ARKWEB_NATIVE_COOKIE_MANAGER)`）同步含 `HttpOnly` 在内的完整 ArkWeb 会话 Cookie，配合纯 ArkTS 实现的 SHA-1 计算 `SAPISIDHASH` / `SAPISID1PHASH` / `SAPISID3PHASH` 第一方签名头与 `X-Goog-Api-Key` / `X-Goog-AuthUser`，使用 `@kit.NetworkKit` 的 `usingProxy` 配置经本地 `libXray` HTTP 入站隧道发起 `ListInstances`、`ProxyCommand` 与 `StreamProxyCommand` 长连接流式请求。
- **全原生对话与操控体验**：支持主机实例切换、实时流式思考折叠卡与回复展示、命令执行与目录/文件权限审批卡片（`HandleCascadeUserInteraction`）、增量文件变更 Diff 查看（`GetTurnDiff`）、多轮历史分页加载、图片附件上传（`SaveMediaAsArtifact`）、以及原有「按住说话 + 上滑取消」对讲机语音输入岛。

---

## 目录概览

- `scripts/build-libxray.ps1`：`libXray` 跨平台交叉编译与 ELF 符号校验脚本
- `entry/src/main/cpp/`：C++ NAPI 桥接模块（暴露同步 `invoke`、异步工作线程 `invokeAsync`，以及基于 `libohweb.so` 读取含 `HttpOnly` Cookie 的 `fetchWebCookie`）
- `entry/src/main/resources/rawfile/bridge/`：`hide_scrollbars.js` 与平台无关化后的 `agy_bridge.js`
- `entry/src/main/ets/core/`：`XrayCore.ets`（串口队列调度与 JSON 配置生成）、`WebProxy.ets`（ArkWeb 代理覆盖）
- `entry/src/main/ets/parser/ProxyURLParser.ets`：全协议节点链接与 Clash YAML 解析器
- `entry/src/main/ets/protocol/`：原生工作台协议与控制层
  - `ProtoWire.ets` / `AgentModels.ets` / `AgentCodec.ets` / `AgentStateReducer.ets`：零 `@kit.*` 依赖的纯 ArkTS Protobuf 编解码、领域模型与状态归并器
  - `BoqCodec.ets`：Connect 帧与 Boq 渐进二维 JSON 数组流式解析器
  - `BoqHttpClient.ets`：`@kit.NetworkKit` 代理中继传输层
  - `RemoteWorkspaceController.ets`：`@ObservedV2` 原生工作台全局状态与调度控制器
- `entry/src/main/ets/speech/VoiceInputController.ets`：对讲机级实时录音、波形计算与流式识别控制器
- `entry/src/main/ets/views/`：顶栏胶囊、双模悬浮输入岛、原生工作台视图（`NativeWorkspaceView.ets`、`ConversationDrawerSheet.ets`、`TurnDiffSheet.ets`）、声波遥测浮卡、设置面板与首次指引页
- `entry/src/test/RemoteProtocol.test.ets`：覆盖 Protobuf 线协议、Connect 拆帧、Boq 流式 JSON 解析与状态归并的单元测试套件
