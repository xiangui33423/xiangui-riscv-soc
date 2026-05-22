############################################################
## This file is generated automatically by Vivado HLS.
## Please DO NOT edit it.
## Copyright (C) 1986-2018 Xilinx, Inc. All Rights Reserved.
############################################################
open_project MatMul_SA
set_top mmult_accel

add_files mmult_accel.cpp
add_files mmult_accel.hpp
add_files -tb mmult_accel_tb.cpp

open_solution solution1 -flow_target vivado
set_part {xcvu37p_CIV-fsvh2892-2-e}
create_clock -period 10 -name default

## C simulation
csim_design -quiet

## C code synthesis to generate Verilog code
csynth_design

## C and Verilog co-simulation
## This usually takes a long time so it is commented
## You may uncomment it if necessary
#config_cosim -tool xsim
#cosim_design

## export synthesized Verilog code
export_design -format ip_catalog

exit

