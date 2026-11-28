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
	-- Icône du bouton d'esquive (assets/vfx/ui/dodge.png, 256x256). Vide tant que l'image
	-- n'est pas envoyée : le bouton affiche une pastille de couleur.
	DodgeIcon = "",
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
		-- Méta-progression, événements, malédictions (assets/vfx/ui/meta_icons.png, 4x4 de 256 px).
		-- Vide tant que l'image n'est pas envoyée : pastilles de couleur. Clé : Icon = "meta:reroll".
		meta = {
			Image = "rbxassetid://81194057229461", -- assets/vfx/ui/meta_icons.png
			Cells = {
				reroll = 0, banish = 1, skip = 2, curse = 3,
				danger = 4, daily = 5, quest = 6, challenge = 7,
				mastery = 8, bestiary = 9, endless = 10, shrine = 11,
				hunt = 12, night = 13, goldRush = 14, swarm = 15,
			},
		},
	},
	CardBonus = "rbxassetid://86849126317881", -- cadre argent (640x960)
	CardSpell = "rbxassetid://79401322043320", -- cadre or
	CardCurse = "rbxassetid://100474548685553", -- cadre des malédictions (assets/vfx/ui/card_curse.png) ; vide = cadre or teinté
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
		-- Modèle 3D à la place de l'avatar (CharacterRigs.server.luau). Source :
		-- modèles Tripo de assets/knight, skinnés par tools/blender/rig_knight.py, animés par
		-- knight_anims.py, exportés par export_skinned_character.py vers assets/vfx/KnightSkinned.glb
		-- (+ KnightRig.json, KnightAnims.json joué par CharacterAnimator.client.luau).
		-- AssetId = 0 : le joueur garde son avatar.
		Model = { AssetId = 76036497534257, Rig = "KnightRig", Anims = "KnightAnims" },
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
		-- Modèle 3D : modèle Tripo de assets/archer (un seul mesh, arc et carquois compris), skinné
		-- par tools/blender/rig_archer.py, animé par archer_anims.py (Idle, Run, Shoot en courant,
		-- Mark, Trap, Dodge), exporté par export_archer.py vers assets/vfx/ArcherSkinned.glb
		-- (+ ArcherRig.json, ArcherAnims.json joué par CharacterAnimator.client.luau).
		Model = { AssetId = 80484420531902, Rig = "ArcherRig", Anims = "ArcherAnims" },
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
	DamageTakenMult = 1, -- multiplie les dégâts reçus (malédiction Canon de verre)
	LootMult = 1, -- multiplie les chances d'objets au sol (carte Chance)
	-- Actions sur les cartes de niveau, par partie (boutique : Relance, Passe, Bannissement)
	Rerolls = 1, -- retire 3 nouvelles cartes
	Skips = 1, -- passe le choix (soigne Config.CardActions.SkipHeal des PV max)
	Banishes = 0, -- retire une carte du tirage pour toute la partie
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

-- Esquive : commune à tous les personnages (Espace / bouton en bas à droite). Roulade dans
-- la direction du déplacement, invulnérable pendant Invulnerable s. Le client fait le
-- déplacement (Dodge.client.luau), le serveur valide la recharge (Combat.server.luau).
Config.Dodge = {
	Distance = 13, -- studs
	Duration = 0.2, -- secondes
	Cooldown = 3,
	Invulnerable = 0.35,
}

-- Chiffres de dégâts (DamageNumbers.luau, côté client seulement). Coût borné : le serveur
-- envoie au plus MaxPerTick montants par tick (les plus gros), le client recycle MaxLabels
-- étiquettes (MaxLabelsTouch sur écran tactile) et ignore le reste. Les coups sur un même
-- ennemi en moins de Merge s s'additionnent dans le même chiffre.
Config.DamageNumbers = {
	Enabled = true,
	MaxPerTick = 12,
	MaxLabels = 24,
	MaxLabelsTouch = 14,
	Merge = 0.45,
	Life = 0.7, -- secondes à l'écran
	Rise = 3.5, -- studs montés pendant Life
	BigRatio = 2.2, -- « gros coup » (jaune, plus grand) : montant ≥ BigRatio × moyenne récente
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
	XpPerKill = { green = 1, red = 1, blue = 2, black = 4, gold = 3, boss = 30, king = 0, spitter = 2, splitter = 1, splitling = 1, bomber = 1, warden = 5 },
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

	-- Cartes débloquées par un défi (Unlock = Id de Config.Challenges) : absentes du tirage avant
	{ Id = "might", Unlock = "kills2000", Icon = "damage", Title = "Puissance", Description = "+12 % de tous les dégâts", Stat = "DamageMult", Mult = 1.12, Max = 5, Color = Color3.fromRGB(235, 80, 60) },
	{ Id = "haste", Unlock = "elites25", Icon = "meteorCooldown", Title = "Célérité", Description = "Tous les sorts reviennent 8 % plus vite", Stat = "MeteorCooldown", Mult = 0.92, Max = 4, Effects = { { Stat = "PhoenixCooldown", Mult = 0.92 }, { Stat = "ChargeCooldown", Mult = 0.92 }, { Stat = "ShieldCooldown", Mult = 0.92 }, { Stat = "MarkCooldown", Mult = 0.92 }, { Stat = "CleaveCooldown", Mult = 0.95 }, { Stat = "ArrowCooldown", Mult = 0.95 } }, Color = Color3.fromRGB(120, 170, 255) },
	{ Id = "luck", Unlock = "shrine", Icon = "ui:gift", Title = "Chance", Description = "+35 % de chances de soins, aimants et pièces", Stat = "LootMult", Mult = 1.35, Max = 3, Color = Color3.fromRGB(90, 220, 120) },
	{ Id = "toughSkin", Unlock = "win1", Icon = "knight:armor", Title = "Peau dure", Description = "Chaque coup reçu fait 1 dégât de moins", Stat = "Armor", Add = 1, Max = 3, Color = Color3.fromRGB(180, 190, 210) },

	-- Malédictions (Kind = "curse") : un gros bonus contre un gros défaut. Proposées de temps en
	-- temps à la place d'une carte (Config.Curses). RunMod : modifie la partie (RunMods.luau),
	-- donc tous les joueurs du serveur.
	{ Id = "curseBlood", Kind = "curse", Icon = "meta:curse", Title = "Pacte de sang", Description = "+40 % de dégâts, mais −25 % de PV max", Stat = "DamageMult", Mult = 1.4, Max = 1, Effects = { { Stat = "MaxHealth", Mult = 0.75 } }, Color = Color3.fromRGB(200, 30, 60) },
	{ Id = "curseGreed", Kind = "curse", Icon = "meta:curse", Title = "Avarice", Description = "+100 % de pièces, mais les ennemis ont +25 % de PV", Stat = "CoinMultiplier", Add = 1, Max = 1, RunMod = { EnemyHealth = 1.25 }, Color = Color3.fromRGB(230, 170, 30) },
	{ Id = "curseBait", Kind = "curse", Icon = "meta:curse", Title = "Appât", Description = "+60 % d'XP, mais les ennemis sont 30 % plus nombreux", Stat = "XpMultiplier", Add = 0.6, Max = 1, RunMod = { Density = 1.3 }, Color = Color3.fromRGB(150, 60, 200) },
	{ Id = "curseGlass", Kind = "curse", Icon = "meta:curse", Title = "Canon de verre", Description = "+60 % de dégâts, mais les coups reçus font +50 %", Stat = "DamageMult", Mult = 1.6, Max = 1, Effects = { { Stat = "DamageTakenMult", Mult = 1.5 } }, Color = Color3.fromRGB(120, 200, 255) },
	{ Id = "curseHaste", Kind = "curse", Icon = "meta:curse", Title = "Course folle", Description = "+25 % de vitesse et +30 % d'XP, mais ennemis +15 % de vitesse", Stat = "MoveSpeed", Mult = 1.25, Max = 1, Effects = { { Stat = "XpMultiplier", Add = 0.3 } }, RunMod = { EnemySpeed = 1.15 }, Color = Color3.fromRGB(255, 120, 40) },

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

-- Déroulement d'une partie : vagues, hordes, boss. Les temps sont en secondes de jeu
-- (arrêtées pendant le choix des cartes et l'ouverture des coffres).
Config.Run = {
	-- Une partie = WaveCount vagues, sans chrono : chaque vague = Count slimes à faire
	-- apparaître (× densité), le joueur avance à son rythme. Quand ils sont tous apparus, les
	-- survivants foncent sur le joueur ; tous tués → BreakDuration s de pause (gemmes
	-- ramassées, bouton « Prêt »). Les cartes de niveau s'ouvrent dès le passage de niveau.
	-- (Le temps de partie reste compté en interne : gemmes, événements… mais n'est plus affiché.)
	WaveCount = 10,
	BreakDuration = 25, -- le temps de passer chez le marchand (« Prêt » l'abrège)
	-- Survivants après les apparitions : plus rapides, et flèches au bord de l'écran sous ArrowsBelow
	Rush = { SpeedMult = 1.35, ArrowsBelow = 10 },
	-- PV des slimes × (1 + HealthGrowthPerWave × v + HealthGrowthSquared × v²), v = vague − 1 :
	-- ×1,9 en vague 5, ×3,8 en vague 10
	HealthGrowthPerWave = 0.16,
	HealthGrowthSquared = 0.017,
	DamageGrowthPerWave = 0.08, -- dégâts des slimes × (1 + 0.08 × (vague − 1))
	-- Vagues : Name = titre annoncé ; Count = slimes de la vague (sans compter hordes,
	-- petits des splitters, événements) ; MaxAlive = slimes en vie max, Interval = secondes
	-- entre deux apparitions, Weights = probabilité relative des variantes (MaxAlive et Interval sont
	-- ajustés par la densité : difficulté, malédictions…). Horde = true : un cercle de slimes
	-- se referme sur le joueur quand HordeAt (fraction) des slimes de la vague sont apparus. Event = Id de Config.Events ou "random".
	-- Boss = variante de boss qui arrive au début de la vague (king = boss final : le tuer = victoire).
	Waves = {
		{ Name = "Premiers pas", Count = 60, MaxAlive = 30, Interval = 0.6, Weights = { green = 100 } },
		{ Name = "La marée rouge", Count = 90, MaxAlive = 45, Interval = 0.45, Horde = true, Weights = { green = 70, red = 22, splitter = 6, gold = 2 } },
		{ Name = "Rencontre", Count = 120, MaxAlive = 60, Interval = 0.38, Event = "random", Weights = { green = 55, red = 20, blue = 12, splitter = 6, spitter = 5, gold = 2 } },
		{ Name = "Pluie d'acide", Count = 150, MaxAlive = 80, Interval = 0.3, Horde = true, Weights = { green = 40, red = 20, blue = 16, spitter = 14, splitter = 8, gold = 2 } },
		{ Name = "Le colosse", Count = 130, MaxAlive = 70, Interval = 0.4, Boss = "boss", Weights = { green = 30, red = 26, blue = 20, black = 6, spitter = 10, splitter = 6, gold = 2 } },
		{ Name = "Ça explose !", Count = 200, MaxAlive = 115, Interval = 0.21, Horde = true, Event = "random", Weights = { green = 26, red = 22, blue = 18, black = 8, spitter = 9, bomber = 10, splitter = 5, gold = 2 } },
		{ Name = "Les gardiens", Count = 230, MaxAlive = 140, Interval = 0.18, Event = "random", Weights = { green = 18, red = 24, blue = 20, black = 12, spitter = 9, bomber = 8, splitter = 5, warden = 4, gold = 2 } },
		{ Name = "Sous pression", Count = 270, MaxAlive = 170, Interval = 0.15, Horde = true, Event = "random", Weights = { green = 10, red = 26, blue = 24, black = 15, spitter = 10, bomber = 8, splitter = 5, warden = 4, gold = 2 } },
		{ Name = "Le déluge", Count = 320, MaxAlive = 220, Interval = 0.11, Horde = true, Event = "random", Weights = { red = 28, blue = 28, black = 22, spitter = 10, bomber = 9, splitter = 5, warden = 5, gold = 2 } },
		{ Name = "Le Roi des slimes", Count = 240, MaxAlive = 150, Interval = 0.16, Boss = "king", Weights = { red = 28, blue = 28, black = 24, spitter = 10, bomber = 9, splitter = 5, warden = 4, gold = 2 } },
	},
	-- Horde : cercle de slimes autour du joueur, à mi-vague (HordeAt = part des slimes apparus)
	Horde = { HordeAt = 0.5, Count = 24, CountPerWave = 5, Radius = 42 },
	-- Pièces gagnées en plus de celles ramassées. La prime de vague est versée à la pause
	-- (dépensable chez le marchand, Config.Merchant) ; le reste en fin de partie.
	CoinsPerWave = 15, -- par vague terminée
	KillsPerCoin = 25,
	VictoryBonus = 250,
}

-- Marchand de pause (Merchant.luau / MerchantUI.client.luau) : pendant la pause entre deux
-- vagues, le joueur dépense les pièces de la partie (RunCoins) contre des objets au prix
-- affiché. Rien d'aléatoire : même étal à chaque pause. Les pièces dépensées ne sont plus
-- gagnées en fin de partie. Objet = même format qu'un bonus (Stat, Add / Mult), ou
-- Heal = part des PV max rendus. Max = achats par partie.
Config.Merchant = {
	Items = {
		{ Id = "potion", Icon = "ui:heal", Title = "Potion", Description = "Rend 50 % des PV", Heal = 0.5, Cost = 8, Growth = 1.25, Max = 20 },
		{ Id = "heart", Icon = "ui:vitality", Title = "Cœur", Description = "+15 PV max", Stat = "MaxHealth", Add = 15, Cost = 12, Growth = 1.5, Max = 5 },
		{ Id = "whetstone", Icon = "damage", Title = "Pierre à aiguiser", Description = "+8 % de dégâts", Stat = "DamageMult", Mult = 1.08, Cost = 18, Growth = 1.5, Max = 5 },
		{ Id = "boots", Icon = "speed", Title = "Bottes", Description = "+5 % de vitesse", Stat = "MoveSpeed", Mult = 1.05, Cost = 12, Growth = 1.5, Max = 4 },
		{ Id = "lodestone", Icon = "ui:magnet", Title = "Aimant", Description = "Ramasse 20 % plus loin", Stat = "PickupRadius", Mult = 1.2, Cost = 10, Growth = 1.5, Max = 3 },
		{ Id = "feather", Icon = "ui:revival", Title = "Plume de phénix", Description = "+1 résurrection", Stat = "Revives", Add = 1, Cost = 60, Growth = 1, Max = 1 },
	},
}

-- Prix du prochain achat : Cost × Growth^(achats déjà faits dans la partie)
function Config.merchantPrice(item, bought: number): number
	return math.floor(item.Cost * (item.Growth or 1) ^ bought)
end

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
	{ Id = "reroll", Icon = "meta:reroll", Title = "Relance", Description = "+1 relance des cartes par partie", Stat = "Rerolls", Add = 1, Max = 3, Cost = 150 },
	{ Id = "skip", Icon = "meta:skip", Title = "Passe", Description = "+1 passe par partie (soigne en passant)", Stat = "Skips", Add = 1, Max = 2, Cost = 100 },
	-- Unlock : bonus visible mais verrouillé tant que ce défi (Config.Challenges) n'est pas réussi
	{ Id = "banish", Unlock = "level30", Icon = "meta:banish", Title = "Bannissement", Description = "+1 bannissement par partie : la carte ne revient plus", Stat = "Banishes", Add = 1, Max = 3, Cost = 250 },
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
		purple = "rbxassetid://136064632444896",
		teal = "rbxassetid://82796538255591",
		orange = "rbxassetid://133685858302795",
		ice = "rbxassetid://98975796080703",
	},

	-- Variantes (guide §1.3) : même mesh, texture et stats différentes.
	-- Damage = dégâts d'une attaque. Color = couleur des effets (gouttes, flaque).
	-- Boss = true : géant (barre de vie, charge, coffre) ; Texture = texture d'une autre variante.
	-- (La probabilité d'apparition de chaque variante est dans Config.Run.Waves.)
	-- Title / Description : fiche du bestiaire. Tint : teinte (VertexColor) posée sur la texture,
	-- en attendant une texture propre (assets/enemies/slime). Behavior : voir Behaviors ci-dessous.
	-- Au plus 31 variantes (5 bits dans EnemyProtocol).
	Variants = {
		{ Name = "green", Title = "Slime", Description = "Le plus commun. Lent, mais il arrive en nombre.", Health = 100, Speed = 10, Scale = 1, Damage = 5, Color = Color3.fromRGB(120, 200, 40) }, -- standard
		{ Name = "red", Title = "Slime vif", Description = "Fragile et très rapide : il rattrape ceux qui fuient.", Health = 60, Speed = 15, Scale = 0.9, Damage = 4, Color = Color3.fromRGB(225, 60, 35) }, -- rapide
		{ Name = "blue", Title = "Slime robuste", Description = "Encaisse beaucoup. Il ralentit la horde derrière lui.", Health = 250, Speed = 8, Scale = 1.1, Damage = 8, Color = Color3.fromRGB(60, 135, 235) }, -- résistant
		{ Name = "black", Title = "Slime noir", Description = "Gros, solide et dangereux au contact.", Health = 400, Speed = 11, Scale = 1.35, Damage = 12, Color = Color3.fromRGB(110, 55, 160) }, -- costaud
		{ Name = "gold", Title = "Slime doré", Description = "Rare. Il lâche une poignée de pièces.", Health = 150, Speed = 12, Scale = 1, Damage = 5, Color = Color3.fromRGB(245, 195, 60) }, -- rare (pièces)
		{ Name = "boss", Title = "Slime colossal", Description = "Boss. Charge, frappe le sol et appelle des renforts.", Boss = true, Texture = "black", Health = 6000, Speed = 7, Scale = 4, Damage = 25, Color = Color3.fromRGB(110, 55, 160) },
		{ Name = "king", Title = "Roi des slimes", Description = "Boss final. Toutes les attaques du colosse, des salves et des flaques toxiques.", Boss = true, Texture = "gold", Health = 25000, Speed = 8, Scale = 5.5, Damage = 40, Color = Color3.fromRGB(245, 195, 60) },
		{ Name = "spitter", Title = "Cracheur", Description = "Reste à distance et crache des boules d'acide. Va le chercher.", Behavior = "ranged", Texture = "purple", Health = 90, Speed = 9, Scale = 0.95, Damage = 4, Color = Color3.fromRGB(170, 90, 230) },
		{ Name = "splitter", Title = "Diviseur", Description = "À sa mort, il se coupe en trois petits slimes rapides.", Behavior = "split", SplitInto = "splitling", SplitCount = 3, Texture = "teal", Health = 220, Speed = 9, Scale = 1.25, Damage = 7, Color = Color3.fromRGB(70, 210, 170) },
		{ Name = "splitling", Title = "Éclat", Description = "Petit morceau de Diviseur, rapide et fragile.", Texture = "teal", Health = 45, Speed = 14, Scale = 0.6, Damage = 3, Color = Color3.fromRGB(70, 210, 170) },
		{ Name = "bomber", Title = "Kamikaze", Description = "Fonce sur toi, gonfle puis explose. Éloigne-toi du cercle rouge !", Behavior = "bomb", Texture = "orange", Health = 70, Speed = 13, Scale = 0.95, Damage = 0, Color = Color3.fromRGB(255, 140, 30) },
		{ Name = "warden", Title = "Gardien", Description = "Protège les slimes autour de lui (−50 % de dégâts). Tue-le en premier.", Behavior = "shield", Texture = "ice", Health = 500, Speed = 8, Scale = 1.4, Damage = 10, Color = Color3.fromRGB(90, 170, 255) },
	},
	-- Comportements particuliers (champ Behavior des variantes)
	Behaviors = {
		-- Cracheur : se tient entre MinRange et Range du joueur et tire un projectile lent
		ranged = { Range = 28, MinRange = 17, Cooldown = 2.8, ProjectileSpeed = 28, ProjectileRadius = 1.6, ProjectileDamage = 8, ProjectileLife = 3.2 },
		-- Kamikaze : s'arrête à TriggerRange, gonfle pendant Fuse s (cercle rouge au sol), explose.
		-- L'explosion blesse aussi les slimes (EnemyDamage).
		bomb = { TriggerRange = 6, Fuse = 1.1, Radius = 8, Damage = 26, EnemyDamage = 400 },
		-- Gardien : les slimes à moins de Radius subissent Reduction × les dégâts (pas les autres gardiens)
		shield = { Radius = 12, Reduction = 0.5 },
	},
	-- Charge des boss : foncent vers le joueur quand il est à portée (une des attaques ci-dessous)
	BossCharge = { Duration = 0.9, SpeedMult = 3.5, Range = 45 },
	-- Attaques des boss : une toutes les Interval s, tirée parmi Patterns[nom du boss].
	-- Sous EnrageAt de leur vie, ils enragent : plus rapides, attaques plus fréquentes.
	BossAttacks = {
		Interval = 5,
		EnragedInterval = 3.2,
		EnrageAt = 0.5,
		EnrageSpeed = 1.25,
		Slam = { Radius = 16, Telegraph = 1.1, Damage = 28 }, -- cercle rouge autour du boss, puis onde
		Ring = { Count = 14, Speed = 24, Damage = 12, Radius = 2, Life = 4 }, -- salve en cercle
		Summon = { Count = 6, Radius = 9, Variant = "red" }, -- renforts autour du boss
		Puddles = { Count = 5, Radius = 5, Telegraph = 0.8, Duration = 6, Dps = 14, Spread = 22 }, -- flaques sous le joueur
		Patterns = {
			boss = { "charge", "slam", "summon" },
			king = { "charge", "slam", "ring", "summon", "puddles" },
		},
	},
}

-- Élites : un slime ordinaire sur N devient une élite (plus grosse, ×HealthMult PV, un pouvoir,
-- meilleur butin). Chance = BaseChance + ChancePerWave × (vague − 1) (plafond MaxChance), × la
-- difficulté. Pas avant la vague MinWave. Les pouvoirs (Affixes) sont tirés au hasard ; leur index est
-- envoyé au client (EnemyProtocol) pour la teinte.
Config.Elites = {
	MinWave = 2,
	BaseChance = 0.006,
	ChancePerWave = 0.004,
	MaxChance = 0.06,
	HealthMult = 4,
	ScaleMult = 1.3,
	DamageMult = 1.5,
	XpMult = 5,
	Coins = 2,
	ChestChance = 0.08, -- coffre laissé à la mort
	Excluded = { gold = true, splitling = true },
	Affixes = {
		{ Id = "swift", Title = "Rapide", SpeedMult = 1.6, Tint = Vector3.new(0.75, 1.45, 1.7) },
		{ Id = "regen", Title = "Régénérant", RegenPerSecond = 0.05, Tint = Vector3.new(0.8, 1.7, 0.8) },
		{ Id = "toxic", Title = "Toxique", TrailInterval = 0.7, TrailRadius = 3.5, TrailDuration = 4, TrailDps = 9, Tint = Vector3.new(1.3, 1.6, 0.45) },
		{ Id = "armored", Title = "Blindé", DamageTaken = 0.5, SpeedMult = 0.85, Tint = Vector3.new(1.6, 1.6, 1.7) },
	},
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

---------------------------------------------------------------------------
-- Rejouabilité : danger, malédictions, événements, défis, quêtes, maîtrise, défi du jour
---------------------------------------------------------------------------

-- Niveaux de danger. Gagner au niveau N débloque le niveau N+1. Le niveau N cumule les
-- modificateurs des niveaux 1 à N (les multiplicateurs se multiplient).
-- Modificateurs possibles (RunMods.luau) : EnemyHealth, EnemyDamage, EnemySpeed, EliteChance,
-- BossHealth, BossTempo (× intervalle des attaques), Healing, Density, CardsLess, CoinMult,
-- PlayerHealth, PlayerXp.
Config.Difficulty = {
	Levels = {
		{ Title = "Normal", Description = "La partie de base" },
		{ Title = "Difficile", Description = "Ennemis +30 % de PV", EnemyHealth = 1.3 },
		{ Title = "Élites", Description = "Élites 2× plus fréquentes", EliteChance = 2 },
		{ Title = "Agressif", Description = "Ennemis +12 % de vitesse", EnemySpeed = 1.12 },
		{ Title = "Boss enragés", Description = "Boss +50 % de PV, attaques plus rapides", BossHealth = 1.5, BossTempo = 0.8 },
		{ Title = "Disette", Description = "Soins et régénération −50 %", Healing = 0.5 },
		{ Title = "Brutal", Description = "Ennemis +25 % de dégâts", EnemyDamage = 1.25 },
		{ Title = "Marée", Description = "Ennemis 30 % plus nombreux", Density = 1.3 },
		{ Title = "Choix restreint", Description = "Une carte de moins à chaque niveau", CardsLess = 1 },
		{ Title = "Cauchemar", Description = "Ennemis +50 % de PV et +20 % de dégâts", EnemyHealth = 1.5, EnemyDamage = 1.2 },
	},
	CoinBonusPerLevel = 0.25, -- pièces de fin de partie +25 % par niveau au-dessus de 1
}

-- Malédictions proposées pendant la partie (cartes Kind = "curse" de Config.Upgrades)
Config.Curses = {
	MinLevel = 5, -- pas avant ce niveau de personnage
	Chance = 0.2, -- chance qu'une des cartes d'un tirage soit une malédiction
}

-- Actions sur les cartes (charges : stats Rerolls, Skips, Banishes)
Config.CardActions = {
	SkipHeal = 0.15, -- part des PV max rendue en passant
}

-- Événements pendant la partie : un toutes les IntervalMin..IntervalMax s, jamais à moins de
-- AvoidBoss s d'un boss. Réussir un événement compte pour les quêtes ; sanctuaire et chasse
-- donnent un coffre.
-- Événements : thème d'une vague (champ Event de Config.Run.Waves). Ils durent au plus
-- Duration s et s'arrêtent avec les apparitions de la vague (sanctuaire / chasse ratés s'ils
-- ne sont pas finis). MinWave : pas avant cette vague quand l'événement est tiré au hasard.
Config.Events = {
	List = {
		{ Id = "goldRush", Icon = "meta:goldRush", Title = "Ruée vers l'or !", Description = "Des slimes dorés partout", Duration = 25, Weight = 2 },
		{ Id = "swarm", Icon = "meta:swarm", Title = "Essaim !", Description = "Une nuée de slimes vifs", Duration = 30, Weight = 2, MinWave = 4 },
		{ Id = "night", Icon = "meta:night", Title = "La nuit tombe…", Description = "On n'y voit plus rien", Duration = 40, Weight = 2, MinWave = 6 },
		{ Id = "shrine", Icon = "meta:shrine", Title = "Un sanctuaire apparaît !", Description = "Reste dans le cercle pour gagner un coffre", Duration = 40, Weight = 3, Radius = 7, Channel = 5, Distance = { 45, 70 }, SpawnBoost = 1.5 },
		{ Id = "hunt", Icon = "meta:hunt", Title = "Chasse : un slime doré s'enfuit !", Description = "Attrape-le avant qu'il disparaisse", Duration = 30, Weight = 3, HealthMult = 12, Speed = 12.5 },
	},
}

-- Défis : objectifs permanents. Récompense en pièces, et parfois un déblocage (cartes avec
-- Unlock = Id, bonus de boutique avec Unlock = Id). La condition est codée dans Meta.luau (par Id).
Config.Challenges = {
	{ Id = "win1", Title = "Premier triomphe", Description = "Gagner une partie", Reward = 200, Unlocks = "Mode Sans fin, carte Peau dure" },
	{ Id = "winMage", Title = "Maître du feu", Description = "Gagner avec le Mage de feu", Reward = 250 },
	{ Id = "winKnight", Title = "Lame d'honneur", Description = "Gagner avec le Chevalier", Reward = 250 },
	{ Id = "winRanger", Title = "Œil du faucon", Description = "Gagner avec le Rôdeur", Reward = 250 },
	{ Id = "diff3", Title = "Ça se corse", Description = "Gagner au danger 3", Reward = 400 },
	{ Id = "diff6", Title = "Survivant aguerri", Description = "Gagner au danger 6", Reward = 800 },
	{ Id = "diff10", Title = "Cauchemar vaincu", Description = "Gagner au danger 10", Reward = 2500 },
	{ Id = "kills2000", Title = "Massacre", Description = "Tuer 2 000 ennemis en une partie", Reward = 250, Unlocks = "carte Puissance" },
	{ Id = "elites25", Title = "Chasseur d'élites", Description = "Tuer 25 élites en une partie", Reward = 300, Unlocks = "carte Célérité" },
	{ Id = "shrine", Title = "Pèlerin", Description = "Activer un sanctuaire", Reward = 150, Unlocks = "carte Chance" },
	{ Id = "noHeal", Title = "Sans filet", Description = "Atteindre la vague 8 sans ramasser de soin", Reward = 300 },
	{ Id = "evo3", Title = "Évolution totale", Description = "Obtenir 3 évolutions dans une partie", Reward = 400 },
	{ Id = "level30", Title = "Expérimenté", Description = "Atteindre le niveau 30", Reward = 250, Unlocks = "Bannissement en boutique" },
	{ Id = "cursed3", Title = "Maudit", Description = "Gagner avec 3 malédictions", Reward = 500 },
	{ Id = "endless20", Title = "Infatigable", Description = "Atteindre la vague 20 en mode Sans fin", Reward = 500 },
	{ Id = "daily", Title = "Assidu", Description = "Terminer un défi du jour", Reward = 150 },
}

-- Quêtes du jour : PerDay tirées chaque jour (même tirage pour un joueur toute la journée).
-- Stat : compteur de la journée (cumulé sur les parties) ; Best = meilleur score d'une partie.
-- La récompense est versée à la fin de la partie qui la termine.
Config.Quests = {
	PerDay = 3,
	Pool = {
		{ Id = "kills", Title = "Tuer 800 ennemis", Stat = "kills", Goal = 800, Reward = 80 },
		{ Id = "elites", Title = "Tuer 10 élites", Stat = "eliteKills", Goal = 10, Reward = 100 },
		{ Id = "bosses", Title = "Vaincre 3 boss", Stat = "bossKills", Goal = 3, Reward = 100 },
		{ Id = "survive", Title = "Atteindre la vague 7", Stat = "wave", Goal = 7, Best = true, Reward = 80 },
		{ Id = "chests", Title = "Ouvrir 4 coffres", Stat = "chests", Goal = 4, Reward = 90 },
		{ Id = "events", Title = "Réussir 3 événements", Stat = "events", Goal = 3, Reward = 90 },
		{ Id = "mage", Title = "Jouer 2 parties avec le Mage", Stat = "runs_mage", Goal = 2, Reward = 70 },
		{ Id = "knight", Title = "Jouer 2 parties avec le Chevalier", Stat = "runs_knight", Goal = 2, Reward = 70 },
		{ Id = "ranger", Title = "Jouer 2 parties avec le Rôdeur", Stat = "runs_ranger", Goal = 2, Reward = 70 },
		{ Id = "win", Title = "Gagner une partie", Stat = "wins", Goal = 1, Reward = 150 },
		{ Id = "curses", Title = "Prendre 2 malédictions", Stat = "curses", Goal = 2, Reward = 80 },
	},
	FirstWinBonus = 100, -- pièces en plus pour la première victoire de la journée
}

-- Maîtrise : chaque personnage gagne de l'XP de maîtrise à chaque partie. Chaque niveau donne
-- DamagePerLevel de dégâts en plus avec ce personnage, et CoinsPerLevel pièces une fois.
-- Levels = XP totale pour atteindre chaque niveau.
Config.Mastery = {
	XpPerWave = 8, -- par vague terminée
	KillsPerXp = 20,
	VictoryXp = 120,
	DifficultyXp = 0.2, -- XP de victoire +20 % par niveau de danger au-dessus de 1
	Levels = { 100, 250, 450, 700, 1000, 1400, 1900, 2500, 3200, 4000 },
	DamagePerLevel = 0.02,
	CoinsPerLevel = 100,
}

-- Défi du jour : mêmes règles pour tout le monde ce jour-là (personnage, danger, 2
-- modificateurs tirés d'après la date UTC). Classement du jour : OrderedDataStore.
-- Récompense : Reward pièces à la première partie terminée du jour.
Config.Daily = {
	Difficulties = { 2, 3, 4, 5 },
	ModifierCount = 2,
	Reward = 150,
	LeaderboardSize = 10,
	Modifiers = {
		{ Id = "swarm", Title = "Essaim", Description = "Ennemis 40 % plus nombreux", Density = 1.4 },
		{ Id = "fragile", Title = "Fragile", Description = "PV max −30 %", PlayerHealth = 0.7 },
		{ Id = "fast", Title = "Pressés", Description = "Ennemis +15 % de vitesse", EnemySpeed = 1.15 },
		{ Id = "elite", Title = "Élite", Description = "Élites 3× plus fréquentes", EliteChance = 3 },
		{ Id = "rich", Title = "Fortune", Description = "Pièces de fin ×2", CoinMult = 2 },
		{ Id = "wise", Title = "Sagesse", Description = "XP +50 %", PlayerXp = 1.5 },
		{ Id = "dry", Title = "Disette", Description = "Soins −70 %", Healing = 0.3 },
		{ Id = "tough", Title = "Coriaces", Description = "Ennemis +40 % de PV", EnemyHealth = 1.4 },
	},
}

-- Mode Sans fin (débloqué par le défi win1) : le Roi ne termine pas la partie. Après la
-- dernière vague, les vagues continuent (réglages de la dernière, sans son boss) : un boss
-- toutes les BossEvery vagues, un Roi toutes les KingEvery, et de plus en plus d'ennemis.
-- Score = vague atteinte.
Config.Endless = {
	BossEvery = 5,
	KingEvery = 10, -- (multiple de BossEvery : un Roi remplace alors le boss)
	DensityPerWave = 0.08, -- densité +8 % par vague après la dernière
	KingBonus = 150, -- pièces à chaque Roi tué
}

return Config
