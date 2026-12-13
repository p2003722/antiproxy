import { vibrator } from '@kit.SensorServiceKit';

/**
 * 轻量触觉反馈封装（优先尝试系统预设触感，不支持时自动降级并静默吞错）
 */
export class Haptics {
  static impact(): void {
    Haptics.triggerPreset('haptic.clock.timer', 1, 18);
  }

  static warning(): void {
    Haptics.triggerPreset('haptic.clock.timer', 2, 24);
  }

  static success(): void {
    Haptics.triggerPreset('haptic.clock.timer', 1, 14);
  }

  private static triggerPreset(effectId: string, count: number, fallbackMs: number): void {
    try {
      vibrator.startVibration(
        {
          type: 'preset',
          effectId: effectId,
          count: count
        },
        {
          usage: 'touch'
        },
        (err) => {
          if (err) {
            Haptics.triggerFallbackTime(fallbackMs);
          }
        }
      );
    } catch (_) {
      Haptics.triggerFallbackTime(fallbackMs);
    }
  }

  private static triggerFallbackTime(durationMs: number): void {
    try {
      vibrator.startVibration(
        {
          type: 'time',
          duration: durationMs
        },
        {
          usage: 'touch'
        },
        () => {
          // 静默忽略不支持震动马达的设备（如部分平板或模拟器）
        }
      );
    } catch (_) {
      // 忽略异常
    }
  }
}
