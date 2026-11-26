module mm_reg_file
  import mm_pkg::*;
(
  input  logic clk,
  input  logic reset,
  input  source_addr_t read_addr,
  output source_data_t read_data,
  input  reg_write_t write_port
);
  reg_data_t regs [0:31];

  always_ff @(posedge clk) begin
    if (reset)
      for (int i = 0; i < 32; i++) regs[i] <= '0;
    else if (write_port.enable)
      regs[write_port.addr] <= write_port.data;
  end

  assign read_data[0] = regs[read_addr[0]];
  assign read_data[1] = regs[read_addr[1]];
  assign read_data[2] = regs[read_addr[2]];
endmodule
