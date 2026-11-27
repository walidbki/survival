-- Écran de début de partie : mode, niveau de danger, personnage.
-- Affiché tant que l'attribut CharacterPick du Player est vrai (posé par Progression.luau,
-- le jeu est en pause pendant ce temps). Un bouton « Jouer » par personnage envoie
-- Remotes.ChooseCharacter(id, { mode, difficulty }) ; le serveur valide et vide CharacterPick,
-- ce qui ferme l'écran.
--   * Mode : Normal, Défi du jour (personnage et règles imposés, classement), Sans fin
--     (débloqué par le défi win1). Danger : 1 à MaxDifficulty (attribut du joueur).
--     Seul le premier joueur du serveur choisit ; les autres voient ses réglages.
--   * Chaque carte montre la maîtrise du personnage (MetaData.mastery, Config.Mastery).
--   * Boutons Quêtes / Défis / Collection : HubPanels.
-- Le dernier personnage joué (attribut LastCharacter) est entouré d'or.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local HubPanels = require(script.Parent.HubPanels)

local player = Players.LocalPlayer
local chooseRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ChooseCharacter") :: RemoteEvent

local FONT = Enum.Font.FredokaOne
local BODY_FONT = Enum.Font.GothamMedium
local GOLD = Color3.fromRGB(255, 205, 70)
local SOFT_TEXT = Color3.fromRGB(205, 198, 228)
local DARK = Color3.fromRGB(15, 10, 25)
local assets = Config.Assets
local levels = Config.Difficulty.Levels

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

local function outline(parent: Instance, thickness: number, color: Color3)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color
	s.Parent = parent
end

local function decode(raw: any): any
	if type(raw) == "string" then
		local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(data) == "table" then
			return data
		end
	end
	return {}
end

-- Petit bouton plat (onglet, flèche, panneau)
type FlatButton = { button: TextButton, text: TextLabel, gradient: UIGradient }
local function flatButton(parent: Instance, caption: string, props: { [string]: any }): FlatButton
	local button = Instance.new("TextButton")
	button.Text = ""
	button.AutoButtonColor = true
	button.BackgroundColor3 = Color3.new(1, 1, 1)
	for k, v in props do
		(button :: any)[k] = v
	end
	button.Parent = parent
	corner(button, UDim.new(0, 10))
	local s = Instance.new("UIStroke")
	s.Thickness = 2
	s.Color = DARK
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = button
	local g = gradient(button, Color3.fromRGB(110, 92, 160), Color3.fromRGB(62, 48, 102))
	local t = label(button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -10, 0.62, 0),
		Text = caption,
	})
	maxText(t, 20)
	outline(t, 1.5, DARK)
	return { button = button, text = t, gradient = g }
end

local STYLE_ON = ColorSequence.new(Color3.fromRGB(255, 215, 90), Color3.fromRGB(225, 140, 25))
local STYLE_OFF = ColorSequence.new(Color3.fromRGB(110, 92, 160), Color3.fromRGB(62, 48, 102))
local STYLE_LOCKED = ColorSequence.new(Color3.fromRGB(80, 75, 95), Color3.fromRGB(55, 50, 70))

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
	Position = UDim2.fromScale(0.5, 0.02),
	Size = UDim2.fromScale(0.8, 0.075),
	TextColor3 = GOLD,
})
maxText(title, 40)
outline(title, 2.5, Color3.fromRGB(90, 45, 0))

---------------------------------------------------------------------------
-- Barre du haut : modes à gauche, panneaux à droite
---------------------------------------------------------------------------

local topBar = Instance.new("Frame")
topBar.Name = "Modes"
topBar.AnchorPoint = Vector2.new(0.5, 0)
topBar.Position = UDim2.fromScale(0.5, 0.105)
topBar.Size = UDim2.fromScale(0.94, 0.075)
topBar.BackgroundTransparency = 1
topBar.Parent = overlay

local modeHolder = Instance.new("Frame")
modeHolder.Size = UDim2.fromScale(0.56, 1)
modeHolder.BackgroundTransparency = 1
modeHolder.Parent = topBar
local modeLayout = Instance.new("UIListLayout")
modeLayout.FillDirection = Enum.FillDirection.Horizontal
modeLayout.Padding = UDim.new(0, 8)
modeLayout.SortOrder = Enum.SortOrder.LayoutOrder
modeLayout.Parent = modeHolder

local panelHolder = Instance.new("Frame")
panelHolder.AnchorPoint = Vector2.new(1, 0)
panelHolder.Position = UDim2.fromScale(1, 0)
panelHolder.Size = UDim2.fromScale(0.42, 1)
panelHolder.BackgroundTransparency = 1
panelHolder.Parent = topBar
local panelLayout = Instance.new("UIListLayout")
panelLayout.FillDirection = Enum.FillDirection.Horizontal
panelLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
panelLayout.Padding = UDim.new(0, 8)
panelLayout.SortOrder = Enum.SortOrder.LayoutOrder
panelLayout.Parent = panelHolder

local MODES = {
	{ Id = "normal", Title = "Normal" },
	{ Id = "daily", Title = "Défi du jour" },
	{ Id = "endless", Title = "Sans fin" },
}
local modeButtons: { [string]: FlatButton } = {}
for order, mode in MODES do
	modeButtons[mode.Id] = flatButton(modeHolder, mode.Title, { LayoutOrder = order, Size = UDim2.new(1 / 3, -6, 1, 0) })
end

local questsButton = flatButton(panelHolder, "Quêtes", { LayoutOrder = 1, Size = UDim2.new(1 / 3, -6, 1, 0) })
local challengesButton = flatButton(panelHolder, "Défis", { LayoutOrder = 2, Size = UDim2.new(1 / 3, -6, 1, 0) })
local collectionButton = flatButton(panelHolder, "Bestiaire", { LayoutOrder = 3, Size = UDim2.new(1 / 3, -6, 1, 0) })
questsButton.button.Activated:Connect(function()
	HubPanels.open("quests")
end)
challengesButton.button.Activated:Connect(function()
	HubPanels.open("challenges")
end)
collectionButton.button.Activated:Connect(function()
	HubPanels.open("bestiary")
end)
-- Pastille « nouveau » sur Quêtes : quêtes du jour pas toutes faites
local questBadge = Instance.new("Frame")
questBadge.AnchorPoint = Vector2.new(0.5, 0.5)
questBadge.Position = UDim2.new(1, -4, 0, 4)
questBadge.Size = UDim2.fromOffset(14, 14)
questBadge.BackgroundColor3 = Color3.fromRGB(240, 70, 70)
questBadge.ZIndex = 3
questBadge.Parent = questsButton.button
corner(questBadge, UDim.new(1, 0))

---------------------------------------------------------------------------
-- Ligne du danger : [<]  Danger 3 · Élites  [>]  + effets cumulés
---------------------------------------------------------------------------

local dangerRow = Instance.new("Frame")
dangerRow.Name = "Danger"
dangerRow.AnchorPoint = Vector2.new(0.5, 0)
dangerRow.Position = UDim2.fromScale(0.5, 0.195)
dangerRow.Size = UDim2.fromScale(0.94, 0.09)
dangerRow.BackgroundColor3 = Color3.new(1, 1, 1)
dangerRow.Parent = overlay
corner(dangerRow, UDim.new(0, 12))
gradient(dangerRow, Color3.fromRGB(70, 30, 40), Color3.fromRGB(35, 15, 25))
local dangerStroke = Instance.new("UIStroke")
dangerStroke.Thickness = 2
dangerStroke.Color = Color3.fromRGB(255, 110, 80)
dangerStroke.Transparency = 0.3
dangerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
dangerStroke.Parent = dangerRow

local leftArrow = flatButton(dangerRow, "<", { Position = UDim2.new(0, 6, 0.1, 0), Size = UDim2.new(0, 44, 0.8, 0) })
local rightArrow = flatButton(dangerRow, ">", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0.1, 0), Size = UDim2.new(0, 44, 0.8, 0) })
local dangerTitle = label(dangerRow, {
	Position = UDim2.new(0, 60, 0.06, 0),
	Size = UDim2.new(1, -120, 0.48, 0),
	Text = "",
	TextColor3 = Color3.fromRGB(255, 160, 120),
})
maxText(dangerTitle, 24)
outline(dangerTitle, 1.5, DARK)
local dangerDetail = label(dangerRow, {
	Position = UDim2.new(0, 60, 0.56, 0),
	Size = UDim2.new(1, -120, 0.36, 0),
	Font = BODY_FONT,
	Text = "",
	TextColor3 = SOFT_TEXT,
})
maxText(dangerDetail, 15)

---------------------------------------------------------------------------
-- Cartes des personnages
---------------------------------------------------------------------------

local row = Instance.new("Frame")
row.Name = "Cards"
row.AnchorPoint = Vector2.new(0.5, 0)
row.Position = UDim2.fromScale(0.5, 0.305)
row.Size = UDim2.fromScale(0.94, 0.68)
row.BackgroundTransparency = 1
row.Parent = overlay
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Top
layout.Padding = UDim.new(0.02, 0)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = row

type Card = {
	frame: Frame,
	stroke: UIStroke,
	scale: UIScale,
	character: any,
	buttonText: TextLabel,
	buttonGradient: UIGradient,
	veil: Frame,
	masteryText: TextLabel,
	masteryFill: Frame,
}
local cards: { Card } = {}
local sent = false

-- Réglages choisis sur cet écran
local selectedMode = "normal"
local selectedDifficulty = 1

local function dailyInfo(): any
	return decode(workspace:GetAttribute("DailyInfo"))
end

local function isLeader(): boolean
	return Players:GetPlayers()[1] == player
end

local function portrait(parent: Instance, character)
	local holder = Instance.new("Frame")
	holder.Name = "Portrait"
	holder.Position = UDim2.fromScale(0.05, 0.04)
	holder.Size = UDim2.fromScale(0.9, 0.48)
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

-- Personnage jouable avec les réglages actuels (défi du jour : imposé)
local function canPlay(character): boolean
	if not character.Ready then
		return false
	end
	if selectedMode == "daily" then
		return dailyInfo().character == character.Id
	end
	return true
end

local function choose(card: Card)
	if sent or not canPlay(card.character) then
		return
	end
	sent = true
	Trace.mark(string.format("personnage choisi : %s (%s, danger %d)", card.character.Id, selectedMode, selectedDifficulty))
	chooseRemote:FireServer(card.character.Id, { mode = selectedMode, difficulty = selectedDifficulty })
	TweenService:Create(card.scale, TweenInfo.new(0.12, Enum.EasingStyle.Back), { Scale = 1.06 }):Play()
	-- Si le serveur refuse (ne devrait pas arriver), on peut réessayer
	task.delay(2, function()
		sent = false
	end)
end

for index, character in Config.Characters do
	local frame = Instance.new("Frame")
	frame.Name = character.Id
	frame.LayoutOrder = index
	frame.Size = UDim2.fromScale(0.3, 1)
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.Parent = row
	corner(frame, UDim.new(0.06, 0))
	gradient(frame, Color3.fromRGB(62, 48, 102), Color3.fromRGB(30, 22, 52))
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 0.66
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
		Position = UDim2.fromScale(0.05, 0.535),
		Size = UDim2.fromScale(0.9, 0.075),
	}), 28)
	maxText(label(frame, {
		Name = "Tagline",
		Text = character.Tagline,
		Position = UDim2.fromScale(0.05, 0.612),
		Size = UDim2.fromScale(0.9, 0.045),
		TextColor3 = character.Color:Lerp(Color3.new(1, 1, 1), 0.3),
	}), 18)
	maxText(label(frame, {
		Name = "Description",
		Text = character.Description,
		Font = BODY_FONT,
		Position = UDim2.fromScale(0.07, 0.665),
		Size = UDim2.fromScale(0.86, 0.11),
		TextColor3 = SOFT_TEXT,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	}), 14)

	-- Maîtrise : niveau, bonus et barre vers le prochain niveau
	local masteryText = label(frame, {
		Name = "Mastery",
		Text = "",
		Position = UDim2.fromScale(0.07, 0.78),
		Size = UDim2.fromScale(0.86, 0.04),
		TextColor3 = Color3.fromRGB(205, 160, 255),
	})
	maxText(masteryText, 14)
	local masteryTrack = Instance.new("Frame")
	masteryTrack.Position = UDim2.fromScale(0.1, 0.826)
	masteryTrack.Size = UDim2.fromScale(0.8, 0.018)
	masteryTrack.BackgroundColor3 = Color3.fromRGB(16, 11, 28)
	masteryTrack.Parent = frame
	corner(masteryTrack, UDim.new(1, 0))
	local masteryFill = Instance.new("Frame")
	masteryFill.Size = UDim2.fromScale(0, 1)
	masteryFill.BackgroundColor3 = Color3.fromRGB(190, 130, 255)
	masteryFill.Parent = masteryTrack
	corner(masteryFill, UDim.new(1, 0))

	local button = Instance.new("TextButton")
	button.Name = "Play"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.fromScale(0.5, 0.97)
	button.Size = UDim2.fromScale(0.8, 0.1)
	button.Text = ""
	button.BackgroundColor3 = Color3.new(1, 1, 1)
	button.Parent = frame
	corner(button, UDim.new(0.3, 0))
	-- Texte dans un enfant : le dégradé du bouton teinterait aussi son propre texte
	local buttonText = label(button, {
		Text = "JOUER",
		Size = UDim2.fromScale(1, 0.7),
		Position = UDim2.fromScale(0, 0.15),
	})
	maxText(buttonText, 24)
	outline(buttonText, 1.5, Color3.fromRGB(20, 40, 30))
	local buttonGradient = gradient(button, Color3.fromRGB(120, 230, 110), Color3.fromRGB(45, 160, 70))

	-- Carte grisée (pas jouable : pas prête, ou défi du jour avec un autre personnage)
	local veil = Instance.new("Frame")
	veil.Name = "Locked"
	veil.Size = UDim2.fromScale(1, 1)
	veil.BackgroundColor3 = Color3.fromRGB(10, 8, 18)
	veil.BackgroundTransparency = 0.45
	veil.ZIndex = 2
	veil.Visible = false
	veil.Parent = frame
	corner(veil, UDim.new(0.06, 0))

	local card: Card = {
		frame = frame,
		stroke = stroke,
		scale = scale,
		character = character,
		buttonText = buttonText,
		buttonGradient = buttonGradient,
		veil = veil,
		masteryText = masteryText,
		masteryFill = masteryFill,
	}
	table.insert(cards, card)
	button.Activated:Connect(function()
		choose(card)
	end)
end

---------------------------------------------------------------------------
-- Rafraîchissement
---------------------------------------------------------------------------

-- Description courte des effets cumulés jusqu'au niveau de danger `level`
local function dangerSummary(level: number): string
	if level <= 1 then
		return if (player:GetAttribute("MaxDifficulty") or 1) > 1
			then "La partie de base, sans modificateur."
			else "La partie de base. Gagne pour débloquer le danger 2."
	end
	local parts = {}
	for i = 2, level do
		table.insert(parts, levels[i].Description)
	end
	return table.concat(parts, " · ") .. string.format(" · pièces +%d %%", math.round(Config.Difficulty.CoinBonusPerLevel * (level - 1) * 100))
end

local function refreshCards()
	local meta = HubPanels.meta()
	local last = player:GetAttribute("LastCharacter") or Config.DefaultCharacter
	local daily = dailyInfo()
	local masteryLevels = Config.Mastery.Levels
	for _, card in cards do
		local character = card.character
		local playable = canPlay(character)
		local highlighted = if selectedMode == "daily" then daily.character == character.Id else character.Id == last
		card.stroke.Color = if highlighted then GOLD else Color3.fromRGB(110, 92, 160)
		card.stroke.Thickness = if highlighted then 3.5 else 2
		card.veil.Visible = not playable
		card.buttonText.Text = if not character.Ready then "BIENTÔT" elseif playable then "JOUER" else "—"
		card.buttonGradient.Color = if playable
			then ColorSequence.new(Color3.fromRGB(120, 230, 110), Color3.fromRGB(45, 160, 70))
			else ColorSequence.new(Color3.fromRGB(110, 105, 130), Color3.fromRGB(75, 70, 95))
		-- Maîtrise
		local xp = (meta.mastery or {})[character.Id] or 0
		local level, previous, nextXp = 0, 0, masteryLevels[1]
		for i, needed in masteryLevels do
			if xp >= needed then
				level = i
				previous = needed
				nextXp = masteryLevels[i + 1]
			end
		end
		local bonus = math.round(Config.Mastery.DamagePerLevel * level * 100)
		if nextXp then
			card.masteryText.Text = string.format("Maîtrise %d · +%d %% dégâts", level, bonus)
			card.masteryFill.Size = UDim2.fromScale(math.clamp((xp - previous) / (nextXp - previous), 0, 1), 1)
		else
			card.masteryText.Text = string.format("Maîtrise MAX · +%d %% dégâts", bonus)
			card.masteryFill.Size = UDim2.fromScale(1, 1)
		end
	end
end

local function refreshSettings()
	local meta = HubPanels.meta()
	local leader = isLeader()
	local maxDifficulty = player:GetAttribute("MaxDifficulty") or 1
	local endlessUnlocked = (meta.challenges or {}).win1 == true
	if not leader then
		-- Réglages du premier joueur du serveur (lecture seule)
		selectedMode = workspace:GetAttribute("RunMode") or "normal"
		selectedDifficulty = workspace:GetAttribute("RunDifficulty") or 1
	end
	if selectedMode == "endless" and not endlessUnlocked and leader then
		selectedMode = "normal"
	end
	selectedDifficulty = math.clamp(selectedDifficulty, 1, if leader then maxDifficulty else #levels)

	for id, button in modeButtons do
		local locked = id == "endless" and not endlessUnlocked
		button.gradient.Color = if id == selectedMode then STYLE_ON elseif locked then STYLE_LOCKED else STYLE_OFF
		button.text.Text = if locked then "Sans fin (verrouillé)" else (if id == "daily" then "Défi du jour" elseif id == "endless" then "Sans fin" else "Normal")
		button.button.AutoButtonColor = leader and not locked
	end

	local daily = dailyInfo()
	local quests = meta.quests or {}
	local pending = false
	for _, id in quests.Ids or {} do
		if not (quests.Done or {})[id] then
			pending = true
		end
	end
	questBadge.Visible = pending

	if selectedMode == "daily" then
		local character = Config.getCharacter(daily.character)
		local mods = {}
		for _, id in daily.modifiers or {} do
			for _, modifier in Config.Daily.Modifiers do
				if modifier.Id == id then
					table.insert(mods, modifier.Title .. " : " .. modifier.Description)
				end
			end
		end
		dangerTitle.Text = string.format("Défi du jour · %s · danger %s", if character then character.Title else "?", tostring(daily.difficulty or "?"))
		dangerDetail.Text = table.concat(mods, " · ")
			.. (if meta.dailyDone then " · récompense déjà prise" else string.format(" · +%d pièces la 1re fois", Config.Daily.Reward))
		leftArrow.button.Visible = false
		rightArrow.button.Visible = false
	else
		local level = levels[selectedDifficulty]
		local prefix = if selectedMode == "endless" then "Sans fin · " else ""
		dangerTitle.Text = string.format("%sDanger %d / %d · %s", prefix, selectedDifficulty, maxDifficulty, level.Title)
		local detail = dangerSummary(selectedDifficulty)
		if selectedMode == "endless" then
			detail = "Le Roi ne termine pas la partie : tiens le plus longtemps possible. " .. detail
		end
		dangerDetail.Text = detail
		leftArrow.button.Visible = leader and selectedDifficulty > 1
		rightArrow.button.Visible = leader and selectedDifficulty < maxDifficulty
	end
	if not leader then
		dangerDetail.Text = "Réglages choisis par le premier joueur · " .. dangerDetail.Text
	end
	refreshCards()
end

for id, button in modeButtons do
	button.button.Activated:Connect(function()
		if not isLeader() then
			return
		end
		if id == "endless" and not (HubPanels.meta().challenges or {}).win1 then
			dangerDetail.Text = "Gagne une partie pour débloquer le mode Sans fin."
			return
		end
		selectedMode = id
		refreshSettings()
	end)
end
leftArrow.button.Activated:Connect(function()
	selectedDifficulty -= 1
	refreshSettings()
end)
rightArrow.button.Activated:Connect(function()
	selectedDifficulty += 1
	refreshSettings()
end)

local function refresh()
	local open = player:GetAttribute("CharacterPick") == true
	if open and not gui.Enabled then
		sent = false
		for _, card in cards do
			card.scale.Scale = 1
		end
		-- Derniers réglages du profil présélectionnés
		local meta = HubPanels.meta()
		if type(meta.mode) == "string" then
			selectedMode = meta.mode
		end
		if type(meta.difficulty) == "number" then
			selectedDifficulty = meta.difficulty
		end
		refreshSettings()
	end
	gui.Enabled = open
	if not open then
		HubPanels.close()
	end
end

player:GetAttributeChangedSignal("CharacterPick"):Connect(refresh)
player:GetAttributeChangedSignal("LastCharacter"):Connect(refreshCards)
for _, name in { "MaxDifficulty", "MetaData" } do
	player:GetAttributeChangedSignal(name):Connect(function()
		if gui.Enabled then
			refreshSettings()
		end
	end)
end
for _, name in { "DailyInfo", "RunMode", "RunDifficulty" } do
	workspace:GetAttributeChangedSignal(name):Connect(function()
		if gui.Enabled then
			refreshSettings()
		end
	end)
end
refresh()
