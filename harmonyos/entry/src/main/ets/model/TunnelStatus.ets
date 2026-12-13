export type TunnelStatusKind = 'idle' | 'connecting' | 'connected' | 'failed';

/**
 * 隧道连接运行状态（对齐 Swift TunnelStatus 枚举与文案）
 */
export class TunnelStatus {
  kind: TunnelStatusKind = 'idle';
  latencyMs: number = -1;
  reason: string = '';

  constructor(kind: TunnelStatusKind = 'idle', latencyMs: number = -1, reason: string = '') {
    this.kind = kind;
    this.latencyMs = latencyMs;
    this.reason = reason;
  }

  static idle(): TunnelStatus {
    return new TunnelStatus('idle', -1, '');
  }

  static connecting(): TunnelStatus {
    return new TunnelStatus('connecting', -1, '');
  }

  static connected(latencyMs: number = -1): TunnelStatus {
    return new TunnelStatus('connected', latencyMs, '');
  }

  static failed(reason: string): TunnelStatus {
    return new TunnelStatus('failed', -1, reason);
  }

  get statusLabel(): string {
    switch (this.kind) {
      case 'idle':
        return '系统直连';
      case 'connecting':
        return '握手中...';
      case 'connected':
        if (this.latencyMs >= 0) {
          return `隧道已通 · ${this.latencyMs}ms`;
        }
        return '隧道已通';
      case 'failed':
        return `代理异常：${this.reason}`;
    }
  }

  get compactLabel(): string {
    switch (this.kind) {
      case 'idle':
        return '直连';
      case 'connecting':
        return '连接中';
      case 'connected':
        return this.latencyMs >= 0 ? `${this.latencyMs}ms` : '已连通';
      case 'failed':
        return '连接异常';
    }
  }

  get isHealthy(): boolean {
    return this.kind === 'idle' || this.kind === 'connected';
  }
}
