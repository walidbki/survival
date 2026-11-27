-- Profils sauvegardés entre les parties (DataStore) : pièces, bonus permanents achetés
-- à la boutique (Config.Shop), records et méta-progression (défis, maîtrise, bestiaire,
-- quêtes du jour, danger débloqué).
--
-- Copiés dans des attributs du Player pour l'interface : Coins, Perk_<id>, BestWave, BestTime,
-- BestKills, BestLevel, ProfileLoaded, LastCharacter (dernier personnage choisi),
-- MaxDifficulty, et MetaData (JSON : défis, maîtrise, bestiaire, quêtes du jour, records
-- des modes, derniers mode et danger choisis ; lu par CharacterSelect, HubPanels, EndScreen).
-- Achat : Remotes.BuyPerk(id), validé ici (pièces, rang max, défi requis par Unlock).
-- La méta-progression est calculée par Meta.luau, qui modifie le profil (Profiles.get)
-- puis appelle Profiles.recordRun.
--
-- Si le DataStore ne répond pas (Studio sans « Enable Studio Access to API Services »),
-- le profil reste en mémoire et n'est JAMAIS sauvegardé, pour ne pas écraser une vraie
-- sauvegarde avec un profil vide.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)

local STORE_NAME = "SurvivalProfiles_v1"
local buyRemote = ReplicatedStorage.Remotes.BuyPerk :: RemoteEvent

export type Quests = { Day: number, Ids: { string }, Progress: { [string]: number }, Done: { [string]: boolean } }

export type Profile = {
	Coins: number,
	Perks: { [string]: number },
	BestWave: number, -- record : vagues terminées
	BestTime: number,
	BestKills: number,
	BestLevel: number,
	Character: string,
	-- Méta-progression
	MaxDifficulty: number, -- plus haut danger débloqué
	Difficulty: number, -- dernier danger choisi
	Mode: string, -- dernier mode choisi
	Challenges: { [string]: boolean }, -- défis réussis
	Mastery: { [string]: number }, -- XP de maîtrise par personnage
	Bestiary: { [string]: number }, -- ennemis tués par variante
	Affixes: { [string]: number }, -- élites tuées par pouvoir
	TotalKills: number,
	Wins: { [string]: number }, -- victoires par personnage
	BestEndlessWave: number, -- meilleure vague atteinte en Sans fin
	Quests: Quests,
	LastWinDay: number, -- jour (UTC) de la dernière victoire (bonus de première victoire)
	DailyDay: number, -- jour où la récompense du défi du jour a été donnée
	DailyWaveBest: number, -- meilleur score au défi du jour…
	DailyWaveBestDay: number, -- … de ce jour-là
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

local function today(): number
	return os.time() // 86400
end

local function emptyProfile(): Profile
	return {
		Coins = 0,
		Perks = {},
		BestWave = 0,
		BestTime = 0,
		BestKills = 0,
		BestLevel = 0,
		Character = Config.DefaultCharacter,
		MaxDifficulty = 1,
		Difficulty = 1,
		Mode = "normal",
		Challenges = {},
		Mastery = {},
		Bestiary = {},
		Affixes = {},
		TotalKills = 0,
		Wins = {},
		BestEndlessWave = 0,
		Quests = { Day = 0, Ids = {}, Progress = {}, Done = {} },
		LastWinDay = 0,
		DailyDay = 0,
		DailyWaveBest = 0,
		DailyWaveBestDay = 0,
	}
end

-- Copie d'une table { [string]: valeur } en ne gardant que les valeurs du bon type
local function cleanMap(data: any, valueType: string): { [string]: any }
	local result = {}
	if type(data) == "table" then
		for k, v in data do
			if type(k) == "string" and type(v) == valueType then
				result[k] = v
			end
		end
	end
	return result
end

local function cleanQuests(data: any): Quests
	local quests: Quests = { Day = 0, Ids = {}, Progress = {}, Done = {} }
	if type(data) == "table" then
		quests.Day = tonumber(data.Day) or 0
		if type(data.Ids) == "table" then
			for _, id in data.Ids do
				if type(id) == "string" then
					table.insert(quests.Ids, id)
				end
			end
		end
		quests.Progress = cleanMap(data.Progress, "number")
		quests.Done = cleanMap(data.Done, "boolean")
	end
	return quests
end

-- Quêtes du jour : tirées au premier passage de la journée (même tirage toute la journée)
function Profiles.refreshQuests(player: Player, profile: Profile)
	local day = today()
	if profile.Quests.Day == day then
		return
	end
	local rng = Random.new(day * 31 + player.UserId % 100000)
	local pool = table.clone(Config.Quests.Pool)
	local ids = {}
	for _ = 1, math.min(Config.Quests.PerDay, #pool) do
		table.insert(ids, table.remove(pool, rng:NextInteger(1, #pool)).Id)
	end
	profile.Quests = { Day = day, Ids = ids, Progress = {}, Done = {} }
end

-- Profil en JSON pour l'interface (tout ce qui n'a pas d'attribut à soi)
local function metaJson(profile: Profile): string
	local day = today()
	return HttpService:JSONEncode({
		challenges = profile.Challenges,
		mastery = profile.Mastery,
		bestiary = profile.Bestiary,
		affixes = profile.Affixes,
		totalKills = profile.TotalKills,
		wins = profile.Wins,
		bestEndless = profile.BestEndlessWave,
		quests = profile.Quests,
		dailyBest = if profile.DailyWaveBestDay == day then profile.DailyWaveBest else 0,
		dailyDone = profile.DailyDay == day,
		mode = profile.Mode,
		difficulty = profile.Difficulty,
	})
end

local function publish(player: Player, profile: Profile)
	Profiles.refreshQuests(player, profile)
	player:SetAttribute("Coins", profile.Coins)
	player:SetAttribute("BestWave", profile.BestWave)
	player:SetAttribute("BestTime", profile.BestTime)
	player:SetAttribute("BestKills", profile.BestKills)
	player:SetAttribute("BestLevel", profile.BestLevel)
	player:SetAttribute("LastCharacter", profile.Character)
	player:SetAttribute("MaxDifficulty", profile.MaxDifficulty)
	player:SetAttribute("MetaData", metaJson(profile))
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
					profile.BestWave = tonumber(data.BestWave) or 0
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
					profile.MaxDifficulty = math.clamp(math.floor(tonumber(data.MaxDifficulty) or 1), 1, #Config.Difficulty.Levels)
					profile.Difficulty = math.clamp(math.floor(tonumber(data.Difficulty) or 1), 1, profile.MaxDifficulty)
					if data.Mode == "normal" or data.Mode == "daily" or data.Mode == "endless" then
						profile.Mode = data.Mode
					end
					profile.Challenges = cleanMap(data.Challenges, "boolean")
					profile.Mastery = cleanMap(data.Mastery, "number")
					profile.Bestiary = cleanMap(data.Bestiary, "number")
					profile.Affixes = cleanMap(data.Affixes, "number")
					profile.TotalKills = tonumber(data.TotalKills) or 0
					profile.Wins = cleanMap(data.Wins, "number")
					profile.BestEndlessWave = tonumber(data.BestEndlessWave) or 0
					profile.Quests = cleanQuests(data.Quests)
					profile.LastWinDay = tonumber(data.LastWinDay) or 0
					profile.DailyDay = tonumber(data.DailyDay) or 0
					profile.DailyWaveBest = tonumber(data.DailyWaveBest) or 0
					profile.DailyWaveBestDay = tonumber(data.DailyWaveBestDay) or 0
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
	-- Copie profonde : la sauvegarde part en différé, le profil peut changer entre-temps
	local data = HttpService:JSONDecode(HttpService:JSONEncode(profile))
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

-- Profil modifiable (Meta.luau) ; nil tant qu'il n'est pas chargé
function Profiles.get(player: Player): Profile?
	return profiles[player]
end

function Profiles.hasChallenge(player: Player, id: string): boolean
	local profile = profiles[player]
	return profile ~= nil and profile.Challenges[id] == true
end

-- Niveau de maîtrise pour une XP donnée (0 = aucun)
function Profiles.masteryLevelFor(xp: number): number
	local level = 0
	for index, needed in Config.Mastery.Levels do
		if xp >= needed then
			level = index
		end
	end
	return level
end

function Profiles.masteryLevel(player: Player, character: string): number
	local profile = profiles[player]
	return Profiles.masteryLevelFor(if profile then profile.Mastery[character] or 0 else 0)
end

function Profiles.maxDifficulty(player: Player): number
	local profile = profiles[player]
	return if profile then profile.MaxDifficulty else 1
end

-- Derniers réglages choisis (présélectionnés à la partie suivante)
function Profiles.setRunChoice(player: Player, mode: string, difficulty: number)
	local profile = profiles[player]
	if profile and (profile.Mode ~= mode or profile.Difficulty ~= difficulty) then
		profile.Mode = mode
		profile.Difficulty = difficulty
		publish(player, profile)
	end
end

-- Fin de partie : pièces gagnées et records. Republie et sauvegarde aussitôt.
-- (Meta.luau a déjà ajouté au profil les défis, quêtes, maîtrise… de la partie.)
function Profiles.recordRun(player: Player, coins: number, time: number, cleared: number, kills: number, level: number)
	local profile = profiles[player]
	if not profile then
		return
	end
	profile.Coins += coins
	profile.BestWave = math.max(profile.BestWave, cleared)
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
	if rank >= perk.Max or (perk.Unlock and not profile.Challenges[perk.Unlock]) then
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
