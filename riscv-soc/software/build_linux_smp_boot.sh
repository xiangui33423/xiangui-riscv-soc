#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
GMAKE=${GMAKE:-$ROOT/third_party/host_tools/make-4.4-install/bin/make}
CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}
READELF=${READELF:-riscv64-unknown-elf-readelf}
JOBS=${JOBS:-4}
KDIR=${KDIR:-$ROOT/third_party/linux_boot/src/linux-6.6.129}
HARTS=${HARTS:-2}
BUILD_TAG=${BUILD_TAG:-}
if [[ -z "${BOOTARGS:-}" ]]; then
    if (( HARTS >= 16 )); then
        BOOTARGS='console=hvc0 rdinit=/init quiet loglevel=0'
    else
        BOOTARGS='console=hvc0 earlycon=sbi rdinit=/init'
    fi
fi
WITH_GPU=${WITH_GPU:-1}
HOST_ELF_INCLUDE=${HOST_ELF_INCLUDE:-$ROOT/third_party/host_include}
HOSTCFLAGS_EXTRA=${HOSTCFLAGS_EXTRA:- -I$HOST_ELF_INCLUDE}
HOSTCFLAGS_FILE2ALIAS=${HOSTCFLAGS_FILE2ALIAS:- -D_UUID_T}
RISCV_NO_VDSO_FLAGS=${RISCV_NO_VDSO_FLAGS:- -DRISCV_NO_VDSO}

if ! [[ "$HARTS" =~ ^[0-9]+$ ]] || (( HARTS < 1 || HARTS > 16 )); then
    echo "ERROR: HARTS must be an integer in [1,16], got '$HARTS'" >&2
    exit 2
fi

if [[ -z "${DRAM_SIZE_MB:-}" ]]; then
    if (( HARTS >= 16 )); then
        DRAM_SIZE_MB=32
    else
        DRAM_SIZE_MB=64
    fi
fi

if ! [[ "$DRAM_SIZE_MB" =~ ^[0-9]+$ ]] || (( DRAM_SIZE_MB < 16 )); then
    echo "ERROR: DRAM_SIZE_MB must be an integer >= 16, got '$DRAM_SIZE_MB'" >&2
    exit 2
fi

DRAM_SIZE_BYTES=$((DRAM_SIZE_MB * 1024 * 1024))

if [[ -n "$BUILD_TAG" && "$BUILD_TAG" != _* ]]; then
    BUILD_TAG="_${BUILD_TAG}"
fi

if [[ -z "${OUT:-}" ]]; then
    if [[ "$HARTS" == "2" && -z "$BUILD_TAG" ]]; then
        OUT="$ROOT/third_party/linux_boot/build/linux-smp-boot"
    else
        OUT="$ROOT/third_party/linux_boot/build/linux-smp-boot${BUILD_TAG:-_h$HARTS}"
    fi
fi

DTB_STAGE=${DTB_STAGE:-$ROOT/software/minimal_linux_smp.dtb}
if [[ -z "${DTB_SNAPSHOT:-}" ]]; then
    if [[ "$HARTS" == "2" && -z "$BUILD_TAG" ]]; then
        DTB_SNAPSHOT="$DTB_STAGE"
    else
        DTB_SNAPSHOT="$ROOT/software/minimal_linux_smp${BUILD_TAG:-_h$HARTS}.dtb"
    fi
fi
FW_ELF=${FW_ELF:-$ROOT/software/linux_smp${BUILD_TAG}_handoff_fw.elf}
FW_BIN=${FW_BIN:-$ROOT/software/linux_smp${BUILD_TAG}_handoff_fw.bin}
INIT_ELF=${INIT_ELF:-$ROOT/software/linux_smp${BUILD_TAG}_init.elf}
INITRAMFS_SPEC=${INITRAMFS_SPEC:-$ROOT/software/linux_smp${BUILD_TAG}_initramfs.txt}
BOOT_BIN=${BOOT_BIN:-$ROOT/software/linux_smp${BUILD_TAG}_boot_image.bin}
BOOT_HEX=${BOOT_HEX:-$ROOT/software/linux_smp${BUILD_TAG}_boot_image.hex}

require_tool() {
    local tool="$1"
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: required tool not found: $tool" >&2
        exit 127
    fi
}

tune_linux_startup_config() {
    local cfg_tool="$KDIR/scripts/config"
    [[ -x "$cfg_tool" ]] || return 0

    local -a cfg_args=(
      --file "$OUT/.config"
      -e EMBEDDED
      -e EXPERT
      -e HZ_100
      -e HZ_PERIODIC
      -e FLATMEM
      --set-val HZ 100
      --set-val BASE_SMALL 1
      -d BASE_FULL
      -d HZ_250
      -d HIGH_RES_TIMERS
      -d NO_HZ_IDLE
      -d HOTPLUG_CPU
      -d CPU_IDLE
      -d CPU_IDLE_GOV_MENU
      -d CPU_IDLE_MULTIPLE_DRIVERS
      -d RISCV_SBI_CPUIDLE
      -d IKCONFIG
      -d IKCONFIG_PROC
      -d KALLSYMS
      -d KALLSYMS_BASE_RELATIVE
      -d PRINTK_TIME
      -d DEBUG_KERNEL
      -d DEBUG_FS
      -d DEBUG_FS_ALLOW_ALL
      -d RSEQ
      -d STACKTRACE
      -d STACKPROTECTOR
      -d STACKPROTECTOR_STRONG
      -d STACKPROTECTOR_PER_TASK
      -d SLUB_DEBUG
      -d SLUB_CPU_PARTIAL
      -d SLAB_MERGE_DEFAULT
      -d HUGETLBFS
      -d HUGETLB_PAGE
      -d HUGETLB_PAGE_OPTIMIZE_VMEMMAP
      -d SPARSEMEM
      -d SPARSEMEM_MANUAL
      -d SPARSEMEM_EXTREME
      -d SPARSEMEM_VMEMMAP
      -d IOMMU_SUPPORT
      -d IOMMU_API
      -d PM
      -d PM_SLEEP
      -d CPU_PM
      -d PM_CLK
      -d PM_GENERIC_DOMAINS
      -d PM_GENERIC_DOMAINS_OF
      -d PM_GENERIC_DOMAINS_SLEEP
      -d SUSPEND
      -d SOC_BUS
      -d USER_NS
      -d SYSVIPC
      -d SYSVIPC_SYSCTL
      -d POSIX_MQUEUE
      -d COREDUMP
      -d ELF_CORE
      -d COMPAT_32BIT_TIME
      -d COMPAT_BRK
      -d CHECKPOINT_RESTORE
      -d CROSS_MEMORY_ATTACH
      -d FHANDLE
      -d MEMBARRIER
      -d MEMFD_CREATE
      -d KCMP
      -d AIO
      -d IO_URING
      -d SECCOMP
      -d EPOLL
      -d SIGNALFD
      -d TIMERFD
      -d EVENTFD
      -d CONTEXT_TRACKING
      -d CONTEXT_TRACKING_IDLE
      -d CPU_ISOLATION
      -d JUMP_LABEL
      -d FUTEX_PI
      -d UNIX98_PTYS
      -d RISCV_ALTERNATIVE
      -d RISCV_ALTERNATIVE_EARLY
      -d ERRATA_SIFIVE
      -d ERRATA_SIFIVE_CIP_453
      -d ERRATA_SIFIVE_CIP_1200
      -d ERRATA_THEAD
      -d ERRATA_THEAD_PBMT
      -d ERRATA_THEAD_CMO
      -d RISCV_ISA_SVNAPOT
      -d RISCV_ISA_SVPBMT
      -d RISCV_ISA_V
      -d RISCV_ISA_V_DEFAULT_ENABLE
      -d RISCV_ISA_ZBB
      -d RISCV_ISA_ZICBOM
      -d RISCV_ISA_ZICBOZ
      -d ARCH_MICROCHIP_POLARFIRE
      -d SOC_MICROCHIP_POLARFIRE
      -d ARCH_RENESAS
      -d SOC_RENESAS
      -d ARCH_SIFIVE
      -d SOC_SIFIVE
      -d ARCH_STARFIVE
      -d SOC_STARFIVE
      -d ARCH_SUNXI
      -d ARCH_THEAD
      -d ARCH_VIRT
      -d SOC_VIRT
      -d BLOCK
      -d BLOCK_LEGACY_AUTOLOAD
      -d BLK_ICQ
      -d BLK_MQ_STACKING
      -d BLK_DEV_LOOP
      -d MD
      -d BLK_DEV_MD
      -d BLK_DEV_DM
      -d DM_BUFIO
      -d DM_BIO_PRISON
      -d DM_PERSISTENT_DATA
      -d DM_THIN_PROVISIONING
      -d PINCTRL
      -d PINCTRL_RENESAS
      -d PINCTRL_STARFIVE_JH7100
      -d PINCTRL_STARFIVE_JH7110
      -d PINCTRL_STARFIVE_JH7110_SYS
      -d PINCTRL_STARFIVE_JH7110_AON
      -d PINCTRL_SUNXI
      -d PINCTRL_SUN20I_D1
      -d SERIO
      -d SERIO_SERPORT
      -d SERIO_LIBPS2
      -d I2C
      -d I2C_BOARDINFO
      -d I2C_COMPAT
      -d I2C_HELPER_AUTO
      -d I2C_MV64XXX
      -d SPI
      -d SPI_MASTER
      -d SPI_SIFIVE
      -d SPI_SUN6I
      -d GPIOLIB
      -d GPIOLIB_IRQCHIP
      -d GPIO_CDEV
      -d GPIO_CDEV_V1
      -d GPIO_SIFIVE
      -d POWER_SUPPLY
      -d POWER_SUPPLY_HWMON
      -d HWMON
      -d WATCHDOG
      -d WATCHDOG_CORE
      -d MFD_SYSCON
      -d REGULATOR
      -d REGULATOR_FIXED_VOLTAGE
      -d BACKLIGHT_CLASS_DEVICE
      -d USB_SUPPORT
      -d USB_COMMON
      -d USB_PHY
      -d RTC_CLASS
      -d RTC_INTF_SYSFS
      -d RTC_INTF_PROC
      -d RTC_INTF_DEV
      -d RTC_DRV_SUN6I
      -d RTC_DRV_GOLDFISH
      -d DMADEVICES
      -d DMA_ENGINE
      -d FW_LOADER
      -d FW_LOADER_PAGED_BUF
      -d FW_LOADER_SYSFS
      -d KEYS
      -d SECURITY
      -d SECURITYFS
      -d SECURITY_NETWORK
      -d SECURITY_PATH
      -d CRYPTO
      -d BINFMT_SCRIPT
      -d NLS
      -d NLS_CODEPAGE_437
      -d NLS_ISO8859_1
      -d PROC_PAGE_MONITOR
      -d PROC_CHILDREN
      -d VIRTIO
      -d VIRTIO_ANCHOR
      -d RPMSG
      -d RPMSG_CTRL
      -d RPMSG_NS
      -d RPMSG_VIRTIO
      -d SWAP
      -d COMPACTION
      --set-val COMPACT_UNEVICTABLE_DEFAULT 0
      -d PAGE_REPORTING
      -d MIGRATION
      -d PER_VMA_LOCK
      -d TMPFS
      -d TMPFS_POSIX_ACL
      -d TMPFS_XATTR
      -d EXTCON
      -d RESET_CONTROLLER
      -d RESET_POLARFIRE_SOC
      -d RESET_SIMPLE
      -d RESET_SUNXI
      -d RESET_STARFIVE_JH71X0
      -d RESET_STARFIVE_JH7100
      -d RESET_STARFIVE_JH7110
      -d GENERIC_PHY
      -d GENERIC_PHY_MIPI_DPHY
      -d PHY_SUN4I_USB
      -d PHY_SUN6I_MIPI_DPHY
      -d CLK_ANALOGBITS_WRPLL_CLN28HPC
      -d CLK_RENESAS
      -d CLK_SIFIVE
      -d CLK_SIFIVE_PRCI
      -d CLK_STARFIVE_JH71X0
      -d CLK_STARFIVE_JH7100
      -d CLK_STARFIVE_JH7100_AUDIO
      -d CLK_STARFIVE_JH7110_PLL
      -d CLK_STARFIVE_JH7110_SYS
      -d CLK_STARFIVE_JH7110_AON
      -d CLK_STARFIVE_JH7110_STG
    )

    if (( HARTS >= 16 )); then
        cfg_args+=(
          -d PROC_FS
          -d SYSFS
          -d KERNFS
          -d OF_KOBJ
          -d NVMEM
          -d NVMEM_SYSFS
        )
    fi

    "$cfg_tool" "${cfg_args[@]}"
}

require_tool python3
require_tool "$GMAKE"
require_tool "$CC"
require_tool "$OBJCOPY"
require_tool "$READELF"

mkdir -p "$OUT"

GPU_DTB_FLAGS=()
if [[ "$WITH_GPU" == "1" ]]; then
    GPU_DTB_FLAGS+=( --with-gpu )
fi

if [[ ${#GPU_DTB_FLAGS[@]} -gt 0 ]]; then
    python3 "$ROOT/software/gen_linux_smp_dtb.py" --harts "$HARTS" --dram-size "$DRAM_SIZE_BYTES" --bootargs "$BOOTARGS" --out "$DTB_STAGE" "${GPU_DTB_FLAGS[@]}"
    python3 "$ROOT/software/check_linux_smp_dtb.py" "$DTB_STAGE" --harts "$HARTS" --dram-size "$DRAM_SIZE_BYTES" --bootargs "$BOOTARGS" "${GPU_DTB_FLAGS[@]}"
else
    python3 "$ROOT/software/gen_linux_smp_dtb.py" --harts "$HARTS" --dram-size "$DRAM_SIZE_BYTES" --bootargs "$BOOTARGS" --out "$DTB_STAGE"
    python3 "$ROOT/software/check_linux_smp_dtb.py" "$DTB_STAGE" --harts "$HARTS" --dram-size "$DRAM_SIZE_BYTES" --bootargs "$BOOTARGS"
fi
if [[ "$DTB_SNAPSHOT" != "$DTB_STAGE" ]]; then
    cp -f "$DTB_STAGE" "$DTB_SNAPSHOT"
fi

echo "[1/5] Building Linux SMP handoff firmware (harts=$HARTS, dram=${DRAM_SIZE_MB}MiB)..."
FW_CFLAGS=(
  -march=rv64i_zicsr_zifencei
  -mabi=lp64
  -mcmodel=medany
  -msmall-data-limit=0
  -mno-relax
  -ffreestanding
  -fno-pic
  -fno-builtin
  -fno-stack-protector
  -nostdlib
  -nostartfiles
  -O2
  -Wall -Wextra
  -I"$ROOT/software"
  -Wl,-T,"$ROOT/software/linux_fw.ld"
  -Wl,--build-id=none
  -DFW_HART_COUNT="$HARTS"
)
if [[ "$HARTS" != "2" ]]; then
  FW_CFLAGS+=( -DFW_LINEAR_NODE_MAP=1 )
fi
"$CC" \
  "${FW_CFLAGS[@]}" \
  -o "$FW_ELF" \
  "$ROOT/software/start_hart.s" \
  "$ROOT/software/linux_smp_dtb.S" \
  "$ROOT/software/fw_m_trap_entry.S" \
  "$ROOT/software/fw_enter_smode.S" \
  "$ROOT/software/linux_smp_fw.c"
"$OBJCOPY" -O binary "$FW_ELF" "$FW_BIN"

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
  -o "$INIT_ELF" \
  "$ROOT/software/linux_user_start.S" \
  "$ROOT/software/linux_smp_init.c"

cat > "$INITRAMFS_SPEC" <<EOT
dir /dev 755 0 0
nod /dev/console 600 0 0 c 5 1
nod /dev/null 666 0 0 c 1 3
dir /proc 555 0 0
dir /sys 555 0 0
file /init $INIT_ELF 755 0 0
EOT
"$READELF" -h "$INIT_ELF" | sed -n '1,40p'

echo "[3/5] Configuring Linux kernel for SMP (NR_CPUS=$HARTS)..."
"$GMAKE" -C "$KDIR" O="$OUT" ARCH=riscv CROSS_COMPILE=riscv64-unknown-elf- \
  HOSTCFLAGS="$HOSTCFLAGS_EXTRA" \
  HOSTCFLAGS_file2alias.o="$HOSTCFLAGS_FILE2ALIAS" \
  RISCV_NO_VDSO=1 \
  KCFLAGS="$RISCV_NO_VDSO_FLAGS" \
  defconfig
python3 "$ROOT/software/configure_linux_smp_boot.py" "$OUT/.config" "$INITRAMFS_SPEC" --nr-cpus "$HARTS"
tune_linux_startup_config
"$GMAKE" -C "$KDIR" O="$OUT" ARCH=riscv CROSS_COMPILE=riscv64-unknown-elf- \
  HOSTCFLAGS="$HOSTCFLAGS_EXTRA" \
  HOSTCFLAGS_file2alias.o="$HOSTCFLAGS_FILE2ALIAS" \
  RISCV_NO_VDSO=1 \
  KCFLAGS="$RISCV_NO_VDSO_FLAGS" \
  olddefconfig
tune_linux_startup_config
"$GMAKE" -C "$KDIR" O="$OUT" ARCH=riscv CROSS_COMPILE=riscv64-unknown-elf- \
  HOSTCFLAGS="$HOSTCFLAGS_EXTRA" \
  HOSTCFLAGS_file2alias.o="$HOSTCFLAGS_FILE2ALIAS" \
  RISCV_NO_VDSO=1 \
  KCFLAGS="$RISCV_NO_VDSO_FLAGS" \
  olddefconfig
tune_linux_startup_config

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
  --component 0x80000000 "$FW_BIN" \
  --component 0x80200000 "$OUT/arch/riscv/boot/Image" \
  --out-bin "$BOOT_BIN" \
  --out-hex "$BOOT_HEX"

ls -lh \
  "$FW_BIN" \
  "$INIT_ELF" \
  "$OUT/arch/riscv/boot/Image" \
  "$BOOT_BIN" \
  "$BOOT_HEX"
