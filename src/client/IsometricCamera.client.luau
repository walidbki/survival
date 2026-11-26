-- Caméra isométrique fixe qui suit le personnage du joueur.
-- L'angle ne change jamais (pas de rotation ni de zoom à la souris).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local Config = require(ReplicatedStorage.Shared.Config)

local player = Players.LocalPlayer
local cfg = Config.Camera

local rotation = CFrame.fromOrientation(-math.rad(cfg.Pitch), math.rad(cfg.Yaw), 0)
local lastFocus = Vector3.zero

RunService:BindToRenderStep("IsometricCamera", Enum.RenderPriority.Camera.Value + 1, function()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = cfg.FieldOfView

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root then
		lastFocus = root.Position
	end

	-- Tremblement (impacts) : un effet pose les attributs ShakeUntil / ShakeStrength sur la caméra
	local shake = Vector3.zero
	local shakeUntil = camera:GetAttribute("ShakeUntil")
	if type(shakeUntil) == "number" then
		local remaining = shakeUntil - os.clock()
		if remaining > 0 then
			local strength = (camera:GetAttribute("ShakeStrength") or 1) * math.min(remaining * 3, 1)
			local t = os.clock() * 40
			shake = Vector3.new(math.noise(t, 0.3), math.noise(0.7, t), 0) * strength
		end
	end

	camera.CFrame = CFrame.new(lastFocus) * rotation * CFrame.new(shake.X, shake.Y, cfg.Distance)
	camera.Focus = CFrame.new(lastFocus)
end)

Trace.done("Init Caméra", initStart)
