#!/usr/bin/env python3
"""Extracts per-run signals that help explain why an eval run failed.

    failure-signals.py NIGHT_DIR        writes NIGHT_DIR/signals.csv
    failure-signals.py NIGHT_DIR --sum  also prints pass rates by signal

Reads every row of NIGHT_DIR/data/results.csv and that run's folder
(stream.jsonl, agent.json, changes.patch, report.md). Signals:

  perm_denied     tool calls Claude Code refused (needed approval in -p)
  denied          the first few refused commands, shortened
  tool_errors     tool results flagged as errors
  tool_calls      tool calls made
  max_same_call   most times one identical tool call was repeated
  compactions     automatic context compactions
  stop            agent.json stop reason ("" when the run was cut)
  patch_bytes     size of changes.patch
  says_blocked    the report says the environment blocked it
"""
import collections
import csv
import json
import os
import re
import sys

night = sys.argv[1]
BLOCKED = re.compile(
    r"requires approval|not allowed|permission|blocked|sandbox|cannot run|could not run|no access",
    re.I,
)


def scan(run):
    s = dict(perm_denied=0, denied=[], tool_errors=0, tool_calls=0, max_same_call=0, compactions=0)
    same = collections.Counter()
    path = os.path.join(run, "stream.jsonl")
    if not os.path.exists(path):
        return s
    with open(path) as f:
        for line in f:
            # Most lines are thinking-token ticks; skip them without parsing.
            if '"thinking_tokens"' in line:
                continue
            try:
                e = json.loads(line).get("event", {})
            except ValueError:
                continue
            t, sub = e.get("type"), e.get("subtype")
            if t == "system" and sub == "permission_denied":
                s["perm_denied"] += 1
                if len(s["denied"]) < 3:
                    m = re.search(r"approval: (.{0,60})", e.get("message", ""))
                    s["denied"].append(m.group(1) if m else e.get("tool_name", "?"))
            elif t == "system" and sub == "compact_boundary":
                s["compactions"] += 1
            elif t == "assistant":
                for c in e.get("message", {}).get("content", []) or []:
                    if c.get("type") == "tool_use":
                        s["tool_calls"] += 1
                        same[json.dumps([c.get("name"), c.get("input")], sort_keys=True)] += 1
            elif t == "user":
                content = e.get("message", {}).get("content", [])
                if isinstance(content, list):
                    s["tool_errors"] += sum(1 for c in content if c.get("type") == "tool_result" and c.get("is_error"))
    s["max_same_call"] = max(same.values(), default=0)
    return s


def main():
    rows = list(csv.DictReader(open(os.path.join(night, "data", "results.csv"))))
    out = []
    for r in rows:
        run = r["run_dir"]
        s = scan(run) if run and os.path.isdir(run) else scan("/nonexistent")
        try:
            stop = json.load(open(os.path.join(run, "agent.json"))).get("stop_reason") or ""
        except (OSError, ValueError):
            stop = ""
        patch = os.path.join(run, "changes.patch")
        report = os.path.join(run, "report.md")
        text = open(report, errors="replace").read() if os.path.exists(report) else ""
        out.append(
            dict(
                label=r["label"], model=r["model"], task=r["task"], rep=r["rep"], pass_=r["pass"],
                detail=r["detail"][:120], seconds=r["seconds"], turns=r["turns"],
                stop=stop, patch_bytes=os.path.getsize(patch) if os.path.exists(patch) else -1,
                says_blocked=int(bool(BLOCKED.search(text))),
                denied=" | ".join(s.pop("denied")), **s, run_dir=run,
            )
        )
    dst = os.path.join(night, "signals.csv")
    with open(dst, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(out[0]))
        w.writeheader()
        w.writerows(out)
    print(f"{len(out)} runs -> {dst}")
    if "--sum" not in sys.argv:
        return

    def rate(sel):
        n = len(sel)
        p = sum(1 for x in sel if x["pass_"] == "true")
        return f"{p}/{n} ({100 * p // n}%)" if n else "-"

    print("\nby label: runs, share with perm_denied>0, pass with / without")
    for lab in sorted({x["label"] for x in out}):
        sel = [x for x in out if x["label"] == lab]
        d = [x for x in sel if x["perm_denied"] > 0]
        nd = [x for x in sel if x["perm_denied"] == 0]
        print(f"  {lab:42} {len(sel):4}  denied in {len(d):3}  pass {rate(d):14} / {rate(nd)}")
    for k, test in [
        ("compactions>0", lambda x: x["compactions"] > 0),
        ("max_same_call>2", lambda x: x["max_same_call"] > 2),
        ("tool_errors>3", lambda x: x["tool_errors"] > 3),
        ("says_blocked", lambda x: x["says_blocked"] == 1),
        ("no stop reason (cut)", lambda x: x["stop"] == ""),
    ]:
        a = [x for x in out if test(x)]
        b = [x for x in out if not test(x)]
        print(f"{k:22} runs {len(a):4}  pass {rate(a):14} / otherwise {rate(b)}")


main()
