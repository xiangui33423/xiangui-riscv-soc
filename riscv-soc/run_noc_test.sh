#!/bin/bash
# Build and run NoC with CPU test

echo "Building NoC CPU test..."

iverilog -g2012 -o sim/sim_cpu_noc \
  rtl/noc/noc_pkg.sv \
  rtl/noc/input_buffer.sv \
  rtl/noc/xy_router.sv \
  rtl/noc/rr_arbiter.sv \
  rtl/noc/crossbar.sv \
  rtl/noc/router_node.sv \
  rtl/noc/mesh_noc_top.sv \
  rtl/noc/cpu_noc_adapter.sv \
  rtl/noc/test_cpu.sv \
  sim/tb_cpu_noc.sv

if [ $? -eq 0 ]; then
    echo "Build successful. Running simulation..."
    cd sim
    vvp sim_cpu_noc
    cd ..
else
    echo "Build failed!"
    exit 1
fi
