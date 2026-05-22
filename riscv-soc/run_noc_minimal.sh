#!/bin/bash
echo "Building minimal NoC test..."

iverilog -g2012 -o sim/sim_noc_min \
  rtl/noc/noc_pkg.sv \
  rtl/noc/input_buffer.sv \
  rtl/noc/xy_router.sv \
  rtl/noc/rr_arbiter.sv \
  rtl/noc/crossbar.sv \
  rtl/noc/router_node.sv \
  rtl/noc/mesh_noc_top.sv \
  sim/tb_noc_minimal.sv

if [ $? -eq 0 ]; then
    echo "Build OK. Running..."
    cd sim && vvp sim_noc_min
else
    echo "Build failed"
fi
