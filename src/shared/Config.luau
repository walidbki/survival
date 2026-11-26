-- Réglages du gameplay, partagés entre serveur et client.

local Config = {}

-- Images et meshes envoyés sur Roblox (sources : assets/vfx/ui, assets/vfx/fx, voir
-- assets/A_RANGER.md ; préparation : tools/prepare_ui_fx.py)
Config.Assets = {
	-- Atlas 4x4 d'icônes (cases de 256 px). Index de case = ligne * 4 + colonne.
	Icons = "rbxassetid://79648363069850",
	IconCellSize = 256,
	IconCells = {
		fireball = 0, damage = 1, size = 2, orbitRadius = 3,
		orbitSpeed = 4, speed = 5, xp = 6, levelUp = 7,
		meteor = 8, meteorDamage = 9, meteorCooldown = 10, meteorRadius = 11,
		phoenix = 12, phoenixBurn = 13, phoenixWidth = 14, phoenixCooldown = 15,
	},
	-- Second atlas 4x4 (cases de 256 px) : survie, évolutions, interface, objets
	-- (assets/vfx/ui/ui_icons.png, tools/prepare_ui_fx.py ui_icons).
	-- Un nom absent de UiIconCells est affiché en pastille de couleur (Icons.ui).
	UiIcons = "rbxassetid://132614885642117",
	UiIconCells = {
		magnet = 0, vitality = 1, regen = 2, revival = 3,
		solarCrown = 4, meteorShower = 5, eternalPhoenix = 6, coin = 7,
		skull = 8, coins = 9, time = 10, trophy = 11,
		chest = 12, heal = 13, gift = 14, shop = 15,
	},
	CardBonus = "rbxassetid://86849126317881", -- cadre argent (640x960)
	CardSpell = "rbxassetid://79401322043320", -- cadre or
	SpellButton = "rbxassetid://112109002688177", -- anneau du bouton de sort
	XpFrame = "rbxassetid://125391563207513", -- cadre de la barre d'XP (1200x98, tools/prepare_xp_bar.py)
	XpFill = "rbxassetid://110993358281269", -- énergie de la jauge (répétable)
	LevelBadge = "rbxassetid://109374401826024", -- médaillon du niveau
	Fx = {
		FireFlipbook = "rbxassetid://135746342003374", -- 4x4 images
		SmokeFlipbook = "rbxassetid://80948741277586", -- 4x4 images, blanc (teinté par Color)
		Shockwave = "rbxassetid://87722651028620",
		Flash = "rbxassetid://132467930477599",
		LavaCracks = "rbxassetid://112029996478469",
		Crater = "rbxassetid://114709395942451",
		AimCircle = "rbxassetid://120934031998272",
	},
	-- Roche de la météorite (assets/fx/Meteor.blend, modèle 135570778925025)
	MeteorMesh = {
		MeshId = "rbxassetid://137903976409844",
		TextureId = "rbxassetid://128310380530730",
		MeshSize = Vector3.new(180.3789, 183.776, 181.2317),
	},
}

-- Caméra isométrique fixe
Config.Camera = {
	Yaw = 45, -- rotation horizontale (degrés)
	Pitch = 35, -- inclinaison vers le bas (degrés)
	Distance = 110, -- distance au personnage (studs)
	FieldOfView = 30, -- FOV bas = rendu proche d'une vue orthographique
}

-- Boules de feu en orbite autour du joueur.
-- Nombre, rayon, vitesse, taille et dégâts sont des stats du joueur (Config.PlayerStats),
-- modifiées par les bonus de niveau.
Config.Fireball = {
	HeightOffset = 0, -- hauteur par rapport au HumanoidRootPart
	HitRadiusPerSize = 1.75, -- distance de touche (studs) par stud de diamètre
	HitCooldown = 0.25, -- délai entre deux touches d'une même boule sur un même ennemi
}

-- Stats de départ du joueur. Le serveur en est l'autorité ; il les copie dans
-- des attributs du Player (même nom) pour que le client les lise.
Config.PlayerStats = {
	MoveSpeed = 16, -- WalkSpeed
	FireballCount = 1,
	FireballDamage = 100,
	FireballSize = 2, -- diamètre (studs)
	OrbitRadius = 7, -- distance au centre du personnage (studs)
	OrbitSpeed = 3, -- radians / seconde
	XpMultiplier = 1,
	-- Sort Météorite (débloqué par une carte)
	MeteorUnlocked = 0, -- 1 = débloqué
	MeteorDamage = 300,
	MeteorRadius = 12, -- rayon de la zone touchée (studs)
	MeteorCooldown = 8, -- secondes
	-- Sort Phénix (débloqué par une carte)
	PhoenixUnlocked = 0, -- 1 = débloqué
	PhoenixDamage = 120, -- dégâts au passage
	PhoenixBurnDps = 60, -- dégâts de brûlure par seconde
	PhoenixBurnDuration = 3, -- secondes
	PhoenixWidth = 10, -- largeur du couloir touché (studs)
	PhoenixCooldown = 10, -- secondes
	PhoenixCount = 1, -- phénix par lancer (évolution Phénix éternel : 3, en éventail)
	-- Survie
	MaxHealth = 100,
	Regen = 0, -- PV rendus par seconde
	PickupRadius = 8, -- distance à laquelle les gemmes et pièces sont attirées (studs)
	CoinMultiplier = 1,
	Revives = 0, -- résurrections restantes dans la partie (bonus de boutique)
	-- Évolutions
	FireballBurn = 0, -- 1 = les boules enflamment les ennemis (Couronne solaire)
	MeteorExtra = 0, -- météorites en plus autour du point visé (Pluie de météores)
}

-- Vie du joueur
Config.Player = {
	HurtInvulnerability = 0.5, -- secondes sans dégâts après un coup (une foule ne tue pas d'un coup)
	ReviveHealth = 0.5, -- part des PV max rendus par une résurrection
	ReviveBlastRadius = 30, -- les slimes autour sont soufflés à la résurrection (studs)
	ReviveInvulnerability = 2,
}

-- Sort Météorite : le joueur choisit un point de la carte, la météorite y tombe et frappe en zone
Config.Meteor = {
	CastRange = 70, -- distance max du joueur au point visé (studs)
	FallTime = 0.6, -- délai entre le lancer et l'impact (s)
}

-- Sort Phénix : un oiseau de feu fonce en ligne droite dans la direction visée et
-- enflamme tous les ennemis sur sa route (dégâts au passage puis brûlure)
Config.Phoenix = {
	Speed = 60, -- studs / seconde
	Range = 95, -- distance parcourue (studs)
	Height = 5, -- hauteur de vol (visuel)
	BaseWidth = 10, -- largeur pour laquelle le modèle est à l'échelle 1
}

-- Niveaux. XP nécessaire pour passer du niveau N au suivant :
-- XpBase + XpGrowth * (N - 1) + XpGrowthSquared * (N - 1)², arrondi.
-- L'écart grandit à chaque niveau (niv. 1 : 3, niv. 5 : 23, niv. 10 : 71, niv. 15 : 143).
-- Valeurs encore basses pour tester rapidement.
Config.Progression = {
	XpBase = 3,
	XpGrowth = 3,
	XpGrowthSquared = 0.5,
	ChoiceCount = 3, -- cartes proposées à chaque niveau
	PauseWhileChoosing = true, -- les slimes s'arrêtent pendant le choix
	-- XP de la gemme laissée par un slime tué, par variante
	XpPerKill = { green = 1, red = 1, blue = 2, black = 4, gold = 3, boss = 30, king = 0 },
	-- Coffre (laissé par les boss) : nombre de bonus donnés, avec leur probabilité relative
	ChestRewards = { { Count = 1, Weight = 60 }, { Count = 3, Weight = 40 } },
}

-- Bonus proposés au passage de niveau (3 tirés au hasard parmi ceux pas encore au max).
-- Add : ajouté à la stat. Mult : la stat est multipliée. Max : nombre de fois où on peut le prendre.
-- Requires : n'apparaît qu'après avoir pris ce bonus. Kind = "spell" : carte de nouveau pouvoir.
-- Icon : icône quand l'Id n'a pas de case dans Assets.IconCells ("ui:nom" = case de Assets.UiIcons).
Config.Upgrades = {
	{ Id = "fireball", Title = "+1 boule de feu", Description = "Une boule de plus tourne autour de toi", Stat = "FireballCount", Add = 1, Max = 7, Color = Color3.fromRGB(255, 120, 30) },
	{ Id = "speed", Title = "Vitesse", Description = "+15 % de vitesse de déplacement", Stat = "MoveSpeed", Mult = 1.15, Max = 5, Color = Color3.fromRGB(80, 200, 255) },
	{ Id = "damage", Title = "Dégâts", Description = "+30 % de dégâts des boules", Stat = "FireballDamage", Mult = 1.3, Max = 8, Color = Color3.fromRGB(235, 60, 60) },
	{ Id = "orbitSpeed", Title = "Rotation", Description = "Les boules tournent 20 % plus vite", Stat = "OrbitSpeed", Mult = 1.2, Max = 5, Color = Color3.fromRGB(255, 200, 60) },
	{ Id = "orbitRadius", Title = "Portée", Description = "Les boules tournent plus loin", Stat = "OrbitRadius", Add = 1.5, Max = 5, Color = Color3.fromRGB(170, 110, 255) },
	{ Id = "size", Title = "Grosses boules", Description = "Boules 25 % plus grosses", Stat = "FireballSize", Mult = 1.25, Max = 4, Color = Color3.fromRGB(255, 150, 100) },
	{ Id = "xp", Title = "Sagesse", Description = "+25 % d'XP gagnée", Stat = "XpMultiplier", Add = 0.25, Max = 4, Color = Color3.fromRGB(90, 220, 120) },
	{ Id = "meteor", Kind = "spell", Title = "Météorite", Description = "Nouveau sort : place une météorite sur la carte, elle frappe toute la zone", Stat = "MeteorUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(255, 80, 40) },
	{ Id = "meteorDamage", Requires = "meteor", Title = "Météorite +", Description = "+40 % de dégâts de la météorite", Stat = "MeteorDamage", Mult = 1.4, Max = 4, Color = Color3.fromRGB(220, 70, 50) },
	{ Id = "meteorCooldown", Requires = "meteor", Title = "Recharge", Description = "La météorite revient 15 % plus vite", Stat = "MeteorCooldown", Mult = 0.85, Max = 4, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "meteorRadius", Requires = "meteor", Title = "Impact", Description = "Zone de la météorite 20 % plus grande", Stat = "MeteorRadius", Mult = 1.2, Max = 3, Color = Color3.fromRGB(255, 150, 60) },
	{ Id = "phoenix", Kind = "spell", Title = "Phénix", Description = "Nouveau sort : un phénix de feu fonce en ligne droite et enflamme tous les ennemis sur sa route", Stat = "PhoenixUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(255, 150, 40) },
	{ Id = "phoenixBurn", Requires = "phoenix", Title = "Brasier", Description = "+40 % de dégâts de brûlure du phénix", Stat = "PhoenixBurnDps", Mult = 1.4, Max = 4, Color = Color3.fromRGB(255, 90, 30) },
	{ Id = "phoenixWidth", Requires = "phoenix", Title = "Envergure", Description = "Phénix 25 % plus grand : il enflamme un couloir plus large", Stat = "PhoenixWidth", Mult = 1.25, Max = 3, Color = Color3.fromRGB(255, 190, 70) },
	{ Id = "phoenixCooldown", Requires = "phoenix", Title = "Renaissance", Description = "Le phénix revient 15 % plus vite", Stat = "PhoenixCooldown", Mult = 0.85, Max = 4, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "magnet", Icon = "ui:magnet", Title = "Aimant", Description = "Ramasse les gemmes 30 % plus loin", Stat = "PickupRadius", Mult = 1.3, Max = 3, Color = Color3.fromRGB(90, 160, 255) },
	{ Id = "vitality", Icon = "ui:vitality", Title = "Vitalité", Description = "+20 PV max (et soigne de 20)", Stat = "MaxHealth", Add = 20, Max = 5, Color = Color3.fromRGB(240, 70, 90) },
	{ Id = "regen", Icon = "ui:regen", Title = "Régénération", Description = "+0,4 PV rendu chaque seconde", Stat = "Regen", Add = 0.4, Max = 4, Color = Color3.fromRGB(110, 220, 110) },

	-- Évolutions (Kind = "evolution") : proposées quand tous les bonus de RequiresMax sont au
	-- maximum, toujours en première carte. Effects : changements de stats en plus de Stat.
	{ Id = "solarCrown", Icon = "ui:solarCrown", Kind = "evolution", RequiresMax = { "fireball", "orbitSpeed" }, Title = "Couronne solaire", Description = "Évolution : boules 2× plus fortes, qui enflamment les ennemis", Stat = "FireballBurn", Add = 1, Max = 1, Effects = { { Stat = "FireballDamage", Mult = 2 }, { Stat = "FireballSize", Mult = 1.2 } }, Color = Color3.fromRGB(255, 230, 90) },
	{ Id = "meteorShower", Icon = "ui:meteorShower", Kind = "evolution", RequiresMax = { "meteorDamage", "meteorCooldown" }, Title = "Pluie de météores", Description = "Évolution : 3 météorites de plus tombent autour du point visé", Stat = "MeteorExtra", Add = 3, Max = 1, Color = Color3.fromRGB(255, 110, 60) },
	{ Id = "eternalPhoenix", Icon = "ui:eternalPhoenix", Kind = "evolution", RequiresMax = { "phoenixBurn", "phoenixCooldown" }, Title = "Phénix éternel", Description = "Évolution : 3 phénix partent en éventail à chaque lancer", Stat = "PhoenixCount", Add = 2, Max = 1, Color = Color3.fromRGB(255, 170, 60) },
}

-- Déroulement d'une partie : chrono, vagues, hordes, boss. Les temps sont en secondes de jeu
-- (le chrono s'arrête pendant le choix des cartes et l'ouverture des coffres).
Config.Run = {
	Duration = 15 * 60, -- à ce moment arrive le boss final ; le tuer = victoire
	HealthGrowthPerMinute = 0.15, -- PV des slimes × (1 + 0.15 × minutes)
	DamageGrowthPerMinute = 0.06, -- dégâts des slimes × (1 + 0.06 × minutes)
	-- Vagues : la dernière dont Time est passé s'applique. MaxAlive = slimes en vie max,
	-- Interval = secondes entre deux apparitions, Weights = probabilité relative des variantes.
	Waves = {
		{ Time = 0, MaxAlive = 20, Interval = 0.9, Weights = { green = 100 } },
		{ Time = 40, MaxAlive = 40, Interval = 0.55, Weights = { green = 80, red = 18, gold = 2 } },
		{ Time = 120, MaxAlive = 70, Interval = 0.35, Weights = { green = 60, red = 22, blue = 16, gold = 2 } },
		{ Time = 240, MaxAlive = 110, Interval = 0.22, Weights = { green = 48, red = 22, blue = 20, black = 8, gold = 2 } },
		{ Time = 420, MaxAlive = 160, Interval = 0.15, Weights = { green = 34, red = 26, blue = 25, black = 13, gold = 2 } },
		{ Time = 600, MaxAlive = 220, Interval = 0.11, Weights = { green = 20, red = 30, blue = 30, black = 18, gold = 2 } },
		{ Time = 780, MaxAlive = 300, Interval = 0.08, Weights = { red = 32, blue = 34, black = 32, gold = 2 } },
	},
	-- Hordes : un cercle de slimes se referme sur le joueur
	Horde = { FirstAt = 100, Interval = 80, Count = 24, CountPerMinute = 4, Radius = 42 },
	-- Boss : un à chaque temps de BossTimes, le boss final (king) à Duration
	BossTimes = { 180, 360, 540, 720 },
	-- Pièces gagnées en fin de partie, en plus de celles ramassées
	CoinsPerMinute = 10,
	KillsPerCoin = 25,
	VictoryBonus = 250,
}

-- Objets au sol : gemmes d'XP, pièces, soin, aimant, coffre (Pickups.luau / PickupVisuals.client.luau)
Config.Pickups = {
	Kinds = { "gem", "coin", "heal", "magnet", "chest" }, -- l'index sert d'identifiant réseau
	MaxGems = 300, -- au-delà, l'XP s'ajoute à une grosse gemme unique
	TouchRadius = 4, -- soin, aimant, coffre : il faut passer dessus (studs)
	-- Gemmes : apparence selon la valeur (premier palier dont MaxValue >= valeur)
	GemTiers = {
		{ MaxValue = 1, Size = 0.9, Color = Color3.fromRGB(80, 190, 255) },
		{ MaxValue = 4, Size = 1.1, Color = Color3.fromRGB(90, 235, 120) },
		{ MaxValue = 29, Size = 1.35, Color = Color3.fromRGB(255, 80, 200) },
		{ MaxValue = math.huge, Size = 1.8, Color = Color3.fromRGB(255, 60, 60) },
	},
	CoinChance = 0.015, -- pièce laissée par un slime ordinaire
	GoldCoins = 3, -- pièces laissées par un slime doré
	BossCoins = 25,
	HealChance = 0.004,
	HealAmount = 30,
	MagnetChance = 0.0025, -- l'aimant attire toutes les gemmes de la carte
}

-- Boutique entre les parties (Profiles.luau) : bonus permanents achetés avec les pièces.
-- Prix du rang N+1 : Cost × ShopCostGrowth^N. Les bonus s'appliquent au début de chaque partie.
Config.Shop = {
	{ Id = "might", Icon = "damage", Title = "Puissance", Description = "+10 % de dégâts", Stat = "FireballDamage", Mult = 1.1, Max = 5, Cost = 100 },
	{ Id = "vitality", Icon = "ui:vitality", Title = "Vitalité", Description = "+20 PV max", Stat = "MaxHealth", Add = 20, Max = 5, Cost = 80 },
	{ Id = "recovery", Icon = "ui:regen", Title = "Récupération", Description = "+0,3 PV par seconde", Stat = "Regen", Add = 0.3, Max = 3, Cost = 150 },
	{ Id = "swiftness", Icon = "speed", Title = "Agilité", Description = "+5 % de vitesse", Stat = "MoveSpeed", Mult = 1.05, Max = 3, Cost = 120 },
	{ Id = "attraction", Icon = "ui:magnet", Title = "Attraction", Description = "+20 % de rayon de ramassage", Stat = "PickupRadius", Mult = 1.2, Max = 3, Cost = 100 },
	{ Id = "growth", Icon = "xp", Title = "Croissance", Description = "+10 % d'XP", Stat = "XpMultiplier", Add = 0.1, Max = 5, Cost = 150 },
	{ Id = "greed", Icon = "ui:coins", Title = "Avidité", Description = "+20 % de pièces", Stat = "CoinMultiplier", Add = 0.2, Max = 5, Cost = 120 },
	{ Id = "extraBall", Icon = "fireball", Title = "Boule bonus", Description = "Commence avec une boule de feu en plus", Stat = "FireballCount", Add = 1, Max = 1, Cost = 1000 },
	{ Id = "revival", Icon = "ui:revival", Title = "Seconde chance", Description = "Ressuscite une fois par partie", Stat = "Revives", Add = 1, Max = 1, Cost = 1500 },
}
Config.ShopCostGrowth = 1.6

function Config.shopCost(perk, rank: number): number
	return math.round(perk.Cost * Config.ShopCostGrowth ^ rank / 5) * 5
end

-- Ennemis (slimes : Part + mesh, sans Humanoid, pilotés par Combat.server.luau)
Config.Enemy = {
	-- Apparitions : quantité et variantes réglées par Config.Run.Waves
	SpawnMinDistance = 60, -- distance d'apparition autour d'un joueur (studs)
	SpawnMaxDistance = 90,
	AttackRange = 4.5, -- distance horizontale à laquelle l'ennemi attaque (studs)
	AttackCooldown = 1, -- secondes entre deux attaques
	SeparationRadius = 3.5, -- distance mini entre deux slimes (studs)
	CellSize = 4, -- taille des cellules de la grille spatiale (studs, guide §3.5) ≈ SeparationRadius

	-- Simulation serveur (guide §3.2) : le client interpole entre deux ticks
	SimRate = 12, -- ticks de simulation par seconde (déplacement, dégâts, envoi réseau)
	TargetRate = 4, -- réévaluations de la cible par seconde

	-- Apparence : un seul mesh, une texture par variante (assets/enemies/slime)
	Width = 3.6, -- largeur du slime de base (studs)
	HopHeight = 0.8, -- hauteur des petits bonds (studs)
	HopRate = 2.2, -- bonds par seconde
	Mesh = {
		MeshId = "rbxassetid://76556590478747", -- Slime.fbx (asset modèle 97599393112734)
		MeshSize = Vector3.new(1.0312, 0.83, 0.9765), -- taille native du mesh (MeshPart.MeshSize à l'import)
		YawOffset = 0, -- rotation (degrés) pour que le visage regarde la cible (visage vers -Z)
	},
	-- Fausse ombre (guide §6.2) : disque flou plaqué au sol, à la place des ombres dynamiques
	Shadow = {
		Texture = "rbxassetid://77146875706087", -- assets/vfx/BlobShadow.png
		Size = 1.15, -- diamètre, en largeur de slime
		Transparency = 0.35,
	},
	Textures = {
		green = "rbxassetid://115597325525114",
		red = "rbxassetid://118003121295916",
		blue = "rbxassetid://120538592963370",
		black = "rbxassetid://127158819578409",
		gold = "rbxassetid://78990958147187",
	},

	-- Variantes (guide §1.3) : même mesh, texture et stats différentes.
	-- Damage = dégâts d'une attaque. Color = couleur des effets (gouttes, flaque).
	-- Boss = true : géant (barre de vie, charge, coffre) ; Texture = texture d'une autre variante.
	-- (La probabilité d'apparition de chaque variante est dans Config.Run.Waves.)
	Variants = {
		{ Name = "green", Health = 100, Speed = 10, Scale = 1, Damage = 5, Color = Color3.fromRGB(120, 200, 40) }, -- standard
		{ Name = "red", Health = 60, Speed = 15, Scale = 0.9, Damage = 4, Color = Color3.fromRGB(225, 60, 35) }, -- rapide
		{ Name = "blue", Health = 250, Speed = 8, Scale = 1.1, Damage = 8, Color = Color3.fromRGB(60, 135, 235) }, -- résistant
		{ Name = "black", Health = 400, Speed = 11, Scale = 1.35, Damage = 12, Color = Color3.fromRGB(110, 55, 160) }, -- élite
		{ Name = "gold", Health = 150, Speed = 12, Scale = 1, Damage = 5, Color = Color3.fromRGB(245, 195, 60) }, -- rare (pièces)
		{ Name = "boss", Title = "Slime colossal", Boss = true, Texture = "black", Health = 6000, Speed = 7, Scale = 4, Damage = 25, Color = Color3.fromRGB(110, 55, 160) },
		{ Name = "king", Title = "Roi des slimes", Boss = true, Texture = "gold", Health = 25000, Speed = 8, Scale = 5.5, Damage = 40, Color = Color3.fromRGB(245, 195, 60) },
	},
	-- Charge des boss : foncent vers le joueur quand il est à portée
	BossCharge = { Interval = 6, Duration = 0.9, SpeedMult = 3.5, Range = 45 },
}

-- Niveaux de détail de l'affichage des ennemis (côté client, guide §3.2 et §5.2)
Config.EnemyLod = {
	NearRadius = 45, -- en deçà (studs du joueur) et visible : chaque image + écrasement/étirement
	FarInterval = 2, -- visible mais plus loin : une image sur N, sans écrasement
	OffscreenInterval = 6, -- hors écran : une image sur N
}

-- Effets visuels des ennemis (côté client, guide §4.3 et §4.4)
Config.EnemyVfx = {
	DeathPopTime = 0.12, -- durée de l'écrasement avant disparition (s)
	SplatPoolSize = 16, -- flaques simultanées max (au-delà : pas de flaque)
	SplatLifetime = 0.6, -- s
	-- Gouttes par mort, réduites quand il y a beaucoup d'ennemis à l'écran
	DropletsMax = 14, -- avec peu d'ennemis
	DropletsMin = 4, -- avec beaucoup d'ennemis
	DenseEnemyCount = 150, -- nombre d'ennemis à partir duquel on est au minimum
}

return Config
