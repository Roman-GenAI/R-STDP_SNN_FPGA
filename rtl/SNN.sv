module SNN
  import izh_pkg::*, cp_pkg::*;
#(
  parameter int AW = $clog2(cp_cfg_pkg::N)
)(
  input  logic          clk,
  input  logic          rst_n,
  output logic [3:0]    led,
  output logic          spk_valid,
  output logic [AW-1:0] spk_idx
);

  logic [1:0] rst_sync;
  logic       rst;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      rst_sync <= 2'b11;
    else
      rst_sync <= {rst_sync[0], 1'b0};
  end

  assign rst = rst_sync[1];

  logic [15:0] episodes, last_len, best_len;
  logic        ep_end, dbg_valid, dbg_act, dbg_end;
  logic [15:0] dbg_cl, dbg_cr;
  cp_t         dbg_x, dbg_xd, dbg_th, dbg_thd;
  da_t         dbg_r;

  cp_agent u_agent (
    .clk       (clk),
    .rst       (rst),
    .episodes  (episodes),
    .last_len  (last_len),
    .best_len  (best_len),
    .ep_end    (ep_end),
    .dbg_valid (dbg_valid),
    .dbg_act   (dbg_act),
    .dbg_cl    (dbg_cl),
    .dbg_cr    (dbg_cr),
    .dbg_x     (dbg_x),
    .dbg_xd    (dbg_xd),
    .dbg_th    (dbg_th),
    .dbg_thd   (dbg_thd),
    .dbg_r     (dbg_r),
    .dbg_end   (dbg_end),
    .spk_valid (spk_valid),
    .spk_idx   (spk_idx)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      led <= '0;
    end else begin
      if (ep_end)
        led[0] <= ~led[0];
      led[1] <= (last_len >= 16'd195);
      led[2] <= (last_len >= 16'(cp_cfg_pkg::MAX_STEPS));
      if (dbg_valid)
        led[3] <= dbg_act;
    end
  end

endmodule
