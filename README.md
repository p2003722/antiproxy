# AGY 远程 (`antiproxy` · iOS 27)

专为 iOS 26 / iOS 27 打造的 **Antigravity 远程桌面会话接管客户端**。结合 **Apple 原生 Liquid Glass（液态玻璃）交互界面**、**微信对讲机手感的长按实时语音输入**与**应用内免系统 VPN 独立代理隧道**，无需在手机状态栏挂载全局 VPN，打开即连家里的远程电脑会话。

---

## 核心特性

1. **100% 实时接管电脑桌面会话**
   - 底层直连官方 `antigravity.google.com/r/...` 通道，电脑端正在运行的任务进度、代码 Diff、终端命令审批按钮实时同步显示与操作。
   - 内置移动端标准 Safari 环境标识与持久化会话存储，首次登录一次 Google 账号后长期免登录。

2. **应用内免系统 VPN 独立隧道（纯 Swift 零第三方依赖）**
   - 基于 `WKWebsiteDataStore.proxyConfigurations` 与应用内私有回环加密转发器（仅监听 `127.0.0.1`），**不需要申请苹果付费 VPN 特殊权限（Network Extension）**，个人免费或普通开发者账号直接真机签名即可安装。
   - **完全不影响手机微信、国内 App 或其他浏览器流量**。
   - 支持直接粘贴导入第三方机场常用协议：`trojan://`、`ss://`（AEAD: `aes-256-gcm` / `aes-128-gcm` / `chacha20-ietf-poly1305`）、`vless://`（TCP + TLS）、`https://`、`socks5://`，并支持输入**机场订阅链接**自动拉取节点列表（自动置顶美/日/新节点，标记并置底不支持 Gemini 的香港节点）。

3. **iOS 27 Liquid Glass 原生交互舱**
   - **微信对讲机级语音输入**：按住底部宽幅液态玻璃输入条立即震动并弹出实时声波转写浮层；**松开手指立即自动发送，手指上滑自动染红取消发送**。
   - **双模流体切换**：点击左下角圆钮可在“按住说话”与“多行键盘输入”之间流体形变切换，上方附带 `/plan`、`/boost`、`/compact`、剪贴板粘贴等快捷指令胶囊。
   - **远程待审批强提醒**：后台自动巡检远程会话中的待确认按钮（如 `Approve` / `Allow`），顶部液态玻璃胶囊实时浮现橙色提醒徽标并触发触觉反馈，点击一键滚动定位。
   - **防网页改版一键兜底**：展开顶部状态胶囊即可随时切换“原生语音输入舱 / 网页原始输入框”。

---

## 快速上手（真机安装只需 1 分钟）

1. 双击打开 `antiproxy/antiproxy.xcodeproj`（已配置你的开发者 Team 与 Bundle ID `top.pengyg.antiproxy`）。
2. 用数据线或无线连接你的 iPhone（iOS 27），点击左上角运行按钮 **Run (⌘R)** 直接安装至手机。
3. 打开 App，点击右上角 **设置图标**：
   - 复制一条第三方机场的**美国 / 日本 / 新加坡**节点分享链接，点击【从剪贴板一键导入】；或者填入机场订阅地址点击【拉取节点】；
   - 点击右上角【保存并连接】，首次登录 Google 账号后即可随时随地单手语音控制家里的 Antigravity！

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
