-- Marchand de pause (Config.Merchant) : pendant la pause entre deux vagues, un étal s'ouvre
-- au-dessus du bouton « Prêt ». Le joueur touche un objet pour l'acheter avec les pièces de
-- la partie (attribut RunCoins). Prix et effets toujours affichés, rien d'aléatoire.
-- Le serveur valide tout (Merchant.luau, remote MerchantBuy) et publie les achats de la
-- partie dans l'attribut MerchantCounts ("potion:2,heart:1").
-- Caché pendant les cartes / un coffre, et refermable (×) jusqu'à la pause suivante.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)

local player = Players.LocalPlayer
local buyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("MerchantBuy") :: RemoteEvent

local FONT = Enum.Font.FredokaOne
local GOLD = Color3.fromRGB(255, 205, 70)
local DARK = Color3.fromRGB(15, 10, 25)
local GREEN = Color3.fromRGB(70, 190, 110)
local RED = Color3.fromRGB(200, 70, 80)
local GREY = Color3.fromRGB(90, 85, 110)
local items = Config.Merchant.Items

local gui = Instance.new("ScreenGui")
gui.Name = "MerchantUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5 -- comme RunUI : sous les cartes, le coffre et l'écran de fin
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, thickness: number, color: Color3): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Thickness = thickness
	s.Color = color
	s.Parent = parent
	return s
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = FONT
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeColor3 = DARK
	l.TextStrokeTransparency = 0.3
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

---------------------------------------------------------------------------
-- Panneau
---------------------------------------------------------------------------

local panel = Instance.new("Frame")
panel.Name = "Stall"
panel.AnchorPoint = Vector2.new(0.5, 1)
panel.Position = UDim2.new(0.5, 0, 1, -92) -- au-dessus du bouton « Prêt » de RunUI
panel.Size = UDim2.new(0.9, 0, 0, 196)
panel.BackgroundColor3 = Color3.new(1, 1, 1)
panel.Visible = false
panel.Parent = gui
corner(panel, 14)
stroke(panel, 3, GOLD)
local panelLimit = Instance.new("UISizeConstraint")
panelLimit.MaxSize = Vector2.new(800, math.huge)
panelLimit.Parent = panel
local panelGradient = Instance.new("UIGradient")
panelGradient.Rotation = 90
panelGradient.Color = ColorSequence.new(Color3.fromRGB(70, 52, 118), Color3.fromRGB(26, 18, 48))
panelGradient.Parent = panel
local panelScale = Instance.new("UIScale")
panelScale.Parent = panel

label(panel, {
	Name = "Title",
	Position = UDim2.fromOffset(16, 6),
	Size = UDim2.new(0.5, 0, 0, 24),
	Text = "Marchand",
	TextSize = 20,
	TextColor3 = GOLD,
	TextXAlignment = Enum.TextXAlignment.Left,
})

-- Pièces de la partie, à droite du titre
local purse = Instance.new("Frame")
purse.Name = "Purse"
purse.AnchorPoint = Vector2.new(1, 0)
purse.Position = UDim2.new(1, -46, 0, 6)
purse.Size = UDim2.fromOffset(120, 24)
purse.BackgroundTransparency = 1
purse.Parent = panel
local purseLayout = Instance.new("UIListLayout")
purseLayout.FillDirection = Enum.FillDirection.Horizontal
purseLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
purseLayout.VerticalAlignment = Enum.VerticalAlignment.Center
purseLayout.Padding = UDim.new(0, 4)
purseLayout.SortOrder = Enum.SortOrder.LayoutOrder
purseLayout.Parent = purse
Icons.ui("coins", { Size = UDim2.fromOffset(22, 22), LayoutOrder = 1 }).Parent = purse
local purseLabel = label(purse, {
	LayoutOrder = 2,
	AutomaticSize = Enum.AutomaticSize.X,
	Size = UDim2.new(0, 0, 1, 0),
	Text = "0",
	TextSize = 20,
	TextColor3 = GOLD,
})

local closeButton = Instance.new("TextButton")
closeButton.Name = "Close"
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -8, 0, 4)
closeButton.Size = UDim2.fromOffset(28, 28)
closeButton.BackgroundColor3 = Color3.fromRGB(60, 45, 95)
closeButton.Font = FONT
closeButton.Text = "×"
closeButton.TextSize = 22
closeButton.TextColor3 = Color3.new(1, 1, 1)
closeButton.Parent = panel
corner(closeButton, 14)

local row = Instance.new("Frame")
row.Name = "Items"
row.Position = UDim2.fromOffset(10, 36)
row.Size = UDim2.new(1, -20, 1, -46)
row.BackgroundTransparency = 1
row.Parent = panel
local rowLayout = Instance.new("UIListLayout")
rowLayout.FillDirection = Enum.FillDirection.Horizontal
rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
rowLayout.Padding = UDim.new(0, 6)
rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
rowLayout.Parent = row

---------------------------------------------------------------------------
-- Objets
---------------------------------------------------------------------------

type Tile = {
	item: any,
	button: TextButton,
	scale: UIScale,
	stock: TextLabel,
	price: TextLabel,
	priceBack: Frame,
	bought: number,
}

local tiles: { Tile } = {}
local tileWidth = UDim.new(1 / #items, -6 * (#items - 1) / #items)

for index, item in items do
	local button = Instance.new("TextButton")
	button.Name = item.Id
	button.LayoutOrder = index
	button.Size = UDim2.new(tileWidth.Scale, tileWidth.Offset, 1, 0)
	button.BackgroundColor3 = Color3.fromRGB(38, 28, 68)
	button.AutoButtonColor = true
	button.Text = ""
	button.Parent = row
	corner(button, 10)
	stroke(button, 2, Color3.fromRGB(110, 90, 170))
	local scale = Instance.new("UIScale")
	scale.Parent = button

	local icon = Icons.forKey(item.Icon, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		Size = UDim2.fromOffset(40, 40),
	})
	icon.Parent = button

	label(button, {
		Position = UDim2.new(0, 4, 0, 48),
		Size = UDim2.new(1, -8, 0, 18),
		Text = item.Title,
		TextScaled = true,
	})
	label(button, {
		Position = UDim2.new(0, 4, 0, 67),
		Size = UDim2.new(1, -8, 0, 30),
		Text = item.Description,
		TextSize = 12,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(210, 205, 235),
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	local stock = label(button, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -5, 0, 3),
		Size = UDim2.fromOffset(40, 14),
		Text = "",
		TextSize = 12,
		TextColor3 = Color3.fromRGB(190, 185, 215),
		TextXAlignment = Enum.TextXAlignment.Right,
	})

	local priceBack = Instance.new("Frame")
	priceBack.AnchorPoint = Vector2.new(0.5, 1)
	priceBack.Position = UDim2.new(0.5, 0, 1, -6)
	priceBack.Size = UDim2.new(1, -12, 0, 26)
	priceBack.BackgroundColor3 = GREEN
	priceBack.Parent = button
	corner(priceBack, 8)
	stroke(priceBack, 2, DARK)
	local price = label(priceBack, {
		Size = UDim2.fromScale(1, 1),
		Text = "",
		TextSize = 16,
	})

	local tile: Tile = { item = item, button = button, scale = scale, stock = stock, price = price, priceBack = priceBack, bought = 0 }
	table.insert(tiles, tile)
	button.Activated:Connect(function()
		buyRemote:FireServer(item.Id)
	end)
end

---------------------------------------------------------------------------
-- État
---------------------------------------------------------------------------

local function readCounts(): { [string]: number }
	local counts = {}
	for id, n in string.gmatch(player:GetAttribute("MerchantCounts") or "", "([%w_]+):(%d+)") do
		counts[id] = tonumber(n) or 0
	end
	return counts
end

local function refreshItems()
	local coins = player:GetAttribute("RunCoins") or 0
	local counts = readCounts()
	local fullHealth = (player:GetAttribute("Health") or 0) >= (player:GetAttribute("MaxHealth") or math.huge)
	purseLabel.Text = tostring(coins)
	for _, tile in tiles do
		local item = tile.item
		local bought = counts[item.Id] or 0
		if bought > tile.bought then
			-- Achat confirmé par le serveur : petit rebond
			tile.scale.Scale = 1.12
			TweenService:Create(tile.scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		end
		tile.bought = bought
		tile.stock.Text = if item.Max <= 5 then string.format("%d/%d", bought, item.Max) else ""
		local cost = Config.merchantPrice(item, bought)
		local soldOut = bought >= item.Max
		local useless = item.Heal ~= nil and fullHealth
		if soldOut then
			tile.price.Text = "Épuisé"
			tile.priceBack.BackgroundColor3 = GREY
		elseif useless then
			tile.price.Text = "PV pleins"
			tile.priceBack.BackgroundColor3 = GREY
		else
			tile.price.Text = tostring(cost)
			tile.priceBack.BackgroundColor3 = if coins >= cost then GREEN else RED
		end
		local available = not soldOut and not useless and coins >= cost
		tile.button.Active = available
		tile.button.AutoButtonColor = available
		tile.button.BackgroundTransparency = if available then 0 else 0.45
	end
end

local closedForWave = -1
local shown = false

local function refreshVisible()
	local wave = workspace:GetAttribute("RunWave") or 0
	local inBreak = workspace:GetAttribute("RunPhase") == "break" and wave > 0
	local busy = (player:GetAttribute("UpgradeChoices") or "") ~= "" or (player:GetAttribute("ChestRewards") or "") ~= ""
	local show = inBreak
		and not busy
		and closedForWave ~= wave
		and workspace:GetAttribute("RunState") == "playing"
		and not player:GetAttribute("Dead")
	if show and not shown then
		refreshItems()
		panelScale.Scale = 0.85
		TweenService:Create(panelScale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	shown = show
	panel.Visible = show
end

closeButton.Activated:Connect(function()
	closedForWave = workspace:GetAttribute("RunWave") or 0
	refreshVisible()
end)

for _, name in { "RunPhase", "RunWave", "RunState" } do
	workspace:GetAttributeChangedSignal(name):Connect(refreshVisible)
end
for _, name in { "UpgradeChoices", "ChestRewards", "Dead" } do
	player:GetAttributeChangedSignal(name):Connect(refreshVisible)
end
for _, name in { "RunCoins", "MerchantCounts", "Health", "MaxHealth" } do
	player:GetAttributeChangedSignal(name):Connect(function()
		if shown then
			refreshItems()
		end
	end)
end
refreshItems()
refreshVisible()
