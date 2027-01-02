"""Prints each head (ios/Native/Rooms/Resources/Heads/headN-bare.png and -eyes.png) as a small
stamp: zoomed in on the face, in halftone dots that fill a rough-edged square. Two white layers,
headN-stamp.png and headN-stampeyes.png, tinted in the app (Stamp in Paper.swift).
Run from the repo's root. Needs: pip install pillow numpy scipy"""
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, zoom
from scipy.sparse import coo_matrix
from scipy.sparse.linalg import spsolve

D = "ios/Native/Rooms/Resources/Heads/"
N, R, OUT = 900, 420, 132

def inflate(m):
    """a flat shape blown up like a balloon, so it can be lit"""
    n = 150
    s = np.pad(np.asarray(Image.fromarray((m * 255).astype(np.uint8)).resize((n, n), Image.LANCZOS)) > 127, 1)
    k = s.sum(); ix = -np.ones(s.shape, int); ix[s] = np.arange(k); y, x = np.nonzero(s)
    r, c, v = [np.arange(k)], [np.arange(k)], [np.full(k, 4.0)]
    for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
        j = ix[y + dy, x + dx]; g = j >= 0
        r.append(np.arange(k)[g]); c.append(j[g]); v.append(np.full(g.sum(), -1.0))
    h = np.zeros(s.shape)
    h[s] = spsolve(coo_matrix((np.concatenate(v), (np.concatenate(r), np.concatenate(c))), (k, k)).tocsr(), np.ones(k))
    return np.sqrt(np.maximum(h[1:-1, 1:-1], 0))

def shade(m, light):
    h = gaussian_filter(inflate(m), 1.6) * 1.25
    gy, gx = np.gradient(h); nz = 1 / np.sqrt(gx**2 + gy**2 + 1); l = np.array(light) / np.linalg.norm(light)
    d = np.clip((-gx * l[0] - gy * l[1] + l[2]) * nz, 0, 1)
    rim = np.clip((gx * .75 - gy * .2) * nz - .55, 0, 1) * .9
    return np.clip(zoom(np.clip(d**1.35 * 1.02 + rim * .55 + .03, 0, 1), N / 150, order=3), 0, 1)

def dots(a, rng, p=20, soft=.13):
    y, x = np.mgrid[:R, :R]; t = np.pi / 4
    u, v = (x * np.cos(t) + y * np.sin(t)) * 2 * np.pi / p, (-x * np.sin(t) + y * np.cos(t)) * 2 * np.pi / p
    s = (np.cos(u) + np.cos(v)) / 4 + .5 + rng.normal(0, .05, a.shape)
    return np.clip((a - (1 - s) * .94 - .03) / soft + .5, 0, 1)

def size(a, n):
    return np.clip(np.asarray(Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((n, n), Image.LANCZOS)) / 255, 0, 1)

def save(a, name):
    a = size(a, OUT); o = np.full((OUT, OUT, 4), 255, np.uint8); o[..., 3] = (a * 255).astype(np.uint8)
    Image.fromarray(o).save(D + name, optimize=True)

for i in range(16):
    rng = np.random.default_rng(i)
    m, e = (np.asarray(Image.open(f"{D}head{i}-{k}.png").convert("RGBA").resize((N, N), Image.LANCZOS))[..., 3] / 255 for k in ("bare", "eyes"))
    yy, xx = np.nonzero(e > .5); mx = np.nonzero(m > .5)[1]
    ex, ey, mid = xx.mean(), yy.mean(), (mx.min() + mx.max()) / 2
    f = -1 if ex >= mid - 12 else 1   # lit from behind the face, so the eyes sit in the ink
    d = shade(m, (f * .5, -.55, .67))
    w = int(np.clip((xx.max() - xx.min()) * 2.75, 330, 470))
    x0, y0 = int(np.clip(ex - w / 2 + f * w * .1, 0, N - w)), int(np.clip(ey - w * .42, 0, N - w))
    cut = (slice(y0, y0 + w), slice(x0, x0 + w))
    M, E, L = size(m[cut], R), np.clip((size(e[cut], R) - .4) * 6, 0, 1), size(d[cut], R)
    lo, hi = np.percentile(L[M > .5], [4, 96])
    ink = .34 + .62 * (1 - np.clip((L - lo) / (hi - lo + 1e-6), 0, 1))
    halo = np.clip(gaussian_filter(E, 16) * 2.2, 0, 1)
    ink = np.maximum(ink, .62 * halo + ink * (1 - halo))
    y, x = np.mgrid[:R, :R]; edge = np.minimum(np.minimum(x, y), np.minimum(R - 1 - x, R - 1 - y))
    q = np.clip((edge - 5 + gaussian_filter(rng.normal(0, 1, (R, R)), 1.4) * 9) / 3, 0, 1)
    save(np.maximum(dots(np.where(M > .5, ink, .2), rng), .16) * q * (1 - E), f"head{i}-stamp.png")
    save(E * q, f"head{i}-stampeyes.png")
