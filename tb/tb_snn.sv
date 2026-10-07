`timescale 1ns/1ps

module tb_snn;

  import izh_pkg::*;

  parameter int    N     = 256;
  parameter int    NE    = 204;
  parameter int    LANES = 16;
  parameter int    TICK  = 300;
  parameter int    STEPS = 1000;
  parameter string CSV   = "snn_raster.csv";

  localparam int AW = $clog2(N);
  localparam int NB = N / LANES;
  localparam int NS = N * NB;

  logic          clk = 1'b0;
  logic          rst_n = 1'b0;
  logic [3:0]    led;
  logic          spk_valid;
  logic [AW-1:0] spk_idx;

  int   fd, steps, n_e, n_i, bad, n_da, n0, n_syn, n_pl, t_step0, t_step1;
  real  ws0, ws1;
  event peek_ev;
  syn_t hw [LANES][NS];

  always #10 clk = ~clk;

  SNN #(.N(N), .NE(NE), .LANES(LANES), .DT_SHIFT(1), .TICK_CYCLES(TICK)) dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .led       (led),
    .spk_valid (spk_valid),
    .spk_idx   (spk_idx)
  );

  for (genvar gk = 0; gk < LANES; gk++) begin : g_peek
    always @(peek_ev)
      for (int a = 0; a < NS; a++)
        hw[gk][a] = dut.u_net.g_lane[gk].u_syn_ram.mem[a];
  end

  always @(posedge clk) begin
    if (dut.u_net.done) steps++;
    if (dut.da_we) n_da++;
    if (spk_valid) begin
      $fwrite(fd, "%0.1f,%0d\n", steps * 0.5, spk_idx);
      if (spk_idx < NE) n_e++;
      else              n_i++;
      if (spk_idx == 0) n0++;
    end
  end

  task automatic syn_stats(output real ws, output int ns, output int np);
    -> peek_ev;
    #1;
    ws = 0.0; ns = 0; np = 0;
    for (int k = 0; k < LANES; k++)
      for (int a = 0; a < NS; a++) begin
        if (hw[k][a].w != 0 || hw[k][a].p) ns++;
        if (hw[k][a].p) begin
          np++;
          ws += hw[k][a].w / 65536.0;
        end
      end
  endtask

  initial begin
    steps = 0; n_e = 0; n_i = 0; bad = 0; n_da = 0; n0 = 0;
    fd = $fopen(CSV, "w");
    $fwrite(fd, "t,idx\n");
    repeat (5) @(posedge clk);
    rst_n <= 1'b1;
    wait (dut.step);
    for (int k = 0; k < N; k++) begin
      izh_param_t p;
      real a, b, c, d, v, u;
      p = dut.u_net.u_array.u_param_ram.mem[k];
      a = p.a / 65536.0;
      b = p.b / 65536.0;
      c = p.c / 65536.0;
      d = p.d / 65536.0;
      v = $signed(dut.u_net.u_array.u_state_ram.mem[k][51:26]) / 65536.0;
      u = $signed(dut.u_net.u_array.u_state_ram.mem[k][25:0]) / 65536.0;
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
    syn_stats(ws0, n_syn, n_pl);
    $display("init check: %0d bad neurons, %0d synapses (%0.1f per neuron), %0d plastic, mean w = %0.3f",
             bad, n_syn, real'(n_syn) / N, n_pl, ws0 / n_pl);
    wait (steps == 10);
    t_step0 = $time;
    wait (steps == 11);
    t_step1 = $time;
    wait (steps == STEPS);
    $fclose(fd);
    syn_stats(ws1, n_syn, n_pl);
    $display("----------------------------------------------------------------");
    $display("steps = %0d (%0.1f ms), step = %0d cycles, exc rate = %0.2f Hz, inh rate = %0.2f Hz, n0 rate = %0.2f Hz",
             steps, steps * 0.5, (t_step1 - t_step0) / 20,
             n_e * 2000.0 / (steps * NE), n_i * 2000.0 / (steps * (N - NE)), n0 * 2000.0 / steps);
    $display("da pulses = %0d, mean plastic w: %0.4f -> %0.4f, led = %b", n_da, ws0 / n_pl, ws1 / n_pl, led);
    if (bad == 0 && n_e > 0 && n_i > 0 && n_da > 0 && ws0 != ws1 && !$isunknown(led) &&
        n_e * 2000.0 / (steps * NE) < 50.0)
      $display("TEST PASSED");
    else
      $display("TEST FAILED");
    $finish;
  end

endmodule
