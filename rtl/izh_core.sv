module izh_core
  import izh_pkg::*;
#(
  parameter int DT_SHIFT = 1,
  parameter int TAG_W    = 8
)(
  input  logic             clk,
  input  logic             rst,
  input  logic             in_valid,
  input  logic [TAG_W-1:0] in_tag,
  input  state_t           in_v,
  input  state_t           in_u,
  input  state_t           in_i,
  input  izh_param_t       in_p,
  output logic             out_valid,
  output logic [TAG_W-1:0] out_tag,
  output state_t           out_v,
  output state_t           out_u,
  output logic             out_spike
);

  localparam int SQ_FRAC  = 18;
  localparam int P_SHIFT  = FRAC + K02_FRAC - SQ_FRAC;
  localparam int SQ_SHIFT = 2 * SQ_FRAC - FRAC;
  localparam int W_FRAC   = FRAC - 1;
  localparam int W_SHIFT  = PFRAC + FRAC - W_FRAC;
  localparam int DU_SHIFT = PFRAC + W_FRAC - FRAC + DT_SHIFT;
  localparam int WW       = W + 1;
  localparam int M1W      = W + PW;
  localparam int M2W      = 2 * W;
  localparam int M3W      = PW + W;
  localparam int M4W      = PW + WW;
  localparam int DVW      = 36;

  localparam coef_t                 K02     = K02_I[PW-1:0];
  localparam logic signed [M1W-1:0] P_HALF  = (1 <<< P_SHIFT) >>> 1;
  localparam logic signed [M2W-1:0] SQ_HALF = (1 <<< SQ_SHIFT) >>> 1;
  localparam logic signed [M3W-1:0] W_HALF  = (1 <<< W_SHIFT) >>> 1;
  localparam logic signed [M4W-1:0] DU_HALF = (1 <<< DU_SHIFT) >>> 1;
  localparam logic signed [DVW-1:0] DV_HALF = (1 <<< DT_SHIFT) >>> 1;
  localparam logic signed [DVW-1:0] C140    = C140_I;
  localparam logic signed [DVW-1:0] V_PEAK  = V_PEAK_I;

  typedef logic signed [WW-1:0]  w_t;
  typedef logic signed [DVW-1:0] wide_t;

  function automatic state_t sat_state(input wide_t x);
    if (x > STATE_MAX_I)
      return state_t'(STATE_MAX_I);
    else if (x < STATE_MIN_I)
      return state_t'(STATE_MIN_I);
    else
      return state_t'(x);
  endfunction

  logic             s1_valid;
  logic [TAG_W-1:0] s1_tag;
  state_t           s1_v, s1_u, s1_i;
  izh_param_t       s1_p;

  logic             s2_valid;
  logic [TAG_W-1:0] s2_tag;
  state_t           s2_v, s2_u, s2_c, s2_d;
  coef_t            s2_a;
  logic signed [M1W-1:0] s2_m1;
  logic signed [M3W-1:0] s2_m3;
  wide_t            s2_lin;

  logic             s3_valid;
  logic [TAG_W-1:0] s3_tag;
  state_t           s3_v, s3_u, s3_c, s3_d;
  coef_t            s3_a;
  state_t           s3_p;
  w_t               s3_w;
  wide_t            s3_lin;

  logic             s4_valid;
  logic [TAG_W-1:0] s4_tag;
  state_t           s4_v, s4_u, s4_c, s4_d;
  logic signed [M2W-1:0] s4_m2;
  logic signed [M4W-1:0] s4_m4;
  wide_t            s4_lin;

  logic             s5_valid;
  logic [TAG_W-1:0] s5_tag;
  state_t           s5_v, s5_u, s5_c, s5_d;
  wide_t            s5_dv, s5_du;

  logic             s6_valid;
  logic [TAG_W-1:0] s6_tag;
  state_t           s6_vn, s6_un, s6_c, s6_d;

  logic signed [M3W-1:0] c3_w;
  wide_t  c6_vn, c6_un;
  logic   c7_spike;

  assign c3_w     = (s2_m3 - (s2_u <<< PFRAC) + W_HALF) >>> W_SHIFT;
  assign c6_vn    = s5_v + ((s5_dv + DV_HALF) >>> DT_SHIFT);
  assign c6_un    = s5_u + s5_du;
  assign c7_spike = wide_t'(s6_vn) >= V_PEAK;

  always_ff @(posedge clk) begin
    if (rst) begin
      s1_valid  <= 1'b0;
      s2_valid  <= 1'b0;
      s3_valid  <= 1'b0;
      s4_valid  <= 1'b0;
      s5_valid  <= 1'b0;
      s6_valid  <= 1'b0;
      out_valid <= 1'b0;
    end else begin
      s1_valid  <= in_valid;
      s2_valid  <= s1_valid;
      s3_valid  <= s2_valid;
      s4_valid  <= s3_valid;
      s5_valid  <= s4_valid;
      s6_valid  <= s5_valid;
      out_valid <= s6_valid;
    end
  end

  always_ff @(posedge clk) begin
    s1_tag <= in_tag;
    s1_v   <= in_v;
    s1_u   <= in_u;
    s1_i   <= in_i;
    s1_p   <= in_p;

    s2_tag <= s1_tag;
    s2_v   <= s1_v;
    s2_u   <= s1_u;
    s2_a   <= s1_p.a;
    s2_c   <= s1_p.c;
    s2_d   <= s1_p.d;
    s2_m1  <= s1_v * K02;
    s2_m3  <= s1_p.b * s1_v;
    s2_lin <= (wide_t'(s1_v) <<< 2) + s1_v + C140 - s1_u + s1_i;

    s3_tag <= s2_tag;
    s3_v   <= s2_v;
    s3_u   <= s2_u;
    s3_a   <= s2_a;
    s3_c   <= s2_c;
    s3_d   <= s2_d;
    s3_lin <= s2_lin;
    s3_p   <= state_t'((s2_m1 + P_HALF) >>> P_SHIFT);
    s3_w   <= w_t'(c3_w);

    s4_tag <= s3_tag;
    s4_v   <= s3_v;
    s4_u   <= s3_u;
    s4_c   <= s3_c;
    s4_d   <= s3_d;
    s4_lin <= s3_lin;
    s4_m2  <= s3_p * s3_p;
    s4_m4  <= s3_a * s3_w;

    s5_tag <= s4_tag;
    s5_v   <= s4_v;
    s5_u   <= s4_u;
    s5_c   <= s4_c;
    s5_d   <= s4_d;
    s5_dv  <= wide_t'((s4_m2 + SQ_HALF) >>> SQ_SHIFT) + s4_lin;
    s5_du  <= wide_t'((s4_m4 + DU_HALF) >>> DU_SHIFT);

    s6_tag <= s5_tag;
    s6_c   <= s5_c;
    s6_d   <= s5_d;
    s6_vn  <= sat_state(c6_vn);
    s6_un  <= sat_state(c6_un);

    out_tag   <= s6_tag;
    out_spike <= c7_spike;
    out_v     <= c7_spike ? s6_c : s6_vn;
    out_u     <= c7_spike ? sat_state(wide_t'(s6_un) + s6_d) : s6_un;
  end

endmodule
