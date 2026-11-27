-- Kit du Chevalier, côté client : boutons Charge (Q, visée) et Bouclier épineux (E),
-- déplacement de la Charge, effets envoyés par le serveur (Remotes.KitFx, KnightKit.luau) :
--   cleave  (userId, origine, regard, portée, arc°)            : arc d'acier
--   charge  (userId, origine, direction, distance, durée)      : le joueur local fonce ; traînée
--   shock   (userId, centre, rayon)                             : onde de choc à l'arrivée
--   fissure (userId, origine, direction, longueur, durée, largeur) : faille de lave (Séisme)
--   shield  (userId, durée)                                     : bulle d'épines autour du joueur
--   fortress(userId, centre, rayon)                             : explosion dorée (Forteresse)
-- Toutes les pièces sont réutilisées (pool), jamais détruites en jeu.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local FireballOrbit = require(ReplicatedStorage.Shared.FireballOrbit)
local SpellBar = require(script.Parent.SpellBar)
local DirectionAim = require(script.Parent.DirectionAim)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local castRemote = remotes:WaitForChild("KitCast") :: RemoteEvent
local fxRemote = remotes:WaitForChild("KitFx") :: RemoteEvent

local cfg = Config.Knight
local PARK = CFrame.new(0, -200, 0)
local STEEL = Color3.fromRGB(235, 240, 255)

local fxFolder = Instance.new("Folder")
fxFolder.Name = "KnightFx"
fxFolder.Parent = workspace

local function isKnight(): boolean
	return player:GetAttribute("Character") == "knight"
end

local function getRoot(p: Player?): BasePart?
	local character = (p or player).Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function paused(): boolean
	return (player:GetAttribute("UpgradeChoices") or "") ~= "" or player:GetAttribute("CharacterPick") == true
		or (player:GetAttribute("ChestRewards") or "") ~= ""
end

---------------------------------------------------------------------------
-- Pool de pièces d'effet
---------------------------------------------------------------------------

local pool: { [string]: { BasePart } } = {}

local function acquire(kind: string, shape: Enum.PartType): Part
	local list = pool[kind]
	local part = list and table.remove(list)
	if part then
		return part :: Part
	end
	local p = Instance.new("Part")
	p.Name = kind
	p.Shape = shape
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.CFrame = PARK
	p.Parent = fxFolder
	return p
end

local function release(kind: string, part: BasePart)
	part.CFrame = PARK
	part.Transparency = 1
	pool[kind] = pool[kind] or {}
	table.insert(pool[kind], part)
end

local function fadeOut(kind: string, part: BasePart, duration: number, goal: { [string]: any }?)
	local props = goal or {}
	props.Transparency = 1
	local tween = TweenService:Create(part, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	tween.Completed:Once(function()
		release(kind, part)
	end)
	tween:Play()
end

local GROUND_Y = 0.15

---------------------------------------------------------------------------
-- Effets
---------------------------------------------------------------------------

-- Arc d'acier : une couronne de lames fines le long de l'arc, qui s'écarte et s'efface
local function cleaveFx(origin: Vector3, look: Vector3, range: number, arcDeg: number)
	local color = STEEL
	local arc = math.rad(arcDeg)
	local segments = math.max(4, math.floor(arcDeg / 12))
	local baseYaw = math.atan2(-look.X, -look.Z)
	local radius = range * 0.7
	for i = 0, segments - 1 do
		local a = baseYaw - arc / 2 + (i + 0.5) / segments * arc
		local dir = Vector3.new(-math.sin(a), 0, -math.cos(a))
		local chord = 2 * radius * math.sin(arc / segments / 2) + 0.3
		local pos = origin + dir * radius + Vector3.new(0, 1.6, 0)
		local part = acquire("Blade", Enum.PartType.Block)
		part.Color = color
		part.Size = Vector3.new(chord, 0.25, range * 0.45)
		part.CFrame = CFrame.lookAt(pos, pos + dir)
		part.Transparency = 0.15
		fadeOut("Blade", part, 0.22, { CFrame = CFrame.lookAt(pos + dir * 1.5, pos + dir * 2.5), Size = Vector3.new(chord * 1.15, 0.1, range * 0.2) })
	end
end

local function ring(center: Vector3, radius: number, color: Color3, duration: number)
	local part = acquire("Ring", Enum.PartType.Cylinder)
	part.Color = color
	part.Size = Vector3.new(0.3, 2, 2)
	part.CFrame = CFrame.new(center.X, GROUND_Y + 0.2, center.Z) * CFrame.Angles(0, 0, math.rad(90))
	part.Transparency = 0.2
	fadeOut("Ring", part, duration, { Size = Vector3.new(0.3, radius * 2, radius * 2) })
end

local function burst(center: Vector3, radius: number, color: Color3, duration: number)
	local part = acquire("Burst", Enum.PartType.Ball)
	part.Color = color
	part.Size = Vector3.one * 2
	part.CFrame = CFrame.new(center.X, GROUND_Y + 1, center.Z)
	part.Transparency = 0.3
	fadeOut("Burst", part, duration, { Size = Vector3.one * radius * 2 })
end

local function fissureFx(origin: Vector3, dir: Vector3, length: number, duration: number, width: number)
	local pieces = math.max(4, math.floor(length / 3))
	for i = 0, pieces - 1 do
		local along = (i + 0.5) / pieces * length
		local jitter = Vector3.new(-dir.Z, 0, dir.X) * ((math.random() - 0.5) * width * 0.4)
		local pos = origin + dir * along + jitter
		local part = acquire("Lava", Enum.PartType.Block)
		part.Color = Color3.fromRGB(255, 110 + math.random(0, 60), 20)
		part.Size = Vector3.new(width * (0.35 + math.random() * 0.3), 0.15, length / pieces * 1.15)
		part.CFrame = CFrame.lookAt(pos, pos + dir) * CFrame.Angles(0, (math.random() - 0.5) * 0.5, 0) + Vector3.new(0, GROUND_Y, 0)
		part.Transparency = 0.05
		task.delay(duration * 0.7, function()
			fadeOut("Lava", part, duration * 0.3)
		end)
	end
end

-- Bulle d'épines soudée au personnage
local shields: { [number]: { bubble: Part, weld: WeldConstraint, untilT: number } } = {}

local function shieldFx(userId: number, duration: number)
	local target = Players:GetPlayerByUserId(userId)
	local root = target and getRoot(target)
	if not root then
		return
	end
	local entry = shields[userId]
	if not entry then
		local bubble = Instance.new("Part")
		bubble.Name = "ThornShield"
		bubble.Shape = Enum.PartType.Ball
		bubble.Size = Vector3.one * 9
		bubble.Material = Enum.Material.ForceField
		bubble.Color = Color3.fromRGB(255, 70, 50)
		bubble.CanCollide = false
		bubble.CanQuery = false
		bubble.CanTouch = false
		bubble.CastShadow = false
		bubble.Massless = true
		bubble.Anchored = false
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = bubble
		weld.Parent = bubble
		entry = { bubble = bubble, weld = weld, untilT = 0 }
		shields[userId] = entry
	end
	local e = entry :: any
	e.bubble.Parent = nil
	e.weld.Part1 = nil
	e.bubble.CFrame = root.CFrame
	e.weld.Part1 = root
	e.bubble.Transparency = 0
	e.bubble.Parent = root.Parent
	e.untilT = os.clock() + duration
end

-- Traînée de la charge : une fine bande au sol qui s'efface
local function chargeTrail(origin: Vector3, dir: Vector3, distance: number, duration: number)
	local center = origin + dir * (distance / 2)
	local part = acquire("Trail", Enum.PartType.Block)
	part.Color = Color3.fromRGB(255, 200, 150)
	part.Size = Vector3.new(cfg.ChargeWidth * 0.6, 0.1, distance)
	part.CFrame = CFrame.lookAt(center, center + dir) + Vector3.new(0, GROUND_Y + 0.1, 0)
	part.Transparency = 0.5
	task.delay(duration, function()
		fadeOut("Trail", part, 0.4)
	end)
end

-- Le joueur local fonce : vitesse imposée le temps de la charge
local function dash(dir: Vector3, distance: number, duration: number)
	local root = getRoot()
	if not root then
		return
	end
	root.CFrame = CFrame.lookAt(root.Position, root.Position + dir)
	local attachment = Instance.new("Attachment")
	attachment.Parent = root
	local velocity = Instance.new("LinearVelocity")
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	velocity.MaxForce = math.huge
	velocity.VectorVelocity = dir * (distance / duration)
	velocity.Parent = root
	task.delay(duration, function()
		velocity:Destroy()
		attachment:Destroy()
		if root.Parent then
			root.AssemblyLinearVelocity = Vector3.zero
		end
	end)
end

local seenFx: { [string]: boolean } = {}
Trace.connect(fxRemote.OnClientEvent, "Chevalier KitFx", function(kind: string, ...)
	if not seenFx[kind] then
		seenFx[kind] = true
		Trace.mark("Chevalier : premier effet « " .. kind .. " »")
	end
	local args = { ... }
	if kind == "cleave" then
		cleaveFx(args[2], args[3], args[4], args[5])
	elseif kind == "charge" then
		local userId, origin, dir, distance, duration = args[1], args[2], args[3], args[4], args[5]
		if userId == player.UserId then
			dash(dir, distance, duration)
		end
		chargeTrail(origin, dir, distance, duration)
	elseif kind == "shock" then
		ring(args[2], args[3], Color3.fromRGB(255, 150, 70), 0.35)
		burst(args[2], args[3] * 0.6, Color3.fromRGB(255, 200, 120), 0.25)
	elseif kind == "fissure" then
		fissureFx(args[2], args[3], args[4], args[5], args[6])
	elseif kind == "shield" then
		shieldFx(args[1], args[2])
	elseif kind == "fortress" then
		burst(args[2], args[3], Color3.fromRGB(255, 215, 90), 0.4)
		ring(args[2], args[3] * 1.2, Color3.fromRGB(255, 240, 170), 0.5)
	end
end)

---------------------------------------------------------------------------
-- Boutons des sorts
---------------------------------------------------------------------------

local chargeButton = SpellBar.createButton({
	name = "ChargeButton",
	icon = "knight:charge",
	key = "Q",
	order = 1,
	stroke = Color3.fromRGB(255, 140, 120),
})
local shieldButton = SpellBar.createButton({
	name = "ShieldButton",
	icon = "knight:thornShield",
	key = "E",
	order = 2,
	stroke = Color3.fromRGB(255, 110, 110),
})

local function remaining(attribute: string): number
	local readyAt = player:GetAttribute(attribute)
	if type(readyAt) ~= "number" then
		return 0
	end
	return math.max(0, readyAt - workspace:GetServerTimeNow())
end

local function chargeUsable(): boolean
	return isKnight() and player:GetAttribute("ChargeUnlocked") == 1 and remaining("ChargeReadyAt") <= 0 and not paused()
end

local chargeAim = DirectionAim.new({
	key = Enum.KeyCode.Q,
	color = Color3.fromRGB(255, 90, 60),
	width = cfg.ChargeWidth,
	length = function()
		return cfg.ChargeDistance
	end,
	canStart = chargeUsable,
	onCast = function(direction)
		castRemote:FireServer("charge", direction)
	end,
	onAimChanged = function(on)
		chargeButton.stroke.Color = if on then Color3.new(1, 1, 1) else Color3.fromRGB(255, 140, 120)
		chargeButton.scale.Scale = if on then 1.1 else 1
	end,
})

local function castShield()
	if isKnight() and player:GetAttribute("ShieldUnlocked") == 1 and remaining("ShieldReadyAt") <= 0 and not paused() then
		castRemote:FireServer("shield")
	end
end

chargeButton.button.Activated:Connect(function()
	chargeAim:toggle()
end)
shieldButton.button.Activated:Connect(castShield)
game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.E and not processed then
		castShield()
	end
end)

local wasReady = { charge = true, shield = true }
local function bounce(sb, key: string, ready: boolean)
	if ready and not wasReady[key] and sb.button.Visible then
		sb.scale.Scale = 1.25
		TweenService:Create(sb.scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	wasReady[key] = ready
end

Trace.connect(RunService.RenderStepped, "Chevalier RenderStepped", function()
	local knight = isKnight()
	local hidden = paused()
	local chargeOn = knight and player:GetAttribute("ChargeUnlocked") == 1
	local shieldOn = knight and player:GetAttribute("ShieldUnlocked") == 1
	chargeButton.button.Visible = chargeOn and not hidden
	shieldButton.button.Visible = shieldOn and not hidden
	if chargeOn then
		local r = remaining("ChargeReadyAt")
		SpellBar.setCooldown(chargeButton, r / FireballOrbit.getStat(player, "ChargeCooldown"), r)
		bounce(chargeButton, "charge", r <= 0)
	end
	if shieldOn then
		local r = remaining("ShieldReadyAt")
		SpellBar.setCooldown(shieldButton, r / FireballOrbit.getStat(player, "ShieldCooldown"), r)
		bounce(shieldButton, "shield", r <= 0)
	end

	-- Bulles des boucliers : pulsation, puis disparition
	local now = os.clock()
	for _, entry in shields do
		if entry.bubble.Parent then
			if now >= entry.untilT then
				entry.weld.Part1 = nil
				entry.bubble.Parent = nil
			else
				entry.bubble.Transparency = 0.15 + 0.15 * math.sin(now * 12)
			end
		end
	end
end)
