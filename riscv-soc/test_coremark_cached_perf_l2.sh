#!/bin/bash
set -euo pipefail

echo "Compiling perf cached CPU + L2 with real-latency CoreMark..."

iverilog -g2012 -o sim/sim_coremark_cached_perf_l2 \
  rtl/core/riscv64i_pkg.sv \
  rtl/core/decoder_rv64.sv \
  rtl/core/dual_alu_rv64.sv \
  rtl/core/issue_logic.sv \
  rtl/core/register_file_rv64.sv \
  rtl/core/csr_unit.sv \
  rtl/core/tlb_rv64.sv \
  rtl/core/ptw_rv64.sv \
  rtl/core/lsu_rv64.sv \
  rtl/cache/icache_prefetch.sv \
  rtl/cache/dcache_perf.sv \
  rtl/cache/l2cache.sv \
  rtl/core/rv64_superscalar_6stage.sv \
  rtl/core/rv64_superscalar_6stage_cached_perf.sv \
  rtl/core/rv64_superscalar_6stage_cached_perf_l2.sv \
  testbench/axi_memory_latency.sv \
  sim/tb_coremark_cached_perf_l2.sv

echo "Compilation successful. Running simulation..."
./sim/sim_coremark_cached_perf_l2
