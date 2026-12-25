#!/usr/bin/env python3
"""Prépare les icônes au choix : prolonge les couleurs jusqu'aux coins (iOS applique son propre masque)
et écrit les catalogues iOS et watchOS. Usage : python3 scripts/prepare-app-icons.py (numpy et ImageMagick requis)
Les originaux sont dans Brand/icones. La première icône est celle par défaut, et celle de la montre."""
import json, pathlib, subprocess
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ROOT = pathlib.Path(__file__).resolve().parent.parent
NAMES = ["Sentier", "Cardio", "Elan", "Horizon", "Ruban", "Stade", "Empreinte",
         "Pulsation", "Foulee", "Vague", "Piste", "Basket", "Rythme",
         "Initiales", "Coureur", "Marine", "Semelle", "Signal", "Sommet", "Anneau", "Orbite"]
N, CROP, RADIUS = 1024, 24, 262
IOS, WATCH = ROOT / "iOS/Assets.xcassets", ROOT / "Watch/WatchApp/Assets.xcassets"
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


def make(index_name):
    index, name = index_name
    source = ROOT / f"Brand/icones/{index + 1:02d}-{name}.webp"
    raw = subprocess.run(["magick", str(source), "-depth", "8", "rgb:-"], check=True, capture_output=True).stdout
    image = np.frombuffer(raw, np.uint8).reshape(N, N, 3).astype(np.float32)
    data = np.clip(extend(image, valid()) + 0.5, 0, 255).astype(np.uint8).tobytes()
    base = ["magick", "-size", f"{N}x{N}", "-depth", "8", "rgb:-", "-shave", f"{CROP}x{CROP}", "-filter", "Lanczos"]
    icon = "AppIcon" if index == 0 else f"AppIcon-{name}"
    targets = [(IOS, "ios")] + ([(WATCH, "watchos")] if index == 0 else [])
    for catalog, platform in targets:
        path = write(catalog / f"{icon}.appiconset", "icon.png", {"images": [
            {"filename": "icon.png", "idiom": "universal", "platform": platform, "size": "1024x1024"}], "info": INFO})
        subprocess.run(base + ["-resize", "1024x1024", "-strip", f"PNG24:{path}"], input=data, check=True)
    path = write(IOS / f"IconPreview-{name}.imageset", "preview.png", {
        "images": [{"filename": "preview.png", "idiom": "universal"}], "info": INFO})
    subprocess.run(base + ["-resize", "288x288", "-strip", f"PNG24:{path}"], input=data, check=True)


with ThreadPoolExecutor(4) as pool:
    list(pool.map(make, enumerate(NAMES)))
