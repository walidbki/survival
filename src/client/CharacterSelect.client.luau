-- Écran de choix du personnage, au début de chaque partie.
-- Affiché tant que l'attribut CharacterPick du Player est vrai (posé par Progression.luau,
-- le jeu est en pause pendant ce temps). Un bouton « Jouer » par personnage envoie
-- Remotes.ChooseCharacter ; le serveur valide et vide CharacterPick, ce qui ferme l'écran.
-- Le dernier personnage joué (attribut LastCharacter, gardé dans le profil) est mis en avant.
-- Personnages avec Ready = false : carte grisée « Bientôt ».

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)

local player = Players.LocalPlayer
local chooseRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ChooseCharacter") :: RemoteEvent

local FONT = Enum.Font.FredokaOne
local BODY_FONT = Enum.Font.GothamMedium
local GOLD = Color3.fromRGB(255, 205, 70)
local SOFT_TEXT = Color3.fromRGB(205, 198, 228)
local assets = Config.Assets

local gui = Instance.new("ScreenGui")
gui.Name = "CharacterSelect"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 11 -- au-dessus des cartes et du coffre, sous l'écran de fin (12)
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function gradient(parent: Instance, top: Color3, bottom: Color3)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(top, bottom)
	g.Rotation = 90
	g.Parent = parent
	return g
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.TextScaled = true
	l.Font = FONT
	l.TextColor3 = Color3.new(1, 1, 1)
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local function maxText(parent: Instance, size: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = size
	c.Parent = parent
end

local overlay = Instance.new("Frame")
overlay.Name = "Overlay"
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.fromRGB(5, 3, 12)
overlay.BackgroundTransparency = 0.08 -- le HUD derrière ne doit pas gêner le titre
overlay.BorderSizePixel = 0
overlay.Active = true -- bloque les clics vers le jeu
overlay.Parent = gui

local title = label(overlay, {
	Name = "Title",
	Text = "CHOISIS TON HÉROS",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.06),
	Size = UDim2.fromScale(0.8, 0.09),
	TextColor3 = GOLD,
})
maxText(title, 48)
local titleStroke = Instance.new("UIStroke")
titleStroke.Thickness = 2.5
titleStroke.Color = Color3.fromRGB(90, 45, 0)
titleStroke.Parent = title

local row = Instance.new("Frame")
row.Name = "Cards"
row.AnchorPoint = Vector2.new(0.5, 0)
row.Position = UDim2.fromScale(0.5, 0.18)
row.Size = UDim2.fromScale(0.94, 0.78)
row.BackgroundTransparency = 1
row.Parent = overlay
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Top
layout.Padding = UDim.new(0.02, 0)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = row

type Card = { frame: Frame, stroke: UIStroke, scale: UIScale, character: any }
local cards: { Card } = {}
local sent = false

local function portrait(parent: Instance, character)
	local holder = Instance.new("Frame")
	holder.Name = "Portrait"
	holder.Position = UDim2.fromScale(0.05, 0.04)
	holder.Size = UDim2.fromScale(0.9, 0.5)
	holder.BackgroundColor3 = Color3.fromRGB(18, 12, 32)
	holder.ClipsDescendants = true
	holder.Parent = parent
	corner(holder, UDim.new(0.08, 0))
	gradient(holder, character.Color:Lerp(Color3.new(0, 0, 0), 0.35), Color3.fromRGB(18, 12, 32))

	local cell = assets.PortraitCells[character.Id]
	if assets.Portraits ~= "" and cell then
		local image = Instance.new("ImageLabel")
		image.BackgroundTransparency = 1
		image.Size = UDim2.fromScale(1, 1)
		image.Image = assets.Portraits
		image.ImageRectOffset = Vector2.new(cell * assets.PortraitCellSize, 0)
		image.ImageRectSize = Vector2.new(assets.PortraitCellSize, assets.PortraitCellSize)
		image.ScaleType = Enum.ScaleType.Fit
		image.Parent = holder
		return holder
	end
	-- Portrait pas encore envoyé : pastille de couleur avec l'initiale
	local disc = Instance.new("Frame")
	disc.AnchorPoint = Vector2.new(0.5, 0.5)
	disc.Position = UDim2.fromScale(0.5, 0.5)
	disc.Size = UDim2.fromScale(0.6, 0.6)
	disc.SizeConstraint = Enum.SizeConstraint.RelativeYY
	disc.BackgroundColor3 = character.Color
	disc.Parent = holder
	corner(disc, UDim.new(1, 0))
	label(disc, {
		Text = string.sub(character.Title, 1, 1),
		Size = UDim2.fromScale(1, 1),
		TextColor3 = Color3.fromRGB(30, 15, 10),
	})
	return holder
end

local function choose(card: Card)
	if sent or not card.character.Ready then
		return
	end
	sent = true
	Trace.mark("personnage choisi : " .. card.character.Id)
	chooseRemote:FireServer(card.character.Id)
	TweenService:Create(card.scale, TweenInfo.new(0.12, Enum.EasingStyle.Back), { Scale = 1.06 }):Play()
	-- Si le serveur refuse (ne devrait pas arriver), on peut réessayer
	task.delay(2, function()
		sent = false
	end)
end

for index, character in Config.Characters do
	local ready = character.Ready

	local frame = Instance.new("Frame")
	frame.Name = character.Id
	frame.LayoutOrder = index
	frame.Size = UDim2.fromScale(0.3, 1)
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.Parent = row
	corner(frame, UDim.new(0.06, 0))
	gradient(frame, Color3.fromRGB(62, 48, 102), Color3.fromRGB(30, 22, 52))
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 0.62
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(110, 92, 160)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	local scale = Instance.new("UIScale")
	scale.Parent = frame

	portrait(frame, character)

	maxText(label(frame, {
		Name = "Name",
		Text = character.Title,
		Position = UDim2.fromScale(0.05, 0.56),
		Size = UDim2.fromScale(0.9, 0.08),
	}), 30)
	maxText(label(frame, {
		Name = "Tagline",
		Text = character.Tagline,
		Position = UDim2.fromScale(0.05, 0.645),
		Size = UDim2.fromScale(0.9, 0.05),
		TextColor3 = character.Color:Lerp(Color3.new(1, 1, 1), 0.3),
	}), 20)
	maxText(label(frame, {
		Name = "Description",
		Text = character.Description,
		Font = BODY_FONT,
		Position = UDim2.fromScale(0.07, 0.71),
		Size = UDim2.fromScale(0.86, 0.13),
		TextColor3 = SOFT_TEXT,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	}), 15)

	local button = Instance.new("TextButton")
	button.Name = "Play"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.fromScale(0.5, 0.965)
	button.Size = UDim2.fromScale(0.8, 0.1)
	button.AutoButtonColor = ready
	button.Text = ""
	button.BackgroundColor3 = Color3.new(1, 1, 1)
	button.Parent = frame
	corner(button, UDim.new(0.3, 0))
	-- Texte dans un enfant : le dégradé du bouton teinterait aussi son propre texte
	local buttonText = label(button, {
		Text = if ready then "JOUER" else "BIENTÔT",
		Size = UDim2.fromScale(1, 0.7),
		Position = UDim2.fromScale(0, 0.15),
		TextColor3 = if ready then Color3.new(1, 1, 1) else Color3.fromRGB(170, 165, 190),
	})
	maxText(buttonText, 26)
	if ready then
		local textStroke = Instance.new("UIStroke")
		textStroke.Thickness = 1.5
		textStroke.Color = Color3.fromRGB(20, 90, 40)
		textStroke.Parent = buttonText
	end
	if ready then
		gradient(button, Color3.fromRGB(120, 230, 110), Color3.fromRGB(45, 160, 70))
	else
		gradient(button, Color3.fromRGB(110, 105, 130), Color3.fromRGB(75, 70, 95))
	end

	if not ready then
		-- Carte grisée
		local veil = Instance.new("Frame")
		veil.Name = "Locked"
		veil.Size = UDim2.fromScale(1, 1)
		veil.BackgroundColor3 = Color3.fromRGB(10, 8, 18)
		veil.BackgroundTransparency = 0.45
		veil.ZIndex = 2
		veil.Parent = frame
		corner(veil, UDim.new(0.06, 0))
	end

	local card: Card = { frame = frame, stroke = stroke, scale = scale, character = character }
	table.insert(cards, card)
	button.Activated:Connect(function()
		choose(card)
	end)
end

-- Le dernier personnage joué est entouré d'or
local function highlight()
	local last = player:GetAttribute("LastCharacter") or Config.DefaultCharacter
	for _, card in cards do
		local selected = card.character.Id == last
		card.stroke.Color = if selected then GOLD else Color3.fromRGB(110, 92, 160)
		card.stroke.Thickness = if selected then 3.5 else 2
	end
end

local function refresh()
	local open = player:GetAttribute("CharacterPick") == true
	if open and not gui.Enabled then
		sent = false
		for _, card in cards do
			card.scale.Scale = 1
		end
		highlight()
	end
	gui.Enabled = open
end

player:GetAttributeChangedSignal("CharacterPick"):Connect(refresh)
player:GetAttributeChangedSignal("LastCharacter"):Connect(highlight)
refresh()
