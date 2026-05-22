#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
GMAKE=${GMAKE:-$ROOT/third_party/host_tools/make-4.4-install/bin/make}
CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}
READELF=${READELF:-riscv64-unknown-elf-readelf}
JOBS=${JOBS:-4}
KDIR=${KDIR:-$ROOT/third_party/linux_boot/src/linux-6.6.129}
OUT=${OUT:-$ROOT/third_party/linux_boot/build/linux-boot}
HOST_ELF_INCLUDE=${HOST_ELF_INCLUDE:-$ROOT/third_party/host_include}
HOSTCFLAGS_EXTRA=${HOSTCFLAGS_EXTRA:- -I$HOST_ELF_INCLUDE}
HOSTCFLAGS_FILE2ALIAS=${HOSTCFLAGS_FILE2ALIAS:- -D_UUID_T}
RISCV_NO_VDSO_FLAGS=${RISCV_NO_VDSO_FLAGS:- -DRISCV_NO_VDSO}

require_tool() {
    local tool="$1"
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: required tool not found: $tool" >&2
        exit 127
    fi
}

require_tool python3
require_tool "$GMAKE"
require_tool "$CC"
require_tool "$OBJCOPY"
require_tool "$READELF"

mkdir -p "$OUT"

python3 "$ROOT/software/gen_minimal_linux_dtb.py" --with-gpu
python3 "$ROOT/software/check_linux_dtb.py" "$ROOT/software/minimal_linux.dtb" --with-gpu

echo "[1/5] Building Linux handoff firmware..."
"$CC" \
  -march=rv64i_zicsr \
  -mabi=lp64 \
  -mcmodel=medany \
  -msmall-data-limit=0 \
  -mno-relax \
  -ffreestanding \
  -fno-pic \
  -fno-builtin \
  -fno-stack-protector \
  -nostdlib \
  -nostartfiles \
  -O2 \
  -Wall -Wextra \
  -I"$ROOT/software" \
  -Wl,-T,"$ROOT/software/linux_fw.ld" \
  -Wl,--build-id=none \
  -o "$ROOT/software/linux_handoff_fw.elf" \
  "$ROOT/software/linux_handoff_fw.S" \
  "$ROOT/software/fw_m_trap_entry.S" \
  "$ROOT/software/fw_emul_trap.c"
"$OBJCOPY" -O binary "$ROOT/software/linux_handoff_fw.elf" "$ROOT/software/linux_handoff_fw.bin"

echo "[2/5] Building tiny init userspace..."
"$CC" \
  -march=rv64ima_zicsr_zifencei \
  -mabi=lp64 \
  -mcmodel=medany \
  -mno-relax \
  -nostdlib \
  -nostartfiles \
  -static \
  -ffreestanding \
  -fno-pic \
  -fno-builtin \
  -fno-stack-protector \
  -O2 \
  -Wall -Wextra \
  -Wl,-e,_start \
  -Wl,-Ttext=0x10000 \
  -Wl,--build-id=none \
  -o "$ROOT/software/linux_init.elf" \
  "$ROOT/software/linux_user_start.S" \
  "$ROOT/software/linux_init.c"

cat > "$ROOT/software/linux_initramfs.txt" <<EOT
dir /dev 755 0 0
nod /dev/console 600 0 0 c 5 1
nod /dev/null 666 0 0 c 1 3
dir /proc 555 0 0
dir /sys 555 0 0
file /init $ROOT/software/linux_init.elf 755 0 0
EOT
"$READELF" -h "$ROOT/software/linux_init.elf" | sed -n '1,40p'

echo "[3/5] Configuring Linux kernel..."
"$GMAKE" -C "$KDIR" O="$OUT" ARCH=riscv CROSS_COMPILE=riscv64-unknown-elf- \
  HOSTCFLAGS="$HOSTCFLAGS_EXTRA" \
  HOSTCFLAGS_file2alias.o="$HOSTCFLAGS_FILE2ALIAS" \
  RISCV_NO_VDSO=1 \
  KCFLAGS="$RISCV_NO_VDSO_FLAGS" \
  defconfig
python3 "$ROOT/software/configure_linux_boot.py" "$OUT/.config" "$ROOT/software/linux_initramfs.txt"
"$GMAKE" -C "$KDIR" O="$OUT" ARCH=riscv CROSS_COMPILE=riscv64-unknown-elf- \
  HOSTCFLAGS="$HOSTCFLAGS_EXTRA" \
  HOSTCFLAGS_file2alias.o="$HOSTCFLAGS_FILE2ALIAS" \
  RISCV_NO_VDSO=1 \
  KCFLAGS="$RISCV_NO_VDSO_FLAGS" \
  olddefconfig

echo "[4/5] Building Linux Image..."
"$GMAKE" -C "$KDIR" O="$OUT" ARCH=riscv CROSS_COMPILE=riscv64-unknown-elf- \
  HOSTCFLAGS="$HOSTCFLAGS_EXTRA" \
  HOSTCFLAGS_file2alias.o="$HOSTCFLAGS_FILE2ALIAS" \
  RISCV_NO_VDSO=1 \
  KCFLAGS="$RISCV_NO_VDSO_FLAGS" \
  -j"$JOBS" Image

echo "[5/5] Building composite DRAM image..."
python3 "$ROOT/software/build_linux_boot_image.py" \
  --dram-base 0x80000000 \
  --component 0x80000000 "$ROOT/software/linux_handoff_fw.bin" \
  --component 0x80200000 "$OUT/arch/riscv/boot/Image" \
  --out-bin "$ROOT/software/linux_boot_image.bin" \
  --out-hex "$ROOT/software/linux_boot_image.hex"

ls -lh \
  "$ROOT/software/linux_handoff_fw.bin" \
  "$ROOT/software/linux_init.elf" \
  "$OUT/arch/riscv/boot/Image" \
  "$ROOT/software/linux_boot_image.bin"
