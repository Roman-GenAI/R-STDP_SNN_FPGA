import math
import numpy as np
from fx import rshr, sat, to_fx

CW = 27
CF = 20

GRAVITY = 9.8
M_CART = 1.0
M_POLE = 0.1
M_TOTAL = M_CART + M_POLE
HALF_LEN = 0.5
FORCE = 10.0
TAU = 0.02
X_LIM = 2.4
TH_LIM = 12 * 2 * math.pi / 360

OP_END, OP_MUL, OP_ADD, OP_SUB, OP_ABS, OP_DIV = range(6)

X, XD, TH, THD, FM, U0, U1, U2, U3, R = range(10)
T = list(range(10, 32))
ZERO, ONE, HALF, K6, K120, K24, KG, KPML, KL43, KTAU, KBTH, KBX, KBV, KR, K01, K005 = range(32, 48)

NREG = 64


def consts(b_th=0.0, b_x=0.0, b_v=0.0, k_r=0.0):
    c = [0, 1.0, 0.5, 1 / 6, 1 / 120, 1 / 24, GRAVITY, M_POLE * HALF_LEN / M_TOTAL, HALF_LEN * 4 / 3, TAU,
         b_th, b_x, b_v, k_r, 0.1, 0.05]
    return [to_fx(v, CF) for v in c]


F_MT = to_fx(FORCE / M_TOTAL, CF)
X_LIM_FX = to_fx(X_LIM, CF)
TH_LIM_FX = to_fx(TH_LIM, CF)


def _p(*ins):
    return list(ins)


PROG_STEP = _p(
    (OP_MUL, T[0], TH, TH),
    (OP_MUL, T[1], T[0], K120),
    (OP_SUB, T[1], K6, T[1]),
    (OP_MUL, T[1], T[0], T[1]),
    (OP_SUB, T[1], ONE, T[1]),
    (OP_MUL, T[2], TH, T[1]),
    (OP_MUL, T[3], T[0], K24),
    (OP_SUB, T[3], HALF, T[3]),
    (OP_MUL, T[3], T[0], T[3]),
    (OP_SUB, T[3], ONE, T[3]),
    (OP_MUL, T[4], THD, THD),
    (OP_MUL, T[4], T[4], T[2]),
    (OP_MUL, T[4], T[4], KPML),
    (OP_ADD, T[4], FM, T[4]),
    (OP_MUL, T[5], KG, T[2]),
    (OP_MUL, T[6], T[3], T[4]),
    (OP_SUB, T[5], T[5], T[6]),
    (OP_MUL, T[6], T[3], T[3]),
    (OP_MUL, T[6], T[6], KPML),
    (OP_SUB, T[6], KL43, T[6]),
    (OP_DIV, T[7], T[5], T[6]),
    (OP_MUL, T[8], T[7], T[3]),
    (OP_MUL, T[8], T[8], KPML),
    (OP_SUB, T[8], T[4], T[8]),
    (OP_MUL, T[9], KBTH, THD),
    (OP_ADD, T[9], TH, T[9]),
    (OP_MUL, T[10], KBX, X),
    (OP_ADD, T[9], T[9], T[10]),
    (OP_MUL, T[10], KBV, XD),
    (OP_ADD, T[9], T[9], T[10]),
    (OP_ABS, T[9], T[9], ZERO),
    (OP_MUL, T[11], KTAU, XD),
    (OP_ADD, X, X, T[11]),
    (OP_MUL, T[11], KTAU, T[8]),
    (OP_ADD, XD, XD, T[11]),
    (OP_MUL, T[11], KTAU, THD),
    (OP_ADD, TH, TH, T[11]),
    (OP_MUL, T[11], KTAU, T[7]),
    (OP_ADD, THD, THD, T[11]),
    (OP_MUL, T[12], KBTH, THD),
    (OP_ADD, T[12], TH, T[12]),
    (OP_MUL, T[13], KBX, X),
    (OP_ADD, T[12], T[12], T[13]),
    (OP_MUL, T[13], KBV, XD),
    (OP_ADD, T[12], T[12], T[13]),
    (OP_ABS, T[12], T[12], ZERO),
    (OP_SUB, T[9], T[9], T[12]),
    (OP_MUL, R, T[9], KR),
    (OP_END, 0, 0, 0),
)

PROG_INIT = _p(
    (OP_MUL, X, U0, K01),
    (OP_SUB, X, X, K005),
    (OP_MUL, XD, U1, K01),
    (OP_SUB, XD, XD, K005),
    (OP_MUL, TH, U2, K01),
    (OP_SUB, TH, TH, K005),
    (OP_MUL, THD, U3, K01),
    (OP_SUB, THD, THD, K005),
    (OP_END, 0, 0, 0),
)

PROG = PROG_STEP + PROG_INIT
PC_STEP = 0
PC_INIT = len(PROG_STEP)


def div_fx(a, b):
    na = np.abs(a) << CF
    nb = np.abs(b)
    q = np.where(nb == 0, (1 << (CW - 1 + CF)) - 1, na // np.maximum(nb, 1))
    q = np.where((a < 0) != (b < 0), -q, q)
    return sat(q, CW)


class CartPoleFx:
    def __init__(self, batch):
        self.reg = np.zeros((batch, NREG), dtype=np.int64)
        self.reg[:, 32:48] = consts()

    def run(self, pc, mask=None):
        r = self.reg
        old = r.copy() if mask is not None else None
        while True:
            op, d, a, b = PROG[pc]
            if op == OP_END:
                break
            va, vb = r[:, a], r[:, b]
            if op == OP_MUL:
                v = rshr(va * vb, CF)
            elif op == OP_ADD:
                v = va + vb
            elif op == OP_SUB:
                v = va - vb
            elif op == OP_ABS:
                v = np.abs(va)
            else:
                v = div_fx(va, vb)
            r[:, d] = sat(v, CW)
            pc += 1
        if mask is not None:
            r[~mask] = old[~mask]

    def step(self, action, mask=None):
        self.reg[:, FM] = np.where(np.asarray(action) != 0, F_MT, -F_MT)
        self.run(PC_STEP, mask)

    def init(self, u, mask=None):
        self.reg[:, U0:U3 + 1] = u
        self.run(PC_INIT, mask)

    def state(self):
        return self.reg[:, X:THD + 1]

    def failed(self):
        return (np.abs(self.reg[:, X]) > X_LIM_FX) | (np.abs(self.reg[:, TH]) > TH_LIM_FX)


def step_float(s, action):
    x, xd, th, thd = s
    f = FORCE if action else -FORCE
    c, sn = math.cos(th), math.sin(th)
    temp = (f + M_POLE * HALF_LEN * thd * thd * sn) / M_TOTAL
    thdd = (GRAVITY * sn - c * temp) / (HALF_LEN * (4.0 / 3.0 - M_POLE * c * c / M_TOTAL))
    xdd = temp - M_POLE * HALF_LEN * thdd * c / M_TOTAL
    return (x + TAU * xd, xd + TAU * xdd, th + TAU * thd, thd + TAU * thdd)
