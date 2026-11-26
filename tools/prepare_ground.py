# Prépare les textures du sol pour Roblox, à partir des images générées (ChatGPT).
#
#   uv run --with numpy --with pillow python tools/prepare_ground.py
#
# - Textures répétables (grass, grass_dark, dirt, cobble, scree) : 1024x1024, rendues
#   parfaitement raccordables (décalage d'une demi-tuile + fondu irrégulier sur les raccords).
# - Planches de décals sur fond magenta : magenta -> transparence (avec nettoyage des bords),
#   chaque élément recadré et rangé dans une grille régulière (atlas). Le jeu affiche une
#   case de l'atlas avec un Texture (StudsPerTile / OffsetStuds).
# - Bande de chemin : recadrée et rendue raccordable dans sa longueur.

import os
import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..")
SRC = os.path.join(ROOT, "assets", "vfx", "ground_src")  # voir assets/A_RANGER.md
OUT = os.path.join(ROOT, "assets", "vfx", "ground")
os.makedirs(OUT, exist_ok=True)

rng = np.random.default_rng(7)


def load(name):
    return np.asarray(Image.open(os.path.join(SRC, name)).convert("RGB"), dtype=np.float32) / 255.0


def save(arr, name):
    arr = np.clip(arr * 255.0 + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(arr).save(os.path.join(OUT, name), optimize=True)
    print("  ->", name, arr.shape[1], "x", arr.shape[0])


def resize(arr, w, h):
    mode = "RGBA" if arr.shape[2] == 4 else "RGB"
    img = Image.fromarray(np.clip(arr * 255 + 0.5, 0, 255).astype(np.uint8), mode)
    return np.asarray(img.resize((w, h), Image.LANCZOS), dtype=np.float32) / 255.0


def smooth_noise(h, w, cells=6):
    """Bruit lisse (bilinéaire) dans [0, 1], répétable."""
    g = rng.random((cells, cells)).astype(np.float32)
    g = np.concatenate([g, g[:1]], axis=0)
    g = np.concatenate([g, g[:, :1]], axis=1)
    img = Image.fromarray((g * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    return np.asarray(img, dtype=np.float32) / 255.0


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def seam_score(arr, axis):
    """Écart au raccord / écart moyen entre pixels voisins (≈ 1 = déjà raccordable)."""
    a = np.moveaxis(arr, axis, 0)
    edge = np.abs(a[0] - a[-1]).mean()
    inner = np.abs(np.diff(a, axis=0)).mean()
    return edge / max(inner, 1e-6)


def make_seamless(arr, axes=(0, 1)):
    """Mélange 4 versions : d'origine (I), décalée en X (Ox), en Y (Oy), en X+Y (Oxy).
    Chaque version n'est utilisée que là où elle n'a pas de raccord : le résultat se
    répète parfaitement sur les axes demandés, sans couture interne."""
    h, w = arr.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    jitter = (smooth_noise(h, w) - 0.5) * 0.18  # fondus irréguliers
    # wv = 1 sur la couture verticale (x = w/2) des versions décalées en X
    wv = 1 - smoothstep(0.12, 0.32, np.abs(xx - w / 2) / (w / 2) + jitter) if 1 in axes else np.zeros((h, w), np.float32)
    wh = 1 - smoothstep(0.12, 0.32, np.abs(yy - h / 2) / (h / 2) - jitter) if 0 in axes else np.zeros((h, w), np.float32)
    ox = np.roll(arr, w // 2, axis=1) if 1 in axes else arr
    oy = np.roll(arr, h // 2, axis=0) if 0 in axes else arr
    oxy = np.roll(ox, h // 2, axis=0) if 0 in axes else ox
    wv, wh = wv[..., None], wh[..., None]
    # près des deux coutures : I ; près de la couture verticale seule : Oy ; horizontale seule : Ox
    return wv * wh * arr + wv * (1 - wh) * oy + (1 - wv) * wh * ox + (1 - wv) * (1 - wh) * oxy


def key_magenta(rgb):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    m = np.minimum(r, b) - g  # « magentitude »
    alpha = 1 - smoothstep(0.32, 0.6, m)
    out = rgb.copy()
    # retire le reflet magenta sur les bords semi-transparents
    edge = alpha < 0.999
    cap = g + 0.12
    out[..., 0] = np.where(edge, np.minimum(r, np.maximum(cap, b * 0.5)), r)
    out[..., 2] = np.where(edge, np.minimum(b, cap), b)
    rgba = np.dstack([out, alpha])
    return bleed(rgba)


def bleed(rgba, passes=12):
    """Étale la couleur des bords dans les pixels transparents (évite le liseré au filtrage)."""
    rgb, a = rgba[..., :3].copy(), rgba[..., 3]
    known = a > 0.05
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
    rgb[~known] = rgb[known].mean(axis=0)
    return np.dstack([rgb, a])


def crop_alpha(rgba, margin=6):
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
    return bleed(cell, passes=8)


def atlas(name, cols, rows, cell, out_name):
    rgba = key_magenta(load(name))
    h, w = rgba.shape[:2]
    sheet = np.zeros((rows * cell, cols * cell, 4), np.float32)
    for r in range(rows):
        for c in range(cols):
            part = rgba[r * h // rows:(r + 1) * h // rows, c * w // cols:(c + 1) * w // cols]
            sheet[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = fit_cell(crop_alpha(part), cell)
    save(bleed(sheet, passes=4), out_name)


print("Textures répétables")
for name in ("grass", "grass_dark", "dirt", "cobble", "scree"):
    arr = resize(load(name + ".png"), 1024, 1024)
    sx, sy = seam_score(arr, 1), seam_score(arr, 0)
    print(f"  {name}: raccord horizontal {sx:.2f}, vertical {sy:.2f}")
    axes = tuple(ax for ax, s in ((1, sx), (0, sy)) if s > 1.3)
    if axes:
        arr = make_seamless(arr, axes)
        print(f"    rendu raccordable (axes {axes}) : {seam_score(arr, 1):.2f} / {seam_score(arr, 0):.2f}")
    save(arr, name + ".png")

print("Atlas de décals")
atlas("decal_dirt.png", 2, 2, 512, "decal_dirt.png")
atlas("decal_grass.png", 2, 2, 512, "decal_grass.png")
atlas("decal_flowers.png", 2, 2, 512, "decal_flowers.png")
atlas("decal_details.png", 4, 2, 256, "decal_details.png")

print("Bande de chemin")
rgba = key_magenta(load("decal_path.png"))
ys = np.nonzero(rgba[..., 3].max(axis=1) > 0.04)[0]
band = rgba[max(ys.min() - 4, 0):ys.max() + 5]
band = resize(band, 1024, round(band.shape[0] * 1024 / band.shape[1] / 4) * 4)
print(f"  raccord dans la longueur : {seam_score(band, 1):.2f}")
band = make_seamless(band, axes=(1,))
save(band, "decal_path.png")
