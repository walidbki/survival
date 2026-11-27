-- Kit du Chevalier, côté serveur (conception : docs/personnages.md).
--
--   * Balayage (arme de base) : arc devant lui (sens de la marche), repousse un peu.
--     Évolution Tourbillon : 360° continu.
--   * Charge (sort visé, Remotes.KitCast("charge", direction)) : le client fait le déplacement
--     (KnightVisuals), le serveur balaie le couloir, repousse sur les côtés, rend invulnérable.
--     Onde de choc à l'arrivée (bonus), faille brûlante (évolution Séisme).
--   * Bouclier épineux (sort, Remotes.KitCast("shield")) : dégâts reçus réduits et renvoyés,
--     slimes attirés. Évolution Forteresse : lancé seul dès qu'il est prêt et qu'un
--     ennemi est proche, explose à la fin.
--
-- Combat.server.luau fournit le contexte (requêtes, dégâts, poussée) via Knight.init et
-- appelle Knight.update à chaque tick. Les effets partent aux clients par Remotes.KitFx.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Progression = require(script.Parent.Progression)

local cfg = Config.Knight
local ID = "knight"

type State = {
	nextSwing: number,
	charge: { origin: Vector3, dir: Vector3, start: number, traveled: number, hit: { [number]: boolean } }?,
	shieldUntil: number,
	shieldActive: boolean,
	reflected: number, -- dégâts renvoyés pendant le bouclier en cours (Forteresse)
}

type Fissure = { owner: Player, a: Vector3, dir: Vector3, length: number, untilT: number, dps: number }

local Knight = {}

local ctx: any = nil
local states: { [Player]: State } = {}
local fissures: { Fissure } = {}
local pendingReflects: { { enemy: any, id: number, amount: number, player: Player } } = {}

function Knight.init(context)
	ctx = context
end

local function isKnight(player: Player): boolean
	return Progression.getCharacter(player) == ID and Progression.isAlive(player)
end

local function getState(player: Player): State
	local st = states[player]
	if not st then
		st = {
			nextSwing = 0,
			charge = nil,
			shieldUntil = 0,
			shieldActive = false,
			reflected = 0,
		}
		states[player] = st
	end
	return st
end

-- Direction regardée (le personnage se tourne dans le sens de la marche)
local function facing(root: BasePart): Vector3
	local look = ctx.flat(root.CFrame.LookVector)
	return if look.Magnitude > 1e-3 then look.Unit else Vector3.new(0, 0, -1)
end

---------------------------------------------------------------------------
-- Balayage
---------------------------------------------------------------------------

-- Frappe l'arc (ou le cercle) ; renvoie le nombre d'ennemis touchés. Sans cible, rien ne part.
local function swing(player: Player, stats, root: BasePart, full: boolean, damageMult: number): number
	local origin = ctx.flat(root.Position)
	local look = facing(root)
	local range = stats.CleaveRange
	local halfArc = if full then math.pi else math.rad(stats.CleaveArc) / 2
	local damage = stats.CleaveDamage * stats.DamageMult * damageMult

	-- On note les cibles d'abord (le tampon de requête est partagé), puis on frappe
	local targets = {}
	for _, enemy in ctx.queryTargets(origin, range + ctx.margin) do
		if enemy.dead then
			continue
		end
		local offset = enemy.position - origin
		local d = offset.Magnitude
		if d > range + enemy.radius then
			continue
		end
		if not full and d > 0.5 then
			local angle = math.acos(math.clamp(offset.Unit:Dot(look), -1, 1))
			local tolerance = math.asin(math.min(1, enemy.radius / d))
			if angle > halfArc + tolerance then
				continue
			end
		end
		table.insert(targets, enemy)
	end
	if #targets == 0 then
		return 0
	end
	for _, enemy in targets do
		local offset = enemy.position - origin
		ctx.damageEnemy(enemy, damage, false, player)
		if not enemy.dead and not enemy.isBoss and stats.CleaveKnockback > 0 and offset.Magnitude > 0.01 then
			ctx.pushEnemy(enemy, offset.Unit * stats.CleaveKnockback)
		end
	end
	ctx.fx("cleave", player.UserId, origin, look, range, if full then 360 else stats.CleaveArc)
	return #targets
end

---------------------------------------------------------------------------
-- Charge
---------------------------------------------------------------------------

local function endCharge(player: Player, st: State, stats, now: number)
	local charge = st.charge :: any
	st.charge = nil
	local finish = ctx.clampToArena(charge.origin + charge.dir * cfg.ChargeDistance, 2)
	-- Onde de choc à l'arrivée
	local shock = stats.ChargeShockRadius
	if shock > 0 then
		local damage = stats.ChargeDamage * stats.DamageMult * cfg.ChargeShockDamage
		local targets = {}
		for _, enemy in ctx.queryTargets(finish, shock + ctx.margin) do
			if not enemy.dead and (enemy.position - finish).Magnitude <= shock + enemy.radius then
				table.insert(targets, enemy)
			end
		end
		for _, enemy in targets do
			ctx.damageEnemy(enemy, damage, false, player)
		end
		ctx.fx("shock", player.UserId, finish, shock)
	end
	-- Évolution Séisme : faille brûlante le long du trajet
	if stats.Earthquake >= 1 then
		table.insert(fissures, {
			owner = player,
			a = charge.origin,
			dir = charge.dir,
			length = cfg.ChargeDistance,
			untilT = now + cfg.EarthquakeDuration,
			dps = cfg.EarthquakeDps * stats.DamageMult,
		})
		ctx.fx("fissure", player.UserId, charge.origin, charge.dir, cfg.ChargeDistance, cfg.EarthquakeDuration, cfg.EarthquakeWidth)
	end
end

local function updateCharge(player: Player, st: State, stats, now: number)
	local charge = st.charge
	if not charge then
		return
	end
	local from = charge.traveled
	local to = math.min((now - charge.start) / cfg.ChargeDuration * cfg.ChargeDistance, cfg.ChargeDistance)
	charge.traveled = to
	local dir = charge.dir
	local halfWidth = cfg.ChargeWidth / 2
	local mid = charge.origin + dir * ((from + to) / 2)
	local damage = stats.ChargeDamage * stats.DamageMult
	local targets = {}
	for _, enemy in ctx.queryTargets(mid, (to - from) / 2 + halfWidth + ctx.margin) do
		if enemy.dead or charge.hit[enemy.id] then
			continue
		end
		local offset = enemy.position - charge.origin
		local along = offset:Dot(dir)
		if along < -enemy.radius or along > to + enemy.radius then
			continue
		end
		local side = offset - dir * along
		if side.Magnitude > halfWidth + enemy.radius then
			continue
		end
		charge.hit[enemy.id] = true
		table.insert(targets, { enemy = enemy, side = side })
	end
	for _, t in targets do
		local enemy = t.enemy
		ctx.damageEnemy(enemy, damage, false, player)
		if not enemy.dead and not enemy.isBoss then
			local side = t.side
			local push = if side.Magnitude > 0.05 then side.Unit else Vector3.new(-dir.Z, 0, dir.X) * (if enemy.id % 2 == 0 then 1 else -1)
			ctx.pushEnemy(enemy, push * cfg.ChargeKnockback)
		end
	end
	if to >= cfg.ChargeDistance then
		endCharge(player, st, stats, now)
	end
end

---------------------------------------------------------------------------
-- Bouclier épineux
---------------------------------------------------------------------------

local function startShield(player: Player, st: State, stats, now: number)
	st.shieldUntil = now + stats.ShieldDuration
	st.shieldActive = true
	st.reflected = 0
	ctx.fx("shield", player.UserId, stats.ShieldDuration)
end

local function endShield(player: Player, st: State, stats, root: BasePart?)
	st.shieldActive = false
	if stats.Fortress >= 1 and root then
		-- Évolution Forteresse : explosion qui rend tout ce qui a été encaissé
		local center = ctx.flat(root.Position)
		local radius = cfg.FortressRadius
		local damage = math.max(cfg.FortressMinDamage * stats.DamageMult, st.reflected)
		local targets = {}
		for _, enemy in ctx.queryTargets(center, radius + ctx.margin) do
			if not enemy.dead and (enemy.position - center).Magnitude <= radius + enemy.radius then
				table.insert(targets, enemy)
			end
		end
		for _, enemy in targets do
			ctx.damageEnemy(enemy, damage, false, player)
		end
		ctx.fx("fortress", player.UserId, center, radius)
	end
end

local function updateShield(player: Player, st: State, stats, root: BasePart, now: number, dt: number)
	if not st.shieldActive then
		return
	end
	if now >= st.shieldUntil then
		endShield(player, st, stats, root)
		return
	end
	-- Les slimes autour sont attirés vers lui (pas les boss)
	local center = ctx.flat(root.Position)
	local radius = cfg.ShieldPullRadius
	local pulled = {}
	for _, enemy in ctx.queryTargets(center, radius) do
		if not enemy.dead and not enemy.isBoss then
			table.insert(pulled, enemy)
		end
	end
	for _, enemy in pulled do
		local offset = center - enemy.position
		local d = offset.Magnitude
		local stop = enemy.radius + 1.5
		if d > stop and d <= radius then
			ctx.pushEnemy(enemy, offset.Unit * math.min(cfg.ShieldPullSpeed * dt, d - stop))
		end
	end
end

---------------------------------------------------------------------------
-- Sorts lancés par le client
---------------------------------------------------------------------------

local function readyAt(player: Player, attribute: string, serverNow: number): boolean
	local value = player:GetAttribute(attribute)
	return not (type(value) == "number" and serverNow < value - 0.1)
end

local function enemyNear(origin: Vector3, radius: number): boolean
	for _, enemy in ctx.queryTargets(origin, radius) do
		if not enemy.dead and (enemy.position - origin).Magnitude <= radius + enemy.radius then
			return true
		end
	end
	return false
end

function Knight.cast(player: Player, spell: string, vector: Vector3?): boolean
	if Progression.getCharacter(player) ~= ID or not ctx.canCast(player) then
		return false
	end
	local stats = Progression.getStats(player)
	local root = ctx.getRoot(player)
	if not stats or not root then
		return false
	end
	local st = getState(player)
	local serverNow = workspace:GetServerTimeNow()
	local now = os.clock()
	if spell == "charge" then
		if stats.ChargeUnlocked < 1 or st.charge or not readyAt(player, "ChargeReadyAt", serverNow) then
			return false
		end
		if typeof(vector) ~= "Vector3" then
			return false
		end
		local dir = ctx.flat(vector :: Vector3)
		if dir.Magnitude < 1e-3 or dir.Magnitude ~= dir.Magnitude then
			return false
		end
		dir = dir.Unit
		player:SetAttribute("ChargeReadyAt", serverNow + stats.ChargeCooldown)
		local origin = ctx.flat(root.Position)
		st.charge = { origin = origin, dir = dir, start = now, traveled = 0, hit = {} }
		Progression.setInvulnerable(player, cfg.ChargeDuration + 0.2)
		ctx.fx("charge", player.UserId, origin, dir, cfg.ChargeDistance, cfg.ChargeDuration)
		return true
	elseif spell == "shield" then
		if stats.ShieldUnlocked < 1 or st.shieldActive or not readyAt(player, "ShieldReadyAt", serverNow) then
			return false
		end
		player:SetAttribute("ShieldReadyAt", serverNow + stats.ShieldCooldown)
		startShield(player, st, stats, now)
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Appels depuis Combat.server.luau
---------------------------------------------------------------------------

-- Un ennemi attaque le joueur : renvoie les dégâts réellement subis (bouclier, renvoi)
function Knight.onAttacked(player: Player, enemy, amount: number): number
	local st = states[player]
	if not st or not st.shieldActive or Progression.getCharacter(player) ~= ID then
		return amount
	end
	local stats = Progression.getStats(player)
	if stats then
		local reflected = amount * stats.ShieldReflect * stats.DamageMult
		st.reflected += reflected
		-- Appliqué dans Knight.update : on est ici au milieu de la boucle des ennemis
		table.insert(pendingReflects, { enemy = enemy, id = enemy.id, amount = reflected, player = player })
	end
	return amount * cfg.ShieldDamageTaken
end

-- Ennemi tué par ce joueur : Soif de sang
function Knight.onKill(_enemy, source: Player?)
	if source and Progression.getCharacter(source) == ID then
		local stats = Progression.getStats(source)
		if stats and stats.Bloodthirst > 0 then
			Progression.heal(source, stats.Bloodthirst)
		end
	end
end

function Knight.update(dt: number, now: number, players: { Player })
	-- Dégâts renvoyés par le Bouclier pendant les attaques de ce tick
	for _, r in pendingReflects do
		if r.enemy.id == r.id and not r.enemy.dead then
			ctx.damageEnemy(r.enemy, r.amount, false, r.player)
		end
	end
	table.clear(pendingReflects)

	for _, player in players do
		if not isKnight(player) then
			continue
		end
		local stats = Progression.getStats(player)
		local root = ctx.getRoot(player)
		if not stats or not root then
			continue
		end
		local st = getState(player)

		-- Balayage / Tourbillon
		if now >= st.nextSwing and not st.charge then
			local whirl = stats.Whirlwind >= 1
			local hits = swing(player, stats, root, whirl, if whirl then cfg.WhirlwindDamage else 1)
			if hits > 0 then
				st.nextSwing = now + (if whirl then cfg.WhirlwindInterval else stats.CleaveCooldown)
			end
		end

		updateCharge(player, st, stats, now)

		-- Forteresse : le bouclier part tout seul dès qu'il est prêt et qu'un ennemi est proche
		if stats.Fortress >= 1 and stats.ShieldUnlocked >= 1 and not st.shieldActive then
			local serverNow = workspace:GetServerTimeNow()
			if readyAt(player, "ShieldReadyAt", serverNow) and enemyNear(ctx.flat(root.Position), cfg.FortressTriggerRadius) then
				player:SetAttribute("ShieldReadyAt", serverNow + stats.ShieldCooldown)
				startShield(player, st, stats, now)
			end
		end
		updateShield(player, st, stats, root, now, dt)
	end

	-- Failles du Séisme : dégâts continus le long du trajet
	for i = #fissures, 1, -1 do
		local f = fissures[i]
		if now >= f.untilT then
			fissures[i] = fissures[#fissures]
			fissures[#fissures] = nil
			continue
		end
		local halfWidth = cfg.EarthquakeWidth / 2
		local mid = f.a + f.dir * (f.length / 2)
		local targets = {}
		for _, enemy in ctx.queryTargets(mid, f.length / 2 + halfWidth + ctx.margin) do
			if enemy.dead then
				continue
			end
			local offset = enemy.position - f.a
			local along = offset:Dot(f.dir)
			if along >= -enemy.radius and along <= f.length + enemy.radius and (offset - f.dir * along).Magnitude <= halfWidth + enemy.radius then
				table.insert(targets, enemy)
			end
		end
		local owner = if f.owner.Parent then f.owner else nil
		for _, enemy in targets do
			ctx.damageEnemy(enemy, f.dps * dt, true, owner)
		end
	end
end

function Knight.reset()
	table.clear(states)
	table.clear(fissures)
	table.clear(pendingReflects)
end

function Knight.removePlayer(player: Player)
	states[player] = nil
end

return Knight
