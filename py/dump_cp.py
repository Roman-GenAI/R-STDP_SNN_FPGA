import os
import sys
import numpy as np
import cartpole as cp
from agent import DEFAULT, int_params

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "sim", "cp_vec.txt")
    p = int_params(DEFAULT)
    rng = np.random.default_rng(7)
    e = cp.CartPoleFx(1)
    e.reg[0, cp.KBTH], e.reg[0, cp.KBX], e.reg[0, cp.KBV], e.reg[0, cp.KR] = p["B_TH"], p["B_X"], p["B_V"], p["K_R"]
    n = 0
    with open(out, "w", newline="\n") as f:
        for ep in range(60):
            u = rng.integers(0, 1 << 20, 4)
            e.init(u[None, :])
            s = e.state()[0]
            f.write(f"I {u[0]} {u[1]} {u[2]} {u[3]} {s[0]} {s[1]} {s[2]} {s[3]}\n")
            extra = 0
            for k in range(400):
                th, thd = s[2] / 2 ** 20, s[3] / 2 ** 20
                a = int(th + 0.2 * thd > 0) if rng.random() < 0.85 else int(rng.integers(2))
                if ep % 10 == 9:
                    a = int(rng.integers(2))
                e.step([a])
                s = e.state()[0]
                fl = int(e.failed()[0])
                f.write(f"S {a} {s[0]} {s[1]} {s[2]} {s[3]} {e.reg[0, cp.R]} {fl}\n")
                n += 1
                if fl:
                    extra += 1
                    if extra > (30 if ep % 10 == 9 else 3):
                        break
    print(out, n, "steps")


if __name__ == "__main__":
    main()
