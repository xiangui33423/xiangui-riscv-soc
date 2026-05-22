#!/bin/bash
set -euo pipefail

CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}

COMMON_CFLAGS=(
  -march=rv64i_zicsr_zifencei
  -mabi=lp64
  -mno-relax
  -ffreestanding
  -fno-pic
  -fno-builtin
  -fno-stack-protector
  -nostdlib
  -nostartfiles
  -O0
  -Wall
  -Wextra
)

echo "Building SV39 smoke program..."
"$CC" "${COMMON_CFLAGS[@]}" \
  -Wl,-T,software/link.ld \
  -Wl,--build-id=none \
  -o software/sv39_smoke.elf \
  software/sv39_smoke.S

"$OBJCOPY" -O binary software/sv39_smoke.elf software/sv39_smoke.bin
hexdump -v -e '1/1 "%02x\n"' software/sv39_smoke.bin > software/sv39_smoke.hex

echo "Compiling SV39 smoke simulation..."
iverilog -g2012 -o sim/sim_sv39_smoke \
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
  sim/tb_sv39_smoke.sv

echo "Running SV39 smoke simulation..."
./sim/sim_sv39_smoke
