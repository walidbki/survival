-- Déroulement d'une partie, côté serveur : chrono, ennemis tués, pièces ramassées,
-- fin de partie (défaite quand tous les joueurs sont morts, victoire quand le boss final
-- meurt), récompenses et nouvelle partie.
--
-- Attributs pour l'interface :
--   workspace : RunState ("playing" | "victory" | "defeat"), RunTime (secondes entières),
--               RunKills
--   Player    : RunCoins (pièces ramassées pendant la partie),
--               RunSummary (JSON du bilan, posé à la fin de la partie)
-- Remotes : RestartRun (client -> serveur, après la fin), RunAnnounce (serveur -> clients :
-- texte, genre) pour les bandeaux « Horde ! », « Boss ! ».
--
-- Les autres systèmes s'abonnent à la remise à zéro avec Run.onReset.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local Profiles = require(script.Parent.Profiles)
local Progression = require(script.Parent.Progression)

local runCfg = Config.Run
local announceRemote = ReplicatedStorage.Remotes.RunAnnounce :: RemoteEvent
local restartRemote = ReplicatedStorage.Remotes.RestartRun :: RemoteEvent

local Run = {}

local playing = true
local time = 0
local publishedTime = -1
local kills = 0
local killsDirty = true
local runCoins: { [Player]: number } = {}
local resetCallbacks: { () -> () } = {}

workspace:SetAttribute("RunState", "playing")
workspace:SetAttribute("RunTime", 0)
workspace:SetAttribute("RunKills", 0)

function Run.isPlaying(): boolean
	return playing
end

function Run.getTime(): number
	return time
end

-- Les slimes deviennent plus résistants et plus dangereux avec le temps
function Run.healthMult(): number
	return 1 + runCfg.HealthGrowthPerMinute * time / 60
end

function Run.damageMult(): number
	return 1 + runCfg.DamageGrowthPerMinute * time / 60
end

function Run.onReset(callback: () -> ())
	table.insert(resetCallbacks, callback)
end

-- Avance le chrono (appelé par la simulation, seulement quand le jeu n'est pas en pause)
function Run.advance(dt: number)
	time += dt
	local whole = math.floor(time)
	if whole ~= publishedTime then
		publishedTime = whole
		workspace:SetAttribute("RunTime", whole)
	end
end

function Run.addKill()
	kills += 1
	killsDirty = true
end

-- Publie le compteur d'ennemis tués (une fois par tick au plus)
function Run.flush()
	if killsDirty then
		killsDirty = false
		workspace:SetAttribute("RunKills", kills)
	end
end

function Run.addCoins(player: Player, amount: number)
	local stats = Progression.getStats(player)
	local coins = (runCoins[player] or 0) + amount * (if stats then stats.CoinMultiplier else 1)
	runCoins[player] = coins
	player:SetAttribute("RunCoins", math.floor(coins))
end

function Run.announce(text: string, kind: string)
	Trace.mark("annonce : " .. text)
	announceRemote:FireAllClients(text, kind)
end

-- Pièces gagnées et records ; renvoie le bilan affiché sur l'écran de fin
local function settle(player: Player, victory: boolean)
	local stats = Progression.getStats(player)
	local mult = if stats then stats.CoinMultiplier else 1
	local picked = math.floor(runCoins[player] or 0)
	local minutes = math.floor(time / 60)
	local bonus = math.floor(
		(minutes * runCfg.CoinsPerMinute + math.floor(kills / runCfg.KillsPerCoin) + (if victory then runCfg.VictoryBonus else 0))
			* mult
	)
	local level = Progression.getLevel(player)
	local previousBest = player:GetAttribute("BestTime") or 0
	Profiles.recordRun(player, picked + bonus, math.floor(time), kills, level)
	runCoins[player] = 0
	return {
		victory = victory,
		time = math.floor(time),
		kills = kills,
		level = level,
		picked = picked,
		bonus = bonus,
		total = picked + bonus,
		record = math.floor(time) > previousBest,
	}
end

function Run.finish(victory: boolean)
	if not playing then
		return
	end
	playing = false
	Progression.setFrozen(true)
	Trace.mark(if victory then "VICTOIRE" else "partie perdue")
	for _, player in Players:GetPlayers() do
		local summary = settle(player, victory)
		player:SetAttribute("RunSummary", HttpService:JSONEncode(summary))
	end
	Run.flush()
	workspace:SetAttribute("RunState", if victory then "victory" else "defeat")
end

-- Un joueur est mort : fin de partie si plus personne n'est en vie
function Run.checkAllDead()
	if not playing then
		return
	end
	for _, player in Players:GetPlayers() do
		if Progression.isAlive(player) then
			return
		end
	end
	if #Players:GetPlayers() > 0 then
		Run.finish(false)
	end
end

function Run.restart()
	Trace.mark("nouvelle partie")
	playing = true
	time = 0
	publishedTime = -1
	kills = 0
	killsDirty = true
	table.clear(runCoins)
	for _, callback in resetCallbacks do
		callback()
	end
	Progression.setFrozen(false)
	for _, player in Players:GetPlayers() do
		Progression.reset(player)
		player:SetAttribute("RunCoins", 0)
		player:SetAttribute("RunSummary", nil)
		-- Nouveau personnage au point de départ
		task.spawn(function()
			player:LoadCharacter()
		end)
	end
	Run.advance(0)
	Run.flush()
	workspace:SetAttribute("RunState", "playing")
end

restartRemote.OnServerEvent:Connect(function(_player: Player)
	if not playing then
		Run.restart()
	end
end)

Players.PlayerAdded:Connect(function(player)
	player:SetAttribute("RunCoins", 0)
end)

Players.PlayerRemoving:Connect(function(player)
	-- Partie en cours abandonnée : les pièces sont quand même gagnées
	if playing and (runCoins[player] or time > 0) then
		settle(player, false)
	end
	Profiles.release(player)
	runCoins[player] = nil
	task.defer(function()
		if #Players:GetPlayers() == 0 then
			Run.restart() -- serveur vide : la prochaine arrivée commence une partie neuve
		else
			Run.checkAllDead()
		end
	end)
end)

-- Test (Studio uniquement) : workspace:SetAttribute("DebugRunTime", 170) avance le chrono
if RunService:IsStudio() then
	workspace:GetAttributeChangedSignal("DebugRunTime"):Connect(function()
		local value = workspace:GetAttribute("DebugRunTime")
		if type(value) == "number" then
			workspace:SetAttribute("DebugRunTime", nil)
			time = value
			Run.advance(0)
		end
	end)
end

return Run
