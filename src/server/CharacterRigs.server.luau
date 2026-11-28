--!strict
-- Modèles 3D des personnages jouables (à la place de l'avatar Roblox du joueur).
--
-- Un personnage de Config.Characters avec Model = { AssetId, Rig, Anims } :
--   - AssetId : modèle envoyé depuis Blender (tools/blender/export_skinned_character.py) : un
--     corps skinné (MeshPart "Body"), des armes ("Sword", "Shield") et la "RootPart" de
--     l'import qui porte les os (Bone). L'import relie chaque MeshPart à la RootPart (Motor6D) ;
--     modèle d'un seul mesh (Rôdeur, export_archer.py) : les os sont dans ce MeshPart même ;
--   - Rig : JSON de ReplicatedStorage.Shared (ex. KnightRig) : HumanoidRootPart, HipHeight,
--     positions des os (coordonnées du perso : sol à Y = 0, -Z devant) ;
--   - Anims : JSON des animations, jouées par CharacterAnimator.client.luau (os + armes).
--
-- Au démarrage, le modèle est chargé (InsertService) et monté : HumanoidRootPart (seule pièce
-- qui collisionne) + "SkinRoot" (porte les os) soudée dessus + Humanoid. Quand l'attribut joueur
-- "Character" (Progression) désigne un personnage qui a un modèle, le personnage du joueur est
-- remplacé par une copie ; sinon il garde son avatar.

local InsertService = game:GetService("InsertService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)

type RigData = {
	Root: { Center: { number }, Size: { number } },
	HipHeight: number,
	Bones: { [string]: { number } },
}

local folder = Instance.new("Folder")
folder.Name = "CharacterRigs"
folder.Parent = ServerStorage

local templates: { [string]: Model } = {}
local busy: { [Player]: boolean } = {}

local function vec(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function build(id: string, model: { AssetId: number, Rig: string }): Model?
	local data = require(ReplicatedStorage.Shared:WaitForChild(model.Rig)) :: any
	local rig = data :: RigData
	local ok, asset = pcall(InsertService.LoadAsset, InsertService, model.AssetId)
	if not ok then
		warn(string.format("[CharacterRigs] %s : modèle %d non chargé (%s)", id, model.AssetId, tostring(asset)))
		return nil
	end
	local skinRoot: BasePart? = nil
	local meshes: { BasePart } = {}
	for _, d in (asset :: Instance):GetDescendants() do
		if d:IsA("BasePart") then
			if d:FindFirstChildWhichIsA("Bone") then
				skinRoot = d
			elseif d:IsA("MeshPart") then
				table.insert(meshes, d)
			end
		end
	end
	-- Un seul mesh skinné (Rôdeur) : l'import met les os directement dans ce MeshPart, qui sert
	-- alors à la fois de SkinRoot et de corps visible
	local single = skinRoot ~= nil and #meshes == 0 and skinRoot:IsA("MeshPart")
	if not skinRoot or (#meshes == 0 and not single) then
		warn(string.format("[CharacterRigs] %s : modèle %d sans os ou sans mesh", id, model.AssetId))
		return nil
	end
	local root0 = skinRoot :: BasePart

	local character = Instance.new("Model")
	character.Name = id

	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = vec(rig.Root.Size)
	hrp.CFrame = CFrame.new(vec(rig.Root.Center))
	hrp.Transparency = 1
	hrp.CanCollide = true
	hrp.Parent = character
	character.PrimaryPart = hrp

	-- L'os nommé comme la pièce racine prêterait à confusion (FindFirstChild récursifs)
	local rootBone = root0:FindFirstChild("HumanoidRootPart", true)
	if rootBone then
		rootBone.Name = "RootBone"
	end
	root0.Name = "SkinRoot"
	for _, part in { root0, table.unpack(meshes) } do
		part.Anchored = false
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.Parent = character
	end
	if not single then
		root0.Transparency = 1
	end
	local joint = Instance.new("Motor6D")
	joint.Name = "SkinRootJoint"
	joint.Part0 = hrp
	joint.Part1 = root0
	joint.C0 = hrp.CFrame:Inverse() * root0.CFrame
	joint.Parent = root0
	asset:Destroy() -- AnimationController, InitialPoses… de l'import

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = rig.HipHeight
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
	-- Les scripts du personnage (StarterCharacterScripts) arrivent avec lui ; pas Animate :
	-- ces personnages ont leurs propres animations (CharacterAnimator.client.luau).
	current:WaitForChild("Animate", 5)
	local new = templates[rigId]:Clone()
	new.Name = player.Name
	new:SetAttribute("RigId", rigId)
	for _, child in current:GetChildren() do
		if child:IsA("LuaSourceContainer") and child.Name ~= "Animate" then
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
