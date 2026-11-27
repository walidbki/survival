-- Barre des sorts : boutons ronds alignés en bas à droite de l'écran
-- (sous le pouce droit sur mobile ; le jeu n'a pas de saut, donc pas de bouton saut).
-- Chaque sort (Meteor.client.luau, Phoenix.client.luau…) y crée son bouton ;
-- un bouton caché ne prend pas de place, les autres se recentrent.
-- Bouton : anneau doré peint (Config.Assets.SpellButton) + icône de l'atlas (Icons.luau).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)

local FONT = Enum.Font.FredokaOne
local BUTTON_SIZE = 70
local INNER = 0.7 -- diamètre de la vitre (intérieur de l'anneau), en fraction du bouton

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "SpellBar"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local row = Instance.new("Frame")
row.Name = "Row"
row.AnchorPoint = Vector2.new(1, 1)
row.Position = UDim2.new(1, -28, 1, -24)
row.Size = UDim2.fromOffset(0, BUTTON_SIZE)
row.AutomaticSize = Enum.AutomaticSize.X
row.BackgroundTransparency = 1
row.Parent = gui

local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 12)
layout.Parent = row

export type SpellButton = {
	button: ImageButton,
	stroke: UIStroke, -- cercle autour de la vitre : mis en évidence pendant la visée
	scale: UIScale,
	shade: Frame, -- voile de recharge (piloté par SpellBar.setCooldown)
	shadeGradient: UIGradient,
	icon: GuiObject, -- ImageLabel, ou pastille tant que l'atlas du kit n'est pas envoyé
	cooldownText: TextLabel,
}

export type Options = {
	name: string,
	icon: string, -- clé de Config.Assets.IconCells, ou "knight:charge" (atlas de kit)
	key: string, -- touche affichée (cachée sur écran tactile)
	order: number,
	stroke: Color3, -- couleur du cercle de mise en évidence
}

local SpellBar = {}

local function circle(parent: Instance, name: string, size: number, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.Size = UDim2.fromScale(size, size)
	f.BackgroundTransparency = 1
	f.ZIndex = z
	f.Parent = parent
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = f
	return f
end

function SpellBar.createButton(opts: Options): SpellButton
	local button = Instance.new("ImageButton")
	button.Name = opts.name
	button.LayoutOrder = opts.order
	button.Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE)
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Image = Config.Assets.SpellButton
	button.Visible = false
	button.Parent = row
	local scale = Instance.new("UIScale")
	scale.Parent = button

	local icon = Icons.forKey(opts.icon, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.6),
		ZIndex = 2,
	}, opts.stroke)
	icon.Parent = button

	-- Voile de recharge : disque sombre dont la partie basse reste opaque
	-- sur une hauteur proportionnelle au temps restant (UIGradient)
	local shade = circle(button, "Cooldown", INNER, 3)
	shade.BackgroundColor3 = Color3.fromRGB(10, 8, 20)
	shade.BackgroundTransparency = 0.3
	shade.Visible = false
	local shadeGradient = Instance.new("UIGradient")
	shadeGradient.Rotation = 90
	shadeGradient.Parent = shade

	local glow = circle(button, "Highlight", INNER + 0.02, 4)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = opts.stroke
	stroke.Transparency = 0.35
	stroke.Parent = glow

	local cooldownText = Instance.new("TextLabel")
	cooldownText.BackgroundTransparency = 1
	cooldownText.Size = UDim2.fromScale(1, 1)
	cooldownText.Font = FONT
	cooldownText.TextSize = 26
	cooldownText.TextColor3 = Color3.new(1, 1, 1)
	cooldownText.TextStrokeTransparency = 0.2
	cooldownText.Text = ""
	cooldownText.ZIndex = 5
	cooldownText.Parent = button

	local keyHint = Instance.new("TextLabel")
	keyHint.AnchorPoint = Vector2.new(0.5, 0.5)
	keyHint.Position = UDim2.fromScale(0.86, 0.14)
	keyHint.Size = UDim2.fromOffset(22, 22)
	keyHint.BackgroundColor3 = Color3.fromRGB(25, 20, 35)
	keyHint.Font = FONT
	keyHint.TextSize = 14
	keyHint.Text = opts.key
	keyHint.TextColor3 = Color3.new(1, 1, 1)
	keyHint.ZIndex = 6
	keyHint.Visible = not UserInputService.TouchEnabled
	keyHint.Parent = button
	local hintCorner = Instance.new("UICorner")
	hintCorner.CornerRadius = UDim.new(1, 0)
	hintCorner.Parent = keyHint
	local hintStroke = Instance.new("UIStroke")
	hintStroke.Thickness = 2
	hintStroke.Color = Color3.fromRGB(255, 205, 70)
	hintStroke.Parent = keyHint

	return {
		button = button,
		stroke = stroke,
		scale = scale,
		shade = shade,
		shadeGradient = shadeGradient,
		icon = icon,
		cooldownText = cooldownText,
	}
end

-- ratio = part de la recharge restante (0 = prêt). L'icône est grisée pendant la recharge.
function SpellBar.setCooldown(sb: SpellButton, ratio: number, remaining: number)
	ratio = math.clamp(ratio, 0, 1)
	sb.shade.Visible = ratio > 0
	if ratio > 0 then
		local edge = math.clamp(1 - ratio, 0.002, 0.996)
		sb.shadeGradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(edge, 1),
			NumberSequenceKeypoint.new(edge + 0.003, 0),
			NumberSequenceKeypoint.new(1, 0),
		})
	end
	if sb.icon:IsA("ImageLabel") then
		sb.icon.ImageColor3 = if ratio > 0 then Color3.fromRGB(150, 150, 160) else Color3.new(1, 1, 1)
	end
	sb.cooldownText.Text = if remaining > 0 then tostring(math.ceil(remaining)) else ""
end

return SpellBar
