-- Interface de la partie : chrono, ennemis tués, pièces, vie du joueur, barre du boss,
-- bandeaux d'annonce (horde, boss), bord rouge quand on est touché ou presque mort.
-- Lit les attributs publiés par le serveur (Run.luau, Progression.luau, Combat.server.luau).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)

local runCfg = Config.Run

local player = Players.LocalPlayer
local announceRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("RunAnnounce") :: RemoteEvent

local FONT = Enum.Font.FredokaOne
local GOLD = Color3.fromRGB(255, 205, 70)
local DARK = Color3.fromRGB(15, 10, 25)

local gui = Instance.new("ScreenGui")
gui.Name = "RunUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = FONT
	label.TextColor3 = Color3.new(1, 1, 1)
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

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function formatTime(seconds: number): string
	return string.format("%02d:%02d", seconds // 60, seconds % 60)
end

---------------------------------------------------------------------------
-- Ligne d'infos en haut à droite, à hauteur des boutons Roblox : [crâne] tués | chrono | [pièces]
-- (rien sous la barre d'XP : ça cache la vue du joueur, surtout sur téléphone)
---------------------------------------------------------------------------

local infoRow = Instance.new("Frame")
infoRow.Name = "Info"
infoRow.AnchorPoint = Vector2.new(1, 0)
infoRow.Position = UDim2.new(1, -12, 0, 10)
infoRow.Size = UDim2.fromOffset(290, 30)
infoRow.BackgroundTransparency = 1
infoRow.Parent = gui
local infoLimit = Instance.new("UISizeConstraint")
infoLimit.MaxSize = Vector2.new(520, math.huge)
infoLimit.Parent = infoRow

-- Chrono : cartouche (dégradé violet, liseré doré) avec le sablier à gauche, et dessous une
-- jauge « prochain boss » qui se remplit jusqu'au crâne (rouge et battante les 10 dernières s).
local plate = Instance.new("Frame")
plate.Name = "Timer"
plate.AnchorPoint = Vector2.new(0.5, 0)
plate.Position = UDim2.fromScale(0.5, 0)
plate.Size = UDim2.new(0.3, 0, 1, 0)
plate.BackgroundColor3 = Color3.new(1, 1, 1)
plate.Parent = infoRow
local plateLimit = Instance.new("UISizeConstraint")
plateLimit.MinSize = Vector2.new(112, 0)
plateLimit.MaxSize = Vector2.new(140, math.huge)
plateLimit.Parent = plate
corner(plate, UDim.new(1, 0))
local plateStroke = Instance.new("UIStroke")
plateStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
plateStroke.Thickness = 2
plateStroke.Color = GOLD
plateStroke.Parent = plate
local plateGradient = Instance.new("UIGradient")
plateGradient.Rotation = 90
plateGradient.Color = ColorSequence.new(Color3.fromRGB(70, 52, 118), Color3.fromRGB(26, 18, 48))
plateGradient.Parent = plate
local hourglass = Icons.ui("time", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.04, 0.5),
	Size = UDim2.fromScale(1.35, 1.35),
	SizeConstraint = Enum.SizeConstraint.RelativeYY,
	ZIndex = 2,
})
hourglass.Parent = plate
local timerLabel = text(plate, {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.fromScale(0.9, 0.5),
	Size = UDim2.fromScale(0.72, 0.78),
	TextScaled = true,
	Text = "00:00",
})

local bossTrack = Instance.new("Frame")
bossTrack.Name = "NextBoss"
bossTrack.AnchorPoint = Vector2.new(0.5, 0)
bossTrack.Position = UDim2.new(0.5, 0, 1, 6)
bossTrack.Size = UDim2.new(0.82, 0, 0, 8)
bossTrack.BackgroundColor3 = Color3.fromRGB(20, 12, 30)
bossTrack.Parent = plate
corner(bossTrack, UDim.new(1, 0))
local bossTrackStroke = Instance.new("UIStroke")
bossTrackStroke.Thickness = 1.5
bossTrackStroke.Color = DARK
bossTrackStroke.Parent = bossTrack
local bossProgress = Instance.new("Frame")
bossProgress.Size = UDim2.fromScale(0, 1)
bossProgress.BackgroundColor3 = Color3.new(1, 1, 1)
bossProgress.Parent = bossTrack
corner(bossProgress, UDim.new(1, 0))
local bossProgressGradient = Instance.new("UIGradient")
bossProgressGradient.Color = ColorSequence.new(Color3.fromRGB(255, 200, 80), Color3.fromRGB(240, 70, 50))
bossProgressGradient.Parent = bossProgress
local bossSkull = Icons.ui("skull", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(1, 0.5),
	Size = UDim2.fromOffset(22, 22),
	ZIndex = 2,
})
bossSkull.Parent = bossTrack
local skullScale = Instance.new("UIScale")
skullScale.Parent = bossSkull
local bossWarning = false -- moins de 10 s avant le boss : le crâne bat
-- Compteur : icône + nombre, collé au bord gauche ou droit de la ligne
local function counter(iconName: string, right: boolean, color: Color3): TextLabel
	local holder = Instance.new("Frame")
	holder.AnchorPoint = Vector2.new(if right then 1 else 0, 0)
	holder.Position = UDim2.fromScale(if right then 1 else 0, 0)
	holder.Size = UDim2.fromScale(0.33, 1)
	holder.BackgroundTransparency = 1
	holder.Parent = infoRow
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = if right then Enum.HorizontalAlignment.Right else Enum.HorizontalAlignment.Left
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = holder
	local icon = Icons.ui(iconName, { Size = UDim2.fromOffset(26, 26), LayoutOrder = 1 })
	icon.Parent = holder
	return text(holder, {
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 0.8, 0),
		TextScaled = true,
		TextColor3 = color,
		Text = "0",
	})
end
local killsLabel = counter("skull", false, Color3.new(1, 1, 1))
local coinsLabel = counter("coins", true, GOLD)
local coinScale = Instance.new("UIScale")
coinScale.Parent = coinsLabel

-- Heures des boss (boss final compris), dans l'ordre
local bossTimes = table.clone(runCfg.BossTimes)
table.insert(bossTimes, runCfg.Duration)
table.sort(bossTimes)

local function refreshTimer()
	local t = workspace:GetAttribute("RunTime") or 0
	timerLabel.Text = formatTime(t)
	-- Jauge : du boss précédent (ou du début) au prochain
	local previous, nextBoss = 0, nil
	for _, bossTime in bossTimes do
		if bossTime > t then
			nextBoss = bossTime
			break
		end
		previous = bossTime
	end
	bossTrack.Visible = nextBoss ~= nil
	local warn = false
	if nextBoss then
		local ratio = math.clamp((t - previous) / (nextBoss - previous), 0, 1)
		if t < 1 or ratio < bossProgress.Size.X.Scale then
			bossProgress.Size = UDim2.fromScale(ratio, 1) -- nouvelle partie / nouveau cycle : sans animation
		else
			TweenService:Create(bossProgress, TweenInfo.new(1, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(ratio, 1) }):Play()
		end
		warn = nextBoss - t <= 10
	end
	bossWarning = warn
	timerLabel.TextColor3 = if warn then Color3.fromRGB(255, 120, 100) else Color3.new(1, 1, 1)
	plateStroke.Color = if warn then Color3.fromRGB(255, 90, 70) else GOLD
end
local function refreshKills()
	killsLabel.Text = tostring(workspace:GetAttribute("RunKills") or 0)
end
local shownCoins = 0
local function refreshCoins()
	local coins = player:GetAttribute("RunCoins") or 0
	coinsLabel.Text = tostring(coins)
	if coins > shownCoins then
		coinScale.Scale = 1.3
		TweenService:Create(coinScale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	shownCoins = coins
end
workspace:GetAttributeChangedSignal("RunTime"):Connect(refreshTimer)
workspace:GetAttributeChangedSignal("RunKills"):Connect(refreshKills)
player:GetAttributeChangedSignal("RunCoins"):Connect(refreshCoins)
refreshTimer()
refreshKills()
refreshCoins()

---------------------------------------------------------------------------
-- Barre de vie du boss : en bas au centre (rien sous la barre d'XP)
---------------------------------------------------------------------------

local bossFrame = Instance.new("Frame")
bossFrame.Name = "BossBar"
bossFrame.AnchorPoint = Vector2.new(0.5, 1)
bossFrame.Position = UDim2.new(0.5, 0, 1, -24)
bossFrame.Size = UDim2.new(0.4, 0, 0, 40)
bossFrame.BackgroundTransparency = 1
bossFrame.Visible = false
bossFrame.Parent = gui
local bossLimit = Instance.new("UISizeConstraint")
bossLimit.MaxSize = Vector2.new(460, math.huge)
bossLimit.Parent = bossFrame

local bossName = text(bossFrame, {
	Size = UDim2.new(1, 0, 0, 18),
	TextScaled = true,
	TextColor3 = Color3.fromRGB(255, 120, 110),
	Text = "",
})
local bossTrack = Instance.new("Frame")
bossTrack.Position = UDim2.new(0, 0, 0, 22)
bossTrack.Size = UDim2.new(1, 0, 0, 14)
bossTrack.BackgroundColor3 = Color3.fromRGB(30, 10, 15)
bossTrack.Parent = bossFrame
corner(bossTrack, UDim.new(1, 0))
local bossTrackStroke = Instance.new("UIStroke")
bossTrackStroke.Thickness = 2
bossTrackStroke.Color = DARK
bossTrackStroke.Parent = bossTrack
local bossLag = Instance.new("Frame") -- partie perdue récemment (blanche, rattrape la vraie barre)
bossLag.Size = UDim2.fromScale(1, 1)
bossLag.BackgroundColor3 = Color3.fromRGB(255, 240, 220)
bossLag.Parent = bossTrack
corner(bossLag, UDim.new(1, 0))
local bossFill = Instance.new("Frame")
bossFill.Size = UDim2.fromScale(1, 1)
bossFill.BackgroundColor3 = Color3.fromRGB(220, 40, 60)
bossFill.Parent = bossTrack
corner(bossFill, UDim.new(1, 0))
local bossGradient = Instance.new("UIGradient")
bossGradient.Color = ColorSequence.new(Color3.fromRGB(255, 90, 90), Color3.fromRGB(170, 20, 50))
bossGradient.Rotation = 90
bossGradient.Parent = bossFill

local function refreshBoss()
	local name = workspace:GetAttribute("BossName")
	local maxHealth = workspace:GetAttribute("BossMaxHealth")
	local health = workspace:GetAttribute("BossHealth")
	if type(name) ~= "string" or type(maxHealth) ~= "number" or type(health) ~= "number" then
		bossFrame.Visible = false
		return
	end
	bossFrame.Visible = true
	bossName.Text = name
	local ratio = math.clamp(health / math.max(maxHealth, 1), 0, 1)
	bossFill.Size = UDim2.fromScale(ratio, 1)
	TweenService:Create(bossLag, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.15), {
		Size = UDim2.fromScale(ratio, 1),
	}):Play()
end
for _, name in { "BossName", "BossMaxHealth", "BossHealth" } do
	workspace:GetAttributeChangedSignal(name):Connect(refreshBoss)
end
refreshBoss()

---------------------------------------------------------------------------
-- Bandeaux d'annonce
---------------------------------------------------------------------------

local ANNOUNCE_COLORS = {
	horde = Color3.fromRGB(255, 150, 60),
	boss = Color3.fromRGB(255, 80, 80),
	king = GOLD,
	chest = GOLD,
	revive = Color3.fromRGB(140, 255, 170),
}

local banner = text(gui, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.36),
	Size = UDim2.new(0.9, 0, 0, 54),
	TextScaled = true,
	Text = "",
	Visible = false,
	ZIndex = 5,
})
local bannerLimit = Instance.new("UITextSizeConstraint")
bannerLimit.MaxTextSize = 46
bannerLimit.Parent = banner
local bannerScale = Instance.new("UIScale")
bannerScale.Parent = banner
local bannerToken = 0

announceRemote.OnClientEvent:Connect(function(message: string, kind: string)
	Trace.mark("annonce : " .. message)
	bannerToken += 1
	local token = bannerToken
	banner.Text = message
	banner.TextColor3 = ANNOUNCE_COLORS[kind] or Color3.new(1, 1, 1)
	banner.TextTransparency = 0
	banner.Visible = true
	bannerScale.Scale = 1.6
	TweenService:Create(bannerScale, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	if kind == "boss" or kind == "king" then
		local camera = workspace.CurrentCamera
		camera:SetAttribute("ShakeUntil", os.clock() + 0.6)
		camera:SetAttribute("ShakeStrength", 0.8)
	end
	task.delay(2.4, function()
		if token ~= bannerToken then
			return
		end
		local fade = TweenService:Create(banner, TweenInfo.new(0.4), { TextTransparency = 1 })
		fade:Play()
		fade.Completed:Once(function()
			if token == bannerToken then
				banner.Visible = false
			end
		end)
	end)
end)

---------------------------------------------------------------------------
-- Vie : barre sous le personnage, bord rouge quand touché / presque mort
---------------------------------------------------------------------------

-- Bord rouge : 4 bandes en dégradé (opaques au bord de l'écran, transparentes vers le centre).
-- ScreenGui à part qui ignore les zones sûres (encoche) : sinon il reste un trou à gauche et
-- à droite sur téléphone. Pas de CanvasGroup : certains téléphones ignorent sa transparence
-- (le bord restait rouge en permanence) ; la transparence est posée sur chaque bande.
local vignetteGui = Instance.new("ScreenGui")
vignetteGui.Name = "HurtVignette"
vignetteGui.ResetOnSpawn = false
vignetteGui.IgnoreGuiInset = true
vignetteGui.ScreenInsets = Enum.ScreenInsets.None
vignetteGui.DisplayOrder = 4
vignetteGui.Enabled = false
vignetteGui.Parent = player.PlayerGui
local EDGE = 0.16 -- épaisseur des bandes (part de l'écran)
local bands: { Frame } = {}
for _, side in {
	{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(1, EDGE), rot = 90 },
	{ pos = UDim2.fromScale(0, 1 - EDGE), size = UDim2.fromScale(1, EDGE), rot = -90 },
	{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(EDGE * 0.6, 1), rot = 0 },
	{ pos = UDim2.fromScale(1 - EDGE * 0.6, 0), size = UDim2.fromScale(EDGE * 0.6, 1), rot = 180 },
} do
	local band = Instance.new("Frame")
	band.Position = side.pos
	band.Size = side.size
	band.BorderSizePixel = 0
	band.BackgroundColor3 = Color3.fromRGB(220, 20, 30)
	band.BackgroundTransparency = 1
	band.Parent = vignetteGui
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = side.rot
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = band
	table.insert(bands, band)
end
local shownVignette = 1

local hurtFlash = 0 -- intensité du flash de coup (décroît)

local billboard = Instance.new("BillboardGui")
billboard.Name = "HealthBar"
billboard.Size = UDim2.fromOffset(70, 10)
billboard.StudsOffsetWorldSpace = Vector3.new(0, -3.6, 0)
billboard.AlwaysOnTop = true
billboard.LightInfluence = 0
billboard.ResetOnSpawn = false
billboard.Parent = player.PlayerGui -- (une BillboardGui ne s'affiche pas dans une ScreenGui)
local hpTrack = Instance.new("Frame")
hpTrack.Size = UDim2.fromScale(1, 1)
hpTrack.BackgroundColor3 = Color3.fromRGB(25, 10, 15)
hpTrack.Parent = billboard
corner(hpTrack, UDim.new(1, 0))
local hpStroke = Instance.new("UIStroke")
hpStroke.Thickness = 1.5
hpStroke.Color = DARK
hpStroke.Parent = hpTrack
local hpFill = Instance.new("Frame")
hpFill.Size = UDim2.fromScale(1, 1)
hpFill.BackgroundColor3 = Color3.fromRGB(90, 230, 90)
hpFill.Parent = hpTrack
corner(hpFill, UDim.new(1, 0))

local lastHealth = player:GetAttribute("Health") or 100

local function refreshHealth()
	local health = player:GetAttribute("Health") or 0
	local maxHealth = player:GetAttribute("MaxHealth") or 100
	local ratio = math.clamp(health / math.max(maxHealth, 1), 0, 1)
	TweenService:Create(hpFill, TweenInfo.new(0.12), { Size = UDim2.fromScale(ratio, 1) }):Play()
	hpFill.BackgroundColor3 = if ratio > 0.5
		then Color3.fromRGB(90, 230, 90)
		elseif ratio > 0.25 then Color3.fromRGB(240, 200, 60)
		else Color3.fromRGB(235, 60, 50)
	if health < lastHealth - 0.5 then
		hurtFlash = 1
	end
	lastHealth = health
end
player:GetAttributeChangedSignal("Health"):Connect(refreshHealth)
player:GetAttributeChangedSignal("MaxHealth"):Connect(refreshHealth)
refreshHealth()

local function attachBillboard()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	billboard.Adornee = root
end
player.CharacterAdded:Connect(function(character)
	character:WaitForChild("HumanoidRootPart", 10)
	attachBillboard()
end)
attachBillboard()

Trace.connect(RunService.RenderStepped, "Partie RenderStepped", function(dt)
	local health = player:GetAttribute("Health") or 0
	local maxHealth = player:GetAttribute("MaxHealth") or 100
	local dead = player:GetAttribute("Dead") == true
	billboard.Enabled = not dead and workspace:GetAttribute("RunState") == "playing"
	-- Bord rouge : flash à chaque coup, battement quand il reste moins de 30 % des PV
	hurtFlash = math.max(0, hurtFlash - dt * 3)
	local low = 0
	skullScale.Scale = if bossWarning then 1.15 + 0.2 * math.sin(os.clock() * 10) else 1
	local hasHealth = player:GetAttribute("Health") ~= nil -- pas encore publié au démarrage
	if hasHealth and not dead and health / math.max(maxHealth, 1) < 0.3 then
		low = 0.25 + 0.15 * math.sin(os.clock() * 5)
	end
	local transparency = 1 - math.max(hurtFlash * 0.75, low)
	transparency = math.round(transparency * 50) / 50 -- n'écrit que quand ça change vraiment
	if transparency ~= shownVignette then
		shownVignette = transparency
		vignetteGui.Enabled = transparency < 1
		for _, band in bands do
			band.BackgroundTransparency = transparency
		end
	end
	-- Infos cachées sous les cartes / le coffre (le titre des cartes prend leur place)
	infoRow.Visible = (player:GetAttribute("UpgradeChoices") or "") == "" and (player:GetAttribute("ChestRewards") or "") == ""
end)

Trace.done("Init Interface partie", initStart)
