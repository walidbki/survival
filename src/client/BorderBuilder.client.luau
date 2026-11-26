-- Construit le décor de bordure (rochers, falaises, arbres du kit) sur le client, par petits
-- paquets, au lieu de le recevoir tout fait dans le Workspace.
--
-- Pourquoi : recevoir et construire des centaines de meshes d'un coup gelait le jeu ~3 s au
-- démarrage (mesuré avec HitchMonitor). Les données viennent de src/shared/BorderData.json
-- (généré par tools/generate_arena.js) ; meshes et textures de ArenaConfig.Kit.
-- Les objets les plus proches du joueur sont construits en premier.
-- C'est du décor pur (pas de collision) : le serveur n'en a pas besoin.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local BorderData = require(ReplicatedStorage.Shared.BorderData) :: any
local ArenaConfig = require(ReplicatedStorage.Shared.ArenaConfig) :: any

local BATCH_BUDGET = 0.004 -- s de construction par image (le reste de l'image pour le jeu)

local player = Players.LocalPlayer

local folder = Instance.new("Folder")
folder.Name = "BorderKit" -- (Arena.Border, venu du modèle, garde les disques d'éboulis)
folder.Parent = workspace:WaitForChild("Arena")

-- Une instance modèle par type de mesh, clonée ensuite (plus rapide que tout recréer)
local templates: { Part } = {}
for i, kind in BorderData.Kinds do
	local kit = ArenaConfig.Kit[kind]
	local part = Instance.new("Part")
	part.Name = kind
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Locked = true
	local mesh = Instance.new("SpecialMesh")
	mesh.Name = "Mesh"
	mesh.MeshType = Enum.MeshType.FileMesh
	mesh.MeshId = kit.MeshId
	mesh.TextureId = kit.TextureId
	mesh.Parent = part
	templates[i] = part
end

local function build(o: { number })
	local kit = ArenaConfig.Kit[BorderData.Kinds[o[1]]]
	local part = templates[o[1]]:Clone()
	local size = Vector3.new(o[14], o[15], o[16])
	part.Size = size
	part.CFrame = CFrame.new(o[2], o[3], o[4], o[5], o[6], o[7], o[8], o[9], o[10], o[11], o[12], o[13])
	local mesh = part:FindFirstChild("Mesh") :: SpecialMesh
	mesh.Scale = size / Vector3.new(kit.MeshSize[1], kit.MeshSize[2], kit.MeshSize[3])
	mesh.VertexColor = Vector3.new(o[17], o[18], o[19])
	part.Parent = folder
end

task.spawn(function()
	-- Attend le personnage : on commence par ce qui l'entoure
	local character = player.Character or player.CharacterAdded:Wait()
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	local origin = if root then root.Position else Vector3.zero

	local objects = table.clone(BorderData.Objects)
	table.sort(objects, function(a, b)
		local da = (a[2] - origin.X) ^ 2 + (a[4] - origin.Z) ^ 2
		local db = (b[2] - origin.X) ^ 2 + (b[4] - origin.Z) ^ 2
		return da < db
	end)

	local t0 = os.clock()
	Trace.mark(string.format("décor : construction de %d objets", #objects))
	local index = 1
	while index <= #objects do
		local frameStart = os.clock()
		repeat
			build(objects[index])
			index += 1
		until index > #objects or os.clock() - frameStart > BATCH_BUDGET
		RunService.Heartbeat:Wait()
	end
	Trace.done(string.format("décor : %d objets construits", #objects), t0)
end)
