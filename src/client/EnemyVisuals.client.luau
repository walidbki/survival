-- Affichage des ennemis (slimes), côté client.
--
-- Guide technique §3.2 et §5.2 : le serveur envoie des positions logiques à
-- basse fréquence (Combat.server.luau) ; ici on crée les modèles localement,
-- on interpole entre les ticks, et on ajoute ce qui est purement visuel :
-- bonds, écrasement/étirement, flash de dégât, effet de mort.
-- Les modèles sont réutilisés (pool) et ne sont pas répliqués.
--
-- Interpolation : chaque état reçu porte son numéro de tick. Le client rejoue
-- les états avec un léger retard (INTERP_DELAY) sur une horloge lissée, ce qui
-- absorbe les irrégularités du réseau et donne une vitesse constante à l'écran.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local EnemyProtocol = require(ReplicatedStorage.Shared.EnemyProtocol)
local EnemyVfx = require(script.Parent.EnemyVfx)
local DamageNumbers = require(script.Parent.DamageNumbers)

local enemyCfg = Config.Enemy
local lodCfg = Config.EnemyLod
local DEATH_POP_TIME = Config.EnemyVfx.DeathPopTime
local SCREEN_SLACK = 1.15 -- marge (15 %) : un slime au bord de l'écran compte comme visible
local localPlayer = Players.LocalPlayer
local frameIndex = 0
local meshCfg = enemyCfg.Mesh
local shadowCfg = enemyCfg.Shadow
local SHADOW_Y = 0.03 -- juste au-dessus du sol (Y = 0) pour éviter le scintillement
local stateRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("EnemyState") :: RemoteEvent

local TICK = 1 / enemyCfg.SimRate
local INTERP_DELAY = TICK * 1.5 -- retard d'affichage (secondes)
local CLOCK_CORRECTION = 2 -- vitesse de recalage de l'horloge (par seconde)
local FLASH_DURATION = 0.1
local FLASH_COLOR = Vector3.new(2.6, 1.7, 0.7) -- teinte multipliée sur la texture (flash orangé)
local NORMAL_COLOR = Vector3.one
local BURN_COLOR = Vector3.new(1.6, 0.75, 0.45) -- slime en feu (sort Phénix)
local BURN_FX_MAX = 80 -- flammes simultanées max (au-delà : seulement la teinte)
local TEX_FIRE = "rbxasset://textures/particles/explosion01_core_main.dds"
local TEX_SPARKS = "rbxasset://textures/particles/fire_sparks_main.dds"
local YAW_OFFSET = math.rad(meshCfg.YawOffset)

local folder = Instance.new("Folder")
folder.Name = "EnemyVisuals"
folder.Parent = workspace

EnemyVfx.init(workspace)

-- Flammes sur un slime en feu : un émetteur par slime brûlant, pris dans une réserve
type BurnFx = { part: Part, flames: ParticleEmitter, sparks: ParticleEmitter }

type Visual = {
	part: BasePart,
	mesh: SpecialMesh,
	shadow: BasePart,
	variant: number, -- index de variante
	variantByte: number, -- octet reçu (variante + pouvoir d'élite, EnemyProtocol)
	baseColor: Vector3, -- teinte normale (variante ou élite)
	aura: BasePart?, -- cercle de protection du Gardien
	baseScale: number, -- échelle du mesh pour la variante
	halfHeight: number,
	-- 3 derniers états reçus (a = plus ancien, c = plus récent), horodatés en ticks
	ta: number, pa: Vector3, ya: number,
	tb: number, pb: Vector3, yb: number,
	tc: number, pc: Vector3, yc: number,
	hopPhase: number,
	flashUntil: number,
	burnUntil: number, -- en feu jusqu'à (os.clock)
	burnFx: BurnFx?,
	colorState: number, -- 0 normal, 1 flash, 2 en feu
	squashing: boolean, -- échelle animée (proche) ou fixe (loin)
	seen: number, -- dernier tick contenant cet ennemi
	renderPos: Vector3, -- dernière position affichée (au sol)
	dieStart: number, -- début de l'animation de mort
}

local visuals: { [number]: Visual } = {}
require(script.Parent.EnemyRegistry).visuals = visuals -- lecture seule pour les autres scripts
local dying: { Visual } = {} -- morts en train de s'écraser avant de retourner au pool
local pool: { Visual } = {}

local latestTick = 0
local latestArrival = 0 -- os.clock() de réception du dernier état
local renderClock: number? = nil -- temps d'affichage, en secondes de ticks

---------------------------------------------------------------------------
-- Création / pooling
---------------------------------------------------------------------------

local createdVisuals = 0
local VISUAL_MILESTONES = { [1] = true, [50] = true, [100] = true, [200] = true, [400] = true, [800] = true }

local function createVisual(): Visual
	createdVisuals += 1
	if VISUAL_MILESTONES[createdVisuals] then
		Trace.mark(string.format("ennemis : %d modèles créés", createdVisuals))
	end
	local part = Instance.new("Part")
	part.Name = "Slime"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false -- remplacée par la fausse ombre ci-dessous

	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.FileMesh
	mesh.MeshId = meshCfg.MeshId
	mesh.Parent = part

	-- Fausse ombre : plaque invisible au sol portant un decal flou sur sa face du dessus
	local shadow = Instance.new("Part")
	shadow.Name = "SlimeShadow"
	shadow.Anchored = true
	shadow.CanCollide = false
	shadow.CanQuery = false
	shadow.CanTouch = false
	shadow.CastShadow = false
	shadow.Transparency = 1

	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = shadowCfg.Texture
	decal.Transparency = shadowCfg.Transparency
	decal.Parent = shadow

	local zero = Vector3.zero
	return {
		part = part,
		mesh = mesh,
		shadow = shadow,
		variant = 0,
		variantByte = 0,
		baseColor = NORMAL_COLOR,
		aura = nil,
		baseScale = 1,
		halfHeight = 0,
		ta = 0, pa = zero, ya = 0,
		tb = 0, pb = zero, yb = 0,
		tc = 0, pc = zero, yc = 0,
		hopPhase = 0,
		flashUntil = 0,
		burnUntil = 0,
		burnFx = nil,
		colorState = 0,
		squashing = false,
		seen = 0,
		renderPos = zero,
		dieStart = 0,
	}
end

local seenVariants: { [number]: boolean } = {} -- premières apparitions, notées dans le journal

-- Cercle de protection du Gardien (Config.Enemy.Behaviors.shield) : disque translucide au sol
local auraPool: { BasePart } = {}
local AURA_RADIUS = enemyCfg.Behaviors.shield.Radius
local AURA_COLOR = Color3.fromRGB(90, 170, 255)

local function takeAura(): BasePart
	local aura = table.remove(auraPool)
	if aura then
		return aura
	end
	local part = Instance.new("Part")
	part.Name = "WardenAura"
	part.Shape = Enum.PartType.Cylinder
	part.Material = Enum.Material.Neon
	part.Color = AURA_COLOR
	part.Transparency = 0.82
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = Vector3.new(0.2, AURA_RADIUS * 2, AURA_RADIUS * 2)
	return part
end

local function dropAura(visual: Visual)
	local aura = visual.aura
	if aura then
		visual.aura = nil
		aura.Parent = nil
		table.insert(auraPool, aura)
	end
end

local function setVariant(visual: Visual, variantByte: number)
	local variantIndex, affix = EnemyProtocol.unpackVariant(variantByte)
	local variant = enemyCfg.Variants[variantIndex] or enemyCfg.Variants[1]
	local affixCfg = Config.Elites.Affixes[affix]
	if not seenVariants[variantByte] then
		seenVariants[variantByte] = true
		Trace.mark("ennemis : première variante « " .. variant.Name .. (if affixCfg then " " .. affixCfg.Id else "") .. " »")
	end
	local width = enemyCfg.Width * variant.Scale * (if affixCfg then Config.Elites.ScaleMult else 1)
	visual.variant = variantIndex
	visual.variantByte = variantByte
	visual.baseScale = width / meshCfg.MeshSize.X
	visual.halfHeight = meshCfg.MeshSize.Y * visual.baseScale / 2
	visual.part.Size = meshCfg.MeshSize * visual.baseScale
	visual.mesh.TextureId = enemyCfg.Textures[variant.Texture or variant.Name] or enemyCfg.Textures.green
	-- Teinte : pouvoir d'élite, sinon celle de la variante (en attendant sa propre texture)
	visual.baseColor = if affixCfg then affixCfg.Tint elseif variant.Tint then variant.Tint else NORMAL_COLOR
	visual.mesh.VertexColor = visual.baseColor
	visual.colorState = 0
	local shadowSize = width * shadowCfg.Size
	visual.shadow.Size = Vector3.new(shadowSize, 0.05, shadowSize)
	if variant.Behavior == "shield" then
		if not visual.aura then
			visual.aura = takeAura()
		end
		;(visual.aura :: BasePart).Parent = folder
	else
		dropAura(visual)
	end
end

local function acquire(id: number, t: number, pos: Vector3, yaw: number, variantByte: number): Visual
	local visual = table.remove(pool) or createVisual()
	setVariant(visual, variantByte)
	visual.ta, visual.pa, visual.ya = t, pos, yaw
	visual.tb, visual.pb, visual.yb = t, pos, yaw
	visual.tc, visual.pc, visual.yc = t, pos, yaw
	visual.renderPos = pos
	visual.hopPhase = (id * 0.618) % 1 * 2 * math.pi -- déterministe : pas de saut en rythme
	visual.flashUntil = 0
	visual.burnUntil = 0
	visual.colorState = 0
	visual.squashing = false
	visual.mesh.VertexColor = visual.baseColor
	visual.mesh.Scale = Vector3.one * visual.baseScale
	visual.part.CFrame = CFrame.new(pos + Vector3.new(0, visual.halfHeight, 0))
	visual.shadow.CFrame = CFrame.new(pos.X, SHADOW_Y, pos.Z)
	visual.part.Parent = folder
	visual.shadow.Parent = folder
	visuals[id] = visual
	return visual
end

---------------------------------------------------------------------------
-- Flammes des slimes en feu
---------------------------------------------------------------------------

local burnFolder = Instance.new("Folder")
burnFolder.Name = "BurnFx"
burnFolder.Parent = folder
local burnPool: { BurnFx } = {}
local burnCount = 0
local PARK = CFrame.new(0, -200, 0)

local function createBurnFx(): BurnFx
	if #burnPool == 0 and burnCount == 0 then
		Trace.mark("ennemis : premières flammes")
	end
	local part = Instance.new("Part")
	part.Name = "Burn"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(2, 1, 2)
	part.CFrame = PARK
	part.Parent = burnFolder
	local flames = Instance.new("ParticleEmitter")
	flames.Texture = TEX_FIRE
	flames.Rate = 16
	flames.Lifetime = NumberRange.new(0.3, 0.55)
	flames.Speed = NumberRange.new(2, 4)
	flames.EmissionDirection = Enum.NormalId.Top
	flames.SpreadAngle = Vector2.new(20, 20)
	flames.Rotation = NumberRange.new(0, 360)
	flames.RotSpeed = NumberRange.new(-120, 120)
	flames.Acceleration = Vector3.new(0, 4, 0)
	flames.LightEmission = 1
	flames.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 240, 180)),
		ColorSequenceKeypoint.new(0.3, Color3.fromRGB(255, 160, 40)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 40, 10)),
	})
	flames.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.6, 0.4),
		NumberSequenceKeypoint.new(1, 1),
	})
	flames.Enabled = false
	flames.Parent = part
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = TEX_SPARKS
	sparks.Rate = 5
	sparks.Lifetime = NumberRange.new(0.4, 0.8)
	sparks.Speed = NumberRange.new(3, 6)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.SpreadAngle = Vector2.new(35, 35)
	sparks.LightEmission = 1
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 220, 140), Color3.fromRGB(255, 90, 20))
	sparks.Size = NumberSequence.new(0.25, 0)
	sparks.Enabled = false
	sparks.Parent = part
	return { part = part, flames = flames, sparks = sparks }
end

local function attachBurn(visual: Visual)
	if visual.burnFx or burnCount >= BURN_FX_MAX then
		return
	end
	local fx = table.remove(burnPool) or createBurnFx()
	burnCount += 1
	local width = visual.halfHeight * 2.4
	fx.flames.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, width * 0.55),
		NumberSequenceKeypoint.new(0.5, width * 0.4),
		NumberSequenceKeypoint.new(1, width * 0.08),
	})
	fx.part.Size = Vector3.new(width * 0.6, 0.5, width * 0.6)
	fx.flames.Enabled = true
	fx.sparks.Enabled = true
	visual.burnFx = fx
end

local function detachBurn(visual: Visual)
	local fx = visual.burnFx
	if not fx then
		return
	end
	visual.burnFx = nil
	fx.flames.Enabled = false
	fx.sparks.Enabled = false
	fx.part.CFrame = PARK
	burnCount -= 1
	table.insert(burnPool, fx)
end

local function recycle(visual: Visual)
	detachBurn(visual)
	dropAura(visual)
	visual.part.Parent = nil
	visual.shadow.Parent = nil
	table.insert(pool, visual)
end

local function release(id: number)
	local visual = visuals[id]
	if visual then
		visuals[id] = nil
		recycle(visual)
	end
end

-- Mort : le slime s'écrase sur place, puis éclate (voir updateDying)
local function startDeath(id: number)
	local visual = visuals[id]
	if visual then
		visuals[id] = nil
		dropAura(visual)
		visual.dieStart = os.clock()
		table.insert(dying, visual)
	end
end

local function updateDying(now: number)
	for i = #dying, 1, -1 do
		local visual = dying[i]
		local t = (now - visual.dieStart) / DEATH_POP_TIME
		if t >= 1 then
			local variant = enemyCfg.Variants[visual.variant] or enemyCfg.Variants[1]
			EnemyVfx.playDeath(visual.renderPos + Vector3.new(0, visual.halfHeight * 0.5, 0), variant.Color, variant.Scale)
			dying[i] = dying[#dying]
			dying[#dying] = nil
			recycle(visual)
		else
			-- S'aplatit et s'élargit
			local s = visual.baseScale
			local flatten = 1 - 0.7 * t
			local widen = 1 + 0.5 * t
			visual.mesh.Scale = Vector3.new(s * widen, s * flatten, s * widen)
			local pos = visual.renderPos
			visual.part.CFrame = CFrame.new(pos.X, visual.halfHeight * flatten, pos.Z) * visual.part.CFrame.Rotation
		end
	end
end

local function flashCharacter(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	local character = player and player.Character
	if character then
		EnemyVfx.flashCharacter(character, 0.15)
	end
end

---------------------------------------------------------------------------
-- Réception de l'état serveur
---------------------------------------------------------------------------

Trace.connect(stateRemote.OnClientEvent, "Ennemis stateRemote", 
	function(
		tick: number,
		state: buffer,
		hitIds: { number },
		deathIds: { number },
		attacks: { number },
		ignites: { number }?,
		damages: { number }?
	)
		if tick <= latestTick then
			return -- état périmé
		end
		latestTick = tick
		latestArrival = os.clock()
		local t = tick * TICK

		-- Chiffres de dégâts (paires id, montant) : avant les morts, tant que l'ennemi tué
		-- a encore sa position affichée
		if damages then
			for i = 1, #damages, 2 do
				DamageNumbers.push(damages[i], damages[i + 1])
			end
		end

		-- Morts d'abord : l'ennemi a déjà disparu de l'état
		for _, id in deathIds do
			startDeath(id)
		end

		EnemyProtocol.decode(state, function(id, x, z, yaw, variantByte)
			local pos = Vector3.new(x, 0, z)
			local visual = visuals[id]
			if not visual then
				visual = acquire(id, t, pos, yaw, variantByte)
			elseif visual.variantByte ~= variantByte then
				setVariant(visual, variantByte)
			end
			-- Décale l'historique : a <- b <- c <- nouvel état
			visual.ta, visual.pa, visual.ya = visual.tb, visual.pb, visual.yb
			visual.tb, visual.pb, visual.yb = visual.tc, visual.pc, visual.yc
			visual.tc, visual.pc, visual.yc = t, pos, yaw
			visual.seen = tick
		end)

		-- Ennemis absents de l'état sans mort annoncée : retirés sans effet
		for id, visual in visuals do
			if visual.seen ~= tick then
				release(id)
			end
		end

		local now = os.clock()
		for _, id in hitIds do
			local visual = visuals[id]
			if visual then
				visual.flashUntil = now + FLASH_DURATION
			end
		end

		for i = 1, #attacks, 2 do
			flashCharacter(attacks[i + 1])
		end

		-- Ennemis enflammés (paires id, durée en dixièmes de seconde)
		if ignites then
			for i = 1, #ignites, 2 do
				local visual = visuals[ignites[i]]
				if visual then
					visual.burnUntil = now + ignites[i + 1] / 10
					attachBurn(visual)
				end
			end
		end
	end
)

---------------------------------------------------------------------------
-- Rendu : interpolation + bonds, à chaque image
---------------------------------------------------------------------------

local function lerpAngle(a: number, b: number, t: number): number
	local delta = (b - a + math.pi) % (2 * math.pi) - math.pi
	return a + delta * t
end

local function segmentAlpha(t0: number, t1: number, r: number): number
	if t1 <= t0 then
		return 1
	end
	return math.clamp((r - t0) / (t1 - t0), 0, 1)
end

local parts: { BasePart } = {}
local cframes: { CFrame } = {}

-- Mesure : temps moyen de cette boucle, publié chaque seconde dans
-- l'attribut RenderMs du dossier EnemyVisuals (visible aussi au MicroProfiler).
local measureTime, measureFrames, measureStart = 0, 0, os.clock()

local function render(dt: number)
	local now = os.clock()

	-- Horloge d'affichage : avance au rythme des images, recalée en douceur
	-- sur (dernier tick reçu + temps écoulé depuis) - retard.
	local target = latestTick * TICK + (now - latestArrival) - INTERP_DELAY
	local clock = renderClock
	if clock == nil or math.abs(target - clock) > 0.5 then
		clock = target -- premier état ou gros décrochage : on se recale d'un coup
	else
		clock += dt
		clock += (target - clock) * math.min(1, dt * CLOCK_CORRECTION)
	end
	renderClock = clock
	local r = clock :: number

	local hopHeight = enemyCfg.HopHeight
	local hopSpeed = enemyCfg.HopRate * math.pi

	table.clear(parts)
	table.clear(cframes)

	-- Niveaux de détail : centre = personnage local, visibilité = écran + marge
	frameIndex += 1
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	-- Test de visibilité calculé à la main (bien moins cher que WorldToViewportPoint)
	local camCFrame = camera.CFrame
	local camPos, camLook, camRight, camUp = camCFrame.Position, camCFrame.LookVector, camCFrame.RightVector, camCFrame.UpVector
	local tanV = math.tan(math.rad(camera.FieldOfView) / 2) * SCREEN_SLACK
	local tanH = tanV * viewport.X / math.max(viewport.Y, 1)
	local character = localPlayer.Character
	local focusPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local focus = if focusPart then focusPart.Position else camera.CFrame.Position
	local nearRadiusSq = lodCfg.NearRadius * lodCfg.NearRadius
	local visualCount = 0

	for id, visual in visuals do
		visualCount += 1

		-- Fréquence de mise à jour selon la distance et la visibilité (décalée par ID)
		local dx, dz = visual.renderPos.X - focus.X, visual.renderPos.Z - focus.Z
		local near = dx * dx + dz * dz <= nearRadiusSq
		local rel = visual.renderPos - camPos
		local depth = rel:Dot(camLook)
		local onScreen = depth > 0
			and math.abs(rel:Dot(camRight)) <= depth * tanH
			and math.abs(rel:Dot(camUp)) <= depth * tanV
		local interval = if not onScreen then lodCfg.OffscreenInterval elseif near then 1 else lodCfg.FarInterval
		if interval > 1 and (frameIndex + id) % interval ~= 0 then
			continue
		end
		local squash = near and onScreen

		local pos, yaw
		if r <= visual.tb then
			local a = segmentAlpha(visual.ta, visual.tb, r)
			pos = visual.pa:Lerp(visual.pb, a)
			yaw = lerpAngle(visual.ya, visual.yb, a)
		else
			local a = segmentAlpha(visual.tb, visual.tc, r)
			pos = visual.pb:Lerp(visual.pc, a)
			yaw = lerpAngle(visual.yb, visual.yc, a)
		end

		-- Bond : hauteur en |sin| ; de près, écrasé au contact du sol et étiré en l'air
		local hop = math.abs(math.sin(now * hopSpeed + visual.hopPhase))
		local stretch = 1
		local s = visual.baseScale
		if squash then
			stretch = 0.88 + 0.2 * hop
			local widen = 1 / math.sqrt(stretch)
			visual.mesh.Scale = Vector3.new(s * widen, s * stretch, s * widen)
			visual.squashing = true
		elseif visual.squashing then
			visual.squashing = false
			visual.mesh.Scale = Vector3.one * s -- une seule écriture en sortant de la zone proche
		end

		local burning = now < visual.burnUntil
		if not burning and visual.burnFx then
			detachBurn(visual)
		end
		local colorState = if now < visual.flashUntil then 1 elseif burning then 2 else 0
		if colorState ~= visual.colorState then
			visual.colorState = colorState
			visual.mesh.VertexColor = if colorState == 1 then FLASH_COLOR elseif colorState == 2 then BURN_COLOR else visual.baseColor
		end

		local y = visual.halfHeight * stretch + hop * hopHeight
		visual.renderPos = pos
		table.insert(parts, visual.part)
		table.insert(cframes, CFrame.new(pos.X, y, pos.Z) * CFrame.Angles(0, yaw + YAW_OFFSET, 0))
		table.insert(parts, visual.shadow)
		table.insert(cframes, CFrame.new(pos.X, SHADOW_Y, pos.Z))
		local burnFx = visual.burnFx
		if burnFx then
			table.insert(parts, burnFx.part)
			table.insert(cframes, CFrame.new(pos.X, y, pos.Z))
		end
		local aura = visual.aura
		if aura then
			-- Cylindre couché : son axe (X) vertical
			table.insert(parts, aura)
			table.insert(cframes, CFrame.new(pos.X, 0.12, pos.Z) * CFrame.Angles(0, 0, math.pi / 2))
		end
	end

	workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)

	updateDying(now)
	EnemyVfx.setEnemyCount(visualCount)
	EnemyVfx.update(now)
end

Trace.connect(RunService.RenderStepped, "Ennemis RenderStepped", function(dt)
	if latestTick == 0 then
		return
	end

	local t0 = os.clock()
	debug.profilebegin("EnemyRender")
	render(dt)
	debug.profileend()

	measureTime += os.clock() - t0
	measureFrames += 1
	if t0 - measureStart >= 1 then
		folder:SetAttribute("RenderMs", math.round(measureTime / measureFrames * 1e5) / 100)
		folder:SetAttribute("Fps", math.round(measureFrames / (t0 - measureStart)))
		measureTime, measureFrames, measureStart = 0, 0, t0
	end
end)

Trace.done("Init Affichage ennemis", initStart)
