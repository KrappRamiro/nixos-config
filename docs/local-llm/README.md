# Local LLMs on the desktop: notes, tests and tuning

This guide collects what was measured and learned while setting up the
self-hosted models on the `desktop` host. Read it before you change a model,
a llama-server flag or a chat template, and before you run a new comparison.

The configuration itself lives in:

- `modules/nix/local-llm.nix`: the NixOS module (llama-swap and llama.cpp,
  the model download service, the common llama-server flags).
- `hosts/desktop/configuration.nix`: the model list, with per-model flags
  and comments that explain each choice.
- `hosts/desktop/qwen3.8-chat-template.jinja` and
  `hosts/desktop/qwen3.6-chat-template.jinja`: fixed chat templates (see
  [Chat templates](#chat-templates)). No model uses them since those
  models were removed on 2026-12-12; kept for when a Qwen3 model returns.
- `modules/home/cli/local-llm.nix`: `claude-local`, `claude-local-task`,
  `ask-local`, and the context window each model reports to Claude Code
  (`localLlm.contextWindows`).
- `modules/home/cli/local-llm/delegate-local-skill.md`: the model table that
  Claude sessions use to pick a model.
- `docs/local-llm/eval/`: the test tasks and the scripts described below.

## Hardware

| Part | Details |
|------|---------|
| GPU | AMD Radeon RX 9070 (Navi 48, RDNA4), 16 GB GDDR6, about 640 GB/s, power cap up to 245 W. PCI device `0x7550` at `0000:03:00.0`; its card number (`card1` today) can change between boots, so scripts find it by PCI ID. |
| iGPU | Radeon 610M in the CPU (Raphael), `0000:13:00.0`. Since December 12, 2026 it drives the monitor (DP-5, 5120x1440 at 120 Hz), so the RX 9070 serves only the models (about 80 MiB of VRAM used at rest). Vulkan shows it as `Vulkan1` and ROCm as `ROCm1` (15.5 GB, shared system RAM); `--device ROCm0` keeps all model work on the RX 9070. It adds no memory bandwidth. |
| CPU | AMD Ryzen 5 7600X, 6 cores, 12 threads. llama.cpp uses 6 threads. |
| RAM | 2 x 16 GB DDR5-6000 CL30 (ADATA XPG, `AX5U6000C3016G`), dual channel, EXPO on: about 96 GB/s in theory, about 70 GB/s in practice. Already at full speed. |
| Board | Gigabyte B650 AORUS ELITE AX. |
| Disk | NVMe. Weights live in `/var/lib/llama-models` (about 17 GB per 27B Q4 model). |

Until December 12, 2026 the desktop session used about 1.2 GB of the RX
9070's VRAM; with the monitor on the iGPU, llama.cpp sees about 16.2 GB
free out of 16.3 GB.

## Why the speed is what it is

Generating each token reads every weight of the model once, so generation
speed is set by memory bandwidth, not by compute. Prompt processing works in
batches and is limited by compute, which is why it runs at hundreds of
tokens per second while generation runs at single digits.

Qwen3.8-27B in Q4 is 17.6 GB, which does not fit in 16 GB of VRAM with the
KV cache. llama.cpp (`--fit`, on by default) puts 48 of the 65 layers on the
GPU and runs the rest on the CPU from RAM:

| Where | Weights | Bandwidth | Time per token |
|-------|---------|-----------|----------------|
| 48 layers on the GPU | about 13 GB | about 640 GB/s | about 20 ms |
| 17 layers in RAM | about 4.6 GB | about 70 GB/s | about 65 ms |
| Total | | | about 85 ms, so at most about 11 tokens/s |

The layers in RAM are a quarter of the weights but take three quarters of
the time. With everything in VRAM the ceiling would be about 35 tokens/s.
This is also why the GPU shows only about 20% busy during generation: it
waits for the CPU part, and no flag makes that wait go away.

MoE models read only their active parameters per token, so
Qwen3.6-35B-A3B (3B active) generates at about 47 tokens/s even though most
of its experts are in RAM.

## Models and measured results

Agent tasks, through `claude-local-task` (see [Evaluation](#evaluation)):

| Model and settings | T1 | T2 | T3 | Correct |
|--------------------|----|----|----|---------|
| Qwen3.6-27B Q4, 200k, old template | 253 s | 389 s | 516 s | 2 of 3 |
| Qwen3.8-27B Q4, 200k, effort xhigh, old template | 330 s | 1086 s | 2278 s | 2 of 3 |
| Qwen3.8-27B Q4, 200k, effort xhigh, fixed template, ngram | 345 s | not run | 835 s | 2 of 2 |
| **Qwen3.8-27B Q4, 96k, effort medium, fixed template, ngram** (default until December 2026) | 261 s | 415 s | 255 s | 3 of 3 |

Both 27B models got T3 wrong for the same reason, a chat template bug, not a
model limit. Earlier tests (before this guide) found that Qwen3.6-35B-A3B
and a 3-bit Qwen3.6-27B each got one research question wrong that the Q4
27B got right.

### Eval suite, December 2026

`suite.sh` on the 14 public tasks in `eval/tasks/` (llama.cpp b12977). The
27B got one run per task after its first two, because runs took up to the
40-minute limit:

| Model and settings | Passed | 95% interval | Average run |
|--------------------|--------|--------------|-------------|
| **Qwen4-35B-A3B UD-Q4_K_XL, 96k, MTP 2** (now the default, at 128k) | 26 of 28 | 77% to 98% | 427 s |
| Qwen3.8-27B Q4, 96k, effort medium, ngram | 8 of 15 | 30% to 75% | 593 s |

The intervals do not overlap, so Qwen4 is better on these tasks, not only
faster. The 27B timed out three times and twice returned a wrong host
list. On the private tasks (larger codebases, not in the repo) Qwen4
passed 2 of 6: most failures ran out of the 96k context (`exceed_context_size_error`,
or autocompact failing three times in a row), not wrong answers. After
trimming what `claude-local` puts in the context (see
[Context used by claude-local](#context-used-by-claude-local)) it passed 5
of 6 with the same 96k, with no context errors and no time-outs.

Speed with `bench.sh` (P1 rewrite, P2 new text, P3 about 20k-token agent
prompt; generation / prompt tokens per second):

| Configuration | P1 | P2 | P3 |
|---------------|----|----|----|
| Qwen4, Vulkan, 29 expert layers in RAM, `--no-host`, MTP 2 | 65 / 343 | 45 / 102 | 58 / 507 |
| Qwen4, ROCm, 29 in RAM, no MTP | 39 / 462 | 39 / 160 | 38 / 1718 |
| Qwen4, ROCm, 29 in RAM, MTP 2 (mmap, see below) | 68 / 984 | 45 / 153 | 57 / 1931 |
| Qwen3.8-27B, Vulkan, ngram | 81 / 556 | 9.5 / 83 | 8.6 / 577 |
| Qwen3.8-27B, ROCm, ngram (current) | 129 / 775 | 9.7 / 144 | 9.2 / 829 |

ROCm generates at the same speed and processes prompts 1.4 to 3.8 times
faster, which matters most for agent requests that start at about 22k
tokens. MTP draft acceptance on Qwen4 is about 75%.

### Long agent runs on ROCm: mmap stalls the GPU

The benchmark above runs for a minute. In 40-minute agent runs, Qwen4 on
ROCm with the weights mapped from the file (`--load-mode mmap`, llama.cpp's
default) stopped answering in every run: three of three, with or without
`--no-host`. Each time it happened at the request after a long generation,
when Claude Code compacted a 69k to 75k context. llama-server kept one core
at 100%, the disk read 110 to 130 MB/s, and SIGTERM did nothing (llama-swap
kills it with SIGKILL after `healthCheckTimeout`).

Captured during a stall with `llm-diag` (see [Monitoring](#monitoring)):

- llama-server's main thread: 99.9% of its time in
  `rocr::core::BusyWaitSignal::WaitRelaxed`, waiting for the GPU.
- The busy `events_freezable` kworker:
  `svm_range_restore_work`, `svm_range_validate_and_map`,
  `amdgpu_hmm_range_get_pages`, `hmm_range_fault`, `filemap_fault`.
- `fincore`: 21.8 of 23 GB of the main GGUF in the page cache, the 10.7 GB
  n-gram file at 0 B, with 23 GB of RAM still "available".

So the amdgpu driver had mapped the file-backed weight pages for the GPU
(KFD shared virtual memory). When the kernel evicts any of those pages, the
driver invalidates the mapping, pauses the GPU and reads the whole range
back from disk before the GPU can go on. With the n-gram table also read
from the same page cache, pages kept being evicted and the restore never
finished. Vulkan copies the weights instead and never stalled.

The fix is `--load-mode none` (weights read into RAM, not mapped), which
the module adds to every model when `backend = "rocm"`. The n-gram table is
still read lazily from the file, but only the CPU touches it. Same agent
task, 40-minute limit, cold page cache (results copied to
`~/.local/share/local-llm-eval/results/legacy/rocm-ab*`):

| Variant | Runs | Requests | Prompt tokens/s, median | Generation, median | Disk reads | Stalled |
|---------|------|----------|-------------------------|--------------------|------------|---------|
| Vulkan, mmap, `--no-host` | 1 | 49 | 364 | 54.6 | 1.7 MB/s | no |
| ROCm, mmap | 2 | 86 | 852 to 884 | 56.6 | 108 to 116 MB/s | 2 of 2 |
| ROCm, mmap, `--no-host` | 1 | 63 | 348 | 56.1 | 109 MB/s | 1 of 1 |
| **ROCm, `--load-mode none`** (current) | 2 | 168 | 721 to 794 | 53.3 to 55.7 | 1.2 to 1.3 MB/s | 0 of 2 |

Without mmap llama-server holds about 15 GB of anonymous memory for the
weights, up to 24 GB with the default 8 GiB prompt cache, so the module
also sets `--cache-ram 4096`. A synthetic test (a 68k prompt, then a
different one) did not stall: it takes the memory pressure of a long run.

### Context size

Qwen4 on ROCm without mmap, `--n-cpu-moe N` expert layers in RAM, VRAM peak
during a prompt that fills about 85% of the window:

| Context | N | VRAM peak, full window | Prompt / generation at 22k | At the full window | RAM available |
|---------|---|------------------------|-----------------------------|--------------------|---------------|
| 96k | 29 | 14.2 GB (22k prompt) | 1795 / 54.4 | not measured | 10.3 GB |
| 128k | 29 | 15.4 GB, over the margin | | 1403 / 45 (108k) | 9.9 GB |
| **128k** (current) | **31** | **14.3 GB** | 1771 / 57.4 | 1406 / 45 (108k) | 9.0 GB |
| 200k | 33 | 15.3 GB, over the margin | | 1111 / 37 (177k) | 7.8 GB |
| 200k | 35 | 14.2 GB | 1544 / 51.3 | 1113 / 31 (177k) | 6.5 GB |

128k costs nothing measurable over 96k. 200k is possible but slower on
every prompt and leaves little RAM for the desktop (no swap); `qwen-fast`
already offers 200k for the rare task that needs it.

### Context used by claude-local

Claude Code sends its system prompt and the description of every tool with
each request. With all of them, the first request of a session was 19k
tokens, a fifth of a 96k window, before reading anything. `claude-local`
now passes `--tools Bash,Read,Edit,Write,WebFetch` (option
`localLlm.tools`): 4.2k tokens. It is a list of tools to keep, so tools
added by new Claude Code releases stay out. It also caps each Read at a
twelfth of the window (`CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS`), and
`claude-local-task` tells the agent to search before reading and to read
by range. In the failed runs the agent had read whole 10k-token files, some
twice.

What a session loads depends on trust (measured on 2026-12-12 with
`eval/capture-request.py`, Claude Code 2.1.336). Claude Code reads the
files under `~/.claude/rules` (the global rules written for Claude, 15 of
them, about 22k characters) even with `CLAUDE_CONFIG_DIR=~/.claude-local`,
as external imports. It sends them only in a folder whose entry in that
config's `.claude.json` is trusted with external imports approved, which is
what an interactive session asks for. `-p` in a folder never trusted, like
the fresh copy every `claude-local-task` run uses, skips them. The
project's output style (`.claude/settings.json`) loads in both. So until
the overnight S1 step, the eval suite measured runs without the global
rules, and the user's interactive sessions had them. `claudeMdExcludes`
with `/nix/store/**` and `~/.claude/rules/**` in the config's
`settings.json` drops them again (verified with the capture). A trusted
folder covers only its exact path, not its subfolders.

Generation speed of Qwen3.8-27B Q4 by context size (`bench.sh`, P2 prompt):

| Context | Tokens/s | Prompt tokens/s |
|---------|----------|-----------------|
| 200k | 6.7 | 404 |
| 128k | 7.9 | 448 |
| 96k | 8.9 | 470 |
| 64k | 9.6 | 482 |

A smaller context leaves more VRAM for layers. Across 262 agent requests in
one day, the largest prompt was 62.6k tokens (p99 56k, median 23k), so 96k
keeps headroom.

## Settings learned

| Setting | Result | Decision |
|---------|--------|----------|
| Context 200k to 96k | +33% generation speed | Applied to Qwen3.8-27B. Keep `contextWindows` in `modules/home/cli/local-llm.nix` equal to `contextSize`, so Claude Code compacts before the server runs out. |
| `--reasoning-effort medium` (Qwen3.8 template default is xhigh) | 2 to 4 times fewer thinking tokens, same answers | Applied. |
| `--spec-type ngram-mod` | About 5 times faster when the output repeats the context (P1: 6.6 to 31.9 tokens/s). In real agent runs only about 7% of tokens were accepted, because most output is new reasoning. No cost to prompt speed. | Applied. |
| `--spec-type draft-mtp` (Qwen3.8 has an MTP layer, `blk.64.nextn.*`) | P1 12.2 tokens/s alone, 41.1 with ngram-mod, no gain on P2, prompt speed down from about 410 to 364 tokens/s (226 together with `--fit-target 256`) | Not applied: the prompt cost outweighs the gain for agents, whose requests start with about 22k prompt tokens. |
| `--fit-target 256` (VRAM margin left free, default 1024 MiB) | +4% | Not applied: risks running out of VRAM when the desktop needs more. |
| `--batch-size 2048 --ubatch-size 2048` on the MoE | About twice the prompt speed | Applied to Qwen3.6-35B-A3B. |
| Q3 instead of Q4 (Qwen3.6-27B) | 21 tokens/s at 64k, but one wrong answer | Not applied. Untested on Qwen3.8, see [Pending](#pending). |
| KV cache `q8_0` | Half the memory of f16 | Applied to every model in the module. |
| Qwen4: `--n-cpu-moe` (expert layers kept in RAM, of 41) | 22: VRAM full, crashes. 26: 15.2 GB idle, 16.0 GB on a 22k prompt. 29: 14.4 GB peak on a 25k prompt at 96k. 31 at 128k: 14.3 GB with a 108k prompt. | 31 at 128k, with `--fit off -ngl 99`, because `-ot` disables `--fit` (see [Common mistakes](#common-mistakes)). |
| Qwen4: `--spec-type draft-mtp --spec-draft-n-max 2` | Generation 38 to 57 tokens/s on agent prompts, with no prompt-speed cost on ROCm | Applied. ngram-mod only helps rewrites (P1 110 tokens/s). |
| Qwen4: `--no-host` | On Vulkan, faster generation with experts in RAM. On ROCm it halves prompt speed and does not prevent the mmap stall. | Use it on Vulkan only. |
| Backend ROCm instead of Vulkan | Same generation, prompts about twice as fast on agent runs (1.4 to 3.8 times in `bench.sh`) | Applied (`backend = "rocm"`), with `--load-mode none` (set by the module) and the VRAM margins above. |
| ROCm: `--load-mode none` | Without it, long runs stall (see [Long agent runs on ROCm](#long-agent-runs-on-rocm-mmap-stalls-the-gpu)). | Applied by the module for every model. |
| ROCm: `--cache-ram 4096` | Prompt cache in RAM; the default 8 GiB brought llama-server to 24 GB of RAM without mmap. | Applied by the module. |
| Qwen3.8-27B on ROCm: `--fit-target 2048` | With the default 1 GiB target, peak VRAM 15.7 GB on a 25k prompt. With 2 GiB, 14.6 GB, generation 9.0 to 7.8 tokens/s. | Applied: the margin matters more than the 27B's speed now that it is not the default. |

## Choosing model size, quantization and KV precision

### Model size versus context

More context does not help when tasks do not use it: the largest agent
request so far was 62.6k tokens, and the context window is 96k. A larger
window only takes VRAM for the KV cache and slows generation (see the table
in [Models and measured results](#models-and-measured-results)).

A smaller model that fits entirely in VRAM is worth testing for speed, not
for context. For agent work, correctness costs more than waiting: a wrong
patch or a swapped host costs more than a slow answer. Small models fail
first at what agents need: following long instructions, calling tools
correctly and reasoning over several steps. All models also get worse as
the context grows, small ones sooner.

Rule: use the largest model that fits with the context you actually use
(64k to 96k here) as the default, plus a fast model for easily checked
work. Confirm any replacement with the three tasks in
[Evaluation](#evaluation).

### Quantization

Quantization stores each weight in fewer bits: less memory and faster
generation, more error.

| Bits per weight | Examples | Quality, roughly |
|-----------------|----------|------------------|
| 8 | Q8_0 | Almost the same as the original |
| 5 to 6 | Q5_K_M, Q6_K | Very small loss |
| About 4.5 | Q4_K_M, UD-Q4_K_XL (current default) | Small loss; the usual best trade-off |
| About 3.5 | Q3_K_M, UD-Q3_K_XL | Noticeable loss: the 3-bit Qwen3.6-27B lost one task |
| 2.5 or less | Q2_K, IQ2 | Breaks on hard tasks |

To choose:

1. Work out the budget: free VRAM (about 15 GB) minus the KV cache minus
   about 1 GB of compute buffers is what the weights can use with every
   layer on the GPU.
2. A larger model at fewer bits usually beats a smaller one at more bits,
   down to about 3.5 bits. For example, a 27B at Q4 beats a 14B at Q8.
3. Prefer unsloth "UD" (dynamic) quants: they keep the most sensitive
   layers at more bits, so they beat a plain quant of the same size.
4. Validate on real tasks. For a faster but weaker signal, measure the KL
   divergence against a Q8 reference with `llama-perplexity
   --kl-divergence`.

### KV cache precision

The KV cache holds the attention state of every token in the context, so
it grows with the context size.

| Type | Memory | Quality |
|------|--------|---------|
| f16 | 100% | Reference |
| q8_0 (current, set for every model in `modules/nix/local-llm.nix`) | 50% | Practically no loss |
| q4_0 | 25% | Measurable loss, larger at long context |

Keys are more sensitive to quantization than values, so a mixed setting
(`--cache-type-k q8_0 --cache-type-v q4_0`) saves memory with less risk than
q4_0 for both. On this GPU, memory freed from the KV cache becomes layers
on the GPU, which is the main speed lever (see
[Why the speed is what it is](#why-the-speed-is-what-it-is)). runthisllm.com
estimates the Qwen3.8-27B KV cache at about 3 GB at 96k in q8_0, so q4_0
values could free about 0.8 GB (about 3 layers) and q4_0 for both about
1.5 GB (about 5 layers). These are estimates; see [Pending](#pending).

## Chat templates

The GGUF files carry a Jinja chat template, and llama.cpp runs it with
`--jinja`. Two bugs in the Qwen templates broke Claude Code; the fixed
copies in `hosts/desktop/` explain the changes in a comment at the end.

1. **Late system message.** The Qwen3.8 template raises
   `System message must be at the beginning.` when a `system` message comes
   after the first turn, which Claude Code requests can contain. Every
   request failed with HTTP 500 at once and the GPU stayed idle. The fix
   renders it as a normal `<|im_start|>system` turn.
2. **Parallel tool results out of order.** When the agent calls two tools at
   once (for example, two `Read` calls), Claude Code may return the results
   in completion order. The template renders `<tool_response>` blocks with no
   id, so the model pairs each result with the call in the same position.
   In T3 both 27B models swapped the two hosts because of this. The fix
   renders the results in the order of the calls, matched by
   `tool_call_id`.

To debug a template:

- Errors show in `journalctl -u llama-swap`, as `Jinja Exception: ...`.
- Get the template a model uses (this loads the model):

  ```bash
  curl -s -H "Authorization: Bearer $(cat /var/lib/llama-models/api-key)" \
    127.0.0.1:8091/upstream/MODEL/props | jq -r .chat_template
  ```

- See the prompt the template produces for given messages, with the real
  llama.cpp Jinja engine: `POST /upstream/MODEL/apply-template` with an
  OpenAI-style `{"messages": [...], "tools": [...]}` body. It returns
  `.prompt`.
- Test offline with Python's jinja2 (define `raise_exception`). jinja2 and
  llama.cpp's engine agree for these templates, but confirm with
  `apply-template`. Jinja scoping trap: a `set` inside a `for` loop does not
  leave the loop, so use a `namespace`.
- The agent transcripts are in
  `~/.claude-local/projects/<run directory>/<session>.jsonl`. Compare each
  `tool_use` id with the `tool_use_id` of the results to see their order.

## Evaluation

> **Status:** the final check of December 11, 2026 (Qwen4, ROCm, 128k)
> ran the whole suite: 25 of 28 runs passed. Results in
> [Models and measured results](#models-and-measured-results) before the
> suite come from the earlier, manual method (one run per task, graded by
> hand).

How it works, modeled on public benchmarks such as SWE-bench: many tasks,
each run several times, each graded by a script, results in one CSV.

- `docs/local-llm/eval/tasks/<id>/` holds one task: `brief.md` (what the
  agent gets) and `task.json` (`kind` exec or research, the `base` commit it
  starts from, the `grader` and its expected values). Tasks pin a commit,
  so later changes to the repository do not change them.
- Graders (`grade.sh`): `facts` (regexes the report must contain), `json`
  (the report ends with a JSON block compared exactly), `check` (the patch
  passes `just check`), `drv` (the patch produces the same Nix derivations
  as the real commit, or ones that `drv-equiv.py` finds equivalent), and
  `tests` (the real commit's tests, put on top of the patch, pass).
- Until December 14, 2026 `drv` compared paths only. That failed correct
  patches: any comment inside a script or config written from a Nix
  string changes the path, and the standalone `home` output referenced the
  store copy of the whole repository (through Veila's images), so a
  comment anywhere failed it. `c-29aaf4a` failed 23 times in the
  20261212 night with the exact reference code. `drv-equiv.py` walks both
  closures and ignores those differences; the detail says "equivalent"
  and which ones it ignored. It also ignores lines starting with `#`, so
  a changed Markdown heading counts as equal.
- `mktask.sh COMMIT` turns a commit of this repository into a `drv` task:
  the agent starts from the parent with the commit message as the brief.
  It refuses commits that change `flake.lock` or no derivation. Avoid
  commits that are mostly prose (rules, skills): matching text exactly is
  not a fair test.
- `mktask-tests.sh PROFILE COMMIT` does the same for any repository with
  tests, using a profile (`$EVAL_TASKS/profiles/PROFILE.json`: repository,
  setup and test commands, environment). It keeps the task only if the
  commit's tests fail on the parent and pass on the commit.
- Tasks for code that must stay private live outside this repository: set
  `EVAL_TASKS` (tasks and profiles) and `EVAL_CACHE` (results) to local
  folders. Never commit those tasks here.
- `suite.sh -m MODEL [-m MODEL] -r REPS [-t ID] -l LABEL` runs everything,
  grades each run and appends a row to `$EVAL_DATA/results.csv`. Each row
  also records the repository commit (`-dirty` if tracked files changed)
  and `server`, an id of the llama-server that answered: its flags, model
  and llama.cpp version are in `$EVAL_DATA/servers.jsonl`. The run folder
  (brief, agent transcript summary, patch, report, about 30 KB) is copied
  to `$EVAL_DATA/runs/`. `report.sh` prints the pass rate per model and
  label with a 95% Wilson interval, the average time to result and tokens
  generated, and the same per task; `BY=server report.sh` groups by the
  real server configuration instead of the hand-written label. Three
  repetitions per task is the minimum to see variance; intervals that
  overlap mean no proven difference.
- Where results live: `$EVAL_DATA`, by default
  `~/.local/share/local-llm-eval/results` (results.csv, servers.jsonl,
  runs/, monitor/, bench/, ctx-test/, night/, speed.jsonl). Results from
  before December 12, 2026 were copied there, with the old loose logs in
  `legacy/`. `$EVAL_CACHE` (`~/.cache/local-llm-eval`) only holds what can
  be rebuilt: base clones and scratch output. Private tasks use their own
  pair, for example `EVAL_DATA=~/.local/share/local-llm-eval/work-results`.

Hand-written tasks and their expected answers:

- `idle-minutes` (exec, `check`): add the `idleMinutes` option (default 30)
  to `modules/nix/local-llm.nix` and derive `globalTTL` from it.
- `deploy-host` (research, `facts`): `just deploy` reads `.machine-name`,
  and on a machine without `/etc/NIXOS` the `nixos-only` recipe stops it
  and points to `just home-switch`.
- `host-diff` (research, `json`): only on desktop, `alacritty`; only on
  thinkpad, `kanshi`, `steam` and `batteryAlarm`. This task catches the
  tool result order bug.

Run it in the background under the monitor (one task run takes 1 to 15
minutes):

```bash
docs/local-llm/eval/monitor.py -l q4-128k -- docs/local-llm/eval/suite.sh -m qwen4-35b-a3b -r 3 -l q4-128k
docs/local-llm/eval/report.sh            # or BY=server ... report.sh
docs/local-llm/eval/summary.py ~/.local/share/local-llm-eval/results/monitor/<folder>
```

To test a placement that is not deployed (a context size, expert layers
in RAM), `night.sh` runs the whole sequence against a server started by
hand on port 5899, so llama-swap's config stays as it is: `ctx-test.sh`
(25k-token prompt and the 1.5 GB VRAM margin, with an optional fallback
placement), one long agent task, then the suite, all under one monitor
with the watchdog:

```bash
LONG_TASK=<a 40-minute task> REPS=1 docs/local-llm/eval/night.sh qwen4-35b-a3b 204800 32 131072 28
```

Private tasks come in through `EVAL_TASKS`, `EVAL_DATA` and `EVAL_CACHE`,
so their names never enter the repository.

Exit codes say nothing about correctness: every run in the tables above
exited 0, including the wrong ones. Only the grader's verdict counts.

The first request of each run processes the whole Claude Code prompt (about
22k tokens, about 55 seconds on the 27B). Later requests reuse the cached
prefix, so a run's time is mostly generation.

## Speed benchmark

Every benchmark starts the configuration llama-swap really runs:
`llama_args.py MODEL` reads the model's command from the generated
llama-swap config (device, `--load-mode`, context, `--n-cpu-moe`, `-ot`,
template, sampling), and each script applies its overrides on top. So a
change to `modules/nix/local-llm.nix` reaches the benchmarks after a
deploy, with nothing to keep in sync by hand. All three unload the model
llama-swap serves first.

For raw speed use `speed.sh MODEL [DEPTH] [llama-bench args]`: it runs
`llama-bench` with the server's placement mapped to llama-bench flags, 5
repetitions, at an empty context and at DEPTH tokens of context, and
reports mean and standard deviation. Extra arguments win, for example
`speed.sh qwen4 32768 -ncmoe 28`. Lines go to `$EVAL_DATA/speed.jsonl`
with the command and the repository commit.

For speculative decoding and other server-only settings, which
`llama-bench` does not measure, `bench.sh MODEL "name=[FLAG VALUE ...]"
...` starts the deployed command with each variant's overrides on port
5899, sends three prompts under `monitor.py`, and records tokens per
second and draft acceptance in `$EVAL_DATA/bench/<date>/bench.jsonl`, plus
a resource summary per variant. An override value `DROP` removes a flag:

```bash
docs/local-llm/eval/bench.sh qwen4 "deployed=" "nomtp=--spec-type DROP --spec-draft-n-max DROP"
```

`ctx-test.sh MODEL CTX NCMOE [PROMPT_TOKENS]` checks a placement before it
is deployed: one prompt of about 25k tokens (measured with the server's
tokenizer), peak VRAM sampled every second, exit 3 when less than 1.5 GB
stays free.

P1 measures output that repeats the context, the best case for speculative
decoding; P2 measures new text with thinking on, the common case for
agents. Report both. Do not run a benchmark while an evaluation runs: they
share the GPU and both results are wrong.

## Monitoring

`monitor.py` samples the hardware every second and follows the server
log. Each start writes a new folder in `$EVAL_DATA/monitor/` and never
touches an earlier one:

```bash
docs/local-llm/eval/monitor.py -l LABEL -- COMMAND ...   # stops when COMMAND ends
docs/local-llm/eval/monitor.py -l LABEL &                # stop it with kill PID
```

It writes `samples.csv` (one row per second), `requests.csv` (one row per
finished request, from the `print_timing` lines of the llama-swap journal,
or of `--server-log FILE` for a server started by hand), `servers.jsonl`
(every llama-server it sees: flags, model, context, `--n-cpu-moe`,
llama.cpp version and build), `meta.json` (host, commit, command) and
`events.log`. It is also the VRAM watchdog: with less than 300 MiB free
(`-w`) for 5 seconds it unloads llama-swap's model and kills any
llama-server the user started by hand.

`summary.py DIR [DIR ...]` reads one or more monitor folders and prints one
column per folder, so configurations can be compared side by side; `-r`
adds one line per request. It shows where the wall time went (prompt
processing, generation, and the rest: tools, the client, waiting), the
tokens generated per request (median, p90, maximum: long thinking shows
here and not in tokens per second), prompt and generation speed, peak
and minimum free VRAM, VRAM growth per minute while one server stays
loaded (the HIP pool creep), RAM, swap and llama-server memory, and the
hardware use during the prompt and the generation phase of each request
(joined by time). Its `limit` line is a hint read from those numbers:
`CPU/RAM` (the expert layers in RAM set the pace, normal with
`--n-cpu-moe`), `GPU`, `RAM` (memory pressure) or `disk`.

| Signal | Source | Interval | What it tells you |
|--------|--------|----------|-------------------|
| `gpu_busy` | RX 9070 `gpu_busy_percent`, found by PCI ID `0x7550` | mean of 10 reads per second | 80 to 95% during Qwen4 prompt processing; about 50% during generation, because the GPU waits for the experts computed on the CPU. The value is instantaneous and jumps, so one read per second is noise. |
| `gpu_mem_busy` | `mem_busy_percent` | mean of 10 reads | VRAM controller load: about 16% during Qwen4 generation, so VRAM bandwidth is not the limit. |
| `vram_mib`, `vram_free_mib` | `mem_info_vram_used` and `_total` | 1 s | Peak and margin. The first large prompt after a load adds about 550 MiB of compute buffers (13.2 to 13.75 GB on Qwen4 128k). Matches `sudo llm-diag vram`: sysfs is llama-server's fdinfo plus about 200 MiB the driver keeps outside any process. |
| `gtt_mib` | `mem_info_gtt_used` | 1 s | System RAM mapped for the GPU. |
| `gpu_power_w`, `sclk_mhz`, `mclk_mhz` | hwmon `power1_average`, `freq1_input`, `pp_dpm_mclk` | 1 s | About 80 W of 245 W during generation: another sign the GPU waits. |
| `temp_edge_c`, `temp_junction_c`, `temp_mem_c` | hwmon labels edge, junction, mem | 1 s | Throttling check in long runs. |
| `igpu_busy`, `igpu_vram_mib`, `igpu_gtt_mib` | iGPU (`0000:13:00.0`) | busy: mean of 10 reads | What the desktop costs now that the iGPU drives it. |
| `cpu_pct`, `iowait_pct` | `/proc/stat` deltas | 1 s | `cpu_pct` 100 means every thread busy. **iowait is misleading here** (see below). |
| `cpu_mhz`, `cpu_temp_c` | `scaling_cur_freq` mean, k10temp `Tctl` | 1 s | Clock drops or heat during long CPU-bound generation. |
| `llama_cpu_pct` | `/proc/PID/stat` utime+stime deltas | 1 s | 100 = one thread. About 480 to 520% during Qwen4 generation (6 threads on the experts in RAM), about 190% during prompts. `ps -o %cpu` is the average since the process started, not the current use. |
| `llama_rss_anon_mib`, `llama_rss_file_mib` | `/proc/PID/status` | 1 s | Weights read into RAM (`--load-mode none`, anon) versus mapped from the file (file). About 17 GB anon for Qwen4. |
| `llama_majflt_s` | `/proc/PID/stat` major faults | 1 s | Pages read back from disk: the mmap stall shows here first. |
| `mem_avail_mib`, `mem_used_mib`, `page_cache_mib` | `/proc/meminfo` | 1 s | Available, not free, is what matters: under about 1 GB the kernel starts swapping or killing. |
| `swap_used_mib`, `zram_orig_mib`, `zram_compr_mib`, `swapin_pages_s` | meminfo, `/sys/block/zram0/mm_stat`, `/proc/vmstat` `pswpin` | 1 s | zram use and pages coming back from it. |
| `disk_read_mbs`, `disk_write_mbs` | `/sys/block/nvme*/stat` sectors | 1 s | Real NVMe reads (zram not counted). A steady 100 MB/s or more during generation means weights are read back from disk. |
| `psi_mem_some`, `psi_mem_full` | `/proc/pressure/memory` total deltas | 1 s | Share of the second that some or all tasks waited for memory, system-wide. |
| `llama_psi_*` (cpu, mem, io) | `cpu/memory/io.pressure` of llama-server's cgroup (`/proc/PID/cgroup`) | 1 s | The same for llama-server only. Servers started by `ctx-test.sh` and `bench.sh` get their own systemd scope for this. |
| per request: `pp_tps`, `tg_tps`, `prompt_n`, `gen_n`, `ctx_tokens`, `draft_ok/draft_n`, `slot_reuse` | `print_timing`, `stop processing`, `selected slot` lines | each request | Speed per request, context size, draft acceptance, and whether the prompt cache was reused (`LCP`) or the prompt processed from scratch (`LRU`). |

Not measured: CPU memory bandwidth (AMD's data fabric counters need root
and `perf` setup); generation speed with experts in RAM is the indirect
measure. The system-wide io pressure (`/proc/pressure/io`) is left out on
purpose: Ghostty's io_uring threads wait in `io_cqring_wait`, which the
kernel counts as io waiting, so it reads about 80% with no disk reads at
all, the same trap as iowait. Use the llama-server cgroup's io pressure
and `disk_read_mbs`.

`llm-diag` (`modules/nix/local-llm.nix`) shows what a normal user cannot
see, because llama-server runs as user `llama`. It runs with `sudo` and no
password, and takes only fixed actions:

- `sudo llm-diag proc PID`: I/O counters, memory, and the kernel stack of
  every thread (also works on kworkers).
- `sudo llm-diag perf PID SECONDS`: where the process spends CPU time.
- `sudo llm-diag fincore`: how much of each model file is in the page cache.
- `sudo llm-diag amdgpu`: GPU memory allocations per process (raw GEM
  objects, cut at 20 KB per GPU).
- `sudo llm-diag vram`: VRAM per process and GPU, and for each llama-server
  the total from its fdinfo. ROCm (KFD) allocations are not GEM objects,
  so only the fdinfo line shows the model's VRAM; use it to check
  `vram_mib`.
- `sudo llm-diag dropcaches`: empty the page cache, so a benchmark starts
  cold.

To test server flags with real agent tasks without touching llama-swap,
start `llama-server` by hand on port 5899 and point one run at it:
`CLAUDE_LOCAL_URL=http://127.0.0.1:5899 claude-local-task ...`, or
`suite.sh` with that variable set (`night.sh` does this). `llama_args.py
MODEL --port 5899 -- FLAG VALUE ...` prints the deployed command with
overrides.

The llama-swap journal has the most useful numbers:

- `print_timing` lines: `prompt eval time` (prompt tokens per second) and
  `eval time` (generation tokens per second) for each request, and
  `draft acceptance` when speculative decoding is on.
- `selected slot by LCP similarity` means the prompt cache was reused;
  `selected slot by LRU` with a large prompt means it was processed again
  from scratch.
- `stop processing: n_tokens = N` is the context size of each request. Use
  it to choose `contextSize`.
- Layer placement is not logged by default. Start `llama-server` by hand
  with `-lv 4` and look for `common_params_fit_impl` lines: free VRAM, the
  margin target, and `n_layer` (how many layers went to the GPU).

## Common mistakes

Each of these happened at least once while tuning this setup.

| Mistake | What happens | How to avoid it |
|---------|--------------|-----------------|
| Trusting the exit code of an eval run | Every run exited 0, including the wrong answers. | Check each answer against the expected one in [Evaluation](#evaluation), and apply T1 patches in a clone. |
| Blaming the model for a wrong answer | Both 27B models swapped the hosts in T3; the cause was the chat template. | Before you drop a model, read the agent transcript and check what the tools returned and in which order. |
| Reading iowait or system io pressure as disk load | Up to 40% iowait, and `/proc/pressure/io` about 80% "full", with no disk reads: Ghostty's io_uring threads count as waiting for io. | Check `disk_read_mbs` and the llama-server cgroup's io pressure (`llama_psi_io_*`), as `monitor.py` does. |
| Reading `gpu_busy_percent` once per second | The value is instantaneous: the iGPU read 0, 94, 0 within one second at rest. | Average several reads per sample (`monitor.py` takes 10 per second). |
| Reading `ps -o %cpu` as current CPU use | It is the average since the process started, so a long-loaded server shows a low, flat number. | Use deltas of `/proc/PID/stat` (`llama_cpu_pct`). |
| Judging a slow agent by tokens per second | A session with normal speed (45 to 60 tokens/s) still took minutes per step because the model wrote about 15k thinking tokens in one turn. | Look at the tokens generated per request and the time split in `summary.py`, and at `avg tok` in `report.sh`. |
| Reading low GPU busy as wasted GPU | About 20% busy is the GPU waiting for the layers in RAM. | Compare generation and prompt speed in the journal; only fitting more layers in VRAM helps. |
| Benchmarking while llama-swap serves a model, or during an eval | Both compete for VRAM and GPU; numbers are wrong or the server fails to load. | `curl .../unload` first, and run one test at a time. |
| Changing two variables in one comparison without saying so | You cannot tell which one changed the result. | Change one setting per run. If you must combine (for example, context and reasoning effort), say which one affects quality and which only speed. |
| Judging speculative decoding on one prompt type | MTP and ngram look like 5x on file rewrites and do nothing on new text. | Run both P1 and P2, and check `draft acceptance` in the journal during a real agent run. |
| Looking only at generation speed | MTP raised generation but nearly halved prompt speed, which matters for 22k-token agent prompts. | Record prompt tokens/s too (`pp_tps` in `bench.jsonl`). |
| Parsing journal numbers with a quick `awk` | A wrong field index reported "0 of 0" draft tokens accepted when there were hundreds. | Print the matching lines first, then sum them. |
| `contextSize` and `contextWindows` out of sync | Claude Code compacts too late and requests fail, or too early and wastes context. | Change both in the same commit, for the model and every alias. |
| New template or file not known to git | The flake ignores it and the build fails or uses the old one. | `git add -N <file>` before `just check`. |
| Fetching `/props` without warning | It loads the model, which takes VRAM and about a minute. | Do it only when the GPU is free, and say so first. |
| Assuming llama.cpp logs layer placement | The default log level shows no `offloaded` or `fit` lines. | Start `llama-server` with `-lv 4` (see [Monitoring](#monitoring)). |
| Grepping the llama-swap YAML for a flag value | Long values wrap to the next line, so a grep shows an empty argument. | Use `grep -A1`, or read the config with a YAML-aware tool. |
| Letting a local agent edit the real repository | An early `git worktree` setup let the agent write outside its copy. | `claude-local-task` now uses a shared clone inside a bubblewrap sandbox; keep it that way and check `git status` after runs. |
| Trusting a one-minute benchmark for a backend change | `bench.sh` showed ROCm 3.8 times faster on prompts, but in 40-minute agent runs it stalled every time (mmap, see [Long agent runs on ROCm](#long-agent-runs-on-rocm-mmap-stalls-the-gpu)). | Before switching backend or load mode, run at least one real agent task to its end, watching disk reads (`vmstat` `bi`) and the speed of each request. |
| Passing `-ot` (for example `-ot per_layer_token_embd=CPU` for Qwen4's n-gram table) and expecting `--fit` to place layers | llama.cpp prints `tensor_buft_overrides already set by user` and turns `--fit` off: every layer goes to the GPU and VRAM overflows, so the first Qwen4 benchmark was wrong. | With `-ot`, place layers yourself: `--fit off -ngl 99 --n-cpu-moe N`, and measure peak VRAM on a 25k-token prompt. |
| Running ROCm with VRAM nearly full | Vulkan spills to system RAM; ROCm fails instead (`CUBLAS_STATUS_INTERNAL_ERROR`), and because the RX 9070 also drove the monitor then, sway got `Not enough memory for command submission`, a GPU reset and a black screen (8 December 2026). VRAM also grows about 0.8 GB while a large prompt is processed. | Keep at least 1.5 GB free at peak: run `ctx-test.sh` (25k-token prompt, 1 s samples) before deploying a new placement. Long unattended runs go under `monitor.py`, whose watchdog unloads the model under 300 MiB free. |
| Worrying that a deploy breaks a running eval | `just deploy` restarts llama-swap only when its config changes. | Deploying unrelated changes during an eval is safe; a change to `local-llm` models is not. |

Harmless messages you can ignore: `[claude-code:unrecognized_model]` from
`claude-local` (Claude Code does not know the local model name), `radv is
not a conformant Vulkan implementation`, and `model has unused tensor
blk.64.nextn...` (the MTP layer, used only with `--spec-type draft-mtp`).

## Agent and eval lessons

- The RX 9070 serves the local models and the monitor is on the iGPU. With the ROCm backend, a model that fills its VRAM does not spill to RAM: llama-server crashes. Keep at least 1.5 GB of VRAM free at peak, measured with `docs/local-llm/eval/ctx-test.sh` (25k-token prompt), before deploying a new model or placement. llama-server's `-ot` disables `--fit`, so with `-ot` the placement (`--n-cpu-moe`) is manual. On ROCm, weights mapped from the file (`--load-mode mmap`) make long agent runs stall forever (amdgpu SVM keeps re-reading evicted pages); the module sets `--load-mode none` for ROCm, which holds the weights in RAM (about 21 GB with the prompt cache full) and leaves no room for an agent command that evaluates this flake: keep the desktop's zram swap, and a one-minute `bench.sh` does not show it: test backend or load-mode changes with a real 40-minute agent run.
- Local LLM measurements: run tests under `docs/local-llm/eval/monitor.py`, which keeps results in `~/.local/share/local-llm-eval/results` (not `~/.cache`) and never overwrites a run. Three readings lie on this desktop: system iowait and `/proc/pressure/io` (Ghostty's io_uring waits count as io, about 80% with no disk reads; use the llama-server cgroup's pressure and NVMe sector counts), a single read of `gpu_busy_percent` (instantaneous, jumps 0 to 94 within a second; average several), and `ps -o %cpu` (lifetime average; use `/proc/PID/stat` deltas). ROCm VRAM is invisible in `amdgpu_gem_info`; `sudo llm-diag vram` reads it from fdinfo. Find the RX 9070 by PCI ID `0x7550`, not by card number.
- Running `claude-local`, `claude-local-task` or the eval scripts from inside a Claude Code session inherits its `CLAUDE*` variables: `CLAUDE_EFFORT` changes the effort sent, `CLAUDE_CODE_CHILD_SESSION` turns transcripts off. Strip them (`env -u ...`, as `overnight.sh` does) for any measurement. `claude-local -p` in a folder that `~/.claude-local/.claude.json` does not trust (every `claude-local-task` copy) skips the global rules that an interactive session loads; trust covers only the exact path. See [Context used by claude-local](#context-used-by-claude-local).
- An eval pass rate is not a result until the failures behind it have a cause. Read a sample of failed runs (`stream.jsonl`, patch, grader detail) before comparing arms: the cause can be the grader, not the model.
- A second `--settings` on `claude-local` (as the eval arms' `-x --settings '{"outputStyle":...}'`) replaces its own settings file instead of merging: the run starts in `default` permission mode without the allow list, and `-p` refuses most Bash. Check `permissionMode` in the `init` event of `stream.jsonl` (`docs/local-llm/eval/failure-signals.py` counts the refusals).
- Calibrate a `facts` grader with correct answers in every language and format the model may use: the agent answers in English unless the project's output style asks for Spanish, and wraps key words in `**bold**` or backticks. Regrade stored runs after a fix instead of rerunning them.
- Auto mode refuses `sudo llm-diag rm-model` and edits to `~/.claude-local/.claude.json` even when a handoff authorizes them: hand the user the exact `! command` for deletions, and test trust or settings in a scratch `CLAUDE_LOCAL_CONFIG_DIR` instead of the real config.
- Docker on the desktop is rootless: a container cannot reach the host's `127.0.0.1`, and auto mode refuses a listener on `0.0.0.0` (it would expose the model to the LAN). Pass host services through a Unix socket in a bind-mounted folder, as `docs/local-llm/eval/harbor/bridge.sh` does. Harbor's Claude Code agent defaults to `bypassPermissions` and has no `--tools`: use `harbor/run.sh`, and check `permissionMode` in the `init` event.

## Overnight runs

`eval/overnight.sh` runs a queue of tests with no Claude session between
them, for a night or a weekend, and leaves a mechanical report for the
next session to analyse. Built on 2026-12-12; the first queue (S0 to S9)
is in `eval/overnight-steps/`.

Launch (a new night copies the steps into its `queue/`):

```bash
n=~/.local/share/local-llm-eval/overnight/$(date +%Y%m%d)
mkdir -p "$n" && ln -sfn "$n" ~/.local/share/local-llm-eval/overnight/current
systemctl --user start llm-overnight
```

The `llm-overnight` user service (`localLlm.overnight.enable`, desktop)
runs the night that `current` points to, restarts it if it crashes and,
with linger on, starts it again after a reboot: the queue resumes from the
first unfinished step and a half-done step from its first missing run. It
removes `current` when the queue is finished.

- **Look:** `cat ~/.local/share/local-llm-eval/overnight/current/status.txt`
  (rewritten every minute: step, run, VRAM, RAM, disk, last results).
  `journalctl --user -u llm-overnight`, `overnight.log` and `steps/*.log`
  in the night folder for detail.
- **Pause:** `touch <night>/PAUSE` lets the current run finish, unloads
  the model and waits; `touch <night>/PAUSE-NOW` stops the current run
  (it is repeated later). `rm` the file to resume.
- **Stop:** `systemctl --user stop llm-overnight` (the next start
  resumes). **Add steps:** drop a file in `<night>/queue/` while it runs;
  it is read between steps. The format is in
  `eval/overnight-steps/00-README.md`.
- **Read:** `<night>/REPORT.md`, regenerated after every step and on
  demand with `eval/overnight-report.py <night>`: step status, each arm's
  passes (Wilson interval), median time and tokens (bootstrap interval),
  paired per-task differences, the decision rules and their verdicts, the
  control arm over time and the S0 tables.
- **Try it first:** `DRY_RUN=1 eval/overnight.sh /tmp/x` prints every run
  of the queue without starting anything; a test night with a
  `no-control` file and one short step in its `queue/` checks the real
  path in a few minutes.

How it measures (the design of the first night): every comparison runs on
its own llama-server on port 5899, restarted at each arm switch so no arm
inherits another's prompt cache; arms alternate order every repetition
(AB, BA); every request goes through `eval/log-proxy.py`, which keeps the
full request and every streamed chunk with its time in `<night>/proxy/`
(the thinking text Claude Code omits from its own transcript, and stalls
as gaps between chunks); every run has a 60-minute limit; the control arm
(deployed Qwen4, fixed tasks) runs at the start, every 8 hours and at the
end; `claude-update.timer` and `nix-optimise.timer` are stopped meanwhile;
the night folder is copied to the thinkpad every hour. Context variants
use test config folders (`CLAUDE_LOCAL_CONFIG_DIR`) and
`claude-local-task -e CLAUDE_LOCAL_TRUST_RUN=1` (see
[Context used by claude-local](#context-used-by-claude-local)).

Tasks for lector-humedad (the user's ESP32 project) live outside this repo
in `~/.local/share/local-llm-eval/lector`, pinned to commit `78e8ee6`
(the next commit adds the slow session's own reasoning, which a model
read in a test). Their graders were calibrated: a reference answer passes,
an empty or wrong one fails, a run that reads the real checkout
(`forbid_read`) fails, and a pilot with Qwen4 passed all three with
verdicts checked by reading the answers.

## Harbor (replacing the homegrown harness)

Since December 14, 2026 tasks move to [Harbor](https://github.com/harbor-framework/harbor)
(the Terminal-Bench runner), one at a time, after the 20261212 night
showed the homegrown harness measured its own bugs (a second `--settings`
dropped the permission mode; the `drv` grader failed correct patches).
Files in `eval/harbor/`; tasks, jobs and proxy logs in
`~/.local/share/local-llm-eval/harbor/`. Harbor runs through
`uvx --from harbor==0.28.0`, nothing installed.

- `env.nix`: the tools on the container's PATH, including the same Claude
  Code as `claude-local`. Build it once (and after a flake update):
  `nix build --impure -f docs/local-llm/eval/harbor/env.nix -o ~/.local/share/local-llm-eval/harbor/env`.
- `mktask.sh ID...` turns an exec `drv` task into a Harbor task. The
  container mounts the host's `/nix` read-only and uses the host's nix
  daemon (`NIX_REMOTE=daemon`), so evaluation shares the host store.
  Docker here is rootless: container root is the host user. The workspace
  is a new git repository with one commit holding the base tree. The old
  harness cloned the whole repository, so the reference commit was in the
  agent's history (`git log --all`) and the real checkout was readable.
- `bridge.sh [TARGET]`: rootless Docker cannot reach the host's
  `127.0.0.1`, and listening on other interfaces would expose the model to
  the LAN. Containers reach the model through a Unix socket in
  `harbor/sock/` instead (container `127.0.0.1:5890`, then `log-proxy.py`,
  then llama-swap), and every request is kept in `harbor/proxy/`.
- `run.sh JOB -p TASK [harbor options]`: the base arm. It reads the
  settings file, tool list, model and context limits from the deployed
  `claude-local` wrapper and passes `permission_mode` explicitly (Harbor's
  default is `bypassPermissions`). `local_claude.py` adds the `--tools`
  flag that Harbor's agent lacks.
- `night.sh [REPS] [TASK...]`: an on-demand night. It rebuilds the env,
  ports the tasks (default: every exec `drv` task), skips any task whose
  oracle is not 1 or whose nop is not 0, then runs the base arm REPS times
  (default 3) through the bridge. Log in `harbor/nights/<date>/night.log`.
  Launch it detached, so closing the terminal does not stop it:
  `systemd-run --user -u llm-harbor-night -E PATH="$PATH" docs/local-llm/eval/harbor/night.sh`.
- Validate every task before it counts: `-a oracle` (applies the real
  commit) must score 1, `-a nop` must score 0, and two edited copies of
  the oracle, one equivalent and one wrong, must score 1 and 0.
- After every run, check `permissionMode` and `tools` in the `init` event
  of `agent/claude-code.txt` and the first request in the proxy log.
  Harbor counts API and harness errors as exceptions, apart from rewards.

First results (December 14, 2026, `c-29aaf4a`): oracle 1, nop 0,
equivalent variant 1, wrong variant 0; one base-arm run with Qwen4 passed
(home output equivalent, 46 turns, 7.3 minutes). It also showed that the
daily `claude-local` allow list denies what the briefs ask for: 9 Bash
calls were refused in `-p`, among them `nix-instantiate --parse` and
`git -C /app diff` (the `git diff:*` rule does not match `git -C`), and
`just check` is not on the list at all.

## Privileges

`sudo nixos-rebuild` and `sudo dmidecode` need no password
(`modules/core/users.nix`), and neither does `sudo llm-diag` (rule in
`modules/nix/local-llm.nix`, see [Monitoring](#monitoring)). `dmidecode -t memory` shows RAM speed and part
numbers. Add other commands one rule at a time, for a specific command,
rather than giving passwordless sudo for everything: Claude sessions,
including the local model's, run as this user.

## Pending

- **Finish the 27B baseline on the private tasks**, and give it a second run
  per public task, if a closer comparison is ever needed. Qwen4 already
  wins on both quality and speed.
- **Use the VRAM the desktop freed.** Since December 12, 2026 the monitor
  is on the iGPU and the RX 9070 serves only the models. Test 200k with
  `--n-cpu-moe 32` (fallback 128k with 28) with `night.sh`, and check
  whether the VRAM growth of long ROCm runs (HIP legacy pool,
  `GGML_HIP_NO_VMM`) still matters: `summary.py` reports it in MiB per
  minute.
- **Test KV cache precision on Qwen4.** `q8_0/q4_0` or `q4_0/q4_0` (the
  per-model `cacheTypeK`/`cacheTypeV` options) would leave room for fewer
  expert layers in RAM or a larger context; measure quality with the eval
  suite, not only speed.
