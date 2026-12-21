#!/usr/bin/env python3
import struct
import sys
from pathlib import Path

MAGIC = b"\xd0\x0d\xfe\xed"
CHUNK_SIZE = 4 * 1024 * 1024
OVERLAP = 16 * 1024 * 1024


def carve_dtbs(kernel_path: Path, out_dir: Path) -> int:
    out_dir.mkdir(parents=True, exist_ok=True)
    count = 0

    with kernel_path.open("rb") as f:
        buf = b""
        while True:
            chunk = f.read(CHUNK_SIZE)
            if not chunk and not buf:
                break

            data = buf + chunk
            pos = 0
            while True:
                idx = data.find(MAGIC, pos)
                if idx == -1:
                    break
                if idx + 8 <= len(data):
                    size = struct.unpack(">I", data[idx + 4 : idx + 8])[0]
                    if 64 <= size <= OVERLAP and idx + size <= len(data):
                        blob_path = out_dir / f"kernel.dtb.{count}"
                        blob_path.write_bytes(data[idx : idx + size])
                        count += 1
                        pos = idx + size
                        continue
                pos = idx + 4

            if not chunk:
                break

            keep = min(len(data), OVERLAP)
            buf = data[-keep:]

    return count


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: carve_dtb.py <kernel_file> <out_dir>", file=sys.stderr)
        return 2

    kernel_path = Path(sys.argv[1])
    out_dir = Path(sys.argv[2])

    if not kernel_path.is_file():
        return 0

    count = carve_dtbs(kernel_path, out_dir)
    return 0 if count > 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
