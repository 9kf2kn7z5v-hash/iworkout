#!/usr/bin/env python3
"""Prépare les icônes au choix : prolonge les couleurs jusqu'aux coins (iOS applique son propre masque)
et écrit les catalogues communs à l'iPhone et à la montre. Usage : python3 scripts/prepare-app-icons.py (numpy et ImageMagick requis)
Les originaux sont dans Brand/icones. La première icône est celle par défaut."""
import json, pathlib, subprocess
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ROOT = pathlib.Path(__file__).resolve().parent.parent
NAMES = ["Sentier", "Cardio", "Elan", "Horizon", "Ruban", "Stade", "Empreinte",
         "Pulsation", "Foulee", "Vague", "Piste", "Basket", "Rythme",
         "Initiales", "Coureur", "Marine", "Semelle", "Signal", "Sommet", "Anneau", "Orbite",
         "Jade", "Tempo", "Aurore", "Braise", "Encre",
         "Initiales3D", "Coureur3D", "Marine3D", "Semelle3D", "Signal3D", "Sommet3D", "Anneau3D", "Orbite3D"]
# Dessins sans cadre arrondi, déjà pleins jusqu'aux bords : contour du motif (gauche, haut, droite, bas).
FULL = {"Initiales3D": (223, 314, 1053, 869), "Coureur3D": (195, 223, 1041, 932), "Marine3D": (229, 340, 1031, 907),
        "Semelle3D": (191, 346, 1050, 900), "Signal3D": (111, 313, 1140, 908), "Sommet3D": (160, 249, 1122, 997),
        "Anneau3D": (192, 185, 1055, 1060), "Orbite3D": (201, 297, 1050, 935)}
N, CROP, RADIUS = 1024, 24, 262
ICONS, PREVIEWS = ROOT / "AppIcons.xcassets", ROOT / "iOS/Assets.xcassets"
INFO = {"author": "xcode", "version": 1}


def valid():
    """Carré arrondi, un peu à l'intérieur du dessin : au-delà, la couleur est prolongée."""
    y, x = np.mgrid[0:N, 0:N] + 0.5
    half, inset = N / 2, 10
    dx = np.maximum(np.abs(x - half) - (half - inset - RADIUS), 0)
    dy = np.maximum(np.abs(y - half) - (half - inset - RADIUS), 0)
    return (np.hypot(dx, dy) <= RADIUS).astype(np.float32)


def extend(image, mask):
    """Remplissage par pyramide : chaque pixel manquant prend la couleur moyenne la plus proche."""
    levels = [(image * mask[..., None], mask)]
    while levels[-1][1].shape[0] > 1:
        c, w = levels[-1]
        half = lambda a: a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2]
        c, w = half(c), half(w)
        k = np.minimum(w, 1) / np.maximum(w, 1e-6)
        levels.append((c * k[..., None], np.minimum(w, 1)))
    out = levels[-1][0]
    for c, w in reversed(levels[:-1]):
        up = out.repeat(2, 0).repeat(2, 1)
        for axis in (0, 1):
            up = (np.roll(up, 1, axis) + 2 * up + np.roll(up, -1, axis)) / 4 if up.shape[0] > 8 else up
        out = c + (1 - w[..., None]) * up
    return out


def write(folder, name, content):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps(content, indent=2) + "\n")
    return folder / name


def frame(left, top, right, bottom, size=1254, margin=4):
    """Carré centré sur le motif, qui en occupe les trois quarts, sans sortir de l'image."""
    side = min(size - 2 * margin, round(max(right - left, bottom - top) / 0.76))
    x, y = (min(size - margin - side, max(margin, round((a + b - side) / 2))) for a, b in ((left, right), (top, bottom)))
    return ["-crop", f"{side}x{side}+{x}+{y}", "+repage", "-filter", "Lanczos"]


def make(index_name):
    index, name = index_name
    source = ROOT / f"Brand/icones/{index + 1:02d}-{name}.webp"
    if name in FULL:
        base, data = ["magick", str(source)] + frame(*FULL[name]), None
    else:
        raw = subprocess.run(["magick", str(source), "-depth", "8", "rgb:-"], check=True, capture_output=True).stdout
        image = np.frombuffer(raw, np.uint8).reshape(N, N, 3).astype(np.float32)
        data = np.clip(extend(image, valid()) + 0.5, 0, 255).astype(np.uint8).tobytes()
        base = ["magick", "-size", f"{N}x{N}", "-depth", "8", "rgb:-", "-shave", f"{CROP}x{CROP}", "-filter", "Lanczos"]
    icon = "AppIcon" if index == 0 else f"AppIcon-{name}"
    path = write(ICONS / f"{icon}.appiconset", "icon.png", {"images": [
        {"filename": "icon.png", "idiom": "universal", "platform": platform, "size": "1024x1024"}
        for platform in ("ios", "watchos")], "info": INFO})
    subprocess.run(base + ["-resize", "1024x1024", "-strip", f"PNG24:{path}"], input=data, check=True)
    path = write(PREVIEWS / f"IconPreview-{name}.imageset", "preview.png", {
        "images": [{"filename": "preview.png", "idiom": "universal"}], "info": INFO})
    subprocess.run(base + ["-resize", "288x288", "-strip", f"PNG24:{path}"], input=data, check=True)


with ThreadPoolExecutor(4) as pool:
    list(pool.map(make, enumerate(NAMES)))
