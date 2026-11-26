# Fichiers à ranger

## `vfx/EnvKit.fbx` → `environment/EnvKit.fbx`

Export du kit de décor (rochers, falaises, arbres, buisson) créé à l'étape 4 de la map.
Il a été écrit dans `vfx/` **temporairement**, parce que seul ce dossier est autorisé pour
les uploads dans Roblox Studio (Assistant Settings → MCP Permissions).

Sa place définitive est `assets/environment/`, à côté de sa source `EnvKit.blend` et de
ses textures (`environment/textures/*.png`). Une copie identique s'y trouve déjà :
`environment/EnvKit.fbx`.

Pour ranger :
1. Ajouter `assets/environment` aux dossiers d'upload approuvés dans Studio.
2. Supprimer `vfx/EnvKit.fbx` (la copie dans `environment/` suffit).
3. Pour les prochains exports du kit, exporter directement dans `environment/`.

Le kit utilisé est le modèle Roblox 137079625394604 (variantes découpées pour la caméra). Le premier envoi (115102645882370, sans découpage) n'est plus utilisé : il peut être archivé depuis le Creator Dashboard.

Les IDs Roblox du kit (modèle, meshes, textures) sont dans `src/shared/ArenaConfig.json`
(clé `Kit`) : ranger le fichier ne change rien au jeu.

## `vfx/ground_src/` et `vfx/ground/` → `ground/`

Textures du sol, mises dans `vfx/` **temporairement** pour la même raison (dossier autorisé
pour les uploads).

- `vfx/ground_src/` : images d'origine générées avec ChatGPT (textures répétables + planches
  de décals sur fond magenta). → `assets/ground/src/`
- `vfx/ground/` : versions préparées et envoyées sur Roblox (textures rendues répétables,
  magenta remplacé par de la transparence, planches recadrées en grilles régulières).
  → `assets/ground/`
- Le script qui fait cette préparation est `tools/prepare_ground.py` : après le
  déplacement, mettre à jour ses chemins `SRC` et `OUT` en haut du fichier.

Pour ranger :
1. Ajouter `assets/ground` aux dossiers d'upload approuvés dans Studio.
2. Déplacer `vfx/ground_src/*` dans `ground/src/` et `vfx/ground/*` dans `ground/`.
3. Mettre à jour `SRC` / `OUT` dans `tools/prepare_ground.py`.

Les IDs Roblox de ces images sont dans `src/shared/ArenaConfig.json` (clé `Ground`) :
les déplacer ne change rien au jeu.

## `vfx/ui_src/`, `vfx/fx_src/`, `vfx/ui/`, `vfx/fx/` → `ui/` et `fx/`

Interface (icônes, cartes, bouton de sort) et effets de la météorite, mis dans `vfx/`
**temporairement** pour la même raison.

- `vfx/ui_src/`, `vfx/fx_src/` : images d'origine (ChatGPT). → `assets/ui/src/`, `assets/fx/src/`
- `vfx/ui/`, `vfx/fx/` : versions préparées et envoyées sur Roblox (atlas d'icônes, cartes
  détourées, textures d'effets avec transparence). → `assets/ui/`, `assets/fx/`
- `vfx/Meteor.fbx` : roche de la météorite (source `assets/fx/Meteor.blend`). → `assets/fx/`
- Scripts de préparation : `tools/prepare_ui_fx.py` et `tools/prepare_xp_bar.py` (mettre à jour les chemins en haut de `prepare_ui_fx.py`).

Les IDs Roblox sont dans `src/shared/Config.luau` (`Config.Assets`) : déplacer les fichiers
ne change rien au jeu.
