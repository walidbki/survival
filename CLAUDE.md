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
- HUD : **rien au centre en haut** pendant le jeu (ça cache la vue, surtout sur téléphone).
  Barre d'XP fine (22 px) dans la bande des boutons Roblox, à droite du menu / chat
  (`ProgressionUI`, placée d'après `GuiService.TopbarInset`).
  Tués / vague (« Vague 4/10 », jauge et détail de la phase) / pièces en haut à droite à
  hauteur des boutons Roblox (`RunUI`), barre du boss et bouton « Prêt » en bas au centre,
  sorts en bas à droite.

## Boucle de jeu

Réglages dans `src/shared/Config.luau` (`Run`, `Pickups`, `Shop`, `Player`, `Upgrades`, `Enemy.Variants`).

- **Partie en vagues** (`Run.luau` garde l'état, `Combat.server.luau` change les phases) :
  `Config.Run.WaveCount` (10) vagues de `Config.Run.Waves`. Chaque vague : phase `fight`
  (**pas de chrono** : `Count` slimes × densité apparaissent, horde quand la fraction
  `Horde.HordeAt` est apparue si `Horde`, boss si `Boss`,
  événement si `Event`), phase `clear` (plus d'apparitions, les survivants foncent, flèches
  `WavePointers.client.luau` sous `Rush.ArrowsBelow`), phase `break` (`BreakDuration` s :
  gemmes / pièces / coffres ramassés, bouton « Prêt » → remote `WaveReady`). Les cartes de
  niveau et les coffres s'ouvrent dès qu'ils sont gagnés, en combat comme en pause (le jeu se
  met en pause pendant le choix). Attributs : `RunWave`, `RunPhase`, `RunPhaseLeft` (pause),
  `RunRemaining` (slimes à tuer : à venir + en vie), `RunWaveTotal` (pour la jauge).
  PV / dégâts des slimes selon la vague. Vague 5 = boss, vague 10 = Roi : le tuer = victoire ;
  tous les joueurs morts = défaite. Le temps de jeu (`RunTime`, arrêté pendant cartes / coffre)
  n'est plus affiché : il sert seulement aux durées internes (événements, gemmes). Record du
  profil = vagues terminées (`BestWave`). Fin → bilan, pièces gagnées, écran de fin (`EndScreen.client.luau`),
  « Rejouer » → `Run.restart()` (abonnés : `Run.onReset`).
- **Personnages** (`Config.Characters`, conception dans `docs/personnages.md`) : choisis au début
  de chaque partie sur `CharacterSelect.client.luau` (jeu en pause, attribut `CharacterPick`,
  remote `ChooseCharacter`), dernier choix gardé dans le profil. Stats de départ par perso ;
  bonus de niveau / boutique avec `Character = "id"` réservés à ce perso, sans = communs.
  `Ready = false` = carte « Bientôt ».
  - **Modèles 3D à la place de l'avatar** (`CharacterRigs.server.luau`) : champ
    `Model = { AssetId, Rig, Anims }` d'un personnage. Sans `Model` : avatar Roblox.
    **Mesh skinné** (un seul corps + squelette, pas de pièces R15 découpées) : le serveur charge le
    modèle (InsertService), garde la `RootPart` de l'import (renommée `SkinRoot`, porte les `Bone`)
    soudée à un HumanoidRootPart + Humanoid, et remplace le personnage du joueur (sans `Animate`).
    GLB dans `assets/vfx/` (seul dossier d'upload autorisé dans Studio).
  - **Chevalier** : modèles Tripo `assets/knight/{body,shield,sword}` (FBX + textures).
    `tools/blender/rig_knight.py` : import, 5 studs, squelette R15 (hanches sous la ceinture,
    genoux aux genouillères), poids par zone (cape / pan de tunique sur le bassin), T-pose →
    bras baissés, main gauche supprimée (cachée par le bouclier), épée / bouclier sur les os
    `SwordGrip` / `ShieldGrip`. Chaîne en une commande, en tâche de fond (chemins absolus) :
    `blender -b --factory-startup --python tools/blender/rig_knight.py --python
    tools/blender/knight_anims.py --python tools/blender/export_skinned_character.py --
    <assets/vfx/KnightSkinned.glb> <src/shared/KnightRig.json> <src/shared/KnightAnims.json>`,
    puis renvoyer le GLB et changer `AssetId`. L'import Roblox ne garde pas les os de prise :
    l'épée / le bouclier suivent la main / l'avant-bras par calcul (Motor6D.Transform).
    Ancien chevalier procédural : `build_knight.py` + `export_character.py` (asset 121866864780859).
  - **Animations maison** (`Model.Anims = "KnightAnims"`) : dict `ANIMS` de `knight_anims.py`
    (angles en degrés dans le repère Blender : conventions en tête du fichier). Lecture
    identique dans Blender et dans le jeu (`CharacterAnimator.client.luau`) : Catmull-Rom entre
    les clés, Idle / Run selon la vitesse, action par-dessus déclenchée par `KitFx` (cleave →
    Cleave, charge → Charge, shock / fissure → Slam, shield / fortress → Shield, dodge → Dodge),
    sur le haut du corps (`Layer = "upper"` : frappe en courant) ou tout le corps, bouclier
    toujours droit face à l'avant. Chaque client anime tout le monde (Bone.Transform).
    Changer une anim : éditer `ANIMS`, relancer `knight_anims.py` dans Blender (aperçu, panneau
    « Chevalier » = `knight_anim_panel.py`) puis la chaîne d'export (seul le JSON change : pas de
    renvoi du GLB si le modèle n'a pas bougé). Pieds au sol : vérifier le point le plus bas.
  - **Rôdeur** (asset 80484420531902) : modèle Tripo `assets/archer` (UN seul mesh : arc, corde,
    carquois et cape compris). **Ne pas le découper** (refusé par l'utilisateur) : skinné par
    `tools/blender/rig_archer.py` (17 os : R15 + `Cape`). Arc rigide sur `LeftHand` (orienté par
    `LeftWrist`), corde repérée par sa couleur beige ; carquois rigide sur `UpperTorso`. Tripo a
    fusionné des objets distincts (bout de l'arc / botte, carquois / capuche) : le mesh est séparé
    (sommets dupliqués) SEULEMENT le long de ces coutures, sinon ces faces s'étirent.
    Animations : `archer_anims.py` (Idle, Run, Shoot, Mark, Trap, Dodge ; tir par cinématique
    inverse `draw()`), aperçu à boutons (onglet « Rodeur ») : `archer_preview.py` →
    `assets/vfx/characters/archer/ArcherTripo.blend`. Export (en tâche de fond, chemins absolus) :
    `blender -b --factory-startup --python tools/blender/rig_archer.py --python
    tools/blender/export_archer.py -- <assets/vfx/ArcherSkinned.glb> <src/shared/ArcherRig.json>
    <src/shared/ArcherAnims.json>` (clés échantillonnées à 30 images/s depuis Blender). Avec un
    seul mesh, l'import Roblox met les os DANS ce MeshPart : `CharacterRigs` le prend comme
    `SkinRoot` visible. KitFx : arrows → Shoot (haut du corps : tir en courant ; relancé à chaque
    flèche sans fondu, accéléré selon la stat `ArrowCooldown`, ne coupe pas une autre action),
    markCast (envoyé par `RangerKit` au lancer) → Mark, trapPlace → Trap, dodge → Dodge.
  `DamageMult` multiplie tous les dégâts (bonus de boutique Puissance).
  - Kits : `KnightKit.luau` (Balayage, Charge, Bouclier épineux) et `RangerKit.luau`
    (flèches vers l'ennemi le plus proche, Pièges, Marque), appelés par `Combat.server.luau` avec un contexte
    (requêtes, dégâts, poussée). Sorts : remote `KitCast(nom, direction)` ; effets : remote
    `KitFx(genre, …)` → `KnightClient` / `RangerClient.client.luau`.
    Pas de jauge Rage / Élan : retirées à la demande de l'utilisateur (2026-11-27).
    Réglages fixes dans `Config.Knight` / `Config.Ranger`, valeurs qui évoluent = stats.
  - Ne jamais appeler `queryTargets` pendant qu'on parcourt son résultat (tampon partagé) :
    noter les cibles d'abord, frapper ensuite. Idem dans les rappels `onKill` (différer).
  - Icônes des kits : `Config.Assets.KitAtlases` (vides = pastilles de couleur), clé
    `Icon = "knight:charge"`.
- **Marchand de pause** (`Config.Merchant`, `Merchant.luau`, `MerchantUI.client.luau`) :
  pendant la phase `break`, étal au-dessus du bouton « Prêt ». Objets à prix fixe payés avec
  les pièces de la partie (`RunCoins`, `Run.spendCoins`), jamais d'aléatoire. La prime de
  vague (`CoinsPerWave`) est versée à chaque pause (plus en fin de partie) ; les pièces
  dépensées ne vont pas au profil. Remote `MerchantBuy(id)`, attribut `MerchantCounts`.
  Objet = format d'un bonus (`Progression.applyBonus`) ou `Heal`.
- **Esquive** commune (`Config.Dodge`, `Dodge.client.luau`) : Espace / bouton B / bouton en
  bas à droite. `KitCast("dodge", direction)` → le serveur valide la recharge (attribut
  `DodgeReadyAt`), rend invulnérable un instant et renvoie `KitFx("dodge", …)` ; le client
  fait le déplacement. Icône : `Config.Assets.DodgeIcon` (vide = pastille).
- **Chiffres de dégâts** (`Config.DamageNumbers`, `DamageNumbers.luau`, client seulement) :
  le serveur ajoute au message d'état les dégâts du tick (paires id, montant, au plus
  `MaxPerTick`, les plus gros d'abord). Réserve fixe d'étiquettes recyclées, coups sur le même
  ennemi additionnés, surplus ignoré : coût borné quel que soit le nombre d'ennemis.
- **Vie** (`Progression.luau`) : PV, invulnérabilité courte après un coup, régénération,
  résurrection (bonus de boutique). Les slimes infligent `Variant.Damage` × `Run.damageMult()`.
- **Objets au sol** (`Pickups.luau` → `PickupVisuals.client.luau`) : gemmes d'XP (l'XP ne vient
  que des gemmes), pièces, soin, aimant, coffre de boss. Le gain est décidé dans
  `Combat.server.luau` (`Pickups.setHandler`). Une gemme restée au sol plus de
  `Config.Pickups.GemAutoCollect` s (temps de partie) vole seule vers le joueur le plus proche.
- **Boss** : variantes `Boss = true`, hors grille spatiale (`bosses`, `queryTargets`), charge,
  barre de vie via attributs `BossName / BossHealth / BossMaxHealth` du workspace.
- **Coffre** : bonus appliqués tout de suite, montrés par `ChestUI.client.luau` (attribut `ChestRewards`).
- **Évolutions** : bonus `Kind = "evolution"` avec `RequiresMax`, toujours proposés en premier.
- **Nouveaux ennemis** (`Config.Enemy.Variants`, champ `Behavior`, réglages `Config.Enemy.Behaviors`) :
  Cracheur (`ranged`, projectiles `Projectiles.luau`), Diviseur (`split` → Éclats), Kamikaze (`bomb`,
  explosion annoncée), Gardien (`shield`, −50 % de dégâts autour de lui). Textures `purple`, `teal`,
  `orange`, `ice` (`Config.Enemy.Textures`). **Élites** (`Config.Elites`) : pouvoir encodé sur les 3 bits hauts de l'octet de
  variante (`EnemyProtocol.packVariant`). **Boss** : attaques `Config.Enemy.BossAttacks` (charge,
  frappe au sol, salve, renforts, flaques), enragés sous 50 %.
- **Zones au sol** (`Hazards.luau` → `HazardVisuals.client.luau`) : toujours annoncées par un cercle.
- **Danger / modes** (`RunMods.luau`, `Config.Difficulty`, `Config.Daily`, `Config.Endless`) : choisis
  sur l'écran de départ (2e argument de `ChooseCharacter`, premier joueur du serveur seulement).
  Gagner au danger N débloque N+1. Défi du jour : règles tirées de la date UTC, classement
  OrderedDataStore `SurvivalDailyV2_<jour>` (score = vagues terminées × 10000 + tués).
  Sans fin : débloqué par le défi `win1` ; vagues sans limite après la 10e (boss toutes les
  `BossEvery`, Roi toutes les `KingEvery`), record = vague atteinte.
- **Malédictions** : cartes `Kind = "curse"` (`RunMod` = modificateur de partie). **Relance / Passe /
  Bannissement** : stats `Rerolls`, `Skips`, `Banishes`, remote `CardAction`.
- **Événements** (`Events.luau`, `Config.Events` → `EventVisuals.client.luau`) : ruée vers l'or,
  essaim, nuit, sanctuaire, chasse. Thème d'une vague (champ `Event`, Id ou `"random"`) :
  lancés au début de la vague, arrêtés avec les apparitions (`Events.endWave`).
- **Méta-progression** (`Meta.luau`) : défis (`Config.Challenges`, conditions codées par Id dans
  `Meta.luau`), quêtes du jour (`Config.Quests`), maîtrise par personnage (`Config.Mastery`),
  bestiaire. Cartes / bonus de boutique avec `Unlock = "idDuDéfi"` verrouillés avant.
  Interface : `HubPanels.luau` (Quêtes / Défis / Bestiaire / Classement).
- **Profils** (`Profiles.luau`, DataStore `SurvivalProfiles_v1`) : pièces, bonus permanents
  (`Config.Shop`), records, méta-progression (attribut `MetaData` en JSON pour l'interface). Si le DataStore échoue (Studio sans « Enable Studio Access to API
  Services »), le profil n'est jamais sauvegardé (pour ne pas écraser une vraie sauvegarde).
- Tests en Studio (attributs du workspace) : `DebugAddXp = N`, `DebugChest = true`,
  `DebugWave = N` (saute au début de la vague N, ex. 5 → boss), `DebugUpgrade = "charge,whirlwind"` (bonus
  appliqués sans conditions), `DebugGodMode = true` (invincible), `DebugEvent = "shrine"`
  (lance un événement). À poser côté serveur (un attribut posé par le client ne remonte pas).

## Images à générer (ChatGPT) — à proposer sans attendre qu'on le demande

Dès qu'une tâche a besoin d'une image (texture, décal, atlas, icône, élément de menu / HUD,
fond d'écran, sprite d'effet ou de particule…), **donner d'office le prompt ChatGPT**,
même si l'utilisateur ne l'a pas demandé. L'utilisateur génère l'image lui-même dans ChatGPT ;
Claude ne la génère pas et n'utilise pas son compte.

- Ne jamais laisser un placeholder sans le dire : s'il en faut un en attendant l'image,
  le signaler et donner le prompt dans la même réponse.
- Pour chaque image, un bloc prêt à copier contenant :
  - le prompt (en anglais), avec le style du jeu : low-poly premium, couleurs franches,
    lisible de loin en vue isométrique, cohérent avec les textures peintes du sol ;
  - taille et ratio (puissance de 2 si c'est une texture), fond transparent ou non,
    tuile répétable sans raccord ou non, disposition de l'atlas (grille, nombre de cases) ;
  - ce qu'il faut éviter (texte, ombres portées, perspective si l'image doit être vue de dessus…).
- Dire aussi : le nom du fichier à enregistrer dans `assets/`, le traitement prévu
  (ex. script de préparation comme `tools/prepare_ground.py`), et où ira l'ID Roblox
  une fois l'image envoyée (`Config.luau`, `ArenaConfig.json`…).
- Regrouper toutes les images d'une même tâche dans une seule liste, pour que
  l'utilisateur les fasse d'un coup.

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
