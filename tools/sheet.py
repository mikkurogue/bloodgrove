"""Puts pictures side by side: python tools/sheet.py out.png cols width a.png b.png ..."""
import sys
from PIL import Image
out, cols, width, names = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4:]
ims = [Image.open(n).convert("RGB") for n in names]
w = width // cols
h = w * ims[0].height // ims[0].width
sheet = Image.new("RGB", (w * cols, h * ((len(ims) + cols - 1) // cols)))
for i, im in enumerate(ims):
    sheet.paste(im.resize((w, h), Image.LANCZOS), (i % cols * w, i // cols * h))
sheet.save(out)
