#!/usr/bin/env python3
"""Mechanical report of an overnight run: NIGHT_DIR/REPORT.md.

    docs/local-llm/eval/overnight-report.py NIGHT_DIR

Runs any time, also while the queue runs. For each arm (results.csv label):
passes with a Wilson 95% interval, median seconds and output tokens with a
bootstrap 95% interval of the median, and turns. For each comparison, the
paired difference per task (median of B minus median of A on the same
tasks) with a bootstrap interval, and the decision rule written before the
night, applied mechanically: meets, fails or inconclusive. The S0 benchmark
table and the step status come first. Detail stays in the linked files.
"""

import csv
import json
import math
import os
import random
import statistics
import sys
import time

NIGHT = sys.argv[1]
DATA = os.path.join(NIGHT, "data")
random.seed(1)


def wilson(k, n, z=1.96):
    if n == 0:
        return (0.0, 0.0, 0.0)
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (p, max(0.0, c - h), min(1.0, c + h))


def boot_median(xs, n=2000):
    if not xs:
        return (None, None, None)
    m = statistics.median(xs)
    if len(xs) < 3:
        return (m, None, None)
    bs = sorted(statistics.median(random.choices(xs, k=len(xs))) for _ in range(n))
    return (m, bs[int(0.025 * n)], bs[int(0.975 * n) - 1])


def num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


rows = []
path = os.path.join(DATA, "results.csv")
if os.path.exists(path):
    with open(path) as f:
        rows = list(csv.DictReader(f))

by = {}
for r in rows:
    by.setdefault(r["label"], []).append(r)


def task_kind(task):
    for base in (os.path.join(os.path.dirname(__file__), "tasks"), os.path.expanduser("~/.local/share/local-llm-eval/lector")):
        p = os.path.join(base, task, "task.json")
        if os.path.exists(p):
            return json.load(open(p)).get("kind", "?")
    return "?"


def arm_stats(rs):
    k = sum(r["pass"] == "true" for r in rs)
    p, lo, hi = wilson(k, len(rs))
    secs = [num(r["seconds"]) for r in rs if num(r["seconds"]) is not None]
    toks = [num(r["out_tokens"]) for r in rs if num(r["out_tokens"]) is not None]
    turns = [num(r["turns"]) for r in rs if num(r["turns"]) is not None]
    return {
        "n": len(rs), "k": k, "p": p, "lo": lo, "hi": hi,
        "sec": boot_median(secs), "tok": boot_median(toks),
        "turns": statistics.median(turns) if turns else None,
        "timeouts": sum(r["exit"] == "4" and (num(r["seconds"]) or 0) == 0 for r in rs),
    }


def fmt(m):
    v, lo, hi = m
    if v is None:
        return "-"
    if lo is None:
        return f"{v:.0f}"
    return f"{v:.0f} [{lo:.0f}, {hi:.0f}]"


def per_task_median(rs, field):
    t = {}
    for r in rs:
        v = num(r[field])
        if v is not None:
            t.setdefault(r["task"], []).append(v)
    return {k: statistics.median(v) for k, v in t.items()}


def paired(a, b, field):
    ma, mb = per_task_median(a, field), per_task_median(b, field)
    common = sorted(set(ma) & set(mb))
    diffs = [mb[t] - ma[t] for t in common]
    ratios = [mb[t] / ma[t] for t in common if ma[t] > 0]
    return len(common), boot_median(diffs), (statistics.median(ratios) if ratios else None)


out = []
w = out.append
w(f"# Overnight report: {os.path.basename(NIGHT.rstrip('/'))}\n")
w(f"Generated {time.strftime('%Y-%m-%d %H:%M')} by `docs/local-llm/eval/overnight-report.py`. "
  "Every number comes from the files in this folder: `data/results.csv` (one row per run, "
  "run folders in `data/runs/`), `monitor/` (one folder per server), `proxy/` (every request "
  "and streamed answer), `steps/*.log`, `servers/`.\n")

# Steps
w("## Steps\n")
qdir = os.path.join(NIGHT, "queue")
for f in sorted(os.listdir(qdir)) if os.path.isdir(qdir) else []:
    if not f.endswith(".sh"):
        continue
    n = f[:-3]
    st = os.path.join(NIGHT, "steps", n)
    if os.path.exists(st + ".done"):
        s = "done"
    elif os.path.exists(st + ".attempts"):
        s = f"failed {open(st + '.attempts').read().strip()} times"
    elif os.path.exists(st + ".log"):
        s = "running or interrupted"
    else:
        s = "not run yet"
    w(f"- `{n}`: {s}")
w("")
vf = os.path.join(NIGHT, "versions.txt")
if os.path.exists(vf):
    w("Versions (start and stop lines must show the same Claude Code):\n")
    w("```\n" + open(vf).read().strip() + "\n```\n")

# Arms
w("## Arms\n")
w("Pass rate with Wilson 95% interval; median seconds and output tokens per run with a bootstrap 95% interval.\n")
w("| arm | runs | pass | interval | median s | median out tokens | median turns |")
w("|---|---|---|---|---|---|---|")
stats = {}
for label in sorted(by):
    s = stats[label] = arm_stats(by[label])
    w(f"| {label} | {s['n']} | {s['k']} ({s['p']:.0%}) | {s['lo']:.0%} to {s['hi']:.0%} | {fmt(s['sec'])} | {fmt(s['tok'])} | {s['turns'] or '-'} |")
w("")


def find(suffix):
    for label in by:
        if label.endswith(suffix):
            return label
    return None


BASE = find("s2-effort-high")
# (B, A, rule)
COMPARE = [
    ("s1-context-rules", "s1-context-none", "info"),
    ("s1-context-mentor", "s1-context-none", "info"),
    ("s1-context-both", "s1-context-none", "info"),
    ("s1-context-fix", "s1-context-both", "info"),
    ("s1-context-fix-short", "s1-context-both", "info"),
    ("s2-effort-low-claude", "s2-effort-high", "faster"),
    ("s2-effort-low-server", "s2-effort-high", "faster"),
    ("s3-placement-long-placement", "s2-effort-high", "noloss"),
    ("s4-gpt-oss-base", "s2-effort-high", "haiku"),
    ("s5-think-budget-budget4k", "s2-effort-high", "faster"),
    ("s6-minicpm5-base", "s2-effort-high", "haiku"),
    ("s8-presence-presence1", "s2-effort-high", "faster"),
    ("s9-kv-quant-kvq", "s2-effort-high", "noloss"),
]
RULES = {
    "faster": "adopt if the pass intervals overlap with the base and the median time per task drops at least 25%; discard if passes fall with intervals that do not overlap.",
    "noloss": "adopt if it keeps the VRAM margin (ctx-test), does not trip the watchdog in the long run and loses no passes (intervals overlap).",
    "haiku": "a fast model if on research tasks it passes at least the base minus 15 points and is at least 2 times faster end to end; for execution only with a reviewer (S7) with at least 80% failure recall.",
    "info": "no rule: measures what each context source costs.",
}
w("## Comparisons and decision rules\n")
w("Rules written before the night:\n")
for k, v in RULES.items():
    w(f"- **{k}**: {v}")
w("")
w("Paired difference: per task, median of B minus median of A, over the tasks both ran; "
  "ratio is the median of B/A per task. Negative seconds mean B is faster.\n")
w("| B | A | tasks | B pass | A pass | Δ s per task | ratio s | Δ tokens per task | verdict |")
w("|---|---|---|---|---|---|---|---|---|")
for bs, as_, rule in COMPARE:
    b, a = find(bs), find(as_)
    if not b or not a:
        continue
    sb, sa = stats[b], stats[a]
    n, dsec, rsec = paired(by[a], by[b], "seconds")
    _, dtok, _ = paired(by[a], by[b], "out_tokens")
    overlap = not (sb["hi"] < sa["lo"] or sa["hi"] < sb["lo"])
    if rule == "faster":
        if not overlap and sb["p"] < sa["p"]:
            v = "fails (loses passes)"
        elif overlap and rsec is not None and rsec <= 0.75:
            v = "meets"
        elif overlap:
            v = "fails (not 25% faster)"
        else:
            v = "inconclusive"
    elif rule == "noloss":
        v = "meets on passes (check ctx-test and watchdog)" if overlap or sb["p"] >= sa["p"] else "fails (loses passes)"
    elif rule == "haiku":
        rb = [r for r in by[b] if task_kind(r["task"]) == "research"]
        ra = [r for r in by[a] if task_kind(r["task"]) == "research"]
        pb = arm_stats(rb)["p"] if rb else 0
        pa = arm_stats(ra)["p"] if ra else 0
        fast = rsec is not None and rsec <= 0.5
        v = ("meets for research" if pb >= pa - 0.15 and fast else "fails") + f" (research {pb:.0%} vs {pa:.0%}, ratio {rsec if rsec is None else round(rsec, 2)})"
    else:
        v = "-"
    w(f"| {b} | {a} | {n} | {sb['p']:.0%} | {sa['p']:.0%} | {fmt(dsec)} | {'-' if rsec is None else f'{rsec:.2f}'} | {fmt(dtok)} | {v} |")
w("")

# Control arm over time
ctl = sorted(l for l in by if l.startswith("control-"))
if ctl:
    w("## Control arm over the night\n")
    w("Same configuration and tasks at the start, every 8 hours and at the end. A drift here means comparisons between distant steps need care.\n")
    w("| control | runs | pass | median s | median tokens |")
    w("|---|---|---|---|---|")
    for l in ctl:
        s = stats[l]
        w(f"| {l} | {s['n']} | {s['k']} | {fmt(s['sec'])} | {fmt(s['tok'])} |")
    w("")

# S0
bench = []
for root, _, files in os.walk(os.path.join(DATA, "bench")):
    for f in files:
        if f == "bench.jsonl":
            bench += [json.loads(l) for l in open(os.path.join(root, f)) if l.strip()]
if bench:
    w("## S0 speed knobs (bench.sh, 5 repetitions)\n")
    w("Mean ± standard deviation. Rule: adopt a knob if it improves P3 (agent-sized prompt) by more than two standard deviations without making P2 worse.\n")
    w("| config | P1 tg/s | P2 tg/s | P3 pp/s | P3 tg/s |")
    w("|---|---|---|---|---|")
    g = {}
    for b in bench:
        g.setdefault(b["config"], {}).setdefault(b["prompt"], []).append(b)

    def ms(xs):
        xs = [x for x in xs if x is not None]
        if not xs:
            return "-"
        return f"{statistics.mean(xs):.0f} ± {statistics.stdev(xs):.0f}" if len(xs) > 1 else f"{xs[0]:.0f}"

    for c in sorted(g):
        d = g[c]
        w(f"| {c} | {ms([x['gen_tps'] for x in d.get('P1', [])])} | {ms([x['gen_tps'] for x in d.get('P2', [])])} | "
          f"{ms([x['pp_tps'] for x in d.get('P3', [])])} | {ms([x['gen_tps'] for x in d.get('P3', [])])} |")
    w("")
ctxf = os.path.join(NIGHT, "s0-ctx.txt")
if os.path.exists(ctxf):
    w("S0 placements (ctx-test.sh, exit 0 = margin holds):\n")
    w("```\n" + open(ctxf).read().strip() + "\n```\n")
    pe = os.path.join(NIGHT, "s0-placement.env")
    if os.path.exists(pe):
        w("Chosen: `" + open(pe).read().strip().replace("\n", " ") + "`\n")

ov = os.path.join(NIGHT, "overnight.log")
if os.path.exists(ov):
    events = [l for l in open(ov) if any(k in l for k in ("failed", "did not", "unhealthy", "VRAM still", "watchdog", "PAUSE"))]
    w("## Events\n")
    w("```\n" + ("".join(events[-40:]).strip() or "none") + "\n```")

open(os.path.join(NIGHT, "REPORT.md"), "w").write("\n".join(out) + "\n")
print(os.path.join(NIGHT, "REPORT.md"))
