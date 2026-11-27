# Survival — jeu Roblox (projet Rojo)

## RÈGLE ABSOLUE : les changements se font dans les fichiers, pas dans Studio

Chaque fois que l'utilisateur demande un changement (scripts, parts, map, UI, réglages…),
il doit être fait **dans les fichiers du projet** (`src/` et `default.project.json`),
jamais directement dans Roblox Studio via le MCP — dès que c'est possible avec Rojo.

- Les fichiers sont la source de vérité ; Rojo synchronise vers Studio.
- Un changement fait directement dans Studio est perdu ou écrasé et n'est pas versionné.
- Le MCP Roblox Studio sert à **lire / inspecter / tester** (playtest, console, captures),
  pas à modifier la place.
- Seule exception : ce que Rojo ne peut vraiment pas représenter (ex. terrain sculpté,
  assets insérés depuis le Creator Store qu'il faut ensuite exporter en `.rbxm` dans `src/`).
  Dans ce cas, le signaler à l'utilisateur avant de toucher Studio.

L'utilisateur ne veut jamais avoir à répéter cette règle.

## Guide de conception

`docs/guide_technique.md` décrit le jeu visé (Survivors-like solo, low-poly premium,
centaines d'ennemis, performant sur mobile) et les principes techniques à suivre
(pas d'Humanoid par ennemi, pooling, simulation centralisée, séparation logique/rendu,
mesurer avant d'optimiser). S'y référer avant toute décision de design ou d'architecture.

## Structure

| Fichier / dossier       | Destination dans le jeu                                 |
|-------------------------|---------------------------------------------------------|
| `default.project.json`  | Arbre complet : Workspace (sol, spawn), services        |
| `src/server/`           | `ServerScriptService.Server`                            |
| `src/client/`           | `StarterPlayer.StarterPlayerScripts.Client`             |
| `src/character/`        | `StarterPlayer.StarterCharacterScripts.Character`       |
| `src/shared/`           | `ReplicatedStorage.Shared`                              |
| `src/world/`            | Contenu de `Workspace` généré (`Arena.model.json`)       |
| `tools/`                | Générateurs Node (non synchronisés) : `generate_arena.js` |
| `assets/`               | Sources 3D (Blender, FBX, textures) — non synchronisé par Rojo. Les IDs Roblox des assets envoyés sont dans `src/shared/Config.luau` |

Conventions Rojo : `*.server.luau` = Script, `*.client.luau` = LocalScript,
`*.luau` = ModuleScript, `init.*.luau` = le dossier devient ce script.
Les objets du monde (parts, modèles) se décrivent dans `default.project.json`
ou en fichiers `*.model.json` dans `src/`.

## Map actuelle

- `Workspace.Arena` : arène circulaire de rayon 230 studs, **générée** dans
  `src/world/Arena.model.json` par `node tools/generate_arena.js` (ne pas éditer le JSON à la main).
  Réglages dans `src/shared/ArenaConfig.json` (graine, rayon, chemins, brouillard), aussi lu
  par le jeu (`ReplicatedStorage.Shared.ArenaConfig`).
  - `Wall` : mur invisible (seule collision de la bordure). Les ennemis sont bornés au rayon
    côté serveur (`Combat.server.luau`, `clampToArena`).
  - `Ground` : sol de base (dessus à Y = −0.4) + couches plates empilées tous les 0.03 studs,
    toutes sous Y = 0 pour laisser les effets au-dessus. Textures peintes (ChatGPT, préparées
    par `tools/prepare_ground.py`, IDs dans `ArenaConfig.json` → `Ground`) :
    - matières : `MaterialVariant` (MaterialService, motif Organic) référencés par la
      propriété `MaterialVariant` de chaque pièce (herbe, herbe sombre, terre, pavés, éboulis) ;
    - chemins : bande peinte sur des segments qui suivent la courbe (Texture continu) ;
    - taches d'herbe / de terre, fleurs, détails : décals = Part invisible + Texture qui
      affiche une case d'un atlas.
  - Rojo live réutilise les instances de même nom : toujours donner forme et matière
    explicites aux pièces générées (sinon une ancienne propriété peut rester).
  - Les changements de services dans `default.project.json` (Lighting, MaterialService)
    demandent de reconnecter Rojo pour arriver dans Studio.
  - `Border` : disques d'éboulis seulement.
  - **Kit modulaire** (rochers, falaises, sapins, feuillus, buissons) : PAS dans le Workspace.
    Le générateur l'écrit en données dans `src/shared/BorderData.json` et
    `BorderBuilder.client.luau` le construit sur le client par petits paquets (4 ms par image,
    du plus proche au plus loin) dans `Workspace.Arena.BorderKit`. Raison : recevoir des
    centaines de meshes d'un coup gelait le démarrage ~3 s (mesuré). Conséquence : le kit
    n'apparaît pas dans Studio en mode édition, seulement en playtest.
    Une Part + `SpecialMesh` par objet, texture grise « peinte » teintée par `VertexColor`.
    Source : `assets/environment/EnvKit.blend` ; IDs dans `ArenaConfig.json` (`Kit`).
    Hauteur limitée côté caméra pour ne jamais masquer le joueur ; objets hors champ ou
    cachés par les autres retirés à la génération.
  - **Caméra fixe ⇒ faces invisibles supprimées** : chaque modèle du kit existe en variantes
    pré-tournées (`Rock_A_0`, `Rock_A_1`…) sans dos, dessous ni partie enterrée (−31 % de
    triangles). Elles sont posées **sans rotation aléatoire** (±0.12 rad max) : si la caméra
    change (Yaw / Pitch / FOV), il faut refaire le découpage dans Blender et réenvoyer le kit.
  - **Arbres-obstacles** dans l'arène (`ArenaConfig.Trees`, graine à part : les régler ne
    change pas le reste de la map). Base ronde = zone bloquée (tache de terre `TreeBase`).
    Données dans `src/shared/ArenaTrees.json` ; meshes construits par `ArenaTrees.client.luau`
    (feuillage transparent quand il cache le joueur). Collision : joueur = cylindres invisibles
    `Workspace.Arena.Trees` ; ennemis = `TreeObstacles.luau` côté serveur (glissent le long du
    tronc, contournent de face selon la parité de l'id) ; apparitions et objets au sol repoussés hors des bases.
  - Le générateur recopie le brouillard dans le `Lighting` de `default.project.json`.
- `Workspace.SpawnLocation` au centre, invisible.
- Caméra isométrique fixe (`IsometricCamera.client.luau`, `Config.Camera`) : le générateur
  lit Yaw / Pitch / Distance pour calculer la zone à garder dégagée.
- Contrôles joueur : ceux par défaut de Roblox (déplacement, saut).

## Boucle de jeu

Réglages dans `src/shared/Config.luau` (`Run`, `Pickups`, `Shop`, `Player`, `Upgrades`, `Enemy.Variants`).

- **Partie** (`Run.luau`) : chrono (arrêté pendant cartes / coffre), vagues `Config.Run.Waves`
  selon le temps, hordes en cercle, boss à `BossTimes`, boss final (`king`) à `Duration` :
  le tuer = victoire ; tous les joueurs morts = défaite. Fin → bilan, pièces gagnées,
  écran de fin (`EndScreen.client.luau`), « Rejouer » → `Run.restart()` (abonnés : `Run.onReset`).
- **Vie** (`Progression.luau`) : PV, invulnérabilité courte après un coup, régénération,
  résurrection (bonus de boutique). Les slimes infligent `Variant.Damage` × `Run.damageMult()`.
- **Objets au sol** (`Pickups.luau` → `PickupVisuals.client.luau`) : gemmes d'XP (l'XP ne vient
  que des gemmes), pièces, soin, aimant, coffre de boss. Le gain est décidé dans
  `Combat.server.luau` (`Pickups.setHandler`).
- **Boss** : variantes `Boss = true`, hors grille spatiale (`bosses`, `queryTargets`), charge,
  barre de vie via attributs `BossName / BossHealth / BossMaxHealth` du workspace.
- **Coffre** : bonus appliqués tout de suite, montrés par `ChestUI.client.luau` (attribut `ChestRewards`).
- **Évolutions** : bonus `Kind = "evolution"` avec `RequiresMax`, toujours proposés en premier.
- **Profils** (`Profiles.luau`, DataStore `SurvivalProfiles_v1`) : pièces, bonus permanents
  (`Config.Shop`), records. Si le DataStore échoue (Studio sans « Enable Studio Access to API
  Services »), le profil n'est jamais sauvegardé (pour ne pas écraser une vraie sauvegarde).
- Tests en Studio (attributs du workspace) : `DebugAddXp = N`, `DebugChest = true`,
  `DebugRunTime = secondes` (ex. 178 → boss).

## Commandes

Outils gérés par Rokit (`rokit.toml`).

- `rojo serve` — synchronisation live avec Studio (plugin Rojo → Connect).
- `rojo build -o survival.rbxl` — génère le fichier de place depuis les fichiers.

## Diagnostic des blocages

- `src/shared/Trace.luau` : journal d'événements (`Trace.mark`), sections mesurées
  (`Trace.section` sans yield, aussi visibles au MicroProfiler ; `Trace.done` avec attentes),
  connexions mesurées (`Trace.connect(signal, nom, fn)`, notées seulement si > 30 ms).
- `HitchMonitor.client.luau` : image > 0,25 s, coupure de l'état ennemis > 0,6 s, chargement
  des assets du jeu (préchargés et chronométrés), bilan à 30 s. Rapport dans la console (F9),
  et dans le panneau LOG (bouton en haut à droite : résumé + graphe, démarrage, un blocage
  par page, journal ; fait pour des captures sur mobile). Test : `player:SetAttribute("DebugLogPage", n)`.
- `HitchMonitor.server.luau` : Heartbeat serveur > 0,25 s (aussi envoyé au panneau LOG) + rapports des clients.
- Dans Studio, client et serveur partagent un processus : un gel apparaît des deux côtés,
  et le démarrage de Studio produit lui-même des gels. Tester sur téléphone pour conclure.
