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

endpackage
