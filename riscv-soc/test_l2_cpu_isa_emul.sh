#!/bin/bash
set -euo pipefail

CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}

COMMON_FLAGS=(
  -mabi=lp64
  -msmall-data-limit=0
  -mno-relax
  -ffreestanding
  -fno-pic
  -fno-builtin
  -fno-stack-protector
  -nostdlib
  -nostartfiles
  -O2
  -Wall
  -Wextra
  -Isoftware
)

echo "Building ISA emulation smoke objects..."
"$CC" "${COMMON_FLAGS[@]}" -march=rv64ima_zicsr_zifencei -c -o software/isa_emul_smoke.o software/isa_emul_smoke.S
"$CC" "${COMMON_FLAGS[@]}" -march=rv64i_zicsr_zifencei   -c -o software/fw_m_trap_entry.o software/fw_m_trap_entry.S
"$CC" "${COMMON_FLAGS[@]}" -march=rv64i_zicsr_zifencei -fno-jump-tables -fno-tree-switch-conversion \
  -c -o software/fw_emul_trap.o software/fw_emul_trap.c

"$CC" "${COMMON_FLAGS[@]}" -march=rv64i_zicsr_zifencei \
  -Wl,-T,software/link.ld \
  -Wl,--build-id=none \
  -o software/isa_emul_smoke.elf \
  software/isa_emul_smoke.o \
  software/fw_m_trap_entry.o \
  software/fw_emul_trap.o

"$OBJCOPY" -O binary software/isa_emul_smoke.elf software/isa_emul_smoke.bin
hexdump -v -e '1/1 "%02x\n"' software/isa_emul_smoke.bin > software/isa_emul_smoke.hex

echo "Compiling ISA emulation simulation..."
iverilog -g2012 -o sim/sim_l2_cpu_isa_emul \
  rtl/noc/noc_pkg.sv \
  rtl/core/mailbox_noc.sv \
  rtl/core/uart_console_mmio.sv \
  rtl/core/host_status_mmio.sv \
  rtl/core/timer.sv \
  rtl/core/plic_simple.sv \
  rtl/core/mmio_noc_subsystem.sv \
  rtl/core/riscv64i_pkg.sv \
  rtl/core/csr_unit.sv \
  rtl/core/tlb_rv64.sv \
  rtl/core/ptw_rv64.sv \
  rtl/core/decoder_rv64.sv \
  rtl/core/dual_alu_rv64.sv \
  rtl/core/issue_logic.sv \
  rtl/core/register_file_rv64.sv \
  rtl/core/lsu_rv64.sv \
  rtl/cache/icache_prefetch.sv \
  rtl/cache/dcache_perf.sv \
  rtl/cache/l2cache.sv \
  rtl/core/rv64_superscalar_6stage.sv \
  rtl/core/rv64_superscalar_6stage_cached_perf.sv \
  testbench/axi_memory_latency.sv \
  rtl/integration/l2_cpu_noc_mailbox_node.sv \
  sim/tb_l2_cpu_isa_emul.sv

echo "Running ISA emulation simulation..."
./sim/sim_l2_cpu_isa_emul
