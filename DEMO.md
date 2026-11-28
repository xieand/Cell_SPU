# Part 2 live demonstration

The HDL testbenches and pipeline programs were verified in Verilator 5.050. Run from the repository root with Verilator and a matching C++ build toolchain on PATH. The program binaries and expected register values are in [tb/programs](tb/programs).

```powershell
$rtl = Get-ChildItem rtl -Filter '*.sv' | Where-Object Name -ne 'mm_pkg.sv' | ForEach-Object { $_.FullName }
verilator --binary --timing --timescale 1ns/1ps --trace-vcd --trace-structs -Wno-fatal --top-module tb_mm_pipeline rtl/mm_pkg.sv @rtl tb/tb_mm_pipeline.sv
./obj_dir/Vtb_mm_pipeline.exe +results=results/pipeline/forwarding_smoke_results.txt
./obj_dir/Vtb_mm_pipeline.exe +program=tb/programs/all_instructions.bin +expected=tb/programs/all_instructions.expected +all_ops +results=results/pipeline/all_instructions_results.txt +waveform=results/pipeline/all_instructions_waveform.vcd
./obj_dir/Vtb_mm_pipeline.exe +program=tb/programs/full_buffer.bin +expected=tb/programs/full_buffer.expected +results=results/pipeline/full_buffer_results.txt
./obj_dir/Vtb_mm_pipeline.exe +program=tb/programs/nop_fields.bin +expected=tb/programs/forwarding_smoke.expected +results=results/pipeline/nop_fields_results.txt
```

On hosts that emit an executable without the `.exe` extension, invoke `./obj_dir/Vtb_mm_pipeline`. To regenerate the all-instructions binary after editing its assembly, run `python tools/assemble.py tb/programs/all_instructions.asm tb/programs/all_instructions.bin`.

The all-instructions VCD captures instruction loading and all 40 execution cycles. Zoom to 380–780 ns for execution or 500–520 ns for the R4 forwarding example. In Active-HDL, the `vcd2asdb <vcd_file> <asdb_file>` console command converts the trace to a database for Waveform Viewer. [All-instructions waveform](results/pipeline/all_instructions_waveform.vcd)

1. In the smoke Results file, open cycle 4. The first LI supplies the old destination to the second LI in EXE and supplies both AU inputs in ID. Explain the ID mask 011 and EXE mask 001. [Forwarding smoke log](results/pipeline/forwarding_smoke_results.txt)
2. Show four occupied stages in cycle 5. AU receives the newer value 00020001 on both EXE inputs. Show cycle 6 for the one-gap ID bypass to BCW and cycle 7 for the NOP write enable of zero.
3. Show the final values r1 = 00020001, r2 = 00040002, and r3 = 00040002 in every word. The final line reports eight cycles and 32 matching registers.
4. Open the all-instructions Results file. Use the instruction execution index in the report to locate every class. The 25/25 retirement count and 32 matched registers appear after the final cycle. [All-instructions log](results/pipeline/all_instructions_results.txt) · [Part 2 report](reports/ESE345_Part2_Report.pdf)
5. In the R4 example, show rs2 forwarded in ID at cycle 13 and rs3 forwarded in EXE at cycle 14. In cycle 34, trace MLHCU using immediate 31 while WB writes register 31.

The full-buffer program uses two LI instructions per register to fill all 64 instruction slots. The NOP field variant uses a raw NOP whose unused fields encode r2 and must yield the same final registers as the smoke program. [Full-buffer log](results/pipeline/full_buffer_results.txt) · [NOP-fields log](results/pipeline/nop_fields_results.txt)

The pipeline block diagram labels the interstage records and writeback paths with their RTL names. [Block diagram PDF](results/pipeline/pipeline_block_diagram.pdf) · [KiCad schematic](results/pipeline/pipeline_block_diagram.kicad_sch)

The cycle-sampled waveforms are available alongside the logs. [Forwarding waveform](results/pipeline/forwarding_waveform.png) · [R4 waveform](results/pipeline/r4_waveform.png)
