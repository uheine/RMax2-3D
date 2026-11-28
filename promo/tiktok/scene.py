"""Selbst gezeichnete, abstrakte Spielszene in Ebenen mit Tiefenwerten.

Jede Ebene ist ein RGBA-Bild plus ein Tiefenwert (0 = fern, 1 = nah).
Daraus entstehen das flache Bild, die Tiefenkarte und die beiden
Augenansichten (Ebenen werden je nach Tiefe horizontal verschoben).
"""
import math
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H = 880, 495          # 16:9, Spielfenster im Video
PAD = 40                 # Reserve links/rechts für Parallaxe


def _canvas(w=W + 2 * PAD, h=H):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def _sky():
    w, h = W + 2 * PAD, H
    y = np.linspace(0, 1, h)[:, None]
    top = np.array([24, 16, 64])
    mid = np.array([120, 40, 120])
    low = np.array([255, 140, 90])
    col = np.where(y < 0.6, top + (mid - top) * (y / 0.6),
                   mid + (low - mid) * ((y - 0.6) / 0.4))
    arr = np.repeat(col[:, None, :], w, axis=1)
    rgba = np.dstack([arr, np.full((h, w), 255)]).astype(np.uint8)
    img = Image.fromarray(rgba, "RGBA")
    d = ImageDraw.Draw(img)
    rnd = random.Random(7)
    for _ in range(70):
        x, yy = rnd.randrange(w), rnd.randrange(int(h * 0.45))
        r = rnd.choice([1, 1, 2])
        d.ellipse([x - r, yy - r, x + r, yy + r], fill=(255, 255, 255, rnd.randrange(90, 220)))
    return img


def _sun():
    img = _canvas()
    cx, cy, r = 600, 250, 110
    glow = _canvas()
    ImageDraw.Draw(glow).ellipse([cx - r - 40, cy - r - 40, cx + r + 40, cy + r + 40],
                                 fill=(255, 170, 90, 110))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(30)))
    d = ImageDraw.Draw(img)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 205, 110, 255))
    for i, yy in enumerate(range(cy + 10, cy + r, 18)):     # Retro-Streifen
        d.rectangle([cx - r, yy, cx + r, yy + 4 + i], fill=(0, 0, 0, 0))
    return img


def _mountains(seed, base, amp, color, peaks):
    img = _canvas()
    rnd = random.Random(seed)
    w = W + 2 * PAD
    pts = [(0, H)]
    step = w / peaks
    for i in range(peaks + 1):
        pts.append((i * step, base - rnd.uniform(0.3, 1.0) * amp))
        pts.append((i * step + step / 2, base - rnd.uniform(0.0, 0.25) * amp))
    pts.append((w, H))
    ImageDraw.Draw(img).polygon(pts, fill=color)
    return img


def _ground():
    img = _canvas()
    d = ImageDraw.Draw(img)
    w = W + 2 * PAD
    top = 380
    d.rectangle([0, top, w, H], fill=(30, 12, 50, 255))
    cx = w / 2
    for i in range(-14, 15):                                  # Fluchtlinien
        d.line([(cx + i * 22, top), (cx + i * 140, H)], fill=(255, 80, 200, 200), width=2)
    y, k = top, 4.0
    while y < H:                                              # Querlinien
        d.line([(0, y), (w, y)], fill=(255, 80, 200, 200), width=2)
        y += k
        k *= 1.35
    return img


def _towers():
    img = _canvas()
    d = ImageDraw.Draw(img)
    for x, hgt, wd in [(70, 150, 46), (130, 210, 38), (760, 180, 52), (830, 120, 40)]:
        d.rectangle([x, 390 - hgt, x + wd, 392], fill=(50, 30, 90, 255))
        for wy in range(390 - hgt + 12, 380, 22):
            for wx in range(x + 8, x + wd - 8, 14):
                d.rectangle([wx, wy, wx + 6, wy + 9], fill=(90, 230, 255, 230))
    return img


def _cube(size, color):
    s = size
    img = Image.new("RGBA", (s * 2, s * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = s
    top = [(c, c - s * 0.6), (c + s * 0.7, c - s * 0.25), (c, c + s * 0.1), (c - s * 0.7, c - s * 0.25)]
    left = [(c - s * 0.7, c - s * 0.25), (c, c + s * 0.1), (c, c + s * 0.9), (c - s * 0.7, c + s * 0.55)]
    right = [(c + s * 0.7, c - s * 0.25), (c, c + s * 0.1), (c, c + s * 0.9), (c + s * 0.7, c + s * 0.55)]
    r, g, b = color
    d.polygon(top, fill=(min(255, r + 70), min(255, g + 70), min(255, b + 70), 255))
    d.polygon(left, fill=(r, g, b, 255))
    d.polygon(right, fill=(int(r * 0.6), int(g * 0.6), int(b * 0.6), 255))
    return img


def _ship():
    img = Image.new("RGBA", (220, 120), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon([(10, 80), (110, 20), (210, 80), (110, 100)], fill=(235, 240, 255, 255))
    d.polygon([(110, 20), (140, 78), (110, 100), (80, 78)], fill=(170, 180, 220, 255))
    d.ellipse([92, 44, 128, 72], fill=(60, 220, 255, 255))
    d.ellipse([60, 92, 90, 112], fill=(255, 150, 60, 230))
    d.ellipse([130, 92, 160, 112], fill=(255, 150, 60, 230))
    return img


class Scene:
    """Hält die vorgerenderten Ebenen und setzt sie pro Frame zusammen."""

    def __init__(self):
        self.static = [
            (_sky(), 0.00),
            (_sun(), 0.05),
            (_mountains(3, 330, 120, (70, 30, 110, 255), 5), 0.18),
            (_mountains(9, 380, 90, (45, 20, 80, 255), 7), 0.32),
            (_ground(), 0.45),
            (_towers(), 0.55),
        ]
        self.cubes = [(_cube(34, (255, 90, 170)), 0.70, 250, 300),
                      (_cube(26, (80, 200, 255)), 0.62, 640, 250),
                      (_cube(40, (255, 200, 80)), 0.82, 150, 200)]
        self.ship = _ship()

    def _layers(self, t):
        """Liste (Bild, Tiefe, x, y) in Zeichenreihenfolge, x/y im Pad-Raster."""
        out = [(img, dep, 0, 0) for img, dep in self.static]
        for i, (img, dep, x, y) in enumerate(self.cubes):
            bob = 10 * math.sin(t * 2.0 + i * 1.7)
            out.append((img, dep, x, int(y + bob)))
        sx = 360 + 30 * math.sin(t * 0.9)
        sy = 300 + 12 * math.sin(t * 1.7)
        out.append((self.ship, 0.95, int(sx), int(sy)))
        return out

    def render(self, t, shift=0.0, convergence=0.35, depth=False):
        """Bild der Szene. shift = Pixel Verschiebung pro Tiefeneinheit
        (positiv: linkes Auge, negativ: rechtes Auge)."""
        mode = "L" if depth else "RGBA"
        base = Image.new(mode, (W + 2 * PAD, H), 0)
        for img, dep, x, y in self._layers(t):
            dx = int(round(shift * (dep - convergence)))
            if depth:
                base.paste(int(25 + 230 * dep), (x + dx, y), img.getchannel("A"))
            else:
                base.paste(img, (x + dx, y), img)
        img = base.crop((PAD, 0, PAD + W, H))
        return img.convert("RGB")
