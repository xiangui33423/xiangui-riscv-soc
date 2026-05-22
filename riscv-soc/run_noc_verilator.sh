#!/bin/bash
# Build NoC with Verilator

echo "Building NoC with Verilator..."

verilator --cc --exe --build -j 0 \
  --top-module tb_cpu_noc \
  -Wno-fatal \
  rtl/noc/noc_pkg.sv \
  rtl/noc/input_buffer.sv \
  rtl/noc/xy_router.sv \
  rtl/noc/rr_arbiter.sv \
  rtl/noc/crossbar.sv \
  rtl/noc/router_node.sv \
  rtl/noc/mesh_noc_top.sv \
  rtl/noc/cpu_noc_adapter.sv \
  rtl/noc/test_cpu.sv \
  sim/tb_cpu_noc.sv \
  sim/sim_main.cpp

if [ $? -eq 0 ]; then
    echo "Build successful. Running simulation..."
    ./obj_dir/Vtb_cpu_noc
else
    echo "Build failed!"
    exit 1
fi
