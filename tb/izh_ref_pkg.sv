package izh_ref_pkg;

  import izh_pkg::*;

  typedef struct {
    string name;
    real   a;
    real   b;
    real   c;
    real   d;
    real   i;
  } izh_type_t;

  function automatic longint to_fx(input real x, input int frac);
    return longint'(x * (2.0 ** frac));
  endfunction

  function automatic real from_fx(input longint x, input int frac);
    return real'(x) / (2.0 ** frac);
  endfunction

  function automatic longint sat(input longint x, input int bits);
    longint hi, lo;
    hi = (64'sd1 <<< (bits - 1)) - 1;
    lo = -(64'sd1 <<< (bits - 1));
    if (x > hi) return hi;
    if (x < lo) return lo;
    return x;
  endfunction

  function automatic longint rshr(input longint x, input int s);
    longint half;
    half = (64'sd1 <<< s) >>> 1;
    return (x + half) >>> s;
  endfunction

  function automatic izh_param_t make_param(input real a, input real b, input real c, input real d);
    izh_param_t p;
    p.a = coef_t'(to_fx(a, PFRAC));
    p.b = coef_t'(to_fx(b, PFRAC));
    p.c = state_t'(to_fx(c, FRAC));
    p.d = state_t'(to_fx(d, FRAC));
    return p;
  endfunction

  function automatic void fx_step(
    input  int         dt_shift,
    input  longint     v,
    input  longint     u,
    input  longint     i,
    input  izh_param_t p,
    output longint     vo,
    output longint     uo,
    output bit         spike
  );
    longint a, b, c, d;
    longint p02, sq, lin, w, du, dv, vn, un;
    a     = longint'(p.a);
    b     = longint'(p.b);
    c     = longint'(p.c);
    d     = longint'(p.d);
    p02   = rshr(v * K02_I, FRAC + K02_FRAC - 18);
    sq    = rshr(p02 * p02, 2 * 18 - FRAC);
    lin   = 5 * v + C140_I - u + i;
    w     = rshr(b * v - (u <<< PFRAC), PFRAC + 1);
    du    = rshr(a * w, PFRAC - 1 + dt_shift);
    dv    = sq + lin;
    vn    = sat(v + rshr(dv, dt_shift), W);
    un    = sat(u + du, W);
    spike = (vn >= V_PEAK_I);
    if (spike) begin
      vo = c;
      uo = sat(un + d, W);
    end else begin
      vo = vn;
      uo = un;
    end
  endfunction

  function automatic void real_step(
    input  real dt,
    input  real a,
    input  real b,
    input  real c,
    input  real d,
    input  real i,
    inout  real v,
    inout  real u,
    output bit  spike
  );
    real dv, du;
    dv = 0.04 * v * v + 5.0 * v + 140.0 - u + i;
    du = a * (b * v - u);
    v  = v + dt * dv;
    u  = u + dt * du;
    spike = (v >= 30.0);
    if (spike) begin
      v = c;
      u = u + d;
    end
  endfunction

endpackage
