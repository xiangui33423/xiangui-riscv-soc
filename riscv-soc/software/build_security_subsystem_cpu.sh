#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}

"$CC" \
  -march=rv32i_zicsr \
  -mabi=ilp32 \
  -nostdlib \
  -nostartfiles \
  -ffreestanding \
  -fno-builtin \
  -fno-pic \
  -fno-stack-protector \
  -Wl,-T,"$ROOT/software/security_subsystem_cpu.ld" \
  -Wl,--build-id=none \
  -o "$ROOT/software/security_subsystem_cpu.elf" \
  "$ROOT/software/security_subsystem_cpu.S"

"$OBJCOPY" -O binary \
  "$ROOT/software/security_subsystem_cpu.elf" \
  "$ROOT/software/security_subsystem_cpu.bin"

ROOT_PATH="$ROOT" python3 - <<'PY'
import os
from pathlib import Path
root = Path(os.environ["ROOT_PATH"])
data = (root / "software" / "security_subsystem_cpu.bin").read_bytes()
out = root / "software" / "security_subsystem_cpu.mem"
words = []
for i in range(0, len(data), 4):
    chunk = data[i:i+4]
    chunk = chunk + b"\x00" * (4 - len(chunk))
    words.append(f"{int.from_bytes(chunk, 'little'):08x}")
out.write_text("\n".join(words) + "\n")
PY
