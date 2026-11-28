-- Progression des joueurs pendant une partie, côté serveur (autorité, guide §5.3) :
-- XP, niveaux, bonus choisis, stats qui en découlent, vie, coffres.
--
-- Tout ce que le client affiche est copié dans des attributs du Player, répliqués
-- automatiquement : Level, Xp, XpToNext, Health, Dead, chaque stat de Config.PlayerStats,
-- UpgradeChoices = "niveau|id1,id2,id3" tant qu'un choix est en attente ("" sinon),
-- ChestRewards = "n|id1,id2" tant qu'un coffre est ouvert ("" sinon),
-- Character = personnage joué, CharacterPick = true tant que l'écran de choix du
-- personnage est ouvert (au début de chaque partie ; le jeu est en pause comme pour les cartes).
-- L'interface suit ces attributs : si le serveur attend un choix, les cartes sont
-- forcément affichées (pas de message ponctuel qui pourrait être manqué).
-- Le client renvoie son choix (Remotes.ChooseUpgrade), accepté seulement s'il
-- fait partie des cartes tirées, et ferme le coffre (Remotes.CloseChest).
--
-- Au début de chaque partie (reset), les stats repartent de Config.PlayerStats, modifiées
-- par le personnage choisi (Config.Characters), plus les bonus permanents de la boutique
-- (Profiles.applyPerks). Seuls les bonus communs et ceux du personnage sont tirés.
-- Choix du personnage : Remotes.ChooseCharacter(id), accepté seulement pendant l'écran de choix.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local Profiles = require(script.Parent.Profiles)
local RunMods = require(script.Parent.RunMods)

local progressCfg = Config.Progression
local playerCfg = Config.Player
local chooseRemote = ReplicatedStorage.Remotes.ChooseUpgrade :: RemoteEvent
local closeChestRemote = ReplicatedStorage.Remotes.CloseChest :: RemoteEvent
local chooseCharacterRemote = ReplicatedStorage.Remotes.ChooseCharacter :: RemoteEvent
-- Actions sur les cartes : ("reroll") | ("skip") | ("banish", id)
local cardActionRemote = ReplicatedStorage.Remotes.CardAction :: RemoteEvent

type State = {
	character: string, -- Id dans Config.Characters
	picking: boolean, -- écran de choix du personnage ouvert
	level: number,
	xp: number,
	stats: { [string]: number },
	taken: { [string]: number }, -- id du bonus -> nombre de fois pris
	banished: { [string]: boolean }, -- cartes bannies pour la partie
	pendingLevels: number, -- niveaux gagnés dont le bonus n'est pas encore choisi
	choices: { string }?, -- cartes affichées en ce moment
	choiceLevel: number, -- niveau correspondant aux cartes affichées
	health: number,
	dead: boolean,
	hurtUntil: number, -- invulnérable jusqu'à (os.clock)
	chest: { string }?, -- bonus du coffre affiché en ce moment (déjà appliqués)
	chestCount: number, -- numéro du dernier coffre (distingue deux coffres identiques)
	pendingChests: number,
}

local Progression = {}

local states: { [Player]: State } = {}
local frozen = false -- partie terminée : plus personne ne bouge

local upgradesById = {}
for _, upgrade in Config.Upgrades do
	upgradesById[upgrade.Id] = upgrade
end

function Progression.xpToNext(level: number): number
	local n = level - 1
	return math.round(progressCfg.XpBase + progressCfg.XpGrowth * n + progressCfg.XpGrowthSquared * n * n)
end

local function isWaiting(state: State): boolean
	return state.picking or state.choices ~= nil or state.chest ~= nil
end

local function applyWalkSpeed(player: Player, state: State)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- Immobile pendant le choix des cartes / le coffre (le jeu est en pause), mort ou fin de partie
		local stopped = (progressCfg.PauseWhileChoosing and isWaiting(state)) or state.dead or frozen
		humanoid.WalkSpeed = if stopped then 0 else state.stats.MoveSpeed
	end
end

local function publishHealth(player: Player, state: State)
	player:SetAttribute("Health", math.round(state.health * 10) / 10)
end

local function publish(player: Player, state: State)
	player:SetAttribute("Level", state.level)
	player:SetAttribute("Xp", state.xp)
	player:SetAttribute("XpToNext", Progression.xpToNext(state.level))
	for name, value in state.stats do
		player:SetAttribute(name, value)
	end
	-- Nombre de fois où chaque bonus a été pris (affiché sur les cartes)
	for _, upgrade in Config.Upgrades do
		player:SetAttribute("Up_" .. upgrade.Id, state.taken[upgrade.Id])
	end
	local choices = state.choices
	player:SetAttribute(
		"UpgradeChoices",
		if choices then state.choiceLevel .. "|" .. table.concat(choices, ",") else ""
	)
	local chest = state.chest
	player:SetAttribute("ChestRewards", if chest then state.chestCount .. "|" .. table.concat(chest, ",") else "")
	-- Cartes et coffres en attente (montrés l'un après l'autre)
	player:SetAttribute("PendingCards", state.pendingLevels + state.pendingChests)
	player:SetAttribute("Dead", state.dead)
	player:SetAttribute("Character", state.character)
	player:SetAttribute("CharacterPick", state.picking)
	publishHealth(player, state)
	applyWalkSpeed(player, state)
end

-- Bonus encore disponible : pas au maximum, bonus requis pris, et pour une évolution,
-- tous les bonus de RequiresMax au maximum
local function isAvailable(player: Player, state: State, upgrade): boolean
	local taken = state.taken
	if upgrade.Character and upgrade.Character ~= state.character then
		return false
	end
	if state.banished[upgrade.Id] then
		return false
	end
	-- Carte débloquée par un défi
	if upgrade.Unlock and not Profiles.hasChallenge(player, upgrade.Unlock) then
		return false
	end
	if (taken[upgrade.Id] or 0) >= upgrade.Max then
		return false
	end
	if upgrade.Requires and (taken[upgrade.Requires] or 0) == 0 then
		return false
	end
	if upgrade.RequiresMax then
		for _, id in upgrade.RequiresMax do
			local required = upgradesById[id]
			if not required or (taken[id] or 0) < required.Max then
				return false
			end
		end
	end
	return true
end

-- Tire jusqu'à `count` bonus différents parmi ceux disponibles ; les évolutions passent d'abord.
-- withCurse : une malédiction peut remplacer la dernière carte (cartes de niveau seulement).
-- exclude : ids à ne pas tirer (cartes déjà affichées, pour un bannissement).
local function drawChoices(player: Player, state: State, count: number, withCurse: boolean?, exclude: { string }?): { string }
	local evolutions, others, curses = {}, {}, {}
	for _, upgrade in Config.Upgrades do
		if exclude and table.find(exclude, upgrade.Id) then
			continue
		end
		if isAvailable(player, state, upgrade) then
			if upgrade.Kind == "evolution" then
				table.insert(evolutions, upgrade.Id)
			elseif upgrade.Kind == "curse" then
				table.insert(curses, upgrade.Id)
			else
				table.insert(others, upgrade.Id)
			end
		end
	end
	local choices = {}
	while #choices < count and #evolutions > 0 do
		table.insert(choices, table.remove(evolutions, math.random(#evolutions)))
	end
	while #choices < count and #others > 0 do
		table.insert(choices, table.remove(others, math.random(#others)))
	end
	local cursesCfg = Config.Curses
	if withCurse and #curses > 0 and (state.level - state.pendingLevels + 1) >= cursesCfg.MinLevel and math.random() < cursesCfg.Chance then
		local curse = curses[math.random(#curses)]
		if #choices >= count and #choices > 1 then
			choices[#choices] = curse
		elseif #choices < count then
			table.insert(choices, curse)
		end
	end
	return choices
end

-- Cartes proposées à chaque niveau (moins au danger « Choix restreint »)
local function choiceCount(): number
	return math.max(1, progressCfg.ChoiceCount - RunMods.get("CardsLess"))
end

local function applyUpgrade(state: State, upgrade)
	local stats = state.stats
	if upgrade.Add then
		stats[upgrade.Stat] += upgrade.Add
		if upgrade.Stat == "MaxHealth" then
			state.health += upgrade.Add -- les PV gagnés sont aussi rendus
		end
	end
	if upgrade.Mult then
		stats[upgrade.Stat] *= upgrade.Mult
	end
	for _, effect in upgrade.Effects or {} do
		if effect.Add then
			stats[effect.Stat] += effect.Add
		end
		if effect.Mult then
			stats[effect.Stat] *= effect.Mult
		end
	end
	-- PV max réduits (malédiction) : les PV actuels suivent
	state.health = math.min(state.health, stats.MaxHealth)
	if upgrade.Kind == "curse" then
		RunMods.addCurse(upgrade)
	end
	state.taken[upgrade.Id] = (state.taken[upgrade.Id] or 0) + 1
end

local function rollChestCount(): number
	local total = 0
	for _, entry in progressCfg.ChestRewards do
		total += entry.Weight
	end
	local roll = math.random() * total
	for _, entry in progressCfg.ChestRewards do
		roll -= entry.Weight
		if roll <= 0 then
			return entry.Count
		end
	end
	return 1
end

-- Ouvre le prochain coffre en attente, sinon prépare les cartes du prochain niveau
local function offerNext(player: Player, state: State)
	if isWaiting(state) or state.dead then
		return
	end
	while state.pendingChests > 0 do
		state.pendingChests -= 1
		local rewards = drawChoices(player, state, rollChestCount())
		if #rewards > 0 then
			-- Les bonus du coffre sont appliqués tout de suite ; l'écran ne fait que les montrer
			for _, id in rewards do
				applyUpgrade(state, upgradesById[id])
			end
			state.chestCount += 1
			state.chest = rewards
			Trace.mark("coffre ouvert : " .. table.concat(rewards, ",") .. " — jeu en pause")
			return
		end
	end
	if state.pendingLevels <= 0 then
		return
	end
	local choices = drawChoices(player, state, choiceCount(), true)
	if #choices == 0 then
		state.pendingLevels = 0 -- tous les bonus sont au max
		return
	end
	state.choices = choices
	state.choiceLevel = state.level - state.pendingLevels + 1
	Trace.mark(string.format("cartes proposées (niveau %d) : %s — jeu en pause", state.choiceLevel, table.concat(choices, ",")))
end

local function newState(player: Player, characterId: string, picking: boolean): State
	local character = Config.getCharacter(characterId) or Config.getCharacter(Config.DefaultCharacter)
	local stats = table.clone(Config.PlayerStats)
	for name, value in character.Stats or {} do
		stats[name] = value
	end
	for name, mult in character.StatsMult or {} do
		stats[name] *= mult
	end
	Profiles.applyPerks(player, stats, character.Id)
	-- Maîtrise du personnage : dégâts en plus
	stats.DamageMult *= 1 + Config.Mastery.DamagePerLevel * Profiles.masteryLevel(player, character.Id)
	-- Modificateurs de la partie (défi du jour)
	stats.MaxHealth *= RunMods.get("PlayerHealth")
	stats.XpMultiplier *= RunMods.get("PlayerXp")
	return {
		character = character.Id,
		picking = picking,
		level = 1,
		xp = 0,
		stats = stats,
		taken = {},
		banished = {},
		pendingLevels = 0,
		choices = nil,
		choiceLevel = 0,
		health = stats.MaxHealth,
		dead = false,
		hurtUntil = 0,
		chest = nil,
		chestCount = 0,
		pendingChests = 0,
	}
end

local function onPlayerAdded(player: Player)
	-- Les bonus permanents viennent du profil : on l'attend (au plus 15 s)
	Profiles.waitLoaded(player, 15)
	if not player.Parent then
		return
	end
	local state = newState(player, Profiles.getCharacter(player), true)
	states[player] = state
	publish(player, state)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid")
		local current = states[player]
		if current then
			applyWalkSpeed(player, current)
		end
	end)
	if player.Character then
		applyWalkSpeed(player, state)
	end
end

chooseRemote.OnServerEvent:Connect(function(player: Player, upgradeId: unknown)
	local state = states[player]
	if not state or not state.choices or type(upgradeId) ~= "string" then
		return
	end
	-- Validation : seules les cartes proposées sont acceptées
	if not table.find(state.choices, upgradeId) then
		return
	end
	applyUpgrade(state, upgradesById[upgradeId])
	Trace.mark(player.Name .. " choisit " .. upgradeId)
	state.choices = nil
	state.pendingLevels -= 1
	offerNext(player, state)
	publish(player, state)
end)

-- Relancer / passer / bannir (charges : stats Rerolls, Skips, Banishes)
cardActionRemote.OnServerEvent:Connect(function(player: Player, action: unknown, upgradeId: unknown)
	local state = states[player]
	local choices = state and state.choices
	if not state or not choices then
		return
	end
	local stats = state.stats
	if action == "reroll" and stats.Rerolls >= 1 then
		local fresh = drawChoices(player, state, choiceCount(), true)
		if #fresh == 0 then
			return
		end
		stats.Rerolls -= 1
		state.choices = fresh
		Trace.mark(player.Name .. " relance les cartes")
	elseif action == "skip" and stats.Skips >= 1 then
		stats.Skips -= 1
		state.health = math.min(stats.MaxHealth, state.health + stats.MaxHealth * Config.CardActions.SkipHeal * RunMods.get("Healing"))
		state.choices = nil
		state.pendingLevels -= 1
		Trace.mark(player.Name .. " passe les cartes")
		offerNext(player, state)
	elseif action == "banish" and stats.Banishes >= 1 and type(upgradeId) == "string" then
		local index = table.find(choices, upgradeId)
		if not index then
			return
		end
		stats.Banishes -= 1
		state.banished[upgradeId] = true
		-- La carte bannie est remplacée par une autre (pas une de celles déjà affichées)
		local replacement = drawChoices(player, state, 1, false, choices)
		if replacement[1] then
			choices[index] = replacement[1]
		else
			table.remove(choices, index)
		end
		-- Nouvelle table : la valeur de l'attribut change, l'interface redessine les cartes
		state.choices = table.clone(choices)
		if #state.choices == 0 then
			state.choices = nil
			state.pendingLevels -= 1
			offerNext(player, state)
		end
		Trace.mark(player.Name .. " bannit " .. upgradeId)
	else
		return
	end
	publish(player, state)
end)

-- Personnage, et pour le premier joueur du serveur, réglages de la partie :
-- options = { mode = "normal" | "daily" | "endless", difficulty = n }
chooseCharacterRemote.OnServerEvent:Connect(function(player: Player, characterId: unknown, options: unknown)
	local state = states[player]
	if not state or not state.picking or type(characterId) ~= "string" then
		return
	end
	-- Réglages de la partie (validés : danger débloqué, mode Sans fin débloqué)
	local isLeader = Players:GetPlayers()[1] == player
	if isLeader and not RunMods.locked and type(options) == "table" then
		local mode = (options :: any).mode
		local difficulty = tonumber((options :: any).difficulty) or 1
		if mode ~= "daily" and mode ~= "endless" then
			mode = "normal"
		end
		if mode == "endless" and not Profiles.hasChallenge(player, "win1") then
			mode = "normal"
		end
		difficulty = math.clamp(math.floor(difficulty), 1, Profiles.maxDifficulty(player))
		RunMods.setup(mode, difficulty)
		Profiles.setRunChoice(player, mode, difficulty)
		Trace.mark(string.format("partie : mode %s, danger %d", mode, RunMods.difficulty))
	end
	-- Défi du jour : personnage imposé
	if RunMods.mode == "daily" then
		characterId = RunMods.dailyRules(RunMods.today()).character
	end
	-- Validation : personnage existant et jouable
	local character = Config.getCharacter(characterId :: string)
	if not character or not character.Ready then
		return
	end
	-- Rien n'a encore été joué (pause depuis le début) : on repart d'un état neuf
	local fresh = newState(player, character.Id, false)
	states[player] = fresh
	Profiles.setCharacter(player, character.Id)
	Trace.mark(player.Name .. " joue " .. character.Id)
	publish(player, fresh)
end)

closeChestRemote.OnServerEvent:Connect(function(player: Player)
	local state = states[player]
	if not state or not state.chest then
		return
	end
	state.chest = nil
	offerNext(player, state)
	publish(player, state)
end)

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerRemoving:Connect(function(player)
	states[player] = nil
end)

---------------------------------------------------------------------------
-- API pour Combat.server.luau et Run.luau
---------------------------------------------------------------------------

function Progression.addXp(player: Player, amount: number)
	local state = states[player]
	if not state or state.dead then
		return
	end
	state.xp += amount
	while state.xp >= Progression.xpToNext(state.level) do
		state.xp -= Progression.xpToNext(state.level)
		state.level += 1
		state.pendingLevels += 1
		Trace.mark(player.Name .. " passe niveau " .. state.level)
	end
	offerNext(player, state)
	publish(player, state)
end

-- XP d'une gemme ramassée, multipliée par la stat XpMultiplier du joueur
function Progression.addGemXp(player: Player, value: number)
	local state = states[player]
	if state then
		Progression.addXp(player, value * state.stats.XpMultiplier)
	end
end

-- Coffre ramassé : ouvert tout de suite, ou après les cartes en cours
function Progression.queueChest(player: Player)
	local state = states[player]
	if not state or state.dead then
		return
	end
	state.pendingChests += 1
	offerNext(player, state)
	publish(player, state)
end

-- Coup reçu. Renvoie "hit", "revived", "died", ou nil si ignoré (invulnérable, déjà mort).
function Progression.damage(player: Player, amount: number): string?
	local state = states[player]
	if not state or state.dead or frozen then
		return nil
	end
	local now = os.clock()
	if now < state.hurtUntil then
		return nil
	end
	-- Test (Studio) : workspace:SetAttribute("DebugGodMode", true) rend invincible
	if RunService:IsStudio() and workspace:GetAttribute("DebugGodMode") then
		return nil
	end
	state.health -= amount * state.stats.DamageTakenMult
	state.hurtUntil = now + playerCfg.HurtInvulnerability
	if state.health > 0 then
		publishHealth(player, state)
		return "hit"
	end
	if state.stats.Revives >= 1 then
		state.stats.Revives -= 1
		state.health = state.stats.MaxHealth * playerCfg.ReviveHealth
		state.hurtUntil = now + playerCfg.ReviveInvulnerability
		Trace.mark(player.Name .. " ressuscite")
		publish(player, state)
		return "revived"
	end
	state.health = 0
	state.dead = true
	-- Les cartes / coffre en attente sont abandonnés
	state.choices = nil
	state.chest = nil
	Trace.mark(player.Name .. " est mort")
	publish(player, state)
	return "died"
end

function Progression.heal(player: Player, amount: number)
	local state = states[player]
	if not state or state.dead then
		return
	end
	state.health = math.min(state.health + amount * RunMods.get("Healing"), state.stats.MaxHealth)
	publishHealth(player, state)
end

-- Bonus donné hors cartes (marchand de pause) : même format qu'un bonus de Config.Upgrades
-- (Id, Stat, Add / Mult, Effects). Renvoie false si le joueur ne peut pas le recevoir.
function Progression.applyBonus(player: Player, bonus): boolean
	local state = states[player]
	if not state or state.dead then
		return false
	end
	applyUpgrade(state, bonus)
	publish(player, state)
	return true
end

-- Nombre de bonus d'un genre pris pendant la partie ("evolution", "curse")
function Progression.countTaken(player: Player, kind: string): number
	local state = states[player]
	local count = 0
	if state then
		for id, n in state.taken do
			local upgrade = upgradesById[id]
			if upgrade and upgrade.Kind == kind then
				count += n
			end
		end
	end
	return count
end

-- Régénération (appelée à chaque tick de simulation)
function Progression.update(dt: number)
	local healing = RunMods.get("Healing")
	for player, state in states do
		local regen = state.stats.Regen * healing
		if regen > 0 and not state.dead and state.health < state.stats.MaxHealth then
			state.health = math.min(state.health + regen * dt, state.stats.MaxHealth)
			publishHealth(player, state)
		end
	end
end

function Progression.isAlive(player: Player): boolean
	local state = states[player]
	return state ~= nil and not state.dead
end

function Progression.getLevel(player: Player): number
	local state = states[player]
	return if state then state.level else 1
end

-- Personnage joué (Id de Config.Characters), nil si l'état n'existe pas encore
function Progression.getCharacter(player: Player): string?
	local state = states[player]
	return state and state.character
end

-- Invulnérable pendant `seconds` (Charge du Chevalier)
function Progression.setInvulnerable(player: Player, seconds: number)
	local state = states[player]
	if state then
		state.hurtUntil = math.max(state.hurtUntil, os.clock() + seconds)
	end
end

function Progression.getStats(player: Player): { [string]: number }?
	local state = states[player]
	return state and state.stats
end

-- Vrai si un joueur est en train de choisir un bonus ou regarde un coffre (jeu en pause)
function Progression.isPaused(): boolean
	if not progressCfg.PauseWhileChoosing then
		return false
	end
	for _, state in states do
		if isWaiting(state) then
			return true
		end
	end
	return false
end

-- Fin de partie : tout le monde s'arrête
function Progression.setFrozen(value: boolean)
	frozen = value
	for player, state in states do
		applyWalkSpeed(player, state)
	end
end

-- Nouvelle partie : stats de départ + bonus permanents
function Progression.reset(player: Player)
	if not states[player] then
		return -- profil encore en chargement : onPlayerAdded créera l'état
	end
	local state = newState(player, states[player].character, true)
	states[player] = state
	publish(player, state)
end

-- Tests (Studio uniquement) :
--   workspace:SetAttribute("DebugAddXp", N) donne N XP à chaque joueur
--   workspace:SetAttribute("DebugChest", true) donne un coffre à chaque joueur
--   workspace:SetAttribute("DebugUpgrade", "id1,id2") applique ces bonus
if RunService:IsStudio() then
	workspace:GetAttributeChangedSignal("DebugAddXp"):Connect(function()
		local amount = workspace:GetAttribute("DebugAddXp")
		if type(amount) == "number" and amount > 0 then
			workspace:SetAttribute("DebugAddXp", nil)
			for player in states do
				Progression.addXp(player, amount)
			end
		end
	end)
	-- workspace:SetAttribute("DebugUpgrade", "charge,whirlwind") applique ces bonus à chaque
	-- joueur, sans conditions (pour tester sorts et évolutions)
	workspace:GetAttributeChangedSignal("DebugUpgrade"):Connect(function()
		local list = workspace:GetAttribute("DebugUpgrade")
		if type(list) ~= "string" or list == "" then
			return
		end
		workspace:SetAttribute("DebugUpgrade", nil)
		for player, state in states do
			for _, id in string.split(list, ",") do
				local upgrade = upgradesById[id]
				if upgrade then
					applyUpgrade(state, upgrade)
				end
			end
			publish(player, state)
		end
	end)
	workspace:GetAttributeChangedSignal("DebugChest"):Connect(function()
		if workspace:GetAttribute("DebugChest") then
			workspace:SetAttribute("DebugChest", nil)
			for player in states do
				Progression.queueChest(player)
			end
		end
	end)
end

return Progression
