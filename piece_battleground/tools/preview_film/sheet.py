"""Puts the pictures of a film on one sheet, each with its time, for film.sh.

    python sheet.py <folder> <out.png|jpg> <fps> [first second, 0] [pictures per second, 4] [per line, 6] [width of one, 384] [from] [to]
"""
import glob
import os
import sys

from PIL import Image, ImageDraw

folder, out, fps = sys.argv[1], sys.argv[2], float(sys.argv[3])
first, rate, cols, width, begin, end = [float(a) for a in sys.argv[4:]] + [0, 4, 6, 384, 0, 1e9][len(sys.argv) - 4:]
cols, width = int(cols), int(width)
cells, due = [], begin
for path in sorted(glob.glob(os.path.join(folder, "[0-9]*.png"))):
    time = first + int(os.path.basename(path)[:5]) / fps
    if time < due - 1e-6 or time > end + 1e-6:
        continue
    due = max(due, time - 1 / fps) + 1 / rate
    cell = Image.open(path).convert("RGB")
    cell = cell.resize((width, round(width * cell.height / cell.width)), Image.LANCZOS)
    ImageDraw.Draw(cell).text((5, 3), f"{time:.2f}", fill=(255, 255, 255), stroke_width=1, stroke_fill=(0, 0, 0))
    cells.append(cell)
tall = cells[0].height
sheet = Image.new("RGB", (cols * width, -(-len(cells) // cols) * tall))
for i, cell in enumerate(cells):
    sheet.paste(cell, (i % cols * width, i // cols * tall))
sheet.save(out)
print(out, sheet.size, len(cells))
