// Loads the real component files in a vm context against a small DOM stub.
// Only the browser and the third-party libraries are stubbed.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const DIR = join(dirname(fileURLToPath(import.meta.url)), '..', 'assets', 'components');
const FILES = ['00-core.js', 'ask.js', 'comments.js', 'figures.js', 'progress.js'];

class El {
  constructor(tag, doc) {
    Object.assign(this, { tag, doc, children: [], parent: null, attrs: {}, listeners: {}, style: {},
      id: '', className: '', hidden: false, _text: '', _html: '', disabled: false, value: '' });
  }
  get ownerDocument() { return this.doc; }
  get textContent() { return this._text + this.children.map(c => c.textContent).join(''); }
  set textContent(v) { this.children = []; this._html = ''; this._text = String(v); }
  get innerHTML() { return this._html; }
  set innerHTML(v) { this.children = []; this._text = String(v).replace(/<[^>]+>/g, ''); this._html = String(v); }
  // Like the browser, innerText skips what is not rendered.
  get innerText() {
    if (['script', 'style'].includes(this.tag) || (this.tag === 'details' && !this.attrs.open)) return '';
    return this._text + this.children.map(c => c.innerText).join('');
  }
  cloneNode(deep) {
    const el = Object.assign(new El(this.tag, this.doc), { id: this.id, className: this.className, _text: this._text, attrs: { ...this.attrs } });
    if (deep) el.children = this.children.map(c => Object.assign(c.cloneNode(true), { parent: el }));
    return el;
  }
  adopt(nodes) { nodes.forEach(n => { n.remove(); n.parent = this; }); return nodes; }
  append(...nodes) { this.children.push(...this.adopt(nodes)); }
  prepend(...nodes) { this.children.unshift(...this.adopt(nodes)); }
  replaceChildren(...nodes) { this.children = []; this._text = ''; this._html = ''; this.append(...nodes); }
  after(...nodes) {
    this.adopt(nodes);
    const at = this.parent.children.indexOf(this) + 1;
    this.parent.children.splice(at, 0, ...nodes);
    nodes.forEach(n => { n.parent = this.parent; });
  }
  remove() {
    if (this.parent) this.parent.children.splice(this.parent.children.indexOf(this), 1);
    this.parent = null;
  }
  setAttribute(k, v) { this.attrs[k] = String(v); }
  getAttribute(k) { return k in this.attrs ? this.attrs[k] : null; }
  hasAttribute(k) { return k in this.attrs; }
  addEventListener(type, fn) { (this.listeners[type] ||= []).push(fn); }
  fire(type, event = {}) { (this.listeners[type] || []).forEach(fn => fn({ preventDefault() {}, ...event })); }
  click() { if (!this.disabled) this.fire('click'); }
  focus() { this.doc.focused = this; }
  walk() { return this.children.flatMap(c => [c, ...c.walk()]); }
  querySelectorAll(selector) { return this.walk().filter(el => matches(el, selector)); }
  querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
}

function matchesOne(el, part) {
  const m = part.match(/^([a-z0-9]*)(?:\.([\w-]+))?(?:\[class\*="([^"]+)"\])?$/);
  assert.ok(m, 'selector not supported by the stub: ' + part);
  return (!m[1] || el.tag === m[1])
    && (!m[2] || el.className.split(' ').includes(m[2]))
    && (!m[3] || el.className.includes(m[3]));
}
function matches(el, selector) {
  if (selector.includes(',')) return selector.split(',').some(s => matches(el, s));
  const [right, left] = selector.split(' > ').reverse();
  return matchesOne(el, right) && (!left || (el.parent && matchesOne(el.parent, left)));
}

function page(chapters = ['First chapter text.']) {
  const document = new El('document');
  document.doc = document;
  Object.assign(document, {
    readyState: 'complete',
    createElement: tag => new El(tag, document),
    getElementById: id => document.walk().find(el => el.id === id) || null,
  });
  const add = (parent, tag, props = {}) => {
    const el = Object.assign(new El(tag, document), props);
    parent.append(el);
    return el;
  };
  const main = add(document, 'main');
  chapters.forEach((text, i) => {
    const section = add(main, 'section', { className: 'chapter', id: 'cap-' + (i + 1) });
    add(section, 'p', { _text: text });
  });
  const ask = add(main, 'section', { className: 'ask', id: 'ask', hidden: true });
  add(ask, 'button', { id: 'new-thread' });
  add(ask, 'div', { id: 'tabs' });
  add(ask, 'div', { id: 'thread' });
  add(ask, 'textarea', { id: 'q' });
  add(ask, 'button', { id: 'ask-btn' });
  return { document, main, ask };
}

function load(document, globals = {}) {
  const sandbox = { document, console, setTimeout, clearTimeout,
    crypto: { randomUUID: () => 'id-' + Math.random() }, ...globals };
  sandbox.window = sandbox;
  vm.createContext(sandbox);
  FILES.forEach(name => vm.runInContext(readFileSync(join(DIR, name), 'utf8'), sandbox, { filename: name }));
  return sandbox;
}

const settle = async () => { for (let i = 0; i < 20; i++) await new Promise(r => setImmediate(r)); };

const stubPrism = {
  languages: { rust: {} },
  highlight: (code, _grammar, lang) => '<i data-lang="' + lang + '">' + code + '</i>',
};

function stubDb(seed = {}) {
  const writes = [];
  return {
    writes,
    collection: name => {
      const docs = () => Object.entries(seed[name] || {}).map(([id, v]) => ({ id, data: () => v }));
      const query = { get: async () => ({ docs: docs() }), orderBy: () => query };
      return { ...query, doc: id => ({ set: async v => { writes.push({ name, id, value: v }); } }) };
    },
  };
}
const claudeWith = caps => ({ use: async name => caps[name] ?? null });

test('sanitize runs before insertion', () => {
  const { document } = page();
  const dirty = '<img src=x onerror=alert(1)>';
  const { Book } = load(document, {
    marked: { parse: () => dirty },
    DOMPurify: { sanitize: html => 'CLEAN[' + html + ']' },
  });
  const el = document.createElement('div');
  Book.renderMarkdown(el, '# anything');
  assert.equal(el.innerHTML, 'CLEAN[' + dirty + ']');
});

test('falls back to text without marked', () => {
  const { document } = page();
  const { Book } = load(document);
  const el = document.createElement('div');
  Book.renderMarkdown(el, '**raw** <b>');
  assert.equal(el.textContent, '**raw** <b>');
  assert.equal(el.innerHTML, '');
});

test('falls back to text without DOMPurify, never inserting unsanitized HTML', () => {
  const { document } = page();
  const { Book } = load(document, { marked: { parse: () => '<b>x</b>' } });
  const el = document.createElement('div');
  Book.renderMarkdown(el, 'raw');
  assert.equal(el.textContent, 'raw');
  assert.equal(el.innerHTML, '');
});

test('lightUp tolerates null capabilities', async () => {
  const { document, ask } = page();
  load(document, { claude: { use: async () => null } });
  await settle();
  assert.equal(ask.hidden, true);
  assert.equal(document.querySelectorAll('.c-btn').length, 0);
  assert.equal(document.querySelectorAll('.mark-read').length, 0);
});

test('page works with no window.claude at all', async () => {
  const { document, ask } = page();
  load(document);
  await settle();
  assert.equal(ask.hidden, true);
});

test('a capability that rejects does not break the others', async () => {
  const { document, ask } = page();
  const use = async name => {
    if (name === 'comments') throw new Error('boom');
    return name === 'sample' ? async () => ({ text: 'ok' }) : null;
  };
  load(document, { claude: { use } });
  await settle();
  assert.equal(ask.hidden, false);
});

async function askOne(document, extra = {}) {
  const calls = [];
  const sample = async input => { calls.push(input); return { text: 'answer' }; };
  load(document, { claude: claudeWith({ sample, ...extra }) });
  await settle();
  return {
    calls,
    say: async text => {
      document.getElementById('q').value = text;
      document.getElementById('ask-btn').click();
      await settle();
    },
  };
}

test('the chapter context includes collapsed exercises and drops page chrome', async () => {
  const { document } = page();
  const section = document.querySelector('.chapter');
  const details = document.createElement('details');
  details._text = 'Collapsed solution text.';
  section.append(details);
  for (const [tag, cls, text] of [['script', '', 'var scriptBody;'], ['style', '', '.styleBody {}'], ['button', 'c-btn', 'Comment label']]) {
    const el = document.createElement(tag);
    Object.assign(el, { className: cls, _text: text });
    section.append(el);
  }
  const { calls, say } = await askOne(document);
  await say('q');
  const sent = calls[0][0].content;
  assert.match(sent, /First chapter text\./);
  assert.match(sent, /Collapsed solution text\./);
  assert.doesNotMatch(sent, /scriptBody|styleBody|Comment label|Ask about this chapter/);
  assert.ok(section.querySelector('.chapter-bar'), 'the page itself keeps its chrome');
});

test('the chapter cap follows sample.limits and has a default', async () => {
  const long = 'Z'.repeat(100000);
  const asked = async limits => {
    const { document } = page([long]);
    const calls = [];
    const sample = async input => { calls.push(input); return { text: 'a' }; };
    if (limits) sample.limits = limits;
    load(document, { claude: claudeWith({ sample }) });
    await settle();
    document.getElementById('q').value = 'q';
    document.getElementById('ask-btn').click();
    await settle();
    return calls[0][0].content.match(/Z{2,}/)[0].length;
  };
  assert.equal(await asked(async () => ({ maxPromptBytes: 4000 })), 1000);
  assert.equal(await asked(null), 65536);
  assert.equal(await asked(async () => { throw new Error('no'); }), 65536);
});

test('format rules travel on the last turn', async () => {
  const { document } = page();
  const { calls, say } = await askOne(document);
  await say('first question');
  await say('a follow-up');

  assert.equal(calls.length, 2);
  const input = calls[1];
  assert.deepEqual(Array.from(input, m => m.role), ['user', 'assistant', 'user']);
  assert.match(input[2].content, /^a follow-up\n\nFORMAT:\nWrite in Markdown\./);
  assert.match(input[2].content, /Use a list only for items that are truly parallel\.$/);
  assert.doesNotMatch(input[0].content, /FORMAT:/);
  assert.match(input[0].content, /^You are the author[\s\S]*CHAPTER:\nFirst chapter text\.[\s\S]*QUESTION:\nfirst question$/);
});

test('questions and answers are saved as doubts', async () => {
  const { document } = page();
  const db = stubDb();
  const { say } = await askOne(document, { db });
  await say('why?');
  const last = db.writes.filter(w => w.name === 'doubts').at(-1);
  assert.equal(last.value.title, 'why?');
  assert.equal(typeof last.value.createdAt, 'number');
  assert.deepEqual(Array.from(last.value.messages, m => m.content), ['why?', 'answer']);
  assert.deepEqual(Object.keys(last.value).sort(), ['createdAt', 'messages', 'title']);
});

test('saved threads come back as tabs, and follow-ups continue them', async () => {
  const { document } = page();
  const db = stubDb({ doubts: { d1: { title: 'old', createdAt: 1, messages: [
    { role: 'user', content: 'old q' }, { role: 'assistant', content: 'old a' }] } } });
  const { calls, say } = await askOne(document, { db });
  const tabs = document.getElementById('tabs');
  assert.equal(tabs.children.length, 1);
  tabs.children[0].click();
  assert.equal(tabs.children[0].getAttribute('aria-selected'), 'true');
  await say('more');
  assert.deepEqual(Array.from(calls[0], m => m.role), ['user', 'assistant', 'user']);
  document.getElementById('new-thread').click();
  await say('fresh');
  assert.equal(document.getElementById('tabs').children.length, 2);
  assert.equal(calls[1].length, 1);
});

test('ask uses the chosen chapter as context, not the first one', async () => {
  const { document, ask } = page(['Alpha text.', 'Beta text.', 'Gamma text.']);
  const { calls, say } = await askOne(document);
  const second = document.getElementById('cap-2');
  second.querySelector('.ask-here').click();
  assert.equal(ask.parent, second.parent);
  assert.equal(ask.parent.children.indexOf(ask), ask.parent.children.indexOf(second) + 1);
  assert.equal(document.focused, document.getElementById('q'));
  await say('q');
  assert.match(calls[0][0].content, /Beta text\./);
  assert.doesNotMatch(calls[0][0].content, /Alpha text\.|Gamma text\./);
});

test('ask defaults to the last chapter, next to the panel', async () => {
  const { document } = page(['Alpha text.', 'Beta text.']);
  const { calls, say } = await askOne(document);
  await say('q');
  assert.match(calls[0][0].content, /Beta text\./);
});

test('a failed answer leaves the thread usable', async () => {
  const { document } = page();
  const sample = async () => { throw { code: 'rate_limited' }; };
  load(document, { claude: claudeWith({ sample }) });
  await settle();
  document.getElementById('q').value = 'q';
  document.getElementById('ask-btn').click();
  await settle();
  assert.equal(document.getElementById('ask-btn').disabled, false);
  assert.match(document.getElementById('thread').textContent, /could not answer/);
});

test('comment buttons open the composer on their paragraph', async () => {
  const { document } = page();
  const opened = [];
  const comments = { openComposer: async t => { opened.push(t.element); return { opened: true }; } };
  load(document, { claude: claudeWith({ comments }) });
  await settle();
  const button = document.querySelector('.c-btn');
  button.click();
  assert.equal(opened[0], button.parent);
  assert.equal(button.parent.tag, 'p');
});

test('highlightAll highlights languages with a grammar and skips the rest', () => {
  const { document, main } = page();
  const { Book } = load(document, { Prism: stubPrism });
  const pre = document.createElement('pre');
  const rust = Object.assign(document.createElement('code'), { className: 'language-rust', _text: 'let x' });
  const plain = Object.assign(document.createElement('code'), { className: 'language-text', _text: 'out' });
  pre.append(rust, plain);
  main.append(pre);
  Book.highlightAll(document);
  assert.equal(rust.innerHTML, '<i data-lang="rust">let x</i>');
  assert.equal(plain.innerHTML, '');
  assert.equal(plain.textContent, 'out');
});

test('highlightAll does nothing without Prism', () => {
  const { document } = page();
  const { Book } = load(document);
  const code = Object.assign(document.createElement('code'), { className: 'language-rust', _text: 'a<b' });
  document.append(code);
  Book.highlightAll(document);
  assert.equal(code.textContent, 'a<b');
});

test('slider renders rows and follows its input', () => {
  const { document } = page();
  const { Book } = load(document);
  const el = document.createElement('div');
  Book.slider(el, {
    min: 0, max: 10, value: 3, label: 'Reading',
    rows: v => [['let a = 1 < 2;', 'a = ' + v, v > 5], ['done', '<ok>']],
  });
  const input = el.querySelector('input');
  assert.deepEqual([input.type, input.min, input.max, input.value].map(String), ['range', '0', '10', '3']);
  const live = el.querySelector('pre');
  assert.equal(live.className, 'live');
  assert.equal(live.children.length, 2);
  assert.equal(live.children[0].className, '');
  assert.equal(live.children[0].children[0].innerHTML, 'let a = 1 &lt; 2;');
  assert.equal(live.children[0].children[1].textContent, 'a = 3');
  assert.equal(live.children[1].children[1].textContent, '<ok>');
  input.value = '8';
  input.fire('input');
  assert.equal(live.children[0].children[1].textContent, 'a = 8');
  assert.equal(live.children[0].className, 'hot');
  assert.equal(el.querySelector('output').textContent, '8');
});

test('slider code uses the page highlighter', () => {
  const { document } = page();
  const { Book } = load(document, { Prism: stubPrism });
  const el = document.createElement('div');
  Book.slider(el, { min: 0, max: 1, value: 0, rows: () => [['x', '0']] });
  assert.equal(el.querySelector('pre').children[0].children[0].innerHTML, '<i data-lang="rust">x</i>');
});

test('slider zones place a marker on a bar', () => {
  const { document } = page();
  const { Book } = load(document);
  const el = document.createElement('div');
  Book.slider(el, {
    min: 0, max: 200, value: 50, format: v => v + ' mV',
    zones: [{ from: 0, to: 50, label: 'low', className: 'wet' }],
    rows: () => [],
  });
  const bar = el.querySelector('.bar');
  assert.equal(bar.children[0].style.left, '0%');
  assert.equal(bar.children[0].style.width, '25%');
  const input = el.querySelector('input');
  input.value = '100';
  input.fire('input');
  assert.equal(bar.querySelector('b').style.left, '50%');
  assert.equal(el.querySelector('output').textContent, '100 mV');
});

test('stepper walks its steps and stops at both ends', () => {
  const { document } = page();
  const { Book } = load(document);
  const el = document.createElement('div');
  Book.stepper(el, { steps: [
    { rows: [['let a = 1;', 'a = 1', true]], note: 'bind a' },
    { rows: [['let b = a;', 'b = 1', true]], note: 'bind b' },
  ] });
  const [prev, next] = el.querySelectorAll('button');
  const live = el.querySelector('pre');
  assert.equal(prev.disabled, true);
  assert.equal(live.children[0].children[1].textContent, 'a = 1');
  assert.equal(el.querySelector('output').textContent, '1 / 2');
  assert.equal(el.querySelector('.step-note').textContent, 'bind a');
  next.click();
  assert.equal(next.disabled, true);
  assert.equal(prev.disabled, false);
  assert.equal(live.children[0].children[1].textContent, 'b = 1');
  assert.equal(live.children[0].className, 'hot');
  assert.equal(el.querySelector('.step-note').textContent, 'bind b');
  prev.click();
  assert.equal(el.querySelector('output').textContent, '1 / 2');
});

test('tabs show one panel at a time', () => {
  const { document } = page();
  const { Book } = load(document);
  const el = document.createElement('div');
  const panel = name => {
    const p = document.createElement('div');
    p.setAttribute('data-tab', name);
    el.append(p);
    return p;
  };
  const before = panel('Before');
  const after = panel('After');
  Book.tabs(el);
  const list = el.querySelector('.tabs');
  assert.equal(el.children[0], list);
  assert.equal(list.getAttribute('role'), 'tablist');
  const [b1, b2] = list.children;
  assert.deepEqual([b1.textContent, b2.textContent], ['Before', 'After']);
  assert.deepEqual([before.hidden, after.hidden], [false, true]);
  assert.equal(b1.getAttribute('aria-selected'), 'true');
  b2.click();
  assert.deepEqual([before.hidden, after.hidden], [true, false]);
  assert.deepEqual([b1.getAttribute('aria-selected'), b2.getAttribute('aria-selected')], ['false', 'true']);
});

test('marking a chapter as read writes progress', async () => {
  const { document } = page(['One.', 'Two.']);
  const db = stubDb();
  load(document, { claude: claudeWith({ db }) });
  await settle();
  const button = document.getElementById('cap-2').querySelector('.mark-read');
  assert.equal(button.textContent, 'Mark chapter as read');
  button.click();
  await settle();
  assert.equal(db.writes.length, 1);
  const { name, id, value } = db.writes[0];
  assert.deepEqual([name, id, value.read, typeof value.at], ['progress', 'cap-2', true, 'number']);
  assert.equal(button.disabled, true);
  assert.equal(button.textContent, 'Read');
});

test('chapters already read start marked', async () => {
  const { document } = page(['One.', 'Two.']);
  const db = stubDb({ progress: { 'cap-1': { read: true, at: 5 } } });
  load(document, { claude: claudeWith({ db }) });
  await settle();
  assert.equal(document.getElementById('cap-1').querySelector('.mark-read').disabled, true);
  assert.equal(document.getElementById('cap-2').querySelector('.mark-read').disabled, false);
});

test('a refused progress write lets the reader try again', async () => {
  const { document } = page();
  const db = stubDb();
  db.collection = () => ({ get: async () => ({ docs: [] }), doc: () => ({ set: async () => { throw { code: 'permission_denied' }; } }) });
  load(document, { claude: claudeWith({ db }) });
  await settle();
  const button = document.querySelector('.mark-read');
  button.click();
  await settle();
  assert.equal(button.disabled, false);
  assert.equal(button.textContent, 'Mark chapter as read');
});

test('viewers who cannot write get no progress button', async () => {
  const { document } = page();
  load(document, { claude: claudeWith({ db: stubDb(), user: { can: async () => false } }) });
  await settle();
  assert.equal(document.querySelectorAll('.mark-read').length, 0);
});
