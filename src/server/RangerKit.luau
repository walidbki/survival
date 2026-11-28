-- Kit du Rôdeur, côté serveur (conception : docs/personnages.md).
--
--   * Flèches (arme de base) : tir continu vers l'ennemi le plus proche (même dans son dos ;
--     sans cible, devant lui s'il court), traversent ArrowPierce ennemis. Projectiles simulés ici en tableau
--     (pas de Part) ; le client les dessine (RangerVisuals). Évolution Tempête de flèches.
--   * Pièges (sort automatique) : posés derrière lui en marchant, explosent au contact et
--     immobilisent. Évolution Champ de mines : réarmement + réaction en chaîne.
--   * Marque du chasseur (sort visé, Remotes.KitCast("mark", direction)) : l'ennemi le plus
--     résistant visé subit plus de dégâts, les flèches se courbent vers lui ; à sa mort la
--     marque saute. Évolution Prédateur : élites et boss marqués d'office, tuer une
--     cible marquée recharge la Marque.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Progression = require(script.Parent.Progression)

local cfg = Config.Ranger
local enemyCfg = Config.Enemy
local ID = "ranger"

type State = {
	moveDir: Vector3,
	moving: boolean,
	nextShot: number,
	nextStorm: number,
	trapClock: number,
	traps: { Trap },
}

type Arrow = {
	id: number,
	owner: Player,
	pos: Vector3,
	dir: Vector3,
	traveled: number,
	range: number,
	hitsLeft: number,
	hit: { [number]: boolean },
	damage: number,
	critChance: number,
	critMult: number,
}

type Trap = {
	id: number,
	owner: Player,
	pos: Vector3,
	armedAt: number,
	charges: number,
	chainAt: number?,
}

type Mark = { enemy: any, id: number, owner: Player }

local Ranger = {}

local ctx: any = nil
local states: { [Player]: State } = {}
local arrows: { Arrow } = {}
local marks: { Mark } = {}
local pendingJumps: { { position: Vector3, remaining: number, owner: Player, mult: number } } = {}
local nextArrowId = 0
local nextTrapId = 0

-- Événements envoyés une fois par tick
local spawned: { [Player]: { number } } = {} -- id, x, z, dx, dz, portée (à la suite)
local ended: { number } = {}
local redirected: { number } = {} -- id, x, z, dx, dz

function Ranger.init(context)
	ctx = context
end

local function isRanger(player: Player): boolean
	return Progression.getCharacter(player) == ID and Progression.isAlive(player)
end

local function getState(player: Player): State
	local st = states[player]
	if not st then
		st = {
			moveDir = Vector3.new(0, 0, -1),
			moving = false,
			nextShot = 0,
			nextStorm = 0,
			trapClock = 0,
			traps = {},
		}
		states[player] = st
	end
	return st
end

local function round1(x: number): number
	return math.round(x * 10) / 10
end

---------------------------------------------------------------------------
-- Marque
---------------------------------------------------------------------------

local function markEnemy(owner: Player, enemy, duration: number, mult: number)
	enemy.markUntil = os.clock() + duration
	enemy.markMult = mult
	for _, mark in marks do
		if mark.enemy == enemy and mark.id == enemy.id then
			mark.owner = owner
			ctx.fx("mark", enemy.id, if duration == math.huge then -1 else duration)
			return
		end
	end
	table.insert(marks, { enemy = enemy, id = enemy.id, owner = owner })
	ctx.fx("mark", enemy.id, if duration == math.huge then -1 else duration)
end

local function markMultFor(stats): number
	return 1 + stats.MarkBonus
end

-- Ennemi marqué le plus proche de `position` appartenant à `owner` (flèches à tête chercheuse)
local function homingTarget(owner: Player, position: Vector3, now: number)
	local best, bestDist = nil, cfg.MarkHomingRadius
	for _, mark in marks do
		local enemy = mark.enemy
		if mark.owner == owner and enemy.id == mark.id and not enemy.dead and enemy.markUntil > now then
			local d = (enemy.position - position).Magnitude
			if d < bestDist then
				best, bestDist = enemy, d
			end
		end
	end
	return best
end

---------------------------------------------------------------------------
-- Flèches
---------------------------------------------------------------------------

local function fireArrow(player: Player, stats, origin: Vector3, dir: Vector3)
	nextArrowId = nextArrowId % 65535 + 1
	local critChance = stats.CritChance
	table.insert(arrows, {
		id = nextArrowId,
		owner = player,
		pos = origin,
		dir = dir,
		traveled = 0,
		range = stats.ArrowRange,
		hitsLeft = math.floor(stats.ArrowPierce) + 1,
		hit = {},
		damage = stats.ArrowDamage * stats.DamageMult,
		critChance = critChance,
		critMult = stats.CritMult,
	})
	local list = spawned[player]
	if not list then
		list = {}
		spawned[player] = list
	end
	table.insert(list, nextArrowId)
	table.insert(list, round1(origin.X))
	table.insert(list, round1(origin.Z))
	table.insert(list, math.round(dir.X * 1000) / 1000)
	table.insert(list, math.round(dir.Z * 1000) / 1000)
	table.insert(list, stats.ArrowRange)
end

local function rotate(dir: Vector3, angle: number): Vector3
	return CFrame.Angles(0, angle, 0):VectorToWorldSpace(dir)
end

-- Ennemi le plus proche (tir à l'arrêt)
local function nearestEnemyDir(origin: Vector3, range: number): Vector3?
	local best, bestDist = nil, range
	for _, enemy in ctx.queryTargets(origin, range) do
		if not enemy.dead then
			local d = (enemy.position - origin).Magnitude - enemy.radius
			if d < bestDist then
				best, bestDist = enemy, d
			end
		end
	end
	if best then
		local offset = best.position - origin
		if offset.Magnitude > 0.1 then
			return offset.Unit
		end
	end
	return nil
end

local function updateArrows(dt: number, now: number)
	local step = cfg.ArrowSpeed * dt
	local hitRadius = cfg.ArrowHitRadius
	for i = #arrows, 1, -1 do
		local arrow = arrows[i]
		-- Tête chercheuse vers la cible marquée proche
		local target = homingTarget(arrow.owner, arrow.pos, now)
		if target then
			local wanted = target.position - arrow.pos
			if wanted.Magnitude > 0.5 then
				local w = wanted.Unit
				local angle = math.acos(math.clamp(arrow.dir:Dot(w), -1, 1))
				local maxTurn = cfg.MarkHomingTurn * dt
				if angle > 1e-3 then
					local t = math.min(1, maxTurn / angle)
					local newDir = (arrow.dir:Lerp(w, t))
					if newDir.Magnitude > 1e-3 then
						arrow.dir = newDir.Unit
						-- Le trajet restant repart de ce point
						table.insert(redirected, arrow.id)
						table.insert(redirected, round1(arrow.pos.X))
						table.insert(redirected, round1(arrow.pos.Z))
						table.insert(redirected, math.round(arrow.dir.X * 1000) / 1000)
						table.insert(redirected, math.round(arrow.dir.Z * 1000) / 1000)
					end
				end
			end
		end

		local length = math.min(step, arrow.range - arrow.traveled)
		local from = arrow.pos
		local dir = arrow.dir
		local mid = from + dir * (length / 2)
		-- Candidats triés le long du segment : les premiers touchés consomment la perforation
		local candidates = {}
		for _, enemy in ctx.queryTargets(mid, length / 2 + hitRadius + ctx.margin) do
			if enemy.dead or arrow.hit[enemy.id] then
				continue
			end
			local offset = enemy.position - from
			local along = offset:Dot(dir)
			if along < -enemy.radius or along > length + enemy.radius then
				continue
			end
			if (offset - dir * along).Magnitude <= hitRadius + enemy.radius then
				table.insert(candidates, { enemy = enemy, along = along })
			end
		end
		table.sort(candidates, function(a, b)
			return a.along < b.along
		end)
		local stopAt: number? = nil
		local attacker = if arrow.owner.Parent then arrow.owner else nil
		for _, c in candidates do
			local enemy = c.enemy
			arrow.hit[enemy.id] = true
			local damage = arrow.damage
			if math.random() < arrow.critChance then
				damage *= arrow.critMult
			end
			ctx.damageEnemy(enemy, damage, false, attacker)
			arrow.hitsLeft -= 1
			if arrow.hitsLeft <= 0 then
				stopAt = c.along
				break
			end
		end

		arrow.pos = from + dir * length
		arrow.traveled += length
		if stopAt or arrow.traveled >= arrow.range - 1e-3 then
			table.insert(ended, arrow.id)
			arrows[i] = arrows[#arrows]
			arrows[#arrows] = nil
		end
	end
end

---------------------------------------------------------------------------
-- Pièges
---------------------------------------------------------------------------

local function removeTrap(st: State, trap: Trap)
	local index = table.find(st.traps, trap)
	if index then
		table.remove(st.traps, index)
	end
end

local function explode(player: Player, st: State, stats, trap: Trap, now: number)
	local radius = stats.TrapRadius
	local damage = stats.TrapDamage * stats.DamageMult
	local targets = {}
	for _, enemy in ctx.queryTargets(trap.pos, radius + ctx.margin) do
		if not enemy.dead and (enemy.position - trap.pos).Magnitude <= radius + enemy.radius then
			table.insert(targets, enemy)
		end
	end
	for _, enemy in targets do
		ctx.damageEnemy(enemy, damage, false, player)
		if not enemy.dead then
			local stun = if enemy.isBoss then cfg.TrapStun * 0.3 else cfg.TrapStun
			enemy.stunUntil = math.max(enemy.stunUntil, now + stun)
		end
	end
	trap.charges -= 1
	trap.chainAt = nil
	local rearmed = trap.charges > 0
	ctx.fx("trapBoom", player.UserId, trap.id, trap.pos, radius, rearmed)
	if rearmed then
		trap.armedAt = now + 1
	else
		removeTrap(st, trap)
	end
	-- Champ de mines : les pièges voisins sautent juste après
	if stats.Minefield >= 1 then
		for _, other in st.traps do
			if other ~= trap and not other.chainAt and (other.pos - trap.pos).Magnitude <= radius * 1.5 then
				other.chainAt = now + cfg.ChainDelay
			end
		end
	end
end

local function updateTraps(player: Player, st: State, stats, root: BasePart, dt: number, now: number)
	if stats.TrapUnlocked < 1 then
		return
	end
	-- Pose en marchant
	if st.moving then
		st.trapClock += dt
		if st.trapClock >= stats.TrapInterval then
			st.trapClock = 0
			nextTrapId = nextTrapId % 65535 + 1
			local pos = ctx.clampToArena(ctx.flat(root.Position) - st.moveDir * 2.5, 2)
			local trap: Trap = {
				id = nextTrapId,
				owner = player,
				pos = pos,
				armedAt = now + cfg.TrapArmTime,
				charges = 1 + (if stats.Minefield >= 1 then 1 else 0),
				chainAt = nil,
			}
			table.insert(st.traps, trap)
			ctx.fx("trapPlace", player.UserId, trap.id, pos)
			while #st.traps > math.floor(stats.TrapMax) do
				local oldest = table.remove(st.traps, 1) :: Trap
				ctx.fx("trapGone", player.UserId, oldest.id)
			end
		end
	end
	-- Déclenchement (une explosion à la fois : la liste change pendant l'explosion)
	local trigger = cfg.TrapTriggerRadius
	local fired = true
	local guard = 0
	while fired and guard < 20 do
		fired = false
		guard += 1
		for _, trap in st.traps do
			if now < trap.armedAt then
				continue
			end
			local go = trap.chainAt ~= nil and now >= trap.chainAt
			if not go then
				for _, enemy in ctx.queryTargets(trap.pos, trigger + ctx.margin) do
					if not enemy.dead and (enemy.position - trap.pos).Magnitude <= trigger + enemy.radius then
						go = true
						break
					end
				end
			end
			if go then
				explode(player, st, stats, trap, now)
				fired = true
				break
			end
		end
	end
end

---------------------------------------------------------------------------
-- Sorts lancés par le client
---------------------------------------------------------------------------

function Ranger.cast(player: Player, spell: string, vector: Vector3?): boolean
	if spell ~= "mark" or Progression.getCharacter(player) ~= ID or not ctx.canCast(player) then
		return false
	end
	local stats = Progression.getStats(player)
	local root = ctx.getRoot(player)
	if not stats or not root or stats.MarkUnlocked < 1 or typeof(vector) ~= "Vector3" then
		return false
	end
	local serverNow = workspace:GetServerTimeNow()
	local readyAt = player:GetAttribute("MarkReadyAt")
	if type(readyAt) == "number" and serverNow < readyAt - 0.1 then
		return false
	end
	local dir = ctx.flat(vector :: Vector3)
	if dir.Magnitude < 1e-3 or dir.Magnitude ~= dir.Magnitude then
		return false
	end
	dir = dir.Unit
	-- L'ennemi le plus résistant dans le cône visé, sinon dans la portée
	local origin = ctx.flat(root.Position)
	local cosCone = math.cos(math.rad(cfg.MarkCone))
	local inCone, anywhere = nil, nil
	for _, enemy in ctx.queryTargets(origin, cfg.MarkRange) do
		if enemy.dead then
			continue
		end
		local offset = enemy.position - origin
		if offset.Magnitude > cfg.MarkRange + enemy.radius then
			continue
		end
		if not anywhere or enemy.maxHealth > anywhere.maxHealth then
			anywhere = enemy
		end
		if offset.Magnitude < 0.5 or offset.Unit:Dot(dir) >= cosCone then
			if not inCone or enemy.maxHealth > inCone.maxHealth then
				inCone = enemy
			end
		end
	end
	local target = inCone or anywhere
	if not target then
		return false -- rien à marquer : la recharge n'est pas consommée
	end
	player:SetAttribute("MarkReadyAt", serverNow + stats.MarkCooldown)
	ctx.fx("markCast", player.UserId) -- animation "Mark" du Rôdeur (CharacterAnimator)
	markEnemy(player, target, stats.MarkDuration, markMultFor(stats))
	return true
end

---------------------------------------------------------------------------
-- Appels depuis Combat.server.luau
---------------------------------------------------------------------------

-- Nouvel ennemi : Prédateur marque les élites et les boss
function Ranger.onSpawn(enemy)
	local variant = enemyCfg.Variants[enemy.variantIndex]
	if not variant or not cfg.PredatorVariants[variant.Name] then
		return
	end
	for player in states do
		local stats = Progression.getStats(player)
		if stats and stats.Predator >= 1 and isRanger(player) then
			markEnemy(player, enemy, math.huge, markMultFor(stats))
			return
		end
	end
end

-- Ennemi tué : la marque saute (au prochain update : on peut être au milieu d'une requête)
function Ranger.onKill(enemy, _source: Player?)
	if enemy.markUntil <= os.clock() then
		return
	end
	for i, mark in marks do
		if mark.enemy == enemy and mark.id == enemy.id then
			table.remove(marks, i)
			local owner = mark.owner
			local remaining = enemy.markUntil - os.clock()
			ctx.fx("unmark", enemy.id)
			if owner.Parent then
				local stats = Progression.getStats(owner)
				-- Prédateur : tuer une cible marquée recharge la Marque
				if stats and stats.Predator >= 1 and stats.MarkUnlocked >= 1 then
					owner:SetAttribute("MarkReadyAt", 0)
				end
				if remaining ~= math.huge then
					table.insert(pendingJumps, { position = enemy.position, remaining = remaining, owner = owner, mult = enemy.markMult })
				end
			end
			break
		end
	end
end

local function processJumps()
	for _, jump in pendingJumps do
		local best = nil
		for _, enemy in ctx.queryTargets(jump.position, cfg.MarkJumpRadius) do
			if not enemy.dead and enemy.markUntil <= os.clock() and (not best or enemy.maxHealth > best.maxHealth) then
				best = enemy
			end
		end
		if best then
			markEnemy(jump.owner, best, jump.remaining, jump.mult)
		end
	end
	table.clear(pendingJumps)
end

local function updateMarks(now: number)
	for i = #marks, 1, -1 do
		local mark = marks[i]
		local enemy = mark.enemy
		if enemy.id ~= mark.id or enemy.dead or enemy.markUntil <= now then
			if enemy.id == mark.id then
				ctx.fx("unmark", mark.id)
			end
			table.remove(marks, i)
		end
	end
end

function Ranger.update(dt: number, now: number, players: { Player })
	processJumps()
	updateMarks(now)

	for _, player in players do
		if not isRanger(player) then
			continue
		end
		local stats = Progression.getStats(player)
		local root = ctx.getRoot(player)
		if not stats or not root then
			continue
		end
		local st = getState(player)
		local origin = ctx.flat(root.Position)

		-- Déplacement réel du personnage (direction de tir sans cible, pose des pièges)
		local velocity = ctx.flat(root.AssemblyLinearVelocity)
		st.moving = velocity.Magnitude > cfg.MoveThreshold
		if st.moving then
			st.moveDir = velocity.Unit
		end

		-- Tir
		if now >= st.nextShot then
			-- Tir continu vers l'ennemi le plus proche, même dans son dos ; sans cible, devant lui s'il court
			local dir: Vector3? = nearestEnemyDir(origin, stats.ArrowRange) or (if st.moving then st.moveDir else nil)
			if dir then
				local count = math.max(1, math.floor(stats.ArrowCount))
				local spread = math.rad(cfg.ArrowSpread)
				for k = 1, count do
					fireArrow(player, stats, origin, rotate(dir, (k - (count + 1) / 2) * spread))
				end
				st.nextShot = now + stats.ArrowCooldown
			end
		end

		-- Tempête de flèches : salve circulaire à intervalle fixe
		if stats.ArrowStorm >= 1 and now >= st.nextStorm then
			st.nextStorm = now + cfg.StormInterval
			for k = 1, cfg.StormCount do
				fireArrow(player, stats, origin, rotate(Vector3.new(0, 0, -1), k / cfg.StormCount * 2 * math.pi))
			end
		end

		updateTraps(player, st, stats, root, dt, now)
	end

	updateArrows(dt, now)

	-- Envoi groupé des flèches du tick
	for player, list in spawned do
		ctx.fx("arrows", player.UserId, list, cfg.ArrowSpeed)
	end
	table.clear(spawned)
	if #ended > 0 then
		ctx.fx("arrowEnd", ended)
		ended = {}
	end
	if #redirected > 0 then
		ctx.fx("arrowTurn", redirected)
		redirected = {}
	end
end

function Ranger.reset()
	table.clear(states)
	table.clear(arrows)
	table.clear(marks)
	table.clear(pendingJumps)
	table.clear(spawned)
	ended = {}
	redirected = {}
	ctx.fx("reset")
end

function Ranger.removePlayer(player: Player)
	local st = states[player]
	if st then
		for _, trap in st.traps do
			ctx.fx("trapGone", player.UserId, trap.id)
		end
	end
	states[player] = nil
end

return Ranger
