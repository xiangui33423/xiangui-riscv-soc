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

build_prog() {
  local src="$1"
  local elf="$2"
  local bin="$3"
  local hex="$4"

  "$CC" "${COMMON_CFLAGS[@]}" \
    -Wl,-T,software/irq_link.ld \
    -Wl,--build-id=none \
    -o "$elf" software/irq_start.s "$src"

  "$OBJCOPY" -O binary "$elf" "$bin"
  hexdump -v -e '1/1 "%02x\n"' "$bin" > "$hex"
}

echo "Building parallel dual-core mailbox programs..."
build_prog software/noc_mailbox_parallel_core0.c software/noc_mailbox_parallel_core0.elf software/noc_mailbox_parallel_core0.bin software/noc_mailbox_parallel_core0.hex
build_prog software/noc_mailbox_parallel_core1.c software/noc_mailbox_parallel_core1.elf software/noc_mailbox_parallel_core1.bin software/noc_mailbox_parallel_core1.hex

echo "Compiling parallel L2 CPU + NoC mailbox simulation..."
iverilog -g2012 -D RV64_ENABLE_EXTERNAL_IRQ -o sim/sim_l2_cpu_noc_mailbox_parallel \
  rtl/noc/noc_pkg.sv \
  rtl/noc/simple_mesh_noc.sv \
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
  sim/tb_l2_cpu_noc_mailbox_parallel.sv

echo "Running parallel dual-core workload simulation..."
./sim/sim_l2_cpu_noc_mailbox_parallel
