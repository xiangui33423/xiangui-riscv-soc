# synthesizing full design
synth_design -top custom_role -part ${device} -mode out_of_context \
    -directive default -flatten_hierarchy rebuilt -max_uram 0

# checking potential combinational loops
check_timing -verbose

# setup output logs and reports
report_utilization -hierarchical -file ${synth_rpt_dir}/synth_util_hier.rpt
report_utilization -file ${synth_rpt_dir}/synth_util.rpt

# riscv32i_cpu 单独资源报告（cell 路径：custom_cpu 实例内的 u_cpu）
report_utilization -cells [get_cells -hierarchical -filter {NAME =~ *u_cpu*}] \
    -file ${synth_rpt_dir}/riscv32i_cpu_util.rpt

# write checkpoint
write_checkpoint -force ${dcp_dir}/synth.dcp

