"""Splits each clay head (ios/Native/Rooms/Resources/Heads/headN.png) into a head with no eyes
(headN-bare.png, the eyes painted over with the clay round them) and its eyes alone
(headN-eyes.png), so the app can blink and glance them. Prints each head's eye line (y, 0-1).
Needs: pip install pillow numpy opencv-python-headless"""
import sys, numpy as np, cv2
from PIL import Image

D = "ios/Native/Rooms/Resources/Heads/"
# each head's two eyes, as boxes on its 512 picture: (top, bottom, left, right)
EYES = {
    0: [(181, 196, 361, 413), (182, 196, 260, 320)], 1: [(208, 233, 309, 333), (208, 232, 362, 386)],
    2: [(312, 335, 237, 260), (311, 336, 286, 310)], 3: [(230, 255, 363, 387), (231, 255, 411, 434)],
    4: [(153, 185, 367, 399), (154, 183, 307, 337)], 5: [(212, 229, 232, 296), (214, 231, 324, 381)],
    6: [(193, 217, 275, 300), (194, 216, 221, 244)], 7: [(232, 255, 316, 339), (233, 255, 366, 389)],
    8: [(211, 225, 353, 398), (212, 226, 272, 325)], 9: [(136, 156, 290, 312), (136, 156, 339, 361)],
    10: [(208, 223, 168, 222), (210, 224, 89, 136)], 11: [(236, 259, 294, 318), (237, 259, 245, 268)],
    12: [(166, 190, 385, 408), (167, 190, 336, 360)], 13: [(246, 269, 228, 251), (247, 269, 279, 302)],
    14: [(304, 318, 362, 409), (305, 318, 285, 336)], 15: None,
}

def eyes15(a):
    # the stack's eyes are light on dark clay
    g = a[..., :3].sum(-1)
    m = (g > 560) & (a[..., 3] > 200)
    m[:150] = False; m[260:] = False; m[:, :150] = False; m[:, 370:] = False
    n, lab, st, _ = cv2.connectedComponentsWithStats(m.astype(np.uint8))
    big = sorted(range(1, n), key=lambda k: -st[k, 4])[:2]
    return [(st[k, 1], st[k, 1] + st[k, 3], st[k, 0], st[k, 0] + st[k, 2]) for k in big]

for i in range(16):
    a = np.array(Image.open(f"{D}head{i}.png").convert("RGBA"))
    boxes = EYES[i] or eyes15(a)
    g = a[..., :3].astype(int).sum(-1)
    mask = np.zeros(a.shape[:2], np.uint8)
    for (t, b, l, r) in boxes:
        box = np.zeros_like(mask); box[t - 3:b + 3, l - 3:r + 3] = 1
        if EYES[i]: ink = g < 300
        else: ink = g > 420
        mask |= (box & ink).astype(np.uint8)
    hole = cv2.dilate(mask, np.ones((5, 5), np.uint8), iterations=2)
    bgr = cv2.cvtColor(a[..., :3], cv2.COLOR_RGB2BGR)
    bare = cv2.cvtColor(cv2.inpaint(bgr, hole, 9, cv2.INPAINT_TELEA), cv2.COLOR_BGR2RGB)
    out = a.copy(); out[..., :3] = bare
    Image.fromarray(out).save(f"{D}head{i}-bare.png", optimize=True)
    soft = cv2.GaussianBlur(cv2.dilate(mask, np.ones((3, 3), np.uint8)).astype(np.float32), (5, 5), 0)
    eyes = a.copy(); eyes[..., 3] = (np.clip(soft * 1.6, 0, 1) * 255).astype(np.uint8)
    eyes[eyes[..., 3] == 0] = 0
    Image.fromarray(eyes).save(f"{D}head{i}-eyes.png", optimize=True)
    ys = [(t + b) / 2 for (t, b, l, r) in boxes]
    print(i, round(sum(ys) / len(ys) / 512, 3), boxes if not EYES[i] else "")
