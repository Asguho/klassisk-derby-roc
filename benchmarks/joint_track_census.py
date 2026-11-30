"""Checkpointed job controller for the native Roc solvent joint-track kernel."""
import argparse
from collections import Counter
import fcntl
import gzip
import hashlib
import itertools
import json
import math
import os
from pathlib import Path
import resource
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks/joint-track"
BIN = ROOT / ".build/joint-track"
OLD = ROOT / "benchmarks/duels"
CARDS = Counter({1: 5, 12: 3, **{i: 1 for i in (6,7,8,9,10,11,15,16,17,18,19,20)}})


def save(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    data = json.dumps(obj, separators=(",", ":")).encode()
    if path.suffix == ".gz":
        data = gzip.compress(data, compresslevel=4, mtime=0)
    tmp.write_bytes(data)
    os.replace(tmp, path)


def load(path):
    with (gzip.open if path.suffix == ".gz" else open)(path, "rt") as stream:
        return json.load(stream)


def cells(packet, legacy=False):
    out = {}
    for row in packet["joint"]:
        event = dict(row["outcome"])
        if legacy and event.get("status") == "won" and event.get("gross_odds") is None:
            event["gross_odds"] = 0
        key = json.dumps(event, sort_keys=True, separators=(",", ":"))
        assert key not in out
        out[key] = int(row["mass"])
    return out


def paths(pair, prefix, out=OUT):
    name = "--".join(v.replace(" ", "_") for v in pair)
    if prefix:
        return out / "prefixes" / name / ("-".join(map(str, prefix)) + ".json.gz")
    return out / "roots" / (name + ".json.gz")


def native(pair, prefix, cfg):
    path = paths(pair, prefix, getattr(cfg,"out",OUT))
    if path.exists():
        cached = load(path)
        if cached["benchmark"]["binary_sha256"] != cfg.sha:
            raise RuntimeError("Different solver binary at checkpoint: " + str(path))
        return cached
    usage0 = resource.getrusage(resource.RUSAGE_CHILDREN)
    start = time.monotonic()
    def limits():
        n = cfg.memory * 1024**2
        resource.setrlimit(resource.RLIMIT_AS, (n, n))
    cmd = [str(getattr(cfg,"binary",BIN)), *pair, "20", str(cfg.width), *map(str, prefix)]
    try:
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              timeout=cfg.seconds, preexec_fn=limits)
        proc.check_returncode()
        p = json.loads(proc.stdout)
        if p.get("tail"):
            total = Counter(cells(p))
            for row in p["tail"]:
                total[json.dumps(row["outcome"], sort_keys=True, separators=(",",":"))] += int(row["mass"])
            p["joint"] = [{"outcome":json.loads(k),"mass":str(m)} for k,m in total.items()]
        p.pop("tail",None)
    except (subprocess.SubprocessError, ValueError) as error:
        p = {"status":"resource-error", "diagnostic":str(error), "order":pair,
             "prefix":prefix, "units":str(math.factorial(20-len(prefix))),
             "unresolved":str(math.factorial(20-len(prefix))), "joint":[]}
    p["benchmark"] = {"seconds":round(time.monotonic()-start, 4),
                      "cpu_seconds":round(sum(resource.getrusage(resource.RUSAGE_CHILDREN)[:2])-sum(usage0[:2]), 4),
                      "limit_seconds":cfg.seconds, "limit_mib":cfg.memory, "layer_cap":cfg.width,
                      "binary_sha256":cfg.sha}
    assert sum(cells(p).values()) + int(p["unresolved"]) == int(p["units"]) == math.factorial(20-len(prefix))
    save(path, p)
    return p


def resolve(pair, prefix, cfg):
    p = native(pair, prefix, cfg)
    if (not p.get("capped", False) and p["status"] != "resource-error") or len(prefix) >= cfg.depth:
        return p
    lower = Counter()
    for card, count in (CARDS-Counter(prefix)).items():
        child = resolve(pair, prefix+(card,), cfg)
        for k, m in cells(child).items():
            lower[k] += count*m
    for k, m in cells(p).items():
        lower[k] = max(lower[k], m)
    residual = int(p["units"]) - sum(lower.values())
    assert residual >= 0
    return {**p, "status":"bounded-conditional" if residual else "exact-conditional",
            "unresolved":str(residual), "partitioned":True,
            "joint":[{"outcome":json.loads(k),"mass":str(v)} for k,v in lower.items()]}


def order():
    horses = json.loads((ROOT / "data/horses.json").read_text())
    all_pairs = list(itertools.permutations((h["name"] for h in horses), 2))
    young = {h["name"] for h in horses if h["age"] == 2}
    first = [("Rusch","Rose Room"), ("Figaro","Aldebaran")]
    return list(dict.fromkeys(first + [p for p in all_pairs if set(p)<=young] + all_pairs))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--width", type=int, default=1200000)
    parser.add_argument("--seconds", type=int, default=150)
    parser.add_argument("--memory", type=int, default=2200)
    parser.add_argument("--depth", type=int, default=1)
    cfg = parser.parse_args()
    cfg.sha = hashlib.sha256(BIN.read_bytes()).hexdigest()
    OUT.mkdir(parents=True,exist_ok=True)
    lock = open(OUT/"worker.lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    os.sched_setaffinity(0, {max(os.sched_getaffinity(0))})
    os.nice(5)
    pairs = order()
    progress = []
    for i,pair in enumerate(pairs):
        path = OUT / "results" / paths(pair, ()).name
        if not path.exists():
            r = resolve(pair, (), cfg)
            old = OLD / ("-".join(pair)+"-joint600000.json")
            if old.exists():
                assert cells(r) == cells(load(old), legacy=True), pair
                r["validation"] = "all joint cells equal archived independent age-two oracle (archived null odds converted to confirmed zero)"
            save(path, r)
            print(i+1, len(pairs), *pair, r["status"], r["unresolved"], flush=True)
        else:
            r = load(path)
        assert r["benchmark"]["binary_sha256"] == cfg.sha
        progress.append({"order":pair,"status":r["status"],"unresolved":r["unresolved"],
                         "cells":len(r["joint"]), "root_seconds":r["benchmark"]["seconds"],
                         "root_peak":r.get("peak"),"root_arcs":r.get("arcs"),
                         "oracle_checked":"validation" in r})
        save(OUT / "progress.json", {"total_ordered_pairs":len(pairs),"completed":len(progress),
             "exact":sum(row["unresolved"]=="0" for row in progress),"records":progress})


if __name__ == "__main__":
    main()
