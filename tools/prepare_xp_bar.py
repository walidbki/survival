# Prépare les images de la barre d'XP (générées avec ChatGPT) pour Roblox.
#
#   uv run --with numpy --with pillow python tools/prepare_xp_bar.py
#
# - xp_frame.png : cadre détouré et recadré. Le script affiche les marges du cadre
#   (pour SliceCenter) et la position de la rainure intérieure (pour placer la jauge).
# - level_badge.png : médaillon du niveau détouré (512x512).
# - xp_fill.png : une seule période de la texture d'énergie (l'image d'origine en contient
#   deux côte à côte), répétable horizontalement.

import os
import sys
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
from prepare_ui_fx import SRC_UI, OUT_UI, load, save, resize, key_magenta, crop_alpha, fit_cell  # noqa: E402

print("Barre d'XP")
frame = crop_alpha(key_magenta(load(SRC_UI, "xp_frame.png")), margin=2)
h, w = frame.shape[:2]
W = 1200
H = round(h * W / w)
frame = resize(frame, W, H)
save(frame, OUT_UI, "xp_frame.png")

# Rainure intérieure : pixels sombres (navy) sur la ligne et la colonne du milieu
rgb = frame[..., :3]
dark = (rgb.max(axis=2) < 0.32) & (frame[..., 3] > 0.9)
mid_row = dark[H // 2]
mid_col = dark[:, W // 2]
xs = np.nonzero(mid_row)[0]
ys = np.nonzero(mid_col)[0]
print(f"  taille {W}x{H}")
print(f"  rainure x {xs.min()}..{xs.max()}  y {ys.min()}..{ys.max()}")

badge = crop_alpha(key_magenta(load(SRC_UI, "level_badge.png")), margin=2)
save(fit_cell(badge, 512, fill=1.0), OUT_UI, "level_badge.png")

fill = load(SRC_UI, "xp_fill.png")
period = fill.shape[1] // 2  # deux répétitions identiques dans l'image d'origine
fill = fill[:, :period]
fill = np.dstack([fill, np.ones(fill.shape[:2], np.float32)])
save(resize(fill, 512, round(fill.shape[0] * 512 / fill.shape[1])), OUT_UI, "xp_fill.png")
