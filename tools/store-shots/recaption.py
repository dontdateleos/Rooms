# Puts a new caption on each framed App Store screenshot (store/screenshots/iphone-6.9-N.jpg):
# paints over the old headline band and sets the new line in Inter Display Bold, white on the
# same orange. Captions carry the words people search (Apple reads screenshot text for search).
#   python3 tools/store-shots/recaption.py
from PIL import Image, ImageDraw, ImageFont
import os
HERE = os.path.dirname(__file__); SHOTS = os.path.join(HERE, "../../store/screenshots")
FONT = "/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf"
CAPTIONS = ["Your movie & TV watchlist", "A movie diary in a few taps", "See what friends\nwatched and read",
            "Rank films, shows,\nbooks & games", "Monthly awards\nfor your film club", "Your TV tracker on\nyour Home Screen"]
SIZE = 100          # the old headlines' size, near enough; a line too wide for the picture shrinks
for n, text in enumerate(CAPTIONS, 1):
    path = os.path.join(SHOTS, f"iphone-6.9-{n}.jpg"); im = Image.open(path).convert("RGB")
    orange = im.getpixel((20, 20)); px = im.load()
    # the headline band ends where the phone's black frame starts: the first mostly dark row
    top = next(y for y in range(im.height) if sum(1 for x in range(0, im.width, 8) if sum(px[x, y]) < 150) > im.width // 8 * 0.6)
    d = ImageDraw.Draw(im); d.rectangle([0, 0, im.width, top - 14], fill=orange)
    size = SIZE
    while True:
        f = ImageFont.truetype(FONT, size); l, t, r, b = d.multiline_textbbox((0, 0), text, font=f, spacing=size * 0.22, align="center")
        if r - l <= im.width - 150 or size <= 60: break
        size -= 2
    mid = 96 + (top - 14 - 96) / 2          # the old headlines sat a little below the band's middle
    d.multiline_text(((im.width - (r - l)) / 2 - l, mid - (t + b) / 2), text, font=f, fill=(255, 255, 255), spacing=size * 0.22, align="center")
    im.save(path, quality=93, subsampling=0); print(n, text.replace("\n", " / "), size, top)
