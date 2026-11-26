-- Sort Météorite, côté client : bouton avec recharge, visée sur la carte, effets visuels.
--
-- Le bouton n'apparaît qu'une fois le sort débloqué (attribut MeteorUnlocked).
-- Utilisation : bouton (ou touche E) -> un cercle runique montre la zone visée sous la
-- souris -> clic (ou toucher sur mobile) pour lancer ; clic droit / Échap / E pour annuler.
-- Le serveur valide la recharge et la portée (Combat.server.luau) puis prévient
-- tous les clients (Remotes.MeteorFx) qui jouent la chute et l'impact.
-- Les pièces des effets sont créées une fois puis réutilisées (guide §4.3).
-- Images et mesh : Config.Assets (Fx, MeteorMesh).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local FireballOrbit = require(ReplicatedStorage.Shared.FireballOrbit)
local SpellBar = require(script.Parent.SpellBar)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local castRemote = remotes:WaitForChild("CastMeteor") :: RemoteEvent
local fxRemote = remotes:WaitForChild("MeteorFx") :: RemoteEvent

local meteorCfg = Config.Meteor
local fxAssets = Config.Assets.Fx
local meteorMesh = Config.Assets.MeteorMesh
local HOTKEY = Enum.KeyCode.E

local fxFolder = Instance.new("Folder")
fxFolder.Name = "MeteorFx"
fxFolder.Parent = workspace

local function fxPart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Transparency = 1
	part.CFrame = CFrame.new(0, -100, 0)
	part.Parent = fxFolder
	return part
end

-- Plaque invisible posée au sol, portant une image sur sa face du dessus
local function groundDecal(name: string, texture: string, color: Color3): (Part, Decal)
	local part = fxPart(name)
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = texture
	decal.Color3 = color
	decal.Transparency = 1
	decal.Parent = part
	return part, decal
end

local function placeFlat(part: Part, size: number, position: Vector3, y: number, angle: number)
	part.Size = Vector3.new(size, 0.05, size)
	part.CFrame = CFrame.new(position.X, y, position.Z) * CFrame.Angles(0, angle, 0)
end

-- Roche de la météorite (mesh du kit) sur une Part ; size = taille en studs
local function rockMesh(part: Part, size: Vector3): SpecialMesh
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.FileMesh
	mesh.MeshId = meteorMesh.MeshId
	mesh.TextureId = meteorMesh.TextureId
	mesh.Scale = size / meteorMesh.MeshSize
	mesh.Parent = part
	part.Size = size
	return mesh
end

---------------------------------------------------------------------------
-- Bouton du sort (barre commune, voir SpellBar.luau)
---------------------------------------------------------------------------

local spellButton = SpellBar.createButton({
	name = "MeteorButton",
	icon = "meteor",
	key = "E",
	order = 1,
	stroke = Color3.fromRGB(255, 205, 70),
})
local button = spellButton.button
local buttonStroke = spellButton.stroke
local buttonScale = spellButton.scale

local function remainingCooldown(): number
	local readyAt = player:GetAttribute("MeteorReadyAt")
	if type(readyAt) ~= "number" then
		return 0
	end
	return math.max(0, readyAt - workspace:GetServerTimeNow())
end

---------------------------------------------------------------------------
-- Visée : cercle runique qui tourne sous la souris
---------------------------------------------------------------------------

local AIM_ART = 0.94 -- le cercle occupe 94 % de l'image : taille de plaque = diamètre / AIM_ART

local aiming = false
local aimPosition: Vector3? = nil

local indicator, indicatorDecal = groundDecal("MeteorAim", fxAssets.AimCircle, Color3.fromRGB(255, 190, 120))

local function getRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Point du sol (Y = 0) sous un rayon caméra, ramené dans la portée du sort
local function groundFromRay(ray: Ray): Vector3?
	local root = getRoot()
	if not root or ray.Direction.Y > -1e-3 then
		return nil
	end
	local t = -ray.Origin.Y / ray.Direction.Y
	local hit = ray.Origin + ray.Direction * t
	local origin = Vector3.new(root.Position.X, 0, root.Position.Z)
	local offset = Vector3.new(hit.X, 0, hit.Z) - origin
	if offset.Magnitude > meteorCfg.CastRange then
		offset = offset.Unit * meteorCfg.CastRange
	end
	return origin + offset
end

local function setAiming(on: boolean)
	aiming = on
	buttonStroke.Color = if on then Color3.new(1, 1, 1) else Color3.fromRGB(255, 205, 70)
	buttonStroke.Transparency = if on then 0 else 0.35
	buttonScale.Scale = if on then 1.1 else 1
	if not on then
		indicatorDecal.Transparency = 1
		indicator.CFrame = CFrame.new(0, -100, 0)
		aimPosition = nil
	else
		-- Mobile : la zone part devant le joueur tant qu'il n'a pas touché la carte
		local root = getRoot()
		if root then
			aimPosition = Vector3.new(root.Position.X, 0, root.Position.Z) + root.CFrame.LookVector * Vector3.new(15, 0, 15)
		end
	end
end

local function tryStartAiming()
	if player:GetAttribute("MeteorUnlocked") ~= 1 or remainingCooldown() > 0 then
		return
	end
	if (player:GetAttribute("UpgradeChoices") or "") ~= "" then
		return -- jeu en pause : cartes affichées
	end
	setAiming(not aiming)
end

local function cast(position: Vector3)
	setAiming(false)
	castRemote:FireServer(position)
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
		local target = groundFromRay(workspace.CurrentCamera:ViewportPointToRay(location.X, location.Y))
		if target then
			cast(target)
		end
	elseif not processed and input.UserInputType == Enum.UserInputType.Touch then
		local target = groundFromRay(workspace.CurrentCamera:ScreenPointToRay(input.Position.X, input.Position.Y))
		if target then
			cast(target)
		end
	end
end)

---------------------------------------------------------------------------
-- Effets : chute puis impact (pool de quelques météorites)
--
-- Chute : roche à fissures de lave (mesh), halo incandescent, flammes et fumée
--         animées (planches 4x4), étincelles, traînée, cercle runique d'annonce au sol.
-- Impact : éclair, boule de feu, gerbe de flammes, étincelles, colonne de fumée,
--          nuage de poussière au ras du sol, onde de choc, éclats de roche,
--          cratère dont les fissures de lave refroidissent, tremblement de caméra.
-- Les émetteurs d'impact sont partagés (déplacés puis :Emit()).
---------------------------------------------------------------------------

local TEX_SPARKS = "rbxasset://textures/particles/fire_sparks_main.dds"
local FLIPBOOK = Enum.ParticleFlipbookLayout.Grid4x4
local ONE_SHOT = Enum.ParticleFlipbookMode.OneShot

-- Les flammes sont déjà colorées dans la planche : légère dérive vers le rouge en fin de vie
local FLAME_TINT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(255, 225, 190)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 130, 80)),
})
local SMOKE_COLOR = ColorSequence.new(Color3.fromRGB(125, 108, 98), Color3.fromRGB(62, 57, 58))
local DUST_COLOR = ColorSequence.new(Color3.fromRGB(176, 150, 112), Color3.fromRGB(120, 104, 86))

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

-- Émetteurs d'impact partagés
local burstPart = fxPart("MeteorBurst")
burstPart.Size = Vector3.new(4, 1, 4)

local impactLight = Instance.new("PointLight")
impactLight.Color = Color3.fromRGB(255, 150, 60)
impactLight.Brightness = 0
impactLight.Shadows = false
impactLight.Parent = burstPart

local flashBurst = emitter(burstPart, {
	Enabled = false,
	Texture = fxAssets.Flash,
	Lifetime = NumberRange.new(0.22),
	Speed = NumberRange.new(0),
	Rotation = NumberRange.new(0, 360),
	LightEmission = 1,
	LightInfluence = 0,
	Transparency = seq(0, 0, 0.4, 0.1, 1, 1),
	ZOffset = 3,
})
local coreBurst = emitter(burstPart, {
	Enabled = false,
	Texture = fxAssets.FireFlipbook,
	FlipbookLayout = FLIPBOOK,
	FlipbookMode = ONE_SHOT,
	Lifetime = NumberRange.new(0.55, 0.8),
	Speed = NumberRange.new(2, 7),
	SpreadAngle = Vector2.new(180, 180),
	Rotation = NumberRange.new(-25, 25),
	Color = FLAME_TINT,
	LightEmission = 0.8,
	LightInfluence = 0,
	Transparency = seq(0, 0, 0.75, 0.2, 1, 1),
	ZOffset = 4, -- rapproché de la caméra : pas coupé par le sol
})
local fireBurst = emitter(burstPart, {
	Enabled = false,
	Texture = fxAssets.FireFlipbook,
	FlipbookLayout = FLIPBOOK,
	FlipbookMode = ONE_SHOT,
	Lifetime = NumberRange.new(0.45, 0.75),
	Speed = NumberRange.new(18, 38),
	SpreadAngle = Vector2.new(80, 80),
	EmissionDirection = Enum.NormalId.Top,
	Rotation = NumberRange.new(-30, 30),
	Drag = 4,
	Acceleration = Vector3.new(0, 12, 0),
	Color = FLAME_TINT,
	LightEmission = 0.75,
	LightInfluence = 0,
	Transparency = seq(0, 0, 0.7, 0.25, 1, 1),
	ZOffset = 3,
})
local sparkBurst = emitter(burstPart, {
	Enabled = false,
	Texture = TEX_SPARKS,
	Lifetime = NumberRange.new(0.5, 1),
	Speed = NumberRange.new(30, 60),
	SpreadAngle = Vector2.new(75, 75),
	EmissionDirection = Enum.NormalId.Top,
	Acceleration = Vector3.new(0, -70, 0),
	Drag = 1.5,
	Color = ColorSequence.new(Color3.fromRGB(255, 230, 150), Color3.fromRGB(255, 90, 20)),
	LightEmission = 1,
	Size = seq(0, 0.7, 1, 0),
})
local smokeColumn = emitter(burstPart, {
	Enabled = false,
	Texture = fxAssets.SmokeFlipbook,
	FlipbookLayout = FLIPBOOK,
	FlipbookMode = ONE_SHOT,
	Lifetime = NumberRange.new(1.6, 2.4),
	Speed = NumberRange.new(4, 12),
	SpreadAngle = Vector2.new(55, 55),
	EmissionDirection = Enum.NormalId.Top,
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-20, 20),
	Drag = 1.2,
	Acceleration = Vector3.new(0, 3, 0),
	Color = SMOKE_COLOR,
	Transparency = seq(0, 0.15, 0.7, 0.45, 1, 1),
	ZOffset = 1.5,
})
-- Nuage de poussière soufflé au ras du sol
local dustRing = emitter(burstPart, {
	Enabled = false,
	Texture = fxAssets.SmokeFlipbook,
	FlipbookLayout = FLIPBOOK,
	FlipbookMode = ONE_SHOT,
	Lifetime = NumberRange.new(0.8, 1.2),
	Speed = NumberRange.new(22, 34),
	SpreadAngle = Vector2.new(84, 84),
	EmissionDirection = Enum.NormalId.Top,
	Rotation = NumberRange.new(0, 360),
	Drag = 4.5,
	Acceleration = Vector3.new(0, -14, 0),
	Color = DUST_COLOR,
	Transparency = seq(0, 0.25, 0.6, 0.5, 1, 1),
	ZOffset = 2,
})
-- Onde de choc couchée au sol : orientée perpendiculairement à sa vitesse (vers le haut)
local shockRing = emitter(burstPart, {
	Enabled = false,
	Texture = fxAssets.Shockwave,
	Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
	EmissionDirection = Enum.NormalId.Top,
	SpreadAngle = Vector2.new(0, 0),
	Speed = NumberRange.new(0.01),
	Lifetime = NumberRange.new(0.5),
	Color = ColorSequence.new(Color3.fromRGB(255, 225, 175), Color3.fromRGB(255, 150, 70)),
	LightEmission = 1,
	LightInfluence = 0,
	Transparency = seq(0, 0, 0.5, 0.3, 1, 1),
})

-- Tailles des effets d'impact selon le rayon de la zone
local burstRadius = 0
local function applyBurstRadius(radius: number)
	if burstRadius == radius then
		return
	end
	burstRadius = radius
	flashBurst.Size = seq(0, radius * 1.2, 1, radius * 3)
	coreBurst.Size = seq(0, radius * 0.7, 0.4, radius * 1.1, 1, radius * 1.3)
	fireBurst.Size = seq(0, radius * 0.35, 1, radius * 0.55)
	smokeColumn.Size = seq(0, radius * 0.5, 1, radius * 1.3)
	dustRing.Size = seq(0, radius * 0.35, 1, radius * 0.8)
	shockRing.Size = seq(0, radius * 0.3, 1, radius * 2.6)
	impactLight.Range = radius * 2.5
end

type Debris = { part: Part, mesh: SpecialMesh, velocity: Vector3, spin: Vector3, cframe: CFrame }

type Fx = {
	rock: Part,
	halo: BillboardGui,
	haloImage: ImageLabel,
	tailFire: ParticleEmitter,
	tailSmoke: ParticleEmitter,
	tailSparks: ParticleEmitter,
	trail: Trail,
	light: PointLight,
	warn: Part,
	warnDecal: Decal,
	crater: Part,
	craterDecal: Decal,
	cracksDecal: Decal,
	debris: { Debris },
	from: Vector3,
	target: Vector3,
	radius: number,
	start: number,
	fallTime: number,
	impacted: boolean,
	active: boolean,
}

-- Horloge des effets. Test (Studio uniquement) : workspace:SetAttribute("FxTimeScale", 0.1)
-- ralentit la météorite et ses particules pour examiner l'impact.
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

local ROCK_SIZE = 4.6
local DEBRIS_COUNT = 7
local DEBRIS_GRAVITY = Vector3.new(0, -110, 0)
local DEBRIS_TIME = 1.1
local CRACKS_COOL_TIME = 1.8 -- les fissures de lave s'éteignent
local CRATER_TIME = 4 -- durée de vie de la trace du cratère
local CRATER_OPACITY = 0.1 -- transparence de départ du cratère

local FX_POOL_SIZE = 5 -- 4 météorites à la fois avec l'évolution Pluie de météores
local fxPool: { Fx } = {}
for _ = 1, FX_POOL_SIZE do
	-- Roche (mesh à fissures de lave) + halo incandescent qui fait face à la caméra
	local rock = fxPart("Meteor")
	rockMesh(rock, Vector3.one * ROCK_SIZE)

	local halo = Instance.new("BillboardGui")
	halo.Size = UDim2.fromScale(ROCK_SIZE * 2.2, ROCK_SIZE * 2.2)
	halo.LightInfluence = 0
	halo.Enabled = false
	halo.Adornee = rock
	halo.Parent = rock
	local haloImage = Instance.new("ImageLabel")
	haloImage.BackgroundTransparency = 1
	haloImage.Size = UDim2.fromScale(1, 1)
	haloImage.Image = fxAssets.Flash
	haloImage.ImageColor3 = Color3.fromRGB(255, 170, 80)
	haloImage.ImageTransparency = 0.35
	haloImage.Parent = halo

	local tailFire = emitter(rock, {
		Enabled = false,
		Texture = fxAssets.FireFlipbook,
		FlipbookLayout = FLIPBOOK,
		FlipbookMode = ONE_SHOT,
		Rate = 90,
		Lifetime = NumberRange.new(0.35, 0.55),
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(-30, 30),
		RotSpeed = NumberRange.new(-60, 60),
		Color = FLAME_TINT,
		LightEmission = 0.7,
		LightInfluence = 0,
		Size = seq(0, 5, 0.5, 3.8, 1, 1.4),
		Transparency = seq(0, 0.05, 0.7, 0.3, 1, 1),
	})
	local tailSmoke = emitter(rock, {
		Enabled = false,
		Texture = fxAssets.SmokeFlipbook,
		FlipbookLayout = FLIPBOOK,
		FlipbookMode = ONE_SHOT,
		Rate = 30,
		Lifetime = NumberRange.new(1, 1.5),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-30, 30),
		Color = SMOKE_COLOR,
		Size = seq(0, 3, 1, 8),
		Transparency = seq(0, 0.3, 0.6, 0.55, 1, 1),
		ZOffset = -1,
	})
	local tailSparks = emitter(rock, {
		Enabled = false,
		Texture = TEX_SPARKS,
		Rate = 35,
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(4, 10),
		SpreadAngle = Vector2.new(180, 180),
		Color = ColorSequence.new(Color3.fromRGB(255, 220, 140), Color3.fromRGB(255, 90, 20)),
		LightEmission = 1,
		Size = seq(0, 0.5, 1, 0),
	})

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.8, 0)
	a0.Parent = rock
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.8, 0)
	a1.Parent = rock
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Enabled = false
	trail.FaceCamera = true
	trail.Lifetime = 0.22
	trail.LightEmission = 1
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 230, 150), Color3.fromRGB(255, 60, 10))
	trail.Transparency = seq(0, 0.15, 1, 1)
	trail.WidthScale = seq(0, 1, 1, 0.1)
	trail.Parent = rock

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 130, 40)
	light.Range = 22
	light.Brightness = 3
	light.Shadows = false
	light.Enabled = false
	light.Parent = rock

	-- Annonce au sol pendant la chute : cercle runique rouge qui se resserre en tournant
	local warn, warnDecal = groundDecal("MeteorWarn", fxAssets.AimCircle, Color3.fromRGB(255, 90, 40))

	-- Cratère : trace brûlée + fissures de lave (au-dessus) qui s'éteignent
	local crater, craterDecal = groundDecal("Crater", fxAssets.Crater, Color3.new(1, 1, 1))
	local cracksDecal = Instance.new("Decal")
	cracksDecal.Face = Enum.NormalId.Top
	cracksDecal.Texture = fxAssets.LavaCracks
	cracksDecal.Transparency = 1
	cracksDecal.ZIndex = 2
	cracksDecal.Parent = crater

	local debris = {}
	for _ = 1, DEBRIS_COUNT do
		local chunk = fxPart("Debris")
		local mesh = rockMesh(chunk, Vector3.one)
		table.insert(debris, { part = chunk, mesh = mesh, velocity = Vector3.zero, spin = Vector3.zero, cframe = CFrame.identity })
	end

	table.insert(fxPool, {
		rock = rock,
		halo = halo,
		haloImage = haloImage,
		tailFire = tailFire,
		tailSmoke = tailSmoke,
		tailSparks = tailSparks,
		trail = trail,
		light = light,
		warn = warn,
		warnDecal = warnDecal,
		crater = crater,
		craterDecal = craterDecal,
		cracksDecal = cracksDecal,
		debris = debris,
		from = Vector3.zero,
		target = Vector3.zero,
		radius = 0,
		start = 0,
		fallTime = 1,
		impacted = false,
		active = false,
	})
end

local function setFalling(fx: Fx, on: boolean)
	fx.rock.Transparency = if on then 0 else 1
	fx.halo.Enabled = on
	fx.tailFire.Enabled = on
	fx.tailSmoke.Enabled = on
	fx.tailSparks.Enabled = on
	fx.trail.Enabled = on
	fx.light.Enabled = on
	if not on then
		fx.rock.CFrame = CFrame.new(0, -100, 0)
	end
end

Trace.connect(fxRemote.OnClientEvent, "Météorite fxRemote", function(position: Vector3, radius: number, fallTime: number)
	-- Prend une météorite libre ; s'il n'y en a pas, la plus ancienne est réutilisée
	local fx = fxPool[1]
	for _, candidate in fxPool do
		if not candidate.active then
			fx = candidate
			break
		end
		if candidate.start < fx.start then
			fx = candidate
		end
	end
	fx.active = true
	fx.impacted = false
	fx.start = fxNow
	fx.fallTime = fallTime
	fx.radius = radius
	fx.target = Vector3.new(position.X, 0, position.Z)
	-- Arrive en diagonale, en restant dans le champ de la caméra isométrique
	fx.from = fx.target + Vector3.new(-26, 42, 10)
	fx.rock.CFrame = CFrame.new(fx.from)
	fx.trail.Enabled = false -- évite un ruban depuis l'ancienne position
	setFalling(fx, true)
	fx.craterDecal.Transparency = 1
	fx.cracksDecal.Transparency = 1
	fx.crater.CFrame = CFrame.new(0, -100, 0)
	for _, chunk in fx.debris do
		chunk.part.Transparency = 1
	end
end)

local function impact(fx: Fx)
	fx.impacted = true
	Trace.mark("météorite : impact")
	setFalling(fx, false)

	local radius = fx.radius
	applyBurstRadius(radius)
	burstPart.CFrame = CFrame.new(fx.target + Vector3.new(0, 1.5, 0))
	flashBurst:Emit(1)
	coreBurst:Emit(8)
	fireBurst:Emit(22)
	sparkBurst:Emit(40)
	smokeColumn:Emit(10)
	dustRing:Emit(16)
	shockRing:Emit(1)
	impactLight.Brightness = 9
	TweenService:Create(impactLight, TweenInfo.new(0.7, Enum.EasingStyle.Quad), { Brightness = 0 }):Play()

	fx.warnDecal.Transparency = 1
	fx.warn.CFrame = CFrame.new(0, -100, 0)
	placeFlat(fx.crater, radius * 2.4, fx.target, 0.04, math.random() * math.pi * 2)
	fx.craterDecal.Transparency = CRATER_OPACITY
	fx.cracksDecal.Transparency = 0

	-- Éclats de roche projetés en cercle, vers le haut
	for _, chunk in fx.debris do
		local angle = math.random() * 2 * math.pi
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local s = 0.7 + math.random() * 1
		chunk.part.Size = Vector3.one * s
		chunk.mesh.Scale = Vector3.one * s / meteorMesh.MeshSize
		chunk.part.Transparency = 0
		chunk.cframe = CFrame.new(fx.target + out * 1.5 + Vector3.new(0, 1, 0))
		chunk.velocity = out * (12 + math.random() * 16) + Vector3.new(0, 28 + math.random() * 18, 0)
		chunk.spin = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 20
	end

	-- Tremblement de caméra si l'impact est proche du joueur
	local root = getRoot()
	local camera = workspace.CurrentCamera
	if root and camera then
		local distance = (Vector3.new(root.Position.X, 0, root.Position.Z) - fx.target).Magnitude
		if distance < 80 then
			camera:SetAttribute("ShakeUntil", os.clock() + 0.4)
			camera:SetAttribute("ShakeStrength", 1.6 * (1 - distance / 80))
		end
	end
end

local function updateFx(now: number, dt: number)
	for _, fx in fxPool do
		if not fx.active then
			continue
		end
		local t = (now - fx.start) / fx.fallTime
		if t < 1 then
			-- Chute accélérée, la roche tourne sur elle-même
			local pos = fx.from:Lerp(fx.target + Vector3.new(0, 1.5, 0), t * t)
			fx.rock.CFrame = CFrame.new(pos) * CFrame.Angles(now * 5, now * 3, 0)
			fx.haloImage.Rotation = now * 90
			fx.trail.Enabled = t > 0.05
			-- Le cercle d'annonce se resserre, tourne de plus en plus vite et s'intensifie
			placeFlat(fx.warn, fx.radius * 2 / AIM_ART * (1.25 - 0.25 * t), fx.target, 0.06, now * (1.5 + 4 * t))
			fx.warnDecal.Transparency = 0.7 - 0.55 * t
			continue
		end
		if not fx.impacted then
			impact(fx)
		end

		local since = now - fx.start - fx.fallTime
		-- Éclats : chute balistique puis disparition
		if since < DEBRIS_TIME then
			for _, chunk in fx.debris do
				chunk.velocity += DEBRIS_GRAVITY * dt
				local p = chunk.cframe.Position + chunk.velocity * dt
				if p.Y < 0.3 then
					p = Vector3.new(p.X, 0.3, p.Z)
					chunk.velocity = Vector3.new(chunk.velocity.X * 0.4, -chunk.velocity.Y * 0.25, chunk.velocity.Z * 0.4)
				end
				local s = chunk.spin * dt
				chunk.cframe = CFrame.new(p) * chunk.cframe.Rotation * CFrame.Angles(s.X, s.Y, s.Z)
				chunk.part.CFrame = chunk.cframe
				chunk.part.Transparency = math.clamp((since - DEBRIS_TIME * 0.7) / (DEBRIS_TIME * 0.3), 0, 1)
			end
		elseif fx.debris[1].part.Transparency < 1 then
			for _, chunk in fx.debris do
				chunk.part.Transparency = 1
				chunk.part.CFrame = CFrame.new(0, -100, 0)
			end
		end
		-- Cratère : la lave refroidit vite, la trace brûlée s'efface ensuite
		fx.cracksDecal.Transparency = math.clamp((since - 0.25) / CRACKS_COOL_TIME, 0, 1)
		fx.craterDecal.Transparency = CRATER_OPACITY
			+ (1 - CRATER_OPACITY) * math.clamp((since - CRATER_TIME * 0.6) / (CRATER_TIME * 0.4), 0, 1)
		if since >= CRATER_TIME then
			fx.active = false
			fx.craterDecal.Transparency = 1
			fx.cracksDecal.Transparency = 1
			fx.crater.CFrame = CFrame.new(0, -100, 0)
		end
	end
end

---------------------------------------------------------------------------
-- Boucle : bouton, visée, effets
---------------------------------------------------------------------------

Trace.connect(RunService.RenderStepped, "Météorite RenderStepped", function(dt)
	local now = os.clock()
	local unlocked = player:GetAttribute("MeteorUnlocked") == 1
	-- Caché pendant le choix des cartes (sinon il passe par-dessus)
	button.Visible = unlocked and (player:GetAttribute("UpgradeChoices") or "") == ""

	if unlocked then
		local remaining = remainingCooldown()
		local cooldown = FireballOrbit.getStat(player, "MeteorCooldown")
		SpellBar.setCooldown(spellButton, remaining / cooldown, remaining)
		if remaining > 0 and aiming then
			setAiming(false)
		end
	end

	if aiming then
		if not UserInputService.TouchEnabled then
			local location = UserInputService:GetMouseLocation()
			aimPosition = groundFromRay(workspace.CurrentCamera:ViewportPointToRay(location.X, location.Y)) or aimPosition
		end
		local position = aimPosition
		if position then
			local radius = FireballOrbit.getStat(player, "MeteorRadius")
			-- Cercle runique qui tourne lentement et pulse
			placeFlat(indicator, radius * 2 / AIM_ART, position, 0.08, now * 0.8)
			indicatorDecal.Transparency = 0.15 + 0.1 * math.sin(now * 6)
		end
	end

	fxNow += dt * fxTimeScale
	updateFx(fxNow, dt * fxTimeScale)
end)

-- Pas de visée qui reste active si le jeu passe en pause
player:GetAttributeChangedSignal("UpgradeChoices"):Connect(function()
	if (player:GetAttribute("UpgradeChoices") or "") ~= "" then
		setAiming(false)
	end
end)

-- Petit rebond quand le sort est de nouveau prêt
local wasReady = true
Trace.connect(RunService.Heartbeat, "Météorite Heartbeat", function()
	local ready = remainingCooldown() <= 0
	if ready and not wasReady and button.Visible then
		buttonScale.Scale = 1.25
		TweenService:Create(buttonScale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	wasReady = ready
end)

Trace.done("Init Météorite", initStart)
