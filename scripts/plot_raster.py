import sys
import csv
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

src = sys.argv[1] if len(sys.argv) > 1 else "sim/snn_raster.csv"
dst = sys.argv[2] if len(sys.argv) > 2 else "sim/snn_raster.png"
ne = int(sys.argv[3]) if len(sys.argv) > 3 else 204

with open(src, newline="") as f:
    rows = list(csv.DictReader(f))

t = [float(r["t"]) for r in rows]
n = [int(r["idx"]) for r in rows]
col = ["tab:blue" if k < ne else "tab:red" for k in n]

fig, ax = plt.subplots(figsize=(12, 5))
ax.scatter(t, n, s=2, c=col)
ax.set_xlabel("t, ms")
ax.set_ylabel("neuron")
fig.tight_layout()
fig.savefig(dst, dpi=110)
print(dst)
