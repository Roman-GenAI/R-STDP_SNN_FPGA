module cartpole
  import cp_pkg::*;
#(
  parameter int B_TH = 0,
  parameter int B_X  = 0,
  parameter int B_V  = 0,
  parameter int K_R  = 0
)(
  input  logic          clk,
  input  logic          rst,
  input  logic          start,
  input  logic          init,
  input  logic          act,
  input  logic [CF-1:0] u0,
  input  logic [CF-1:0] u1,
  input  logic [CF-1:0] u2,
  input  logic [CF-1:0] u3,
  output logic          busy,
  output logic          done,
  output cp_t           x,
  output cp_t           xd,
  output cp_t           th,
  output cp_t           thd,
  output cp_t           r,
  output logic          fail
);

  localparam int DVW  = CW + CF;
  localparam int PW   = 2 * CW;
  localparam int CNTW = $clog2(DVW + 1);

  localparam int                   CP_MAX_I = (1 <<< (CW - 1)) - 1;
  localparam int                   CP_MIN_I = -(1 <<< (CW - 1));
  localparam cp_t                  CP_MAX  = CP_MAX_I[CW-1:0];
  localparam cp_t                  CP_MIN  = CP_MIN_I[CW-1:0];
  localparam cp_t                  F_MT    = F_MT_I[CW-1:0];
  localparam cp_t                  X_LIM   = X_LIM_I[CW-1:0];
  localparam cp_t                  TH_LIM  = TH_LIM_I[CW-1:0];
  localparam logic signed [PW-1:0] M_HALF  = 1 <<< (CF - 1);
  localparam logic [CNTW-1:0]      DV_LAST = CNTW'(DVW - 1);

  function automatic cp_t sat_p(input logic signed [PW-1:0] v);
    if (v > CP_MAX)
      return CP_MAX;
    else if (v < CP_MIN)
      return CP_MIN;
    else
      return v[CW-1:0];
  endfunction

  function automatic cp_t sat_q(input logic signed [DVW+1:0] v);
    if (v > CP_MAX)
      return CP_MAX;
    else if (v < CP_MIN)
      return CP_MIN;
    else
      return v[CW-1:0];
  endfunction

  typedef enum logic [2:0] {S_IDLE, S_READ, S_EXEC, S_DIV, S_WB} st_e;

  st_e        st;
  logic [6:0] pc;
  ins_t       ins;
  cp_t        rf [32];
  cp_t        opa, opb;
  logic signed [PW-1:0] prod;

  logic [DVW-1:0]  dvd, quo;
  logic [CW:0]     rem, dvs;
  logic            neg;
  logic [CNTW-1:0] dcnt;
  logic [CW+1:0]   rem_t;
  logic            q_bit;

  function automatic cp_t rd(input logic [5:0] k);
    case (k)
      R_KBTH:  return cp_t'(B_TH);
      R_KBX:   return cp_t'(B_X);
      R_KBV:   return cp_t'(B_V);
      R_KR:    return cp_t'(K_R);
      default: return k[5] ? const_val(k[3:0]) : rf[k[4:0]];
    endcase
  endfunction

  assign ins   = prog(pc);
  assign busy  = (st != S_IDLE);
  assign x     = rf[R_X[4:0]];
  assign xd    = rf[R_XD[4:0]];
  assign th    = rf[R_TH[4:0]];
  assign thd   = rf[R_THD[4:0]];
  assign r     = rf[R_R[4:0]];
  assign fail  = (x > X_LIM) || (x < -X_LIM) || (th > TH_LIM) || (th < -TH_LIM);
  assign rem_t = {rem, dvd[DVW-1]};
  assign q_bit = (rem_t >= {1'b0, dvs});

  logic signed [PW-1:0] res, opa_w;
  logic [CW:0]          rem_s;

  assign opa_w = opa;
  assign rem_s = rem_t[CW:0] - dvs;
  logic signed [DVW+1:0] qs;

  assign qs = neg ? -$signed({2'b00, quo}) : $signed({2'b00, quo});

  always_comb begin
    case (ins.op)
      OP_MUL:  res = (prod + M_HALF) >>> CF;
      OP_ADD:  res = opa + opb;
      OP_SUB:  res = opa - opb;
      OP_ABS:  res = opa_w[PW-1] ? -opa_w : opa_w;
      default: res = '0;
    endcase
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      st   <= S_IDLE;
      pc   <= '0;
      done <= 1'b0;
      for (int k = 0; k < 32; k++)
        rf[k] <= '0;
    end else begin
      done <= 1'b0;
      case (st)
        S_IDLE: begin
          if (start) begin
            st <= S_READ;
            if (init) begin
              pc            <= 7'(PC_INIT);
              rf[R_U0[4:0]] <= cp_t'({1'b0, u0});
              rf[R_U1[4:0]] <= cp_t'({1'b0, u1});
              rf[R_U2[4:0]] <= cp_t'({1'b0, u2});
              rf[R_U3[4:0]] <= cp_t'({1'b0, u3});
            end else begin
              pc            <= 7'(PC_STEP);
              rf[R_FM[4:0]] <= act ? F_MT : -F_MT;
            end
          end
        end
        S_READ: begin
          if (ins.op == OP_END) begin
            st   <= S_IDLE;
            done <= 1'b1;
          end else begin
            opa <= rd(ins.a);
            opb <= rd(ins.b);
            st  <= S_EXEC;
          end
        end
        S_EXEC: begin
          prod <= opa * opb;
          if (ins.op == OP_DIV) begin
            dvd  <= {(opa[CW-1] ? -opa : opa), {CF{1'b0}}};
            dvs  <= {1'b0, (opb[CW-1] ? -opb : opb)};
            neg  <= opa[CW-1] ^ opb[CW-1];
            rem  <= '0;
            dcnt <= '0;
            st   <= S_DIV;
          end else begin
            st <= S_WB;
          end
        end
        S_DIV: begin
          rem  <= q_bit ? rem_s : rem_t[CW:0];
          dvd  <= {dvd[DVW-2:0], 1'b0};
          quo  <= {quo[DVW-2:0], q_bit};
          dcnt <= dcnt + 1'b1;
          if (dcnt == DV_LAST)
            st <= S_WB;
        end
        default: begin
          rf[ins.d[4:0]] <= (ins.op == OP_DIV) ? sat_q(qs) : sat_p(res);
          pc             <= pc + 1'b1;
          st             <= S_READ;
        end
      endcase
    end
  end

endmodule
