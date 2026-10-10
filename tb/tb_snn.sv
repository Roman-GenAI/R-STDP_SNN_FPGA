`timescale 1ns/1ps

module tb_snn;

  parameter int EPISODES = 3;

  localparam int AW = $clog2(cp_cfg_pkg::N);

  logic          clk = 1'b0;
  logic          rst_n = 1'b0;
  logic [3:0]    led;
  logic          spk_valid;
  logic [AW-1:0] spk_idx;

  int n_spk, n_ep, bad;

  always #10 clk = ~clk;

  SNN dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .led       (led),
    .spk_valid (spk_valid),
    .spk_idx   (spk_idx)
  );

  always @(posedge clk) begin
    if (rst_n && $isunknown({led, spk_valid})) bad++;
    if (spk_valid) n_spk++;
    if (dut.ep_end) begin
      n_ep++;
      $display("episode %0d: %0d steps, led = %b", dut.episodes, dut.last_len, led);
    end
  end

  initial begin
    n_spk = 0; n_ep = 0; bad = 0;
    repeat (5) @(posedge clk);
    rst_n <= 1'b1;
    wait (n_ep == EPISODES);
    repeat (2) @(posedge clk);
    $display("spikes = %0d, unknown outputs = %0d", n_spk, bad);
    if (bad == 0 && n_spk > 0 && dut.last_len > 0) $display("TEST PASSED");
    else                                           $display("TEST FAILED");
    $finish;
  end

endmodule
