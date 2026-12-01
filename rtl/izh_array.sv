module izh_array
  import izh_pkg::*;
#(
  parameter int N        = 256,
  parameter int DT_SHIFT = 1,
  parameter int AW       = (N > 1) ? $clog2(N) : 1
)(
  input  logic          clk,
  input  logic          rst,

  input  logic          cfg_we,
  input  logic [AW-1:0] cfg_addr,
  input  izh_param_t    cfg_param,
  input  state_t        cfg_v,
  input  state_t        cfg_u,

  input  logic          step,
  output logic          busy,
  output logic          done,

  output logic          cur_re,
  output logic [AW-1:0] cur_addr,
  input  state_t        cur_data,

  output logic          nrn_valid,
  output logic [AW-1:0] nrn_idx,
  output logic          nrn_spike,
  output state_t        nrn_v,
  output state_t        nrn_u
);

  localparam int            LAST_I = N - 1;
  localparam logic [AW-1:0] LAST   = LAST_I[AW-1:0];

  logic          rd_active;
  logic [AW-1:0] rd_idx;
  logic          core_in_valid;
  logic [AW-1:0] core_in_tag;

  logic [STATE_W-1:0] st_rdata, st_wdata;
  logic [AW-1:0]      st_waddr;
  logic               st_we;
  izh_param_t         prm_rdata;

  logic          core_out_valid;
  logic [AW-1:0] core_out_tag;
  state_t        core_out_v, core_out_u;
  logic          core_out_spike;

  logic cfg_ok;

  assign cfg_ok   = cfg_we && !busy;
  assign cur_re   = rd_active;
  assign cur_addr = rd_idx;

  always_ff @(posedge clk) begin
    if (rst) begin
      busy          <= 1'b0;
      done          <= 1'b0;
      rd_active     <= 1'b0;
      rd_idx        <= '0;
      core_in_valid <= 1'b0;
    end else begin
      done          <= 1'b0;
      core_in_valid <= rd_active;
      if (step && !busy) begin
        busy      <= 1'b1;
        rd_active <= 1'b1;
        rd_idx    <= '0;
      end else if (rd_active) begin
        if (rd_idx == LAST)
          rd_active <= 1'b0;
        else
          rd_idx <= rd_idx + 1'b1;
      end
      if (core_out_valid && core_out_tag == LAST) begin
        busy <= 1'b0;
        done <= 1'b1;
      end
    end
  end

  always_ff @(posedge clk)
    core_in_tag <= rd_idx;

  assign st_we    = core_out_valid || cfg_ok;
  assign st_waddr = core_out_valid ? core_out_tag : cfg_addr;
  assign st_wdata = core_out_valid ? {core_out_v, core_out_u} : {cfg_v, cfg_u};

  sdp_ram #(.DW(STATE_W), .DEPTH(N), .AW(AW)) u_state_ram (
    .clk   (clk),
    .we    (st_we),
    .waddr (st_waddr),
    .wdata (st_wdata),
    .raddr (rd_idx),
    .rdata (st_rdata)
  );

  sdp_ram #(.DW(PARAM_W), .DEPTH(N), .AW(AW)) u_param_ram (
    .clk   (clk),
    .we    (cfg_ok),
    .waddr (cfg_addr),
    .wdata (cfg_param),
    .raddr (rd_idx),
    .rdata (prm_rdata)
  );

  izh_core #(.DT_SHIFT(DT_SHIFT), .TAG_W(AW)) u_core (
    .clk       (clk),
    .rst       (rst),
    .in_valid  (core_in_valid),
    .in_tag    (core_in_tag),
    .in_v      (state_t'(st_rdata[STATE_W-1:W])),
    .in_u      (state_t'(st_rdata[W-1:0])),
    .in_i      (cur_data),
    .in_p      (prm_rdata),
    .out_valid (core_out_valid),
    .out_tag   (core_out_tag),
    .out_v     (core_out_v),
    .out_u     (core_out_u),
    .out_spike (core_out_spike)
  );

  assign nrn_valid = core_out_valid;
  assign nrn_idx   = core_out_tag;
  assign nrn_spike = core_out_spike;
  assign nrn_v     = core_out_v;
  assign nrn_u     = core_out_u;

endmodule
