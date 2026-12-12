#!/usr/bin/env python3
"""Summarize one or more monitor.py folders.

    summary.py DIR [DIR ...]            one comparison table, one column per folder
    summary.py -r DIR                   also one line per request

For each folder: where the wall time went (prompt processing, generation,
and the rest: tools, the client, idle), how many tokens the model
generated per request (long thinking shows here, not in tokens/s), which
llama-server ran (model, context, n-cpu-moe), the
median prompt and generation speed, peak VRAM and the smallest free VRAM,
how fast VRAM grows while a model stays loaded (MiB per minute: the HIP
legacy pool creep), RAM and swap, and what the hardware did while requests
ran. Each request's window comes from requests.csv (end time minus total
time); the samples inside the prompt phase and the generation phase are
averaged separately.

The "limit" line is a hint read from the numbers, not a measurement:
  disk       NVMe reads above 50 MB/s during generation (weights read back)
  RAM        llama-server cgroup memory pressure above 5%
  GPU        GPU busy above 85% during generation (everything on the GPU)
  CPU/RAM    llama-server above 300% CPU with the GPU mostly idle: the
             expert layers kept in RAM set the pace (normal with n-cpu-moe)
"""

import argparse
import csv
import json
import os
import re
import statistics
import sys


def num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def load(d):
    s = list(csv.DictReader(open(os.path.join(d, "samples.csv"))))
    rq = os.path.join(d, "requests.csv")
    r = list(csv.DictReader(open(rq))) if os.path.exists(rq) else []
    servers = []
    sv = os.path.join(d, "servers.jsonl")
    if os.path.exists(sv):
        servers = [json.loads(line) for line in open(sv) if line.strip()]
    meta = json.load(open(os.path.join(d, "meta.json"))) if os.path.exists(os.path.join(d, "meta.json")) else {}
    return meta, s, r, servers


def col(rows, c):
    return [v for v in (num(r.get(c)) for r in rows) if v is not None]


def mean(v):
    return round(statistics.mean(v), 1) if v else None


def med(v):
    return round(statistics.median(v), 1) if v else None


def pct(v, q):
    if not v:
        return None
    v = sorted(v)
    return v[min(len(v) - 1, int(q * len(v)))]


def window(samples, a, b):
    # Samples cover the second before their timestamp, so a sample belongs
    # to [a, b] when it ends inside it; keep at least the nearest one.
    w = [s for s in samples if a < num(s["ts"]) <= b + 1]
    return w


def phases(samples, req):
    end, start = num(req["end_ts"]), num(req["start_ts"])
    pms = num(req["prompt_ms"]) or 0
    if end is None or start is None:
        return [], []
    mid = start + pms / 1000
    return window(samples, start, mid), window(samples, mid, end)


def slope(samples):
    """VRAM growth in MiB/min while one llama-server stays loaded: least
    squares over the samples of each server pid, weighted by duration."""
    by = {}
    for s in samples:
        if s.get("llama_pid") and num(s["vram_mib"]) is not None:
            by.setdefault(s["llama_pid"], []).append((num(s["ts"]), num(s["vram_mib"])))
    best = None
    for pts in by.values():
        if len(pts) < 60:
            continue
        pts = pts[30:]  # skip the load
        n = len(pts)
        mx = sum(p[0] for p in pts) / n
        my = sum(p[1] for p in pts) / n
        sxx = sum((p[0] - mx) ** 2 for p in pts)
        if sxx == 0:
            continue
        k = sum((p[0] - mx) * (p[1] - my) for p in pts) / sxx * 60
        dur = pts[-1][0] - pts[0][0]
        if best is None or dur > best[1]:
            best = (round(k, 1), dur)
    return best[0] if best else None


def limit(gen):
    disk = mean(col(gen, "disk_read_mbs")) or 0
    mem = mean(col(gen, "llama_psi_mem_some")) or 0
    busy = mean(col(gen, "gpu_busy")) or 0
    cpu = mean(col(gen, "llama_cpu_pct")) or 0
    if not gen:
        return "no samples"
    if disk > 50:
        return "disk"
    if mem > 5:
        return "RAM"
    if busy > 85:
        return "GPU"
    if cpu > 300 and busy < 60:
        return "CPU/RAM"
    return "mixed"


def summarize(d, per_request):
    meta, s, r, servers = load(d)
    pp_s = [x for x in r if (num(x["prompt_n"]) or 0) >= 1000]
    prompt_rows, gen_rows = [], []
    lines = []
    for x in r:
        p, g = phases(s, x)
        prompt_rows += p
        if (num(x["gen_n"]) or 0) >= 50:
            gen_rows += g
        if per_request:
            lines.append([x["task"], x["slot_reuse"], x["ctx_tokens"], x["prompt_n"], x["pp_tps"], x["gen_n"], x["tg_tps"],
                          mean(col(p, "gpu_busy")), mean(col(g, "gpu_busy")), mean(col(g, "llama_cpu_pct")),
                          mean(col(g, "disk_read_mbs")), mean(col(g, "llama_psi_mem_some")), limit(g)])
    loaded = [x for x in s if x.get("llama_pid")]
    sv = servers[-1] if servers else {}
    ts = col(s, "ts")
    wall = (max(ts) - min(ts)) if len(ts) > 1 else 0
    pp_time = sum(col(r, "prompt_ms")) / 1000
    gen_time = sum(col(r, "gen_ms")) / 1000
    gen_n = col(r, "gen_n")
    dr = sum(num(x["draft_ok"]) or 0 for x in r)
    dn = sum(num(x["draft_n"]) or 0 for x in r)
    out = {
        "label": meta.get("label") or os.path.basename(d.rstrip("/")),
        "commit": meta.get("repo_commit"),
        "model": re.sub(r"(-0+1-of-\d+)?\.gguf$", "", os.path.basename(sv.get("model") or "")) or None,
        "ctx / n-cpu-moe": f"{sv.get('ctx_size')} / {sv.get('n_cpu_moe')}" if sv else None,
        "llama.cpp": sv.get("version"),
        "minutes sampled": round(len(s) * meta.get("interval_s", 1) / 60, 1),
        "requests": len(r),
        "generated tokens, total": int(sum(gen_n)) if gen_n else None,
        "gen tokens/request median": med(gen_n),
        "gen tokens/request p90": pct(gen_n, 0.9),
        "gen tokens/request max": max(gen_n, default=None),
        "wall time (s)": round(wall),
        "prompt processing (s)": round(pp_time),
        "generation (s)": round(gen_time),
        "idle or tools (s)": round(max(0, wall - pp_time - gen_time)),
        "share of wall generating": f"{gen_time / wall:.0%}" if wall else None,
        "prompt tok/s, median (>=1k tok)": med(col(pp_s, "pp_tps")),
        "gen tok/s, median": med(col([x for x in r if (num(x["gen_n"]) or 0) >= 50], "tg_tps")),
        "draft acceptance": round(dr / dn, 2) if dn else None,
        "largest context (tokens)": max(col(r, "ctx_tokens"), default=None),
        "peak VRAM (MiB)": max(col(s, "vram_mib"), default=None),
        "min free VRAM (MiB)": min(col(s, "vram_free_mib"), default=None),
        "VRAM growth (MiB/min)": slope(s),
        "min RAM available (MiB)": min(col(s, "mem_avail_mib"), default=None),
        "max swap used (MiB)": max(col(s, "swap_used_mib"), default=None),
        "max llama RSS (MiB)": max(col(loaded, "llama_rss_anon_mib"), default=None),
        "prompt: GPU busy %": mean(col(prompt_rows, "gpu_busy")),
        "prompt: llama CPU %": mean(col(prompt_rows, "llama_cpu_pct")),
        "gen: GPU busy %": mean(col(gen_rows, "gpu_busy")),
        "gen: VRAM ctrl busy %": mean(col(gen_rows, "gpu_mem_busy")),
        "gen: GPU power W": mean(col(gen_rows, "gpu_power_w")),
        "gen: llama CPU %": mean(col(gen_rows, "llama_cpu_pct")),
        "gen: disk read MB/s": mean(col(gen_rows, "disk_read_mbs")),
        "gen: llama mem PSI %": mean(col(gen_rows, "llama_psi_mem_some")),
        "gen: llama io PSI %": mean(col(gen_rows, "llama_psi_io_some")),
        "max CPU temp C": max(col(s, "cpu_temp_c"), default=None),
        "max GPU junction C": max(col(s, "temp_junction_c"), default=None),
        "watchdog events": sum("WATCHDOG" in line for line in open(os.path.join(d, "events.log"))) if os.path.exists(os.path.join(d, "events.log")) else 0,
        "limit (gen)": limit(gen_rows),
    }
    return out, lines


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("dirs", nargs="+")
    p.add_argument("-r", "--requests", action="store_true", help="also print one line per request")
    a = p.parse_args()
    res = [summarize(d, a.requests) for d in a.dirs]
    keys = list(res[0][0])
    w = max(len(k) for k in keys)
    cols = [[str(o.get(k) if o.get(k) is not None else "-") for k in keys] for o, _ in res]
    cw = [max(len(c) for c in cc) for cc in cols]
    for i, k in enumerate(keys):
        print(k.ljust(w), "  ".join(c[i].rjust(cw[j]) for j, c in enumerate(cols)))
    if a.requests:
        hdr = ["task", "reuse", "ctx", "pp_n", "pp_tps", "gen_n", "tg_tps", "pp_gpu%", "gen_gpu%", "gen_cpu%", "disk", "memPSI", "limit"]
        for d, (_, lines) in zip(a.dirs, res):
            print(f"\n{d}")
            rows = [hdr] + [[str(v if v is not None else "-") for v in x] for x in lines]
            ww = [max(len(r[i]) for r in rows) for i in range(len(hdr))]
            for r in rows:
                print("  ".join(v.rjust(ww[i]) for i, v in enumerate(r)))


if __name__ == "__main__":
    sys.exit(main())
