set work_path [lindex $argv 0]
puts "argv0: $work_path"

set proj_path "$work_path/pcie_mmult"
set ip_path "$work_path/acc/mmult/MatMul_SA/solution1/impl/ip"
set shell_tcl_path "$work_path/acc/script/pcie_mmult.tcl"
set xdc_path "$work_path/acc/script/xdma.xdc"
set bd_path "$proj_path/pcie_mmult.srcs/sources_1/bd/pcie_mmult/pcie_mmult.bd"
set wrapper_path "$proj_path/pcie_mmult.gen/sources_1/bd/pcie_mmult/hdl/pcie_mmult_wrapper.v"

create_project pcie_mmult $proj_path -part xcvu37p_CIV-fsvh2892-2-e
update_compile_order -fileset sources_1
set_property ip_repo_paths $ip_path [current_project]
update_ip_catalog
source $shell_tcl_path
add_files -fileset constrs_1 -norecurse $xdc_path

make_wrapper -files [get_files $bd_path] -top
add_files -norecurse $wrapper_path

reset_run synth_1
launch_runs synth_1 -jobs 40
wait_on_run synth_1
launch_runs impl_1 -jobs 40
wait_on_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 40
wait_on_run impl_1
# open_run impl_1
exit
