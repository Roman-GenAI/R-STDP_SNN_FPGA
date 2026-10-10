import numpy as np
from fx import *


def neuron_step(dt_shift, v, u, i, a, b, c, d):
    p02 = rshr(v * K02, FRAC + K02_FRAC - 18)
    sq = rshr(p02 * p02, 2 * 18 - FRAC)
    lin = 5 * v + C140 - u + i
    w = rshr(b * v - (u << PFRAC), PFRAC + 1)
    du = rshr(a * w, PFRAC - 1 + dt_shift)
    vn = sat(v + rshr(sq + lin, dt_shift), W)
    un = sat(u + du, W)
    spike = vn >= V_PEAK
    vo = np.where(spike, c, vn)
    uo = np.where(spike, sat(un + d, W), un)
    return vo, uo, spike


class Net:
    def __init__(self, n, batch, dt_shift=1, a_plus=16384, a_minus=24576, tau_plus=20, tau_minus=20,
                 tau_c=1000, tau_da=200, eta_shift=11, w_max=4 << 16, upd_log2=4, pre=(0, 0), post=(0, 0)):
        self.n = n
        self.b = batch
        self.dt = dt_shift
        self.a_p = a_plus
        self.a_m = a_minus
        self.ul = upd_log2
        self.k_dx = decay_k(tau_plus, dt_shift, 0)
        self.k_dy = decay_k(tau_minus, dt_shift, 0)
        self.k_dc = decay_k(tau_c, dt_shift, upd_log2)
        self.k_dd = decay_k(tau_da, dt_shift, 0)
        self.dws = E_FRAC + DA_FRAC - upd_log2 - SW_FRAC + eta_shift
        self.w_max = w_max
        self.pre = slice(*pre)
        self.post = slice(*post)
        z = lambda: np.zeros((batch, n), dtype=np.int64)
        self.pa = np.zeros(n, dtype=np.int64)
        self.pb = np.zeros(n, dtype=np.int64)
        self.pc = np.zeros(n, dtype=np.int64)
        self.pd = np.zeros(n, dtype=np.int64)
        self.v, self.u, self.x, self.y, self.isyn = z(), z(), z(), z(), z()
        self.s = np.zeros((batch, n), dtype=bool)
        self.w = np.zeros((batch, n, n), dtype=np.int64)
        self.p = np.zeros((n, n), dtype=bool)
        npo = self.post.stop - self.post.start
        npr = self.pre.stop - self.pre.start
        self.c = np.zeros((batch, npo, npr), dtype=np.int64)
        self.da = np.zeros(batch, dtype=np.int64)
        self.pend = np.zeros(batch, dtype=np.int64)
        self.dsum = np.zeros(batch, dtype=np.int64)
        self.dwin = np.zeros(batch, dtype=np.int64)
        self.cnt = 0

    def set_neuron(self, j, prm, v0, u0):
        self.pa[j], self.pb[j], self.pc[j], self.pd[j] = prm
        self.v[:, j] = v0
        self.u[:, j] = u0

    def set_syn(self, pre, post, w, plastic):
        self.w[:, post, pre] = w
        self.p[post, pre] = plastic
        if plastic:
            assert self.pre.start <= pre < self.pre.stop and self.post.start <= post < self.post.stop
            self.c[:, post - self.post.start, pre - self.pre.start] = 0

    def add_da(self, val):
        self.pend = sat(self.pend + val, DAW)

    def step(self, ext):
        self.da = sat(tzshr(self.da * self.k_dd, DEC_FRAC) + self.pend, DAW)
        self.pend[:] = 0
        top = (1 << self.ul) - 1
        upd = self.ul == 0 or self.cnt == top
        if upd:
            self.dwin = sat(rshr(self.dsum + self.da, self.ul), DAW)
            self.dsum[:] = 0
        else:
            self.dsum = self.dsum + self.da
        self.cnt = (self.cnt + 1) & top

        cur = sat(self.isyn + ext, W)
        self.v, self.u, self.s = neuron_step(self.dt, self.v, self.u, cur, self.pa, self.pb, self.pc, self.pd)
        si = self.s.astype(np.int64)
        self.x = sat(tzshr(self.x * self.k_dx, DEC_FRAC) + si * self.a_p, EW)
        self.y = sat(tzshr(self.y * self.k_dy, DEC_FRAC) + si * self.a_m, EW)

        self.isyn = sat(np.matmul(self.w, si[:, :, None])[:, :, 0], W)

        pr, po = self.pre, self.post
        if pr.stop > pr.start:
            sp = si[:, pr]
            so = si[:, po]
            e = so[:, :, None] * self.x[:, None, pr] - sp[:, None, :] * self.y[:, po, None]
            pm = self.p[po, pr][None]
            wb = self.w[:, po, pr]
            if upd:
                wn = np.clip(wb + rshr(self.c * self.dwin[:, None, None], self.dws), 0, self.w_max)
                cn = sat(tzshr(self.c * self.k_dc, DEC_FRAC) + e, EW)
                self.w[:, po, pr] = np.where(pm, wn, wb)
            else:
                cn = sat(self.c + e, EW)
            self.c = np.where(pm, cn, 0)
