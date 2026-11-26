# Guide technique --- Survivors-like Roblox performant

## Objectif du projet

Créer un jeu Roblox **solo-player, auto-shooter, Survivors-like /
roguelite**, avec : - une direction artistique **stylized low-poly
premium** ; - des personnages et ennemis beaux, lisibles et
reconnaissables ; - des maps riches visuellement, mais compactes et
économiques ; - des attaques spectaculaires ; - un grand nombre
d'ennemis simultanément à l'écran ; - de bonnes performances, en
particulier sur les téléphones Android modestes.

La performance doit être une contrainte de conception dès le prototype,
pas une phase de correction à la fin du développement.

> Principe directeur : donner l'impression d'un monde et d'un combat
> très riches, tout en limitant le nombre de calculs, d'instances, de
> polygones, de lumières et de particules réellement nécessaires.

Les chiffres de ce document sont des **budgets de départ à mesurer**,
pas des limites techniques garanties de Roblox. Ils devront être ajustés
à partir de tests sur appareils réels.

------------------------------------------------------------------------

# 1. Direction artistique : Stylized Low-Poly Premium

Éviter le low-poly trop cubique ou l'aspect « pâte à modeler ».
Rechercher plutôt : - des silhouettes fortes et des proportions
travaillées ; - des volumes simples, mais des formes organiques ; - des
textures peintes à la main (*hand-painted*) ; - des ombres et variations
de couleurs peintes dans les textures ; - une palette cohérente par
biome ; - des effets lumineux stylisés qui mettent les attaques en
valeur.

Le niveau de détail doit être concentré là où il est visible :
silhouette, visage, yeux, accessoires majeurs et zones qui attirent
naturellement le regard.

## 1.1 Budgets de géométrie de départ

  Type de modèle              Budget indicatif
  ------------------- ------------------------
  Petit ennemi              300--800 triangles
  Ennemi standard         800--1 500 triangles
  Ennemi élite          1 500--3 000 triangles
  Boss                  3 000--8 000 triangles
  Personnage joueur     3 000--6 000 triangles

Ces valeurs sont des objectifs initiaux, pas des quotas absolus. Un
modèle plus dense peut être acceptable s'il est peu nombreux et
important visuellement. À l'inverse, un ennemi standard présent par
centaines doit rester particulièrement économique.

## 1.2 Simuler les détails avec les textures

Éviter de modéliser chaque petit détail. Peindre dans les textures : -
coutures et motifs d'armure ; - petites plaques métalliques ; - écailles
et motifs de peau ; - détails des vêtements ; - ombres douces et
variations de couleur.

Privilégier des textures hand-painted lisibles à distance. Éviter les
détails très fins qui disparaissent lorsque la caméra est éloignée.

## 1.3 Créer des variantes à partir d'un même modèle

Construire une bibliothèque de modèles de base, puis créer des variantes
sans refaire toute la géométrie.

Exemple pour un monstre : - vert : version standard ; - rouge : version
rapide ; - bleu : version résistante ; - noir : version élite ; - doré :
version rare.

Réutiliser autant que possible : - le même mesh ; - le même squelette et
les mêmes animations ; - la même structure de données ; - la même
logique de déplacement.

Varier les couleurs, textures, accessoires et effets visuels. Les
variantes doivent rester suffisamment distinctes pour être identifiables
en plein combat.

------------------------------------------------------------------------

# 2. Construire une map riche à faible coût

Éviter une map gigantesque remplie d'objets uniques. Préférer une arène
compacte et bien composée, construite à partir de kits modulaires.

## 2.1 Kits modulaires

Créer une bibliothèque limitée d'assets réutilisables, par exemple : - 5
rochers ; - 5 arbres ; - 3 buissons ; - 4 plantes ; - 3 éléments de
décor ; - 3 bâtiments ou ruines ; - quelques éléments de terrain.

Créer de la variété grâce à : - des rotations différentes ; - des
échelles variées, dans des limites crédibles ; - des combinaisons
d'éléments ; - des variations de couleurs et de matériaux.

Ne pas multiplier inutilement les MeshParts ou les matériaux uniques.
Réutiliser les mêmes ressources lorsque c'est possible afin de favoriser
les optimisations de rendu.

## 2.2 Cacher les limites de la zone jouable

Construire une zone jouable relativement petite, mais donner une
impression d'espace grâce à : - montagnes et falaises en arrière-plan
; - arbres géants ; - ruines et éléments qui cassent les lignes de vue
; - reliefs qui bloquent naturellement le regard ; - brouillard ou
atmosphère pour masquer les limites éloignées.

La caméra et la composition de la map doivent être pensées ensemble.

## 2.3 Niveaux de détail et distance

Prévoir plusieurs niveaux de représentation : - **proche** : modèle
détaillé ; - **moyenne distance** : modèle simplifié ; - **loin** :
silhouette, élément statique simplifié ou absence de rendu si non
visible.

Pour les arbres, par exemple, utiliser un modèle détaillé à proximité et
une silhouette simplifiée au loin.

Ne pas appliquer un système de LOD complexe à chaque objet sans mesure
préalable. Commencer par les éléments statiques nombreux et visibles à
grande distance.

------------------------------------------------------------------------

# 3. Ennemis : concevoir pour des centaines d'instances

C'est l'un des systèmes les plus importants du projet. Le jeu doit être
pensé pour supporter un grand nombre d'ennemis sans que chacun utilise
toute la machinerie d'un NPC Roblox classique.

## 3.1 Éviter un Humanoid par ennemi standard

Un ennemi standard a généralement besoin de : - se déplacer vers le
joueur ; - s'orienter ; - recevoir des dégâts ; - mourir ; -
éventuellement jouer une animation.

Un `Humanoid` peut apporter des fonctionnalités inutiles pour ce cas.
Étudier un contrôleur personnalisé plus léger avec : - un `Model` ; - un
`AnimationController` uniquement si nécessaire ; - des données de
gameplay conservées dans des tables ; - un système de déplacement
personnalisé ; - une hitbox mathématique ou simplifiée.

Ne pas supprimer un système Roblox utile sans benchmark : comparer une
version Humanoid et une version personnalisée dans une scène de test.

## 3.2 Centraliser les mises à jour

Éviter une boucle indépendante coûteuse par ennemi. Utiliser un
gestionnaire centralisé qui met à jour les ennemis par lots.

Fréquences initiales à tester :

  Opération                                        Fréquence indicative
  ------------------------------------ --------------------------------
  Simulation du déplacement                                   10--15 Hz
  Recherche ou réévaluation de cible                            2--5 Hz
  Calcul des dégâts                                       À l'événement
  Mise à jour visuelle                   Selon la distance et le besoin
  Interpolation du rendu                   À chaque frame si nécessaire

Principe : 1. calculer périodiquement la position logique ; 2. conserver
la position précédente et la nouvelle position ; 3. interpoler
visuellement entre les deux ; 4. adapter la fréquence selon la distance
et la visibilité.

L'interpolation peut rendre le mouvement visuellement fluide malgré une
simulation moins fréquente. Éviter toutefois de faire tourner une boucle
de rendu coûteuse pour des ennemis invisibles ou très éloignés.

## 3.3 Object pooling

Ne pas détruire puis recréer continuellement les ennemis.

Créer un pool de modèles préchargés : 1. récupérer un ennemi inactif ;
2. réinitialiser ses données et son apparence ; 3. le repositionner et
l'activer ; 4. à sa mort, jouer l'effet nécessaire ; 5. le désactiver et
le remettre dans le pool.

Réinitialiser soigneusement toutes les propriétés : santé, vitesse,
état, transparence, particules, animations, attributs et connexions
éventuelles.

Le pooling réduit les créations/destructions répétées et les pics
d'activité. Il ne réduit pas à lui seul le coût du rendu des ennemis
actifs.

## 3.4 Réduire la physique et les collisions

Les ennemis n'ont généralement pas besoin de se pousser physiquement les
uns les autres.

Approche recommandée : - désactiver les collisions physiques entre
ennemis ; - utiliser des groupes de collision adaptés ; - piloter le
déplacement par script ; - détecter les attaques par distance ou hitbox
simplifiée ; - éviter les ragdolls physiques pour les ennemis standards.

Si les monstres doivent éviter de se superposer, utiliser une séparation
légère par steering ou une résolution de proximité limitée aux voisins.

## 3.5 Spatial hashing

Pour éviter de comparer chaque ennemi à tous les autres, diviser la map
en cellules spatiales.

Exemple : - cellules de 10 studs pour commencer ; - enregistrer les
ennemis dans leur cellule ; - pour une recherche locale, ne consulter
que la cellule courante et les cellules voisines.

À ajuster selon la taille de l'arène et la densité des ennemis. Cette
technique est utile pour les recherches de proximité, les interactions
locales et certaines détections de collision.

------------------------------------------------------------------------

# 4. VFX et attaques : spectaculaire sans surcharge

Les effets d'attaque sont une grande partie de l'identité du jeu. Il
vaut mieux des modèles relativement simples avec des attaques très
lisibles et satisfaisantes que des modèles détaillés avec des effets
fades.

## 4.1 Construire les attaques en couches

Exemple d'une boule de feu : 1. projectile simple ; 2. traînée ; 3.
quelques particules ; 4. effet d'impact ; 5. cercle ou marque au sol ;
6. son court et satisfaisant.

Utiliser des effets préfabriqués et réutilisables. Ne pas créer une
nouvelle architecture de VFX pour chaque attaque.

## 4.2 Textures animées et spritesheets

Utiliser des textures animées ou spritesheets pour : - explosions ; -
impacts ; - flammes ; - éclairs stylisés ; - cercles magiques ; - auras
et flashes.

Une animation de texture peut remplacer une géométrie 3D complexe. Les
textures doivent rester lisibles à la taille réelle affichée à l'écran.

## 4.3 Pooling des VFX

Créer des pools séparés pour les effets fréquents : - explosions ; -
impacts ; - traînées ; - cercles magiques ; - effets de dégâts.

Réinitialiser chaque effet avant réutilisation : durée, taille,
transparence, couleur, émission de particules et état des animations.

## 4.4 Qualité dynamique des effets

Prévoir plusieurs niveaux de qualité : - peu d'ennemis : effets complets
; - densité élevée : moins de particules et d'effets secondaires ; -
appareil modeste : effets simplifiés ; - attaque de zone massive : un
effet visuel principal plutôt qu'une explosion complète par ennemi
touché.

Ne pas confondre quantité et qualité. Quelques effets bien composés
peuvent être plus lisibles et plus impressionnants que des centaines de
particules.

## 4.5 Attention aux transparences et lumières

Les couches transparentes superposées peuvent provoquer du *transparency
overdraw* : le GPU doit traiter plusieurs couches de pixels au même
endroit.

À limiter : - particules transparentes nombreuses et superposées ; -
grandes surfaces transparentes ; - lumières dynamiques attachées à
chaque ennemi ; - effets qui couvrent une grande partie de l'écran ; -
ombres inutiles sur les petits projectiles.

Favoriser des textures simples, des effets courts et des lumières
réservées aux moments importants.

------------------------------------------------------------------------

# 5. Séparer simulation et présentation

Concevoir deux couches distinctes.

## 5.1 Gameplay Simulation

Cette couche gère les données et règles : - positions logiques ; -
points de vie ; - vagues et apparitions ; - dégâts ; - expérience et
récompenses ; - règles de ciblage ; - validation des actions
importantes.

## 5.2 Rendering / Presentation

Cette couche gère ce que le joueur voit : - modèles ; - animations ; -
particules ; - traînées ; - explosions ; - interpolation ; - sons et
retours visuels.

Cette séparation permet d'adapter la qualité visuelle sans changer les
règles du jeu.

Exemples : - ennemis proches : animations complètes ; - ennemis éloignés
: animations simplifiées ; - ennemis masqués : réduire ou suspendre
certaines mises à jour visuelles ; - éléments très lointains :
représentation simplifiée.

## 5.3 Réseau et autorité

Même dans un jeu conçu pour un seul joueur, Roblox utilise une
architecture client-serveur.

Recommandation : - garder les règles importantes, récompenses, vagues et
validations de dégâts côté serveur ; - réserver au client le rendu, les
effets et les interpolations ; - éviter de répliquer individuellement
chaque petit changement visuel ; - regrouper les messages réseau lorsque
c'est pertinent ; - ne jamais faire confiance au client pour accorder
des récompenses ou valider des résultats importants.

Évaluer le coût réseau et serveur dès le prototype. Le fait que le jeu
soit solo ne signifie pas que le serveur peut être ignoré.

------------------------------------------------------------------------

# 6. Direction artistique, couleurs et éclairage

## 6.1 Palette par biome

Donner une identité forte à chaque biome avec une palette limitée.

  Biome             Palette indicative
  ----------------- --------------------------
  Forêt enchantée   Vert émeraude, turquoise
  Volcan            Orange, rouge, noir
  Glacier           Bleu, blanc, violet
  Désert            Jaune, orange, beige
  Monde corrompu    Violet, noir, rose

La couleur peut apporter une grande richesse visuelle sans augmenter la
géométrie.

## 6.2 Faux éclairage

Pour limiter les lumières dynamiques : - peindre une partie des ombres
dans les textures ; - utiliser des zones lumineuses statiques ; -
exploiter les variations de couleur ; - réserver les matériaux Neon aux
éléments importants ; - utiliser le brouillard et l'atmosphère ; -
limiter les ombres dynamiques aux éléments qui en bénéficient vraiment.

## 6.3 Caméra top-down ou isométrique

Une caméra top-down légèrement inclinée ou isométrique est adaptée au
genre et permet de contrôler ce qui doit être détaillé.

Elle permet notamment : - de concentrer les détails sur les surfaces
visibles ; - de simplifier les dessous de bâtiments ; - de réduire les
détails des objets en arrière-plan ; - de cadrer une arène compacte ; -
de masquer les limites de la map.

La caméra doit être définie tôt, car elle influence la modélisation, les
textures, les animations et la composition de la map.

------------------------------------------------------------------------

# 7. Optimisations Roblox à intégrer au projet

  -----------------------------------------------------------------------
  Technique                           Priorité
  ----------------------------------- -----------------------------------
  Réutiliser les mêmes MeshParts et   Très élevée
  ressources                          

  Object pooling des ennemis          Très élevée

  Éviter les Humanoids inutiles       Très élevée

  Réduire les calculs physiques       Très élevée

  Boucle de simulation centralisée    Très élevée

  Limiter les ParticleEmitters        Très élevée

  Partager les textures et matériaux  Élevée

  Utiliser les réglages de fidélité   Élevée
  des meshes adaptés                  

  LOD des éléments statiques éloignés Élevée

  Désactiver les ombres inutiles      Élevée

  Streaming pour les mondes           Selon la taille de la map
  suffisamment grands                 
  -----------------------------------------------------------------------

Points d'attention : - Réutiliser les assets identiques peut aider
Roblox à optimiser leur rendu. - Le LOD est surtout intéressant pour les
éléments statiques éloignés ; il n'est pas toujours adapté aux modèles
animés ou modifiés en permanence. - Le streaming est surtout pertinent
pour les mondes étendus. Pour une arène compacte, il ne faut pas
l'ajouter sans besoin mesuré. - Vérifier le coût réel de chaque
optimisation avec le MicroProfiler et les outils de diagnostic Roblox.

------------------------------------------------------------------------

# 8. Objectifs de performance et méthode de benchmark

Fixer des objectifs dès le début, puis les mesurer sur de vrais
appareils.

## 8.1 Cibles initiales

  Indicateur                                   Objectif de départ
  ------------------------------------------ --------------------
  Cible sur appareil compatible                            60 FPS
  Plancher de secours sur appareil modeste                 30 FPS
  Scénario de test courant                            120 ennemis
  Scénario de test exigeant                           250 ennemis
  Scénario extrême                                   300+ ennemis

Ce sont des objectifs à valider, pas des garanties. Le résultat dépendra
notamment du téléphone, de la résolution, des effets, des animations, du
réseau et de la complexité de la map.

## 8.2 Budget de frame indicatif

À 60 FPS, une frame dispose d'environ 16,67 ms.

Répartition de travail initiale à tester : - gameplay et scripts : 3--4
ms ; - animations et rendu : 7--9 ms ; - marge de sécurité : 3--5 ms.

Cette répartition n'est pas une mesure de Roblox et ne doit pas être
considérée comme une séparation stricte entre CPU et GPU. Mesurer les
temps réels avec les outils de profilage.

## 8.3 Trois scénarios obligatoires

**Début de partie** - 30 ennemis ; - quelques attaques ; - effets
limités.

**Milieu de partie** - 120 ennemis ; - plusieurs attaques simultanées
; - apparition et mort d'ennemis en continu.

**Fin de partie** - 300 ennemis ; - boss ; - projectiles, traînées et
explosions multiples ; - effets de zone et ramassages.

Pour chaque scénario, mesurer : - FPS et stabilité des frames ; - temps
CPU et GPU ; - mémoire ; - nombre d'instances ; - coût des scripts ; -
coût des animations ; - coût des effets ; - comportement réseau.

Tester sur au moins un téléphone Android modeste et un appareil de
milieu de gamme. Ne pas se fier uniquement au PC de développement.

------------------------------------------------------------------------

# 9. Architecture technique recommandée

  Système               Approche recommandée
  --------------------- -------------------------------------------------------------
  Personnages           Meshes low-poly texturés
  Ennemis               MeshParts réutilisés
  Animation             AnimationController si nécessaire
  Déplacement           Contrôleur personnalisé
  Simulation            Gestionnaire centralisé
  Données de gameplay   Tables et structures de données
  Dégâts                Calculs mathématiques / hitboxes simplifiées
  Collisions            Groupes de collision et physique minimale
  Apparitions           Object pooling
  Attaques              VFX préfabriqués et réutilisables
  Effets                ParticleEmitter, Beam, textures animées
  Map                   Kits modulaires
  Détails à distance    LOD / simplification / culling
  Réseau                Règles importantes validées côté serveur, rendu côté client

Le choix final doit être guidé par des prototypes comparatifs et des
mesures, pas uniquement par des principes théoriques.

------------------------------------------------------------------------

# 10. Ordre de développement conseillé

Ne pas commencer par produire des dizaines d'ennemis et plusieurs
biomes. Construire d'abord un prototype technique dont le but est de
valider la densité d'ennemis et les performances.

## Checklist du prototype

-   [ ] Créer un personnage low-poly de référence : mesh, texture,
    silhouette et animation.
-   [ ] Créer trois ennemis différents, dont deux variantes réutilisant
    une base commune.
-   [ ] Développer un contrôleur de déplacement personnalisé.
-   [ ] Tester la version personnalisée face à une version Humanoid.
-   [ ] Implémenter le pooling des ennemis.
-   [ ] Ajouter une simulation centralisée et une fréquence de mise à
    jour configurable.
-   [ ] Atteindre 100 ennemis simultanés et mesurer CPU, GPU et mémoire.
-   [ ] Atteindre 250 à 300 ennemis dans un scénario de test.
-   [ ] Ajouter trois attaques spectaculaires : feu, éclair et zone
    magique.
-   [ ] Implémenter le pooling des VFX et les niveaux de qualité.
-   [ ] Construire une première map modulaire.
-   [ ] Ajouter les options graphiques : particules, ombres et effets.
-   [ ] Tester sur de vrais téléphones Android.
-   [ ] Corriger les goulots d'étranglement identifiés par le
    MicroProfiler.

## Critère de passage à la production

Ne commencer la production complète des contenus qu'après avoir démontré
que le prototype tient les objectifs de performance sur les appareils
ciblés.

------------------------------------------------------------------------

# 11. Principes non négociables du projet

1.  **Mesurer avant d'optimiser.** Chaque optimisation doit être
    justifiée par un profilage ou un test comparatif.
2.  **Réutiliser avant de recréer.** Meshes, textures, ennemis,
    animations et effets doivent être mutualisés autant que possible.
3.  **Séparer logique et rendu.** La qualité visuelle ne doit pas dicter
    toute l'architecture du gameplay.
4.  **Limiter la physique.** Les ennemis n'ont pas besoin d'une
    simulation physique complète.
5.  **Garder les effets lisibles.** Spectaculaire ne veut pas dire
    surchargé.
6.  **Tester sur mobile dès le début.** Le PC de développement ne
    représente pas les appareils des joueurs.
7.  **Préserver la validation serveur.** Les récompenses et règles
    importantes ne doivent pas dépendre uniquement du client.
8.  **Prévoir une qualité graphique adaptable.** Les appareils modestes
    doivent pouvoir réduire les effets sans rendre le jeu illisible.

## Vision finale

Créer un Survivors-like 3D avec : - des créatures low-poly premium et
expressives ; - des textures hand-painted ; - des environnements
stylisés et compacts ; - des vagues d'ennemis très denses ; - des
attaques magiques spectaculaires ; - une architecture conçue pour rester
fluide sur mobile.

L'objectif différenciant est simple : **un jeu qui paraît riche, vivant
et spectaculaire, tout en restant techniquement léger.**
