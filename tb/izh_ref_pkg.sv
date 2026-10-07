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

  function automatic longint tzshr(input longint x, input int s);
    if (x < 0)
      return (x + (64'sd1 <<< s) - 1) >>> s;
    return x >>> s;
  endfunction

  class net_model;
    int         n;
    int         dt_shift;
    longint     a_p, a_m, k_dx, k_dy, k_dc, k_dd, w_max;
    int         dw_shift;
    izh_param_t prm [];
    longint     v [], u [], x [], y [], isyn [];
    bit         s [];
    longint     w [][], c [][];
    bit         p [][];
    longint     da, da_pend, dsum, dwin;
    int         upd_log2, cnt;
    bit         upd;

    function new(int n_, int dt_shift_, int a_plus, int a_minus, int tau_p, int tau_m,
                 int tau_c, int tau_da, int eta_shift, int w_max_, int upd_log2_);
      n        = n_;
      dt_shift = dt_shift_;
      a_p      = a_plus;
      a_m      = a_minus;
      upd_log2 = upd_log2_;
      k_dx     = decay_k(tau_p, dt_shift, 0);
      k_dy     = decay_k(tau_m, dt_shift, 0);
      k_dc     = decay_k(tau_c, dt_shift, upd_log2);
      k_dd     = decay_k(tau_da, dt_shift, 0);
      dw_shift = E_FRAC + DA_FRAC - upd_log2 - SW_FRAC + eta_shift;
      w_max    = w_max_;
      prm      = new[n];
      v        = new[n];
      u        = new[n];
      x        = new[n];
      y        = new[n];
      isyn     = new[n];
      s        = new[n];
      w        = new[n];
      c        = new[n];
      p        = new[n];
      for (int j = 0; j < n; j++) begin
        w[j]    = new[n];
        c[j]    = new[n];
        p[j]    = new[n];
        x[j]    = 0;
        y[j]    = 0;
        s[j]    = 0;
        isyn[j] = 0;
        for (int i = 0; i < n; i++) begin
          w[j][i] = 0;
          c[j][i] = 0;
          p[j][i] = 0;
        end
      end
      da      = 0;
      da_pend = 0;
      dsum    = 0;
      dwin    = 0;
      cnt     = 0;
      upd     = 0;
    endfunction

    function void set_neuron(int j, izh_param_t pr, longint v0, longint u0);
      prm[j] = pr;
      v[j]   = v0;
      u[j]   = u0;
    endfunction

    function void set_syn(int pre, int post, longint wv, bit plastic);
      w[post][pre] = wv;
      c[post][pre] = 0;
      p[post][pre] = plastic;
    endfunction

    function void add_da(longint val);
      da_pend = sat(da_pend + val, DAW);
    endfunction

    function void step(longint ext []);
      longint vo, uo, acc, e, cn, wn;
      bit     sp;
      da      = sat(tzshr(da * k_dd, DEC_FRAC) + da_pend, DAW);
      da_pend = 0;
      if (upd_log2 == 0 || cnt == (1 << upd_log2) - 1) begin
        upd  = 1;
        dwin = sat(rshr(dsum + da, upd_log2), DAW);
        dsum = 0;
      end else begin
        upd  = 0;
        dsum = dsum + da;
      end
      cnt = (cnt + 1) % (1 << upd_log2);
      for (int j = 0; j < n; j++) begin
        fx_step(dt_shift, v[j], u[j], sat(isyn[j] + ext[j], W), prm[j], vo, uo, sp);
        v[j] = vo;
        u[j] = uo;
        s[j] = sp;
        x[j] = sat(tzshr(x[j] * k_dx, DEC_FRAC) + (sp ? a_p : 0), EW);
        y[j] = sat(tzshr(y[j] * k_dy, DEC_FRAC) + (sp ? a_m : 0), EW);
      end
      for (int j = 0; j < n; j++) begin
        acc = 0;
        for (int i = 0; i < n; i++) begin
          if (s[i])
            acc += w[j][i];
          if (p[j][i]) begin
            e  = (s[j] ? x[i] : 0) - (s[i] ? y[j] : 0);
            if (upd) begin
              wn = w[j][i] + rshr(c[j][i] * dwin, dw_shift);
              cn = sat(tzshr(c[j][i] * k_dc, DEC_FRAC) + e, EW);
              if (wn < 0)     wn = 0;
              if (wn > w_max) wn = w_max;
            end else begin
              wn = w[j][i];
              cn = sat(c[j][i] + e, EW);
            end
            w[j][i] = wn;
            c[j][i] = cn;
          end else begin
            c[j][i] = 0;
          end
        end
        isyn[j] = sat(acc, W);
      end
    endfunction
  endclass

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
