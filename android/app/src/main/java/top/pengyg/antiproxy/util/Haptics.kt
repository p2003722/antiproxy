package top.pengyg.antiproxy.util

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * 轻量触觉反馈工具（兼容 Android 8.0+ 与 Android 12+ VibratorManager）
 */
object Haptics {

    @Suppress("DEPRECATION")
    private fun getVibrator(context: Context): Vibrator? = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val mgr = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            mgr?.defaultVibrator
        } else {
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    } catch (_: Throwable) {
        null
    }

    fun impact(context: Context) {
        trigger(context, 18L, 120)
    }

    fun warning(context: Context) {
        trigger(context, 38L, 180)
    }

    fun success(context: Context) {
        trigger(context, 24L, 150)
    }

    private fun trigger(context: Context, durationMs: Long, amplitude: Int) {
        try {
            val v = getVibrator(context) ?: return
            if (!v.hasVibrator()) return
            v.vibrate(VibrationEffect.createOneShot(durationMs, amplitude))
        } catch (_: Throwable) {
            // 部分无马达或受限设备静默忽略
        }
    }
}
