module mm_forward
  import mm_pkg::*;
(
  input  logic consumer_valid,
  input  logic [2:0] source_used,
  input  source_addr_t source_addr,
  input  source_data_t operands,
  input  reg_write_t wb,
  output logic [2:0] forwarded,
  output source_data_t selected
);
  for (genvar i = 0; i < 3; i++) begin : operand
    assign forwarded[i] = consumer_valid && source_used[i] &&
                          wb.enable && (source_addr[i] == wb.addr);
    assign selected[i] = forwarded[i] ? wb.data : operands[i];
  end
endmodule
