#!/bin/bash
set -euo pipefail

echo "Building RV64M smoke program..."

riscv64-unknown-elf-gcc \
  -march=rv64im_zicsr -mabi=lp64 -nostdlib -nostartfiles \
  -T software/link.ld \
  -o software/rv64m_smoke.elf \
  software/rv64m_smoke.S

riscv64-unknown-elf-objcopy -O binary software/rv64m_smoke.elf software/rv64m_smoke.bin
hexdump -v -e '1/1 "%02x\n"' software/rv64m_smoke.bin > software/rv64m_smoke.hex

echo "Compiling RV64M smoke simulation..."

iverilog -g2012 -o sim/sim_rv64m_smoke \
  rtl/core/riscv64i_pkg.sv \
  rtl/core/decoder_rv64.sv \
  rtl/core/dual_alu_rv64.sv \
  rtl/core/issue_logic.sv \
  rtl/core/register_file_rv64.sv \
  rtl/core/csr_unit.sv \
  rtl/core/tlb_rv64.sv \
  rtl/core/ptw_rv64.sv \
  rtl/core/lsu_rv64.sv \
  rtl/core/rv64_superscalar_6stage.sv \
  sim/tb_rv64m_smoke.sv

echo "Running RV64M smoke simulation..."
./sim/sim_rv64m_smoke
