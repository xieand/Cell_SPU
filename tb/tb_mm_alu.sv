// Self-checking testbench for mm_alu.
// Runs hand-checked test cases, then random tests compared against a reference model.
// Options: +seed=<n> +nrand=<tests per instruction> +results=<output file>
module tb_mm_alu;

  logic [24:0]  instr;
  logic [127:0] rs1, rs2, rs3;
  logic [127:0] rd;
  logic [4:0]   rd_dst;
  logic         reg_write;

  mm_alu dut (.*);

  //============================================================================
  // Instruction Encodings
  // These values are taken directly from the project specification.
  //============================================================================
  localparam logic [2:0] SIMALS = 3'b000, SIMAHS = 3'b001, SIMSLS = 3'b010, SIMSHS = 3'b011,
                         SLMALS = 3'b100, SLMAHS = 3'b101, SLMSLS = 3'b110, SLMSHS = 3'b111;

  localparam logic [3:0] R3_NOP   = 4'b0000, R3_ABSDB = 4'b0001, R3_AU    = 4'b0010,
                         R3_CNT1W = 4'b0011, R3_AHS   = 4'b0100, R3_AND   = 4'b0101,
                         R3_BCW   = 4'b0110, R3_MAXWS = 4'b0111, R3_MINWS = 4'b1000,
                         R3_MLHU  = 4'b1001, R3_MLHCU = 4'b1010, R3_OR    = 4'b1011,
                         R3_CNTLZ = 4'b1100, R3_ROTW  = 4'b1101, R3_SFWU  = 4'b1110,
                         R3_SFHS  = 4'b1111;

  localparam int NUM_CLASSES = 25;  // One for LI, eight for R4, and sixteen for R3.

  string CLASS_NAME [NUM_CLASSES] = '{
    "LI",
    "SIMALS", "SIMAHS", "SIMSLS", "SIMSHS", "SLMALS", "SLMAHS", "SLMSLS", "SLMSHS",
    "NOP", "ABSDB", "AU", "CNT1W", "AHS", "AND", "BCW", "MAXWS",
    "MINWS", "MLHU", "MLHCU", "OR", "CNTLZ", "ROTW", "SFWU", "SFHS"
  };

  localparam longint I16_MAX = 32767;
  localparam longint I16_MIN = -32768;
  localparam longint I32_MAX = 64'sd2147483647;
  localparam longint I32_MIN = -64'sd2147483648;
  localparam longint I64_MAX = 64'sh7FFF_FFFF_FFFF_FFFF;
  localparam longint I64_MIN = 64'sh8000_0000_0000_0000;

  function automatic logic [24:0] enc_li(input logic [2:0] idx, input logic [15:0] imm,
                                         input logic [4:0] d);
    return {1'b0, idx, imm, d};
  endfunction

  function automatic logic [24:0] enc_r4(input logic [2:0] mode,
                                         input logic [4:0] r3, input logic [4:0] r2,
                                         input logic [4:0] r1, input logic [4:0] d);
    return {2'b10, mode, r3, r2, r1, d};
  endfunction

  function automatic logic [24:0] enc_r3(input logic [3:0] op,
                                         input logic [4:0] r2, input logic [4:0] r1,
                                         input logic [4:0] d, input logic [3:0] hi = 4'b0000);
    return {2'b11, hi, op, r2, r1, d};
  endfunction

  function automatic int op_class(input logic [24:0] ins);
    if (!ins[24])      return 0;
    else if (!ins[23]) return 1 + ins[22:20];
    else               return 9 + ins[18:15];
  endfunction

  function automatic string hex128(input logic [127:0] v);
    return $sformatf("%h_%h_%h_%h", v[127:96], v[95:64], v[63:32], v[31:0]);
  endfunction

  //============================================================================
  // Reference Model
  // Computes the expected result of each instruction using integer arithmetic.
  //============================================================================
  function automatic longint clamp(input longint v, input longint lo, input longint hi);
    if (v > hi) return hi;
    if (v < lo) return lo;
    return v;
  endfunction

  function automatic void ref_model(input  logic [24:0]  ins,
                                    input  logic [127:0] a,    // rs1 (holds the old rd for LI)
                                    input  logic [127:0] b,    // rs2
                                    input  logic [127:0] c,    // rs3
                                    output logic [127:0] r,
                                    output logic         we);
    r  = '0;
    we = 1'b1;

    if (ins[24] == 1'b0) begin : li
      int unsigned  sh;
      logic [127:0] mask;
      sh   = 16 * ins[23:21];
      mask = 128'hFFFF << sh;
      r    = (a & ~mask) | ({112'b0, ins[20:5]} << sh);
    end

    else if (ins[23] == 1'b0) begin : r4
      bit is_long, is_sub, is_high;
      is_long = ins[22];
      is_sub  = ins[21];
      is_high = ins[20];
      if (!is_long) begin
        for (int i = 0; i < 4; i++) begin
          logic signed [15:0] x, y;
          logic signed [31:0] acc;
          longint             p, s;
          x   = is_high ? c[32*i+16 +: 16] : c[32*i +: 16];
          y   = is_high ? b[32*i+16 +: 16] : b[32*i +: 16];
          acc = a[32*i +: 32];
          p   = longint'(x) * longint'(y);
          s   = longint'(acc);
          if (is_sub) s = s - p;
          else        s = s + p;
          if      (s > I32_MAX) s = I32_MAX;
          else if (s < I32_MIN) s = I32_MIN;
          r[32*i +: 32] = s[31:0];
        end
      end else begin
        // For 64-bit lanes, the sum is allowed to wrap and overflow is detected from the signs.
        for (int i = 0; i < 2; i++) begin
          int     x, y;
          longint p, acc, s;
          x   = is_high ? c[64*i+32 +: 32] : c[64*i +: 32];
          y   = is_high ? b[64*i+32 +: 32] : b[64*i +: 32];
          p   = longint'(x) * longint'(y);
          acc = a[64*i +: 64];
          if (!is_sub) begin
            s = acc + p;
            if      (acc >= 0 && p >= 0 && s <  0) s = I64_MAX;
            else if (acc <  0 && p <  0 && s >= 0) s = I64_MIN;
          end else begin
            s = acc - p;
            if      (acc >= 0 && p <  0 && s <  0) s = I64_MAX;
            else if (acc <  0 && p >  0 && s >= 0) s = I64_MIN;
          end
          r[64*i +: 64] = s;
        end
      end
    end

    else begin : r3
      case (ins[18:15])
        R3_NOP: we = 1'b0;

        R3_ABSDB:
          for (int i = 0; i < 16; i++) begin
            int x, y, d;
            x = a[8*i +: 8];
            y = b[8*i +: 8];
            d = x - y;
            if (d < 0) d = -d;
            r[8*i +: 8] = d[7:0];
          end

        R3_AU:
          for (int i = 0; i < 4; i++) begin
            int unsigned x, y;
            x = a[32*i +: 32];
            y = b[32*i +: 32];
            r[32*i +: 32] = x + y;
          end

        R3_CNT1W:
          for (int i = 0; i < 4; i++)
            r[32*i +: 32] = $countones(a[32*i +: 32]);

        R3_AHS:
          for (int i = 0; i < 8; i++) begin
            shortint x, y;
            longint  s;
            x = a[16*i +: 16];
            y = b[16*i +: 16];
            s = clamp(longint'(x) + longint'(y), I16_MIN, I16_MAX);
            r[16*i +: 16] = s[15:0];
          end

        R3_AND: r = a & b;

        R3_BCW: r = {a[31:0], a[31:0], a[31:0], a[31:0]};

        R3_MAXWS, R3_MINWS:
          for (int i = 0; i < 4; i++) begin
            int x, y;
            x = a[32*i +: 32];
            y = b[32*i +: 32];
            if (ins[18:15] == R3_MAXWS) r[32*i +: 32] = (x > y) ? x : y;
            else                        r[32*i +: 32] = (x < y) ? x : y;
          end

        R3_MLHU, R3_MLHCU:
          for (int i = 0; i < 4; i++) begin
            int unsigned x, y;
            x = a[32*i +: 16];
            y = (ins[18:15] == R3_MLHU) ? b[32*i +: 16] : ins[14:10];
            r[32*i +: 32] = x * y;
          end

        R3_OR: r = a | b;

        R3_CNTLZ:
          for (int i = 0; i < 4; i++) begin
            int n;
            n = 0;
            while (n < 32 && a[32*i + 31 - n] == 1'b0) n++;
            r[32*i +: 32] = n;
          end

        R3_ROTW:
          for (int i = 0; i < 4; i++) begin
            int unsigned w, n;
            w = a[32*i +: 32];
            n = b[32*i +: 5];
            r[32*i +: 32] = (n == 0) ? w : ((w >> n) | (w << (32 - n)));
          end

        R3_SFWU:
          for (int i = 0; i < 4; i++) begin
            int unsigned x, y;
            x = a[32*i +: 32];
            y = b[32*i +: 32];
            r[32*i +: 32] = y - x;
          end

        R3_SFHS:
          for (int i = 0; i < 8; i++) begin
            shortint x, y;
            longint  s;
            x = a[16*i +: 16];
            y = b[16*i +: 16];
            s = clamp(longint'(y) - longint'(x), I16_MIN, I16_MAX);
            r[16*i +: 16] = s[15:0];
          end
      endcase
    end
  endfunction

  //============================================================================
  // Checking and Logging
  //============================================================================
  int fd;
  int unsigned n_checks, n_errors;
  int unsigned class_pass [NUM_CLASSES];
  int unsigned class_fail [NUM_CLASSES];
  localparam int MAX_REPORTED_RANDOM_FAILS = 10;

  task automatic log_line(input string s);
    $display("%s", s);
    if (fd) $fdisplay(fd, "%s", s);
  endtask

  task automatic log_vector(input string tag, input logic [24:0] ins,
                            input logic [127:0] a, input logic [127:0] b, input logic [127:0] c,
                            input logic [127:0] exp_rd, input logic exp_we);
    log_line($sformatf("%s %-6s instr=%b (0x%07h)", tag, CLASS_NAME[op_class(ins)], ins, ins));
    log_line($sformatf("    rs1      = %s", hex128(a)));
    log_line($sformatf("    rs2      = %s", hex128(b)));
    log_line($sformatf("    rs3      = %s", hex128(c)));
    log_line($sformatf("    expected : rd = %s  rd_dst = %0d  reg_write = %b", hex128(exp_rd), ins[4:0], exp_we));
    log_line($sformatf("    actual   : rd = %s  rd_dst = %0d  reg_write = %b", hex128(rd), rd_dst, reg_write));
  endtask

  // Check the encoded destination even for NOP. Check rd only on writes.
  function automatic bit outputs_match(input logic [4:0] exp_dst,
                                       input logic [127:0] exp_rd, input logic exp_we);
    return (rd_dst === exp_dst) && (reg_write === exp_we) && (!exp_we || rd === exp_rd);
  endfunction

  task automatic drive(input logic [24:0] ins,
                       input logic [127:0] a, input logic [127:0] b, input logic [127:0] c);
    instr = ins;
    rs1   = a;
    rs2   = b;
    rs3   = c;
    #10;
  endtask

  task automatic directed(input logic [24:0] ins,
                          input logic [127:0] a, input logic [127:0] b, input logic [127:0] c,
                          input logic [127:0] golden, input logic golden_we = 1'b1);
    logic [127:0] model_rd;
    logic         model_we;
    bit           dut_ok, model_ok;
    int           k;

    drive(ins, a, b, c);
    ref_model(ins, a, b, c, model_rd, model_we);
    dut_ok   = outputs_match(ins[4:0], golden, golden_we);
    model_ok = (model_we === golden_we) && (!golden_we || model_rd === golden);
    k        = op_class(ins);
    n_checks++;

    if (dut_ok && model_ok) begin
      class_pass[k]++;
      log_vector("[DIRECTED] PASS", ins, a, b, c, golden, golden_we);
    end else begin
      class_fail[k]++;
      n_errors++;
      log_vector("[DIRECTED] FAIL", ins, a, b, c, golden, golden_we);
      if (!dut_ok)   $error("DUT mismatch on directed %s", CLASS_NAME[k]);
      if (!model_ok) $error("Reference model disagrees with golden on %s: model rd = %s we = %b",
                            CLASS_NAME[k], hex128(model_rd), model_we);
    end
  endtask

  task automatic random_check(input logic [24:0] ins,
                              input logic [127:0] a, input logic [127:0] b, input logic [127:0] c);
    logic [127:0] exp_rd;
    logic         exp_we;
    int           k;

    drive(ins, a, b, c);
    ref_model(ins, a, b, c, exp_rd, exp_we);
    k = op_class(ins);
    n_checks++;

    if (outputs_match(ins[4:0], exp_rd, exp_we)) begin
      class_pass[k]++;
    end else begin
      class_fail[k]++;
      n_errors++;
      if (class_fail[k] <= MAX_REPORTED_RANDOM_FAILS) begin
        log_vector("[RANDOM]   FAIL", ins, a, b, c, exp_rd, exp_we);
        $error("DUT mismatch on random %s", CLASS_NAME[k]);
      end
    end
  endtask

  // Half of the operands are fully random. For the other half, each halfword is
  // picked from a list of edge values so that saturation cases are exercised.
  function automatic logic [127:0] rand_operand();
    logic [127:0] v;
    if ($urandom_range(1, 0) == 0)
      return {$urandom, $urandom, $urandom, $urandom};
    for (int i = 0; i < 8; i++)
      case ($urandom_range(5, 0))
        0:       v[16*i +: 16] = 16'h0000;
        1:       v[16*i +: 16] = 16'hFFFF;
        2:       v[16*i +: 16] = 16'h7FFF;
        3:       v[16*i +: 16] = 16'h8000;
        4:       v[16*i +: 16] = 16'h0001;
        default: v[16*i +: 16] = $urandom;
      endcase
    return v;
  endfunction

  function automatic logic [24:0] rand_instr(input int k);
    logic [24:0] ins;
    ins = $urandom;
    if (k == 0)     ins[24]    = 1'b0;
    else if (k < 9) begin
      ins[24:23] = 2'b10;
      ins[22:20] = 3'(k - 1);
    end else begin
      ins[24:23] = 2'b11;
      ins[18:15] = 4'(k - 9);
    end
    return ins;
  endfunction

  //============================================================================
  // Directed Tests
  // The expected value for each of these tests was calculated by hand.
  //============================================================================
  task automatic run_directed();
    logic [127:0] a, b, c;
    logic [127:0] r4i_rs3, r4i_rs2, r4i_rs1, r4i_rs3_hi, r4i_rs2_hi;
    logic [127:0] r4l_rs3, r4l_rs2, r4l_rs1;

    log_line("==================== Directed tests ====================");

    // LI tests. The old value of rd is supplied on rs1.
    a = 128'h0123_4567_89AB_CDEF_FEDC_BA98_7654_3210;
    directed(enc_li(3'd0, 16'hBEEF, 5'd0), a, '0, '0, 128'h0123_4567_89AB_CDEF_FEDC_BA98_7654_BEEF);
    directed(enc_li(3'd3, 16'hBEEF, 5'd1), a, '0, '0, 128'h0123_4567_89AB_CDEF_BEEF_BA98_7654_3210);
    directed(enc_li(3'd7, 16'hBEEF, 5'd1), a, '0, '0, 128'hBEEF_4567_89AB_CDEF_FEDC_BA98_7654_3210);
    directed(enc_li(3'd5, 16'h0000, 5'd31), '1, '0, '0, 128'hFFFF_FFFF_0000_FFFF_FFFF_FFFF_FFFF_FFFF);

    // R4 integer tests (16x16 -> 32 bits).
    // Lane products (low halves): 3*4=12, -1*5=-5, -32768*-32768=2^30, -32768*32767
    // Lane accumulators:          16,     0,       0x7FFFFFFF,         0x80000000
    r4i_rs3    = 128'hAAAA_8000_5555_8000_7777_FFFF_1234_0003;
    r4i_rs2    = 128'hBBBB_7FFF_6666_8000_8888_0005_9999_0004;
    r4i_rs1    = 128'h8000_0000_7FFF_FFFF_0000_0000_0000_0010;
    // The same operands, moved into the high 16 bits with junk in the low 16 bits.
    r4i_rs3_hi = 128'h8000_AAAA_8000_5555_FFFF_7777_0003_1234;
    r4i_rs2_hi = 128'h7FFF_BBBB_8000_6666_0005_8888_0004_9999;

    directed(enc_r4(SIMALS, 5'd3, 5'd2, 5'd1, 5'd4), r4i_rs1, r4i_rs2, r4i_rs3,
             128'h8000_0000_7FFF_FFFF_FFFF_FFFB_0000_001C);   // Lanes 3 and 2 saturate.
    directed(enc_r4(SIMAHS, 5'd3, 5'd2, 5'd1, 5'd4), r4i_rs1, r4i_rs2_hi, r4i_rs3_hi,
             128'h8000_0000_7FFF_FFFF_FFFF_FFFB_0000_001C);
    directed(enc_r4(SIMSLS, 5'd3, 5'd2, 5'd1, 5'd4), r4i_rs1, r4i_rs2, r4i_rs3,
             128'hBFFF_8000_3FFF_FFFF_0000_0005_0000_0004);   // No lanes saturate.
    directed(enc_r4(SIMSHS, 5'd3, 5'd2, 5'd1, 5'd4), r4i_rs1, r4i_rs2_hi, r4i_rs3_hi,
             128'hBFFF_8000_3FFF_FFFF_0000_0005_0000_0004);
    // Subtraction that saturates in both directions.
    directed(enc_r4(SIMSLS, 5'd3, 5'd2, 5'd1, 5'd4),
             128'hFFFF_FFFF_0000_0000_7FFF_FFFF_8000_0000,
             128'h5555_1234_6666_7FFF_7777_7FFF_8888_8000,
             128'h1111_0000_2222_7FFF_3333_8000_4444_8000,
             128'hFFFF_FFFF_C000_FFFF_7FFF_FFFF_8000_0000);

    // R4 long tests (32x32 -> 64 bits).
    // Lane 0: 2 * -3 = -6 with acc = 100. Lane 1: -2^31 * -2^31 = 2^62 with acc = 0x7FFF..F.
    r4l_rs3 = 128'hDEAD_BEEF_8000_0000_CAFE_F00D_0000_0002;
    r4l_rs2 = 128'h1234_5678_8000_0000_8765_4321_FFFF_FFFD;
    r4l_rs1 = 128'h7FFF_FFFF_FFFF_FFFF_0000_0000_0000_0064;
    directed(enc_r4(SLMALS, 5'd3, 5'd2, 5'd1, 5'd4), r4l_rs1, r4l_rs2, r4l_rs3,
             128'h7FFF_FFFF_FFFF_FFFF_0000_0000_0000_005E);   // Lane 1 saturates.
    directed(enc_r4(SLMSLS, 5'd3, 5'd2, 5'd1, 5'd4), r4l_rs1, r4l_rs2, r4l_rs3,
             128'h3FFF_FFFF_FFFF_FFFF_0000_0000_0000_006A);
    // Lane 0: -2^31 * (2^31-1) added to INT64_MIN saturates. Lane 1: 16*16 + (-256) = 0.
    directed(enc_r4(SLMAHS, 5'd3, 5'd2, 5'd1, 5'd4),
             128'hFFFF_FFFF_FFFF_FF00_8000_0000_0000_0000,
             128'h0000_0010_CCCC_CCCC_7FFF_FFFF_DDDD_DDDD,
             128'h0000_0010_AAAA_AAAA_8000_0000_BBBB_BBBB,
             128'h0000_0000_0000_0000_8000_0000_0000_0000);
    // Lane 0: INT64_MIN - 2^62 saturates to min. Lane 1: INT64_MAX minus a negative saturates to max.
    directed(enc_r4(SLMSHS, 5'd3, 5'd2, 5'd1, 5'd4),
             128'h7FFF_FFFF_FFFF_FFFF_8000_0000_0000_0000,
             128'h7FFF_FFFF_3333_3333_8000_0000_4444_4444,
             128'h8000_0000_1111_1111_8000_0000_2222_2222,
             128'h7FFF_FFFF_FFFF_FFFF_8000_0000_0000_0000);

    // R3 tests. NOP must leave reg_write low, even with the upper opcode bits set.
    directed(enc_r3(R3_NOP, 5'd2, 5'd1, 5'd3), '1, '1, '1, '0, 1'b0);
    directed(enc_r3(R3_NOP, 5'd2, 5'd1, 5'd31, 4'b1010), '1, '1, '1, '0, 1'b0);

    // Bytes are treated as unsigned, so 0x80 vs 0x7F gives 1.
    directed(enc_r3(R3_ABSDB, 5'd2, 5'd1, 5'd3),
             128'h00FF_1080_7F01_050A_FF00_64C8_3344_AA55,
             128'hFF00_207F_8001_0A05_FF01_C864_4433_55AA, '0,
             128'hFFFF_1001_0100_0505_0001_6464_1111_5555);

    directed(enc_r3(R3_AU, 5'd2, 5'd1, 5'd3),
             128'hFFFF_FFFF_0000_0001_8000_0000_1234_5678,
             128'h0000_0002_FFFF_FFFF_8000_0000_1111_1111, '0,
             128'h0000_0001_0000_0000_0000_0000_2345_6789);

    directed(enc_r3(R3_CNT1W, 5'd2, 5'd1, 5'd3),
             128'hFFFF_FFFF_0000_0000_8000_0001_F0F0_1234, '0, '0,
             128'h0000_0020_0000_0000_0000_0002_0000_000D);

    directed(enc_r3(R3_AHS, 5'd2, 5'd1, 5'd3),
             128'h7FFF_8000_0001_FFFF_4000_C000_1234_8001,
             128'h0001_FFFF_0002_0001_4000_C000_EDCC_FFFF, '0,
             128'h7FFF_8000_0003_0000_7FFF_8000_0000_8000);

    directed(enc_r3(R3_AND, 5'd2, 5'd1, 5'd3),
             128'hFFFF_0000_AAAA_5555_1234_5678_9ABC_DEF0,
             128'h0F0F_FFFF_5555_FFFF_FFFF_0000_F0F0_0F0F, '0,
             128'h0F0F_0000_0000_5555_1234_0000_90B0_0E00);

    directed(enc_r3(R3_OR, 5'd2, 5'd1, 5'd3),
             128'hFFFF_0000_AAAA_5555_1234_5678_9ABC_DEF0,
             128'h0F0F_FFFF_5555_FFFF_FFFF_0000_F0F0_0F0F, '0,
             128'hFFFF_FFFF_FFFF_FFFF_FFFF_5678_FAFC_DFFF);

    directed(enc_r3(R3_BCW, 5'd2, 5'd1, 5'd3),
             128'h1111_1111_2222_2222_3333_3333_DEAD_BEEF, '0, '0,
             128'hDEAD_BEEF_DEAD_BEEF_DEAD_BEEF_DEAD_BEEF);

    // Signed comparison: 0x80000000 < 0x7FFFFFFF, -1 < 1, and 5 > -5.
    a = 128'h8000_0000_7FFF_FFFF_FFFF_FFFF_0000_0005;
    b = 128'h7FFF_FFFF_8000_0000_0000_0001_FFFF_FFFB;
    directed(enc_r3(R3_MAXWS, 5'd2, 5'd1, 5'd3), a, b, '0,
             128'h7FFF_FFFF_7FFF_FFFF_0000_0001_0000_0005);
    directed(enc_r3(R3_MINWS, 5'd2, 5'd1, 5'd3), a, b, '0,
             128'h8000_0000_8000_0000_FFFF_FFFF_FFFF_FFFB);

    directed(enc_r3(R3_MLHU, 5'd2, 5'd1, 5'd3),
             128'hAAAA_FFFF_0000_0002_1234_0100_FFFF_0000,
             128'hBBBB_FFFF_0000_0003_5678_0100_FFFF_1234, '0,
             128'hFFFE_0001_0000_0006_0001_0000_0000_0000);

    // The rs2 operand is ignored. The 5-bit rs2 field is used as the constant.
    directed(enc_r3(R3_MLHCU, 5'd31, 5'd1, 5'd3),
             128'hABCD_FFFF_0000_0002_0000_0000_FFFF_0001, '1, '0,
             128'h001E_FFE1_0000_003E_0000_0000_0000_001F);
    directed(enc_r3(R3_MLHCU, 5'd7, 5'd1, 5'd3),
             128'h0000_0003_0000_0000_FFFF_0000_1111_1000, '1, '0,
             128'h0000_0015_0000_0000_0000_0000_0000_7000);

    directed(enc_r3(R3_CNTLZ, 5'd2, 5'd1, 5'd3),
             128'h0000_0000_0000_0001_8000_0000_0000_FFFF, '0, '0,
             128'h0000_0020_0000_001F_0000_0000_0000_0010);

    // Rotate amounts of 0, 4, 33 and 31. Only the 5 LSBs are used, so 33 rotates by 1.
    directed(enc_r3(R3_ROTW, 5'd2, 5'd1, 5'd3),
             128'h1234_5678_1234_5678_0000_0001_8000_0001,
             128'hFFFF_FFE0_0000_0004_0000_0021_0000_001F, '0,
             128'h1234_5678_8123_4567_8000_0000_0000_0003);

    // Note that SFWU computes rd = rs2 - rs1.
    directed(enc_r3(R3_SFWU, 5'd2, 5'd1, 5'd3),
             128'h0000_0001_0000_0005_FFFF_FFFF_0000_0000,
             128'h0000_0000_0000_0003_0000_0000_FFFF_FFFF, '0,
             128'hFFFF_FFFF_FFFF_FFFE_0000_0001_FFFF_FFFF);

    directed(enc_r3(R3_SFHS, 5'd2, 5'd1, 5'd3),
             128'h0001_FFFF_0005_8000_7FFF_0001_0000_1234,
             128'h8000_7FFF_0003_0000_8000_0001_8000_2234, '0,
             128'h8000_7FFF_FFFE_7FFF_8000_0000_8000_1000);

    // The upper opcode bits [22:19] should have no effect.
    directed(enc_r3(R3_AU, 5'd2, 5'd1, 5'd3, 4'b1111),
             128'hFFFF_FFFF_0000_0001_8000_0000_1234_5678,
             128'h0000_0002_FFFF_FFFF_8000_0000_1111_1111, '0,
             128'h0000_0001_0000_0000_0000_0000_2345_6789);
  endtask

  //============================================================================
  // Main Test Sequence
  //============================================================================
  initial begin
    int unsigned seed, nrand;
    string       results_path;

    if (!$value$plusargs("seed=%d", seed))            seed         = 345;
    if (!$value$plusargs("nrand=%d", nrand))          nrand        = 2000;
    if (!$value$plusargs("results=%s", results_path)) results_path = "alu_results.txt";
    void'($urandom(seed));

    fd = $fopen(results_path, "w");
    if (!fd) $warning("Could not open %s; logging to console only", results_path);

    log_line("ESE 345 Part 1: multimedia ALU verification");
    log_line($sformatf("seed = %0d, random vectors per instruction = %0d", seed, nrand));

    instr = '0; rs1 = '0; rs2 = '0; rs3 = '0;
    #10;

    run_directed();

    log_line("==================== Random tests ======================");
    for (int k = 0; k < NUM_CLASSES; k++)
      for (int n = 0; n < nrand; n++)
        random_check(rand_instr(k), rand_operand(), rand_operand(), rand_operand());

    log_line("==================== Summary ===========================");
    log_line("instr    pass   fail");
    for (int k = 0; k < NUM_CLASSES; k++)
      log_line($sformatf("%-6s %6d %6d", CLASS_NAME[k], class_pass[k], class_fail[k]));
    log_line($sformatf("total checks = %0d, errors = %0d", n_checks, n_errors));
    log_line(n_errors == 0 ? "RESULT: PASS" : "RESULT: FAIL");

    if (fd) $fclose(fd);
    $finish;
  end

endmodule
