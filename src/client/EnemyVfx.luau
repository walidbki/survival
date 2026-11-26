-- Effets visuels des ennemis, côté client (guide technique §4.3 et §4.4).
--
-- Tout est créé une fois au démarrage puis réutilisé : aucune instance n'est
-- créée ou détruite pendant le combat.
--   * Gouttes de mort : UN seul ParticleEmitter partagé, déplacé puis :Emit().
--   * Flaques au sol : pool fixe de disques ; si le pool est vide, pas de flaque.
--   * Flash du joueur touché : un Highlight réutilisé par personnage.
--   * Qualité adaptative : moins de gouttes quand il y a beaucoup d'ennemis.

local Config = require(game:GetService("ReplicatedStorage").Shared.Config)

local vfxCfg = Config.EnemyVfx

local EnemyVfx = {}

local folder: Folder
local emitterPart: BasePart
local emitter: ParticleEmitter

type Splat = { part: BasePart, startTime: number, size: number }
local freeSplats: { Splat } = {}
local activeSplats: { Splat } = {}

local characterHighlights: { [Model]: Highlight } = setmetatable({}, { __mode = "k" }) :: any
local highlightOffAt: { [Highlight]: number } = {}

local enemyCount = 0

function EnemyVfx.init(parent: Instance)
	folder = Instance.new("Folder")
	folder.Name = "EnemyVfx"
	folder.Parent = parent

	-- Émetteur partagé (déplacé à chaque mort)
	emitterPart = Instance.new("Part")
	emitterPart.Name = "DropletEmitter"
	emitterPart.Anchored = true
	emitterPart.CanCollide = false
	emitterPart.CanQuery = false
	emitterPart.CanTouch = false
	emitterPart.Transparency = 1
	emitterPart.Size = Vector3.one
	emitterPart.Parent = folder

	emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Lifetime = NumberRange.new(0.35, 0.6)
	emitter.Speed = NumberRange.new(10, 18)
	emitter.SpreadAngle = Vector2.new(70, 70)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Acceleration = Vector3.new(0, -60, 0)
	emitter.Drag = 1
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.9),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.LightEmission = 0.2
	emitter.Parent = emitterPart

	-- Pool de flaques
	for _ = 1, vfxCfg.SplatPoolSize do
		local part = Instance.new("Part")
		part.Name = "Splat"
		part.Shape = Enum.PartType.Cylinder
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		-- Toujours parentée, juste invisible quand libre : pas de changement de parent en combat
		part.Transparency = 1
		part.Size = Vector3.new(0.1, 0.01, 0.01)
		part.CFrame = CFrame.new(0, -50, 0)
		part.Parent = folder
		table.insert(freeSplats, { part = part, startTime = 0, size = 0 })
	end
end

-- Nombre d'ennemis affichés : sert à régler la densité des effets
function EnemyVfx.setEnemyCount(count: number)
	enemyCount = count
end

function EnemyVfx.playDeath(position: Vector3, color: Color3, scale: number)
	-- Gouttes (quantité réduite quand l'écran est chargé)
	local density = math.clamp(enemyCount / vfxCfg.DenseEnemyCount, 0, 1)
	local count = math.round(vfxCfg.DropletsMax + (vfxCfg.DropletsMin - vfxCfg.DropletsMax) * density)
	emitterPart.Position = position
	emitter.Color = ColorSequence.new(color)
	emitter:Emit(math.max(1, math.round(count * scale)))

	-- Flaque au sol, seulement si une est libre
	local splat = table.remove(freeSplats)
	if splat then
		splat.startTime = os.clock()
		splat.size = 3.2 * scale
		splat.part.Color = color
		splat.part.Transparency = 0.15
		splat.part.Size = Vector3.new(0.1, 0.01, 0.01)
		-- Cylindre couché : l'axe X du cylindre pointe vers le haut
		splat.part.CFrame = CFrame.new(position.X, 0.06, position.Z) * CFrame.Angles(0, 0, math.rad(90))
		table.insert(activeSplats, splat)
	end
end

function EnemyVfx.flashCharacter(character: Model, duration: number)
	local highlight = characterHighlights[character]
	if not highlight or not highlight.Parent then
		highlight = Instance.new("Highlight")
		highlight.FillColor = Color3.fromRGB(255, 0, 0)
		highlight.FillTransparency = 0.3
		highlight.OutlineTransparency = 1
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Enabled = false
		highlight.Parent = character
		characterHighlights[character] = highlight
	end
	highlight.Enabled = true
	highlightOffAt[highlight] = os.clock() + duration
end

-- À appeler à chaque image
function EnemyVfx.update(now: number)
	for i = #activeSplats, 1, -1 do
		local splat = activeSplats[i]
		local t = (now - splat.startTime) / vfxCfg.SplatLifetime
		if t >= 1 then
			splat.part.Transparency = 1
			splat.part.CFrame = CFrame.new(0, -50, 0)
			activeSplats[i] = activeSplats[#activeSplats]
			activeSplats[#activeSplats] = nil
			table.insert(freeSplats, splat)
		else
			-- S'étale vite puis s'efface
			local grow = 1 - (1 - math.min(t * 3, 1)) ^ 3
			local d = splat.size * grow
			splat.part.Size = Vector3.new(0.1, d, d)
			splat.part.Transparency = 0.15 + 0.85 * math.max(0, (t - 0.4) / 0.6)
		end
	end

	for highlight, offAt in highlightOffAt do
		if now >= offAt then
			highlight.Enabled = false
			highlightOffAt[highlight] = nil
		end
	end
end

return EnemyVfx
