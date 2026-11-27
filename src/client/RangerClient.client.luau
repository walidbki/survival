-- Kit du Rôdeur, côté client : bouton Marque du chasseur (Q, visée), et effets envoyés par
-- le serveur (Remotes.KitFx, RangerKit.luau) :
--   arrows    (userId, { id, x, z, dx, dz, portée, … }, vitesse) : flèches tirées pendant le tick
--   arrowEnd  ({ id, … })                     : flèches arrêtées (portée, perforation épuisée)
--   arrowTurn ({ id, x, z, dx, dz, … })        : flèches déviées vers une cible marquée
--   trapPlace (userId, id, position) / trapGone (userId, id)
--   trapBoom  (userId, id, position, rayon, réarmé)
--   mark      (idEnnemi, durée ou -1) / unmark (idEnnemi)
--   reset     : nouvelle partie
-- Les flèches sont simulées ici en ligne droite (même vitesse que le serveur) et dessinées
-- avec des pièces réutilisées, déplacées en une fois par image (BulkMoveTo).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local FireballOrbit = require(ReplicatedStorage.Shared.FireballOrbit)
local SpellBar = require(script.Parent.SpellBar)
local DirectionAim = require(script.Parent.DirectionAim)
local EnemyRegistry = require(script.Parent.EnemyRegistry)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local castRemote = remotes:WaitForChild("KitCast") :: RemoteEvent
local fxRemote = remotes:WaitForChild("KitFx") :: RemoteEvent

local cfg = Config.Ranger
local PARK = CFrame.new(0, -200, 0)
local ARROW_Y = 2.6
local GROUND_Y = 0.15

local fxFolder = Instance.new("Folder")
fxFolder.Name = "RangerFx"
fxFolder.Parent = workspace

local function isRanger(): boolean
	return player:GetAttribute("Character") == "ranger"
end

local function paused(): boolean
	return (player:GetAttribute("UpgradeChoices") or "") ~= "" or player:GetAttribute("CharacterPick") == true
		or (player:GetAttribute("ChestRewards") or "") ~= ""
end

local function newPart(name: string, shape: Enum.PartType, size: Vector3, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = PARK
	p.Parent = fxFolder
	return p
end

---------------------------------------------------------------------------
-- Flèches
---------------------------------------------------------------------------

type ArrowFx = {
	shaft: Part,
	head: Part,
	origin: Vector3,
	dir: Vector3,
	start: number,
	range: number,
	speed: number,
}

local arrowPool: { ArrowFx } = {}
local arrows: { [number]: ArrowFx } = {}

local function acquireArrow(): ArrowFx
	local a = table.remove(arrowPool)
	if a then
		return a
	end
	return {
		shaft = newPart("ArrowShaft", Enum.PartType.Block, Vector3.new(0.22, 0.22, 2.6), Color3.fromRGB(150, 100, 55), Enum.Material.SmoothPlastic),
		head = newPart("ArrowHead", Enum.PartType.Block, Vector3.new(0.45, 0.45, 0.45), Color3.fromRGB(140, 240, 255), Enum.Material.Neon),
		origin = Vector3.zero,
		dir = Vector3.zAxis,
		start = 0,
		range = 0,
		speed = 0,
	}
end

local function releaseArrow(id: number)
	local a = arrows[id]
	if a then
		arrows[id] = nil
		a.shaft.CFrame = PARK
		a.head.CFrame = PARK
		table.insert(arrowPool, a)
	end
end

local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}

local function updateArrows(now: number)
	table.clear(moveParts)
	table.clear(moveFrames)
	for id, a in arrows do
		local traveled = math.min((now - a.start) * a.speed, a.range)
		if traveled >= a.range then
			releaseArrow(id)
			continue
		end
		local pos = a.origin + a.dir * traveled + Vector3.new(0, ARROW_Y, 0)
		local frame = CFrame.lookAt(pos, pos + a.dir)
		table.insert(moveParts, a.shaft)
		table.insert(moveFrames, frame)
		table.insert(moveParts, a.head)
		table.insert(moveFrames, frame * CFrame.new(0, 0, -1.4) * CFrame.Angles(0, 0, math.rad(45)))
	end
	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

---------------------------------------------------------------------------
-- Pièges et explosions
---------------------------------------------------------------------------

type TrapFx = { base: Part, spikes: { Part }, fuse: Part }
local traps: { [string]: TrapFx } = {}
local trapPool: { TrapFx } = {}

local function trapKey(userId: number, id: number): string
	return userId .. ":" .. id
end

local function acquireTrap(): TrapFx
	local t = table.remove(trapPool)
	if t then
		return t
	end
	local spikes = {}
	for _ = 1, 5 do
		table.insert(spikes, newPart("TrapSpike", Enum.PartType.Block, Vector3.new(0.35, 0.9, 0.35), Color3.fromRGB(205, 190, 160), Enum.Material.SmoothPlastic))
	end
	return {
		base = newPart("TrapBase", Enum.PartType.Cylinder, Vector3.new(0.5, 2.6, 2.6), Color3.fromRGB(120, 80, 45), Enum.Material.Wood),
		spikes = spikes,
		fuse = newPart("TrapFuse", Enum.PartType.Ball, Vector3.one * 0.5, Color3.fromRGB(255, 200, 80), Enum.Material.Neon),
	}
end

local function placeTrap(t: TrapFx, pos: Vector3)
	local ground = Vector3.new(pos.X, GROUND_Y, pos.Z)
	t.base.CFrame = CFrame.new(ground + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90))
	for i, spike in t.spikes do
		local a = i / #t.spikes * 2 * math.pi
		local offset = if i == #t.spikes then Vector3.zero else Vector3.new(math.cos(a), 0, math.sin(a)) * 0.75
		spike.CFrame = CFrame.new(ground + offset + Vector3.new(0, 0.85, 0)) * CFrame.Angles(0, a, math.rad(45))
	end
	t.fuse.CFrame = CFrame.new(ground + Vector3.new(0.9, 1.1, 0))
end

local function removeTrap(key: string)
	local t = traps[key]
	if t then
		traps[key] = nil
		t.base.CFrame = PARK
		t.fuse.CFrame = PARK
		for _, spike in t.spikes do
			spike.CFrame = PARK
		end
		table.insert(trapPool, t)
	end
end

local boomPool: { Part } = {}
local function explosionFx(pos: Vector3, radius: number)
	local ball = table.remove(boomPool) or newPart("TrapBoom", Enum.PartType.Ball, Vector3.one, Color3.fromRGB(255, 150, 40), Enum.Material.Neon)
	ball.Size = Vector3.one * 2
	ball.CFrame = CFrame.new(pos.X, GROUND_Y + 1, pos.Z)
	ball.Transparency = 0.15
	ball.Color = Color3.fromRGB(255, 170, 60)
	local tween = TweenService:Create(ball, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * radius * 2,
		Transparency = 1,
		Color = Color3.fromRGB(200, 60, 20),
	})
	tween.Completed:Once(function()
		ball.CFrame = PARK
		table.insert(boomPool, ball)
	end)
	tween:Play()
end

---------------------------------------------------------------------------
-- Marques : viseur rouge au-dessus de l'ennemi
---------------------------------------------------------------------------

type MarkFx = { anchor: Part, gui: BillboardGui, untilT: number }
local marks: { [number]: MarkFx } = {}
local markPool: { MarkFx } = {}

local function acquireMark(): MarkFx
	local m = table.remove(markPool)
	if m then
		return m
	end
	local anchor = newPart("MarkAnchor", Enum.PartType.Block, Vector3.one * 0.2, Color3.new(1, 0, 0), Enum.Material.SmoothPlastic)
	anchor.Transparency = 1
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(46, 46)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Adornee = anchor
	gui.Parent = anchor
	local ringFrame = Instance.new("Frame")
	ringFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	ringFrame.Position = UDim2.fromScale(0.5, 0.5)
	ringFrame.Size = UDim2.fromScale(0.7, 0.7)
	ringFrame.BackgroundTransparency = 1
	ringFrame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ringFrame
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = Color3.fromRGB(255, 40, 40)
	stroke.Parent = ringFrame
	for k = 0, 3 do
		local tick = Instance.new("Frame")
		tick.AnchorPoint = Vector2.new(0.5, 0.5)
		tick.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
		tick.BorderSizePixel = 0
		local horizontal = k % 2 == 0
		tick.Size = if horizontal then UDim2.fromOffset(12, 4) else UDim2.fromOffset(4, 12)
		local sx = if k == 0 then 0.06 elseif k == 2 then 0.94 else 0.5
		local sy = if k == 1 then 0.06 elseif k == 3 then 0.94 else 0.5
		tick.Position = UDim2.fromScale(sx, sy)
		tick.Parent = gui
	end
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(8, 8)
	dot.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
	dot.Parent = gui
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot
	return { anchor = anchor, gui = gui, untilT = 0 }
end

local function removeMark(enemyId: number)
	local m = marks[enemyId]
	if m then
		marks[enemyId] = nil
		m.anchor.CFrame = PARK
		m.gui.Enabled = false
		table.insert(markPool, m)
	end
end

---------------------------------------------------------------------------
-- Réception des effets
---------------------------------------------------------------------------

local seenFx: { [string]: boolean } = {}
Trace.connect(fxRemote.OnClientEvent, "Rôdeur KitFx", function(kind: string, ...)
	if not seenFx[kind] then
		seenFx[kind] = true
		Trace.mark("Rôdeur : premier effet « " .. kind .. " »")
	end
	local args = { ... }
	local now = os.clock()
	if kind == "arrows" then
		local list, speed = args[2], args[3]
		for i = 1, #list, 6 do
			local id = list[i]
			releaseArrow(id)
			local a = acquireArrow()
			a.origin = Vector3.new(list[i + 1], 0, list[i + 2])
			a.dir = Vector3.new(list[i + 3], 0, list[i + 4])
			a.range = list[i + 5]
			a.speed = speed
			a.start = now
			arrows[id] = a
		end
	elseif kind == "arrowEnd" then
		for _, id in args[1] do
			releaseArrow(id)
		end
	elseif kind == "arrowTurn" then
		local list = args[1]
		for i = 1, #list, 5 do
			local a = arrows[list[i]]
			if a then
				local newOrigin = Vector3.new(list[i + 1], 0, list[i + 2])
				a.range = math.max(0, a.range - (newOrigin - a.origin).Magnitude)
				a.origin = newOrigin
				a.dir = Vector3.new(list[i + 3], 0, list[i + 4])
				a.start = now
			end
		end
	elseif kind == "trapPlace" then
		local key = trapKey(args[1], args[2])
		removeTrap(key)
		local t = acquireTrap()
		placeTrap(t, args[3])
		traps[key] = t
	elseif kind == "trapGone" then
		removeTrap(trapKey(args[1], args[2]))
	elseif kind == "trapBoom" then
		local key = trapKey(args[1], args[2])
		explosionFx(args[3], args[4])
		if not args[5] then
			removeTrap(key)
		end
	elseif kind == "mark" then
		local enemyId, duration = args[1], args[2]
		local m = marks[enemyId] or acquireMark()
		m.untilT = if duration < 0 then math.huge else now + duration
		m.gui.Enabled = true
		marks[enemyId] = m
	elseif kind == "unmark" then
		removeMark(args[1])
	elseif kind == "reset" then
		for id in arrows do
			releaseArrow(id)
		end
		for key in traps do
			removeTrap(key)
		end
		for id in marks do
			removeMark(id)
		end
	end
end)

---------------------------------------------------------------------------
-- Bouton de la Marque
---------------------------------------------------------------------------

local markButton = SpellBar.createButton({
	name = "MarkButton",
	icon = "ranger:mark",
	key = "Q",
	order = 1,
	stroke = Color3.fromRGB(255, 120, 120),
})

local function remaining(): number
	local readyAt = player:GetAttribute("MarkReadyAt")
	if type(readyAt) ~= "number" then
		return 0
	end
	return math.max(0, readyAt - workspace:GetServerTimeNow())
end

local function markUsable(): boolean
	return isRanger() and player:GetAttribute("MarkUnlocked") == 1 and remaining() <= 0 and not paused()
end

local markAim = DirectionAim.new({
	key = Enum.KeyCode.Q,
	color = Color3.fromRGB(255, 60, 60),
	width = 3,
	length = function()
		return cfg.MarkRange
	end,
	canStart = markUsable,
	onCast = function(direction)
		castRemote:FireServer("mark", direction)
	end,
	onAimChanged = function(on)
		markButton.stroke.Color = if on then Color3.new(1, 1, 1) else Color3.fromRGB(255, 120, 120)
		markButton.scale.Scale = if on then 1.1 else 1
	end,
})
markButton.button.Activated:Connect(function()
	markAim:toggle()
end)

local wasReady = true
Trace.connect(RunService.RenderStepped, "Rôdeur RenderStepped", function()
	local now = os.clock()
	updateArrows(now)

	-- Viseurs au-dessus des ennemis marqués
	for enemyId, m in marks do
		if now >= m.untilT then
			removeMark(enemyId)
			continue
		end
		local top = EnemyRegistry.getTop(enemyId)
		if top then
			m.anchor.CFrame = CFrame.new(top + Vector3.new(0, 1.5, 0))
			m.gui.Enabled = true
		else
			m.gui.Enabled = false
		end
	end

	local ranger = isRanger()
	local markOn = ranger and player:GetAttribute("MarkUnlocked") == 1
	markButton.button.Visible = markOn and not paused()
	if markOn then
		local r = remaining()
		SpellBar.setCooldown(markButton, r / FireballOrbit.getStat(player, "MarkCooldown"), r)
		local ready = r <= 0
		if ready and not wasReady and markButton.button.Visible then
			markButton.scale.Scale = 1.25
			TweenService:Create(markButton.scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		end
		wasReady = ready
	end
end)
