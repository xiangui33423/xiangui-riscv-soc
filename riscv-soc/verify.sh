#!/bin/bash
# RV64 CPU / platform verification entrypoint

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN_FULL=0

case "${1:-}" in
  "" )
    ;;
  --full|--platform)
    RUN_FULL=1
    ;;
  * )
    echo "Usage: $0 [--full|--platform]" >&2
    exit 1
    ;;
esac

echo "=== RV64 CPU Verification ==="

echo "Linting RV64 modules..."
(
  cd "$ROOT_DIR"
  verilator --lint-only rtl/core/register_file_rv64.sv
  verilator --lint-only rtl/core/dual_alu_rv64.sv
  verilator --lint-only rtl/core/mmu_rv64.sv rtl/core/tlb_rv64.sv rtl/core/ptw_rv64.sv
  verilator --lint-only rtl/core/csr_unit.sv
  verilator --lint-only rtl/core/timer.sv
  verilator --lint-only rtl/core/uart.sv
  verilator --lint-only rtl/cache/l2cache.sv
)

echo "✅ Lint verification passed"

if [[ "$RUN_FULL" -eq 1 ]]; then
  echo
  echo "Running full L2 platform regression..."
  bash "$ROOT_DIR/test_l2_platform_regression.sh"
fi
