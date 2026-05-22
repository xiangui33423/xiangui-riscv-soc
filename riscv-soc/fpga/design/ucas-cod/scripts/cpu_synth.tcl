# ============================================================================
# Standalone synthesis of riscv32i_cpu
# Reports resource utilization without FPGA platform overhead
# Sourced by mk.tcl via FPGA_ACT=cpu_synth
# ============================================================================

set rtl_dir [file normalize ${script_dir}/../../rtl/core]
set cache_dir [file normalize ${script_dir}/../../rtl/cache]
set cpu_rpt_dir ${synth_rpt_dir}

# Add RTL files: package first for correct compile order
read_verilog -sv ${rtl_dir}/riscv32i_pkg.sv
foreach f [glob ${rtl_dir}/*.sv] {
    if {[file tail $f] ne "riscv32i_pkg.sv"} {
        read_verilog -sv $f
    }
}

# Add cache RTL files (icache, dcache)
foreach f [glob ${cache_dir}/*.sv] {
    read_verilog -sv $f
}

# Synthesize riscv32i_cpu standalone (out-of-context)
synth_design -top riscv32i_cpu -part ${device} -mode out_of_context \
    -flatten_hierarchy rebuilt

# Resource utilization reports
report_utilization -file ${cpu_rpt_dir}/riscv32i_cpu_util.rpt
report_utilization -hierarchical -file ${cpu_rpt_dir}/riscv32i_cpu_util_hier.rpt
report_timing_summary -file ${cpu_rpt_dir}/riscv32i_cpu_timing.rpt

puts "==== riscv32i_cpu synthesis complete. Reports in ${cpu_rpt_dir} ===="
