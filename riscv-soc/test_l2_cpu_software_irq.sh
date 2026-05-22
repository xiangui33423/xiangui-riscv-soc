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
)

echo "Building delegated software IRQ smoke program..."
"$CC" "${COMMON_CFLAGS[@]}" \
  -Wl,-T,software/link.ld \
  -Wl,--build-id=none \
  -o software/software_irq_delegate_smoke.elf \
  software/software_irq_delegate_smoke.S

"$OBJCOPY" -O binary software/software_irq_delegate_smoke.elf software/software_irq_delegate_smoke.bin
hexdump -v -e '1/1 "%02x\n"' software/software_irq_delegate_smoke.bin > software/software_irq_delegate_smoke.hex

echo "Compiling delegated software IRQ simulation..."
iverilog -g2012 -D RV64_ENABLE_EXTERNAL_IRQ -o sim/sim_l2_cpu_software_irq \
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
  sim/tb_l2_cpu_software_irq.sv

echo "Running delegated software IRQ simulation..."
./sim/sim_l2_cpu_software_irq
