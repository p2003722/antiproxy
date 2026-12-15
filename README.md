# AGY 远程 (`antiproxy` · iOS 27 / macOS 27 · v1.2.0)

专为 iOS 27 与 macOS 27 打造的 **Antigravity 原生远程会话工作台与控制客户端**。结合 **Apple 原生 Liquid Glass（液态玻璃）三栏界面**、**原生 Boq HTTP/2 + 二进制 Protobuf 协议工作台**、**三模式语音输入与输入框长按填词** 及 **应用内免系统 VPN 独立加密隧道**，无需开启全局 VPN，打开即秒连家中的 Antigravity 桌面端会话，并随时支持一键切回官方网页工作台兜底。

---

## 核心特性（v1.2.0）

1. **原生协议极速工作台（Boq HTTP/2 + 二进制 Protobuf）**
   - **秒连零阻塞**：Fast-Path 直连记忆主机与最近会话，摘要流 + 轨迹双流实时推送（带 Watchdog、断线指数退避重连与 80ms 节流合并）。
   - **完整富媒体交互**：支持多级模型树与思考深度选择（含 Orchestrator 规划/执行双模型与上下文窗口选择）、实时模型配额分组进度条、Markdown AST 与代码块高亮、步骤耗时与状态徽章、`TurnDiff` 代码 LCS 变更预览、图片多图全屏查看与保存相册、远端代码/目录预览与面包屑跳转、子智能体实时轨迹检视，以及长按用户消息复制/编辑重发/撤回（含工作区文件回退影响预览）。
   - **远端设置与项目管理双向同步**：底部原生三栏 Liquid Glass `TabView`（`任务` 带未读/审批角标、`设置`、`我的`），支持通用/应用/外观（深浅主题双向同步）/快捷键/通知音量/模型/浏览器策略与域名权限规则实时写回、项目重命名判重/归档/删除与 GitHub 脱敏诊断反馈。
   - **网页工作台一键兜底**：保留持久化登录会话、官方 `antigravity.google.com/r/...` 网页容器与独立多图文件注入桥接，随时切换。

2. **应用内免系统 VPN 独立隧道（纯 Swift 零第三方依赖）**
   - 基于 `WKWebsiteDataStore.proxyConfigurations`、`URLSession` 隧道及应用内私有回环加密转发器（仅监听 `127.0.0.1`），**不需要申请苹果付费 VPN 特殊权限（Network Extension）**，个人免费或普通开发者账号直接真机签名即可安装。
   - **完全不影响手机微信、国内 App 或其他浏览器流量**。
   - 支持直接粘贴导入第三方机场常用协议：`trojan://`、`ss://`（AEAD: `aes-256-gcm` / `aes-128-gcm` / `chacha20-ietf-poly1305`）、`vless://`（TCP + TLS）、`https://`、`socks5://`，并支持输入**机场订阅链接**自动拉取测速优选（自动置顶美/日/新节点，标记并置底不支持 Gemini 的香港节点）。

3. **iOS 27 Liquid Glass 原生交互与三模式语音输入**
   - **三模式语音引擎**：在「我的」与录音链路支持 **端侧离线识别（Apple On-Device）**（不支持时自动降级系统识别并提示）、**系统语音识别** 与 **直发语音（16kHz 单声道 16-bit PCM WAV 直发智能体）** 自由切换。
   - **微信对讲机体验 + 长按输入框填词**：按住底部一体式液态玻璃输入舱立即触发触觉反馈与 7 柱声波浮卡，松手发送、上滑取消；切换到键盘模式后，长按文本输入框 320ms 亦可直接启动语音转写填词（不自动发送，便于二次编辑）。
   - **三格媒体与文件上传**：支持拍照（iOS）、图库多选与文件导入（单次上限 9 个、单文件 15MB，并发预传 + 本地缩略图缓存与快捷 `/plan` `/boost` 等指令胶囊）。

---

## 快速上手（真机 / macOS 安装运行）

1. 使用 Xcode 打开 `antiproxy/antiproxy.xcodeproj`（支持 iOS 27 与 macOS 27 双端原生运行，Bundle ID `top.pengyg.antiproxy`）。
2. 连接 iPhone 或直接选择 My Mac，点击 **Run (⌘R)** 编译运行。
3. 打开 App 后可先查看首次引导，或前往「我的 -> 代理节点与订阅配置」导入第三方机场节点/订阅，随后登录一次 Google 账号，即可随时随地管理并语音驱动家里的 Antigravity！

---

## 进阶用法：利用自有域名转发任意协议（可选）

如果你的第三方机场节点仅使用了特殊私有协议（如 Hysteria2 / SSR / 带混淆插件），由于你的家里 Mac 本身开着机且运行着现成梯子（如 Clash 监听本地 `7890` 端口），你也可以在自有域名机器或美西免费 GCP 上用 Caddy 开启标准 TLS 正向代理，App 内直接选 `HTTPS 正向代理 (TLS)` 填入你的域名、端口与账号密码即可原生零损耗直连。

---

## 鸿蒙版（HarmonyOS NEXT）

本仓库已提供基于 ArkTS / ArkUI V2 / ArkWeb / 原生 NAPI (`libXray`) 实现的 **HarmonyOS NEXT（API 24+）版本**，支持应用级免系统 VPN 独立代理、对讲级实时语音识别及全协议订阅解析。构建脚本、NAPI 桥接与真机签名运行指南请参见 [harmonyos/README.md](./harmonyos/README.md)。

---

## 安卓版（Android 8.0+ / API 26+）

本仓库同时提供位于 `android/` 目录的 **Android 原生客户端**（`v1.2.0`，基于 Kotlin + Jetpack Compose + `io.github.kyant0:backdrop` / `shapes` 液态玻璃 + AndroidX WebKit `ProxyController` + 纯 Go 静态守护核心 `libxraydaemon.so` + Sherpa-ONNX 端侧离线语音引擎）：

- **免系统 VPN 与零 NDK 构建**：使用 `CGO_ENABLED=0 GOOS=linux` 编译纯 Go 静态 `arm64-v8a` / `x86_64` 守护进程并通过单行 JSON-RPC 通信，借助 AndroidX `ProxyController` 仅接管应用内代理流量；同步支持完整 Antigravity HTTP 中继 + 二进制 Protobuf 原生远程工作台（多级模型与 Orchestrator 思考深度保持、Claude/Gemini 额度明细、图片全屏缩放与代码文件预览、已发消息编辑与撤回、远端设置实时双向同步）。
- **全系 iOS 26/27 液态玻璃交互**：提供底部三栏悬浮玻璃 TabBar、三段式悬浮顶栏、一体式悬浮输入舱、支持 110ms 长按召唤色散棱镜的 `LiquidGlassSegmentedControl` 与 `LiquidGlassSwitch`，以及全局 `Choreographer` 同频的 2×2 四圆点加载器，深浅双色自适应且保留网页工作台一键兜底切换。
- **内置 Sherpa-ONNX 端侧离线语音识别（按需下载）**：支持 **离线转写（Sherpa-ONNX）/ 系统识别 / 直发语音（WAV）** 三引擎自由切换，模型不打进 APK、首次点击语音弹窗引导按需下载（支持代理通道下载 `Paraformer` 轻量版与 `SenseVoice` 多语标点版）；并在输入模式下支持长按输入框直接语音转写回填草稿。
- **构建与验证指南**：核心守护核心交叉编译、Sherpa-ONNX AAR 拉取脚本、58 项本地 JVM 单元测试（`:app:testDebugUnitTest`）与 Release APK 打包步骤请参见 [android/README.md](./android/README.md)。
