#!/usr/bin/env bash
# Summarizes results.csv written by suite.sh: pass rate per model and label,
# with a 95% Wilson interval, and per task. With few runs the interval is
# wide; two configurations whose intervals overlap are not shown to differ.
#
#   docs/local-llm/eval/report.sh [CSV] [LABEL_FILTER_REGEX]
set -euo pipefail
. "$(dirname "$0")/lib.sh"
CSV=${1:-$CACHE/results.csv}
F=${2:-.}
python3 -I - "$CSV" "$F" << 'EOF'
import csv, math, re, sys
from collections import defaultdict

rows = [r for r in csv.DictReader(open(sys.argv[1])) if re.search(sys.argv[2], r["label"])]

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
    by_cfg[(r["model"], r["label"])].append(r)
    by_task[(r["model"], r["label"], r["task"])].append(r)

print(f"{'model':<20} {'label':<20} {'pass':>7} {'rate':>5} {'95% CI':>13} {'avg s':>7} {'avg tok':>8}")
for (m, l), rs in sorted(by_cfg.items()):
    k, n, lo, hi, s, t = summary(rs)
    print(f"{m:<20} {l:<20} {k:>3}/{n:<3} {k/n:>5.0%} {lo:>6.0%}-{hi:<6.0%} {s:>7.0f} {t:>8.0f}")
print()
print(f"{'model':<20} {'label':<20} {'task':<24} {'pass':>7} {'avg s':>7}  last detail")
for (m, l, t), rs in sorted(by_task.items()):
    k, n, _, _, s, _ = summary(rs)
    print(f"{m:<20} {l:<20} {t:<24} {k:>3}/{n:<3} {s:>7.0f}  {rs[-1]['detail'][:60]}")
EOF
