import sys
import csv
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

src = sys.argv[1] if len(sys.argv) > 1 else "sim/rstdp.csv"
dst = sys.argv[2] if len(sys.argv) > 2 else "sim/rstdp.png"

with open(src, newline="") as f:
    rows = list(csv.DictReader(f))

t = [float(r["t"]) / 1000.0 for r in rows]
col = lambda k: [float(r[k]) for r in rows]

fig, ax = plt.subplots(3, 1, figsize=(12, 8), sharex=True)
ax[0].plot(t, col("w01"), label="w 0->1 (pre->post)")
ax[0].plot(t, col("w23"), label="w 2->3 (post->pre)")
ax[0].plot(t, col("w67"), label="w 6->7 (pre only)")
ax[0].set_ylabel("weight")
ax[0].legend(loc="center right")
ax[1].plot(t, col("c01"), label="c 0->1")
ax[1].plot(t, col("c23"), label="c 2->3")
ax[1].set_ylabel("eligibility")
ax[1].legend(loc="center right")
ax[2].plot(t, col("da"), color="tab:green")
ax[2].set_ylabel("dopamine")
ax[2].set_xlabel("t, s")
fig.tight_layout()
fig.savefig(dst, dpi=110)
print(dst)
