`timescale 1ns/1ps

module tb_izh_net;

  import izh_pkg::*;
  import izh_ref_pkg::*;

  parameter int N         = 64;
  parameter int LANES     = 8;
  parameter int DT_SHIFT  = 1;
  parameter int STEPS     = 1500;
  parameter int SEED      = 1;
  parameter int CONN      = 30;
  parameter int ETA_SHIFT = 4;
  parameter int UPD_LOG2  = 2;
  parameter int CHECK_EVERY = 10;

  localparam int AW      = (N > 1) ? $clog2(N) : 1;
  localparam int NE      = (N * 4) / 5;
  localparam int NB      = N / LANES;
  localparam int NS      = N * NB;
  localparam int A_PLUS  = 16384;
  localparam int A_MINUS = 24576;
  localparam int W_MAX   = 4 <<< SW_FRAC;

  logic          clk = 1'b0;
  logic          rst = 1'b1;
  logic          cfg_we = 1'b0;
  logic [AW-1:0] cfg_addr = '0;
  izh_param_t    cfg_param = '0;
  state_t        cfg_v = '0, cfg_u = '0;
  logic          syn_we = 1'b0;
  logic [AW-1:0] syn_pre = '0, syn_post = '0;
  syn_w_t        syn_w = '0;
  logic          syn_plastic = 1'b0;
  logic          da_we = 1'b0;
  da_t           da_val = '0;
  da_t           da_level;
  logic          step = 1'b0;
  logic          busy, done;
  logic          ext_re;
  logic [AW-1:0] ext_addr;
  state_t        ext_data;
  logic          nrn_valid;
  logic [AW-1:0] nrn_idx;
  logic          nrn_spike;
  state_t        nrn_v, nrn_u;

  always #5 clk = ~clk;

  izh_net #(
    .N         (N),
    .LANES     (LANES),
    .DT_SHIFT  (DT_SHIFT),
    .A_PLUS    (A_PLUS),
    .A_MINUS   (A_MINUS),
    .ETA_SHIFT (ETA_SHIFT),
    .UPD_LOG2  (UPD_LOG2),
    .W_MAX     (W_MAX)
  ) dut (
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
    .da_val      (da_val),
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

  net_model m;
  longint   ext [];
  int       errors = 0;
  int       exp_idx, n_spk, n_plastic, n_at_max, n_at_zero, n_da;
  int       cyc, step_cycles;
  real      w_sum0, w_sum1;
  event     peek_ev;
  syn_t     hw_syn [LANES][NS];

  for (genvar gk = 0; gk < LANES; gk++) begin : g_peek
    always @(peek_ev)
      for (int a = 0; a < NS; a++)
        hw_syn[gk][a] = dut.g_lane[gk].u_syn_ram.mem[a];
  end

  always @(posedge clk)
    ext_data <= ext_re ? state_t'(ext[ext_addr]) : state_t'(0);

  always @(posedge clk) begin
    cyc++;
    if (nrn_valid) begin
      if (nrn_idx != exp_idx || longint'(nrn_v) != m.v[nrn_idx] || longint'(nrn_u) != m.u[nrn_idx] ||
          nrn_spike != m.s[nrn_idx]) begin
        errors++;
        if (errors <= 10)
          $display("NRN MISMATCH idx=%0d exp_idx=%0d: hw v=%0d u=%0d s=%0b model v=%0d u=%0d s=%0b",
                   nrn_idx, exp_idx, nrn_v, nrn_u, nrn_spike, m.v[nrn_idx], m.u[nrn_idx], m.s[nrn_idx]);
      end
      exp_idx++;
    end
  end

  function automatic real urand();
    return real'($urandom) / 4294967296.0;
  endfunction

  function automatic real nrand();
    real r;
    r = 0.0;
    for (int k = 0; k < 12; k++) r += urand();
    return r - 6.0;
  endfunction

  task automatic syn_write(input int pre, input int post, input longint wv, input bit pl);
    @(posedge clk);
    syn_we      <= 1'b1;
    syn_pre     <= pre;
    syn_post    <= post;
    syn_w       <= syn_w_t'(wv);
    syn_plastic <= pl;
    @(posedge clk);
    syn_we      <= 1'b0;
  endtask

  task automatic nrn_write(input int idx, input izh_param_t p, input longint v0, input longint u0);
    @(posedge clk);
    cfg_we    <= 1'b1;
    cfg_addr  <= idx;
    cfg_param <= p;
    cfg_v     <= state_t'(v0);
    cfg_u     <= state_t'(u0);
    @(posedge clk);
    cfg_we    <= 1'b0;
  endtask

  task automatic da_write(input longint val);
    @(posedge clk);
    da_we  <= 1'b1;
    da_val <= da_t'(val);
    @(posedge clk);
    da_we  <= 1'b0;
  endtask

  task automatic check_state(input int st, input bit full);
    -> peek_ev;
    #1;
    if (longint'(dut.da) != m.da) begin
      errors++;
      if (errors <= 10) $display("DA MISMATCH step %0d: hw %0d model %0d", st, dut.da, m.da);
    end
    for (int j = 0; j < N; j++) begin
      logic [2*EW:0] tr;
      tr = dut.u_trace_ram.mem[j];
      if (tr[2*EW] != m.s[j] || longint'(elig_t'(tr[2*EW-1:EW])) != m.x[j] || longint'(elig_t'(tr[EW-1:0])) != m.y[j] ||
          longint'(state_t'(dut.u_isyn_ram.mem[j])) != m.isyn[j]) begin
        errors++;
        if (errors <= 10)
          $display("TRACE MISMATCH step %0d n=%0d: hw s=%0b x=%0d y=%0d i=%0d model s=%0b x=%0d y=%0d i=%0d", st, j,
                   tr[2*EW], elig_t'(tr[2*EW-1:EW]), elig_t'(tr[EW-1:0]), state_t'(dut.u_isyn_ram.mem[j]),
                   m.s[j], m.x[j], m.y[j], m.isyn[j]);
      end
    end
    if (full) begin
      for (int j = 0; j < N; j++) begin
        for (int i = 0; i < N; i++) begin
          syn_t h;
          h = hw_syn[i % LANES][j * NB + i / LANES];
          if (h.p != m.p[j][i] || longint'(h.w) != m.w[j][i] || longint'(h.c) != m.c[j][i]) begin
            errors++;
            if (errors <= 10)
              $display("SYN MISMATCH step %0d %0d->%0d: hw p=%0b w=%0d c=%0d model p=%0b w=%0d c=%0d", st, i, j,
                       h.p, h.w, h.c, m.p[j][i], m.w[j][i], m.c[j][i]);
          end
        end
      end
    end
  endtask

  function automatic real weight_sum();
    real s;
    s = 0.0;
    for (int j = 0; j < N; j++)
      for (int i = 0; i < NE; i++)
        if (m.p[j][i]) s += from_fx(m.w[j][i], SW_FRAC);
    return s;
  endfunction

  initial begin
    real r, a, b, c, d;
    int  t0;
    void'($urandom(SEED));
    m   = new(N, DT_SHIFT, A_PLUS, A_MINUS, 20, 20, 1000, 200, ETA_SHIFT, W_MAX, UPD_LOG2);
    ext = new[N];
    cyc = 0;

    repeat (4) @(posedge clk);
    rst <= 1'b0;
    @(posedge clk);
    t0 = cyc;
    while (busy) @(posedge clk);
    $display("clear: %0d cycles", cyc - t0);

    for (int k = 0; k < N; k++) begin
      izh_param_t pr;
      r = urand();
      if (k < NE) begin
        a = 0.02; b = 0.2; c = -65.0 + 15.0 * r * r; d = 8.0 - 6.0 * r * r;
      end else begin
        a = 0.02 + 0.08 * r; b = 0.25 - 0.05 * r; c = -65.0; d = 2.0;
      end
      pr = make_param(a, b, c, d);
      m.set_neuron(k, pr, to_fx(-65.0, FRAC), to_fx(-65.0 * b, FRAC));
      nrn_write(k, pr, m.v[k], m.u[k]);
    end

    n_plastic = 0;
    for (int j = 0; j < N; j++) begin
      for (int i = 0; i < N; i++) begin
        longint wv;
        bit     pl;
        if (i == j || $urandom_range(0, 99) >= CONN) continue;
        if (i < NE) begin
          wv = to_fx(3.0 * urand(), SW_FRAC);
          pl = ($urandom_range(0, 9) != 0);
        end else begin
          wv = to_fx(-3.0 * urand(), SW_FRAC);
          pl = 1'b0;
        end
        if (i == 1 && j == 0) wv = to_fx(-16.0, SW_FRAC);
        if (i == 2 && j == 0) wv = to_fx(15.99, SW_FRAC);
        m.set_syn(i, j, wv, pl);
        syn_write(i, j, wv, pl);
        n_plastic += pl;
      end
    end
    $display("N = %0d, LANES = %0d, UPD_LOG2 = %0d, synapses: %0d plastic", N, LANES, UPD_LOG2, n_plastic);
    repeat (4) @(posedge clk);
    check_state(-1, 1'b1);
    w_sum0 = weight_sum();

    n_spk = 0; n_da = 0; step_cycles = 0;
    for (int st = 0; st < STEPS; st++) begin
      for (int k = 0; k < N; k++) begin
        if (k == 3)
          ext[k] = to_fx(400.0, FRAC);
        else
          ext[k] = to_fx((k < NE ? 5.0 : 2.0) * nrand() + 1.0, FRAC);
      end

      if ($urandom_range(0, 15) == 0) begin
        longint dv;
        int     np;
        np = $urandom_range(1, 3);
        for (int q = 0; q < np; q++) begin
          dv = to_fx(-0.5 + 1.5 * urand(), DA_FRAC);
          if (st % 250 == 7) dv = to_fx(1.99, DA_FRAC);
          m.add_da(dv);
          da_write(dv);
          n_da++;
        end
      end

      m.step(ext);
      for (int k = 0; k < N; k++) n_spk += m.s[k];
      exp_idx = 0;

      repeat ($urandom_range(0, 3)) @(posedge clk);
      step <= 1'b1;
      @(posedge clk);
      step <= 1'b0;
      t0 = cyc;

      if (st % 37 == 3) begin
        @(posedge clk);
        syn_we      <= 1'b1;
        syn_pre     <= 5;
        syn_post    <= 6;
        syn_w       <= '1;
        syn_plastic <= 1'b1;
        cfg_we      <= 1'b1;
        cfg_addr    <= 7;
        cfg_param   <= '1;
        step        <= 1'b1;
        @(posedge clk);
        syn_we      <= 1'b0;
        cfg_we      <= 1'b0;
        step        <= 1'b0;
      end

      while (!done) @(posedge clk);
      step_cycles = cyc - t0;
      if (exp_idx != N) begin
        errors++;
        $display("ERROR: step %0d produced %0d neuron outputs", st, exp_idx);
      end
      check_state(st, (st % CHECK_EVERY == 0) || (st == STEPS - 1));
    end

    w_sum1 = weight_sum();
    n_at_max = 0; n_at_zero = 0;
    for (int j = 0; j < N; j++)
      for (int i = 0; i < N; i++)
        if (m.p[j][i]) begin
          if (m.w[j][i] == W_MAX) n_at_max++;
          if (m.w[j][i] == 0)     n_at_zero++;
        end

    $display("----------------------------------------------------------------");
    $display("steps = %0d, step = %0d cycles, rate = %0.2f Hz, da pulses = %0d",
             STEPS, step_cycles, n_spk * 1000.0 * (2.0 ** DT_SHIFT) / (STEPS * N), n_da);
    $display("plastic weight sum: %0.2f -> %0.2f, at max = %0d, at zero = %0d",
             w_sum0, w_sum1, n_at_max, n_at_zero);
    if (w_sum0 == w_sum1) begin
      errors++;
      $display("ERROR: weights did not change");
    end
    if (errors == 0) $display("TEST PASSED");
    else             $display("TEST FAILED, errors = %0d", errors);
    $finish;
  end

endmodule
