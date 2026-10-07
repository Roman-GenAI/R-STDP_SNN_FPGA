module izh_net
  import izh_pkg::*;
#(
  parameter int N         = 256,
  parameter int LANES     = 16,
  parameter int DT_SHIFT  = 1,
  parameter int A_PLUS    = 16384,
  parameter int A_MINUS   = 24576,
  parameter int TAU_PLUS  = 20,
  parameter int TAU_MINUS = 20,
  parameter int TAU_C     = 1000,
  parameter int TAU_DA    = 200,
  parameter int ETA_SHIFT = 11,
  parameter int UPD_LOG2  = 4,
  parameter int W_MAX     = 262144,
  parameter int AW        = (N > 1) ? $clog2(N) : 1
)(
  input  logic          clk,
  input  logic          rst,

  input  logic          cfg_we,
  input  logic [AW-1:0] cfg_addr,
  input  izh_param_t    cfg_param,
  input  state_t        cfg_v,
  input  state_t        cfg_u,

  input  logic          syn_we,
  input  logic [AW-1:0] syn_pre,
  input  logic [AW-1:0] syn_post,
  input  syn_w_t        syn_w,
  input  logic          syn_plastic,

  input  logic          da_we,
  input  da_t           da_val,
  output da_t           da_level,

  input  logic          step,
  output logic          busy,
  output logic          done,

  output logic          ext_re,
  output logic [AW-1:0] ext_addr,
  input  state_t        ext_data,

  output logic          nrn_valid,
  output logic [AW-1:0] nrn_idx,
  output logic          nrn_spike,
  output state_t        nrn_v,
  output state_t        nrn_u
);

  localparam int NB       = N / LANES;
  localparam int NS       = N * NB;
  localparam int LP       = (LANES > 1) ? $clog2(LANES) : 0;
  localparam int LW       = (LANES > 1) ? $clog2(LANES) : 1;
  localparam int BW       = (NB > 1) ? $clog2(NB) : 1;
  localparam int SAW      = (NS > 1) ? $clog2(NS) : 1;
  localparam int ACCW     = (SW + AW + 1 > W + 1) ? SW + AW + 1 : W + 1;
  localparam int PREW     = 1 + EW;
  localparam int TRW      = 1 + 2 * EW;
  localparam int PW2      = 2 * EW;
  localparam int CSW      = PW2 + 2;
  localparam int DW_SHIFT = E_FRAC + DA_FRAC - UPD_LOG2 - SW_FRAC + ETA_SHIFT;
  localparam int WSW      = ((PW2 > SW + DW_SHIFT) ? PW2 : SW + DW_SHIFT) + 2;
  localparam int DSW      = DAW + UPD_LOG2 + 1;
  localparam int UCW      = (UPD_LOG2 > 0) ? UPD_LOG2 : 1;
  localparam int LAST_U_I = (1 <<< UPD_LOG2) - 1;

  localparam int K_DX_I   = decay_k(TAU_PLUS, DT_SHIFT, 0);
  localparam int K_DY_I   = decay_k(TAU_MINUS, DT_SHIFT, 0);
  localparam int K_DC_I   = decay_k(TAU_C, DT_SHIFT, UPD_LOG2);
  localparam int K_DD_I   = decay_k(TAU_DA, DT_SHIFT, 0);
  localparam int LAST_N_I = N - 1;
  localparam int LAST_S_I = NS - 1;
  localparam int LAST_B_I = NB - 1;
  localparam int LAST_L_I = LANES - 1;

  localparam elig_t                 K_DX    = K_DX_I[EW-1:0];
  localparam elig_t                 K_DY    = K_DY_I[EW-1:0];
  localparam elig_t                 K_DC    = K_DC_I[EW-1:0];
  localparam da_t                   K_DD    = K_DD_I[DAW-1:0];
  localparam logic signed [EW:0]    A_P     = A_PLUS[EW:0];
  localparam logic signed [EW:0]    A_M     = A_MINUS[EW:0];
  localparam logic signed [EW:0]    E_ZERO  = 0;
  localparam syn_w_t                WMAX    = W_MAX[SW-1:0];
  localparam logic signed [CSW-1:0] TZ_BIAS = (1 <<< DEC_FRAC) - 1;
  localparam logic signed [WSW-1:0] DW_HALF = (1 <<< DW_SHIFT) >>> 1;
  localparam logic signed [ACCW-1:0] ACC_ZERO = 0;
  localparam logic [AW-1:0]         LAST_N  = LAST_N_I[AW-1:0];
  localparam logic [SAW-1:0]        LAST_S  = LAST_S_I[SAW-1:0];
  localparam logic [BW-1:0]         LAST_B  = LAST_B_I[BW-1:0];
  localparam logic [UCW-1:0]        LAST_U  = LAST_U_I[UCW-1:0];
  localparam int                   DS_HALF_I = (1 <<< UPD_LOG2) >>> 1;
  localparam logic signed [DSW-1:0] DS_HALF   = DS_HALF_I[DSW-1:0];

  function automatic logic signed [CSW-1:0] dec_sum(input logic signed [PW2-1:0] p, input logic signed [EW:0] e);
    logic signed [CSW-1:0] s, ee;
    s  = p;
    ee = e;
    if (p[PW2-1])
      s = s + TZ_BIAS;
    s = s + (ee <<< DEC_FRAC);
    return s >>> DEC_FRAC;
  endfunction

  function automatic elig_t sat_e(input logic signed [CSW-1:0] x);
    if (x > E_MAX_I)
      return elig_t'(E_MAX_I);
    else if (x < E_MIN_I)
      return elig_t'(E_MIN_I);
    else
      return x[EW-1:0];
  endfunction

  function automatic da_t sat_da(input logic signed [CSW-1:0] x);
    if (x > DA_MAX_I)
      return da_t'(DA_MAX_I);
    else if (x < DA_MIN_I)
      return da_t'(DA_MIN_I);
    else
      return x[DAW-1:0];
  endfunction

  function automatic syn_w_t clip_w(input logic signed [WSW-1:0] x);
    if (x < 0)
      return '0;
    else if (x > W_MAX)
      return WMAX;
    else
      return x[SW-1:0];
  endfunction

  function automatic state_t sat_acc(input logic signed [ACCW-1:0] x);
    if (x > STATE_MAX_I)
      return state_t'(STATE_MAX_I);
    else if (x < STATE_MIN_I)
      return state_t'(STATE_MIN_I);
    else
      return x[W-1:0];
  endfunction

  function automatic state_t sat_cur(input logic signed [W:0] x);
    if (x > STATE_MAX_I)
      return state_t'(STATE_MAX_I);
    else if (x < STATE_MIN_I)
      return state_t'(STATE_MIN_I);
    else
      return x[W-1:0];
  endfunction

  typedef enum logic [1:0] {S_CLEAR, S_IDLE, S_NRN, S_SYN} st_e;

  st_e            state;
  logic [SAW-1:0] clr_cnt;
  logic           clr;
  logic           step_ok;

  logic           sw_v;
  logic [SAW-1:0] sw_a;
  logic [BW-1:0]  sw_b;
  logic [AW-1:0]  sw_j;
  logic           fin_i, fin_s;

  logic           pw_v, pw_last;
  logic [BW-1:0]  pw_addr;

  logic           a_we;
  logic [AW-1:0]  a_j;

  logic           g5_v;
  logic [SAW-1:0] g5_a;

  assign clr     = (state == S_CLEAR);
  assign busy    = (state != S_IDLE);
  assign step_ok = step && (state == S_IDLE);

  always_ff @(posedge clk) begin
    if (rst) begin
      state   <= S_CLEAR;
      clr_cnt <= '0;
      done    <= 1'b0;
      sw_v    <= 1'b0;
      sw_a    <= '0;
      sw_b    <= '0;
      sw_j    <= '0;
      fin_i   <= 1'b0;
      fin_s   <= 1'b0;
    end else begin
      done <= 1'b0;
      case (state)
        S_CLEAR: begin
          if (clr_cnt == LAST_S)
            state <= S_IDLE;
          else
            clr_cnt <= clr_cnt + 1'b1;
        end
        S_IDLE: begin
          if (step)
            state <= S_NRN;
        end
        S_NRN: begin
          if (pw_last) begin
            state <= S_SYN;
            sw_v  <= 1'b1;
            sw_a  <= '0;
            sw_b  <= '0;
            sw_j  <= '0;
          end
        end
        default: begin
          if (sw_v) begin
            if (sw_a == LAST_S)
              sw_v <= 1'b0;
            else
              sw_a <= sw_a + 1'b1;
            if (sw_b == LAST_B) begin
              sw_b <= '0;
              sw_j <= sw_j + 1'b1;
            end else begin
              sw_b <= sw_b + 1'b1;
            end
          end
          if (a_we && a_j == LAST_N)
            fin_i <= 1'b1;
          if (g5_v && g5_a == LAST_S)
            fin_s <= 1'b1;
          if (fin_i && fin_s) begin
            fin_i <= 1'b0;
            fin_s <= 1'b0;
            state <= S_IDLE;
            done  <= 1'b1;
          end
        end
      endcase
    end
  end

  da_t                   da, da_pend;
  logic signed [PW2-1:0] da_prod;
  logic signed [CSW-1:0] da_dec, da_acc;

  assign da_level = da;
  assign da_acc   = da_pend + da_val;

  always_ff @(posedge clk) begin
    da_prod <= da * K_DD;
    da_dec  <= dec_sum(da_prod, E_ZERO);
  end

  logic                  step_d1, upd;
  logic [UCW-1:0]        upd_cnt;
  logic signed [DSW-1:0] dsum, dsum_n;
  logic signed [CSW-1:0] dsum_r;
  da_t                   dwin;

  assign dsum_n = dsum + da;
  assign dsum_r = (dsum_n + DS_HALF) >>> UPD_LOG2;

  always_ff @(posedge clk) begin
    if (rst) begin
      step_d1 <= 1'b0;
      upd     <= 1'b0;
      upd_cnt <= '0;
      dsum    <= '0;
      dwin    <= '0;
    end else begin
      step_d1 <= step_ok;
      if (step_d1) begin
        if (UPD_LOG2 == 0 || upd_cnt == LAST_U) begin
          upd  <= 1'b1;
          dwin <= sat_da(dsum_r);
          dsum <= '0;
        end else begin
          upd  <= 1'b0;
          dsum <= dsum_n;
        end
        upd_cnt <= upd_cnt + 1'b1;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      da      <= '0;
      da_pend <= '0;
    end else begin
      if (step_ok) begin
        da      <= sat_da(da_dec + da_pend);
        da_pend <= da_we ? da_val : da_t'(0);
      end else if (da_we) begin
        da_pend <= sat_da(da_acc);
      end
    end
  end

  logic          arr_busy, arr_done;
  logic          cur_re;
  logic [AW-1:0] cur_addr;
  state_t        cur_data;
  logic          a_valid;
  logic [AW-1:0] a_idx;
  logic          a_spike;

  izh_array #(.N(N), .DT_SHIFT(DT_SHIFT), .AW(AW)) u_array (
    .clk       (clk),
    .rst       (rst),
    .cfg_we    (cfg_we && !busy),
    .cfg_addr  (cfg_addr),
    .cfg_param (cfg_param),
    .cfg_v     (cfg_v),
    .cfg_u     (cfg_u),
    .step      (step_ok),
    .busy      (arr_busy),
    .done      (arr_done),
    .cur_re    (cur_re),
    .cur_addr  (cur_addr),
    .cur_data  (cur_data),
    .nrn_valid (a_valid),
    .nrn_idx   (a_idx),
    .nrn_spike (a_spike),
    .nrn_v     (nrn_v),
    .nrn_u     (nrn_u)
  );

  assign nrn_valid = a_valid;
  assign nrn_idx   = a_idx;
  assign nrn_spike = a_spike;
  assign ext_re    = cur_re;
  assign ext_addr  = cur_addr;

  state_t        isyn_rdata, isyn_wdata;
  logic          isyn_we;
  logic [AW-1:0] isyn_waddr;
  logic signed [ACCW-1:0] a_sum;
  logic signed [W:0]      cur_sum;

  assign cur_sum    = isyn_rdata + ext_data;
  assign cur_data   = sat_cur(cur_sum);
  assign isyn_we    = clr || a_we;
  assign isyn_waddr = clr ? clr_cnt[AW-1:0] : a_j;
  assign isyn_wdata = clr ? state_t'(0) : sat_acc(a_sum);

  sdp_ram #(.DW(W), .DEPTH(N), .AW(AW)) u_isyn_ram (
    .clk   (clk),
    .we    (isyn_we),
    .waddr (isyn_waddr),
    .wdata (isyn_wdata),
    .raddr (cur_addr),
    .rdata (isyn_rdata)
  );

  logic [TRW-1:0] tr_rdata, tr_wdata;
  logic [AW-1:0]  tr_raddr, tr_waddr;
  logic           tr_we;

  logic          t1_v, t1_s;
  logic [AW-1:0] t1_idx;
  logic          t2_v, t2_s;
  logic [AW-1:0] t2_idx;
  logic signed [PW2-1:0] t2_px, t2_py;
  logic          t3_v, t3_s;
  logic [AW-1:0] t3_idx;
  elig_t         t3_x, t3_y;
  logic [PREW-1:0] slot [LANES];
  logic [LANES*PREW-1:0] pre_wdata, pre_rdata;
  logic [BW-1:0]  pre_waddr;
  logic           pre_we;
  int             t3_lane, t3_blk;

  assign tr_raddr = (state == S_SYN) ? sw_j : a_idx;
  assign tr_we    = clr || t3_v;
  assign tr_waddr = clr ? clr_cnt[AW-1:0] : t3_idx;
  assign tr_wdata = clr ? '0 : {t3_s, t3_x, t3_y};

  sdp_ram #(.DW(TRW), .DEPTH(N), .AW(AW)) u_trace_ram (
    .clk   (clk),
    .we    (tr_we),
    .waddr (tr_waddr),
    .wdata (tr_wdata),
    .raddr (tr_raddr),
    .rdata (tr_rdata)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      t1_v    <= 1'b0;
      t2_v    <= 1'b0;
      t3_v    <= 1'b0;
      pw_v    <= 1'b0;
      pw_last <= 1'b0;
    end else begin
      t1_v    <= a_valid;
      t2_v    <= t1_v;
      t3_v    <= t2_v;
      pw_v    <= t3_v && (t3_lane == LAST_L_I);
      pw_last <= t3_v && (t3_idx == LAST_N);
    end
  end

  assign t3_lane = int'(t3_idx) % LANES;
  assign t3_blk  = int'(t3_idx) / LANES;

  always_ff @(posedge clk) begin
    t1_idx  <= a_idx;
    t1_s    <= a_spike;
    t2_idx  <= t1_idx;
    t2_s    <= t1_s;
    t2_px   <= elig_t'(tr_rdata[2*EW-1:EW]) * K_DX;
    t2_py   <= elig_t'(tr_rdata[EW-1:0]) * K_DY;
    t3_idx  <= t2_idx;
    t3_s    <= t2_s;
    t3_x    <= sat_e(dec_sum(t2_px, t2_s ? A_P : E_ZERO));
    t3_y    <= sat_e(dec_sum(t2_py, t2_s ? A_M : E_ZERO));
    pw_addr <= t3_blk[BW-1:0];
    if (t3_v)
      slot[t3_lane] <= {t3_s, t3_x};
  end

  always_comb begin
    for (int k = 0; k < LANES; k++)
      pre_wdata[k*PREW +: PREW] = slot[k];
  end

  assign pre_we    = clr || pw_v;
  assign pre_waddr = clr ? clr_cnt[BW-1:0] : pw_addr;

  sdp_ram #(.DW(LANES*PREW), .DEPTH(NB), .AW(BW)) u_pre_ram (
    .clk   (clk),
    .we    (pre_we),
    .waddr (pre_waddr),
    .wdata (clr ? '0 : pre_wdata),
    .raddr (sw_b),
    .rdata (pre_rdata)
  );

  logic           sc_v;
  logic [LW-1:0]  sc_lane;
  logic [SAW-1:0] sc_a;
  syn_t           sc_d;
  int             sc_ai, sc_li;

  assign sc_ai = int'(syn_post) * NB + int'(syn_pre) / LANES;
  assign sc_li = int'(syn_pre) % LANES;

  always_ff @(posedge clk) begin
    if (rst)
      sc_v <= 1'b0;
    else
      sc_v <= syn_we && !busy;
    sc_a    <= sc_ai[SAW-1:0];
    sc_lane <= sc_li[LW-1:0];
    sc_d.p  <= syn_plastic;
    sc_d.w  <= syn_w;
    sc_d.c  <= '0;
  end

  logic           g1_v, g2_v, g3_v, g4_v;
  logic [SAW-1:0] g1_a, g2_a, g3_a, g4_a;
  logic           g1_f, g1_l;
  logic [AW-1:0]  g1_j;

  always_ff @(posedge clk) begin
    if (rst) begin
      g1_v <= 1'b0;
      g2_v <= 1'b0;
      g3_v <= 1'b0;
      g4_v <= 1'b0;
      g5_v <= 1'b0;
    end else begin
      g1_v <= sw_v;
      g2_v <= g1_v;
      g3_v <= g2_v;
      g4_v <= g3_v;
      g5_v <= g4_v;
    end
  end

  always_ff @(posedge clk) begin
    g1_a <= sw_a;
    g1_f <= (sw_b == '0);
    g1_l <= (sw_b == LAST_B);
    g1_j <= sw_j;
    g2_a <= g1_a;
    g3_a <= g2_a;
    g4_a <= g3_a;
    g5_a <= g4_a;
  end

  logic   post_s;
  elig_t  post_y;

  assign post_s = tr_rdata[TRW-1];
  assign post_y = elig_t'(tr_rdata[EW-1:0]);

  logic signed [ACCW-1:0] tree [0:LP][LANES];

  genvar k, l;
  generate
    for (k = 0; k < LANES; k++) begin : g_lane
      syn_t                  rd, r4;
      (* preserve *) syn_t   wd;
      logic                  pre_s;
      elig_t                 pre_x;
      logic                  r1_p, r2_p, r3_p;
      syn_w_t                r1_w, r2_w, r3_wo;
      elig_t                 r1_c, r2_c;
      logic signed [EW:0]    r1_e, r2_e;
      logic signed [PW2-1:0] r2_pc, r2_pw;
      logic signed [CSW-1:0] r3_c, c_sum;
      logic signed [WSW-1:0] r3_w, w_ext, w_sum;
      logic                  we;
      (* preserve *) logic [SAW-1:0] wa;
      (* preserve *) logic [SAW-1:0] ra;

      assign pre_s = pre_rdata[k*PREW + PREW - 1];
      assign pre_x = elig_t'(pre_rdata[k*PREW +: EW]);

      always_ff @(posedge clk) begin
        r1_p      <= rd.p;
        r1_w      <= rd.w;
        r1_c      <= rd.c;
        r1_e      <= (post_s ? pre_x : elig_t'(0)) - (pre_s ? post_y : elig_t'(0));
        tree[0][k] <= pre_s ? rd.w : syn_w_t'(0);
        r2_p      <= r1_p;
        r2_w      <= r1_w;
        r2_e      <= r1_e;
        r2_c      <= r1_c;
        r2_pc     <= r1_c * K_DC;
        r2_pw     <= r1_c * dwin;
        r3_p      <= r2_p;
        r3_wo     <= r2_w;
        r3_c      <= upd ? dec_sum(r2_pc, r2_e) : c_sum;
        r3_w      <= w_sum >>> DW_SHIFT;
        r4.p      <= r3_p;
        r4.w      <= (r3_p && upd) ? clip_w(r3_w) : r3_wo;
        r4.c      <= r3_p ? sat_e(r3_c) : elig_t'(0);
      end

      assign c_sum = r2_c + r2_e;

      assign w_ext = r2_w;
      assign w_sum = r2_pw + DW_HALF + (w_ext <<< DW_SHIFT);

      always_ff @(posedge clk) begin
        if (rst)
          we <= 1'b0;
        else
          we <= clr || g5_v || (sc_v && sc_lane == k);
        wa <= clr ? clr_cnt : (g5_v ? g5_a : sc_a);
        wd <= clr ? syn_t'(0) : (g5_v ? r4 : sc_d);
        if (state == S_NRN)
          ra <= '0;
        else if (sw_v)
          ra <= ra + 1'b1;
      end

      sdp_ram #(.DW(SYN_W), .DEPTH(NS), .AW(SAW)) u_syn_ram (
        .clk   (clk),
        .we    (we),
        .waddr (wa),
        .wdata (wd),
        .raddr (ra),
        .rdata (rd)
      );
    end

    for (l = 1; l <= LP; l++) begin : g_lvl
      for (k = 0; k < (LANES >> l); k++) begin : g_add
        always_ff @(posedge clk)
          tree[l][k] <= tree[l-1][2*k] + tree[l-1][2*k+1];
      end
    end
  endgenerate

  logic           tt_v [0:LP];
  logic           tt_f [0:LP];
  logic           tt_l [0:LP];
  logic [AW-1:0]  tt_j [0:LP];
  logic signed [ACCW-1:0] acc, acc_sum;

  always_ff @(posedge clk) begin
    if (rst)
      tt_v[0] <= 1'b0;
    else
      tt_v[0] <= g1_v;
    tt_f[0] <= g1_f;
    tt_l[0] <= g1_l;
    tt_j[0] <= g1_j;
  end

  generate
    for (l = 1; l <= LP; l++) begin : g_tag
      always_ff @(posedge clk) begin
        if (rst)
          tt_v[l] <= 1'b0;
        else
          tt_v[l] <= tt_v[l-1];
        tt_f[l] <= tt_f[l-1];
        tt_l[l] <= tt_l[l-1];
        tt_j[l] <= tt_j[l-1];
      end
    end
  endgenerate

  assign acc_sum = (tt_f[LP] ? ACC_ZERO : acc) + tree[LP][0];

  always_ff @(posedge clk) begin
    if (rst)
      a_we <= 1'b0;
    else
      a_we <= tt_v[LP] && tt_l[LP];
    if (tt_v[LP])
      acc <= acc_sum;
    a_j   <= tt_j[LP];
    a_sum <= acc_sum;
  end

endmodule
