#!/usr/bin/env python3
"""Build a modern ICNS container from an Apple-style .iconset directory."""

from pathlib import Path
import struct
import sys


ICONS = (
    (b"icp4", "icon_16x16.png"),
    (b"icp5", "icon_32x32.png"),
    (b"icp6", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
)


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: make_icns.py <AppIcon.iconset> <AppIcon.icns>")

    iconset = Path(sys.argv[1])
    output = Path(sys.argv[2])
    chunks: list[bytes] = []
    for icon_type, filename in ICONS:
        data = (iconset / filename).read_bytes()
        chunks.append(icon_type + struct.pack(">I", len(data) + 8) + data)

    body = b"".join(chunks)
    output.write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)


if __name__ == "__main__":
    main()
