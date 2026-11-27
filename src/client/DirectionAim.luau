-- Visée d'une direction pour un sort des kits (Charge du Chevalier, Marque du Rôdeur),
-- sur le modèle du phénix : bouton (ou touche) -> un couloir au sol part du joueur vers la
-- souris -> clic (ou toucher sur mobile) pour lancer ; clic droit / Échap / touche pour annuler.
--
--   local aim = DirectionAim.new({ key = Enum.KeyCode.Q, color = …, width = 6,
--       length = function() return 25 end, canStart = function() … end,
--       onCast = function(direction) … end, onAimChanged = function(on) … end })
--   aim:toggle()   -- depuis le bouton du sort
--   aim:cancel()

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local PARK = CFrame.new(0, -200, 0)

local DirectionAim = {}
DirectionAim.__index = DirectionAim

export type Options = {
	key: Enum.KeyCode,
	color: Color3,
	width: number,
	length: () -> number,
	canStart: () -> boolean,
	onCast: (direction: Vector3) -> (),
	onAimChanged: ((on: boolean) -> ())?,
}

local function flatPos(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function getRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function directionFromRay(ray: Ray): Vector3?
	local root = getRoot()
	if not root or ray.Direction.Y > -1e-3 then
		return nil
	end
	local hit = ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y)
	local offset = flatPos(hit) - flatPos(root.Position)
	if offset.Magnitude < 0.5 then
		return nil
	end
	return offset.Unit
end

local function groundPart(name: string, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = color
	part.Transparency = 1
	part.CFrame = PARK
	part.Size = Vector3.new(1, 0.1, 1)
	part.Parent = workspace
	return part
end

function DirectionAim.new(opts: Options)
	local self = setmetatable({}, DirectionAim)
	self.opts = opts
	self.aiming = false
	self.direction = nil :: Vector3?
	self.corridor = groundPart("KitAim", opts.color)
	self.line = groundPart("KitAimLine", opts.color:Lerp(Color3.new(1, 1, 1), 0.4))

	UserInputService.InputBegan:Connect(function(input, processed)
		if input.KeyCode == opts.key and not processed then
			self:toggle()
			return
		end
		if not self.aiming then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape or input.UserInputType == Enum.UserInputType.MouseButton2 then
			self:cancel()
		elseif not processed and input.UserInputType == Enum.UserInputType.MouseButton1 then
			local location = UserInputService:GetMouseLocation()
			local direction = directionFromRay(workspace.CurrentCamera:ViewportPointToRay(location.X, location.Y))
			if direction then
				self:cast(direction)
			end
		elseif not processed and input.UserInputType == Enum.UserInputType.Touch then
			local direction = directionFromRay(workspace.CurrentCamera:ScreenPointToRay(input.Position.X, input.Position.Y))
			if direction then
				self:cast(direction)
			end
		end
	end)

	RunService.RenderStepped:Connect(function()
		if not self.aiming then
			return
		end
		if not opts.canStart() then
			self:cancel()
			return
		end
		if not UserInputService.TouchEnabled then
			local location = UserInputService:GetMouseLocation()
			self.direction = directionFromRay(workspace.CurrentCamera:ViewportPointToRay(location.X, location.Y)) or self.direction
		end
		local root = getRoot()
		local direction = self.direction
		if root and direction then
			local length = opts.length()
			local center = flatPos(root.Position) + direction * (length / 2)
			local frame = CFrame.lookAt(center, center + direction)
			self.corridor.Size = Vector3.new(opts.width, 0.1, length)
			self.corridor.CFrame = frame + Vector3.new(0, 0.08, 0)
			self.corridor.Transparency = 0.8 + 0.05 * math.sin(os.clock() * 8)
			self.line.Size = Vector3.new(0.4, 0.1, length)
			self.line.CFrame = frame + Vector3.new(0, 0.1, 0)
			self.line.Transparency = 0.5
		end
	end)
	return self
end

function DirectionAim:setAiming(on: boolean)
	self.aiming = on
	if on then
		-- Mobile : la trajectoire part devant le joueur tant qu'il n'a pas touché la carte
		local root = getRoot()
		if root then
			local look = flatPos(root.CFrame.LookVector)
			self.direction = if look.Magnitude > 1e-3 then look.Unit else Vector3.new(0, 0, -1)
		end
	else
		self.corridor.Transparency = 1
		self.line.Transparency = 1
		self.corridor.CFrame = PARK
		self.line.CFrame = PARK
		self.direction = nil
	end
	if self.opts.onAimChanged then
		self.opts.onAimChanged(on)
	end
end

function DirectionAim:toggle()
	if self.aiming then
		self:setAiming(false)
	elseif self.opts.canStart() then
		self:setAiming(true)
	end
end

function DirectionAim:cancel()
	if self.aiming then
		self:setAiming(false)
	end
end

function DirectionAim:cast(direction: Vector3)
	self:setAiming(false)
	self.opts.onCast(direction)
end

return DirectionAim
