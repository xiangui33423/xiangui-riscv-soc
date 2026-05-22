#!/usr/bin/env python3
import argparse
import struct
from pathlib import Path
from typing import Dict, Optional, Tuple, Union

FDT_MAGIC = 0xD00DFEED
FDT_BEGIN_NODE = 0x1
FDT_END_NODE = 0x2
FDT_PROP = 0x3
FDT_NOP = 0x4
FDT_END = 0x9
MAX_SUPPORTED_HARTS = 16
DEFAULT_DRAM_SIZE = 0x0400_0000
DEFAULT_BOOTARGS = "console=hvc0 earlycon=sbi rdinit=/init"


def be32(data: bytes, off: int) -> int:
    return struct.unpack_from(">I", data, off)[0]


def align4(v: int) -> int:
    return (v + 3) & ~3


def read_cstr(data: bytes, off: int) -> tuple[str, int]:
    end = data.index(0, off)
    return data[off:end].decode(), end + 1


def parse_dtb(path: Path) -> Tuple[Dict[str, Dict[str, bytes]], Dict[str, int]]:
    data = path.read_bytes()
    hdr_keys = [
        "magic",
        "totalsize",
        "off_dt_struct",
        "off_dt_strings",
        "off_mem_rsvmap",
        "version",
        "last_comp_version",
        "boot_cpuid_phys",
        "size_dt_strings",
        "size_dt_struct",
    ]
    header = dict(zip(hdr_keys, struct.unpack_from(">10I", data, 0)))
    if header["magic"] != FDT_MAGIC:
        raise AssertionError(f"bad FDT magic: {header['magic']:#x}")

    strings = data[
        header["off_dt_strings"] : header["off_dt_strings"] + header["size_dt_strings"]
    ]
    struct_off = header["off_dt_struct"]
    struct_end = struct_off + header["size_dt_struct"]

    nodes: Dict[str, Dict[str, bytes]] = {}
    stack = [""]
    off = struct_off

    while off < struct_end:
        token = be32(data, off)
        off += 4
        if token == FDT_BEGIN_NODE:
            name, off = read_cstr(data, off)
            off = align4(off)
            if stack[-1] == "":
                path_name = "/" if name == "" else f"/{name}"
            elif stack[-1] == "/":
                path_name = f"/{name}"
            else:
                path_name = f"{stack[-1]}/{name}"
            stack.append(path_name)
            nodes.setdefault(path_name, {})
        elif token == FDT_END_NODE:
            stack.pop()
        elif token == FDT_PROP:
            length = be32(data, off)
            nameoff = be32(data, off + 4)
            off += 8
            prop_name, _ = read_cstr(strings, nameoff)
            value = data[off : off + length]
            off = align4(off + length)
            nodes.setdefault(stack[-1], {})[prop_name] = value
        elif token == FDT_NOP:
            continue
        elif token == FDT_END:
            break
        else:
            raise AssertionError(f"unknown token {token:#x} at {off - 4:#x}")

    return nodes, header


def parse_memreserve(path: Path, header: Dict[str, int]) -> tuple[tuple[int, int], ...]:
    data = path.read_bytes()
    off = header["off_mem_rsvmap"]
    entries = []
    while True:
        addr = struct.unpack_from(">Q", data, off)[0]
        size = struct.unpack_from(">Q", data, off + 8)[0]
        off += 16
        if addr == 0 and size == 0:
            break
        entries.append((addr, size))
    return tuple(entries)


def as_u32(value: bytes) -> int:
    return struct.unpack(">I", value)[0]


def as_u32_list(value: bytes) -> tuple[int, ...]:
    if len(value) % 4:
        raise AssertionError(f"property length {len(value)} is not u32-aligned")
    return struct.unpack(f">{len(value)//4}I", value)


def as_reg64(value: bytes) -> tuple[int, int]:
    hi_base, lo_base, hi_size, lo_size = struct.unpack(">4I", value)
    return ((hi_base << 32) | lo_base, (hi_size << 32) | lo_size)


def as_cstr(value: bytes) -> str:
    return value.split(b"\x00", 1)[0].decode()


def as_cstr_list(value: bytes) -> tuple[str, ...]:
    items = []
    for part in value.split(b"\x00"):
        if part:
            items.append(part.decode())
    return tuple(items)


def require(nodes: Dict[str, Dict[str, bytes]], path: str, prop: Optional[str] = None) -> Union[bytes, Dict[str, bytes]]:
    if path not in nodes:
        raise AssertionError(f"missing node {path}")
    if prop is None:
        return nodes[path]
    if prop not in nodes[path]:
        raise AssertionError(f"missing property {prop} in {path}")
    return nodes[path][prop]


def cpu_intc_phandle(hart: int) -> int:
    return 1 + (hart * 2)


def expected_plic_interrupts_extended(harts: int) -> tuple[int, ...]:
    items: list[int] = []
    for hart in range(harts):
        phandle = cpu_intc_phandle(hart)
        items.extend((phandle, 11, phandle, 9))
    return tuple(items)


def expected_clint_interrupts_extended(harts: int) -> tuple[int, ...]:
    items: list[int] = []
    for hart in range(harts):
        phandle = cpu_intc_phandle(hart)
        items.extend((phandle, 3, phandle, 7))
    return tuple(items)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Validate Linux SMP DTB for the RV64 NoC platform")
    parser.add_argument("path", nargs="?", default="software/minimal_linux_smp.dtb", help="DTB path")
    parser.add_argument("--harts", type=int, default=2, help=f"expected number of harts (1..{MAX_SUPPORTED_HARTS})")
    parser.add_argument("--dram-size", type=lambda x: int(x, 0), default=DEFAULT_DRAM_SIZE, help="expected visible DRAM size in bytes")
    parser.add_argument("--bootargs", default=DEFAULT_BOOTARGS, help="expected /chosen/bootargs string")
    parser.add_argument("--with-gpu", action="store_true", help="require the experimental MMIO GPU node")
    args = parser.parse_args()
    if args.harts < 1 or args.harts > MAX_SUPPORTED_HARTS:
        raise SystemExit(f"--harts must be in [1, {MAX_SUPPORTED_HARTS}], got {args.harts}")
    return args


def main() -> None:
    args = parse_args()
    path = Path(args.path)
    nodes, hdr = parse_dtb(path)
    memreserve = parse_memreserve(path, hdr)

    assert hdr["version"] == 17
    assert hdr["last_comp_version"] == 16
    assert hdr["boot_cpuid_phys"] == 0
    assert hdr["totalsize"] == path.stat().st_size

    compat = as_cstr_list(require(nodes, "/", "compatible"))
    assert "xiangui24,rv64-linux-smp-sim" in compat
    assert as_cstr(require(nodes, "/", "model")) == "xiangui24-linux-smp-bringup"

    assert as_cstr(require(nodes, "/aliases", "serial0")) == "/soc/serial@60000000"
    assert as_cstr(require(nodes, "/aliases", "mailbox0")) == "/soc/mailbox@60010000"
    assert as_cstr(require(nodes, "/aliases", "sram0")) == "/soc/sram@60030000"
    assert as_cstr(require(nodes, "/aliases", "security0")) == "/soc/security@60100000"
    if args.with_gpu:
        assert as_cstr(require(nodes, "/aliases", "gpu0")) == "/soc/gpu@60050000"
    assert as_cstr(require(nodes, "/aliases", "plic0")) == "/soc/plic@60080000"
    assert as_cstr(require(nodes, "/chosen", "bootargs")) == args.bootargs
    assert as_cstr(require(nodes, "/chosen", "stdout-path")) == "/soc/serial@60000000"

    assert as_cstr(require(nodes, "/memory@80000000", "device_type")) == "memory"
    assert as_reg64(require(nodes, "/memory@80000000", "reg")) == (0x80000000, args.dram_size)
    assert memreserve == ((0x80000000, 0x00200000),)

    assert as_u32(require(nodes, "/cpus", "#address-cells")) == 1
    assert as_u32(require(nodes, "/cpus", "#size-cells")) == 0
    assert as_u32(require(nodes, "/cpus", "timebase-frequency")) == 100_000_000

    cpu_nodes = sorted(
        node for node in nodes if node.startswith("/cpus/cpu@") and node.count("/") == 2
    )
    assert len(cpu_nodes) == args.harts, (cpu_nodes, args.harts)

    for hart in range(args.harts):
        phandle = cpu_intc_phandle(hart)
        cpu_path = f"/cpus/cpu@{hart}"
        intc_path = cpu_path + "/interrupt-controller"
        assert as_cstr(require(nodes, cpu_path, "device_type")) == "cpu"
        assert as_u32(require(nodes, cpu_path, "reg")) == hart
        assert as_cstr(require(nodes, cpu_path, "status")) == "okay"
        assert as_cstr(require(nodes, cpu_path, "compatible")) == "riscv"
        assert as_cstr(require(nodes, cpu_path, "riscv,isa")) == "rv64ima_zicsr_zifencei"
        assert as_cstr(require(nodes, cpu_path, "riscv,isa-base")) == "rv64i"
        assert as_cstr_list(require(nodes, cpu_path, "riscv,isa-extensions")) == (
            "i",
            "m",
            "a",
            "zicsr",
            "zifencei",
        )
        assert as_cstr(require(nodes, cpu_path, "mmu-type")) == "riscv,sv39"
        assert as_cstr(require(nodes, cpu_path, "enable-method")) == "sbi"
        assert as_cstr(require(nodes, intc_path, "compatible")) == "riscv,cpu-intc"
        assert as_u32(require(nodes, intc_path, "#interrupt-cells")) == 1
        assert require(nodes, intc_path, "interrupt-controller") == b""
        assert as_u32(require(nodes, intc_path, "phandle")) == phandle

    assert as_cstr(require(nodes, "/soc", "compatible")) == "simple-bus"
    assert as_u32(require(nodes, "/soc", "#address-cells")) == 2
    assert as_u32(require(nodes, "/soc", "#size-cells")) == 2
    assert require(nodes, "/soc", "ranges") == b""

    assert as_cstr(require(nodes, "/soc/serial@60000000", "compatible")) == "ns16550a"
    assert as_reg64(require(nodes, "/soc/serial@60000000", "reg")) == (0x60000000, 0x100)
    assert as_u32(require(nodes, "/soc/serial@60000000", "reg-shift")) == 2
    assert as_u32(require(nodes, "/soc/serial@60000000", "reg-io-width")) == 4
    assert as_u32(require(nodes, "/soc/serial@60000000", "clock-frequency")) == 100_000_000
    assert as_u32(require(nodes, "/soc/serial@60000000", "current-speed")) == 115_200
    assert as_cstr(require(nodes, "/soc/serial@60000000", "status")) == "okay"

    mailbox_compat = as_cstr_list(require(nodes, "/soc/mailbox@60010000", "compatible"))
    assert "xiangui24,noc-mailbox" in mailbox_compat
    assert "xiangui24,mailbox" in mailbox_compat
    assert as_reg64(require(nodes, "/soc/mailbox@60010000", "reg")) == (0x60010000, 0x100)
    assert as_u32(require(nodes, "/soc/mailbox@60010000", "#mbox-cells")) == 1
    assert as_u32(require(nodes, "/soc/mailbox@60010000", "interrupt-parent")) == 2
    assert as_u32(require(nodes, "/soc/mailbox@60010000", "interrupts")) == 1
    assert as_cstr(require(nodes, "/soc/mailbox@60010000", "status")) == "okay"

    plic_compat = as_cstr_list(require(nodes, "/soc/plic@60080000", "compatible"))
    assert "sifive,plic-1.0.0" in plic_compat
    assert "riscv,plic0" in plic_compat
    assert as_reg64(require(nodes, "/soc/plic@60080000", "reg")) == (0x60080000, 0x211000)
    assert require(nodes, "/soc/plic@60080000", "interrupt-controller") == b""
    assert as_u32(require(nodes, "/soc/plic@60080000", "#interrupt-cells")) == 1
    assert as_u32(require(nodes, "/soc/plic@60080000", "riscv,ndev")) == 1
    assert as_u32_list(require(nodes, "/soc/plic@60080000", "interrupts-extended")) == expected_plic_interrupts_extended(args.harts)
    assert as_u32(require(nodes, "/soc/plic@60080000", "phandle")) == 2
    assert as_cstr(require(nodes, "/soc/plic@60080000", "status")) == "okay"

    sram_compat = as_cstr_list(require(nodes, "/soc/sram@60030000", "compatible"))
    assert "mmio-sram" in sram_compat
    assert "xiangui24,shared-scratchpad" in sram_compat
    assert as_reg64(require(nodes, "/soc/sram@60030000", "reg")) == (0x60030000, 0x100)
    assert as_cstr(require(nodes, "/soc/sram@60030000", "status")) == "okay"

    security_compat = as_cstr_list(require(nodes, "/soc/security@60100000", "compatible"))
    assert "xiangui24,security-subsystem" in security_compat
    assert "xiangui24,pmp-firewall" in security_compat
    assert as_reg64(require(nodes, "/soc/security@60100000", "reg")) == (0x60100000, 0x100)
    assert as_u32(require(nodes, "/soc/security@60100000", "xiangui24,num-regions")) == 8
    assert as_cstr(require(nodes, "/soc/security@60100000", "status")) == "okay"

    if args.with_gpu:
        gpu_compat = as_cstr_list(require(nodes, "/soc/gpu@60050000", "compatible"))
        assert "xiangui24,gpu-mmio" in gpu_compat
        assert "xiangui24,gpu" in gpu_compat
        assert as_reg64(require(nodes, "/soc/gpu@60050000", "reg")) == (0x60050000, 0x100)
        assert as_u32(require(nodes, "/soc/gpu@60050000", "xiangui24,num-cores")) == 16
        assert as_u32(require(nodes, "/soc/gpu@60050000", "xiangui24,program-words")) == 256
        assert as_cstr(require(nodes, "/soc/gpu@60050000", "status")) == "okay"

    assert as_cstr(require(nodes, "/soc/clint@60040000", "compatible")) == "riscv,clint0"
    assert as_reg64(require(nodes, "/soc/clint@60040000", "reg")) == (0x60040000, 0x10000)
    assert as_u32_list(require(nodes, "/soc/clint@60040000", "interrupts-extended")) == expected_clint_interrupts_extended(args.harts)
    assert as_cstr(require(nodes, "/soc/clint@60040000", "status")) == "okay"

    print(f"PASS: {path} validated as Linux SMP DTB (harts={args.harts}, dram_size={args.dram_size:#x})")


if __name__ == "__main__":
    main()
