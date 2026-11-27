-- Profils sauvegardés entre les parties (DataStore) : pièces, bonus permanents achetés
-- à la boutique (Config.Shop) et records.
--
-- Copiés dans des attributs du Player pour l'interface : Coins, Perk_<id>, BestTime,
-- BestKills, BestLevel, ProfileLoaded, LastCharacter (dernier personnage choisi).
-- Achat : Remotes.BuyPerk(id), validé ici (pièces, rang max).
--
-- Si le DataStore ne répond pas (Studio sans « Enable Studio Access to API Services »),
-- le profil reste en mémoire et n'est JAMAIS sauvegardé, pour ne pas écraser une vraie
-- sauvegarde avec un profil vide.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)

local STORE_NAME = "SurvivalProfiles_v1"
local buyRemote = ReplicatedStorage.Remotes.BuyPerk :: RemoteEvent

export type Profile = {
	Coins: number,
	Perks: { [string]: number },
	BestTime: number,
	BestKills: number,
	BestLevel: number,
	Character: string,
}

local Profiles = {}

local profiles: { [Player]: Profile } = {}
local canSave: { [Player]: boolean } = {}
local loaded: { [Player]: boolean } = {}

local perksById = {}
for _, perk in Config.Shop do
	perksById[perk.Id] = perk
end

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[Profiles] DataStore indisponible, profils non sauvegardés :", result)
	end
end

local function emptyProfile(): Profile
	return { Coins = 0, Perks = {}, BestTime = 0, BestKills = 0, BestLevel = 0, Character = Config.DefaultCharacter }
end

local function publish(player: Player, profile: Profile)
	player:SetAttribute("Coins", profile.Coins)
	player:SetAttribute("BestTime", profile.BestTime)
	player:SetAttribute("BestKills", profile.BestKills)
	player:SetAttribute("BestLevel", profile.BestLevel)
	player:SetAttribute("LastCharacter", profile.Character)
	for _, perk in Config.Shop do
		player:SetAttribute("Perk_" .. perk.Id, profile.Perks[perk.Id] or 0)
	end
end

local function key(player: Player): string
	return "u" .. player.UserId
end

local function load(player: Player)
	local profile = emptyProfile()
	local ok = false
	if store then
		for attempt = 1, 3 do
			local success, data = pcall(function()
				return (store :: DataStore):GetAsync(key(player))
			end)
			if success then
				ok = true
				if type(data) == "table" then
					profile.Coins = tonumber(data.Coins) or 0
					profile.BestTime = tonumber(data.BestTime) or 0
					profile.BestKills = tonumber(data.BestKills) or 0
					profile.BestLevel = tonumber(data.BestLevel) or 0
					if type(data.Character) == "string" and Config.getCharacter(data.Character) then
						profile.Character = data.Character
					end
					if type(data.Perks) == "table" then
						for id, rank in data.Perks do
							if perksById[id] and type(rank) == "number" then
								profile.Perks[id] = math.clamp(math.floor(rank), 0, perksById[id].Max)
							end
						end
					end
				end
				break
			end
			warn(string.format("[Profiles] chargement raté (%d/3) : %s", attempt, tostring(data)))
			task.wait(1)
		end
	end
	if not player.Parent then
		return
	end
	profiles[player] = profile
	canSave[player] = ok
	loaded[player] = true
	publish(player, profile)
	player:SetAttribute("ProfileLoaded", true)
	Trace.mark(string.format("profil de %s chargé (%d pièces%s)", player.Name, profile.Coins, if ok then "" else ", NON sauvegardé"))
end

function Profiles.save(player: Player)
	local profile = profiles[player]
	if not profile or not canSave[player] or not store then
		return
	end
	local data = table.clone(profile)
	data.Perks = table.clone(profile.Perks)
	task.spawn(function()
		local ok, err = pcall(function()
			(store :: DataStore):SetAsync(key(player), data, { player.UserId })
		end)
		if not ok then
			warn("[Profiles] sauvegarde ratée :", err)
		end
	end)
end

-- Attend le chargement du profil (au plus `timeout` secondes)
function Profiles.waitLoaded(player: Player, timeout: number)
	local deadline = os.clock() + timeout
	while not loaded[player] and player.Parent and os.clock() < deadline do
		task.wait(0.1)
	end
end

-- Applique les bonus permanents aux stats de départ d'une partie (ceux d'un autre
-- personnage sont ignorés)
function Profiles.applyPerks(player: Player, stats: { [string]: number }, character: string)
	local profile = profiles[player]
	if not profile then
		return
	end
	for _, perk in Config.Shop do
		local rank = profile.Perks[perk.Id] or 0
		if rank > 0 and (perk.Character == nil or perk.Character == character) then
			if perk.Add then
				stats[perk.Stat] += perk.Add * rank
			end
			if perk.Mult then
				stats[perk.Stat] *= perk.Mult ^ rank
			end
		end
	end
end

-- Dernier personnage choisi (présélectionné à la partie suivante)
function Profiles.getCharacter(player: Player): string
	local profile = profiles[player]
	return if profile then profile.Character else Config.DefaultCharacter
end

function Profiles.setCharacter(player: Player, character: string)
	local profile = profiles[player]
	if profile and profile.Character ~= character then
		profile.Character = character
		publish(player, profile)
	end
end

-- Fin de partie : pièces gagnées et records. Sauvegarde aussitôt.
function Profiles.recordRun(player: Player, coins: number, time: number, kills: number, level: number)
	local profile = profiles[player]
	if not profile then
		return
	end
	profile.Coins += coins
	profile.BestTime = math.max(profile.BestTime, time)
	profile.BestKills = math.max(profile.BestKills, kills)
	profile.BestLevel = math.max(profile.BestLevel, level)
	publish(player, profile)
	Profiles.save(player)
end

buyRemote.OnServerEvent:Connect(function(player: Player, id: unknown)
	local profile = profiles[player]
	local perk = type(id) == "string" and perksById[id]
	if not profile or not perk then
		return
	end
	local rank = profile.Perks[perk.Id] or 0
	if rank >= perk.Max then
		return
	end
	local cost = Config.shopCost(perk, rank)
	if profile.Coins < cost then
		return
	end
	profile.Coins -= cost
	profile.Perks[perk.Id] = rank + 1
	Trace.mark(string.format("%s achète %s (rang %d, %d pièces)", player.Name, perk.Id, rank + 1, cost))
	publish(player, profile)
	Profiles.save(player)
end)

Players.PlayerAdded:Connect(load)
for _, player in Players:GetPlayers() do
	task.spawn(load, player)
end
-- Appelé par Run.luau au départ du joueur, après avoir enregistré la partie en cours
function Profiles.release(player: Player)
	Profiles.save(player)
	profiles[player] = nil
	canSave[player] = nil
	loaded[player] = nil
end

game:BindToClose(function()
	for player in profiles do
		Profiles.save(player)
	end
	task.wait(2)
end)

return Profiles
