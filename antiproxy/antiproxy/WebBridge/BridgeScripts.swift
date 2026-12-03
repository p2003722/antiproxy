import Foundation

/// 注入 Antigravity Remote 全层级 Frame 与 Shadow DOM 的无滚动条样式与双向桥接脚本
enum BridgeScripts {
    static let messageHandlerName = "agyBridge"

    /// 穿透所有 Frame 与 Shadow Root 隐藏滚动条
    static let hideScrollbarsJS: String = #"""
    (function() {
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

      window.__agyTriggerAttachment = function() {
        if (tryTriggerAttachmentInCurrentFrame()) {
          return true;
        }
        broadcastToChildFrames({ __agyCmd: 'triggerAttachment' });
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

          // 左下角设备选择器按钮特征：位于左侧栏底部，形如 hostname-xxx
          if (!hostLabel && rect.left < 240 && rect.bottom > window.innerHeight - 90 && rect.height <= 44) {
            const lower = txt.toLowerCase();
            if (lower !== 'settings' && !lower.includes('conversation') && !lower.includes('customization') && /^[a-z0-9][a-z0-9._-]{3,}$/i.test(txt)) {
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

        detectRemoteHostMetadata();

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
