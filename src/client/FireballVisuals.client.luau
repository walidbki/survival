-- Affichage des boules de feu autour de chaque joueur.
-- Purement visuel : les dégâts sont calculés par le serveur (Combat.server.luau)
-- avec la même formule (FireballOrbit) et les mêmes stats (attributs du Player),
-- donc ce qu'on voit correspond aux touches.
--
-- Une boule = un cœur lumineux + des couches de particules (guide §4.1) :
--   halo doux collé à la boule, flammes laissées derrière elle (elles forment la
--   queue en suivant l'orbite), braises, fumée légère, et une traînée (Trail).
-- Textures : particules intégrées à Roblox (aucun asset à envoyer).
-- Quand il y a beaucoup de boules, chacune émet moins (guide §4.4), et seules
-- les premières portent une lumière (guide §4.5).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trace = require(ReplicatedStorage.Shared.Trace)
local initStart = os.clock()
local FireballOrbit = require(ReplicatedStorage.Shared.FireballOrbit)

-- (fire_main.dds sort presque noir en ParticleEmitter : on prend le cœur d'explosion)
local TEX_FIRE = "rbxasset://textures/particles/explosion01_core_main.dds"
local TEX_SPARKS = "rbxasset://textures/particles/fire_sparks_main.dds"
local TEX_SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local TEX_GLOW = "rbxasset://textures/particles/forcefield_glow_main.dds"

local MAX_LIGHTS = 3 -- lumières dynamiques max par joueur

local folder = Instance.new("Folder")
folder.Name = "FireballVisuals"
folder.Parent = workspace

type Ball = {
	part: BasePart,
	glow: ParticleEmitter,
	flames: ParticleEmitter,
	embers: ParticleEmitter,
	smoke: ParticleEmitter,
	trail: Trail,
	top: Attachment,
	bottom: Attachment,
	light: PointLight,
	size: number,
	density: number,
}

local ballsByPlayer: { [Player]: { Ball } } = {}
local positions: { Vector3 } = {}

local function seq(...: number): NumberSequence
	local values = { ... }
	local points = {}
	for i = 1, #values, 2 do
		table.insert(points, NumberSequenceKeypoint.new(values[i], values[i + 1]))
	end
	return NumberSequence.new(points)
end

local FLAME_COLOR = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 245, 190)),
	ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 180, 50)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(255, 80, 15)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(120, 20, 5)),
})

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function createFireball(): Ball
	local ball = Instance.new("Part")
	ball.Name = "Fireball"
	ball.Shape = Enum.PartType.Ball
	ball.Material = Enum.Material.Neon
	ball.Color = Color3.fromRGB(255, 120, 30)
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	ball.CanTouch = false
	ball.CastShadow = false

	-- Halo : sprites flous collés à la boule
	local glow = emitter(ball, {
		Texture = TEX_GLOW,
		LockedToPart = true,
		Rate = 10,
		Lifetime = NumberRange.new(0.25, 0.35),
		Speed = NumberRange.new(0),
		Color = ColorSequence.new(Color3.fromRGB(255, 90, 20)),
		LightEmission = 1,
		Transparency = seq(0, 0.75, 0.5, 0.65, 1, 1),
		ZOffset = -0.5,
	})

	-- Flammes : restent sur place quand la boule avance -> queue de feu le long de l'orbite
	local flames = emitter(ball, {
		Texture = TEX_FIRE,
		Rate = 45,
		Lifetime = NumberRange.new(0.3, 0.5),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-120, 120),
		Color = FLAME_COLOR,
		LightEmission = 1,
		Brightness = 2,
		Transparency = seq(0, 0, 0.5, 0.2, 1, 1),
		Acceleration = Vector3.new(0, 6, 0),
	})

	-- Braises qui s'échappent vers le haut
	local embers = emitter(ball, {
		Texture = TEX_SPARKS,
		Rate = 12,
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(2, 5),
		SpreadAngle = Vector2.new(180, 180),
		Color = ColorSequence.new(Color3.fromRGB(255, 210, 120), Color3.fromRGB(255, 90, 20)),
		LightEmission = 1,
		Acceleration = Vector3.new(0, 8, 0),
		Drag = 2,
		Transparency = seq(0, 0, 0.7, 0.2, 1, 1),
	})

	-- Fumée légère au bout de la queue
	local smoke = emitter(ball, {
		Texture = TEX_SMOKE,
		Rate = 6,
		Lifetime = NumberRange.new(0.6, 0.9),
		Speed = NumberRange.new(0.5, 1.5),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-40, 40),
		Color = ColorSequence.new(Color3.fromRGB(110, 95, 85)),
		Transparency = seq(0, 1, 0.2, 0.75, 1, 1),
		Acceleration = Vector3.new(0, 4, 0),
		ZOffset = -1,
	})

	-- Traînée : un ruban lumineux qui dessine l'arc de l'orbite
	local top = Instance.new("Attachment")
	top.Parent = ball
	local bottom = Instance.new("Attachment")
	bottom.Parent = ball
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = 0.25
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 170, 60), Color3.fromRGB(220, 40, 5))
	trail.Transparency = seq(0, 0.15, 1, 1)
	trail.WidthScale = seq(0, 1, 1, 0.2)
	trail.Parent = ball

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 130, 40)
	light.Range = 10
	light.Brightness = 2
	light.Shadows = false
	light.Parent = ball

	ball.Parent = folder
	return {
		part = ball,
		glow = glow,
		flames = flames,
		embers = embers,
		smoke = smoke,
		trail = trail,
		top = top,
		bottom = bottom,
		light = light,
		size = 0,
		density = 0,
	}
end

-- Tailles des effets proportionnelles au diamètre de la boule
local function applySize(ball: Ball, size: number)
	ball.size = size
	ball.part.Size = Vector3.one * size * 0.6 -- cœur plus petit : le feu donne le volume
	ball.glow.Size = seq(0, size * 2, 1, size * 2.4)
	ball.flames.Size = seq(0, size * 1.15, 0.4, size * 0.95, 1, size * 0.3)
	ball.embers.Size = seq(0, size * 0.12, 1, 0)
	ball.smoke.Size = seq(0, size * 0.4, 1, size * 0.9)
	ball.top.Position = Vector3.new(0, size * 0.3, 0)
	ball.bottom.Position = Vector3.new(0, -size * 0.3, 0)
	ball.light.Range = 6 + size * 2
end

-- Moins de particules par boule quand il y en a beaucoup
local function applyDensity(ball: Ball, count: number)
	local density = if count <= 3 then 1 elseif count <= 5 then 0.7 else 0.5
	if ball.density == density then
		return
	end
	ball.density = density
	ball.flames.Rate = 45 * density
	ball.embers.Rate = 12 * density
	ball.smoke.Rate = 6 * density
end

local function removeFireballs(player: Player)
	local balls = ballsByPlayer[player]
	if balls then
		for _, ball in balls do
			ball.part:Destroy()
		end
		ballsByPlayer[player] = nil
	end
end

Players.PlayerRemoving:Connect(removeFireballs)

Trace.connect(RunService.RenderStepped, "Boules RenderStepped", function()
	local now = workspace:GetServerTimeNow()

	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?

		if not root then
			removeFireballs(player)
			continue
		end

		local balls = ballsByPlayer[player]
		if not balls then
			balls = {}
			ballsByPlayer[player] = balls
		end

		-- Ajuste le nombre de boules (change seulement au passage de niveau)
		local count = math.floor(FireballOrbit.getStat(player, "FireballCount"))
		while #balls < count do
			local ball = createFireball()
			ball.light.Enabled = #balls < MAX_LIGHTS
			table.insert(balls, ball)
		end
		while #balls > count do
			table.remove(balls).part:Destroy()
		end

		local size = FireballOrbit.getStat(player, "FireballSize")
		FireballOrbit.getPlayerPositions(player, root.Position, now, positions)
		for i, ball in balls do
			if ball.size ~= size then
				applySize(ball, size)
			end
			applyDensity(ball, count)
			-- Légère pulsation du cœur
			local pulse = 1 + 0.08 * math.sin(now * 18 + i)
			ball.part.CFrame = CFrame.new(positions[i]) * CFrame.Angles(0, now * 4, 0)
			ball.light.Brightness = 2 * pulse
		end
	end
end)

Trace.done("Init Boules de feu", initStart)
