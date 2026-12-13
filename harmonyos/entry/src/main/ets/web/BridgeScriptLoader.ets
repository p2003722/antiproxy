import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

export interface LoadedBridgeScripts {
  hideScrollbarsJS: string;
  bridgeJS: string;
}

/**
 * 从 rawfile 加载隐藏滚动条与 DOM 双向通信桥接脚本
 */
export class BridgeScriptLoader {
  private static readonly utf8Decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  static loadRawText(context: common.Context, rawPath: string): string {
    try {
      const bytes = context.resourceManager.getRawFileContentSync(rawPath);
      return BridgeScriptLoader.utf8Decoder.decodeToString(bytes);
    } catch (_) {
      return '';
    }
  }

  static buildWrappedScripts(context: common.Context): LoadedBridgeScripts {
    const hideJS = BridgeScriptLoader.loadRawText(context, 'bridge/hide_scrollbars.js');
    const rawBridge = BridgeScriptLoader.loadRawText(context, 'bridge/agy_bridge.js');
    // 将源码挂载到顶层窗口供同源子 iframe 兜底注入使用
    const bridgeJS =
      `window.__agyBridgeSource=${JSON.stringify(rawBridge)};` +
      `window.__agyHideScrollbarSource=${JSON.stringify(hideJS)};\n` +
      rawBridge;

    return {
      hideScrollbarsJS: hideJS,
      bridgeJS: bridgeJS
    };
  }
}
