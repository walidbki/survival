-- Esquive commune à tous les personnages (Config.Dodge) : Espace, bouton B de la manette,
-- ou bouton en bas à droite (SpellBar). Roulade dans la direction du déplacement (sinon
-- devant soi), invulnérable un court instant.
--
-- Le client demande (Remotes.KitCast("dodge", direction)) ; le serveur valide la recharge
-- (attribut DodgeReadyAt du Player) et renvoie l'effet Remotes.KitFx("dodge", userId,
-- origine, direction, distance, durée) : le joueur local fait alors le déplacement, et tout
-- le monde voit la traînée.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local SpellBar = require(script.Parent.SpellBar)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local castRemote = remotes:WaitForChild("KitCast") :: RemoteEvent
local fxRemote = remotes:WaitForChild("KitFx") :: RemoteEvent

local cfg = Config.Dodge
local COLOR = Color3.fromRGB(120, 220, 255)
local GROUND_Y = 0.15

local function getRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function remaining(): number
	local readyAt = player:GetAttribute("DodgeReadyAt")
	if type(readyAt) ~= "number" then
		return 0
	end
	return math.max(0, readyAt - workspace:GetServerTimeNow())
end

-- En jeu : personnage choisi, en vie, pas de cartes ni de coffre à l'écran, partie en cours
local function inPlay(): boolean
	return (player:GetAttribute("Character") or "") ~= ""
		and player:GetAttribute("CharacterPick") ~= true
		and player:GetAttribute("Dead") ~= true
		and (player:GetAttribute("UpgradeChoices") or "") == ""
		and (player:GetAttribute("ChestRewards") or "") == ""
		and workspace:GetAttribute("RunState") == "playing"
end

---------------------------------------------------------------------------
-- Déplacement et traînée
---------------------------------------------------------------------------

-- Le joueur local roule : vitesse imposée le temps de l'esquive (comme la Charge du Chevalier)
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

-- Une seule bande au sol, réutilisée (une esquive toutes les Cooldown s au plus par joueur)
local trail = Instance.new("Part")
trail.Name = "DodgeTrail"
trail.Anchored = true
trail.CanCollide = false
trail.CanQuery = false
trail.CanTouch = false
trail.CastShadow = false
trail.Material = Enum.Material.Neon
trail.Color = COLOR
trail.Transparency = 1
trail.Size = Vector3.new(2.2, 0.1, 1)
trail.CFrame = CFrame.new(0, -200, 0)
trail.Parent = workspace
local trailTween: Tween? = nil

local function showTrail(origin: Vector3, dir: Vector3, distance: number, duration: number)
	if trailTween then
		trailTween:Cancel()
	end
	local center = origin + dir * (distance / 2)
	trail.Size = Vector3.new(2.2, 0.1, distance)
	trail.CFrame = CFrame.lookAt(center, center + dir) + Vector3.new(0, GROUND_Y, 0)
	trail.Transparency = 0.45
	local tween = TweenService:Create(trail, TweenInfo.new(duration + 0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 })
	tween:Play()
	trailTween = tween
end

Trace.connect(fxRemote.OnClientEvent, "Esquive KitFx", function(kind: string, ...)
	if kind ~= "dodge" then
		return
	end
	local userId, origin, dir, distance, duration = ...
	if userId == player.UserId then
		dash(dir, distance, duration)
	end
	showTrail(origin, dir, distance, duration)
end)

---------------------------------------------------------------------------
-- Bouton et touches
---------------------------------------------------------------------------

local dodgeButton = SpellBar.createButton({
	name = "DodgeButton",
	icon = "ui:dodge", -- pastille de couleur tant que Config.Assets.DodgeIcon est vide
	key = "Esp",
	order = 10, -- tout à droite, sous le pouce
	stroke = COLOR,
})
if Config.Assets.DodgeIcon ~= "" then
	local image = Instance.new("ImageLabel")
	image.BackgroundTransparency = 1
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.Size = UDim2.fromScale(0.6, 0.6)
	image.Image = Config.Assets.DodgeIcon
	image.ZIndex = 2
	image.Parent = dodgeButton.button
	dodgeButton.icon.Visible = false
	dodgeButton.icon = image
end

local lastRequest = 0

local function tryDodge()
	if not inPlay() or remaining() > 0 or os.clock() - lastRequest < 0.25 then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = getRoot()
	if not humanoid or not root then
		return
	end
	local dir = humanoid.MoveDirection
	if dir.Magnitude < 0.1 then
		dir = root.CFrame.LookVector
	end
	dir = Vector3.new(dir.X, 0, dir.Z)
	if dir.Magnitude < 1e-3 then
		return
	end
	lastRequest = os.clock()
	castRemote:FireServer("dodge", dir.Unit)
end

dodgeButton.button.Activated:Connect(tryDodge)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonB then
		tryDodge()
	end
end)

local wasReady = true
Trace.connect(RunService.RenderStepped, "Esquive RenderStepped", function()
	local show = inPlay()
	dodgeButton.button.Visible = show
	if not show then
		return
	end
	local r = remaining()
	SpellBar.setCooldown(dodgeButton, r / cfg.Cooldown, r)
	local ready = r <= 0
	if ready and not wasReady then
		dodgeButton.scale.Scale = 1.25
		TweenService:Create(dodgeButton.scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	wasReady = ready
end)
