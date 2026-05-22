#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
SIM_DIR=${SIM_DIR:-/tmp/gpu_coh_vlt}
SIM_BIN="$SIM_DIR/Vtb_gpu_coherent"
VERILATOR_BIN=${VERILATOR_BIN:-verilator}
PYTHON_BIN=${PYTHON_BIN:-/usr/bin/python3}
MAIN_CPP=${MAIN_CPP:-/tmp/verilator_main_tb_gpu_coherent.cpp}

cat > "$MAIN_CPP" <<'EOF'
#include "Vtb_gpu_coherent.h"
#include "verilated.h"
#include "verilated_timing.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto* contextp = new VerilatedContext;
    contextp->commandArgs(argc, argv);
    auto* top = new Vtb_gpu_coherent{contextp};
    while (!contextp->gotFinish()) {
        top->eval();
        contextp->timeInc(1);
    }
    top->final();
    delete top;
    delete contextp;
    return 0;
}
EOF

rm -rf "$SIM_DIR"

PYTHON3="$PYTHON_BIN" "$VERILATOR_BIN" --cc --timing -Wall -Wno-fatal \
  --top-module tb_gpu_coherent \
  -Mdir "$SIM_DIR" \
  "$ROOT/rtl/noc/noc_pkg.sv" \
  "$ROOT/rtl/gpu/gpu_pkg.sv" \
  "$ROOT/rtl/gpu/gpu_shared_mem.sv" \
  "$ROOT/rtl/gpu/gpu_barrier.sv" \
  "$ROOT/rtl/gpu/gpu_regfile.sv" \
  "$ROOT/rtl/gpu/gpu_core.sv" \
  "$ROOT/rtl/gpu/gpu_noc_adapter.sv" \
  "$ROOT/rtl/gpu/gpu_top.sv" \
  "$ROOT/sim/tb_gpu_coherent.sv" \
  --exe "$MAIN_CPP"

cd "$SIM_DIR"
"$PYTHON_BIN" /usr/local/share/verilator/bin/verilator_includer \
  -DVL_INCLUDE_OPT=include \
  Vtb_gpu_coherent.cpp \
  Vtb_gpu_coherent___024root__DepSet_hf12b2222__0.cpp \
  Vtb_gpu_coherent___024root__DepSet_habee978e__0.cpp \
  Vtb_gpu_coherent___024root__Slow.cpp \
  Vtb_gpu_coherent___024root__DepSet_hf12b2222__0__Slow.cpp \
  Vtb_gpu_coherent___024root__DepSet_habee978e__0__Slow.cpp \
  Vtb_gpu_coherent__Syms.cpp > Vtb_gpu_coherent__ALL.cpp

make -f Vtb_gpu_coherent.mk -j 1 PYTHON3="$PYTHON_BIN"
"$SIM_BIN"
