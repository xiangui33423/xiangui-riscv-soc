#!/bin/bash
# Test script for CPU-GPU heterogeneous NoC system

set -u

echo "=== CPU-GPU Heterogeneous NoC Test Suite ==="

VERILATOR_BIN=${VERILATOR_BIN:-verilator}
PYTHON3_BIN=${PYTHON3_BIN:-$(command -v python3 || true)}
BUILD_ROOT=${BUILD_ROOT:-out/hetero_noc_tests}

if [ -z "$PYTHON3_BIN" ]; then
    echo "✗ python3 not found in PATH"
    exit 1
fi

mkdir -p "$BUILD_ROOT"

run_test() {
    local name="$1"
    local top="$2"
    local build_dir="$3"
    shift 3
    local binary="${build_dir}/V${top}"

    echo ""
    echo "[$name] Building ${top}..."

    if ! "$VERILATOR_BIN" \
        --binary \
        --timing \
        -Wno-fatal \
        -j 4 \
        -MAKEFLAGS "PYTHON3=${PYTHON3_BIN}" \
        --Mdir "$build_dir" \
        --top-module "$top" \
        "$@"; then
        echo "✗ ${top} failed to compile"
        return 1
    fi

    echo "[$name] Running ${top}..."
    if ! "$binary"; then
        echo "✗ ${top} execution failed"
        return 1
    fi

    echo "✓ ${top} passed"
    return 0
}

status=0

run_test "Test 1" tb_gpu_simple "$BUILD_ROOT/gpu" \
    rtl/gpu/gpu_pkg.sv \
    sim/tb_gpu_simple.sv || status=1

run_test "Test 2" tb_noc_simple "$BUILD_ROOT/noc" \
    rtl/noc/noc_pkg.sv \
    rtl/noc/simple_mesh_noc.sv \
    sim/tb_noc_simple.sv || status=1

echo ""
echo "=== Test Summary ==="
if [ "$status" -eq 0 ]; then
    echo "All basic component tests passed."
else
    echo "One or more tests failed."
fi
echo "For full system test, run: verilator --timing sim/tb_hetero_noc.sv"
exit "$status"
