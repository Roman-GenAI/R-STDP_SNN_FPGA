import json
import sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

src = sys.argv[1] if len(sys.argv) > 1 else "learn.json"
dst = sys.argv[2] if len(sys.argv) > 2 else "learn.png"

with open(src) as f:
    d = json.load(f)

fig, ax = plt.subplots(figsize=(11, 5))
for tag, runs in d["results"].items():
    for k, l in enumerate(runs):
        l = np.array(l, dtype=float)
        ax.plot(l, ".", ms=2, alpha=0.25, color=f"C{k}")
        if len(l) >= 100:
            ma = np.convolve(l, np.ones(100) / 100, mode="valid")
            ax.plot(np.arange(99, len(l)), ma, color=f"C{k}", lw=2, label=f"seed {k + 1}, MA-100")
ax.axhline(475, color="k", ls="--", lw=1, label="475 (CartPole-v1)")
ax.axhline(195, color="gray", ls=":", lw=1, label="195 (CartPole-v0)")
ax.set_xlabel("episode")
ax.set_ylabel("episode length, steps")
ax.set_ylim(0, 520)
ax.legend(loc="lower right")
fig.tight_layout()
fig.savefig(dst, dpi=110)
print(dst)
