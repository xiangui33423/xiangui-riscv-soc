#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || "${1:-}" == "help" ]]; then
    cat <<EOF
Usage: $0

One click:
  restore known-good Linux boot artifacts
  run the frozen PASS regression

Equivalent to:
  $ROOT/test_l2_linux_boot.sh pass-known-good
EOF
    exit 0
fi

exec "$ROOT/test_l2_linux_boot.sh" pass-known-good
