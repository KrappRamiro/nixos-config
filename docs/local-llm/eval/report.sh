#!/usr/bin/env bash
# Summarizes results.csv written by suite.sh: pass rate per model and label,
# time to result (avg s) and tokens generated (avg tok, which grows with
# thinking: compare it before blaming tokens per second),
# with a 95% Wilson interval, and per task. With few runs the interval is
# wide; two configurations whose intervals overlap are not shown to differ.
#
#   docs/local-llm/eval/report.sh [CSV] [LABEL_FILTER_REGEX]
#   BY=server docs/local-llm/eval/report.sh    group by the real server flags
#
# BY=server groups by the server column (an id of the llama-server flags,
# model and llama.cpp version, listed at the end from servers.jsonl) instead
# of the hand-written label. Rows from before December 12, 2026 have none.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
CSV=${1:-$DATA/results.csv}
F=${2:-.}
python3 -I - "$CSV" "$F" "${BY:-label}" "$(dirname "$CSV")/servers.jsonl" << 'EOF'
import csv, json, math, os, re, sys
from collections import defaultdict

rows = [r for r in csv.DictReader(open(sys.argv[1])) if re.search(sys.argv[2], r["label"])]
BY = sys.argv[3]
for r in rows:
    r[BY] = r.get(BY) or "-"

def wilson(k, n, z=1.96):
    if n == 0:
        return (0.0, 0.0)
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (max(0.0, c - h), min(1.0, c + h))

def num(x):
    try:
        return float(x)
    except ValueError:
        return None

def summary(rs):
    k = sum(r["pass"] == "true" for r in rs)
    n = len(rs)
    lo, hi = wilson(k, n)
    secs = [num(r["seconds"]) for r in rs if num(r["seconds"]) is not None]
    toks = [num(r["out_tokens"]) for r in rs if num(r["out_tokens"]) is not None]
    avg = lambda v: sum(v) / len(v) if v else 0
    return k, n, lo, hi, avg(secs), avg(toks)

by_cfg = defaultdict(list)
by_task = defaultdict(list)
for r in rows:
    by_cfg[(r["model"], r[BY])].append(r)
    by_task[(r["model"], r[BY], r["task"])].append(r)

print(f"{'model':<20} {BY:<20} {'pass':>7} {'rate':>5} {'95% CI':>13} {'avg s':>7} {'avg tok':>8}")
for (m, l), rs in sorted(by_cfg.items()):
    k, n, lo, hi, s, t = summary(rs)
    print(f"{m:<20} {l:<20} {k:>3}/{n:<3} {k/n:>5.0%} {lo:>6.0%}-{hi:<6.0%} {s:>7.0f} {t:>8.0f}")
print()
print(f"{'model':<20} {BY:<20} {'task':<24} {'pass':>7} {'avg s':>7} {'avg tok':>8}  last detail")
for (m, l, t), rs in sorted(by_task.items()):
    k, n, _, _, s, tok = summary(rs)
    print(f"{m:<20} {l:<20} {t:<24} {k:>3}/{n:<3} {s:>7.0f} {tok:>8.0f}  {rs[-1]['detail'][:60]}")
if BY == "server" and os.path.exists(sys.argv[4]):
    print()
    seen = {r["server"] for r in rows}
    for line in open(sys.argv[4]):
        sv = json.loads(line)
        if sv.get("id") in seen:
            print(f"{sv['id']}  {os.path.basename(sv.get('model') or '')}  ctx {sv.get('ctx_size')}  n-cpu-moe {sv.get('n_cpu_moe')}  {sv.get('device')}  llama.cpp {sv.get('version')}")
EOF
