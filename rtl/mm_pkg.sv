package mm_pkg;

  // R3 opcodes = instr[18:15], [22:19] ignored
  typedef enum logic [3:0] {
    OP_NOP   = 4'b0000,
    OP_ABSDB = 4'b0001,
    OP_AU    = 4'b0010,
    OP_CNT1W = 4'b0011,
    OP_AHS   = 4'b0100,
    OP_AND   = 4'b0101,
    OP_BCW   = 4'b0110,
    OP_MAXWS = 4'b0111,
    OP_MINWS = 4'b1000,
    OP_MLHU  = 4'b1001,
    OP_MLHCU = 4'b1010,
    OP_OR    = 4'b1011,
    OP_CNTLZ = 4'b1100,
    OP_ROTW  = 4'b1101,
    OP_SFWU  = 4'b1110,
    OP_SFHS  = 4'b1111
  } r3_op_e;

endpackage