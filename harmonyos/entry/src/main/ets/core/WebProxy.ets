import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';

/**
 * 封装 ArkWeb 应用内独立代理控制器（仅作用于当前应用 Web 组件，不挂载系统全局 VPN）
 */
export class WebProxy {
  /**
   * 应用本地 127.0.0.1 HTTP 代理规则，严格在回调生效后才 resolve
   */
  static applyLocalProxy(port: number): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      try {
        const proxyConfig: webview.ProxyConfig = new webview.ProxyConfig();
        proxyConfig.insertProxyRule(`http://127.0.0.1:${port}`);
        webview.ProxyController.applyProxyOverride(proxyConfig, () => {
          resolve();
        });
      } catch (e) {
        const err = e as BusinessError;
        reject(new Error(`WebView 代理规则注入失败：${err.message || err.code}`));
      }
    });
  }

  /**
   * 清除代理规则恢复系统直连
   */
  static clearProxy(): Promise<void> {
    return new Promise<void>((resolve) => {
      try {
        webview.ProxyController.removeProxyOverride(() => {
          resolve();
        });
      } catch (_) {
        resolve();
      }
    });
  }
}
