// mm_alu - multimedia alu, comb only
//
// instr formats (25b)
//   li  [24]=0      [23:21] ld idx   [20:5] imm16                      [4:0] rd
//   R4  [24:23]=10  [22] long/int  [21] sub/add  [20] hi/lo
//                   [19:15] rs3  [14:10] rs2  [9:5] rs1                [4:0] rd
//   R3  [24:23]=11  [22:15] opcode (only [18:15] used)
//                   [14:10] rs2  [9:5] rs1                             [4:0] rd
module mm_alu
  import mm_pkg::*;
(
  input  logic [24:0]  instr,
  input  logic [127:0] rs1,        // for li: the current contens of rd
  input  logic [127:0] rs2,
  input  logic [127:0] rs3,
  output logic [127:0] rd,
  output logic [4:0]   rd_dst,
  output logic         reg_write
);

  // saturate helpers - input is 1 bit wider than the lane, overflow if top 2 bits dont match
  function automatic logic [15:0] sat16(input logic signed [16:0] x);
    return (x[16] == x[15]) ? x[15:0] : {x[16], {15{~x[16]}}};
  endfunction

  function automatic logic [31:0] sat32(input logic signed [32:0] x);
    return (x[32] == x[31]) ? x[31:0] : {x[32], {31{~x[32]}}};
  endfunction

  function automatic logic [63:0] sat64(input logic signed [64:0] x);
    return (x[64] == x[63]) ? x[63:0] : {x[64], {63{~x[64]}}};
  endfunction

  // li - put imm16 in halfword slot idx, rest of rd stays the same
  function automatic logic [127:0] load_imm(input logic [127:0] old,
                                            input logic [2:0]   idx,
                                            input logic [15:0]  imm);
    logic [127:0] r;
    r = old;
    r[16*idx +: 16] = imm;
    return r;
  endfunction

  // R4 mult add/sub, signed w/ saturation: rd = sat(rs1 +/- rs3*rs2)
  // int  = 16x16 -> 32b, 4 lanes
  // long = 32x32 -> 64b, 2 lanes
  function automatic logic [127:0] r4_exec(input logic         is_long,
                                           input logic         is_sub,
                                           input logic         is_high,
                                           input logic [127:0] a,   // rs1
                                           input logic [127:0] b,   // rs2
                                           input logic [127:0] c);  // rs3
    logic [127:0] r;
    r = '0;
    if (!is_long) begin
      for (int i = 0; i < 4; i++) begin
        logic signed [15:0] x, y;
        logic signed [31:0] p, acc;
        logic signed [32:0] s;
        x   = is_high ? c[32*i+16 +: 16] : c[32*i +: 16];
        y   = is_high ? b[32*i+16 +: 16] : b[32*i +: 16];
        p   = x * y;
        acc = a[32*i +: 32];
        s   = is_sub ? acc - p : acc + p;
        r[32*i +: 32] = sat32(s);
      end
    end else begin
      for (int i = 0; i < 2; i++) begin
        logic signed [31:0] x, y;
        logic signed [63:0] p, acc;
        logic signed [64:0] s;
        x   = is_high ? c[64*i+32 +: 32] : c[64*i +: 32];
        y   = is_high ? b[64*i+32 +: 32] : b[64*i +: 32];
        p   = x * y;
        acc = a[64*i +: 64];
        s   = is_sub ? acc - p : acc + p;
        r[64*i +: 64] = sat64(s);
      end
    end
    return r;
  endfunction

  // R3 ops
  function automatic logic [127:0] r3_exec(input logic [3:0]   op,
                                           input logic [4:0]   imm5,  // rs2 field (mlhcu const)
                                           input logic [127:0] a,     // rs1
                                           input logic [127:0] b);    // rs2
    logic [127:0] r;
    r = '0;
    case (op)
      OP_NOP: r = '0;

      // bytes are unsigned here
      OP_ABSDB:
        for (int i = 0; i < 16; i++) begin
          logic [7:0] x, y;
          x = a[8*i +: 8];
          y = b[8*i +: 8];
          r[8*i +: 8] = (x > y) ? x - y : y - x;
        end

      OP_AU:
        for (int i = 0; i < 4; i++)
          r[32*i +: 32] = a[32*i +: 32] + b[32*i +: 32];

      OP_CNT1W:
        for (int i = 0; i < 4; i++) begin
          logic [5:0] n;
          n = '0;
          for (int k = 0; k < 32; k++)
            n = n + a[32*i + k];
          r[32*i +: 32] = {26'b0, n};
        end

      OP_AHS:
        for (int i = 0; i < 8; i++) begin
          logic signed [16:0] s;
          s = $signed({a[16*i+15], a[16*i +: 16]}) + $signed({b[16*i+15], b[16*i +: 16]});
          r[16*i +: 16] = sat16(s);
        end

      OP_AND: r = a & b;

      OP_BCW: r = {4{a[31:0]}};

      OP_MAXWS:
        for (int i = 0; i < 4; i++)
          r[32*i +: 32] = ($signed(a[32*i +: 32]) > $signed(b[32*i +: 32])) ? a[32*i +: 32]
                                                                            : b[32*i +: 32];

      OP_MINWS:
        for (int i = 0; i < 4; i++)
          r[32*i +: 32] = ($signed(a[32*i +: 32]) < $signed(b[32*i +: 32])) ? a[32*i +: 32]
                                                                            : b[32*i +: 32];

      OP_MLHU:
        for (int i = 0; i < 4; i++)
          r[32*i +: 32] = a[32*i +: 16] * b[32*i +: 16];

      OP_MLHCU:
        for (int i = 0; i < 4; i++)
          r[32*i +: 32] = a[32*i +: 16] * imm5;

      OP_OR: r = a | b;

      OP_CNTLZ:
        for (int i = 0; i < 4; i++) begin
          logic [5:0] n;
          n = 6'd32;
          for (int k = 0; k < 32; k++)
            if (a[32*i + k]) n = 6'(31 - k);
          r[32*i +: 32] = {26'b0, n};
        end

      OP_ROTW:
        for (int i = 0; i < 4; i++) begin
          logic [63:0] dbl;
          dbl = {a[32*i +: 32], a[32*i +: 32]} >> b[32*i +: 5];
          r[32*i +: 32] = dbl[31:0];
        end

      OP_SFWU:
        for (int i = 0; i < 4; i++)
          r[32*i +: 32] = b[32*i +: 32] - a[32*i +: 32];

      OP_SFHS:
        for (int i = 0; i < 8; i++) begin
          logic signed [16:0] s;
          s = $signed({b[16*i+15], b[16*i +: 16]}) - $signed({a[16*i+15], a[16*i +: 16]});
          r[16*i +: 16] = sat16(s);
        end

      default: r = '0;
    endcase
    return r;
  endfunction

  function automatic logic [127:0] execute(input logic [24:0]  ins,
                                           input logic [127:0] a,
                                           input logic [127:0] b,
                                           input logic [127:0] c);
    if (!ins[24])      return load_imm(a, ins[23:21], ins[20:5]);
    else if (!ins[23]) return r4_exec(ins[22], ins[21], ins[20], a, b, c);
    else               return r3_exec(ins[18:15], ins[14:10], a, b);
  endfunction

  assign rd        = execute(instr, rs1, rs2, rs3);
  assign rd_dst    = instr[4:0];
  assign reg_write = !(instr[24:23] == 2'b11 && instr[18:15] == OP_NOP);

endmodule
