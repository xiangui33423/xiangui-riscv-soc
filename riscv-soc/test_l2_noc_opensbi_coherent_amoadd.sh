#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
TOP=tb_l2_cpu_noc_opensbi_coherent_amoadd
SIM_BIN_NAME=Vtb_l2_cpu_noc_opensbi_coherent_amoadd
DEFAULT_SIM_MDIR="$ROOT/obj_dir_amoadd_test"

MODE=${1:-auto}
CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}
VERILATOR_BIN=${VERILATOR_BIN:-verilator}
VERILATOR_JOBS=${VERILATOR_JOBS:-0}
SIM_MDIR=${SIM_MDIR:-$DEFAULT_SIM_MDIR}
SIM_BIN=${SIM_BIN:-$SIM_MDIR/$SIM_BIN_NAME}

build_sw() {
    echo "[sw] building dual-hart AMOADD workload..."
    "$CC" \
      -march=rv64ia_zicsr \
      -mabi=lp64 \
      -mcmodel=medany \
      -mno-relax \
      -ffreestanding \
      -fno-pic \
      -fno-builtin \
      -fno-stack-protector \
      -nostdlib \
      -nostartfiles \
      -O2 \
      -Wall \
      -Wextra \
      -I"$ROOT/software" \
      -Wl,-T,"$ROOT/software/dram_80000000.ld" \
      -Wl,--build-id=none \
      -o "$ROOT/software/noc_opensbi_coherent_amoadd.elf" \
      "$ROOT/software/start_hart.s" \
      "$ROOT/software/fw_m_trap_entry.S" \
      "$ROOT/software/fw_enter_smode.S" \
      "$ROOT/software/noc_opensbi_coherent_amoadd.c"

    "$OBJCOPY" -O binary \
      "$ROOT/software/noc_opensbi_coherent_amoadd.elf" \
      "$ROOT/software/noc_opensbi_coherent_amoadd.bin"
    hexdump -v -e '1/1 "%02x\n"' \
      "$ROOT/software/noc_opensbi_coherent_amoadd.bin" \
      > "$ROOT/software/noc_opensbi_coherent_amoadd.hex"
}

build_sim() {
    mkdir -p "$SIM_MDIR"
    echo "[sim] building Verilator model in $SIM_MDIR ..."
    "$VERILATOR_BIN" --cc --exe --build --timing \
      -CFLAGS -O3 \
      -CFLAGS -DNDEBUG \
      -j "$VERILATOR_JOBS" \
      --top-module "$TOP" \
      -Wno-fatal \
      -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-BLKSEQ -Wno-SYNCASYNCNET \
      -DRV64_ENABLE_EXTERNAL_IRQ \
      -I"$ROOT" \
      --Mdir "$SIM_MDIR" \
      "$ROOT/rtl/core/riscv32i_pkg.sv" \
      "$ROOT/rtl/core/register_file.sv" \
      "$ROOT/rtl/core/basic_btb.sv" \
      "$ROOT/rtl/core/btb.sv" \
      "$ROOT/rtl/core/gshare_predictor.sv" \
      "$ROOT/rtl/core/gshare.sv" \
      "$ROOT/rtl/core/if_stage.sv" \
      "$ROOT/rtl/core/id_stage.sv" \
      "$ROOT/rtl/core/div_newton_raphson.sv" \
      "$ROOT/rtl/core/ex_stage.sv" \
      "$ROOT/rtl/core/mem_stage.sv" \
      "$ROOT/rtl/core/wb_stage.sv" \
      "$ROOT/rtl/core/if_id_regs.sv" \
      "$ROOT/rtl/core/id_ex_regs.sv" \
      "$ROOT/rtl/core/ex_mem_regs.sv" \
      "$ROOT/rtl/core/mem_wb_regs.sv" \
      "$ROOT/rtl/core/hazard_detection_unit.sv" \
      "$ROOT/rtl/core/forwarding_unit.sv" \
      "$ROOT/rtl/core/riscv32i_cpu.sv" \
      "$ROOT/rtl/noc/noc_pkg.sv" \
      "$ROOT/rtl/noc/simple_mesh_noc.sv" \
      "$ROOT/rtl/noc/security_subsystem_programmable.sv" \
      "$ROOT/rtl/core/shared_scratchpad_mmio_dualport.sv" \
      "$ROOT/rtl/core/mailbox_noc.sv" \
      "$ROOT/rtl/core/uart_console_mmio.sv" \
      "$ROOT/rtl/core/host_status_mmio.sv" \
      "$ROOT/rtl/core/plic_simple.sv" \
      "$ROOT/rtl/core/timer.sv" \
      "$ROOT/rtl/core/mmio_noc_subsystem.sv" \
      "$ROOT/rtl/core/riscv64i_pkg.sv" \
      "$ROOT/rtl/core/csr_unit.sv" \
      "$ROOT/rtl/core/tlb_rv64.sv" \
      "$ROOT/rtl/core/ptw_rv64.sv" \
      "$ROOT/rtl/core/decoder_rv64.sv" \
      "$ROOT/rtl/core/dual_alu_rv64.sv" \
      "$ROOT/rtl/core/issue_logic.sv" \
      "$ROOT/rtl/core/register_file_rv64.sv" \
      "$ROOT/rtl/core/lsu_rv64.sv" \
      "$ROOT/rtl/cache/icache_prefetch.sv" \
      "$ROOT/rtl/cache/dcache_perf.sv" \
      "$ROOT/rtl/cache/l2cache.sv" \
      "$ROOT/rtl/cache/shared_l3_cache_dualport_broadcast.sv" \
      "$ROOT/rtl/core/rv64_superscalar_6stage.sv" \
      "$ROOT/rtl/core/rv64_superscalar_6stage_cached_perf.sv" \
      "$ROOT/testbench/axi_memory_latency.sv" \
      "$ROOT/testbench/axi_shared_mem_dualport.sv" \
      "$ROOT/rtl/integration/l2_cpu_noc_mailbox_node.sv" \
      "$ROOT/sim/tb_l2_cpu_noc_opensbi_coherent_amoadd.sv" \
      "$ROOT/sim/verilator_main_tb_l2_cpu_noc_opensbi_coherent_amoadd.cpp"
}

run_sim() {
    echo "[sim] running dual-hart AMOADD workload..."
    "$SIM_BIN"
}

case "$MODE" in
  auto)
    [[ -f "$ROOT/software/noc_opensbi_coherent_amoadd.hex" ]] || build_sw
    [[ -x "$SIM_BIN" ]] || build_sim
    run_sim
    ;;
  all)
    build_sw
    build_sim
    run_sim
    ;;
  build-sw)
    build_sw
    ;;
  build-sim)
    build_sim
    ;;
  run)
    run_sim
    ;;
  *)
    echo "usage: $0 [auto|all|build-sw|build-sim|run]" >&2
    exit 2
    ;;
esac
