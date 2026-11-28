-- Déroulement d'une partie, côté serveur : temps de jeu (interne, pas affiché), vagues, ennemis tués, pièces ramassées,
-- fin de partie (défaite quand tous les joueurs sont morts, victoire quand le boss final
-- meurt), récompenses et nouvelle partie.
--
-- Vagues (Config.Run) : Run garde l'état (numéro, phase) ; Combat.server.luau décide des
-- changements de phase (il connaît les ennemis restants) :
--   "fight" : les Count slimes de la vague apparaissent (pas de limite de temps),
--   "clear" : plus d'apparitions, il faut tuer les survivants,
--   "break" : pause de BreakDuration s (cartes, bouton « Prêt » : Remotes.WaveReady).
--
-- Attributs pour l'interface :
--   workspace : RunState ("playing" | "victory" | "defeat"), RunTime (secondes entières,
--               pour les durées d'événements ; plus affiché comme chrono),
--               RunKills, RunWave (vague en cours), RunPhase ("fight" | "clear" | "break"),
--               RunPhaseLeft (secondes restantes de la pause),
--               RunRemaining (slimes encore à tuer dans la vague : à venir + en vie),
--               RunWaveTotal (plus grand RunRemaining de la vague, pour la jauge)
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
local RunMods = require(script.Parent.RunMods)
local Meta = require(script.Parent.Meta)

local runCfg = Config.Run
local announceRemote = ReplicatedStorage.Remotes.RunAnnounce :: RemoteEvent
local restartRemote = ReplicatedStorage.Remotes.RestartRun :: RemoteEvent
local waveReadyRemote = ReplicatedStorage.Remotes.WaveReady :: RemoteEvent

local Run = {}

local playing = true
local time = 0
local publishedTime = -1
local kills = 0
local killsDirty = true
local runCoins: { [Player]: number } = {}
local resetCallbacks: { () -> () } = {}
local wave = 0 -- 0 = la première vague n'a pas commencé
local phase = "break"
local phaseStart = 0 -- temps de partie au début de la phase
local phaseLength = 0 -- durée affichée de la phase (0 = jusqu'à ce que les survivants soient tués)
local publishedLeft = -1
local wavesCleared = 0
local wavesPaid = 0 -- vagues dont la prime (CoinsPerWave) a déjà été versée à la pause
local readyRequested = false

workspace:SetAttribute("RunState", "playing")
workspace:SetAttribute("RunTime", 0)
workspace:SetAttribute("RunKills", 0)
workspace:SetAttribute("RunWave", 0)
workspace:SetAttribute("RunPhase", "break")

function Run.isPlaying(): boolean
	return playing
end

function Run.getTime(): number
	return time
end

---------------------------------------------------------------------------
-- Vagues
---------------------------------------------------------------------------

function Run.getWave(): number
	return wave
end

function Run.getPhase(): string
	return phase
end

-- Secondes passées dans la phase en cours (temps de partie : arrêté pendant les cartes)
function Run.phaseElapsed(): number
	return time - phaseStart
end

function Run.wavesCleared(): number
	return wavesCleared
end

-- Change de phase. length : durée affichée (pause), 0 sinon.
-- Passer en pause compte la vague comme terminée.
function Run.setPhase(newPhase: string, newWave: number, length: number)
	if newPhase == "break" and newWave > 0 then
		if newWave > wavesCleared then
			-- Prime de vague versée tout de suite : à dépenser chez le marchand de pause,
			-- ou à garder (elle compte alors dans les pièces de fin de partie)
			wavesPaid += 1
			for _, player in Players:GetPlayers() do
				if Progression.isAlive(player) then
					Run.addCoins(player, runCfg.CoinsPerWave * RunMods.coinMultiplier())
				end
			end
		end
		wavesCleared = math.max(wavesCleared, newWave)
	end
	phase = newPhase
	wave = newWave
	phaseStart = time
	phaseLength = length
	publishedLeft = -1
	readyRequested = false
	workspace:SetAttribute("RunWave", wave)
	workspace:SetAttribute("RunPhase", phase)
	workspace:SetAttribute("RunRemaining", nil)
	workspace:SetAttribute("RunWaveTotal", nil)
	Trace.mark(string.format("vague %d : %s", wave, phase))
	Run.advance(0)
end

-- Un joueur a cliqué « Prêt » pendant la pause (lu puis remis à zéro par Combat)
function Run.takeReady(): boolean
	local ready = readyRequested
	readyRequested = false
	return ready
end

-- Slimes encore en vie (affiché pendant "clear")
function Run.setRemaining(count: number)
	if workspace:GetAttribute("RunRemaining") ~= count then
		workspace:SetAttribute("RunRemaining", count)
	end
end

-- Les slimes deviennent plus résistants et plus dangereux à chaque vague (et avec le danger)
function Run.healthMult(): number
	local v = math.max(wave - 1, 0)
	return (1 + runCfg.HealthGrowthPerWave * v + runCfg.HealthGrowthSquared * v * v) * RunMods.get("EnemyHealth")
end

function Run.damageMult(): number
	return (1 + runCfg.DamageGrowthPerWave * math.max(wave - 1, 0)) * RunMods.get("EnemyDamage")
end

-- Pièces données à tous les joueurs (Roi tué en mode Sans fin)
function Run.addCoinsAll(amount: number)
	for _, player in Players:GetPlayers() do
		Run.addCoins(player, amount)
	end
end

function Run.onReset(callback: () -> ())
	table.insert(resetCallbacks, callback)
end

-- Avance le chrono (appelé par la simulation, seulement quand le jeu n'est pas en pause)
function Run.advance(dt: number)
	time += dt
	if time > 0 then
		RunMods.locked = true -- la partie a commencé : mode et danger figés
	end
	local whole = math.floor(time)
	if whole ~= publishedTime then
		publishedTime = whole
		workspace:SetAttribute("RunTime", whole)
	end
	if phaseLength > 0 then
		local left = math.max(0, math.ceil(phaseLength - (time - phaseStart)))
		if left ~= publishedLeft then
			publishedLeft = left
			workspace:SetAttribute("RunPhaseLeft", left)
		end
	elseif publishedLeft ~= -2 then
		publishedLeft = -2
		workspace:SetAttribute("RunPhaseLeft", nil)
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

-- Dépense des pièces de la partie (marchand de pause). Faux s'il n'y en a pas assez.
function Run.spendCoins(player: Player, amount: number): boolean
	local coins = runCoins[player] or 0
	if amount <= 0 or math.floor(coins) < amount then
		return false
	end
	runCoins[player] = coins - amount
	player:SetAttribute("RunCoins", math.floor(coins - amount))
	return true
end

function Run.announce(text: string, kind: string)
	Trace.mark("annonce : " .. text)
	announceRemote:FireAllClients(text, kind)
end

-- Pièces gagnées et records ; renvoie le bilan affiché sur l'écran de fin
local function settle(player: Player, victory: boolean)
	local stats = Progression.getStats(player)
	local mult = (if stats then stats.CoinMultiplier else 1) * RunMods.coinMultiplier()
	local picked = math.floor(runCoins[player] or 0)
	local cleared = if victory then math.max(wavesCleared, runCfg.WaveCount) else wavesCleared
	local bonus = math.floor(
		(math.max(cleared - wavesPaid, 0) * runCfg.CoinsPerWave + math.floor(kills / runCfg.KillsPerCoin) + (if victory then runCfg.VictoryBonus else 0))
			* mult
	)
	local level = Progression.getLevel(player)
	local previousBest = player:GetAttribute("BestWave") or 0
	local whole = math.floor(time)
	-- Défis, quêtes, maîtrise… (pièces en plus déjà ajoutées au profil par Meta)
	local extra, rewards, mastery = Meta.finishRun(player, {
		victory = victory,
		time = whole,
		wave = math.max(wave, 1),
		cleared = cleared,
		kills = kills,
		level = level,
		character = Progression.getCharacter(player) or Config.DefaultCharacter,
		difficulty = RunMods.difficulty,
		mode = RunMods.mode,
		evolutions = Progression.countTaken(player, "evolution"),
		curses = Progression.countTaken(player, "curse"),
	})
	Profiles.recordRun(player, picked + bonus, whole, cleared, kills, level)
	runCoins[player] = 0
	return {
		victory = victory,
		mode = RunMods.mode,
		difficulty = RunMods.difficulty,
		time = whole,
		wave = math.max(wave, 1),
		cleared = cleared,
		kills = kills,
		level = level,
		picked = picked,
		bonus = bonus,
		extra = extra,
		total = picked + bonus + extra,
		record = cleared > previousBest, -- record = vagues terminées
		rewards = rewards,
		mastery = mastery,
		character = Progression.getCharacter(player),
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
	wavesCleared = 0
	wavesPaid = 0
	Run.setPhase("break", 0, 0) -- Combat lance la vague 1 au premier tick
	table.clear(runCoins)
	RunMods.resetRun()
	Meta.resetRun()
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

waveReadyRemote.OnServerEvent:Connect(function(_player: Player)
	if playing and phase == "break" and wave > 0 then
		readyRequested = true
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

-- Test (Studio uniquement) : workspace:SetAttribute("DebugWave", 5) saute au début de cette
-- vague (Combat la lit avec Run.takeDebugWave)
local debugWave: number? = nil
function Run.takeDebugWave(): number?
	local value = debugWave
	debugWave = nil
	return value
end
if RunService:IsStudio() then
	workspace:GetAttributeChangedSignal("DebugWave"):Connect(function()
		local value = workspace:GetAttribute("DebugWave")
		if type(value) == "number" and value >= 1 then
			workspace:SetAttribute("DebugWave", nil)
			debugWave = math.floor(value)
		end
	end)
end

return Run
