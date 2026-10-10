`timescale 1ns/1ps

module tb_cp_agent;

  import izh_pkg::*;
  import cp_pkg::*;

  parameter string TRACE = "agent_trace.txt";
  parameter int    STEPS = 0;

  localparam int AW = $clog2(cp_cfg_pkg::N);

  logic          clk = 1'b0;
  logic          rst = 1'b1;
  logic [15:0]   episodes, last_len, best_len;
  logic          ep_end;
  logic          dbg_valid, dbg_act, dbg_end;
  logic [15:0]   dbg_cl, dbg_cr;
  cp_t           dbg_x, dbg_xd, dbg_th, dbg_thd;
  da_t           dbg_r;
  logic          spk_valid;
  logic [AW-1:0] spk_idx;

  always #10 clk = ~clk;

  cp_agent dut (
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

  int     fd, n, errors, code, eps, t_prev, t_ctrl;
  longint e [9];

  always @(posedge clk) begin
    if (ep_end) begin
      eps++;
      $display("episode %0d: %0d steps", episodes, last_len);
    end
  end

  initial begin
    errors = 0; n = 0; eps = 0;
    fd = $fopen(TRACE, "r");
    if (fd == 0) $fatal(1, "cannot open %s", TRACE);
    repeat (4) @(posedge clk);
    rst <= 1'b0;
    t_prev = 0;
    forever begin
      code = $fscanf(fd, "%d %d %d %d %d %d %d %d %d", e[0], e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8]);
      if (code != 9 || (STEPS > 0 && n >= STEPS)) break;
      do @(posedge clk); while (!dbg_valid);
      n++;
      t_ctrl = ($time - t_prev) / 20;
      t_prev = $time;
      if (dbg_cl != e[0] || dbg_cr != e[1] || dbg_act != e[2] || dbg_x != e[3] || dbg_xd != e[4] ||
          dbg_th != e[5] || dbg_thd != e[6] || dbg_r != e[7] || dbg_end != e[8]) begin
        errors++;
        if (errors <= 10)
          $display("STEP %0d MISMATCH: hw cl=%0d cr=%0d a=%0b s=%0d %0d %0d %0d r=%0d end=%0b | exp %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                   n, dbg_cl, dbg_cr, dbg_act, dbg_x, dbg_xd, dbg_th, dbg_thd, dbg_r, dbg_end,
                   e[0], e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8]);
      end
    end
    $display("----------------------------------------------------------------");
    $display("control steps = %0d, episodes = %0d, best = %0d, cycles per control step = %0d", n, eps, best_len, t_ctrl);
    if (errors == 0 && n > 0) $display("TEST PASSED");
    else                      $display("TEST FAILED, errors = %0d", errors);
    $finish;
  end

endmodule
