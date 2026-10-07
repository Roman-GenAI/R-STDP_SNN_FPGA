module SNN
  import izh_pkg::*;
#(
  parameter int N           = 256,
  parameter int NE          = 204,
  parameter int LANES       = 16,
  parameter int DT_SHIFT    = 1,
  parameter int TICK_CYCLES = 25000,
  parameter int CONN_TH     = 64,
  parameter int DA_PULSE    = 16384,
  parameter int AW          = $clog2(N)
)(
  input  logic          clk,
  input  logic          rst_n,
  output logic [3:0]    led,
  output logic          spk_valid,
  output logic [AW-1:0] spk_idx
);

  localparam int    TW      = $clog2(TICK_CYCLES);
  localparam coef_t A_EXC   = 1311;
  localparam coef_t B_EXC   = 13107;
  localparam int    K_A_INH = 5243;
  localparam int    K_B_INH = 3277;
  localparam int    B_INH0  = 16384;
  localparam int    V0      = -65 <<< FRAC;
  localparam int    D_EXC0  = 8 <<< FRAC;
  localparam int    D_INH   = 2 <<< FRAC;
  localparam int    N_EXC   = 2217;
  localparam int    N_INH   = 887;

  localparam int            LAST_IDX_I  = N - 1;
  localparam int            LAST_TICK_I = TICK_CYCLES - 1;
  localparam logic [AW-1:0] LAST_IDX    = LAST_IDX_I[AW-1:0];
  localparam logic [TW-1:0] LAST_TICK   = LAST_TICK_I[TW-1:0];
  localparam da_t           DA_P        = DA_PULSE[DAW-1:0];

  logic [1:0] rst_sync;
  logic       rst;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      rst_sync <= 2'b11;
    else
      rst_sync <= {rst_sync[0], 1'b0};
  end

  assign rst = rst_sync[1];

  logic [31:0] rnd;

  xorshift32 u_rng (
    .clk (clk),
    .rst (rst),
    .en  (1'b1),
    .q   (rnd)
  );

  typedef enum logic [2:0] {P_WAIT, P_NRN, P_SYN, P_FLUSH, P_RUN} phase_e;

  phase_e        phase;
  logic          busy, done;
  logic [AW-1:0] init_i, init_j;
  logic [2:0]    flush;

  always_ff @(posedge clk) begin
    if (rst) begin
      phase  <= P_WAIT;
      init_i <= '0;
      init_j <= '0;
      flush  <= '0;
    end else begin
      case (phase)
        P_WAIT: begin
          if (!busy)
            phase <= P_NRN;
        end
        P_NRN: begin
          if (init_j == LAST_IDX) begin
            init_j <= '0;
            phase  <= P_SYN;
          end else begin
            init_j <= init_j + 1'b1;
          end
        end
        P_SYN: begin
          if (init_i == LAST_IDX) begin
            init_i <= '0;
            if (init_j == LAST_IDX)
              phase <= P_FLUSH;
            else
              init_j <= init_j + 1'b1;
          end else begin
            init_i <= init_i + 1'b1;
          end
        end
        P_FLUSH: begin
          flush <= flush + 1'b1;
          if (flush == 3'd7)
            phase <= P_RUN;
        end
        default: ;
      endcase
    end
  end

  logic          cfg_we, ini_we, ini_exc;
  logic [AW-1:0] cfg_addr, ini_idx;
  izh_param_t    cfg_param;
  state_t        cfg_v, cfg_u;
  logic [15:0]   ini_r2;
  int            ini_ka, ini_kb;
  coef_t         b_inh;

  assign b_inh = coef_t'(B_INH0 - ini_kb);

  always_ff @(posedge clk) begin
    if (rst) begin
      ini_we <= 1'b0;
      cfg_we <= 1'b0;
    end else begin
      ini_we <= (phase == P_NRN);
      cfg_we <= ini_we;
    end
  end

  always_ff @(posedge clk) begin
    ini_idx  <= init_j;
    ini_exc  <= init_j < NE;
    ini_r2   <= rnd[7:0] * rnd[7:0];
    ini_ka   <= (rnd[7:0] * K_A_INH) >>> 8;
    ini_kb   <= (rnd[7:0] * K_B_INH) >>> 8;
    cfg_addr <= ini_idx;
    cfg_v    <= state_t'(V0);
    if (ini_exc) begin
      cfg_param.a <= A_EXC;
      cfg_param.b <= B_EXC;
      cfg_param.c <= state_t'(V0 + 15 * ini_r2);
      cfg_param.d <= state_t'(D_EXC0 - 6 * ini_r2);
      cfg_u       <= state_t'(-65 * B_EXC);
    end else begin
      cfg_param.a <= coef_t'(A_EXC + ini_ka);
      cfg_param.b <= b_inh;
      cfg_param.c <= state_t'(V0);
      cfg_param.d <= state_t'(D_INH);
      cfg_u       <= state_t'(-65 * b_inh);
    end
  end

  logic          syn_we, syn_plastic;
  logic [AW-1:0] syn_pre, syn_post;
  syn_w_t        syn_w;

  always_ff @(posedge clk) begin
    if (rst)
      syn_we <= 1'b0;
    else
      syn_we <= (phase == P_SYN) && (init_i != init_j) && (rnd[7:0] < CONN_TH);
    syn_pre     <= init_i;
    syn_post    <= init_j;
    syn_plastic <= init_i < NE;
    if (init_i < NE)
      syn_w <= $signed({5'b0, rnd[23:8]});
    else
      syn_w <= -$signed({4'b0, rnd[23:8], 1'b0});
  end

  logic [TW-1:0] tick_cnt;
  logic          tick_pend, step;

  always_ff @(posedge clk) begin
    if (rst) begin
      tick_cnt  <= '0;
      tick_pend <= 1'b0;
      step      <= 1'b0;
    end else begin
      step <= 1'b0;
      if (phase == P_RUN) begin
        if (tick_cnt == LAST_TICK) begin
          tick_cnt  <= '0;
          tick_pend <= 1'b1;
        end else begin
          tick_cnt <= tick_cnt + 1'b1;
        end
        if (tick_pend && !busy && !step) begin
          step      <= 1'b1;
          tick_pend <= 1'b0;
        end
      end
    end
  end

  logic          ext_re;
  logic [AW-1:0] ext_addr;
  state_t        ext_data;
  logic          nrn_valid;
  logic [AW-1:0] nrn_idx;
  logic          nrn_spike;
  state_t        nrn_v, nrn_u;
  logic          da_we;
  da_t           da_level;

  logic [9:0]         irwin;
  logic signed [10:0] noise;
  state_t             noise_exc, noise_inh;

  always_ff @(posedge clk) begin
    irwin     <= rnd[7:0] + rnd[15:8] + rnd[23:16] + rnd[31:24];
    noise     <= $signed({1'b0, irwin}) - 11'sd510;
    noise_exc <= state_t'(noise * N_EXC);
    noise_inh <= state_t'(noise * N_INH);
  end

  always_ff @(posedge clk) begin
    if (!ext_re)
      ext_data <= '0;
    else if (ext_addr < NE)
      ext_data <= noise_exc;
    else
      ext_data <= noise_inh;
  end

  assign da_we = nrn_valid && nrn_spike && (nrn_idx == '0);

  izh_net #(.N(N), .LANES(LANES), .DT_SHIFT(DT_SHIFT), .AW(AW)) u_net (
    .clk         (clk),
    .rst         (rst),
    .cfg_we      (cfg_we),
    .cfg_addr    (cfg_addr),
    .cfg_param   (cfg_param),
    .cfg_v       (cfg_v),
    .cfg_u       (cfg_u),
    .syn_we      (syn_we),
    .syn_pre     (syn_pre),
    .syn_post    (syn_post),
    .syn_w       (syn_w),
    .syn_plastic (syn_plastic),
    .da_we       (da_we),
    .da_val      (DA_P),
    .da_level    (da_level),
    .step        (step),
    .busy        (busy),
    .done        (done),
    .ext_re      (ext_re),
    .ext_addr    (ext_addr),
    .ext_data    (ext_data),
    .nrn_valid   (nrn_valid),
    .nrn_idx     (nrn_idx),
    .nrn_spike   (nrn_spike),
    .nrn_v       (nrn_v),
    .nrn_u       (nrn_u)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      led       <= '0;
      spk_valid <= 1'b0;
      spk_idx   <= '0;
    end else begin
      spk_valid <= nrn_valid && nrn_spike;
      spk_idx   <= nrn_idx;
      if (nrn_valid && nrn_spike && nrn_idx < 3)
        led[nrn_idx[1:0]] <= ~led[nrn_idx[1:0]];
      led[3] <= (da_level > 0);
    end
  end

endmodule
