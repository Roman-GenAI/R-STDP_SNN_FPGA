import numpy as np

W = 26
FRAC = 16
PW = 18
PFRAC = 16
K02 = 26214
K02_FRAC = 17
V_PEAK = 30 << FRAC
C140 = 140 << FRAC

SW = 21
SW_FRAC = 16
EW = 18
E_FRAC = 14
DAW = 18
DA_FRAC = 16
DEC_FRAC = 17

M32 = np.uint64(0xFFFFFFFF)


def rshr(x, s):
    return (x + ((1 << s) >> 1)) >> s


def tzshr(x, s):
    return np.where(x < 0, (x + (1 << s) - 1) >> s, x >> s)


def sat(x, bits):
    hi = (1 << (bits - 1)) - 1
    return np.clip(x, -hi - 1, hi)


def to_fx(x, frac):
    y = abs(x) * (1 << frac)
    r = int(y + 0.5)
    return -r if x < 0 else r


def decay_k(tau_ms, dt_shift, per_log2):
    steps = (tau_ms << dt_shift) >> per_log2
    return (1 << DEC_FRAC) - (((1 << DEC_FRAC) + steps // 2) // steps)


def xs32(q):
    q = np.asarray(q, dtype=np.uint64)
    q = (q ^ (q << np.uint64(13))) & M32
    q = q ^ (q >> np.uint64(17))
    q = (q ^ (q << np.uint64(5))) & M32
    return q


def irwin(q):
    q = np.asarray(q, dtype=np.uint64)
    m = np.uint64(255)
    s = (q & m) + ((q >> np.uint64(8)) & m) + ((q >> np.uint64(16)) & m) + ((q >> np.uint64(24)) & m)
    return s.astype(np.int64) - 510


def lcg_seeds(seed, n):
    out = np.zeros(n, dtype=np.uint64)
    s = seed & 0xFFFFFFFF
    for k in range(n):
        s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
        out[k] = s if s != 0 else 1
    return out


def make_param(a, b, c, d):
    return (to_fx(a, PFRAC), to_fx(b, PFRAC), to_fx(c, FRAC), to_fx(d, FRAC))
