// 注入 Android WebView 及开放 Shadow Root，隐藏滚动条并禁止过度拉伸与点击高亮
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
