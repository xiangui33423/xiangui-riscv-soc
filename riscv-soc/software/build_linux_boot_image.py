#!/usr/bin/env python3
import argparse
from pathlib import Path


def parse_int(text: str) -> int:
    return int(text, 0)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dram-base", type=parse_int, required=True)
    ap.add_argument("--out-bin", type=Path, required=True)
    ap.add_argument("--out-hex", type=Path, required=True)
    ap.add_argument(
        "--component",
        action="append",
        nargs=2,
        metavar=("ADDR", "FILE"),
        required=True,
        help="Place FILE at physical address ADDR",
    )
    args = ap.parse_args()

    placements: list[tuple[int, Path, bytes]] = []
    max_end = 0
    for addr_text, file_text in args.component:
        addr = parse_int(addr_text)
        path = Path(file_text)
        data = path.read_bytes()
        offset = addr - args.dram_base
        if offset < 0:
            raise SystemExit(f"component {path} at {addr:#x} is below dram base {args.dram_base:#x}")
        placements.append((offset, path, data))
        max_end = max(max_end, offset + len(data))

    placements.sort(key=lambda item: item[0])
    for idx in range(1, len(placements)):
        prev_off, prev_path, prev_data = placements[idx - 1]
        cur_off, cur_path, _ = placements[idx]
        if cur_off < prev_off + len(prev_data):
            raise SystemExit(
                f"component overlap detected: {prev_path} and {cur_path}"
            )

    image = bytearray(max_end)
    for offset, path, data in placements:
        end = offset + len(data)
        image[offset:end] = data
        print(f"placed {path} size={len(data)} offset={offset:#x} addr={(args.dram_base + offset):#x}")

    args.out_bin.write_bytes(image)
    with args.out_hex.open("w") as f:
        for b in image:
            f.write(f"{b:02x}\n")
    print(f"wrote {args.out_bin} ({len(image)} bytes)")
    print(f"wrote {args.out_hex}")


if __name__ == "__main__":
    main()
