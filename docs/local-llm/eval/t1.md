Goal: make the llama-swap idle unload time configurable.

In modules/nix/local-llm.nix:
1. Add an option `local-llm.idleMinutes` next to the other options: type lib.types.ints.positive, default 30, description "Minutes without requests before the loaded model is unloaded from VRAM."
2. Replace the hardcoded `globalTTL = 1800;` in services.llama-swap.settings with a value computed from idleMinutes (seconds = minutes * 60). Update the comment above it so it no longer says 30.

Do not change anything else. Verify with: just check (it must end without errors; it formats, evaluates all hosts and runs deadnix and statix).
