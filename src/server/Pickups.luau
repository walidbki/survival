-- Objets au sol (côté serveur) : gemmes d'XP, pièces, soin, aimant, coffre.
--
-- Données seulement (pas d'instance) ; l'affichage est fait par PickupVisuals.client.luau.
-- Combat.server.luau appelle update() à chaque tick avec la position des joueurs, puis
-- flush() qui envoie les événements du tick à tous les clients (Remotes.PickupEvents) :
--   spawns   = { id, kind, x, z, tier, ... }  (kind = index dans Config.Pickups.Kinds)
--   collects = { id, userId, ... }           (l'objet s'envole vers ce joueur)
--   reset    = true : tout effacer (nouvelle partie / synchronisation d'un joueur)
-- Ce que rapporte un objet ramassé est décidé par le gestionnaire passé à setHandler.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TreeObstacles = require(script.Parent.TreeObstacles)

local PICKUP_RADIUS = 1 -- les objets dispersés ne tombent pas dans la base d'un arbre

local cfg = Config.Pickups
local remote = ReplicatedStorage.Remotes.PickupEvents :: RemoteEvent

local Pickups = {}

local KIND: { [string]: number } = {}
for index, name in cfg.Kinds do
	KIND[name] = index
end
Pickups.Kind = KIND

type Pickup = { id: number, kind: number, position: Vector3, value: number, tier: number }

export type Collector = { player: Player, position: Vector3, radius: number }

local items: { Pickup } = {}
local gemCount = 0
local bigGem: Pickup? = nil -- gemme qui reçoit l'XP quand il y en a trop au sol
local nextId = 0

local spawns: { number } = {}
local collects: { number } = {}
local resetPending = false
local vacuumQueue: { Player } = {} -- aimants ramassés pendant ce tick

local handler: (player: Player, kind: string, value: number) -> () = function() end

function Pickups.setHandler(fn: (player: Player, kind: string, value: number) -> ())
	handler = fn
end

local function gemTier(value: number): number
	for index, tier in cfg.GemTiers do
		if value <= tier.MaxValue then
			return index
		end
	end
	return #cfg.GemTiers
end

local function pushSpawn(item: Pickup)
	table.insert(spawns, item.id)
	table.insert(spawns, item.kind)
	table.insert(spawns, math.round(item.position.X * 10) / 10)
	table.insert(spawns, math.round(item.position.Z * 10) / 10)
	table.insert(spawns, item.tier)
end

-- `scatter` : écart aléatoire autour de la position (plusieurs objets au même endroit)
function Pickups.spawn(kindName: string, position: Vector3, value: number, scatter: number?)
	local kind = KIND[kindName]
	if not kind then
		return
	end
	if kind == KIND.gem then
		if gemCount >= cfg.MaxGems then
			if bigGem then
				bigGem.value += value
				return
			end
		end
	end
	local spread = scatter or 0
	if spread > 0 then
		local angle = math.random() * 2 * math.pi
		local r = math.sqrt(math.random()) * spread
		position += Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
	end
	position = TreeObstacles.pushOut(position, PICKUP_RADIUS)
	nextId = nextId % 65535 + 1
	local item: Pickup = {
		id = nextId,
		kind = kind,
		position = Vector3.new(position.X, 0, position.Z),
		value = value,
		tier = 1,
	}
	if kind == KIND.gem then
		gemCount += 1
		if gemCount > cfg.MaxGems then
			item.tier = #cfg.GemTiers
			bigGem = item
		else
			item.tier = gemTier(value)
		end
	end
	table.insert(items, item)
	pushSpawn(item)
end

local function collectAt(index: number, player: Player)
	local item = items[index]
	items[index] = items[#items]
	items[#items] = nil
	if item.kind == KIND.gem then
		gemCount -= 1
		if bigGem == item then
			bigGem = nil
		end
	end
	table.insert(collects, item.id)
	table.insert(collects, player.UserId)
	if item.kind == KIND.magnet then
		table.insert(vacuumQueue, player) -- appliqué après le parcours de la liste
	end
	handler(player, cfg.Kinds[item.kind], item.value)
end

-- Aimant : toutes les gemmes de la carte vont au joueur
local function vacuum(player: Player)
	for i = #items, 1, -1 do
		if items[i].kind == KIND.gem then
			collectAt(i, player)
		end
	end
end

-- Ramasse ce qui est à portée de chaque joueur
function Pickups.update(collectors: { Collector })
	if #collectors == 0 then
		return
	end
	local touchRadius = cfg.TouchRadius
	for i = #items, 1, -1 do
		local item = items[i]
		local magnetic = item.kind == KIND.gem or item.kind == KIND.coin
		for _, c in collectors do
			local radius = if magnetic then c.radius else touchRadius
			if (item.position - c.position).Magnitude <= radius then
				collectAt(i, c.player)
				break
			end
		end
	end
	while #vacuumQueue > 0 do
		vacuum(table.remove(vacuumQueue, 1) :: Player)
	end
end

function Pickups.reset()
	table.clear(items)
	table.clear(spawns)
	table.clear(collects)
	table.clear(vacuumQueue)
	gemCount = 0
	bigGem = nil
	resetPending = true
end

-- Envoie les événements du tick
function Pickups.flush()
	if #spawns == 0 and #collects == 0 and not resetPending then
		return
	end
	remote:FireAllClients(spawns, collects, resetPending)
	table.clear(spawns)
	table.clear(collects)
	resetPending = false
end

-- Un joueur qui arrive reçoit tout ce qui est déjà au sol
Players.PlayerAdded:Connect(function(player)
	local all = {}
	for _, item in items do
		table.insert(all, item.id)
		table.insert(all, item.kind)
		table.insert(all, item.position.X)
		table.insert(all, item.position.Z)
		table.insert(all, item.tier)
	end
	remote:FireClient(player, all, {}, true)
end)

return Pickups
