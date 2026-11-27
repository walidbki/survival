-- Arbres-obstacles de l'arène : construit leurs meshes sur le client et rend leur
-- feuillage transparent quand il cache le personnage (caméra isométrique fixe).
--
-- Données : src/shared/ArenaTrees.json (généré par tools/generate_arena.js, ArenaConfig.Trees).
-- La collision n'est pas ici : le joueur bute sur les cylindres invisibles de
-- Workspace.Arena.Trees, les ennemis sont arrêtés côté serveur (TreeObstacles.luau).
-- Peu d'objets (2 meshes par arbre) : construits d'un coup, comme le kit (BorderBuilder).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local TreeData = require(ReplicatedStorage.Shared.ArenaTrees) :: any
local ArenaConfig = require(ReplicatedStorage.Shared.ArenaConfig) :: any

local FOCUS_HEIGHT = 2.5 -- point visé sur le personnage (au-dessus des pieds)
local FADE_SPEED = 6 -- vitesse du fondu (1/s)
local FADE_MARGIN = 2.5 -- studs ajoutés au rayon du feuillage pour le test

local player = Players.LocalPlayer
local t0 = os.clock()

local folder = Instance.new("Folder")
folder.Name = "TreeKit"
folder.Parent = workspace:WaitForChild("Arena")

type Tree = { center: Vector3, radius: number, parts: { BasePart }, fade: number }
local trees: { Tree } = {}
for i, row in TreeData.Trees do
	trees[i] = {
		center = Vector3.new(row[1], row[5], row[2]),
		radius = row[6] + FADE_MARGIN,
		parts = {},
		fade = 0,
	}
end

for _, o in TreeData.Objects do
	local kind = TreeData.Kinds[o[2]]
	local kit = ArenaConfig.Kit[kind]
	local part = Instance.new("Part")
	part.Name = kind
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Locked = true
	local size = Vector3.new(o[15], o[16], o[17])
	part.Size = size
	part.CFrame = CFrame.new(o[3], o[4], o[5], o[6], o[7], o[8], o[9], o[10], o[11], o[12], o[13], o[14])
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.FileMesh
	mesh.MeshId = kit.MeshId
	mesh.TextureId = kit.TextureId
	mesh.Scale = size / Vector3.new(kit.MeshSize[1], kit.MeshSize[2], kit.MeshSize[3])
	mesh.VertexColor = Vector3.new(o[18], o[19], o[20])
	mesh.Parent = part
	part.Parent = folder
	table.insert(trees[o[1]].parts, part)
end
Trace.done(string.format("arbres de l'arène : %d construits", #trees), t0)

-- Le segment caméra → personnage traverse-t-il la sphère du feuillage ?
local function hides(from: Vector3, to: Vector3, center: Vector3, radius: number): boolean
	local seg = to - from
	local len2 = seg:Dot(seg)
	if len2 < 1e-6 then
		return false
	end
	local u = math.clamp((center - from):Dot(seg) / len2, 0, 1)
	local closest = from + seg * u
	return (center - closest).Magnitude < radius
end

local fadeTarget = TreeData.FadeTransparency :: number
RunService.RenderStepped:Connect(function(dt)
	local camera = workspace.CurrentCamera
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not camera or not root then
		return
	end
	local from = camera.CFrame.Position
	local to = root.Position + Vector3.new(0, FOCUS_HEIGHT - 2, 0)
	local step = math.min(dt * FADE_SPEED, 1)
	for _, tree in trees do
		local goal = if hides(from, to, tree.center, tree.radius) then fadeTarget else 0
		if tree.fade ~= goal then
			local f = tree.fade + math.clamp(goal - tree.fade, -step, step)
			tree.fade = f
			for _, part in tree.parts do
				part.LocalTransparencyModifier = f
			end
		end
	end
end)
