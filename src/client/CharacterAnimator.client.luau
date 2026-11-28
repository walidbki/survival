--!strict
-- Animations des personnages 3D skinnés (CharacterRigs.server.luau), faites dans Blender.
--
-- Model.Anims = "KnightAnims" : JSON écrit par tools/blender/export_skinned_character.py à partir
-- de tools/blender/knight_anims.py ; "ArcherAnims" (Rôdeur) : tools/blender/export_archer.py
-- (archer_anims.py, clés échantillonnées à 30 images/s). Ce script reproduit l'aperçu de Blender :
--   - clés = angles Euler XYZ (degrés) dans le repère Blender du perso (X gauche, Y arrière,
--     Z haut) + décalages ; entre les clés, courbe de Catmull-Rom ;
--   - Idle / Run mélangés selon la vitesse (Run accéléré selon la vitesse réelle) ;
--   - une action par-dessus (Cleave, Charge, Slam, Shield, Dodge ; Rôdeur : Shoot, Mark, Trap)
--     déclenchée par Remotes.KitFx,
--     sur le haut du corps ("upper" : on peut frapper en courant) ou tout le corps, avec fondu ;
--   - bouclier : reste droit, face à l'avant du perso (ShieldFace).
-- Os : Bone.Transform = B⁻¹·R·B (B = orientation de repos de l'os). L'épée et le bouclier
-- suivent la main / l'avant-bras (cinématique directe), via le Transform de leur Motor6D.
-- Chaque client anime tous les personnages visibles (Transform ne se réplique pas).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

type Channel = { number } -- rx, ry, rz [, px, py, pz]
type Pose = { [string]: Channel }
type Anim = { Loop: boolean, Layer: string, Speed: number?, Length: number, Keys: { { T: number, P: Pose } } }
type AnimSet = {
	Fade: number,
	ShieldFace: { number },
	Upper: { string },
	Joints: { string },
	Anims: { [string]: Anim },
	upperSet: { [string]: boolean },
}
type BoneInfo = { bone: Bone, rest: CFrame, rot: CFrame, rotInv: CFrame, parent: string? }
type Weapon = { motor: Motor6D, carrier: string, grip: CFrame, offset: CFrame, joint: string }
type State = {
	character: Model,
	root: BasePart,
	skinRoot: BasePart,
	set: AnimSet,
	bones: { [string]: BoneInfo },
	jointBone: { [string]: string },
	weapons: { Weapon },
	runWeight: number,
	runT: number,
	idleT: number,
	action: Anim?,
	actionName: string?,
	actionT: number,
	actionRate: number,
	actionChained: boolean, -- relancée pendant qu'elle jouait : pas de fondu d'entrée
}

local DEG = math.pi / 180
local ZERO: Channel = { 0, 0, 0 }

local sets: { [string]: AnimSet } = {}
local states: { [Model]: State } = {}

local function loadJson(name: string): any
	local module = ReplicatedStorage.Shared:FindFirstChild(name)
	if not module then
		warn("[CharacterAnimator] " .. name .. " introuvable")
		return nil
	end
	return require(module :: ModuleScript)
end

local function loadSet(name: string): AnimSet?
	if sets[name] then
		return sets[name]
	end
	local raw = loadJson(name)
	if not raw then
		return nil
	end
	local set = raw :: AnimSet
	set.upperSet = {}
	for _, j in set.Upper do
		set.upperSet[j] = true
	end
	sets[name] = set
	return set
end

-- Euler XYZ du repère Blender -> rotation Roblox ((x, y, z) Blender = (-x, z, y) Roblox)
local function rot(c: Channel): CFrame
	return CFrame.Angles(0, c[3] * DEG, 0) * CFrame.Angles(0, 0, c[2] * DEG) * CFrame.Angles(-c[1] * DEG, 0, 0)
end
local function offset(c: Channel): Vector3
	return Vector3.new(-(c[4] or 0), c[6] or 0, c[5] or 0)
end

---------------------------------------------------------------------------
-- Échantillonnage (identique à knight_anims.py)
---------------------------------------------------------------------------

local function cr(p0: number, p1: number, p2: number, p3: number, t: number): number
	local t2, t3 = t * t, t * t * t
	return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
end

local function sample(anim: Anim, joints: { string }, t: number, out: Pose)
	local keys = anim.Keys
	local n = #keys
	if anim.Loop then
		t %= anim.Length
	end
	t = math.clamp(t, keys[1].T, keys[n].T)
	local i = n - 1 -- indices 1..n (Python : 0..n-1)
	if t < keys[n].T then
		for k = n - 1, 1, -1 do
			if keys[k].T <= t then
				i = k
				break
			end
		end
	end
	local function at(k: number): Pose
		if anim.Loop then
			if k < 1 then
				return keys[n - 1 + k].P -- la dernière clé = la première
			elseif k > n then
				return keys[k - n + 1].P
			end
		end
		return keys[math.clamp(k, 1, n)].P
	end
	local k0, k1 = keys[i], keys[i + 1]
	local u = (t - k0.T) / math.max(k1.T - k0.T, 1e-6)
	local a, b, c, d = at(i - 1), at(i), at(i + 1), at(i + 2)
	for _, j in joints do
		local ca, cb, cc, cd = a[j] or ZERO, b[j] or ZERO, c[j] or ZERO, d[j] or ZERO
		local len = math.max(#ca, #cb, #cc, #cd)
		local v = {}
		for x = 1, len do
			v[x] = cr(ca[x] or 0, cb[x] or 0, cc[x] or 0, cd[x] or 0, u)
		end
		out[j] = v
	end
end

local function lerpInto(pose: Pose, other: Pose, w: number, joints: { string })
	for _, j in joints do
		local p, q = pose[j] or ZERO, other[j] or ZERO
		local len = math.max(#p, #q)
		local v = {}
		for x = 1, len do
			local a = p[x] or 0
			local d = (q[x] or 0) - a
			if x <= 3 then
				d = (d + 180) % 360 - 180 -- angles : plus court chemin (fin de roulade : 357° -> 0°)
			end
			v[x] = a + d * w
		end
		pose[j] = v
	end
end

---------------------------------------------------------------------------
-- Suivi des personnages
---------------------------------------------------------------------------

local function modelFor(character: Model): any
	local rigId = character:GetAttribute("RigId")
	if type(rigId) ~= "string" then
		return nil
	end
	for _, c in Config.Characters do
		local model = (c :: any).Model
		if c.Id == rigId and model and model.Anims then
			return model
		end
	end
	return nil
end

local function track(character: Model)
	if states[character] then
		return
	end
	local model = modelFor(character)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local skinRoot = character:FindFirstChild("SkinRoot") :: BasePart?
	if not model or not root or not skinRoot then
		return
	end
	local set = loadSet(model.Anims)
	local rig = loadJson(model.Rig)
	if not set or not rig or not set.Anims.Idle or not set.Anims.Run then
		return
	end
	-- Repos des os, dans le repère de SkinRoot (Transform encore à l'identité)
	local base = skinRoot.CFrame:Inverse()
	local bones: { [string]: BoneInfo } = {}
	for _, d in skinRoot:GetDescendants() do
		if d:IsA("Bone") then
			d.Transform = CFrame.identity
		end
	end
	for _, d in skinRoot:GetDescendants() do
		if d:IsA("Bone") then
			local rest = base * d.WorldCFrame
			local r = rest.Rotation
			bones[d.Name] = { bone = d, rest = rest, rot = r, rotInv = r:Inverse(),
				parent = if d.Parent and d.Parent:IsA("Bone") then d.Parent.Name else nil }
		end
	end
	-- Armes : suivent l'os qui les porte, par leur point de prise (os SwordGrip / ShieldGrip de Blender)
	local weapons: { Weapon } = {}
	for _, w in { { "Sword", "RightHand", "SwordGrip" }, { "Shield", "LeftLowerArm", "ShieldGrip" } } do
		local part = character:FindFirstChild(w[1]) :: BasePart?
		local motor = part and part:FindFirstChildOfClass("Motor6D")
		local gripPos = rig.Bones[w[3]]
		if part and motor and gripPos and bones[w[2]] then
			motor.Transform = CFrame.identity
			local grip = CFrame.new(gripPos[1], gripPos[2], gripPos[3])
			table.insert(weapons, { motor = motor, carrier = w[2], grip = grip,
				offset = grip:Inverse() * (base * part.CFrame), joint = w[3] })
		end
	end
	states[character] = {
		character = character,
		root = root,
		skinRoot = skinRoot,
		set = set,
		bones = bones,
		jointBone = rig.JointBone,
		weapons = weapons,
		runWeight = 0,
		runT = 0,
		idleT = math.random() * set.Anims.Idle.Length,
		action = nil,
		actionName = nil,
		actionT = 0,
		actionRate = 1,
		actionChained = false,
	}
	character.AncestryChanged:Connect(function()
		if not character:IsDescendantOf(workspace) then
			states[character] = nil
		end
	end)
end

local function watchPlayer(player: Player)
	local function onCharacter(character: Model)
		for _ = 1, 25 do -- RigId / SkinRoot arrivent avec le modèle
			if not character.Parent then
				return
			end
			track(character)
			if states[character] then
				return
			end
			task.wait(0.2)
		end
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end
Players.PlayerAdded:Connect(watchPlayer)
for _, p in Players:GetPlayers() do
	watchPlayer(p)
end

---------------------------------------------------------------------------
-- Actions (effets des sorts)
---------------------------------------------------------------------------

local function play(userId: number, name: string)
	local player = Players:GetPlayerByUserId(userId)
	local character = player and player.Character
	local state = character and states[character]
	if not state then
		return
	end
	local anim = state.set.Anims[name]
	if not anim then
		return
	end
	-- Fracas : choc + faille arrivent ensemble, on ne le relance pas
	if state.actionName == name and name == "Slam" and state.actionT < 0.3 then
		return
	end
	-- Tir continu (Rôdeur) : chaque flèche relance Shoot ; relancée en cours de route, elle
	-- enchaîne sans fondu (l'arc reste levé) et s'accélère si les tirs sont plus rapprochés
	-- que le cycle de l'animation (0.45 s, Config.Ranger / stat ArrowCooldown).
	-- Les flèches arrivent sans arrêt : elles ne coupent pas une autre action (Marque, roulade…)
	if name == "Shoot" and state.action and state.actionName ~= "Shoot" then
		return
	end
	local rate = 1
	if name == "Shoot" and player then
		local cooldown = player:GetAttribute("ArrowCooldown")
		if type(cooldown) == "number" and cooldown > 0 then
			rate = math.clamp(0.45 / cooldown, 1, 3)
		end
	end
	state.actionChained = state.actionName == name and state.action ~= nil
	state.action, state.actionName, state.actionT, state.actionRate = anim, name, 0, rate
end

local fxRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("KitFx") :: RemoteEvent
fxRemote.OnClientEvent:Connect(function(kind: string, userId: any)
	if type(userId) ~= "number" then
		return
	end
	if kind == "cleave" then
		play(userId, "Cleave")
	elseif kind == "charge" then
		play(userId, "Charge")
	elseif kind == "shock" or kind == "fissure" then
		play(userId, "Slam")
	elseif kind == "shield" or kind == "fortress" then
		play(userId, "Shield")
	elseif kind == "dodge" then
		play(userId, "Dodge")
	-- Rôdeur (RangerKit.luau)
	elseif kind == "arrows" then
		play(userId, "Shoot")
	elseif kind == "markCast" then
		play(userId, "Mark")
	elseif kind == "trapPlace" then
		play(userId, "Trap")
	end
end)

---------------------------------------------------------------------------
-- Image par image
---------------------------------------------------------------------------

local function update(s: State, dt: number)
	local set = s.set
	local joints = set.Joints
	local velocity = s.root.AssemblyLinearVelocity
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local target = math.clamp((speed - 1) / 6, 0, 1)
	s.runWeight += (target - s.runWeight) * math.min(dt * 10, 1)
	local idle, run = set.Anims.Idle, set.Anims.Run
	s.idleT = (s.idleT + dt) % idle.Length
	s.runT = (s.runT + dt * math.clamp(speed / (run.Speed or 16), 0.6, 1.6)) % run.Length

	local pose: Pose = {}
	sample(idle, joints, s.idleT, pose)
	if s.runWeight > 0.01 then
		local runPose: Pose = {}
		sample(run, joints, s.runT, runPose)
		lerpInto(pose, runPose, s.runWeight, joints)
	end
	local action = s.action
	if action then
		s.actionT += dt * s.actionRate
		local t = s.actionT
		if t >= action.Length then
			s.action, s.actionName, s.actionChained = nil, nil, false
		else
			local actionPose: Pose = {}
			sample(action, joints, t, actionPose)
			local fadeIn = if s.actionChained then 1 else t / set.Fade
			local w = math.min(1, fadeIn, math.max(0, (action.Length - t) / set.Fade))
			local layer = if action.Layer == "upper" then set.Upper else joints
			lerpInto(pose, actionPose, w, layer)
		end
	end

	-- Os
	local transforms: { [string]: CFrame } = {}
	for joint, boneName in s.jointBone do
		local info = s.bones[boneName]
		local c = pose[joint]
		if info and c then
			local t = info.rotInv * rot(c) * info.rot
			if c[4] then
				t = CFrame.new(info.rotInv * offset(c)) * t
			end
			transforms[boneName] = t
			info.bone.Transform = t
		end
	end

	-- Bouclier droit, face à l'avant du perso : rotation de prise = chaîne⁻¹ · ShieldFace
	local chain = rot(pose.Root or ZERO) * rot(pose.Waist or ZERO) * rot(pose.LeftShoulder or ZERO)
		* rot(pose.LeftElbow or ZERO)
	local gripRot = {
		SwordGrip = rot(pose.SwordGrip or ZERO),
		ShieldGrip = chain:Inverse() * rot(pose.ShieldFace or set.ShieldFace),
	}

	-- Cinématique directe jusqu'à la main / l'avant-bras, puis armes
	local cache: { [string]: CFrame } = {}
	local function animated(name: string): CFrame
		local hit = cache[name]
		if hit then
			return hit
		end
		local info = s.bones[name]
		local t = transforms[name] or CFrame.identity
		local cf
		if info.parent and s.bones[info.parent] then
			local p = s.bones[info.parent]
			cf = animated(info.parent) * p.rest:Inverse() * info.rest * t
		else
			cf = info.rest * t
		end
		cache[name] = cf
		return cf
	end
	for _, w in s.weapons do
		local carrier = s.bones[w.carrier]
		local grip = animated(w.carrier) * carrier.rest:Inverse() * w.grip * gripRot[w.joint]
		local world = grip * w.offset -- repère de SkinRoot
		w.motor.Transform = w.motor.C0:Inverse() * world * w.motor.C1
	end
end

RunService.PreSimulation:Connect(function(dt: number)
	for _, s in states do
		update(s, dt)
	end
end)
