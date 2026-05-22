#!/usr/bin/env python3
import argparse
import struct
from pathlib import Path

FDT_MAGIC = 0xD00DFEED
FDT_BEGIN_NODE = 0x1
FDT_END_NODE = 0x2
FDT_PROP = 0x3
FDT_END = 0x9

BASE_DIR = Path(__file__).resolve().parent
DEFAULT_OUT = BASE_DIR / "minimal_linux_smp.dtb"

DRAM_BASE = 0x8000_0000
DEFAULT_DRAM_SIZE = 0x0400_0000
FW_RESERVED_BASE = DRAM_BASE
FW_RESERVED_SIZE = 0x0020_0000
UART_BASE = 0x6000_0000
UART_SIZE = 0x0000_0100
MAILBOX_BASE = 0x6001_0000
MAILBOX_SIZE = 0x0000_0100
SHARED_SCRATCH_BASE = 0x6003_0000
SHARED_SCRATCH_SIZE = 0x0000_0100
CLINT_BASE = 0x6004_0000
CLINT_SIZE = 0x0001_0000
GPU_BASE = 0x6005_0000
GPU_SIZE = 0x0000_0100
PLIC_BASE = 0x6008_0000
PLIC_SIZE = 0x0021_1000
SECURITY_BASE = 0x6010_0000
SECURITY_SIZE = 0x0000_0100
SECURITY_NUM_REGIONS = 8
TIMEBASE_FREQ = 100_000_000
UART_BAUD = 115_200
BOOTARGS = "console=hvc0 earlycon=sbi rdinit=/init"
PLIC_PHANDLE = 2
MAX_SUPPORTED_HARTS = 16


def be32(v: int) -> bytes:
    return struct.pack(">I", v & 0xFFFFFFFF)


def be64(v: int) -> bytes:
    return struct.pack(">Q", v & 0xFFFFFFFFFFFFFFFF)


def cells64(v: int) -> bytes:
    return be32((v >> 32) & 0xFFFFFFFF) + be32(v & 0xFFFFFFFF)


def reg64(base: int, size: int) -> bytes:
    return cells64(base) + cells64(size)


def pad4(buf: bytearray) -> None:
    while len(buf) & 3:
        buf.append(0)


class Strings:
    def __init__(self) -> None:
        self.data = bytearray()
        self.offsets: dict[str, int] = {}

    def add(self, s: str) -> int:
        if s in self.offsets:
            return self.offsets[s]
        off = len(self.data)
        self.data += s.encode() + b"\x00"
        self.offsets[s] = off
        return off


def begin_node(buf: bytearray, name: str) -> None:
    buf += be32(FDT_BEGIN_NODE)
    buf += name.encode() + b"\x00"
    pad4(buf)


def end_node(buf: bytearray) -> None:
    buf += be32(FDT_END_NODE)


def prop(buf: bytearray, strings: Strings, name: str, value: bytes) -> None:
    buf += be32(FDT_PROP)
    buf += be32(len(value))
    buf += be32(strings.add(name))
    buf += value
    pad4(buf)


def prop_empty(buf: bytearray, strings: Strings, name: str) -> None:
    prop(buf, strings, name, b"")


def cstr(s: str) -> bytes:
    return s.encode() + b"\x00"


def cstr_list(*items: str) -> bytes:
    return b"".join(cstr(s) for s in items)


def u32_list(*items: int) -> bytes:
    return b"".join(be32(v) for v in items)


def cpu_intc_phandle(hartid: int) -> int:
    return 1 + (hartid * 2)


def add_cpu(buf: bytearray, strings: Strings, hartid: int) -> None:
    begin_node(buf, f"cpu@{hartid}")
    prop(buf, strings, "device_type", cstr("cpu"))
    prop(buf, strings, "reg", be32(hartid))
    prop(buf, strings, "status", cstr("okay"))
    prop(buf, strings, "compatible", cstr("riscv"))
    prop(buf, strings, "riscv,isa", cstr("rv64ima_zicsr_zifencei"))
    prop(buf, strings, "riscv,isa-base", cstr("rv64i"))
    prop(buf, strings, "riscv,isa-extensions", cstr_list("i", "m", "a", "zicsr", "zifencei"))
    prop(buf, strings, "mmu-type", cstr("riscv,sv39"))
    prop(buf, strings, "enable-method", cstr("sbi"))

    begin_node(buf, "interrupt-controller")
    prop(buf, strings, "compatible", cstr("riscv,cpu-intc"))
    prop(buf, strings, "#interrupt-cells", be32(1))
    prop_empty(buf, strings, "interrupt-controller")
    prop(buf, strings, "phandle", be32(cpu_intc_phandle(hartid)))
    end_node(buf)

    end_node(buf)


def interrupts_extended_for_plic(harts: int) -> bytes:
    items: list[int] = []
    for hart in range(harts):
        phandle = cpu_intc_phandle(hart)
        items.extend((phandle, 11, phandle, 9))
    return u32_list(*items)


def interrupts_extended_for_clint(harts: int) -> bytes:
    items: list[int] = []
    for hart in range(harts):
        phandle = cpu_intc_phandle(hart)
        items.extend((phandle, 3, phandle, 7))
    return u32_list(*items)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Generate Linux SMP DTB for the RV64 NoC platform")
    parser.add_argument("--harts", type=int, default=2, help=f"number of CPU harts (1..{MAX_SUPPORTED_HARTS})")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="output DTB path")
    parser.add_argument("--model", default="xiangui24-linux-smp-bringup", help="device-tree model string")
    parser.add_argument("--bootargs", default=BOOTARGS, help="/chosen bootargs")
    parser.add_argument("--dram-size", type=lambda x: int(x, 0), default=DEFAULT_DRAM_SIZE, help="visible DRAM size in bytes")
    parser.add_argument("--with-gpu", action="store_true", help="include the experimental MMIO GPU node")
    args = parser.parse_args()
    if args.harts < 1 or args.harts > MAX_SUPPORTED_HARTS:
        raise SystemExit(f"--harts must be in [1, {MAX_SUPPORTED_HARTS}], got {args.harts}")
    if args.dram_size < 0x0100_0000:
        raise SystemExit(f"--dram-size must be at least 16 MiB, got {args.dram_size:#x}")
    return args


def main() -> None:
    args = parse_args()
    out_path: Path = args.out.resolve()
    out_path.parent.mkdir(parents=True, exist_ok=True)

    strings = Strings()
    struct_blk = bytearray()

    begin_node(struct_blk, "")
    prop(
        struct_blk,
        strings,
        "compatible",
        cstr_list("xiangui24,rv64-linux-smp-sim", "xiangui24,rv64-linux-sim", "xiangui24,rv64-sim"),
    )
    prop(struct_blk, strings, "model", cstr(args.model))
    prop(struct_blk, strings, "#address-cells", be32(2))
    prop(struct_blk, strings, "#size-cells", be32(2))

    begin_node(struct_blk, "aliases")
    prop(struct_blk, strings, "serial0", cstr("/soc/serial@60000000"))
    prop(struct_blk, strings, "mailbox0", cstr("/soc/mailbox@60010000"))
    prop(struct_blk, strings, "sram0", cstr("/soc/sram@60030000"))
    prop(struct_blk, strings, "security0", cstr("/soc/security@60100000"))
    if args.with_gpu:
        prop(struct_blk, strings, "gpu0", cstr("/soc/gpu@60050000"))
    prop(struct_blk, strings, "plic0", cstr("/soc/plic@60080000"))
    end_node(struct_blk)

    begin_node(struct_blk, "chosen")
    prop(struct_blk, strings, "bootargs", cstr(args.bootargs))
    prop(struct_blk, strings, "stdout-path", cstr("/soc/serial@60000000"))
    end_node(struct_blk)

    begin_node(struct_blk, f"memory@{DRAM_BASE:08x}")
    prop(struct_blk, strings, "device_type", cstr("memory"))
    prop(struct_blk, strings, "reg", reg64(DRAM_BASE, args.dram_size))
    end_node(struct_blk)

    begin_node(struct_blk, "cpus")
    prop(struct_blk, strings, "#address-cells", be32(1))
    prop(struct_blk, strings, "#size-cells", be32(0))
    prop(struct_blk, strings, "timebase-frequency", be32(TIMEBASE_FREQ))
    for hart in range(args.harts):
        add_cpu(struct_blk, strings, hart)
    end_node(struct_blk)

    begin_node(struct_blk, "soc")
    prop(struct_blk, strings, "compatible", cstr("simple-bus"))
    prop(struct_blk, strings, "#address-cells", be32(2))
    prop(struct_blk, strings, "#size-cells", be32(2))
    prop_empty(struct_blk, strings, "ranges")

    begin_node(struct_blk, f"serial@{UART_BASE:08x}")
    prop(struct_blk, strings, "compatible", cstr("ns16550a"))
    prop(struct_blk, strings, "reg", reg64(UART_BASE, UART_SIZE))
    prop(struct_blk, strings, "reg-shift", be32(2))
    prop(struct_blk, strings, "reg-io-width", be32(4))
    prop(struct_blk, strings, "clock-frequency", be32(TIMEBASE_FREQ))
    prop(struct_blk, strings, "current-speed", be32(UART_BAUD))
    prop(struct_blk, strings, "status", cstr("okay"))
    end_node(struct_blk)

    begin_node(struct_blk, f"mailbox@{MAILBOX_BASE:08x}")
    prop(
        struct_blk,
        strings,
        "compatible",
        cstr_list("xiangui24,noc-mailbox", "xiangui24,mailbox"),
    )
    prop(struct_blk, strings, "reg", reg64(MAILBOX_BASE, MAILBOX_SIZE))
    prop(struct_blk, strings, "#mbox-cells", be32(1))
    prop(struct_blk, strings, "interrupt-parent", be32(PLIC_PHANDLE))
    prop(struct_blk, strings, "interrupts", be32(1))
    prop(struct_blk, strings, "status", cstr("okay"))
    end_node(struct_blk)

    begin_node(struct_blk, f"plic@{PLIC_BASE:08x}")
    prop(
        struct_blk,
        strings,
        "compatible",
        cstr_list("sifive,plic-1.0.0", "riscv,plic0"),
    )
    prop(struct_blk, strings, "reg", reg64(PLIC_BASE, PLIC_SIZE))
    prop_empty(struct_blk, strings, "interrupt-controller")
    prop(struct_blk, strings, "#interrupt-cells", be32(1))
    prop(struct_blk, strings, "riscv,ndev", be32(1))
    prop(struct_blk, strings, "interrupts-extended", interrupts_extended_for_plic(args.harts))
    prop(struct_blk, strings, "phandle", be32(PLIC_PHANDLE))
    prop(struct_blk, strings, "status", cstr("okay"))
    end_node(struct_blk)

    begin_node(struct_blk, f"sram@{SHARED_SCRATCH_BASE:08x}")
    prop(
        struct_blk,
        strings,
        "compatible",
        cstr_list("mmio-sram", "xiangui24,shared-scratchpad"),
    )
    prop(struct_blk, strings, "reg", reg64(SHARED_SCRATCH_BASE, SHARED_SCRATCH_SIZE))
    prop(struct_blk, strings, "status", cstr("okay"))
    end_node(struct_blk)

    begin_node(struct_blk, f"security@{SECURITY_BASE:08x}")
    prop(
        struct_blk,
        strings,
        "compatible",
        cstr_list("xiangui24,security-subsystem", "xiangui24,pmp-firewall"),
    )
    prop(struct_blk, strings, "reg", reg64(SECURITY_BASE, SECURITY_SIZE))
    prop(struct_blk, strings, "xiangui24,num-regions", be32(SECURITY_NUM_REGIONS))
    prop(struct_blk, strings, "status", cstr("okay"))
    end_node(struct_blk)

    if args.with_gpu:
        begin_node(struct_blk, f"gpu@{GPU_BASE:08x}")
        prop(
            struct_blk,
            strings,
            "compatible",
            cstr_list("xiangui24,gpu-mmio", "xiangui24,gpu"),
        )
        prop(struct_blk, strings, "reg", reg64(GPU_BASE, GPU_SIZE))
        prop(struct_blk, strings, "xiangui24,num-cores", be32(16))
        prop(struct_blk, strings, "xiangui24,program-words", be32(256))
        prop(struct_blk, strings, "status", cstr("okay"))
        end_node(struct_blk)

    begin_node(struct_blk, f"clint@{CLINT_BASE:08x}")
    prop(struct_blk, strings, "compatible", cstr("riscv,clint0"))
    prop(struct_blk, strings, "reg", reg64(CLINT_BASE, CLINT_SIZE))
    prop(struct_blk, strings, "interrupts-extended", interrupts_extended_for_clint(args.harts))
    prop(struct_blk, strings, "status", cstr("okay"))
    end_node(struct_blk)

    end_node(struct_blk)
    end_node(struct_blk)
    struct_blk += be32(FDT_END)

    mem_rsvmap = (
        be64(FW_RESERVED_BASE)
        + be64(FW_RESERVED_SIZE)
        + be64(0)
        + be64(0)
    )
    strings_blk = bytes(strings.data)

    off_mem_rsvmap = 40
    off_dt_struct = off_mem_rsvmap + len(mem_rsvmap)
    off_dt_strings = off_dt_struct + len(struct_blk)
    totalsize = off_dt_strings + len(strings_blk)

    header = b"".join(
        [
            be32(FDT_MAGIC),
            be32(totalsize),
            be32(off_dt_struct),
            be32(off_dt_strings),
            be32(off_mem_rsvmap),
            be32(17),
            be32(16),
            be32(0),
            be32(len(strings_blk)),
            be32(len(struct_blk)),
        ]
    )

    out_path.write_bytes(header + mem_rsvmap + struct_blk + strings_blk)
    print(f"Wrote {out_path} ({totalsize} bytes, harts={args.harts}, dram_size={args.dram_size:#x})")


if __name__ == "__main__":
    main()
