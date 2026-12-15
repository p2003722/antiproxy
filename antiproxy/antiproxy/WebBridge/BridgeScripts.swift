import Foundation

/// 注入 Antigravity Remote 全层级 Frame 与 Shadow DOM 的无滚动条样式与双向桥接脚本
enum BridgeScripts {
    static let messageHandlerName = "agyBridge"

    /// 穿透所有 Frame 与 Shadow Root 隐藏滚动条
    static let hideScrollbarsJS: String = #"""
    (function() {
      if (window.__agyScrollbarInstalled) return;
      window.__agyScrollbarInstalled = true;
      const SCROLLBAR_CSS = `
        ::-webkit-scrollbar {
          width: 0px !important;
          height: 0px !important;
          display: none !important;
          background: transparent !important;
        }
        * {
          scrollbar-width: none !important;
          -ms-overflow-style: none !important;
        }
        html, body {
          overscroll-behavior-y: none;
          -webkit-tap-highlight-color: transparent;
        }
      `;

      function injectHideScrollbar(root) {
        if (!root || root.__agyScrollbarHidden) return;
        root.__agyScrollbarHidden = true;
        const style = document.createElement('style');
        style.textContent = SCROLLBAR_CSS;
        if (root === document) {
          (document.head || document.documentElement).appendChild(style);
        } else {
          root.appendChild(style);
        }
      }

      function scanAllShadowRoots(root) {
        injectHideScrollbar(root);
        const tree = root.querySelectorAll ? root.querySelectorAll('*') : [];
        for (const el of tree) {
          if (el.shadowRoot) {
            scanAllShadowRoots(el.shadowRoot);
          }
        }
      }

      scanAllShadowRoots(document);
      setInterval(() => scanAllShadowRoots(document), 1200);
    })();
    """#

    /// 支持跨 iframe postMessage 广播、Shadow DOM 深度遍历与 ProseMirror/Lexical/Textarea 原生文本注入提交
    static let bootstrapJS: String = #"""
    (function() {
      if (window.__agyBridgeInstalled) return;
      window.__agyBridgeInstalled = true;
      window.__agyNativeInputEnabled = true;

      // 递归遍历当前文档及所有 open Shadow Root 中的全部元素
      function collectAllElementsDeep(root = document, out = []) {
        if (!root || !root.querySelectorAll) return out;
        const nodes = root.querySelectorAll('*');
        for (const n of nodes) {
          out.push(n);
          if (n.shadowRoot) {
            collectAllElementsDeep(n.shadowRoot, out);
          }
        }
        return out;
      }

      // 向当前 Frame 下挂载的所有子 iframe（含 Shadow DOM 内嵌 iframe）广播桥接指令
      function broadcastToChildFrames(payload) {
        const allNodes = collectAllElementsDeep(document);
        for (const n of allNodes) {
          if (n.tagName === 'IFRAME' && n.contentWindow) {
            try {
              n.contentWindow.postMessage(payload, '*');
            } catch (_) {}
          }
        }
      }

      function isEditableComposerCandidate(el) {
        if (!el || el.disabled) return false;
        const tag = (el.tagName || '').toUpperCase();
        if (tag === 'TEXTAREA') return true;
        if (el.isContentEditable) return true;
        const ce = el.getAttribute && el.getAttribute('contenteditable');
        if (ce === '' || ce === 'true' || ce === 'plaintext-only') return true;
        if (el.getAttribute && el.getAttribute('role') === 'textbox') return true;
        return false;
      }

      // 在当前 Frame 中定位底部主聊天输入框（兼容 contenteditable="plaintext-only"、ProseMirror 与隐藏 textarea）
      function findComposerInputInCurrentFrame() {
        const allElements = collectAllElementsDeep(document);

        // 1. 优先复用已打标的活跃输入框
        for (const el of allElements) {
          if (el.getAttribute && el.getAttribute('data-agy-target-input') === 'true' && el.isConnected && !el.disabled) {
            return el;
          }
        }

        // 2. 收集所有可编辑候选节点
        const candidates = [];
        for (const el of allElements) {
          if (!isEditableComposerCandidate(el)) continue;
          const style = window.getComputedStyle(el);
          if (style.display === 'none' || style.visibility === 'hidden') continue;

          const rect = el.getBoundingClientRect();
          const attrHint = (
            (el.getAttribute('placeholder') || '') + ' ' +
            (el.getAttribute('data-placeholder') || '') + ' ' +
            (el.getAttribute('aria-placeholder') || '') + ' ' +
            (el.getAttribute('aria-label') || '')
          ).toLowerCase();

          // 明确匹配 Ask anything / prompt 提示词的直接最高优入选
          if (attrHint.includes('ask anything') || attrHint.includes('mention') || attrHint.includes('prompt')) {
            el.setAttribute('data-agy-target-input', 'true');
            return el;
          }

          // 过滤顶部搜索框：取宽度足够且位于视口中下部的可编辑区域
          if (rect.width > 100 && rect.bottom > window.innerHeight * 0.45) {
            candidates.push(el);
          }
        }

        if (candidates.length > 0) {
          candidates.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
          const best = candidates[0];
          best.setAttribute('data-agy-target-input', 'true');
          return best;
        }

        // 3. 兜底：若占位符文字由兄弟节点渲染（如 "Ask anything, @ to mention"），顺藤摸瓜找同容器内的可编辑元素
        for (const el of allElements) {
          if (el.children && el.children.length === 0) {
            const txt = (el.textContent || '').trim().toLowerCase();
            if (txt.startsWith('ask anything')) {
              let box = el.parentElement;
              for (let d = 0; d < 5 && box; d++) {
                const subNodes = collectAllElementsDeep(box);
                for (const sub of subNodes) {
                  if (isEditableComposerCandidate(sub)) {
                    sub.setAttribute('data-agy-target-input', 'true');
                    return sub;
                  }
                }
                box = box.parentElement;
              }
            }
          }
        }

        return null;
      }

      // 定位包含输入框、模型选择器与右下角发送箭头按钮的整个底部输入卡片外框（限制高度 < 280px 绝不误伤消息列）
      function findComposerWrapper(inputEl) {
        if (!inputEl) return null;
        const allElements = collectAllElementsDeep(document);
        for (const el of allElements) {
          if (el.getAttribute && el.getAttribute('data-agy-composer-wrap') === 'true' && el.isConnected) {
            return el;
          }
        }

        let bestWrap = inputEl;
        let cur = inputEl.parentElement || (inputEl.getRootNode && inputEl.getRootNode().host);
        for (let depth = 0; depth < 9 && cur && cur !== document.body && cur !== document.documentElement; depth++) {
          const rect = cur.getBoundingClientRect();
          if (rect.height >= 280 || rect.height <= 0) {
            break;
          }
          if (rect.width > 200) {
            bestWrap = cur;
          }
          cur = cur.parentElement || (cur.getRootNode && cur.getRootNode().host);
        }
        bestWrap.setAttribute('data-agy-composer-wrap', 'true');
        return bestWrap;
      }

      // 折叠或恢复网页自带底部输入框
      function syncComposerVisibilityLocal() {
        if (location.hostname.includes('accounts.google')) return;
        const inputEl = findComposerInputInCurrentFrame();
        const wrap = findComposerWrapper(inputEl);
        if (!wrap) return;

        if (window.__agyNativeInputEnabled) {
          // 隐形保留底部 86px 占位槽：既彻底隐藏原装框，又保证左侧边栏到底且右侧聊天末尾不被悬浮输入岛遮挡
          wrap.style.setProperty('opacity', '0', 'important');
          wrap.style.setProperty('height', '86px', 'important');
          wrap.style.setProperty('min-height', '86px', 'important');
          wrap.style.setProperty('max-height', '86px', 'important');
          wrap.style.setProperty('margin-top', '0px', 'important');
          wrap.style.setProperty('margin-bottom', '0px', 'important');
          wrap.style.setProperty('overflow', 'hidden', 'important');
          wrap.style.setProperty('pointer-events', 'none', 'important');
        } else {
          const props = [
            'opacity', 'max-height', 'min-height', 'height',
            'margin-top', 'margin-bottom', 'padding-top', 'padding-bottom',
            'overflow', 'pointer-events', 'border'
          ];
          for (const p of props) wrap.style.removeProperty(p);
        }
      }

      // 在输入卡片容器内定位右下角的发送按钮（优先语义匹配，其次取容器最右侧的可用按钮即 "→" 按钮）
      function findSendButtonInWrapper(inputEl) {
        const wrap = findComposerWrapper(inputEl) || inputEl.parentElement;
        const scopeNodes = wrap ? collectAllElementsDeep(wrap) : collectAllElementsDeep(document);
        const buttons = scopeNodes.filter(el => {
          if ((el.tagName || '').toUpperCase() !== 'BUTTON') return false;
          if (el.disabled || el.getAttribute('aria-disabled') === 'true') return false;
          return true;
        });

        for (const btn of buttons) {
          const hint = ((btn.getAttribute('aria-label') || '') + ' ' + (btn.getAttribute('title') || '') + ' ' + (btn.getAttribute('data-testid') || '')).toLowerCase();
          if (hint.includes('send') || hint.includes('submit') || hint.includes('发送')) {
            return btn;
          }
        }

        if (wrap && buttons.length > 0) {
          // 按屏幕横坐标排序，取输入卡片最右下角的那枚主操作图标按钮（即圆圈右箭头按钮 →）
          buttons.sort((a, b) => b.getBoundingClientRect().right - a.getBoundingClientRect().right);
          return buttons[0];
        }
        return null;
      }

      // 在当前 Frame 尝试执行文本注入与自动提交
      function tryInjectInCurrentFrame(text, autoSubmit) {
        const inputEl = findComposerInputInCurrentFrame();
        if (!inputEl) return false;

        inputEl.focus();
        const tag = (inputEl.tagName || '').toUpperCase();

        if (tag === 'TEXTAREA' || tag === 'INPUT') {
          const proto = tag === 'TEXTAREA'
            ? window.HTMLTextAreaElement.prototype
            : window.HTMLInputElement.prototype;
          const nativeSetter = Object.getOwnPropertyDescriptor(proto, 'value')?.set;
          const nextValue = autoSubmit ? text : ((inputEl.value ? inputEl.value + ' ' : '') + text);
          if (nativeSetter) {
            nativeSetter.call(inputEl, nextValue);
          } else {
            inputEl.value = nextValue;
          }
          inputEl.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'insertText', data: text }));
          inputEl.dispatchEvent(new Event('change', { bubbles: true, composed: true }));
        } else {
          // 富文本 / plaintext-only contenteditable 原生选区与 C++ 引擎级 insertText
          try {
            const sel = window.getSelection();
            const range = document.createRange();
            range.selectNodeContents(inputEl);
            if (!autoSubmit) {
              range.collapse(false);
            }
            sel.removeAllRanges();
            sel.addRange(range);
          } catch (_) {}

          const inserted = document.execCommand('insertText', false, text);
          if (!inserted) {
            inputEl.textContent = autoSubmit ? text : ((inputEl.textContent || '') + text);
            inputEl.dispatchEvent(new InputEvent('beforeinput', { bubbles: true, composed: true, inputType: 'insertText', data: text }));
            inputEl.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'insertText', data: text }));
          }
        }

        // 通知 Swift 原生层已成功命中输入框
        window.webkit?.messageHandlers?.agyBridge?.postMessage({
          type: 'injectHit',
          ok: true
        });

        if (autoSubmit) {
          // 给前端响应式状态 90ms 解锁发送按钮，若仍置灰再等 120ms 点击或派发 Enter
          setTimeout(() => {
            let sendBtn = findSendButtonInWrapper(inputEl);
            if (sendBtn) {
              sendBtn.click();
              return;
            }
            setTimeout(() => {
              sendBtn = findSendButtonInWrapper(inputEl);
              if (sendBtn) {
                sendBtn.click();
              } else {
                const enterEvt = new KeyboardEvent('keydown', {
                  key: 'Enter',
                  code: 'Enter',
                  keyCode: 13,
                  which: 13,
                  bubbles: true,
                  composed: true,
                  cancelable: true
                });
                inputEl.dispatchEvent(enterEvt);
              }
            }, 120);
          }, 90);
        }
        return true;
      }

      // 接收父级 Frame 广播下来的桥接控制指令
      window.addEventListener('message', function(event) {
        const data = event.data;
        if (!data || typeof data !== 'object' || !data.__agyCmd) return;

        if (data.__agyCmd === 'attachFiles') {
          if (!tryAttachFilesInCurrentFrame(data.items)) {
            broadcastToChildFrames(data);
          }
          return;
        }

        if (data.__agyCmd === 'setNativeMode') {
          window.__agyNativeInputEnabled = Boolean(data.enabled);
          syncComposerVisibilityLocal();
          broadcastToChildFrames(data);
        } else if (data.__agyCmd === 'setColorScheme') {
          window.__agySetColorScheme && window.__agySetColorScheme(data.mode, data.systemIsDark);
        } else if (data.__agyCmd === 'triggerAttachment') {
          if (!tryTriggerAttachmentInCurrentFrame()) {
            broadcastToChildFrames(data);
          }
        } else if (data.__agyCmd === 'removeAttachment') {
          if (!tryRemoveAttachmentInCurrentFrame(data.index)) {
            broadcastToChildFrames(data);
          }
        } else if (data.__agyCmd === 'openModelMenu') {
          if (!tryReadModelOptionsInCurrentFrame()) {
            broadcastToChildFrames(data);
          }
        } else if (data.__agyCmd === 'selectModel') {
          if (!trySelectModelInCurrentFrame(data.modelName)) {
            broadcastToChildFrames(data);
          }
        } else if (data.__agyCmd === 'injectMessage') {
          const hit = tryInjectInCurrentFrame(data.text, data.autoSubmit);
          if (!hit) {
            broadcastToChildFrames(data);
          }
        } else if (data.__agyCmd === 'scrollToBottom') {
          if (window.__agyLastApprovalElement) {
            window.__agyLastApprovalElement.scrollIntoView({ behavior: 'smooth', block: 'center' });
          } else {
            window.scrollTo({ top: document.body.scrollHeight, behavior: 'smooth' });
          }
          broadcastToChildFrames(data);
        }
      });

      // 供顶层 Swift evaluateJavaScript 直接调用的全局入口
      window.__agyFrameId = window.__agyFrameId || Math.random().toString(36).slice(2, 10);
      window.__agyEffectiveDark = false;

      // 判断页面当前自身背景是否为浅色（避免对本来就是深色的页面重复反色）
      function isPageBackgroundLight() {
        const candidates = [document.body, document.documentElement];
        for (const el of candidates) {
          if (!el) continue;
          const bg = window.getComputedStyle(el).backgroundColor;
          const m = bg && bg.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\)/);
          if (!m) continue;
          const a = m[4] !== undefined ? parseFloat(m[4]) : 1;
          if (a < 0.08) continue;
          const lum = (0.299 * +m[1] + 0.587 * +m[2] + 0.114 * +m[3]);
          return lum > 135;
        }
        return true;
      }

      function applySmartDarkStyle() {
        const wantDark = window.__agyEffectiveDark;
        let darkStyle = document.getElementById('__agy_smart_dark_style');
        if (!darkStyle) {
          darkStyle = document.createElement('style');
          darkStyle.id = '__agy_smart_dark_style';
          (document.head || document.documentElement).appendChild(darkStyle);
        }

        // 只在最顶层文档应用智能反色滤镜（子 iframe 会跟随整体视觉变化，防止双重反色抵消）
        if (window === window.top && wantDark && isPageBackgroundLight()) {
          darkStyle.textContent = `
            html {
              filter: invert(0.92) hue-rotate(180deg) !important;
              background-color: #121212 !important;
            }
            img, video, canvas, picture, [role="img"] {
              filter: invert(1) hue-rotate(180deg) !important;
            }
          `;
        } else {
          darkStyle.textContent = '';
        }
      }

      window.__agySetColorScheme = function(mode, systemIsDark) {
        let meta = document.querySelector('meta[name="color-scheme"]');
        if (mode === 'dark' || mode === 'light') {
          if (!meta) {
            meta = document.createElement('meta');
            meta.setAttribute('name', 'color-scheme');
            (document.head || document.documentElement).appendChild(meta);
          }
          meta.setAttribute('content', mode);
          document.documentElement.style.colorScheme = mode;
        } else {
          if (meta) {
            meta.setAttribute('content', 'light dark');
          }
          document.documentElement.style.removeProperty('color-scheme');
        }

        window.__agyEffectiveDark = (mode === 'dark') || (mode === 'system' && Boolean(systemIsDark));
        applySmartDarkStyle();
        broadcastToChildFrames({ __agyCmd: 'setColorScheme', mode: mode, systemIsDark: Boolean(systemIsDark) });
      };

      window.__agySetNativeInputMode = function(enabled) {
        window.__agyNativeInputEnabled = Boolean(enabled);
        syncComposerVisibilityLocal();
        broadcastToChildFrames({ __agyCmd: 'setNativeMode', enabled: Boolean(enabled) });
      };

      window.__agyInjectMessage = function(text, autoSubmit) {
        if (tryInjectInCurrentFrame(text, autoSubmit)) {
          return true;
        }
        broadcastToChildFrames({ __agyCmd: 'injectMessage', text: text, autoSubmit: Boolean(autoSubmit) });
        return true;
      };

      // 在当前 Frame 触发网页原本的附件 / 图片选择器
      function tryTriggerAttachmentInCurrentFrame() {
        const inputEl = findComposerInputInCurrentFrame();
        if (!inputEl) return false;
        const wrap = findComposerWrapper(inputEl) || inputEl.parentElement;
        const scope = wrap ? collectAllElementsDeep(wrap) : collectAllElementsDeep(document);

        // 1. 优先直接触发隐藏的文件上传 <input type="file">，在 iOS/macOS 原生弹出图库/文件选择面板
        const allInputs = collectAllElementsDeep(document);
        for (const node of allInputs) {
          if ((node.tagName || '').toUpperCase() === 'INPUT' && node.type === 'file') {
            node.click();
            return true;
          }
        }

        // 2. 若页面按需动态创建 file input，则点击输入卡片里的 "+" / 附件按钮
        const buttons = scope.filter(el => (el.tagName || '').toUpperCase() === 'BUTTON' && !el.disabled);
        for (const btn of buttons) {
          const txt = (btn.innerText || '').trim();
          const hint = ((btn.getAttribute('aria-label') || '') + ' ' + (btn.getAttribute('title') || '')).toLowerCase();
          if (txt === '+' || hint.includes('attach') || hint.includes('upload') || hint.includes('image') || hint.includes('file') || hint.includes('add') || hint.includes('添加') || hint.includes('上传') || hint.includes('附件')) {
            btn.click();
            return true;
          }
        }

        if (buttons.length > 0) {
          // 兜底：输入卡片最左侧第一枚图标按钮通常就是 "+"
          buttons.sort((a, b) => a.getBoundingClientRect().left - b.getBoundingClientRect().left);
          buttons[0].click();
          return true;
        }
        return false;
      }

      function tryAttachFilesInCurrentFrame(items) {
        if (!Array.isArray(items) || items.length === 0) return false;
        const inputEl = typeof findComposerInputInCurrentFrame === 'function'
          ? findComposerInputInCurrentFrame()
          : (typeof findComposerTarget === 'function' ? findComposerTarget() : document.activeElement);
        if (!inputEl) return false;
        try {
          const dt = new DataTransfer();
          for (const item of items) {
            if (!item || !item.base64) continue;
            const binStr = atob(item.base64);
            const bytes = new Uint8Array(binStr.length);
            for (let i = 0; i < binStr.length; i++) {
              bytes[i] = binStr.charCodeAt(i);
            }
            const fileName = item.name || 'image.jpg';
            const mimeType = item.mime || 'image/jpeg';
            const fileObj = new File([bytes], fileName, { type: mimeType });
            dt.items.add(fileObj);
          }
          if (dt.files.length === 0) return false;

          let fileInput = null;
          const allNodes = collectAllElementsDeep(document);
          for (const node of allNodes) {
            if ((node.tagName || '').toUpperCase() === 'INPUT' && node.type === 'file') {
              fileInput = node;
              break;
            }
          }

          if (fileInput) {
            fileInput.files = dt.files;
            fileInput.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
            fileInput.dispatchEvent(new Event('change', { bubbles: true, composed: true }));
          } else {
            inputEl.focus();
            const pasteEvt = new ClipboardEvent('paste', {
              clipboardData: dt,
              bubbles: true,
              cancelable: true,
              composed: true
            });
            inputEl.dispatchEvent(pasteEvt);
          }

          window.webkit?.messageHandlers?.agyBridge?.postMessage({
            type: 'injectResult',
            ok: true
          });
          if (typeof scanAttachmentsInCurrentFrame === 'function') {
            setTimeout(scanAttachmentsInCurrentFrame, 150);
          }
          return true;
        } catch (_) {
          return false;
        }
      }

      window.__agyAttachFiles = function(items) {
        if (tryAttachFilesInCurrentFrame(items)) return true;
        broadcastToChildFrames({ __agyCmd: 'attachFiles', items: items });
        return true;
      };

      window.__agyTriggerAttachment = function() {
        if (tryTriggerAttachmentInCurrentFrame()) {
          return true;
        }
        broadcastToChildFrames({ __agyCmd: 'triggerAttachment' });
        return true;
      };

      // MARK: - 附件缩略图同步与原生删除

      window.__agyThumbCache = window.__agyThumbCache || {};
      window.__agyAttachmentRemoveHandlers = [];
      let lastAttachmentsSignature = '';

      function cacheThumbnailDataURL(srcUrl) {
        if (!srcUrl || window.__agyThumbCache[srcUrl]) return;
        if (srcUrl.startsWith('data:image/')) {
          window.__agyThumbCache[srcUrl] = srcUrl;
          return;
        }
        window.__agyThumbCache[srcUrl] = '__loading__';
        const img = new Image();
        img.crossOrigin = 'anonymous';
        img.onload = function() {
          try {
            const maxDim = 96;
            const scale = Math.min(1, maxDim / Math.max(img.width || 1, img.height || 1));
            const w = Math.max(1, Math.round((img.width || 64) * scale));
            const h = Math.max(1, Math.round((img.height || 64) * scale));
            const canvas = document.createElement('canvas');
            canvas.width = w;
            canvas.height = h;
            const ctx = canvas.getContext('2d');
            ctx.drawImage(img, 0, 0, w, h);
            window.__agyThumbCache[srcUrl] = canvas.toDataURL('image/jpeg', 0.78);
            lastAttachmentsSignature = '';
          } catch (_) {
            window.__agyThumbCache[srcUrl] = '';
          }
        };
        img.onerror = function() {
          window.__agyThumbCache[srcUrl] = '';
        };
        img.src = srcUrl;
      }

      function scanAttachmentsInCurrentFrame() {
        const inputEl = findComposerInputInCurrentFrame();
        if (!inputEl) return;
        const wrap = findComposerWrapper(inputEl);
        if (!wrap) return;

        const nodes = collectAllElementsDeep(wrap);
        const items = [];
        const handlers = [];
        const seenSrc = new Set();

        for (const el of nodes) {
          if ((el.tagName || '').toUpperCase() === 'IMG') {
            const src = el.currentSrc || el.src || '';
            if (!src || seenSrc.has(src)) continue;
            seenSrc.add(src);
            cacheThumbnailDataURL(src);

            // 查找紧邻该图片的移除按钮
            let removeBtn = null;
            let p = el.parentElement;
            for (let d = 0; d < 4 && p && p !== wrap; d++) {
              const btns = collectAllElementsDeep(p).filter(b => (b.tagName || '').toUpperCase() === 'BUTTON');
              if (btns.length > 0) {
                removeBtn = btns[btns.length - 1];
                break;
              }
              p = p.parentElement;
            }
            const idx = handlers.length;
            handlers.push(removeBtn || el);
            const cached = window.__agyThumbCache[src];
            items.push({
              id: 'img_' + idx + '_' + src.slice(-16),
              name: el.getAttribute('alt') || '图片',
              isImage: true,
              thumbnail: (cached && cached !== '__loading__') ? cached : ''
            });
          }
        }

        window.__agyAttachmentRemoveHandlers = handlers;
        const sig = JSON.stringify(items);
        if (sig !== lastAttachmentsSignature) {
          lastAttachmentsSignature = sig;
          window.webkit?.messageHandlers?.agyBridge?.postMessage({
            type: 'attachmentsUpdate',
            frameId: window.__agyFrameId,
            items: items
          });
        }
      }

      function tryRemoveAttachmentInCurrentFrame(index) {
        const target = window.__agyAttachmentRemoveHandlers && window.__agyAttachmentRemoveHandlers[index];
        if (!target) return false;
        if ((target.tagName || '').toUpperCase() === 'BUTTON') {
          target.click();
        } else if (target.parentElement) {
          const btn = target.parentElement.querySelector('button');
          if (btn) btn.click();
        }
        lastAttachmentsSignature = '';
        setTimeout(scanAttachmentsInCurrentFrame, 120);
        return true;
      }

      window.__agyRemoveAttachment = function(index) {
        if (tryRemoveAttachmentInCurrentFrame(index)) return true;
        broadcastToChildFrames({ __agyCmd: 'removeAttachment', index: index });
        return true;
      };

      // MARK: - 模型名称同步与原生菜单切换

      let lastReportedModelName = '';
      function findModelButtonInWrapper(wrap) {
        if (!wrap) return null;
        const buttons = collectAllElementsDeep(wrap).filter(el => (el.tagName || '').toUpperCase() === 'BUTTON');
        for (const btn of buttons) {
          const txt = (btn.innerText || btn.textContent || '').trim();
          const lower = txt.toLowerCase();
          if (lower.includes('gemini') || lower.includes('claude') || lower.includes('gpt') || lower.includes('hydrogen') || lower.includes('carbon') || lower.includes('flash') || lower.includes('pro')) {
            return btn;
          }
        }
        return null;
      }

      function syncModelNameInCurrentFrame() {
        const inputEl = findComposerInputInCurrentFrame();
        if (!inputEl) return;
        const wrap = findComposerWrapper(inputEl);
        const btn = findModelButtonInWrapper(wrap);
        if (!btn) return;
        const modelName = (btn.innerText || btn.textContent || '').replace(/\s+/g, ' ').trim();
        if (modelName && modelName !== lastReportedModelName) {
          lastReportedModelName = modelName;
          window.webkit?.messageHandlers?.agyBridge?.postMessage({
            type: 'modelState',
            modelName: modelName
          });
        }
      }

      function collectVisibleMenuItems() {
        const candidates = collectAllElementsDeep(document).filter(el => {
          const role = (el.getAttribute && el.getAttribute('role')) || '';
          const tag = (el.tagName || '').toUpperCase();
          if (role === 'menuitem' || role === 'option' || role === 'menuitemradio') return true;
          if (tag === 'BUTTON' || tag === 'LI' || tag === 'DIV') {
            const rect = el.getBoundingClientRect();
            if (rect.width > 90 && rect.height >= 24 && rect.height <= 64) {
              const txt = (el.innerText || '').trim();
              const lower = txt.toLowerCase();
              if ((lower.includes('gemini') || lower.includes('claude') || lower.includes('gpt')) && !txt.includes('\n\n')) {
                return true;
              }
            }
          }
          return false;
        });

        const names = [];
        const map = {};
        for (const el of candidates) {
          const rect = el.getBoundingClientRect();
          if (rect.width <= 0 || rect.height <= 0) continue;
          const label = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
          if (!label || label.length > 60 || label === lastReportedModelName) continue;
          if (!map[label]) {
            map[label] = el;
            names.push(label);
          }
        }
        window.__agyModelOptionNodes = map;
        return names;
      }

      function tryReadModelOptionsInCurrentFrame() {
        const inputEl = findComposerInputInCurrentFrame();
        if (!inputEl) return false;
        const wrap = findComposerWrapper(inputEl);
        const btn = findModelButtonInWrapper(wrap);
        if (!btn) return false;

        btn.click();
        setTimeout(() => {
          const options = collectVisibleMenuItems();
          window.webkit?.messageHandlers?.agyBridge?.postMessage({
            type: 'modelOptions',
            options: options
          });
        }, 120);
        return true;
      }

      function trySelectModelInCurrentFrame(modelName) {
        let target = window.__agyModelOptionNodes && window.__agyModelOptionNodes[modelName];
        if (!target || !target.isConnected) {
          const inputEl = findComposerInputInCurrentFrame();
          const wrap = findComposerWrapper(inputEl);
          const btn = findModelButtonInWrapper(wrap);
          if (btn) {
            btn.click();
            setTimeout(() => {
              collectVisibleMenuItems();
              const node = window.__agyModelOptionNodes && window.__agyModelOptionNodes[modelName];
              if (node) {
                node.click();
                setTimeout(syncModelNameInCurrentFrame, 150);
              }
            }, 120);
            return true;
          }
          return false;
        }
        target.click();
        setTimeout(syncModelNameInCurrentFrame, 150);
        return true;
      }

      window.__agyOpenModelMenu = function() {
        if (tryReadModelOptionsInCurrentFrame()) return true;
        broadcastToChildFrames({ __agyCmd: 'openModelMenu' });
        return true;
      };

      window.__agySelectModel = function(modelName) {
        if (trySelectModelInCurrentFrame(modelName)) return true;
        broadcastToChildFrames({ __agyCmd: 'selectModel', modelName: modelName });
        return true;
      };

      window.__agyScrollToApprovalOrBottom = function() {
        if (window.__agyLastApprovalElement) {
          window.__agyLastApprovalElement.scrollIntoView({ behavior: 'smooth', block: 'center' });
        }
        broadcastToChildFrames({ __agyCmd: 'scrollToBottom' });
      };

      let lastApprovalState = false;
      let lastReportedDeviceKey = '';
      let lastComposerPresent = null;

      // 自动探测远程工作台页面左下角的在线设备名称与当前顶部面包屑项目名
      function detectRemoteHostMetadata() {
        let hostLabel = '';
        let projectLabel = '';
        const allNodes = collectAllElementsDeep(document);

        for (const el of allNodes) {
          const rect = el.getBoundingClientRect();
          if (rect.width <= 0 || rect.height <= 0) continue;
          const txt = (el.innerText || el.textContent || '').trim();
          if (!txt || txt.length > 64 || txt.includes('\n')) continue;

          // 左下角设备选择器按钮特征：位于左侧栏底部且必须含连字符（如 mac-mini-xxx），严格排除模型档位词 (High/Medium/Low/Turbo)
          if (!hostLabel && rect.left < 240 && rect.bottom > window.innerHeight - 90 && rect.height <= 44) {
            const lower = txt.toLowerCase();
            const modelWords = ['high', 'medium', 'low', 'turbo', 'fast', 'gemini', 'claude', 'settings'];
            if (txt.includes('-') && !modelWords.includes(lower) && /^[a-z0-9][a-z0-9._-]{4,}$/i.test(txt)) {
              hostLabel = txt;
            }
          }

          // 顶部面包屑特征：包含 "project / conversation"
          if (!projectLabel && rect.top < 72 && rect.left >= 180 && txt.includes(' / ')) {
            const firstSeg = txt.split(' / ')[0].trim();
            if (firstSeg && firstSeg.length <= 40) {
              projectLabel = firstSeg;
            }
          }
        }

        if ((hostLabel || projectLabel) && (location.pathname.startsWith('/r/') || window !== window.top)) {
          const key = location.href + '|' + hostLabel + '|' + projectLabel;
          if (key !== lastReportedDeviceKey) {
            lastReportedDeviceKey = key;
            window.webkit?.messageHandlers?.agyBridge?.postMessage({
              type: 'deviceMetadata',
              hostName: hostLabel,
              projectName: projectLabel
            });
          }
        }
      }

      function periodicCheck() {
        syncComposerVisibilityLocal();
        applySmartDarkStyle();
        if (location.hostname.includes('accounts.google')) {
          if (lastComposerPresent !== false) {
            lastComposerPresent = false;
            window.webkit?.messageHandlers?.agyBridge?.postMessage({
              type: 'composerPresence',
              frameId: window.__agyFrameId,
              present: false
            });
          }
          return;
        }

        const hasComposer = Boolean(findComposerInputInCurrentFrame());
        if (hasComposer !== lastComposerPresent) {
          lastComposerPresent = hasComposer;
          window.webkit?.messageHandlers?.agyBridge?.postMessage({
            type: 'composerPresence',
            frameId: window.__agyFrameId,
            present: hasComposer
          });
        }

        if (window === window.top && location.href !== window.__agyLastReportedHref) {
          window.__agyLastReportedHref = location.href;
          window.webkit?.messageHandlers?.agyBridge?.postMessage({
            type: 'urlChange',
            url: location.href
          });
        }

        detectRemoteHostMetadata();
        scanAttachmentsInCurrentFrame();
        syncModelNameInCurrentFrame();

        const approvalKeywords = ['approve', 'allow', 'proceed', 'accept', 'run command', '允许', '批准', '同意执行'];
        const allNodes = collectAllElementsDeep(document);
        let matchedBtn = null;
        let matchedLabel = '';

        for (const btn of allNodes) {
          if ((btn.tagName || '').toUpperCase() !== 'BUTTON' || btn.disabled) continue;
          const rect = btn.getBoundingClientRect();
          if (rect.width < 24 || rect.height < 20) continue;
          const label = ((btn.innerText || '') + ' ' + (btn.getAttribute('aria-label') || '')).trim();
          const lower = label.toLowerCase();
          if (approvalKeywords.some(k => lower === k || lower.startsWith(k + ' '))) {
            matchedBtn = btn;
            matchedLabel = label;
            break;
          }
        }

        const hasApproval = Boolean(matchedBtn);
        window.__agyLastApprovalElement = matchedBtn;
        if (hasApproval !== lastApprovalState) {
          lastApprovalState = hasApproval;
          window.webkit?.messageHandlers?.agyBridge?.postMessage({
            type: 'approvalState',
            pending: hasApproval,
            hint: matchedLabel
          });
        }
      }

      syncComposerVisibilityLocal();
      setInterval(periodicCheck, 800);
    })();
    """#
}
