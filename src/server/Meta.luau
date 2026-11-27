-- Méta-progression, côté serveur : ce qui se garde d'une partie à l'autre en plus des pièces.
--   * compteurs de la partie (tués, élites, boss, coffres, soins, événements…)
--   * fin de partie : bestiaire, défis (Config.Challenges), quêtes du jour (Config.Quests),
--     maîtrise du personnage (Config.Mastery), danger débloqué, première victoire du jour,
--     défi du jour et son classement (OrderedDataStore).
--
-- Combat / Events / Run appellent onKill et note pendant la partie ; Run.settle appelle
-- finishRun pour chaque joueur, qui modifie le profil (Profiles.get) et renvoie les lignes
-- de récompense affichées sur l'écran de fin. Run enregistre ensuite la partie
-- (Profiles.recordRun : publication + sauvegarde).
--
-- Attribut du workspace : DailyTop (JSON : classement du jour, liste de { n = nom, s = score }).

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local Profiles = require(script.Parent.Profiles)

local Meta = {}

export type RunInfo = {
	victory: boolean,
	time: number,
	wave: number, -- vague atteinte (en cours à la fin de la partie)
	cleared: number, -- vagues terminées
	kills: number,
	level: number,
	character: string,
	difficulty: number,
	mode: string,
	evolutions: number,
	curses: number,
}

export type Reward = { t: string, c: number }

local questsById = {}
for _, quest in Config.Quests.Pool do
	questsById[quest.Id] = quest
end

---------------------------------------------------------------------------
-- Compteurs de la partie
---------------------------------------------------------------------------

type RunStats = {
	kills: number,
	eliteKills: number,
	bossKills: number,
	events: number,
	shrines: number,
	variants: { [string]: number },
	affixes: { [string]: number },
}

local function newRunStats(): RunStats
	return { kills = 0, eliteKills = 0, bossKills = 0, events = 0, shrines = 0, variants = {}, affixes = {} }
end

local run = newRunStats()
local perPlayer: { [Player]: { [string]: number } } = {}

function Meta.resetRun()
	run = newRunStats()
	table.clear(perPlayer)
end

-- Ennemi tué (affix = Id du pouvoir d'élite, ou nil)
function Meta.onKill(variantName: string, affix: string?, isBoss: boolean)
	run.kills += 1
	run.variants[variantName] = (run.variants[variantName] or 0) + 1
	if affix then
		run.eliteKills += 1
		run.affixes[affix] = (run.affixes[affix] or 0) + 1
	end
	if isBoss then
		run.bossKills += 1
	end
end

-- Compteur : par joueur (heals, chests) ou pour la partie (player = nil : events, shrines)
function Meta.note(player: Player?, key: string, amount: number)
	if player then
		local counters = perPlayer[player]
		if not counters then
			counters = {}
			perPlayer[player] = counters
		end
		counters[key] = (counters[key] or 0) + amount
	else
		(run :: any)[key] = ((run :: any)[key] or 0) + amount
	end
end

---------------------------------------------------------------------------
-- Défis : conditions (par Id de Config.Challenges)
---------------------------------------------------------------------------

type Check = (info: RunInfo, counters: { [string]: number }) -> boolean

local checks: { [string]: Check } = {
	win1 = function(info)
		return info.victory
	end,
	winMage = function(info)
		return info.victory and info.character == "mage"
	end,
	winKnight = function(info)
		return info.victory and info.character == "knight"
	end,
	winRanger = function(info)
		return info.victory and info.character == "ranger"
	end,
	diff3 = function(info)
		return info.victory and info.difficulty >= 3
	end,
	diff6 = function(info)
		return info.victory and info.difficulty >= 6
	end,
	diff10 = function(info)
		return info.victory and info.difficulty >= 10
	end,
	kills2000 = function()
		return run.kills >= 2000
	end,
	elites25 = function()
		return run.eliteKills >= 25
	end,
	shrine = function()
		return run.shrines >= 1
	end,
	noHeal = function(info, counters)
		return info.wave >= 8 and (counters.heals or 0) == 0
	end,
	evo3 = function(info)
		return info.evolutions >= 3
	end,
	level30 = function(info)
		return info.level >= 30
	end,
	cursed3 = function(info)
		return info.victory and info.curses >= 3
	end,
	endless20 = function(info)
		return info.mode == "endless" and info.wave >= 20
	end,
	daily = function(info)
		return info.mode == "daily"
	end,
}

---------------------------------------------------------------------------
-- Classement du défi du jour
---------------------------------------------------------------------------

local function today(): number
	return os.time() // 86400
end

local function dailyStore(day: number): OrderedDataStore?
	local ok, result = pcall(function()
		-- (V2 : score en vagues ; l'ancien classement comptait des secondes)
		return DataStoreService:GetOrderedDataStore("SurvivalDailyV2_" .. day)
	end)
	return if ok then result else nil
end

-- Score : vagues terminées, puis ennemis tués pour départager (affiché par HubPanels :
-- score // 10000 = vagues, score % 10000 = tués)
function Meta.dailyScore(cleared: number, kills: number): number
	return math.floor(cleared) * 10000 + math.min(kills, 9999)
end

local nameCache: { [number]: string } = {}
local function nameOf(userId: number): string
	if nameCache[userId] then
		return nameCache[userId]
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local result = if ok and type(name) == "string" then name else "Joueur"
	nameCache[userId] = result
	return result
end

local refreshing = false
local function refreshDailyTop()
	if refreshing then
		return
	end
	refreshing = true
	task.spawn(function()
		local store = dailyStore(today())
		if store then
			local ok, pages = pcall(function()
				return (store :: OrderedDataStore):GetSortedAsync(false, Config.Daily.LeaderboardSize)
			end)
			if ok then
				local list = {}
				for _, entry in (pages :: DataStorePages):GetCurrentPage() do
					local userId = tonumber(string.match(entry.key, "%d+"))
					table.insert(list, { n = if userId then nameOf(userId) else "?", s = entry.value })
				end
				workspace:SetAttribute("DailyTop", HttpService:JSONEncode(list))
			end
		end
		refreshing = false
	end)
end

local function submitDaily(player: Player, score: number)
	local store = dailyStore(today())
	if not store then
		return
	end
	task.spawn(function()
		pcall(function()
			(store :: OrderedDataStore):UpdateAsync("u" .. player.UserId, function(old)
				if type(old) == "number" and old >= score then
					return nil -- pas mieux : rien à écrire
				end
				return score
			end)
		end)
		refreshDailyTop()
	end)
end

task.spawn(function()
	while true do
		refreshDailyTop()
		task.wait(120)
	end
end)

---------------------------------------------------------------------------
-- Fin de partie
---------------------------------------------------------------------------

-- Modifie le profil du joueur et renvoie (pièces gagnées en plus, lignes de récompense,
-- infos de maîtrise pour l'écran de fin)
function Meta.finishRun(player: Player, info: RunInfo): (number, { Reward }, { [string]: number })
	local profile = Profiles.get(player)
	if not profile then
		return 0, {}, {}
	end
	Profiles.refreshQuests(player, profile)
	local counters = perPlayer[player] or {}
	local day = today()
	local lines: { Reward } = {}
	local coins = 0
	local function reward(text: string, amount: number)
		table.insert(lines, { t = text, c = amount })
		coins += amount
	end

	-- Bestiaire et totaux
	for name, n in run.variants do
		profile.Bestiary[name] = (profile.Bestiary[name] or 0) + n
	end
	for id, n in run.affixes do
		profile.Affixes[id] = (profile.Affixes[id] or 0) + n
	end
	profile.TotalKills += run.kills
	if info.victory then
		profile.Wins[info.character] = (profile.Wins[info.character] or 0) + 1
	end

	-- Danger : gagner au plus haut niveau débloqué ouvre le suivant (pas en défi du jour)
	local levels = Config.Difficulty.Levels
	if info.victory and info.mode == "normal" and info.difficulty >= profile.MaxDifficulty and profile.MaxDifficulty < #levels then
		profile.MaxDifficulty = math.min(info.difficulty + 1, #levels)
		reward(string.format("Danger %d débloqué : %s", profile.MaxDifficulty, levels[profile.MaxDifficulty].Title), 0)
	end

	-- Records des modes
	if info.mode == "endless" and info.wave > profile.BestEndlessWave then
		profile.BestEndlessWave = info.wave
		reward("Record en mode Sans fin !", 0)
	end
	if info.victory and profile.LastWinDay ~= day then
		profile.LastWinDay = day
		reward("Première victoire du jour", Config.Quests.FirstWinBonus)
	end
	if info.mode == "daily" then
		local score = Meta.dailyScore(info.cleared, info.kills)
		if profile.DailyWaveBestDay ~= day or score > profile.DailyWaveBest then
			profile.DailyWaveBest = score
			profile.DailyWaveBestDay = day
		end
		if profile.DailyDay ~= day then
			profile.DailyDay = day
			reward("Défi du jour terminé", Config.Daily.Reward)
		end
		submitDaily(player, score)
	end

	-- Quêtes du jour
	local runStats: { [string]: number } = {
		kills = run.kills,
		eliteKills = run.eliteKills,
		bossKills = run.bossKills,
		time = info.time,
		wave = info.wave,
		chests = counters.chests or 0,
		events = run.events,
		wins = if info.victory then 1 else 0,
		curses = info.curses,
		["runs_" .. info.character] = 1,
	}
	local quests = profile.Quests
	for _, id in quests.Ids do
		local quest = questsById[id]
		if not quest or quests.Done[id] then
			continue
		end
		local value = runStats[quest.Stat] or 0
		local progress = quests.Progress[id] or 0
		progress = if quest.Best then math.max(progress, value) else progress + value
		quests.Progress[id] = math.min(progress, quest.Goal)
		if progress >= quest.Goal then
			quests.Done[id] = true
			reward("Quête : " .. quest.Title, quest.Reward)
		end
	end

	-- Défis
	for _, challenge in Config.Challenges do
		local check = checks[challenge.Id]
		if not profile.Challenges[challenge.Id] and check and check(info, counters) then
			profile.Challenges[challenge.Id] = true
			reward("Défi : " .. challenge.Title, challenge.Reward)
			if challenge.Unlocks then
				reward("Débloqué : " .. challenge.Unlocks, 0)
			end
			Trace.mark(player.Name .. " réussit le défi " .. challenge.Id)
		end
	end

	-- Maîtrise du personnage
	local masteryCfg = Config.Mastery
	local gain = math.floor(info.cleared * masteryCfg.XpPerWave + info.kills / masteryCfg.KillsPerXp)
	if info.victory then
		gain += math.floor(masteryCfg.VictoryXp * (1 + masteryCfg.DifficultyXp * (info.difficulty - 1)))
	end
	local before = profile.Mastery[info.character] or 0
	local levelBefore = Profiles.masteryLevelFor(before)
	profile.Mastery[info.character] = before + gain
	local levelAfter = Profiles.masteryLevelFor(before + gain)
	local character = Config.getCharacter(info.character)
	for level = levelBefore + 1, levelAfter do
		reward(string.format("Maîtrise %s niveau %d", if character then character.Title else info.character, level), masteryCfg.CoinsPerLevel)
	end

	profile.Coins += coins
	return coins, lines, { gain = gain, xp = before + gain, level = levelAfter }
end

return Meta
