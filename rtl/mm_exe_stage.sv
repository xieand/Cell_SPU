module mm_exe_stage
  import mm_pkg::*;
(
  input  logic clk,
  input  logic reset,
  input  decode_slot_t id_exe,
  input  reg_write_t wb,
  output execute_slot_t exe_wb,
  output source_data_t exe_operands,
  output logic [2:0] exe_forwarded
);
  execute_slot_t executed;

  mm_forward bypass (
    .consumer_valid(id_exe.slot.valid), .source_used(id_exe.source_used),
    .source_addr(id_exe.source_addr), .operands(id_exe.operands), .wb,
    .forwarded(exe_forwarded), .selected(exe_operands)
  );

  assign executed.slot = id_exe.slot;
  mm_alu alu (
    .instr(id_exe.slot.instr), .rs1(exe_operands[0]),
    .rs2(exe_operands[1]), .rs3(exe_operands[2]),
    .rd(executed.writeback.data), .rd_dst(executed.writeback.addr),
    .reg_write(executed.writeback.enable)
  );

  always_ff @(posedge clk)
    if (reset) exe_wb <= '0;
    else       exe_wb <= executed;
endmodule
