`timescale 1ns/1ps

module tb_rstdp;

  import izh_pkg::*;
  import izh_ref_pkg::*;

  parameter string CSV      = "rstdp.csv";
  parameter int    TRIALS   = 20;
  parameter int    DELAY_MS = 150;

  localparam int N        = 8;
  localparam int LANES    = 8;
  localparam int DT_SHIFT = 1;
  localparam int AW       = 3;
  localparam int A_PLUS   = 16384;
  localparam int A_MINUS  = 24576;
  localparam int TAU_P    = 20;
  localparam int TAU_C    = 1000;
  localparam int ETA      = 11;
  localparam int UPD      = 4;
  localparam int W_MAX    = 4 <<< SW_FRAC;
  localparam int PAIR     = 10;
  localparam int PERIOD   = 600;
  localparam int REWARD   = PAIR + DELAY_MS * 2;
  localparam int DECAY    = 2000;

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
    .TAU_PLUS  (TAU_P),
    .TAU_MINUS (TAU_P),
    .TAU_C     (TAU_C),
    .ETA_SHIFT (ETA),
    .UPD_LOG2  (UPD),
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
  int       fd, t;
  event     peek_ev;
  syn_t     hw [LANES][N];
  bit       hw_spk [N];

  for (genvar gk = 0; gk < LANES; gk++) begin : g_peek
    always @(peek_ev)
      for (int a = 0; a < N; a++)
        hw[gk][a] = dut.g_lane[gk].u_syn_ram.mem[a];
  end

  always @(posedge clk)
    ext_data <= ext_re ? state_t'(ext[ext_addr]) : state_t'(0);

  always @(posedge clk)
    if (nrn_valid) hw_spk[nrn_idx] = nrn_spike;

  function automatic real wr(input int pre, input int post);
    return from_fx(longint'(hw[pre][post].w), SW_FRAC);
  endfunction

  function automatic real cr(input int pre, input int post);
    return from_fx(longint'(hw[pre][post].c), E_FRAC);
  endfunction

  task automatic syn_write(input int pre, input int post, input real wv);
    m.set_syn(pre, post, to_fx(wv, SW_FRAC), 1'b1);
    @(posedge clk);
    syn_we      <= 1'b1;
    syn_pre     <= pre;
    syn_post    <= post;
    syn_w       <= syn_w_t'(to_fx(wv, SW_FRAC));
    syn_plastic <= 1'b1;
    @(posedge clk);
    syn_we      <= 1'b0;
  endtask

  task automatic do_step(input int fire_mask, input real da);
    for (int k = 0; k < N; k++)
      ext[k] = fire_mask[k] ? to_fx(400.0, FRAC) : 0;
    if (da != 0.0) begin
      m.add_da(to_fx(da, DA_FRAC));
      @(posedge clk);
      da_we  <= 1'b1;
      da_val <= da_t'(to_fx(da, DA_FRAC));
      @(posedge clk);
      da_we  <= 1'b0;
    end
    m.step(ext);
    @(posedge clk);
    step <= 1'b1;
    @(posedge clk);
    step <= 1'b0;
    while (!done) @(posedge clk);
    -> peek_ev;
    #1;
    for (int k = 0; k < N; k++)
      if (hw_spk[k] != fire_mask[k]) begin
        errors++;
        if (errors <= 10) $display("ERROR t=%0d: neuron %0d spike=%0b expected %0b", t, k, hw_spk[k], fire_mask[k]);
      end
    $fwrite(fd, "%0.1f,%0.5f,%0.5f,%0.5f,%0.5f,%0.5f,%0.5f\n", t * 0.5,
            wr(0, 1), wr(2, 3), wr(6, 7), cr(0, 1), cr(2, 3), from_fx(longint'(dut.da), DA_FRAC));
    t++;
  endtask

  function automatic void expect_near(input string what, input real got, input real exp, input real tol);
    real err;
    err = (exp != 0.0) ? (got - exp) / exp : got;
    if (err < 0.0) err = -err;
    $display("%-28s got %9.5f expected %9.5f  (%0.2f %%)", what, got, exp, err * 100.0);
    if (err > tol) begin
      errors++;
      $display("ERROR: %s out of tolerance", what);
    end
  endfunction

  initial begin
    real c01, c23, kc, w01_0, w23_0, w45_0, w67_0;
    int  trial_mask;
    m   = new(N, DT_SHIFT, A_PLUS, A_MINUS, TAU_P, TAU_P, TAU_C, 200, ETA, W_MAX, UPD);
    ext = new[N];
    t   = 0;
    fd  = $fopen(CSV, "w");
    $fwrite(fd, "t,w01,w23,w67,c01,c23,da\n");

    repeat (4) @(posedge clk);
    rst <= 1'b0;
    @(posedge clk);
    while (busy) @(posedge clk);

    for (int k = 0; k < N; k++) begin
      izh_param_t pr;
      pr = make_param(0.02, 0.2, -65.0, 8.0);
      m.set_neuron(k, pr, to_fx(-65.0, FRAC), to_fx(-13.0, FRAC));
      @(posedge clk);
      cfg_we    <= 1'b1;
      cfg_addr  <= k;
      cfg_param <= pr;
      cfg_v     <= state_t'(to_fx(-65.0, FRAC));
      cfg_u     <= state_t'(to_fx(-13.0, FRAC));
      @(posedge clk);
      cfg_we    <= 1'b0;
    end

    syn_write(0, 1, 1.0);
    syn_write(2, 3, 1.0);
    syn_write(4, 5, 1.0);
    syn_write(6, 7, 1.0);
    repeat (4) @(posedge clk);
    -> peek_ev;
    #1;
    w01_0 = wr(0, 1); w23_0 = wr(2, 3); w45_0 = wr(4, 5); w67_0 = wr(6, 7);

    $display("---- phase A: single pairing, no reward ----");
    for (int s = 0; s <= PAIR + DECAY; s++)
      do_step((s == 0) ? 8'b0100_1001 : (s == PAIR) ? 8'b0000_0110 : 8'b0, 0.0);
    c01 = cr(0, 1);
    c23 = cr(2, 3);
    kc  = (real'(decay_k(TAU_C, DT_SHIFT, UPD)) / 131072.0) ** (2.0 ** (-UPD));
    expect_near("c(0->1) after 1 s", c01, (A_PLUS / 16384.0) * $exp(-5.0 / TAU_P) * (kc ** DECAY), 0.03);
    expect_near("c(2->3) after 1 s", c23, -(A_MINUS / 16384.0) * $exp(-5.0 / TAU_P) * (kc ** DECAY), 0.03);
    expect_near("decay ratio vs exp(-1)", (kc ** DECAY) / $exp(-1.0), 1.0, 0.02);
    if (wr(0, 1) != w01_0 || wr(2, 3) != w23_0 || wr(4, 5) != w45_0 || wr(6, 7) != w67_0) begin
      errors++;
      $display("ERROR: weights changed without reward");
    end

    $display("---- phase B: %0d trials, reward %0d ms after pairing ----", TRIALS, DELAY_MS);
    for (int tr = 0; tr < TRIALS; tr++)
      for (int s = 0; s < PERIOD; s++)
        do_step((s == 0) ? 8'b0100_1001 : (s == PAIR) ? 8'b0000_0110 : 8'b0, (s == REWARD) ? 0.5 : 0.0);

    $display("w(0->1) pre->post  : %0.4f -> %0.4f", w01_0, wr(0, 1));
    $display("w(2->3) post->pre  : %0.4f -> %0.4f", w23_0, wr(2, 3));
    $display("w(4->5) silent     : %0.4f -> %0.4f", w45_0, wr(4, 5));
    $display("w(6->7) pre only   : %0.4f -> %0.4f", w67_0, wr(6, 7));
    if (!(wr(0, 1) > w01_0 + 0.5)) begin errors++; $display("ERROR: pre->post not potentiated"); end
    if (!(wr(2, 3) < w23_0 - 0.5)) begin errors++; $display("ERROR: post->pre not depressed"); end
    if (wr(4, 5) != w45_0 || wr(6, 7) != w67_0) begin errors++; $display("ERROR: control synapses changed"); end

    for (int i = 0; i < N; i++)
      for (int j = 0; j < N; j++)
        if (longint'(hw[i][j].w) != m.w[j][i] || longint'(hw[i][j].c) != m.c[j][i]) begin
          errors++;
          $display("ERROR: %0d->%0d differs from model", i, j);
        end

    $fclose(fd);
    if (errors == 0) $display("TEST PASSED");
    else             $display("TEST FAILED, errors = %0d", errors);
    $finish;
  end

endmodule
