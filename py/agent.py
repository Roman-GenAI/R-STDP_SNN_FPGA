import numpy as np
from fx import *
from net import Net
import cartpole as cp

NOISE_STD = 147.80

DEFAULT = dict(
    K=16, NP=16, LANES=16, DT=1,
    a_plus=1.0, a_minus=1.0, tau_plus=20, tau_minus=20, tau_c=80, tau_da=10,
    eta=9, upd_log2=1, w_max=12.0,
    win=40, w0=6.0, w_lat=-2.0,
    i_in=40.0, enc_r=(2.4, 2.0, 0.21, 2.0),
    sd_in=2.0, sd_out=3.0, bias_in=0.0, bias_out=0.0,
    nrn_in=(0.1, 0.2, -65.0, 2.0), nrn_out=(0.02, 0.2, -65.0, 8.0),
    b_th=0.2, b_x=0.03, b_v=0.0, k_r=32.0, r_fail=-1.0,
    max_steps=500, seed=1,
)


def int_params(c):
    K, NP, L = c["K"], c["NP"], c["LANES"]
    nin = 4 * K
    nact = nin + 2 * NP
    n = ((nact + L - 1) // L) * L
    p = dict(K=K, NP=NP, LANES=L, N=n, NIN=nin, DT_SHIFT=c["DT"], WIN=c["win"], MAX_STEPS=c["max_steps"])
    p["A_PLUS"] = to_fx(c["a_plus"], E_FRAC)
    p["A_MINUS"] = to_fx(c["a_minus"], E_FRAC)
    p["TAU_PLUS"] = c["tau_plus"]
    p["TAU_MINUS"] = c["tau_minus"]
    p["TAU_C"] = c["tau_c"]
    p["TAU_DA"] = c["tau_da"]
    p["ETA_SHIFT"] = c["eta"]
    p["UPD_LOG2"] = c["upd_log2"]
    p["W_MAX"] = to_fx(c["w_max"], SW_FRAC)
    p["W0"] = to_fx(c["w0"], SW_FRAC)
    p["W_LAT"] = to_fx(c["w_lat"], SW_FRAC)
    p["I_IN"] = to_fx(c["i_in"], FRAC)
    p["EG"] = [to_fx((K - 1) / (2.0 * r), 16) for r in c["enc_r"]]
    p["G_IN"] = to_fx(c["sd_in"] / NOISE_STD, FRAC)
    p["G_OUT"] = to_fx(c["sd_out"] / NOISE_STD, FRAC)
    p["BIAS_IN"] = to_fx(c["bias_in"], FRAC)
    p["BIAS_OUT"] = to_fx(c["bias_out"], FRAC)
    p["P_IN"] = make_param(*c["nrn_in"])
    p["P_OUT"] = make_param(*c["nrn_out"])
    p["B_TH"], p["B_X"], p["B_V"], p["K_R"] = [to_fx(c[k], cp.CF) for k in ("b_th", "b_x", "b_v", "k_r")]
    p["R_FAIL"] = to_fx(c["r_fail"], DA_FRAC)
    p["SEED"] = c["seed"]
    return p


class Agent:
    def __init__(self, cfgs, trace=False):
        if isinstance(cfgs, dict):
            cfgs = [cfgs]
        ps = [int_params(c) for c in cfgs]
        p = ps[0]
        for q in ps[1:]:
            for k in ("K", "NP", "LANES", "N", "DT_SHIFT", "WIN", "A_PLUS", "A_MINUS", "TAU_PLUS", "TAU_MINUS",
                      "TAU_C", "TAU_DA", "ETA_SHIFT", "UPD_LOG2", "W_MAX", "P_IN", "P_OUT"):
                assert q[k] == p[k], k
        self.p = p
        B = len(ps)
        self.B = B
        col = lambda k: np.array([q[k] for q in ps], dtype=np.int64)
        n, nin, NP, K = p["N"], p["NIN"], p["NP"], p["K"]
        self.n, self.nin, self.np_, self.K = n, nin, NP, K
        self.net = Net(n, B, p["DT_SHIFT"], p["A_PLUS"], p["A_MINUS"], p["TAU_PLUS"], p["TAU_MINUS"], p["TAU_C"],
                       p["TAU_DA"], p["ETA_SHIFT"], p["W_MAX"], p["UPD_LOG2"], pre=(0, nin), post=(nin, nin + 2 * NP))
        for k in range(n):
            if k < nin:
                prm = p["P_IN"]
            else:
                prm = p["P_OUT"]
            v0 = -65 << FRAC
            self.net.set_neuron(k, prm, v0, -65 * prm[1])
        w0, wl = col("W0"), col("W_LAT")
        self.net.p[nin:nin + 2 * NP, 0:nin] = True
        self.net.w[:, nin:nin + 2 * NP, 0:nin] = w0[:, None, None]
        L = slice(nin, nin + NP)
        R = slice(nin + NP, nin + 2 * NP)
        self.net.w[:, L, R] = wl[:, None, None]
        self.net.w[:, R, L] = wl[:, None, None]
        self.L, self.R = L, R

        seeds = col("SEED")
        self.rng = np.stack([lcg_seeds(int(s), n) for s in seeds])
        self.drng = np.array([lcg_seeds(int(s) ^ 0x5A5A5A5A, 1)[0] for s in seeds], dtype=np.uint64)
        grp = np.where(np.arange(n) < nin, 0, np.where(np.arange(n) < nin + 2 * NP, 1, 2))
        gain = np.stack([col("G_IN"), col("G_OUT"), np.zeros(B, dtype=np.int64)], 1)
        bias = np.stack([col("BIAS_IN"), col("BIAS_OUT"), np.zeros(B, dtype=np.int64)], 1)
        self.gain = gain[:, grp]
        self.bias = bias[:, grp]
        self.eg = np.array([q["EG"] for q in ps], dtype=np.int64)
        self.i_in = col("I_IN")
        self.r_fail = col("R_FAIL")
        self.max_steps = col("MAX_STEPS")
        self.env = cp.CartPoleFx(B)
        self.env.reg[:, cp.KBTH] = col("B_TH")
        self.env.reg[:, cp.KBX] = col("B_X")
        self.env.reg[:, cp.KBV] = col("B_V")
        self.env.reg[:, cp.KR] = col("K_R")
        self.ep_len = np.zeros(B, dtype=np.int64)
        self.lengths = [[] for _ in range(B)]
        self.causes = [[] for _ in range(B)]
        self.r_pend = np.zeros(B, dtype=np.int64)
        self.trace = [] if trace else None
        self.reset_env(np.ones(B, dtype=bool))

    def reset_env(self, mask):
        u = np.zeros((self.B, 4), dtype=np.int64)
        for i in range(4):
            self.drng = np.where(mask, xs32(self.drng), self.drng)
            u[:, i] = (self.drng & np.uint64(0xFFFFF)).astype(np.int64)
        self.env.init(u, mask)
        self.ep_len[mask] = 0

    def encode(self):
        K = self.K
        s = self.env.state()
        pos = rshr(s * self.eg, cp.CF) + ((K - 1) << 15)
        pos = np.clip(pos, 0, (K - 1) << 16)
        ctr = (np.arange(K, dtype=np.int64) << 16)
        act = np.maximum(0, 65536 - np.abs(pos[:, :, None] - ctr[None, None, :]))
        enc = rshr(act * self.i_in[:, None, None], 16).reshape(self.B, 4 * K)
        full = np.zeros((self.B, self.n), dtype=np.int64)
        full[:, :4 * K] = enc
        return full

    def fill(self, enc):
        self.rng = xs32(self.rng)
        return sat(enc + self.bias + irwin(self.rng) * self.gain, W)

    def control_step(self):
        net = self.net
        enc = self.encode()
        cl = np.zeros(self.B, dtype=np.int64)
        cr = np.zeros(self.B, dtype=np.int64)
        for t in range(self.p["WIN"]):
            ext = self.fill(enc)
            if t == 0:
                net.add_da(self.r_pend)
            net.step(ext)
            cl += net.s[:, self.L].sum(1)
            cr += net.s[:, self.R].sum(1)
        self.drng = xs32(self.drng)
        tie = (self.drng & np.uint64(1)).astype(np.int64)
        act = np.where(cr > cl, 1, np.where(cl > cr, 0, tie))
        self.env.step(act)
        self.ep_len += 1
        fail = self.env.failed()
        trunc = (~fail) & (self.ep_len >= self.max_steps)
        r = sat(rshr(self.env.reg[:, cp.R], cp.CF - DA_FRAC), DAW)
        self.r_pend = np.where(fail, self.r_fail, r)
        if self.trace is not None:
            self.trace.append((cl[0], cr[0], act[0], *self.env.state()[0], self.r_pend[0], int(fail[0] or trunc[0])))
        end = fail | trunc
        fx = np.abs(self.env.reg[:, cp.X]) > cp.X_LIM_FX
        for b in np.nonzero(end)[0]:
            self.lengths[b].append(int(self.ep_len[b]))
            self.causes[b].append("x" if fx[b] else ("t" if fail[b] else "-"))
        if end.any():
            self.reset_env(end)
        return act

    def run(self, episodes=None, steps=None, log=None):
        k = 0
        while True:
            self.control_step()
            k += 1
            if steps is not None and k >= steps:
                break
            if episodes is not None and min(len(l) for l in self.lengths) >= episodes:
                break
            if log and k % log == 0:
                print(k, [len(l) for l in self.lengths][:4], [l[-1] if l else 0 for l in self.lengths][:4], flush=True)
        return self.lengths
