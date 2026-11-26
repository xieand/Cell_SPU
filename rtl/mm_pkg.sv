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

  typedef logic [24:0] instr_t;
  typedef logic [4:0] reg_addr_t;
  typedef logic [127:0] reg_data_t;
  typedef logic [2:0][4:0] source_addr_t;
  typedef logic [2:0][127:0] source_data_t;
  typedef logic [6:0] program_count_t;

  typedef struct packed {
    logic valid;
    logic [5:0] pc;
    instr_t instr;
  } instruction_slot_t;

  typedef struct packed {
    instruction_slot_t slot;
    logic [2:0] source_used;
    source_addr_t source_addr;
    source_data_t operands;
  } decode_slot_t;

  typedef struct packed {
    logic enable;
    reg_addr_t addr;
    reg_data_t data;
  } reg_write_t;

  typedef struct packed {
    instruction_slot_t slot;
    reg_write_t writeback;
  } execute_slot_t;

endpackage
