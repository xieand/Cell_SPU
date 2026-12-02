# Part 2 live demonstration — Cell SPU

The goal is to assemble the provided sample program, execute the resulting 25-bit instructions on the SystemVerilog pipeline, and demonstrate that the results agree with independent expectations. Allow time to explain the processor and answer the five technical questions during the 30-minute presentation. Be ready to compile and run before entering; arrive 10 minutes before the scheduled time.

On December 1, 2026, the sample program passed in Active-HDL 17 Student Edition with 53 instructions, 56 execution cycles, all 25 instruction classes, and all 32 registers matching. An independent sequential calculation matched all 49 intermediate register writes and all four NOP write suppressions in the cycle-by-cycle log. The forwarding smoke test and the other three pipeline regressions also passed. The steps below generate the sample program inputs, logs, and native waveforms under `runs/`.

For the full instruction set, source map, and architecture details, see [README.md](README.md).

## 1. Prepare the simulator

Open the Active-HDL GUI. In the Active-HDL Console, replace `C:/projects/Cell_SPU` in both arguments with the full path to your clone, using forward slashes. Build the pipeline testbench before the presentation.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" build
```

The macro creates or opens `runs/active_hdl/cell_spu_demo.aws` and compiles the package, pipeline RTL, and `tb_mm_pipeline`. If you restart Active-HDL, reopen that workspace or rerun `build`. Rerun `build` after changing a SystemVerilog source file. Run the PowerShell commands for assembly and log inspection from the repository root with Python 3.10 or newer available.

## Sample program

### 2. Convert the sample program syntax without changing the instructions

The original `test_assembly.txt` contains 53 instructions. The following is a syntax-only conversion to the dialect accepted by [`tools/assemble.py`](tools/assemble.py). Do not alter any register number, immediate value, instruction order, or NOP position. Do not insert stalls or additional instructions into this test.

| Sample program syntax | Assembler syntax |
| --- | --- |
| `$0` … `$31` | `r0` … `r31` |
| `LI $0, 0x6767, 0` (`rd, immediate, index`) | `li r0, 0, 0x6767` (`rd, index, immediate`) |
| `SIMALW` / `SIMAHW` | `simals` / `simahs` |
| `SIMSLW` / `SIMSHW` | `simsls` / `simshs` |
| `SLMALW` / `SLMAHW` | `slmals` / `slmahs` |
| `SLMSLW` / `SLMSHW` | `slmsls` / `slmshs` |
| `MLHCU $17, $1, 5` | `mlhcu r17, r1, 5` (constant, not a register) |
| `NOP` | `nop` (no operands) |

All other mnemonics stay the same (the assembler accepts either case). R4 operands remain in `rd, rs1, rs2, rs3` order. LI index 0 identifies the rightmost 16 bits of `rd`. Register `r0` is writable in this design, not a MIPS-style constant-zero register.

Run this PowerShell block from the repository root to create `runs/ta/ta_test.asm`. You can also save the assembly text inside the here-string as plain ASCII or UTF-8 without a BOM. If you prepared the sample program in advance, check that it matches this version and assemble it again in step 4.

```powershell
New-Item -ItemType Directory -Force -Path runs/ta | Out-Null
@'
li r0, 0, 0x6767
li r1, 0, 0x0123
li r2, 0, 0x4567
li r3, 0, 0x89ab
li r4, 0, 0xcdef
li r5, 0, 0x0ece
li r6, 0, 0x0345
li r7, 0, 0x0f0f
li r8, 0, 0xffff
li r9, 0, 0x8000
li r10, 0, 0x7fff
nop
nop
simals r11, r1, r2, r3
simahs r12, r11, r4, r5
simsls r13, r2, r3, r4
simshs r14, r13, r5, r6
slmals r15, r3, r4, r5
slmahs r16, r15, r6, r7
slmsls r17, r4, r5, r6
slmshs r18, r17, r7, r8
nop
nop
absdb r19, r1, r2
absdb r20, r19, r9
au r21, r2, r3
au r22, r21, r4
cnt1w r23, r6
cnt1w r24, r23
ahs r25, r8, r9
ahs r26, r25, r10
or r27, r1, r2
or r28, r27, r3
bcw r29, r4
bcw r30, r29
maxws r11, r5, r6
minws r12, r11, r7
minws r13, r8, r9
maxws r14, r13, r10
mlhu r15, r6, r7
mlhu r16, r15, r8
mlhcu r17, r1, 5
mlhcu r18, r17, 3
and r19, r2, r3
and r20, r19, r4
cntlz r21, r8
cntlz r22, r21
rotw r23, r1, r2
rotw r24, r23, r3
sfwu r25, r3, r4
sfwu r26, r25, r5
sfhs r27, r6, r7
sfhs r28, r27, r8
'@ | Set-Content -Encoding ascii runs/ta/ta_test.asm
```

This conversion was checked instruction by instruction against the original sample program. Each assembled word was also decoded back to its original operation, register numbers, and immediate values; all 53 matched.

### 3. Create the expected final register file

The 32 lines below contain the independently calculated expected result, one full 128-bit hexadecimal value per register, in order from `r0` to `r31`. The least significant 32-bit word is on the right. Save the file exactly as shown, without labels or `0x` prefixes, so the pipeline testbench can compare every register after the final WB commits.

```powershell
@'
00000000000000000000000000006767
00000000000000000000000000000123
00000000000000000000000000004567
000000000000000000000000000089ab
0000000000000000000000000000cdef
00000000000000000000000000000ece
00000000000000000000000000000345
00000000000000000000000000000f0f
0000000000000000000000000000ffff
00000000000000000000000000008000
00000000000000000000000000007fff
00000000000000000000000000000ece
00000000000000000000000000000ece
00000000000000000000000000008000
00000000000000000000000000008000
00000000000000000000000000313c0b
0000000000000000000000003c0ac3f5
000000000000000000000000000005af
0000000000000000000000000000110d
00000000000000000000000000000123
00000000000000000000000000000123
00000020000000200000002000000010
0000001a0000001a0000001a0000001b
00000000000000000000000046000002
0000000000000000000000000048c000
00000000000000000000000000004444
000000000000000000000000ffffca8a
00000000000000000000000000000bca
0000000000000000000000000000f435
0000cdef0000cdef0000cdef0000cdef
0000cdef0000cdef0000cdef0000cdef
00000000000000000000000000000000
'@ | Set-Content -Encoding ascii runs/ta/ta_test.expected
```

Notice that `r0 = 0x6767` while `r31` remains zero. `r29` and `r30` hold four copies of the word `0x0000cdef` because of BCW. Many earlier results are overwritten (in particular `r11`–`r28`); the final register file alone cannot prove that those earlier writes were correct.

### 4. Assemble, run, and show actual output

Assemble the sample program in PowerShell and confirm that it contains exactly 53 instructions.

```powershell
python tools/assemble.py runs/ta/ta_test.asm runs/ta/ta_test.bin
if ($LASTEXITCODE -ne 0) { throw 'Sample program assembly failed' }
$words = @(Get-Content runs/ta/ta_test.bin)
$invalid = @($words | Where-Object { $_ -notmatch '^[01]{25}$' })
if ($words.Count -ne 53 -or $invalid.Count -ne 0) { throw 'Expected exactly 53 25-bit words' }
```

In the Active-HDL Console, run the assembled program against `runs/ta/ta_test.expected`.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" sample
```

Read the new results in PowerShell.

```powershell
Get-Content runs/ta/ta_test_results.txt -Tail 34
```

The assembler creates 53 lines of 25 binary digits. The first word (`li r0, 0, 0x6767`) is `0000011001110110011100000`, with LI flag `0`, index `000`, immediate `0110011101100111`, and destination `00000`. The testbench loads the words into the instruction buffer, releases reset, runs the processor, and drains all four stages. Check the coverage and result lines in the run log.

```text
Instruction classes retired: 25/25
[32 register values are printed here]
RESULT: PASS (56 cycles, 53 instructions, 32 registers)
```

Show both lines in the actual results file during the presentation. The program fits in 53 of 64 slots, retires 4 NOPs, and makes 49 register writes. The sample program takes 56 execution cycles (53 + 3), excluding reset and loading.

### 5. Check the intermediate writebacks

The log gives four lines per execution cycle, including `IF/ID/EXE/WB` PC/opcode, raw register reads, forwarding masks, EXE source addresses and operands, and `WB enable`, `rd`, and `data`. It samples before the next rising edge commits WB. With cycle numbering starting at 1, instruction PC `p` reaches WB in cycle `p + 4`.

Use this independent writeback reference. All entries matched the December 1 Active-HDL run. The PC is the zero-based instruction address. A NOP occupies a valid WB slot with `enable=0` and leaves the register file untouched.

```text
PC | WB cycle | instruction | destination | expected 128-bit hex
00 | 04 | li     | r00 | 00000000000000000000000000006767
01 | 05 | li     | r01 | 00000000000000000000000000000123
02 | 06 | li     | r02 | 00000000000000000000000000004567
03 | 07 | li     | r03 | 000000000000000000000000000089ab
04 | 08 | li     | r04 | 0000000000000000000000000000cdef
05 | 09 | li     | r05 | 00000000000000000000000000000ece
06 | 10 | li     | r06 | 00000000000000000000000000000345
07 | 11 | li     | r07 | 00000000000000000000000000000f0f
08 | 12 | li     | r08 | 0000000000000000000000000000ffff
09 | 13 | li     | r09 | 00000000000000000000000000008000
10 | 14 | li     | r10 | 00000000000000000000000000007fff
11 | 15 | nop    | -   | no write
12 | 16 | nop    | -   | no write
13 | 17 | simals | r11 | 000000000000000000000000dfeb7bf0
14 | 18 | simahs | r12 | 000000000000000000000000dfeb7bf0
15 | 19 | simsls | r13 | 000000000000000000000000e8dbcfc2
16 | 20 | simshs | r14 | 000000000000000000000000e8dbcfc2
17 | 21 | slmals | r15 | 0000000000000000000000000be951fd
18 | 22 | slmahs | r16 | 0000000000000000000000000be951fd
19 | 23 | slmsls | r17 | 0000000000000000ffffffffffd06669
20 | 24 | slmshs | r18 | 0000000000000000ffffffffffd06669
21 | 25 | nop    | -   | no write
22 | 26 | nop    | -   | no write
23 | 27 | absdb  | r19 | 00000000000000000000000000004444
24 | 28 | absdb  | r20 | 00000000000000000000000000003c44
25 | 29 | au     | r21 | 0000000000000000000000000000cf12
26 | 30 | au     | r22 | 00000000000000000000000000019d01
27 | 31 | cnt1w  | r23 | 00000000000000000000000000000005
28 | 32 | cnt1w  | r24 | 00000000000000000000000000000002
29 | 33 | ahs    | r25 | 00000000000000000000000000008000
30 | 34 | ahs    | r26 | 0000000000000000000000000000ffff
31 | 35 | or     | r27 | 00000000000000000000000000004567
32 | 36 | or     | r28 | 0000000000000000000000000000cdef
33 | 37 | bcw    | r29 | 0000cdef0000cdef0000cdef0000cdef
34 | 38 | bcw    | r30 | 0000cdef0000cdef0000cdef0000cdef
35 | 39 | maxws  | r11 | 00000000000000000000000000000ece
36 | 40 | minws  | r12 | 00000000000000000000000000000ece
37 | 41 | minws  | r13 | 00000000000000000000000000008000
38 | 42 | maxws  | r14 | 00000000000000000000000000008000
39 | 43 | mlhu   | r15 | 00000000000000000000000000313c0b
40 | 44 | mlhu   | r16 | 0000000000000000000000003c0ac3f5
41 | 45 | mlhcu  | r17 | 000000000000000000000000000005af
42 | 46 | mlhcu  | r18 | 0000000000000000000000000000110d
43 | 47 | and    | r19 | 00000000000000000000000000000123
44 | 48 | and    | r20 | 00000000000000000000000000000123
45 | 49 | cntlz  | r21 | 00000020000000200000002000000010
46 | 50 | cntlz  | r22 | 0000001a0000001a0000001a0000001b
47 | 51 | rotw   | r23 | 00000000000000000000000046000002
48 | 52 | rotw   | r24 | 0000000000000000000000000048c000
49 | 53 | sfwu   | r25 | 00000000000000000000000000004444
50 | 54 | sfwu   | r26 | 000000000000000000000000ffffca8a
51 | 55 | sfhs   | r27 | 00000000000000000000000000000bca
52 | 56 | sfhs   | r28 | 0000000000000000000000000000f435
```

Useful examples to show in the sample program's Results file:

| Cycles | What to explain |
| --- | --- |
| 15–16, 25–26 | The four explicit NOPs are valid WB slots with `wb.enable=0`. They are not inserted stalls. |
| 17–18 | SIMALW (`simals`) produces `r11 = …dfeb7bf0`; signed low-halfword multiplication treats `0x89ab` as negative. SIMAHW (`simahs`) receives that accumulator by EXE forwarding, and produces the same value because the high halves of its multipliers are zero here. |
| 29–30 | AU computes `0x4567 + 0x89ab = 0xcf12` in `r21`. The next AU receives `r21` by EXE forwarding and adds `0xcdef`, producing `0x00019d01` in `r22`. |
| 33–34 | AHS adds signed halfwords `0xffff` (-1) and `0x8000` (-32768). The underflow clamps to `0x8000`; the next AHS adds `0x7fff` (+32767), yielding `0xffff` (-1). |
| 37–38 | BCW broadcasts `0x0000cdef` into all four words; the following BCW forwards that result. |
| 41–42 | Signed MAXWS/MINWS compare entire 32-bit words, so `0x0000ffff` and `0x00008000` are positive here despite their signed low halfwords. |
| 45–46 | MLHCU multiplies the low halfword of `r1` by 5 and then the forwarded low halfword of `r17` by 3; the constant field is not a source register. |
| 49–50 | CNTLZ on `r8` returns 32 for each upper zero word, 16 for the low word `0x0000ffff`. Counting leading zeros again returns 26, 26, 26, 27 (MSW to LSW). |
| 53–56 | SFWU and SFHS subtract `rs2 - rs1`, not the reverse. SFWU wraps at 32 bits; SFHS uses signed 16-bit saturation. |

To jump to the adjacent AU example:

```powershell
Select-String -LiteralPath runs/ta/ta_test_results.txt -Pattern '^Cycle 29 \|','^Cycle 30 \|' -Context 0,3
```

In cycle 29, `wb.addr=21`, `wb.enable=1`, `exe_forwarded=001`, and EXE operand `rs1` is `…cf12`; cycle 30 writes `r22=…19d01`. The sample program run observed 19 nonzero EXE bypass masks and **no nonzero ID bypass masks**. Use the separate smoke test below to demonstrate ID forwarding; do not change the sample program to manufacture that example.

## 6. Demonstrate both forwarding paths

The reusable [`tb_mm_pipeline.sv`](tb/tb_mm_pipeline.sv) accepts the built-in five-instruction `forwarding_smoke` program when `+program` is omitted. This activates extra smoke-specific cycle assertions. The checked-in [assembly](tb/programs/forwarding_smoke.asm) is:

```asm
li r1, 0, 1
li r1, 1, 2
au r2, r1, r1
nop
bcw r3, r2
```

Run the smoke program from the Active-HDL Console.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" smoke
```

Use `runs/regression/forwarding_smoke_results.txt` and the Active-HDL waveform to explain the events below. The [archived smoke log](results/pipeline/forwarding_smoke_results.txt) also shows this sequence.

| Cycle | Pipeline event and evidence |
| --- | --- |
| 4 | First LI in WB supplies `…0001` to the second LI in EXE (`exe_forwarded=001`) and to both AU operands in ID (`id_forwarded=011`). |
| 5 | IF=BCW, ID=NOP, EXE=AU, WB=second LI: four valid occupied stages. AU's latched operands contain `…0001`, but EXE forwarding (`011`) selects the newer `…00020001` on both inputs. |
| 6 | AU in WB writes `r2=…00040002`. BCW is in ID with NOP in EXE; the one-gap ID bypass (`001`) supplies the AU value before WB commits. |
| 7 | BCW reaches EXE with the value captured in ID. The producer AU is no longer in WB; the WB slot is NOP (`enable=0`, `exe_forwarded=000`). |
| 8 | BCW commits `r3=00040002000400020004000200040002`; final comparison passes all 32 registers. |

The final smoke results are `r1=00000000000000000000000000020001`, `r2=00000000000000000000000000040002`, and `r3=00040002000400020004000200040002`. The result is 8 cycles for 5 instructions.

- **EXE forwarding** handles a consumer directly after its producer. When the consumer was in ID, the producer was still in EXE; it obtains the new WB result in its own EXE cycle.
- **ID forwarding** handles a consumer separated from its producer by exactly one intervening instruction. The producer is in WB while the consumer is in ID, and the register-file write commits at the same edge as the ID/EXE latch. Without ID bypass, the old operand could be captured; by the next cycle, that producer has left WB.
- With older dependencies, the register file already contains the committed result. EXE bypass overrides the value captured in ID when a newer matching producer reaches WB.

Both units instantiate [`mm_forward.sv`](rtl/mm_forward.sv). Explain the four conditions: the consumer is valid, the source is actually used, the WB producer really writes, and the source register number equals the WB destination. Only then does the multiplexer select `wb.data` instead of the stored operand. Mask bits `[2:0]` read as `rs3, rs2, rs1`; e.g., `011` forwards rs1 and rs2.

## 7. Waveforms and the other regression demos

In Active-HDL, select **File > Open** and open `runs/ta/ta_test_waveform.awc` for the sample or `runs/regression/forwarding_smoke_waveform.awc` for the forwarding smoke test. Each `.awc` restores the signal layout from its matching `.asdb` waveform data file. Keep both files together. Use **Waveform > Signal Browser** to find other recorded signals. Close the waveform tab before rerunning the same case so the macro can replace its files.

The 10 ns clock and testbench's load schedule place the sample's execution window at 540–1100 ns. Cycle 1 starts at 540 ns, and the testbench samples at 541 ns. Cycle `C` starts at `540 + 10*(C-1)` ns, placing cycles 29–30 at 820–840 ns. The actual WB write commits at the next rising edge, 5 ns after the cycle begins. Use these signals to walk through the pipeline.

- `clk`, `reset`, `run`, `done`, `program_size`, `load_enable`, `load_addr`, `load_instr` for loading and completion.
- `if_slot`, `if_id`, `id_exe.slot`, `exe_wb.slot` (`valid`, `pc`, `instr`) for pipeline occupancy and instruction order.
- `reg_reads[0..2]`, `id_exe.source_used`, `id_exe.source_addr[0..2]`, `id_exe.operands[0..2]` for decode and the captured operands.
- `id_forwarded`, `exe_forwarded`, `exe_operands[0..2]` for ID and EXE data selection.
- `wb.enable`, `wb.addr`, `wb.data` for writeback and `dut.decode.rf.regs` for committed register values when available in the viewer.

### Other programs to keep ready

Run these programs from the Active-HDL Console. Each case writes a separate results file in `runs/regression/`.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" all_instructions
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" full_buffer
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" nop_fields
```

- **All instructions:** 37 instructions, 40 cycles, 25/25 classes, 32 matching registers. In cycle 13, `simals r30, r1, r28, r29` in ID receives `rs2` (r28) from WB (`010`). In cycle 14, EXE receives `rs3` (r29) from WB (`100`) and retains the earlier ID result. In cycle 15, WB writes r30. Cycle 34 demonstrates MLHCU using immediate 31 while WB writes r31. The source-use mask is `001`, which prevents a false bypass. Open `runs/regression/all_instructions_waveform.awc` to see execution at 380–780 ns and the R4 example at 500–530 ns. [Archived all-instructions log](results/pipeline/all_instructions_results.txt).
- **Full instruction buffer:** 64 LI instructions (two per register), 67 cycles. Demonstrate the last slot at PC 63 without wrapping to PC 0. [Full-buffer log](results/pipeline/full_buffer_results.txt).
- **NOP fields:** A raw NOP has unused register bits matching r2. No false bypass or register write occurs; final values equal the smoke program's golden file after 8 cycles. [NOP-fields log](results/pipeline/nop_fields_results.txt).

Existing figures and reports: [instruction buffer loading](results/pipeline/01_Instruction_Buffer_Loading_0-60ns.png) · [complete pipeline execution](results/pipeline/02_Complete_Pipeline_Execution_60-140ns.png) · [EXE forwarding and occupancy](results/pipeline/03_EXE_Forwarding_and_Pipeline_Occupancy_80-110ns.png) · [ID forwarding, NOP and WB](results/pipeline/04_ID_Forwarding_NOP_and_Final_Writeback_110-150ns.png) · [block diagram PDF](results/pipeline/pipeline_block_diagram.pdf) · [KiCad schematic](results/pipeline/pipeline_block_diagram.kicad_sch) · [Part 2 report](reports/ESE345_Part2_Report.docx).

## 8. Quick instruction review

Use the complete [encoding and instruction tables](README.md#instruction-encoding-and-reference) when asked about opcode bits. In words:

- **LI:** replaces one halfword of the old destination, keeping the other 112 bits; reads rd and needs forwarding if another LI just wrote it.
- **R4:** `simals`, `simahs`, `simsls`, `simshs` use signed 16 × 16 products accumulating into four 32-bit lanes. `slmals`, `slmahs`, `slmsls`, `slmshs` use signed 32 × 32 products accumulating into two 64-bit lanes. High/low selects the multiplicands; subtract means `rs1 - product`; all modes saturate.
- **Arithmetic/compare:** `absdb` gives per-byte absolute difference; `au` wraps four unsigned sums; `ahs` saturates eight signed halfword sums; `maxws`/`minws` compare signed words; `sfwu` and `sfhs` subtract rs1 from rs2, wrapping or saturating respectively.
- **Multiply:** `mlhu` multiplies the unsigned low halfwords of corresponding words. `mlhcu` instead uses a five-bit unsigned constant (0–31) for each low halfword.
- **Bitwise/data movement:** `and` and `or` operate on all bits; `bcw` copies the least significant word into four words; `rotw` rotates each word right by the corresponding rs2 word's low five bits.
- **Bit counts:** `cnt1w` counts set bits; `cntlz` counts zeros above the highest set bit. Both return a zero-extended 32-bit count per word.
- **NOP:** valid instruction and retires, but writes nothing; no register inputs are used.

## 9. Five practice questions

1. **Describe the four stages and pipeline performance.** IF fetches and increments PC; ID decodes/reads/forwards; EXE forwards and evaluates the combinational ALU; WB commits. The interstage records are `if_id`, `id_exe`, and `exe_wb`. Four-stage no-stall execution is `N+3` cycles: 56 for the sample program; average CPI = 56/53 ≈ 1.06, throughput approaches one instruction per cycle. Compared to an illustrative non-overlapped four-cycle-per-instruction execution, the cycle-count speedup is 212/56 ≈ 3.79×, not a measured hardware speedup.
2. **Why are both forwarding stages needed?** Adjacent RAW dependencies use EXE forwarding; one-gap RAW dependencies use ID forwarding to avoid capturing a stale value at the WB commit edge. A newer EXE bypass overrides older ID-captured data (smoke cycles 4–5). In-order reads/writes prevent WAR/WAW ordering hazards; no branch or variable-latency load exists in this subset.
3. **What prevents a false bypass?** The source-use mask tells whether each operand is legal: `000` for NOP, `001` for LI/unary/MLHCU, `011` for other R3, `111` for R4. MLHCU's encoded `rs2` bits are a constant, and LI remaps the old `rd` to source 0. Although the physical register file exposes three read ports, only used operands may be forwarded. WB also requires a valid writing instruction.
4. **How do SIMD, saturation, and the bit-count loops work?** A 128-bit register can be sixteen bytes, eight halfwords, four words, or two longwords, depending on the opcode. Lane arithmetic is independent. The combinational loops describe work within one EXE stage. Saturation uses one extra signed bit; if the top two bits differ, the result overflowed and clamps to the appropriate limit. For CNTLZ, initialize a 6-bit counter to 32, scan from LSB to MSB and replace it with `31-k` for every set bit; the highest set bit wins. If the word is zero, 32 remains. `{26'b0, n}` makes a full 32-bit word.
5. **How do you know the result is correct, and what are the limits?** Compare all 32 register values against the independent `.expected` file; show stage PCs, forwarding masks, write controls, `25/25` retirement, and the final PASS. Explain that overwritten register values require the intermediate trace. The separate ALU and stage tests cover additional operand/edge cases. This is a fixed 64-slot, single-issue, no-branch, no-data-memory subset verified by functional simulation, not a timing-closed implementation of the full Cell SPU.

## 10. Pre-presentation checklist

- Arrive 10 minutes early with Python and Active-HDL ready. Compile the pipeline testbench and rehearse the sample and forwarding smoke runs before the allotted 30 minutes.
- Have the original sample program, its unchanged instruction sequence in `runs/ta/ta_test.asm`, and the independent `ta_test.expected` ready. Assemble live; confirm 53 25-bit words.
- Execute the newly assembled program and open the actual sample program Results file; confirm 25/25 classes, 56 cycles, 53 instructions, and all 32 registers passing.
- Show two intermediate writes (e.g., AU and AHS) and the valid NOP/write-enable behavior. Open the sample program waveform for EXE forwarding, then the smoke log/waveform for ID forwarding and newer-value priority.
- Keep the [full regression summary](results/self_checking_results.txt), [ALU log](results/alu/alu_results.txt), [stage log](results/stages/stages_results.txt), [all-instructions log](results/pipeline/all_instructions_results.txt), and pipeline block diagram open as backup evidence.
- Be prepared to explain the three encoding formats, the 25 instruction classes, register masks, lane widths, saturation, forwarding and pipeline timing from [README.md](README.md).
