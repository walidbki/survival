-- Flèches au bord de l'écran vers les derniers slimes d'une vague : pendant la phase "clear"
-- (plus d'apparitions, il faut tout tuer), quand il en reste Config.Run.Rush.ArrowsBelow ou
-- moins. Les slimes déjà à l'écran n'ont pas de flèche.
-- Positions lues dans EnemyRegistry (affichage de EnemyVisuals.client.luau), rien n'est répliqué.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local EnemyRegistry = require(script.Parent.EnemyRegistry)

local initStart = os.clock()
local player = Players.LocalPlayer
local MAX_ARROWS = Config.Run.Rush.ArrowsBelow
local EDGE = 46 -- marge au bord de l'écran (px)
local COLOR = Color3.fromRGB(255, 90, 80)

local gui = Instance.new("ScreenGui")
gui.Name = "WavePointers"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 4
gui.Parent = player:WaitForChild("PlayerGui")

-- Chevron dessiné avec deux barres en V (pas d'image à charger)
local function newArrow(): Frame
	local arrow = Instance.new("Frame")
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.fromOffset(34, 34)
	arrow.BackgroundTransparency = 1
	arrow.Visible = false
	arrow.Parent = gui
	for _, side in { -1, 1 } do
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = UDim2.new(0.5, side * 4.5, 0.5, 0)
		bar.Size = UDim2.fromOffset(6, 21)
		bar.Rotation = side * -35
		bar.BackgroundColor3 = COLOR
		bar.BorderSizePixel = 0
		bar.Parent = arrow
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(1, 0)
		c.Parent = bar
		local s = Instance.new("UIStroke")
		s.Thickness = 2
		s.Color = Color3.fromRGB(40, 0, 0)
		s.Parent = bar
	end
	local scale = Instance.new("UIScale")
	scale.Parent = arrow
	return arrow
end

local arrows: { Frame } = {}
for i = 1, MAX_ARROWS do
	arrows[i] = newArrow()
end

-- Place une flèche au bord de l'écran dans la direction de `world` ; false si le point est à l'écran
local function place(arrow: Frame, world: Vector3, pulse: number): boolean
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	local screen, onScreen = camera:WorldToViewportPoint(world)
	if onScreen and screen.X > EDGE and screen.X < viewport.X - EDGE and screen.Y > EDGE and screen.Y < viewport.Y - EDGE then
		return false
	end
	local center = viewport / 2
	local dir = Vector2.new(screen.X, screen.Y) - center
	if not onScreen then
		dir = -dir -- derrière la caméra : WorldToViewportPoint renvoie le point miroir
	end
	if dir.Magnitude < 1 then
		return false
	end
	dir = dir.Unit
	local half = center - Vector2.new(EDGE, EDGE)
	local t = math.min(half.X / math.max(math.abs(dir.X), 1e-3), half.Y / math.max(math.abs(dir.Y), 1e-3))
	local pos = center + dir * t
	arrow.Position = UDim2.fromOffset(pos.X, pos.Y)
	arrow.Rotation = math.deg(math.atan2(dir.Y, dir.X)) + 90
	local scale = arrow:FindFirstChildOfClass("UIScale")
	if scale then
		scale.Scale = pulse
	end
	return true
end

local shown = 0

local function hideFrom(index: number)
	for i = index, shown do
		arrows[i].Visible = false
	end
	shown = index - 1
end

Trace.connect(RunService.RenderStepped, "Flèches survivants RenderStepped", function()
	local remaining = workspace:GetAttribute("RunRemaining")
	local active = workspace:GetAttribute("RunState") == "playing"
		and workspace:GetAttribute("RunPhase") == "clear"
		and type(remaining) == "number"
		and remaining <= MAX_ARROWS
	if not active then
		if shown > 0 then
			hideFrom(1)
		end
		return
	end
	local pulse = 0.9 + 0.12 * math.sin(os.clock() * 7)
	local count = 0
	for id in EnemyRegistry.visuals do
		if count >= MAX_ARROWS then
			break
		end
		local top = EnemyRegistry.getTop(id)
		if top then
			local arrow = arrows[count + 1]
			if place(arrow, top, pulse) then
				count += 1
				arrow.Visible = true
			end
		end
	end
	for i = count + 1, math.max(shown, count) do
		arrows[i].Visible = false
	end
	shown = count
end)

Trace.done("Init Flèches survivants", initStart)
