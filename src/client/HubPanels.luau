-- Panneau de méta-progression, ouvert depuis l'écran de choix du personnage et l'écran de fin :
--   Quêtes du jour | Défis | Bestiaire | Classement du défi du jour.
-- Lit l'attribut MetaData du joueur (JSON publié par Profiles.luau) et DailyTop du workspace
-- (Meta.luau). Affichage seulement : rien n'est envoyé au serveur.
--
-- HubPanels.open("quests" | "challenges" | "bestiary" | "daily")

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)

local player = Players.LocalPlayer

local FONT = Enum.Font.FredokaOne
local BODY_FONT = Enum.Font.GothamMedium
local WHITE = Color3.new(1, 1, 1)
local GOLD = Color3.fromRGB(255, 205, 70)
local DARK = Color3.fromRGB(15, 10, 25)
local SOFT_TEXT = Color3.fromRGB(205, 198, 228)
local DONE_GREEN = Color3.fromRGB(110, 225, 120)

local HubPanels = {}

-- Données du profil (MetaData)
function HubPanels.meta(): any
	local raw = player:GetAttribute("MetaData")
	if type(raw) == "string" then
		local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(data) == "table" then
			return data
		end
	end
	return {}
end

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
	for k, v in props do
		(label :: any)[k] = v
	end
	label.Parent = parent
	return label
end

local function maxText(label: TextLabel, size: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = size
	c.Parent = label
end

---------------------------------------------------------------------------
-- Fenêtre
---------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "HubPanels"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 14 -- au-dessus de l'écran de choix (11) et de l'écran de fin (12)
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local overlay = Instance.new("TextButton") -- toucher le fond ferme
overlay.AutoButtonColor = false
overlay.Text = ""
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.fromRGB(5, 3, 12)
overlay.BackgroundTransparency = 0.35
overlay.Parent = gui

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromScale(0.92, 0.9)
panel.BackgroundColor3 = WHITE
panel.Active = true
panel.Parent = overlay
corner(panel, UDim.new(0, 18))
border(panel, 3, DARK)
gradient(panel, Color3.fromRGB(58, 42, 96), Color3.fromRGB(24, 17, 44))
local panelLimit = Instance.new("UISizeConstraint")
panelLimit.MaxSize = Vector2.new(760, 560)
panelLimit.Parent = panel
local panelScale = Instance.new("UIScale")
panelScale.Parent = panel

-- Onglets
local tabsFrame = Instance.new("Frame")
tabsFrame.Position = UDim2.new(0, 12, 0, 10)
tabsFrame.Size = UDim2.new(1, -70, 0, 38)
tabsFrame.BackgroundTransparency = 1
tabsFrame.Parent = panel
local tabsLayout = Instance.new("UIListLayout")
tabsLayout.FillDirection = Enum.FillDirection.Horizontal
tabsLayout.Padding = UDim.new(0, 8)
tabsLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabsLayout.Parent = tabsFrame

local closeButton = Instance.new("TextButton")
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -10, 0, 10)
closeButton.Size = UDim2.fromOffset(38, 38)
closeButton.Text = "X"
closeButton.Font = FONT
closeButton.TextScaled = true
closeButton.TextColor3 = WHITE
closeButton.BackgroundColor3 = Color3.fromRGB(170, 50, 60)
closeButton.Parent = panel
corner(closeButton, UDim.new(1, 0))
border(closeButton, 2, DARK)

local content = Instance.new("ScrollingFrame")
content.Position = UDim2.new(0, 12, 0, 58)
content.Size = UDim2.new(1, -24, 1, -70)
content.BackgroundTransparency = 1
content.BorderSizePixel = 0
content.ScrollBarThickness = 5
content.ScrollBarImageColor3 = GOLD
content.AutomaticCanvasSize = Enum.AutomaticSize.Y
content.CanvasSize = UDim2.new()
content.ScrollingDirection = Enum.ScrollingDirection.Y
content.Parent = panel
local contentPadding = Instance.new("UIPadding")
contentPadding.PaddingRight = UDim.new(0, 8)
contentPadding.PaddingBottom = UDim.new(0, 8)
contentPadding.Parent = content

local TABS = {
	{ Id = "quests", Title = "Quêtes", Icon = "meta:quest" },
	{ Id = "challenges", Title = "Défis", Icon = "meta:challenge" },
	{ Id = "bestiary", Title = "Bestiaire", Icon = "meta:bestiary" },
	{ Id = "daily", Title = "Classement", Icon = "meta:daily" },
}
local tabButtons: { [string]: { button: TextButton, gradient: UIGradient } } = {}
local currentTab = "quests"

local function clearContent()
	for _, child in content:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function list(padding: number): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, padding)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = content
	return layout
end

-- Ligne de carte : icône, titre, sous-titre, valeur à droite ; barre de progression facultative
local function rowCard(order: number, iconKey: string?, title: string, subtitle: string, right: string, progress: number?, done: boolean?, color: Color3?): Frame
	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, if progress then 64 else 54)
	row.BackgroundColor3 = WHITE
	row.Parent = content
	corner(row, UDim.new(0, 12))
	border(row, 1.5, if done then DONE_GREEN else Color3.fromRGB(105, 88, 155), if done then 0 else 0.25)
	gradient(row, Color3.fromRGB(62, 48, 102), Color3.fromRGB(36, 27, 62))
	if iconKey then
		local icon = Icons.forKey(iconKey, {
			Position = UDim2.fromOffset(8, 7),
			Size = UDim2.fromOffset(40, 40),
		}, color)
		icon.Parent = row
	end
	local left = if iconKey then 56 else 12
	local titleLabel = text(row, {
		Position = UDim2.fromOffset(left, 6),
		Size = UDim2.new(1, -left - 110, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
		TextColor3 = if done then DONE_GREEN else WHITE,
	})
	maxText(titleLabel, 20)
	local sub = text(row, {
		Position = UDim2.fromOffset(left, 29),
		Size = UDim2.new(1, -left - 110, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = BODY_FONT,
		Text = subtitle,
		TextColor3 = SOFT_TEXT,
	})
	maxText(sub, 14)
	local value = text(row, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.new(0, 100, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = right,
		TextColor3 = GOLD,
	})
	maxText(value, 20)
	if progress then
		local track = Instance.new("Frame")
		track.Position = UDim2.new(0, left, 1, -13)
		track.Size = UDim2.new(1, -left - 12, 0, 7)
		track.BackgroundColor3 = Color3.fromRGB(16, 11, 28)
		track.Parent = row
		corner(track, UDim.new(1, 0))
		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(math.clamp(progress, 0, 1), 1)
		fill.BackgroundColor3 = if done then DONE_GREEN else GOLD
		fill.Parent = track
		corner(fill, UDim.new(1, 0))
	end
	return row
end

local function header(order: number, label: string)
	local h = text(content, {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = label,
		TextColor3 = GOLD,
	})
	maxText(h, 20)
end

local function formatTime(seconds: number): string
	return string.format("%02d:%02d", seconds // 60, seconds % 60)
end

-- Score du défi du jour (Meta.dailyScore) : vagues terminées × 10000 + ennemis tués
local function scoreText(score: number): string
	local waves = score // 10000
	return string.format("%d vague%s · %d tués", waves, if waves > 1 then "s" else "", score % 10000)
end

---------------------------------------------------------------------------
-- Onglets
---------------------------------------------------------------------------

local questsById = {}
for _, quest in Config.Quests.Pool do
	questsById[quest.Id] = quest
end

local builders: { [string]: (meta: any) -> () } = {}

builders.quests = function(meta)
	list(8)
	header(0, "Quêtes du jour (renouvelées à minuit UTC)")
	local quests = meta.quests or {}
	local progress = quests.Progress or {}
	local done = quests.Done or {}
	for index, id in quests.Ids or {} do
		local quest = questsById[id]
		if quest then
			local value = math.min(progress[id] or 0, quest.Goal)
			local isDone = done[id] == true
			local shown = if quest.Stat == "time" then formatTime(value) .. " / " .. formatTime(quest.Goal) else value .. " / " .. quest.Goal
			rowCard(index, "meta:quest", quest.Title, if isDone then "Terminée !" else shown, "+" .. quest.Reward, value / quest.Goal, isDone)
		end
	end
	header(10, "Bonus")
	rowCard(11, "ui:trophy", "Première victoire du jour", "Gagne une partie aujourd'hui", "+" .. Config.Quests.FirstWinBonus)
	rowCard(12, "meta:daily", "Défi du jour", if meta.dailyDone then "Récompense obtenue aujourd'hui" else "Termine le défi du jour", "+" .. Config.Daily.Reward, nil, meta.dailyDone == true)
end

builders.challenges = function(meta)
	list(8)
	local done = meta.challenges or {}
	local count = 0
	for _, challenge in Config.Challenges do
		if done[challenge.Id] then
			count += 1
		end
	end
	header(0, string.format("Défis réussis : %d / %d", count, #Config.Challenges))
	for index, challenge in Config.Challenges do
		local isDone = done[challenge.Id] == true
		local subtitle = challenge.Description
		if challenge.Unlocks then
			subtitle ..= " — débloque : " .. challenge.Unlocks
		end
		rowCard(index, "meta:challenge", challenge.Title, subtitle, if isDone then "Réussi" else "+" .. challenge.Reward, nil, isDone)
	end
end

builders.bestiary = function(meta)
	list(8)
	local bestiary = meta.bestiary or {}
	local affixes = meta.affixes or {}
	header(0, string.format("Ennemis vaincus au total : %d", meta.totalKills or 0))
	local order = 1
	for _, variant in Config.Enemy.Variants do
		local kills = bestiary[variant.Name] or 0
		local known = kills > 0
		local row = rowCard(
			order,
			nil,
			if known then variant.Title or variant.Name else "???",
			if known then variant.Description or "" else "Pas encore vaincu",
			if known then tostring(kills) else ""
		)
		-- Pastille de la couleur du slime à gauche
		local dot = Instance.new("Frame")
		dot.Position = UDim2.fromOffset(10, 9)
		dot.Size = UDim2.fromOffset(36, 36)
		dot.BackgroundColor3 = if known then variant.Color else Color3.fromRGB(40, 32, 60)
		dot.Parent = row
		corner(dot, UDim.new(1, 0))
		border(dot, 2, DARK)
		for _, child in row:GetChildren() do
			if child:IsA("TextLabel") and child.Position.X.Offset == 12 then
				child.Position = UDim2.fromOffset(56, child.Position.Y.Offset)
			end
		end
		order += 1
	end
	header(order, "Élites")
	order += 1
	for _, affix in Config.Elites.Affixes do
		local kills = affixes[affix.Id] or 0
		rowCard(order, nil, "Élite " .. string.lower(affix.Title), if kills > 0 then "Plus grosse, plus solide, meilleur butin" else "Pas encore vaincue", if kills > 0 then tostring(kills) else "")
		order += 1
	end
end

builders.daily = function(meta)
	list(8)
	local info = {}
	local raw = workspace:GetAttribute("DailyInfo")
	if type(raw) == "string" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(decoded) == "table" then
			info = decoded
		end
	end
	local character = Config.getCharacter(info.character)
	local mods = {}
	for _, id in info.modifiers or {} do
		for _, modifier in Config.Daily.Modifiers do
			if modifier.Id == id then
				table.insert(mods, modifier.Title .. " (" .. modifier.Description .. ")")
			end
		end
	end
	header(0, "Défi du jour")
	rowCard(1, "meta:daily", (if character then character.Title else "?") .. " · danger " .. tostring(info.difficulty or "?"), table.concat(mods, ", "), "")
	local best = meta.dailyBest or 0
	rowCard(2, "ui:trophy", "Ton meilleur score aujourd'hui", if best > 0 then scoreText(best) else "Pas encore joué", "")
	header(3, "Classement du jour")
	local top = {}
	local rawTop = workspace:GetAttribute("DailyTop")
	if type(rawTop) == "string" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawTop)
		if ok and type(decoded) == "table" then
			top = decoded
		end
	end
	if #top == 0 then
		rowCard(4, nil, "Personne pour l'instant", "Sois le premier !", "")
	end
	for index, entry in top do
		local score = tonumber(entry.s) or 0
		rowCard(3 + index, nil, string.format("%d. %s", index, tostring(entry.n)), scoreText(score), "", nil, entry.n == player.Name)
	end
end

local function showTab(id: string)
	currentTab = id
	for tabId, entry in tabButtons do
		local active = tabId == id
		entry.gradient.Color = if active
			then ColorSequence.new(Color3.fromRGB(255, 215, 90), Color3.fromRGB(225, 140, 25))
			else ColorSequence.new(Color3.fromRGB(110, 92, 160), Color3.fromRGB(62, 48, 102))
	end
	clearContent()
	content.CanvasPosition = Vector2.zero
	builders[id](HubPanels.meta())
end

for order, tab in TABS do
	local button = Instance.new("TextButton")
	button.LayoutOrder = order
	button.Size = UDim2.new(0.24, -6, 1, 0)
	button.Text = ""
	button.BackgroundColor3 = WHITE
	button.Parent = tabsFrame
	corner(button, UDim.new(0, 10))
	border(button, 2, DARK)
	local g = gradient(button, Color3.fromRGB(110, 92, 160), Color3.fromRGB(62, 48, 102))
	local label = text(button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -10, 0.6, 0),
		Text = tab.Title,
	})
	maxText(label, 20)
	local s = Instance.new("UIStroke")
	s.Thickness = 1.5
	s.Color = DARK
	s.Parent = label
	tabButtons[tab.Id] = { button = button, gradient = g }
	button.Activated:Connect(function()
		showTab(tab.Id)
	end)
end

function HubPanels.close()
	gui.Enabled = false
end

function HubPanels.open(tab: string?)
	gui.Enabled = true
	panelScale.Scale = 0.85
	TweenService:Create(panelScale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	showTab(tab or currentTab)
end

closeButton.Activated:Connect(HubPanels.close)
overlay.Activated:Connect(HubPanels.close)

-- Données mises à jour pendant que le panneau est ouvert
player:GetAttributeChangedSignal("MetaData"):Connect(function()
	if gui.Enabled then
		showTab(currentTab)
	end
end)
workspace:GetAttributeChangedSignal("DailyTop"):Connect(function()
	if gui.Enabled and currentTab == "daily" then
		showTab("daily")
	end
end)

return HubPanels
