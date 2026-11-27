--!strict
-- Modèles 3D des personnages jouables (à la place de l'avatar Roblox du joueur).
--
-- Un personnage de Config.Characters avec un champ Model = { AssetId, Rig, GlowColor } :
--   - AssetId : modèle Roblox envoyé depuis Blender (tools/blender/export_character.py),
--     des MeshParts nommées comme les pièces R15 (Head, UpperTorso, LeftUpperArm…) + armes
--     + pièces "<Pièce>Glow" (parties lumineuses, passées en Neon ici) ;
--   - Rig : nom du JSON de ReplicatedStorage.Shared (ex. KnightRig) écrit par le même export :
--     centres des pièces, articulations, HumanoidRootPart, HipHeight (coordonnées du perso :
--     sol à Y = 0, -Z devant, 1 unité Blender = 1 stud).
--
-- Au démarrage, le modèle est chargé (InsertService) et monté en rig R15 : Humanoid,
-- HumanoidRootPart (seule pièce qui collisionne), Motor6D aux articulations. Les animations
-- par défaut de Roblox (script Animate) le font marcher.
-- Quand l'attribut joueur "Character" (Progression) désigne un personnage qui a un modèle,
-- le personnage du joueur est remplacé par une copie ; sinon il garde son avatar.
-- L'import peut tourner le modèle : on retrouve son orientation avec deux repères
-- (main droite - main gauche, tête - bassin) comparés au JSON.

local InsertService = game:GetService("InsertService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)

type RigData = {
	Parts: { [string]: { Center: { number } } },
	Glow: { [string]: string },
	Root: { Center: { number }, Size: { number } },
	HipHeight: number,
	Joints: { { Name: string, Part0: string, Part1: string, Pos: { number } } },
}

local folder = Instance.new("Folder")
folder.Name = "CharacterRigs"
folder.Parent = ServerStorage

local templates: { [string]: Model } = {}
local busy: { [Player]: boolean } = {}

local function vec(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

-- Repère orthonormé à partir de deux directions (a = droite, b ≈ haut)
local function frame(a: Vector3, b: Vector3): CFrame
	local x = a.Unit
	local z = x:Cross(b).Unit
	local y = z:Cross(x)
	return CFrame.fromMatrix(Vector3.zero, x, y, z)
end

local function build(id: string, model: { AssetId: number, Rig: string, GlowColor: Color3? }): Model?
	local rig = require(ReplicatedStorage.Shared:WaitForChild(model.Rig)) :: any
	local data = rig :: RigData
	local ok, asset = pcall(InsertService.LoadAsset, InsertService, model.AssetId)
	if not ok then
		warn(string.format("[CharacterRigs] %s : modèle %d non chargé (%s)", id, model.AssetId, tostring(asset)))
		return nil
	end
	local meshes: { [string]: BasePart } = {}
	for _, d in (asset :: Instance):GetDescendants() do
		if d:IsA("BasePart") and data.Parts[d.Name] then
			meshes[d.Name] = d
		end
	end
	for name in data.Parts do
		if not meshes[name] then
			warn(string.format("[CharacterRigs] %s : pièce %s absente du modèle %d", id, name, model.AssetId))
			return nil
		end
	end

	-- Orientation et échelle du modèle importé, comparées au JSON
	local function center(name: string): Vector3
		return vec(data.Parts[name].Center)
	end
	local aJson = center("RightHand") - center("LeftHand")
	local bJson = center("Head") - center("LowerTorso")
	local aAsset = meshes.RightHand.Position - meshes.LeftHand.Position
	local bAsset = meshes.Head.Position - meshes.LowerTorso.Position
	local scale = aJson.Magnitude / aAsset.Magnitude
	if math.abs(scale - 1) > 0.03 then
		warn(string.format("[CharacterRigs] %s : modèle importé à l'échelle %.3f", id, 1 / scale))
	end
	local rotation = frame(aJson, bJson) * frame(aAsset, bAsset):Inverse()
	local anchor = meshes.LowerTorso.Position
	local function place(cf: CFrame): CFrame
		local rel = cf - anchor
		local rotated = rotation * CFrame.new(rel.Position * scale) * (rel - rel.Position)
		return CFrame.new(center("LowerTorso")) * rotated
	end

	local character = Instance.new("Model")
	character.Name = id

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = vec(data.Root.Size)
	root.CFrame = CFrame.new(vec(data.Root.Center))
	root.Transparency = 1
	root.CanCollide = true
	root.Parent = character
	character.PrimaryPart = root

	local parts: { [string]: BasePart } = { HumanoidRootPart = root }
	for name, mesh in meshes do
		if math.abs(scale - 1) > 0.001 then
			mesh.Size *= scale
		end
		mesh.CFrame = place(mesh.CFrame)
		mesh.Anchored = false
		mesh.CanCollide = false
		mesh.CanQuery = false
		mesh.CanTouch = false
		mesh.Massless = true
		if data.Glow[name] then
			for _, child in mesh:GetChildren() do
				if child:IsA("SurfaceAppearance") then
					child:Destroy()
				end
			end
			if mesh:IsA("MeshPart") then
				mesh.TextureID = ""
			end
			mesh.Material = Enum.Material.Neon
			mesh.Color = model.GlowColor or Color3.fromRGB(255, 90, 30)
			mesh.CastShadow = false
		end
		mesh.Parent = character
		parts[name] = mesh
	end
	asset:Destroy()

	for _, joint in data.Joints do
		local part0, part1 = parts[joint.Part0], parts[joint.Part1]
		local at = CFrame.new(vec(joint.Pos))
		local motor = Instance.new("Motor6D")
		motor.Name = joint.Name
		motor.Part0 = part0
		motor.Part1 = part1
		motor.C0 = part0.CFrame:Inverse() * at
		motor.C1 = part1.CFrame:Inverse() * at
		motor.Parent = part1
	end
	for glowName, parentName in data.Glow do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = parts[parentName]
		weld.Part1 = parts[glowName]
		weld.Parent = parts[glowName]
	end

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = data.HipHeight
	humanoid.AutomaticScalingEnabled = false
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = character

	character.Parent = folder
	return character
end

-- Remplace le personnage actuel du joueur par une copie du modèle (ou rend l'avatar)
local function ensure(player: Player)
	if busy[player] then
		return
	end
	local wanted = player:GetAttribute("Character")
	local rigId = if type(wanted) == "string" and templates[wanted] then wanted else nil
	local current = player.Character
	local currentRig = current and current:GetAttribute("RigId")
	if rigId == currentRig then
		return
	end
	busy[player] = true
	if not rigId then
		-- Retour à l'avatar Roblox
		player:LoadCharacter()
		busy[player] = nil
		return
	end
	if not current then
		busy[player] = nil
		return
	end
	-- Les scripts du personnage (Animate, StarterCharacterScripts) arrivent avec lui
	current:WaitForChild("Animate", 5)
	local new = templates[rigId]:Clone()
	new.Name = player.Name
	new:SetAttribute("RigId", rigId)
	for _, child in current:GetChildren() do
		if child:IsA("LuaSourceContainer") then
			child:Clone().Parent = new
		end
	end
	local pivot = current:GetPivot()
	new:PivotTo(CFrame.new(pivot.Position) * pivot.Rotation)
	new.Parent = workspace
	player.Character = new
	local root = new:FindFirstChild("HumanoidRootPart") :: BasePart
	pcall(root.SetNetworkOwner, root, player)
	current:Destroy()
	Trace.mark(player.Name .. " prend le modèle " .. rigId)
	busy[player] = nil
end

local function watch(player: Player)
	player.CharacterAdded:Connect(function()
		task.defer(ensure, player)
	end)
	player:GetAttributeChangedSignal("Character"):Connect(function()
		task.spawn(ensure, player)
	end)
	if player.Character then
		task.spawn(ensure, player)
	end
end

Players.PlayerAdded:Connect(watch)
for _, player in Players:GetPlayers() do
	watch(player)
end
Players.PlayerRemoving:Connect(function(player)
	busy[player] = nil
end)

-- Chargement des modèles (en tâche de fond : le jeu démarre sans attendre)
for _, character in Config.Characters do
	local model = (character :: any).Model
	if model and model.AssetId and model.AssetId > 0 then
		task.spawn(function()
			local started = os.clock()
			local template = build(character.Id, model)
			if template then
				templates[character.Id] = template
				Trace.mark(string.format("modèle %s prêt (%.2f s)", character.Id, os.clock() - started))
				for _, player in Players:GetPlayers() do
					task.spawn(ensure, player)
				end
			end
		end)
	end
end
