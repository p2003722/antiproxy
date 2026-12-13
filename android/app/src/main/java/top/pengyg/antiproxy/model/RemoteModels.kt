package top.pengyg.antiproxy.model

import org.json.JSONObject

/**
 * 应用外观模式（应用主题与网页端智能暗色同步）
 */
enum class AppColorScheme(val label: String) {
    System("跟随系统"),
    Light("浅色"),
    Dark("深色");

    fun toWebValue(): String = when (this) {
        System -> "system"
        Light -> "light"
        Dark -> "dark"
    }

    companion object {
        fun fromLabel(label: String?): AppColorScheme {
            if (label.isNullOrEmpty()) return System
            return entries.firstOrNull { it.label == label } ?: System
        }
    }
}

val ALL_COLOR_SCHEMES: List<AppColorScheme> = AppColorScheme.entries.toList()

/**
 * 自动捕获并记忆的远程主机设备信息
 */
data class RememberedDevice(
    val deviceSlug: String,
    val displayName: String,
    val lastProjectName: String = "",
    val lastURLString: String,
    val lastVisitedAt: Long = System.currentTimeMillis()
) {
    val subtitleText: String
        get() = if (lastProjectName.isNotEmpty()) {
            "最近项目：$lastProjectName"
        } else {
            "设备标识：${deviceSlug.take(12)}"
        }

    fun toJson(): JSONObject = JSONObject().apply {
        put("deviceSlug", deviceSlug)
        put("displayName", displayName)
        put("lastProjectName", lastProjectName)
        put("lastURLString", lastURLString)
        put("lastVisitedAt", lastVisitedAt)
    }

    companion object {
        fun fromJson(obj: JSONObject?): RememberedDevice? {
            if (obj == null) return null
            val slug = obj.optString("deviceSlug", "")
            if (slug.isEmpty()) return null
            return RememberedDevice(
                deviceSlug = slug,
                displayName = obj.optString("displayName", ""),
                lastProjectName = obj.optString("lastProjectName", ""),
                lastURLString = obj.optString("lastURLString", ""),
                lastVisitedAt = obj.optLong("lastVisitedAt", System.currentTimeMillis())
            )
        }
    }
}

/**
 * 网页端待发送附件（图片缩略图与文件名）
 */
data class RemoteAttachment(
    val id: String,
    val name: String,
    val isImage: Boolean,
    val thumbnailDataURL: String = ""
)

/**
 * 底部快捷指令微胶囊定义
 */
data class QuickSlashCommand(
    val id: String,
    val label: String,
    val commandText: String,
    val autoSubmit: Boolean
) {
    companion object {
        val PRESETS: List<QuickSlashCommand> = listOf(
            QuickSlashCommand("plan", "/plan", "/plan ", false),
            QuickSlashCommand("boost", "/boost", "/boost ", false),
            QuickSlashCommand("compact", "/compact", "/compact", true),
            QuickSlashCommand("continue", "继续", "继续", true),
            QuickSlashCommand("status", "查看进度", "汇报一下当前任务进度和遇到的问题", true)
        )
    }
}
