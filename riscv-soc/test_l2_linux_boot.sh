#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
TOP=tb_l2_linux_boot
SIM_BIN_NAME=Vtb_l2_linux_boot
DEFAULT_SIM_MDIR="$ROOT/obj_dir"

BOOT_BIN="$ROOT/software/linux_boot_image.bin"
BOOT_HEX="$ROOT/software/linux_boot_image.hex"
FW_BIN="$ROOT/software/linux_handoff_fw.bin"
INIT_ELF="$ROOT/software/linux_init.elf"
KERNEL_IMAGE="$ROOT/third_party/linux_boot/build/linux-boot/arch/riscv/boot/Image"

MODE=${1:-auto}
VERILATOR_BIN=${VERILATOR_BIN:-verilator}
VERILATOR_JOBS=${VERILATOR_JOBS:-0}
VERILATOR_EXTRA_FLAGS=${VERILATOR_EXTRA_FLAGS:-}
SIM_MDIR=${SIM_MDIR:-$DEFAULT_SIM_MDIR}
SIM_BIN=${SIM_BIN:-$SIM_MDIR/$SIM_BIN_NAME}
SIM_ARGS=${SIM_ARGS:-}

LOG_ROOT=${LOG_ROOT:-$ROOT/out/linux_boot}
ARTIFACT_ROOT=${ARTIFACT_ROOT:-$LOG_ROOT/artifacts}
KNOWN_GOOD_DIR=${KNOWN_GOOD_DIR:-$LOG_ROOT/known_good}
RUN_STAMP=${RUN_STAMP:-$(date +%Y%m%d_%H%M%S)}
LOG_FILE=${LOG_FILE:-$LOG_ROOT/linux_boot_${RUN_STAMP}.log}
META_FILE=${META_FILE:-$LOG_ROOT/linux_boot_${RUN_STAMP}.meta}
LATEST_LOG=${LATEST_LOG:-$LOG_ROOT/latest.log}
LATEST_META=${LATEST_META:-$LOG_ROOT/latest.meta}
LAST_PASS_LOG=${LAST_PASS_LOG:-$LOG_ROOT/last_pass.log}
LAST_PASS_META=${LAST_PASS_META:-$LOG_ROOT/last_pass.meta}
RUN_REASON=${RUN_REASON:-run}

CLEAN_SIM_BUILD=${CLEAN_SIM_BUILD:-0}
ARCHIVE_BEFORE_REBUILD=${ARCHIVE_BEFORE_REBUILD:-1}
SNAPSHOT_ON_PASS=${SNAPSHOT_ON_PASS:-1}

pre_rebuild_snapshot_done=0

usage() {
    cat <<EOF
Usage: $0 [auto|all|build-linux|build-sim|run|freeze-current|restore-known-good|pass-known-good]

Modes:
  auto               Safe default. Reuse current image/sim if present; build only missing pieces.
  all                Rebuild Linux image + simulator, then run.
  build-linux        Only rebuild Linux boot image.
  build-sim          Only rebuild simulator.
  run                Only run the existing simulator/image.
  freeze-current     Snapshot current image/simulator into out/linux_boot/known_good.
  restore-known-good Restore the last frozen/passing image/simulator back into workspace.
  pass-known-good    One click: restore known-good artifacts, then directly run PASS regression.

Important defaults:
  * simulator build dir defaults to ./obj_dir (closer to the known-good flow)
  * CLEAN_SIM_BUILD defaults to 0, to avoid clobbering a previously good build
  * running always happens from repo root, so software/linux_boot_image.hex resolves stably
  * before rebuild, existing artifacts are snapshotted under out/linux_boot/artifacts/

Environment overrides:
  VERILATOR_BIN=...        Verilator executable (default: verilator)
  VERILATOR_JOBS=N         Verilator --build parallelism (default: 0)
  VERILATOR_EXTRA_FLAGS='...' Extra Verilator compile flags, e.g. -DLINUXBOOT_DEBUG
  SIM_MDIR=...             Verilator build dir (default: ./obj_dir)
  SIM_BIN=...              Simulation executable path
  SIM_ARGS='...'           Extra simulator args / plusargs
  LOG_ROOT=...             Log/artifact root (default: ./out/linux_boot)
  LOG_FILE=...             Simulation log file
  META_FILE=...            Run metadata file
  CLEAN_SIM_BUILD=0|1      Remove old simulator build dir before rebuild (default: 0)
  ARCHIVE_BEFORE_REBUILD=0|1  Snapshot existing artifacts before rebuild (default: 1)
  SNAPSHOT_ON_PASS=0|1     Snapshot current image/sim when PASS is observed (default: 1)

Examples:
  $0
  $0 run
  CLEAN_SIM_BUILD=1 $0 all
  $0 freeze-current
  $0 restore-known-good
  $0 pass-known-good
EOF
}

require_tool() {
    local tool="$1"
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: required tool not found: $tool" >&2
        exit 127
    fi
}

mkdir_parent() {
    mkdir -p "$(dirname "$1")"
}

copy_if_exists() {
    local src="$1"
    local dst="$2"
    if [[ -e "$src" ]]; then
        mkdir_parent "$dst"
        cp -f "$src" "$dst"
    fi
}

hash_file() {
    local file="$1"
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$file"
    else
        cksum "$file"
    fi
}

write_manifest() {
    local manifest="$1"
    local reason="$2"
    {
        echo "reason=$reason"
        echo "timestamp=$(date '+%Y-%m-%d %H:%M:%S %z')"
        echo "mode=$MODE"
        echo "root=$ROOT"
        echo "sim_mdir=$SIM_MDIR"
        echo "sim_bin=$SIM_BIN"
        echo "sim_args=$SIM_ARGS"
        echo "verilator_extra_flags=$VERILATOR_EXTRA_FLAGS"
        echo "boot_bin=$BOOT_BIN"
        echo "boot_hex=$BOOT_HEX"
        echo "clean_sim_build=$CLEAN_SIM_BUILD"
        echo "archive_before_rebuild=$ARCHIVE_BEFORE_REBUILD"
        echo "snapshot_on_pass=$SNAPSHOT_ON_PASS"
        echo
        for file in \
            "$BOOT_BIN" \
            "$BOOT_HEX" \
            "$FW_BIN" \
            "$INIT_ELF" \
            "$KERNEL_IMAGE" \
            "$SIM_BIN"; do
            if [[ -e "$file" ]]; then
                hash_file "$file"
            fi
        done
    } > "$manifest"
}

snapshot_current() {
    local dest="$1"
    local reason="$2"

    mkdir -p "$dest"
    copy_if_exists "$BOOT_BIN" "$dest/linux_boot_image.bin"
    copy_if_exists "$BOOT_HEX" "$dest/linux_boot_image.hex"
    copy_if_exists "$FW_BIN" "$dest/linux_handoff_fw.bin"
    copy_if_exists "$INIT_ELF" "$dest/linux_init.elf"
    copy_if_exists "$KERNEL_IMAGE" "$dest/Image"
    copy_if_exists "$SIM_BIN" "$dest/$SIM_BIN_NAME"
    copy_if_exists "$ROOT/test_l2_linux_boot.sh" "$dest/test_l2_linux_boot.sh"
    copy_if_exists "$ROOT/software/build_linux_boot.sh" "$dest/build_linux_boot.sh"
    write_manifest "$dest/MANIFEST.txt" "$reason"
}

snapshot_before_rebuild_once() {
    if [[ "$ARCHIVE_BEFORE_REBUILD" != "1" ]]; then
        return 0
    fi
    if [[ $pre_rebuild_snapshot_done -ne 0 ]]; then
        return 0
    fi
    if [[ -e "$BOOT_BIN" || -e "$BOOT_HEX" || -e "$SIM_BIN" ]]; then
        local dest="$ARTIFACT_ROOT/pre_rebuild_$RUN_STAMP"
        echo "[snapshot] saving current artifacts to $dest"
        snapshot_current "$dest" "pre-rebuild"
    fi
    pre_rebuild_snapshot_done=1
}

freeze_current() {
    if [[ ! -e "$BOOT_HEX" && ! -x "$SIM_BIN" ]]; then
        echo "ERROR: nothing to freeze; current boot image/simulator not found" >&2
        exit 1
    fi
    echo "[snapshot] freezing current artifacts into $KNOWN_GOOD_DIR"
    snapshot_current "$KNOWN_GOOD_DIR" "manual-freeze"
}

require_known_good() {
    local src="$KNOWN_GOOD_DIR"
    local missing=0

    for file in \
        "$src/linux_boot_image.bin" \
        "$src/linux_boot_image.hex" \
        "$src/linux_handoff_fw.bin" \
        "$src/linux_init.elf" \
        "$src/Image" \
        "$src/$SIM_BIN_NAME" \
        "$src/MANIFEST.txt"; do
        if [[ ! -e "$file" ]]; then
            echo "ERROR: known-good artifact missing: $file" >&2
            missing=1
        fi
    done

    if [[ $missing -ne 0 ]]; then
        echo "Hint: first run '$0 freeze-current' after a passing boot." >&2
        exit 1
    fi
}

restore_known_good() {
    local src="$KNOWN_GOOD_DIR"
    require_known_good

    echo "[snapshot] restoring known-good artifacts from $src"
    copy_if_exists "$src/linux_boot_image.bin" "$BOOT_BIN"
    copy_if_exists "$src/linux_boot_image.hex" "$BOOT_HEX"
    copy_if_exists "$src/linux_handoff_fw.bin" "$FW_BIN"
    copy_if_exists "$src/linux_init.elf" "$INIT_ELF"
    copy_if_exists "$src/Image" "$KERNEL_IMAGE"
    copy_if_exists "$src/$SIM_BIN_NAME" "$SIM_BIN"
}

build_linux() {
    snapshot_before_rebuild_once
    echo "[linux] building composite boot image..."
    (cd "$ROOT" && "$ROOT/software/build_linux_boot.sh")
}

build_sim() {
    local -a verilator_flags

    snapshot_before_rebuild_once
    (cd "$ROOT" && "$ROOT/software/build_security_subsystem_cpu.sh")

    verilator_flags=(
        --timing
        --cc
        --exe
        --build
        -j "$VERILATOR_JOBS"
        --top-module "$TOP"
        -Wno-fatal
        -DRV64_ENABLE_EXTERNAL_IRQ
        -I"$ROOT"
        --Mdir "$SIM_MDIR"
    )

    if [[ -n "$VERILATOR_EXTRA_FLAGS" ]]; then
        # shellcheck disable=SC2206
        verilator_flags+=( $VERILATOR_EXTRA_FLAGS )
    fi

    if [[ "$CLEAN_SIM_BUILD" == "1" ]]; then
        rm -rf "$SIM_MDIR"
    fi
    mkdir -p "$SIM_MDIR"

    echo "[sim] building Verilator model in $SIM_MDIR ..."
    (cd "$ROOT" && "$VERILATOR_BIN" "${verilator_flags[@]}" \
      "$ROOT/rtl/noc/noc_pkg.sv" \
      "$ROOT/rtl/gpu/gpu_pkg.sv" \
      "$ROOT/rtl/gpu/gpu_barrier.sv" \
      "$ROOT/rtl/gpu/gpu_cache.sv" \
      "$ROOT/rtl/gpu/gpu_core.sv" \
      "$ROOT/rtl/gpu/gpu_noc_adapter.sv" \
      "$ROOT/rtl/gpu/gpu_regfile.sv" \
      "$ROOT/rtl/gpu/gpu_shared_mem.sv" \
      "$ROOT/rtl/gpu/gpu_top.sv" \
      "$ROOT/rtl/gpu/gpu_mmio.sv" \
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
      "$ROOT/rtl/core/rv64_superscalar_6stage.sv" \
      "$ROOT/rtl/core/rv64_superscalar_6stage_cached_perf.sv" \
      "$ROOT/testbench/axi_memory_latency.sv" \
      "$ROOT/rtl/integration/l2_cpu_noc_mailbox_node.sv" \
      "$ROOT/sim/tb_l2_linux_boot.sv" \
      "$ROOT/sim/verilator_main_tb_l2_linux_boot.cpp")
}

update_latest_links() {
    mkdir -p "$LOG_ROOT"
    cp -f "$LOG_FILE" "$LATEST_LOG"
    cp -f "$META_FILE" "$LATEST_META"
}

run_sim() {
    local sim_rc

    mkdir -p "$LOG_ROOT" "$ARTIFACT_ROOT"
    write_manifest "$META_FILE" "$RUN_REASON"

    echo "[sim] running Linux boot regression..."
    echo "[sim] log:  $LOG_FILE"
    echo "[sim] meta: $META_FILE"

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

    update_latest_links

    if [[ $sim_rc -ne 0 ]]; then
        echo "ERROR: simulator exited with code $sim_rc" >&2
        exit "$sim_rc"
    fi

    if grep -q "PASS: Linux boot reached init userspace banner, security driver demo, and GPU demo" "$LOG_FILE"; then
        echo "[ok] Linux boot regression passed"
        cp -f "$LOG_FILE" "$LAST_PASS_LOG"
        cp -f "$META_FILE" "$LAST_PASS_META"
        if [[ "$SNAPSHOT_ON_PASS" == "1" ]]; then
            local pass_dir="$ARTIFACT_ROOT/pass_$RUN_STAMP"
            echo "[snapshot] PASS detected, archiving to $pass_dir and $KNOWN_GOOD_DIR"
            snapshot_current "$pass_dir" "pass"
            snapshot_current "$KNOWN_GOOD_DIR" "pass-known-good"
            cp -f "$LOG_FILE" "$pass_dir/run.log"
            cp -f "$META_FILE" "$pass_dir/run.meta"
        fi
        return 0
    fi

    echo "ERROR: PASS banner not found in log" >&2
    tail -n 80 "$LOG_FILE" >&2 || true
    exit 1
}

main() {
    local build_linux_flag=0
    local build_sim_flag=0
    local run_sim_flag=0
    local restore_known_good_flag=0

    case "$MODE" in
        -h|--help|help)
            usage
            exit 0
            ;;
        auto)
            RUN_REASON=auto
            run_sim_flag=1
            if [[ ! -f "$BOOT_HEX" || ! -f "$BOOT_BIN" ]]; then
                build_linux_flag=1
            fi
            if [[ ! -x "$SIM_BIN" ]]; then
                build_sim_flag=1
            fi
            ;;
        all)
            RUN_REASON=all
            build_linux_flag=1
            build_sim_flag=1
            run_sim_flag=1
            ;;
        build-linux)
            RUN_REASON=build-linux
            build_linux_flag=1
            ;;
        build-sim)
            RUN_REASON=build-sim
            build_sim_flag=1
            ;;
        run)
            RUN_REASON=run
            run_sim_flag=1
            ;;
        freeze-current)
            freeze_current
            exit 0
            ;;
        restore-known-good)
            restore_known_good
            exit 0
            ;;
        pass-known-good)
            RUN_REASON=run-known-good
            restore_known_good_flag=1
            run_sim_flag=1
            ARCHIVE_BEFORE_REBUILD=0
            SNAPSHOT_ON_PASS=0
            ;;
        *)
            echo "ERROR: unknown mode: $MODE" >&2
            usage >&2
            exit 2
            ;;
    esac

    if [[ $build_linux_flag -eq 1 ]]; then
        require_tool python3
    fi

    if [[ $build_sim_flag -eq 1 ]]; then
        require_tool "$VERILATOR_BIN"
    fi

    if [[ $build_linux_flag -eq 1 ]]; then
        build_linux
    fi

    if [[ $build_sim_flag -eq 1 ]]; then
        build_sim
    fi

    if [[ $restore_known_good_flag -eq 1 ]]; then
        restore_known_good
    fi

    if [[ $run_sim_flag -eq 1 ]]; then
        if [[ ! -f "$BOOT_HEX" || ! -f "$BOOT_BIN" ]]; then
            echo "ERROR: Linux boot image not found. Run '$0 build-linux' or '$0 all' first." >&2
            exit 1
        fi
        if [[ ! -x "$SIM_BIN" ]]; then
            echo "ERROR: simulator binary not found: $SIM_BIN" >&2
            echo "Hint: run '$0 build-sim' or '$0 all' first." >&2
            exit 1
        fi
        run_sim
    fi
}

main "$@"
