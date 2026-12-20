---
name: new-website
description: Use when starting a new website, landing page or one-page site for the user, or when a site made from web-starter needs its design, mocks, copy review or a template update. Creates the project from the web-starter Copier template and runs the method that keeps a site from looking machine-made, from real material and references through mock rounds to the final filter.
---

# New website

The user's sites start from the Copier template
[KrappRamiro/web-starter](https://github.com/KrappRamiro/web-starter):
Astro 6 on Cloudflare Workers, OpenTofu, devenv, the anti AI look test, link
previews, CSP, visual regression and Lighthouse. The method below is how
club-vanta.com was built; the template's `CLAUDE.md` holds the rules and the
traps. Follow the steps in order: the order is what keeps the result from
looking generic. Start with `superpowers:brainstorming` for the conversation
itself; this skill says what that conversation must cover.

## 1. Create the project

```bash
nix run nixpkgs#copier -- copy gh:KrappRamiro/web-starter ~/dev/<name>
cd ~/dev/<name>
npm install
npx prettier --write .
git init -b main && git add -A && git commit -m "chore: start from web-starter"
direnv allow
```

Copier asks the name, the domain, the Cloudflare zone, the GitHub repo, the
language (`es-AR` or `en`) and whether the site reads an API at request
time. Never pass `--trust`: the template runs no code. Prettier runs once
because rendered line breaks depend on the answers.

Repos owned by `KrappRamiro` or the `club-vanta` org are personal (see the
`git-accounts` rule). Infra and the first deploy: the site's
`infra/README.md`. Credentials live in `~/.config/web-starter/cloudflare.env`
(never print it). The OpenTofu state bucket already exists.

## 2. Real material before any design

Ask for the owner's own material and read it: their posts, documents, logo,
photos they may use, rules, the voice they write in. Write
`docs/contexto.md` (who runs it, who visits, what should happen to a
visitor, the voice with examples, the sources). Copy may only state what
these sources say. No stock images, no blobs, no invented features.

## 3. Who lands, and what should happen

Ask who arrives at the site and what they should do or feel. Ask about
people who already know the owner too. This decides the order of the page.

## 4. References from One Page Love

Use the One Page Love MCP to pull 5 to 10 real sites in the genre. For each
useful one, save a screenshot, the URL and two lists (what we take, what we
do not) in `docs/referencias/`. Explain which choices fit the brief.
**Study only**: never copy code or assets from a gallery site. Code may come
only from a template whose license allows it, with the license kept.

## 5. DESIGN.md, by hand, with the owner

Fill `DESIGN.md`: two fonts at most, few colors (`primary`, `neutral`,
`accent`), one radius, one spacing scale, fluid sizes from Utopia. Say what
is kept, not only what is avoided. Ask whether the palette is a "tasteful
default" (cream and terracotta, all monochrome). Then `npm run tokens`.

## 6. Mock rounds (visual companion)

- First round: three directions taken from the owner's own material, not
  from generic styles. Then variants of the ones they like. Keep one "odd
  thing" of their own.
- Every mock shows **375, 1440 and 2560 px** from the first round. Half-empty
  desktop pages were the most repeated correction on club-vanta.com.
- **Real content only**: the owner's texts and images, never lorem ipsum.
- **Every text names its source** (a post, a document, or "Claude
  proposal"). Proposed texts are approved one by one. Never define the
  owner by what they are not ("not X, but Y").
- Fonts that read as "very Claude" (Inter, Georgia, uppercase monospace
  labels) are out before anyone asks.
- Include the **link preview card** (`scripts/og-card.mjs`) in a mock round
  and design it with the rest.
- Log every choice and every rejected text, with the reason, in
  `docs/decisiones.md`. Save the approved mocks in `docs/mocks/`.

## 7. Build section by section

Build against the approved mock, one section at a time. After each one,
screenshot the mock and the site at the same width (375 and 1440 at
least), list the differences, then fix them. Every page needs a `card` in
`src/og-cards.json` and a real description. Pages that read live data set
`prerender = false` and show data, empty and error states, each with an e2e
test.

## 8. Final filter

- `npm run check`, `npm run test:run`, `npm run build`, `npm run test:e2e`.
- `npm run test:visual -- --update-snapshots` once the design is approved;
  look at the images, commit them.
- The Vercel Web Interface Guidelines, fetched at review time from
  https://github.com/vercel-labs/web-interface-guidelines, as a checklist
  for focus, keyboard, forms, fonts and motion.
- Text review of everything not copied from the sources, against the AI
  writing signs (Wikipedia "Signs of AI writing", the patterns humanizer
  uses): "not X but Y" constructions, one-line punchlines, forced triads,
  decorative bold, grandiose phrasing ("a testament to"), marketing verbs.
  Then against the voice in `docs/contexto.md`.
- Check the live preview with an Open Graph validator. WhatsApp caches
  previews: a fixed image may need a new URL to show.

## 9. The owner's pass

Before publishing, someone from the owner's side walks the site on a phone
and a computer and marks what does not sound like them. The last taste call
is theirs.

## 10. Keep it alive

- Every session adds a bullet to "Traps and practices" in `docs/site.md`
  when something costs time that the code does not explain.
- A trap or fix that would help every site goes to web-starter as a pull
  request (`gh repo clone KrappRamiro/web-starter`, edit under `template/`,
  render both variants with `scripts/render.sh`, run their checks).

## Updating a site from the template

```bash
nix run nixpkgs#copier -- update --defaults
npm install && npx prettier --write .
```

Conflicts come back as `<<<<<<<` markers inside files: resolve them like a
git merge. Site-owned files (`docs/`, `DESIGN.md`, `src/og-cards.json`, the
card design, the home page, the lockfile) are never overwritten; if one is
deleted, the next update creates it again, so keep an empty file to drop one
for good.
