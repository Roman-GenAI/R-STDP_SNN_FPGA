module xorshift32 #(
  parameter logic [31:0] SEED = 32'h2545_F491
)(
  input  logic        clk,
  input  logic        rst,
  input  logic        en,
  output logic [31:0] q
);

  logic [31:0] x1, x2, x3;

  assign x1 = q  ^ (q  << 13);
  assign x2 = x1 ^ (x1 >> 17);
  assign x3 = x2 ^ (x2 << 5);

  always_ff @(posedge clk) begin
    if (rst)
      q <= SEED;
    else if (en)
      q <= x3;
  end

endmodule
