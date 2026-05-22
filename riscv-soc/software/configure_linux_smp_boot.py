#!/usr/bin/env python3
import argparse
from pathlib import Path
from typing import Optional

MAX_SUPPORTED_HARTS = 16


def rewrite_config(path: Path, set_values: dict[str, str], unset_values: set[str]) -> None:
    lines = path.read_text().splitlines()
    out: list[str] = []
    seen: set[str] = set()

    def symbol_from_line(line: str) -> Optional[str]:
        if line.startswith("CONFIG_") and "=" in line:
            return line.split("=", 1)[0][7:]
        if line.startswith("# CONFIG_") and line.endswith(" is not set"):
            return line[len("# CONFIG_") : -len(" is not set")]
        return None

    for line in lines:
        sym = symbol_from_line(line)
        if sym is None:
            out.append(line)
            continue
        if sym in set_values:
            out.append(f"CONFIG_{sym}={set_values[sym]}")
            seen.add(sym)
        elif sym in unset_values:
            out.append(f"# CONFIG_{sym} is not set")
            seen.add(sym)
        else:
            out.append(line)

    for sym, value in set_values.items():
        if sym not in seen:
            out.append(f"CONFIG_{sym}={value}")
    for sym in sorted(unset_values):
        if sym not in seen:
            out.append(f"# CONFIG_{sym} is not set")

    path.write_text("\n".join(out) + "\n")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Tweak Linux .config for RV64 Linux SMP boot")
    parser.add_argument("config", type=Path)
    parser.add_argument("initramfs_spec", type=Path)
    parser.add_argument("--nr-cpus", type=int, default=2, help=f"CONFIG_NR_CPUS value (1..{MAX_SUPPORTED_HARTS})")
    args = parser.parse_args()
    if args.nr_cpus < 1 or args.nr_cpus > MAX_SUPPORTED_HARTS:
        raise SystemExit(f"--nr-cpus must be in [1, {MAX_SUPPORTED_HARTS}], got {args.nr_cpus}")
    return args


def main() -> None:
    args = parse_args()
    config_path = args.config
    initramfs_spec = args.initramfs_spec.resolve()

    set_values = {
        "BLK_DEV_INITRD": "y",
        "BINFMT_ELF": "y",
        "BASE_SMALL": "1",
        "CC_OPTIMIZE_FOR_SIZE": "y",
        "CMDLINE": '""',
        "DEVMEM": "y",
        "DEVTMPFS": "y",
        "DEVTMPFS_MOUNT": "y",
        "EMBEDDED": "y",
        "EXPERT": "y",
        "HZ": "100",
        "HZ_100": "y",
        "HZ_PERIODIC": "y",
        "HVC_RISCV_SBI": "y",
        "INITRAMFS_SOURCE": f'"{initramfs_spec}"',
        "XIANGUI_GPU": "y",
        "XIANGUI_SECURITY": "y",
        "NONPORTABLE": "y",
        "NR_CPUS": str(args.nr_cpus),
        "PRINTK": "y",
        "PROC_FS": "y",
        "RISCV_SBI_V01": "y",
        "SERIAL_EARLYCON_RISCV_SBI": "y",
        "SMP": "y",
        "TTY": "y",
    }
    unset_values = {
        "BUILDTIME_TABLE_SORT",
        "ACPI",
        "ADVISE_SYSCALLS",
        "AIO",
        "AUDIT",
        "AUTOFS_FS",
        "ATA",
        "BASE_FULL",
        "BLOCK",
        "BLOCK_LEGACY_AUTOLOAD",
        "BLK_DEV_DM",
        "BLK_DEV_LOOP",
        "BLK_DEV_MD",
        "BINFMT_SCRIPT",
        "BPF_SYSCALL",
        "BLK_ICQ",
        "BTRFS_FS",
        "CC_OPTIMIZE_FOR_PERFORMANCE",
        "CDROM",
        "CGROUPS",
        "CHECKPOINT_RESTORE",
        "COMPAT",
        "COMPAT_32BIT_TIME",
        "COMPAT_BRK",
        "COMPACTION",
        "CONTEXT_TRACKING",
        "CONTEXT_TRACKING_IDLE",
        "COREDUMP",
        "CRYPTO",
        "CRYPTO_AES",
        "CRYPTO_AEAD",
        "CRYPTO_AEAD2",
        "CRYPTO_AKCIPHER",
        "CRYPTO_AKCIPHER2",
        "CRYPTO_AUTHENC",
        "CRYPTO_CBC",
        "CRYPTO_CRC32C",
        "CRYPTO_CTR",
        "CRYPTO_DRBG",
        "CRYPTO_DRBG_HMAC",
        "CRYPTO_DRBG_MENU",
        "CRYPTO_ECHAINIV",
        "CRYPTO_GCM",
        "CRYPTO_GENIV",
        "CRYPTO_GHASH",
        "CRYPTO_HASH",
        "CRYPTO_HASH2",
        "CRYPTO_HMAC",
        "CRYPTO_HW",
        "CRYPTO_JITTERENTROPY",
        "CRYPTO_MANAGER",
        "CRYPTO_MANAGER2",
        "CRYPTO_NULL",
        "CRYPTO_NULL2",
        "CRYPTO_RNG",
        "CRYPTO_RNG2",
        "CRYPTO_RNG_DEFAULT",
        "CRYPTO_RSA",
        "CRYPTO_SEQIV",
        "CRYPTO_SHA1",
        "CRYPTO_SHA256",
        "CRYPTO_SHA3",
        "CRYPTO_SHA512",
        "CRYPTO_SIG2",
        "CRYPTO_SKCIPHER",
        "CRYPTO_SKCIPHER2",
        "CRYPTO_XXHASH",
        "CROSS_MEMORY_ATTACH",
        "CPU_IDLE",
        "CPU_IDLE_GOV_MENU",
        "CPU_IDLE_MULTIPLE_DRIVERS",
        "CPU_ISOLATION",
        "CPU_PM",
        "DAX",
        "DEBUG_FS",
        "DEBUG_FS_ALLOW_ALL",
        "DEBUG_KERNEL",
        "DRM",
        "DM_BIO_PRISON",
        "DM_BUFIO",
        "DM_PERSISTENT_DATA",
        "DM_THIN_PROVISIONING",
        "ELF_CORE",
        "ERRATA_SIFIVE",
        "ERRATA_SIFIVE_CIP_1200",
        "ERRATA_SIFIVE_CIP_453",
        "ERRATA_THEAD",
        "ERRATA_THEAD_CMO",
        "ERRATA_THEAD_PBMT",
        "EFI",
        "EPOLL",
        "EVENTFD",
        "EXT4_FS",
        "EXTCON",
        "FAT_FS",
        "FB",
        "FHANDLE",
        "FW_LOADER",
        "FW_LOADER_PAGED_BUF",
        "FW_LOADER_SYSFS",
        "FRAMEBUFFER_CONSOLE",
        "FUTEX_PI",
        "GCC_PLUGINS",
        "HIGH_RES_TIMERS",
        "HID",
        "HOTPLUG_CPU",
        "HUGETLBFS",
        "HUGETLB_PAGE",
        "HUGETLB_PAGE_OPTIMIZE_VMEMMAP",
        "IKCONFIG",
        "IKCONFIG_PROC",
        "INPUT",
        "IO_STRICT_DEVMEM",
        "IOMMU_API",
        "IOMMU_SUPPORT",
        "IO_URING",
        "ISO9660_FS",
        "JUMP_LABEL",
        "KALLSYMS",
        "KALLSYMS_BASE_RELATIVE",
        "KCMP",
        "KVM",
        "MEMBARRIER",
        "MEMFD_CREATE",
        "MMC",
        "MD",
        "MIGRATION",
        "MODULES",
        "NET",
        "NET_9P",
        "NFS_FS",
        "NLS",
        "NLS_CODEPAGE_437",
        "NLS_ISO8859_1",
        "NO_HZ_COMMON",
        "NO_HZ_IDLE",
        "NVDIMM",
        "OVERLAY_FS",
        "PAGE_REPORTING",
        "PCI",
        "PER_VMA_LOCK",
        "PERF_EVENTS",
        "PINCTRL",
        "PM",
        "PM_CLK",
        "PM_GENERIC_DOMAINS",
        "PM_GENERIC_DOMAINS_OF",
        "PM_GENERIC_DOMAINS_SLEEP",
        "POSIX_MQUEUE",
        "PM_SLEEP",
        "PORTABLE",
        "PRINTK_TIME",
        "PROC_CHILDREN",
        "PROC_KCORE",
        "PROC_PAGE_MONITOR",
        "RISCV_ALTERNATIVE",
        "RISCV_ALTERNATIVE_EARLY",
        "RPMSG",
        "RSEQ",
        "RISCV_ISA_C",
        "RISCV_ISA_SVNAPOT",
        "RISCV_ISA_SVPBMT",
        "RISCV_ISA_V",
        "RISCV_ISA_V_DEFAULT_ENABLE",
        "RISCV_ISA_ZBB",
        "RISCV_ISA_ZICBOM",
        "RISCV_ISA_ZICBOZ",
        "RISCV_SBI_CPUIDLE",
        "SCSI",
        "SECURITY_APPARMOR",
        "SECURITY_SELINUX",
        "SECCOMP",
        "SERIAL_8250",
        "SERIAL_OF_PLATFORM",
        "SHMEM",
        "SIGNALFD",
        "STACKPROTECTOR",
        "STACKPROTECTOR_PER_TASK",
        "STACKPROTECTOR_STRONG",
        "STRICT_DEVMEM",
        "SWAP",
        "SLUB_CPU_PARTIAL",
        "SLUB_DEBUG",
        "SLAB_MERGE_DEFAULT",
        "SOC_BUS",
        "SUSPEND",
        "SYSVIPC",
        "SYSVIPC_SYSCTL",
        "SYSCTL",
        "THERMAL",
        "TIMERFD",
        "TMPFS",
        "TMPFS_POSIX_ACL",
        "TMPFS_XATTR",
        "UNIX98_PTYS",
        "USB",
        "USER_NS",
        "VGA_CONSOLE",
        "KEYS",
        "SECURITY",
        "SECURITYFS",
        "SECURITY_NETWORK",
        "SECURITY_PATH",
        "VIRTIO",
        "VIRTIO_BLK",
        "VIRTIO_CONSOLE",
        "VIRTIO_MENU",
        "VT",
        "VT_CONSOLE",
    }

    rewrite_config(config_path, set_values, unset_values)
    print(
        f"Updated {config_path} for Linux SMP boot "
        f"(initramfs={initramfs_spec}, nr_cpus={args.nr_cpus})"
    )


if __name__ == "__main__":
    main()
