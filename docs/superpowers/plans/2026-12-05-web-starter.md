# web-starter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Copier template (`KrappRamiro/web-starter`) that starts Astro sites on Cloudflare Workers with the club-vanta practices, a global `new-website` skill plus the One Page Love MCP in nixos-config, and `club-vanta` treated as a personal GitHub owner.

**Architecture:** Three parts. Part A changes nixos-config (accounts wiring, MCP, skill). Part B builds the template repo at `~/dev/web-starter`, whose own CI renders it in two variants and runs every check on the result. Part C deploys a demo site generated from the template on a `krapp.dev` subdomain to prove the whole path, including `copier update`.

**Tech Stack:** Copier (through `nix run nixpkgs#copier`), Astro 6 with `@astrojs/cloudflare`, Wrangler, OpenTofu with the Cloudflare provider `~> 5` and an R2 `s3` backend, devenv, Vitest, Playwright with axe, Lighthouse CI, GitHub Actions, Nix/Home Manager.

**Spec:** `docs/superpowers/specs/2026-12-05-web-starter-design.md` (in nixos-config). Read it first; this plan does not repeat its reasons.

**Reference implementation:** `~/dev/vanta/club-vanta-com`. Copy and generalize from it; never copy Club Vanta names, colors, fonts, copy or the carnet exception into the template.

## Global Constraints

- No em dashes and no Latin abbreviations in any file, comment or commit message.
- Tools from Nix only: Copier via `nix run nixpkgs#copier --`; project toolchain from devenv (`nodejs_24`, OpenTofu, Nix-built Chromium for Playwright).
- All Cloudflare resources in OpenTofu (`tofu`), never the dashboard. Only one-time account steps are manual, documented in `infra/README.md`.
- The template has no `_tasks`, migrations or Jinja extensions (`copier copy` must never need `--trust`).
- Every HTML page starts with `<meta charset="utf-8">`.
- Static by default; a page renders on demand only with `export const prerender = false`.
- Pinned versions: copy the versions in `~/dev/vanta/club-vanta-com/package.json` (Astro 6.4.8, `@astrojs/cloudflare` 13.7.0, wrangler 4.166.0, Playwright 1.64.1, Vitest 5.1.1, and the rest); new packages get exact versions.
- Secrets: never print or commit `~/.config/web-starter/cloudflare.env` or any `.envrc.local`. Generated sites source that file from `.envrc.local`.
- R2 state bucket name: `krapp-tofu-state`; state key per site: `sites/<project_name>/terraform.tfstate`.
- Before committing in nixos-config, check `git config user.email` is the personal one.

## Review Focus

1. A site on a subdomain (`domain` differs from `zone`, for example `demo.krapp.dev` in zone `krapp.dev`) gets no `www` record or redirect. Test in Task 9.
2. A page without a description or link-preview image fails the build instead of shipping a bare preview. Test in Task 6.
3. The CSP blocks something the site needs (the remote image fallback script, the Cloudflare analytics beacon): the browser console shows no CSP violation on any page. Test in Task 7.
4. `copier update` on a site that grew its own traps in `docs/site.md` and filled `DESIGN.md` applies without conflict markers. Test in Task 11.
5. A freshly generated site with an empty `DESIGN.md` (no fonts or colors chosen yet) still passes `check`, `test:run`, `build` and `test:e2e`. Test in Task 3.

---

## Part A: nixos-config

### Task 1: `club-vanta` counts as a personal owner

**Files:**
- Modify: `modules/home/cli/git.nix` (the `includes` list)
- Modify: `modules/home/cli/gh.nix` (`personalUser` becomes an owners list)
- Modify: `modules/home/cli/claude_code_rules/git-accounts.md`

**Interfaces:**
- Produces: `personalOwners = [ "KrappRamiro" "club-vanta" ]` in `gh.nix`; the token account stays `KrappRamiro`.

- [ ] **Step 1:** In `git.nix`, add two `includeIf` entries mirroring the `KrappRamiro` ones for `git@github.com:club-vanta/**` and `https://github.com/club-vanta/**`, same `contents.user.email`.
- [ ] **Step 2:** In `gh.nix`, replace the single-owner `case` patterns with a loop over `personalOwners`; the token is still `auth token -u KrappRamiro`. Update the header comment.
- [ ] **Step 3:** In `git-accounts.md`, state the owners are `KrappRamiro` and `club-vanta`, list the personal repos (`nixos-config`, `krappvim`, `web-starter`, and the `club-vanta` repos), and add the `local.config` line the work machine needs: `[url "git@github-personal:club-vanta/"] insteadOf = git@github.com:club-vanta/`.
- [ ] **Step 4:** Run `just check`. Expected: all hosts evaluate, deadnix, statix and format pass.
- [ ] **Step 5:** Run `just deploy` (thinkpad). Then, inside `~/dev/vanta/club-vanta-com`: `git config user.email` prints the personal address, and `gh api user --jq .login` prints `KrappRamiro`.
- [ ] **Step 6:** Commit: `feat(git): treat the club-vanta org as personal`.
- [ ] **Step 7 (report only):** The history grep of `velvet`, `alter-tracker-backend` and `club-vanta-com` for work identifiers must run on the work machine, where the identifier list lives. Put it in the final report as a pending user step.

---

## Part B: the template repo `~/dev/web-starter`

Layout: `copier.yml` and `bootstrap/` at the root; `_subdirectory: template`, so everything a site gets lives under `template/`. Files that need answers end in `.jinja`.

### Task 2: Template repo and its test harness

**Files:**
- Create: `copier.yml`, `README.md`, `devenv.nix`, `devenv.yaml`, `.envrc`, `scripts/render.sh`, `.gitignore`
- Create: `template/{{_copier_conf.answers_file}}.jinja`

**Interfaces:**
- Produces: questions `project_name` (str, slug), `domain` (str), `zone` (str, default the last two labels of `domain`), `github_repo` (str, `owner/name`), `language` (choice `es-AR` | `en`, default `es-AR`), `reads_api` (bool, default false), `openapi_url` (str, `when: "{{ reads_api }}"`). Computed (`when: false`): `is_apex` = `domain == zone`.
- Produces: `scripts/render.sh <variant> <outdir>` where variant is `basic` or `api`: runs `nix run nixpkgs#copier -- copy --defaults --vcs-ref HEAD --data-file scripts/answers-<variant>.yml . <outdir>`, then `git init`, `npm ci`. Used by every later task's verification and by the template CI.
- `_skip_if_exists`: `docs/**`, `DESIGN.md`, `src/styles/tokens.css`, `src/pages/index.astro`, `tests/anti-ai-look.exceptions.ts`, `.envrc.local`.

- [ ] **Step 1:** Write `copier.yml` with the questions above, `_subdirectory`, `_skip_if_exists`, `_templates_suffix: .jinja`, and validators (`project_name` matches `^[a-z][a-z0-9-]*$`; `domain` has at least one dot).
- [ ] **Step 2:** Write `scripts/answers-basic.yml` (`project_name: starter-basic`, `domain: basic.example.com`, `zone: example.com`, `reads_api: false`) and `scripts/answers-api.yml` (apex `example.com`, `reads_api: true`, `openapi_url: ./openapi.sample.json`).
- [ ] **Step 3:** Write `scripts/render.sh`; run `scripts/render.sh basic /tmp/...`. Expected: a directory with `.copier-answers.yml` and no other file yet. Commit: `chore: copier skeleton and render script`.

### Task 3: The base site

**Files (under `template/`):**
- Create: `devenv.nix`, `devenv.yaml`, `.envrc`, `.envrc.local.example`, `package.json.jinja`, `.prettierrc`, `.prettierignore`, `eslint.config.js`, `tsconfig.json`, `vitest.config.ts`, `playwright.config.ts`, `.pre-commit-config.yaml`, `astro.config.mjs.jinja`, `wrangler.jsonc.jinja`, `src/layouts/Base.astro.jinja`, `src/pages/index.astro.jinja`, `src/styles/tokens.css`, `e2e/smoke.spec.ts`, `e2e/global-teardown.ts`, `.gitignore`

**Interfaces:**
- Produces: `Base.astro` props `{ title: string; description: string; ogImage: string; ogImageAlt: string; canonicalPath?: string }` (Task 6 fills the tags; this task only declares the props).
- Produces: npm scripts with the club-vanta names (`dev`, `build`, `preview`, `deploy`, `typecheck`, `lint`, `format`, `format:check`, `check`, `test`, `test:run` with `TZ=UTC`, `test:e2e` with `CLOUDFLARE_ENV=e2e astro build && TZ=UTC playwright test`).
- Produces: `astro.config.mjs` with `site: "https://{{ domain }}"`, the Cloudflare adapter with `imageService: "passthrough"`, sessions on the memory driver, no `output` key (static default).
- `.envrc.local.example` sources `~/.config/web-starter/cloudflare.env` and documents each variable without values.

- [ ] **Step 1: Write the failing smoke test** `e2e/smoke.spec.ts`: home answers 200, `document.characterSet === "UTF-8"`, `html[lang]` equals `es-AR` or `en` from the answer, axe finds no violations, at 375 and 1280 px.
- [ ] **Step 2:** Render `basic` and run `npm run test:e2e`. Expected: FAIL (no page yet).
- [ ] **Step 3:** Write the files listed. The placeholder page shows the project name and one line telling the reader to run the `new-website` method; no styling beyond tokens. `tokens.css` declares empty named slots (`--color-bg`, `--color-fg`, `--color-accent`, `--font-display`, `--font-body`, `--radius`, `--space-1` to `--space-9`) with neutral fallbacks so the page renders. `global-teardown.ts` stops the `workerd` and `astro preview` processes the run started, by PID.
- [ ] **Step 4:** Render both variants; in each run `npm run check && npm run test:run && npm run build && npm run test:e2e`. Expected: all pass (Review Focus 5). Then `pgrep -af "workerd|astro preview"` prints nothing.
- [ ] **Step 5:** Commit: `feat: base Astro site on Workers, static by default`.

### Task 4: `DESIGN.md` as the token source

**Files (under `template/`):**
- Create: `DESIGN.md`, `scripts/tokens.mjs`, `tests/tokens.test.ts`
- Modify: `package.json.jinja` (scripts `tokens` and `design:lint`), `src/styles/tokens.css`

**Interfaces:**
- Produces: `npm run tokens` regenerates `src/styles/tokens.css` from the YAML front matter of `DESIGN.md` (Google Labs DESIGN.md format: `colors`, `typography`, `rounded`, `spacing`). The builder first checks the `@google/design.md` CLI with Context7 or its README; use its export if it can produce CSS custom properties, else a small script with a YAML parser.
- Produces: exported `renderTokens(frontMatter: DesignTokens): string` in `scripts/tokens.mjs`.

- [ ] **Step 1: Failing tests** in `tests/tokens.test.ts`: `renderTokens` maps `colors.accent: "#123456"` to `--color-accent: #123456;`; and `tokens.css on disk equals renderTokens(DESIGN.md)` (so a hand edit of `tokens.css` fails CI).
- [ ] **Step 2:** Run `npm run test:run`. Expected: FAIL.
- [ ] **Step 3:** Implement; `DESIGN.md` body carries the instructions from the spec (two fonts, few colors, one radius, one spacing scale, what we keep, the "tasteful default" question, Utopia for fluid scales, oklch.com for palettes). Wire the chosen fonts through Astro's `fonts` config with `fontProviders.fontsource()` and `<Font preload>` in `Base.astro`; with no fonts declared, the config emits none.
- [ ] **Step 4:** Run the four checks on both variants. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: DESIGN.md drives tokens.css and fonts`.

### Task 5: Anti AI look test

**Files (under `template/`):**
- Create: `tests/anti-ai-look/rules.ts`, `tests/anti-ai-look/rules.test.ts`, `tests/anti-ai-look.test.ts`, `tests/anti-ai-look.exceptions.ts`

**Interfaces:**
- Produces: `rules.ts` exports `type Rule = { id: string; scan(file: { name: string; text: string }): string[] }` and `rules: Rule[]`. Ids: `colors-only-in-tokens`, `forbidden-fonts` (Inter, Roboto, Arial, Georgia, uppercase monospace), `default-easing`, `em-dash`, `marketing-filler` (word list per `language`), `border-radius` (radius token, `0`, `50%`, or a selector listed in the exceptions file), `gradient-text` (`background-clip: text`), `glow` (`box-shadow` with blur 24px or more and a color), `bounce-curve` (`cubic-bezier` with a y value outside 0 to 1), `emoji-icon` (emoji in `.astro` markup).
- `anti-ai-look.exceptions.ts` exports `radiusSelectors: string[]` (empty) and is site-owned.

- [ ] **Step 1: Failing tests** in `rules.test.ts`: one positive and one negative fixture string per rule id, for example `gradient-text` flags `.t{background-clip:text}` and passes `.t{background-clip:padding-box}`; `bounce-curve` flags `cubic-bezier(0.68,-0.55,0.27,1.55)` and passes `cubic-bezier(0.16,1,0.3,1)`; `glow` flags `box-shadow: 0 0 40px var(--color-accent)` and passes `box-shadow: 0 1px 2px var(--color-fg)`.
- [ ] **Step 2:** Run; expected FAIL. **Step 3:** Implement `rules.ts` (port the club-vanta regexes, add the new ones) and `anti-ai-look.test.ts` that walks `src/` (skipping generated `src/api/types.ts`) and expects no hits.
- [ ] **Step 4:** Run the four checks on both variants. Expected: PASS. **Step 5:** Commit: `feat: anti AI look rules with fixtures`.

### Task 6: Link previews, sitemap, robots, 404

**Files (under `template/`):**
- Modify: `src/layouts/Base.astro.jinja`, `astro.config.mjs.jinja` (sitemap integration), `wrangler.jsonc.jinja` (`assets.not_found_handling: "404-page"`)
- Create: `src/components/SocialMeta.astro`, `src/pages/og/[slug].png.ts`, `src/lib/og-card.ts`, `src/pages/404.astro`, `public/robots.txt.jinja`, `public/favicon.svg`, `public/apple-touch-icon.png`, `e2e/meta.spec.ts`

**Interfaces:**
- Produces: `renderOgCard({ title, subtitle }): Promise<Uint8Array>` in `og-card.ts`, PNG 1200 by 630, using the tokens and the site fonts. Library picked with Context7 at build time (Satori with resvg is the expected route); output must be prerendered.
- Produces: `SocialMeta` writes `og:title`, `og:description`, `og:url`, `og:image` (absolute), `og:image:width` 1200, `og:image:height` 630, `og:image:alt`, `og:type`, `og:locale` (`es_AR` or `en_US`), `og:site_name`, `twitter:card` `summary_large_image`, `canonical`, `theme-color`, icon links.

- [ ] **Step 1: Failing e2e** `meta.spec.ts`: for every URL in `sitemap-index.xml` plus `/404`, each tag above exists and is non-empty; `og:image` starts with `https://`; fetching the image path answers 200 with `content-type: image/png` and the PNG header reports 1200 by 630; `robots.txt` names the sitemap; an unknown path answers 404 with the designed page.
- [ ] **Step 2:** Run; expected FAIL. **Step 3:** Implement. `Base.astro` throws at build time when `description` or `ogImage` is empty (Review Focus 2); add a Vitest test that rendering `Base` with an empty description throws. Check whether `@astrojs/sitemap` lists on-demand pages; if not, pass them through `customPages`.
- [ ] **Step 4:** Check WhatsApp's documented image limits and keep the PNG under them; record the number in `CLAUDE.md`.
- [ ] **Step 5:** Four checks on both variants pass. Commit: `feat: link previews, sitemap, robots and 404`.

### Task 7: CSP, security headers, analytics, remote image fallback

**Files (under `template/`):**
- Modify: `astro.config.mjs.jinja` (`security.csp`), `src/layouts/Base.astro.jinja`
- Create: `public/_headers`, `src/middleware.ts`, `src/lib/security-headers.ts`, `src/scripts/image-fallback.ts`, `e2e/security.spec.ts`

**Interfaces:**
- Produces: `securityHeaders: Record<string, string>` in `security-headers.ts`, the single source for both `_headers` (generated at build or kept in sync by a unit test) and the middleware. Includes `Referrer-Policy: strict-origin-when-cross-origin`, `X-Content-Type-Options: nosniff`, `Permissions-Policy`, and a `Content-Security-Policy` header carrying only what `<meta>` cannot (`frame-ancestors 'none'`).
- CSP allows `script-src https://static.cloudflareinsights.com` and `connect-src 'self'` for the beacon reporting to `/cdn-cgi/rum`.
- `image-fallback.ts`: generalized club-vanta script; remote `<img data-fallback>` that fails is hidden or swapped, processed by Astro so its hash lands in the CSP.

- [ ] **Step 1: Failing e2e** `security.spec.ts`: on every sitemap page, no console message matches `Content-Security-Policy`; the response has each header in `securityHeaders`; a page with a broken remote image (fixture page under `e2e/`) hides it without a CSP error; in the `api` variant the same headers appear on the on-demand page.
- [ ] **Step 2:** Run; FAIL. **Step 3:** Implement; a Vitest test asserts `public/_headers` matches `securityHeaders`. **Step 4:** Four checks on both variants pass. Commit: `feat: CSP, security headers, analytics allowance, image fallback`.

### Task 8: The `reads_api` layer

**Files (under `template/`, all wrapped in `{% if reads_api %}` paths):**
- Create: `src/lib/fetch-json.ts`, `src/lib/snapshot-cache.ts`, `src/pages/ejemplo-datos.astro` (`prerender = false`), `e2e/fake-backend.mjs`, `e2e/fixtures/{with-data,empty,down,slow}/`, `e2e/data.spec.ts`, `tests/fetch-json.test.ts`, `openapi.sample.json`
- Modify: `package.json.jinja` (`generate:api` reading `openapi_url`), `wrangler.jsonc.jinja` (`API_URL` var, `e2e` env pointing to the fake backend, `previews.vars`)

**Interfaces:**
- Produces: `fetchJson<T>(path: string, opts: { baseUrl: string; timeoutMs: number; cache: Cache }): Promise<{ data: T; stale: boolean } | null>`; `null` only when both backend and snapshot fail.

- [ ] **Step 1: Failing tests:** unit tests for timeout, fallback to snapshot with `stale: true`, and `null` with no snapshot; e2e `data.spec.ts` covers `with-data`, `empty` (designed empty state, not a blank section) and `down` (error state), one scenario per test with its own cache key so `down` cannot read another test's snapshot.
- [ ] **Step 2:** Run; FAIL. **Step 3:** Port from club-vanta `get-alters.ts`, `snapshot-cache.ts`, `load-alters.ts`, `e2e/fake-backend.mjs`, made generic. **Step 4:** Four checks on `api` pass; `basic` has none of these files. Commit: `feat: optional API layer with empty and error states`.

### Task 9: Infra and the state bootstrap

**Files:**
- Create (repo root, not rendered): `bootstrap/main.tf`, `bootstrap/README.md`
- Create (under `template/infra/`): `providers.tf.jinja`, `variables.tf`, `worker.tf.jinja`, `analytics.tf.jinja`, `README.md.jinja`, `terraform.tfvars.example`

**Interfaces:**
- `bootstrap/` creates R2 bucket `krapp-tofu-state` with local state (`bootstrap/terraform.tfstate`, gitignored, documented as kept on one machine).
- `providers.tf` backend `s3`: `bucket = "krapp-tofu-state"`, `key = "sites/{{ project_name }}/terraform.tfstate"`, `region = "auto"`, `endpoints = { s3 = "https://${account_id}.r2.cloudflarestorage.com" }` (passed with `-backend-config` from `.envrc.local` since backends cannot read variables), `use_path_style = true`, `skip_credentials_validation`, `skip_metadata_api_check`, `skip_region_validation`, `skip_requesting_account_id`, `skip_s3_checksum` all true. Test whether `use_lockfile = true` works on R2; keep it only if it does, and record the result in `bootstrap/README.md`.
- `worker.tf`: Worker custom domain for `domain`; `www` record and redirect only when `is_apex`; preview URLs enabled. `analytics.tf`: Web Analytics site for the zone with automatic injection (verify the provider resource and the token permission with Context7 or the provider docs).

- [ ] **Step 1:** Render `basic` (subdomain) and `api` (apex); run `tofu init -backend=false && tofu validate` in each `infra/`. Expected: FAIL (no files).
- [ ] **Step 2:** Write the files. **Step 3:** Validate both; `grep -c www infra/*.tf` is 0 in `basic` and non-zero in `api` (Review Focus 1). Commit: `feat: OpenTofu infra with R2 state and analytics`.

### Task 10: CI, previews, visual regression, Lighthouse

**Files (under `template/.github/workflows/`):** `ci.yml.jinja`, `deploy.yml.jinja`, `preview.yml.jinja`; (under `template/`) `e2e/visual.spec.ts`, `lighthouserc.json`. Repo root: `.github/workflows/template.yml`.

**Interfaces:**
- `ci.yml`: jobs run inside devenv on Nix (`cachix/install-nix-action` and `devenv shell`), so Playwright uses the Nix-built Chromium both locally and in CI. Steps: `npm ci`, `check`, `test:run`, `build`, `test:e2e`.
- `visual.spec.ts`: `toHaveScreenshot` of every sitemap page at 375, 1280, 1440 and 2560 px; baselines committed under `e2e/visual.spec.ts-snapshots/`. Generated sites start with no baselines; the first run writes them (`--update-snapshots` documented in `CLAUDE.md`).
- `preview.yml`: port club-vanta's (Worker Preview per pull request, URL comment, delete on close), plus a Lighthouse CI job against the preview URL with `lighthouserc.json` asserting accessibility, best practices and SEO at 1.0 and performance at a threshold set after the demo's first run.
- `template.yml` (template repo CI): for `basic` and `api`, `scripts/render.sh` then the four checks.

- [ ] **Step 1:** Write the workflows; run `actionlint` (`nix run nixpkgs#actionlint`) on both repos' workflows. Expected: clean.
- [ ] **Step 2:** Run `visual.spec.ts` twice locally on a rendered site: first with `--update-snapshots`, then without. Expected: second run PASS with zero diffs.
- [ ] **Step 3:** Commit: `feat: CI in devenv, previews, visual regression, Lighthouse`.

### Task 11: `CLAUDE.md`, docs and the update path

**Files (under `template/`):** `CLAUDE.md.jinja`, `docs/site.md.jinja`, `docs/contexto.md`, `docs/decisiones.md`, `docs/referencias/README.md`, `docs/mocks/README.md`, `docs/superpowers/specs/.gitkeep`, `docs/superpowers/plans/.gitkeep`, `README.md.jinja`, `.claude/settings.json`. Repo root: `scripts/test-update.sh`.

**Interfaces:**
- `CLAUDE.md` (template-owned) imports `@docs/site.md` and holds: keep-context rule, hard rules (privacy when the site touches people, no em dashes, avoid the AI look, wide screens checked at 1440 and 2560 px, infra only in OpenTofu, copy states only what sources say), running it, working rules (one PR per repo, npm scripts only, heavy suites in CI on battery, backend first), resources (Utopia, SmolCSS, Modern CSS Solutions, Inclusive Components, oklch.com, an Open Graph validator and the WhatsApp cache note), and generic traps from club-vanta and the spec's Astro 6 findings.
- `docs/site.md` (site-owned) starts with an empty "Traps and practices" section.
- `scripts/test-update.sh`: render `basic` at the previous tag, commit, append a bullet to `docs/site.md`, fill `DESIGN.md`, commit, run `copier update --defaults --vcs-ref HEAD`, then `grep -rl '<<<<<<<' .` must print nothing (Review Focus 4).

- [ ] **Step 1:** Write the files. **Step 2:** Run `scripts/test-update.sh` (after Task 12 creates the first tag, against `v0.1.0`). Expected: no conflict markers. Add it to `template.yml`.
- [ ] **Step 3:** Commit: `feat: CLAUDE.md, docs skeleton and update test`.

### Task 12: Publish the template

- [ ] **Step 1:** `gh repo create KrappRamiro/web-starter --public --source ~/dev/web-starter --push`. Check `git config user.email` first.
- [ ] **Step 2:** `gh run watch` on the `template.yml` run. Expected: both variants green.
- [ ] **Step 3:** `git tag v0.1.0 && git push --tags`.

---

## Part A, continued

### Task 13: One Page Love MCP and the `new-website` skill

**Files (nixos-config):**
- Modify: `modules/home/cli/claude.nix` (`mcpServers.onepagelove = { type = "http"; url = "https://api.onepagelove.com/mcp"; };`, `skills.new-website`)
- Create: `modules/home/cli/claude_code_skills/new-website.md`
- Modify: `modules/home/cli/claude_code_skills/skill-selection-guide.md`, `modules/home/cli/claude_code_rules/repo-traps.md`

**Interfaces:**
- Skill frontmatter `name: new-website`, description triggering on starting a website or landing page. Body: the spec's 10 steps, plus: create with `nix run nixpkgs#copier -- copy gh:KrappRamiro/web-starter <dir>` then `git init`, `npm ci`, `direnv allow`; references saved in `docs/referencias/` with screenshot, URL and what we take; One Page Love for study only, code only from templates whose license allows it; mocks at 375, 1440 and 2560 px with real content and every text tagged with its source; the link preview card chosen in the mock round; the text review patterns (Wikipedia "Signs of AI writing"); the Vercel Web Interface Guidelines fetched at review time; `copier update` how-to, including how to drop a site-owned file for good; propose generic traps upstream to `web-starter` as a pull request.
- `repo-traps.md`: one line saying sites made from `web-starter` keep their traps in `docs/site.md`.

- [ ] **Step 1:** Write the changes. **Step 2:** `just check` passes. **Step 3:** `just deploy`; then `jq '.mcpServers.onepagelove' ~/.claude.json` or the generated MCP config shows the entry, and `~/.claude/skills/new-website/SKILL.md` exists.
- [ ] **Step 4:** Commit `feat(claude): new-website skill and One Page Love MCP`, push nixos-config.

---

## Part C: the demo

### Task 14: Demo site on `krapp.dev`

Needs the user's `~/.config/web-starter/cloudflare.env` (R2 on, account token, R2 S3 keys).

- [ ] **Step 1:** `tofu init && tofu apply` in `bootstrap/`. Expected: bucket `krapp-tofu-state` exists.
- [ ] **Step 2:** `nix run nixpkgs#copier -- copy gh:KrappRamiro/web-starter ~/dev/web-starter-demo` with `project_name: web-starter-demo`, `domain: starter-demo.krapp.dev`, `zone: krapp.dev`, `github_repo: KrappRamiro/web-starter-demo`, `language: es-AR`, `reads_api: false`. `git init`, `npm ci`, create the repo, set the Actions secrets as the runbook says.
- [ ] **Step 3:** `tofu init` with the R2 backend, `tofu apply`; push `main`. Expected: CI green, deploy job green, `https://starter-demo.krapp.dev` answers 200.
- [ ] **Step 4:** Verify live: link-preview tags and image (opengraph.xyz or a `curl` of the tags), CSP with no console violations in Playwright, security headers on the response, Web Analytics beacon loads and posts to `/cdn-cgi/rum`, 404 page, `sitemap-index.xml`, `robots.txt`.
- [ ] **Step 5:** Open a pull request with a one-line change. Expected: Worker Preview URL commented, Lighthouse job green; set the performance threshold from this run in the template, release `v0.1.1`.
- [ ] **Step 6:** In the demo, `copier update --defaults`. Expected: updates to `v0.1.1` with no conflict markers. Merge, check production again.
- [ ] **Step 7:** Final report: what was published and applied, the pending work-machine history grep (Task 1 Step 7), and the "Traps and practices" bullets added in each repo.
