module SNN
  import izh_pkg::*;
#(
  parameter int N           = 256,
  parameter int NE          = 204,
  parameter int DT_SHIFT    = 1,
  parameter int TICK_CYCLES = 25000,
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

  logic          init_active;
  logic [AW-1:0] init_idx;
  logic          cfg_we;
  izh_param_t    cfg_param;
  state_t        cfg_v, cfg_u;

  logic [AW-1:0] cfg_addr;
  logic          ini_we, ini_exc;
  logic [AW-1:0] ini_idx;
  logic [15:0]   ini_r2;
  int            ini_ka, ini_kb;
  coef_t         b_inh;

  assign b_inh = coef_t'(B_INH0 - ini_kb);

  always_ff @(posedge clk) begin
    if (rst) begin
      ini_we <= 1'b0;
      cfg_we <= 1'b0;
    end else begin
      ini_we <= init_active;
      cfg_we <= ini_we;
    end
  end

  always_ff @(posedge clk) begin
    ini_idx  <= init_idx;
    ini_exc  <= init_idx < NE;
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

  always_ff @(posedge clk) begin
    if (rst) begin
      init_active <= 1'b1;
      init_idx    <= '0;
    end else if (init_active) begin
      if (init_idx == LAST_IDX)
        init_active <= 1'b0;
      else
        init_idx <= init_idx + 1'b1;
    end
  end

  logic [TW-1:0] tick_cnt;
  logic          step;

  always_ff @(posedge clk) begin
    if (rst) begin
      tick_cnt <= '0;
      step     <= 1'b0;
    end else begin
      step <= 1'b0;
      if (!init_active && !ini_we && !cfg_we) begin
        if (tick_cnt == LAST_TICK) begin
          tick_cnt <= '0;
          step     <= 1'b1;
        end else begin
          tick_cnt <= tick_cnt + 1'b1;
        end
      end
    end
  end

  logic          busy, done;
  logic          cur_re;
  logic [AW-1:0] cur_addr;
  state_t        cur_data;
  logic          nrn_valid;
  logic [AW-1:0] nrn_idx;
  logic          nrn_spike;
  state_t        nrn_v, nrn_u;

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
    if (!cur_re)
      cur_data <= '0;
    else if (cur_addr < NE)
      cur_data <= noise_exc;
    else
      cur_data <= noise_inh;
  end

  izh_array #(.N(N), .DT_SHIFT(DT_SHIFT), .AW(AW)) u_array (
    .clk       (clk),
    .rst       (rst),
    .cfg_we    (cfg_we),
    .cfg_addr  (cfg_addr),
    .cfg_param (cfg_param),
    .cfg_v     (cfg_v),
    .cfg_u     (cfg_u),
    .step      (step),
    .busy      (busy),
    .done      (done),
    .cur_re    (cur_re),
    .cur_addr  (cur_addr),
    .cur_data  (cur_data),
    .nrn_valid (nrn_valid),
    .nrn_idx   (nrn_idx),
    .nrn_spike (nrn_spike),
    .nrn_v     (nrn_v),
    .nrn_u     (nrn_u)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      led       <= '0;
      spk_valid <= 1'b0;
      spk_idx   <= '0;
    end else begin
      spk_valid <= nrn_valid && nrn_spike;
      spk_idx   <= nrn_idx;
      if (nrn_valid && nrn_spike && nrn_idx < 4)
        led[nrn_idx[1:0]] <= ~led[nrn_idx[1:0]];
    end
  end

endmodule
