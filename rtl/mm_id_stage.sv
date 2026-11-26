module mm_id_stage
  import mm_pkg::*;
(
  input  logic clk,
  input  logic reset,
  input  instruction_slot_t if_id,
  input  reg_write_t wb,
  output decode_slot_t id_exe,
  output source_data_t reg_reads,
  output logic [2:0] id_forwarded
);
  decode_slot_t decoded;
  logic [2:0] decoded_use;

  mm_decode decoder (
    .instr(if_id.instr), .source_used(decoded_use),
    .source_addr(decoded.source_addr)
  );

  assign decoded.slot = if_id;
  assign decoded.source_used = if_id.valid ? decoded_use : '0;

  mm_reg_file rf (
    .clk, .reset, .read_addr(decoded.source_addr),
    .read_data(reg_reads), .write_port(wb)
  );

  mm_forward bypass (
    .consumer_valid(if_id.valid), .source_used(decoded.source_used),
    .source_addr(decoded.source_addr), .operands(reg_reads), .wb,
    .forwarded(id_forwarded), .selected(decoded.operands)
  );

  always_ff @(posedge clk)
    if (reset) id_exe <= '0;
    else       id_exe <= decoded;
endmodule
