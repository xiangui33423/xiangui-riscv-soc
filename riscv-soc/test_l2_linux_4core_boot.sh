#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
TOP=tb_l2_linux_4core_boot
SIM_BIN_NAME=Vtb_l2_linux_4core_boot
DEFAULT_SIM_MDIR="$ROOT/obj_dir_linux_4core"

BOOT_BIN="$ROOT/software/linux_smp_4core_boot_image.bin"
BOOT_HEX="$ROOT/software/linux_smp_4core_boot_image.hex"
FW_BIN="$ROOT/software/linux_smp_4core_handoff_fw.bin"
INIT_ELF="$ROOT/software/linux_smp_4core_init.elf"
KERNEL_IMAGE="$ROOT/third_party/linux_boot/build/linux-smp-boot_4core/arch/riscv/boot/Image"

MODE=${1:-auto}
VERILATOR_BIN=${VERILATOR_BIN:-verilator}
VERILATOR_JOBS=${VERILATOR_JOBS:-0}
VERILATOR_EXTRA_FLAGS=${VERILATOR_EXTRA_FLAGS:-}
SIM_MDIR=${SIM_MDIR:-$DEFAULT_SIM_MDIR}
SIM_BIN=${SIM_BIN:-$SIM_MDIR/$SIM_BIN_NAME}
SIM_ARGS=${SIM_ARGS:-}

LOG_ROOT=${LOG_ROOT:-$ROOT/out/linux_4core_boot}
RUN_STAMP=${RUN_STAMP:-$(date +%Y%m%d_%H%M%S)}
LOG_FILE=${LOG_FILE:-$LOG_ROOT/linux_4core_boot_${RUN_STAMP}.log}
LATEST_LOG=${LATEST_LOG:-$LOG_ROOT/latest.log}

usage() {
    cat <<EOF2
Usage: $0 [auto|all|build-linux|build-sim|run]
EOF2
}

require_tool() {
    local tool="$1"
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: required tool not found: $tool" >&2
        exit 127
    fi
}

build_linux() {
    echo "[linux] building Linux 4-core SMP boot image..."
    (cd "$ROOT" && DRAM_SIZE_MB=${DRAM_SIZE_MB:-64} HARTS=4 BUILD_TAG=4core WITH_GPU=0 "$ROOT/software/build_linux_smp_boot.sh")
}

build_sim() {
    local sim_dram_size_mb=${SIM_DRAM_SIZE_MB:-${DRAM_SIZE_MB:-64}}
    local sim_mem_bytes=$((sim_dram_size_mb * 1024 * 1024))
    # Keep CLINT mtime step aligned with the core's CSR time counter.
    # Larger synthetic steps make timer interrupts arrive much faster than
    # Linux expects and can starve forward progress during SMP bring-up.
    local sim_timer_mtime_step=${SIM_TIMER_MTIME_STEP:-1}
    local sim_progress_interval=${SIM_PROGRESS_INTERVAL:-5000000}
    local -a verilator_flags
    verilator_flags=(
        --cc
        --exe
        --build
        --noassert
        --x-assign fast
        --x-initial fast
        -CFLAGS -O3
        -CFLAGS -DNDEBUG
        -j "$VERILATOR_JOBS"
        --top-module "$TOP"
        -Wno-fatal
        -DRV64_ENABLE_EXTERNAL_IRQ
        -I"$ROOT"
        --Mdir "$SIM_MDIR"
        -GMEM_BYTES="$sim_mem_bytes"
        -GTIMER_MTIME_STEP="$sim_timer_mtime_step"
        -GPROGRESS_INTERVAL="$sim_progress_interval"
    )

    if [[ -n "$VERILATOR_EXTRA_FLAGS" ]]; then
        # shellcheck disable=SC2206
        verilator_flags+=( $VERILATOR_EXTRA_FLAGS )
    fi

    mkdir -p "$SIM_MDIR"

    echo "[sim] building Verilator model in $SIM_MDIR ..."
    (cd "$ROOT" && "$VERILATOR_BIN" "${verilator_flags[@]}" \
      "$ROOT/rtl/noc/noc_pkg.sv" \
      "$ROOT/rtl/noc/simple_mesh_noc.sv" \
      "$ROOT/rtl/core/shared_scratchpad_mmio_nport.sv" \
      "$ROOT/rtl/core/mailbox_noc.sv" \
      "$ROOT/rtl/core/uart_console_mmio.sv" \
      "$ROOT/rtl/core/host_status_mmio.sv" \
      "$ROOT/rtl/core/plic_simple.sv" \
      "$ROOT/rtl/core/timer.sv" \
      "$ROOT/rtl/core/mmio_noc_subsystem.sv" \
      "$ROOT/rtl/core/riscv32i_pkg.sv" \
      "$ROOT/rtl/core/register_file.sv" \
      "$ROOT/rtl/core/basic_btb.sv" \
      "$ROOT/rtl/core/btb.sv" \
      "$ROOT/rtl/core/gshare_predictor.sv" \
      "$ROOT/rtl/core/gshare.sv" \
      "$ROOT/rtl/core/if_stage.sv" \
      "$ROOT/rtl/core/id_stage.sv" \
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
      "$ROOT/rtl/cache/shared_l3_cache_nport_broadcast.sv" \
      "$ROOT/rtl/core/rv64_superscalar_6stage.sv" \
      "$ROOT/rtl/core/rv64_superscalar_6stage_cached_perf.sv" \
      "$ROOT/testbench/axi_memory_latency.sv" \
      "$ROOT/testbench/axi_shared_mem_dualport.sv" \
      "$ROOT/rtl/integration/l2_cpu_noc_mailbox_node.sv" \
      "$ROOT/sim/tb_l2_linux_4core_boot.sv" \
      "$ROOT/sim/verilator_main_tb_l2_linux_4core_boot.cpp")
}

run_sim() {
    mkdir -p "$LOG_ROOT"
    echo "[sim] running Linux 4-core SMP boot regression..."
    echo "[sim] log: $LOG_FILE"
    set +e
    (
        cd "$ROOT"
        if [[ -n "$SIM_ARGS" ]]; then
            # shellcheck disable=SC2086
            "$SIM_BIN" $SIM_ARGS
        else
            "$SIM_BIN"
        fi
    ) 2>&1 | tee "$LOG_FILE"
    sim_rc=${PIPESTATUS[0]}
    set -e
    cp -f "$LOG_FILE" "$LATEST_LOG"

    if [[ $sim_rc -ne 0 ]]; then
        echo "ERROR: simulator exited with code $sim_rc" >&2
        exit "$sim_rc"
    fi

    if grep -qE "PASS: Linux 4-core (SMP startup reached secondary bring-up banner|startup reached all-hart S-mode handoff|SMP reached userland)" "$LOG_FILE"; then
        echo "[ok] Linux 4-core SMP startup regression passed"
        return 0
    fi

    echo "ERROR: PASS banner not found in log" >&2
    tail -n 120 "$LOG_FILE" >&2 || true
    exit 1
}

main() {
    local build_linux_flag=0
    local build_sim_flag=0
    local run_sim_flag=0

    case "$MODE" in
        -h|--help|help)
            usage
            exit 0
            ;;
        auto)
            build_linux_flag=0
            build_sim_flag=0
            run_sim_flag=1
            [[ -f "$BOOT_HEX" && -f "$BOOT_BIN" && -f "$FW_BIN" && -f "$INIT_ELF" && -f "$KERNEL_IMAGE" ]] || build_linux_flag=1
            [[ -x "$SIM_BIN" ]] || build_sim_flag=1
            ;;
        all)
            build_linux_flag=1
            build_sim_flag=1
            run_sim_flag=1
            ;;
        build-linux)
            build_linux_flag=1
            ;;
        build-sim)
            build_sim_flag=1
            ;;
        run)
            run_sim_flag=1
            ;;
        *)
            echo "ERROR: unknown mode: $MODE" >&2
            usage >&2
            exit 2
            ;;
    esac

    [[ $build_linux_flag -eq 0 ]] || require_tool python3
    [[ $build_sim_flag -eq 0 ]] || require_tool "$VERILATOR_BIN"

    [[ $build_linux_flag -eq 0 ]] || build_linux
    [[ $build_sim_flag -eq 0 ]] || build_sim

    if [[ $run_sim_flag -eq 1 ]]; then
        [[ -f "$BOOT_HEX" && -f "$BOOT_BIN" ]] || { echo "ERROR: Linux 4-core boot image not found" >&2; exit 1; }
        [[ -x "$SIM_BIN" ]] || { echo "ERROR: simulator binary not found: $SIM_BIN" >&2; exit 1; }
        run_sim
    fi
}

main "$@"
