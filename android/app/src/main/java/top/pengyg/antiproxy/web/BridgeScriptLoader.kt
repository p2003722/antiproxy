package top.pengyg.antiproxy.web

import android.content.Context
import java.io.BufferedReader
import java.io.InputStreamReader
import java.nio.charset.StandardCharsets

/**
 * 从 assets/bridge/ 加载注入脚本的工具类
 */
object BridgeScriptLoader {
    @Volatile
    private var cachedHideScrollbars: String? = null

    @Volatile
    private var cachedBridge: String? = null

    fun loadHideScrollbarsScript(context: Context): String {
        cachedHideScrollbars?.let { return it }
        val loaded = readAssetText(context, "bridge/hide_scrollbars.js")
        cachedHideScrollbars = loaded
        return loaded
    }

    fun loadAgyBridgeScript(context: Context): String {
        cachedBridge?.let { return it }
        val loaded = readAssetText(context, "bridge/agy_bridge.js")
        cachedBridge = loaded
        return loaded
    }

    private fun readAssetText(context: Context, assetPath: String): String {
        context.assets.open(assetPath).use { stream ->
            BufferedReader(InputStreamReader(stream, StandardCharsets.UTF_8)).use { reader ->
                return reader.readText()
            }
        }
    }
}
