#!/usr/bin/env python3
"""NetCord logo generator.

The UI is a monochrome terminal: black, paper white, one faint grid. The mark is
the sibling of WarpCord's pixel "W" -- a blocky white "N" on the same 9x9 grid,
drawn cell by cell so it stays crisp at 256, 64, 32 and 16 px.

    python netcord/tools/make-logo.py             # 32/64/256 png + ico + svg
    python netcord/tools/make-logo.py --all       # plus 16/24/48/128/512
    python netcord/tools/make-logo.py --preview out.png
"""

from __future__ import annotations

import argparse
import os
import struct
from io import BytesIO

from PIL import Image, ImageDraw

SIZE = 256          # master canvas
CELL = 24           # one grid cell in the master
OFFSET = 20         # outer margin, same as WarpCord's mark
GRID = 9            # 9x9 cells: 20 + 9*24 + 20 = 256
WHITE = (246, 246, 246)
GRID_LINE = (24, 24, 24)
BLACK = (0, 0, 0)

# The glyph. Vertical bars plus a two-cell diagonal, so the stroke reads as a
# connected beam instead of a dotted staircase when the UI scales it down.
CELLS = set()
for _r in range(GRID):
    CELLS.add((0, _r))
    CELLS.add((8, _r))
for _r in range(0, GRID - 1):
    CELLS.add((_r, _r))
    CELLS.add((_r + 1, _r))
CELLS.add((8, 8))


def render(size: int = SIZE, grid: bool = True) -> Image.Image:
    img = Image.new("RGB", (size, size), BLACK)
    draw = ImageDraw.Draw(img)

    scale = size / SIZE
    cell = CELL * scale
    offset = OFFSET * scale
    width = max(1, int(round(scale)))

    # The faint grid is a large-size detail. Below ~128 px it would turn the
    # black field into a checkerboard, so small icons get the bare glyph.
    if grid:
        for k in range(GRID + 1):
            p = offset + k * cell
            draw.line([(p, offset), (p, offset + GRID * cell - 1)], fill=GRID_LINE, width=width)
            draw.line([(offset, p), (offset + GRID * cell - 1, p)], fill=GRID_LINE, width=width)

    # white cells cover the grid lines underneath them
    for (column, row) in CELLS:
        x = offset + column * cell
        y = offset + row * cell
        draw.rectangle([x, y, x + cell - 1, y + cell - 1], fill=WHITE)
    return img


def scaled(size: int) -> Image.Image:
    if size >= SIZE:
        return render(size)
    if size == 128:
        return render(SIZE).resize((128, 128), Image.Resampling.NEAREST)
    # Pixel letters snap badly to a fractional grid; small sizes come from a
    # grid-free master so 16/32/64 stay crisp and quiet.
    master = render(SIZE, grid=False)
    if SIZE % size == 0:
        return master.resize((size, size), Image.Resampling.NEAREST)
    return master.resize((size, size), Image.Resampling.LANCZOS)


def png_bytes(img: Image.Image) -> bytes:
    buf = BytesIO()
    img.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def write_ico(path: str, sizes) -> None:
    blobs = [png_bytes(scaled(size)) for size in sizes]
    header = struct.pack("<HHH", 0, 1, len(sizes))
    offset = 6 + 16 * len(sizes)
    directory = b""
    payload = b""
    for size, data in zip(sizes, blobs):
        directory += struct.pack(
            "<BBBBHHII",
            0 if size >= 256 else size,
            0 if size >= 256 else size,
            0, 0, 1, 32, len(data), offset)
        offset += len(data)
        payload += data
    with open(path, "wb") as fh:
        fh.write(header + directory + payload)


def svg_mark() -> str:
    rects = []
    for (column, row) in sorted(CELLS, key=lambda c: (c[1], c[0])):
        x = OFFSET + column * CELL
        y = OFFSET + row * CELL
        rects.append(f'  <rect x="{x}" y="{y}" width="{CELL}" height="{CELL}" fill="#F6F6F6"/>')
    lines = []
    for k in range(GRID + 1):
        p = OFFSET + k * CELL
        span = GRID * CELL
        lines.append(f'  <line x1="{p}" y1="{OFFSET}" x2="{p}" y2="{OFFSET + span}" stroke="#181818"/>')
        lines.append(f'  <line x1="{OFFSET}" y1="{p}" x2="{OFFSET + span}" y2="{p}" stroke="#181818"/>')
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        '  <rect width="256" height="256" fill="#000000"/>\n'
        + "\n".join(lines) + "\n"
        + "\n".join(rects) + "\n"
        "</svg>\n"
    )


def preview(path: str) -> None:
    sizes = (256, 64, 32, 16)
    pad = 24
    width = sum(sizes) + pad * (len(sizes) + 1)
    sheet = Image.new("RGB", (width, 256 + 64), (11, 11, 11))
    draw = ImageDraw.Draw(sheet)
    x = pad
    for size in sizes:
        sheet.paste(scaled(size), (x, 20 + (256 - size) // 2))
        draw.text((x, 296), f"{size} px", fill=(200, 200, 200))
        x += size + pad
    sheet.save(path)
    print("preview:", os.path.abspath(path))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "..", "gui", "assets"))
    args = ap.parse_args()

    if args.preview:
        preview(args.preview)
        return

    out = os.path.abspath(args.out)
    os.makedirs(out, exist_ok=True)

    write_ico(os.path.join(out, "netcord.ico"), [16, 32, 48, 64, 256])
    sizes = (16, 24, 32, 48, 64, 128, 256, 512) if args.all else (32, 64, 256)
    for size in sizes:
        scaled(size).save(os.path.join(out, f"netcord-{size}.png"))
    scaled(512).save(os.path.join(out, "netcord-512.png"))
    with open(os.path.join(out, "netcord.svg"), "w", encoding="utf-8") as fh:
        fh.write(svg_mark())
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
