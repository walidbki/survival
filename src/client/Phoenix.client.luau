-- Sort Phénix, côté client : bouton avec recharge, visée d'une direction, et le phénix.
--
-- Le bouton n'apparaît qu'une fois le sort débloqué (attribut PhoenixUnlocked).
-- Utilisation : bouton (ou touche R) -> un couloir au sol montre la trajectoire vers
-- la souris -> clic (ou toucher sur mobile) pour lancer ; clic droit / Échap / R pour annuler.
-- Le serveur valide la recharge (Combat.server.luau), balaie le couloir et enflamme
-- les ennemis, puis prévient tous les clients (Remotes.PhoenixFx) qui jouent le vol.
--
-- Le phénix est construit en pièces Neon (corps, tête, crête, ailes articulées en
-- 3 segments + plumes, queue en éventail) animées à chaque image : battement d'ailes
-- avec retard entre les segments, ondulation de la queue. Des flammes, braises et
-- traînées lumineuses sur les bouts d'ailes et de queue donnent le feu ; une ligne de
-- flammes reste au sol derrière lui. Tout est créé une fois puis réutilisé (guide §4.3).
-- Textures : particules intégrées à Roblox.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local FireballOrbit = require(ReplicatedStorage.Shared.FireballOrbit)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local castRemote = remotes:WaitForChild("CastPhoenix") :: RemoteEvent
local fxRemote = remotes:WaitForChild("PhoenixFx") :: RemoteEvent

local phoenixCfg = Config.Phoenix
local HOTKEY = Enum.KeyCode.R
local PARK = CFrame.new(0, -200, 0)

local fxFolder = Instance.new("Folder")
fxFolder.Name = "PhoenixFx"
fxFolder.Parent = workspace

local TEX_FIRE = "rbxasset://textures/particles/explosion01_core_main.dds"
local TEX_SPARKS = "rbxasset://textures/particles/fire_sparks_main.dds"
local TEX_SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local TEX_GLOW = "rbxasset://textures/particles/forcefield_glow_main.dds"
local TEX_SHOCKWAVE = "rbxasset://textures/particles/explosion01_shockwave_main.dds"

local FLAME_COLOR = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 210)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 200, 70)),
	ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 95, 20)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(110, 20, 5)),
})
local TRAIL_COLOR = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 245, 190)),
	ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 170, 50)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(230, 40, 10)),
})

local function seq(...: number): NumberSequence
	local values = { ... }
	local points = {}
	for i = 1, #values, 2 do
		table.insert(points, NumberSequenceKeypoint.new(values[i], values[i + 1]))
	end
	return NumberSequence.new(points)
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function fxPart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Transparency = 1
	part.Size = Vector3.one
	part.CFrame = PARK
	part.Parent = fxFolder
	return part
end

---------------------------------------------------------------------------
-- Bouton du sort (barre commune, voir SpellBar.luau)
---------------------------------------------------------------------------

local SpellBar = require(script.Parent.SpellBar)
local spellButton = SpellBar.createButton({
	name = "PhoenixButton",
	icon = "phoenix",
	key = "R",
	order = 2,
	stroke = Color3.fromRGB(255, 235, 140),
})
local button = spellButton.button

local function remainingCooldown(): number
	local readyAt = player:GetAttribute("PhoenixReadyAt")
	if type(readyAt) ~= "number" then
		return 0
	end
	return math.max(0, readyAt - workspace:GetServerTimeNow())
end

---------------------------------------------------------------------------
-- Visée : couloir au sol du joueur vers la souris
---------------------------------------------------------------------------

local aiming = false
local aimDirection: Vector3? = nil

local corridor = fxPart("PhoenixAim")
corridor.Material = Enum.Material.SmoothPlastic -- Neon semi-transparent paraît trop opaque
corridor.Color = Color3.fromRGB(255, 140, 40)
local corridorLine = fxPart("PhoenixAimLine")
corridorLine.Color = Color3.fromRGB(255, 200, 90)

local function getRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function flatPos(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Direction horizontale du joueur vers le point du sol sous un rayon caméra
local function directionFromRay(ray: Ray): Vector3?
	local root = getRoot()
	if not root or ray.Direction.Y > -1e-3 then
		return nil
	end
	local hit = ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y)
	local offset = flatPos(hit) - flatPos(root.Position)
	if offset.Magnitude < 0.5 then
		return nil
	end
	return offset.Unit
end

local function setAiming(on: boolean)
	aiming = on
	spellButton.stroke.Color = if on then Color3.new(1, 1, 1) else Color3.fromRGB(255, 235, 140)
	spellButton.scale.Scale = if on then 1.1 else 1
	if not on then
		corridor.Transparency = 1
		corridorLine.Transparency = 1
		corridor.CFrame = PARK
		corridorLine.CFrame = PARK
		aimDirection = nil
	else
		-- Mobile : la trajectoire part devant le joueur tant qu'il n'a pas touché la carte
		local root = getRoot()
		if root then
			local look = flatPos(root.CFrame.LookVector)
			aimDirection = if look.Magnitude > 1e-3 then look.Unit else Vector3.new(0, 0, -1)
		end
	end
end

local function tryStartAiming()
	if player:GetAttribute("PhoenixUnlocked") ~= 1 or remainingCooldown() > 0 then
		return
	end
	if (player:GetAttribute("UpgradeChoices") or "") ~= "" then
		return -- jeu en pause : cartes affichées
	end
	setAiming(not aiming)
end

local function cast(direction: Vector3)
	setAiming(false)
	castRemote:FireServer(direction)
end

button.Activated:Connect(tryStartAiming)

UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == HOTKEY and not processed then
		tryStartAiming()
		return
	end
	if not aiming then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape or input.UserInputType == Enum.UserInputType.MouseButton2 then
		setAiming(false)
	elseif not processed and input.UserInputType == Enum.UserInputType.MouseButton1 then
		local location = UserInputService:GetMouseLocation()
		local direction = directionFromRay(workspace.CurrentCamera:ViewportPointToRay(location.X, location.Y))
		if direction then
			cast(direction)
		end
	elseif not processed and input.UserInputType == Enum.UserInputType.Touch then
		local direction = directionFromRay(workspace.CurrentCamera:ScreenPointToRay(input.Position.X, input.Position.Y))
		if direction then
			cast(direction)
		end
	end
end)

player:GetAttributeChangedSignal("UpgradeChoices"):Connect(function()
	if (player:GetAttribute("UpgradeChoices") or "") ~= "" then
		setAiming(false)
	end
end)

---------------------------------------------------------------------------
-- Le phénix
--
-- Repère local : avant = -Z, haut = +Y, droite = +X. Toutes les cotes ci-dessous
-- sont à l'échelle 1 (largeur de couloir = Config.Phoenix.BaseWidth) et multipliées
-- par l'échelle du lancer.
---------------------------------------------------------------------------

-- Ailes : 3 segments (bras, avant-bras, main), chacun avec 3 plumes en éventail vers l'arrière
local WING_SHOULDER = Vector3.new(0.7, 0.35, -0.4)
local WING_LENGTH = { 2.3, 2.3, 2.1 }
local WING_CHORD = { 1.5, 1.15, 0.8 }
local WING_SWEEP = { 0.1, 0.25, 0.4 } -- repli vers l'arrière (rad)
local WING_COLOR = { Color3.fromRGB(255, 160, 40), Color3.fromRGB(255, 105, 25), Color3.fromRGB(235, 60, 15) }
local FEATHER_COLOR = { Color3.fromRGB(255, 175, 45), Color3.fromRGB(255, 110, 25), Color3.fromRGB(225, 45, 15) }
local FEATHERS = { -- par segment : position le long du segment (0..1), longueur, ouverture vers l'extérieur
	{ { 0.2, 1.6, 0 }, { 0.55, 1.9, 0.05 }, { 0.9, 2.2, 0.1 } },
	{ { 0.2, 2.4, 0.15 }, { 0.55, 2.8, 0.25 }, { 0.9, 3.2, 0.35 } },
	{ { 0.2, 3.4, 0.5 }, { 0.6, 3.8, 0.75 }, { 1, 4, 1.05 } },
}
local FLAP_RATE = 2 * math.pi * 2.6 -- battements par seconde
-- Battement : angle de base + amplitude, avec un retard de phase vers le bout de l'aile
local FLAP_BASE = { 0.15, 0.1, 0.05 }
local FLAP_AMPLITUDE = { 0.6, 0.35, 0.35 }
local FLAP_LAG = { 0, 0.7, 1.4 }

local TAIL_YAW = { -0.38, -0.18, 0, 0.18, 0.38 }
local TAIL_LENGTH = { 4.5, 5.6, 6.6, 5.6, 4.5 }
local TAIL_COLOR = {
	Color3.fromRGB(230, 50, 15),
	Color3.fromRGB(255, 110, 25),
	Color3.fromRGB(255, 175, 45),
	Color3.fromRGB(255, 110, 25),
	Color3.fromRGB(230, 50, 15),
}
local CREST = { { -0.12, 0.9, 1.3 }, { 0, 0.6, 1.7 }, { 0.12, 0.9, 1.3 } } -- x, inclinaison, longueur

local FADE_IN = 0.15
local RISE_TIME = 0.25

type Piece = {
	part: Part,
	size: Vector3, -- taille à l'échelle 1
	transparency: number, -- transparence une fois apparu
}

type Fx = {
	pieces: { Piece },
	parts: { BasePart },
	cframes: { CFrame },
	body: Piece,
	head: Piece,
	beak: Piece,
	crest: { Piece },
	wings: { { plates: { Piece }, feathers: { { Piece } } } }, -- [1] = droite, [2] = gauche
	tail: { Piece },
	emitters: { { emitter: ParticleEmitter, size: NumberSequence } }, -- tailles à l'échelle 1
	trails: { Trail },
	attachments: { { attachment: Attachment, position: Vector3 } },
	light: PointLight,
	ground: Part,
	groundEmitters: { ParticleEmitter },
	flying: { ParticleEmitter }, -- émetteurs actifs pendant le vol
	origin: Vector3,
	direction: Vector3,
	scale: number,
	start: number,
	active: boolean,
}

local function piece(fx: Fx, name: string, size: Vector3, color: Color3, transparency: number): Piece
	local part = fxPart(name)
	part.Color = color
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere -- ellipsoïde aux dimensions de la pièce
	mesh.Parent = part
	local p = { part = part, size = size, transparency = transparency }
	table.insert(fx.pieces, p)
	table.insert(fx.parts, part)
	return p
end

local function addEmitter(fx: Fx, parent: Instance, size: NumberSequence, props: { [string]: any }): ParticleEmitter
	props.Enabled = false
	local e = emitter(parent, props)
	table.insert(fx.emitters, { emitter = e, size = size })
	table.insert(fx.flying, e)
	return e
end

local function addTrail(fx: Fx, parent: Part, a: Vector3, b: Vector3, lifetime: number)
	local a0 = Instance.new("Attachment")
	a0.Parent = parent
	local a1 = Instance.new("Attachment")
	a1.Parent = parent
	table.insert(fx.attachments, { attachment = a0, position = a })
	table.insert(fx.attachments, { attachment = a1, position = b })
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Enabled = false
	trail.FaceCamera = true
	trail.Lifetime = lifetime
	trail.LightEmission = 1
	trail.Color = TRAIL_COLOR
	trail.Transparency = seq(0, 0.05, 0.6, 0.5, 1, 1)
	trail.WidthScale = seq(0, 1, 1, 0.15)
	trail.Parent = parent
	table.insert(fx.trails, trail)
end

local function wingFlames(fx: Fx, parent: Part, size: number)
	addEmitter(fx, parent, seq(0, size, 0.5, size * 0.6, 1, 0.1), {
		Texture = TEX_FIRE,
		Rate = 22,
		Lifetime = NumberRange.new(0.22, 0.4),
		Speed = NumberRange.new(0.5, 1.5),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-150, 150),
		Color = FLAME_COLOR,
		LightEmission = 1,
		Transparency = seq(0, 0.1, 0.5, 0.35, 1, 1),
		Acceleration = Vector3.new(0, 5, 0),
	})
end

local function createPhoenix(): Fx
	local fx: Fx = {
		pieces = {},
		parts = {},
		cframes = {},
		crest = {},
		wings = {},
		tail = {},
		emitters = {},
		trails = {},
		attachments = {},
		flying = {},
		origin = Vector3.zero,
		direction = Vector3.new(0, 0, -1),
		scale = 0,
		start = 0,
		active = false,
	} :: any

	-- Corps, tête, bec, crête
	fx.body = piece(fx, "Body", Vector3.new(1.7, 1.5, 3.6), Color3.fromRGB(255, 175, 55), 0)
	fx.head = piece(fx, "Head", Vector3.new(1.15, 1.1, 1.3), Color3.fromRGB(255, 195, 80), 0)
	fx.beak = piece(fx, "Beak", Vector3.new(0.35, 0.3, 1.1), Color3.fromRGB(255, 250, 225), 0)
	for _ = 1, #CREST do
		table.insert(fx.crest, piece(fx, "Crest", Vector3.new(0.22, 0.22, 1), Color3.fromRGB(255, 160, 50), 0.05))
	end

	-- Ailes
	for side = 1, 2 do
		local wing = { plates = {}, feathers = {} }
		for k = 1, 3 do
			local plate = piece(fx, "Wing", Vector3.new(WING_LENGTH[k], 0.22, WING_CHORD[k]), WING_COLOR[k], 0.05)
			table.insert(wing.plates, plate)
			wingFlames(fx, plate.part, 1.2 + 0.25 * k)
			local feathers = {}
			for f, spec in FEATHERS[k] do
				local feather = piece(fx, "Feather", Vector3.new(0.5, 0.12, spec[2]), FEATHER_COLOR[k], 0.1)
				table.insert(feathers, feather)
				-- Traînée au bout de la plus grande plume (dessine le battement)
				if k == 3 and f == #FEATHERS[k] then
					addTrail(fx, feather.part, Vector3.new(-0.3, 0, spec[2] / 2), Vector3.new(0.3, 0, spec[2] / 2), 0.32)
				end
			end
			table.insert(wing.feathers, feathers)
		end
		-- Traînée au bout de l'aile
		local s = if side == 1 then 1 else -1
		local tipX = s * WING_LENGTH[3] / 2
		addTrail(fx, wing.plates[3].part, Vector3.new(tipX, 0, -0.5), Vector3.new(tipX, 0, 0.4), 0.3)
		-- Étincelles semées par les bouts d'ailes
		addEmitter(fx, wing.plates[3].part, seq(0, 0.35, 1, 0), {
			Texture = TEX_SPARKS,
			Rate = 14,
			Lifetime = NumberRange.new(0.4, 0.8),
			Speed = NumberRange.new(1, 4),
			SpreadAngle = Vector2.new(180, 180),
			Color = ColorSequence.new(Color3.fromRGB(255, 230, 150), Color3.fromRGB(255, 90, 20)),
			LightEmission = 1,
			Acceleration = Vector3.new(0, -6, 0),
			Drag = 1,
		})
		table.insert(fx.wings, wing)
	end

	-- Queue en éventail : longues plumes qui ondulent, chacune avec un ruban de lumière
	for i, length in TAIL_LENGTH do
		local feather = piece(fx, "Tail", Vector3.new(0.7, 0.12, length), TAIL_COLOR[i], 0.08)
		table.insert(fx.tail, feather)
		addTrail(fx, feather.part, Vector3.new(-0.35, 0, length / 2), Vector3.new(0.35, 0, length / 2), if i == 3 then 0.5 else 0.4)
	end
	wingFlames(fx, fx.tail[3].part, 1.6)

	-- Corps : halo, grandes flammes qui restent derrière (queue de feu), braises, fumée
	local body = fx.body.part
	addEmitter(fx, body, seq(0, 9, 1, 10), {
		Texture = TEX_GLOW,
		LockedToPart = true,
		Rate = 12,
		Lifetime = NumberRange.new(0.25, 0.35),
		Speed = NumberRange.new(0),
		Color = ColorSequence.new(Color3.fromRGB(255, 120, 30)),
		LightEmission = 1,
		Transparency = seq(0, 0.8, 0.5, 0.7, 1, 1),
		ZOffset = -1,
	})
	addEmitter(fx, body, seq(0, 3.4, 0.4, 2.6, 1, 0.4), {
		Texture = TEX_FIRE,
		Rate = 90,
		Lifetime = NumberRange.new(0.3, 0.55),
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-200, 200),
		Color = FLAME_COLOR,
		LightEmission = 1,
		Brightness = 2,
		Transparency = seq(0, 0, 0.5, 0.25, 1, 1),
		Acceleration = Vector3.new(0, 7, 0),
	})
	addEmitter(fx, body, seq(0, 0.45, 1, 0), {
		Texture = TEX_SPARKS,
		Rate = 45,
		Lifetime = NumberRange.new(0.5, 1),
		Speed = NumberRange.new(3, 9),
		SpreadAngle = Vector2.new(180, 180),
		Color = ColorSequence.new(Color3.fromRGB(255, 235, 160), Color3.fromRGB(255, 80, 20)),
		LightEmission = 1,
		Acceleration = Vector3.new(0, 6, 0),
		Drag = 2,
	})
	addEmitter(fx, body, seq(0, 1.5, 1, 4), {
		Texture = TEX_SMOKE,
		Rate = 10,
		Lifetime = NumberRange.new(0.8, 1.2),
		Speed = NumberRange.new(0.5, 1.5),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-40, 40),
		Color = ColorSequence.new(Color3.fromRGB(120, 100, 90)),
		Transparency = seq(0, 0.8, 0.3, 0.75, 1, 1),
		Acceleration = Vector3.new(0, 4, 0),
		ZOffset = -2,
	})
	-- Crête : petite flamme vive sur la tête
	addEmitter(fx, fx.head.part, seq(0, 1.2, 1, 0.1), {
		Texture = TEX_FIRE,
		LockedToPart = true,
		Rate = 25,
		Lifetime = NumberRange.new(0.15, 0.25),
		Speed = NumberRange.new(2, 3),
		EmissionDirection = Enum.NormalId.Top,
		SpreadAngle = Vector2.new(20, 20),
		Rotation = NumberRange.new(0, 360),
		Color = FLAME_COLOR,
		LightEmission = 1,
		Transparency = seq(0, 0.1, 1, 1),
	})

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 140, 50)
	light.Range = 24
	light.Brightness = 3
	light.Shadows = false
	light.Enabled = false
	light.Parent = body
	fx.light = light

	-- Ligne de feu au sol : l'émetteur suit le phénix, les flammes restent sur place
	local ground = fxPart("PhoenixGround")
	ground.Size = Vector3.new(4, 0.2, 4)
	fx.ground = ground
	fx.groundEmitters = {
		addEmitter(fx, ground, seq(0, 1.6, 0.4, 2.2, 1, 0.3), {
			Texture = TEX_FIRE,
			Rate = 70,
			Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(2, 5),
			EmissionDirection = Enum.NormalId.Top,
			SpreadAngle = Vector2.new(25, 25),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-90, 90),
			Color = FLAME_COLOR,
			LightEmission = 0.9,
			Transparency = seq(0, 0.2, 0.5, 0.4, 1, 1),
			Acceleration = Vector3.new(0, 3, 0),
		}),
		addEmitter(fx, ground, seq(0, 0.3, 1, 0), {
			Texture = TEX_SPARKS,
			Rate = 25,
			Lifetime = NumberRange.new(0.5, 1),
			Speed = NumberRange.new(3, 8),
			EmissionDirection = Enum.NormalId.Top,
			SpreadAngle = Vector2.new(40, 40),
			Color = ColorSequence.new(Color3.fromRGB(255, 220, 140), Color3.fromRGB(255, 80, 20)),
			LightEmission = 1,
			Acceleration = Vector3.new(0, -10, 0),
		}),
	}

	for _ in fx.parts do
		table.insert(fx.cframes, PARK)
	end
	return fx
end

-- Éclats d'apparition et de disparition (émetteurs partagés)
local burstPart = fxPart("PhoenixBurst")
local burstFire = emitter(burstPart, {
	Enabled = false,
	Texture = TEX_FIRE,
	Lifetime = NumberRange.new(0.35, 0.6),
	Speed = NumberRange.new(8, 22),
	SpreadAngle = Vector2.new(180, 180),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-150, 150),
	Drag = 4,
	Color = FLAME_COLOR,
	LightEmission = 1,
	Transparency = seq(0, 0, 0.6, 0.3, 1, 1),
	Acceleration = Vector3.new(0, 8, 0),
})
local burstSparks = emitter(burstPart, {
	Enabled = false,
	Texture = TEX_SPARKS,
	Lifetime = NumberRange.new(0.5, 1),
	Speed = NumberRange.new(20, 45),
	SpreadAngle = Vector2.new(180, 180),
	Drag = 2,
	Acceleration = Vector3.new(0, -30, 0),
	Color = ColorSequence.new(Color3.fromRGB(255, 235, 160), Color3.fromRGB(255, 90, 20)),
	LightEmission = 1,
})
local burstRing = emitter(burstPart, {
	Enabled = false,
	Texture = TEX_SHOCKWAVE,
	Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
	EmissionDirection = Enum.NormalId.Top,
	SpreadAngle = Vector2.new(0, 0),
	Speed = NumberRange.new(0.01),
	Lifetime = NumberRange.new(0.4),
	Color = ColorSequence.new(Color3.fromRGB(255, 200, 120)),
	LightEmission = 1,
	Transparency = seq(0, 0, 0.6, 0.4, 1, 1),
})
local burstLight = Instance.new("PointLight")
burstLight.Color = Color3.fromRGB(255, 150, 60)
burstLight.Brightness = 0
burstLight.Range = 30
burstLight.Shadows = false
burstLight.Parent = burstPart

local function burst(position: Vector3, scale: number, big: boolean)
	burstPart.CFrame = CFrame.new(position)
	burstFire.Size = seq(0, 2.5 * scale, 1, 0.4 * scale)
	burstSparks.Size = seq(0, 0.5 * scale, 1, 0)
	burstRing.Size = seq(0, 1 * scale, 1, 14 * scale)
	burstFire:Emit(if big then 30 else 16)
	burstSparks:Emit(if big then 45 else 20)
	burstRing:Emit(1)
	burstLight.Brightness = if big then 6 else 3
	TweenService:Create(burstLight, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { Brightness = 0 }):Play()
end

-- Tailles des pièces, émetteurs et traînées selon l'échelle du lancer
local function applyScale(fx: Fx, scale: number)
	if fx.scale == scale then
		return
	end
	fx.scale = scale
	for _, p in fx.pieces do
		p.part.Size = p.size * scale
	end
	for _, e in fx.emitters do
		local points = {}
		for _, kp in e.size.Keypoints do
			table.insert(points, NumberSequenceKeypoint.new(kp.Time, kp.Value * scale))
		end
		e.emitter.Size = NumberSequence.new(points)
	end
	for _, a in fx.attachments do
		a.attachment.Position = a.position * scale
	end
	fx.light.Range = 24 * scale
end

local function setFlying(fx: Fx, on: boolean)
	for _, e in fx.flying do
		e.Enabled = on
	end
	fx.light.Enabled = on
	if not on then
		for _, trail in fx.trails do
			trail.Enabled = false
		end
		for i, p in fx.pieces do
			p.part.Transparency = 1
			fx.cframes[i] = PARK
		end
		workspace:BulkMoveTo(fx.parts, fx.cframes, Enum.BulkMoveMode.FireCFrameChanged)
		fx.ground.CFrame = PARK
	end
end

local POOL_SIZE = 4 -- 3 phénix à la fois avec l'évolution Phénix éternel
local pool: { Fx } = {}
for _ = 1, POOL_SIZE do
	table.insert(pool, createPhoenix())
end

-- Horloge des effets. Test (Studio uniquement) : workspace:SetAttribute("FxTimeScale", 0.1)
-- ralentit le phénix et ses particules (même réglage que la météorite).
local fxNow = 0
local fxTimeScale = 1
if RunService:IsStudio() then
	workspace:GetAttributeChangedSignal("FxTimeScale"):Connect(function()
		local scale = workspace:GetAttribute("FxTimeScale")
		fxTimeScale = if type(scale) == "number" and scale > 0 then scale else 1
		for _, e in fxFolder:GetDescendants() do
			if e:IsA("ParticleEmitter") then
				e.TimeScale = fxTimeScale
			end
		end
	end)
end

Trace.connect(fxRemote.OnClientEvent, "Phénix fxRemote", function(_userId: number, origin: Vector3, direction: Vector3, width: number)
	-- Prend un phénix libre ; sinon le plus ancien est réutilisé
	local fx = pool[1]
	for _, candidate in pool do
		if not candidate.active then
			fx = candidate
			break
		end
		if candidate.start < fx.start then
			fx = candidate
		end
	end
	if fx.active then
		setFlying(fx, false)
	end
	fx.active = true
	fx.start = fxNow
	fx.origin = flatPos(origin)
	fx.direction = flatPos(direction).Unit
	applyScale(fx, math.max(width / phoenixCfg.BaseWidth, 0.5))
	setFlying(fx, true)
	burst(fx.origin + Vector3.new(0, 2, 0), fx.scale, false)
end)

-- Pose de toutes les pièces pour un instant t du vol
local function pose(fx: Fx, t: number)
	local s = fx.scale
	local dir = fx.direction
	local traveled = phoenixCfg.Speed * t
	local rise = 1 - math.min(t / RISE_TIME, 1)
	local flap = t * FLAP_RATE
	local height = phoenixCfg.Height * s - (phoenixCfg.Height * s - 1.5) * rise * rise + 0.35 * s * math.sin(flap)
	local position = fx.origin + dir * traveled + Vector3.new(0, height, 0)
	-- Légère plongée à chaque battement
	local root = CFrame.lookAt(position, position + dir) * CFrame.Angles(0.06 * math.cos(flap) - 0.08, 0, 0)

	local cframes = fx.cframes
	local index = 0
	local function put(cf: CFrame)
		index += 1
		cframes[index] = cf
	end

	put(root * CFrame.new(0, 0, 0.3 * s)) -- corps
	put(root * CFrame.new(0, 0.75 * s, -2.2 * s)) -- tête
	put(root * CFrame.new(0, 0.62 * s, -3.05 * s) * CFrame.Angles(-0.25, 0, 0)) -- bec
	local crestBase = root * CFrame.new(0, 1.15 * s, -2.1 * s)
	for i, spec in CREST do
		local length = spec[3] * s
		put(crestBase * CFrame.new(spec[1] * s, 0, 0) * CFrame.Angles(-spec[2], spec[1] * 2, 0) * CFrame.new(0, 0, length / 2))
		fx.crest[i].part.Size = Vector3.new(0.22 * s, 0.22 * s, length)
	end

	for side = 1, 2 do
		local sign = if side == 1 then 1 else -1
		local joint = root * CFrame.new(WING_SHOULDER.X * sign * s, WING_SHOULDER.Y * s, WING_SHOULDER.Z * s)
		for k = 1, 3 do
			local angle = FLAP_BASE[k] + FLAP_AMPLITUDE[k] * math.sin(flap - FLAP_LAG[k])
			joint = joint * CFrame.Angles(0, -sign * WING_SWEEP[k], 0) * CFrame.Angles(0, 0, sign * angle)
			local length = WING_LENGTH[k] * s
			local chord = WING_CHORD[k] * s
			put(joint * CFrame.new(sign * length / 2, 0, chord * 0.15)) -- plaque
			for _, spec in FEATHERS[k] do
				local featherLength = spec[2] * s
				put(
					joint
						* CFrame.new(sign * length * spec[1], 0, chord * 0.3)
						* CFrame.Angles(0, sign * spec[3], 0)
						* CFrame.new(0, 0, featherLength / 2)
				)
			end
			joint = joint * CFrame.new(sign * length, 0, 0)
		end
	end

	local tailBase = root * CFrame.new(0, 0.1 * s, 1.9 * s)
	for i, yaw in TAIL_YAW do
		local length = TAIL_LENGTH[i] * s
		local sway = 0.14 * math.sin(flap * 0.5 - i * 0.6)
		put(tailBase * CFrame.Angles(0.08 + sway, yaw + sway * 0.4, 0) * CFrame.new(0, 0, length / 2))
	end

	workspace:BulkMoveTo(fx.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	fx.ground.CFrame = CFrame.new(position.X, 0.2, position.Z)
end

local function updateFx(now: number)
	for _, fx in pool do
		if not fx.active then
			continue
		end
		local t = now - fx.start
		local duration = phoenixCfg.Range / phoenixCfg.Speed
		if t >= duration then
			-- Fin du vol : le phénix éclate en flammes
			fx.active = false
			local finalPos = fx.origin + fx.direction * phoenixCfg.Range + Vector3.new(0, phoenixCfg.Height * fx.scale, 0)
			setFlying(fx, false)
			burst(finalPos, fx.scale, true)
			continue
		end
		pose(fx, t)
		-- Apparition en fondu ; traînées allumées une fois en place (pas de ruban depuis la réserve)
		local fade = math.clamp(t / FADE_IN, 0, 1)
		for _, p in fx.pieces do
			p.part.Transparency = 1 - (1 - p.transparency) * fade
		end
		if t > 0.03 and not fx.trails[1].Enabled then
			for _, trail in fx.trails do
				trail.Enabled = true
			end
		end
		fx.light.Brightness = 3 + 0.6 * math.sin(t * 25)
	end
end

---------------------------------------------------------------------------
-- Boucle : bouton, visée, effets
---------------------------------------------------------------------------

Trace.connect(RunService.RenderStepped, "Phénix RenderStepped", function(dt)
	local now = os.clock()
	local unlocked = player:GetAttribute("PhoenixUnlocked") == 1
	-- Caché pendant le choix des cartes (sinon il passe par-dessus)
	button.Visible = unlocked and (player:GetAttribute("UpgradeChoices") or "") == ""

	if unlocked then
		local remaining = remainingCooldown()
		local cooldown = FireballOrbit.getStat(player, "PhoenixCooldown")
		SpellBar.setCooldown(spellButton, remaining / cooldown, remaining)
		if remaining > 0 and aiming then
			setAiming(false)
		end
	end

	if aiming then
		if not UserInputService.TouchEnabled then
			local location = UserInputService:GetMouseLocation()
			aimDirection = directionFromRay(workspace.CurrentCamera:ViewportPointToRay(location.X, location.Y)) or aimDirection
		end
		local root = getRoot()
		local direction = aimDirection
		if root and direction then
			local width = FireballOrbit.getStat(player, "PhoenixWidth")
			local length = phoenixCfg.Range
			local center = flatPos(root.Position) + direction * (length / 2)
			local frame = CFrame.lookAt(center, center + direction)
			corridor.Size = Vector3.new(width, 0.1, length)
			corridor.CFrame = frame + Vector3.new(0, 0.08, 0)
			corridor.Transparency = 0.8 + 0.05 * math.sin(now * 8)
			corridorLine.Size = Vector3.new(0.4, 0.1, length)
			corridorLine.CFrame = frame + Vector3.new(0, 0.1, 0)
			corridorLine.Transparency = 0.5
		end
	end

	fxNow += dt * fxTimeScale
	updateFx(fxNow)
end)

-- Petit rebond quand le sort est de nouveau prêt
local wasReady = true
Trace.connect(RunService.Heartbeat, "Phénix Heartbeat", function()
	local ready = remainingCooldown() <= 0
	if ready and not wasReady and button.Visible then
		spellButton.scale.Scale = 1.25
		TweenService:Create(spellButton.scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	wasReady = ready
end)

Trace.done("Init Phénix", initStart)
