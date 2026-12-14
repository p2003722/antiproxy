package top.pengyg.antiproxy.ui.components

import android.os.SystemClock
import android.provider.Settings
import android.view.Choreographer
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Antigravity 原生 2×2 四圆点加载动画的单周期时长（毫秒），对应官方 1.4s 周期。
 */
internal const val AGENT_LOADING_PERIOD_MS: Long = 1400L

/**
 * 对应 Antigravity 官方 CSS `agentStateDotTick` 在 0% ~ 96.875% 的 32 帧精确透明度曲线。
 */
internal val AGENT_LOADING_OPACITY_TABLE = floatArrayOf(
    0.20f, 0.24f, 0.31f, 0.42f, 0.56f, 0.70f, 0.83f, 0.92f,
    0.98f, 1.00f, 1.00f, 0.99f, 0.97f, 0.95f, 0.92f, 0.89f,
    0.84f, 0.79f, 0.74f, 0.68f, 0.62f, 0.56f, 0.50f, 0.44f,
    0.39f, 0.34f, 0.30f, 0.27f, 0.24f, 0.22f, 0.21f, 0.20f
)

/**
 * 将单调时间戳映射到 `[0f, 1f)` 的全局统一步调进度，确保同屏所有加载器相位完全一致。
 */
internal fun computeAgentLoadingProgress(uptimeMs: Long): Float {
    val mod = ((uptimeMs % AGENT_LOADING_PERIOD_MS) + AGENT_LOADING_PERIOD_MS) % AGENT_LOADING_PERIOD_MS
    return mod.toFloat() / AGENT_LOADING_PERIOD_MS.toFloat()
}

/**
 * 按全局相位采样单个圆点的透明度，并在 32 个官方关键帧之间线性插值以适配高刷屏。
 */
internal fun sampleAgentDotAlpha(phase: Float): Float {
    val normalized = ((phase % 1f) + 1f) % 1f
    val tableSize = AGENT_LOADING_OPACITY_TABLE.size
    val scaled = normalized * tableSize.toFloat()
    val rawIdx = scaled.toInt()
    val idx = ((rawIdx % tableSize) + tableSize) % tableSize
    val nextIdx = (idx + 1) % tableSize
    val frac = (scaled - rawIdx.toFloat()).coerceIn(0f, 1f)
    val a0 = AGENT_LOADING_OPACITY_TABLE[idx]
    val a1 = AGENT_LOADING_OPACITY_TABLE[nextIdx]
    return a0 + (a1 - a0) * frac
}

/**
 * 计算同一全局进度下 4 个圆点的透明度，返回顺序固定为 `[左上, 右上, 右下, 左下]`，呈现顺时针脉冲。
 */
internal fun computeAgentDotAlphas(progress: Float): FloatArray {
    return floatArrayOf(
        sampleAgentDotAlpha(progress),
        sampleAgentDotAlpha(progress + 0.75f),
        sampleAgentDotAlpha(progress + 0.50f),
        sampleAgentDotAlpha(progress + 0.25f)
    )
}

/**
 * 全局唯一的帧同步时钟：通过 Android 原生 Choreographer 广播单一相位状态，
 * 使主界面、侧边栏、底部弹窗等不同层级与 Window 中的加载器 100% 保持同频同步。
 */
private object AgentLoadingClock {
    val progressState = mutableFloatStateOf(0f)
    private var activeCount = 0
    private var isPosted = false

    private val frameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (activeCount > 0) {
                progressState.floatValue = computeAgentLoadingProgress(SystemClock.uptimeMillis())
                Choreographer.getInstance().postFrameCallback(this)
            } else {
                isPosted = false
            }
        }
    }

    fun acquire() {
        activeCount += 1
        progressState.floatValue = computeAgentLoadingProgress(SystemClock.uptimeMillis())
        if (!isPosted) {
            isPosted = true
            Choreographer.getInstance().postFrameCallback(frameCallback)
        }
    }

    fun release() {
        activeCount = (activeCount - 1).coerceAtLeast(0)
        if (activeCount == 0 && isPosted) {
            Choreographer.getInstance().removeFrameCallback(frameCallback)
            isPosted = false
        }
    }
}

/**
 * Antigravity 原生 2×2 四圆点加载指示器（1:1 复刻官网顺时针脉冲节拍并全局统一进度）。
 */
@Composable
fun AgentLoadingIndicator(
    modifier: Modifier = Modifier,
    size: Dp = 16.dp,
    color: Color = LocalContentColor.current
) {
    val context = LocalContext.current
    val reduceMotion = remember(context) {
        runCatching {
            Settings.Global.getFloat(
                context.contentResolver,
                Settings.Global.ANIMATOR_DURATION_SCALE,
                1f
            ) == 0f
        }.getOrDefault(false)
    }

    if (!reduceMotion) {
        DisposableEffect(Unit) {
            AgentLoadingClock.acquire()
            onDispose { AgentLoadingClock.release() }
        }
    }

    Canvas(modifier = modifier.size(size)) {
        val side = minOf(this.size.width, this.size.height)
        val dotDiameter = maxOf(2.5.dp.toPx(), side * 0.25f).coerceAtMost(side * 0.40f)
        val gapPx = maxOf(1.8.dp.toPx(), side * 0.125f)
            .coerceAtMost((side - dotDiameter * 2f).coerceAtLeast(0f))
        val radius = dotDiameter / 2f
        val step = dotDiameter + gapPx
        val startX = (this.size.width - step) / 2f
        val startY = (this.size.height - step) / 2f

        val alphas = if (reduceMotion) {
            null
        } else {
            computeAgentDotAlphas(AgentLoadingClock.progressState.floatValue)
        }

        drawCircle(
            color = color.copy(alpha = color.alpha * (alphas?.get(0) ?: 0.80f)),
            radius = radius,
            center = Offset(startX, startY)
        )
        drawCircle(
            color = color.copy(alpha = color.alpha * (alphas?.get(1) ?: 0.80f)),
            radius = radius,
            center = Offset(startX + step, startY)
        )
        drawCircle(
            color = color.copy(alpha = color.alpha * (alphas?.get(2) ?: 0.80f)),
            radius = radius,
            center = Offset(startX + step, startY + step)
        )
        drawCircle(
            color = color.copy(alpha = color.alpha * (alphas?.get(3) ?: 0.80f)),
            radius = radius,
            center = Offset(startX, startY + step)
        )
    }
}
