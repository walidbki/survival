# Prépare les images de l'interface et des effets (générées avec ChatGPT) pour Roblox.
#
#   uv run --with numpy --with pillow python tools/prepare_ui_fx.py
#   uv run --with numpy --with pillow python tools/prepare_ui_fx.py ui_icons   (second atlas seul)
#   uv run --with numpy --with pillow python tools/prepare_ui_fx.py characters (persos : icônes + portraits)
#   uv run --with numpy --with pillow python tools/prepare_ui_fx.py meta       (icônes méta + carte malédiction)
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


# Personnages (docs/personnages.md) : images ChatGPT déjà en PNG transparent, mais avec un
# halo presque invisible (alpha 1-3 % aux couleurs criardes) et parfois un voile blanc.
CHARACTER_ATLASES = {
    # source : (sortie, voile blanc à retirer)
    "knight_icons.png": ("knight_icons.png", False),
    "ranger_icons.png": ("ranger_icons.png", False),
    "evolution_icons.png": ("evolution_icons.png", True),
}


def load_rgba(folder, name):
    return np.asarray(Image.open(os.path.join(folder, name)).convert("RGBA"), dtype=np.float32) / 255.0


def clean_alpha(rgba, white_veil=False, lo=0.12, hi=0.35):
    """Supprime le halo de faible opacité ; avec white_veil, retire aussi le fond blanchâtre."""
    rgb, a = rgba[..., :3], rgba[..., 3]
    if white_veil:
        # voile = pixels clairs et peu saturés : on les rend transparents
        sat = rgb.max(axis=2) - rgb.min(axis=2)
        veil = smoothstep(0.6, 0.8, rgb.min(axis=2)) * (1 - smoothstep(0.15, 0.35, sat))
        a = a * (1 - veil)
    a = smoothstep(lo, hi, a) * a
    a = np.clip(a / max(a.max(), 1e-3), 0, 1)  # les icônes reviennent à pleine opacité
    return bleed(np.dstack([rgb, a]), passes=4)


def grid_cells(rgba, cols, rows):
    h, w = rgba.shape[:2]
    return [rgba[r * h // rows:(r + 1) * h // rows, c * w // cols:(c + 1) * w // cols]
            for r in range(rows) for c in range(cols)]


def build_characters():
    print("Personnages")
    CELL = 256
    for src, (out, veil) in CHARACTER_ATLASES.items():
        img = clean_alpha(load_rgba(SRC_UI, src), white_veil=veil)
        atlas = np.zeros((4 * CELL, 4 * CELL, 4), np.float32)
        for i, part in enumerate(grid_cells(img, 4, 4)):
            if (part[..., 3] > 0.04).sum() < 400:  # case vide
                continue
            r, c = divmod(i, 4)
            atlas[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = fit_cell(crop_alpha(part), CELL)
        save(bleed(atlas, passes=2), OUT_UI, out)

    PCELL = 512
    img = clean_alpha(load_rgba(SRC_UI, "portraits.png"))
    sheet = np.zeros((PCELL, 3 * PCELL, 4), np.float32)
    for i, part in enumerate(grid_cells(img, 3, 1)):
        sheet[:, i * PCELL:(i + 1) * PCELL] = fit_cell(crop_alpha(part), PCELL, fill=0.98)
    save(bleed(sheet, passes=2), OUT_UI, "portraits.png")


def build_meta():
    """Méta-progression : atlas meta_icons.png (PNG transparent ChatGPT, 4x4) et cadre card_curse.png."""
    print("Méta")
    CELL = 256
    img = clean_alpha(load_rgba(SRC_UI, "meta_icons.png"))
    atlas = np.zeros((4 * CELL, 4 * CELL, 4), np.float32)
    for i, part in enumerate(grid_cells(img, 4, 4)):
        r, c = divmod(i, 4)
        atlas[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = fit_cell(crop_alpha(part), CELL)
    save(bleed(atlas, passes=2), OUT_UI, "meta_icons.png")
    # cadre violet : détourage strict pour garder les reflets violets proches du fond magenta
    # et ne rendre transparent que le fond relié aux bords (pas les reflets dans la carte).
    from PIL import ImageDraw
    rgba = key_magenta_strict(load(SRC_UI, "card_curse.png"))
    hole = Image.fromarray(((rgba[..., 3] < 0.98) * 255).astype(np.uint8), "L").copy()
    h, w = rgba.shape[:2]
    for seed in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
        if hole.getpixel(seed) == 255:
            ImageDraw.floodfill(hole, seed, 128)
    inside = np.asarray(hole) != 128
    rgba[..., 3] = np.where(inside, 1.0, rgba[..., 3])
    card = crop_alpha(rgba, margin=0)
    save(resize(card, 640, 960), OUT_UI, "card_curse.png")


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
    if sys.argv[1:] == ["characters"]:  # atlas et portraits des personnages
        build_characters()
        sys.exit(0)
    if sys.argv[1:] == ["meta"]:  # icônes de méta-progression et carte de malédiction
        build_meta()
        sys.exit(0)
    main()
