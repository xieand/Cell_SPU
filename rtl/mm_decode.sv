module mm_decode
  import mm_pkg::*;
(
  input  instr_t instr,
  output logic [2:0] source_used,
  output source_addr_t source_addr
);
  always_comb begin
    // Operand indices 0, 1, 2 feed ALU inputs rs1, rs2, rs3.
    source_addr = {instr[19:15], instr[14:10], instr[9:5]};
    if (!instr[24]) begin
      source_addr[0] = instr[4:0]; // LI reads the old destination.
      source_used = 3'b001;
    end else if (!instr[23]) begin
      source_used = 3'b111;
    end else begin
      case (instr[18:15])
        OP_NOP:                            source_used = 3'b000;
        OP_CNT1W, OP_BCW, OP_CNTLZ, OP_MLHCU: source_used = 3'b001;
        default:                           source_used = 3'b011;
      endcase
    end
  end
endmodule
