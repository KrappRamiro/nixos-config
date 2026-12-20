---
name: skill-selection-guide
description: Use when unsure which installed plugin, skill, subagent, or MCP server fits a task, when several look applicable, or when the user asks which tool or plugin to use. Maps every enabled plugin and MCP server in this Nix-managed setup to the condition under which it applies.
---

# Plugin and skill selection guide

This repo enables a large number of Claude Code plugins and MCP servers
(see `modules/home/cli/claude/`). Most are domain-specific and should
stay dormant until their domain comes up — do not invoke a plugin outside
its use case just because it is installed. This guide maps every enabled
plugin/skill to the condition under which it applies.

Not every plugin below is enabled in every session. Domain plugins are
grouped (`claude.plugins.groups` in `claude/plugins.nix`) and only the groups
listed in `claude.plugins.enabledGroups` are on globally; a project can enable more in its
`.claude/settings.json`. If a plugin from this guide isn't available,
say which group it belongs to instead of assuming it doesn't exist.

## Always active (no explicit invocation needed)

- **security-guidance** — runs automatically as a PreToolUse hook on every
  Edit/Write/MultiEdit; flags command injection, XSS, SQL injection,
  unsafe deserialization, and other vulnerability classes before they land.
- **claude-mem** — persists context/decisions across sessions automatically.
- **superpowers** — default skills library for general software work: TDD,
  debugging methodology, collaboration patterns. Treat as baseline
  technique, not a special-case tool.

## Code quality, correctness, review

- **code-review** — before opening or updating a PR, or when asked to
  review a diff for correctness bugs.
- **code-modernization** — migrating a legacy codebase (COBOL, old
  Java/C++, monolith web apps) toward a modern stack/architecture.
- **code-simplifier** — after implementing a feature, to clean up
  recently-touched code for clarity/consistency without changing behavior.
- **karpathy-coder** — when asked to make a surgical, minimal-risk change
  and verify assumptions explicitly (small, high-trust diffs).
- **zero-hallucination-coder** — high-stakes or multi-file work where
  invented APIs/imports would be costly; not for trivial edits.
- **rust-analyzer-lsp** — any `.rs` file editing, Rust code intelligence.

## Frontend and design

- **new-website**: starting any new website or landing page for the user,
  or designing, reviewing or updating a site made from the web-starter
  Copier template. It runs before frontend-design and sets the method.
- **frontend-design** — building or restyling UI that needs a distinctive,
  non-generic visual result (new components, pages, landing sections).
- **apple-hig-expert** — iOS/macOS/visionOS UI work, Apple HIG compliance.
- **a11y-audit** — accessibility pass on React/Next.js/Vue/Angular/Svelte
  or plain HTML (WCAG 2.2).
- **landing** — quick single-file HTML landing page with brand palette.
- **markdown-html-skills** — converting a long markdown doc into a
  polished single-file interactive HTML page, slide deck, or code review.

## Testing and browser automation

- **pw** — writing/fixing Playwright test suites, migrating from
  Cypress/Selenium (test-authoring, not live browser control).
- **playwright** (MCP) — actually drive a real browser at runtime
  (navigate, click, screenshot) instead of writing test files.
- **chrome-devtools** (MCP) — inspect/debug a live page via Chrome
  DevTools Protocol (console, network, performance traces).

## Performance

- **codspeed** — investigating a performance regression, profiling
  hot paths, or setting up CI performance benchmarks.

## Infrastructure and platform engineering

- **docker-development** — Dockerfile/compose authoring, multi-stage
  builds, container security hardening.
- **helm-chart-builder** — authoring or reviewing Helm charts.
- **terraform-patterns** — Terraform module design, state, multi-env setup.
- **kubernetes-operator** — building a Kubernetes Operator specifically
  (CRDs, reconcile loops) — not generic k8s usage.
- **chaos-engineering** — designing a chaos experiment or resilience test.
- **feature-flags-architect** — rolling out, auditing, or retiring feature
  flags; designing kill switches.
- **slo-architect** — defining SLOs/SLIs or error-budget policy.
- **snowflake-development** — Snowflake SQL, Dynamic Tables, Snowpark,
  Cortex AI functions, dbt-on-Snowflake work.

## Broad engineering skill packs

- **engineering-advanced-skills** — deep technical tasks not covered by a
  more specific plugin above: RAG/agent architecture, DB/schema design,
  API design review, CI/CD pipeline authoring, MCP server building,
  observability design, dependency auditing, monorepo/git-worktree ops.
- **engineering-skills** — general full-stack/backend/QA/security/AI-ML/
  data-engineering guidance when no narrower plugin fits, including
  Stripe integration, cloud architecture (Azure/GCP), and pen testing.

## Writing books

- **interactive-book**: the user wants to write a book, or a
  `book/BOOK.md` exists in the project.

## Product and project management

- **product-skills** — product strategy, PRDs, roadmaps, discovery,
  experiment design, SaaS scaffolding.
- **pm-skills** — sprint/backlog delivery mechanics, Jira/Confluence,
  flow metrics, forecasting.
- **agile-product-owner** — writing user stories, acceptance criteria,
  sprint capacity planning.
- **code-to-prd** — reverse-engineering an existing codebase into a PRD.
- **research-summarizer** — condensing papers/interviews/competitive
  research into actionable product insights.

## Business, finance, legal, C-level advisory

Use these only when the user is explicitly working on business strategy,
not for routine engineering tasks in this repo.

- **c-level-skills** / **c-level-agents** — virtual board/executive
  personas for strategic reviews, board decks, M&A, org design.
- **vpe-advisor** — engineering delivery throughput, hiring funnel, team
  structure decisions from a VP Engineering lens.
- **chief-ai-officer-advisor** — AI build-vs-buy, AI regulatory risk
  tiering, AI cost economics at the strategic level.
- **chief-customer-officer-advisor** — retention/churn analysis, CS org
  sizing.
- **chief-data-officer-advisor** — data strategy, data monetization,
  training-data rights.
- **executive-mentor** — stress-testing a plan before a board meeting or
  a hard executive decision.
- **general-counsel-advisor** — contract risk scanning, term sheet review
  (not a substitute for a real lawyer).
- **business-growth-skills** — customer success, sales engineering,
  revenue ops, proposal writing.
- **business-investment-advisor** — ROI/IRR/NPV/build-vs-buy capital
  allocation decisions.
- **business-operations-skills** — internal BizOps: process mapping,
  vendor management, capacity planning, procurement.
- **commercial-skills** — deal pricing, packaging, RFP response, revenue
  forecasting.
- **finance-skills** — financial modeling, SaaS metrics (ARR/NRR/CAC/LTV).
- **arquiteto-de-empresa** — building a whole business plan from scratch
  as a structured document bundle.
- **andreessen** — market-first pressure test of a venture/feature bet.
- **roast** — adversarial panel review of a business idea before building.

## Compliance and regulatory

- **compliance-os** — orchestrating a multi-framework compliance program
  (ISO 27001/13485/42001, EU AI Act, GDPR, SOC 2, FDA QSR).
- **compliance-team-eu-ai-act** — EU AI Act risk classification and
  obligation tracking specifically.
- **compliance-team-iso42001** — ISO/IEC 42001 AI management system gap
  analysis specifically.
- **ra-qm-skills** — HealthTech/MedTech regulatory affairs (MDR, FDA
  510(k)/PMA, ISO 13485, clinical evaluation).

## Marketing and content

- **marketing-skills** — content, SEO/AEO, CRO, growth, channel work.
- **aeo** — optimizing content specifically to be cited by LLM answers
  (distinct from SEO).
- **video-content-strategist** — video scripts, YouTube SEO, short-form
  repurposing.
- **youtube-full** — pulling YouTube transcripts, channel/playlist data.
- **demo-video** — producing a polished demo video from screenshots.

## Research

- **deep-research** — high-stakes questions needing multi-source
  triangulated, citation-verified research (heavyweight).
- **research-orchestrator** — lighter-weight router that picks the right
  specialist (pulse/litreview/grants/dossier/patent/syllabus) or falls
  back to its own research loop.
- **pulse** — recent sentiment/trend scan across Reddit/HN/X/web.
- **litreview** — academic literature review structuring (PICO/SPIDER).
- **grants** — NIH grant-funding strategy and navigation.
- **dossier** — due-diligence/background/competitor research pack.
- **patent** — patent prior-art and IP landscape search.
- **syllabus** — building a course reading list.
- **notebooklm** — automating Google NotebookLM in-browser.
- **research-ops-skills** — enterprise research ops: clinical study design,
  market sizing (TAM/SAM/SOM), R&D budget planning.
- **data-quality-auditor** — auditing a dataset for completeness/accuracy.
- **statistical-analyst** — hypothesis testing, A/B analysis, sample size,
  confidence intervals.
- **universal-scraping-architect** — web scraping with routing across
  Firecrawl or local extraction.

## Personal productivity and workflow hygiene

- **deep-work** — planning a day's schedule around deep vs. shallow work.
- **meetings** — deciding if a meeting is warranted and building its
  agenda.
- **weekly-review** — GTD-style weekly review of open loops.
- **capture-skill** — turning a brain dump into discrete actions.
- **reflect-skill** — short structured journaling/reflection.
- **email-pair** — inbox taxonomy setup and triage drafting.
- **caveman** — compressing output to save tokens when verbosity doesn't
  matter (drops articles/filler, keeps technical accuracy).
- **behuman** — making conversational replies read less robotic.
- **claude-coach** — surfacing Claude Code power-user tips proactively.

## Agent/workflow authoring and meta

- **agent-harness** — turning a folder of skills/tools into a bounded,
  verifiable agent loop.
- **agenthub** — spawning multiple competing subagents on one task.
- **workflow-builder** — authoring a deterministic multi-agent `.js`
  workflow for Claude Code's Workflow tool.
- **write-a-skill** — authoring a brand-new Claude Code skill.
- **self-improving-agent** — promoting session learnings into CLAUDE.md,
  rules, or new skills.
- **skillopt-sleep** — offline/nightly mining of past sessions into
  staged (not auto-applied) CLAUDE.md/skill updates.
- **autoresearch-agent** — an experiment loop that optimizes one file
  against a measurable metric over time.
- **fable-goal** — turning a rambling goal description into one clean
  `/goal` prompt for a fresh session.
- **handoff-engineering** / **handoff-productivity** — compacting the
  current session into a handoff doc for the next agent/session.
- **grill-me** — interrogating a plan/design one forcing question at a
  time before committing to it.
- **grill-with-docs** — same, but anchored against existing CONTEXT.md/ADR
  files, updating them inline.
- **collab-proof** — retrospective on what Claude vs. the developer
  actually contributed in a session.

## LLM/AI operations

- **llm-cost-optimizer** — reducing LLM API spend (routing, caching,
  compression) or choosing between models on cost.
- **llm-wiki** — maintaining a persistent, interlinked knowledge vault
  instead of re-deriving context every session.
- **prompt-governance** — versioning/testing/regression-guarding prompts
  used in a production AI feature.

## Misc

- **google-workspace-cli** — automating Gmail/Drive/Sheets/Calendar/Docs
  via the `gws` CLI.
- **code-tour** — generating step-by-step CodeTour walkthroughs of code
  for onboarding.
- **notion-workspace-plugin** — reading, searching, or editing Notion
  pages/databases, or any task the user frames as "in Notion." Bundles
  Notion skills plus the Notion MCP server (OAuth login in-app on first
  use).

## MCP servers (`programs.claude-code.mcpServers`)

- **nixos** — any NixOS/Home Manager/nixpkgs option or package question.
- **redmine** — Redmine ticket lookups/updates.
- **aws-mcp** — AWS account operations via the AWS MCP proxy.
- **oci**: Oracle Cloud (OCI) operations through the OCI Python SDK,
  with the profile in `~/.oci/config`. Load the `oracle-cloud` skill
  first. Only on desktop and thinkpad (`oci.enable`).
- **onepagelove**: real one-page sites, sections and typography to study
  as design references when building a site (the new-website skill).
  Study only: it gives no source code or permission to reuse assets.
- **context7** — need current, version-accurate library/framework API
  docs instead of relying on training data.
- **espressif-docs**: Espressif datasheets, Technical Reference Manuals
  and the latest ESP-IDF Programming Guide. Doesn't cover the esp-rs
  crates or esp-mqtt (use context7 for those). Always answers for the
  newest ESP-IDF release, so check the project's pinned version. GitHub
  login via /mcp on first use; limited to 40 requests/hour, 200/day.
- **cloudflare-api** — general Cloudflare account/zone/Workers/DNS
  management; the default choice for "do something in Cloudflare."
- **cloudflare-docs** — searching Cloudflare's own documentation only.
- **cloudflare-workers-bindings** — KV/R2/D1/queue bindings for Workers.
- **cloudflare-workers-builds** — Workers build/deploy pipeline status.
- **cloudflare-observability** — Workers logs/metrics/traces.
- **cloudflare-radar** — Internet traffic/threat trend data from Radar.
- **cloudflare-container** — Cloudflare Containers management.
- **cloudflare-logpush** — Logpush job configuration.
- **cloudflare-ai-gateway** — AI Gateway request logs/config.
- **cloudflare-ai-search** — AutoRAG-backed search config.
- **cloudflare-audit-logs** — account audit log queries.
- **cloudflare-dns-analytics** — DNS query analytics.
- **cloudflare-dex** — Digital Experience Monitoring data.
- **cloudflare-casb** — Cloudflare One CASB findings.
- **cloudflare-graphql** — raw Cloudflare GraphQL Analytics API access.
- **cloudflare-agents-sdk-docs** — docs for building agents on Cloudflare's
  Agents SDK specifically.

All Cloudflare MCP servers require an interactive OAuth login on first
use per server (they open a browser flow) — expect that prompt the first
time any `cloudflare-*` tool is invoked in a session.

The Cloudflare MCP servers and the `cloudflare` plugin are only enabled
on desktop and thinkpad (`claude.mcp.cloudflare.enable`), not on
ubuntu-gocloud.
