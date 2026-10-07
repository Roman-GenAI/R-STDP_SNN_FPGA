package izh_pkg;

  localparam int W     = 26;
  localparam int FRAC  = 16;
  localparam int PW    = 18;
  localparam int PFRAC = 16;

  typedef logic signed [W-1:0]  state_t;
  typedef logic signed [PW-1:0] coef_t;

  typedef struct packed {
    coef_t  a;
    coef_t  b;
    state_t c;
    state_t d;
  } izh_param_t;

  localparam int PARAM_W = $bits(izh_param_t);
  localparam int STATE_W = 2 * W;

  localparam int V_PEAK_I = 30 <<< FRAC;
  localparam int C140_I   = 140 <<< FRAC;
  localparam int K02_I    = 26214;
  localparam int K02_FRAC = 17;

  localparam int CORE_LATENCY = 7;

  localparam int STATE_MAX_I = (1 <<< (W - 1)) - 1;
  localparam int STATE_MIN_I = -(1 <<< (W - 1));

  localparam int SW       = 21;
  localparam int SW_FRAC  = 16;
  localparam int EW       = 18;
  localparam int E_FRAC   = 14;
  localparam int DAW      = 18;
  localparam int DA_FRAC  = 16;
  localparam int DEC_FRAC = 17;

  typedef logic signed [SW-1:0]  syn_w_t;
  typedef logic signed [EW-1:0]  elig_t;
  typedef logic signed [DAW-1:0] da_t;

  typedef struct packed {
    logic   p;
    syn_w_t w;
    elig_t  c;
  } syn_t;

  localparam int SYN_W = $bits(syn_t);

  localparam int E_MAX_I  = (1 <<< (EW - 1)) - 1;
  localparam int E_MIN_I  = -(1 <<< (EW - 1));
  localparam int DA_MAX_I = (1 <<< (DAW - 1)) - 1;
  localparam int DA_MIN_I = -(1 <<< (DAW - 1));

  function automatic int decay_k(input int tau_ms, input int dt_shift, input int per_log2);
    int steps;
    steps = (tau_ms <<< dt_shift) >>> per_log2;
    return (1 <<< DEC_FRAC) - (((1 <<< DEC_FRAC) + steps / 2) / steps);
  endfunction

endpackage
