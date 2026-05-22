#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${BUILD_DIR:-obj_dir_security}"
PYTHON3_BIN="${PYTHON3_BIN:-/usr/bin/python3}"

cd "$SCRIPT_DIR"

../software/build_security_subsystem_cpu.sh

verilator --cc --build --timing -Wall -Wno-fatal \
  -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-BLKSEQ -Wno-SYNCASYNCNET \
  --top-module tb_security_subsystem \
  -Mdir "$BUILD_DIR" \
  -MAKEFLAGS "PYTHON3=$PYTHON3_BIN" \
  ../rtl/core/riscv32i_pkg.sv \
  ../rtl/core/register_file.sv \
  ../rtl/core/basic_btb.sv \
  ../rtl/core/btb.sv \
  ../rtl/core/gshare_predictor.sv \
  ../rtl/core/gshare.sv \
  ../rtl/core/if_stage.sv \
  ../rtl/core/id_stage.sv \
  ../rtl/core/div_newton_raphson.sv \
  ../rtl/core/ex_stage.sv \
  ../rtl/core/mem_stage.sv \
  ../rtl/core/wb_stage.sv \
  ../rtl/core/if_id_regs.sv \
  ../rtl/core/id_ex_regs.sv \
  ../rtl/core/ex_mem_regs.sv \
  ../rtl/core/mem_wb_regs.sv \
  ../rtl/core/hazard_detection_unit.sv \
  ../rtl/core/forwarding_unit.sv \
  ../rtl/core/riscv32i_cpu.sv \
  ../rtl/noc/noc_pkg.sv \
  ../rtl/noc/security_subsystem_programmable.sv \
  tb_security_subsystem.sv \
  --exe verilator_main_tb_security_subsystem.cpp

"./$BUILD_DIR/Vtb_security_subsystem"
