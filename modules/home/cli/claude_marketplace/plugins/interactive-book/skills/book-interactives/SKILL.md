---
name: book-interactives
description: Use when adding a slider, step-through, tabs, simulator, or diagram to an interactive book chapter, or when deciding whether a passage needs one. Covers when each component earns its place and gives a working example of each against the Book API.
---

# Book interactives

An interactive piece is a simulation that reproduces the real logic. It earns its place when moving something teaches what a paragraph can only assert. If a reader would learn the same thing from a sentence, write the sentence. Figures still get a numbered caption and a mention in the prose, as `book-voice` describes.

| Component | Earns its place when |
| --- | --- |
| `Book.slider` | A value varies and the reader should watch the code or result respond, especially near a threshold. |
| `Book.stepper` | Order matters: execution, state changing across lines, a sequence of events. |
| `Book.tabs` | Two versions of the same thing deserve comparison, such as before and after code. |
| Simulator (inline script) | The reader should feed in their own input, or the logic has branches a slider can't show. |
| Mermaid | The idea is a flow or a structure of boxes and arrows. This is the default for diagrams. |
| Inline SVG | The figure needs a custom drawing that Mermaid can't express. |
| Memory diagram (inline SVG) | The prose says where values live or what points to what: a pointer, a reference, a heap allocation, a table of functions. |

A static figure follows a different rule from the interactive pieces. Whenever the prose asks the reader to build a picture in their head, draw that picture, even when every sentence is correct on its own. The figure sits beside the prose and never replaces it.

## Rules for every component

- All chapters share one page, so give each element a unique `id`, such as `fig-4-1` for Figure 4-1, and wrap each inline script in a block (`{ ... }`) so that its `const` names can't collide with another chapter's.
- Every figure needs the id `fig-N-M`, because prose links to it as `#fig-N-M`. When no element inside the figure already holds that id, put it on the `<figure>`.
- Put the `<script>` after the element it uses. `Book` loads before the chapters, so chapter scripts can call it directly.
- The real logic in a simulation must match the code in the chapter. Copy the computation from the verified code and keep the same names.
- Write every label in the book's language. The buttons `Previous` and `Next` are fixed in English by the component.
- Code in `rows` is highlighted with `lang`, which defaults to `rust`. The page loads Prism grammars for `rust`, `bash`, `c`, `cpp`, `go`, `json`, `nix`, `python`, `toml`, `typescript`, `yaml`, `sql`, `markup`, `css`, `clike`, and `javascript`. Any other language falls back to plain escaped text, so a book in another language needs its Prism component added to the shell at the same pinned version.
- A piece that needs a capability gets it through `await Book.use(name)`, which resolves to `null` when the capability is missing. The chapter must still read correctly in that case.

A row in `rows` is `[code, liveValue, hot]`. `code` is a line of source, `liveValue` is the text shown on the right (`undefined` for none), and a true `hot` marks the row with the orange highlight.

## Book.slider

`Book.slider(el, opts)` takes `min`, `max`, `value`, and `rows(value)`, which returns the rows for the current value. Optional: `label`, `format(value)` for the readout, `lang`, and `zones`, a list of `{from, to, label, className}` in slider units that draws a bar with a marker. `className` is `wet` or `dry`, the two zone styles in the shell.

```html
<figure>
  <div id="fig-4-1"></div>
  <figcaption>Figure 4-1. Where a raw reading lands between the two limits</figcaption>
</figure>
<script>
{
  const dry = 2300, wet = 800;
  const percent = raw => Math.round((dry - raw) * 100 / (dry - wet));
  Book.slider(document.getElementById('fig-4-1'), {
    min: 800, max: 2300, value: 1500,
    label: 'raw',
    format: raw => raw + ' / ' + percent(raw) + '%',
    zones: [
      { from: 800, to: 1400, label: 'wet', className: 'wet' },
      { from: 1400, to: 2300, label: 'dry', className: 'dry' }
    ],
    rows: raw => [
      ['let raw = read_adc();', String(raw)],
      ['let span = DRY - WET;', String(dry - wet)],
      ['let pct = (DRY - raw) * 100 / span;', percent(raw) + '%', true]
    ]
  });
}
</script>
```

## Book.stepper

`Book.stepper(el, {steps})` shows one step at a time with Previous and Next buttons. Each step is `{rows, note}`, and `note` explains what just happened. `lang` is optional.

```html
<figure>
  <div id="fig-4-2"></div>
  <figcaption>Figure 4-2. A move, one line at a time</figcaption>
</figure>
<script>
{
  const a = 'let a = String::from("hi");';
  const b = 'let b = a;';
  const c = 'println!("{b}");';
  Book.stepper(document.getElementById('fig-4-2'), {
    steps: [
      { rows: [[a, 'a owns "hi"', true], [b], [c]],
        note: 'a owns the string on the heap.' },
      { rows: [[a, 'moved'], [b, 'b owns "hi"', true], [c]],
        note: 'The value moves to b, and a can no longer be used.' },
      { rows: [[a, 'moved'], [b, 'b owns "hi"'], [c, 'prints hi', true]],
        note: 'b is the owner, so printing through b compiles.' }
    ]
  });
}
</script>
```

## Book.tabs

`Book.tabs(el)` turns the children of `el` that carry `data-tab="Name"` into tabs, showing the first. The code inside highlights like any other code block and needs a `language-*` class, because `book-lint` checks it.

```html
<figure>
  <div id="fig-4-3">
    <div data-tab="Before">
      <pre><code class="language-rust">fn percent(raw: u16, dry: u16, wet: u16) -&gt; u8 { /* ... */ }</code></pre>
    </div>
    <div data-tab="After">
      <pre><code class="language-rust">impl Calibration {
    fn percent(&amp;self, raw: u16) -&gt; u8 { /* ... */ }
}</code></pre>
    </div>
  </div>
  <figcaption>Figure 4-3. The same computation, before and after the limits got a type</figcaption>
</figure>
<script>
Book.tabs(document.getElementById('fig-4-3'));
</script>
```

## Simulators

A simulator is an inline script in the chapter, built from the shell's classes: `.controls` for the row of inputs, `input[type=number]`, `.live` for code rows, and `.status` with `ok` or `bad` for a verdict. `Book.highlight(code, lang)` returns highlighted HTML when a script writes its own code.

```html
<figure id="fig-4-4">
  <div class="controls">
    <label for="sim-4-4">dry limit</label>
    <input id="sim-4-4" type="number" value="780">
  </div>
  <div class="status" id="sim-4-4-out"></div>
  <figcaption>Figure 4-4. The check that rejects an impossible calibration</figcaption>
</figure>
<script>
{
  const wet = 800;
  const input = document.getElementById('sim-4-4');
  const out = document.getElementById('sim-4-4-out');
  function run() {
    const dry = Number(input.value);
    const valid = dry > wet;
    out.className = 'status ' + (valid ? 'ok' : 'bad');
    out.textContent = valid
      ? 'Ok: dry ' + dry + ' is above wet ' + wet
      : 'Error: dry ' + dry + ' must be above wet ' + wet;
  }
  input.addEventListener('input', run);
  run();
}
</script>
```

## Diagrams

Use native Mermaid for flowcharts and similar diagrams. Artifacts render `<pre class="mermaid">` with no library, so never add a Mermaid script. `book-lint` does not require a language class here, because the block holds no `<code>`.

```html
<figure id="fig-4-5">
  <pre class="mermaid">
flowchart LR
  sensor --> ADC --> firmware
  </pre>
  <figcaption>Figure 4-5. The path of one reading</figcaption>
</figure>
```

Keep inline SVG for custom figures. Use the theme tokens for color so that the drawing works in light and dark, and the shell styles `text` inside it.

```html
<figure id="fig-4-6">
  <svg viewBox="0 0 420 90" role="img" aria-label="A sensor feeds the ADC, which feeds the firmware">
    <g fill="none" stroke="var(--line)" stroke-width="2">
      <rect x="10" y="20" width="110" height="50"/>
      <rect x="155" y="20" width="110" height="50"/>
      <rect x="300" y="20" width="110" height="50"/>
      <path d="M120 45h35M265 45h35" stroke="var(--orange)"/>
    </g>
    <text x="65" y="50" text-anchor="middle">sensor</text>
    <text x="210" y="50" text-anchor="middle">ADC</text>
    <text x="355" y="50" text-anchor="middle">firmware</text>
  </svg>
  <figcaption>Figure 4-6. The path of one reading, drawn by hand</figcaption>
</figure>
```

### Memory diagrams

*The Rust Programming Language* draws a `String` as a table of `ptr`, `len`, and `capacity` with an arrow into a second table holding the bytes. That figure is the model for any passage about memory. Each value is a box, a box holding a pointer has a cell for it, and an arrow leaves that cell and ends on what it points to. Label every cell with the field's name, and put a real value in it when the prose names one.

A passage that says a trait object is "two pointers, one to the data and one to a table of functions" needs this figure:

```html
<figure id="fig-4-7">
  <svg viewBox="0 0 460 170" role="img" aria-label="A &amp;dyn Shape holds two pointers: one to a Circle, one to the vtable for Circle">
    <defs>
      <marker id="fig-4-7-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto">
        <path d="M0 0L10 5L0 10z" fill="var(--orange)"/>
      </marker>
    </defs>
    <g fill="none" stroke="var(--line)" stroke-width="2">
      <rect x="10" y="30" width="110" height="40"/>
      <rect x="10" y="70" width="110" height="40"/>
      <rect x="250" y="10" width="200" height="50"/>
      <rect x="250" y="90" width="200" height="70"/>
    </g>
    <g stroke="var(--orange)" stroke-width="2" fill="none" marker-end="url(#fig-4-7-arrow)">
      <path d="M120 50L248 35"/>
      <path d="M120 90L248 120"/>
    </g>
    <text x="65" y="22" text-anchor="middle">&amp;dyn Shape</text>
    <text x="65" y="55" text-anchor="middle">data</text>
    <text x="65" y="95" text-anchor="middle">vtable</text>
    <text x="350" y="40" text-anchor="middle">Circle { radius: 2.0 }</text>
    <text x="350" y="112" text-anchor="middle">vtable for Circle</text>
    <text x="350" y="132" text-anchor="middle">draw: Circle::draw</text>
    <text x="350" y="150" text-anchor="middle">area: Circle::area</text>
  </svg>
  <figcaption>Figure 4-7. A trait object is two pointers, one to the value and one to its type's table of functions</figcaption>
</figure>
```

Give a marker an id that starts with the figure's id, as `fig-4-7-arrow` does, because all chapters share one page and two markers with the same id would collide.

## Check it in a browser

The tests cover the components, and a chapter's inline script is covered by nothing else. If the session has a browser tool, open `book/dist/book.html` with it and move every control once before calling a chapter done. Otherwise, tell the user that the inline scripts were not exercised.
