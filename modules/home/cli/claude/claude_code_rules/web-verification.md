# Verify web work in a real browser

The Playwright MCP server (`mcp__plugin_hm_playwright__*`) runs the Nix-built Chromium and works on every host. Whenever you create or change something that renders in a browser (an HTML page, an artifact, a frontend, CSS or client-side JS), open it with Playwright before you call it done: take a screenshot and look at it, and check the console for errors. Say in your report what you saw. If you could not render it, say so instead of implying it works.

- Playwright blocks `file://`. Serve the folder on localhost (`python3 -m http.server <port> --bind 127.0.0.1`, in the background) and stop the server when you finish.
- Screenshots can only be saved under the current working directory (for example `.playwright-mcp/`). Delete them when you finish so they don't end up in a repo.
- Content that appears on scroll (reveal animations, lazy loading) is blank in a full-page screenshot until you scroll through the page with `browser_evaluate`.
- Every HTML file you write, artifacts included, starts with `<meta charset="utf-8">`, even when a template or publish step claims to add one. Without it browsers read UTF-8 as Latin-1 and accents turn into mojibake (`TipografÃa`, `SensaciÃ³n`). If a screenshot shows mojibake, fix it before publishing; never assume a later step will.
- On the Ubuntu host, if Chromium aborts with `setuid_sandbox_host.cc ... SUID sandbox helper`, the AppArmor profile is missing: ask the user to run `just apparmor-nix-chromium` in `~/nixos-config`. Don't work around it with `--no-sandbox`.
