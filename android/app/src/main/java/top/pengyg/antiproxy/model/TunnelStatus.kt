package top.pengyg.antiproxy.model

/**
 * 代理隧道当前状态类型
 */
enum class TunnelStateKind {
    Idle,
    Connecting,
    Connected,
    Failed
}

/**
 * 代理链路状态及紧凑徽标文案
 */
data class TunnelStatus(
    val kind: TunnelStateKind = TunnelStateKind.Idle,
    val latencyMs: Int = 0,
    val reason: String = ""
) {
    val compactLabel: String
        get() = when (kind) {
            TunnelStateKind.Idle -> "直连"
            TunnelStateKind.Connecting -> "连接中"
            TunnelStateKind.Connected -> "${latencyMs}ms"
            TunnelStateKind.Failed -> "连接异常"
        }

    val isHealthy: Boolean
        get() = kind == TunnelStateKind.Idle || kind == TunnelStateKind.Connected

    companion object {
        fun idle(): TunnelStatus = TunnelStatus(kind = TunnelStateKind.Idle)
        fun connecting(): TunnelStatus = TunnelStatus(kind = TunnelStateKind.Connecting)
        fun connected(latencyMs: Int): TunnelStatus =
            TunnelStatus(kind = TunnelStateKind.Connected, latencyMs = latencyMs)
        fun failed(reason: String): TunnelStatus =
            TunnelStatus(kind = TunnelStateKind.Failed, reason = reason)
    }
}
