-- Écran du coffre (laissé par un boss) : roulette d'icônes qui ralentit et s'arrête sur
-- chaque bonus gagné. Les bonus sont déjà appliqués par le serveur ; cet écran les montre
-- tant que l'attribut ChestRewards ("n|id1,id2") n'est pas vide, puis le bouton renvoie
-- Remotes.CloseChest (le jeu reprend).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)

local player = Players.LocalPlayer
local closeRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CloseChest") :: RemoteEvent

local FONT = Enum.Font.FredokaOne
local GOLD = Color3.fromRGB(255, 205, 70)
local DARK = Color3.fromRGB(15, 10, 25)

local upgradesById = {}
for _, upgrade in Config.Upgrades do
	upgradesById[upgrade.Id] = upgrade
end

local gui = Instance.new("ScreenGui")
gui.Name = "ChestUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 10
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local overlay = Instance.new("Frame")
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.fromRGB(8, 5, 18)
overlay.Active = true -- bloque les clics sur les boutons de sort dessous
overlay.BackgroundTransparency = 0.3
overlay.Parent = gui

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = FONT
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextScaled = true
	for k, v in props do
		(label :: any)[k] = v
	end
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = DARK
	stroke.Parent = label
	label.Parent = parent
	return label
end

local title = text(overlay, {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 104), -- sous la barre d'XP
	Size = UDim2.new(0.8, 0, 0, 44),
	Text = "COFFRE !",
	TextColor3 = GOLD,
})

-- Rayons derrière le coffre
local rays = Instance.new("ImageLabel")
rays.BackgroundTransparency = 1
rays.Image = Config.Assets.Fx.Flash
rays.ImageColor3 = GOLD
rays.ImageTransparency = 0.3
rays.AnchorPoint = Vector2.new(0.5, 0.5)
rays.Position = UDim2.fromScale(0.5, 0.36)
rays.Size = UDim2.fromOffset(260, 260)
rays.Parent = overlay
TweenService:Create(rays, TweenInfo.new(8, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), { Rotation = 360 }):Play()

local chestIcon = Icons.ui("chest", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.36),
	Size = UDim2.fromOffset(120, 120),
})
chestIcon.Parent = overlay

local row = Instance.new("Frame")
row.AnchorPoint = Vector2.new(0.5, 0)
row.Position = UDim2.fromScale(0.5, 0.48)
row.Size = UDim2.fromScale(0.94, 0.35)
row.BackgroundTransparency = 1
row.Parent = overlay
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Center
layout.Padding = UDim.new(0.02, 0)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = row

local button = Instance.new("TextButton")
button.AnchorPoint = Vector2.new(0.5, 0)
button.Position = UDim2.fromScale(0.5, 0.85)
button.Size = UDim2.fromOffset(200, 54)
button.BackgroundColor3 = Color3.fromRGB(70, 190, 90)
button.Font = FONT
button.TextScaled = true
button.TextColor3 = Color3.new(1, 1, 1)
button.Text = "Super !"
button.AutoButtonColor = true
button.Parent = overlay
do
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 14)
	c.Parent = button
	local s = Instance.new("UIStroke")
	s.Thickness = 3
	s.Color = DARK
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = button
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, 8)
	p.PaddingBottom = UDim.new(0, 8)
	p.Parent = button
end

local currentKey = ""
local token = 0
local sent = false

-- Une case : roulette d'icônes, puis le bonus gagné avec son nom
local function makeSlot(index: number, reward, stopAt: number, myToken: number)
	local slot = Instance.new("Frame")
	slot.LayoutOrder = index
	slot.Size = UDim2.fromScale(0.3, 1)
	slot.BackgroundColor3 = Color3.fromRGB(30, 22, 50)
	slot.Parent = row
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 0.72
	ratio.Parent = slot
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(200, 280)
	limit.Parent = slot
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.08, 0)
	c.Parent = slot
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(90, 80, 120)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = slot
	local scale = Instance.new("UIScale")
	scale.Parent = slot

	local iconHolder = Instance.new("Frame")
	iconHolder.BackgroundTransparency = 1
	iconHolder.AnchorPoint = Vector2.new(0.5, 0)
	iconHolder.Position = UDim2.fromScale(0.5, 0.08)
	iconHolder.Size = UDim2.fromScale(0.7, 0.5)
	iconHolder.Parent = slot
	local function showIcon(upgrade)
		for _, child in iconHolder:GetChildren() do
			child:Destroy()
		end
		local icon = Icons.forUpgrade(upgrade, { Size = UDim2.fromScale(1, 1) })
		icon.Parent = iconHolder
	end

	local name = text(slot, {
		Position = UDim2.fromScale(0.06, 0.6),
		Size = UDim2.fromScale(0.88, 0.14),
		Text = "",
	})
	local desc = text(slot, {
		Position = UDim2.fromScale(0.08, 0.76),
		Size = UDim2.fromScale(0.84, 0.2),
		Font = Enum.Font.GothamMedium,
		TextColor3 = Color3.fromRGB(220, 214, 235),
		TextWrapped = true,
		Text = "",
	})

	-- Roulette : change d'icône de plus en plus lentement jusqu'à `stopAt`
	task.spawn(function()
		local all = Config.Upgrades
		local start = os.clock()
		local duration = stopAt - start
		while os.clock() < stopAt and token == myToken do
			showIcon(all[math.random(#all)])
			local progress = (os.clock() - start) / math.max(duration, 0.01)
			task.wait(0.05 + 0.2 * progress * progress)
		end
		if token ~= myToken then
			return
		end
		showIcon(reward)
		name.Text = reward.Title
		desc.Text = reward.Description
		stroke.Color = reward.Color
		slot.BackgroundColor3 = reward.Color:Lerp(Color3.fromRGB(30, 22, 50), 0.75)
		scale.Scale = 1.25
		TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end)
end

local function refresh()
	local value = player:GetAttribute("ChestRewards") or ""
	if value == currentKey then
		return
	end
	currentKey = value
	token += 1
	for _, child in row:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local list = string.match(value, "^%d+|(.+)$")
	if not list then
		gui.Enabled = false
		return
	end
	local myToken = token
	sent = false
	gui.Enabled = true
	Trace.mark("coffre affiché : " .. list)
	local rewards = string.split(list, ",")
	title.Text = if #rewards > 1 then "COFFRE ! ×" .. #rewards else "COFFRE !"
	button.Visible = false

	-- Le coffre tremble puis s'ouvre
	chestIcon.Visible = true
	chestIcon.Rotation = 0
	local shake = TweenService:Create(chestIcon, TweenInfo.new(0.08, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 6, true), { Rotation = 12 })
	shake:Play()
	local now = os.clock()
	for index, id in rewards do
		local reward = upgradesById[id]
		if reward then
			makeSlot(index, reward, now + 1.1 + 0.45 * (index - 1), myToken)
		end
	end
	task.delay(1.2 + 0.45 * #rewards, function()
		if token == myToken then
			button.Visible = true
		end
	end)
end

button.Activated:Connect(function()
	if sent then
		return
	end
	sent = true
	closeRemote:FireServer()
end)

player:GetAttributeChangedSignal("ChestRewards"):Connect(refresh)
refresh()

Trace.done("Init Écran coffre", initStart)
