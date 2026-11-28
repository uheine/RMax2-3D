"""Rendert das TikTok-Promo für Rokid SBS 3D Viewer als Rohframes nach stdout.

Aufruf: python render.py [--frame SEK --png DATEI] | ffmpeg ...
Alle Bilder werden hier per Code gezeichnet, es gibt keine externen Medien.
"""
import argparse
import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

from scene import H as SH, W as SW, Scene

VW, VH, FPS = 1080, 1920, 30
DURATION = 26.0
# Sichere Zone (TikTok-UI): oben 150, unten 350, rechts 140 frei
SAFE_L, SAFE_R, SAFE_T, SAFE_B = 60, VW - 140, 150, VH - 350
CX = (SAFE_L + SAFE_R) // 2           # 500
CYAN = (60, 225, 255)
PINK = (255, 80, 170)
WHITE = (245, 246, 255)
GRAY = (165, 170, 195)

FONT = "/System/Library/Fonts/SFNS.ttf"
MONO = "/System/Library/Fonts/SFNSMono.ttf"
_fcache = {}


def font(size, weight="Bold", path=FONT):
    key = (size, weight, path)
    if key not in _fcache:
        f = ImageFont.truetype(path, size)
        try:
            f.set_variation_by_name(weight)
        except (OSError, ValueError):
            pass
        _fcache[key] = f
    return _fcache[key]


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease(x):
    x = clamp(x)
    return 1 - (1 - x) ** 3


def window(t, t_in, t_out, fade=0.25):
    """Sichtbarkeit 0..1 für ein Element von t_in bis t_out."""
    return clamp((t - t_in) / fade) * clamp((t_out - t) / fade)


def wrap(text, f, max_w):
    words, lines, cur = text.split(), [], ""
    for w in words:
        test = (cur + " " + w).strip()
        if f.getlength(test) <= max_w or not cur:
            cur = test
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def text_block(d, text, y, size, alpha, color=WHITE, weight="Bold",
               max_w=SAFE_R - SAFE_L, cx=CX, path=FONT, spacing=1.18):
    """Zentrierter, umbrochener Text. Gibt die Unterkante zurück."""
    if alpha <= 0:
        return y
    f = font(size, weight, path)
    a = int(255 * clamp(alpha))
    for line in wrap(text, f, max_w):
        w = f.getlength(line)
        d.text((cx - w / 2, y), line, font=f, fill=color + (a,))
        y += int(size * spacing)
    return y


# ---------- statische Bausteine ----------

def make_background():
    y = np.linspace(0, 1, VH)[:, None]
    x = np.linspace(0, 1, VW)[None, :]
    r = 10 + 18 * y + 10 * np.exp(-((x - 0.2) ** 2 + (y - 0.15) ** 2) * 8)
    g = 12 + 6 * y
    b = 28 + 30 * y + 40 * np.exp(-((x - 0.85) ** 2 + (y - 0.8) ** 2) * 6)
    arr = np.dstack([r + 0 * x, g + 0 * x, b + 0 * x]).clip(0, 255).astype(np.uint8)
    img = Image.fromarray(arr, "RGB")
    d = ImageDraw.Draw(img)
    for gy in range(0, VH, 60):                   # dezentes Punktraster
        for gx in range(30, VW, 60):
            d.point((gx, gy), fill=(55, 60, 95))
    return img


def make_window_chrome(w, h, title):
    bar = 46
    sh = Image.new("RGBA", (w + 120, h + bar + 120), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([60, 70, w + 60, h + bar + 70], 22, fill=(0, 0, 0, 170))
    sh = sh.filter(ImageFilter.GaussianBlur(24))
    d = ImageDraw.Draw(sh)
    d.rounded_rectangle([60, 60, w + 60, h + bar + 60], 18, fill=(36, 38, 52, 255),
                        outline=(90, 95, 130, 255), width=2)
    for i, c in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
        d.ellipse([84 + i * 28, 75, 100 + i * 28, 91], fill=c + (255,))
    f = font(24, "Semibold")
    d.text((60 + w / 2 - f.getlength(title) / 2, 70), title, font=f, fill=GRAY + (255,))
    return sh, bar


def make_icon(kind, s=118):
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, s - 1, s - 1], 28, fill=(30, 34, 58, 255), outline=CYAN + (255,), width=3)
    c, lw = s / 2, 6
    if kind == "chip":
        d.rounded_rectangle([c - 28, c - 28, c + 28, c + 28], 8, outline=WHITE, width=lw)
        for k in (-14, 0, 14):
            for a, b in [((c + k, c - 42), (c + k, c - 30)), ((c + k, c + 30), (c + k, c + 42)),
                         ((c - 42, c + k), (c - 30, c + k)), ((c + 30, c + k), (c + 42, c + k))]:
                d.line([a, b], fill=WHITE, width=4)
        d.ellipse([c - 9, c - 9, c + 9, c + 9], fill=PINK)
    elif kind == "window":
        d.rounded_rectangle([c - 38, c - 30, c + 38, c + 30], 8, outline=WHITE, width=lw)
        d.line([(c - 38, c - 14), (c + 38, c - 14)], fill=WHITE, width=lw)
        for i in range(3):
            d.ellipse([c - 30 + i * 11, c - 25, c - 23 + i * 11, c - 18], fill=PINK)
    elif kind == "resize":
        d.rectangle([c - 34, c - 26, c + 34, c + 26], outline=WHITE, width=lw)
        d.line([(c - 14, c + 8), (c + 18, c - 16)], fill=PINK, width=lw)
        d.polygon([(c + 24, c - 22), (c + 6, c - 18), (c + 20, c - 4)], fill=PINK)
        d.polygon([(c - 20, c + 14), (c - 2, c + 10), (c - 16, c - 4)], fill=PINK)
    elif kind == "menubar":
        d.rectangle([c - 40, c - 30, c + 40, c - 16], fill=WHITE)
        d.rounded_rectangle([c + 4, c - 10, c + 40, c + 30], 6, outline=PINK, width=5)
        f = font(30, "Heavy")
        d.text((c - 42, c - 8), "3D", font=f, fill=WHITE)
    elif kind == "glasses":
        d.rounded_rectangle([c - 44, c - 14, c - 6, c + 16], 10, outline=WHITE, width=lw)
        d.rounded_rectangle([c + 6, c - 14, c + 44, c + 16], 10, outline=WHITE, width=lw)
        d.line([(c - 6, c - 4), (c + 6, c - 4)], fill=WHITE, width=lw)
        d.rectangle([c - 38, c - 8, c - 12, c + 10], fill=PINK)
        d.rectangle([c + 12, c - 8, c + 38, c + 10], fill=CYAN)
    return img


FEATURES = [
    ("chip", "Tiefe in Echtzeit, direkt auf dem Mac", "Core ML, Depth Anything V2"),
    ("window", "Jedes Fenster kann die Quelle sein", None),
    ("resize", "Größe und Lage stellst du selbst ein", None),
    ("menubar", "Wohnt in der Menüleiste", "⌃⌥3 öffnet das Bedienfeld"),
    ("glasses", "Für die AR-Brille Rokid Max 2", "Side-by-Side für beide Augen"),
]


class Video:
    def __init__(self):
        self.scene = Scene()
        self.bg = make_background()
        self.chrome, self.bar = make_window_chrome(SW, SH, "Dein Spiel")
        self.icons = {k: make_icon(k) for k, _, _ in FEATURES}
        self.legend = self._legend()

    def _legend(self):
        w, h = 560, 26
        grad = np.linspace(25, 255, w).astype(np.uint8)
        bar = Image.fromarray(np.repeat(grad[None, :], h, axis=0), "L").convert("RGBA")
        mask = Image.new("L", (w, h), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], 13, fill=255)
        bar.putalpha(mask)
        return bar

    # ---------- Bildinhalte des Spielfensters ----------

    def eyes(self, t, strength=16):
        return (self.scene.render(t, shift=strength),
                self.scene.render(t, shift=-strength))

    def content(self, t):
        """Inhalt des Fensters (SW x SH) je nach Phase."""
        if t < 2.6:                                        # Hook: wackelndes 3D
            return self.scene.render(t, shift=22 * math.sin(t * 2 * math.pi * 0.9))
        flat = self.scene.render(t)
        if t < 5.6:
            return flat
        if t < 9.4:                                        # Tiefenkarte wischt rein
            dep = self.scene.render(t, depth=True).convert("RGB")
            p = ease((t - 5.8) / 1.3)
            x = int(SW * p)
            out = flat.copy()
            if x > 0:
                out.paste(dep.crop((0, 0, x, SH)), (0, 0))
                ImageDraw.Draw(out).rectangle([x - 3, 0, x + 3, SH], fill=CYAN)
            if t > 8.8:                                    # zurück zur Farbe
                q = clamp((t - 8.8) / 0.6)
                out = Image.blend(out, flat, q)
            return out
        left, right = self.eyes(t)                         # Side-by-Side
        p = ease((t - 9.5) / 1.0)
        wl = int(SW - p * SW / 2)
        out = Image.new("RGB", (SW, SH), (10, 10, 20))
        out.paste(left.resize((wl, SH), Image.LANCZOS), (0, 0))
        wr = SW - wl
        if wr > 2:
            out.paste(right.resize((SW // 2, SH), Image.LANCZOS).crop((0, 0, wr, SH)), (wl, 0))
            ImageDraw.Draw(out).rectangle([wl - 2, 0, wl + 2, SH], fill=PINK)
        return out

    def paste_window(self, frame, img, x, y, scale=1.0, alpha=1.0):
        win = self.chrome.copy()
        win.paste(img, (60, 60 + self.bar))
        if scale != 1.0:
            win = win.resize((int(win.width * scale), int(win.height * scale)), Image.LANCZOS)
        if alpha < 1.0:
            win.putalpha(win.getchannel("A").point(lambda v: int(v * alpha)))
        frame.alpha_composite(win, (int(x - 60 * scale), int(y - 60 * scale)))

    # ---------- Frame ----------

    def frame(self, t):
        fr = self.bg.convert("RGBA")
        ov = Image.new("RGBA", fr.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(ov)
        x0 = SAFE_L

        if t < 14.2:
            # Fenster: Mitte (y=700), ab 9.4 s nach oben (y=400)
            pin = ease(t / 0.35)
            up = ease((t - 9.4) / 0.8)
            wy = 700 - 300 * up + (1 - pin) * 80
            a = pin * clamp((14.2 - t) / 0.3)
            self.paste_window(fr, self.content(t), x0, wy, alpha=a)

        # Szene 1: Hook
        h = window(t, 0.0, 2.6, 0.15)
        pop = 0.85 + 0.15 * ease(t / 0.3)
        y = text_block(d, "Deine Mac-Spiele", 400, int(100 * pop), h)
        f = font(int(118 * pop), "Black")
        msg = "in echtem 3D?"
        w = f.getlength(msg)
        jit = 6 * math.sin(t * 2 * math.pi * 0.9)
        for dx, col in ((-jit, PINK), (jit, CYAN), (0, WHITE)):
            if h > 0:
                d.text((CX - w / 2 + dx, y + 10), msg, font=f, fill=col + (int(255 * h),))

        # Szene 2 und 3: Erklärung über dem Fenster
        text_block(d, "Ein ganz normales, flaches Spielbild.", 480, 66, window(t, 2.7, 5.5))
        y = text_block(d, "Core ML schätzt die Tiefe.", 500, 70, window(t, 5.7, 9.3))
        a3 = window(t, 6.2, 9.3)
        text_block(d, "Hell ist nah, dunkel ist fern.", 1310, 52, a3, color=GRAY, weight="Semibold")
        if a3 > 0:
            lg = self.legend.copy()
            lg.putalpha(lg.getchannel("A").point(lambda v: int(v * a3)))
            ov.alpha_composite(lg, (CX - lg.width // 2, 1410))
            fs = font(36, "Semibold")
            d.text((CX - 280, 1450), "fern", font=fs, fill=GRAY + (int(255 * a3),))
            d.text((CX + 280 - fs.getlength("nah"), 1450), "nah", font=fs, fill=WHITE + (int(255 * a3),))

        # Szene 4: Side-by-Side und Vorschau
        a4 = window(t, 9.5, 14.0)
        text_block(d, "Daraus rendert Metal ein Bild pro Auge.", 175, 60, a4)
        al = window(t, 10.4, 14.0)
        fl = font(38, "Semibold")
        for i, (lab, col) in enumerate((("Linkes Auge", PINK), ("Rechtes Auge", CYAN))):
            cx = x0 + SW // 4 + i * SW // 2
            d.text((cx - fl.getlength(lab) / 2, 400 + self.bar + SH + 14), lab, font=fl,
                   fill=col + (int(255 * al),))
        ap = window(t, 10.8, 14.0, 0.4)
        if ap > 0:
            view = self.scene.render(t, shift=20 * math.sin((t - 10.8) * 2 * math.pi * 0.8))
            self.paste_window(fr, view, CX - SW * 0.41, 1060, scale=0.82, alpha=ap)
            fs = font(34, "Semibold")
            lab = "So wirkt die Tiefe"
            d.text((CX - fs.getlength(lab) / 2, 1060 + int(0.82 * (self.bar + SH)) + 12), lab, font=fs,
                   fill=GRAY + (int(255 * ap),))

        # Szene 5: Features
        for i, (icon, title, sub) in enumerate(FEATURES):
            t_in = 14.3 + i * 0.95
            a = window(t, t_in, 21.3, 0.3)
            if a <= 0:
                continue
            slide = (1 - ease((t - t_in) / 0.4)) * 120
            ry = 230 + i * 250
            card = Image.new("RGBA", (SAFE_R - SAFE_L, 210), (0, 0, 0, 0))
            cd = ImageDraw.Draw(card)
            cd.rounded_rectangle([0, 0, card.width - 1, 209], 30, fill=(255, 255, 255, 18),
                                 outline=(255, 255, 255, 40), width=2)
            card.alpha_composite(self.icons[icon], (30, 46))
            ft = font(50, "Bold")
            ty = 40 if sub else 70
            lines = wrap(title, ft, card.width - 200)
            if len(lines) > 1:
                ty -= 28
            for ln in lines:
                cd.text((175, ty), ln, font=ft, fill=WHITE)
                ty += 58
            if sub:
                cd.text((175, ty + 6), sub, font=font(38, "Medium"), fill=CYAN)
            card.putalpha(card.getchannel("A").point(lambda v: int(v * a)))
            ov.alpha_composite(card, (int(SAFE_L + slide), ry))

        # Szene 6: Call to Action
        a6 = window(t, 21.5, DURATION + 1, 0.4)
        if a6 > 0:
            y = text_block(d, "Rokid SBS 3D Viewer", 250, 78, a6, weight="Heavy")
            y = text_block(d, "Kostenlos auf GitHub", y + 40, 62, a6, color=CYAN)
            fm = font(52, "Bold", MONO)
            repo = "uheine/RokidSBS3DViewer"
            w = fm.getlength(repo)
            py = y + 40
            d.rounded_rectangle([CX - w / 2 - 34, py, CX + w / 2 + 34, py + 110], 55,
                                fill=(255, 255, 255, int(235 * a6)))
            d.text((CX - w / 2, py + 24), repo, font=fm, fill=(20, 20, 40, int(255 * a6)))
            y = text_block(d, "macOS 14 oder neuer, Apple Silicon und Intel. Open Source (MIT).",
                           py + 170, 44, a6, color=GRAY, weight="Medium", max_w=760)
            thumb = self.scene.render(t, shift=20 * math.sin((t - 21.5) * 2 * math.pi * 0.8))
            self.paste_window(fr, thumb, CX - SW * 0.35, y + 50, scale=0.7, alpha=a6)
            text_block(d, "Nicht mit Rokid verbunden.", 1490, 34, a6, color=GRAY, weight="Regular")

        fr.alpha_composite(ov)
        return fr.convert("RGB")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--frame", type=float, help="nur einen Zeitpunkt (Sekunden) rendern")
    ap.add_argument("--png", help="Ziel-PNG für --frame")
    ap.add_argument("--guides", action="store_true", help="Safe-Zones einzeichnen")
    args = ap.parse_args()
    v = Video()
    if args.frame is not None:
        img = v.frame(args.frame)
        if args.guides:
            g = ImageDraw.Draw(img)
            g.rectangle([0, 0, VW, SAFE_T], outline=(255, 0, 0), width=3)
            g.rectangle([0, SAFE_B, VW, VH], outline=(255, 0, 0), width=3)
            g.rectangle([SAFE_R, 0, VW, VH], outline=(255, 0, 0), width=3)
        img.save(args.png)
        return
    out = sys.stdout.buffer
    n = int(DURATION * FPS)
    for i in range(n):
        out.write(v.frame(i / FPS).tobytes())
        if i % 60 == 0:
            print(f"Frame {i}/{n}", file=sys.stderr)


if __name__ == "__main__":
    main()
