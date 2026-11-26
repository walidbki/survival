-- Détection des blocages côté serveur (diagnostic), et réception des rapports des clients.
--
-- Un Heartbeat serveur de plus de FRAME_HITCH = le serveur a gelé (simulation, spawns,
-- progression…) : les clients ne reçoivent plus l'état des ennemis pendant ce temps.
-- Les événements Trace serveur des 2 s précédentes sont joints au rapport, qui est aussi
-- envoyé aux clients (panneau LOG, HitchMonitor.client.luau).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local Trace = require(ReplicatedStorage.Shared.Trace)

local FRAME_HITCH = 0.25 -- s
local LOOKBACK = 2 -- s
local MAX_CLIENT_REPORTS = 30 -- par joueur et par session (anti-spam)
local MAX_REPORT_LENGTH = 4000

local reportRemote = ReplicatedStorage.Remotes.HitchReport :: RemoteEvent

Trace.mark("HitchMonitor serveur prêt")

local lastFrame = os.clock()
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	local gap = now - lastFrame
	if gap >= FRAME_HITCH then
		local lines = {
			string.format("[Blocage serveur] image de %.2f s à %.1f s (depuis le démarrage du serveur)", gap, Trace.since(lastFrame)),
			string.format(
				"  Lua %.0f Mo | envoi %.0f kB/s | joueurs %d",
				gcinfo() / 1024,
				Stats.DataSendKbps,
				#Players:GetPlayers()
			),
			"  événements des " .. LOOKBACK .. " s précédentes :",
		}
		for _, e in Trace.between(lastFrame - LOOKBACK, now) do
			table.insert(lines, "  " .. Trace.format(e))
		end
		local text = table.concat(lines, "\n")
		warn(text)
		-- Aussi affiché dans le panneau LOG des joueurs (heure = horloge du serveur)
		reportRemote:FireAllClients(text, gap, Trace.since(lastFrame))
	end
	lastFrame = now
end)

local reportsBy: { [Player]: number } = {}
reportRemote.OnServerEvent:Connect(function(player, text)
	-- Dans Studio, client et serveur écrivent dans la même console : pas de doublon
	if type(text) ~= "string" or RunService:IsStudio() then
		return
	end
	local n = (reportsBy[player] or 0) + 1
	reportsBy[player] = n
	if n > MAX_CLIENT_REPORTS then
		return
	end
	warn(string.format("[Rapport de %s, serveur à %.1f s]\n%s", player.Name, Trace.since(), string.sub(text, 1, MAX_REPORT_LENGTH)))
end)

Players.PlayerRemoving:Connect(function(player)
	reportsBy[player] = nil
end)

Players.PlayerAdded:Connect(function(player)
	Trace.mark("joueur arrivé : " .. player.Name)
	player.CharacterAdded:Connect(function()
		Trace.mark("personnage créé : " .. player.Name)
	end)
end)
