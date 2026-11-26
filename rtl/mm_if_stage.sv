module mm_if_stage
  import mm_pkg::*;
(
  input  logic clk,
  input  logic reset,
  input  logic run,
  input  program_count_t program_size,
  input  logic load_enable,
  input  logic [5:0] load_addr,
  input  instr_t load_instr,
  output instruction_slot_t if_slot,
  output instruction_slot_t if_id
);
  program_count_t pc;
  instr_t fetched;

  mm_instr_buffer buffer (
    .clk, .load_enable, .load_addr, .load_instr,
    .fetch_addr(pc[5:0]), .fetch_instr(fetched)
  );

  assign if_slot.valid = !reset && run && (pc < program_size);
  assign if_slot.pc = pc[5:0];
  assign if_slot.instr = if_slot.valid ? fetched : '0;

  always_ff @(posedge clk) begin
    if (reset) begin
      pc <= '0;
      if_id <= '0;
    end else begin
      if_id <= if_slot;
      if (if_slot.valid) pc <= pc + 7'd1;
    end
  end
endmodule
