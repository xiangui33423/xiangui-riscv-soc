#!/bin/bash
set -euo pipefail

echo "Building CSR/trap smoke program..."

riscv64-unknown-elf-gcc \
  -march=rv64izicsr -mabi=lp64 -nostdlib -nostartfiles \
  -T software/link.ld \
  -o software/csr_trap_smoke.elf \
  software/csr_trap_smoke.S

riscv64-unknown-elf-objcopy -O binary software/csr_trap_smoke.elf software/csr_trap_smoke.bin
hexdump -v -e '1/1 "%02x\n"' software/csr_trap_smoke.bin > software/csr_trap_smoke.hex

echo "Compiling CSR/trap smoke simulation..."

iverilog -g2012 -o sim/sim_csr_trap_smoke \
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
  sim/tb_csr_trap_smoke.sv

echo "Running CSR/trap smoke simulation..."
./sim/sim_csr_trap_smoke
