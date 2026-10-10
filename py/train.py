import argparse
import itertools
import json
import multiprocessing as mp
import time
import numpy as np
from agent import Agent, DEFAULT


def run_one(args):
    cfg, seeds, episodes, max_ctrl = args
    a = Agent([dict(cfg, seed=s) for s in seeds])
    k = 0
    while min(len(l) for l in a.lengths) < episodes and k < max_ctrl:
        a.control_step()
        k += 1
    return [(l[:episodes], c[:episodes]) for l, c in zip(a.lengths, a.causes)]


def summary(lengths, episodes):
    out = []
    for l in lengths:
        l = np.array(l, dtype=float)
        last = l[-50:].mean() if len(l) else 0.0
        ma = np.convolve(l, np.ones(100) / 100, mode="valid") if len(l) >= 100 else np.array([0.0])
        out.append((len(l), l.mean() if len(l) else 0.0, last, ma.max()))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--grid", default="{}")
    ap.add_argument("--set", default="{}")
    ap.add_argument("--seeds", type=int, default=4)
    ap.add_argument("--episodes", type=int, default=200)
    ap.add_argument("--max-ctrl", type=int, default=60000)
    ap.add_argument("--procs", type=int, default=22)
    ap.add_argument("--out", default="")
    a = ap.parse_args()
    base = dict(DEFAULT, **json.loads(a.set))
    grid = json.loads(a.grid)
    keys = list(grid)
    combos = list(itertools.product(*[grid[k] for k in keys])) or [()]
    jobs, tags = [], []
    for combo in combos:
        cfg = dict(base, **dict(zip(keys, combo)))
        for s in range(a.seeds):
            jobs.append((cfg, [s + 1], a.episodes, a.max_ctrl))
            tags.append(combo)
    t0 = time.time()
    with mp.Pool(a.procs) as pool:
        res = pool.map(run_one, jobs, chunksize=1)
    by = {}
    cz = {}
    for tag, r in zip(tags, res):
        by.setdefault(tag, []).extend([x[0] for x in r])
        cz.setdefault(tag, []).extend([x[1] for x in r])
    rows = []
    for combo in combos:
        s = summary(by[combo], a.episodes)
        eps = np.mean([x[0] for x in s])
        mean = np.mean([x[1] for x in s])
        last = np.mean([x[2] for x in s])
        ma = np.mean([x[3] for x in s])
        rows.append((last, combo, eps, mean, ma))
        tail = [c for cs in cz[combo] for c in cs[-50:]]
        fx = sum(c == "x" for c in tail) / max(1, len(tail))
        ok = sum(c == "-" for c in tail) / max(1, len(tail))
        print(f"{dict(zip(keys, combo))}  eps={eps:.0f} mean={mean:.1f} last50={last:.1f} "
              f"best_ma100={ma:.1f} x-fail={fx:.2f} full={ok:.2f} per-seed last50={[round(x[2]) for x in s]}", flush=True)
    print(f"time {time.time() - t0:.0f} s")
    if a.out:
        with open(a.out, "w") as f:
            json.dump({"base": base, "keys": keys, "results": {str(k): v for k, v in by.items()}}, f)


if __name__ == "__main__":
    main()
