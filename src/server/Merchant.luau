-- Marchand de pause (Config.Merchant) : pendant la pause entre deux vagues, un joueur en vie
-- dépense les pièces de la partie contre un objet au prix affiché.
--
-- Remote MerchantBuy (client -> serveur : id de l'objet). Tout est validé ici : phase de
-- pause, objet connu, nombre maximum d'achats, prix. Rien d'aléatoire.
-- Attribut du Player : MerchantCounts ("potion:2,heart:1" : achats de la partie), lu par
-- MerchantUI.client.luau pour afficher prix et stock.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local Progression = require(script.Parent.Progression)
local Run = require(script.Parent.Run)

local buyRemote = ReplicatedStorage.Remotes:WaitForChild("MerchantBuy") :: RemoteEvent

local Merchant = {}

local itemsById = {}
for _, item in Config.Merchant.Items do
	itemsById[item.Id] = item
end

local counts: { [Player]: { [string]: number } } = {}

local function publish(player: Player)
	local parts = {}
	for id, n in counts[player] or {} do
		table.insert(parts, id .. ":" .. n)
	end
	player:SetAttribute("MerchantCounts", table.concat(parts, ","))
end

buyRemote.OnServerEvent:Connect(function(player: Player, id: unknown)
	local item = type(id) == "string" and itemsById[id]
	if not item then
		return
	end
	if not Run.isPlaying() or Run.getPhase() ~= "break" or Run.getWave() < 1 or not Progression.isAlive(player) then
		return
	end
	local mine = counts[player]
	if not mine then
		mine = {}
		counts[player] = mine
	end
	local bought = mine[item.Id] or 0
	if bought >= item.Max then
		return
	end
	local stats = Progression.getStats(player)
	if not stats then
		return
	end
	-- Potion inutile à PV pleins : pas de pièces perdues
	if item.Heal and (player:GetAttribute("Health") or 0) >= stats.MaxHealth then
		return
	end
	local price = Config.merchantPrice(item, bought)
	if not Run.spendCoins(player, price) then
		return
	end
	if item.Heal then
		Progression.heal(player, stats.MaxHealth * item.Heal)
	else
		Progression.applyBonus(player, item)
	end
	mine[item.Id] = bought + 1
	publish(player)
	Trace.mark(string.format("%s achète %s (%d pièces)", player.Name, item.Id, price))
end)

Run.onReset(function()
	table.clear(counts)
	for _, player in Players:GetPlayers() do
		publish(player)
	end
end)

Players.PlayerAdded:Connect(publish)
for _, player in Players:GetPlayers() do
	publish(player)
end
Players.PlayerRemoving:Connect(function(player)
	counts[player] = nil
end)

return Merchant
