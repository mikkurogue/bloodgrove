"""Draws tools/icon.ico and tools/icon.png. Only needed again if the icon changes. Needs Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw

S = 1024
im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(im)
INK, RED, DEEP = (18, 17, 22, 255), (190, 38, 30, 255), (120, 18, 20, 255)
BONE, SHADE, IRON, DARK, BEARD, FIRE = (238, 226, 200, 255), (196, 178, 146, 255), (142, 150, 164, 255), (92, 98, 112, 255), (214, 104, 34, 255), (168, 70, 22, 255)

d.rounded_rectangle((16, 16, S - 16, S - 16), 190, fill=INK)
d.ellipse((92, 92, S - 92, S - 92), fill=RED)
d.pieslice((92, 92, S - 92, S - 92), 90, 270, fill=DEEP)
for flip in (False, True):
    m = (lambda p: [(S - x, y) for x, y in p]) if flip else (lambda p: p)
    horn, rim = (SHADE, DARK) if flip else (BONE, IRON)
    d.polygon(m([(330, 470), (210, 440), (120, 330), (104, 170), (190, 262), (300, 330), (372, 372)]), fill=horn)
    d.polygon(m([(512, 260), (380, 300), (316, 420), (304, 560), (512, 560)]), fill=rim)
    d.polygon(m([(512, 640), (330, 560), (316, 700), (380, 840), (512, 930)]), fill=FIRE if flip else BEARD)
d.polygon([(330, 560), (694, 560), (668, 660), (356, 660)], fill=(226, 172, 136, 255))
d.polygon([(300, 520), (724, 520), (724, 590), (300, 590)], fill=(196, 158, 62, 255))
d.polygon([(484, 300), (540, 300), (556, 700), (512, 740), (468, 700)], fill=(214, 178, 84, 255))
for x in (414, 610):
    d.polygon([(x - 44, 604), (x + 44, 604), (x + 28, 640), (x - 28, 640)], fill=INK)
here = Path(__file__).parent
im.resize((256, 256), Image.LANCZOS).save(here / "icon.png")
im.save(here / "icon.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
