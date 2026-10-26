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
    const excluded = 'nav,header,footer,aside,script,style,noscript,button,[hidden],[aria-hidden="true"]';
    const omitted = node => {
      if (node.matches(excluded) || node.isContentEditable) return true;
      const style = getComputedStyle(node);
      return style.display === 'none' || style.visibility === 'hidden' || style.visibility === 'collapse';
    };
    const readable = node => {
      for (let ancestor = node; ancestor; ancestor = ancestor.parentElement) {
        if (omitted(ancestor)) return false;
      }
      return true;
    };
    // Read text nodes only after pruning excluded subtrees. innerText on an
    // accepted parent would otherwise include aria-hidden and control text.
    const renderedText = node => {
      if (node.nodeType === Node.TEXT_NODE) return node.textContent;
      if (node.nodeType !== Node.ELEMENT_NODE || omitted(node)) return '';
      if (node.tagName === 'BR') return '\n';
      const content = [...node.childNodes].map(renderedText).join('');
      const block = !['inline', 'contents', 'inline-block'].includes(getComputedStyle(node).display);
      return block ? '\n' + content + '\n' : content;
    };
    const normalize = value => value.replace(/[^\S\n]+/g, ' ').replace(/ *\n */g, '\n').replace(/\n{3,}/g, '\n\n').trim();
    const blocks = [...root.querySelectorAll(selector)].filter(node => {
      if (!readable(node) || !node.getClientRects().length) return false;
      // Prefer outer blocks to avoid repeating list items and quoted paragraphs.
      for (let ancestor = node.parentElement; ancestor && ancestor !== root; ancestor = ancestor.parentElement) {
        if (ancestor.matches(selector)) return false;
      }
      return true;
    });
    text = blocks.map(node => normalize(renderedText(node))).filter(Boolean).join('\n\n');
    if (!text && !root.querySelector(selector) && readable(root)) text = normalize(renderedText(root));
  }
  return {schemaVersion: 1, kind: selection ? 'selection' : 'page', title: document.title || location.hostname, text: text || '', sourceURL: location.href};
}
