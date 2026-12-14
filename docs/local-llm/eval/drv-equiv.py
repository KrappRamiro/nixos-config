#!/usr/bin/env python3
"""Decides whether two derivations build the same thing in substance.

    drv-equiv.py EXPECTED_DRV GOT_DRV

The drv grader compares derivation paths, which differ for changes that do
nothing: a comment inside a shell script or config file written from a Nix
string, a string split over lines instead of one, or a reference to the store
copy of the whole flake ("${./file}" in a flake points into it, so any byte
changed anywhere in the repository changes it). This script walks both
closures from the roots, pairs input derivations by name, and compares them
after normalizing:

- store path hashes are masked; inputs are compared recursively instead;
- text is compared line by line, stripped, without empty lines and without
  lines that start with "#" (shell, TOML and sway comments; this also
  ignores Markdown headings);
- a reference into the flake source is compared by the file it names, read
  from both source trees, not by the tree's hash;
- other source paths are compared by their normalized contents.

Prints one JSON object: {"equiv": bool, "notes": [...], "why": "..."}.
"""
import json
import os
import re
import subprocess
import sys

sys.setrecursionlimit(20000)
STORE = "/nix/store/"
HASH = re.compile(r"/nix/store/[0-9a-z]{32}-")
FLAKE_REF = re.compile(r"/nix/store/([0-9a-z]{32}-source)(/[^\s\"'`;:,)}\]]*)?")


def show(drv):
    out = subprocess.run(
        ["nix", "derivation", "show", "-r", drv], capture_output=True, text=True, check=True
    ).stdout
    data = json.loads(out)
    return data.get("derivations", data)


def base(p):
    return p[len(STORE):] if p.startswith(STORE) else p


def name_of(key):
    return key.split("-", 1)[1] if "-" in key else key


def is_flake_src(key):
    return key.endswith("-source") and os.path.exists(STORE + key + "/flake.nix")


def norm_text(s):
    s = HASH.sub("/nix/store/H-", s)
    return [ln.strip() for ln in s.splitlines() if ln.strip() and not ln.strip().startswith("#")]


def read_norm(path):
    try:
        with open(path, "rb") as f:
            b = f.read()
    except OSError:
        return None
    try:
        return norm_text(b.decode())
    except UnicodeDecodeError:
        return b


def tree_eq(a, b):
    """Contents of two store paths, files or directories, after normalizing."""
    if os.path.isdir(a) != os.path.isdir(b):
        return False
    if not os.path.isdir(a):
        return read_norm(a) == read_norm(b)
    ea, eb = sorted(os.listdir(a)), sorted(os.listdir(b))
    return ea == eb and all(tree_eq(os.path.join(a, x), os.path.join(b, x)) for x in ea)


class Cmp:
    def __init__(self, da, db):
        self.da, self.db = da, db
        self.memo = {}
        self.notes = set()
        self.why = ""

    def fail(self, msg):
        if not self.why:
            self.why = msg
        return False

    def flake_refs_eq(self, sa, sb, where):
        # A "<hash>-source" path that is a flake, or that is not in the store
        # at all (Nix can print the flake's store path without copying it).
        def refs(s):
            return [
                (m.group(1), m.group(2) or "")
                for m in FLAKE_REF.finditer(s)
                if is_flake_src(m.group(1)) or not os.path.exists(STORE + m.group(1))
            ]

        ra, rb = refs(sa), refs(sb)
        if [p for _, p in ra] != [p for _, p in rb]:
            return self.fail(f"{where}: references to the flake source differ")
        for (ka, p), (kb, _) in zip(ra, rb):
            if ka == kb:
                continue
            if p and os.path.exists(STORE + ka) and os.path.exists(STORE + kb):
                if not tree_eq(STORE + ka + p, STORE + kb + p):
                    return self.fail(f"{where}: flake file {p} differs")
                self.notes.add("flake source path")
            else:
                # The whole tree (its real changes show up in other
                # derivations), or a tree that is not in the store to read.
                self.notes.add("flake source path, file not compared" if p else "flake source path")
        return True

    def str_eq(self, sa, sb, where):
        if sa == sb:
            return True
        if not self.flake_refs_eq(sa, sb, where):
            return False
        if HASH.sub("", sa) == HASH.sub("", sb):
            return True
        if norm_text(sa) == norm_text(sb):
            self.notes.add("comments or whitespace in text")
            return True
        return self.fail(f"{where} differs")

    def val_eq(self, a, b, where):
        if type(a) is not type(b):
            return self.fail(f"{where}: type differs")
        if isinstance(a, str):
            return self.str_eq(a, b, where)
        if isinstance(a, list):
            if len(a) != len(b):
                return self.fail(f"{where}: length differs")
            return all(self.val_eq(x, y, f"{where}[{i}]") for i, (x, y) in enumerate(zip(a, b)))
        if isinstance(a, dict):
            if sorted(a) != sorted(b):
                return self.fail(f"{where}: keys differ {sorted(set(a) ^ set(b))[:5]}")
            return all(self.val_eq(a[k], b[k], f"{where}.{k}") for k in a)
        return a == b or self.fail(f"{where} differs")

    def srcs_eq(self, sa, sb, where):
        sa, sb = set(sa) - set(sb), set(sb) - set(sa)
        if sorted(map(name_of, sa)) != sorted(map(name_of, sb)):
            return self.fail(f"{where}: source names differ")
        by = {}
        for k in sb:
            by.setdefault(name_of(k), []).append(k)
        for k in sa:
            cands = by[name_of(k)]
            if is_flake_src(k) and all(map(is_flake_src, cands)):
                cands.pop()
                self.notes.add("flake source path")
                continue
            hit = next((c for c in cands if tree_eq(STORE + k, STORE + c)), None)
            if hit is None:
                return self.fail(f"{where}: source {name_of(k)} differs")
            cands.remove(hit)
            self.notes.add("source contents equal after normalizing")
        return True

    def eq(self, a, b):
        if a == b:
            return True
        if (a, b) in self.memo:
            return self.memo[(a, b)]
        self.memo[(a, b)] = True  # cycles cannot happen; this only stops repeats
        x, y = self.da[a], self.db[b]
        w = name_of(a)
        ok = (
            self.val_eq(x.get("name"), y.get("name"), f"{w} name")
            and self.val_eq(sorted(x.get("outputs", {})), sorted(y.get("outputs", {})), f"{w} outputs")
            and self.val_eq(x.get("system"), y.get("system"), f"{w} system")
            and self.val_eq(x.get("builder"), y.get("builder"), f"{w} builder")
            and self.val_eq(x.get("args"), y.get("args"), f"{w} args")
            and self.val_eq(x.get("env"), y.get("env"), f"{w} env")
            and self.val_eq(x.get("structuredAttrs"), y.get("structuredAttrs"), f"{w} attrs")
            and self.srcs_eq(x["inputs"]["srcs"], y["inputs"]["srcs"], w)
            and self.inputs_eq(x["inputs"]["drvs"], y["inputs"]["drvs"], w)
        )
        self.memo[(a, b)] = ok
        return ok

    def inputs_eq(self, ia, ib, where):
        ka, kb = set(ia) - set(ib), set(ib) - set(ia)
        if sorted(map(name_of, ka)) != sorted(map(name_of, kb)):
            return self.fail(f"{where}: inputs differ {sorted(set(map(name_of, ka)) ^ set(map(name_of, kb)))[:5]}")
        by = {}
        for k in kb:
            by.setdefault(name_of(k), []).append(k)
        for k in sorted(ka):
            cands = by[name_of(k)]
            saved = self.why
            hit = None
            for c in cands:
                if ia[k]["outputs"] == ib[c]["outputs"] and self.eq(k, c):
                    hit = c
                    break
            if hit is None:
                return False
            self.why = saved
            cands.remove(hit)
        return True


def main():
    a, b = (base(os.path.realpath(p) if p.startswith(STORE) else p) for p in sys.argv[1:3])
    try:
        da, db = show(STORE + a), show(STORE + b)
    except subprocess.CalledProcessError as e:
        print(json.dumps({"equiv": False, "notes": [], "why": f"cannot read derivation: {e.stderr.strip()[:200]}"}))
        return
    c = Cmp(da, db)
    ok = c.eq(a, b)
    print(json.dumps({"equiv": ok, "notes": sorted(c.notes), "why": "" if ok else c.why}))


main()
