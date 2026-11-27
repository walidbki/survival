-- Réglages de la partie en cours, côté serveur : mode (normal, défi du jour, sans fin),
-- niveau de danger (Config.Difficulty) et modificateurs qui en découlent, plus ceux des
-- malédictions prises pendant la partie (cartes Kind = "curse" avec RunMod).
--
-- Module sans dépendance serveur (Run, Progression et Combat le lisent tous).
--
-- Choisis sur l'écran de début de partie (Remotes.ChooseCharacter, 2e argument) par le
-- premier joueur du serveur, tant que la partie n'a pas commencé (RunMods.locked).
--
-- Attributs du workspace pour l'interface :
--   RunMode ("normal" | "daily" | "endless"), RunDifficulty (nombre),
--   RunModifiers (JSON : liste de { t = titre, d = description } des modificateurs actifs),
--   DailyInfo (JSON : règles du défi du jour { day, character, difficulty, modifiers = { ids } }).

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local RunMods = {}

-- Clés additives (les autres sont des multiplicateurs, 1 par défaut)
local ADDITIVE = { CardsLess = true }

RunMods.mode = "normal"
RunMods.difficulty = 1
RunMods.locked = false -- la partie a commencé : plus de changement de réglages

local base: { [string]: number } = {} -- danger + défi du jour
local curses: { [string]: number } = {} -- malédictions de la partie
local activeTitles: { { t: string, d: string } } = {}
local curseTitles: { { t: string, d: string } } = {}

local function combine(into: { [string]: number }, mods: { [string]: any })
	for key, value in mods do
		if type(value) ~= "number" then
			continue
		end
		if ADDITIVE[key] then
			into[key] = (into[key] or 0) + value
		else
			into[key] = (into[key] or 1) * value
		end
	end
end

function RunMods.get(key: string): number
	local default = if ADDITIVE[key] then 0 else 1
	local a = base[key]
	local b = curses[key]
	if ADDITIVE[key] then
		return (a or 0) + (b or 0)
	end
	if a == nil and b == nil then
		return default
	end
	return (a or 1) * (b or 1)
end

---------------------------------------------------------------------------
-- Défi du jour : règles tirées d'après la date (UTC), identiques sur tous les serveurs
---------------------------------------------------------------------------

function RunMods.today(): number
	return os.time() // 86400
end

function RunMods.dailyRules(day: number)
	local rng = Random.new(day * 7919 + 1301)
	local ready = {}
	for _, character in Config.Characters do
		if character.Ready then
			table.insert(ready, character.Id)
		end
	end
	local dailyCfg = Config.Daily
	local pool = table.clone(dailyCfg.Modifiers)
	local modifiers = {}
	for _ = 1, math.min(dailyCfg.ModifierCount, #pool) do
		local index = rng:NextInteger(1, #pool)
		table.insert(modifiers, table.remove(pool, index))
	end
	return {
		day = day,
		character = ready[rng:NextInteger(1, #ready)],
		difficulty = dailyCfg.Difficulties[rng:NextInteger(1, #dailyCfg.Difficulties)],
		modifiers = modifiers,
	}
end

local publishedDay = -1
local function publishDaily()
	local day = RunMods.today()
	if day == publishedDay then
		return
	end
	publishedDay = day
	local rules = RunMods.dailyRules(day)
	local ids = {}
	for _, modifier in rules.modifiers do
		table.insert(ids, modifier.Id)
	end
	workspace:SetAttribute(
		"DailyInfo",
		HttpService:JSONEncode({ day = day, character = rules.character, difficulty = rules.difficulty, modifiers = ids })
	)
end

---------------------------------------------------------------------------
-- Réglages
---------------------------------------------------------------------------

local function publish()
	local list = table.clone(activeTitles)
	for _, entry in curseTitles do
		table.insert(list, entry)
	end
	workspace:SetAttribute("RunMode", RunMods.mode)
	workspace:SetAttribute("RunDifficulty", RunMods.difficulty)
	workspace:SetAttribute("RunModifiers", HttpService:JSONEncode(list))
end

-- Applique un mode et un danger (déjà validés par l'appelant)
function RunMods.setup(mode: string, difficulty: number)
	publishDaily()
	table.clear(base)
	table.clear(activeTitles)
	local levels = Config.Difficulty.Levels
	if mode == "daily" then
		local rules = RunMods.dailyRules(RunMods.today())
		difficulty = rules.difficulty
		for _, modifier in rules.modifiers do
			combine(base, modifier)
			table.insert(activeTitles, { t = modifier.Title, d = modifier.Description })
		end
	end
	difficulty = math.clamp(math.floor(difficulty), 1, #levels)
	for level = 2, difficulty do
		combine(base, levels[level])
		table.insert(activeTitles, { t = levels[level].Title, d = levels[level].Description })
	end
	RunMods.mode = mode
	RunMods.difficulty = difficulty
	publish()
end

-- Malédiction prise pendant la partie (RunMod d'une carte)
function RunMods.addCurse(upgrade)
	if upgrade.RunMod then
		combine(curses, upgrade.RunMod)
	end
	table.insert(curseTitles, { t = upgrade.Title, d = upgrade.Description })
	publish()
end

-- Nouvelle partie : les malédictions disparaissent, le mode et le danger restent présélectionnés
function RunMods.resetRun()
	table.clear(curses)
	table.clear(curseTitles)
	RunMods.locked = false
	RunMods.setup(RunMods.mode, RunMods.difficulty)
end

-- Bonus de pièces de fin de partie (danger, modificateurs)
function RunMods.coinMultiplier(): number
	return (1 + Config.Difficulty.CoinBonusPerLevel * (RunMods.difficulty - 1)) * RunMods.get("CoinMult")
end

RunMods.setup("normal", 1)
task.spawn(function()
	while true do
		task.wait(60)
		publishDaily() -- changement de jour
	end
end)

return RunMods
