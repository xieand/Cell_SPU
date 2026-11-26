module mm_instr_buffer
  import mm_pkg::*;
(
  input  logic clk,
  input  logic load_enable,
  input  logic [5:0] load_addr,
  input  instr_t load_instr,
  input  logic [5:0] fetch_addr,
  output instr_t fetch_instr
);
  instr_t words [0:63];

  always_ff @(posedge clk)
    if (load_enable) words[load_addr] <= load_instr;

  assign fetch_instr = words[fetch_addr];
endmodule
