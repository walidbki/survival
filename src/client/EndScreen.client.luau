-- Écran de fin de partie (victoire / défaite) et boutique des bonus permanents.
-- Affiché tant que workspace.RunState n'est pas "playing" (Run.luau).
-- Bilan : attribut RunSummary du joueur (JSON). Boutique : Config.Shop, pièces et rangs
-- dans les attributs Coins et Perk_<id> (Profiles.luau) ; achat via Remotes.BuyPerk.
-- « Rejouer » envoie Remotes.RestartRun.
-- Habillage en code (dégradés, bandeau, boutons en relief) ; icônes : Icons.luau, sans emoji.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)
local HubPanels = require(script.Parent.HubPanels)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local restartRemote = remotes:WaitForChild("RestartRun") :: RemoteEvent
local buyRemote = remotes:WaitForChild("BuyPerk") :: RemoteEvent

local FONT = Enum.Font.FredokaOne
local BODY_FONT = Enum.Font.GothamMedium
local WHITE = Color3.new(1, 1, 1)
local GOLD = Color3.fromRGB(255, 205, 70)
local GOLD_DARK = Color3.fromRGB(190, 120, 20)
local DARK = Color3.fromRGB(15, 10, 25)
local SOFT_TEXT = Color3.fromRGB(205, 198, 228)

-- Couleurs des boutons en relief : haut, bas, ombre
type ButtonStyle = { top: Color3, bottom: Color3, shadow: Color3 }
local STYLE_GREEN: ButtonStyle = { top = Color3.fromRGB(120, 230, 110), bottom = Color3.fromRGB(45, 160, 70), shadow = Color3.fromRGB(20, 90, 40) }
local STYLE_GOLD: ButtonStyle = { top = Color3.fromRGB(255, 215, 90), bottom = Color3.fromRGB(225, 140, 25), shadow = Color3.fromRGB(130, 70, 10) }
local STYLE_PURPLE: ButtonStyle = { top = Color3.fromRGB(150, 125, 220), bottom = Color3.fromRGB(95, 70, 170), shadow = Color3.fromRGB(50, 35, 100) }
local STYLE_RED: ButtonStyle = { top = Color3.fromRGB(190, 95, 95), bottom = Color3.fromRGB(130, 50, 55), shadow = Color3.fromRGB(70, 25, 30) }
local STYLE_GREY: ButtonStyle = { top = Color3.fromRGB(130, 125, 150), bottom = Color3.fromRGB(90, 85, 110), shadow = Color3.fromRGB(45, 40, 60) }

local gui = Instance.new("ScreenGui")
gui.Name = "EndScreen"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 12
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------------
-- Petits outils
---------------------------------------------------------------------------

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function border(parent: Instance, thickness: number, color: Color3, transparency: number?)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function gradient(parent: Instance, top: Color3, bottom: Color3)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(top, bottom)
	g.Parent = parent
	return g
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = FONT
	label.TextColor3 = WHITE
	label.TextScaled = true
	local strokeThickness = props.StrokeThickness or 1.5
	for k, v in props do
		if k ~= "StrokeThickness" then
			(label :: any)[k] = v
		end
	end
	if strokeThickness > 0 then
		local s = Instance.new("UIStroke")
		s.Thickness = strokeThickness
		s.Color = DARK
		s.Parent = label
	end
	label.Parent = parent
	return label
end

local function maxText(label: TextLabel, size: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = size
	c.Parent = label
end

-- Bouton en relief : une ombre dessous, la face (dégradé + reflet) s'enfonce à l'appui
type Button3D = {
	root: Frame,
	face: TextButton,
	label: TextLabel,
	setStyle: (ButtonStyle) -> (),
	onClick: (() -> ()) -> (),
}
local DEPTH = 5
local function button3d(parent: Instance, labelText: string, style: ButtonStyle, iconName: string?, props: { [string]: any }): Button3D
	local root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	for k, v in props do
		(root :: any)[k] = v
	end
	root.Parent = parent

	local shadow = Instance.new("Frame")
	shadow.Position = UDim2.fromOffset(0, DEPTH)
	shadow.Size = UDim2.new(1, 0, 1, -DEPTH)
	shadow.BackgroundColor3 = style.shadow
	shadow.Parent = root
	corner(shadow, UDim.new(0, 12))
	border(shadow, 2, DARK)

	local face = Instance.new("TextButton")
	face.AutoButtonColor = false
	face.Text = ""
	face.Size = UDim2.new(1, 0, 1, -DEPTH)
	face.BackgroundColor3 = WHITE
	face.Parent = root
	corner(face, UDim.new(0, 12))
	border(face, 2, DARK)
	local faceGradient = gradient(face, style.top, style.bottom)
	-- Reflet sur la moitié haute
	local shine = Instance.new("Frame")
	shine.Position = UDim2.new(0, 6, 0, 3)
	shine.Size = UDim2.new(1, -12, 0.42, 0)
	shine.BackgroundColor3 = WHITE
	shine.BackgroundTransparency = 0.78
	shine.Parent = face
	corner(shine, UDim.new(0, 8))

	local content = Instance.new("Frame")
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	content.Parent = face
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = content
	if iconName then
		local icon = Icons.ui(iconName, {
			Size = UDim2.fromScale(0.62, 0.62),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			LayoutOrder = 1,
		})
		icon.Parent = content
	end
	local label = text(content, {
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 0.5),
		Text = labelText,
		StrokeThickness = 2,
	})

	local callback: (() -> ())? = nil
	local function setPressed(on: boolean)
		face.Position = UDim2.fromOffset(0, if on then DEPTH - 1 else 0)
	end
	face.MouseButton1Down:Connect(function()
		setPressed(true)
	end)
	face.MouseLeave:Connect(function()
		setPressed(false)
	end)
	face.MouseButton1Up:Connect(function()
		setPressed(false)
	end)
	face.Activated:Connect(function()
		setPressed(false)
		if callback then
			callback()
		end
	end)

	return {
		root = root,
		face = face,
		label = label,
		setStyle = function(newStyle: ButtonStyle)
			faceGradient.Color = ColorSequence.new(newStyle.top, newStyle.bottom)
			shadow.BackgroundColor3 = newStyle.shadow
		end,
		onClick = function(fn: () -> ())
			callback = fn
		end,
	}
end

---------------------------------------------------------------------------
-- Fond et panneau
---------------------------------------------------------------------------

local overlay = Instance.new("Frame")
overlay.Active = true -- bloque les clics sur les boutons de sort dessous
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.fromRGB(5, 3, 12)
overlay.BackgroundTransparency = 0.25
overlay.Parent = gui

-- Rayons derrière le panneau (dorés en victoire, rouges en défaite)
local rays = Instance.new("ImageLabel")
rays.BackgroundTransparency = 1
rays.Image = Config.Assets.Fx.Flash
rays.AnchorPoint = Vector2.new(0.5, 0.5)
rays.Position = UDim2.fromScale(0.5, 0.12)
rays.Size = UDim2.fromScale(0.9, 0.9)
rays.SizeConstraint = Enum.SizeConstraint.RelativeYY
rays.ImageTransparency = 0.55
rays.Parent = overlay
TweenService:Create(rays, TweenInfo.new(14, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), { Rotation = 360 }):Play()

-- Mise en page en proportions du panneau (pas en pixels) : sur téléphone en paysage, l'écran
-- ne fait qu'environ 390 points de haut, des hauteurs fixes y prenaient toute la place.
local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.new(0.5, 0, 0.5, 10)
panel.Size = UDim2.new(0.94, 0, 0.94, -20)
panel.BackgroundColor3 = WHITE
panel.Parent = overlay
corner(panel, UDim.new(0, 20))
border(panel, 4, DARK)
gradient(panel, Color3.fromRGB(58, 42, 96), Color3.fromRGB(24, 17, 44))
local panelLimit = Instance.new("UISizeConstraint")
panelLimit.MaxSize = Vector2.new(720, 560)
panelLimit.Parent = panel
local panelScale = Instance.new("UIScale")
panelScale.Parent = panel
-- Liseré doré intérieur
local inner = Instance.new("Frame")
inner.Position = UDim2.fromOffset(6, 6)
inner.Size = UDim2.new(1, -12, 1, -12)
inner.BackgroundTransparency = 1
inner.Parent = panel
corner(inner, UDim.new(0, 15))
border(inner, 2, GOLD, 0.35)

-- Bandeau du titre, à cheval sur le haut du panneau (petit : le bilan est l'essentiel)
local ribbon = Instance.new("Frame")
ribbon.AnchorPoint = Vector2.new(0.5, 0.5)
ribbon.Position = UDim2.fromScale(0.5, 0)
ribbon.Size = UDim2.fromScale(0.42, 0.11)
ribbon.BackgroundColor3 = WHITE
ribbon.ZIndex = 5
ribbon.Parent = panel
local ribbonLimit = Instance.new("UISizeConstraint")
ribbonLimit.MaxSize = Vector2.new(360, 48)
ribbonLimit.Parent = ribbon
corner(ribbon, UDim.new(0.3, 0))
border(ribbon, 3, DARK)
local ribbonGradient = gradient(ribbon, GOLD, GOLD_DARK)
local ribbonShine = Instance.new("Frame")
ribbonShine.Position = UDim2.new(0, 8, 0.08, 0)
ribbonShine.Size = UDim2.new(1, -16, 0.38, 0)
ribbonShine.BackgroundColor3 = WHITE
ribbonShine.BackgroundTransparency = 0.75
ribbonShine.ZIndex = 5
ribbonShine.Parent = ribbon
corner(ribbonShine, UDim.new(1, 0))
local ribbonText = text(ribbon, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.9, 0.7),
	Text = "",
	ZIndex = 6,
	StrokeThickness = 2.5,
})

-- Pastille arrondie avec une icône à gauche et un texte (pièces possédées, record)
local function pill(parent: Instance, iconName: string, props: { [string]: any }): (Frame, TextLabel)
	local frame = Instance.new("Frame")
	frame.BackgroundColor3 = Color3.fromRGB(18, 12, 32)
	for k, v in props do
		(frame :: any)[k] = v
	end
	frame.Parent = parent
	corner(frame, UDim.new(1, 0))
	local icon = Icons.ui(iconName, {
		Position = UDim2.fromScale(0.02, 0.05),
		Size = UDim2.fromScale(0.9, 0.9),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		ZIndex = frame.ZIndex,
	})
	icon.Parent = frame
	local label = text(frame, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.93, 0.5),
		Size = UDim2.fromScale(0.68, 0.62),
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
		ZIndex = frame.ZIndex,
	})
	return frame, label
end

-- Pièces possédées : en haut à droite (sur les deux pages)
local wallet, walletLabel = pill(panel, "coins", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(0.97, 0.075),
	Size = UDim2.fromScale(0.2, 0.09),
	ZIndex = 3,
})
border(wallet, 2, GOLD, 0.2)
walletLabel.TextColor3 = GOLD

---------------------------------------------------------------------------
-- Page bilan : deux colonnes (partie à gauche, pièces à droite)
---------------------------------------------------------------------------

local summaryPage = Instance.new("Frame")
summaryPage.Size = UDim2.fromScale(1, 1)
summaryPage.BackgroundTransparency = 1
summaryPage.Parent = panel

local recordPill, recordLabel = pill(summaryPage, "trophy", {
	Position = UDim2.fromScale(0.03, 0.075),
	Size = UDim2.fromScale(0.3, 0.09),
	BackgroundColor3 = WHITE,
})
border(recordPill, 2, DARK)
gradient(recordPill, Color3.fromRGB(255, 235, 140), GOLD)
recordLabel.Text = "Nouveau record !"
recordLabel.TextColor3 = Color3.fromRGB(90, 45, 0)
local recordStroke = recordLabel:FindFirstChildOfClass("UIStroke")
if recordStroke then
	recordStroke:Destroy()
end
local recordScale = Instance.new("UIScale")
recordScale.Parent = recordPill

local statsFrame = Instance.new("Frame")
statsFrame.Position = UDim2.fromScale(0.03, 0.195)
statsFrame.Size = UDim2.fromScale(0.94, 0.5)
statsFrame.BackgroundTransparency = 1
statsFrame.Parent = summaryPage

local function column(x: number): Frame
	local col = Instance.new("Frame")
	col.Position = UDim2.fromScale(x, 0)
	col.Size = UDim2.fromScale(0.485, 1)
	col.BackgroundTransparency = 1
	col.Parent = statsFrame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0.04, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = col
	return col
end
local leftColumn = column(0)
local rightColumn = column(0.515)

type StatRow = { content: Frame }
local rows: { StatRow } = {}

-- Ligne de bilan : icône, nom, valeur (glisse à l'apparition).
-- `height` = part de la hauteur de la colonne ; highlight = grand cadre doré (gain total).
local function statRow(col: Frame, order: number, iconName: string, name: string, height: number, highlight: boolean?): TextLabel
	local rowFrame = Instance.new("Frame")
	rowFrame.LayoutOrder = order
	rowFrame.Size = UDim2.fromScale(1, height)
	rowFrame.BackgroundTransparency = 1
	rowFrame.Parent = col

	local content = Instance.new("Frame")
	content.Size = UDim2.fromScale(1, 1)
	content.BackgroundColor3 = WHITE
	content.Parent = rowFrame
	if highlight then
		corner(content, UDim.new(0.22, 0))
		gradient(content, Color3.fromRGB(255, 225, 110), GOLD_DARK)
		border(content, 2.5, DARK)
	else
		corner(content, UDim.new(1, 0))
		gradient(content, Color3.fromRGB(56, 43, 92), Color3.fromRGB(38, 28, 64))
		border(content, 1.5, Color3.fromRGB(105, 88, 155), 0.25)
	end
	local iconScale = if highlight then 0.62 else 0.86
	local icon = Icons.ui(iconName, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 6, 0.5, 0),
		Size = UDim2.fromScale(iconScale, iconScale),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
	})
	icon.Parent = content
	-- Zone de texte qui commence après l'icône (carrée, proportionnelle à la hauteur de la ligne)
	local textArea = Instance.new("Frame")
	textArea.BackgroundTransparency = 1
	textArea.Size = UDim2.fromScale(1, 1)
	textArea.Parent = content
	local padding = Instance.new("UIPadding")
	padding.PaddingRight = UDim.new(0.05, 0)
	padding.Parent = textArea
	local nameLabel = text(textArea, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, if highlight then 0.3 else 0.5),
		Size = UDim2.fromScale(if highlight then 1 else 0.64, if highlight then 0.28 else 0.46),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = if highlight then FONT else BODY_FONT,
		TextColor3 = if highlight then Color3.fromRGB(70, 35, 0) else Color3.fromRGB(225, 220, 245),
		Text = name,
		StrokeThickness = if highlight then 0 else 1,
	})
	-- Même taille de texte pour tous les noms (proportionnelle à la ligne, pas au texte)
	nameLabel.TextScaled = false
	nameLabel.TextWrapped = false
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	local value = text(textArea, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, if highlight then 0.66 else 0.5),
		Size = UDim2.fromScale(if highlight then 1 else 0.36, if highlight then 0.46 else 0.58),
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
		StrokeThickness = if highlight then 3 else 2,
	})
	maxText(value, if highlight then 56 else 30)
	local function placeText()
		local h = content.AbsoluteSize.Y
		padding.PaddingLeft = UDim.new(0, 14 + h * iconScale)
		nameLabel.TextSize = math.clamp(math.floor(h * (if highlight then 0.18 else 0.25)), 12, 22)
	end
	content:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeText)
	placeText()
	table.insert(rows, { content = content })
	return value
end

local ROW = 0.22 -- 4 lignes par colonne, espacées de 0.04
local waveValue = statRow(leftColumn, 1, "trophy", "Vague atteinte", ROW)
local killsValue = statRow(leftColumn, 2, "skull", "Ennemis vaincus", ROW)
local levelValue = statRow(leftColumn, 3, "levelUp", "Niveau atteint", ROW)
local clearedValue = statRow(leftColumn, 4, "chest", "Vagues terminées", ROW)
local pickedValue = statRow(rightColumn, 1, "coins", "Pièces ramassées", ROW)
local bonusValue = statRow(rightColumn, 2, "gift", "Bonus de fin", ROW)
local totalValue = statRow(rightColumn, 3, "coins", "Gain total", ROW * 2 + 0.04, true)

-- Récompenses de la partie (défis, quêtes, maîtrise, danger débloqué…) : bande de pastilles
-- qui défile horizontalement (RunSummary.rewards, calculé par Meta.luau)
local rewardsStrip = Instance.new("ScrollingFrame")
rewardsStrip.Name = "Rewards"
rewardsStrip.Position = UDim2.fromScale(0.03, 0.715)
rewardsStrip.Size = UDim2.fromScale(0.94, 0.09)
rewardsStrip.BackgroundTransparency = 1
rewardsStrip.BorderSizePixel = 0
rewardsStrip.ScrollBarThickness = 3
rewardsStrip.ScrollBarImageColor3 = GOLD
rewardsStrip.ScrollingDirection = Enum.ScrollingDirection.X
rewardsStrip.AutomaticCanvasSize = Enum.AutomaticSize.X
rewardsStrip.CanvasSize = UDim2.new()
rewardsStrip.Parent = summaryPage
local rewardsLayout = Instance.new("UIListLayout")
rewardsLayout.FillDirection = Enum.FillDirection.Horizontal
rewardsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
rewardsLayout.Padding = UDim.new(0, 8)
rewardsLayout.SortOrder = Enum.SortOrder.LayoutOrder
rewardsLayout.Parent = rewardsStrip

local function rewardChip(order: number, caption: string, coins: number, highlight: boolean?)
	local chip = Instance.new("Frame")
	chip.LayoutOrder = order
	chip.AutomaticSize = Enum.AutomaticSize.X
	chip.Size = UDim2.new(0, 0, 0.82, 0)
	chip.BackgroundColor3 = WHITE
	chip.Parent = rewardsStrip
	corner(chip, UDim.new(1, 0))
	if highlight then
		gradient(chip, Color3.fromRGB(255, 225, 110), GOLD_DARK)
	else
		gradient(chip, Color3.fromRGB(70, 55, 115), Color3.fromRGB(40, 30, 70))
	end
	border(chip, 1.5, DARK)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = chip
	local label = text(chip, {
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 0.66),
		Position = UDim2.fromScale(0, 0.17),
		TextScaled = false,
		TextSize = 15,
		Text = if coins > 0 then string.format("%s  +%d", caption, coins) else caption,
		TextColor3 = if highlight then Color3.fromRGB(70, 35, 0) else WHITE,
		StrokeThickness = if highlight then 0 else 1.5,
	})
	label.TextXAlignment = Enum.TextXAlignment.Left
end

local shopButton = button3d(summaryPage, "Boutique", STYLE_GOLD, "shop", {
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0.03, 0.965),
	Size = UDim2.fromScale(0.3, 0.15),
})
local progressButton = button3d(summaryPage, "Défis", STYLE_PURPLE, "trophy", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.fromScale(0.5, 0.965),
	Size = UDim2.fromScale(0.3, 0.15),
})
local replayButton = button3d(summaryPage, "Rejouer", STYLE_GREEN, nil, {
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.fromScale(0.97, 0.965),
	Size = UDim2.fromScale(0.3, 0.15),
})
progressButton.onClick(function()
	HubPanels.open("quests")
end)

---------------------------------------------------------------------------
-- Page boutique
---------------------------------------------------------------------------

local shopPage = Instance.new("Frame")
shopPage.Size = UDim2.fromScale(1, 1)
shopPage.BackgroundTransparency = 1
shopPage.Visible = false
shopPage.Parent = panel

text(shopPage, {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.fromScale(0.03, 0.12),
	Size = UDim2.fromScale(0.6, 0.055),
	TextXAlignment = Enum.TextXAlignment.Left,
	Font = BODY_FONT,
	TextColor3 = SOFT_TEXT,
	Text = "Bonus permanents, actifs dès la prochaine partie",
	StrokeThickness = 1,
})

local scroll = Instance.new("ScrollingFrame")
scroll.Position = UDim2.fromScale(0.02, 0.19)
scroll.Size = UDim2.fromScale(0.96, 0.6)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 5
scroll.ScrollBarImageColor3 = GOLD
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.new()
scroll.ScrollingDirection = Enum.ScrollingDirection.Y
scroll.Parent = shopPage
local scrollPadding = Instance.new("UIPadding")
scrollPadding.PaddingTop = UDim.new(0, 4)
scrollPadding.PaddingRight = UDim.new(0, 8)
scrollPadding.PaddingLeft = UDim.new(0, 2)
scrollPadding.PaddingBottom = UDim.new(0, 8)
scrollPadding.Parent = scroll
local grid = Instance.new("UIGridLayout")
grid.CellPadding = UDim2.fromOffset(10, 10)
grid.CellSize = UDim2.new(1 / 3, -7, 0, 160)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = scroll

local backButton = button3d(shopPage, "Retour", STYLE_PURPLE, nil, {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.fromScale(0.5, 0.965),
	Size = UDim2.fromScale(0.4, 0.15),
})

type PerkCard = { buy: Button3D, pips: { Frame }, perk: any, scale: UIScale }
local perkCards: { PerkCard } = {}

for order, perk in Config.Shop do
	local card = Instance.new("Frame")
	card.LayoutOrder = order
	card.BackgroundColor3 = WHITE
	card.Parent = scroll
	corner(card, UDim.new(0, 14))
	border(card, 2, Color3.fromRGB(110, 92, 160), 0.2)
	gradient(card, Color3.fromRGB(62, 48, 102), Color3.fromRGB(34, 25, 58))
	local scale = Instance.new("UIScale")
	scale.Parent = card

	-- Médaillon de l'icône
	local medal = Instance.new("Frame")
	medal.Position = UDim2.fromOffset(10, 10)
	medal.Size = UDim2.fromOffset(54, 54)
	medal.BackgroundColor3 = Color3.fromRGB(18, 12, 32)
	medal.Parent = card
	corner(medal, UDim.new(1, 0))
	border(medal, 2.5, GOLD)
	local icon = Icons.forUpgrade(perk, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
	})
	icon.Parent = medal

	local title = text(card, {
		Position = UDim2.new(0, 72, 0, 12),
		Size = UDim2.new(1, -80, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = perk.Title,
	})
	maxText(title, 20)
	local desc = text(card, {
		Position = UDim2.new(0, 72, 0, 36),
		Size = UDim2.new(1, -80, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = BODY_FONT,
		TextScaled = false,
		TextSize = 12,
		TextWrapped = true,
		TextColor3 = SOFT_TEXT,
		Text = perk.Description,
		StrokeThickness = 0,
	})
	desc.AutomaticSize = Enum.AutomaticSize.None

	-- Rangs : petites barres dorées
	local pipsFrame = Instance.new("Frame")
	pipsFrame.Position = UDim2.new(0, 12, 0, 76)
	pipsFrame.Size = UDim2.new(1, -24, 0, 10)
	pipsFrame.BackgroundTransparency = 1
	pipsFrame.Parent = card
	local pipLayout = Instance.new("UIListLayout")
	pipLayout.FillDirection = Enum.FillDirection.Horizontal
	pipLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	pipLayout.Padding = UDim.new(0, 4)
	pipLayout.Parent = pipsFrame
	local pips = {}
	local pipWidth = math.min(28, math.floor(110 / perk.Max))
	for _ = 1, perk.Max do
		local pip = Instance.new("Frame")
		pip.Size = UDim2.fromOffset(pipWidth, 10)
		pip.BackgroundColor3 = Color3.fromRGB(16, 11, 28)
		pip.Parent = pipsFrame
		corner(pip, UDim.new(1, 0))
		border(pip, 1.5, DARK)
		table.insert(pips, pip)
	end

	local buy = button3d(card, "", STYLE_GREEN, "coins", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(1, -20, 0, 50),
	})
	buy.onClick(function()
		buyRemote:FireServer(perk.Id)
		scale.Scale = 0.93
		TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end)
	table.insert(perkCards, { buy = buy, pips = pips, perk = perk, scale = scale })
end

local shownRanks: { [string]: number } = {}

local function refreshShop()
	local coins = player:GetAttribute("Coins") or 0
	walletLabel.Text = tostring(coins)
	for _, card in perkCards do
		local perk = card.perk
		local rank = player:GetAttribute("Perk_" .. perk.Id) or 0
		for i, pip in card.pips do
			pip.BackgroundColor3 = if i <= rank then GOLD else Color3.fromRGB(16, 11, 28)
		end
		if shownRanks[perk.Id] and rank > shownRanks[perk.Id] then
			-- Achat réussi : la carte rebondit
			card.scale.Scale = 1.12
			TweenService:Create(card.scale, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		end
		shownRanks[perk.Id] = rank
		local lockedBy = perk.Unlock and not (HubPanels.meta().challenges or {})[perk.Unlock]
		if lockedBy then
			-- Bonus verrouillé : le nom du défi qui le débloque
			local challengeTitle = perk.Unlock
			for _, challenge in Config.Challenges do
				if challenge.Id == perk.Unlock then
					challengeTitle = challenge.Title
				end
			end
			card.buy.label.Text = "Défi : " .. challengeTitle
			card.buy.setStyle(STYLE_GREY)
		elseif rank >= perk.Max then
			card.buy.label.Text = "MAX"
			card.buy.setStyle(STYLE_GREY)
		else
			local cost = Config.shopCost(perk, rank)
			card.buy.label.Text = tostring(cost)
			card.buy.setStyle(if coins >= cost then STYLE_GREEN else STYLE_RED)
		end
	end
end
player:GetAttributeChangedSignal("Coins"):Connect(refreshShop)
player:GetAttributeChangedSignal("MetaData"):Connect(refreshShop)
for _, perk in Config.Shop do
	player:GetAttributeChangedSignal("Perk_" .. perk.Id):Connect(refreshShop)
end
refreshShop()

---------------------------------------------------------------------------
-- Pages et animations
---------------------------------------------------------------------------

local victory = false

local function setRibbon(label: string, top: Color3, bottom: Color3)
	ribbonText.Text = label
	ribbonGradient.Color = ColorSequence.new(top, bottom)
end

local function showPage(shop: boolean)
	summaryPage.Visible = not shop
	shopPage.Visible = shop
	if shop then
		setRibbon("BOUTIQUE", Color3.fromRGB(170, 140, 240), Color3.fromRGB(90, 60, 170))
	elseif workspace:GetAttribute("RunMode") == "endless" then
		setRibbon("FIN DE LA COURSE", Color3.fromRGB(170, 140, 240), Color3.fromRGB(90, 60, 170))
	elseif victory then
		setRibbon("VICTOIRE !", GOLD, GOLD_DARK)
	else
		setRibbon("TU ES TOMBÉ", Color3.fromRGB(240, 100, 90), Color3.fromRGB(150, 30, 45))
	end
end
shopButton.onClick(function()
	showPage(true)
end)
backButton.onClick(function()
	showPage(false)
end)

local restarting = false
replayButton.onClick(function()
	if restarting then
		return
	end
	restarting = true
	replayButton.label.Text = "..."
	restartRemote:FireServer()
end)

-- Nombre qui défile jusqu'à sa valeur
local function countUp(label: TextLabel, target: number, delay: number, format: (number) -> string)
	label.Text = format(0)
	task.delay(delay, function()
		local start = os.clock()
		local duration = 0.6
		while gui.Enabled do
			local a = math.min((os.clock() - start) / duration, 1)
			label.Text = format(math.floor(target * (1 - (1 - a) ^ 3) + 0.5))
			if a >= 1 then
				break
			end
			task.wait()
		end
	end)
end

local function plus(n: number): string
	return "+" .. n
end

-- « 7/10 » (« 12 » en Sans fin, au-delà des vagues prévues)
local function waveText(n: number): string
	local count = Config.Run.WaveCount
	return if n <= count then string.format("%d/%d", n, count) else tostring(n)
end

local function refreshSummary(animate: boolean)
	local summary: any = {}
	local raw = player:GetAttribute("RunSummary")
	if type(raw) == "string" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(decoded) == "table" then
			summary = decoded
		end
	end
	local values = {
		{ waveValue, summary.wave or workspace:GetAttribute("RunWave") or 1, waveText },
		{ killsValue, summary.kills or workspace:GetAttribute("RunKills") or 0, tostring },
		{ levelValue, summary.level or player:GetAttribute("Level") or 1, tostring },
		{ pickedValue, summary.picked or 0, plus },
		{ bonusValue, summary.bonus or 0, plus },
		{ totalValue, summary.total or 0, plus },
		{ clearedValue, summary.cleared or 0, tostring },
	}
	for i, entry in values do
		if animate then
			countUp(entry[1], entry[2], 0.25 + 0.09 * i, entry[3])
		else
			entry[1].Text = entry[3](entry[2])
		end
	end
	recordPill.Visible = summary.record == true

	-- Récompenses : mode et danger d'abord, puis défis, quêtes, maîtrise…
	for _, child in rewardsStrip:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local order = 0
	local mode = summary.mode or workspace:GetAttribute("RunMode") or "normal"
	local difficulty = summary.difficulty or workspace:GetAttribute("RunDifficulty") or 1
	local modeName = if mode == "daily" then "Défi du jour" elseif mode == "endless" then "Sans fin" else "Normal"
	order += 1
	rewardChip(order, string.format("%s · danger %d", modeName, difficulty), 0)
	for _, reward in summary.rewards or {} do
		order += 1
		rewardChip(order, tostring(reward.t), tonumber(reward.c) or 0, (tonumber(reward.c) or 0) > 0)
	end
	local mastery = summary.mastery
	if type(mastery) == "table" and (mastery.gain or 0) > 0 then
		order += 1
		rewardChip(order, string.format("Maîtrise +%d XP", mastery.gain), 0)
	end
	rewardsStrip.CanvasPosition = Vector2.zero
end

local function playIntro()
	overlay.BackgroundTransparency = 1
	TweenService:Create(overlay, TweenInfo.new(0.5), { BackgroundTransparency = 0.25 }):Play()
	panelScale.Scale = 0.6
	TweenService:Create(panelScale, TweenInfo.new(0.45, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	-- Les lignes glissent depuis la droite l'une après l'autre
	for i, row in rows do
		row.content.Position = UDim2.fromScale(0.3, 0)
		task.delay(0.2 + 0.07 * i, function()
			TweenService:Create(row.content, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Position = UDim2.fromScale(0, 0) }):Play()
		end)
	end
	if recordPill.Visible then
		recordScale.Scale = 0
		task.delay(1.1, function()
			TweenService:Create(recordScale, TweenInfo.new(0.5, Enum.EasingStyle.Elastic), { Scale = 1 }):Play()
		end)
	end
end

local function refresh()
	local state = workspace:GetAttribute("RunState")
	local over = state == "victory" or state == "defeat"
	if over and not gui.Enabled then
		victory = state == "victory"
		restarting = false
		replayButton.label.Text = "Rejouer"
		rays.ImageColor3 = if victory then GOLD else Color3.fromRGB(200, 60, 60)
		gui.Enabled = true
		showPage(false)
		refreshSummary(true)
		refreshShop()
		playIntro()
		Trace.mark("écran de fin : " .. tostring(state))
	elseif not over then
		gui.Enabled = false
	end
end

workspace:GetAttributeChangedSignal("RunState"):Connect(refresh)
player:GetAttributeChangedSignal("RunSummary"):Connect(function()
	if gui.Enabled then
		refreshSummary(false)
	end
end)
refresh()

Trace.done("Init Écran de fin", initStart)
