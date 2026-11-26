-- Détection des blocages côté client + panneau de log à l'écran (fait pour être pris en
-- capture d'écran sur mobile, où la console n'est pas pratique).
--
-- Détecte :
--   * une image qui dure plus de FRAME_HITCH (le jeu gèle) ;
--   * une coupure de l'état des ennemis venant du serveur (plus de STATE_GAP sans paquet) ;
--   * les blocages du serveur (envoyés par HitchMonitor.server.luau) ;
--   * le chargement des assets du jeu (préchargés et chronométrés).
--
-- Panneau : bouton « LOG » en haut à droite (avec le nombre de blocages). Pages :
--   1. Résumé : appareil, FPS, mémoire, réseau, graphe des 90 premières secondes ;
--   2. Démarrage : tout ce qui s'est passé pendant les 30 premières secondes ;
--   3+. Un blocage par page, avec les événements des 2 s qui précèdent ;
--   dernière : le journal récent.
-- Chaque blocage est aussi écrit dans la console (F9) et envoyé au serveur.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")

local Trace = require(ReplicatedStorage.Shared.Trace)

local FRAME_HITCH = 0.25 -- s
local STATE_GAP = 0.6 -- s sans état ennemi (le serveur en envoie ~12 par seconde)
local STARTUP_WINDOW = 30 -- s de suivi du démarrage
local GRAPH_SECONDS = 90 -- durée couverte par le graphe
local LOOKBACK = 2 -- s d'événements joints à un rapport
local MAX_HITCHES = 40

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local reportRemote = remotes:WaitForChild("HitchReport") :: RemoteEvent
local stateRemote = remotes:WaitForChild("EnemyState") :: RemoteEvent

Trace.mark("HitchMonitor prêt")

---------------------------------------------------------------------------
-- Mesures
---------------------------------------------------------------------------

type Hitch = { side: string, kind: string, at: number, duration: number, lines: { string } }

local hitches: { Hitch } = {}
local worst = 0
local peakQueue = 0
local startupLines: { string }? = nil -- figé à la fin des 30 premières secondes

-- Par seconde de session : pire image (s) et nombre d'images
local secondWorst: { number } = {}
local secondFrames: { number } = {}

local function memoryMb(): number
	local ok, mb = pcall(function()
		return Stats:GetTotalMemoryUsageMb()
	end)
	return if ok then mb else -1
end

local function context(): string
	return string.format(
		"assets en attente %d | mémoire %.0f Mo | Lua %.0f Mo | réception %.0f kB/s | ping %.0f ms",
		ContentProvider.RequestQueueSize,
		memoryMb(),
		gcinfo() / 1024,
		Stats.DataReceiveKbps,
		player:GetNetworkPing() * 1000
	)
end

local onHitch: (Hitch) -> () = function() end -- branché sur l'interface plus bas

local function addHitch(h: Hitch)
	table.insert(hitches, h)
	if #hitches > MAX_HITCHES then
		table.remove(hitches, 1)
	end
	if h.side == "client" then
		worst = math.max(worst, h.duration)
	end
	onHitch(h)
end

-- Photo de l'état du moteur, prise toutes les SNAPSHOT_PERIOD s : un blocage sans aucun
-- événement Lua vient du moteur (rendu, mémoire, textures…) ; comparer la photo d'avant et
-- celle d'après montre ce qui a bougé (mémoire par catégorie, nombre d'instances).
local SNAPSHOT_PERIOD = 0.5
local MEMORY_TAGS = Enum.DeveloperMemoryTag:GetEnumItems()

local function statOr(name: string): number?
	local ok, v = pcall(function()
		return (Stats :: any)[name]
	end)
	return if ok and type(v) == "number" then v else nil
end

local function snapshot(): string
	local tags = {}
	for _, tag in MEMORY_TAGS do
		local ok, mb = pcall(function()
			return Stats:GetMemoryUsageMbForTag(tag)
		end)
		if ok and mb >= 5 then
			table.insert(tags, { name = tag.Name, mb = mb })
		end
	end
	table.sort(tags, function(a, b)
		return a.mb > b.mb
	end)
	local parts = {}
	for i = 1, math.min(5, #tags) do
		table.insert(parts, string.format("%s %.0f", tags[i].name, tags[i].mb))
	end
	local line = string.format(
		"mém %.0f Mo (%s) | instances %d | parts %d",
		memoryMb(),
		table.concat(parts, ", "),
		Stats.InstanceCount,
		Stats.PrimitivesCount
	)
	-- Position du joueur : un gel lié à ce qui apparaît à l'écran dépend de l'endroit
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local p = root.Position
		line ..= string.format(" | joueur (%.0f, %.0f) à %.0f du centre", p.X, p.Z, Vector2.new(p.X, p.Z).Magnitude)
	end
	local cpu, gpu = statOr("RenderCPUFrameTime"), statOr("RenderGPUFrameTime")
	if cpu and gpu and cpu + gpu > 0 then -- (0 quand Roblox ne les mesure pas)
		line ..= string.format(" | rendu CPU %.0f ms GPU %.0f ms", cpu, gpu)
	end
	return line
end

local lastSnapshot = { t = os.clock(), text = snapshot() }
task.spawn(function()
	while true do
		task.wait(SNAPSHOT_PERIOD)
		lastSnapshot = { t = os.clock(), text = snapshot() }
	end
end)

-- Journal : mémoire et instances toutes les 5 s, seulement si elles ont bougé
task.spawn(function()
	local lastMem, lastCount = memoryMb(), Stats.InstanceCount
	while true do
		task.wait(5)
		local mem, count = memoryMb(), Stats.InstanceCount
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local p = root.Position
			Trace.mark(string.format("joueur (%.0f, %.0f) à %.0f du centre", p.X, p.Z, Vector2.new(p.X, p.Z).Magnitude))
		end
		if math.abs(mem - lastMem) >= 20 or math.abs(count - lastCount) >= 300 then
			Trace.mark(string.format("mémoire %.0f Mo (%+.0f), instances %d (%+d)", mem, mem - lastMem, count, count - lastCount))
			lastMem, lastCount = mem, count
		end
	end
end)

local function report(kind: string, startT: number, endT: number)
	local duration = endT - startT
	local lines = {
		"  " .. context(),
		string.format("  avant (%.1f s plus tôt) : %s", endT - lastSnapshot.t, lastSnapshot.text),
		"  après : " .. snapshot(),
		"  événements des " .. LOOKBACK .. " s précédentes :",
	}
	local events = Trace.between(startT - LOOKBACK, endT)
	if #events == 0 then
		table.insert(lines, "    (aucun)")
	end
	for _, e in events do
		table.insert(lines, "  " .. Trace.format(e))
	end
	local header = string.format("%s de %.2f s à %.1f s", kind, duration, Trace.since(startT))
	local text = "[Blocage client] " .. header .. "\n" .. table.concat(lines, "\n")
	warn(text)
	reportRemote:FireServer(text)
	addHitch({ side = "client", kind = kind, at = Trace.since(startT), duration = duration, lines = lines })
end

-- Gel d'image : écart anormal entre deux Heartbeat ; statistiques par seconde
local lastFrame = os.clock()
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	local gap = now - lastFrame
	if gap >= FRAME_HITCH then
		report("image gelée", lastFrame, now)
	end
	lastFrame = now
	local second = math.floor(Trace.since(now)) + 1
	if second <= GRAPH_SECONDS then
		secondWorst[second] = math.max(secondWorst[second] or 0, gap)
		secondFrames[second] = (secondFrames[second] or 0) + 1
	end
end)

-- Coupure de l'état serveur : signalée quand le flux reprend (on connaît alors la durée)
local lastState: number? = nil
stateRemote.OnClientEvent:Connect(function()
	local now = os.clock()
	if lastState and now - lastState >= STATE_GAP then
		report("état ennemis interrompu", lastState, now)
	end
	lastState = now
end)
stateRemote.OnClientEvent:Once(function()
	Trace.mark("premier état ennemis reçu")
end)

-- Blocages du serveur (texte déjà formaté, première ligne = titre)
reportRemote.OnClientEvent:Connect(function(text: string, duration: number, at: number)
	if type(text) ~= "string" then
		return
	end
	local lines = string.split(text, "\n")
	table.remove(lines, 1)
	addHitch({ side = "serveur", kind = "serveur gelé (heure serveur)", at = at or 0, duration = duration or 0, lines = lines })
end)

task.spawn(function()
	local character = player.Character or player.CharacterAdded:Wait()
	Trace.mark("personnage chargé (" .. character.Name .. ")")
end)

-- Assets lents : sur mobile, un asset arrivait ~18 s après les autres, juste avant un gel de
-- 3,6 s. On relève tous les assets utilisés par les objets du jeu (y compris l'avatar,
-- le ciel par défaut, les animations…) et on note quand chacun change d'état.
local ASSET_PROPS: { [string]: { string } } = {
	Decal = { "Texture" },
	Texture = { "Texture" },
	SpecialMesh = { "MeshId", "TextureId" },
	FileMesh = { "MeshId", "TextureId" },
	MeshPart = { "MeshId", "TextureID" },
	ImageLabel = { "Image" },
	ImageButton = { "Image" },
	Sound = { "SoundId" },
	Animation = { "AnimationId" },
	ParticleEmitter = { "Texture" },
	Beam = { "Texture" },
	Trail = { "Texture" },
	Shirt = { "ShirtTemplate" },
	Pants = { "PantsTemplate" },
	ShirtGraphic = { "Graphic" },
	Sky = { "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp", "SunTextureId", "MoonTextureId" },
	MaterialVariant = { "ColorMap", "NormalMap", "RoughnessMap", "MetalnessMap" },
	SurfaceAppearance = { "ColorMap", "NormalMap", "RoughnessMap", "MetalnessMap" },
}
local watched: { [string]: { name: string, status: Enum.AssetFetchStatus? } } = {}
local LATE_MARKS_MAX = 40
local lateMarks = 0

local function shortName(inst: Instance): string
	local parent = inst.Parent
	return if parent then parent.Name .. "." .. inst.Name else inst.Name
end

local function scanAssets()
	local roots = { workspace, game:GetService("Lighting"), game:GetService("MaterialService"), player }
	for _, rootInst in roots do
		for _, inst in rootInst:GetDescendants() do
			local props = ASSET_PROPS[inst.ClassName]
			if props then
				for _, prop in props do
					local ok, id = pcall(function()
						return (inst :: any)[prop]
					end)
					if ok and type(id) == "string" and id ~= "" and not watched[id] then
						watched[id] = { name = shortName(inst) .. "." .. prop, status = nil }
					end
				end
			end
		end
	end
end

task.spawn(function()
	task.wait(3) -- après la vague du démarrage : ne restent que les assets lents
	local nextScan = 0
	while Trace.since() < 90 do
		if Trace.since() >= nextScan then
			scanAssets()
			nextScan = Trace.since() + 3
		end
		for id, w in watched do
			local ok, status = pcall(function()
				return ContentProvider:GetAssetFetchStatus(id)
			end)
			if ok and status ~= w.status then
				local previous = w.status
				w.status = status
				-- Premier relevé : on ne note que ce qui est encore en chargement
				local first = previous == nil
				local interesting = if first then status == Enum.AssetFetchStatus.Loading else status ~= Enum.AssetFetchStatus.None
				if interesting and lateMarks < LATE_MARKS_MAX then
					lateMarks += 1
					Trace.mark(string.format("asset %s : %s (%s)", status.Name, w.name, id))
				end
			end
		end
		task.wait(0.25)
	end
end)

-- Démarrage : file de chargement des assets
task.spawn(function()
	local lastQueue = -1
	while Trace.since() < STARTUP_WINDOW do
		local q = ContentProvider.RequestQueueSize
		peakQueue = math.max(peakQueue, q)
		if q ~= lastQueue then
			Trace.mark("assets en attente : " .. q)
			lastQueue = q
		end
		task.wait(0.25)
	end
	local lines = {}
	for _, e in Trace.between(Trace.startClock, Trace.startClock + STARTUP_WINDOW) do
		table.insert(lines, Trace.format(e))
	end
	startupLines = lines
	print(string.format("[Trace client] bilan des %d premières secondes : %d blocage(s), pire %.2f s, pic d'assets en attente %d | %s", STARTUP_WINDOW, #hitches, worst, peakQueue, context()))
end)

-- Chargement des assets du jeu, regroupé par vague d'arrivée (lisible en capture)
task.spawn(function()
	local Config = require(ReplicatedStorage.Shared.Config)
	local ArenaConfig = require(ReplicatedStorage.Shared.ArenaConfig) :: any
	local ids: { [string]: string } = {}
	local meshes: { [string]: boolean } = {}
	local function collect(t: any, path: string)
		for k, v in t do
			if type(v) == "string" and string.find(v, "^rbxassetid://") then
				ids[v] = path .. "." .. tostring(k)
				if k == "MeshId" then
					meshes[v] = true
				end
			elseif type(v) == "table" then
				collect(v, path .. "." .. tostring(k))
			end
		end
	end
	collect(Config.Assets, "Assets")
	collect(Config.Enemy.Textures, "Ennemis")
	collect(ArenaConfig.Ground, "Sol")
	collect(ArenaConfig.Kit, "Kit")
	-- Passer des instances (avec des chaînes, PreloadAsync renvoie de faux échecs) :
	-- SpecialMesh pour les meshes, ImageLabel pour les images
	local list = {}
	local meshCount = 0
	for id in ids do
		if meshes[id] then
			meshCount += 1
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.FileMesh
			mesh.MeshId = id
			table.insert(list, mesh)
		else
			local image = Instance.new("ImageLabel")
			image.Image = id
			table.insert(list, image)
		end
	end
	local t0 = os.clock()
	Trace.mark(string.format("préchargement : %d images + %d meshes", #list - meshCount, meshCount))

	local wave: { string } = {}
	local flushQueued = false
	local function flush()
		flushQueued = false
		if #wave == 0 then
			return
		end
		local names = table.concat(wave, ", ", 1, math.min(#wave, 3))
		Trace.mark(string.format("%d assets arrivés (%s%s)", #wave, names, if #wave > 3 then "…" else ""))
		table.clear(wave)
	end
	local failed = 0
	ContentProvider:PreloadAsync(list, function(id, status)
		if status ~= Enum.AssetFetchStatus.Success then
			failed += 1
			Trace.mark(string.format("ÉCHEC asset %s : %s", ids[id] or id, tostring(status)))
			return
		end
		local name = string.gsub(ids[id] or id, "^%a+%.", "")
		table.insert(wave, name)
		if not flushQueued then
			flushQueued = true
			task.delay(0.1, flush)
		end
	end)
	flush()
	Trace.done(string.format("préchargement terminé (%d échecs)", failed), t0)
end)

---------------------------------------------------------------------------
-- Interface : bouton LOG + panneau à pages
---------------------------------------------------------------------------

local FONT = Enum.Font.RobotoMono
local TEXT = 13
local RED = Color3.fromRGB(255, 90, 80)

local gui = Instance.new("ScreenGui")
gui.Name = "DebugLog"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 100
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
end

local function textButton(parent: Instance, text: string, size: UDim2, position: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Text = text
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
	b.TextColor3 = Color3.new(1, 1, 1)
	b.BackgroundColor3 = Color3.fromRGB(45, 45, 60)
	b.AutoButtonColor = true
	b.Size = size
	b.Position = position
	b.Parent = parent
	corner(b, 8)
	return b
end

-- Bouton d'ouverture, en haut à droite
local openButton = textButton(gui, "LOG", UDim2.fromOffset(64, 30), UDim2.new(1, -12, 0, 62))
openButton.AnchorPoint = Vector2.new(1, 0)
openButton.BackgroundTransparency = 0.25

-- Bandeau d'alerte bref quand un blocage arrive
local toast = Instance.new("TextLabel")
toast.AnchorPoint = Vector2.new(1, 0)
toast.Position = UDim2.new(1, -12, 0, 98)
toast.Size = UDim2.fromOffset(0, 26)
toast.AutomaticSize = Enum.AutomaticSize.X
toast.BackgroundColor3 = Color3.fromRGB(90, 20, 20)
toast.BackgroundTransparency = 0.15
toast.Font = Enum.Font.GothamBold
toast.TextSize = 13
toast.TextColor3 = Color3.new(1, 1, 1)
toast.Visible = false
toast.Parent = gui
corner(toast, 6)
local toastPad = Instance.new("UIPadding")
toastPad.PaddingLeft = UDim.new(0, 8)
toastPad.PaddingRight = UDim.new(0, 8)
toastPad.Parent = toast
local toastUntil = 0

-- Panneau plein écran
local panel = Instance.new("Frame")
panel.Size = UDim2.fromScale(1, 1)
panel.BackgroundColor3 = Color3.fromRGB(8, 8, 14)
panel.BackgroundTransparency = 0
panel.Visible = false
panel.ZIndex = 10
panel.Parent = gui

local safe = Instance.new("Frame") -- marges : encoches et barre Roblox
safe.BackgroundTransparency = 1
safe.Position = UDim2.fromOffset(56, 52)
safe.Size = UDim2.new(1, -112, 1, -64)
safe.ZIndex = 10
safe.Parent = panel

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Size = UDim2.new(1, -200, 0, 30)
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(255, 220, 120)
title.ZIndex = 11
title.Parent = safe

local prevButton = textButton(safe, "<", UDim2.fromOffset(44, 30), UDim2.new(1, -150, 0, 0))
local nextButton = textButton(safe, ">", UDim2.fromOffset(44, 30), UDim2.new(1, -100, 0, 0))
local closeButton = textButton(safe, "X", UDim2.fromOffset(44, 30), UDim2.new(1, -44, 0, 0))
closeButton.BackgroundColor3 = Color3.fromRGB(120, 35, 35)
for _, b in { prevButton, nextButton, closeButton } do
	b.ZIndex = 11
end

local body = Instance.new("ScrollingFrame")
body.Position = UDim2.fromOffset(0, 38)
body.Size = UDim2.new(1, 0, 1, -38)
body.BackgroundTransparency = 1
body.BorderSizePixel = 0
body.ScrollBarThickness = 6
body.CanvasSize = UDim2.new()
body.AutomaticCanvasSize = Enum.AutomaticSize.Y
body.ZIndex = 11
body.Parent = safe
local bodyLayout = Instance.new("UIListLayout")
bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
bodyLayout.Padding = UDim.new(0, 6)
bodyLayout.Parent = body

local order = 0
local function addText(text: string, color: Color3?)
	order += 1
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, -10, 0, 0)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.Font = FONT
	l.TextSize = TEXT
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextColor3 = color or Color3.fromRGB(225, 225, 235)
	l.Text = text
	l.LayoutOrder = order
	l.ZIndex = 12
	l.Parent = body
end

-- Graphe : une barre par seconde = pire image de la seconde (rouge si blocage)
local function addGraph()
	order += 1
	local holder = Instance.new("Frame")
	holder.Size = UDim2.new(1, -10, 0, 110)
	holder.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
	holder.LayoutOrder = order
	holder.ZIndex = 12
	holder.Parent = body
	local maxMs = 1000 -- échelle fixe : les blocages plus longs dépassent (durée écrite au-dessus)
	local seconds = math.min(GRAPH_SECONDS, math.max(#secondWorst, 1))
	for i = 1, seconds do
		local ms = (secondWorst[i] or 0) * 1000
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0, 1)
		bar.Position = UDim2.new((i - 1) / GRAPH_SECONDS, 0, 1, -14)
		bar.Size = UDim2.new(1 / GRAPH_SECONDS, -1, (math.min(ms, maxMs) / maxMs) * (96 / 110), 0)
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = if ms >= FRAME_HITCH * 1000
			then RED
			elseif ms >= 50 then Color3.fromRGB(255, 190, 70)
			else Color3.fromRGB(90, 200, 120)
		bar.ZIndex = 13
		bar.Parent = holder
		if ms >= FRAME_HITCH * 1000 then
			local v = Instance.new("TextLabel")
			v.BackgroundTransparency = 1
			v.AnchorPoint = Vector2.new(0.5, 1)
			-- au-dessus de la barre, ou dans la barre si elle dépasse l'échelle
			v.Position = if ms >= maxMs
				then UDim2.new((i - 0.5) / GRAPH_SECONDS, 0, 0, 28)
				else UDim2.new((i - 0.5) / GRAPH_SECONDS, 0, 1 - ms / maxMs * (96 / 110), -16)
			v.TextColor3 = if ms >= maxMs then Color3.new(1, 1, 1) else RED
			v.Size = UDim2.fromOffset(30, 11)
			v.Font = FONT
			v.TextSize = 10
			v.Text = string.format("%.1f", ms / 1000)
			v.ZIndex = 14
			v.Parent = holder
		end
	end
	for _, tick in { 0, 15, 30, 45, 60, 75, 90 } do
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.AnchorPoint = Vector2.new(0, 1)
		l.Position = UDim2.new(tick / GRAPH_SECONDS, 2, 1, 0)
		l.Size = UDim2.fromOffset(30, 12)
		l.Font = FONT
		l.TextSize = 10
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextColor3 = Color3.fromRGB(150, 150, 170)
		l.Text = tick .. "s"
		l.ZIndex = 13
		l.Parent = holder
	end
	local legend = Instance.new("TextLabel")
	legend.BackgroundTransparency = 1
	legend.Position = UDim2.fromOffset(4, 2)
	legend.Size = UDim2.new(1, -8, 0, 12)
	legend.Font = FONT
	legend.TextSize = 10
	legend.TextXAlignment = Enum.TextXAlignment.Left
	legend.TextColor3 = Color3.fromRGB(170, 170, 190)
	legend.Text = "pire image par seconde (haut = 1 s) — vert < 50 ms, orange < 250 ms, rouge = blocage (durée en s)"
	legend.ZIndex = 13
	legend.Parent = holder
end

local function fpsLine(): string
	local now = math.floor(Trace.since()) -- seconde en cours (incomplète) exclue
	local total, n, minFps = 0, 0, math.huge
	for i = math.max(1, now - 9), now do
		local f = secondFrames[i]
		if f then
			total += f
			n += 1
			minFps = math.min(minFps, f)
		end
	end
	if n == 0 then
		return "FPS (10 dernières s) : —"
	end
	return string.format("FPS (10 dernières s, ou 90 premières) : moyenne %.0f, pire seconde %d", total / n, minFps)
end

local page = 1
local function pageCount(): number
	return 3 + #hitches -- résumé, démarrage, blocages…, journal
end

local function render()
	for _, c in body:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	order = 0
	body.CanvasPosition = Vector2.zero
	local count = pageCount()
	page = math.clamp(page, 1, count)
	local stamp = string.format("session %.0f s", Trace.since())

	if page == 1 then
		title.Text = string.format("Résumé — %s — page 1/%d", stamp, count)
		local cam = workspace.CurrentCamera
		local ok, quality = pcall(function()
			return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Name
		end)
		addText(string.format(
			"Appareil : %s | écran %dx%d | qualité graphique %s",
			if UserInputService.TouchEnabled then "tactile (mobile/tablette)" else "clavier/souris",
			cam and cam.ViewportSize.X or 0,
			cam and cam.ViewportSize.Y or 0,
			if ok then tostring(quality) else "?"
		))
		addText(fpsLine())
		addText(context())
		addText(string.format("Blocages : %d (pire côté client %.2f s) | pic d'assets en attente au démarrage : %d", #hitches, worst, peakQueue),
			if #hitches > 0 then RED else nil)
		addGraph()
		for i, h in hitches do
			addText(string.format("#%d  %6.1f s  %-8s %-24s %.2f s  (page %d)", i, h.at, h.side, h.kind, h.duration, i + 2),
				if h.duration >= 1 then RED else nil)
		end
	elseif page == 2 then
		title.Text = string.format("Démarrage (%d premières s) — page 2/%d", STARTUP_WINDOW, count)
		local lines = startupLines
		if not lines then
			lines = {}
			for _, e in Trace.between(Trace.startClock, os.clock()) do
				table.insert(lines, Trace.format(e))
			end
			table.insert(lines, "  … (en cours, figé à " .. STARTUP_WINDOW .. " s)")
		end
		addText(table.concat(lines, "\n"))
	elseif page < count then
		local i = page - 2
		local h = hitches[i]
		title.Text = string.format("Blocage #%d/%d — %s — page %d/%d", i, #hitches, h.side, page, count)
		addText(string.format("%s de %.2f s à %.1f s", h.kind, h.duration, h.at), RED)
		addText(table.concat(h.lines, "\n"))
	else
		title.Text = string.format("Journal récent — %s — page %d/%d", stamp, count, count)
		local lines = {}
		for _, e in Trace.recent(60) do
			table.insert(lines, Trace.format(e))
		end
		addText(table.concat(lines, "\n"))
	end
end

local function refreshButton()
	openButton.Text = if #hitches > 0 then "LOG " .. #hitches else "LOG"
	openButton.BackgroundColor3 = if #hitches > 0 then Color3.fromRGB(150, 35, 35) else Color3.fromRGB(45, 45, 60)
end

onHitch = function(h: Hitch)
	refreshButton()
	toast.Text = string.format("Blocage %s %.1f s — appuie sur LOG", h.side, h.duration)
	toast.Visible = true
	toastUntil = os.clock() + 5
	if panel.Visible then
		render()
	end
end

openButton.Activated:Connect(function()
	panel.Visible = not panel.Visible
	Trace.mark(if panel.Visible then "panneau LOG ouvert" else "panneau LOG fermé")
	if panel.Visible then
		page = 1
		render()
	end
end)
closeButton.Activated:Connect(function()
	Trace.mark("panneau LOG fermé")
	panel.Visible = false
end)
prevButton.Activated:Connect(function()
	page -= 1
	render()
end)
nextButton.Activated:Connect(function()
	page += 1
	render()
end)

RunService.Heartbeat:Connect(function()
	if toast.Visible and os.clock() > toastUntil then
		toast.Visible = false
	end
end)

-- Test (Studio) : player:SetAttribute("DebugLogPage", n) ouvre le panneau à la page n (0 = fermer)
player:GetAttributeChangedSignal("DebugLogPage"):Connect(function()
	local n = player:GetAttribute("DebugLogPage")
	if type(n) ~= "number" then
		return
	end
	panel.Visible = n > 0
	if n > 0 then
		page = n
		render()
	end
end)
