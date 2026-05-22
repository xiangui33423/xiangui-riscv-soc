#!/usr/bin/env python3
from pathlib import Path
import sys
from typing import Optional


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


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(f"usage: {sys.argv[0]} <config> <initramfs_spec>")

    config_path = Path(sys.argv[1])
    initramfs_spec = Path(sys.argv[2]).resolve()

    set_values = {
        "BLK_DEV_INITRD": "y",
        "BINFMT_ELF": "y",
        "CC_OPTIMIZE_FOR_SIZE": "y",
        "CMDLINE": '""',
        "DEVMEM": "y",
        "DEVTMPFS": "y",
        "DEVTMPFS_MOUNT": "y",
        "HVC_RISCV_SBI": "y",
        "INITRAMFS_SOURCE": f'"{initramfs_spec}"',
        "XIANGUI_GPU": "y",
        "XIANGUI_SECURITY": "y",
        "NONPORTABLE": "y",
        "PRINTK": "y",
        "PROC_FS": "y",
        "RISCV_SBI_V01": "y",
        "SERIAL_EARLYCON_RISCV_SBI": "y",
        "TTY": "y",
    }
    unset_values = {
        "BUILDTIME_TABLE_SORT",
        "ACPI",
        "AUTOFS_FS",
        "ATA",
        "BPF_SYSCALL",
        "BTRFS_FS",
        "GCC_PLUGINS",
        "CC_OPTIMIZE_FOR_PERFORMANCE",
        "CDROM",
        "COMPAT",
        "DAX",
        "DRM",
        "EFI",
        "EXTCON",
        "EXT4_FS",
        "FAT_FS",
        "FB",
        "FRAMEBUFFER_CONSOLE",
        "INPUT",
        "IO_STRICT_DEVMEM",
        "ISO9660_FS",
        "HID",
        "KVM",
        "MMC",
        "MODULES",
        "NET",
        "NFS_FS",
        "NVDIMM",
        "OVERLAY_FS",
        "PCI",
        "PERF_EVENTS",
        "PORTABLE",
        "RPMSG",
        "SCSI",
        "SERIAL_8250",
        "SERIAL_OF_PLATFORM",
        "SCSI",
        "CGROUPS",
        "AUDIT",
        "NET_9P",
        "RISCV_ISA_C",
        "SECURITY_APPARMOR",
        "SECURITY_SELINUX",
        "SMP",
        "STRICT_DEVMEM",
        "THERMAL",
        "USB",
        "VGA_CONSOLE",
        "VIRTIO",
        "VIRTIO_BLK",
        "VIRTIO_CONSOLE",
        "VIRTIO",
        "VIRTIO_MENU",
        "VT",
        "VT_CONSOLE",
    }

    rewrite_config(config_path, set_values, unset_values)
    print(f"Updated {config_path} for Linux boot (initramfs={initramfs_spec})")


if __name__ == "__main__":
    main()
