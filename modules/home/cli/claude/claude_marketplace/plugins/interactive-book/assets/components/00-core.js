// Shared helpers. The other component files and chapter scripts use window.Book.
(function () {
  const esc = s => s.replace(/[&<>]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));

  function grammar(lang) {
    const g = window.Prism && window.Prism.languages[lang];
    return typeof g === 'object' ? g : null;
  }

  function highlight(code, lang) {
    const g = grammar(lang);
    return g ? window.Prism.highlight(code, g, lang) : esc(code);
  }

  function highlightAll(root) {
    root.querySelectorAll('code[class*="language-"]').forEach(el => {
      const lang = el.className.match(/language-([\w-]+)/)[1];
      if (grammar(lang)) el.innerHTML = highlight(el.textContent, lang);
    });
  }

  function renderMarkdown(el, text) {
    if (!window.marked || !window.DOMPurify) { el.textContent = text; return; }
    el.innerHTML = window.DOMPurify.sanitize(window.marked.parse(text));
    highlightAll(el);
  }

  // Resolves null when a capability is missing, so callers have one case to handle.
  async function use(name) {
    if (!window.claude || !window.claude.use) return null;
    try { return await window.claude.use(name); } catch (e) { return null; }
  }

  function ready(fn) {
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', fn);
    else fn();
  }

  // The row of buttons at the end of a chapter, created on first use.
  const bars = new WeakMap();
  function chapterBar(section) {
    if (!bars.has(section)) {
      const bar = document.createElement('div');
      bar.className = 'chapter-bar';
      section.append(bar);
      bars.set(section, bar);
    }
    return bars.get(section);
  }

  window.Book = { highlight, highlightAll, renderMarkdown, use, ready, chapterBar };
  ready(() => highlightAll(document));
})();
