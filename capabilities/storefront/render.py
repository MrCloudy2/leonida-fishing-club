"""N04 offline preview: rasterise shopview.lua command lists (preview.lua JSON lines).

python3 capabilities/storefront/render.py SCENES.jsonl OUT_DIR [--check]

Writes OUT_DIR/<scene>-<input>-<height>p.png at 1280x720 and 1920x1080 over a procedural
dusk backdrop (no game assets), plus contact sheets. Fonts are local substitutes for the
game overlay's Segoe UI SemiBold and Bahnschrift, so glyph shapes and widths differ slightly.
--check fails on text that leaves the panel, text below 12 px at 720p, drawing off screen or
real substitute-font widths more than 12 % over the layout's own estimate.
"""
import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ASPECT = 16 / 9
FONT_CANDIDATES = {
    0: ["/usr/share/fonts/noto/NotoSans-Medium.ttf", "/usr/share/fonts/TTF/DejaVuSans.ttf"],
    1: ["/usr/share/fonts/TTF/OpenSans-CondensedExtraBold.ttf", "/usr/share/fonts/TTF/DejaVuSansCondensed-Bold.ttf"],
    2: ["/usr/share/fonts/TTF/FiraSansCondensed-Bold.ttf", "/usr/share/fonts/TTF/DejaVuSansCondensed-Bold.ttf"],
    3: ["/usr/share/fonts/TTF/FiraSansCondensed-Medium.ttf", "/usr/share/fonts/TTF/DejaVuSansCondensed.ttf"],
    4: ["/usr/share/fonts/TTF/FiraSansCondensed-Light.ttf", "/usr/share/fonts/TTF/DejaVuSansCondensed.ttf"],
    5: ["/usr/share/fonts/TTF/DejaVuSerif.ttf"],
}
_fonts = {}


def font(index, px):
    key = (index, px)
    if key not in _fonts:
        for path in FONT_CANDIDATES.get(index, FONT_CANDIDATES[0]):
            if Path(path).exists():
                _fonts[key] = ImageFont.truetype(path, px)
                break
        else:
            _fonts[key] = ImageFont.load_default()
    return _fonts[key]


def rgba(c):
    return ((c >> 24) & 255, (c >> 16) & 255, (c >> 8) & 255, c & 255)


def backdrop(w, h):
    """A dusk harbour made of gradients and simple shapes."""
    img = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(img)
    horizon = int(h * 0.62)
    top, low = (32, 44, 86), (236, 132, 96)
    for y in range(horizon):
        t = y / horizon
        d.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * t ** 1.6) for a, b in zip(top, low)) + (255,))
    for y in range(horizon, h):
        t = (y - horizon) / (h - horizon)
        d.line([(0, y), (w, y)], fill=(int(40 - 20 * t), int(62 - 30 * t), int(92 - 40 * t), 255))
    sun_x, r = int(w * 0.72), int(h * 0.09)
    d.ellipse([sun_x - r, horizon - r, sun_x + r, horizon + r], fill=(255, 196, 120, 255))
    d.rectangle([0, horizon, w, h], fill=None)
    for i in range(14):
        y = horizon + int((i + 1) ** 1.5 * h * 0.006)
        d.line([(sun_x - r + i * 3, y), (sun_x + r - i * 3, y)], fill=(255, 170, 110, 150 - i * 9), width=max(1, h // 400))
    # Dock silhouette and posts.
    d.polygon([(int(w * 0.52), int(h * 0.7)), (w, int(h * 0.66)), (w, int(h * 0.72)), (int(w * 0.52), int(h * 0.74))], fill=(18, 20, 30, 255))
    for i in range(8):
        x = int(w * (0.55 + i * 0.06))
        d.rectangle([x, int(h * 0.64), x + h // 90, int(h * 0.80)], fill=(14, 16, 24, 255))
    # Minimap stand-in, bottom left, where a game HUD sits.
    d.rounded_rectangle([int(h * 0.03), int(h * 0.80), int(h * 0.30), int(h * 0.97)], radius=h // 60,
                        fill=(20, 30, 40, 180), outline=(200, 210, 220, 120))
    return img


def render(cmds, w, h, problems, label):
    """Paints in order with source-over blending per command, as the overlay does."""
    base = backdrop(w, h)

    def X(v):
        return v / ASPECT * w

    def paint(bbox, fn, col):
        x0, y0, x1, y1 = (max(0, int(math.floor(bbox[0])) - 2), max(0, int(math.floor(bbox[1])) - 2),
                          min(w, int(math.ceil(bbox[2])) + 2), min(h, int(math.ceil(bbox[3])) + 2))
        if x1 <= x0 or y1 <= y0:
            return
        if col[3] == 255 and fn is not None:
            fn(ImageDraw.Draw(base), 0, 0)
            return
        layer = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
        fn(ImageDraw.Draw(layer), x0, y0)
        base.alpha_composite(layer, (x0, y0))

    panel_right = None
    for c in cmds:
        kind = c[0]
        col = c[2] if kind == "poly" else c[-1] if kind in ("rect", "line") else c[5]
        if not isinstance(col, int) or isinstance(col, bool):
            problems.append(f"{label}: {kind} colour {col!r} is not an integer")
            continue
        if kind == "rect":
            _, x, y, rw, rh, col = c
            if x < -1e-6 or y < -1e-6 or x + rw > ASPECT + 1e-6 or y + rh > 1 + 1e-6:
                problems.append(f"{label}: rect off screen {c}")
            box = [X(x), y * h, max(X(x), X(x + rw) - 1), max(y * h, (y + rh) * h - 1)]
            paint(box, lambda d, ox, oy, box=box, col=col: d.rectangle(
                [box[0] - ox, box[1] - oy, box[2] - ox, box[3] - oy], fill=rgba(col)), rgba(col))
            if panel_right is None and rw > 0.5:
                panel_right = x + rw
        elif kind == "poly":
            pts = [(X(c[1][i]), c[1][i + 1] * h) for i in range(0, len(c[1]), 2)]
            xs, ys = [p[0] for p in pts], [p[1] for p in pts]
            paint([min(xs), min(ys), max(xs), max(ys)], lambda d, ox, oy, pts=pts, col=c[2]: d.polygon(
                [(px - ox, py - oy) for px, py in pts], fill=rgba(col)), rgba(c[2]))
        elif kind == "line":
            _, x1, y1, x2, y2, width, col = c
            lw = max(1, round(width * h))
            seg = [(X(x1), y1 * h), (X(x2), y2 * h)]
            paint([min(seg[0][0], seg[1][0]) - lw, min(seg[0][1], seg[1][1]) - lw,
                   max(seg[0][0], seg[1][0]) + lw, max(seg[0][1], seg[1][1]) + lw],
                  lambda d, ox, oy, seg=seg, col=col, lw=lw: d.line(
                      [(px - ox, py - oy) for px, py in seg], fill=rgba(col), width=lw), rgba(col))
        elif kind == "text":
            _, s, x, y, size, col, align, fi = c
            px = max(1, round(size * h))
            f = font(fi, px)
            anchor = {0: "la", 1: "ma", 2: "ra"}[align]
            real = f.getlength(s)
            left = X(x) - (real if align == 2 else real / 2 if align == 1 else 0)
            paint([left, y * h, left + real, y * h + px * 1.4], lambda d, ox, oy, s=s, x=x, y=y, f=f, col=col,
                  anchor=anchor: d.text((X(x) - ox, y * h - oy), s, font=f, fill=rgba(col), anchor=anchor),
                  (0, 0, 0, 0))
            if h == 720 and px < 12:
                problems.append(f"{label}: '{s}' is {px}px at 720p")
            lu, ru = left / w * ASPECT, (left + real) / w * ASPECT
            if lu < -1e-6 or ru > ASPECT + 1e-6:
                problems.append(f"{label}: '{s}' off screen")
            if panel_right is not None and ru > panel_right + 0.004:
                problems.append(f"{label}: '{s}' crosses the panel edge by {(ru - panel_right) * h:.0f}px")
    return base.convert("RGB")


def estimate(s, size, fi):
    # Mirror of shopview.lua's estimate() for the font-width check.
    scale = {0: 1.0, 1: 0.9, 2: 0.84, 3: 0.92, 4: 0.9, 5: 1.05}.get(fi, 1)
    w = 0
    for ch in s:
        if ch.isupper(): w += 0.66
        elif ch.isdigit(): w += 0.6
        elif ch == " ": w += 0.27
        elif ch in ".,:;'!|il": w += 0.26
        elif ch in "()[]/-": w += 0.36
        elif ch in "$+": w += 0.56
        else: w += 0.56 * (2 if ord(ch) > 127 else 1)
    return w * size * scale


def main():
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    check = "--check" in sys.argv
    out.mkdir(parents=True, exist_ok=True)
    problems, sheets = [], {}
    widths = []
    for line in src.read_text().splitlines():
        scene = json.loads(line)
        name = f"{scene['name']}-{scene['input']}"
        for w, h in ((1280, 720), (1920, 1080)):
            img = render(scene["cmds"], w, h, problems, f"{name}@{h}p")
            path = out / f"{name}-{h}p.png"
            img.save(path)
            sheets.setdefault((scene["input"], h), []).append((scene["name"], img))
        for c in scene["cmds"]:
            if c[0] == "text" and len(c[1]) > 3:
                real = font(c[7], 1000).getlength(c[1]) / 1000 * c[4]
                ratio = real / max(1e-9, estimate(c[1], c[4], c[7]))
                widths.append(ratio)
                if ratio > 1.12:
                    problems.append(f"{name}: '{c[1]}' is {ratio:.2f}x the layout estimate")
    for (inp, h), items in sheets.items():
        if h != 720:
            continue
        cols = 4
        tw, th = 640, 360
        rows = math.ceil(len(items) / cols)
        sheet = Image.new("RGB", (cols * tw, rows * (th + 28)), (12, 18, 24))
        d = ImageDraw.Draw(sheet)
        for i, (n, img) in enumerate(items):
            x, y = (i % cols) * tw, (i // cols) * (th + 28)
            sheet.paste(img.resize((tw, th), Image.LANCZOS), (x, y + 28))
            d.text((x + 8, y + 6), n, font=font(3, 18), fill=(230, 240, 245))
        sheet.save(out / f"sheet-{inp}.png")
    if widths:
        print(f"substitute font width / estimate: max {max(widths):.2f}, mean {sum(widths) / len(widths):.2f}")
    for p in problems:
        print("PROBLEM", p)
    print(f"rendered {sum(len(v) for v in sheets.values())} frames into {out}")
    if check and problems:
        sys.exit(1)


if __name__ == "__main__":
    main()
