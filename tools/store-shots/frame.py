# Frames the six raw pictures from the "Native store screenshots" workflow for the App Store:
# each on the listing's orange in a dark phone edge, 1320×2868, running off the bottom.
# recaption.py then writes the captions in the band above.
#   python3 tools/store-shots/frame.py <folder with the six raw pictures> [out folder]
from PIL import Image, ImageDraw
import os, sys
W, H, TOP = 1320, 2868, 506
SCREEN, EDGE = 1150, 22
raw = sys.argv[1]
out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../store/screenshots")
# the store's order, by the names the workflow gives them
ORDER = ["home", "log", "feed", "ranked", "awards", "widgets"]
names = [f"{n}.jpg" for n in ORDER]
gone = [n for n in names if not os.path.exists(os.path.join(raw, n))]
if gone: sys.exit(f"missing from {raw}: {', '.join(gone)}")
os.makedirs(out, exist_ok=True)
for n, name in enumerate(names, 1):
    im = Image.new("RGB", (W, H), (0xFF, 0x5A, 0x1F))
    s = Image.open(os.path.join(raw, name)).convert("RGB")
    if max(hi for _, hi in s.getextrema()) < 60: sys.exit(f"{name} is black: take it again")
    s = s.resize((SCREEN, round(s.height * SCREEN / s.width)), Image.LANCZOS)
    x = (W - SCREEN) // 2
    edge = Image.new("L", (SCREEN + 2 * EDGE, H - TOP + 200), 0)
    ImageDraw.Draw(edge).rounded_rectangle([0, 0, edge.width - 1, edge.height - 1], radius=150, fill=255)
    im.paste((17, 17, 17), (x - EDGE, TOP), edge)
    mask = Image.new("L", s.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, s.width - 1, s.height + 300], radius=130, fill=255)
    im.paste(s, (x, TOP + EDGE), mask)
    im.save(os.path.join(out, f"iphone-6.9-{n}.jpg"), quality=92); print(n, name)
