module mm_wb_stage
  import mm_pkg::*;
(
  input  logic reset,
  input  execute_slot_t exe_wb,
  output reg_write_t wb
);
  assign wb.enable = !reset && exe_wb.slot.valid && exe_wb.writeback.enable;
  assign wb.addr   = exe_wb.writeback.addr;
  assign wb.data   = exe_wb.writeback.data;
endmodule
