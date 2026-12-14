# AGY 远程 Android 客户端 ProGuard / R8 混淆规则

# 保留注入到 WebView 中的 JavaScript 接口方法，防止被 R8 重命名或移除
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# 保留 Web 桥接协调器内部 JS 回调通道
-keep class top.pengyg.antiproxy.web.WebCoordinator$* {
    <methods>;
}

# 保留代理模型、原生协议模型与 JSON 解析核心类签名（便于反射与调试堆栈排查）
-keep class top.pengyg.antiproxy.model.** { *; }
-keep class top.pengyg.antiproxy.protocol.** { *; }
# 保留 Sherpa-ONNX 原生 JNI 桥接类签名，防止 R8 混淆导致本地库绑定失败
-keep class com.k2fsa.sherpa.onnx.** { *; }
-keepattributes SourceFile,LineNumberTable
