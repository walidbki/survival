-- Affichage des objets au sol : gemmes d'XP, pièces, soin, aimant, coffre.
-- Purement visuel : le serveur (Pickups.luau) décide de tout et envoie les apparitions
-- et les ramassages (Remotes.PickupEvents). Ici : petits objets qui tournent et flottent,
-- qui jaillissent à l'apparition et s'envolent vers le joueur qui les ramasse.
-- Parts réutilisées (pool), déplacées en une fois par BulkMoveTo (guide §3.3, §4.3).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)
local Icons = require(script.Parent.Icons)

local cfg = Config.Pickups
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PickupEvents") :: RemoteEvent
local localPlayer = Players.LocalPlayer

local KIND_GEM, KIND_COIN, KIND_HEAL, KIND_MAGNET, KIND_CHEST = 1, 2, 3, 4, 5
local SPAWN_TIME = 0.35 -- jaillissement
local FLY_TIME = 0.28 -- vol vers le joueur (objet ramassé à portée)
local FLY_SPEED = 90 -- au-delà de ~25 studs, le vol s'allonge (gemmes aspirées de loin)
local FLY_TIME_MAX = 0.9
local FAR_RADIUS = 110 -- au-delà : mis à jour une image sur FAR_INTERVAL
local FAR_INTERVAL = 4
local PARK = CFrame.new(0, -300, 0)

local folder = Instance.new("Folder")
folder.Name = "PickupVisuals"
folder.Parent = workspace

type Item = {
	id: number,
	kind: number,
	part: BasePart,
	model: Model?, -- coffre (plusieurs pièces)
	position: Vector3, -- au sol
	height: number, -- hauteur de flottement
	phase: number,
	spawnAt: number,
	flying: boolean,
	flyStart: number,
	flyFrom: Vector3,
	flyTo: Player?,
	flyTime: number,
}

local items: { [number]: Item } = {}
-- Premières apparitions notées dans le journal (HitchMonitor) : un gel sur téléphone peut venir
-- d'un élément affiché pour la première fois
local seenKinds: { [number]: boolean } = {}
local flying: { Item } = {}
local pools: { [number]: { BasePart } } = { {}, {}, {}, {} }

local function basePart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARK
	return part
end

local function iconBillboard(part: BasePart, iconName: string, size: number)
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(size, size)
	billboard.LightInfluence = 0
	billboard.Adornee = part
	billboard.Parent = part
	local icon = Icons.ui(iconName, { Size = UDim2.fromScale(1, 1), ZIndex = 2 })
	icon.Parent = billboard
	-- Halo derrière l'icône
	local glow = Instance.new("ImageLabel")
	glow.BackgroundTransparency = 1
	glow.Image = Config.Assets.Fx.Flash
	glow.ImageTransparency = 0.45
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.fromScale(1.8, 1.8)
	glow.ZIndex = 1
	glow.Parent = billboard
	return glow
end

local function createPart(kind: number): BasePart
	if kind == KIND_GEM then
		local part = basePart("Gem")
		part.Material = Enum.Material.Neon
		part.Transparency = 0.05
		return part
	elseif kind == KIND_COIN then
		local part = basePart("Coin")
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(0.25, 1.4, 1.4)
		-- SmoothPlastic, pas Metal + reflet : sur téléphone, un matériau utilisé pour la première
		-- fois en pleine partie peut figer l'image le temps de charger ses textures
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.fromRGB(255, 200, 50)
		return part
	elseif kind == KIND_HEAL then
		local part = basePart("Heal")
		part.Transparency = 1
		part.Size = Vector3.new(1, 1, 1)
		local glow = iconBillboard(part, "heal", 3)
		glow.ImageColor3 = Color3.fromRGB(120, 255, 140)
		return part
	else
		local part = basePart("Magnet")
		part.Transparency = 1
		part.Size = Vector3.new(1, 1, 1)
		local glow = iconBillboard(part, "magnet", 3)
		glow.ImageColor3 = Color3.fromRGB(120, 180, 255)
		return part
	end
end

-- Coffre : caisse en bois cerclée d'or, colonne de lumière
local function createChest(position: Vector3): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "Chest"
	local body = basePart("Body")
	body.Size = Vector3.new(3, 1.8, 2)
	body.Material = Enum.Material.SmoothPlastic -- (voir la pièce : pas de nouveau matériau)
	body.Color = Color3.fromRGB(130, 75, 35)
	body.CFrame = CFrame.new(position + Vector3.new(0, 0.9, 0))
	body.Parent = model
	local lid = basePart("Lid")
	lid.Shape = Enum.PartType.Cylinder
	lid.Size = Vector3.new(3, 2, 2)
	lid.Material = Enum.Material.SmoothPlastic
	lid.Color = Color3.fromRGB(150, 90, 40)
	lid.CFrame = CFrame.new(position + Vector3.new(0, 1.8, 0))
	lid.Parent = model
	for _, x in { -1.1, 0, 1.1 } do
		local band = basePart("Band")
		band.Size = Vector3.new(0.25, 2.9, 2.1)
		band.Material = Enum.Material.Neon
		band.Color = Color3.fromRGB(255, 200, 60)
		band.CFrame = CFrame.new(position + Vector3.new(x, 1.45, 0))
		band.Parent = model
	end
	local beam = Instance.new("ParticleEmitter")
	beam.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	beam.Rate = 12
	beam.Lifetime = NumberRange.new(1, 1.6)
	beam.Speed = NumberRange.new(4, 7)
	beam.SpreadAngle = Vector2.new(12, 12)
	beam.EmissionDirection = Enum.NormalId.Top
	beam.LightEmission = 1
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120))
	beam.Size = NumberSequence.new(0.6, 0)
	beam.Parent = lid
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 100)
	light.Range = 14
	light.Brightness = 2
	light.Parent = body
	model.PrimaryPart = body
	model.Parent = folder
	return model, body
end

local function acquire(kind: number): BasePart
	local pool = pools[kind]
	local part = pool and table.remove(pool)
	if not part then
		part = createPart(kind)
	end
	part.Parent = folder
	return part
end

local function releasePart(kind: number, part: BasePart)
	part.CFrame = PARK
	table.insert(pools[kind], part)
end

local function removeItem(item: Item)
	if item.model then
		item.model:Destroy()
	else
		releasePart(item.kind, item.part)
	end
end

local function spawnItem(id: number, kind: number, x: number, z: number, tier: number, now: number)
	local old = items[id]
	if old then
		items[id] = nil
		removeItem(old)
	end
	if not seenKinds[kind] then
		seenKinds[kind] = true
		Trace.mark("objets : premier objet « " .. tostring(cfg.Kinds[kind]) .. " »")
	end
	local position = Vector3.new(x, 0, z)
	local part: BasePart
	local model: Model? = nil
	local height = 1.2
	if kind == KIND_CHEST then
		model, part = createChest(position)
		height = 0
	else
		part = acquire(kind)
		if kind == KIND_GEM then
			local tierCfg = cfg.GemTiers[tier] or cfg.GemTiers[1]
			part.Size = Vector3.one * tierCfg.Size * 1.2
			part.Color = tierCfg.Color
			height = 1 + tierCfg.Size * 0.5
		elseif kind == KIND_HEAL or kind == KIND_MAGNET then
			height = 2
		end
	end
	items[id] = {
		id = id,
		kind = kind,
		part = part,
		model = model,
		position = position,
		height = height,
		phase = (id * 0.618) % 1 * 2 * math.pi,
		spawnAt = now,
		flying = false,
		flyStart = 0,
		flyFrom = position,
		flyTo = nil,
		flyTime = FLY_TIME,
	}
end

local function clearAll()
	for id, item in items do
		removeItem(item)
		items[id] = nil
	end
	for _, item in flying do
		removeItem(item)
	end
	table.clear(flying)
end

Trace.connect(remote.OnClientEvent, "Objets PickupEvents", function(spawns: { number }, collects: { number }, reset: boolean?)
	local now = os.clock()
	if reset then
		clearAll()
	end
	for i = 1, #spawns, 5 do
		spawnItem(spawns[i], spawns[i + 1], spawns[i + 2], spawns[i + 3], spawns[i + 4], now)
	end
	for i = 1, #collects, 2 do
		local item = items[collects[i]]
		if item then
			items[item.id] = nil
			item.flying = true
			item.flyStart = now
			item.flyFrom = item.part.Position
			item.flyTo = Players:GetPlayerByUserId(collects[i + 1])
			local character = item.flyTo and item.flyTo.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local distance = if root then (root.Position - item.flyFrom).Magnitude else 0
			item.flyTime = math.clamp(distance / FLY_SPEED, FLY_TIME, FLY_TIME_MAX)
			table.insert(flying, item)
		end
	end
end)

---------------------------------------------------------------------------
-- Rendu
---------------------------------------------------------------------------

local parts: { BasePart } = {}
local cframes: { CFrame } = {}
local frameIndex = 0

local function itemCFrame(item: Item, now: number): CFrame
	local t = now - item.spawnAt
	local pos = item.position
	-- Jaillit en arc puis flotte
	local pop = 0
	if t < SPAWN_TIME then
		local a = t / SPAWN_TIME
		pop = 4 * a * (1 - a) * 2.5
	end
	local bob = math.sin(now * 3 + item.phase) * 0.25
	local y = item.height + bob + pop
	local spin = now * 2.5 + item.phase
	if item.kind == KIND_GEM then
		return CFrame.new(pos.X, y, pos.Z) * CFrame.Angles(0, spin, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45))
	elseif item.kind == KIND_COIN then
		return CFrame.new(pos.X, y, pos.Z) * CFrame.Angles(0, spin * 1.5, 0)
	end
	return CFrame.new(pos.X, y, pos.Z)
end

Trace.connect(RunService.RenderStepped, "Objets RenderStepped", function()
	local now = os.clock()
	frameIndex += 1
	table.clear(parts)
	table.clear(cframes)

	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local focus = if root then root.Position else workspace.CurrentCamera.CFrame.Position
	local farSq = FAR_RADIUS * FAR_RADIUS

	for id, item in items do
		if item.model then
			continue -- coffre immobile
		end
		local dx, dz = item.position.X - focus.X, item.position.Z - focus.Z
		if dx * dx + dz * dz > farSq and (frameIndex + id) % FAR_INTERVAL ~= 0 then
			continue
		end
		table.insert(parts, item.part)
		table.insert(cframes, itemCFrame(item, now))
	end

	-- Vol vers le joueur : accélère, petit arc, puis disparaît
	for i = #flying, 1, -1 do
		local item = flying[i]
		local a = (now - item.flyStart) / item.flyTime
		local targetCharacter = item.flyTo and item.flyTo.Character
		local target = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart") :: BasePart?
		if a >= 1 or not target then
			flying[i] = flying[#flying]
			flying[#flying] = nil
			removeItem(item)
			continue
		end
		local eased = a * a
		local pos = item.flyFrom:Lerp(target.Position, eased) + Vector3.new(0, math.sin(a * math.pi) * 2, 0)
		if item.model then
			item.model:PivotTo(CFrame.new(pos))
		else
			table.insert(parts, item.part)
			table.insert(cframes, CFrame.new(pos) * CFrame.Angles(0, now * 12, 0))
		end
	end

	if #parts > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end)

Trace.done("Init Objets au sol", initStart)
