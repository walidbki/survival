-- Affichage des projectiles ennemis (Projectiles.luau) et des zones au sol (Hazards.luau).
--
-- Projectiles : le serveur envoie l'apparition (position, vitesse, durée) ; le vol est
-- simulé ici (ligne droite), la disparition sur touche arrive par un événement.
-- Zones : un disque de bordure (taille finale) et un disque intérieur qui grandit pendant
-- l'annonce : quand il touche le bord, ça frappe. Les flaques restent posées, vert acide.
-- Tout est réutilisé (pool), rien n'est répliqué.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local projectileRemote = remotes:WaitForChild("ProjectileEvents") :: RemoteEvent
local hazardRemote = remotes:WaitForChild("HazardEvents") :: RemoteEvent

local PROJECTILE_HEIGHT = 2.2
local BLAST_COLOR = Color3.fromRGB(255, 60, 40)
local POOL_COLOR = Color3.fromRGB(150, 230, 40)
local DISC_HEIGHT = 0.12
local PARK = CFrame.new(0, -300, 0)
local FLAT = CFrame.Angles(0, 0, math.pi / 2) -- cylindre couché : axe X vertical

local folder = Instance.new("Folder")
folder.Name = "HazardVisuals"
folder.Parent = workspace

local function newPart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARK
	part.Parent = folder
	return part
end

---------------------------------------------------------------------------
-- Projectiles
---------------------------------------------------------------------------

-- Crachat : goutte rose-magenta lumineuse (couleur de danger, aucun objet au sol ne l'utilise) étirée dans le
-- sens du vol, contour violet foncé (lisible sur l'herbe), traînée et ombre au sol.
local SHOT_CORE = Color3.fromRGB(255, 40, 170)
local SHOT_RIM = Color3.fromRGB(45, 0, 40)
local SHOT_SCALE = 1.9 -- diamètre de la goutte / rayon de collision
local SHOT_STRETCH = 2.1 -- longueur / largeur

type Shot = { core: Part, coreMesh: SpecialMesh, rim: Part, rimMesh: SpecialMesh, shadow: Part, trail: Trail }
type ProjectileVisual = { shot: Shot, origin: Vector3, velocity: Vector3, born: number, life: number, size: number, trailOn: boolean? }

local projectiles: { [number]: ProjectileVisual } = {}
local projectilePool: { Shot } = {}

local function sphere(part: Part): SpecialMesh
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return mesh
end

local function newShot(): Shot
	local core = newPart("EnemyShot")
	core.Size = Vector3.one
	core.Material = Enum.Material.Neon
	core.Color = SHOT_CORE
	local coreMesh = sphere(core)

	-- Contour : sphère un peu plus grande, foncée et translucide, autour du noyau
	local rim = newPart("EnemyShotRim")
	rim.Size = Vector3.one
	rim.Material = Enum.Material.SmoothPlastic
	rim.Color = SHOT_RIM
	rim.Transparency = 0.3
	local rimMesh = sphere(rim)

	local shadow = newPart("EnemyShotShadow")
	shadow.Shape = Enum.PartType.Cylinder
	shadow.Material = Enum.Material.SmoothPlastic
	shadow.Color = Color3.new(0, 0, 0)
	shadow.Transparency = 0.55

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.35, 0)
	a0.Parent = core
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.35, 0)
	a1.Parent = core
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.3
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(SHOT_CORE, Color3.fromRGB(150, 0, 255))
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.WidthScale = NumberSequence.new(1, 0.2)
	trail.Enabled = false
	trail.Parent = core

	return { core = core, coreMesh = coreMesh, rim = rim, rimMesh = rimMesh, shadow = shadow, trail = trail }
end

local function takeShot(radius: number): (Shot, number)
	local shot = table.remove(projectilePool) or newShot()
	local size = radius * SHOT_SCALE
	shot.core.Transparency = 0
	shot.rim.Transparency = 0.3
	-- Mesh à l'échelle (la Part reste 1x1x1) : X = sens du vol
	shot.coreMesh.Scale = Vector3.new(size * SHOT_STRETCH, size, size)
	shot.rimMesh.Scale = Vector3.new(size * SHOT_STRETCH + 0.5, size + 0.5, size + 0.5)
	shot.shadow.Size = Vector3.new(0.05, size * 1.1, size * 1.1)
	shot.trail.Attachment0.Position = Vector3.new(0, size * 0.4, 0)
	shot.trail.Attachment1.Position = Vector3.new(0, -size * 0.4, 0)
	return shot, size
end

local function parkShot(shot: Shot)
	shot.trail.Enabled = false
	shot.core.CFrame = PARK
	shot.rim.CFrame = PARK
	shot.shadow.CFrame = PARK
	table.insert(projectilePool, shot)
end

local function dropProjectile(id: number, burst: boolean)
	local visual = projectiles[id]
	if not visual then
		return
	end
	projectiles[id] = nil
	local shot = visual.shot
	if burst then
		-- Éclaboussure : la goutte gonfle, s'arrondit et s'efface
		shot.trail.Enabled = false
		shot.shadow.CFrame = PARK
		local s = visual.size * 2.4
		TweenService:Create(shot.coreMesh, TweenInfo.new(0.18), { Scale = Vector3.new(s, s, s) }):Play()
		TweenService:Create(shot.rim, TweenInfo.new(0.18), { Transparency = 1 }):Play()
		local tween = TweenService:Create(shot.core, TweenInfo.new(0.18), { Transparency = 1 })
		tween:Play()
		tween.Completed:Once(function()
			parkShot(shot)
		end)
	else
		parkShot(shot)
	end
end

local function clearProjectiles()
	for id in projectiles do
		dropProjectile(id, false)
	end
end

projectileRemote.OnClientEvent:Connect(function(spawns: { number }, removes: { number }, reset: boolean)
	if reset then
		clearProjectiles()
	end
	local now = os.clock()
	for i = 1, #spawns, 7 do
		local id = spawns[i]
		if projectiles[id] then
			dropProjectile(id, false)
		end
		local origin = Vector3.new(spawns[i + 1], PROJECTILE_HEIGHT, spawns[i + 2])
		local shot, size = takeShot(spawns[i + 6])
		projectiles[id] = {
			shot = shot,
			origin = origin,
			velocity = Vector3.new(spawns[i + 3], 0, spawns[i + 4]),
			born = now,
			life = spawns[i + 5],
			size = size,
		}
		-- traînée allumée après le premier placement (pas de trait depuis la cachette)
	end
	for _, id in removes do
		dropProjectile(id, true)
	end
end)

---------------------------------------------------------------------------
-- Zones au sol
---------------------------------------------------------------------------

type HazardVisual = {
	kind: number, -- 1 explosion annoncée, 2 flaque
	rim: Part,
	fill: Part,
	position: Vector3,
	radius: number,
	born: number,
	telegraph: number,
}

local hazards: { [number]: HazardVisual } = {}
local discPool: { Part } = {}

local function takeDisc(): Part
	local part = table.remove(discPool)
	if not part then
		part = newPart("HazardDisc")
		part.Shape = Enum.PartType.Cylinder
	end
	part.Transparency = 0
	return part
end

local function dropDisc(part: Part)
	part.CFrame = PARK
	table.insert(discPool, part)
end

local function setDisc(part: Part, position: Vector3, radius: number, y: number)
	part.Size = Vector3.new(DISC_HEIGHT, math.max(radius, 0.05) * 2, math.max(radius, 0.05) * 2)
	part.CFrame = CFrame.new(position.X, y, position.Z) * FLAT
end

local function removeHazard(id: number, exploded: boolean)
	local h = hazards[id]
	if not h then
		return
	end
	hazards[id] = nil
	if exploded then
		-- Onde : le disque plein s'élargit un peu et s'efface vite
		local rim, fill = h.rim, h.fill
		dropDisc(rim)
		fill.Material = Enum.Material.Neon
		fill.Color = Color3.fromRGB(255, 200, 120)
		fill.Transparency = 0.2
		setDisc(fill, h.position, h.radius, 0.2)
		local grow = Vector3.new(DISC_HEIGHT, h.radius * 2.5, h.radius * 2.5)
		local tween = TweenService:Create(fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Size = grow, Transparency = 1 })
		tween:Play()
		tween.Completed:Once(function()
			dropDisc(fill)
		end)
		local camera = workspace.CurrentCamera
		camera:SetAttribute("ShakeUntil", os.clock() + 0.25)
		camera:SetAttribute("ShakeStrength", 0.35)
	else
		local rim, fill = h.rim, h.fill
		local fadeRim = TweenService:Create(rim, TweenInfo.new(0.4), { Transparency = 1 })
		local fadeFill = TweenService:Create(fill, TweenInfo.new(0.4), { Transparency = 1 })
		fadeRim:Play()
		fadeFill:Play()
		fadeFill.Completed:Once(function()
			dropDisc(rim)
			dropDisc(fill)
		end)
	end
end

local function clearHazards()
	for id, h in hazards do
		hazards[id] = nil
		dropDisc(h.rim)
		dropDisc(h.fill)
	end
end

hazardRemote.OnClientEvent:Connect(function(spawns: { number }, removes: { number }, reset: boolean)
	if reset then
		clearHazards()
	end
	local now = os.clock()
	for i = 1, #spawns, 7 do
		local id, kind = spawns[i], spawns[i + 1]
		local position = Vector3.new(spawns[i + 2], 0, spawns[i + 3])
		local radius, telegraph = spawns[i + 4], spawns[i + 5]
		local rim, fill = takeDisc(), takeDisc()
		local color = if kind == 1 then BLAST_COLOR else POOL_COLOR
		rim.Material = Enum.Material.Neon
		rim.Color = color
		rim.Transparency = if kind == 1 then 0.75 else 0.8
		setDisc(rim, position, radius, 0.06)
		fill.Material = if kind == 1 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		fill.Color = color
		fill.Transparency = if kind == 1 then 0.45 else 0.35
		setDisc(fill, position, if telegraph > 0 then 0.05 else radius, 0.09)
		hazards[id] = {
			kind = kind,
			rim = rim,
			fill = fill,
			position = position,
			radius = radius,
			born = now,
			telegraph = telegraph,
		}
	end
	for i = 1, #removes, 2 do
		removeHazard(removes[i], removes[i + 1] == 1)
	end
end)

---------------------------------------------------------------------------
-- Mise à jour à chaque image
---------------------------------------------------------------------------

local parts: { BasePart } = {}
local cframes: { CFrame } = {}

Trace.connect(RunService.RenderStepped, "Zones RenderStepped", function()
	local now = os.clock()
	table.clear(parts)
	table.clear(cframes)
	for id, p in projectiles do
		local age = now - p.born
		if age >= p.life then
			dropProjectile(id, false)
			continue
		end
		local pos = p.origin + p.velocity * age
		local y = PROJECTILE_HEIGHT + math.sin(age * 12) * 0.25
		-- Orienté dans le sens du vol (axe X de la goutte)
		local look = if p.velocity.Magnitude > 0.01 then p.velocity.Unit else Vector3.xAxis
		local cf = CFrame.lookAlong(Vector3.new(pos.X, y, pos.Z), look) * CFrame.Angles(0, math.pi / 2, 0)
		local shot = p.shot
		table.insert(parts, shot.core)
		table.insert(cframes, cf)
		table.insert(parts, shot.rim)
		table.insert(cframes, cf)
		table.insert(parts, shot.shadow)
		table.insert(cframes, CFrame.new(pos.X, 0.08, pos.Z) * FLAT)
	end
	if #parts > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	for _, p in projectiles do
		if not p.trailOn then
			p.trailOn = true
			p.shot.trail:Clear()
			p.shot.trail.Enabled = true
		end
	end

	-- Disques intérieurs qui grandissent pendant l'annonce
	for _, h in hazards do
		if h.telegraph > 0 then
			local t = math.clamp((now - h.born) / h.telegraph, 0, 1)
			if t < 1 or h.fill.Size.Y < h.radius * 2 - 0.01 then
				setDisc(h.fill, h.position, h.radius * t, 0.09)
				if h.kind == 1 then
					-- Le bord bat de plus en plus vite avant l'impact
					h.rim.Transparency = 0.55 + 0.25 * math.abs(math.sin(now * (6 + 14 * t)))
				end
			end
		end
	end
end)

Trace.done("Init Zones et projectiles", initStart)
