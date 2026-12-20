// "Ask the book": tabbed question threads answered through the sample capability.
Book.ready(async function () {
  const sample = await Book.use('sample');
  if (!sample) return;
  const $ = id => document.getElementById(id);
  const ask = $('ask');
  ask.hidden = false;

  const chapters = [...document.querySelectorAll('.chapter')];
  // The panel starts after the last chapter, so that chapter is the first context.
  let context = chapters[chapters.length - 1] || document.querySelector('main');
  chapters.forEach(section => {
    const b = document.createElement('button');
    b.type = 'button'; b.className = 'ask-here'; b.textContent = 'Ask about this chapter';
    b.addEventListener('click', () => { context = section; section.after(ask); $('q').focus(); });
    Book.chapterBar(section).append(b);
  });

  // A quarter of the byte limit, in UTF-16 units. Each unit takes at most three
  // UTF-8 bytes, so the chapter always leaves room for the thread.
  async function chapterCap() {
    const limits = sample.limits ? await sample.limits().catch(() => null) : null;
    return Math.floor(((limits && limits.maxPromptBytes) || 262144) / 4);
  }
  // textContent, unlike innerText, includes exercises collapsed in <details>.
  async function chapterText() {
    const clone = context.cloneNode(true);
    clone.querySelectorAll('script,style,.c-btn,.chapter-bar').forEach(el => el.remove());
    return clone.textContent.trim().slice(0, await chapterCap());
  }

  const db = await Book.use('db');
  const threads = [];
  let active = null;
  const current = () => threads.find(t => t.id === active) || null;

  function renderTabs() {
    $('tabs').replaceChildren(...threads.map(t => {
      const b = document.createElement('button');
      b.type = 'button'; b.setAttribute('role', 'tab');
      b.setAttribute('aria-selected', String(t.id === active));
      b.textContent = t.title; b.title = t.title;
      b.addEventListener('click', () => { active = t.id; render(); });
      return b;
    }));
  }
  function renderThread() {
    const t = current();
    const rows = t ? t.messages.map(m => [m.role, m.content]) : [];
    if (t && t.pending !== null) rows.push(['assistant', t.pending || 'Thinking...']);
    $('thread').replaceChildren(...rows.map(([role, content]) => {
      const el = document.createElement('div');
      if (role === 'user') { el.className = 'msg-user'; el.textContent = content; }
      else { el.className = 'ask-out'; Book.renderMarkdown(el, content); }
      return el;
    }));
    $('q').placeholder = t ? 'Ask a follow-up' : 'What would you like to know about this chapter?';
    $('ask-btn').textContent = t ? 'Send' : 'Ask';
    $('ask-btn').disabled = !!(t && t.pending !== null);
  }
  function render() { renderTabs(); renderThread(); }
  async function save(t) {
    if (!db) return;
    try {
      await db.collection('doubts').doc(t.id).set({ title: t.title, createdAt: t.createdAt, messages: t.messages });
    } catch (e) { /* The thread stays usable on this page. */ }
  }
  async function send() {
    const q = $('q').value.trim();
    if (!q) return;
    let t = current();
    if (!t) {
      t = { id: crypto.randomUUID(), title: q.slice(0, 60), createdAt: Date.now(), messages: [], pending: null };
      threads.push(t); active = t.id;
    }
    if (t.pending !== null) return;
    t.messages.push({ role: 'user', content: q });
    t.pending = '';
    $('q').value = '';
    render();
    save(t);
    const chapter = await chapterText();
    const format = 'Write in Markdown. Put every identifier, type, function, method, macro, variable, field, value with units in code, and error code in inline backticks, for example `max_retries`, `String::from`, `u16`, `println!`, `E0080`. Put every code sample in a fenced block tagged with its language, never as plain paragraphs. Use **bold** for the key idea of a paragraph and for short lead-in labels such as **A concrete example:**, and *italics* when defining a term. Use a list only for items that are truly parallel.';
    const intro = 'You are the author of this technical book. Answer the reader directly, in the language they write in, with one concrete example, using the chapter as context.\n\nCHAPTER:\n' + chapter + '\n\nQUESTION:\n';
    const last = t.messages.length - 1;
    const input = t.messages.map((m, i) => ({ role: m.role, content: (i === 0 ? intro : '') + m.content + (i === last ? '\n\nFORMAT:\n' + format : '') }));
    try {
      const res = await sample(input, { cache: false, onText: ({ text }) => { t.pending = text; if (t.id === active) renderThread(); } });
      t.messages.push({ role: 'assistant', content: res.text });
    } catch (e) {
      t.messages.push({ role: 'assistant', content: e && e.text ? e.text : 'The book could not answer right now. Try again in a moment.' });
    }
    t.pending = null;
    if (t.id === active) renderThread();
    save(t);
  }
  $('ask-btn').addEventListener('click', send);
  $('q').addEventListener('keydown', e => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); send(); } });
  $('new-thread').addEventListener('click', () => { active = null; render(); $('q').focus(); });
  render();
  if (db) {
    try {
      const snap = await db.collection('doubts').orderBy('createdAt').get();
      snap.docs.forEach(d => { const v = d.data(); if (v) threads.push({ id: d.id, title: v.title, createdAt: v.createdAt, messages: v.messages || [], pending: null }); });
      render();
    } catch (e) { /* Past questions stay hidden; new ones still work. */ }
  }
});
