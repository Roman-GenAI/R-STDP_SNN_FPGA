import sys
import csv
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

src = sys.argv[1] if len(sys.argv) > 1 else "sim/core_trace.csv"
dst = sys.argv[2] if len(sys.argv) > 2 else "sim/core_trace.png"

with open(src, newline="") as f:
    rows = list(csv.reader(f))

head, data = rows[0], rows[1:]
t = [float(r[0]) for r in data]
names = [h[:-3] for h in head[1::2]]

fig, axes = plt.subplots(len(names), 1, figsize=(12, 2.0 * len(names)), sharex=True)
for k, (ax, name) in enumerate(zip(axes, names)):
    fx = [float(r[1 + 2 * k]) for r in data]
    rl = [float(r[2 + 2 * k]) for r in data]
    ax.plot(t, rl, color="tab:gray", lw=1.2, label="float")
    ax.plot(t, fx, color="tab:red", lw=0.7, label="fixed (RTL)")
    ax.set_ylabel(name + ", mV")
    ax.set_ylim(-90, 40)
    ax.grid(alpha=0.3)
axes[0].legend(loc="upper right")
axes[-1].set_xlabel("t, ms")
fig.tight_layout()
fig.savefig(dst, dpi=110)
print(dst)
