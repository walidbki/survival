-- Interface de progression : barre d'XP, niveau, et cartes de bonus au passage de niveau.
-- Lit les attributs du Player publiés par le serveur (Progression.luau).
-- Le choix d'une carte est envoyé au serveur, qui le valide ; les cartes se
-- ferment quand le serveur a vidé l'attribut UpgradeChoices.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local chooseRemote = remotes:WaitForChild("ChooseUpgrade") :: RemoteEvent

local upgradesById = {}
for _, upgrade in Config.Upgrades do
	upgradesById[upgrade.Id] = upgrade
end

local FONT = Enum.Font.FredokaOne
local assets = Config.Assets

local gui = Instance.new("ScreenGui")
gui.Name = "ProgressionUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 6 -- au-dessus de l'interface de partie (RunUI), sous le coffre et l'écran de fin
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, thickness: number, color: Color3)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

---------------------------------------------------------------------------
-- Barre d'XP (en haut de l'écran)
-- Cadre doré peint étiré en 9-slice (Config.Assets.XpFrame), jauge d'énergie qui défile
-- (XpFill, répétée), médaillon du niveau (LevelBadge). Les mesures en pixels de l'image
-- du cadre (1200x98) viennent de tools/prepare_xp_bar.py.
---------------------------------------------------------------------------

local XP_FRAME_W, XP_FRAME_H = 1200, 98
local XP_TRACK = { left = 82, right = 1116, top = 30, bottom = 67 } -- rainure intérieure
local XP_CAP = 120 -- largeur des extrémités (gemmes), le reste est étiré
-- Roblox a réduit l'image envoyée à 1016x83 : les découpes se font dans ces pixels
local XP_STORED = 1016 / XP_FRAME_W
local XP_FILL_ASPECT = 512 / 341 -- largeur / hauteur d'une répétition de l'énergie
local BAR_HEIGHT = 40
local BADGE_SIZE = 70
local CYAN = Color3.fromRGB(200, 245, 255)

local bar = Instance.new("Frame")
bar.Name = "XpBar"
bar.AnchorPoint = Vector2.new(0.5, 0)
bar.Position = UDim2.new(0.5, 0, 0, 58) -- sous la barre de boutons Roblox
bar.Size = UDim2.new(0.6, 0, 0, BAR_HEIGHT)
bar.BackgroundTransparency = 1
bar.Parent = gui
local barLimit = Instance.new("UISizeConstraint")
barLimit.MaxSize = Vector2.new(720, math.huge)
barLimit.Parent = bar

-- Rainure : CanvasGroup aux coins arrondis qui découpe la jauge, posé PAR-DESSUS
-- le cadre (la rainure peinte est opaque)
local track = Instance.new("CanvasGroup")
track.Name = "Track"
track.ZIndex = 3
track.BackgroundColor3 = Color3.fromRGB(10, 16, 34)
track.BorderSizePixel = 0
track.Parent = bar
local trackCorner = Instance.new("UICorner")
trackCorner.CornerRadius = UDim.new(1, 0)
trackCorner.Parent = track

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.Size = UDim2.fromScale(0, 1)
fill.BackgroundTransparency = 1
fill.ClipsDescendants = true
fill.Parent = track

local energy = Instance.new("ImageLabel")
energy.Name = "Energy"
energy.BackgroundTransparency = 1
energy.Image = assets.XpFill
energy.ScaleType = Enum.ScaleType.Tile
energy.Parent = fill

-- Éclat blanc sur toute la jauge (gain d'XP, passage de niveau)
local flashOverlay = Instance.new("Frame")
flashOverlay.Size = UDim2.fromScale(1, 1)
flashOverlay.BackgroundColor3 = Color3.new(1, 1, 1)
flashOverlay.BackgroundTransparency = 1
flashOverlay.BorderSizePixel = 0
flashOverlay.ZIndex = 2
flashOverlay.Parent = fill

-- Cadre en 3 morceaux de la même image (le mode Slice de Roblox coupe le bas à petite taille)
local function framePiece(name: string, x0: number, x1: number): ImageLabel
	local piece = Instance.new("ImageLabel")
	piece.Name = name
	piece.BackgroundTransparency = 1
	piece.Image = assets.XpFrame
	piece.ImageRectOffset = Vector2.new(x0 * XP_STORED, 0)
	piece.ImageRectSize = Vector2.new((x1 - x0) * XP_STORED, XP_FRAME_H * XP_STORED)
	piece.ScaleType = Enum.ScaleType.Stretch
	piece.ZIndex = 2
	piece.Parent = bar
	return piece
end
local frameLeft = framePiece("FrameLeft", 0, XP_CAP)
local frameMid = framePiece("FrameMid", XP_CAP, XP_FRAME_W - XP_CAP)
local frameRight = framePiece("FrameRight", XP_FRAME_W - XP_CAP, XP_FRAME_W)
frameRight.AnchorPoint = Vector2.new(1, 0)
frameRight.Position = UDim2.fromScale(1, 0)

-- Tête de la jauge : dans la rainure, une traînée lumineuse qui s'éclaircit jusqu'à un front
-- blanc ; par-dessus, une étincelle (losange + deux rayons fins) qui pulse.
local trailGlow = Instance.new("Frame")
trailGlow.Name = "TipTrail"
trailGlow.AnchorPoint = Vector2.new(1, 0)
trailGlow.Position = UDim2.fromScale(1, 0)
trailGlow.Size = UDim2.fromScale(0, 1)
trailGlow.BorderSizePixel = 0
trailGlow.BackgroundColor3 = Color3.fromRGB(190, 250, 255)
trailGlow.ZIndex = 3
trailGlow.Parent = fill
local trailGradient = Instance.new("UIGradient")
trailGradient.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.75, 0.6),
	NumberSequenceKeypoint.new(1, 0.15),
})
trailGradient.Parent = trailGlow
local front = Instance.new("Frame")
front.Name = "TipFront"
front.AnchorPoint = Vector2.new(1, 0)
front.Position = UDim2.fromScale(1, 0)
front.Size = UDim2.new(0, 3, 1, 0)
front.BorderSizePixel = 0
front.BackgroundColor3 = Color3.new(1, 1, 1)
front.ZIndex = 4
front.Parent = fill

local tip = Instance.new("Frame")
tip.Name = "Tip"
tip.BackgroundTransparency = 1
tip.AnchorPoint = Vector2.new(0.5, 0.5)
tip.ZIndex = 4
tip.Parent = bar
local tipScale = Instance.new("UIScale")
tipScale.Parent = tip
local function ray(width: UDim2, rotation: number)
	local r = Instance.new("Frame")
	r.AnchorPoint = Vector2.new(0.5, 0.5)
	r.Position = UDim2.fromScale(0.5, 0.5)
	r.Size = width
	r.Rotation = rotation
	r.BorderSizePixel = 0
	r.BackgroundColor3 = Color3.fromRGB(220, 252, 255)
	r.ZIndex = 4
	r.Parent = tip
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Parent = r
	return r
end
ray(UDim2.new(1, 0, 0, 2), 0) -- rayon horizontal
ray(UDim2.new(0.62, 0, 0, 2), 90) -- rayon vertical
local diamond = Instance.new("Frame")
diamond.AnchorPoint = Vector2.new(0.5, 0.5)
diamond.Position = UDim2.fromScale(0.5, 0.5)
diamond.Size = UDim2.fromScale(0.2, 0.2)
diamond.SizeConstraint = Enum.SizeConstraint.RelativeXX
diamond.Rotation = 45
diamond.BorderSizePixel = 0
diamond.BackgroundColor3 = Color3.new(1, 1, 1)
diamond.ZIndex = 5
diamond.Parent = tip
local diamondStroke = Instance.new("UIStroke")
diamondStroke.Thickness = 2
diamondStroke.Color = CYAN
diamondStroke.Parent = diamond

local xpText = Instance.new("TextLabel")
xpText.BackgroundTransparency = 1
xpText.Size = UDim2.fromScale(1, 1)
xpText.Font = FONT
xpText.TextSize = 16
xpText.TextColor3 = Color3.new(1, 1, 1)
xpText.ZIndex = 5
xpText.Parent = bar
local xpStroke = Instance.new("UIStroke")
xpStroke.Thickness = 2
xpStroke.Color = Color3.fromRGB(5, 15, 40)
xpStroke.Parent = xpText

-- Médaillon du niveau, à cheval sur l'extrémité gauche du cadre
local levelBadge = Instance.new("ImageLabel")
levelBadge.Name = "Level"
levelBadge.BackgroundTransparency = 1
levelBadge.Image = assets.LevelBadge
levelBadge.AnchorPoint = Vector2.new(0.5, 0.5)
levelBadge.Position = UDim2.new(0, 4, 0.5, 0)
levelBadge.Size = UDim2.fromOffset(BADGE_SIZE, BADGE_SIZE)
levelBadge.ZIndex = 6
levelBadge.Parent = bar
local badgeScale = Instance.new("UIScale")
badgeScale.Parent = levelBadge
local levelText = Instance.new("TextLabel")
levelText.BackgroundTransparency = 1
levelText.AnchorPoint = Vector2.new(0.5, 0.5)
levelText.Position = UDim2.fromScale(0.5, 0.5)
levelText.Size = UDim2.fromScale(0.5, 0.42)
levelText.Font = FONT
levelText.TextScaled = true
levelText.TextColor3 = Color3.fromRGB(255, 225, 120)
levelText.ZIndex = 7
levelText.Parent = levelBadge
local levelStroke = Instance.new("UIStroke")
levelStroke.Thickness = 2
levelStroke.Color = Color3.fromRGB(40, 20, 0)
levelStroke.Parent = levelText

-- Place la rainure et règle le 9-slice d'après la hauteur réelle de la barre
local trackWidth, trackHeight = 0, 0
local function layoutBar()
	local size = bar.AbsoluteSize
	if size.Y <= 0 then
		return
	end
	local k = size.Y / XP_FRAME_H -- les extrémités du cadre gardent leurs proportions
	local cap = XP_CAP * k
	frameLeft.Size = UDim2.new(0, cap, 1, 0)
	frameRight.Size = UDim2.new(0, cap, 1, 0)
	frameMid.Position = UDim2.fromOffset(cap, 0)
	frameMid.Size = UDim2.new(1, -2 * cap, 1, 0)
	local left = XP_TRACK.left * k
	local right = (XP_FRAME_W - XP_TRACK.right) * k
	local top = XP_TRACK.top * k
	local bottom = (XP_FRAME_H - XP_TRACK.bottom) * k
	track.Position = UDim2.fromOffset(left, top)
	track.Size = UDim2.new(1, -(left + right), 1, -(top + bottom))
	trackWidth = size.X - left - right
	trackHeight = size.Y - top - bottom
	local tileW = trackHeight * XP_FILL_ASPECT
	energy.TileSize = UDim2.fromOffset(tileW, trackHeight)
	energy.Size = UDim2.fromOffset(trackWidth + tileW * 2, trackHeight)
	tip.Size = UDim2.fromOffset(trackHeight * 3, trackHeight * 3)
	trailGlow.Size = UDim2.new(0, trackHeight * 4, 1, 0)
end
bar:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutBar)
layoutBar()

-- Défilement de l'énergie et position de la lueur
Trace.connect(RunService.RenderStepped, "Progression RenderStepped", function()
	local tileW = trackHeight * XP_FILL_ASPECT
	if tileW > 0 then
		energy.Position = UDim2.fromOffset(-((os.clock() * 40) % tileW), 0)
	end
	local ratio = fill.Size.X.Scale
	tip.Visible = ratio > 0.01
	tip.Position = UDim2.new(0, track.Position.X.Offset + trackWidth * ratio, 0.5, 0)
	tipScale.Scale = 0.9 + 0.12 * math.sin(os.clock() * 5)
	diamond.Rotation = 45 + 8 * math.sin(os.clock() * 2.3)
end)

local function flash(strength: number)
	flashOverlay.BackgroundTransparency = 1 - strength
	TweenService:Create(flashOverlay, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
end

local shownLevel = player:GetAttribute("Level") or 1
local shownXp = player:GetAttribute("Xp") or 0
local fillTween: Tween? = nil

local function setFill(ratio: number, time: number, style: Enum.EasingStyle?): Tween
	if fillTween then
		fillTween:Cancel()
	end
	local tween = TweenService:Create(fill, TweenInfo.new(time, style or Enum.EasingStyle.Quad), { Size = UDim2.fromScale(ratio, 1) })
	tween:Play()
	fillTween = tween
	return tween
end

local function refreshXp()
	local level = player:GetAttribute("Level") or 1
	local xp = player:GetAttribute("Xp") or 0
	local toNext = player:GetAttribute("XpToNext") or 1
	local ratio = math.clamp(xp / toNext, 0, 1)
	xpText.Text = string.format("%d / %d XP", math.floor(xp), toNext)
	levelText.Text = tostring(level)

	if level > shownLevel then
		-- Passage de niveau : la jauge se remplit, flashe, puis repart de zéro
		shownLevel = level
		local full = setFill(1, 0.18)
		full.Completed:Once(function(state)
			if state ~= Enum.PlaybackState.Completed then
				return
			end
			flash(0.8)
			fill.Size = UDim2.fromScale(0, 1)
			setFill(ratio, 0.3)
		end)
		badgeScale.Scale = 1.35
		TweenService:Create(badgeScale, TweenInfo.new(0.45, Enum.EasingStyle.Elastic), { Scale = 1 }):Play()
	else
		if xp > shownXp then
			flash(0.35)
		end
		setFill(ratio, 0.2)
	end
	shownLevel = level
	shownXp = xp
end

for _, name in { "Level", "Xp", "XpToNext" } do
	player:GetAttributeChangedSignal(name):Connect(refreshXp)
end
fill.Size = UDim2.fromScale(math.clamp(shownXp / (player:GetAttribute("XpToNext") or 1), 0, 1), 1)
refreshXp()

---------------------------------------------------------------------------
-- Cartes de bonus
-- Affichées tant que l'attribut UpgradeChoices ("niveau|id1,id2,id3") n'est pas vide.
---------------------------------------------------------------------------

local GOLD = Color3.fromRGB(255, 205, 70)
local CARD_RATIO = 640 / 960 -- largeur / hauteur des cadres peints

local overlay = Instance.new("Frame")
overlay.Name = "LevelUp"
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.fromRGB(8, 5, 18)
overlay.BackgroundTransparency = 1
overlay.Visible = false
overlay.ZIndex = 10
overlay.Parent = gui

local subtitle = Instance.new("TextLabel")
subtitle.AnchorPoint = Vector2.new(0.5, 0)
subtitle.Position = UDim2.new(0.5, 0, 0, 100) -- sous la barre d'XP
subtitle.Size = UDim2.new(0.9, 0, 0, 26)
subtitle.BackgroundTransparency = 1
subtitle.Font = FONT
subtitle.TextSize = 22
subtitle.Text = "Choisis un bonus"
subtitle.TextColor3 = GOLD
subtitle.ZIndex = 11
subtitle.Parent = overlay
local subtitleStroke = Instance.new("UIStroke")
subtitleStroke.Thickness = 2
subtitleStroke.Color = Color3.fromRGB(60, 25, 0)
subtitleStroke.Parent = subtitle

-- Cartes centrées, aussi grandes que possible entre le titre et le bas de l'écran
local row = Instance.new("Frame")
row.AnchorPoint = Vector2.new(0.5, 0)
row.Position = UDim2.new(0.5, 0, 0, 134)
row.Size = UDim2.new(0.96, 0, 1, -146)
row.BackgroundTransparency = 1
row.ZIndex = 11
row.Parent = overlay
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Center
layout.Padding = UDim.new(0.025, 0)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = row

local currentKey = "" -- valeur de UpgradeChoices actuellement affichée
local currentChoices: { string } = {}
local cardScales: { [number]: UIScale } = {}
local sent = false -- un choix a déjà été envoyé pour ces cartes

local function choose(index: number)
	local id = currentChoices[index]
	if not id or sent then
		return
	end
	sent = true
	-- La carte choisie grossit, les autres s'effacent (jusqu'à la réponse du serveur)
	for i, s in cardScales do
		TweenService:Create(s, TweenInfo.new(0.18, Enum.EasingStyle.Back), { Scale = if i == index then 1.12 else 0.82 }):Play()
	end
	chooseRemote:FireServer(id)
	-- Les cartes se ferment quand le serveur a validé (UpgradeChoices change)
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.TextScaled = true
	l.ZIndex = 14
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local function maxText(l: TextLabel, size: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = size
	c.Parent = l
end

local function outline(l: TextLabel, thickness: number, color: Color3)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color
	s.Parent = l
end

-- Positions dans le cadre peint (fractions de la carte, d'après card_bonus.png / card_spell.png) :
-- ruban en haut (y ≈ 0.06), médaillon centré en y ≈ 0.225 (diamètre ≈ 0.33 de la largeur),
-- zone de texte de y ≈ 0.40 à 0.92.
local function makeCard(index: number, upgrade)
	local isEvolution = upgrade.Kind == "evolution"
	local isSpell = upgrade.Kind == "spell" or isEvolution -- cadre or et halo qui tourne
	local color: Color3 = upgrade.Color
	local taken = player:GetAttribute("Up_" .. upgrade.Id) or 0

	-- Conteneur placé par le layout ; la carte à l'intérieur est animée (UIScale)
	local slot = Instance.new("Frame")
	slot.Name = "Card" .. index
	slot.LayoutOrder = index
	slot.BackgroundTransparency = 1
	slot.Size = UDim2.fromScale(0.3, 1)
	slot.ZIndex = 12
	slot.Parent = row
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(340, 510)
	limit.Parent = slot
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = CARD_RATIO
	ratio.Parent = slot

	-- Halo derrière la carte : rayons dorés qui tournent pour un nouveau sort,
	-- couleur du bonus (visible au survol) sinon
	local glow = Instance.new("ImageLabel")
	glow.BackgroundTransparency = 1
	glow.Image = assets.Fx.Flash
	glow.ImageColor3 = if isEvolution then Color3.fromRGB(200, 120, 255) elseif isSpell then GOLD else color
	glow.ImageTransparency = if isSpell then 0.35 else 1
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.42)
	glow.Size = UDim2.fromScale(1.9, 1.9)
	glow.SizeConstraint = Enum.SizeConstraint.RelativeXX
	glow.ZIndex = 11
	glow.Parent = slot
	if isSpell then
		TweenService:Create(glow, TweenInfo.new(10, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), { Rotation = 360 }):Play()
	end

	local card = Instance.new("ImageButton")
	card.AutoButtonColor = false
	card.BackgroundTransparency = 1
	card.Image = if isSpell then assets.CardSpell else assets.CardBonus
	card.ScaleType = Enum.ScaleType.Stretch
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromScale(1, 1)
	card.ZIndex = 12
	card.Parent = slot
	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = card
	cardScales[index] = scale

	-- Ruban : type de carte
	local tag = label(card, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.058),
		Size = UDim2.fromScale(0.5, 0.05),
		Font = FONT,
		Text = if isEvolution then "ÉVOLUTION" elseif isSpell then "NOUVEAU SORT" else "BONUS",
		TextColor3 = Color3.fromRGB(80, 40, 5),
		ZIndex = 15,
	})
	maxText(tag, 20)

	-- Icône dans le médaillon (léger flottement)
	local icon = Icons.forUpgrade(upgrade, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.225),
		Size = UDim2.fromScale(0.4, 0.4 * CARD_RATIO),
		ZIndex = 14,
	})
	icon.Parent = card
	local iconScale = Instance.new("UIScale")
	iconScale.Parent = icon
	TweenService:Create(icon, TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Position = UDim2.fromScale(0.5, 0.215),
	}):Play()

	-- Nom
	local name = label(card, {
		Position = UDim2.fromScale(0.08, 0.405),
		Size = UDim2.fromScale(0.84, 0.095),
		Font = FONT,
		Text = upgrade.Title,
		TextColor3 = Color3.new(1, 1, 1),
	})
	maxText(name, 28)
	outline(name, 2, Color3.fromRGB(15, 10, 25))

	-- Séparateur (couleur du bonus, fondu aux extrémités)
	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0.5, 0)
	line.Position = UDim2.fromScale(0.5, 0.515)
	line.Size = UDim2.new(0.6, 0, 0, 2)
	line.BorderSizePixel = 0
	line.BackgroundColor3 = if isSpell then GOLD else color
	line.ZIndex = 13
	line.Parent = card
	local lineFade = Instance.new("UIGradient")
	lineFade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	lineFade.Parent = line

	-- Description
	-- Même taille de texte sur toutes les cartes (proportionnelle à la carte, pas au texte)
	local desc = label(card, {
		Position = UDim2.fromScale(0.1, 0.55),
		Size = UDim2.fromScale(0.8, 0.28),
		Font = Enum.Font.GothamMedium,
		TextScaled = false,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = upgrade.Description,
		TextColor3 = Color3.fromRGB(230, 224, 242),
	})
	local function fitDesc()
		desc.TextSize = math.max(10, math.floor(slot.AbsoluteSize.Y * 0.042))
	end
	slot:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitDesc)
	fitDesc()

	-- Rangs du bonus : une pastille par rang (couleur = déjà pris, blanche = ce choix)
	if upgrade.Max > 1 then
		local pips = Instance.new("Frame")
		pips.AnchorPoint = Vector2.new(0.5, 1)
		pips.Position = UDim2.fromScale(0.5, 0.885)
		pips.Size = UDim2.fromScale(0.75, 0.032)
		pips.BackgroundTransparency = 1
		pips.ZIndex = 13
		pips.Parent = card
		local pipLayout = Instance.new("UIListLayout")
		pipLayout.FillDirection = Enum.FillDirection.Horizontal
		pipLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		pipLayout.Padding = UDim.new(0, 5)
		pipLayout.Parent = pips
		for rank = 1, upgrade.Max do
			local pip = Instance.new("Frame")
			pip.Size = UDim2.fromScale(1, 1)
			pip.BackgroundColor3 = if rank <= taken
				then color
				elseif rank == taken + 1 then Color3.new(1, 1, 1)
				else Color3.fromRGB(20, 18, 34)
			pip.ZIndex = 14
			pip.Parent = pips
			local pipRatio = Instance.new("UIAspectRatioConstraint")
			pipRatio.AspectRatio = 1
			pipRatio.Parent = pip
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(1, 0)
			c.Parent = pip
			local s = Instance.new("UIStroke")
			s.Thickness = 1.5
			s.Color = Color3.fromRGB(10, 8, 18)
			s.Parent = pip
		end
	end

	-- Animations : apparition décalée (la carte se redresse), survol
	card.Rotation = -8
	task.delay(0.08 * (index - 1), function()
		local info = TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		TweenService:Create(scale, info, { Scale = 1 }):Play()
		TweenService:Create(card, info, { Rotation = 0 }):Play()
	end)
	local hoverInfo = TweenInfo.new(0.14, Enum.EasingStyle.Quad)
	card.MouseEnter:Connect(function()
		if sent then
			return
		end
		TweenService:Create(scale, hoverInfo, { Scale = 1.06 }):Play()
		TweenService:Create(iconScale, hoverInfo, { Scale = 1.15 }):Play()
		TweenService:Create(glow, hoverInfo, { ImageTransparency = if isSpell then 0.1 else 0.45 }):Play()
	end)
	card.MouseLeave:Connect(function()
		if sent then
			return
		end
		TweenService:Create(scale, hoverInfo, { Scale = 1 }):Play()
		TweenService:Create(iconScale, hoverInfo, { Scale = 1 }):Play()
		TweenService:Create(glow, hoverInfo, { ImageTransparency = if isSpell then 0.35 else 1 }):Play()
	end)
	card.Activated:Connect(function()
		choose(index)
	end)
end

local function refreshChoices()
	local value = player:GetAttribute("UpgradeChoices") or ""
	if value == currentKey then
		return
	end
	currentKey = value
	sent = false
	table.clear(cardScales)
	for _, child in row:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local levelText, list = string.match(value, "^(%d+)|(.+)$")
	if not levelText then
		currentChoices = {}
		overlay.Visible = false
		return
	end

	currentChoices = string.split(list, ",")
	Trace.mark("cartes affichées : " .. list)
	local doneCards = Trace.section("Création des cartes")
	for index, id in currentChoices do
		local upgrade = upgradesById[id]
		if upgrade then
			makeCard(index, upgrade)
		end
	end
	doneCards()
	overlay.Visible = true
	overlay.BackgroundTransparency = 1
	TweenService:Create(overlay, TweenInfo.new(0.2), { BackgroundTransparency = 0.35 }):Play()
end

player:GetAttributeChangedSignal("UpgradeChoices"):Connect(refreshChoices)
refreshChoices()

-- Raccourcis clavier 1, 2, 3 (non affichés)
local keyIndex = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.KeypadOne] = 1,
	[Enum.KeyCode.KeypadTwo] = 2,
	[Enum.KeyCode.KeypadThree] = 3,
}
UserInputService.InputBegan:Connect(function(input, processed)
	local index = keyIndex[input.KeyCode]
	if index and not processed and overlay.Visible then
		choose(index)
	end
end)

Trace.done("Init Interface progression", initStart)
