set bit_file [lindex $argv 0]
set BD_index [lindex $argv 1]
puts "argv1: $BD_index"

open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target [get_hw_targets */xilinx_tcf/Digilent/$BD_index]
current_hw_device [get_hw_devices xcvu37p_CIV_0]
refresh_hw_device -update_hw_probes false [lindex [get_hw_devices xcvu37p_CIV_0] 0]
set_property PROBES.FILE {} [get_hw_devices xcvu37p_CIV_0]
set_property FULL_PROBES.FILE {} [get_hw_devices xcvu37p_CIV_0]
set_property PROGRAM.FILE $bit_file [get_hw_devices xcvu37p_CIV_0]
program_hw_devices [get_hw_devices xcvu37p_CIV_0]
refresh_hw_device [lindex [get_hw_devices xcvu37p_CIV_0] 0]
exit
