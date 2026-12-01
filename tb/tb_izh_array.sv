`timescale 1ns/1ps

module tb_izh_array;

  import izh_pkg::*;
  import izh_ref_pkg::*;

  parameter int N        = 100;
  parameter int NE       = 80;
  parameter int DT_SHIFT = 1;
  parameter int STEPS    = 2000;
  parameter int SEED     = 1;

  localparam int AW = (N > 1) ? $clog2(N) : 1;

  logic          clk = 1'b0;
  logic          rst = 1'b1;
  logic          cfg_we = 1'b0;
  logic [AW-1:0] cfg_addr = '0;
  izh_param_t    cfg_param = '0;
  state_t        cfg_v = '0, cfg_u = '0;
  logic          step = 1'b0;
  logic          busy, done;
  logic          cur_re;
  logic [AW-1:0] cur_addr;
  state_t        cur_data;
  logic          nrn_valid;
  logic [AW-1:0] nrn_idx;
  logic          nrn_spike;
  state_t        nrn_v, nrn_u;

  always #5 clk = ~clk;

  izh_array #(.N(N), .DT_SHIFT(DT_SHIFT)) dut (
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

  izh_param_t prm [N];
  longint     m_v [N], m_u [N];
  longint     cur [N];
  longint     e_v [N], e_u [N];
  bit         e_s [N];
  int         errors = 0;
  int         n_out, n_done, n_spk_e, n_spk_i, n_sat;
  int         exp_idx;

  always @(posedge clk)
    cur_data <= cur_re ? state_t'(cur[cur_addr]) : state_t'(0);

  always @(posedge clk) begin
    if (nrn_valid) begin
      if (nrn_idx != exp_idx) begin
        errors++;
        if (errors <= 10) $display("ORDER: got idx %0d expected %0d", nrn_idx, exp_idx);
      end
      if (longint'(nrn_v) != e_v[nrn_idx] || longint'(nrn_u) != e_u[nrn_idx] || nrn_spike != e_s[nrn_idx]) begin
        errors++;
        if (errors <= 10)
          $display("MISMATCH n=%0d: hw v=%0d u=%0d s=%0b exp v=%0d u=%0d s=%0b",
                   nrn_idx, nrn_v, nrn_u, nrn_spike, e_v[nrn_idx], e_u[nrn_idx], e_s[nrn_idx]);
      end
      exp_idx++;
      n_out++;
    end
    if (done) n_done++;
  end

  function automatic real urand();
    return real'($urandom) / 4294967296.0;
  endfunction

  function automatic real nrand();
    real s;
    s = 0.0;
    for (int k = 0; k < 12; k++) s += urand();
    return s - 6.0;
  endfunction

  task automatic cfg_write(input int idx, input izh_param_t p, input longint v, input longint u);
    @(posedge clk);
    cfg_we    <= 1'b1;
    cfg_addr  <= idx;
    cfg_param <= p;
    cfg_v     <= state_t'(v);
    cfg_u     <= state_t'(u);
    @(posedge clk);
    cfg_we    <= 1'b0;
  endtask

  initial begin
    real r, a, b, c, d;
    int  gap;
    void'($urandom(SEED));

    repeat (4) @(posedge clk);
    rst <= 1'b0;

    for (int k = 0; k < N; k++) begin
      r = urand();
      if (k < NE) begin
        a = 0.02;
        b = 0.2;
        c = -65.0 + 15.0 * r * r;
        d = 8.0 - 6.0 * r * r;
      end else begin
        a = 0.02 + 0.08 * r;
        b = 0.25 - 0.05 * r;
        c = -65.0;
        d = 2.0;
      end
      if (k == 3) begin
        a = 1.0;
        b = 1.99;
        c = 500.0;
        d = -500.0;
      end
      prm[k] = make_param(a, b, c, d);
      m_v[k] = to_fx(-65.0, FRAC);
      m_u[k] = to_fx(b * -65.0, FRAC);
      cfg_write(k, prm[k], m_v[k], m_u[k]);
    end

    n_out = 0; n_done = 0; n_spk_e = 0; n_spk_i = 0; n_sat = 0;

    for (int s = 0; s < STEPS; s++) begin
      for (int k = 0; k < N; k++) begin
        if (k == 0)
          cur[k] = to_fx(500.0, FRAC);
        else if (k == 1)
          cur[k] = to_fx(-500.0, FRAC);
        else if (k == 2)
          cur[k] = to_fx((s % 400 < 200) ? 400.0 : -400.0, FRAC);
        else
          cur[k] = to_fx((k < NE ? 5.0 : 2.0) * nrand(), FRAC);
      end
      for (int k = 0; k < N; k++) begin
        fx_step(DT_SHIFT, m_v[k], m_u[k], cur[k], prm[k], e_v[k], e_u[k], e_s[k]);
        if (e_s[k]) begin
          if (k < NE) n_spk_e++;
          else        n_spk_i++;
        end
        if (e_v[k] == STATE_MAX_I || e_v[k] == STATE_MIN_I || e_u[k] == STATE_MAX_I || e_u[k] == STATE_MIN_I)
          n_sat++;
      end
      exp_idx = 0;

      gap = $urandom_range(0, 3);
      repeat (gap) @(posedge clk);
      step <= 1'b1;
      @(posedge clk);
      step <= 1'b0;
      #1;
      if (!busy) begin
        errors++;
        $display("ERROR: busy not asserted at step %0d", s);
      end

      if (s % 97 == 5) begin
        @(posedge clk);
        cfg_we    <= 1'b1;
        cfg_addr  <= 5;
        cfg_param <= '1;
        cfg_v     <= '1;
        cfg_u     <= '1;
        @(posedge clk);
        cfg_we    <= 1'b0;
      end

      if (s % 13 == 0) begin
        step <= 1'b1;
        @(posedge clk);
        step <= 1'b0;
      end

      while (!done) @(posedge clk);
      if (exp_idx != N) begin
        errors++;
        $display("ERROR: step %0d produced %0d outputs", s, exp_idx);
      end
      for (int k = 0; k < N; k++) begin
        m_v[k] = e_v[k];
        m_u[k] = e_u[k];
      end
    end

    repeat (20) @(posedge clk);
    $display("----------------------------------------------------------------");
    $display("N = %0d, steps = %0d, outputs = %0d, done pulses = %0d", N, STEPS, n_out, n_done);
    $display("spikes exc = %0d (%0.2f Hz), inh = %0d (%0.2f Hz), saturated samples = %0d",
             n_spk_e, n_spk_e * 1000.0 * (2.0 ** DT_SHIFT) / (STEPS * NE),
             n_spk_i, n_spk_i * 1000.0 * (2.0 ** DT_SHIFT) / (STEPS * (N - NE)), n_sat);
    if (n_out != N * STEPS || n_done != STEPS) errors++;
    if (errors == 0) $display("TEST PASSED");
    else             $display("TEST FAILED, errors = %0d", errors);
    $finish;
  end

endmodule
