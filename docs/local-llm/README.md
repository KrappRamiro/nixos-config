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
  [Chat templates](#chat-templates)).
- `modules/home/cli/local-llm.nix`: `claude-local`, `claude-local-task`,
  `ask-local`, and the context window each model reports to Claude Code
  (`localLlm.contextWindows`).
- `modules/home/cli/local-llm/delegate-local-skill.md`: the model table that
  Claude sessions use to pick a model.
- `docs/local-llm/eval/`: the test tasks and the scripts described below.

## Hardware

| Part | Details |
|------|---------|
| GPU | AMD Radeon RX 9070 (Navi 48, RDNA4), 16 GB GDDR6, about 640 GB/s, power cap up to 245 W. sysfs: `/sys/class/drm/card1/device`. |
| iGPU | Radeon 610M in the CPU (Raphael), shown by Vulkan as a second device (`Vulkan1`). It shares system RAM, so it adds no memory bandwidth. |
| CPU | AMD Ryzen 5 7600X, 6 cores, 12 threads. llama.cpp uses 6 threads. |
| RAM | 2 x 16 GB DDR5-6000 CL30 (ADATA XPG, `AX5U6000C3016G`), dual channel, EXPO on: about 96 GB/s in theory, about 70 GB/s in practice. Already at full speed. |
| Board | Gigabyte B650 AORUS ELITE AX. |
| Disk | NVMe. Weights live in `/var/lib/llama-models` (about 17 GB per 27B Q4 model). |

The desktop session uses about 1.2 GB of VRAM, so llama.cpp sees about
15 GB free out of 16.3 GB.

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
| **Qwen4-35B-A3B UD-Q4_K_XL, 96k, MTP 2** (current default) | 26 of 28 | 77% to 98% | 427 s |
| Qwen3.8-27B Q4, 96k, effort medium, ngram | 8 of 15 | 30% to 75% | 593 s |

The intervals do not overlap, so Qwen4 is better on these tasks, not only
faster. The 27B timed out three times and twice returned a wrong host
list. On the private tasks (larger codebases, not in the repo) Qwen4
passed 2 of 6: most failures ran out of the 96k context (`exceed_context_size_error`,
or autocompact failing three times in a row), not wrong answers.

Speed with `bench.sh` (P1 rewrite, P2 new text, P3 about 20k-token agent
prompt; generation / prompt tokens per second):

| Configuration | P1 | P2 | P3 |
|---------------|----|----|----|
| Qwen4, Vulkan, 29 expert layers in RAM, `--no-host`, MTP 2 | 65 / 343 | 45 / 102 | 58 / 507 |
| Qwen4, ROCm, 29 in RAM, no MTP | 39 / 462 | 39 / 160 | 38 / 1718 |
| **Qwen4, ROCm, 29 in RAM, MTP 2** (current) | 68 / 984 | 45 / 153 | 57 / 1931 |
| Qwen3.8-27B, Vulkan, ngram | 81 / 556 | 9.5 / 83 | 8.6 / 577 |
| Qwen3.8-27B, ROCm, ngram (current) | 129 / 775 | 9.7 / 144 | 9.2 / 829 |

ROCm generates at the same speed and processes prompts 1.4 to 3.8 times
faster, which matters most for agent requests that start at about 22k
tokens. MTP draft acceptance on Qwen4 is about 75%.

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
| Qwen4: `--n-cpu-moe` (expert layers kept in RAM, of 41) | 22: VRAM full, crashes. 26: 15.2 GB idle, 16.0 GB on a 22k prompt. 29: 14.4 GB peak on a 25k prompt, about 52 tokens/s with MTP. | 29, with `--fit off -ngl 99`, because `-ot` disables `--fit` (see [Common mistakes](#common-mistakes)). |
| Qwen4: `--spec-type draft-mtp --spec-draft-n-max 2` | Generation 38 to 57 tokens/s on agent prompts, with no prompt-speed cost on ROCm | Applied. ngram-mod only helps rewrites (P1 110 tokens/s). |
| Qwen4: `--no-host` | On Vulkan, faster generation with experts in RAM. On ROCm it cuts prompt speed. | Used only on Vulkan. |
| Backend ROCm instead of Vulkan | Same generation, prompts 1.4 to 3.8 times faster | Applied (`backend = "rocm"`), with the VRAM margins above. |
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

> **Status:** the suite below replaced the earlier `run.sh` and three loose
> briefs. The graders were checked against known runs, but no full
> `suite.sh` run has finished yet. Results in
> [Models and measured results](#models-and-measured-results) come from the
> earlier, manual method (one run per task, graded by hand).

How it works, modeled on public benchmarks such as SWE-bench: many tasks,
each run several times, each graded by a script, results in one CSV.

- `docs/local-llm/eval/tasks/<id>/` holds one task: `brief.md` (what the
  agent gets) and `task.json` (`kind` exec or research, the `base` commit it
  starts from, the `grader` and its expected values). Tasks pin a commit,
  so later changes to the repository do not change them.
- Graders (`grade.sh`): `facts` (regexes the report must contain), `json`
  (the report ends with a JSON block compared exactly), `check` (the patch
  passes `just check`), `drv` (the patch produces exactly the same Nix
  derivations as the real commit), and `tests` (the real commit's tests,
  put on top of the patch, pass).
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
  grades each run and appends a row to `$EVAL_CACHE/results.csv`.
  `report.sh` prints the pass rate per model and label with a 95% Wilson
  interval, and per task. Three repetitions per task is the minimum to see
  variance; intervals that overlap mean no proven difference.

Hand-written tasks and their expected answers:

- `idle-minutes` (exec, `check`): add the `idleMinutes` option (default 30)
  to `modules/nix/local-llm.nix` and derive `globalTTL` from it.
- `deploy-host` (research, `facts`): `just deploy` reads `.machine-name`,
  and on a machine without `/etc/NIXOS` the `nixos-only` recipe stops it
  and points to `just home-switch`.
- `host-diff` (research, `json`): only on desktop, `alacritty`; only on
  thinkpad, `kanshi`, `steam` and `batteryAlarm`. This task catches the
  tool result order bug.

Run it in the background, with the monitor next to it (one task run takes
4 to 15 minutes on the 27B):

```bash
docs/local-llm/eval/suite.sh -m qwen3.8-27b -r 3 -l q4-96k-medium
OUT=~/.cache/local-llm-eval docs/local-llm/eval/monitor.sh &  # stop it by PID when done
docs/local-llm/eval/report.sh
```

Exit codes say nothing about correctness: every run in the tables above
exited 0, including the wrong ones. Only the grader's verdict counts.

The first request of each run processes the whole Claude Code prompt (about
22k tokens, about 55 seconds on the 27B). Later requests reuse the cached
prefix, so a run's time is mostly generation.

## Speed benchmark

For raw speed use `speed.sh MODEL.gguf [DEPTH] [llama-bench args]`: it runs
`llama-bench` with the server's layer placement, 5 repetitions, at an empty
context and at DEPTH tokens of context, and reports mean and standard
deviation. (Written, not yet run to completion.)

For speculative decoding, which `llama-bench` does not measure,
`docs/local-llm/eval/bench.sh` starts its own `llama-server` on port 5899
with the flags you give, sends two prompts, and records tokens per second
and draft acceptance. Unload the model llama-swap is serving first:

```bash
curl -s -H "Authorization: Bearer $(cat /var/lib/llama-models/api-key)" 127.0.0.1:8091/unload
docs/local-llm/eval/bench.sh /var/lib/llama-models/Qwen3.8-27B-UD-Q4_K_XL.gguf \
  hosts/desktop/qwen3.8-chat-template.jinja \
  "base=--ctx-size 98304" "ngram=--ctx-size 98304 --spec-type ngram-mod"
```

P1 measures output that repeats the context, the best case for speculative
decoding; P2 measures new text with thinking on, the common case for
agents. Report both. Do not run a benchmark while an evaluation runs: they
share the GPU and both results are wrong.

## Monitoring

`monitor.sh` samples these every 5 seconds. What each one tells you:

| Signal | Source | What it means here |
|--------|--------|--------------------|
| GPU busy % | `card1/device/gpu_busy_percent` | About 20% during 27B generation: the GPU waits for the layers in RAM. 60 to 85% during prompt processing. |
| VRAM used | `mem_info_vram_used` | Near 15.5 GB when a 27B model is loaded. Close to full is expected with `--fit`. |
| GPU power | `hwmon*/power1_average` | About 75 W during generation out of 245 W, another sign it waits. |
| llama-server CPU % | `ps -o %cpu` | About 460% (6 threads, spinning on memory). |
| iowait | `/proc/stat` | **Misleading here.** Ghostty threads wait in `io_cqring_wait` (io_uring), which the kernel counts as iowait. Check real disk reads with `vmstat` (`bi` column) and `/proc/pressure/io` per cgroup before blaming the disk. |
| RAM used | `free -m` | llama-server keeps the CPU layers in RAM through mmap. |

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
| Reading iowait as disk load | Up to 40% iowait with no disk reads, caused by Ghostty's io_uring threads. | Check `vmstat` `bi` and `/proc/pressure/io` per cgroup first. |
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
| Passing `-ot` (for example `-ot per_layer_token_embd=CPU` for Qwen4's n-gram table) and expecting `--fit` to place layers | llama.cpp prints `tensor_buft_overrides already set by user` and turns `--fit` off: every layer goes to the GPU and VRAM overflows, so the first Qwen4 benchmark was wrong. | With `-ot`, place layers yourself: `--fit off -ngl 99 --n-cpu-moe N`, and measure peak VRAM on a 25k-token prompt. |
| Running ROCm with VRAM nearly full | Vulkan spills to system RAM; ROCm fails instead (`CUBLAS_STATUS_INTERNAL_ERROR`), and because the RX 9070 also drives the monitor, sway got `Not enough memory for command submission`, a GPU reset and a black screen (8 December 2026). VRAM also grows about 0.8 GB while a large prompt is processed. | Keep at least 1.5 GB free at peak: sample `mem_info_vram_used` every second during a 25k-token prompt before deploying a new placement. Long unattended runs use a watchdog that unloads the model under 300 MiB free (`gpu-mem.log`). |
| Worrying that a deploy breaks a running eval | `just deploy` restarts llama-swap only when its config changes. | Deploying unrelated changes during an eval is safe; a change to `local-llm` models is not. |

Harmless messages you can ignore: `[claude-code:unrecognized_model]` from
`claude-local` (Claude Code does not know the local model name), `radv is
not a conformant Vulkan implementation`, and `model has unused tensor
blk.64.nextn...` (the MTP layer, used only with `--spec-type draft-mtp`).

## Privileges

`sudo nixos-rebuild` and `sudo dmidecode` need no password
(`modules/core/users.nix`). `dmidecode -t memory` shows RAM speed and part
numbers. Add other commands one rule at a time, for a specific command,
rather than giving passwordless sudo for everything: Claude sessions,
including the local model's, run as this user.

## Pending

- **More context for Qwen4.** Most of its private-task failures ran out of
  the 96k window. Try 128k: more KV cache, so it probably needs
  `--n-cpu-moe 31` to keep the 1.5 GB margin. Measure peak VRAM first, then
  rerun the private tasks. Raise `contextWindows` with it.
- **Finish the 27B baseline on the private tasks**, and give it a second run
  per public task, if a closer comparison is ever needed. Qwen4 already
  wins on both quality and speed.
- **Try models that fit entirely in VRAM.** With every layer on the GPU the
  27B could generate at about 25 to 30 tokens/s instead of 9. Candidates:
  - Qwen3.8-27B in a 3-bit unsloth "UD" quant (about 13 GB). Run the three
    tasks and compare with the Q4: the 3-bit Qwen3.6 lost one answer, but
    3.8 may hold up better.
  - Move the monitor to the motherboard's video output (the iGPU), which
    frees about 1.2 GB of the RX 9070's VRAM. Combined with a 3-bit quant
    it leaves room for a larger context.
  - Smaller dense or MoE models that fit with their KV cache, compared on
    the same tasks.
- **Test KV cache precision.** Compare `q8_0/q8_0` (current), `q8_0/q4_0`
  and `q4_0/q4_0` (K/V) on Qwen3.8-27B at 96k: speed with `bench.sh` (pass
  `--cache-type-k`/`--cache-type-v` as extra args; later flags override the
  base ones), and quality with the three tasks. The cache type is set for
  every model in `modules/nix/local-llm.nix`, so a per-model setting needs a
  module option first.
- After a quant change, rerun `bench.sh` at 96k and compare with the tables
  above.
