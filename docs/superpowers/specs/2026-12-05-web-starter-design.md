# web-starter: a Copier template and a skill for new websites

Date: 2026-12-05. Status: draft, waiting for approval.

## Intent

The user built `club-vanta.com` (repo `club-vanta/club-vanta-com`) with a
set of practices they like: an anti "AI look" method, a test that enforces
it, a dev environment from Nix, Cloudflare infra in OpenTofu, CI with a
preview per pull request, Playwright with axe, and a `CLAUDE.md` that
grows a "Traps and practices" list. They want to start more websites with
the same practices without copying files by hand, and have Claude follow
the same way of working that produced that site.

Two pieces:

1. A **Copier template** in its own repo, so every new site starts from
   the same files and `copier update` brings later improvements into
   sites that already exist.
2. A **skill** plus the **One Page Love MCP server**, declared in
   `~/nixos-config`, so Claude runs the method: real material first,
   references, rounds of mocks, the anti-AI filter, text review.

A third, small change rides along: the GitHub organization `club-vanta`
belongs to the user, so it counts as personal in the `git-accounts` rule
and its wiring.

## Goals

- `copier copy gh:KrappRamiro/web-starter <dir>` gives a site that
  builds, passes every check, and deploys to Cloudflare Workers after
  `tofu apply`, with no file edited by hand except the answers and
  `.envrc.local`.
- `copier update` in a generated site applies template changes.
- A new Claude session asked to "make a website for X" loads the skill
  and follows the method in order.
- Claude can pull real design references from One Page Love.
- A typical site stays inside the Cloudflare free plan.

## Non-goals

- Migrating `club-vanta-com` onto the template. It can adopt it later
  with `copier copy` onto the existing repo, as a separate task.
- Supporting stacks other than Astro on Cloudflare Workers.
- A Claude plugin with commands. A global skill plus an MCP entry is
  enough.
- Writing a design system for the user. Each site picks its own tokens.

## Anti-goals

- A template whose example page looks finished. A generated site must
  start without a visual direction (empty tokens, a plain placeholder
  page), so Claude cannot skip the mocks by building on a default look.
- Copying code or assets from sites in the One Page Love gallery. Its MCP
  "does not ... provide the reference sites' source code or permission to
  reuse their assets". References are for study; code may only come from
  templates whose license allows reuse, with the license kept.
- Two skills that both set the visual direction. Only the
  `frontend-design` plugin plays that role; the others are checks.
- Club Vanta specifics in the template: no names, colors, fonts, mazmo,
  alters or the carnet exception.

## Constraints

- No em dashes, no Latin abbreviations, in any file.
- Tools come from Nix: Copier runs with `nix run nixpkgs#copier` or from
  a Home Manager package; projects get Node and OpenTofu from devenv.
- All Cloudflare resources in OpenTofu (`tofu`), never in the dashboard.
- Cloudflare free plan (checked in the Workers docs on 2026-12-05): 100
  Workers per account, 100,000 Worker requests per day shared by every
  Worker in the account, 10 ms CPU per request, static asset requests
  free and unlimited, 100 custom domains per zone.
- `nixos-config` will become public. The template repo is public.

## Approaches considered

- **A. Copier template plus a global skill and MCP entry (chosen).** The
  files live in a versioned template; the method lives in a skill.
  `copier update` keeps every site in step. Two things to maintain.
- **B. A plugin only.** Skill and MCP in one place, Claude writes the
  scaffold each time. Rejected: sites drift apart, nothing updates them,
  and regenerating boilerplate is where generic output creeps in.
- **C. A skill only.** Cheapest, but nothing reusable in code. Rejected.

The user picked A.

## Design

### 1. Template repo `KrappRamiro/web-starter`

Copier template, released with git tags (`v0.1.0` onward) so
`copier update` can compare versions.

**Questions (`copier.yml`):**

| Question | Type | Effect |
|---|---|---|
| `project_name` | str | Package name, Worker name, README title |
| `domain` | str | Custom domain in `infra/` and the `www` redirect |
| `zone` | str | Cloudflare zone that holds `domain` (a site on a subdomain uses the parent zone) |
| `github_repo` | str | `owner/name`, for CI and the README |
| `language` | choice `es-AR` or `en` | `lang` attribute, copy rules in `CLAUDE.md`, date formatting |
| `reads_api` | bool | Adds the API pieces below |
| `openapi_url` | str, only when `reads_api` | Source for `npm run generate:api` |

**Files, taken from `club-vanta-com` and generalized:**

- `devenv.nix`, `devenv.yaml`, `.envrc`, `.envrc.local.example`: Node 24,
  pre-commit, OpenTofu, Nix-built Chromium for Playwright, `tf-plan` and
  `tf-apply` scripts.
- `package.json` with the same script names (`dev`, `build`, `preview`,
  `deploy`, `typecheck`, `lint`, `format`, `format:check`, `check`,
  `test`, `test:run`, `test:e2e`, and `generate:api` when `reads_api`).
- `.prettierrc`, `eslint.config.js` (astro plus jsx-a11y), `tsconfig.json`,
  `vitest.config.ts`, `playwright.config.ts` (1280 and 375 px, axe).
- `.pre-commit-config.yaml`: typecheck, Prettier, ESLint on commit; build
  and unit tests on push.
- `astro.config.mjs`: **static by default**. Pages are prerendered and
  served as static assets, which are free and unlimited. A page renders
  on the server only when it opts out of prerendering because it reads
  live data. Session and image bindings stay off, as in club-vanta.
- `wrangler.jsonc` with an `e2e` environment and a `previews` vars block.
- `.github/workflows/`: `ci.yml`, `deploy.yml` (deploy after CI passes on
  `main`), `preview.yml` (one Worker Preview per pull request, URL
  commented on the PR, deleted on close).
- `infra/`: providers, variables, Worker, custom domain, `www` redirect,
  `README.md` runbook with the token permissions.
- `src/styles/tokens.css` with empty named slots, `src/layouts/Base.astro`
  with the `utf-8` charset first, one placeholder page with no styling
  beyond the tokens.
- `DESIGN.md` in the Google Labs DESIGN.md format: tokens in YAML front
  matter (colors, type, radius, spacing), rationale and "what we keep"
  below. Starts empty with instructions. `tokens.css` is derived from it.
- `tests/anti-ai-look.test.ts`, generalized: colors only in `tokens.css`;
  no Inter, Roboto, Arial, Georgia or uppercase monospace labels; no
  default `ease`; no em dashes; no marketing filler (a word list per
  language); `border-radius` only from the radius token or `50%`, with
  exceptions listed in one array the site edits. A check that
  `tokens.css` matches `DESIGN.md`.
- When `reads_api`: `src/api/` with generated types, the fetch with
  timeout and snapshot cache fallback, `e2e/fake-backend.mjs` and
  scenario fixtures (`with-data`, `empty`, `down`, `slow`).
- `CLAUDE.md` with: the "keep context in this repo" rule (`docs/`),
  hard rules (privacy when the site touches people, no em dashes, avoid
  the AI look, use the screen on desktop with checks at 1440 and 2560
  px, infra only in OpenTofu), how to run it, and "Traps and practices"
  seeded with the generic traps from club-vanta (build before
  Playwright, leftover `workerd` processes, axe and `aria-hidden` text,
  adjacent Astro expressions, nested grid `align-content`, long links,
  previews only against `main`, `docs/decisiones.md` conflicts).
- `docs/decisiones.md` (decision log), `docs/contexto.md` (who the site
  is for, voice, sources), `docs/superpowers/specs/` and `plans/`.
- `.claude/settings.json` enabling the frontend plugin group.
- `.copier-answers.yml`.

**Additions from the research, all decided by the user:**

- `docs/referencias/`: every One Page Love reference saved with its
  screenshot, URL and one line on what the site takes from it and what
  it does not.
- Empty and error states: with `reads_api`, every section that reads
  data has an e2e test for the `empty` and `down` scenarios.
- More detectable patterns in the anti-AI test: gradient text
  (`background-clip: text`), glows (`box-shadow` with a large blur and a
  color), bounce curves (`cubic-bezier` with values outside 0 to 1),
  emojis used as icons in markup. The `DESIGN.md` step asks whether the
  palette is a "tasteful default" (cream and terracotta, all mono).
- Self-hosted fonts (Fontsource packages), `preload` and a fallback with
  adjusted metrics, no Google Fonts: lower CLS, and no visitor IP sent to
  Google.
- Visual regression: Playwright `toHaveScreenshot` at 375, 1280, 1440
  and 2560 px. CI runs Playwright inside devenv with the Nix-built
  Chromium and the site's own fonts, so baselines match the local run.
- Lighthouse CI against each pull request's Worker Preview, with minimum
  scores (accessibility, best practices and SEO at 100, performance
  threshold set by the builder after a first run).
- **Link previews (Open Graph and Twitter cards) on every page.** The
  layout requires `title`, `description` and an image for each page and
  writes `og:title`, `og:description`, `og:url`, `og:image` (absolute
  https URL), `og:image:width` and `og:image:height`, `og:image:alt`,
  `og:type`, `og:locale`, `og:site_name`, `twitter:card` as
  `summary_large_image`, plus `canonical`, `theme-color`, favicon and
  `apple-touch-icon`. The images (1200 by 630) are generated at build
  time from the site's own tokens and fonts, one design per site made
  during the mock rounds, so a preview does not look generic. An e2e
  test checks the tags on every page and that each image answers 200
  with the declared size. The builder checks WhatsApp's image limits
  and picks the generation library with Context7.

**Lessons from club-vanta.com and Velvet, all decided by the user:**

- Wide screens from the first mock: every mock round shows 375, 1440
  and 2560 px. Half-empty desktop pages were corrected three times in
  club-vanta (`/musica`, `/primera-vez`, `/reglas`) before it became a
  rule.
- Copy provenance: in mocks every text names its source (an owner post,
  a document, or "Claude proposal"), and proposed texts are approved on
  their own. Club-vanta had invented framing (the `/musica` playlist "for
  before or after"), texts that defined the club by what it is not, and
  sentences the user asked to remove.
- Remote images: the template ships the fallback that hides or replaces
  a broken remote image (club-vanta's script in `Base.astro`,
  generalized).
- Working rules for the skill and the template `CLAUDE.md`: one pull
  request per repo per piece of work, no side PRs; run suites only
  through the npm scripts, never hand-built commands; on battery, heavy
  suites run in CI and Claude watches them with `gh pr checks --watch`;
  when a site reads a backend, the backend deploys first.

**Mock process:**

- Mocks use real content only: the owner's texts and images, no lorem
  ipsum or stock.
- The approved mock is saved in `docs/mocks/` and e2e tests read their
  expected texts from it.
- The link preview card (Open Graph image) is shown inside the mock and
  chosen in the same round.

**Resources the skill and the template `CLAUDE.md` point to:**

- Utopia (`utopia.fyi`): fluid type and spacing scales with `clamp()`;
  its output goes into `DESIGN.md`.
- SmolCSS (`smolcss.dev`) and Modern CSS Solutions (`moderncss.dev`):
  layouts and components in plain modern CSS.
- Inclusive Components (`inclusive-components.design`): accessible
  patterns (disclosure, tabs, menus).
- `oklch.com`: palettes with even contrast; the `a11y-audit` plugin
  checks contrast afterwards.
- An Open Graph validator (opengraph.xyz or Meta's Sharing Debugger).
  WhatsApp caches previews, so a fixed image may need a new URL.

**What every site needs:**

- A designed 404 page.
- `sitemap.xml` (`@astrojs/sitemap`) and `robots.txt`.
- Security headers (CSP, `Referrer-Policy`, and the rest the builder
  picks), declared in the project.
- Cloudflare Web Analytics, cookieless and free, declared in OpenTofu.

**From the current Astro 6, Copier and Cloudflare docs (checked
2026-12-05, approved by the user):**

- Fonts use Astro's built-in Fonts API (`fonts` in the config with
  `fontProviders.fontsource()` or `local()`, `<Font preload>`), which
  self-hosts the files and generates metric-adjusted fallbacks. This
  replaces hand-installed Fontsource packages.
- CSP uses Astro's `security.csp`, which hashes Astro's own scripts and
  styles and writes a `<meta>` tag per page.
- Headers a `<meta>` CSP cannot carry (`frame-ancestors` and the other
  security headers) go in `public/_headers`. `_headers` applies only to
  static assets, so on-demand pages get the same headers from
  middleware. An e2e test checks both kinds of page.
- Cloudflare injects the Web Analytics beacon on proxied sites, and
  Astro does not know that script: the CSP allows the beacon script from
  `static.cloudflareinsights.com` and reporting to the site's own
  `/cdn-cgi/rum`. An e2e test guards it.
- Static by default is Astro's default (`prerender` true); a page opts
  out with `export const prerender = false`.
- The 404 page is served through `assets.not_found_handling: "404-page"`
  in `wrangler.jsonc`, only on a fully static site (`reads_api` false).
  With an on-demand page, that setting answers 404 before the Worker runs,
  so the API variant leaves it out and the Worker serves the 404 page.
- `site` in the Astro config comes from the `domain` answer; the sitemap
  and the absolute Open Graph URLs need it. The builder checks whether
  `@astrojs/sitemap` lists on-demand pages and adds them if not.
- The template has no `_tasks`, migrations or Jinja extensions, so
  `copier copy` never needs `--trust`. The skill runs `git init`,
  `npm ci` and `direnv allow` itself.
- `copier update` leaves conflicts as inline markers, and
  `_skip_if_exists` recreates a site-owned file the site deleted. The
  skill says how to drop such a file for good (exclude it in the answers
  or keep an empty file).
- R2 backend: OpenTofu's `s3` backend with `endpoints.s3` set to
  `https://<account>.r2.cloudflarestorage.com`, `use_path_style`, and the
  `skip_*` flags. The builder tests whether state locking with
  `use_lockfile` works on R2 before relying on it.
- `astro dev` and `astro preview` run in `workerd` since Astro 6; the
  e2e teardown stops the `workerd` processes it started.

**Template tests:** a CI job in the template repo renders it twice
(`reads_api` true and false) and runs `npm ci`, `check`, `test:run`,
`build` and `test:e2e` on each result.

### 2. Changes in `~/nixos-config`

- `modules/home/cli/claude.nix`, `mcpServers`: add One Page Love,
  `https://api.onepagelove.com/mcp` (HTTP, no key, free during beta).
- New global skill `modules/home/cli/claude_code_skills/new-website.md`,
  registered under `skills`. Trigger: starting a new website or landing
  page. Content, in order:
  1. Create the project: `nix run nixpkgs#copier -- copy
     gh:KrappRamiro/web-starter <dir>`, then `git init`, `direnv allow`.
  2. Gather real material before any design: the owner's posts, logo,
     documents, photos they can use. Write `docs/contexto.md`.
  3. Ask who lands on the site and what should happen to them.
  4. Pull 5 to 10 references from One Page Love for the genre, explain
     which choices fit the brief. Study only; never copy code or assets.
  5. Fill `DESIGN.md` by hand with the user: two fonts, few colors, one
     radius, one spacing scale; say what is kept, not only what is
     avoided.
  6. Rounds of mocks with the visual companion: three directions from
     the owner's own material, then variants of the chosen ones, one
     "odd thing" of their own. Log every choice and every rejected text
     with its reason in `docs/decisiones.md`.
  7. Mobile and wide desktop mocks before building.
  8. Build section by section against the mocks, with screenshots at the
     same width.
  9. Final filter: the anti-AI test, the Vercel Web Interface Guidelines
     (fetched at review time from the `vercel-labs` repo), the AI
     writing signs from Wikipedia and humanizer for every text not copied
     from the owner's material.
  10. A person from the team walks the site on a phone and a computer.
  Plus: how to run `copier update` in an existing site.
- `skill-selection-guide.md`: one row for `new-website`.
- `git-accounts` change, so `club-vanta` counts as personal:
  - `claude_code_rules/git-accounts.md`: the owners are `KrappRamiro` and
    `club-vanta`.
  - `modules/home/cli/git.nix`: `includeIf` entries for
    `club-vanta/**` over SSH and HTTPS.
  - `modules/home/cli/gh.nix`: the wrapper treats both owners as
    personal.
  - The untracked `~/.config/git/local.config` on the work machine needs
    the same `insteadOf` rewrite for `club-vanta/`. The user edits it;
    the spec only documents the line.
- `CLAUDE.md` of nixos-config, "Traps and practices", if anything costs
  time while building.

## Decided by the user

- Approach A.
- Stack fixed: Astro, Cloudflare Workers, OpenTofu, devenv. Copier asks
  only name, domain, language and whether the site reads an API.
- Add the One Page Love MCP; use the research layers (direction, quality
  floor, detector, text).
- `club-vanta` is personal.
- Every site lives in the user's own Cloudflare account (the one with
  `club-vanta.com`). The template assumes one account.
- OpenTofu state goes in one R2 bucket in that account, with a key per
  site, through OpenTofu's S3 backend. No AWS dependency. Enabling R2
  needs a payment method on the account even on the free tier; the user
  accepts that. The bucket is created once by a `bootstrap/` OpenTofu
  root in the template repo (local state, run once, documented), since
  a site cannot create the bucket that holds its own state. The R2 S3
  credentials go in `.envrc.local`.

## Calls made by Claude (open to correction)

- Repo name `KrappRamiro/web-starter`, public.
- Static by default, server rendering per page, to stay inside the free
  plan.
- `DESIGN.md` is the source of tokens and `tokens.css` is derived from
  it, checked by a test.
- Impeccable's detector is not adopted now. Its rule count differs
  between sources and its license was not read; revisit after reading
  the repo.
- Copier runs through `nix run`, not a Home Manager package, until it is
  used often.
- `reads_api` stays minimal: types generated from `openapi_url`, one
  `fetchJson(path)` helper with a timeout and the snapshot cache
  fallback, and a fake backend that serves JSON files from
  `e2e/fixtures/<scenario>/`. The template ships a small sample
  `openapi.json` so its own CI can render and test the `reads_api`
  variant without a real backend. Site-specific shapes (like alters)
  stay in each site.
- `CLAUDE.md` is split so `copier update` does not conflict: the
  template owns `CLAUDE.md` (hard rules, how to run, generic traps) and
  it imports `@docs/site.md`, which the site owns (`_skip_if_exists`) and
  where its own traps grow. Site-owned files: `docs/*`, `DESIGN.md`,
  `tokens.css`, the anti-AI exceptions array, the placeholder page. The
  `new-website` skill tells Claude to propose a generic trap upstream
  to `web-starter` as a pull request. The global `repo-traps` rule gets
  one line saying a site built from `web-starter` keeps its traps in
  `docs/site.md`.
- `club-vanta`: `KrappRamiro` is an admin of the org (checked
  2026-12-05), so the wiring change needs no membership change. Before
  committing it, the `velvet`, `alter-tracker-backend` and
  `club-vanta-com` histories get the same work-identifier grep as other
  personal repos, on the work machine, where the identifier list lives.
- humanizer (`github.com/blader/humanizer`) is a third-party skill and
  is not installed. The `new-website` skill spells out the text review
  itself (the patterns from Wikipedia "Signs of AI writing": "not X but
  Y" constructions, one-line closers, forced triads, decorative bold,
  grandiose phrasing) instead of depending on it.
- Creating the GitHub repo, its Actions secrets and the Cloudflare API
  token are one-time manual steps, documented in the generated
  `infra/README.md`, as in club-vanta. The goal's "no file edited by
  hand" covers files, not these account steps.

## Left to the builder

- How `tokens.css` is derived from `DESIGN.md` (a small script or the
  `@google/design.md` CLI if its export fits), after checking the CLI.
- Exact R2 backend configuration for OpenTofu, after checking the docs.
- Which generic traps read well outside club-vanta.
- Marketing filler word lists per language.
