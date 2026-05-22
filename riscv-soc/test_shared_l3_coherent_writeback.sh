#!/bin/bash
set -euo pipefail

echo "Compiling shared L3 coherent writeback unit test..."
iverilog -g2012 -o sim/sim_shared_l3_coherent_writeback \
  rtl/cache/l2cache.sv \
  rtl/cache/shared_l3_cache_dualport.sv \
  testbench/axi_shared_mem_dualport.sv \
  testbench/tb_shared_l3_coherent_writeback.sv

echo "Running shared L3 coherent writeback unit test..."
./sim/sim_shared_l3_coherent_writeback
