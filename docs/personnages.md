# Personnages — conception

Trois personnages à la sortie : **Mage de feu** (existant), **Chevalier**, **Rôdeur**.
Chaque personnage a **sa façon de bouger pour faire des dégâts**, pas seulement d'autres sorts :

| Perso      | Façon de jouer                  | Mécanique signature            | Distance aux ennemis |
|------------|---------------------------------|--------------------------------|----------------------|
| Mage       | se placer, laisser brûler       | (à ajouter : brûlure cumulée)  | moyenne              |
| Chevalier  | plonger dans la horde           | Charge + Bouclier épineux      | au contact           |
| Rôdeur     | courir, tirer, piéger           | tir continu + Pièges + Marque  | loin                 |

Même structure pour les trois, calquée sur le mage :
- 1 **arme de base** automatique + ses bonus ;
- 2 **sorts** débloqués par une carte (`Kind = "spell"`), chacun avec 3 bonus ;
- 3 **évolutions** (`Kind = "evolution"`, `RequiresMax`) ;
- les **bonus communs** restent partagés : Vitesse, Sagesse, Aimant, Vitalité, Régénération.

Toutes les valeurs ci-dessous sont des **valeurs de départ**, à ajuster en test.
Repères actuels : slime vert 100 PV, boule de feu 100 dégâts, météorite 300, joueur 100 PV / vitesse 16.

---

## Chevalier

> Une armure qui avance dans la horde. Plus il est entouré, plus il frappe fort.

### Stats de départ
| Stat | Valeur | (mage) |
|------|--------|--------|
| MaxHealth | 160 | 100 |
| MoveSpeed | 14 | 16 |
| PickupRadius | 6 | 8 |
| Armor (nouveau) | 2 — retiré à chaque coup reçu (min. 1) | 0 |

> **Rage retirée (2026-11-27)** : la jauge n'était pas lisible en jeu. En échange, le
> Balayage frappe plus souvent (recharge 0,9 s au lieu de 1,1 s).

### Arme de base : Balayage
Coup d'épée en arc **devant lui, dans le sens de la marche** (dernière direction s'il est immobile).
Repousse légèrement : il se crée de la place sans fuir.

| Stat | Valeur |
|------|--------|
| CleaveDamage | 120 |
| CleaveRange | 9 studs |
| CleaveArc | 140° |
| CleaveCooldown | 1,1 s |
| CleaveKnockback | 3 studs |

Bonus :
| Id | Titre | Effet | Max |
|----|-------|-------|-----|
| cleaveDamage | Tranchant | +30 % dégâts | 8 |
| cleaveRange | Allonge | +1,5 stud de portée | 5 |
| cleaveCooldown | Cadence | délai × 0,88 | 5 |
| cleaveArc | Grand arc | +40° d'arc | 3 |
| armor | Armure | +1 d'armure | 5 |
| bloodthirst | Soif de sang | +0,5 PV rendu par ennemi tué | 3 |

### Sort 1 : Charge (visé, comme le phénix)
Il fonce sur **25 studs** en 0,35 s dans la direction visée, **invulnérable pendant la charge**.
**200** dégâts à tout ce qui est sur sa route, ennemis repoussés de 8 studs sur les côtés, invulnérable pendant la charge.
Recharge **9 s**. Sert à entrer dans un groupe… ou à sortir d'un encerclement.

| Id | Titre | Effet | Max |
|----|-------|-------|-----|
| chargeDamage | Impact | +40 % dégâts | 4 |
| chargeCooldown | Élan guerrier | recharge × 0,85 | 4 |
| chargeShock | Onde de choc | onde à l'arrivée, rayon +3 studs (0 → 9) | 3 |

### Sort 2 : Bouclier épineux (bouton, sans visée)
Pendant **4 s** : dégâts reçus **−60 %**, chaque coup reçu renvoie **150 %** des dégâts à l'attaquant,
et les slimes à moins de **20 studs** foncent sur lui (provocation : ils se rassemblent pour le Balayage).
Recharge **14 s**.

| Id | Titre | Effet | Max |
|----|-------|-------|-----|
| shieldDuration | Endurance | +1 s de durée | 3 |
| shieldReflect | Ronces d'acier | +40 % de dégâts renvoyés | 4 |
| shieldCooldown | Garde | recharge × 0,85 | 4 |

### Évolutions
| Id | Titre | Requiert au max | Effet |
|----|-------|-----------------|-------|
| whirlwind | Tourbillon | cleaveArc + cleaveCooldown | le Balayage devient un tourbillon à 360° qui frappe toutes les 0,35 s |
| earthquake | Séisme | chargeDamage + chargeCooldown | la Charge laisse une faille brûlante : 80 dégâts / s pendant 3 s |
| fortress | Forteresse | shieldDuration + shieldReflect | le Bouclier se lance tout seul dès qu'il est prêt et qu'un ennemi est à 12 studs, et explose à la fin : rayon 15, dégâts = total renvoyé |

---

## Rôdeur

> Un archer qui ne s'arrête jamais. Il vise avec ses pieds.

### Stats de départ
| Stat | Valeur | (mage) |
|------|--------|--------|
| MaxHealth | 80 | 100 |
| MoveSpeed | 19 | 16 |
| PickupRadius | 10 | 8 |
| CritChance (nouveau) | 10 % | — |
| CritMult (nouveau) | ×2 | — |

> **Élan retiré (2026-11-27)** : la jauge n'était pas lisible en jeu. En échange, les
> flèches partent plus souvent (recharge 0,45 s au lieu de 0,6 s).

### Arme de base : Flèches
Tir automatique **continu vers l'ennemi le plus proche**, y compris dans son dos pendant
qu'il fuit (kiting). Sans ennemi à portée, il tire devant lui s'il court.
Les flèches **traversent** plusieurs ennemis : on aligne la horde derrière soi.

| Stat | Valeur |
|------|--------|
| ArrowDamage | 80 |
| ArrowCooldown | 0,6 s |
| ArrowCount | 1 (éventail de 12° entre deux flèches) |
| ArrowPierce | 2 ennemis traversés |
| ArrowRange | 60 studs (vitesse 120 studs/s) |

Bonus :
| Id | Titre | Effet | Max |
|----|-------|-------|-----|
| arrowDamage | Pointes acérées | +30 % dégâts | 8 |
| quiver | Carquois | +1 flèche par tir | 4 |
| pierce | Perforation | +2 ennemis traversés | 3 |
| arrowCooldown | Tir rapide | délai × 0,88 | 5 |
| lynx | Œil de lynx | +8 % de critique | 4 |

### Sort 1 : Pièges (automatique)
Tant qu'il bouge, il pose un piège **derrière lui toutes les 3 s** (5 sur la carte au maximum,
le plus ancien disparaît). Au contact d'un slime : explosion **180** dégâts, rayon **7**,
les slimes touchés sont **immobilisés 1 s**.
On attire la horde dans ses propres pièges ; les arbres-obstacles font de bons goulots.

| Id | Titre | Effet | Max |
|----|-------|-------|-----|
| trapDamage | Poudre noire | +40 % dégâts | 4 |
| trapCapacity | Collet | +2 pièges max, pose × 0,85 | 4 |
| trapRadius | Grosse charge | rayon × 1,2 | 3 |

### Sort 2 : Marque du chasseur (visé)
Marque l'ennemi **le plus résistant** dans la direction visée (les boss en priorité) pendant **6 s** :
il subit **+100 % de dégâts** et les flèches qui passent près de lui **se courbent vers lui**.
S'il meurt marqué, la marque saute sur l'ennemi le plus résistant à proximité.
Recharge **12 s**. C'est l'outil anti-boss et anti-élite.

| Id | Titre | Effet | Max |
|----|-------|-------|-----|
| markDuration | Traque | +2 s de durée | 3 |
| markBonus | Point faible | +40 % de dégâts sur la cible marquée | 4 |
| markCooldown | Instinct | recharge × 0,85 | 4 |

### Évolutions
| Id | Titre | Requiert au max | Effet |
|----|-------|-----------------|-------|
| arrowStorm | Tempête de flèches | quiver + arrowCooldown | une salve de 12 flèches en cercle toutes les 3 s |
| minefield | Champ de mines | trapDamage + trapCapacity | les pièges se réarment une fois, et une explosion déclenche les pièges voisins (réaction en chaîne) |
| predator | Prédateur | markBonus + markCooldown | chaque élite ou boss qui apparaît est marqué tout seul ; tuer une cible marquée recharge la Marque |

---

## Mage de feu : ajout proposé pour l'aligner

**Brûlure cumulée** : chaque coup de feu (boule, météorite, phénix) ajoute une charge de brûlure
(+15 % de dégâts reçus par charge) ; à **5 charges**, l'ennemi explose (rayon 6, 150 dégâts) et
les charges retombent à 0. Ses sorts se complètent au lieu de seulement s'additionner.

---

## Équilibrage : repères

| Perso | Dégâts de base / s (une cible) | Points forts | Points faibles |
|-------|--------------------------------|--------------|----------------|
| Mage | ~100 par boule au contact | zone, sûr | peu de contrôle sur les boss |
| Chevalier | ~135, en arc | tient face à la foule | lent, à la merci des tireurs/kiting des boss |
| Rôdeur | ~180 | boss, cible unique | fragile, puni s'il s'arrête (choix de cartes, pièges de foule) |

Les hordes (cercle qui se referme) testent chaque perso différemment : le Mage brûle le cercle,
le Chevalier le traverse avec la Charge, le Rôdeur doit le percer avec des flèches alignées.

---

## Impacts techniques

- **`Config.Characters`** : stats de départ, arme de base, liste des bonus propres à chaque perso.
  `Config.Upgrades` gagne un champ `Character = "knight"` (absent = bonus commun).
- **Boutique** : `might` vise aujourd'hui `FireballDamage` → passer à un multiplicateur
  générique `DamageMult`. `extraBall` devient un bonus de départ par perso
  (Mage : +1 boule ; Chevalier : +40° d'arc ; Rôdeur : +1 flèche).
- **Nouvelles stats communes** : `Armor`, `CritChance`, `CritMult`, `DamageMult`.
- **Écran de choix du perso** avant la partie ; perso choisi gardé dans le profil
  (`Profiles.luau`). Déblocage : les 3 libres à la sortie, ou Chevalier / Rôdeur achetés en pièces.
- **Simulation** : Balayage, Charge et explosions de pièges = requêtes dans la grille spatiale
  (`queryTargets`) comme les boules de feu. Flèches = projectiles simulés côté serveur
  en tableau (pas de Part par flèche côté serveur), dessinés par le client en pool.
  Provocation du Bouclier = cible forcée dans la boucle des ennemis.
- **Personnages 3D** : aujourd'hui avatar par défaut ; une silhouette distincte par perso
  (armure, cape + arc) aidera beaucoup à les reconnaître en vue iso.

---

## Images à générer (ChatGPT)

Même style pour toutes : low-poly premium, couleurs franches, lisible de loin, cohérent avec
les icônes existantes (`assets/vfx/ui/ui_icons.png`).

1. **`assets/vfx/ui/knight_icons.png`** — atlas 4×4 (1024×1024, cases de 256), fond transparent.
   Ordre : cleave, cleaveDamage, cleaveRange, cleaveCooldown, cleaveArc, armor, bloodthirst,
   rageKeep, charge, chargeDamage, chargeCooldown, chargeShock, thornShield, shieldDuration,
   shieldReflect, shieldCooldown.
2. **`assets/vfx/ui/ranger_icons.png`** — atlas 4×4, même format. Ordre : arrow, arrowDamage,
   quiver, pierce, arrowCooldown, lynx, secondWind, trap, trapDamage, trapCapacity, trapRadius,
   mark, markDuration, markBonus, markCooldown, (case vide).
3. **`assets/vfx/ui/evolution_icons.png`** — atlas 4×4, même format. Ordre : whirlwind,
   earthquake, fortress, arrowStorm, minefield, predator, rage (jauge), momentum (jauge),
   reste vide (futurs persos).
4. **`assets/vfx/ui/portraits.png`** — 3 portraits côte à côte (1536×512, cases de 512),
   fond transparent : Mage de feu, Chevalier, Rôdeur. Pour l'écran de choix.

État : les 4 images sont faites. Sources brutes dans `assets/vfx/ui_src/`, versions propres
(halo et voile blanc retirés, cases recentrées) générées dans `assets/vfx/ui/` par
`uv run --with numpy --with pillow python tools/prepare_ui_fx.py characters`.
IDs Roblox à ranger dans `Config.Assets` (`KnightIcons`, `RangerIcons`, `EvolutionIcons`, `Portraits`).

### Prompts

**Atlas Chevalier**
```
A 4x4 grid sprite sheet of 16 game ability icons for a fantasy knight character, 1024x1024,
each icon centered in its own 256x256 cell, transparent background, no borders between cells.
Style: premium low-poly 3D render, bold saturated colors, chunky readable silhouettes,
soft top-left lighting, steel grey + crimson red + gold palette, readable at 64 px.
Row 1: a sword slashing in a wide arc; a glowing sharp sword edge; a long sword with a
stretch arrow; a sword with speed lines.
Row 2: a wide 260-degree slash arc; a heavy steel breastplate; a red blood drop with a
small heart; a furious red flame skull helmet.
Row 3: an armored knight charging forward with dust trail; a shoulder impact with shards;
a charging boot with a clock; a circular ground shockwave.
Row 4: a round shield covered in steel thorns; the thorn shield with an hourglass;
the thorn shield with red spikes bursting outward; the thorn shield with a clock.
Avoid: text, letters, numbers, drop shadows outside the icon, frames, background scenery.
```

**Atlas Rôdeur**
```
A 4x4 grid sprite sheet of 16 game ability icons for a forest ranger archer character,
1024x1024, each icon centered in its own 256x256 cell, transparent background, no borders.
Style: premium low-poly 3D render, bold saturated colors, chunky readable silhouettes,
soft top-left lighting, forest green + leather brown + wind cyan palette, readable at 64 px.
Row 1: a single arrow in flight; a razor-sharp glowing arrowhead; a leather quiver full of
arrows; an arrow piercing through three green slimes.
Row 2: three arrows with speed lines; a golden lynx eye; a swirl of wind around running boots;
a wooden spike trap with a fuse.
Row 3: the trap exploding in orange fire; two traps side by side; a large black powder bomb;
a red hunter's crosshair mark.
Row 4: the crosshair with an hourglass; the crosshair over a cracked weak point;
the crosshair with a clock; empty cell.
Avoid: text, letters, numbers, drop shadows outside the icon, frames, background scenery.
```

**Atlas Évolutions**
```
A 4x4 grid sprite sheet of game icons, 1024x1024, each centered in its own 256x256 cell,
transparent background, no borders. Style: premium low-poly 3D render, bold saturated colors,
golden glowing aura on the first six (legendary feel), readable at 64 px.
Row 1: a spinning steel whirlwind of blades; a burning lava fissure splitting the ground;
a thorned golden fortress shield exploding with light; a storm of arrows in a full circle.
Row 2: a chain of traps exploding one after another; a predator's golden eye with a crosshair;
a red rage flame emblem; a cyan wind swirl emblem.
Rows 3 and 4: empty.
Avoid: text, letters, numbers, drop shadows outside the icon, frames, background scenery.
```

**Portraits**
```
Three character portraits side by side, 1536x512, each centered in its own 512x512 cell,
transparent background. Style: premium low-poly 3D render, bold saturated colors,
chunky stylized proportions, 3/4 front view, bust shot, consistent lighting.
1: a fire mage in a red and orange robe with a flaming hood and fire in one hand.
2: a knight in heavy steel and crimson armor with a horned helmet, sword on the shoulder.
3: a ranger in a green hooded cloak with a leather quiver, holding a bow.
Avoid: text, background scenery, drop shadows outside the figure, realistic style.
```
