`timescale 1ns/1ps

module tb_mm_stages;
  import mm_pkg::*;

  logic clk = 0;
  logic reset = 1;
  logic run = 0;
  logic load_enable = 0;
  logic [5:0] load_addr;
  instr_t load_instr;
  program_count_t program_size = 0;
  instruction_slot_t if_slot, if_id, id_input, manual_id;
  decode_slot_t id_exe;
  execute_slot_t exe_wb;
  reg_write_t wb, write_input, manual_write;
  source_data_t reg_reads, exe_operands;
  logic [2:0] id_forwarded, exe_forwarded;
  bit manual = 1;

  instr_t decode_instr;
  logic [2:0] source_used;
  source_addr_t source_addr;
  localparam instr_t NOP = {2'b11, 4'hF, 4'd0, 5'd31, 5'd0, 5'd31};
  localparam instr_t LI = {1'b0, 3'd0, 16'hBEEF, 5'd31};
  localparam instr_t R4 = {2'b10, 3'd0, 5'd0, 5'd31, 5'd0, 5'd5};
  int results_fd;

  assign id_input = manual ? manual_id : if_id;
  assign write_input = manual ? manual_write : wb;

  mm_if_stage fetch (
    .clk, .reset, .run, .program_size, .load_enable, .load_addr,
    .load_instr, .if_slot, .if_id
  );
  mm_id_stage decode (
    .clk, .reset, .if_id(id_input), .wb(write_input),
    .id_exe, .reg_reads, .id_forwarded
  );
  mm_exe_stage execute (
    .clk, .reset, .id_exe, .wb(write_input),
    .exe_wb, .exe_operands, .exe_forwarded
  );
  mm_wb_stage writeback (.reset, .exe_wb, .wb);
  mm_decode decoder (.instr(decode_instr), .source_used, .source_addr);

  always #5 clk = ~clk;

  task automatic tick();
    @(posedge clk);
    #1;
  endtask

  task automatic check(input logic condition, input string message);
    if (condition !== 1'b1) begin
      if (results_fd != 0) begin
        $fdisplay(results_fd, "RESULT: FAIL (%s)", message);
        $fclose(results_fd);
      end
      $fatal(1, "%s", message);
    end
  endtask

  task automatic load_word(input logic [5:0] addr, input instr_t word);
    load_enable = 1;
    load_addr = addr;
    load_instr = word;
    tick();
    load_enable = 0;
  endtask

  initial begin
    string results_path;
    if ($value$plusargs("results=%s", results_path)) begin
      results_fd = $fopen(results_path, "w");
      if (results_fd == 0) $fatal(1, "Could not open %s", results_path);
    end
    manual_id = '0;
    manual_write = '0;
    tick();
    check(!if_id.valid && !id_exe.slot.valid && !exe_wb.slot.valid && !wb.enable,
          "Reset clears stage valid bits and disables writeback");

    decode_instr = LI;
    #1;
    check(source_used === 3'b001 && source_addr[0] === 5'd31, "LI reads old rd");
    for (int mode = 0; mode < 8; mode++) begin
      decode_instr = {2'b10, 3'(mode), 5'd17, 5'd31, 5'd0, 5'd8};
      #1;
      check(source_used === 3'b111 && source_addr === {5'd17, 5'd31, 5'd0}, "R4 source decode");
    end
    for (int op = 0; op < 16; op++) begin
      logic [2:0] expected;
      case (op)
        0:           expected = 3'b000;
        3, 6, 10, 12: expected = 3'b001;
        default:     expected = 3'b011;
      endcase
      decode_instr = {2'b11, 4'hF, 4'(op), 5'd31, 5'd0, 5'd8};
      #1;
      check(source_used === expected && source_addr[1:0] === {5'd31, 5'd0},
            $sformatf("R3 source decode, opcode %0d", op));
    end

    // The standalone ID/EXE checks inject a WB value on demand.
    @(negedge clk);
    reset = 0;
    manual_id = '{valid: 1'b1, pc: 6'd7, instr: R4};
    manual_write = '{enable: 1'b1, addr: 5'd0, data: 128'd7};
    #1;
    check(reg_reads === '0 && id_forwarded === 3'b101, "ID bypasses r0 on both matching ports");
    tick();
    check(id_exe.operands === {128'd7, 128'd0, 128'd7}, "ID captures the resolved operands");
    manual_write = '{enable: 1'b1, addr: 5'd31, data: 128'd3};
    #1;
    check(exe_forwarded === 3'b010 && exe_operands === {128'd7, 128'd3, 128'd7},
          "EXE bypasses the remaining operand");
    tick();
    check(wb.enable && wb.addr === 5'd5 && wb.data === 128'd28 && exe_wb.slot.pc === 6'd7,
          "EXE registers the R4 result and destination together");
    manual_write = '{enable: 1'b1, addr: 5'd0, data: 128'd9};
    #1;
    check(reg_reads === {128'd7, 128'd3, 128'd7}, "All register read ports see committed data");
    check(exe_forwarded === 3'b101 && exe_operands === {128'd9, 128'd3, 128'd9},
          "Newer EXE bypass overrides both captured matches");
    manual_write.enable = 0;
    manual_id.instr = NOP;
    #1;
    check(exe_forwarded === '0, "Disabled producer cannot forward");
    manual_write = '{enable: 1'b1, addr: 5'd31, data: 128'd19};
    #1;
    check(id_forwarded === '0, "NOP ignores matching encoded sources");
    manual_write.enable = 0;
    tick();
    tick();
    check(exe_wb.slot.valid && !wb.enable, "Valid NOP cannot write");
    check(reg_reads[1] === 128'd3, "Disabled write preserves the register");
    manual_id.valid = 0;
    manual_id.instr = LI;
    manual_write.enable = 1;
    #1;
    check(id_forwarded === '0, "Invalid consumer cannot select a bypass");
    tick();
    tick();
    check(!exe_wb.slot.valid && !wb.enable, "Invalid LI encoding cannot write");

    manual_write = '{enable: 1'b1, addr: 5'd17, data: 128'd23};
    tick();
    manual_write.enable = 0;
    manual_id = '{valid: 1'b1, pc: 6'd8, instr: R4};
    manual_id.instr[19:15] = 5'd17;
    #1;
    check(reg_reads === {128'd23, 128'd19, 128'd7}, "Three independent register reads");

    // Exercise both ends of the instruction buffer and the 64-word limit.
    @(negedge clk);
    reset = 1;
    manual_write = '0;
    for (int addr = 0; addr < 64; addr++)
      load_word(6'(addr), addr == 0 ? LI : NOP);
    @(negedge clk);
    reset = 0;
    program_size = 7'd64;
    run = 1;
    for (int addr = 0; addr < 64; addr++) begin
      #1;
      check(if_slot.valid && if_slot.pc === 6'(addr) &&
            if_slot.instr === (addr == 0 ? LI : NOP), "Fetch PC or word mismatch");
      tick();
      check(if_id.valid && if_id.pc === 6'(addr), "IF/ID did not capture the fetch");
    end
    tick();
    check(!if_slot.valid && !if_id.valid, "Program ends without wrapping to address zero");

    // Wire the verified stages together for the single-instruction timing check.
    @(negedge clk);
    reset = 1;
    run = 0;
    manual = 0;
    tick();
    @(negedge clk);
    reset = 0;
    run = 1;
    program_size = 7'd1;
    #1;
    check(if_slot.valid && !wb.enable && decode.rf.regs[31] === '0, "Cycle 1 fetch");
    tick();
    check(if_id.valid && !wb.enable && decode.rf.regs[31] === '0, "Cycle 2 decode");
    tick();
    check(id_exe.slot.valid && !wb.enable && decode.rf.regs[31] === '0, "Cycle 3 execute");
    tick();
    check(wb.enable && wb.addr === 5'd31 && wb.data === 128'hBEEF &&
          decode.rf.regs[31] === '0, "Cycle 4 WB, before the commit edge");
    tick();
    check(decode.rf.regs[31] === 128'hBEEF && !wb.enable &&
          !if_slot.valid && !if_id.valid && !id_exe.slot.valid && !exe_wb.slot.valid,
          "LI commits at the end of cycle 4 and the pipeline drains");
    $display("RESULT: PASS (Part 2 stage modules and single-instruction timing)");
    if (results_fd != 0) begin
      $fdisplay(results_fd, "RESULT: PASS (Part 2 stage modules and single-instruction timing)");
      $fclose(results_fd);
    end
    $finish;
  end
endmodule
