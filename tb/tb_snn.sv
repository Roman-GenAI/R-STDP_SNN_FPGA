`timescale 1ns/1ps

module tb_snn;

  parameter int    N     = 256;
  parameter int    NE    = 204;
  parameter int    TICK  = 300;
  parameter int    STEPS = 2000;
  parameter string CSV   = "snn_raster.csv";

  localparam int AW = $clog2(N);

  logic          clk = 1'b0;
  logic          rst_n = 1'b0;
  logic [3:0]    led;
  logic          spk_valid;
  logic [AW-1:0] spk_idx;

  int fd, steps, n_e, n_i, bad;

  always #10 clk = ~clk;

  SNN #(.N(N), .NE(NE), .DT_SHIFT(1), .TICK_CYCLES(TICK)) dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .led       (led),
    .spk_valid (spk_valid),
    .spk_idx   (spk_idx)
  );

  always @(posedge clk) begin
    if (dut.u_array.done) steps++;
    if (spk_valid) begin
      $fwrite(fd, "%0.1f,%0d\n", steps * 0.5, spk_idx);
      if (spk_idx < NE) n_e++;
      else              n_i++;
    end
  end

  initial begin
    steps = 0; n_e = 0; n_i = 0; bad = 0;
    fd = $fopen(CSV, "w");
    $fwrite(fd, "t,idx\n");
    repeat (5) @(posedge clk);
    rst_n <= 1'b1;
    wait (dut.step);
    for (int k = 0; k < N; k++) begin
      izh_pkg::izh_param_t p;
      real a, b, c, d, v, u;
      p = dut.u_array.u_param_ram.mem[k];
      a = p.a / 65536.0;
      b = p.b / 65536.0;
      c = p.c / 65536.0;
      d = p.d / 65536.0;
      v = $signed(dut.u_array.u_state_ram.mem[k][51:26]) / 65536.0;
      u = $signed(dut.u_array.u_state_ram.mem[k][25:0]) / 65536.0;
      if (k < NE) begin
        if (a != 1311 / 65536.0 || b != 13107 / 65536.0 || c < -65.0 || c > -50.0 || d < 2.0 || d > 8.0)
          bad++;
      end else begin
        if (a < 0.019 || a > 0.1 || b < 0.2 || b > 0.251 || c != -65.0 || d != 2.0)
          bad++;
      end
      if (v != -65.0 || u > b * v + 1e-3 || u < b * v - 1e-3)
        bad++;
    end
    $display("init check: %0d bad neurons", bad);
    wait (steps == STEPS);
    $fclose(fd);
    $display("----------------------------------------------------------------");
    $display("steps = %0d (%0.1f ms), exc rate = %0.2f Hz, inh rate = %0.2f Hz, led = %b",
             steps, steps * 0.5,
             n_e * 2000.0 / (steps * NE), n_i * 2000.0 / (steps * (N - NE)), led);
    if (bad == 0 && n_e > 0 && n_i > 0 && !$isunknown(led)) $display("TEST PASSED");
    else                                                    $display("TEST FAILED");
    $finish;
  end

endmodule
