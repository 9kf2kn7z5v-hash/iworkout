#!/usr/bin/env python3
"""Dessine l'icône Encre : un coureur en lames crème dans les couloirs d'une piste, sur bleu nuit quadrillé.
Dessin original. Usage : python3 scripts/draw-ink-icon.py (numpy et ImageMagick requis), puis prepare-app-icons.py."""
import pathlib, subprocess
import numpy as np

OUT = pathlib.Path(__file__).resolve().parent.parent / "Brand/icones/26-Encre.webp"
N, K = 2048, 2.0
y, x = np.mgrid[0:N, 0:N].astype(np.float32) / K + 0.25
NIGHT, CREAM, STEEL, PALE = (np.array(c, np.float32) for c in ((18, 36, 54), (253, 245, 229), (79, 125, 163), (211, 231, 247)))


def cover(d):
    """Part du pixel couverte par une forme, à partir de la distance à son bord."""
    return np.clip(0.5 - d * K, 0, 1)[..., None]


def blade(points, widths):
    """Lame : une courbe lisse par les points, d'épaisseur variable."""
    p, t = np.array(points, float), np.linspace(0, 1, 160)
    n = len(p) - 1
    out = np.zeros((160, 2))
    from math import comb
    for i in range(n + 1):
        out += (comb(n, i) * t**i * (1 - t) ** (n - i))[:, None] * p[i]
    r = np.interp(t, np.linspace(0, 1, len(widths)), widths)
    # Épaisseur adoucie : sans cela, chaque changement marque un angle sur le contour.
    for _ in range(14):
        r[1:-1] = (np.convolve(np.pad(r, 6, mode="edge"), np.ones(13) / 13, "valid"))[1:-1]
    d = np.full((N, N), 1e9, np.float32)
    for (cx, cy), radius in zip(out, r):
        np.minimum(d, np.hypot(x - cx, y - cy) - radius, out=d)
    return d


def oval(half_w, half_h):
    dy = np.maximum(np.abs(y - 512) - (half_h - half_w), 0)
    return np.hypot(x - 512, dy) - half_w


image = np.broadcast_to(NIGHT, (N, N, 3)).copy()
paint = lambda color, a: image.__iadd__((color - image) * a)
step = 64
grid = np.minimum(np.abs((x - 512 + step / 2) % step - step / 2), np.abs((y - 512 + step / 2) % step - step / 2)) - 1.3
paint(STEEL, cover(grid) * 0.2)
paint(STEEL, cover(oval(372, 452)))
for inset in (30, 62, 94):
    paint(CREAM, cover(np.abs(oval(372 - inset, 452 - inset)) - 3.2))
paint(NIGHT, cover(oval(250, 330)))

runner = np.minimum.reduce([
    np.hypot(x - 604, y - 318) - 48,                                                # tête
    blade([(352, 498), (420, 372), (520, 372), (590, 440)], [2, 25, 35, 30]),       # bras arrière et épaules
    blade([(576, 432), (560, 520), (470, 590), (446, 680), (366, 772)], [32, 40, 34, 26, 2]),  # buste, jambe d'appui
    blade([(572, 436), (610, 560), (680, 540), (716, 420)], [26, 24, 20, 2]),       # bras avant
    blade([(500, 566), (640, 560), (760, 620), (590, 690), (566, 792)], [30, 34, 32, 24, 2]),  # jambe avant
])
paint(CREAM, cover(runner))
data = np.clip(image + 0.5, 0, 255).astype(np.uint8).tobytes()
subprocess.run(["magick", "-size", f"{N}x{N}", "-depth", "8", "rgb:-", "-resize", "1024x1024", "-define", "webp:lossless=true", str(OUT)], input=data, check=True)
