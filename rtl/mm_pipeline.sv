module mm_pipeline
  import mm_pkg::*;
(
  input  logic clk,
  input  logic reset,
  input  logic run,
  input  program_count_t program_size,
  input  logic load_enable,
  input  logic [5:0] load_addr,
  input  instr_t load_instr,
  output logic done,
  output instruction_slot_t if_slot,
  output instruction_slot_t if_id,
  output decode_slot_t id_exe,
  output execute_slot_t exe_wb,
  output reg_write_t wb,
  output source_data_t reg_reads,
  output source_data_t exe_operands,
  output logic [2:0] id_forwarded,
  output logic [2:0] exe_forwarded
);
  mm_if_stage fetch (
    .clk, .reset, .run, .program_size, .load_enable, .load_addr,
    .load_instr, .if_slot, .if_id
  );
  mm_id_stage decode (
    .clk, .reset, .if_id, .wb, .id_exe, .reg_reads, .id_forwarded
  );
  mm_exe_stage execute (
    .clk, .reset, .id_exe, .wb, .exe_wb, .exe_operands, .exe_forwarded
  );
  mm_wb_stage writeback (.reset, .exe_wb, .wb);

  assign done = run && !reset && !if_slot.valid && !if_id.valid &&
                !id_exe.slot.valid && !exe_wb.slot.valid;
endmodule
