-- Zones dangereuses au sol, côté serveur : explosions annoncées (frappe au sol des boss,
-- Kamikaze) et flaques toxiques (élite Toxique, flaques du Roi).
--
-- Toujours annoncées : un cercle apparaît `telegraph` secondes avant d'agir, pour que le
-- joueur ait le temps de sortir. Affichage : HazardVisuals.client.luau.
--
--   "blast" : à la fin de l'annonce, `damage` à chaque joueur dans le cercle (et `enemyDamage`
--             aux slimes, pour le Kamikaze), puis disparaît.
--   "pool"  : après l'annonce, `dps` aux joueurs dedans pendant `duration` secondes.
--
-- Remotes.HazardEvents : (spawns, removes, reset)
--   spawns  = { id, kind (1 blast, 2 pool), x, z, radius, telegraph, duration, ... } (7 nombres)
--   removes = { id, exploded (1 = explosion, 0 = annulée/finie), ... }

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local remote = ReplicatedStorage.Remotes.HazardEvents :: RemoteEvent

local KIND = { blast = 1, pool = 2 }
local POOL_TICK = 0.5 -- les flaques blessent par à-coups (l'invulnérabilité après un coup fait le reste)
local MAX_POOLS = 60

type Hazard = {
	id: number,
	kind: string,
	position: Vector3,
	radius: number,
	armAt: number,
	endAt: number,
	damage: number,
	dps: number,
	enemyDamage: number,
	nextTick: number,
	onExplode: (() -> ())?,
}

export type Context = {
	hurtPlayer: (Player, number) -> (),
	damageEnemiesInRadius: (Vector3, number, number) -> (),
}

local Hazards = {}

local list: { Hazard } = {}
local byId: { [number]: Hazard } = {}
local poolCount = 0
local nextId = 0
local spawns: { number } = {}
local removes: { number } = {}
local resetPending = false
local ctx: Context

function Hazards.init(context: Context)
	ctx = context
end

type Options = { telegraph: number?, duration: number?, damage: number?, dps: number?, enemyDamage: number?, onExplode: (() -> ())? }

-- Renvoie l'id (pour annuler), ou nil si la limite de flaques est atteinte
function Hazards.spawn(kind: string, position: Vector3, radius: number, options: Options): number?
	if kind == "pool" then
		if poolCount >= MAX_POOLS then
			return nil
		end
		poolCount += 1
	end
	nextId = nextId % 65535 + 1
	local now = os.clock()
	local telegraph = options.telegraph or 0
	local duration = options.duration or 0
	local h: Hazard = {
		id = nextId,
		kind = kind,
		position = Vector3.new(position.X, 0, position.Z),
		radius = radius,
		armAt = now + telegraph,
		endAt = now + telegraph + duration,
		damage = options.damage or 0,
		dps = options.dps or 0,
		enemyDamage = options.enemyDamage or 0,
		nextTick = now + telegraph,
		onExplode = options.onExplode,
	}
	table.insert(list, h)
	byId[h.id] = h
	table.insert(spawns, h.id)
	table.insert(spawns, KIND[kind])
	table.insert(spawns, math.round(h.position.X * 10) / 10)
	table.insert(spawns, math.round(h.position.Z * 10) / 10)
	table.insert(spawns, radius)
	table.insert(spawns, telegraph)
	table.insert(spawns, duration)
	return h.id
end

local function remove(index: number, exploded: boolean)
	local h = list[index]
	list[index] = list[#list]
	list[#list] = nil
	byId[h.id] = nil
	if h.kind == "pool" then
		poolCount -= 1
	end
	table.insert(removes, h.id)
	table.insert(removes, if exploded then 1 else 0)
end

-- Annule une zone pas encore déclenchée (Kamikaze tué pendant qu'il gonfle)
function Hazards.cancel(id: number?)
	local h = id and byId[id]
	if not h then
		return
	end
	local index = table.find(list, h)
	if index then
		remove(index, false)
	end
end

local exploding: { Hazard } = {}

-- targets : joueur -> position au sol
function Hazards.update(now: number, targets: { [Player]: Vector3 })
	-- Explosions retirées de la liste AVANT d'agir : une explosion peut tuer un Kamikaze, qui
	-- annule sa propre zone (Hazards.cancel) et modifierait la liste pendant le parcours
	table.clear(exploding)
	for i = #list, 1, -1 do
		local h = list[i]
		if h.kind == "blast" and now >= h.armAt then
			table.insert(exploding, h)
			remove(i, true)
		end
	end
	for _, h in exploding do
		for player, position in targets do
			if (position - h.position).Magnitude <= h.radius then
				ctx.hurtPlayer(player, h.damage)
			end
		end
		if h.enemyDamage > 0 then
			ctx.damageEnemiesInRadius(h.position, h.radius, h.enemyDamage)
		end
		if h.onExplode then
			h.onExplode()
		end
	end
	table.clear(exploding)

	for i = #list, 1, -1 do
		local h = list[i]
		if now < h.armAt or h.kind ~= "pool" then
			continue
		end
		do
			if now >= h.nextTick then
				h.nextTick = now + POOL_TICK
				for player, position in targets do
					if (position - h.position).Magnitude <= h.radius then
						ctx.hurtPlayer(player, h.dps * POOL_TICK)
					end
				end
			end
			if now >= h.endAt then
				remove(i, false)
			end
		end
	end
end

function Hazards.flush()
	if #spawns == 0 and #removes == 0 and not resetPending then
		return
	end
	remote:FireAllClients(spawns, removes, resetPending)
	spawns = {}
	removes = {}
	resetPending = false
end

function Hazards.reset()
	table.clear(list)
	table.clear(byId)
	table.clear(spawns)
	table.clear(removes)
	poolCount = 0
	resetPending = true
end

return Hazards
