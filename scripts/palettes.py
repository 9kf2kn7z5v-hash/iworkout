#!/usr/bin/env python3
"""Calcule les couleurs des thèmes de iOS/AppLook.swift (`AppPalette.table`).

Chaque thème est une seule teinte. Les clartés sont les mêmes partout (espace OKLCH) : passer d'un thème à
l'autre change l'ambiance, jamais la lisibilité. Les valeurs sont écrites en Display P3, comme `IWTheme.dynamic`.
Le script refuse une palette dont un texte passerait sous 4,5:1.
"""
import math

# teinte, saturation de l'accent en clair puis en sombre, clarté de l'accent en clair, seconde teinte du fond liquide
THEMES = {
    "classique": (262, 0.215, 0.130, 0.55, 225),
    "orchidee": (318, 0.205, 0.140, 0.54, 285),
    "lagon": (222, 0.125, 0.120, 0.53, 190),
    "menthe": (178, 0.110, 0.130, 0.52, 215),
    "foret": (153, 0.140, 0.150, 0.52, 185),
    "citron": (122, 0.140, 0.190, 0.52, 150),
    "corail": (38, 0.195, 0.140, 0.57, 12),
    "indigo": (284, 0.220, 0.130, 0.53, 250),
}


def linear_p3(light, chroma, hue):
    a, b = chroma * math.cos(math.radians(hue)), chroma * math.sin(math.radians(hue))
    l, m, s = [(light + x * a + y * b) ** 3 for x, y in ((0.3963377774, 0.2158037573), (-0.1055613458, -0.0638541728), (-0.0894841775, -1.2914855480))]
    r, g, b = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    return 0.8224621 * r + 0.1775380 * g, 0.0331942 * r + 0.9668058 * g, 0.0170827 * r + 0.0723974 * g + 0.9105199 * b


def color(light, chroma, hue):
    """Couleur la plus proche que l'écran sait montrer : la saturation baisse, jamais la clarté."""
    while True:
        rgb = linear_p3(light, chroma, hue)
        if min(rgb) >= -0.0005 and max(rgb) <= 1.0005:
            break
        chroma -= 0.002
    encode = lambda x: 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055
    return sum(round(255 * encode(min(1, max(0, x)))) << shift for x, shift in zip(rgb, (16, 8, 0)))


def luminance(value):
    decode = lambda x: x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
    return sum(k * decode((value >> shift & 255) / 255) for k, shift in ((0.2289746, 16), (0.6917385, 8), (0.0792869, 0)))


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def tone(light, dark):
    return f"Tone(0x{light:06X}, 0x{dark:06X})"


# Thèmes à deux teintes : accent (teinte, saturations, clarté), teinte et saturation des neutres,
# lumière du haut, seconde lumière, tracé. « graphite » n'a presque pas de couleur.
DUOS = {
    "crepuscule": ((300, 0.190, 0.125, 0.52), (305, 0.012), (52, 0.085), (300, 0.080), 40),
    "cerisier": ((358, 0.190, 0.120, 0.55), (0, 0.013), (355, 0.075), (70, 0.060), 5),
    "boreale": ((172, 0.115, 0.140, 0.50), (255, 0.012), (165, 0.075), (295, 0.070), 165),
    "dune": ((45, 0.135, 0.105, 0.52), (70, 0.014), (72, 0.048), (40, 0.045), 40),
    "or": ((82, 0.110, 0.125, 0.52), (85, 0.008), (84, 0.048), (60, 0.030), 75),
    "graphite": ((265, 0.012, 0.004, 0.30), (265, 0.003), (265, 0.012), (265, 0.006), None),
}


def check(name, c):
    for index in (0, 1):
        for text in ("accent", "text", "secondary"):
            for ground in ("background", "surface"):
                ratio = contrast(c[text][index], c[ground][index])
                assert ratio >= 4.5, (name, text, ground, index, ratio)


def show(name, c, duo):
    check(name, c)
    print(f"        .{name}: Colors(")
    print("            " + ", ".join(f"{k}: {tone(*c[k])}" for k in ("accent", "background", "surface", "text")) + ",")
    print("            " + ", ".join(f"{k}: {tone(*c[k])}" for k in ("secondary", "separator", "route", "glow", "aura")) + (", isDuo: true" if duo else "") + "),")


for name, (hue, vivid, vivid_dark, depth, second) in THEMES.items():
    c = {
        "accent": (color(depth, vivid, hue), color(0.80, vivid_dark, hue)),
        "background": (color(0.972, 0.006, hue), color(0.150, 0.012, hue)),
        "surface": (0xFFFFFF, color(0.212, 0.015, hue)),
        "text": (color(0.225, 0.025, hue), color(0.972, 0.005, hue)),
        "secondary": (color(0.500, 0.022, hue), color(0.735, 0.018, hue)),
        "separator": (color(0.922, 0.008, hue), color(0.300, 0.015, hue)),
        # Le tracé se lit sur une carte : plus vif que l'accent, orangé quand l'accent est bleu comme l'eau.
        "route": (color(0.62, 0.23, hue), color(0.76, 0.19, hue)) if name != "classique" else (0xF05938, 0xFF6B4A),
        "glow": (color(0.915, 0.055, hue), color(0.310, 0.075, hue)),
        "aura": (color(0.925, 0.050, second), color(0.270, 0.065, second)),
    }
    show(name, c, False)

for name, ((hue, vivid, vivid_dark, depth), (gray, tint), glow, aura, route) in DUOS.items():
    calm = name == "graphite"
    show(name, {
        "accent": (color(depth, vivid, hue), color(0.95 if calm else 0.81, vivid_dark, hue)),
        "background": (color(0.968, tint, gray), color(0.0 if calm else 0.155, tint * 1.9, gray)),
        "surface": (color(0.996, tint * 0.22, gray), color(0.205 if calm else 0.222, tint * 2.1, gray)),
        "text": (color(0.225, tint * 2, gray), color(0.972, tint * 0.4, gray)),
        "secondary": (color(0.490, tint * 1.6, gray), color(0.745, tint * 1.4, gray)),
        "separator": (color(0.915, tint, gray), color(0.305, tint * 1.8, gray)),
        "route": (color(0.63, 0.22, route), color(0.75, 0.18, route)) if route is not None else (0xF05938, 0xFF6B4A),
        "glow": (color(0.905, glow[1], glow[0]), color(0.165 if calm else 0.330, glow[1] * 1.15, glow[0])),
        "aura": (color(0.905, aura[1], aura[0]), color(0.120 if calm else 0.300, aura[1] * 1.25, aura[0])),
    }, True)
