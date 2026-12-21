# Cell SPU simulation walkthrough

The [sample program](#sample-program) exercises every instruction class. The [forwarding smoke test](#inspect-both-forwarding-paths) isolates a dependency that the longer program misses. You can follow the [archived smoke trace](results/pipeline/forwarding_smoke_results.txt) without installing a simulator.

| Program | Instructions | Execution cycles | What to inspect |
| --- | ---: | ---: | --- |
| Sample | 53 | 56 | All 25 classes, 49 writes, 4 NOPs and 32 final registers |
| Forwarding smoke | 5 | 8 | Both forwarding paths and priority between consecutive writes to the same register |

See the [architecture](README.md#processor-architecture) and [instruction reference](README.md#instruction-encoding-and-reference) for the datapath, operand masks and encodings.

## Prepare Active-HDL

This walkthrough uses Active-HDL 17 Student Edition and Python 3.10 or newer. Run PowerShell commands from the repository root. In each Active-HDL Console command, replace both occurrences of `C:/projects/Cell_SPU` with your absolute repository path, using forward slashes.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" build
```

The [macro](tools/run_demo.do) creates or opens `runs/active_hdl/cell_spu_demo.aws` and compiles the pipeline testbench. After restarting Active-HDL, reopen the workspace or rerun `build`. Rebuild after changing SystemVerilog sources. If you edit the assembly, regenerate the binary and update the expected values before rerunning the program.

## Sample program

After [building the simulator workspace](#prepare-active-hdl), create the input files with the two blocks below. They replace files of the same name under `runs/ta/`. Expand each block and run it once in PowerShell.

<details>
<summary>1. Create the 53-instruction assembly file</summary>

The [assembler](tools/assemble.py) accepts registers `r0` through `r31`. The form `li rd, index, imm16` replaces one halfword, starting with index 0 at the least significant end. R4 instructions take `rd, rs1, rs2, rs3` in that order. The final operand of `mlhcu` is a five-bit constant.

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

</details>

<details>
<summary>2. Create the expected register file</summary>

These 32 independently calculated hexadecimal values are in register order from `r0` through `r31`. The least significant word is on the right.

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

</details>

### Assemble and run

In PowerShell, assemble the sample and check that the output contains 53 words of 25 bits each.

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

The first word, `0000011001110110011100000`, encodes `li r0, 0, 0x6767`. The testbench loads the instruction buffer while reset is asserted, then starts execution. The run ends after the last instruction commits. Look for these two lines, separated by the 32 register values.

```text
Instruction classes retired: 25/25
RESULT: PASS (56 cycles, 53 instructions, 32 registers)
```

The final state illustrates two design choices. Register `r0` holds `0x6767` because it is writable. Registers `r29` and `r30` each hold four copies of `0x0000cdef` because BCW broadcasts the low word.

### Check intermediate writebacks

The sample reuses `r11` through `r28`. For example, the add at PC 25 writes `0x0000cf12` to `r21`, but CNTLZ overwrites that register at PC 45. A comparison of final registers alone would miss a wrong intermediate sum.

Each cycle occupies four log lines. The first lists the stage PCs and instructions, the next two record decode and execute operands and forwarding masks, and the last records the write enable, destination and data. Instruction PC `p` reaches writeback in cycle `p + 4`. The testbench samples before the rising edge that commits the write.

```powershell
Select-String -LiteralPath runs/ta/ta_test_results.txt -Pattern '^Cycle 29 ','^Cycle 30 ' -Context 0,3
```

In cycle 29 the first AU writes `r21` while the second AU receives that result through execute forwarding (`bypass=001`). Cycle 30 writes `0x00019d01` to `r22`. The sample trace contains 19 cycles with execute forwarding and none with decode forwarding.

| WB cycles | Operation | Expected behavior |
| --- | --- | --- |
| 15–16, 25–26 | NOP | The four NOPs reach writeback with `enable=0`. Each occupies a valid pipeline slot. |
| 17–18 | SIMALS, SIMAHS | Signed multiplication treats `0x89ab` as negative. The low word becomes `0xdfeb7bf0`. The next instruction adds zero because both high halfwords are zero. |
| 33–34 | AHS | Adding −1 to −32,768 saturates at `0x8000`. Adding 32,767 to that result yields `0xffff` (−1). |
| 41–42 | MINWS, MAXWS | `0x0000ffff` and `0x00008000` are positive when interpreted as signed 32-bit words. |
| 45–46 | MLHCU | The two operations multiply by 5 and then 3, producing `0x05af` and `0x110d`. |
| 49–50 | CNTLZ | The first count yields 32, 32, 32, 16 from high word to low word. Repeating the count yields 26, 26, 26, 27. |
| 53–56 | SFWU, SFHS | Both compute `rs2 - rs1`. SFWU wraps at 32 bits and SFHS saturates each signed halfword. |

<details>
<summary>Sequential reference for all 53 writeback slots</summary>

The Active-HDL trace matched these 49 writes and four disabled writes. This comparison is separate from the testbench's final register check.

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

</details>

## Inspect both forwarding paths

Run the smoke case in the Active-HDL Console after `build`. This case omits `+program`, so the [testbench](tb/tb_mm_pipeline.sv) loads the default [five-instruction program](tb/programs/forwarding_smoke.asm) and enables its cycle-specific assertions.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" smoke
```

```asm
li r1, 0, 1
li r1, 1, 2
au r2, r1, r1
nop
bcw r3, r2
```

Compare `runs/regression/forwarding_smoke_results.txt` with the [archived trace](results/pipeline/forwarding_smoke_results.txt). Read each three-bit mask as `rs3, rs2, rs1` from left to right.

| Cycle | ID bypass | EXE bypass | Observation |
| ---: | --- | --- | --- |
| 4 | `011` | `001` | The first LI supplies 1 to both AU inputs in decode and to the second LI in execute. |
| 5 | `000` | `011` | Both AU inputs change to `0x00020001` in execute. All four stages are occupied. |
| 6 | `001` | `000` | BCW captures the sum `0x00040002` in decode while NOP occupies execute. |
| 7 | `000` | `000` | NOP disables the write port. BCW uses the value it captured in the previous cycle. |
| 8 | `000` | `000` | BCW writes `00040002000400020004000200040002` to `r3`. |

The [execute waveform](results/pipeline/03_EXE_Forwarding_and_Pipeline_Occupancy_80-110ns.png) shows the newer value taking priority. The [decode waveform](results/pipeline/04_ID_Forwarding_NOP_and_Final_Writeback_110-150ns.png) shows why the value must be captured before the producer leaves writeback.

## Inspect waveforms

In Active-HDL, use **File > Open** to load `runs/ta/ta_test_waveform.awc` or `runs/regression/forwarding_smoke_waveform.awc`. Keep the matching `.asdb` file beside each view. Close the waveform tab before rerunning that case because the macro replaces its previous files.

The testbench clock period is 10 ns. After loading the sample, cycle 1 begins at 540 ns. The testbench samples at 541 ns and the rising edge occurs at 545 ns. Inspect 820–840 ns for the two AU instructions in cycles 29 and 30. For the smoke test, see [buffer loading](results/pipeline/01_Instruction_Buffer_Loading_0-60ns.png) and [execution](results/pipeline/02_Complete_Pipeline_Execution_60-140ns.png).

| Signals | What to check |
| --- | --- |
| `reset`, `load_enable`, `load_addr`, `load_instr`, `program_size`, `run`, `done` | Program loading, start of fetch and final drain |
| `if_slot`, `if_id`, `id_exe.slot`, `exe_wb.slot` | Valid bits, PCs and instruction order |
| `reg_reads`, `id_forwarded`, `id_exe.operands` | Raw register reads and values captured after decode forwarding |
| `exe_forwarded`, `exe_operands`, `wb`, `dut.decode.rf.regs` | Operands selected in execute, pending write and committed state |

## Other pipeline cases

The same Active-HDL workspace supports three more cases. Each writes its own log and waveform under `runs/regression/`.

```tcl
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" all_instructions
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" full_buffer
do -tcl "C:/projects/Cell_SPU/tools/run_demo.do" "C:/projects/Cell_SPU" nop_fields
```

| Case | Trace detail |
| --- | --- |
| [All instructions](results/pipeline/all_instructions_results.txt) | In cycles 13 and 14, `simals r30, r1, r28, r29` receives `r28` in decode (`010`) and `r29` in execute (`100`). In cycle 34, MLHCU uses immediate 31 while WB writes `r31`. Its `001` source mask prevents a false bypass. |
| [Full buffer](results/pipeline/full_buffer_results.txt) | The processor executes 64 LI instructions, two per register, in 67 cycles. No valid fetch follows PC 63. |
| [NOP fields](results/pipeline/nop_fields_results.txt) | A NOP encodes unused fields matching `r2`. The pipeline ignores them and produces the same final state as the smoke test. |
