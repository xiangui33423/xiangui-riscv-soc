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
  -O2
  -Wall
  -Wextra
  -Isoftware
)

build_primary() {
  "$CC" "${COMMON_CFLAGS[@]}" \
    -Wl,-T,software/link.ld \
    -Wl,--build-id=none \
    -o software/noc_opensbi_hsm_primary.elf \
    software/start.s \
    software/fw_m_trap_entry.S \
    software/fw_enter_smode.S \
    software/noc_opensbi_hsm_primary.c

  "$OBJCOPY" -O binary software/noc_opensbi_hsm_primary.elf software/noc_opensbi_hsm_primary.bin
  hexdump -v -e '1/1 "%02x\n"' software/noc_opensbi_hsm_primary.bin > software/noc_opensbi_hsm_primary.hex
}

build_secondary() {
  "$CC" "${COMMON_CFLAGS[@]}" \
    -Wl,-T,software/irq_link.ld \
    -Wl,--build-id=none \
    -o software/noc_opensbi_hsm_secondary.elf \
    software/irq_start.s \
    software/noc_opensbi_hsm_secondary.c

  "$OBJCOPY" -O binary software/noc_opensbi_hsm_secondary.elf software/noc_opensbi_hsm_secondary.bin
  hexdump -v -e '1/1 "%02x\n"' software/noc_opensbi_hsm_secondary.bin > software/noc_opensbi_hsm_secondary.hex
}

echo "Building OpenSBI-like NoC HSM hart_start programs..."
build_primary
build_secondary

echo "Compiling OpenSBI-like NoC HSM hart_start simulation..."
iverilog -g2012 -D RV64_ENABLE_EXTERNAL_IRQ -o sim/sim_l2_cpu_noc_opensbi_hsm \
  rtl/noc/noc_pkg.sv \
  rtl/noc/simple_mesh_noc.sv \
  rtl/core/shared_scratchpad_mmio_dualport.sv \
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
  sim/tb_l2_cpu_noc_opensbi_hsm.sv

echo "Running OpenSBI-like NoC HSM hart_start simulation..."
./sim/sim_l2_cpu_noc_opensbi_hsm
