# Cell SPU — 128-bit SIMD processor

A SystemVerilog implementation of a Cell SPU-inspired multimedia processor for the ESE 345 Computer Architecture project. Part 1 implements a combinational SIMD ALU; Part 2 integrates it into a four-stage, single-issue, in-order pipeline with a Python assembler and self-checking simulation.

- 25 instruction classes: 1 load-immediate, 8 signed multiply-add/subtract, and 16 R3 operations (including NOP).
- 32 writable 128-bit registers; 3 read ports and 1 write port.
- A 64-entry instruction buffer holding 25-bit instructions.
- Independent 8-, 16-, 32-, and 64-bit SIMD lanes; bitwise operations across all 128 bits.
- Register forwarding at both instruction decode (ID) and execute (EXE).

See [DEMO.md](DEMO.md) for the sample program, expected results, presentation walkthrough, and technical questions. The [pipeline block diagram](results/pipeline/pipeline_block_diagram.pdf) shows the datapath and forwarding paths.

## Build and run in Active-HDL

Use the Active-HDL GUI for the live demo and Python 3.10 or newer to assemble the sample program. This workflow was verified with Active-HDL 17 Student Edition. In the Active-HDL Console, replace `C:/projects/Cell_SPU` in both arguments with your full repository path, using forward slashes. Enter these commands.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" build
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" smoke
```

The [`run_demo.do`](tools/run_demo.do) macro creates a workspace in `runs/active_hdl/` and compiles the SystemVerilog package, pipeline RTL, and self-checking testbench. The smoke program should report `RESULT: PASS (8 cycles, 5 instructions, 32 registers)` in `runs/regression/forwarding_smoke_results.txt`. Open `runs/regression/forwarding_smoke_waveform.awc` in Active-HDL to view the recorded signals. For the 53-instruction sample, follow the assembly and Active-HDL `sample` run in [DEMO.md](DEMO.md#sample-program).

## Verilator regression commands

### Requirements

- Python 3.10 or newer for the assembler and its unit tests.
- Verilator 5.x with SystemVerilog timing and VCD trace support (5.050 was used for verification).
- GNU Make and a compatible C++ compiler with timing-support dependencies available. On Windows, the verified toolchain was MSYS2 UCRT64 (`g++`, `make`).

Run the commands below **from the repository root**. They use PowerShell and write new logs to `runs/`, leaving the checked-in results under `results/` intact. The `obj_*` and `runs/` directories are generated locally; avoid committing them unless you intend to add new evidence or artifacts.

If the Verilator launcher is on PATH, use:

```powershell
$verilator = 'verilator'
& $verilator --version
python --version
```

On Windows, if only the native MSYS2 executable is available (the Perl `verilator` launcher is not a PowerShell command), use the following alternative. Adjust the paths to your actual installation or extracted Verilator package; `VERILATOR_ROOT` must point to the directory containing its `include/` folder.

```powershell
$verilatorHome = 'C:\msys64\ucrt64'
$env:Path = "$verilatorHome\bin;C:\msys64\ucrt64\bin;C:\msys64\usr\bin;$env:Path"
$env:VERILATOR_ROOT = (Join-Path $verilatorHome 'share/verilator').Replace('\','/')
$verilator = Join-Path $verilatorHome 'bin/verilator_bin.exe'
& $verilator --version
```

### Pipeline smoke test

Compile the package first, followed by the rest of the RTL and the pipeline testbench. VCD tracing is enabled at build time so the same executable can run with or without a waveform.

```powershell
$rtl = @('rtl/mm_pkg.sv') + @(Get-ChildItem rtl -Filter '*.sv' | Where-Object Name -ne 'mm_pkg.sv' | ForEach-Object { "rtl/$($_.Name)" })
& $verilator --binary --timing --timescale 1ns/1ps --trace-vcd --trace-structs -Wno-fatal --top-module tb_mm_pipeline -j 4 --Mdir obj_pipeline @rtl tb/tb_mm_pipeline.sv
if ($LASTEXITCODE -ne 0) { throw 'Pipeline build failed' }

$pipeline = if (Test-Path 'obj_pipeline/Vtb_mm_pipeline.exe') { './obj_pipeline/Vtb_mm_pipeline.exe' } else { './obj_pipeline/Vtb_mm_pipeline' }
New-Item -ItemType Directory -Force -Path runs/regression | Out-Null
& $pipeline +results=runs/regression/forwarding_smoke_results.txt
if ($LASTEXITCODE -ne 0) { throw 'Pipeline smoke test failed' }
Get-Content runs/regression/forwarding_smoke_results.txt -Tail 1
```

Successful smoke-test summary:

```text
RESULT: PASS (8 cycles, 5 instructions, 32 registers)
```

On Linux (Bash), the equivalent pipeline build and smoke run are:

```bash
rtl=(rtl/mm_pkg.sv)
for f in rtl/*.sv; do
  [[ "$f" == rtl/mm_pkg.sv ]] || rtl+=("$f")
done
verilator --binary --timing --timescale 1ns/1ps --trace-vcd --trace-structs -Wno-fatal --top-module tb_mm_pipeline -j 4 --Mdir obj_pipeline "${rtl[@]}" tb/tb_mm_pipeline.sv &&
mkdir -p runs/regression &&
./obj_pipeline/Vtb_mm_pipeline +results=runs/regression/forwarding_smoke_results.txt
```

### Assembly and custom programs

The assembler ([`tools/assemble.py`](tools/assemble.py)) converts text assembly into **one 25-character binary word per line**, not a packed binary executable. It accepts case-insensitive mnemonics, comma-separated operands, registers `r0`–`r31`, decimal/`0x` hexadecimal unsigned immediates, blank lines, and `#` comments. It rejects empty programs and programs of more than 64 instructions.

```powershell
python -B tools/test_assemble.py
if ($LASTEXITCODE -ne 0) { throw 'Assembler unit tests failed' }
python tools/assemble.py tb/programs/all_instructions.asm runs/regression/all_instructions.bin
if ($LASTEXITCODE -ne 0) { throw 'Assembly failed' }
& $pipeline +program=runs/regression/all_instructions.bin +expected=tb/programs/all_instructions.expected +all_ops +results=runs/regression/all_instructions_results.txt +waveform=runs/regression/all_instructions_waveform.vcd
if ($LASTEXITCODE -ne 0) { throw 'All-instructions test failed' }
```

For a different assembly program, generate its `.bin` file and provide an independent `.expected` file containing exactly 32 lines of 32 hexadecimal digits, in register order `r0` through `r31`. Do not include register labels or `0x` prefixes. Each digit group describes the full 128-bit register, with the least significant word at the right.

Pipeline testbench arguments:

| Argument | Purpose |
| --- | --- |
| `+program=<path>` | 1–64 binary-text instructions. Omit it to use the built-in forwarding-smoke input and smoke-specific cycle assertions. |
| `+expected=<path>` | Golden final register file. Required with a custom `+program`. |
| `+all_ops` | Require that all 25 instruction classes retire; use only for programs that cover all classes. |
| `+results=<path>` | Cycle-by-cycle text log (default: `pipeline_results.txt`). Create the parent directory first. |
| `+waveform=<path>` | Optional VCD output; requires a trace-enabled build and a path distinct from the other files. |

Once the executable has been built, changing only the assembly or expected values does not require recompiling the RTL.

### Other self-checking tests

Build the ALU and stage testbenches separately (in the same PowerShell session, using `$verilator` and `$rtl` from above), then run all regression cases:

```powershell
& $verilator --binary --timing --timescale 1ns/1ps -Wno-fatal --top-module tb_mm_alu -j 4 --Mdir obj_alu @rtl tb/tb_mm_alu.sv
if ($LASTEXITCODE -ne 0) { throw 'ALU build failed' }
& $verilator --binary --timing --timescale 1ns/1ps -Wno-fatal --top-module tb_mm_stages -j 4 --Mdir obj_stages @rtl tb/tb_mm_stages.sv
if ($LASTEXITCODE -ne 0) { throw 'Stage build failed' }

$alu = if (Test-Path 'obj_alu/Vtb_mm_alu.exe') { './obj_alu/Vtb_mm_alu.exe' } else { './obj_alu/Vtb_mm_alu' }
$stages = if (Test-Path 'obj_stages/Vtb_mm_stages.exe') { './obj_stages/Vtb_mm_stages.exe' } else { './obj_stages/Vtb_mm_stages' }
& $alu +seed=345 +nrand=2000 +results=runs/regression/alu_results.txt
if ($LASTEXITCODE -ne 0) { throw 'ALU test failed' }
& $stages +results=runs/regression/stages_results.txt
if ($LASTEXITCODE -ne 0) { throw 'Stage test failed' }
& $pipeline +program=tb/programs/full_buffer.bin +expected=tb/programs/full_buffer.expected +results=runs/regression/full_buffer_results.txt
if ($LASTEXITCODE -ne 0) { throw 'Full-buffer test failed' }
& $pipeline +program=tb/programs/nop_fields.bin +expected=tb/programs/forwarding_smoke.expected +results=runs/regression/nop_fields_results.txt
if ($LASTEXITCODE -ne 0) { throw 'NOP-fields test failed' }
```

Check each simulator's exit code and corresponding `RESULT: PASS` line; a failing assertion ends a pipeline or stage run with an error. `-Wno-fatal` permits Verilator compile warnings; it does not disable the testbenches' correctness checks.

## Processor architecture

```text
      IF                         ID                         EXE                    WB
 PC + buffer -- if_id --> decode + RF + bypass -- id_exe --> bypass + ALU -- exe_wb --> write control

 WB data + addr + enable -> ID forwarding, EXE forwarding, register file write
```

| Stage | RTL | Behavior |
| --- | --- | --- |
| IF (instruction fetch) | [`mm_if_stage.sv`](rtl/mm_if_stage.sv), [`mm_instr_buffer.sv`](rtl/mm_instr_buffer.sv) | Reads the current 25-bit instruction. Captures it in `if_id` and increments PC by one instruction at the rising edge. |
| ID (instruction decode) | [`mm_id_stage.sv`](rtl/mm_id_stage.sv), [`mm_decode.sv`](rtl/mm_decode.sv), [`mm_reg_file.sv`](rtl/mm_reg_file.sv) | Extracts the source addresses and source-use mask, reads three 128-bit operands asynchronously, and selects any WB-forwarded operands before capturing `id_exe`. |
| EXE (execute) | [`mm_exe_stage.sv`](rtl/mm_exe_stage.sv), [`mm_alu.sv`](rtl/mm_alu.sv) | Applies WB forwarding again, then computes the result combinationally. Captures instruction metadata, destination, write enable and result in `exe_wb`. |
| WB (writeback) | [`mm_wb_stage.sv`](rtl/mm_wb_stage.sv), [`mm_reg_file.sv`](rtl/mm_reg_file.sv) | Qualifies the write with instruction validity and reset. The result feeds both forwarding units and commits to the register file at the rising edge. |

[`mm_pkg.sv`](rtl/mm_pkg.sv) defines the instruction, register, pipeline-record, and writeback types. [`mm_pipeline.sv`](rtl/mm_pipeline.sv) connects the four stages. The testbench loads the instruction buffer through `load_enable`, `load_addr`, and `load_instr` before asserting `run`. The 7-bit PC counts up to the program size, including 64 without wrapping to zero; only the low 6 bits address the buffer. `done` asserts after fetching has stopped and all valid instructions have drained.

The register file is cleared on reset. All 32 registers, **including `r0`**, are writable. A NOP is a valid instruction that retires without writing; a bubble is an invalid pipeline slot. There is no separate memory-access stage because this instruction subset has no data-memory load/store operations.

### Pipeline timing and forwarding

All supported instructions execute in a single combinational EXE stage. One instruction may enter IF each cycle; after fill, one may retire each cycle. With four stages and no stalls, an `N`-instruction program takes `N + 3` execution cycles, excluding reset and buffer loading. Individual instruction latency is four stages; throughput is one instruction per cycle. These are cycle-level simulation properties, not measured hardware frequency or physical performance.

Both bypass units use the same logic from [`mm_forward.sv`](rtl/mm_forward.sv):

```systemverilog
forwarded[i] = consumer_valid && source_used[i] &&
               wb.enable && (source_addr[i] == wb.addr);
selected[i] = forwarded[i] ? wb.data : operands[i];
```

| Producer-to-consumer spacing | How the new operand is obtained |
| --- | --- |
| Adjacent instructions | **EXE forwarding:** producer is in WB while consumer is in EXE. It overrides an older operand captured by ID. |
| One intervening instruction | **ID forwarding:** producer is in WB while consumer is in ID. It supplies the new value before the edge that commits the register and captures `id_exe`. |
| Two or more intervening instructions | The producer has already committed before the consumer needs to capture the register value. |

Bits `[2:0]` in `source_used`, `id_forwarded`, and `exe_forwarded` correspond to `rs3`, `rs2`, `rs1` from left to right. The source-use mask prevents dependencies on unused encoded fields:

| Instruction(s) | Mask | Real register inputs |
| --- | --- | --- |
| `nop` | `000` | None |
| `li` | `001` | Old destination (`rd` is decoded as `rs1`) |
| `cnt1w`, `bcw`, `cntlz`, `mlhcu` | `001` | `rs1` only; MLHCU's other field is an immediate |
| Other R3 | `011` | `rs1`, `rs2` |
| All R4 | `111` | `rs1`, `rs2`, `rs3` |

As instructions always execute and commit in order, write-after-read and write-after-write dependencies need no additional scheduling. Read-after-write dependencies use the bypass paths above. Three register read ports and a separate instruction buffer accommodate the maximum operand demand; there is no branch-control hazard in the supported subset.

## Instruction encoding and reference

All instructions are 25 bits. The encoder is in [`tools/assemble.py`](tools/assemble.py); the RTL decodes LI and R4 in [`mm_alu.sv`](rtl/mm_alu.sv) and the R3 opcode in [`mm_pkg.sv`](rtl/mm_pkg.sv).

| Format | Identifier | Remaining fields (MSB to LSB) |
| --- | --- | --- |
| LI | `[24] = 0` | `[23:21]` halfword index, `[20:5]` immediate, `[4:0]` rd |
| R4 | `[24:23] = 10` | `[22:20]` mode, `[19:15]` rs3, `[14:10]` rs2, `[9:5]` rs1, `[4:0]` rd |
| R3 | `[24:23] = 11` | `[22:19]` ignored, `[18:15]` opcode, `[14:10]` rs2 (or MLHCU immediate), `[9:5]` rs1, `[4:0]` rd |

The examples use `rd` for the destination, `a = rs1`, `b = rs2`, and `c = rs3`. Lane 0 is at the least significant end of the register: lane `i` of width `w` is bits `[w*i +: w]`.

### LI: load immediate

```asm
li r1, 0, 0x1234
li r1, 1, 0x5678
```

Syntax: `li rd, index, imm16`. The index is 0–7. Each instruction replaces only the selected 16-bit halfword, preserving the other 112 bits; it does not sign-extend into neighboring lanes. From an all-zero reset state, the two examples produce `r1 = 00000000000000000000000056781234`. Consecutive LI instructions targeting the same register therefore have a real forwarding dependency.

### R4: signed multiply-add/subtract (8 modes)

Syntax: `mnemonic rd, rs1, rs2, rs3`. For each independent result lane, compute `sat(rs1 +/- rs2_part * rs3_part)`. Integer modes use four 32-bit accumulators and signed 16-bit multipliers; long modes use two 64-bit accumulators and signed 32-bit multipliers. The high/low selection applies to the multiplication operands, not the accumulator. Each result saturates to the signed range of its lane.

| Mode `[22:20]` | Assembler | Sample program mnemonic | Result lanes | Operation |
| --- | --- | --- | --- | --- |
| `000` | `simals` | `SIMALW` | 4 × 32 | Add low signed halfwords' product |
| `001` | `simahs` | `SIMAHW` | 4 × 32 | Add high signed halfwords' product |
| `010` | `simsls` | `SIMSLW` | 4 × 32 | Subtract low signed halfwords' product |
| `011` | `simshs` | `SIMSHW` | 4 × 32 | Subtract high signed halfwords' product |
| `100` | `slmals` | `SLMALW` | 2 × 64 | Add low signed words' product |
| `101` | `slmahs` | `SLMAHW` | 2 × 64 | Add high signed words' product |
| `110` | `slmsls` | `SLMSLW` | 2 × 64 | Subtract low signed words' product |
| `111` | `slmshs` | `SLMSHW` | 2 × 64 | Subtract high signed words' product |

Mode bit 22 selects integer (`0`) or long (`1`), bit 21 add (`0`) or subtract (`1`), and bit 20 low (`0`) or high (`1`). Use the **assembler** mnemonic when assembling the sample program.

### R3: multimedia operations (16 opcodes)

The ordinary form is `mnemonic rd, rs1, rs2`. Unary operations `cnt1w`, `bcw`, and `cntlz` use `mnemonic rd, rs1`. MLHCU uses `mlhcu rd, rs1, imm5` (0–31); `nop` takes no operands.

| Opcode `[18:15]` | Instruction | Result lanes | Operation |
| --- | --- | --- | --- |
| `0x0` | `nop` | — | No register update |
| `0x1` | `absdb` | 16 × 8 | Unsigned byte absolute difference `abs(a - b)` |
| `0x2` | `au` | 4 × 32 | Unsigned word addition; wraps modulo 2^32 |
| `0x3` | `cnt1w` | 4 × 32 | Count set bits in each word (0–32) |
| `0x4` | `ahs` | 8 × 16 | Signed saturated halfword addition |
| `0x5` | `and` | 1 × 128 | Bitwise AND |
| `0x6` | `bcw` | 4 × 32 | Broadcast `a[31:0]` to all four words |
| `0x7` | `maxws` | 4 × 32 | Signed word maximum |
| `0x8` | `minws` | 4 × 32 | Signed word minimum |
| `0x9` | `mlhu` | 4 × 32 | Unsigned product of corresponding low 16-bit halves |
| `0xa` | `mlhcu` | 4 × 32 | Unsigned low halfword multiplied by the same 5-bit immediate |
| `0xb` | `or` | 1 × 128 | Bitwise OR |
| `0xc` | `cntlz` | 4 × 32 | Count leading zeros in each word (32 for a zero word) |
| `0xd` | `rotw` | 4 × 32 | Rotate `a` right by the corresponding `b` word's low 5 bits |
| `0xe` | `sfwu` | 4 × 32 | Unsigned subtract-from-word: `b - a`, wrapping modulo 2^32 |
| `0xf` | `sfhs` | 8 × 16 | Signed saturated subtract-from-halfword: `b - a` |

The R3 opcode uses only four bits; `[22:19]` is ignored. The assembler emits zero in these ignored bits, in the unused rs2 field of unary R3 instructions, and in the operands of NOP.

### SIMD and overflow

SIMD (single instruction, multiple data) works on multiple packed values without carry or borrow crossing lane boundaries. The `for` loops in the combinational ALU describe repeated lane hardware, not additional processor clock cycles.

Unsigned AU and SFWU wrap at the lane width. Signed saturated operations (AHS, SFHS, and all R4 modes) clamp to `[-2^(w-1), 2^(w-1)-1]`. The `sat16`, `sat32`, and `sat64` helpers compare the top two bits of a one-bit-wider signed result to detect overflow. For example, adding 30,000 and 10,000 with AHS yields 32,767 (`0x7fff`) rather than wrapping.

In particular, CNT1W and CNTLZ need a 6-bit count to represent 32 and zero-extend it to a 32-bit word. MAXWS/MINWS interpret the entire 32-bit lane as signed, and SFWU/SFHS intentionally subtract in `rs2 - rs1` order.

## Verification and results

The [checked-in self-checking results](results/self_checking_results.txt) record the six original runs from November 28, 2026. On November 30, 2026, all three testbenches were rebuilt with Verilator 5.050 and all six cases passed again using the unchanged RTL. The four pipeline regression logs reproduced the checked-in traces. All five assembler unit tests also passed, and the three checked-in assembly programs reassembled to their original instruction words.

On December 1, 2026, Active-HDL 17 Student Edition ran the sample program and all four pipeline regressions through the demo macro. All five passed, and the four regression logs matched the archived logs byte for byte. The sample's 49 register writes and four NOP write suppressions matched the independent reference in [DEMO.md](DEMO.md#5-check-the-intermediate-writebacks).

| Test | Coverage / result | Archived evidence |
| --- | --- | --- |
| `tb_mm_alu` | 50,032 directed/random checks, 0 errors (seed 345, 2,000 random vectors per class) | [ALU log](results/alu/alu_results.txt) |
| `tb_mm_stages` | 173 checks, 0 errors; decoding, operand masks, register read/write, forwarding, buffer boundaries, and four-stage timing | [Stage log](results/stages/stages_results.txt) |
| Forwarding smoke | 5 instructions, 8 cycles; adjacent/one-gap dependencies, consecutive LI, NOP; 32 registers matched | [Pipeline log](results/pipeline/forwarding_smoke_results.txt) |
| All instructions | 37 instructions, 40 cycles; 25/25 classes, 32 registers matched | [Log](results/pipeline/all_instructions_results.txt) · [VCD](results/pipeline/all_instructions_waveform.vcd) |
| Full buffer | 64 LI instructions, 67 cycles; 32 registers matched and no PC wrap | [Log](results/pipeline/full_buffer_results.txt) |
| NOP fields | 5 instructions, 8 cycles; raw NOP with nonzero unused fields; same 32 final registers as smoke | [Log](results/pipeline/nop_fields_results.txt) |
| Sample program | **53 instructions, 56 cycles, 25/25 classes, 32 registers matched; all 49 intermediate writes and 4 NOP write suppressions also matched an independent sequential reference** | [Reproduction guide and expected values](DEMO.md#sample-program) |

The pipeline testbench ([`tb/tb_mm_pipeline.sv`](tb/tb_mm_pipeline.sv)) checks the instruction and PC at every stage, stage validity, WB enable/destination, both forwarding masks, drain timing, and all final registers. It logs the intermediate writebacks along the way. `+all_ops` checks class coverage, not exhaustive operand combinations. The sample program's intermediate-write comparison was performed separately against the recorded trace; stock pipeline testbench assertions do not compare every intermediate ALU value to a golden trace.

Follow [DEMO.md](DEMO.md) to generate the sample program's results log and native Active-HDL waveform. The archived ALU, stage, and pipeline screenshots show waveform captures.

## Repository layout

```text
rtl/                 SystemVerilog ALU, buffers, decoder, register file, forwarding & pipeline stages
tb/                  Standalone ALU, stage-module and reusable pipeline testbenches
  programs/          Assembly, binary-text programs and expected register files
tools/               Active-HDL demo macro, Python assembler and assembler unit tests
results/
  alu/               ALU log and waveform images
  stages/            Stage check log and waveform images
  pipeline/          Pipeline logs, diagram, waveform images and all-instructions VCD
  self_checking_results.txt
reports/             Part 1 and Part 2 project reports
DEMO.md              Presentation and sample program walkthrough
```

Additional material: [Part 1 report](reports/ESE345_Part1_Report.docx) · [Part 2 report](reports/ESE345_Part2_Report.docx) · [Pipeline schematic (KiCad)](results/pipeline/pipeline_block_diagram.kicad_sch) · [Project specification](ESE%20345%20Computer%20Architecture%20Project.pdf).

## Design scope

This is the course's fixed-size arithmetic/vector instruction subset, not a full commercial SPU ISA or a general-purpose system. It has no branching, data-memory instructions, caches, dynamic scheduling, or variable-latency execution units. Programs are preloaded and limited to 64 instruction slots. There is no stall/interlock mechanism for operations with longer latencies, which are outside this design. The reported checks are functional RTL simulation results, not synthesis, place-and-route, timing closure, or measured hardware throughput.
