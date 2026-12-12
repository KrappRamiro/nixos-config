#!/usr/bin/env python3
"""Resource monitor for local LLM tests on the desktop.

Samples the RX 9070, the iGPU, CPU, RAM, swap, disk and pressure (PSI)
every second, records each request's speed from the llama-server log, and
notes every llama-server it sees (flags, model, llama.cpp version). Each
start writes a new folder and never touches an earlier one.

    monitor.py [-l LABEL] [-i SECONDS] [-w MIB] [--server-log FILE] [-- COMMAND ...]

`monitor.py --snapshot` prints the running llama-server (used by suite.sh).

With a COMMAND it runs it and stops when it ends (exit code passed on).
Without one it runs until SIGINT or SIGTERM (stop it by PID).

Output, in $EVAL_DATA/monitor/<YYYYmmdd-HHMMSS>[-LABEL]/ (or -o DIR, which
must not exist yet):
  meta.json      host, repository commit, GPUs, interval, command
  samples.csv    one row per interval (columns: see COLUMNS below)
  requests.csv   one row per finished request, from print_timing
  servers.jsonl  every llama-server seen: pid, flags, model, version
  events.log     watchdog actions and server changes

-w MIB (default 300, 0 = off) is the VRAM watchdog: when the RX 9070 has
less than MIB free for 5 seconds in a row, it unloads the model llama-swap
serves and kills any llama-server the current user started by hand.

Request timings come from `journalctl -u llama-swap`; with --server-log
they come from that file instead (a llama-server started by hand).
summary.py joins requests.csv with samples.csv.
"""

import argparse
import datetime
import glob
import hashlib
import json
import os
import pwd
import re
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.request

RX9070 = "0x7550"  # PCI device ID; card numbers change between boots
CLK = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
MIB = 1048576

COLUMNS = [
    "ts", "time",
    # RX 9070 (models)
    "gpu_busy", "gpu_mem_busy", "vram_mib", "vram_free_mib", "gtt_mib",
    "gpu_power_w", "sclk_mhz", "mclk_mhz", "temp_edge_c", "temp_junction_c", "temp_mem_c",
    # iGPU (desktop)
    "igpu_busy", "igpu_vram_mib", "igpu_gtt_mib",
    # CPU: cpu_pct 100 = every core busy; iowait is misleading here (see README)
    "cpu_pct", "iowait_pct", "cpu_mhz", "cpu_temp_c",
    # llama-server: cpu 100 = one thread, over this interval only
    "llama_pid", "llama_cpu_pct", "llama_rss_anon_mib", "llama_rss_file_mib", "llama_majflt_s",
    # memory
    "mem_avail_mib", "mem_used_mib", "page_cache_mib", "swap_used_mib",
    "zram_orig_mib", "zram_compr_mib", "swapin_pages_s",
    # disk (NVMe only, so zram traffic is not counted)
    "disk_read_mbs", "disk_write_mbs",
    # pressure stall, % of the interval that some or all tasks waited:
    # system-wide memory, and the llama-server cgroup for cpu, memory and io
    # (system io PSI is useless here: Ghostty's io_uring waits count as io)
    "psi_mem_some", "psi_mem_full",
    "llama_psi_cpu_some", "llama_psi_mem_some", "llama_psi_mem_full", "llama_psi_io_some", "llama_psi_io_full",
]

REQ_COLUMNS = [
    "end_ts", "start_ts", "task", "slot_reuse", "prompt_n", "prompt_ms", "pp_tps",
    "gen_n", "gen_ms", "tg_tps", "draft_ok", "draft_n", "ctx_tokens",
]


def read(path, default=None):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return default


def read_int(path, default=0):
    v = read(path)
    try:
        return int(v)
    except (TypeError, ValueError):
        return default


def find_gpus():
    """Return (dgpu_dir, igpu_dir): device folders of the RX 9070 and the iGPU."""
    dgpu = igpu = None
    for card in sorted(glob.glob("/sys/class/drm/card[0-9]*")):
        if "-" in os.path.basename(card):
            continue
        dev = os.path.join(card, "device")
        if read(os.path.join(dev, "vendor")) != "0x1002":
            continue
        if read(os.path.join(dev, "device")) == RX9070:
            dgpu = dev
        elif igpu is None:
            igpu = dev
    return dgpu, igpu


def hwmon(dev):
    h = glob.glob(os.path.join(dev, "hwmon", "hwmon*")) if dev else []
    return h[0] if h else None


def hwmon_by_name(name):
    for h in glob.glob("/sys/class/hwmon/hwmon*"):
        if read(os.path.join(h, "name")) == name:
            return h
    return None


def temps_by_label(h):
    out = {}
    for lab in glob.glob(os.path.join(h or "/nonexistent", "temp*_label")):
        out[read(lab)] = lab.replace("_label", "_input")
    return out


def dpm_current(path):
    for line in (read(path, "") or "").splitlines():
        if line.endswith("*"):
            m = re.search(r"(\d+)Mhz", line, re.I)
            return int(m.group(1)) if m else ""
    return ""


def cpu_times():
    f = open("/proc/stat").readline().split()[1:]
    v = [int(x) for x in f[:8]]
    return sum(v), v[3], v[4]  # total, idle, iowait


def psi_totals(cgroup=None):
    """Stall totals (microseconds) from /proc/pressure or a cgroup folder."""
    out = {}
    for res in ("cpu", "memory", "io"):
        path = f"{cgroup}/{res}.pressure" if cgroup else f"/proc/pressure/{res}"
        for line in (read(path, "") or "").splitlines():
            kind, *fields = line.split()
            out[f"{res}_{kind}"] = int(dict(x.split("=") for x in fields)["total"])
    return out


def meminfo():
    out = {}
    for line in open("/proc/meminfo"):
        k, v = line.split(":", 1)
        out[k] = int(v.split()[0])  # KiB
    return out


def vmstat():
    out = {}
    for line in open("/proc/vmstat"):
        k, v = line.split()
        out[k] = int(v)
    return out


def nvme_sectors():
    r = w = 0
    for blk in glob.glob("/sys/block/nvme*"):
        f = (read(os.path.join(blk, "stat"), "") or "").split()
        if len(f) > 6:
            r += int(f[2])
            w += int(f[6])
    return r, w


def cpu_mhz():
    v = [read_int(p) for p in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq")]
    return round(sum(v) / len(v) / 1000) if v else ""


def proc_cgroup(pid):
    for line in (read(f"/proc/{pid}/cgroup", "") or "").splitlines():
        if line.startswith("0::"):
            return "/sys/fs/cgroup" + line[3:]
    return None


class BusySampler(threading.Thread):
    """gpu_busy_percent is instantaneous and jumps (0, 94, 0 within a
    second on the iGPU), so read it every 100 ms and report the mean."""

    def __init__(self, paths):
        super().__init__(daemon=True)
        self.paths = paths
        self.lock = threading.Lock()
        self.sums = dict.fromkeys(paths, 0)
        self.n = 0

    def run(self):
        while True:
            vals = {k: read_int(p) for k, p in self.paths.items()}
            with self.lock:
                for k, v in vals.items():
                    self.sums[k] += v
                self.n += 1
            time.sleep(0.1)

    def take(self):
        with self.lock:
            out = {k: round(v / self.n) for k, v in self.sums.items()} if self.n else {}
            self.sums = dict.fromkeys(self.paths, 0)
            self.n = 0
        return out


def newest_llama():
    try:
        out = subprocess.run(["pgrep", "-n", "-x", "llama-server"], capture_output=True, text=True).stdout.strip()
        return int(out) if out else None
    except (OSError, ValueError):
        return None


def proc_stat(pid):
    """utime+stime ticks and major faults of a process."""
    s = read(f"/proc/{pid}/stat")
    if not s:
        return None
    f = s[s.rindex(")") + 2:].split()
    return int(f[11]) + int(f[12]), int(f[9])


def proc_rss(pid):
    anon = file_ = ""
    for line in (read(f"/proc/{pid}/status", "") or "").splitlines():
        if line.startswith("RssAnon:"):
            anon = int(line.split()[1]) // 1024
        elif line.startswith("RssFile:"):
            file_ = int(line.split()[1]) // 1024
    return anon, file_


def flag_value(args, *names):
    for i, a in enumerate(args):
        for n in names:
            if a == n and i + 1 < len(args):
                return args[i + 1]
            if a.startswith(n + "="):
                return a.split("=", 1)[1]
    return None


_versions = {}


def llama_version(binary):
    if binary not in _versions:
        try:
            out = subprocess.run([binary, "--version"], capture_output=True, text=True, timeout=30)
            m = re.search(r"version: (\S+) \(build (\d+), commit (\w+)\)", out.stdout + out.stderr)
            _versions[binary] = f"{m.group(1)} build {m.group(2)} {m.group(3)}" if m else None
        except (OSError, subprocess.TimeoutExpired):
            _versions[binary] = None
    return _versions[binary]


def server_info(pid):
    try:
        args = [a for a in open(f"/proc/{pid}/cmdline").read().split("\0") if a]
        user = pwd.getpwuid(os.stat(f"/proc/{pid}").st_uid).pw_name
    except (KeyError, OSError):
        return None
    if not args:
        return None
    clean = [a for a in args if not re.fullmatch(r"[0-9a-f]{32,}", a)]
    if "--api-key" in clean:
        i = clean.index("--api-key")
        clean[i + 1:i + 2] = ["<redacted>"]
    return {
        "pid": pid, "user": user, "binary": args[0],
        "version": llama_version(args[0]),
        "model": flag_value(args, "--model", "-m"),
        "ctx_size": flag_value(args, "--ctx-size", "-c"),
        "n_cpu_moe": flag_value(args, "--n-cpu-moe", "-ncmoe"),
        "device": flag_value(args, "--device", "-dev"),
        "load_mode": flag_value(args, "--load-mode", "-lm"),
        "port": flag_value(args, "--port"),
        "args": clean[1:],
    }


def git_state(repo):
    def g(*a):
        return subprocess.run(["git", "-C", repo, *a], capture_output=True, text=True).stdout.strip()
    commit = g("rev-parse", "--short", "HEAD")
    dirty = bool(g("status", "--porcelain", "--untracked-files=no"))
    return commit + ("-dirty" if dirty else "")


class Requests(threading.Thread):
    """Follows the llama-server log and writes one row per finished request."""

    PROMPT = re.compile(r"task (\d+) \|\s+prompt eval time =\s+([\d.]+) ms /\s+(\d+) tokens.*?([\d.]+) tokens per second")
    EVAL = re.compile(r"task (\d+) \|\s+eval time =\s+([\d.]+) ms /\s+(\d+) tokens.*?([\d.]+) tokens per second")
    TOTAL = re.compile(r"task (\d+) \|\s+total time =\s+([\d.]+) ms")
    DRAFT = re.compile(r"task (\d+) \| draft acceptance = [\d.]+ \(\s*(\d+) accepted /\s*(\d+) generated")
    STOP = re.compile(r"task (\d+) \| stop processing: n_tokens = (\d+)")
    SELECT = re.compile(r"selected slot by (\w+)")

    def __init__(self, path, server_log):
        super().__init__(daemon=True)
        self.out = open(path, "a", buffering=1)
        self.out.write(",".join(REQ_COLUMNS) + "\n")
        self.server_log = server_log
        self.cur = {}
        self.reuse = ""
        self.proc = None

    def lines(self):
        if self.server_log:
            cmd = ["tail", "-n", "0", "-F", self.server_log]
        else:
            cmd = ["journalctl", "-u", "llama-swap", "-f", "-n", "0", "-o", "short-unix", "--no-pager"]
        self.proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        for line in self.proc.stdout:
            ts = time.time()
            if not self.server_log:
                head = line.split(" ", 1)[0]
                try:
                    ts = float(head)
                except ValueError:
                    pass
            yield ts, line

    def run(self):
        for ts, line in self.lines():
            if m := self.SELECT.search(line):
                self.reuse = m.group(1)
            elif m := self.PROMPT.search(line):
                self.cur = {"task": m.group(1), "prompt_ms": m.group(2), "prompt_n": m.group(3), "pp_tps": m.group(4), "slot_reuse": self.reuse}
            elif m := self.EVAL.search(line):
                self.cur.update(gen_ms=m.group(2), gen_n=m.group(3), tg_tps=m.group(4))
            elif m := self.TOTAL.search(line):
                self.cur["total_ms"] = float(m.group(2))
            elif m := self.DRAFT.search(line):
                self.cur.update(draft_ok=m.group(2), draft_n=m.group(3))
            elif m := self.STOP.search(line):
                c = self.cur
                if c.get("task") == m.group(1):
                    c.update(end_ts=f"{ts:.3f}", start_ts=f"{ts - c.get('total_ms', 0) / 1000:.3f}", ctx_tokens=m.group(2))
                    self.out.write(",".join(str(c.get(k, "")) for k in REQ_COLUMNS) + "\n")
                self.cur = {}
                self.reuse = ""

    def stop(self):
        if self.proc:
            self.proc.terminate()


class Monitor:
    def __init__(self, a, outdir):
        self.a = a
        self.dir = outdir
        self.dgpu, self.igpu = find_gpus()
        if not self.dgpu:
            sys.exit("monitor: RX 9070 (PCI 0x7550) not found")
        self.dh, self.ih = hwmon(self.dgpu), hwmon(self.igpu)
        self.dtemps = temps_by_label(self.dh)
        self.ctemp = temps_by_label(hwmon_by_name("k10temp")).get("Tctl")
        self.vram_total = read_int(os.path.join(self.dgpu, "mem_info_vram_total")) // MIB
        self.samples = open(os.path.join(outdir, "samples.csv"), "a", buffering=1)
        self.samples.write(",".join(COLUMNS) + "\n")
        self.servers = open(os.path.join(outdir, "servers.jsonl"), "a", buffering=1)
        self.events = open(os.path.join(outdir, "events.log"), "a", buffering=1)
        busy = {"gpu_busy": f"{self.dgpu}/gpu_busy_percent", "gpu_mem_busy": f"{self.dgpu}/mem_busy_percent"}
        if self.igpu:
            busy["igpu_busy"] = f"{self.igpu}/gpu_busy_percent"
        self.busy = BusySampler(busy)
        self.busy.start()
        self.pid = None
        self.cgroup = None
        self.low = 0
        self.stopping = False

    def event(self, msg):
        line = f"{datetime.datetime.now().isoformat(timespec='seconds')} {msg}"
        self.events.write(line + "\n")
        print(f"monitor: {line}", file=sys.stderr)

    def watchdog(self, free):
        if not self.a.watchdog:
            return
        self.low = self.low + 1 if free < self.a.watchdog else 0
        if self.low * self.a.interval < 5:
            return
        self.low = 0
        self.event(f"WATCHDOG free VRAM {free} MiB < {self.a.watchdog}: unloading")
        try:
            key = read("/var/lib/llama-models/api-key", "")
            req = urllib.request.Request(f"http://127.0.0.1:{self.a.swap_port}/unload", headers={"Authorization": f"Bearer {key}"})
            urllib.request.urlopen(req, timeout=10).read()
        except OSError as e:
            self.event(f"WATCHDOG unload failed: {e}")
        me = os.getuid()
        for p in subprocess.run(["pgrep", "-x", "llama-server"], capture_output=True, text=True).stdout.split():
            try:
                if os.stat(f"/proc/{p}").st_uid == me:
                    os.kill(int(p), signal.SIGTERM)
                    self.event(f"WATCHDOG killed own llama-server {p}")
            except OSError:
                pass

    def run(self):
        iv = self.a.interval
        prev_t = time.monotonic()
        prev_cpu = cpu_times()
        prev_psi = psi_totals()
        prev_cg = None
        prev_vm = vmstat()
        prev_disk = nvme_sectors()
        prev_proc = None
        nxt = prev_t + iv
        while not self.stopping:
            time.sleep(max(0, nxt - time.monotonic()))
            nxt += iv
            now = time.monotonic()
            dt = now - prev_t
            prev_t = now
            r = {"ts": f"{time.time():.3f}", "time": datetime.datetime.now().strftime("%H:%M:%S")}

            d = self.dgpu
            r.update(self.busy.take())
            used = read_int(f"{d}/mem_info_vram_used") // MIB
            r["vram_mib"] = used
            r["vram_free_mib"] = self.vram_total - used
            r["gtt_mib"] = read_int(f"{d}/mem_info_gtt_used") // MIB
            r["gpu_power_w"] = read_int(f"{self.dh}/power1_average") // 1000000
            r["sclk_mhz"] = read_int(f"{self.dh}/freq1_input") // 1000000
            r["mclk_mhz"] = dpm_current(f"{d}/pp_dpm_mclk")
            for lab, col in (("edge", "temp_edge_c"), ("junction", "temp_junction_c"), ("mem", "temp_mem_c")):
                r[col] = read_int(self.dtemps[lab]) // 1000 if lab in self.dtemps else ""
            if self.igpu:
                r["igpu_vram_mib"] = read_int(f"{self.igpu}/mem_info_vram_used") // MIB
                r["igpu_gtt_mib"] = read_int(f"{self.igpu}/mem_info_gtt_used") // MIB

            cpu = cpu_times()
            tot = cpu[0] - prev_cpu[0]
            if tot > 0:
                r["cpu_pct"] = round(100 * (tot - (cpu[1] - prev_cpu[1]) - (cpu[2] - prev_cpu[2])) / tot, 1)
                r["iowait_pct"] = round(100 * (cpu[2] - prev_cpu[2]) / tot, 1)
            prev_cpu = cpu
            r["cpu_mhz"] = cpu_mhz()
            r["cpu_temp_c"] = round(read_int(self.ctemp) / 1000) if self.ctemp else ""

            pid = newest_llama()
            if pid != self.pid:
                self.pid = pid
                prev_proc = None
                self.cgroup = proc_cgroup(pid) if pid else None
                prev_cg = psi_totals(self.cgroup) if self.cgroup else None
                if pid:
                    info = server_info(pid)
                    if info:
                        info["ts"] = r["ts"]
                        self.servers.write(json.dumps(info) + "\n")
                        self.event(f"llama-server {pid} ({info['user']}): {os.path.basename(info['model'] or '?')} ctx {info['ctx_size']} n-cpu-moe {info['n_cpu_moe']}")
                else:
                    self.event("no llama-server running")
            if pid:
                ps = proc_stat(pid)
                r["llama_pid"] = pid
                if ps and prev_proc:
                    r["llama_cpu_pct"] = round(100 * (ps[0] - prev_proc[0]) / CLK / dt)
                    r["llama_majflt_s"] = round((ps[1] - prev_proc[1]) / dt)
                prev_proc = ps
                r["llama_rss_anon_mib"], r["llama_rss_file_mib"] = proc_rss(pid)

            mi = meminfo()
            r["mem_avail_mib"] = mi["MemAvailable"] // 1024
            r["mem_used_mib"] = (mi["MemTotal"] - mi["MemAvailable"]) // 1024
            r["page_cache_mib"] = mi.get("Cached", 0) // 1024
            r["swap_used_mib"] = (mi["SwapTotal"] - mi["SwapFree"]) // 1024
            zs = (read("/sys/block/zram0/mm_stat", "") or "").split()
            if len(zs) > 1:
                r["zram_orig_mib"], r["zram_compr_mib"] = int(zs[0]) // MIB, int(zs[1]) // MIB
            vm = vmstat()
            r["swapin_pages_s"] = round((vm.get("pswpin", 0) - prev_vm.get("pswpin", 0)) / dt)
            prev_vm = vm
            disk = nvme_sectors()
            r["disk_read_mbs"] = round((disk[0] - prev_disk[0]) * 512 / MIB / dt, 1)
            r["disk_write_mbs"] = round((disk[1] - prev_disk[1]) * 512 / MIB / dt, 1)
            prev_disk = disk

            psi = psi_totals()
            for key, col in (("memory_some", "psi_mem_some"), ("memory_full", "psi_mem_full")):
                if key in psi and key in prev_psi:
                    r[col] = round((psi[key] - prev_psi[key]) / (dt * 1e4), 1)
            prev_psi = psi
            if self.cgroup:
                cg = psi_totals(self.cgroup)
                for key in ("cpu_some", "memory_some", "memory_full", "io_some", "io_full"):
                    if prev_cg and key in cg and key in prev_cg:
                        r["llama_psi_" + key.replace("memory", "mem")] = round((cg[key] - prev_cg[key]) / (dt * 1e4), 1)
                prev_cg = cg

            self.samples.write(",".join(str(r.get(c, "")) for c in COLUMNS) + "\n")
            self.watchdog(r["vram_free_mib"])


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("-l", "--label", default="")
    p.add_argument("-o", "--out", help="output folder (must not exist)")
    p.add_argument("-i", "--interval", type=float, default=1.0)
    p.add_argument("-w", "--watchdog", type=int, default=300, help="free VRAM floor in MiB, 0 = off")
    p.add_argument("--swap-port", type=int, default=8091)
    p.add_argument("--server-log", help="follow this llama-server log instead of the llama-swap journal")
    p.add_argument("--snapshot", action="store_true", help="print the newest llama-server as one JSON line, with an id that hashes its flags, and exit")
    p.add_argument("command", nargs=argparse.REMAINDER)
    a = p.parse_args()
    if a.snapshot:
        pid = newest_llama()
        info = server_info(pid) if pid else None
        if info:
            args = list(info["args"])
            if "--port" in args:  # llama-swap picks a new port per load
                i = args.index("--port")
                del args[i:i + 2]
            info["id"] = hashlib.sha1(" ".join([info["binary"]] + args).encode()).hexdigest()[:8]
            print(json.dumps(info))
        return
    cmd = a.command[1:] if a.command[:1] == ["--"] else a.command

    data = os.environ.get("EVAL_DATA", os.path.expanduser("~/.local/share/local-llm-eval/results"))
    name = datetime.datetime.now().strftime("%Y%m%d-%H%M%S") + (f"-{a.label}" if a.label else "")
    outdir = a.out or os.path.join(data, "monitor", name)
    os.makedirs(outdir)  # fails if it exists: never overwrite a run
    repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

    m = Monitor(a, outdir)
    with open(os.path.join(outdir, "meta.json"), "w") as f:
        json.dump({
            "start": datetime.datetime.now().isoformat(timespec="seconds"),
            "label": a.label, "host": socket.gethostname(), "kernel": os.uname().release,
            "repo_commit": git_state(repo), "interval_s": a.interval, "watchdog_mib": a.watchdog,
            "dgpu": os.path.realpath(m.dgpu), "igpu": os.path.realpath(m.igpu) if m.igpu else None,
            "vram_total_mib": m.vram_total, "ram_total_mib": meminfo()["MemTotal"] // 1024,
            "server_log": a.server_log or "journal:llama-swap", "command": cmd,
        }, f, indent=1)
    print(f"monitor: writing {outdir}", file=sys.stderr)

    req = Requests(os.path.join(outdir, "requests.csv"), a.server_log)
    req.start()
    child = None

    def stop(*_):
        m.stopping = True
        if child and child.poll() is None:
            child.send_signal(signal.SIGTERM)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    if cmd:
        child = subprocess.Popen(cmd)

        def wait():
            child.wait()
            m.stopping = True
        threading.Thread(target=wait, daemon=True).start()
    m.run()
    time.sleep(1)  # let the last request lines arrive
    req.stop()
    m.event("stopped")
    sys.exit(child.returncode if child else 0)


if __name__ == "__main__":
    main()
