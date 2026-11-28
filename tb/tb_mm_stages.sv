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
  int results_fd = 0;
  int check_count = 0;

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

  task automatic log_section(input string title);
    if (results_fd != 0) $fdisplay(results_fd, "\n=== %s ===", title);
  endtask

  task automatic check(input logic condition, input string message,
                       input string expected, input string actual);
    bit passed;
    passed = (condition === 1'b1);
    if (results_fd != 0) begin
      $fdisplay(results_fd, "[%s] %s", passed ? "PASS" : "FAIL", message);
      $fdisplay(results_fd, "  expected %s", expected);
      $fdisplay(results_fd, "  actual   %s", actual);
    end
    if (!passed) begin
      if (results_fd != 0) begin
        $fdisplay(results_fd, "RESULT: FAIL (%s)", message);
        $fclose(results_fd);
      end
      $fatal(1, "%s (expected %s, got %s)", message, expected, actual);
    end
    check_count++;
  endtask

  function automatic string format_operands(input source_data_t operands);
    return $sformatf("rs1=0x%0h rs2=0x%0h rs3=0x%0h",
                     operands[0], operands[1], operands[2]);
  endfunction

  task automatic check_li_stage(input int cycle, input string stage, input logic valid);
    check(valid && !wb.enable && decode.rf.regs[31] === '0,
          $sformatf("Cycle %0d %s", cycle, stage),
          "valid=1 WB.enable=0 r31=0x0",
          $sformatf("valid=%b WB.enable=%b r31=0x%0h", valid, wb.enable, decode.rf.regs[31]));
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
      $fdisplay(results_fd, "ESE 345 Part 2 stage verification");
      $fdisplay(results_fd, "Operand masks list rs3, rs2, rs1 from left to right.");
    end

    log_section("Reset");
    manual_id = '0;
    manual_write = '0;
    tick();
    check(!if_id.valid && !id_exe.slot.valid && !exe_wb.slot.valid && !wb.enable,
          "Reset clears stage valid bits and disables writeback",
          "IF/ID.valid=0 ID/EXE.valid=0 EXE/WB.valid=0 WB.enable=0",
          $sformatf("IF/ID.valid=%b ID/EXE.valid=%b EXE/WB.valid=%b WB.enable=%b",
                    if_id.valid, id_exe.slot.valid, exe_wb.slot.valid, wb.enable));

    log_section("Instruction decoding");
    decode_instr = LI;
    #1;
    check(source_used === 3'b001 && source_addr[0] === 5'd31, "LI reads old rd",
          "source_used=001 rs1_addr=31",
          $sformatf("source_used=%03b rs1_addr=%0d", source_used, source_addr[0]));
    for (int mode = 0; mode < 8; mode++) begin
      decode_instr = {2'b10, 3'(mode), 5'd17, 5'd31, 5'd0, 5'd8};
      #1;
      check(source_used === 3'b111 && source_addr === {5'd17, 5'd31, 5'd0},
            $sformatf("R4 source decode, mode %0d", mode),
            "source_used=111 rs1_addr=0 rs2_addr=31 rs3_addr=17",
            $sformatf("source_used=%03b rs1_addr=%0d rs2_addr=%0d rs3_addr=%0d",
                      source_used, source_addr[0], source_addr[1], source_addr[2]));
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
            $sformatf("R3 source decode, opcode %0d", op),
            $sformatf("source_used=%03b rs1_addr=0 rs2_addr=31", expected),
            $sformatf("source_used=%03b rs1_addr=%0d rs2_addr=%0d",
                      source_used, source_addr[0], source_addr[1]));
    end

    // The standalone ID/EXE checks inject a WB value on demand.
    log_section("Register reads, forwarding, and execute result");
    @(negedge clk);
    reset = 0;
    manual_id = '{valid: 1'b1, pc: 6'd7, instr: R4};
    manual_write = '{enable: 1'b1, addr: 5'd0, data: 128'd7};
    #1;
    check(reg_reads === '0 && id_forwarded === 3'b101, "ID bypasses r0 on both matching ports",
          "id_forwarded=101 reg_reads rs1=0x0 rs2=0x0 rs3=0x0",
          $sformatf("id_forwarded=%03b reg_reads %s", id_forwarded, format_operands(reg_reads)));
    tick();
    check(id_exe.operands === {128'd7, 128'd0, 128'd7}, "ID captures the resolved operands",
          "rs1=0x7 rs2=0x0 rs3=0x7", format_operands(id_exe.operands));
    manual_write = '{enable: 1'b1, addr: 5'd31, data: 128'd3};
    #1;
    check(exe_forwarded === 3'b010 && exe_operands === {128'd7, 128'd3, 128'd7},
          "EXE bypasses the remaining operand",
          "exe_forwarded=010 rs1=0x7 rs2=0x3 rs3=0x7",
          $sformatf("exe_forwarded=%03b %s", exe_forwarded, format_operands(exe_operands)));
    tick();
    check(wb.enable && wb.addr === 5'd5 && wb.data === 128'd28 && exe_wb.slot.pc === 6'd7,
          "EXE registers the R4 multiply-add result (7 + 3 * 7) and destination",
          "EXE/WB.pc=7 WB.enable=1 WB.rd=r5 WB.data=0x1c",
          $sformatf("EXE/WB.pc=%0d WB.enable=%b WB.rd=r%0d WB.data=0x%0h",
                    exe_wb.slot.pc, wb.enable, wb.addr, wb.data));
    manual_write = '{enable: 1'b1, addr: 5'd0, data: 128'd9};
    #1;
    check(reg_reads === {128'd7, 128'd3, 128'd7}, "All register read ports see committed data",
          "rs1=0x7 rs2=0x3 rs3=0x7", format_operands(reg_reads));
    check(exe_forwarded === 3'b101 && exe_operands === {128'd9, 128'd3, 128'd9},
          "Newer EXE bypass overrides both captured matches",
          "exe_forwarded=101 rs1=0x9 rs2=0x3 rs3=0x9",
          $sformatf("exe_forwarded=%03b %s", exe_forwarded, format_operands(exe_operands)));

    log_section("Forwarding and writeback controls");
    manual_write.enable = 0;
    manual_id.instr = NOP;
    #1;
    check(exe_forwarded === '0, "Disabled producer cannot forward",
          "exe_forwarded=000", $sformatf("exe_forwarded=%03b", exe_forwarded));
    manual_write = '{enable: 1'b1, addr: 5'd31, data: 128'd19};
    #1;
    check(id_forwarded === '0, "NOP ignores matching encoded sources",
          "id_forwarded=000", $sformatf("id_forwarded=%03b", id_forwarded));
    manual_write.enable = 0;
    tick();
    tick();
    check(exe_wb.slot.valid && !wb.enable, "Valid NOP cannot write",
          "EXE/WB.valid=1 WB.enable=0",
          $sformatf("EXE/WB.valid=%b WB.enable=%b", exe_wb.slot.valid, wb.enable));
    check(reg_reads[1] === 128'd3, "Disabled write preserves the register",
          "r31 read=0x3", $sformatf("r31 read=0x%0h", reg_reads[1]));
    manual_id.valid = 0;
    manual_id.instr = LI;
    manual_write.enable = 1;
    #1;
    check(id_forwarded === '0, "Invalid consumer cannot select a bypass",
          "id_forwarded=000", $sformatf("id_forwarded=%03b", id_forwarded));
    tick();
    tick();
    check(!exe_wb.slot.valid && !wb.enable, "Invalid LI slot cannot write",
          "EXE/WB.valid=0 WB.enable=0",
          $sformatf("EXE/WB.valid=%b WB.enable=%b", exe_wb.slot.valid, wb.enable));

    manual_write = '{enable: 1'b1, addr: 5'd17, data: 128'd23};
    tick();
    manual_write.enable = 0;
    manual_id = '{valid: 1'b1, pc: 6'd8, instr: R4};
    manual_id.instr[19:15] = 5'd17;
    #1;
    check(reg_reads === {128'd23, 128'd19, 128'd7}, "Three independent register reads",
          "rs1=0x7 rs2=0x13 rs3=0x17", format_operands(reg_reads));

    // Exercise both ends of the instruction buffer and the 64-word limit.
    log_section("64-slot instruction buffer");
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
      instr_t expected_instr;
      expected_instr = (addr == 0) ? LI : NOP;
      #1;
      check(if_slot.valid && if_slot.pc === 6'(addr) &&
            if_slot.instr === expected_instr, $sformatf("Fetch at address %0d", addr),
            $sformatf("IF.valid=1 IF.pc=%0d IF.instr=0x%07h", addr, expected_instr),
            $sformatf("IF.valid=%b IF.pc=%0d IF.instr=0x%07h",
                      if_slot.valid, if_slot.pc, if_slot.instr));
      tick();
      check(if_id.valid && if_id.pc === 6'(addr), $sformatf("IF/ID captures address %0d", addr),
            $sformatf("IF/ID.valid=1 IF/ID.pc=%0d", addr),
            $sformatf("IF/ID.valid=%b IF/ID.pc=%0d", if_id.valid, if_id.pc));
    end
    tick();
    check(!if_slot.valid && !if_id.valid, "Program ends after address 63",
          "IF.valid=0 IF/ID.valid=0",
          $sformatf("IF.valid=%b IF/ID.valid=%b", if_slot.valid, if_id.valid));

    // Wire the verified stages together for the single-instruction timing check.
    log_section("Single LI instruction timing");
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
    check_li_stage(1, "fetch", if_slot.valid);
    tick();
    check_li_stage(2, "decode", if_id.valid);
    tick();
    check_li_stage(3, "execute", id_exe.slot.valid);
    tick();
    check(wb.enable && wb.addr === 5'd31 && wb.data === 128'hBEEF &&
          decode.rf.regs[31] === '0, "Cycle 4 writeback before the commit edge",
          "WB.enable=1 WB.rd=r31 WB.data=0xbeef r31=0x0",
          $sformatf("WB.enable=%b WB.rd=r%0d WB.data=0x%0h r31=0x%0h",
                    wb.enable, wb.addr, wb.data, decode.rf.regs[31]));
    tick();
    check(decode.rf.regs[31] === 128'hBEEF && !wb.enable &&
          !if_slot.valid && !if_id.valid && !id_exe.slot.valid && !exe_wb.slot.valid,
          "LI commits at the end of cycle 4 and the pipeline drains",
          "r31=0xbeef WB.enable=0 stage valid (IF ID EXE WB)=0000",
          $sformatf("r31=0x%0h WB.enable=%b stage valid (IF ID EXE WB)=%b%b%b%b",
                    decode.rf.regs[31], wb.enable,
                    if_slot.valid, if_id.valid, id_exe.slot.valid, exe_wb.slot.valid));
    $display("RESULT: PASS (Part 2 stage modules and single-instruction timing)");
    if (results_fd != 0) begin
      $fdisplay(results_fd, "\ntotal checks = %0d, errors = 0", check_count);
      $fdisplay(results_fd, "RESULT: PASS (Part 2 stage modules and single-instruction timing)");
      $fclose(results_fd);
    end
    $finish;
  end
endmodule
