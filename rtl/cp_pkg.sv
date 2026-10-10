package cp_pkg;

  localparam int CW = 27;
  localparam int CF = 20;

  typedef logic signed [CW-1:0] cp_t;

  localparam logic [2:0] OP_END = 3'd0;
  localparam logic [2:0] OP_MUL = 3'd1;
  localparam logic [2:0] OP_ADD = 3'd2;
  localparam logic [2:0] OP_SUB = 3'd3;
  localparam logic [2:0] OP_ABS = 3'd4;
  localparam logic [2:0] OP_DIV = 3'd5;

  localparam logic [5:0] R_X = 6'd0;
  localparam logic [5:0] R_XD = 6'd1;
  localparam logic [5:0] R_TH = 6'd2;
  localparam logic [5:0] R_THD = 6'd3;
  localparam logic [5:0] R_FM = 6'd4;
  localparam logic [5:0] R_U0 = 6'd5;
  localparam logic [5:0] R_U1 = 6'd6;
  localparam logic [5:0] R_U2 = 6'd7;
  localparam logic [5:0] R_U3 = 6'd8;
  localparam logic [5:0] R_R = 6'd9;
  localparam logic [5:0] R_KBTH = 6'd42;
  localparam logic [5:0] R_KBX = 6'd43;
  localparam logic [5:0] R_KBV = 6'd44;
  localparam logic [5:0] R_KR = 6'd45;

  localparam int PC_STEP   = 0;
  localparam int PC_INIT   = 49;
  localparam int PROG_LEN  = 58;
  localparam int F_MT_I    = 9532509;
  localparam int X_LIM_I   = 2516582;
  localparam int TH_LIM_I  = 219613;

  typedef struct packed {
    logic [2:0] op;
    logic [5:0] d;
    logic [5:0] a;
    logic [5:0] b;
  } ins_t;

  function automatic ins_t prog(input logic [6:0] pc);
    case (pc)
      7'd0: return '{3'd1, 6'd10, 6'd2, 6'd2};
      7'd1: return '{3'd1, 6'd11, 6'd10, 6'd36};
      7'd2: return '{3'd3, 6'd11, 6'd35, 6'd11};
      7'd3: return '{3'd1, 6'd11, 6'd10, 6'd11};
      7'd4: return '{3'd3, 6'd11, 6'd33, 6'd11};
      7'd5: return '{3'd1, 6'd12, 6'd2, 6'd11};
      7'd6: return '{3'd1, 6'd13, 6'd10, 6'd37};
      7'd7: return '{3'd3, 6'd13, 6'd34, 6'd13};
      7'd8: return '{3'd1, 6'd13, 6'd10, 6'd13};
      7'd9: return '{3'd3, 6'd13, 6'd33, 6'd13};
      7'd10: return '{3'd1, 6'd14, 6'd3, 6'd3};
      7'd11: return '{3'd1, 6'd14, 6'd14, 6'd12};
      7'd12: return '{3'd1, 6'd14, 6'd14, 6'd39};
      7'd13: return '{3'd2, 6'd14, 6'd4, 6'd14};
      7'd14: return '{3'd1, 6'd15, 6'd38, 6'd12};
      7'd15: return '{3'd1, 6'd16, 6'd13, 6'd14};
      7'd16: return '{3'd3, 6'd15, 6'd15, 6'd16};
      7'd17: return '{3'd1, 6'd16, 6'd13, 6'd13};
      7'd18: return '{3'd1, 6'd16, 6'd16, 6'd39};
      7'd19: return '{3'd3, 6'd16, 6'd40, 6'd16};
      7'd20: return '{3'd5, 6'd17, 6'd15, 6'd16};
      7'd21: return '{3'd1, 6'd18, 6'd17, 6'd13};
      7'd22: return '{3'd1, 6'd18, 6'd18, 6'd39};
      7'd23: return '{3'd3, 6'd18, 6'd14, 6'd18};
      7'd24: return '{3'd1, 6'd19, 6'd42, 6'd3};
      7'd25: return '{3'd2, 6'd19, 6'd2, 6'd19};
      7'd26: return '{3'd1, 6'd20, 6'd43, 6'd0};
      7'd27: return '{3'd2, 6'd19, 6'd19, 6'd20};
      7'd28: return '{3'd1, 6'd20, 6'd44, 6'd1};
      7'd29: return '{3'd2, 6'd19, 6'd19, 6'd20};
      7'd30: return '{3'd4, 6'd19, 6'd19, 6'd32};
      7'd31: return '{3'd1, 6'd21, 6'd41, 6'd1};
      7'd32: return '{3'd2, 6'd0, 6'd0, 6'd21};
      7'd33: return '{3'd1, 6'd21, 6'd41, 6'd18};
      7'd34: return '{3'd2, 6'd1, 6'd1, 6'd21};
      7'd35: return '{3'd1, 6'd21, 6'd41, 6'd3};
      7'd36: return '{3'd2, 6'd2, 6'd2, 6'd21};
      7'd37: return '{3'd1, 6'd21, 6'd41, 6'd17};
      7'd38: return '{3'd2, 6'd3, 6'd3, 6'd21};
      7'd39: return '{3'd1, 6'd22, 6'd42, 6'd3};
      7'd40: return '{3'd2, 6'd22, 6'd2, 6'd22};
      7'd41: return '{3'd1, 6'd23, 6'd43, 6'd0};
      7'd42: return '{3'd2, 6'd22, 6'd22, 6'd23};
      7'd43: return '{3'd1, 6'd23, 6'd44, 6'd1};
      7'd44: return '{3'd2, 6'd22, 6'd22, 6'd23};
      7'd45: return '{3'd4, 6'd22, 6'd22, 6'd32};
      7'd46: return '{3'd3, 6'd19, 6'd19, 6'd22};
      7'd47: return '{3'd1, 6'd9, 6'd19, 6'd45};
      7'd48: return '{3'd0, 6'd0, 6'd0, 6'd0};
      7'd49: return '{3'd1, 6'd0, 6'd5, 6'd46};
      7'd50: return '{3'd3, 6'd0, 6'd0, 6'd47};
      7'd51: return '{3'd1, 6'd1, 6'd6, 6'd46};
      7'd52: return '{3'd3, 6'd1, 6'd1, 6'd47};
      7'd53: return '{3'd1, 6'd2, 6'd7, 6'd46};
      7'd54: return '{3'd3, 6'd2, 6'd2, 6'd47};
      7'd55: return '{3'd1, 6'd3, 6'd8, 6'd46};
      7'd56: return '{3'd3, 6'd3, 6'd3, 6'd47};
      7'd57: return '{3'd0, 6'd0, 6'd0, 6'd0};
      default: return '{OP_END, 6'd0, 6'd0, 6'd0};
    endcase
  endfunction

  function automatic cp_t const_val(input logic [3:0] k);
    case (k)
      4'd0: return 27'sd0;
      4'd1: return 27'sd1048576;
      4'd2: return 27'sd524288;
      4'd3: return 27'sd174763;
      4'd4: return 27'sd8738;
      4'd5: return 27'sd43691;
      4'd6: return 27'sd10276045;
      4'd7: return 27'sd47663;
      4'd8: return 27'sd699051;
      4'd9: return 27'sd20972;
      4'd10: return 27'sd0;
      4'd11: return 27'sd0;
      4'd12: return 27'sd0;
      4'd13: return 27'sd0;
      4'd14: return 27'sd104858;
      4'd15: return 27'sd52429;
      default: return '0;
    endcase
  endfunction

endpackage
