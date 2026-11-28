`timescale 1ns/1ps

module tb_mm_pipeline;
  import mm_pkg::*;

  logic clk = 0;
  logic reset = 1;
  logic run = 0;
  logic load_enable = 0;
  logic [5:0] load_addr;
  instr_t load_instr;
  program_count_t program_size = 0;
  logic done;
  instruction_slot_t if_slot, if_id;
  decode_slot_t id_exe;
  execute_slot_t exe_wb;
  reg_write_t wb;
  source_data_t reg_reads, exe_operands;
  logic [2:0] id_forwarded, exe_forwarded;

  instr_t program_words [0:63];
  reg_data_t expected [0:31];
  bit [24:0] retired_ops;
  int results_fd;

  mm_pipeline dut (.*);
  always #5 clk = ~clk;

  task automatic check(input logic condition, input string message);
    if (condition !== 1'b1) begin
      if (results_fd != 0) $fdisplay(results_fd, "RESULT: FAIL (%s)", message);
      $fatal(1, "%s", message);
    end
  endtask

  function automatic string opcode(input instr_t instr);
    r3_op_e op;
    if (!instr[24]) return "LI";
    if (!instr[23]) return $sformatf("R4/%03b", instr[22:20]);
    op = r3_op_e'(instr[18:15]);
    return op.name();
  endfunction

  function automatic int op_index(input instr_t instr);
    if (!instr[24]) return 0;
    if (!instr[23]) return 1 + int'(instr[22:20]);
    return 9 + int'(instr[18:15]);
  endfunction

  // Decode expected matches from the raw instruction, independently of the DUT.
  function automatic logic [2:0] expected_bypass(input instruction_slot_t slot,
                                                  input reg_write_t producer);
    instr_t instr;
    logic [2:0] mask;
    instr = slot.instr;
    mask = '0;
    if (!slot.valid || !producer.enable) return mask;
    if (!instr[24]) begin
      mask[0] = instr[4:0] == producer.addr;
    end else if (!instr[23]) begin
      mask = {instr[19:15] == producer.addr, instr[14:10] == producer.addr,
              instr[9:5] == producer.addr};
    end else begin
      case (instr[18:15])
        4'd0: return mask;
        4'd3, 4'd6, 4'd10, 4'd12: mask[0] = instr[9:5] == producer.addr;
        default: mask[1:0] = {instr[14:10] == producer.addr, instr[9:5] == producer.addr};
      endcase
    end
    return mask;
  endfunction

  function automatic string describe(input instruction_slot_t slot);
    if (!slot.valid) return "bubble";
    return $sformatf("pc=%0d %s instr=%07h", slot.pc, opcode(slot.instr), slot.instr);
  endfunction

  task automatic check_slot(input instruction_slot_t slot, input int pc, input string stage);
    bit valid;
    valid = (pc >= 0 && pc < int'(program_size));
    check(slot.valid === valid, $sformatf("%s valid at expected PC %0d", stage, pc));
    if (valid)
      check(slot.pc === 6'(pc) && slot.instr === program_words[pc],
            $sformatf("%s instruction at PC %0d", stage, pc));
  endtask

  // Hand-calculated checks specific to the checked-in five-instruction program.
  task automatic check_smoke(input int cycle);
    case (cycle)
      4: begin
        check(id_forwarded === 3'b011 && exe_forwarded === 3'b001,
              "Cycle 4 forwards the first LI to both ID and EXE");
        check(wb.enable && wb.addr === 5'd1 && wb.data === 128'h1, "First LI write");
      end
      5: begin
        check(id_exe.operands[0] === 128'h1 && id_exe.operands[1] === 128'h1,
              "AU captured the older value from ID");
        check(exe_forwarded === 3'b011 && exe_operands[0] === 128'h20001 &&
              exe_operands[1] === 128'h20001, "AU uses the newer value on both operands");
        check(wb.enable && wb.addr === 5'd1 && wb.data === 128'h20001, "Second LI write");
      end
      6: begin
        check(id_forwarded === 3'b001, "BCW sees AU on the one-gap ID bypass");
        check(wb.enable && wb.addr === 5'd2 && wb.data === 128'h40002, "AU write");
      end
      7: begin
        check(exe_forwarded === '0 && exe_operands[0] === 128'h40002,
              "BCW uses the forwarded value captured in ID");
        check(!wb.enable, "NOP has no register write");
      end
      8: check(wb.enable && wb.addr === 5'd3 && wb.data === {4{32'h00040002}}, "BCW write");
      default: check(!wb.enable, "Pipeline fill has no register write");
    endcase
  endtask

  initial begin
    string program_path, expected_path, results_path, waveform_path, token;
    int program_fd, expected_fd, size, cycle, read_status;
    bit smoke;
    smoke = !$value$plusargs("program=%s", program_path);
    if (smoke) program_path = "tb/programs/forwarding_smoke.bin";
    if (!$value$plusargs("expected=%s", expected_path)) begin
      check(smoke, "A custom program requires +expected=<path>");
      expected_path = "tb/programs/forwarding_smoke.expected";
    end
    if (!$value$plusargs("results=%s", results_path)) results_path = "pipeline_results.txt";
    results_fd = $fopen(results_path, "w");
    check(results_fd != 0, $sformatf("Cannot open %s", results_path));
    program_fd = $fopen(program_path, "r");
    expected_fd = $fopen(expected_path, "r");
    check(program_fd != 0 && expected_fd != 0, "Cannot open program or golden register file");

    size = 0;
    while ($fscanf(program_fd, "%s", token) == 1) begin
      check(size < 64 && token.len() == 25, "Program must contain at most 64 25-bit words");
      for (int i = 0; i < 25; i++) begin
        check(token.getc(i) == 8'h30 || token.getc(i) == 8'h31, "Nonbinary instruction digit");
        program_words[size][24-i] = token.getc(i) == 8'h31;
      end
      size++;
    end
    $fclose(program_fd);
    check(size > 0, "Program is empty");
    for (int i = 0; i < 32; i++) begin
      read_status = $fscanf(expected_fd, "%s", token);
      check(read_status == 1 && token.len() == 32, "Expected file needs 32 128-bit hex words");
      for (int j = 0; j < 32; j++) begin
        byte ch;
        ch = token.getc(j);
        check((ch >= "0" && ch <= "9") || (ch >= "a" && ch <= "f") ||
              (ch >= "A" && ch <= "F"), "Nonhexadecimal expected digit");
      end
      read_status = $sscanf(token, "%h", expected[i]);
      check(read_status == 1, "Cannot read expected word");
    end
    read_status = $fscanf(expected_fd, "%s", token);
    check(read_status != 1, "Expected file has extra register values");
    $fclose(expected_fd);

    if ($value$plusargs("waveform=%s", waveform_path)) begin
      check(waveform_path != program_path && waveform_path != expected_path &&
            waveform_path != results_path, "Waveform path must differ from the program, expected, and results paths");
      $dumpfile(waveform_path);
      $dumpvars(0, tb_mm_pipeline);
    end

    for (int i = 0; i < size; i++) begin
      @(negedge clk);
      load_addr = 6'(i);
      load_instr = program_words[i];
      load_enable = 1;
    end
    @(negedge clk);
    load_enable = 0;
    program_size = 7'(size);
    reset = 0;
    run = 1;

    // Sample mid-cycle before WB commits at the next rising edge.
    for (cycle = 1; cycle <= size + 3; cycle++) begin
      #1;
      check(!done, "Pipeline done before final commit");
      check_slot(if_slot, cycle - 1, "IF");
      check_slot(if_id, cycle - 2, "ID");
      check_slot(id_exe.slot, cycle - 3, "EXE");
      check_slot(exe_wb.slot, cycle - 4, "WB");
      check(wb.enable === (exe_wb.slot.valid &&
            !(exe_wb.slot.instr[24:23] == 2'b11 && exe_wb.slot.instr[18:15] == 4'd0)),
            "WB enable does not match instruction");
      if (wb.enable) check(wb.addr === exe_wb.slot.instr[4:0], "Wrong WB destination");
      check(id_forwarded === expected_bypass(if_id, wb), $sformatf("Wrong ID bypass at cycle %0d", cycle));
      check(exe_forwarded === expected_bypass(id_exe.slot, wb),
            $sformatf("Wrong EXE bypass at cycle %0d", cycle));
      if (exe_wb.slot.valid) retired_ops[op_index(exe_wb.slot.instr)] = 1'b1;
      if (smoke) check_smoke(cycle);
      $fdisplay(results_fd, "Cycle %0d | IF %s | ID %s | EXE %s | WB %s", cycle,
                describe(if_slot), describe(if_id), describe(id_exe.slot), describe(exe_wb.slot));
      $fdisplay(results_fd, "  ID reads=%096h bypass=%03b", reg_reads, id_forwarded);
      $fdisplay(results_fd, "  EXE sources=%04h used=%03b operands=%096h bypass=%03b",
                id_exe.source_addr, id_exe.source_used, exe_operands, exe_forwarded);
      $fdisplay(results_fd, "  WB enable=%b rd=%0d data=%032h", wb.enable, wb.addr, wb.data);
      @(negedge clk);
    end
    check(done && !wb.enable, "Pipeline did not drain after the final commit");
    if ($test$plusargs("all_ops")) check(&retired_ops, "Some instruction classes did not retire");
    $fdisplay(results_fd, "Instruction classes retired: %0d/25", $countones(retired_ops));
    for (int i = 0; i < 32; i++) begin
      check(dut.decode.rf.regs[i] === expected[i],
            $sformatf("r%0d expected %032h, got %032h", i, expected[i], dut.decode.rf.regs[i]));
      $fdisplay(results_fd, "r%02d = %032h", i, dut.decode.rf.regs[i]);
    end
    $fdisplay(results_fd, "RESULT: PASS (%0d cycles, %0d instructions, 32 registers)", size + 3, size);
    $fclose(results_fd);
    $display("RESULT: PASS (%0d cycles, %0d instructions, 32 registers)", size + 3, size);
    $finish;
  end
endmodule
