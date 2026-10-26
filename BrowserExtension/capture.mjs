export function validateCapture(value) {
  if (value?.schemaVersion !== 1 || !['page', 'selection'].includes(value.kind) || typeof value.title !== 'string' || typeof value.text !== 'string' || !value.text.trim()) {
    throw new Error('No readable text. Select a passage and try again.');
  }
  const url = new URL(value.sourceURL);
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || /\s/.test(value.sourceURL)) {
    throw new Error('Use a normal webpage. Browser settings and protected pages cannot be captured.');
  }
  if (new TextEncoder().encode(value.text).length > 80000 || new TextEncoder().encode(JSON.stringify(value)).length > 262144) {
    throw new Error('This page is too long. Select a smaller passage to summarize.');
  }
  return value;
}

// Self-contained because Chrome serializes this function into the selected tab.
export function captureCurrentPage() {
  const selection = window.getSelection()?.toString().trim();
  let text = selection;
  if (!text) {
    const root = document.querySelector('article') || document.querySelector('main,[role="main"]') || document.body;
    const selector = 'p,h1,h2,h3,h4,h5,h6,li,blockquote,pre,figcaption,td';
    const excluded = 'nav,header,footer,aside,script,style,noscript,button,[hidden],[aria-hidden="true"],[contenteditable="true"]';
    const blocks = [...root.querySelectorAll(selector)].filter(node => {
      if (node.closest(excluded) || !node.getClientRects().length) return false;
      const style = getComputedStyle(node);
      if (style.visibility === 'hidden' || style.visibility === 'collapse') return false;
      // Prefer outer blocks to avoid repeating list items and quoted paragraphs.
      for (let ancestor = node.parentElement; ancestor && ancestor !== root; ancestor = ancestor.parentElement) {
        if (ancestor.matches(selector)) return false;
      }
      return true;
    });
    text = blocks.map(node => node.innerText.trim()).filter(Boolean).join('\n\n');
    // A bare text page has no block elements; rendered innerText still skips hidden text.
    if (!text && !root.querySelector(selector)) text = root.innerText?.trim() || '';
  }
  return {schemaVersion: 1, kind: selection ? 'selection' : 'page', title: document.title || location.hostname, text: text || '', sourceURL: location.href};
}
