# Cell SPU · 128-bit SIMD processor in SystemVerilog

This four-stage processor executes a custom 25-bit instruction set inspired by the Cell SPU. A Python assembler translates programs into instruction words. A self-checking testbench tracks each instruction through the pipeline and checks all 32 vector registers at completion.

The [53-instruction demo](DEMO.md#sample-program) exercises **all 25 instruction classes in 56 cycles**. A sequential reference confirmed all 49 writes, including values later overwritten, and verified that the four NOPs left the registers unchanged. Cycle counts come from RTL simulation and exclude reset and program loading.

[Pipeline RTL](rtl/mm_pipeline.sv) · [Testbench](tb/tb_mm_pipeline.sv) · [Schematic](results/pipeline/pipeline_block_diagram.pdf) · [Verification logs](#verification-and-results) · [Run locally](#run-locally) · [Instruction reference](#instruction-encoding-and-reference)

## How forwarding keeps the pipeline moving

```mermaid
flowchart LR
    IF["Fetch"] --> ID["Decode and read registers"]
    ID --> EX["Execute SIMD operation"]
    EX --> WB["Write back"]
    WB -.->|Forward to decode| ID
    WB -.->|Forward to execute| EX
```

In the [five-instruction smoke test](tb/programs/forwarding_smoke.asm), two consecutive load-immediate instructions update different 16-bit lanes of `r1`. The next instruction adds `r1` to itself. The [cycle trace](results/pipeline/forwarding_smoke_results.txt) shows why the processor checks the operands twice. Values below show the low 32 bits in hexadecimal.

| Cycle | Writeback | What the consumer sees |
| ---: | --- | --- |
| 4 | First load → `r1 = 00000001` | The second load preserves lane 0 in execute. The add captures the same value for both operands in decode. |
| 5 | Second load → `r1 = 00020001` | Execute forwarding replaces both of the add's operands with the newer value. |
| 6 | Add → `r2 = 00040002` | A NOP separates the add from the broadcast. Decode forwarding supplies the sum while the add is still in writeback. |
| 8 | Broadcast → `r3` | All four words contain `00040002`. The testbench checks the full register file after this write commits. |

## Verification and results

The [Verilator 5.050 regression summary](results/self_checking_results.txt) covers the first six runs. The last row describes a separate Active-HDL 17 Student Edition run. Both simulators produced matching traces for the four shared pipeline programs.

| Test | Result | Evidence |
| --- | --- | --- |
| ALU | 50,032 checks, zero errors. 32 directed cases and 2,000 random vectors per class with seed 345. | [ALU log](results/alu/alu_results.txt) |
| Pipeline stages | 173 checks, zero errors. Covers decode, register access, forwarding, buffer limits and timing. | [Stage log](results/stages/stages_results.txt) |
| Forwarding smoke | 5 instructions in 8 cycles. Checks both bypass paths and priority between successive writes. | [Trace](results/pipeline/forwarding_smoke_results.txt) |
| All instructions | 37 instructions in 40 cycles. All 25 classes retired. | [Trace](results/pipeline/all_instructions_results.txt) · [VCD](results/pipeline/all_instructions_waveform.vcd) |
| Full buffer | 64 loads in 67 cycles. Fetch stops after slot 63. | [Trace](results/pipeline/full_buffer_results.txt) |
| NOP fields | 5 instructions in 8 cycles. Nonzero unused fields cause no false forwarding or write. | [Trace](results/pipeline/nop_fields_results.txt) |
| Sample program | 53 instructions in 56 cycles. All 25 classes retired and all 32 registers matched. | [Program and reference](DEMO.md#sample-program) |

The [pipeline testbench](tb/tb_mm_pipeline.sv) checks each stage's validity, PC and instruction, both forwarding masks, write enable, destination, drain timing and all 32 final registers. The default smoke test also checks specific intermediate values. `+all_ops` requires each instruction class to retire at least once. The [sample writeback comparison](DEMO.md#check-intermediate-writebacks) is a separate check of values that the final register file cannot show.

## Run locally

Run shell commands from the repository root. The smoke program is already assembled. To assemble other programs or run the five assembler tests, use Python 3.10 or newer with the standard library.

```sh
python -B tools/test_assemble.py
```

Use `python3` if that is the name of your Python 3 interpreter. Choose either simulator below. Keep new logs in `runs/` so the archived [results](results/) stay intact.

### Active-HDL

In the Active-HDL Console, replace both occurrences of `C:/projects/Cell_SPU` on each line with the absolute path to your clone. Use forward slashes.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" build
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" smoke
```

The [`run_demo.do`](tools/run_demo.do) macro creates a workspace in `runs/active_hdl/` and compiles the SystemVerilog package, pipeline RTL, and self-checking testbench. The smoke program should report `RESULT: PASS (8 cycles, 5 instructions, 32 registers)` in `runs/regression/forwarding_smoke_results.txt`. Open `runs/regression/forwarding_smoke_waveform.awc` in Active-HDL to view the recorded signals. The [demo guide](DEMO.md) covers the full sample program and waveform inspection.

### Verilator regression commands

Use Verilator 5.x with timing and VCD support, GNU Make and a C++ compiler with coroutine support. Check `make --version` and `g++ --version` in the same environment as Verilator. The examples compile the package first and enable tracing for the pipeline.

#### Linux smoke test

In Bash, check `verilator --version`, then build and run the default program. Expect `RESULT: PASS (8 cycles, 5 instructions, 32 registers)`.

```bash
rtl=(rtl/mm_pkg.sv)
for f in rtl/*.sv; do
  [[ "$f" == rtl/mm_pkg.sv ]] || rtl+=("$f")
done
verilator --binary --timing --timescale 1ns/1ps --trace-vcd --trace-structs -Wno-fatal --top-module tb_mm_pipeline -j 4 --Mdir obj_pipeline "${rtl[@]}" tb/tb_mm_pipeline.sv &&
mkdir -p runs/regression &&
./obj_pipeline/Vtb_mm_pipeline +results=runs/regression/forwarding_smoke_results.txt
```

#### Windows smoke test

Use PowerShell with a consistent MSYS2 UCRT64 installation of Verilator, GNU Make and GCC. Adjust the paths if MSYS2 is installed elsewhere. The native executable needs `VERILATOR_ROOT` to point to the directory containing `include/`.

```powershell
$verilatorHome = 'C:\msys64\ucrt64'
$env:Path = "$verilatorHome\bin;C:\msys64\usr\bin;$env:Path"
$env:VERILATOR_ROOT = (Join-Path $verilatorHome 'share/verilator').Replace('\','/')
$verilator = Join-Path $verilatorHome 'bin/verilator_bin.exe'
& $verilator --version
```

Build and run the pipeline in the same PowerShell session.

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

A successful smoke run ends with the following line.

```text
RESULT: PASS (8 cycles, 5 instructions, 32 registers)
```

<details>
<summary>Run the full Verilator regression in the same PowerShell session</summary>

### Assembly and custom programs

The [assembler](tools/assemble.py) writes a text file with **one 25-bit binary word per line**. It accepts case-insensitive mnemonics, comma-separated operands, registers `r0`–`r31`, decimal/`0x` hexadecimal unsigned immediates, blank lines, and `#` comments. It rejects empty programs and programs of more than 64 instructions.

```powershell
python tools/assemble.py tb/programs/all_instructions.asm runs/regression/all_instructions.bin
if ($LASTEXITCODE -ne 0) { throw 'Assembly failed' }
& $pipeline +program=runs/regression/all_instructions.bin +expected=tb/programs/all_instructions.expected +all_ops +results=runs/regression/all_instructions_results.txt +waveform=runs/regression/all_instructions_waveform.vcd
if ($LASTEXITCODE -ne 0) { throw 'All-instructions test failed' }
```

For a different assembly program, generate its `.bin` file and provide an independent `.expected` file with 32 whitespace-separated values of 32 hexadecimal digits each, in register order `r0` through `r31`. Do not include register labels or `0x` prefixes. Each value describes the full 128-bit register, with the least significant word at the right.

The pipeline executable accepts these arguments.

| Argument | Purpose |
| --- | --- |
| `+program=<path>` | 1–64 binary-text instructions. Omit it to load [forwarding_smoke.bin](tb/programs/forwarding_smoke.bin) and enable the smoke checks. |
| `+expected=<path>` | Golden final register file. Required with a custom `+program`. |
| `+all_ops` | Require that all 25 instruction classes retire. Use only for programs that cover all classes. |
| `+results=<path>` | Cycle-by-cycle text log (default: `pipeline_results.txt`). Create the parent directory first. |
| `+waveform=<path>` | Optional VCD output. Requires a trace-enabled build and a path distinct from the other files. |

Once the executable has been built, changing only the assembly or expected values does not require recompiling the RTL.

### ALU, stage and pipeline regressions

Build the ALU and stage testbenches separately (in the same PowerShell session, using `$verilator` and `$rtl` from above), then run the remaining cases.

```powershell
& $verilator --binary --timing --timescale 1ns/1ps -Wno-fatal --top-module tb_mm_alu -j 4 --Mdir obj_alu @rtl tb/tb_mm_alu.sv
if ($LASTEXITCODE -ne 0) { throw 'ALU build failed' }
& $verilator --binary --timing --timescale 1ns/1ps -Wno-fatal --top-module tb_mm_stages -j 4 --Mdir obj_stages @rtl tb/tb_mm_stages.sv
if ($LASTEXITCODE -ne 0) { throw 'Stage build failed' }

$alu = if (Test-Path 'obj_alu/Vtb_mm_alu.exe') { './obj_alu/Vtb_mm_alu.exe' } else { './obj_alu/Vtb_mm_alu' }
$stages = if (Test-Path 'obj_stages/Vtb_mm_stages.exe') { './obj_stages/Vtb_mm_stages.exe' } else { './obj_stages/Vtb_mm_stages' }
& $alu +seed=345 +nrand=2000 +results=runs/regression/alu_results.txt
if ($LASTEXITCODE -ne 0 -or (Get-Content runs/regression/alu_results.txt -Tail 1) -ne 'RESULT: PASS') {
    throw 'ALU test failed'
}
& $stages +results=runs/regression/stages_results.txt
if ($LASTEXITCODE -ne 0) { throw 'Stage test failed' }
& $pipeline +program=tb/programs/full_buffer.bin +expected=tb/programs/full_buffer.expected +results=runs/regression/full_buffer_results.txt
if ($LASTEXITCODE -ne 0) { throw 'Full-buffer test failed' }
& $pipeline +program=tb/programs/nop_fields.bin +expected=tb/programs/forwarding_smoke.expected +results=runs/regression/nop_fields_results.txt
if ($LASTEXITCODE -ne 0) { throw 'NOP-fields test failed' }
```

Check the exit status and the last `RESULT: PASS` line for each run. The ALU testbench calls `$finish` even when it reports errors, so its exit code alone is insufficient. `-Wno-fatal` lets compilation continue after warnings.

</details>

## Processor architecture

The single-issue, in-order datapath has 32 writable 128-bit registers, three read ports and one write port. The combinational ALU operates on packed 8-, 16-, 32-, and 64-bit lanes or on the full 128-bit vector for bitwise operations.

| Stage | RTL | Behavior |
| --- | --- | --- |
| IF (instruction fetch) | [`mm_if_stage.sv`](rtl/mm_if_stage.sv), [`mm_instr_buffer.sv`](rtl/mm_instr_buffer.sv) | Reads the current 25-bit instruction. Captures it in `if_id` and increments PC by one instruction at the rising edge. |
| ID (instruction decode) | [`mm_id_stage.sv`](rtl/mm_id_stage.sv), [`mm_decode.sv`](rtl/mm_decode.sv), [`mm_reg_file.sv`](rtl/mm_reg_file.sv) | Extracts the source addresses and source-use mask, reads three 128-bit operands asynchronously, and selects any WB-forwarded operands before capturing `id_exe`. |
| EXE (execute) | [`mm_exe_stage.sv`](rtl/mm_exe_stage.sv), [`mm_alu.sv`](rtl/mm_alu.sv) | Applies WB forwarding again, then computes the result combinationally. Captures instruction metadata, destination, write enable and result in `exe_wb`. |
| WB (writeback) | [`mm_wb_stage.sv`](rtl/mm_wb_stage.sv), [`mm_reg_file.sv`](rtl/mm_reg_file.sv) | Qualifies the write with instruction validity and reset. The result feeds both forwarding units and commits to the register file at the rising edge. |

[`mm_pkg.sv`](rtl/mm_pkg.sv) defines the instruction, register, pipeline-record, and writeback types. [`mm_pipeline.sv`](rtl/mm_pipeline.sv) connects the four stages. The testbench loads the 64-entry instruction buffer through `load_enable`, `load_addr`, and `load_instr` before asserting `run`. The 7-bit PC can reach 64 without wrapping. Only the low six bits address the buffer. With `run` held high and reset deasserted, `done` asserts once fetch stops and the pipeline drains.

The register file is cleared on reset. Even `r0` is writable. A NOP is a valid instruction that retires without writing. A bubble is an invalid pipeline slot. There is no separate memory-access stage because this instruction subset has no data-memory load/store operations.

### Pipeline timing and forwarding

With `run` held high, the pipeline fetches one instruction per cycle and retires one per cycle after filling. Each instruction spends four cycles in the pipeline. An `N`-instruction program therefore takes **`N + 3` cycles** from the first fetch through the last writeback, excluding reset and buffer loading.

Decode and execute each instantiate [`mm_forward.sv`](rtl/mm_forward.sv). Each source operand has its own comparator and multiplexer.

```systemverilog
assign forwarded[i] = consumer_valid && source_used[i] &&
                      wb.enable && (source_addr[i] == wb.addr);
assign selected[i] = forwarded[i] ? wb.data : operands[i];
```

| Producer-to-consumer spacing | How the new operand is obtained |
| --- | --- |
| Adjacent instructions | The producer is in WB while the consumer is in EXE. **Execute forwarding** overrides the older operand captured in ID. |
| One intervening instruction | The producer is in WB while the consumer is in ID. **Decode forwarding** supplies the new value before the edge that commits the write and captures `id_exe`. |
| Two or more intervening instructions | The producer has already committed before the consumer needs to capture the register value. |

Bits `[2:0]` in `source_used`, `id_forwarded`, and `exe_forwarded` correspond to `rs3`, `rs2`, `rs1` from left to right. The source-use mask prevents dependencies on unused encoded fields.

| Instruction(s) | Mask | Real register inputs |
| --- | --- | --- |
| `nop` | `000` | None |
| `li` | `001` | Old destination (`rd` is decoded as `rs1`) |
| `cnt1w`, `bcw`, `cntlz`, `mlhcu` | `001` | `rs1` only. MLHCU's other field is an immediate |
| Other R3 | `011` | `rs1`, `rs2` |
| All R4 | `111` | `rs1`, `rs2`, `rs3` |

As instructions always execute and commit in order, write-after-read and write-after-write dependencies need no additional scheduling. Read-after-write dependencies use the bypass paths above. Three register read ports and a separate instruction buffer accommodate the maximum operand demand.

## Instruction encoding and reference

The [assembler](tools/assemble.py) encodes 25 instruction classes in three formats. [`mm_alu.sv`](rtl/mm_alu.sv) selects the operation, [`mm_pkg.sv`](rtl/mm_pkg.sv) defines the R3 opcode constants and [`mm_decode.sv`](rtl/mm_decode.sv) selects the register inputs.

| Format | Identifier | Remaining fields (MSB to LSB) |
| --- | --- | --- |
| LI | `[24] = 0` | `[23:21]` halfword index, `[20:5]` immediate, `[4:0]` rd |
| R4 | `[24:23] = 10` | `[22:20]` mode, `[19:15]` rs3, `[14:10]` rs2, `[9:5]` rs1, `[4:0]` rd |
| R3 | `[24:23] = 11` | `[22:19]` ignored, `[18:15]` opcode, `[14:10]` rs2 (or MLHCU immediate), `[9:5]` rs1, `[4:0]` rd |

The tables use `rd` for the destination, `a = rs1` and `b = rs2`. Lane 0 is at the least significant end of the register. Lane `i` of width `w` is bits `[w*i +: w]`.

### Load immediate (LI)

```asm
li r1, 0, 0x1234
li r1, 1, 0x5678
```

Use `li rd, index, imm16` with an index from 0 to 7. Each instruction replaces only the selected 16-bit halfword, preserving the other 112 bits. From an all-zero reset state, the two examples produce `r1 = 00000000000000000000000056781234`. Consecutive LI instructions targeting the same register therefore have a real forwarding dependency.

### R4 signed multiply-add and multiply-subtract

Use `mnemonic rd, rs1, rs2, rs3`. For each independent result lane, compute `sat(rs1 +/- rs2_part * rs3_part)`. Integer modes use four 32-bit accumulators and signed 16-bit multipliers. Long modes use two 64-bit accumulators and signed 32-bit multipliers. The high/low selection applies only to the multiplication operands. Each result saturates to the signed range of its lane.

| Mode `[22:20]` | Assembler | Alternate spelling | Result lanes | Operation |
| --- | --- | --- | --- | --- |
| `000` | `simals` | `SIMALW` | 4 × 32 | Add low signed halfwords' product |
| `001` | `simahs` | `SIMAHW` | 4 × 32 | Add high signed halfwords' product |
| `010` | `simsls` | `SIMSLW` | 4 × 32 | Subtract low signed halfwords' product |
| `011` | `simshs` | `SIMSHW` | 4 × 32 | Subtract high signed halfwords' product |
| `100` | `slmals` | `SLMALW` | 2 × 64 | Add low signed words' product |
| `101` | `slmahs` | `SLMAHW` | 2 × 64 | Add high signed words' product |
| `110` | `slmsls` | `SLMSLW` | 2 × 64 | Subtract low signed words' product |
| `111` | `slmshs` | `SLMSHW` | 2 × 64 | Subtract high signed words' product |

Mode bit 22 selects integer (`0`) or long (`1`), bit 21 add (`0`) or subtract (`1`), and bit 20 low (`0`) or high (`1`). Use the assembler column for input to `assemble.py`. The alternate spellings are for reference only.

### R3 multimedia operations

The ordinary form is `mnemonic rd, rs1, rs2`. Unary operations `cnt1w`, `bcw`, and `cntlz` use `mnemonic rd, rs1`. MLHCU uses `mlhcu rd, rs1, imm5` (0–31). `nop` takes no operands.

| Opcode `[18:15]` | Instruction | Result lanes | Operation |
| --- | --- | --- | --- |
| `0x0` | `nop` | — | No register update |
| `0x1` | `absdb` | 16 × 8 | Unsigned byte absolute difference `abs(a - b)` |
| `0x2` | `au` | 4 × 32 | Unsigned word addition modulo `2^32` |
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
| `0xe` | `sfwu` | 4 × 32 | Unsigned `b - a` modulo `2^32` |
| `0xf` | `sfhs` | 8 × 16 | Signed saturated `b - a` |

The R3 opcode uses only four bits. `[22:19]` is ignored. The assembler emits zero in these ignored bits, in the unused rs2 field of unary R3 instructions, and in the operands of NOP.

### SIMD and overflow

SIMD (single instruction, multiple data) works on multiple packed values without carry or borrow crossing lane boundaries. The `for` loops in the combinational ALU describe repeated lane hardware within one execute stage.

Unsigned AU and SFWU wrap at the lane width. Signed saturated operations (AHS, SFHS, and all R4 modes) clamp to `[-2^(w-1), 2^(w-1)-1]`. The `sat16`, `sat32`, and `sat64` helpers compare the top two bits of a one-bit-wider signed result to detect overflow. For example, adding 30,000 and 10,000 with AHS yields 32,767 (`0x7fff`) rather than wrapping.

CNT1W and CNTLZ need a 6-bit count to represent 32 and zero-extend it to a 32-bit word. MAXWS/MINWS interpret the entire 32-bit lane as signed, and SFWU/SFHS intentionally subtract in `rs2 - rs1` order.

## Design scope

Andy Xie and Mashrafi Rodan developed this processor for ESE 345 Computer Architecture at Stony Brook University.

The design implements a subset of vector arithmetic and logic operations. Programs are preloaded into 64 slots. There are no branches, data-memory operations, caches or variable-latency units. The pipeline has no stall or interlock logic. The reported results cover functional simulation only. They provide no measurements of clock frequency, area or physical throughput.

[RTL](rtl/) · [Testbenches](tb/) · [Programs and expected registers](tb/programs/) · [Tools](tools/) · [Waveforms and logs](results/) · [KiCad schematic](results/pipeline/pipeline_block_diagram.kicad_sch)
