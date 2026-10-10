module cp_agent
  import izh_pkg::*, cp_pkg::*;
#(
  parameter int N         = cp_cfg_pkg::N,
  parameter int K         = cp_cfg_pkg::K,
  parameter int NP        = cp_cfg_pkg::NP,
  parameter int LANES     = cp_cfg_pkg::LANES,
  parameter int DT_SHIFT  = cp_cfg_pkg::DT_SHIFT,
  parameter int WIN       = cp_cfg_pkg::WIN,
  parameter int MAX_STEPS = cp_cfg_pkg::MAX_STEPS,
  parameter int A_PLUS    = cp_cfg_pkg::A_PLUS,
  parameter int A_MINUS   = cp_cfg_pkg::A_MINUS,
  parameter int TAU_PLUS  = cp_cfg_pkg::TAU_PLUS,
  parameter int TAU_MINUS = cp_cfg_pkg::TAU_MINUS,
  parameter int TAU_C     = cp_cfg_pkg::TAU_C,
  parameter int TAU_DA    = cp_cfg_pkg::TAU_DA,
  parameter int ETA_SHIFT = cp_cfg_pkg::ETA_SHIFT,
  parameter int UPD_LOG2  = cp_cfg_pkg::UPD_LOG2,
  parameter int W_MAX     = cp_cfg_pkg::W_MAX,
  parameter int W0        = cp_cfg_pkg::W0,
  parameter int W_LAT     = cp_cfg_pkg::W_LAT,
  parameter int I_IN      = cp_cfg_pkg::I_IN,
  parameter int EG_0      = cp_cfg_pkg::EG_0,
  parameter int EG_1      = cp_cfg_pkg::EG_1,
  parameter int EG_2      = cp_cfg_pkg::EG_2,
  parameter int EG_3      = cp_cfg_pkg::EG_3,
  parameter int G_IN      = cp_cfg_pkg::G_IN,
  parameter int G_OUT     = cp_cfg_pkg::G_OUT,
  parameter int BIAS_IN   = cp_cfg_pkg::BIAS_IN,
  parameter int BIAS_OUT  = cp_cfg_pkg::BIAS_OUT,
  parameter int P_IN_0    = cp_cfg_pkg::P_IN_0,
  parameter int P_IN_1    = cp_cfg_pkg::P_IN_1,
  parameter int P_IN_2    = cp_cfg_pkg::P_IN_2,
  parameter int P_IN_3    = cp_cfg_pkg::P_IN_3,
  parameter int P_OUT_0   = cp_cfg_pkg::P_OUT_0,
  parameter int P_OUT_1   = cp_cfg_pkg::P_OUT_1,
  parameter int P_OUT_2   = cp_cfg_pkg::P_OUT_2,
  parameter int P_OUT_3   = cp_cfg_pkg::P_OUT_3,
  parameter int B_TH      = cp_cfg_pkg::B_TH,
  parameter int B_X       = cp_cfg_pkg::B_X,
  parameter int B_V       = cp_cfg_pkg::B_V,
  parameter int K_R       = cp_cfg_pkg::K_R,
  parameter int R_FAIL    = cp_cfg_pkg::R_FAIL,
  parameter int SEED      = cp_cfg_pkg::SEED,
  parameter int AW        = $clog2(N)
)(
  input  logic          clk,
  input  logic          rst,

  output logic [15:0]   episodes,
  output logic [15:0]   last_len,
  output logic [15:0]   best_len,
  output logic          ep_end,

  output logic          dbg_valid,
  output logic          dbg_act,
  output logic [15:0]   dbg_cl,
  output logic [15:0]   dbg_cr,
  output cp_t           dbg_x,
  output cp_t           dbg_xd,
  output cp_t           dbg_th,
  output cp_t           dbg_thd,
  output da_t           dbg_r,
  output logic          dbg_end,

  output logic          spk_valid,
  output logic [AW-1:0] spk_idx
);

  localparam int NIN  = 4 * K;
  localparam int NACT = NIN + 2 * NP;
  localparam int KW   = $clog2(K);
  localparam int PSW  = 22;
  localparam int EGW  = 25;
  localparam int TW   = $clog2(WIN + 1);

  localparam int            LAST_N_I   = N - 1;
  localparam int            LAST_ACT_I = NACT - 1;
  localparam int            NIN_I      = NIN;
  localparam int            NL_I       = NIN + NP;
  localparam int            LAST_W_I   = WIN - 1;
  localparam logic [AW-1:0] LAST_N     = LAST_N_I[AW-1:0];
  localparam logic [AW-1:0] LAST_ACT   = LAST_ACT_I[AW-1:0];
  localparam logic [AW-1:0] A_NIN      = NIN_I[AW-1:0];
  localparam logic [AW-1:0] A_NL       = NL_I[AW-1:0];
  localparam logic [TW-1:0] LAST_W     = LAST_W_I[TW-1:0];

  localparam int POS_MAX_I = (K - 1) <<< 16;
  localparam int POS_OFF_I = (K - 1) <<< 15;
  localparam int V0_I      = -65 <<< FRAC;

  localparam logic signed [CW:0] R_HALF = 8;

  localparam logic [63:0] DSEED_W = {32'b0, SEED[31:0] ^ 32'h5A5A5A5A} * 64'd1664525 + 64'd1013904223;
  localparam logic [31:0] DSEED   = (DSEED_W[31:0] == 32'b0) ? 32'd1 : DSEED_W[31:0];

  function automatic logic [31:0] xs(input logic [31:0] q);
    logic [31:0] a, b;
    a = q ^ (q << 13);
    b = a ^ (a >> 17);
    return b ^ (b << 5);
  endfunction

  function automatic logic signed [10:0] irwin(input logic [31:0] q);
    return $signed({3'b0, q[7:0]}) + $signed({3'b0, q[15:8]}) + $signed({3'b0, q[23:16]}) +
           $signed({3'b0, q[31:24]}) - 11'sd510;
  endfunction

  function automatic state_t sat_st(input logic signed [47:0] v);
    if (v > STATE_MAX_I)
      return state_t'(STATE_MAX_I);
    else if (v < STATE_MIN_I)
      return state_t'(STATE_MIN_I);
    else
      return v[W-1:0];
  endfunction

  function automatic da_t sat_r(input cp_t v);
    logic signed [CW:0] t;
    t = v;
    t = (t + R_HALF) >>> 4;
    if (t > DA_MAX_I)
      return da_t'(DA_MAX_I);
    else if (t < DA_MIN_I)
      return da_t'(DA_MIN_I);
    else
      return t[DAW-1:0];
  endfunction

  function automatic logic signed [PSW-1:0] enc_pos(input logic signed [EGW+CW-1:0] e);
    logic signed [EGW+CW-1:0] p;
    p = ((e + (1 <<< (CF - 1))) >>> CF) + POS_OFF_I;
    if (p < 0)
      return '0;
    else if (p > POS_MAX_I)
      return PSW'(POS_MAX_I);
    else
      return p[PSW-1:0];
  endfunction

  typedef enum logic [3:0] {
    A_WAIT, A_NRN, A_SYN, A_SEED, A_RST, A_RSTW, A_ENC, A_ENC2,
    A_FILL, A_FILLW, A_DA, A_STEP, A_STEPW, A_DEC, A_PHYSW, A_REW
  } st_e;

  st_e           st;
  logic [AW-1:0] ci, cj;
  logic [1:0]    ri;
  logic [TW-1:0] t;
  logic [31:0]   lcg, drng;
  logic [15:0]   ep_len, cl, cr;
  da_t           r_pend;
  logic [CF-1:0] u [4];

  logic          net_busy, net_done, net_step;
  logic          cfg_we, syn_we, syn_plastic, da_we;
  logic [AW-1:0] cfg_addr, syn_pre, syn_post;
  izh_param_t    cfg_param;
  state_t        cfg_u;
  syn_w_t        syn_w;
  logic          ext_re;
  logic [AW-1:0] ext_addr;
  state_t        ext_data;
  logic          nrn_valid, nrn_spike;
  logic [AW-1:0] nrn_idx;
  state_t        nrn_v, nrn_u;

  logic          cp_start, cp_init, cp_act, cp_busy, cp_done, cp_fail;
  cp_t           cp_x, cp_xd, cp_th, cp_thd, cp_r;

  logic signed [EGW+CW-1:0] eprod [4];
  logic signed [PSW-1:0]    pos [4];

  logic          f_go, fv1, fv2, fv3, fv4, fill_done;
  logic [AW-1:0] fk0, fk1, fk2, fk3, fk4;
  logic [1:0]    fg1, fg2, fg3;
  logic          fin1, fin2, fin3;
  logic [31:0]   rng_rdata, f2_rng;
  logic signed [PSW-1:0] f1_d;
  logic [PSW-1:0]        f2_ad;
  logic signed [10:0]    f3_irw;
  logic signed [17:0]    f3_act;
  logic signed [47:0]    f4_sum;
  state_t        f4_ext;

  logic [31:0]   lcg_n;


  logic [31:0] drng_n;
  logic        act_n;
  logic [15:0] ep_len_n;
  logic        trunc_n;

  assign lcg_n    = lcg * 32'd1664525 + 32'd1013904223;
  assign drng_n   = xs(drng);
  assign act_n    = (cr > cl) ? 1'b1 : (cl > cr) ? 1'b0 : drng_n[0];
  assign ep_len_n = ep_len + 1'b1;
  assign trunc_n  = !cp_fail && (ep_len_n >= MAX_STEPS);

  always_ff @(posedge clk) begin
    if (rst) begin
      st        <= A_WAIT;
      ci        <= '0;
      cj        <= '0;
      ri        <= '0;
      t         <= '0;
      lcg       <= SEED[31:0];
      drng      <= DSEED;
      ep_len    <= '0;
      r_pend    <= '0;
      episodes  <= '0;
      last_len  <= '0;
      best_len  <= '0;
      ep_end    <= 1'b0;
      dbg_valid <= 1'b0;
      cfg_we    <= 1'b0;
      syn_we    <= 1'b0;
      da_we     <= 1'b0;
      net_step  <= 1'b0;
      cp_start  <= 1'b0;
      f_go      <= 1'b0;
    end else begin
      cfg_we    <= 1'b0;
      syn_we    <= 1'b0;
      da_we     <= 1'b0;
      net_step  <= 1'b0;
      cp_start  <= 1'b0;
      f_go      <= 1'b0;
      ep_end    <= 1'b0;
      dbg_valid <= 1'b0;
      case (st)
        A_WAIT: begin
          if (!net_busy)
            st <= A_NRN;
        end
        A_NRN: begin
          cfg_we <= 1'b1;
          ci     <= ci + 1'b1;
          if (ci == LAST_N) begin
            ci <= '0;
            cj <= A_NIN;
            st <= A_SYN;
          end
        end
        A_SYN: begin
          syn_we <= (ci < A_NIN) || ((ci < A_NL) != (cj < A_NL));
          if (ci == LAST_ACT) begin
            ci <= '0;
            cj <= cj + 1'b1;
            if (cj == LAST_ACT)
              st <= A_SEED;
          end else begin
            ci <= ci + 1'b1;
          end
        end
        A_SEED: begin
          lcg     <= lcg_n;
          ci      <= ci + 1'b1;
          if (ci == LAST_N) begin
            ci <= '0;
            st <= A_RST;
          end
        end
        A_RST: begin
          drng  <= drng_n;
          u[ri] <= drng_n[CF-1:0];
          ri    <= ri + 1'b1;
          if (ri == 2'd3) begin
            cp_start <= 1'b1;
            st       <= A_RSTW;
          end
        end
        A_RSTW: begin
          if (cp_done) begin
            ep_len <= '0;
            st     <= A_ENC;
          end
        end
        A_ENC: begin
          cl <= '0;
          cr <= '0;
          t  <= '0;
          st <= A_ENC2;
        end
        A_ENC2: begin
          st <= A_FILL;
        end
        A_FILL: begin
          f_go <= 1'b1;
          st   <= A_FILLW;
        end
        A_FILLW: begin
          if (fill_done)
            st <= (t == '0) ? A_DA : A_STEP;
        end
        A_DA: begin
          da_we <= 1'b1;
          st    <= A_STEP;
        end
        A_STEP: begin
          net_step <= 1'b1;
          st       <= A_STEPW;
        end
        A_STEPW: begin
          if (net_done) begin
            if (t == LAST_W) begin
              st <= A_DEC;
            end else begin
              t  <= t + 1'b1;
              st <= A_FILL;
            end
          end
        end
        A_DEC: begin
          drng     <= drng_n;
          cp_act   <= act_n;
          cp_start <= 1'b1;
          st       <= A_PHYSW;
        end
        A_PHYSW: begin
          if (cp_done)
            st <= A_REW;
        end
        default: begin
          r_pend    <= cp_fail ? da_t'(R_FAIL) : sat_r(cp_r);
          dbg_valid <= 1'b1;
          dbg_end   <= cp_fail || trunc_n;
          if (cp_fail || trunc_n) begin
            episodes <= episodes + 1'b1;
            last_len <= ep_len_n;
            if (ep_len_n > best_len)
              best_len <= ep_len_n;
            ep_end   <= 1'b1;
            ri       <= '0;
            st       <= A_RST;
          end else begin
            ep_len <= ep_len_n;
            st     <= A_ENC;
          end
        end
      endcase

      if (nrn_valid && nrn_spike && nrn_idx >= A_NIN && nrn_idx < A_NL)
        cl <= cl + 1'b1;
      if (nrn_valid && nrn_spike && nrn_idx >= A_NL && nrn_idx <= LAST_ACT)
        cr <= cr + 1'b1;
    end
  end

  assign cp_init = (st == A_RST) || (st == A_RSTW);

  always_ff @(posedge clk) begin
    cfg_addr <= ci;
    if (ci < A_NIN) begin
      cfg_param.a <= coef_t'(P_IN_0);
      cfg_param.b <= coef_t'(P_IN_1);
      cfg_param.c <= state_t'(P_IN_2);
      cfg_param.d <= state_t'(P_IN_3);
      cfg_u       <= state_t'(-65 * P_IN_1);
    end else begin
      cfg_param.a <= coef_t'(P_OUT_0);
      cfg_param.b <= coef_t'(P_OUT_1);
      cfg_param.c <= state_t'(P_OUT_2);
      cfg_param.d <= state_t'(P_OUT_3);
      cfg_u       <= state_t'(-65 * P_OUT_1);
    end
    syn_pre     <= ci;
    syn_post    <= cj;
    syn_plastic <= (ci < A_NIN);
    syn_w       <= (ci < A_NIN) ? syn_w_t'(W0) : syn_w_t'(W_LAT);
  end

  always_ff @(posedge clk) begin
    eprod[0] <= cp_x   * EGW'(EG_0);
    eprod[1] <= cp_xd  * EGW'(EG_1);
    eprod[2] <= cp_th  * EGW'(EG_2);
    eprod[3] <= cp_thd * EGW'(EG_3);
    if (st == A_ENC2)
      for (int v = 0; v < 4; v++)
        pos[v] <= enc_pos(eprod[v]);
  end

  logic          f_run;
  logic [AW-1:0] f_cnt;

  always_ff @(posedge clk) begin
    if (rst) begin
      f_run     <= 1'b0;
      f_cnt     <= '0;
      fv1       <= 1'b0;
      fv2       <= 1'b0;
      fv3       <= 1'b0;
      fv4       <= 1'b0;
      fill_done <= 1'b0;
    end else begin
      fill_done <= fv4 && (fk4 == LAST_N);
      if (f_go) begin
        f_run <= 1'b1;
        f_cnt <= '0;
      end else if (f_run) begin
        if (f_cnt == LAST_N)
          f_run <= 1'b0;
        else
          f_cnt <= f_cnt + 1'b1;
      end
      fv1 <= f_run;
      fv2 <= fv1;
      fv3 <= fv2;
      fv4 <= fv3;
    end
  end

  assign fk0  = f_cnt;
  assign f1_d = pos[fk1[KW+1:KW]] - $signed({1'b0, fk1[KW-1:0], 16'b0});

  always_ff @(posedge clk) begin
    fk1    <= fk0;
    fin1   <= (fk0 < A_NIN);
    fg1    <= (fk0 < A_NIN) ? 2'd0 : (fk0 <= LAST_ACT) ? 2'd1 : 2'd2;
    fk2    <= fk1;
    fin2   <= fin1;
    fg2    <= fg1;
    f2_rng <= xs(rng_rdata);
    f2_ad  <= f1_d[PSW-1] ? PSW'(-f1_d) : PSW'(f1_d);
    fk3    <= fk2;
    fin3   <= fin2;
    fg3    <= fg2;
    f3_irw <= irwin(f2_rng);
    f3_act <= (f2_ad >= PSW'(65536)) ? 18'sd0 : 18'sd65536 - $signed({1'b0, f2_ad[16:0]});
    fk4    <= fk3;
    f4_sum <= (fin3 ? ((48'(f3_act) * I_IN + 48'sd32768) >>> 16) : 48'sd0) +
              ((fg3 == 2'd0) ? 48'(BIAS_IN) : (fg3 == 2'd1) ? 48'(BIAS_OUT) : 48'sd0) +
              ((fg3 == 2'd0) ? 48'(f3_irw) * G_IN : (fg3 == 2'd1) ? 48'(f3_irw) * G_OUT : 48'sd0);
  end

  assign f4_ext = sat_st(f4_sum);

  logic          rng_we;
  logic [AW-1:0] rng_wa;
  logic [31:0]   rng_wd;
  logic [31:0]   lcg_w;

  assign lcg_w  = (lcg_n == 32'b0) ? 32'd1 : lcg_n;

  always_ff @(posedge clk) begin
    rng_we <= (st == A_SEED) || fv2;
    rng_wa <= (st == A_SEED) ? ci : fk2;
    rng_wd <= (st == A_SEED) ? lcg_w : f2_rng;
  end

  sdp_ram #(.DW(32), .DEPTH(N), .AW(AW)) u_rng_ram (
    .clk   (clk),
    .we    (rng_we),
    .waddr (rng_wa),
    .wdata (rng_wd),
    .raddr (fk0),
    .rdata (rng_rdata)
  );

  sdp_ram #(.DW(W), .DEPTH(N), .AW(AW)) u_ext_ram (
    .clk   (clk),
    .we    (fv4),
    .waddr (fk4),
    .wdata (f4_ext),
    .raddr (ext_addr),
    .rdata (ext_data)
  );

  izh_net #(
    .N         (N),
    .LANES     (LANES),
    .DT_SHIFT  (DT_SHIFT),
    .A_PLUS    (A_PLUS),
    .A_MINUS   (A_MINUS),
    .TAU_PLUS  (TAU_PLUS),
    .TAU_MINUS (TAU_MINUS),
    .TAU_C     (TAU_C),
    .TAU_DA    (TAU_DA),
    .ETA_SHIFT (ETA_SHIFT),
    .UPD_LOG2  (UPD_LOG2),
    .W_MAX     (W_MAX),
    .AW        (AW)
  ) u_net (
    .clk         (clk),
    .rst         (rst),
    .cfg_we      (cfg_we),
    .cfg_addr    (cfg_addr),
    .cfg_param   (cfg_param),
    .cfg_v       (state_t'(V0_I)),
    .cfg_u       (cfg_u),
    .syn_we      (syn_we),
    .syn_pre     (syn_pre),
    .syn_post    (syn_post),
    .syn_w       (syn_w),
    .syn_plastic (syn_plastic),
    .da_we       (da_we),
    .da_val      (r_pend),
    .da_level    (),
    .step        (net_step),
    .busy        (net_busy),
    .done        (net_done),
    .ext_re      (ext_re),
    .ext_addr    (ext_addr),
    .ext_data    (ext_data),
    .nrn_valid   (nrn_valid),
    .nrn_idx     (nrn_idx),
    .nrn_spike   (nrn_spike),
    .nrn_v       (nrn_v),
    .nrn_u       (nrn_u)
  );

  cartpole #(.B_TH(B_TH), .B_X(B_X), .B_V(B_V), .K_R(K_R)) u_cp (
    .clk   (clk),
    .rst   (rst),
    .start (cp_start),
    .init  (cp_init),
    .act   (cp_act),
    .u0    (u[0]),
    .u1    (u[1]),
    .u2    (u[2]),
    .u3    (u[3]),
    .busy  (cp_busy),
    .done  (cp_done),
    .x     (cp_x),
    .xd    (cp_xd),
    .th    (cp_th),
    .thd   (cp_thd),
    .r     (cp_r),
    .fail  (cp_fail)
  );

  assign dbg_act = cp_act;
  assign dbg_cl  = cl;
  assign dbg_cr  = cr;
  assign dbg_x   = cp_x;
  assign dbg_xd  = cp_xd;
  assign dbg_th  = cp_th;
  assign dbg_thd = cp_thd;
  assign dbg_r   = r_pend;

  always_ff @(posedge clk) begin
    if (rst)
      spk_valid <= 1'b0;
    else
      spk_valid <= nrn_valid && nrn_spike;
    spk_idx <= nrn_idx;
  end

endmodule
