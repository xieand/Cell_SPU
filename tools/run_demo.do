# Active-HDL Console: do -tcl "<repo>/tools/run_demo.do" "<repo>" build
# Then run the same command with sample, smoke, all_instructions, full_buffer, or nop_fields.

if {[llength $argv] != 2} {
    error {Usage: do -tcl "<repo>/tools/run_demo.do" "<repo>" build|sample|smoke|all_instructions|full_buffer|nop_fields}
}
lassign $argv repo_dir case_name
# Keep the supplied absolute path because Tcl can misresolve Windows OneDrive junctions.
if {[file pathtype $repo_dir] ne "absolute" || ![file isfile [file join $repo_dir rtl mm_pkg.sv]]} {
    error "Supply the absolute Cell SPU repository path. Received: $repo_dir"
}

set build_dir [file join $repo_dir runs active_hdl]
set workspace_file [file join $build_dir cell_spu_demo.aws]
set design_name demo_pipeline
if {$case_name eq "build"} {
    file mkdir $build_dir
    if {[file exists $workspace_file]} {
        workspace open $workspace_file
    } else {
        workspace create [file rootname $workspace_file]
    }
    if {[file isfile [file join $build_dir $design_name $design_name.adf]]} {
        design activate $design_name
    } else {
        design create -a $design_name $build_dir
    }

    set rtl [file join $repo_dir rtl]
    vlog -sv2k12 -timescale 1ns/1ps $rtl/mm_pkg.sv $rtl/mm_alu.sv $rtl/mm_instr_buffer.sv \
        $rtl/mm_decode.sv $rtl/mm_reg_file.sv $rtl/mm_forward.sv \
        $rtl/mm_if_stage.sv $rtl/mm_id_stage.sv $rtl/mm_exe_stage.sv $rtl/mm_wb_stage.sv \
        $rtl/mm_pipeline.sv [file join $repo_dir tb tb_mm_pipeline.sv]
    return
}

set programs tb/programs
set prefix runs/regression/$case_name
set plusargs {}
switch -- $case_name {
    sample {
        set prefix runs/ta/ta_test
        lappend plusargs +program=$prefix.bin +expected=$prefix.expected +all_ops
    }
    smoke {
        set prefix runs/regression/forwarding_smoke
        # Omitting +program enables the testbench's cycle-by-cycle smoke assertions.
        lappend plusargs +expected=[file join $programs forwarding_smoke.expected]
    }
    all_instructions {
        lappend plusargs +program=[file join $programs all_instructions.bin] \
            +expected=[file join $programs all_instructions.expected] +all_ops
    }
    full_buffer {
        lappend plusargs +program=[file join $programs full_buffer.bin] \
            +expected=[file join $programs full_buffer.expected]
    }
    nop_fields {
        lappend plusargs +program=[file join $programs nop_fields.bin] \
            +expected=[file join $programs forwarding_smoke.expected]
    }
    default {
        error "Unknown demo case '$case_name'"
    }
}
foreach arg $plusargs {
    if {[regexp {^\+(program|expected)=(.*)$} $arg match kind input_file] &&
        ![file isfile [file join $repo_dir $input_file]]} {
        error "Missing $kind file: [file join $repo_dir $input_file]"
    }
}
if {![file isfile $workspace_file]} {
    error "Run this macro with build first"
}
design activate $design_name

set results [file join $repo_dir ${prefix}_results.txt]
set database [file join $repo_dir ${prefix}_waveform.asdb]
set view [file join $repo_dir ${prefix}_waveform.awc]
file mkdir [file dirname $results]
file delete -- $database $view $results

# Use repo-relative plusargs so a space in the checkout path cannot split them.
set previous_sim_folder [expr {[info exists sim_working_folder] ? $sim_working_folder : ""}]
set previous_sim_folder_with_return [expr {
    [info exists sim_working_folder_with_return] ? $sim_working_folder_with_return : ""
}]
set sim_working_folder ""
set sim_working_folder_with_return $repo_dir
set simulation_open 0
set waveform_open 0
try {
    asim -asdb $database +access +r tb_mm_pipeline +results=${prefix}_results.txt {*}$plusargs
    set simulation_open 1
    # Open a new viewer so this case records into its own ASDB.
    wave
    set waveform_open 1
    set signals {}
    foreach signal {
        clk reset run done program_size load_enable load_addr load_instr
        if_slot if_id id_exe exe_wb reg_reads id_forwarded exe_forwarded exe_operands wb
    } {
        lappend signals /tb_mm_pipeline/$signal
    }
    wave {*}$signals
    wave -mem /tb_mm_pipeline/dut/decode/rf/regs
    run -all
} finally {
    if {$simulation_open} {
        endsim
    }
    set sim_working_folder $previous_sim_folder
    set sim_working_folder_with_return $previous_sim_folder_with_return
    if {$waveform_open} {
        write awc $view
        closedocument -wave
    }
}

if {![file isfile $results]} {
    error "No result log was created at $results. Check the simulator console."
}
set fd [open $results r]
set report [read $fd]
close $fd
if {![regexp -line {^RESULT: PASS \(.*\)\r?$} $report]} {
    error "The simulation did not report PASS. See $results."
}
