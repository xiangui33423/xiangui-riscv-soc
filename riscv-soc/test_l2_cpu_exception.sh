#!/bin/bash
set -euo pipefail

CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}

COMMON_CFLAGS=(
  -march=rv64i_zicsr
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
  -Isoftware
)

echo "Building exception trap test program..."
"$CC" "${COMMON_CFLAGS[@]}" \
  -Wl,-T,software/irq_link.ld \
  -Wl,--build-id=none \
  -o software/exception_trap_test.elf \
  software/irq_start.s \
  software/exception_trap_test.c

"$OBJCOPY" -O binary software/exception_trap_test.elf software/exception_trap_test.bin
hexdump -v -e '1/1 "%02x\n"' software/exception_trap_test.bin > software/exception_trap_test.hex

echo "Compiling L2 CPU exception simulation..."
iverilog -g2012 -o sim/sim_l2_cpu_exception \
  rtl/noc/noc_pkg.sv \
  rtl/core/mailbox_noc.sv \
  rtl/core/uart_console_mmio.sv \
  rtl/core/host_status_mmio.sv \
  rtl/core/plic_simple.sv \
  rtl/core/timer.sv \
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
  sim/tb_l2_cpu_exception.sv

echo "Running exception simulation..."
./sim/sim_l2_cpu_exception
