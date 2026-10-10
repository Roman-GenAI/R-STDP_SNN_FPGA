`timescale 1ns/1ps

module tb_cartpole;

  import cp_pkg::*;
  import cp_cfg_pkg::*;

  parameter string VEC = "cp_vec.txt";

  logic          clk = 1'b0;
  logic          rst = 1'b1;
  logic          start = 1'b0, init = 1'b0, act = 1'b0;
  logic [CF-1:0] u0, u1, u2, u3;
  logic          busy, done, fail;
  cp_t           x, xd, th, thd, r;

  always #5 clk = ~clk;

  cartpole #(.B_TH(B_TH), .B_X(B_X), .B_V(B_V), .K_R(K_R)) dut (
    .clk   (clk),
    .rst   (rst),
    .start (start),
    .init  (init),
    .act   (act),
    .u0    (u0),
    .u1    (u1),
    .u2    (u2),
    .u3    (u3),
    .busy  (busy),
    .done  (done),
    .x     (x),
    .xd    (xd),
    .th    (th),
    .thd   (thd),
    .r     (r),
    .fail  (fail)
  );

  task automatic run(input bit is_init, input bit a, output int cyc);
    @(posedge clk);
    start <= 1'b1;
    init  <= is_init;
    act   <= a;
    @(posedge clk);
    start <= 1'b0;
    cyc = 1;
    while (!done) begin
      @(posedge clk);
      cyc++;
    end
  endtask

  initial begin
    int    fd, n, errors, steps, cyc, code;
    string tag;
    longint e [7];
    errors = 0; steps = 0;
    fd = $fopen(VEC, "r");
    if (fd == 0) $fatal(1, "cannot open %s", VEC);
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    while (!$feof(fd)) begin
      code = $fscanf(fd, "%s", tag);
      if (code != 1) break;
      if (tag == "I") begin
        code = $fscanf(fd, "%d %d %d %d %d %d %d %d", u0, u1, u2, u3, e[0], e[1], e[2], e[3]);
        run(1'b1, 1'b0, cyc);
        if (x != e[0] || xd != e[1] || th != e[2] || thd != e[3]) begin
          errors++;
          if (errors <= 10) $display("INIT MISMATCH: hw %0d %0d %0d %0d exp %0d %0d %0d %0d", x, xd, th, thd, e[0], e[1], e[2], e[3]);
        end
      end else begin
        code = $fscanf(fd, "%d %d %d %d %d %d %d", act, e[0], e[1], e[2], e[3], e[4], e[5]);
        run(1'b0, act, cyc);
        steps++;
        if (x != e[0] || xd != e[1] || th != e[2] || thd != e[3] || r != e[4] || fail != e[5]) begin
          errors++;
          if (errors <= 10)
            $display("STEP %0d MISMATCH: hw %0d %0d %0d %0d r=%0d f=%0b exp %0d %0d %0d %0d r=%0d f=%0d", steps,
                     x, xd, th, thd, r, fail, e[0], e[1], e[2], e[3], e[4], e[5]);
        end
      end
    end
    $display("steps = %0d, cycles per step = %0d", steps, cyc);
    if (errors == 0 && steps > 0) $display("TEST PASSED");
    else                          $display("TEST FAILED, errors = %0d", errors);
    $finish;
  end

endmodule
