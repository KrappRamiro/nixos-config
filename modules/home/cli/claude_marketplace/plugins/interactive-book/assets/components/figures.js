// Interactive figures for chapters: Book.slider, Book.stepper, and Book.tabs.
(function () {
  let serial = 0;

  function make(tag, className, parent) {
    const el = document.createElement(tag);
    if (className) el.className = className;
    if (parent) parent.append(el);
    return el;
  }

  // rows: [[code, liveValue, hot], ...]. A hot row gets the orange highlight.
  function renderRows(pre, rows, lang) {
    pre.replaceChildren(...rows.map(([code, live, hot]) => {
      const row = make('div', hot ? 'hot' : '');
      make('span', '', row).innerHTML = Book.highlight(code, lang);
      make('span', '', row).textContent = live === undefined ? '' : live;
      return row;
    }));
  }

  // opts: min, max, value, rows(value), and optionally label, format(value),
  // lang (default rust), and zones [{from, to, label, className}], where
  // className is "wet" or "dry" from the shell's bar styles.
  function slider(el, opts) {
    const { min, max, value, rows, label, format = String, lang = 'rust', zones } = opts;
    const percent = v => (v - min) / (max - min) * 100 + '%';
    const controls = make('div', 'controls', el);
    const input = make('input');
    input.id = 'book-slider-' + (++serial);
    if (label) {
      const l = make('label', '', controls);
      l.setAttribute('for', input.id);
      l.textContent = label;
    }
    controls.append(input);
    Object.assign(input, { type: 'range', min, max, value });
    const output = make('output', '', controls);

    let mark = null;
    if (zones) {
      const bar = make('div', 'bar', el);
      bar.setAttribute('aria-hidden', 'true');
      zones.forEach(z => {
        const zone = make('i', z.className, bar);
        zone.textContent = z.label;
        zone.style.left = percent(z.from);
        zone.style.width = (z.to - z.from) / (max - min) * 100 + '%';
      });
      mark = make('b', '', bar);
    }
    const live = make('pre', 'live', el);

    function update() {
      const v = Number(input.value);
      output.textContent = format(v);
      if (mark) mark.style.left = percent(v);
      renderRows(live, rows(v), lang);
    }
    input.addEventListener('input', update);
    update();
  }

  // opts: steps [{rows: [[code, liveValue, hot], ...], note}], and optionally lang.
  function stepper(el, { steps, lang = 'rust' }) {
    if (!steps.length) return;
    const controls = make('div', 'controls', el);
    const button = text => {
      const b = make('button', '', controls);
      b.type = 'button'; b.textContent = text;
      return b;
    };
    const prev = button('Previous');
    const next = button('Next');
    const output = make('output', '', controls);
    const live = make('pre', 'live', el);
    const note = make('div', 'step-note', el);
    note.setAttribute('aria-live', 'polite');

    let at = 0;
    function show(i) {
      at = i;
      renderRows(live, steps[at].rows, lang);
      note.textContent = steps[at].note || '';
      output.textContent = (at + 1) + ' / ' + steps.length;
      prev.disabled = at === 0;
      next.disabled = at === steps.length - 1;
    }
    prev.addEventListener('click', () => show(at - 1));
    next.addEventListener('click', () => show(at + 1));
    show(0);
  }

  // Turns the children of el that carry data-tab="Name" into tabs.
  function tabs(el) {
    const panels = [...el.children].filter(c => c.hasAttribute('data-tab'));
    const list = make('div', 'tabs');
    list.setAttribute('role', 'tablist');
    const buttons = panels.map((panel, i) => {
      panel.setAttribute('role', 'tabpanel');
      const b = make('button', '', list);
      b.type = 'button'; b.setAttribute('role', 'tab');
      b.textContent = panel.getAttribute('data-tab');
      b.addEventListener('click', () => show(i));
      return b;
    });
    function show(active) {
      panels.forEach((panel, i) => { panel.hidden = i !== active; });
      buttons.forEach((b, i) => b.setAttribute('aria-selected', String(i === active)));
    }
    el.prepend(list);
    show(0);
  }

  Object.assign(Book, { slider, stepper, tabs });
})();
