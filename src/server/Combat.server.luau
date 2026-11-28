-- Simulation des ennemis (slimes, boss) et des touches des sorts, côté serveur.
--
-- Guide technique §3 et §5 : le serveur ne gère que la logique.
--   * Les ennemis sont des données dans des tables : pas de Part, pas de Humanoid.
--   * Une seule boucle à fréquence fixe (Config.Enemy.SimRate) les fait avancer ;
--     la cible n'est réévaluée que Config.Enemy.TargetRate fois par seconde.
--   * À chaque tick, l'état complet est envoyé aux clients (EnemyProtocol),
--     avec les événements du tick (touches, morts, attaques).
--   * L'affichage (modèles, interpolation, bonds, effets) est fait par
--     EnemyVisuals.client.luau.
--
-- Déroulement de la partie (Config.Run) : vagues au nombre de slimes, hordes en cercle,
-- boss de vague, boss final = victoire (Run.luau). Les slimes tués laissent des
-- gemmes d'XP et parfois des objets (Pickups.luau). Les attaques retirent des PV
-- au joueur (Progression.damage).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local EnemyProtocol = require(ReplicatedStorage.Shared.EnemyProtocol)
local FireballOrbit = require(ReplicatedStorage.Shared.FireballOrbit)
local SpatialHash = require(script.Parent.SpatialHash)
local TreeObstacles = require(script.Parent.TreeObstacles)
local Progression = require(script.Parent.Progression)
local Run = require(script.Parent.Run)
local Pickups = require(script.Parent.Pickups)
local KnightKit = require(script.Parent.KnightKit)
local RangerKit = require(script.Parent.RangerKit)
local RunMods = require(script.Parent.RunMods)
local Meta = require(script.Parent.Meta)
local Events = require(script.Parent.Events)
local Projectiles = require(script.Parent.Projectiles)
local Hazards = require(script.Parent.Hazards)
require(script.Parent.Merchant) -- marchand de pause : écoute Remotes.MerchantBuy
local Trace = require(ReplicatedStorage.Shared.Trace)

local enemyCfg = Config.Enemy
local behaviorCfg = enemyCfg.Behaviors
local bossAttackCfg = enemyCfg.BossAttacks
local eliteCfg = Config.Elites
local endlessCfg = Config.Endless
local fireCfg = Config.Fireball
local runCfg = Config.Run
local pickupCfg = Config.Pickups
local chargeCfg = enemyCfg.BossCharge
local arenaRadius = (require(ReplicatedStorage.Shared.ArenaConfig) :: any).Radius :: number
local stateRemote = ReplicatedStorage.Remotes.EnemyState :: RemoteEvent
local kitCastRemote = ReplicatedStorage.Remotes.KitCast :: RemoteEvent
local kitFxRemote = ReplicatedStorage.Remotes.KitFx :: RemoteEvent

-- Banc d'essai : workspace:SetAttribute("BenchEnemies", N) maintient N slimes en vie
-- (ignore les vagues). Les temps de simulation sont alors publiés dans
-- workspace.EnemySimMs / workspace.EnemySimCount (moyenne sur 1 s).
local BENCH_ATTRIBUTE = "BenchEnemies"
local BENCH_SPAWNS_PER_TICK = 25

local BASE_RADIUS = enemyCfg.Width * 0.5 -- rayon d'un slime d'échelle 1
local TREE_BODY = 0.8 -- part du rayon du corps qui bute sur les arbres (les slimes s'écrasent un peu contre le tronc)
local BURN_FROM_FIREBALL = { Duration = 2, DpsRatio = 0.4 } -- évolution Couronne solaire
local PHOENIX_SPREAD = math.rad(20) -- écart entre les phénix de l'évolution

type Enemy = {
	id: number,
	variantIndex: number,
	speed: number,
	position: Vector3, -- position logique au sol (Y = 0)
	facing: Vector3, -- direction regardée (horizontale, unitaire)
	health: number,
	maxHealth: number,
	damage: number, -- dégâts d'une attaque
	radius: number, -- rayon horizontal du corps (studs)
	reach: number, -- distance (au centre) à laquelle il attaque
	isBoss: boolean,
	dead: boolean, -- mort pendant ce tick (encore présent dans la grille)
	target: BasePart?,
	nextRetarget: number,
	nextAttack: number,
	lungeUntil: number, -- fin de l'élan d'attaque
	nextCharge: number, -- boss : prochaine charge possible
	chargeUntil: number, -- boss : fin de la charge en cours
	fireballHitAt: { [string]: number }, -- clé "userId:index" -> dernière touche
	burnUntil: number, -- en feu jusqu'à (os.clock), 0 = pas en feu
	burnDps: number,
	burnOwner: Player?,
	stunUntil: number, -- immobilisé jusqu'à (pièges du Rôdeur)
	markUntil: number, -- marqué jusqu'à (Marque du chasseur) : subit markMult × dégâts
	markMult: number,
	-- Élites et comportements (Config.Elites, Config.Enemy.Behaviors)
	affix: number, -- 0 = pas une élite, sinon index dans Config.Elites.Affixes
	behavior: string?, -- Behavior de la variante
	damageTaken: number, -- multiplie les dégâts subis (élite Blindée)
	regen: number, -- PV rendus par seconde (élite Régénérante)
	nextTrail: number, -- prochaine flaque (élite Toxique)
	nextShot: number, -- prochain tir (Cracheur)
	fuseHazard: number?, -- explosion annoncée en cours (Kamikaze)
	flee: boolean, -- fuit le joueur (chasse)
	enraged: boolean, -- boss sous la moitié de sa vie
	nextBossAttack: number,
}

local enemies: { Enemy } = {}
local bosses: { Enemy } = {} -- aussi dans `enemies`, mais PAS dans la grille (trop gros)
local wardens: { Enemy } = {} -- Gardiens en vie (aussi dans `enemies`) : protègent leurs voisins
-- Apparitions différées (Diviseur, renforts des boss) : jamais au milieu d'une boucle sur les ennemis
local pendingSpawns: { { name: string, position: Vector3 } } = {}
-- Résurrections pendant ce tick : les slimes autour sont soufflés
local pendingBlasts: { Vector3 } = {}
local pool: { Enemy } = {} -- tables réutilisées (pas d'allocation à chaque apparition)
local rootPositions: { [BasePart]: Vector3 } = {} -- positions des joueurs pour ce tick (au sol)
local nextId = 0

-- Grille reconstruite à chaque tick ; `nearby` est un tampon réutilisé pour les requêtes
local grid = SpatialHash.new(enemyCfg.CellSize)
local nearby: { Enemy } = {}

-- Demi-hauteur max d'un slime ordinaire (les boss sont traités à part), pour les requêtes
local maxHalfHeight = 0
local variantIndexByName: { [string]: number } = {}
for index, variant in enemyCfg.Variants do
	variantIndexByName[variant.Name] = index
	if not variant.Boss then
		maxHalfHeight = math.max(maxHalfHeight, enemyCfg.Width * variant.Scale * 0.4)
	end
end

-- Événements du tick en cours, envoyés avec l'état puis vidés
local hitIds: { number } = {}
-- Dégâts du tick par ennemi (id -> somme), envoyés aux clients pour les chiffres de dégâts
local damageById: { [number]: number } = {}
local damageIds: { number } = {}
local damages: { number } = {} -- paires id, montant
local damageNumbersCfg = Config.DamageNumbers
local deathIds: { number } = {}
local attacks: { number } = {} -- paires (id ennemi, userId visé)
local ignites: { number } = {} -- paires (id ennemi, durée de brûlure en dixièmes de s)

---------------------------------------------------------------------------
-- Vagues
---------------------------------------------------------------------------

-- Réglages de la vague en cours (après la dernière, en Sans fin : ceux de la dernière)
local function currentWave()
	local waves = runCfg.Waves
	return waves[math.clamp(Run.getWave(), 1, #waves)]
end

local function pickVariantIndex(weights: { [string]: number }): number
	local total = 0
	for _, weight in weights do
		total += weight
	end
	local roll = math.random() * total
	for name, weight in weights do
		roll -= weight
		if roll <= 0 then
			return variantIndexByName[name] or 1
		end
	end
	return 1
end

-- Densité des apparitions : danger, malédictions, mode Sans fin (de plus en plus après la
-- dernière vague)
local function density(): number
	local d = RunMods.get("Density")
	local over = Run.getWave() - runCfg.WaveCount
	if RunMods.mode == "endless" and over > 0 then
		d *= 1 + endlessCfg.DensityPerWave * over
	end
	return d
end

-- Élite ? Renvoie l'index du pouvoir (Config.Elites.Affixes), 0 sinon
local function rollAffix(variant): number
	if variant.Boss or eliteCfg.Excluded[variant.Name] then
		return 0
	end
	local wave = Run.getWave()
	if wave < eliteCfg.MinWave then
		return 0
	end
	local chance = math.min(eliteCfg.MaxChance, eliteCfg.BaseChance + eliteCfg.ChancePerWave * (wave - 1))
		* RunMods.get("EliteChance")
	if math.random() < chance then
		return math.random(#eliteCfg.Affixes)
	end
	return 0
end

---------------------------------------------------------------------------
-- Utilitaires
---------------------------------------------------------------------------

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Les ennemis ne traversent pas la bordure de l'arène (cercle centré en 0, 0)
local function clampToArena(position: Vector3, margin: number): Vector3
	local limit = arenaRadius - margin
	local d = position.Magnitude
	if d > limit then
		return position * (limit / d)
	end
	return position
end

-- Joueurs en vie avec un personnage
local function getPlayerRoots(): { BasePart }
	local roots = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and Progression.isAlive(player) then
			table.insert(roots, root :: BasePart)
		end
	end
	return roots
end

local function nearestRoot(position: Vector3, roots: { BasePart }): BasePart?
	local best, bestDist = nil, math.huge
	for _, root in roots do
		local d = ((rootPositions[root] or flat(root.Position)) - position).Magnitude
		if d < bestDist then
			best, bestDist = root, d
		end
	end
	return best
end

local function allocateId(): number
	nextId = nextId % 65535 + 1
	return nextId
end

-- Ennemis proches d'un point : grille (slimes) + boss, dans le tampon `nearby`.
-- L'appelant vérifie la distance exacte.
local function queryTargets(center: Vector3, radius: number): { Enemy }
	grid:query(center, radius, nearby)
	for _, boss in bosses do
		if not boss.dead and (boss.position - flat(center)).Magnitude <= radius + boss.radius then
			table.insert(nearby, boss)
		end
	end
	return nearby
end

---------------------------------------------------------------------------
-- Apparition / mort
---------------------------------------------------------------------------

-- Point d'apparition autour d'un joueur, dans l'arène (plusieurs essais près du bord)
local function spawnPositionAround(around: Vector3, minDistance: number, maxDistance: number): Vector3
	local position = Vector3.zero
	for _ = 1, 8 do
		local angle = math.random() * 2 * math.pi
		local distance = minDistance + math.random() * (maxDistance - minDistance)
		position = Vector3.new(around.X + math.cos(angle) * distance, 0, around.Z + math.sin(angle) * distance)
		if position.Magnitude <= arenaRadius - 4 then
			break
		end
	end
	return clampToArena(position, 4)
end

-- affix : nil = tirage au hasard (élite ou non), 0 = jamais élite, n = ce pouvoir
local function spawnEnemy(variantIndex: number, position: Vector3, affix: number?): Enemy
	local variant = enemyCfg.Variants[variantIndex]
	local affixIndex = if affix == nil then rollAffix(variant) else affix
	local affixCfg = eliteCfg.Affixes[affixIndex]
	local isBoss = variant.Boss == true

	local enemy: Enemy = table.remove(pool) or ({ fireballHitAt = {} } :: any)
	enemy.id = allocateId()
	enemy.variantIndex = variantIndex
	enemy.speed = variant.Speed * RunMods.get("EnemySpeed") * (if affixCfg then affixCfg.SpeedMult or 1 else 1)
	enemy.position = position
	enemy.facing = Vector3.new(0, 0, -1)
	enemy.health = variant.Health
		* Run.healthMult()
		* (if isBoss then RunMods.get("BossHealth") else 1)
		* (if affixCfg then eliteCfg.HealthMult else 1)
	enemy.maxHealth = enemy.health
	enemy.damage = variant.Damage * Run.damageMult() * (if affixCfg then eliteCfg.DamageMult else 1)
	enemy.radius = enemyCfg.Width * variant.Scale * 0.5 * (if affixCfg then eliteCfg.ScaleMult else 1)
	enemy.reach = enemyCfg.AttackRange + (enemy.radius - BASE_RADIUS)
	enemy.position = TreeObstacles.pushOut(position, enemy.radius * TREE_BODY)
	enemy.isBoss = isBoss
	enemy.affix = affixIndex
	enemy.behavior = variant.Behavior
	enemy.damageTaken = if affixCfg then affixCfg.DamageTaken or 1 else 1
	enemy.regen = if affixCfg and affixCfg.RegenPerSecond then affixCfg.RegenPerSecond * enemy.maxHealth else 0
	enemy.nextTrail = 0
	enemy.nextShot = os.clock() + math.random() * 1.5
	enemy.fuseHazard = nil
	enemy.flee = false
	enemy.enraged = false
	enemy.nextBossAttack = os.clock() + bossAttackCfg.Interval * 0.6
	if enemy.behavior == "shield" then
		table.insert(wardens, enemy)
	end
	enemy.dead = false
	enemy.target = nil
	enemy.nextRetarget = 0
	enemy.nextAttack = 0
	enemy.lungeUntil = 0
	enemy.nextCharge = 0
	enemy.chargeUntil = 0
	enemy.burnUntil = 0
	enemy.burnDps = 0
	enemy.burnOwner = nil
	enemy.stunUntil = 0
	enemy.markUntil = 0
	enemy.markMult = 1
	table.clear(enemy.fireballHitAt)

	table.insert(enemies, enemy)
	if enemy.isBoss then
		table.insert(bosses, enemy)
	end
	RangerKit.onSpawn(enemy)
	return enemy
end

-- Meilleur multiplicateur de butin des joueurs (carte Chance)
local function lootMult(): number
	local best = 1
	for _, player in Players:GetPlayers() do
		local stats = Progression.getStats(player)
		if stats and stats.LootMult > best then
			best = stats.LootMult
		end
	end
	return best
end

-- Butin : gemme d'XP, et parfois pièces, soin, aimant ; coffre pour un boss
local function dropLoot(enemy: Enemy)
	local variant = enemyCfg.Variants[enemy.variantIndex]
	local position = enemy.position
	local xp = Config.Progression.XpPerKill[variant.Name] or 1
	if enemy.affix > 0 then
		-- Élite : grosse gemme, pièces, parfois un coffre
		Pickups.spawn("gem", position, xp * eliteCfg.XpMult, 0.4)
		Pickups.spawn("coin", position, eliteCfg.Coins, 1)
		if math.random() < eliteCfg.ChestChance then
			Pickups.spawn("chest", position, 1)
		end
		return
	end
	if enemy.isBoss then
		local gems = 8
		if xp > 0 then
			for _ = 1, gems do
				Pickups.spawn("gem", position, xp / gems, enemy.radius)
			end
		end
		for _ = 1, 5 do
			Pickups.spawn("coin", position, pickupCfg.BossCoins / 5, enemy.radius)
		end
		Pickups.spawn("chest", position, 1)
		return
	end
	if xp > 0 then
		Pickups.spawn("gem", position, xp, 0.4)
	end
	local luck = lootMult()
	if variant.Name == "gold" then
		Pickups.spawn("coin", position, pickupCfg.GoldCoins, 1)
	elseif math.random() < pickupCfg.CoinChance * luck then
		Pickups.spawn("coin", position, 1, 1)
	end
	local roll = math.random()
	local healChance = pickupCfg.HealChance * luck * math.min(1, RunMods.get("Healing"))
	if roll < healChance then
		Pickups.spawn("heal", position, pickupCfg.HealAmount, 1)
	elseif roll < healChance + pickupCfg.MagnetChance * luck then
		Pickups.spawn("magnet", position, 1, 1)
	end
end

-- Mode Sans fin : un Roi tué ne termine pas la partie
local function onKingKilled()
	if RunMods.mode == "endless" then
		Run.addCoinsAll(endlessCfg.KingBonus)
		Run.announce("Le Roi tombe… mais la horde continue !", "chest")
	else
		Events.stop()
		Run.finish(true)
	end
end

-- Réduction des dégâts : Gardien à proximité (pas sur un autre Gardien ni un boss)
local function wardenReduction(enemy: Enemy): number
	if enemy.isBoss or enemy.behavior == "shield" or #wardens == 0 then
		return 1
	end
	local shieldCfg = behaviorCfg.shield
	for _, warden in wardens do
		if not warden.dead and (warden.position - enemy.position).Magnitude <= shieldCfg.Radius then
			return shieldCfg.Reduction
		end
	end
	return 1
end

-- silent : pas de flash de touche (brûlure continue). source : joueur qui frappe (kits).
local function damageEnemy(enemy: Enemy, amount: number, silent: boolean?, source: Player?)
	if enemy.dead then
		return
	end
	if enemy.markUntil > 0 and enemy.markUntil > os.clock() then
		amount *= enemy.markMult
	end
	amount *= enemy.damageTaken * wardenReduction(enemy)
	enemy.health -= amount
	if damageNumbersCfg.Enabled then
		damageById[enemy.id] = (damageById[enemy.id] or 0) + amount
	end
	if enemy.health > 0 then
		if not silent then
			table.insert(hitIds, enemy.id)
		end
		return
	end

	enemy.dead = true
	local variant = enemyCfg.Variants[enemy.variantIndex]
	Run.addKill()
	dropLoot(enemy)
	KnightKit.onKill(enemy, source)
	RangerKit.onKill(enemy, source)
	local affixCfg = eliteCfg.Affixes[enemy.affix]
	Meta.onKill(variant.Name, if affixCfg then affixCfg.Id else nil, enemy.isBoss)
	Events.onKill(enemy)
	-- Kamikaze tué en gonflant : pas d'explosion
	if enemy.fuseHazard then
		Hazards.cancel(enemy.fuseHazard)
		enemy.fuseHazard = nil
	end
	-- Diviseur : ses morceaux apparaissent au prochain tick
	if variant.SplitInto then
		for k = 1, variant.SplitCount or 2 do
			local angle = (k / (variant.SplitCount or 2)) * 2 * math.pi
			table.insert(pendingSpawns, {
				name = variant.SplitInto,
				position = enemy.position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 1.5,
			})
		end
	end
	local index = table.find(enemies, enemy)
	if index then
		-- Retrait par échange avec le dernier (l'ordre n'a pas d'importance)
		enemies[index] = enemies[#enemies]
		enemies[#enemies] = nil
	end
	if enemy.behavior == "shield" then
		local wardenIndex = table.find(wardens, enemy)
		if wardenIndex then
			table.remove(wardens, wardenIndex)
		end
	end
	if enemy.isBoss then
		local bossIndex = table.find(bosses, enemy)
		if bossIndex then
			table.remove(bosses, bossIndex)
		end
		Trace.mark(variant.Name .. " vaincu")
		if variant.Name == "king" then
			onKingKilled()
		else
			Run.announce("Boss vaincu ! Ramasse le coffre", "chest")
		end
	end
	table.insert(deathIds, enemy.id)
	enemy.target = nil
	enemy.burnOwner = nil
	table.insert(pool, enemy)
end

-- Retire un ennemi sans mort ni butin (slime doré de la chasse qui s'échappe)
local function despawnEnemy(enemy: Enemy)
	if enemy.dead then
		return
	end
	enemy.dead = true
	local index = table.find(enemies, enemy)
	if index then
		enemies[index] = enemies[#enemies]
		enemies[#enemies] = nil
	end
	enemy.target = nil
	enemy.burnOwner = nil
	table.insert(pool, enemy)
end

-- Coup reçu par un joueur, quelle qu'en soit la source (contact, projectile, zone).
-- armor : l'armure s'applique (pas pour les flaques, qui blessent par petits coups).
local function hurtPlayer(player: Player, amount: number, enemy: Enemy?, armor: boolean?): string?
	local stats = Progression.getStats(player)
	if armor ~= false and stats and stats.Armor > 0 then
		amount = math.max(1, amount - stats.Armor) -- au moins 1 dégât passe
	end
	if enemy then
		amount = KnightKit.onAttacked(player, enemy, amount) -- Bouclier épineux du Chevalier
	end
	local result = Progression.damage(player, amount)
	if result == "died" then
		Run.checkAllDead()
	elseif result == "revived" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			table.insert(pendingBlasts, Vector3.new(root.Position.X, 0, root.Position.Z))
		end
		Run.announce("Seconde chance !", "revive")
	end
	return result
end

-- Explosion de Kamikaze : blesse aussi les slimes (cibles notées d'abord, frappées ensuite)
local blastTargets: { Enemy } = {}
local function damageEnemiesInRadius(center: Vector3, radius: number, amount: number)
	table.clear(blastTargets)
	for _, enemy in queryTargets(center, radius + maxHalfHeight * 1.5 + enemyCfg.SeparationRadius) do
		if not enemy.dead and not enemy.isBoss and (enemy.position - center).Magnitude <= radius + enemy.radius then
			table.insert(blastTargets, enemy)
		end
	end
	for _, enemy in blastTargets do
		damageEnemy(enemy, amount)
	end
	table.clear(blastTargets)
end

Projectiles.init(function(player: Player, amount: number)
	hurtPlayer(player, amount, nil, true)
end)
Hazards.init({
	hurtPlayer = function(player: Player, amount: number)
		hurtPlayer(player, amount, nil, amount >= 10)
	end,
	damageEnemiesInRadius = damageEnemiesInRadius,
})

-- Ce que rapporte un objet ramassé (l'aimant est géré par Pickups : il attire les gemmes)
Pickups.setHandler(function(player: Player, kind: string, value: number)
	if kind == "gem" then
		Progression.addGemXp(player, value)
	elseif kind == "coin" then
		Run.addCoins(player, value)
	elseif kind == "heal" then
		Progression.heal(player, value)
		Meta.note(player, "heals", 1)
	elseif kind == "chest" then
		Progression.queueChest(player)
		Meta.note(player, "chests", 1)
	end
end)

local function ignite(enemy: Enemy, now: number, dps: number, duration: number, owner: Player?)
	-- La brûlure la plus forte et la plus longue l'emporte
	enemy.burnUntil = math.max(enemy.burnUntil, now + duration)
	enemy.burnDps = math.max(enemy.burnDps, dps)
	enemy.burnOwner = owner
	table.insert(ignites, enemy.id)
	table.insert(ignites, math.round((enemy.burnUntil - now) * 10))
end

---------------------------------------------------------------------------
-- Vagues : apparitions (fight), survivants à tuer (clear), pause (break)
---------------------------------------------------------------------------

local hordeCfg = runCfg.Horde
local rushCfg = runCfg.Rush
local hordeDone = false
local spawnClock = 0
-- Slimes de la vague (Config.Run.Waves[].Count × densité) et combien sont déjà apparus
local waveQuota = 0
local waveSpawned = 0
local waveTotal = 0 -- plus grand nombre de slimes restants vu pendant la vague (jauge)

-- Slimes encore à tuer dans la vague : ceux à venir + ceux en vie (hordes, petits compris)
local function publishRemaining()
	local remaining = (waveQuota - waveSpawned) + #enemies + #pendingSpawns
	if remaining > waveTotal then
		waveTotal = remaining
		workspace:SetAttribute("RunWaveTotal", waveTotal)
	end
	Run.setRemaining(remaining)
end

-- Joueurs en vie qui ramassent tout en début de pause
local function collectorsForBreak(): { Pickups.Collector }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local stats = Progression.getStats(player)
		if root and stats and Progression.isAlive(player) then
			table.insert(list, { player = player, position = flat(root.Position), radius = stats.PickupRadius })
		end
	end
	return list
end

-- Un cercle de slimes se referme sur le joueur
local function spawnHorde(root: BasePart)
	local center = flat(root.Position)
	local count = math.floor((hordeCfg.Count + hordeCfg.CountPerWave * (Run.getWave() - 1)) * density())
	local weights = Events.spawnWeights(currentWave().Weights)
	local offset = math.random() * 2 * math.pi
	for i = 1, count do
		local angle = offset + (i / count) * 2 * math.pi
		local position = center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * hordeCfg.Radius
		spawnEnemy(pickVariantIndex(weights), clampToArena(position, 4))
	end
	Run.announce("Une horde arrive !", "horde")
end

local function spawnBoss(name: string, root: BasePart)
	local index = variantIndexByName[name]
	if not index then
		return
	end
	local variant = enemyCfg.Variants[index]
	spawnEnemy(index, spawnPositionAround(root.Position, 50, 60), 0)
	Run.announce(variant.Title .. " approche !", name)
end

-- Boss de la vague : celui de Config.Run.Waves, puis en Sans fin un boss toutes les
-- BossEvery vagues et un Roi toutes les KingEvery
local function waveBoss(wave: number): string?
	if wave <= runCfg.WaveCount then
		return runCfg.Waves[math.min(wave, #runCfg.Waves)].Boss
	end
	if wave % endlessCfg.KingEvery == 0 then
		return "king"
	elseif wave % endlessCfg.BossEvery == 0 then
		return "boss"
	end
	return nil
end

local function startWave(wave: number, roots: { BasePart })
	Run.setPhase("fight", wave, 0)
	hordeDone = false
	spawnClock = 0
	local cfg = currentWave()
	waveQuota = math.max(1, math.floor(cfg.Count * density()))
	waveSpawned = 0
	waveTotal = 0
	local title = if wave <= runCfg.WaveCount
		then string.format("Vague %d/%d : %s", wave, runCfg.WaveCount, cfg.Name)
		else string.format("Vague %d", wave)
	Run.announce(title, "wave")
	local root = roots[math.random(#roots)]
	local boss = waveBoss(wave)
	if boss then
		spawnBoss(boss, root)
	end
	local event = if wave <= runCfg.WaveCount then cfg.Event else (if wave % 3 == 0 then "random" else nil)
	if event then
		-- L'annonce de l'événement passe juste après celle de la vague
		task.delay(1.6, function()
			if Run.isPlaying() and Run.getWave() == wave and Run.getPhase() == "fight" then
				Events.start(event, getPlayerRoots())
			end
		end)
	end
end

-- Fin des apparitions : les survivants foncent sur le joueur
local function startClear()
	Events.endWave()
	Run.setPhase("clear", Run.getWave(), 0)
	publishRemaining()
	if #enemies > 0 then
		Run.announce("Plus de renforts ! Élimine les survivants", "clear")
	end
end

-- Tous les slimes sont morts : pause, gemmes ramassées (les cartes s'ouvrent dès le
-- passage de niveau, en combat comme en pause)
local function startBreak()
	local wave = Run.getWave()
	Run.setPhase("break", wave, runCfg.BreakDuration)
	Pickups.collectAll(collectorsForBreak())
	Run.announce(string.format("Vague %d terminée !", wave), "break")
end

local function updateDirector(roots: { BasePart })
	if #roots == 0 then
		return
	end
	-- Test (Studio) : saut direct au début d'une vague
	local debugWave = Run.takeDebugWave()
	if debugWave then
		startWave(debugWave, roots)
		return
	end
	local wave, phase, elapsed = Run.getWave(), Run.getPhase(), Run.phaseElapsed()
	if phase == "fight" then
		local cfg = currentWave()
		if cfg.Horde and not hordeDone and waveSpawned >= waveQuota * hordeCfg.HordeAt then
			hordeDone = true
			spawnHorde(roots[math.random(#roots)])
		end
		publishRemaining()
		if waveSpawned >= waveQuota then
			startClear()
		end
	elseif phase == "clear" then
		publishRemaining()
		if #enemies == 0 and #pendingSpawns == 0 then
			startBreak()
		end
	elseif phase == "break" then
		if wave == 0 or elapsed >= runCfg.BreakDuration or (Run.takeReady() and not Progression.isPaused()) then
			startWave(wave + 1, roots)
		end
	end
end

---------------------------------------------------------------------------
-- Attaques des boss (Config.Enemy.BossAttacks) : une toutes les Interval s
---------------------------------------------------------------------------

local function bossAttack(boss: Enemy, now: number, targetPos: Vector3, distance: number)
	local variant = enemyCfg.Variants[boss.variantIndex]
	local pattern = bossAttackCfg.Patterns[variant.Name] or { "charge" }
	local interval = (if boss.enraged then bossAttackCfg.EnragedInterval else bossAttackCfg.Interval) * RunMods.get("BossTempo")
	boss.nextBossAttack = now + interval

	-- Attaques possibles d'ici (la charge demande que le joueur soit à portée, pas au contact)
	local options = {}
	for _, name in pattern do
		if name ~= "charge" or (distance <= chargeCfg.Range and distance > boss.reach) then
			table.insert(options, name)
		end
	end
	if #options == 0 then
		return
	end
	local attack = options[math.random(#options)]
	local damageMult = Run.damageMult()
	if attack == "charge" then
		boss.chargeUntil = now + chargeCfg.Duration
	elseif attack == "slam" then
		-- Cercle annoncé autour du boss, qui reste planté pendant l'annonce
		local slam = bossAttackCfg.Slam
		boss.stunUntil = now + slam.Telegraph
		Hazards.spawn("blast", boss.position, boss.radius + slam.Radius - 7, {
			telegraph = slam.Telegraph,
			damage = slam.Damage * damageMult,
		})
	elseif attack == "ring" then
		local ring = bossAttackCfg.Ring
		local offset = math.random() * 2 * math.pi
		for k = 1, ring.Count do
			local angle = offset + (k / ring.Count) * 2 * math.pi
			local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
			Projectiles.spawn(boss.position + dir * boss.radius, dir * ring.Speed, ring.Radius, ring.Damage * damageMult, ring.Life)
		end
	elseif attack == "summon" then
		local summon = bossAttackCfg.Summon
		for k = 1, summon.Count do
			local angle = (k / summon.Count) * 2 * math.pi
			table.insert(pendingSpawns, {
				name = summon.Variant,
				position = boss.position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * (boss.radius + summon.Radius * 0.5),
			})
		end
	elseif attack == "puddles" then
		local puddles = bossAttackCfg.Puddles
		for k = 1, puddles.Count do
			local spread = if k == 1 then 0 else puddles.Spread
			local angle = math.random() * 2 * math.pi
			local position = clampToArena(targetPos + Vector3.new(math.cos(angle), 0, math.sin(angle)) * spread * math.random(), 3)
			Hazards.spawn("pool", position, puddles.Radius, {
				telegraph = puddles.Telegraph,
				duration = puddles.Duration,
				dps = puddles.Dps * damageMult,
			})
		end
	end
end

-- Boss sous EnrageAt de sa vie : plus rapide, attaques plus fréquentes
local function checkEnrage(boss: Enemy)
	if not boss.enraged and boss.health < boss.maxHealth * bossAttackCfg.EnrageAt then
		boss.enraged = true
		boss.speed *= bossAttackCfg.EnrageSpeed
		local variant = enemyCfg.Variants[boss.variantIndex]
		Run.announce((variant.Title or variant.Name) .. " enrage !", "boss")
	end
end

Events.init({
	spawnHunt = function(position: Vector3, healthMult: number, speed: number)
		local enemy = spawnEnemy(variantIndexByName.gold, position, 0)
		enemy.health *= healthMult
		enemy.maxHealth = enemy.health
		enemy.speed = speed
		enemy.flee = true
		return enemy
	end,
	despawn = despawnEnemy,
	spawnPositionAround = spawnPositionAround,
})

-- Temps cumulés par étape (banc d'essai), remis à zéro chaque seconde
local sectionTime = { grid = 0, move = 0, hits = 0, broadcast = 0 }

---------------------------------------------------------------------------
-- Boules de feu
---------------------------------------------------------------------------

local ballPositions: { Vector3 } = {}

local function updateFireballHits(now: number, serverTime: number)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local stats = Progression.getStats(player)
		if not root or not stats or not Progression.isAlive(player) then
			continue
		end

		local positions = FireballOrbit.getPositions(
			root.Position,
			serverTime,
			math.floor(stats.FireballCount),
			stats.OrbitRadius,
			stats.OrbitSpeed,
			ballPositions
		)
		local hitRadius = stats.FireballSize * fireCfg.HitRadiusPerSize
		local damage = stats.FireballDamage * stats.DamageMult
		local burns = stats.FireballBurn >= 1
		local queryRadius = hitRadius + maxHalfHeight * 1.5 + enemyCfg.SeparationRadius
		for i, ballPos in positions do
			local key = player.UserId .. ":" .. i
			-- La grille date du début du tick : marge de recherche, puis distance exacte
			for _, enemy in queryTargets(ballPos, queryRadius) do
				if enemy.dead then
					continue
				end
				if enemy.isBoss then
					-- Boss : distance horizontale au bord du corps
					if (flat(ballPos) - enemy.position).Magnitude > hitRadius + enemy.radius * 0.85 then
						continue
					end
				else
					local halfHeight = enemy.radius * 0.8
					local center = enemy.position + Vector3.new(0, halfHeight, 0)
					if (center - ballPos).Magnitude > hitRadius + halfHeight * 0.5 then
						continue
					end
				end
				local last = enemy.fireballHitAt[key]
				if last and now - last < fireCfg.HitCooldown then
					continue
				end
				enemy.fireballHitAt[key] = now
				damageEnemy(enemy, damage)
				if burns and not enemy.dead then
					ignite(enemy, now, damage * BURN_FROM_FIREBALL.DpsRatio, BURN_FROM_FIREBALL.Duration, player)
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Sort Météorite : le client demande un point, le serveur valide puis frappe la zone
---------------------------------------------------------------------------

local meteorCfg = Config.Meteor
local castMeteorRemote = ReplicatedStorage.Remotes.CastMeteor :: RemoteEvent
local meteorFxRemote = ReplicatedStorage.Remotes.MeteorFx :: RemoteEvent

type Meteor = { player: Player, position: Vector3, impactAt: number, damage: number, radius: number }
local meteors: { Meteor } = {}

-- Peut lancer un sort : en vie, partie en cours, pas en pause
local function canCast(player: Player): boolean
	return Run.isPlaying() and Progression.isAlive(player) and not Progression.isPaused()
end

---------------------------------------------------------------------------
-- Kits du Chevalier et du Rôdeur (KnightKit.luau, RangerKit.luau)
---------------------------------------------------------------------------

local function getRoot(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Déplace un ennemi (recul, attraction) sans sortir de l'arène ni entrer dans un arbre
local function pushEnemy(enemy: Enemy, offset: Vector3)
	local moved = clampToArena(enemy.position + flat(offset), 1.5 + (enemy.radius - BASE_RADIUS))
	enemy.position = TreeObstacles.pushOut(moved, enemy.radius * TREE_BODY)
end

local kitContext = {
	queryTargets = queryTargets,
	damageEnemy = damageEnemy,
	pushEnemy = pushEnemy,
	flat = flat,
	clampToArena = clampToArena,
	canCast = canCast,
	getRoot = getRoot,
	-- Marge des requêtes : la grille date du début du tick
	margin = maxHalfHeight * 1.5 + enemyCfg.SeparationRadius,
	fx = function(kind: string, ...)
		kitFxRemote:FireAllClients(kind, ...)
	end,
}
KnightKit.init(kitContext)
RangerKit.init(kitContext)

-- Esquive commune (Config.Dodge) : recharge validée ici, invulnérabilité courte ; le client
-- du joueur fait le déplacement à la réception de l'effet « dodge »
local dodgeCfg = Config.Dodge
local function castDodge(player: Player, vector: Vector3?)
	local root = getRoot(player)
	if not vector or not root or not canCast(player) then
		return
	end
	local dir = flat(vector)
	if dir.Magnitude < 1e-3 or dir.Magnitude ~= dir.Magnitude then
		return
	end
	local serverNow = workspace:GetServerTimeNow()
	local readyAt = player:GetAttribute("DodgeReadyAt")
	if type(readyAt) == "number" and serverNow < readyAt - 0.1 then
		return
	end
	player:SetAttribute("DodgeReadyAt", serverNow + dodgeCfg.Cooldown)
	Progression.setInvulnerable(player, dodgeCfg.Invulnerable)
	kitFxRemote:FireAllClients("dodge", player.UserId, flat(root.Position), dir.Unit, dodgeCfg.Distance, dodgeCfg.Duration)
end

-- Sorts des kits : (nom, vecteur) ; chaque kit valide ce qui le concerne
kitCastRemote.OnServerEvent:Connect(function(player: Player, spell: unknown, vector: unknown)
	if type(spell) ~= "string" then
		return
	end
	local v = if typeof(vector) == "Vector3" then vector :: Vector3 else nil
	if spell == "dodge" then
		castDodge(player, v)
		return
	end
	Trace.mark(player.Name .. " lance " .. spell)
	if not KnightKit.cast(player, spell, v) then
		RangerKit.cast(player, spell, v)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	KnightKit.removePlayer(player)
	RangerKit.removePlayer(player)
end)

local function queueMeteor(player: Player, position: Vector3, stats, fallTime: number)
	table.insert(meteors, {
		player = player,
		position = clampToArena(position, 1),
		impactAt = os.clock() + fallTime,
		damage = stats.MeteorDamage * stats.DamageMult,
		radius = stats.MeteorRadius,
	})
	meteorFxRemote:FireAllClients(position, stats.MeteorRadius, fallTime)
end

castMeteorRemote.OnServerEvent:Connect(function(player: Player, target: unknown)
	Trace.mark(player.Name .. " lance une météorite")
	local stats = Progression.getStats(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if typeof(target) ~= "Vector3" or not stats or not root or stats.MeteorUnlocked < 1 or not canCast(player) then
		return
	end
	-- Recharge vérifiée côté serveur (horloge serveur, partagée avec le client pour l'affichage)
	local serverNow = workspace:GetServerTimeNow()
	local readyAt = player:GetAttribute("MeteorReadyAt")
	if type(readyAt) == "number" and serverNow < readyAt - 0.1 then
		return
	end
	-- Point ramené au sol et dans la portée autorisée
	local origin = flat(root.Position)
	local offset = flat(target :: Vector3) - origin
	if offset.Magnitude ~= offset.Magnitude then
		return -- NaN
	end
	if offset.Magnitude > meteorCfg.CastRange then
		offset = offset.Unit * meteorCfg.CastRange
	end
	local position = origin + offset

	player:SetAttribute("MeteorReadyAt", serverNow + stats.MeteorCooldown)
	queueMeteor(player, position, stats, meteorCfg.FallTime)
	-- Évolution Pluie de météores : d'autres tombent autour, l'une après l'autre
	local extra = math.floor(stats.MeteorExtra)
	local angle0 = math.random() * 2 * math.pi
	for k = 1, extra do
		local angle = angle0 + (k / extra) * 2 * math.pi
		local distance = stats.MeteorRadius * (1.2 + math.random() * 0.6)
		local around = position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance
		queueMeteor(player, around, stats, meteorCfg.FallTime + 0.18 * k)
	end
end)

local function updateMeteors(now: number)
	for i = #meteors, 1, -1 do
		local meteor = meteors[i]
		if now < meteor.impactAt then
			continue
		end
		meteors[i] = meteors[#meteors]
		meteors[#meteors] = nil
		-- Tout ennemi dont le bord est dans la zone est touché (marge : grille du début de tick)
		local radius = meteor.radius
		for _, enemy in queryTargets(meteor.position, radius + maxHalfHeight * 1.5 + enemyCfg.SeparationRadius) do
			if enemy.dead then
				continue
			end
			if (enemy.position - meteor.position).Magnitude <= radius + enemy.radius then
				damageEnemy(enemy, meteor.damage)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Sort Phénix : vole en ligne droite, enflamme chaque ennemi qu'il traverse
---------------------------------------------------------------------------

local phoenixCfg = Config.Phoenix
local castPhoenixRemote = ReplicatedStorage.Remotes.CastPhoenix :: RemoteEvent
local phoenixFxRemote = ReplicatedStorage.Remotes.PhoenixFx :: RemoteEvent

type Phoenix = {
	player: Player,
	origin: Vector3, -- au sol
	direction: Vector3, -- horizontale, unitaire
	start: number,
	traveled: number, -- distance déjà balayée
	halfWidth: number,
	damage: number,
	burnDps: number,
	burnDuration: number,
	hit: { [number]: boolean }, -- ids déjà enflammés par ce phénix
}
local phoenixes: { Phoenix } = {}

castPhoenixRemote.OnServerEvent:Connect(function(player: Player, direction: unknown)
	Trace.mark(player.Name .. " lance le phénix")
	local stats = Progression.getStats(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if typeof(direction) ~= "Vector3" or not stats or not root or stats.PhoenixUnlocked < 1 or not canCast(player) then
		return
	end
	local serverNow = workspace:GetServerTimeNow()
	local readyAt = player:GetAttribute("PhoenixReadyAt")
	if type(readyAt) == "number" and serverNow < readyAt - 0.1 then
		return
	end
	local dir = flat(direction :: Vector3)
	if dir.Magnitude < 1e-3 or dir.Magnitude ~= dir.Magnitude then
		return -- nulle ou NaN
	end
	dir = dir.Unit

	player:SetAttribute("PhoenixReadyAt", serverNow + stats.PhoenixCooldown)
	local origin = flat(root.Position)
	-- Évolution Phénix éternel : plusieurs phénix en éventail
	local count = math.max(1, math.floor(stats.PhoenixCount))
	for k = 1, count do
		local angle = (k - (count + 1) / 2) * PHOENIX_SPREAD
		local d = CFrame.Angles(0, angle, 0):VectorToWorldSpace(dir)
		table.insert(phoenixes, {
			player = player,
			origin = origin,
			direction = d,
			start = os.clock(),
			traveled = 0,
			halfWidth = stats.PhoenixWidth / 2,
			damage = stats.PhoenixDamage * stats.DamageMult,
			burnDps = stats.PhoenixBurnDps * stats.DamageMult,
			burnDuration = stats.PhoenixBurnDuration,
			hit = {},
		})
		phoenixFxRemote:FireAllClients(player.UserId, origin, d, stats.PhoenixWidth)
	end
end)

local function updatePhoenixes(now: number)
	for i = #phoenixes, 1, -1 do
		local phoenix = phoenixes[i]
		local from = phoenix.traveled
		local to = math.min((now - phoenix.start) * phoenixCfg.Speed, phoenixCfg.Range)
		phoenix.traveled = to

		-- Segment balayé pendant ce tick : requête autour de son milieu
		local dir = phoenix.direction
		local mid = phoenix.origin + dir * ((from + to) / 2)
		local margin = maxHalfHeight * 1.5 + enemyCfg.SeparationRadius
		local attacker = if phoenix.player.Parent then phoenix.player else nil
		for _, enemy in queryTargets(mid, (to - from) / 2 + phoenix.halfWidth + margin) do
			if enemy.dead or phoenix.hit[enemy.id] then
				continue
			end
			local offset = enemy.position - phoenix.origin
			local along = offset:Dot(dir)
			local enemyRadius = enemy.radius
			-- Le corps de l'ennemi touche le couloir déjà parcouru
			if along < -enemyRadius or along > to + enemyRadius then
				continue
			end
			if (offset - dir * along).Magnitude > phoenix.halfWidth + enemyRadius then
				continue
			end
			phoenix.hit[enemy.id] = true
			damageEnemy(enemy, phoenix.damage)
			if not enemy.dead then
				ignite(enemy, now, phoenix.burnDps, phoenix.burnDuration, attacker)
			end
		end

		if to >= phoenixCfg.Range then
			phoenixes[i] = phoenixes[#phoenixes]
			phoenixes[#phoenixes] = nil
		end
	end
end

-- Brûlure : dégâts continus, sans flash (le client montre les flammes)
local function updateBurns(dt: number, now: number)
	for i = #enemies, 1, -1 do
		local enemy = enemies[i]
		if enemy.burnUntil > 0 then
			if now >= enemy.burnUntil then
				enemy.burnUntil = 0
				enemy.burnDps = 0
				enemy.burnOwner = nil
			else
				damageEnemy(enemy, enemy.burnDps * dt, true, enemy.burnOwner)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Tick de simulation
---------------------------------------------------------------------------

local collectors: { Pickups.Collector } = {}

local TOXIC_AFFIX = 0
for index, affix in eliteCfg.Affixes do
	if affix.Id == "toxic" then
		TOXIC_AFFIX = index
	end
end

local playerTargets: { [Player]: Vector3 } = {} -- joueurs en vie -> position au sol (projectiles, zones)

-- Comportement de déplacement d'un ennemi qui a une cible : renvoie le déplacement voulu
-- (avant séparation). Gère aussi les tirs (Cracheur), l'amorçage (Kamikaze) et les attaques
-- des boss.
local function steer(enemy: Enemy, now: number, dt: number, targetPos: Vector3, toTarget: Vector3, distance: number): Vector3
	local behavior = enemy.behavior

	-- Chasse : le slime doré s'enfuit (en tournant, pour ne pas se coller au bord)
	if enemy.flee then
		local away = if distance > 0.01 then -toTarget / distance else Vector3.xAxis
		local side = if enemy.id % 2 == 0 then 1 else -1
		local tangent = Vector3.new(-away.Z, 0, away.X) * side
		local edge = enemy.position.Magnitude / arenaRadius
		local dir = (away + tangent * (0.35 + edge * 1.5)).Unit
		enemy.facing = dir
		return dir * enemy.speed * dt
	end

	-- Survivants (plus d'apparitions) : tout le monde fonce, même les Cracheurs
	local rushing = Run.getPhase() == "clear"

	if behavior == "ranged" then
		local cfg = behaviorCfg.ranged
		if distance <= cfg.Range + 4 and now >= enemy.nextShot then
			enemy.nextShot = now + cfg.Cooldown * (0.85 + math.random() * 0.3)
			local damage = cfg.ProjectileDamage * Run.damageMult() * (if enemy.affix > 0 then eliteCfg.DamageMult else 1)
			Projectiles.spawn(enemy.position + enemy.facing * enemy.radius, enemy.facing * cfg.ProjectileSpeed, cfg.ProjectileRadius, damage, cfg.ProjectileLife)
		end
		if rushing then
			return enemy.facing * math.min(enemy.speed * rushCfg.SpeedMult * dt, math.max(distance - enemy.reach * 0.8, 0))
		end
		if distance > cfg.Range then
			return enemy.facing * math.min(enemy.speed * dt, distance - cfg.Range)
		elseif distance < cfg.MinRange then
			return -enemy.facing * enemy.speed * 0.8 * dt
		end
		-- À bonne distance : tourne lentement autour du joueur
		local side = if enemy.id % 2 == 0 then 1 else -1
		return Vector3.new(-enemy.facing.Z, 0, enemy.facing.X) * side * enemy.speed * 0.3 * dt
	end

	if behavior == "bomb" then
		if enemy.fuseHazard then
			return Vector3.zero -- gonfle sur place
		end
		local cfg = behaviorCfg.bomb
		if distance <= cfg.TriggerRange then
			local id = enemy.id
			enemy.fuseHazard = Hazards.spawn("blast", enemy.position, cfg.Radius, {
				telegraph = cfg.Fuse,
				damage = cfg.Damage * Run.damageMult() * (if enemy.affix > 0 then eliteCfg.DamageMult else 1),
				enemyDamage = cfg.EnemyDamage,
				onExplode = function()
					-- Le Kamikaze disparaît dans son explosion (s'il n'en est pas déjà mort)
					if enemy.id == id and not enemy.dead then
						enemy.fuseHazard = nil
						damageEnemy(enemy, math.huge)
					end
				end,
			})
			return Vector3.zero
		end
	end

	-- Boss : enragé sous la moitié de sa vie, une attaque toutes les quelques secondes
	if enemy.isBoss then
		checkEnrage(enemy)
		if now >= enemy.nextBossAttack then
			bossAttack(enemy, now, targetPos, distance)
		end
	end

	local lunging = now < enemy.lungeUntil
	local speed = if now < enemy.chargeUntil
		then enemy.speed * chargeCfg.SpeedMult
		elseif lunging then enemy.speed * 3
		elseif rushing and not enemy.isBoss then enemy.speed * rushCfg.SpeedMult
		else enemy.speed
	-- Avance jusqu'au contact sans jamais traverser le joueur
	local stopDistance = if lunging then enemy.radius * 1.2 else enemy.reach * 0.8
	return enemy.facing * math.min(speed * dt, math.max(distance - stopDistance, 0))
end

local function simulate(dt: number, now: number)
	local roots = getPlayerRoots()
	local sepRadius = enemyCfg.SeparationRadius
	local retargetInterval = 1 / enemyCfg.TargetRate

	-- Chrono (seulement si quelqu'un joue), régénération
	if #roots > 0 then
		Run.advance(dt)
	end
	Progression.update(dt)

	-- Apparitions différées (morceaux de Diviseur, renforts des boss)
	if #pendingSpawns > 0 then
		local queued = pendingSpawns
		pendingSpawns = {}
		for _, entry in queued do
			local index = variantIndexByName[entry.name]
			if index then
				spawnEnemy(index, clampToArena(entry.position, 2))
			end
		end
	end

	-- Apparitions
	local bench = workspace:GetAttribute(BENCH_ATTRIBUTE)
	if type(bench) == "number" and bench > 0 then
		local spawned = 0
		local weights = currentWave().Weights
		while #roots > 0 and #enemies < bench and spawned < BENCH_SPAWNS_PER_TICK do
			local around = roots[math.random(#roots)].Position
			spawnEnemy(pickVariantIndex(weights), spawnPositionAround(around, enemyCfg.SpawnMinDistance, enemyCfg.SpawnMaxDistance))
			spawned += 1
		end
	else
		updateDirector(roots)
		Events.update(dt, roots)
		-- Apparitions seulement pendant la phase "fight" de la vague
		if Run.getPhase() == "fight" then
			local wave = currentWave()
			local d = density()
			local interval = wave.Interval / (d * Events.spawnMult())
			local maxAlive = math.floor(wave.MaxAlive * d * Events.maxAliveMult())
			local weights = Events.spawnWeights(wave.Weights)
			spawnClock += dt
			-- Intervalle plus court qu'un tick : plusieurs apparitions dans le même tick
			while spawnClock >= interval do
				spawnClock -= interval
				if #roots > 0 and #enemies - #bosses < maxAlive and waveSpawned < waveQuota then
					waveSpawned += 1
					local around = roots[math.random(#roots)].Position
					spawnEnemy(pickVariantIndex(weights), spawnPositionAround(around, enemyCfg.SpawnMinDistance, enemyCfg.SpawnMaxDistance))
				end
			end
		end
	end

	-- Grille spatiale des positions de début de tick (sans les boss)
	local tGrid = os.clock()
	grid:clear()
	for _, enemy in enemies do
		if not enemy.isBoss then
			grid:insert(enemy, enemy.position)
		end
	end

	-- Positions des cibles lues une seule fois par tick (les appels à l'API Roblox coûtent cher)
	table.clear(rootPositions)
	table.clear(playerTargets)
	for _, root in roots do
		local position = flat(root.Position)
		rootPositions[root] = position
		local player = Players:GetPlayerFromCharacter(root.Parent)
		if player then
			playerTargets[player] = position
		end
	end

	-- Déplacements et attaques
	local tMove = os.clock()
	sectionTime.grid += tMove - tGrid
	for _, enemy in enemies do
		if now >= enemy.nextRetarget or (enemy.target and not rootPositions[enemy.target]) then
			-- Décalage aléatoire : les réévaluations se répartissent sur les ticks
			enemy.nextRetarget = now + retargetInterval * (0.75 + math.random() * 0.5)
			enemy.target = nearestRoot(enemy.position, roots)
		end

		-- Élites : régénération (pas pendant la chasse aux survivants), traînée toxique
		if enemy.regen > 0 and enemy.health < enemy.maxHealth and Run.getPhase() ~= "clear" then
			enemy.health = math.min(enemy.maxHealth, enemy.health + enemy.regen * dt)
		end
		if enemy.affix == TOXIC_AFFIX and now >= enemy.nextTrail then
			local toxic = eliteCfg.Affixes[TOXIC_AFFIX]
			enemy.nextTrail = now + toxic.TrailInterval
			Hazards.spawn("pool", enemy.position, toxic.TrailRadius, { duration = toxic.TrailDuration, dps = toxic.TrailDps * Run.damageMult() })
		end

		local move = Vector3.zero
		local target = enemy.target
		local targetPos = target and rootPositions[target]
		local stunned = now < enemy.stunUntil
		if target and targetPos and not stunned then
			local toTarget = targetPos - enemy.position
			local distance = toTarget.Magnitude
			if distance > 0.01 then
				enemy.facing = toTarget.Unit
			end

			move = steer(enemy, now, dt, targetPos, toTarget, distance)

			if enemy.damage > 0 and not enemy.flee and distance <= enemy.reach and now >= enemy.nextAttack then
				enemy.nextAttack = now + enemyCfg.AttackCooldown
				enemy.lungeUntil = now + 0.2
				local player = Players:GetPlayerFromCharacter(target.Parent)
				if player and hurtPlayer(player, enemy.damage, enemy, true) then
					table.insert(attacks, enemy.id)
					table.insert(attacks, player.UserId)
				end
			end
		end

		-- Séparation légère : seulement avec les voisins trouvés dans la grille
		if not enemy.isBoss then
			for _, other in grid:query(enemy.position, sepRadius, nearby) do
				if other ~= enemy then
					local offset = enemy.position - other.position
					local d = offset.Magnitude
					if d > 0.001 and d < sepRadius then
						move += offset.Unit * (sepRadius - d) * 0.5
					end
				end
			end
		end

		local moved = clampToArena(enemy.position + move, 1.5 + (enemy.radius - BASE_RADIUS))
		-- Arbres : glisse le long du tronc ; de face, contourne d'un côté fixé par l'id
		enemy.position = TreeObstacles.resolve(moved, enemy.position, enemy.radius * TREE_BODY, if enemy.id % 2 == 0 then 1 else -1)
	end

	-- Les boss écartent les slimes qu'ils recouvrent
	for _, boss in bosses do
		local pushRadius = boss.radius + BASE_RADIUS * 0.6
		for _, other in grid:query(boss.position, pushRadius, nearby) do
			local offset = other.position - boss.position
			local d = offset.Magnitude
			if d < pushRadius then
				local dir = if d > 0.001 then offset / d else Vector3.xAxis
				other.position = TreeObstacles.pushOut(clampToArena(boss.position + dir * pushRadius, 1.5), other.radius * TREE_BODY)
			end
		end
	end

	local tHits = os.clock()
	sectionTime.move += tHits - tMove

	updateFireballHits(now, workspace:GetServerTimeNow())
	updateMeteors(now)
	updatePhoenixes(now)
	updateBurns(dt, now)
	local players = Players:GetPlayers()
	KnightKit.update(dt, now, players)
	RangerKit.update(dt, now, players)
	Projectiles.update(dt, now, playerTargets)
	Hazards.update(now, playerTargets)

	-- Résurrection : les slimes autour sont soufflés (pas les boss)
	for _, blastAt in pendingBlasts do
		damageEnemiesInRadius(blastAt, Config.Player.ReviveBlastRadius, math.huge)
	end
	table.clear(pendingBlasts)
	sectionTime.hits += os.clock() - tHits

	-- Ramassage des objets au sol
	table.clear(collectors)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local stats = Progression.getStats(player)
		if root and stats and Progression.isAlive(player) then
			table.insert(collectors, { player = player, position = flat(root.Position), radius = stats.PickupRadius })
		end
	end
	Pickups.update(collectors, Run.getTime())
end

---------------------------------------------------------------------------
-- Envoi aux clients
---------------------------------------------------------------------------

local tickCount = 0
local shownBoss: Enemy? = nil
local shownBossHealth = -1

-- Barre de vie du boss : attributs du workspace (BossName, BossHealth, BossMaxHealth)
local function publishBoss()
	local boss = bosses[1]
	if boss ~= shownBoss then
		shownBoss = boss
		shownBossHealth = -1
		if boss then
			local variant = enemyCfg.Variants[boss.variantIndex]
			workspace:SetAttribute("BossName", variant.Title or variant.Name)
			workspace:SetAttribute("BossMaxHealth", math.ceil(boss.maxHealth))
		else
			workspace:SetAttribute("BossName", nil)
			workspace:SetAttribute("BossMaxHealth", nil)
			workspace:SetAttribute("BossHealth", nil)
		end
	end
	if boss then
		local health = math.max(0, math.ceil(boss.health))
		if health ~= shownBossHealth then
			shownBossHealth = health
			workspace:SetAttribute("BossHealth", health)
		end
	end
end

local function broadcast()
	local state = EnemyProtocol.encode(#enemies, function(i)
		local e = enemies[i]
		-- Variante sur 5 bits, pouvoir d'élite sur les 3 bits du haut (EnemyProtocol)
		return e.id, e.position.X, e.position.Z, EnemyProtocol.yawFromDirection(e.facing), EnemyProtocol.packVariant(e.variantIndex, e.affix)
	end)

	-- Le numéro de tick sert d'horloge au client pour interpoler régulièrement
	tickCount += 1

	-- Chiffres de dégâts : au plus MaxPerTick ennemis par tick, les plus gros montants d'abord
	table.clear(damageIds)
	table.clear(damages)
	for id in damageById do
		table.insert(damageIds, id)
	end
	if #damageIds > damageNumbersCfg.MaxPerTick then
		table.sort(damageIds, function(a, b)
			return damageById[a] > damageById[b]
		end)
	end
	for i = 1, math.min(#damageIds, damageNumbersCfg.MaxPerTick) do
		local id = damageIds[i]
		table.insert(damages, id)
		table.insert(damages, math.max(1, math.round(damageById[id])))
	end
	table.clear(damageById)

	stateRemote:FireAllClients(tickCount, state, hitIds, deathIds, attacks, ignites, damages)

	table.clear(hitIds)
	table.clear(deathIds)
	table.clear(attacks)
	table.clear(ignites)

	Pickups.flush()
	Projectiles.flush()
	Hazards.flush()
	Run.flush()
	publishBoss()
end

-- Nouvelle partie : plus d'ennemis, de sorts en vol ni d'objets au sol
Run.onReset(function()
	for _, enemy in enemies do
		enemy.dead = true
		enemy.target = nil
		enemy.burnOwner = nil
		table.insert(pool, enemy)
	end
	table.clear(enemies)
	table.clear(bosses)
	table.clear(wardens)
	table.clear(pendingSpawns)
	table.clear(pendingBlasts)
	Projectiles.reset()
	Hazards.reset()
	Events.reset()
	table.clear(meteors)
	table.clear(phoenixes)
	table.clear(hitIds)
	table.clear(damageById)
	table.clear(attacks)
	table.clear(ignites)
	KnightKit.reset()
	RangerKit.reset()
	spawnClock = 0
	hordeDone = false
	waveQuota, waveSpawned, waveTotal = 0, 0, 0
	Pickups.reset()
end)

-- Boucle à pas fixe : SimRate ticks par seconde quelle que soit la fréquence d'images
local step = 1 / enemyCfg.SimRate
local accumulator = 0

-- Mesures (banc d'essai)
local measureTime, measureTicks, measureStart = 0, 0, os.clock()

RunService.Heartbeat:Connect(function(dt)
	accumulator = math.min(accumulator + dt, step * 4) -- pas de rattrapage infini en cas de lag
	while accumulator >= step do
		accumulator -= step
		local t0 = os.clock()
		-- Pause pendant le choix d'un bonus / un coffre, arrêt en fin de partie :
		-- l'état continue d'être envoyé, mais rien ne bouge
		if Run.isPlaying() and not Progression.isPaused() then
			local doneSim = Trace.section("EnemySim (" .. #enemies .. " ennemis)", true)
			simulate(step, t0)
			doneSim()
		end
		local doneBroadcast = Trace.section("EnemyBroadcast", true)
		local tBroadcast = os.clock()
		broadcast()
		sectionTime.broadcast += os.clock() - tBroadcast
		doneBroadcast()
		measureTime += os.clock() - t0
		measureTicks += 1
	end

	if os.clock() - measureStart >= 1 then
		if workspace:GetAttribute(BENCH_ATTRIBUTE) then
			workspace:SetAttribute("EnemySimMs", math.round(measureTime / math.max(measureTicks, 1) * 1e5) / 100)
			workspace:SetAttribute("EnemySimCount", #enemies)
			local ticks = math.max(measureTicks, 1)
			workspace:SetAttribute(
				"EnemySimDetail",
				string.format(
					"grid %.2f | move %.2f | hits %.2f | send %.2f ms",
					sectionTime.grid / ticks * 1000,
					sectionTime.move / ticks * 1000,
					sectionTime.hits / ticks * 1000,
					sectionTime.broadcast / ticks * 1000
				)
			)
		end
		for k in sectionTime do
			sectionTime[k] = 0
		end
		measureTime, measureTicks, measureStart = 0, 0, os.clock()
	end
end)
