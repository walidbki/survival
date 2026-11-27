-- Événements pendant la partie (Config.Events), côté serveur : ruée vers l'or, essaim, nuit,
-- sanctuaire, chasse. Chacun est le thème d'une vague (Config.Run.Waves, champ Event) :
-- Combat.server.luau appelle Events.start au début de la vague et Events.endWave quand les
-- apparitions s'arrêtent (sanctuaire / chasse pas finis = ratés).
--
-- Combat.server.luau appelle Events.update à chaque tick et lit spawnWeights / spawnMult /
-- maxAliveMult pour ses apparitions ; Events.onKill à chaque mort.
--
-- Attributs du workspace pour l'interface (EventVisuals.client.luau, RunUI) :
--   RunEvent (Id de l'événement en cours, nil sinon), RunEventEnds (temps de partie de la fin),
--   ShrineX / ShrineZ / ShrineRadius / ShrineProgress (0..1) pendant un sanctuaire,
--   HuntId (id réseau du slime doré à attraper) pendant une chasse.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local Run = require(script.Parent.Run)
local Pickups = require(script.Parent.Pickups)
local Meta = require(script.Parent.Meta)

local cfg = Config.Events

export type Context = {
	spawnHunt: (position: Vector3, healthMult: number, speed: number) -> any,
	despawn: (enemy: any) -> (),
	spawnPositionAround: (around: Vector3, minDistance: number, maxDistance: number) -> Vector3,
}

local Events = {}

local ctx: Context
local active: any = nil -- entrée de Config.Events.List en cours
local endsAt = 0
local shrine: { position: Vector3, progress: number }? = nil
local hunted: any = nil -- ennemi de la chasse
local huntedId = 0

function Events.init(context: Context)
	ctx = context
end

local function clearAttributes()
	for _, name in { "RunEvent", "RunEventEnds", "ShrineX", "ShrineZ", "ShrineRadius", "ShrineProgress", "HuntId" } do
		workspace:SetAttribute(name, nil)
	end
end

local function finish(success: boolean)
	local event = active
	if not event then
		return
	end
	active = nil
	Trace.mark(string.format("événement %s terminé (%s)", event.Id, if success then "réussi" else "raté"))
	if success then
		Meta.note(nil, "events", 1)
	end
	if event.Id == "shrine" and not success then
		Run.announce("Le sanctuaire s'éteint…", "event")
	elseif event.Id == "hunt" then
		if success then
			Run.announce("Chasse réussie ! Ramasse le coffre", "chest")
		else
			Run.announce("Le slime doré s'est échappé…", "event")
			if hunted and not hunted.dead and hunted.id == huntedId then
				ctx.despawn(hunted)
			end
		end
	end
	shrine = nil
	hunted = nil
	clearAttributes()
end

local function start(event, roots: { BasePart })
	active = event
	local time = Run.getTime()
	-- Durée de l'événement ; il s'arrête aussi avec les apparitions de la vague (endWave)
	endsAt = time + event.Duration
	workspace:SetAttribute("RunEvent", event.Id)
	workspace:SetAttribute("RunEventEnds", math.floor(endsAt))
	Run.announce(event.Title, "event")
	Trace.mark("événement : " .. event.Id)
	local root = roots[math.random(#roots)]
	if event.Id == "shrine" then
		local position = ctx.spawnPositionAround(root.Position, event.Distance[1], event.Distance[2])
		shrine = { position = position, progress = 0 }
		workspace:SetAttribute("ShrineX", position.X)
		workspace:SetAttribute("ShrineZ", position.Z)
		workspace:SetAttribute("ShrineRadius", event.Radius)
		workspace:SetAttribute("ShrineProgress", 0)
	elseif event.Id == "hunt" then
		local position = ctx.spawnPositionAround(root.Position, 22, 30)
		hunted = ctx.spawnHunt(position, event.HealthMult, event.Speed)
		huntedId = hunted.id
		workspace:SetAttribute("HuntId", huntedId)
	end
end

local function pick(wave: number)
	local total = 0
	local eligible = {}
	for _, event in cfg.List do
		if wave >= (event.MinWave or 0) then
			table.insert(eligible, event)
			total += event.Weight
		end
	end
	local roll = math.random() * total
	for _, event in eligible do
		roll -= event.Weight
		if roll <= 0 then
			return event
		end
	end
	return eligible[1]
end

function Events.update(dt: number, roots: { BasePart })
	if #roots == 0 then
		return
	end
	local time = Run.getTime()
	if active then
		if active.Id == "shrine" and shrine then
			-- Un joueur dans le cercle fait avancer la canalisation
			for _, root in roots do
				local p = root.Position
				if (Vector3.new(p.X, 0, p.Z) - shrine.position).Magnitude <= active.Radius then
					shrine.progress = math.min(1, shrine.progress + dt / active.Channel)
					workspace:SetAttribute("ShrineProgress", math.floor(shrine.progress * 100) / 100)
					break
				end
			end
			if shrine.progress >= 1 then
				Pickups.spawn("chest", shrine.position, 1)
				Meta.note(nil, "shrines", 1)
				Run.announce("Sanctuaire activé ! Ramasse le coffre", "chest")
				finish(true)
				return
			end
		end
		if time >= endsAt then
			-- Ruée, essaim, nuit : réussis si on y survit ; sanctuaire et chasse : ratés
			finish(active.Id ~= "shrine" and active.Id ~= "hunt")
		end
		return
	end
	-- Test (Studio) : workspace:SetAttribute("DebugEvent", "shrine") lance cet événement
	local forced = if RunService:IsStudio() then workspace:GetAttribute("DebugEvent") else nil
	if type(forced) == "string" then
		workspace:SetAttribute("DebugEvent", nil)
		Events.start(forced, roots)
	end
end

-- Début de vague : lance l'événement `id` (Id de Config.Events, ou "random")
function Events.start(id: string, roots: { BasePart })
	if active or #roots == 0 then
		return
	end
	if id == "random" then
		start(pick(Run.getWave()), roots)
		return
	end
	for _, event in cfg.List do
		if event.Id == id then
			start(event, roots)
			return
		end
	end
end

-- Fin des apparitions de la vague : l'événement s'arrête (réussi s'il ne demandait que de survivre)
function Events.endWave()
	if active then
		finish(active.Id ~= "shrine" and active.Id ~= "hunt")
	end
end

function Events.onKill(enemy)
	if active and active.Id == "hunt" and enemy == hunted and enemy.id == huntedId then
		Pickups.spawn("chest", enemy.position, 1)
		finish(true)
	end
end

-- Partie perdue / gagnée pendant un événement : on le referme sans annonce
function Events.stop()
	active = nil
	shrine = nil
	hunted = nil
	clearAttributes()
end

function Events.reset()
	Events.stop()
end

-- Variantes à faire apparaître pendant l'événement (nil = celles de la vague)
function Events.spawnWeights(waveWeights: { [string]: number }): { [string]: number }
	if not active then
		return waveWeights
	end
	if active.Id == "goldRush" then
		local weights, total = {}, 0
		for name, weight in waveWeights do
			weights[name] = weight * 0.6
			total += weight
		end
		weights.gold = (weights.gold or 0) + total * 0.4
		return weights
	elseif active.Id == "swarm" then
		return { red = 100 }
	end
	return waveWeights
end

-- Apparitions plus fréquentes
function Events.spawnMult(): number
	if not active then
		return 1
	end
	if active.Id == "swarm" then
		return 1.7
	elseif active.Id == "goldRush" then
		return 1.3
	elseif active.Id == "shrine" then
		return active.SpawnBoost
	end
	return 1
end

function Events.maxAliveMult(): number
	if active and (active.Id == "swarm" or active.Id == "shrine") then
		return 1.4
	end
	return 1
end

function Events.isHunted(enemy): boolean
	return hunted ~= nil and enemy == hunted and enemy.id == huntedId
end

return Events
