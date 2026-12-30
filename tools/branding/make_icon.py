"""Generates the Refundoo app icon: a coin returning into a wallet.

    python tools/branding/make_icon.py

Writes
  assets/images/app_logo.png             1024px full-bleed icon (rounded square)
  assets/images/app_logo_foreground.png  transparent glyph inside the adaptive-icon safe zone
Also rewrites android mipmap-*/ic_launcher_round.png. Then run
`flutter pub run flutter_launcher_icons` for the square + adaptive icons.

lib/core/widgets/app_logo.dart paints the same geometry (1024 grid) and animates
it for the splash screen. Keep the constants below in sync with that file.
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'images')
N, S = 1024, 3

BG_TOP, BG_BOT = (14, 30, 61), (10, 112, 124)
GOLD_A, GOLD_B, GOLD_RIM = (255, 214, 102), (245, 158, 11), (224, 138, 0)
WALLET = (245, 250, 252)
WALLET_FLAP = (205, 225, 232)
CLASP = (20, 120, 138)
CYAN, CYAN_L = (76, 230, 230), (160, 245, 240)

# ── geometry on the 1024 grid (mirrored in app_logo.dart) ───────────────────
COIN_C, COIN_R = (512, 440), 150
WALLET_BOX = (190, 520, 834, 840)      # x0, y0, x1, y1
WALLET_RADIUS = 70
FLAP_H = 64
CLASP_BOX = (650, 622, 834, 742)
CLASP_DOT = (712, 682, 24)             # cx, cy, r
ARC_C, ARC_R, ARC_W = (512, 470), 300, 56
ARC_START, ARC_END = 195, 345          # degrees, clockwise from 3 o'clock
HEAD_LEN, HEAD_W = 104, 84


def gradient_bg(size):
    y, x = np.mgrid[0:size, 0:size]
    t = np.clip((x * 0.35 + y * 0.65) / size, 0, 1)[..., None]
    a, b = np.array(BG_TOP)[None, None, :], np.array(BG_BOT)[None, None, :]
    return Image.fromarray((a + (b - a) * t).astype('uint8')).convert('RGBA')


def vgrad(size, y0, y1, c1, c2):
    y = np.arange(size)[:, None]
    t = np.clip((y - y0) / max(1, y1 - y0), 0, 1)[..., None]
    a, b = np.array(c1)[None, None, :], np.array(c2)[None, None, :]
    return Image.fromarray(np.broadcast_to(a + (b - a) * t, (size, size, 3)).astype('uint8')).convert('RGBA')


def glyph(size):
    k = size / N
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    P = lambda x, y: (x * k, y * k)
    cx, cy = COIN_C

    # coin (soft shadow + vertical gold gradient + rim)
    sh = Image.new('RGBA', img.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([*P(cx - COIN_R, cy - COIN_R + 20), *P(cx + COIN_R, cy + COIN_R + 20)], fill=(0, 0, 0, 90))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(16 * k)))
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).ellipse([*P(cx - COIN_R, cy - COIN_R), *P(cx + COIN_R, cy + COIN_R)], fill=255)
    layer = Image.new('RGBA', img.size, (0, 0, 0, 0))
    layer.paste(vgrad(size, (cy - COIN_R) * k, (cy + COIN_R) * k, GOLD_A, GOLD_B), (0, 0), mask)
    img.alpha_composite(layer)
    d = ImageDraw.Draw(img)
    rr = COIN_R - 24
    d.ellipse([*P(cx - rr, cy - rr), *P(cx + rr, cy + rr)], outline=GOLD_RIM + (255,), width=max(1, int(8 * k)))

    # wallet in front of the coin
    x0, y0, x1, y1 = WALLET_BOX
    ws = Image.new('RGBA', img.size, (0, 0, 0, 0))
    ImageDraw.Draw(ws).rounded_rectangle([*P(x0, y0 + 14), *P(x1, y1 + 14)], radius=WALLET_RADIUS * k, fill=(0, 0, 0, 80))
    img.alpha_composite(ws.filter(ImageFilter.GaussianBlur(14 * k)))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([*P(x0, y0), *P(x1, y1)], radius=WALLET_RADIUS * k, fill=WALLET + (255,))
    # top flap tint, clipped to the wallet shape
    fm = Image.new('L', img.size, 0)
    fd = ImageDraw.Draw(fm)
    fd.rounded_rectangle([*P(x0, y0), *P(x1, y1)], radius=WALLET_RADIUS * k, fill=255)
    fd.rectangle([*P(x0, y0 + FLAP_H), *P(x1, y1 + 10)], fill=0)
    flap = Image.new('RGBA', img.size, WALLET_FLAP + (255,))
    img.paste(flap, (0, 0), fm)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([*P(*CLASP_BOX[:2]), *P(*CLASP_BOX[2:])], radius=36 * k, fill=CLASP + (255,))
    dx, dy, dr = CLASP_DOT
    d.ellipse([*P(dx - dr, dy - dr), *P(dx + dr, dy + dr)], fill=WALLET + (255,))

    # return arrow (stroke centreline is ARC_R; PIL strokes inward so grow the bbox)
    ro = ARC_R + ARC_W / 2
    acx, acy = ARC_C
    d.arc([*P(acx - ro, acy - ro), *P(acx + ro, acy + ro)], ARC_START, ARC_END, fill=CYAN + (255,), width=int(ARC_W * k))
    a0 = math.radians(ARC_START)
    sx, sy = acx + ARC_R * math.cos(a0), acy + ARC_R * math.sin(a0)
    cr = ARC_W / 2
    d.ellipse([*P(sx - cr, sy - cr), *P(sx + cr, sy + cr)], fill=CYAN + (255,))
    a1 = math.radians(ARC_END)
    ex, ey = acx + ARC_R * math.cos(a1), acy + ARC_R * math.sin(a1)
    tx, ty = -math.sin(a1), math.cos(a1)          # clockwise travel direction
    nx, ny = math.cos(a1), math.sin(a1)
    tip = (ex + tx * HEAD_LEN, ey + ty * HEAD_LEN)
    d.polygon([P(*tip), P(ex + nx * HEAD_W, ey + ny * HEAD_W), P(ex - nx * HEAD_W, ey - ny * HEAD_W)], fill=CYAN_L + (255,))
    return img


def main():
    os.makedirs(OUT, exist_ok=True)
    big = N * S
    bg = gradient_bg(big)
    bg.alpha_composite(glyph(big))
    icon = bg.resize((N, N), Image.LANCZOS)
    m = Image.new('L', (N * 2, N * 2), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, N * 2 - 1, N * 2 - 1], radius=int(N * 2 * 0.22), fill=255)
    icon.putalpha(m.resize((N, N), Image.LANCZOS))
    icon.save(os.path.join(OUT, 'app_logo.png'))

    # Adaptive foreground: full-size glyph centred on its own bounding box.
    # flutter_launcher_icons already insets it by 16% for the safe zone.
    g = glyph(big).resize((N, N), Image.LANCZOS)
    fg = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    fg.alpha_composite(g, (0, 512 - 490))   # glyph bbox centre is y=490 on the grid
    fg.save(os.path.join(OUT, 'app_logo_foreground.png'))

    # Round launcher icons (used by launchers that mask to a circle).
    full = bg.copy()
    full.alpha_composite(glyph(big))
    full = full.resize((N, N), Image.LANCZOS)
    res = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
    for folder, px in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
        target = os.path.join(res, 'mipmap-' + folder)
        if not os.path.isdir(target):
            continue
        ic = full.resize((px * 4, px * 4), Image.LANCZOS)
        m = Image.new('L', ic.size, 0)
        ImageDraw.Draw(m).ellipse([0, 0, ic.width - 1, ic.height - 1], fill=255)
        ic.putalpha(m)
        ic.resize((px, px), Image.LANCZOS).save(os.path.join(target, 'ic_launcher_round.png'))
    print('wrote app_logo.png, app_logo_foreground.png and round launcher icons')


if __name__ == '__main__':
    main()
