import argparse
import json
import os
import cartpole as cp
from agent import DEFAULT, int_params

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def gen_cp_pkg():
    fixed = cp.consts()
    L = ["package cp_pkg;", ""]
    L += [f"  localparam int CW = {cp.CW};", f"  localparam int CF = {cp.CF};", ""]
    L += ["  typedef logic signed [CW-1:0] cp_t;", ""]
    for name in ("OP_END", "OP_MUL", "OP_ADD", "OP_SUB", "OP_ABS", "OP_DIV"):
        L.append(f"  localparam logic [2:0] {name} = 3'd{getattr(cp, name)};")
    L.append("")
    for name in ("X", "XD", "TH", "THD", "FM", "U0", "U1", "U2", "U3", "R"):
        L.append(f"  localparam logic [5:0] R_{name} = 6'd{getattr(cp, name)};")
    for name in ("KBTH", "KBX", "KBV", "KR"):
        L.append(f"  localparam logic [5:0] R_{name} = 6'd{getattr(cp, name)};")
    L.append("")
    L += [f"  localparam int PC_STEP   = {cp.PC_STEP};", f"  localparam int PC_INIT   = {cp.PC_INIT};",
          f"  localparam int PROG_LEN  = {len(cp.PROG)};",
          f"  localparam int F_MT_I    = {cp.F_MT};", f"  localparam int X_LIM_I   = {cp.X_LIM_FX};",
          f"  localparam int TH_LIM_I  = {cp.TH_LIM_FX};", ""]
    L += ["  typedef struct packed {", "    logic [2:0] op;", "    logic [5:0] d;", "    logic [5:0] a;",
          "    logic [5:0] b;", "  } ins_t;", ""]
    L += ["  function automatic ins_t prog(input logic [6:0] pc);", "    case (pc)"]
    for i, (op, d, a, b) in enumerate(cp.PROG):
        L.append(f"      7'd{i}: return '{{3'd{op}, 6'd{d}, 6'd{a}, 6'd{b}}};")
    L += ["      default: return '{OP_END, 6'd0, 6'd0, 6'd0};", "    endcase", "  endfunction", ""]
    L += ["  function automatic cp_t const_val(input logic [3:0] k);", "    case (k)"]
    for i, v in enumerate(fixed):
        L.append(f"      4'd{i}: return {cp.CW}'sd{v};" if v >= 0 else f"      4'd{i}: return -{cp.CW}'sd{-v};")
    L += ["      default: return '0;", "    endcase", "  endfunction", "", "endpackage", ""]
    return "\n".join(L)


def gen_cfg_pkg(p):
    L = ["package cp_cfg_pkg;", ""]
    for k, v in p.items():
        if isinstance(v, (list, tuple)):
            for i, x in enumerate(v):
                L.append(f"  localparam int {k}_{i} = {x};")
        else:
            L.append(f"  localparam int {k} = {v};")
    L += ["", "endpackage", ""]
    return "\n".join(L)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="{}")
    a = ap.parse_args()
    cfg = dict(DEFAULT, **json.loads(a.set))
    with open(os.path.join(ROOT, "rtl", "cp_pkg.sv"), "w", newline="\n") as f:
        f.write(gen_cp_pkg())
    with open(os.path.join(ROOT, "rtl", "cp_cfg_pkg.sv"), "w", newline="\n") as f:
        f.write(gen_cfg_pkg(int_params(cfg)))
    print("written rtl/cp_pkg.sv, rtl/cp_cfg_pkg.sv")


if __name__ == "__main__":
    main()
