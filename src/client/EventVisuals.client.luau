-- Affichage des événements de partie (Events.luau) :
--   * nuit : le brouillard se resserre autour du joueur et l'image s'assombrit ;
--   * sanctuaire : cercle lumineux au sol, colonne de lumière, jauge de canalisation ;
--   * chasse : anneau doré sous le slime à attraper ;
--   * flèche au bord de l'écran vers le sanctuaire / le slime doré quand il est hors champ.
-- Lit les attributs du workspace RunEvent, ShrineX/Z/Radius/Progress, HuntId, RunState.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local EnemyRegistry = require(script.Parent.EnemyRegistry)

local player = Players.LocalPlayer
local GOLD = Color3.fromRGB(255, 205, 70)
local SHRINE_COLOR = Color3.fromRGB(120, 230, 255)
local FLAT = CFrame.Angles(0, 0, math.pi / 2)

---------------------------------------------------------------------------
-- Nuit : brouillard serré (la caméra est à ~110 studs du joueur) + correction de couleur
---------------------------------------------------------------------------

local dayFog = { FogStart = Lighting.FogStart, FogEnd = Lighting.FogEnd, FogColor = Lighting.FogColor }
local NIGHT_FOG = { FogStart = 112, FogEnd = 150, FogColor = Color3.fromRGB(12, 14, 34) }

local night = Instance.new("ColorCorrectionEffect")
night.Name = "NightEvent"
night.Enabled = false
night.Parent = Lighting

local nightOn = false
local function setNight(on: boolean)
	if on == nightOn then
		return
	end
	nightOn = on
	local info = TweenInfo.new(1.5, Enum.EasingStyle.Sine)
	if on then
		dayFog = { FogStart = Lighting.FogStart, FogEnd = Lighting.FogEnd, FogColor = Lighting.FogColor }
		night.Enabled = true
		TweenService:Create(Lighting, info, NIGHT_FOG):Play()
		TweenService:Create(night, info, { Brightness = -0.12, Saturation = -0.35, TintColor = Color3.fromRGB(170, 185, 255) }):Play()
	else
		TweenService:Create(Lighting, info, dayFog):Play()
		local tween = TweenService:Create(night, info, { Brightness = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) })
		tween:Play()
		tween.Completed:Once(function()
			if not nightOn then
				night.Enabled = false
			end
		end)
	end
end

---------------------------------------------------------------------------
-- Sanctuaire et anneau de chasse
---------------------------------------------------------------------------

local folder = Instance.new("Folder")
folder.Name = "EventVisuals"
folder.Parent = workspace

local function newPart(name: string, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	return part
end

local shrineRim = newPart("ShrineRim", SHRINE_COLOR)
shrineRim.Shape = Enum.PartType.Cylinder
shrineRim.Transparency = 0.6
local shrineFill = newPart("ShrineFill", Color3.fromRGB(255, 255, 255))
shrineFill.Shape = Enum.PartType.Cylinder
shrineFill.Transparency = 0.35
local shrineBeam = newPart("ShrineBeam", SHRINE_COLOR)
shrineBeam.Shape = Enum.PartType.Cylinder
shrineBeam.Transparency = 0.55
local huntRing = newPart("HuntRing", GOLD)
huntRing.Shape = Enum.PartType.Cylinder
huntRing.Material = Enum.Material.ForceField
huntRing.Transparency = 0.1

---------------------------------------------------------------------------
-- Flèche vers l'objectif (bord de l'écran)
---------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "EventPointer"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 4
gui.Parent = player:WaitForChild("PlayerGui")

local arrow = Instance.new("Frame")
arrow.Name = "Arrow"
arrow.AnchorPoint = Vector2.new(0.5, 0.5)
arrow.Size = UDim2.fromOffset(46, 46)
arrow.BackgroundTransparency = 1
arrow.Visible = false
arrow.Parent = gui
-- Chevron dessiné avec deux barres en V (pas d'image à charger)
for _, side in { -1, 1 } do
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = UDim2.new(0.5, side * 6, 0.5, 0)
	bar.Size = UDim2.fromOffset(8, 28)
	bar.Rotation = side * -35
	bar.BackgroundColor3 = GOLD
	bar.BorderSizePixel = 0
	bar.Parent = arrow
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = bar
	local s = Instance.new("UIStroke")
	s.Thickness = 2
	s.Color = Color3.fromRGB(40, 20, 0)
	s.Parent = bar
end
local arrowScale = Instance.new("UIScale")
arrowScale.Parent = arrow

local EDGE = 50 -- marge au bord de l'écran (px)

local function pointAt(world: Vector3?, color: Color3)
	if not world then
		arrow.Visible = false
		return
	end
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	local screen, onScreen = camera:WorldToViewportPoint(world)
	local inside = onScreen and screen.X > EDGE and screen.X < viewport.X - EDGE and screen.Y > EDGE and screen.Y < viewport.Y - EDGE
	if inside then
		arrow.Visible = false
		return
	end
	local center = viewport / 2
	local dir = Vector2.new(screen.X, screen.Y) - center
	if not onScreen then
		dir = -dir -- derrière la caméra : WorldToViewportPoint renvoie le point miroir
	end
	if dir.Magnitude < 1 then
		arrow.Visible = false
		return
	end
	dir = dir.Unit
	-- Intersection avec le rectangle de l'écran moins la marge
	local half = center - Vector2.new(EDGE, EDGE)
	local t = math.min(half.X / math.max(math.abs(dir.X), 1e-3), half.Y / math.max(math.abs(dir.Y), 1e-3))
	local pos = center + dir * t
	arrow.Position = UDim2.fromOffset(pos.X, pos.Y)
	arrow.Rotation = math.deg(math.atan2(dir.Y, dir.X)) - 90 + 180
	for _, bar in arrow:GetChildren() do
		if bar:IsA("Frame") then
			bar.BackgroundColor3 = color
		end
	end
	arrowScale.Scale = 0.9 + 0.12 * math.sin(os.clock() * 6)
	arrow.Visible = true
end

---------------------------------------------------------------------------
-- Boucle
---------------------------------------------------------------------------

local PARK = CFrame.new(0, -300, 0)

Trace.connect(RunService.RenderStepped, "Événements RenderStepped", function()
	local playing = workspace:GetAttribute("RunState") == "playing"
	local event = if playing then workspace:GetAttribute("RunEvent") else nil
	setNight(event == "night")

	local now = os.clock()
	local target: Vector3? = nil
	local targetColor = GOLD

	-- Sanctuaire
	local sx, sz = workspace:GetAttribute("ShrineX"), workspace:GetAttribute("ShrineZ")
	if event == "shrine" and type(sx) == "number" and type(sz) == "number" then
		local radius = workspace:GetAttribute("ShrineRadius") or 7
		local progress = workspace:GetAttribute("ShrineProgress") or 0
		shrineRim.Size = Vector3.new(0.12, radius * 2, radius * 2)
		shrineRim.CFrame = CFrame.new(sx, 0.07, sz) * FLAT
		local inner = math.max(0.1, radius * progress)
		shrineFill.Size = Vector3.new(0.12, inner * 2, inner * 2)
		shrineFill.CFrame = CFrame.new(sx, 0.1, sz) * FLAT
		local pulse = 1 + 0.08 * math.sin(now * 4)
		shrineBeam.Size = Vector3.new(26, 2.4 * pulse, 2.4 * pulse)
		shrineBeam.CFrame = CFrame.new(sx, 13, sz) * FLAT
		for _, part in { shrineRim, shrineFill, shrineBeam } do
			part.Parent = folder
		end
		target = Vector3.new(sx, 2, sz)
		targetColor = SHRINE_COLOR
	else
		for _, part in { shrineRim, shrineFill, shrineBeam } do
			part.Parent = nil
		end
	end

	-- Chasse : anneau sous le slime doré
	local huntId = workspace:GetAttribute("HuntId")
	local huntTop = if event == "hunt" and type(huntId) == "number" then EnemyRegistry.getTop(huntId) else nil
	if huntTop then
		local visual = EnemyRegistry.visuals[huntId :: number]
		local pos = visual.renderPos
		local size = (visual.halfHeight or 1) * 5 * (1 + 0.1 * math.sin(now * 8))
		huntRing.Size = Vector3.new(0.15, size, size)
		huntRing.CFrame = CFrame.new(pos.X, 0.1, pos.Z) * FLAT
		huntRing.Parent = folder
		target = huntTop
		targetColor = GOLD
	else
		huntRing.Parent = nil
		huntRing.CFrame = PARK
	end

	pointAt(target, targetColor)
end)

Trace.done("Init Événements", initStart)
