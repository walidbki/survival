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
	-- Portraits des personnages (assets/vfx/ui/portraits.png, 1536x512 : 3 cases de 512 px,
	-- tools/prepare_ui_fx.py characters). Vide tant que l'image n'est pas envoyée : l'écran de
	-- choix affiche alors une pastille de couleur.
	Portraits = "rbxassetid://135558906262373", -- assets/vfx/ui/portraits.png
	PortraitCellSize = 1024 / 3, -- 1536x512 réduite à 1024x341 par Roblox (1024 px max)
	PortraitCells = { mage = 0, knight = 1, ranger = 2 },
	-- Atlas 4x4 des kits (cases de 256 px, tools/prepare_ui_fx.py characters). Icône d'un bonus :
	-- Icon = "knight:cleave". Image vide = pas encore envoyée : pastille de la couleur du bonus.
	KitAtlases = {
		knight = {
			Image = "rbxassetid://81157548321415", -- assets/vfx/ui/knight_icons.png
			Cells = {
				cleave = 0, cleaveDamage = 1, cleaveRange = 2, cleaveCooldown = 3,
				cleaveArc = 4, armor = 5, bloodthirst = 6, rageKeep = 7,
				charge = 8, chargeDamage = 9, chargeCooldown = 10, chargeShock = 11,
				thornShield = 12, shieldDuration = 13, shieldReflect = 14, shieldCooldown = 15,
			},
		},
		ranger = {
			Image = "rbxassetid://116260546065663", -- assets/vfx/ui/ranger_icons.png
			Cells = {
				arrow = 0, arrowDamage = 1, quiver = 2, pierce = 3,
				arrowCooldown = 4, lynx = 5, secondWind = 6, trap = 7,
				trapDamage = 8, trapCapacity = 9, trapRadius = 10, mark = 11,
				markDuration = 12, markBonus = 13, markCooldown = 14,
			},
		},
		evolution = {
			Image = "rbxassetid://103488497843317", -- assets/vfx/ui/evolution_icons.png
			Cells = {
				whirlwind = 0, earthquake = 1, fortress = 2, arrowStorm = 3,
				minefield = 4, predator = 5, rage = 6, momentum = 7,
			},
		},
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

-- Personnages jouables (conception : docs/personnages.md). Ordre = ordre sur l'écran de choix.
-- Stats : remplace la valeur de Config.PlayerStats ; StatsMult : la multiplie.
-- Les bonus de niveau / boutique avec un champ Character ne concernent que ce personnage
-- (sans Character : communs à tous).
-- Ready = false : affiché « Bientôt » sur l'écran de choix, pas encore jouable (kit pas codé).
-- Le joueur choisit son personnage au début de chaque partie ; le dernier choix est gardé
-- dans son profil et présélectionné.
Config.Characters = {
	{
		Id = "mage",
		Title = "Mage de feu",
		Tagline = "Se placer et tout brûler",
		Description = "Des boules de feu tournent autour de lui. Météorite et phénix embrasent la horde.",
		Color = Color3.fromRGB(255, 110, 40),
		Ready = true,
		Stats = {},
	},
	{
		Id = "knight",
		Title = "Chevalier",
		Tagline = "Plonger dans la horde",
		Description = "Balaye tout autour de lui, fonce dans la horde et renvoie les coups.",
		Color = Color3.fromRGB(220, 60, 60),
		Ready = true,
		Stats = { FireballCount = 0, MaxHealth = 160, MoveSpeed = 14, Armor = 2 },
		StatsMult = { PickupRadius = 0.75 },
	},
	{
		Id = "ranger",
		Title = "Rôdeur",
		Tagline = "Ne jamais s'arrêter",
		Description = "Il tire sans arrêt sur l'ennemi le plus proche et sème des pièges en courant.",
		Color = Color3.fromRGB(90, 200, 110),
		Ready = true,
		Stats = { FireballCount = 0, MaxHealth = 80, MoveSpeed = 19, CritChance = 0.1 },
		StatsMult = { PickupRadius = 1.25 },
	},
}
Config.DefaultCharacter = "mage"

function Config.getCharacter(id: string?)
	for _, character in Config.Characters do
		if character.Id == id then
			return character
		end
	end
	return nil
end

-- Stats de départ du joueur. Le serveur en est l'autorité ; il les copie dans
-- des attributs du Player (même nom) pour que le client les lise.
Config.PlayerStats = {
	DamageMult = 1, -- multiplie tous les dégâts infligés (bonus de boutique Puissance)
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
	PickupRadius = 11, -- distance à laquelle les gemmes et pièces sont attirées (studs)
	CoinMultiplier = 1,
	Revives = 0, -- résurrections restantes dans la partie (bonus de boutique)
	-- Évolutions
	FireballBurn = 0, -- 1 = les boules enflamment les ennemis (Couronne solaire)
	MeteorExtra = 0, -- météorites en plus autour du point visé (Pluie de météores)

	-- Chevalier (KnightKit.luau, réglages fixes dans Config.Knight)
	Armor = 0, -- retiré à chaque coup reçu (au moins 1 dégât passe)
	CleaveDamage = 120, -- Balayage : arc devant lui, dans le sens de la marche
	CleaveRange = 9, -- studs
	CleaveArc = 140, -- degrés
	CleaveCooldown = 0.9, -- secondes
	CleaveKnockback = 3, -- studs
	Bloodthirst = 0, -- PV rendus par ennemi tué
	ChargeUnlocked = 0,
	ChargeDamage = 200,
	ChargeCooldown = 9,
	ChargeShockRadius = 0, -- onde de choc à l'arrivée (0 = aucune)
	ShieldUnlocked = 0,
	ShieldDuration = 4,
	ShieldReflect = 1.5, -- part des dégâts renvoyés à l'attaquant
	ShieldCooldown = 14,
	Whirlwind = 0, -- évolution Tourbillon
	Earthquake = 0, -- évolution Séisme
	Fortress = 0, -- évolution Forteresse

	-- Rôdeur (RangerKit.luau, réglages fixes dans Config.Ranger)
	ArrowDamage = 80,
	ArrowCooldown = 0.45, -- secondes
	ArrowCount = 1, -- flèches par tir, en éventail
	ArrowPierce = 2, -- ennemis traversés
	ArrowRange = 60, -- studs
	CritChance = 0, -- 0..1
	CritMult = 2,
	TrapUnlocked = 0,
	TrapDamage = 180,
	TrapRadius = 7,
	TrapMax = 5, -- pièges posés en même temps
	TrapInterval = 3, -- secondes de marche entre deux pièges
	MarkUnlocked = 0,
	MarkDuration = 6,
	MarkBonus = 1, -- dégâts en plus sur la cible marquée (1 = +100 %)
	MarkCooldown = 12,
	ArrowStorm = 0, -- évolution Tempête de flèches
	Minefield = 0, -- évolution Champ de mines
	Predator = 0, -- évolution Prédateur
}

-- Chevalier : réglages fixes (les valeurs qui évoluent sont des stats, ci-dessus)
Config.Knight = {
	ChargeDistance = 25, -- studs
	ChargeDuration = 0.35, -- secondes (invulnérable pendant la charge)
	ChargeWidth = 6, -- largeur du couloir touché
	ChargeKnockback = 8, -- ennemis repoussés sur les côtés
	ChargeShockDamage = 0.5, -- onde de choc : part des dégâts de la charge
	ShieldDamageTaken = 0.4, -- dégâts reçus pendant le Bouclier
	ShieldPullRadius = 20, -- les slimes autour sont attirés vers lui
	ShieldPullSpeed = 7, -- studs / s
	WhirlwindInterval = 0.35, -- Tourbillon : un coup à 360° toutes les 0,35 s…
	WhirlwindDamage = 0.5, -- … à cette part des dégâts du Balayage
	EarthquakeDps = 80, -- Séisme : faille laissée par la charge
	EarthquakeDuration = 3,
	EarthquakeWidth = 5,
	FortressTriggerRadius = 12, -- Forteresse : Bouclier lancé seul si un ennemi est à cette distance
	FortressRadius = 15, -- Forteresse : explosion à la fin du Bouclier
	FortressMinDamage = 300,
}

-- Rôdeur : réglages fixes
Config.Ranger = {
	MoveThreshold = 3, -- vitesse (studs/s) au-dessus de laquelle il « bouge » (pièges)
	ArrowSpeed = 120, -- studs / s
	ArrowSpread = 12, -- degrés entre deux flèches d'un même tir
	ArrowHitRadius = 1.2,
	TrapTriggerRadius = 2.5,
	TrapStun = 1, -- secondes d'immobilisation
	TrapArmTime = 0.4, -- délai avant qu'un piège posé puisse exploser
	MarkRange = 60,
	MarkCone = 35, -- demi-angle (degrés) de recherche dans la direction visée
	MarkJumpRadius = 30, -- la marque saute sur un ennemi proche à la mort de la cible
	MarkHomingRadius = 25, -- les flèches qui passent à cette distance se courbent vers la cible
	MarkHomingTurn = 6, -- radians / s
	StormInterval = 3, -- Tempête de flèches : une salve en cercle toutes les 3 s
	StormCount = 12,
	ChainDelay = 0.15, -- Champ de mines : délai de la réaction en chaîne
	PredatorVariants = { black = true, boss = true, king = true },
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
-- Character : bonus propre à ce personnage (Config.Characters) ; absent = commun à tous.
Config.Upgrades = {
	{ Id = "fireball", Character = "mage", Title = "+1 boule de feu", Description = "Une boule de plus tourne autour de toi", Stat = "FireballCount", Add = 1, Max = 7, Color = Color3.fromRGB(255, 120, 30) },
	{ Id = "speed", Title = "Vitesse", Description = "+15 % de vitesse de déplacement", Stat = "MoveSpeed", Mult = 1.15, Max = 5, Color = Color3.fromRGB(80, 200, 255) },
	{ Id = "damage", Character = "mage", Title = "Dégâts", Description = "+30 % de dégâts des boules", Stat = "FireballDamage", Mult = 1.3, Max = 8, Color = Color3.fromRGB(235, 60, 60) },
	{ Id = "orbitSpeed", Character = "mage", Title = "Rotation", Description = "Les boules tournent 20 % plus vite", Stat = "OrbitSpeed", Mult = 1.2, Max = 5, Color = Color3.fromRGB(255, 200, 60) },
	{ Id = "orbitRadius", Character = "mage", Title = "Portée", Description = "Les boules tournent plus loin", Stat = "OrbitRadius", Add = 1.5, Max = 5, Color = Color3.fromRGB(170, 110, 255) },
	{ Id = "size", Character = "mage", Title = "Grosses boules", Description = "Boules 25 % plus grosses", Stat = "FireballSize", Mult = 1.25, Max = 4, Color = Color3.fromRGB(255, 150, 100) },
	{ Id = "xp", Title = "Sagesse", Description = "+25 % d'XP gagnée", Stat = "XpMultiplier", Add = 0.25, Max = 4, Color = Color3.fromRGB(90, 220, 120) },
	{ Id = "meteor", Character = "mage", Kind = "spell", Title = "Météorite", Description = "Nouveau sort : place une météorite sur la carte, elle frappe toute la zone", Stat = "MeteorUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(255, 80, 40) },
	{ Id = "meteorDamage", Character = "mage", Requires = "meteor", Title = "Météorite +", Description = "+40 % de dégâts de la météorite", Stat = "MeteorDamage", Mult = 1.4, Max = 4, Color = Color3.fromRGB(220, 70, 50) },
	{ Id = "meteorCooldown", Character = "mage", Requires = "meteor", Title = "Recharge", Description = "La météorite revient 15 % plus vite", Stat = "MeteorCooldown", Mult = 0.85, Max = 4, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "meteorRadius", Character = "mage", Requires = "meteor", Title = "Impact", Description = "Zone de la météorite 20 % plus grande", Stat = "MeteorRadius", Mult = 1.2, Max = 3, Color = Color3.fromRGB(255, 150, 60) },
	{ Id = "phoenix", Character = "mage", Kind = "spell", Title = "Phénix", Description = "Nouveau sort : un phénix de feu fonce en ligne droite et enflamme tous les ennemis sur sa route", Stat = "PhoenixUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(255, 150, 40) },
	{ Id = "phoenixBurn", Character = "mage", Requires = "phoenix", Title = "Brasier", Description = "+40 % de dégâts de brûlure du phénix", Stat = "PhoenixBurnDps", Mult = 1.4, Max = 4, Color = Color3.fromRGB(255, 90, 30) },
	{ Id = "phoenixWidth", Character = "mage", Requires = "phoenix", Title = "Envergure", Description = "Phénix 25 % plus grand : il enflamme un couloir plus large", Stat = "PhoenixWidth", Mult = 1.25, Max = 3, Color = Color3.fromRGB(255, 190, 70) },
	{ Id = "phoenixCooldown", Character = "mage", Requires = "phoenix", Title = "Renaissance", Description = "Le phénix revient 15 % plus vite", Stat = "PhoenixCooldown", Mult = 0.85, Max = 4, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "magnet", Icon = "ui:magnet", Title = "Aimant", Description = "Ramasse les gemmes 30 % plus loin", Stat = "PickupRadius", Mult = 1.3, Max = 3, Color = Color3.fromRGB(90, 160, 255) },
	{ Id = "vitality", Icon = "ui:vitality", Title = "Vitalité", Description = "+20 PV max (et soigne de 20)", Stat = "MaxHealth", Add = 20, Max = 5, Color = Color3.fromRGB(240, 70, 90) },
	{ Id = "regen", Icon = "ui:regen", Title = "Régénération", Description = "+0,4 PV rendu chaque seconde", Stat = "Regen", Add = 0.4, Max = 4, Color = Color3.fromRGB(110, 220, 110) },

	-- Évolutions (Kind = "evolution") : proposées quand tous les bonus de RequiresMax sont au
	-- maximum, toujours en première carte. Effects : changements de stats en plus de Stat.
	{ Id = "solarCrown", Character = "mage", Icon = "ui:solarCrown", Kind = "evolution", RequiresMax = { "fireball", "orbitSpeed" }, Title = "Couronne solaire", Description = "Évolution : boules 2× plus fortes, qui enflamment les ennemis", Stat = "FireballBurn", Add = 1, Max = 1, Effects = { { Stat = "FireballDamage", Mult = 2 }, { Stat = "FireballSize", Mult = 1.2 } }, Color = Color3.fromRGB(255, 230, 90) },
	{ Id = "meteorShower", Character = "mage", Icon = "ui:meteorShower", Kind = "evolution", RequiresMax = { "meteorDamage", "meteorCooldown" }, Title = "Pluie de météores", Description = "Évolution : 3 météorites de plus tombent autour du point visé", Stat = "MeteorExtra", Add = 3, Max = 1, Color = Color3.fromRGB(255, 110, 60) },
	{ Id = "eternalPhoenix", Character = "mage", Icon = "ui:eternalPhoenix", Kind = "evolution", RequiresMax = { "phoenixBurn", "phoenixCooldown" }, Title = "Phénix éternel", Description = "Évolution : 3 phénix partent en éventail à chaque lancer", Stat = "PhoenixCount", Add = 2, Max = 1, Color = Color3.fromRGB(255, 170, 60) },

	-- Chevalier
	{ Id = "cleaveDamage", Character = "knight", Icon = "knight:cleaveDamage", Title = "Tranchant", Description = "+30 % de dégâts du Balayage", Stat = "CleaveDamage", Mult = 1.3, Max = 8, Color = Color3.fromRGB(235, 70, 60) },
	{ Id = "cleaveRange", Character = "knight", Icon = "knight:cleaveRange", Title = "Allonge", Description = "Balayage 1,5 stud plus long", Stat = "CleaveRange", Add = 1.5, Max = 5, Color = Color3.fromRGB(170, 110, 255) },
	{ Id = "cleaveCooldown", Character = "knight", Icon = "knight:cleaveCooldown", Title = "Cadence", Description = "Balayage 12 % plus fréquent", Stat = "CleaveCooldown", Mult = 0.88, Max = 5, Color = Color3.fromRGB(255, 200, 60) },
	{ Id = "cleaveArc", Character = "knight", Icon = "knight:cleaveArc", Title = "Grand arc", Description = "Balayage 40° plus large", Stat = "CleaveArc", Add = 40, Max = 3, Color = Color3.fromRGB(255, 150, 100) },
	{ Id = "armor", Character = "knight", Icon = "knight:armor", Title = "Armure", Description = "Chaque coup reçu fait 1 dégât de moins", Stat = "Armor", Add = 1, Max = 5, Color = Color3.fromRGB(180, 190, 210) },
	{ Id = "bloodthirst", Character = "knight", Icon = "knight:bloodthirst", Title = "Soif de sang", Description = "+0,5 PV rendu par ennemi tué", Stat = "Bloodthirst", Add = 0.5, Max = 3, Color = Color3.fromRGB(220, 40, 60) },
	{ Id = "charge", Character = "knight", Icon = "knight:charge", Kind = "spell", Title = "Charge", Description = "Nouveau sort : fonce droit devant, invulnérable, et renverse tout sur ta route", Stat = "ChargeUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(230, 60, 50) },
	{ Id = "chargeDamage", Character = "knight", Icon = "knight:chargeDamage", Requires = "charge", Title = "Impact", Description = "+40 % de dégâts de la Charge", Stat = "ChargeDamage", Mult = 1.4, Max = 4, Color = Color3.fromRGB(220, 70, 50) },
	{ Id = "chargeCooldown", Character = "knight", Icon = "knight:chargeCooldown", Requires = "charge", Title = "Élan guerrier", Description = "La Charge revient 15 % plus vite", Stat = "ChargeCooldown", Mult = 0.85, Max = 4, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "chargeShock", Character = "knight", Icon = "knight:chargeShock", Requires = "charge", Title = "Onde de choc", Description = "La Charge finit par une onde de choc (+3 studs de rayon)", Stat = "ChargeShockRadius", Add = 3, Max = 3, Color = Color3.fromRGB(255, 120, 60) },
	{ Id = "thornShield", Character = "knight", Icon = "knight:thornShield", Kind = "spell", Title = "Bouclier épineux", Description = "Nouveau sort : moins de dégâts reçus, les coups sont renvoyés et les slimes attirés", Stat = "ShieldUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(200, 60, 70) },
	{ Id = "shieldDuration", Character = "knight", Icon = "knight:shieldDuration", Requires = "thornShield", Title = "Endurance", Description = "Bouclier 1 s plus long", Stat = "ShieldDuration", Add = 1, Max = 3, Color = Color3.fromRGB(255, 205, 70) },
	{ Id = "shieldReflect", Character = "knight", Icon = "knight:shieldReflect", Requires = "thornShield", Title = "Ronces d'acier", Description = "+40 % de dégâts renvoyés", Stat = "ShieldReflect", Mult = 1.4, Max = 4, Color = Color3.fromRGB(235, 60, 60) },
	{ Id = "shieldCooldown", Character = "knight", Icon = "knight:shieldCooldown", Requires = "thornShield", Title = "Garde", Description = "Le Bouclier revient 15 % plus vite", Stat = "ShieldCooldown", Mult = 0.85, Max = 4, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "whirlwind", Character = "knight", Icon = "evolution:whirlwind", Kind = "evolution", RequiresMax = { "cleaveArc", "cleaveCooldown" }, Title = "Tourbillon", Description = "Évolution : le Balayage devient un tourbillon à 360° continu", Stat = "Whirlwind", Add = 1, Max = 1, Color = Color3.fromRGB(255, 220, 120) },
	{ Id = "earthquake", Character = "knight", Icon = "evolution:earthquake", Kind = "evolution", RequiresMax = { "chargeDamage", "chargeCooldown" }, Title = "Séisme", Description = "Évolution : la Charge ouvre une faille brûlante", Stat = "Earthquake", Add = 1, Max = 1, Color = Color3.fromRGB(255, 120, 40) },
	{ Id = "fortress", Character = "knight", Icon = "evolution:fortress", Kind = "evolution", RequiresMax = { "shieldDuration", "shieldReflect" }, Title = "Forteresse", Description = "Évolution : le Bouclier se lance seul dès qu'il est prêt et explose à la fin", Stat = "Fortress", Add = 1, Max = 1, Color = Color3.fromRGB(255, 215, 90) },

	-- Rôdeur
	{ Id = "arrowDamage", Character = "ranger", Icon = "ranger:arrowDamage", Title = "Pointes acérées", Description = "+30 % de dégâts des flèches", Stat = "ArrowDamage", Mult = 1.3, Max = 8, Color = Color3.fromRGB(235, 70, 60) },
	{ Id = "quiver", Character = "ranger", Icon = "ranger:quiver", Title = "Carquois", Description = "+1 flèche par tir", Stat = "ArrowCount", Add = 1, Max = 4, Color = Color3.fromRGB(180, 120, 60) },
	{ Id = "pierce", Character = "ranger", Icon = "ranger:pierce", Title = "Perforation", Description = "Les flèches traversent 2 ennemis de plus", Stat = "ArrowPierce", Add = 2, Max = 3, Color = Color3.fromRGB(110, 220, 110) },
	{ Id = "arrowCooldown", Character = "ranger", Icon = "ranger:arrowCooldown", Title = "Tir rapide", Description = "Tirs 12 % plus fréquents", Stat = "ArrowCooldown", Mult = 0.88, Max = 5, Color = Color3.fromRGB(80, 220, 240) },
	{ Id = "lynx", Character = "ranger", Icon = "ranger:lynx", Title = "Œil de lynx", Description = "+8 % de coups critiques", Stat = "CritChance", Add = 0.08, Max = 4, Color = Color3.fromRGB(255, 205, 50) },
	{ Id = "trap", Character = "ranger", Icon = "ranger:trap", Kind = "spell", Title = "Pièges", Description = "Nouveau sort : en marchant, tu poses des pièges qui explosent et immobilisent", Stat = "TrapUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(200, 140, 70) },
	{ Id = "trapDamage", Character = "ranger", Icon = "ranger:trapDamage", Requires = "trap", Title = "Poudre noire", Description = "+40 % de dégâts des pièges", Stat = "TrapDamage", Mult = 1.4, Max = 4, Color = Color3.fromRGB(255, 130, 40) },
	{ Id = "trapCapacity", Character = "ranger", Icon = "ranger:trapCapacity", Requires = "trap", Title = "Collet", Description = "+2 pièges en même temps, posés 15 % plus vite", Stat = "TrapMax", Add = 2, Max = 4, Effects = { { Stat = "TrapInterval", Mult = 0.85 } }, Color = Color3.fromRGB(190, 150, 90) },
	{ Id = "trapRadius", Character = "ranger", Icon = "ranger:trapRadius", Requires = "trap", Title = "Grosse charge", Description = "Explosion des pièges 20 % plus grande", Stat = "TrapRadius", Mult = 1.2, Max = 3, Color = Color3.fromRGB(90, 90, 100) },
	{ Id = "mark", Character = "ranger", Icon = "ranger:mark", Kind = "spell", Title = "Marque du chasseur", Description = "Nouveau sort : marque l'ennemi le plus résistant visé, il subit +100 % de dégâts", Stat = "MarkUnlocked", Add = 1, Max = 1, Color = Color3.fromRGB(230, 40, 40) },
	{ Id = "markDuration", Character = "ranger", Icon = "ranger:markDuration", Requires = "mark", Title = "Traque", Description = "Marque 2 s plus longue", Stat = "MarkDuration", Add = 2, Max = 3, Color = Color3.fromRGB(255, 205, 70) },
	{ Id = "markBonus", Character = "ranger", Icon = "ranger:markBonus", Requires = "mark", Title = "Point faible", Description = "+40 % de dégâts sur la cible marquée", Stat = "MarkBonus", Add = 0.4, Max = 4, Color = Color3.fromRGB(255, 90, 40) },
	{ Id = "markCooldown", Character = "ranger", Icon = "ranger:markCooldown", Requires = "mark", Title = "Instinct", Description = "La Marque revient 15 % plus vite", Stat = "MarkCooldown", Mult = 0.85, Max = 4, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "arrowStorm", Character = "ranger", Icon = "evolution:arrowStorm", Kind = "evolution", RequiresMax = { "quiver", "arrowCooldown" }, Title = "Tempête de flèches", Description = "Évolution : une salve de 12 flèches en cercle toutes les 3 s", Stat = "ArrowStorm", Add = 1, Max = 1, Color = Color3.fromRGB(255, 220, 120) },
	{ Id = "minefield", Character = "ranger", Icon = "evolution:minefield", Kind = "evolution", RequiresMax = { "trapDamage", "trapCapacity" }, Title = "Champ de mines", Description = "Évolution : les pièges se réarment une fois et explosent en chaîne", Stat = "Minefield", Add = 1, Max = 1, Color = Color3.fromRGB(255, 150, 50) },
	{ Id = "predator", Character = "ranger", Icon = "evolution:predator", Kind = "evolution", RequiresMax = { "markBonus", "markCooldown" }, Title = "Prédateur", Description = "Évolution : élites et boss marqués d'office ; tuer une cible marquée recharge la Marque", Stat = "Predator", Add = 1, Max = 1, Color = Color3.fromRGB(255, 200, 60) },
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
	-- Une gemme restée au sol plus longtemps (secondes de partie, chrono arrêté pendant les
	-- cartes) vole d'elle-même vers le joueur le plus proche : l'XP n'est jamais perdue,
	-- seulement retardée quand la horde est dessus. 0 = désactivé.
	GemAutoCollect = 8,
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
	{ Id = "might", Icon = "damage", Title = "Puissance", Description = "+10 % de dégâts", Stat = "DamageMult", Mult = 1.1, Max = 5, Cost = 100 },
	{ Id = "vitality", Icon = "ui:vitality", Title = "Vitalité", Description = "+20 PV max", Stat = "MaxHealth", Add = 20, Max = 5, Cost = 80 },
	{ Id = "recovery", Icon = "ui:regen", Title = "Récupération", Description = "+0,3 PV par seconde", Stat = "Regen", Add = 0.3, Max = 3, Cost = 150 },
	{ Id = "swiftness", Icon = "speed", Title = "Agilité", Description = "+5 % de vitesse", Stat = "MoveSpeed", Mult = 1.05, Max = 3, Cost = 120 },
	{ Id = "attraction", Icon = "ui:magnet", Title = "Attraction", Description = "+20 % de rayon de ramassage", Stat = "PickupRadius", Mult = 1.2, Max = 3, Cost = 100 },
	{ Id = "growth", Icon = "xp", Title = "Croissance", Description = "+10 % d'XP", Stat = "XpMultiplier", Add = 0.1, Max = 5, Cost = 150 },
	{ Id = "greed", Icon = "ui:coins", Title = "Avidité", Description = "+20 % de pièces", Stat = "CoinMultiplier", Add = 0.2, Max = 5, Cost = 120 },
	{ Id = "extraBall", Character = "mage", Icon = "fireball", Title = "Boule bonus", Description = "Commence avec une boule de feu en plus", Stat = "FireballCount", Add = 1, Max = 1, Cost = 1000 },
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
