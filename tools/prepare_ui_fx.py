# Prépare les images de l'interface et des effets (générées avec ChatGPT) pour Roblox.
#
#   uv run --with numpy --with pillow python tools/prepare_ui_fx.py
#   uv run --with numpy --with pillow python tools/prepare_ui_fx.py ui_icons   (second atlas seul)
#
# Interface (fond magenta -> transparence) :
#   - icons.png : les 4 planches de 2x2 icônes rangées dans un atlas 4x4 de cases de 256 px
#     (ligne 0 : boules de feu, 1 : général, 2 : météorite, 3 : phénix). Le jeu affiche une
#     case avec ImageRectOffset / ImageRectSize.
#   - card_bonus.png, card_spell.png : cadres de carte détourés (640x960).
#   - spell_button.png : anneau du bouton de sort (512x512).
# Effets (fond noir ou blanc -> transparence, couleurs « dé-mélangées » du fond) :
#   - fire_flipbook.png, smoke_flipbook.png : animations 4x4 (ParticleEmitter, Grid4x4).
#   - shockwave.png, flash.png, lava_cracks.png, crater.png, aim_circle.png.

import os
import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..")
SRC_UI = os.path.join(ROOT, "assets", "vfx", "ui_src")  # voir assets/A_RANGER.md
SRC_FX = os.path.join(ROOT, "assets", "vfx", "fx_src")
OUT_UI = os.path.join(ROOT, "assets", "vfx", "ui")
OUT_FX = os.path.join(ROOT, "assets", "vfx", "fx")
os.makedirs(OUT_UI, exist_ok=True)
os.makedirs(OUT_FX, exist_ok=True)


def load(folder, name):
    return np.asarray(Image.open(os.path.join(folder, name)).convert("RGB"), dtype=np.float32) / 255.0


def save(arr, folder, name):
    img = Image.fromarray(np.clip(arr * 255.0 + 0.5, 0, 255).astype(np.uint8), "RGBA")
    img.save(os.path.join(folder, name), optimize=True)
    print("  ->", name, img.size)


def resize(arr, w, h):
    mode = "RGBA" if arr.shape[2] == 4 else "RGB"
    img = Image.fromarray(np.clip(arr * 255 + 0.5, 0, 255).astype(np.uint8), mode)
    return np.asarray(img.resize((w, h), Image.LANCZOS), dtype=np.float32) / 255.0


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bleed(rgba, passes=10):
    """Étale la couleur des bords dans les pixels transparents (pas de liseré au filtrage)."""
    rgb, a = rgba[..., :3].copy(), rgba[..., 3]
    known = a > 0.03
    for _ in range(passes):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(a.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            k = np.roll(known, (dy, dx), axis=(0, 1))
            acc += np.roll(rgb, (dy, dx), axis=(0, 1)) * k[..., None]
            cnt += k
        fill = (~known) & (cnt > 0)
        rgb[fill] = acc[fill] / cnt[fill][:, None]
        known = known | fill
    if known.any():
        rgb[~known] = rgb[known].mean(axis=0)
    return np.dstack([rgb, a])


def key_magenta(rgb):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    m = np.minimum(r, b) - g
    alpha = 1 - smoothstep(0.3, 0.62, m)
    out = rgb.copy()
    edge = alpha < 0.999
    cap = g + 0.12
    out[..., 0] = np.where(edge, np.minimum(r, np.maximum(cap, b * 0.5)), r)
    out[..., 2] = np.where(edge, np.minimum(b, cap), b)
    return bleed(np.dstack([out, alpha]))


def from_black(rgb, floor=0.04, gray=False):
    """Fond noir -> alpha. alpha = canal le plus fort (luminance si gray), couleur = C / alpha."""
    a = rgb.mean(axis=2) if gray else rgb.max(axis=2)
    a = np.clip((a - floor) / (1 - floor), 0, 1)
    col = np.where(a[..., None] > 1e-3, np.clip(rgb / np.maximum(rgb.max(axis=2, keepdims=True), 1e-3), 0, 1), 0)
    if gray:
        col = np.ones_like(rgb)
    return bleed(np.dstack([col, a]), passes=4)


def from_white(rgb, floor=0.04):
    """Fond blanc -> alpha. alpha = 1 - canal le plus faible, couleur = (C - (1 - alpha)) / alpha."""
    a = 1 - rgb.min(axis=2)
    a = np.clip((a - floor) / (1 - floor), 0, 1)
    col = np.where(a[..., None] > 1e-3, (rgb - (1 - a[..., None])) / np.maximum(a[..., None], 1e-3), 0)
    return bleed(np.dstack([np.clip(col, 0, 1), a]), passes=4)


def crop_alpha(rgba, margin=4):
    ys, xs = np.nonzero(rgba[..., 3] > 0.04)
    y0, y1 = max(ys.min() - margin, 0), min(ys.max() + margin + 1, rgba.shape[0])
    x0, x1 = max(xs.min() - margin, 0), min(xs.max() + margin + 1, rgba.shape[1])
    return rgba[y0:y1, x0:x1]


def fit_cell(rgba, size, fill=0.94):
    h, w = rgba.shape[:2]
    s = size * fill / max(h, w)
    nw, nh = max(1, round(w * s)), max(1, round(h * s))
    small = resize(rgba, nw, nh)
    cell = np.zeros((size, size, 4), np.float32)
    oy, ox = (size - nh) // 2, (size - nw) // 2
    cell[oy:oy + nh, ox:ox + nw] = small
    return bleed(cell, passes=6)


def quarters(rgba):
    h, w = rgba.shape[:2]
    return [rgba[r * h // 2:(r + 1) * h // 2, c * w // 2:(c + 1) * w // 2] for r in range(2) for c in range(2)]


# Second atlas d'interface (Config.Assets.UiIcons) : une planche 2x2 par ligne, 4x4 cases de 256 px.
UI_ICON_SHEETS = [
    "ui_survival.png",    # aimant, vitalité, régénération, résurrection
    "ui_evolutions.png",  # couronne solaire, pluie de météores, phénix éternel, pièce
    "ui_hud.png",         # crâne, pièces, sablier, trophée
    "ui_items.png",       # coffre, soin, cadeau, boutique
]


def key_magenta_strict(rgb):
    """Détourage qui ne retire que le magenta presque pur : garde les violets (cadeau)."""
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    d = np.maximum(np.maximum(1 - r, g), 1 - b)  # distance au magenta (1, 0, 1)
    alpha = smoothstep(0.1, 0.3, d)
    return bleed(np.dstack([rgb, alpha]))


# Planches dont les icônes contiennent du violet proche du fond
STRICT_KEY = {"ui_items.png"}


def build_ui_icons():
    CELL = 256
    atlas = np.zeros((4 * CELL, 4 * CELL, 4), np.float32)
    for row, sheet in enumerate(UI_ICON_SHEETS):
        if sheet is None or not os.path.exists(os.path.join(SRC_UI, sheet)):
            continue
        key = key_magenta_strict if sheet in STRICT_KEY else key_magenta
        for col, part in enumerate(quarters(key(load(SRC_UI, sheet)))):
            atlas[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = fit_cell(crop_alpha(part), CELL)
    save(bleed(atlas, passes=2), OUT_UI, "ui_icons.png")


def main():
    print("Interface")
    CELL = 256
    atlas = np.zeros((4 * CELL, 4 * CELL, 4), np.float32)
    for row, sheet in enumerate(["icons_fireball.png", "icons_general.png", "icons_meteor.png", "icons_phoenix.png"]):
        for col, part in enumerate(quarters(key_magenta(load(SRC_UI, sheet)))):
            atlas[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = fit_cell(crop_alpha(part), CELL)
    save(bleed(atlas, passes=2), OUT_UI, "icons.png")

    for name in ("card_bonus.png", "card_spell.png"):
        card = crop_alpha(key_magenta(load(SRC_UI, name)), margin=0)
        save(resize(card, 640, 960), OUT_UI, name)

    button = crop_alpha(key_magenta(load(SRC_UI, "spell_button.png")), margin=2)
    save(fit_cell(button, 512, fill=1.0), OUT_UI, "spell_button.png")

    print("Effets")
    save(resize(from_black(load(SRC_FX, "fire_flipbook.png")), 1024, 1024), OUT_FX, "fire_flipbook.png")
    save(resize(from_black(load(SRC_FX, "smoke_flipbook.png"), gray=True), 1024, 1024), OUT_FX, "smoke_flipbook.png")
    save(resize(from_black(load(SRC_FX, "shockwave.png"), gray=True), 512, 512), OUT_FX, "shockwave.png")
    save(resize(from_black(load(SRC_FX, "flash.png")), 512, 512), OUT_FX, "flash.png")
    save(resize(from_black(load(SRC_FX, "lava_cracks.png"), floor=0.08), 1024, 1024), OUT_FX, "lava_cracks.png")
    save(resize(from_white(load(SRC_FX, "crater.png")), 1024, 1024), OUT_FX, "crater.png")
    save(resize(from_black(load(SRC_FX, "aim_circle.png")), 1024, 1024), OUT_FX, "aim_circle.png")


if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["ui_icons"]:  # seulement le second atlas
        build_ui_icons()
        sys.exit(0)
    main()
