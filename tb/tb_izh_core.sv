`timescale 1ns/1ps

module tb_izh_core;

  import izh_pkg::*;
  import izh_ref_pkg::*;

  parameter int    DT_SHIFT = 1;
  parameter int    T_MS     = 1000;
  parameter int    T_ON_MS  = 50;
  parameter string CSV      = "core_trace.csv";

  localparam int  NT    = 7;
  localparam int  STEPS = T_MS << DT_SHIFT;
  localparam real DT    = 1.0 / (2.0 ** DT_SHIFT);
  localparam int  MAXSP = 4096;

  logic       clk = 1'b0;
  logic       rst = 1'b1;
  logic       in_valid = 1'b0;
  logic [7:0] in_tag = '0;
  state_t     in_v = '0, in_u = '0, in_i = '0;
  izh_param_t in_p = '0;
  logic       out_valid;
  logic [7:0] out_tag;
  state_t     out_v, out_u;
  logic       out_spike;

  always #5 clk = ~clk;

  izh_core #(.DT_SHIFT(DT_SHIFT), .TAG_W(8)) dut (
    .clk       (clk),
    .rst       (rst),
    .in_valid  (in_valid),
    .in_tag    (in_tag),
    .in_v      (in_v),
    .in_u      (in_u),
    .in_i      (in_i),
    .in_p      (in_p),
    .out_valid (out_valid),
    .out_tag   (out_tag),
    .out_v     (out_v),
    .out_u     (out_u),
    .out_spike (out_spike)
  );

  izh_type_t  types [NT];
  izh_param_t prm   [NT];

  longint hw_v [NT], hw_u [NT];
  longint ex_v [NT], ex_u [NT];
  bit     ex_s [NT], rl_s [NT];
  real    rv   [NT], ru   [NT];
  int     n_fx [NT], n_rl [NT];
  real    t_fx [NT][MAXSP], t_rl [NT][MAXSP];
  int     got;
  int     errors;
  int     fd;

  initial begin
    types[0] = '{"RS",  0.02, 0.20, -65.0, 8.00, 10.0};
    types[1] = '{"IB",  0.02, 0.20, -55.0, 4.00, 10.0};
    types[2] = '{"CH",  0.02, 0.20, -50.0, 2.00, 10.0};
    types[3] = '{"FS",  0.10, 0.20, -65.0, 2.00, 10.0};
    types[4] = '{"LTS", 0.02, 0.25, -65.0, 2.00, 10.0};
    types[5] = '{"TC",  0.02, 0.25, -65.0, 0.05, 10.0};
    types[6] = '{"RZ",  0.10, 0.26, -65.0, 2.00, 10.0};
  end

  always @(posedge clk) begin
    if (out_valid) begin
      int k;
      k = out_tag;
      if (longint'(out_v) != ex_v[k] || longint'(out_u) != ex_u[k] || out_spike != ex_s[k]) begin
        errors++;
        if (errors <= 10)
          $display("MISMATCH %s: hw v=%0d u=%0d s=%0b exp v=%0d u=%0d s=%0b",
                   types[k].name, out_v, out_u, out_spike, ex_v[k], ex_u[k], ex_s[k]);
      end
      hw_v[k] = out_v;
      hw_u[k] = out_u;
      got++;
    end
  end

  task automatic run_step(input int step);
    real    t, cur;
    bit     sp;
    longint vo, uo;
    int     cyc;
    t   = step * DT;
    got = 0;
    for (int k = 0; k < NT; k++) begin
      cur = (t >= T_ON_MS) ? types[k].i : 0.0;
      fx_step(DT_SHIFT, hw_v[k], hw_u[k], to_fx(cur, FRAC), prm[k], vo, uo, sp);
      ex_v[k] = vo;
      ex_u[k] = uo;
      ex_s[k] = sp;
      if (sp && n_fx[k] < MAXSP) t_fx[k][n_fx[k]++] = t + DT;
      real_step(DT, types[k].a, types[k].b, types[k].c, types[k].d, cur, rv[k], ru[k], rl_s[k]);
      if (rl_s[k] && n_rl[k] < MAXSP) t_rl[k][n_rl[k]++] = t + DT;
      @(posedge clk);
      in_valid <= 1'b1;
      in_tag   <= k;
      in_v     <= state_t'(hw_v[k]);
      in_u     <= state_t'(hw_u[k]);
      in_i     <= state_t'(to_fx(cur, FRAC));
      in_p     <= prm[k];
    end
    @(posedge clk);
    in_valid <= 1'b0;
    cyc = 0;
    while (got < NT) begin
      @(posedge clk);
      cyc++;
      if (cyc > 100) $fatal(1, "core timeout");
    end
  endtask

  initial begin
    errors    = 0;
    #1;
    for (int k = 0; k < NT; k++) begin
      prm[k]  = make_param(types[k].a, types[k].b, types[k].c, types[k].d);
      rv[k]   = -70.0;
      ru[k]   = types[k].b * -70.0;
      hw_v[k] = to_fx(rv[k], FRAC);
      hw_u[k] = to_fx(ru[k], FRAC);
      n_fx[k] = 0;
      n_rl[k] = 0;
    end
    fd = $fopen(CSV, "w");
    $fwrite(fd, "t");
    for (int k = 0; k < NT; k++) $fwrite(fd, ",%s_fx,%s_real", types[k].name, types[k].name);
    $fwrite(fd, "\n");

    repeat (4) @(posedge clk);
    rst <= 1'b0;
    repeat (2) @(posedge clk);

    for (int s = 0; s < STEPS; s++) begin
      run_step(s);
      $fwrite(fd, "%0.4f", (s + 1) * DT);
      for (int k = 0; k < NT; k++)
        $fwrite(fd, ",%0.5f,%0.5f", ex_s[k] ? 30.0 : from_fx(hw_v[k], FRAC), rl_s[k] ? 30.0 : rv[k]);
      $fwrite(fd, "\n");
    end
    $fclose(fd);

    $display("----------------------------------------------------------------");
    $display("DT = %0.4f ms, T = %0d ms, bit-exact mismatches = %0d", DT, T_MS, errors);
    $display("type  spikes_fx spikes_real  first_fx  first_real  rate_err%%");
    for (int k = 0; k < NT; k++) begin
      real f1, f2, re;
      int  df;
      f1 = (n_fx[k] > 0) ? t_fx[k][0] : -1.0;
      f2 = (n_rl[k] > 0) ? t_rl[k][0] : -1.0;
      re = (n_rl[k] > 0) ? 100.0 * (n_fx[k] - n_rl[k]) / n_rl[k] : 0.0;
      df = (n_fx[k] > n_rl[k]) ? n_fx[k] - n_rl[k] : n_rl[k] - n_fx[k];
      $display("%-4s  %9d %11d  %8.2f  %10.2f  %8.2f", types[k].name, n_fx[k], n_rl[k], f1, f2, re);
      if (n_fx[k] == 0 || n_rl[k] == 0) begin
        $display("ERROR: %s has no spikes", types[k].name);
        errors++;
      end else if (df > 2 && df * 20 > n_rl[k]) begin
        $display("ERROR: %s spike count deviates from float model", types[k].name);
        errors++;
      end
    end
    if (errors == 0) $display("TEST PASSED");
    else             $display("TEST FAILED, errors = %0d", errors);
    $finish;
  end

endmodule
