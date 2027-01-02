"""model sheet: python3 planche.py <folder of the views> <out.jpg>"""
import sys
from PIL import Image, ImageDraw, ImageFont
D, out = sys.argv[1:3]
f = lambda s: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", s)
im = lambda i, w: (lambda a: a.crop((a.width // 2 - int(a.height * w / 2), 0, a.width // 2 + int(a.height * w / 2), a.height)))(Image.open(f"{D}/{i:04d}.jpg"))
S = Image.new("RGB", (2400, 1500), "#7f8aa8")
d = ImageDraw.Draw(S)
R = [[(0, "FACE"), (1, "3/4"), (2, "PROFIL"), (3, "DOS"), (4, "SANS LE NUAGE")], [(5, "TÊTE"), (6, "TÊTE 3/4"), (7, "CICATRICE"), (8, "SHORT ET SANDALES"), (9, "CHAPEAU")]]
for y, (row, h) in enumerate(zip(R, (900, 600))):
    for x, (i, n) in enumerate(row):
        S.paste(im(i, 480 / h).resize((480, h), Image.LANCZOS), (x * 480, y * 900))
        w, Y = d.textlength(n, font=f(22)) / 2 + 16, y * 900 + h - 26
        d.rounded_rectangle((x * 480 + 240 - w, Y - 17, x * 480 + 240 + w, Y + 17), 17, fill="#1b1f33")
        d.text((x * 480 + 240, Y), n, font=f(22), fill="#ffffff", anchor="mm")
S.save(out, quality=93)
