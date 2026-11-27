-- Chiffres de dégâts au-dessus des ennemis (Config.DamageNumbers), côté client seulement.
--
-- Coût borné quel que soit le nombre d'ennemis :
--   * une réserve fixe d'étiquettes créées une fois et recyclées (jamais de création en jeu) ;
--   * quand elles sont toutes prises, un nouveau chiffre est ignoré (un « gros coup » peut
--     reprendre la plus ancienne) ;
--   * les coups sur un même ennemi en moins de Merge s s'additionnent dans le même chiffre.
-- EnemyVisuals.client.luau appelle DamageNumbers.push(id, montant) pour chaque paire reçue
-- du serveur (au plus MaxPerTick par tick).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trace = require(ReplicatedStorage.Shared.Trace)
local EnemyRegistry = require(script.Parent.EnemyRegistry)

local cfg = Config.DamageNumbers
local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local BIG_COLOR = Color3.fromRGB(255, 215, 70)
local SIZE, BIG_SIZE = 20, 30
local POP = 0.12 -- secondes du petit grossissement à l'apparition / à l'addition

type Label = {
	gui: TextLabel,
	scale: UIScale,
	id: number, -- ennemi (0 = libre)
	amount: number,
	origin: Vector3,
	bornAt: number,
	bumpAt: number,
	big: boolean,
	drift: number, -- décalage horizontal en pixels, pour ne pas empiler les chiffres
}

local DamageNumbers = {}

local labels: { Label } = {}
local free: { Label } = {}
local active: { Label } = {}
local byEnemy: { [number]: Label } = {}
local average = 0 -- moyenne glissante des montants, pour repérer les gros coups

local gui = Instance.new("ScreenGui")
gui.Name = "DamageNumbers"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true -- mêmes coordonnées que Camera:WorldToViewportPoint
gui.DisplayOrder = 1 -- sous tout le reste de l'interface
gui.Enabled = cfg.Enabled
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local count = if UserInputService.TouchEnabled then cfg.MaxLabelsTouch else cfg.MaxLabels
for _ = 1, count do
	local text = Instance.new("TextLabel")
	text.AnchorPoint = Vector2.new(0.5, 0.5)
	text.Size = UDim2.fromOffset(120, 36)
	text.BackgroundTransparency = 1
	text.Font = FONT
	text.TextSize = SIZE
	text.TextColor3 = WHITE
	text.TextStrokeColor3 = Color3.fromRGB(20, 10, 30)
	text.TextStrokeTransparency = 0
	text.Visible = false
	text.Active = false
	text.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = text
	local label: Label = {
		gui = text,
		scale = scale,
		id = 0,
		amount = 0,
		origin = Vector3.zero,
		bornAt = 0,
		bumpAt = 0,
		big = false,
		drift = 0,
	}
	table.insert(labels, label)
	table.insert(free, label)
end

local function format(amount: number): string
	if amount >= 10000 then
		return string.format("%dk", amount // 1000)
	elseif amount >= 1000 then
		return string.format("%.1fk", amount / 1000)
	end
	return tostring(amount)
end

local function style(label: Label)
	label.gui.Text = format(label.amount)
	label.gui.TextSize = if label.big then BIG_SIZE else SIZE
	label.gui.TextColor3 = if label.big then BIG_COLOR else WHITE
	label.gui.ZIndex = if label.big then 2 else 1
end

local function release(index: number)
	local label = active[index]
	active[index] = active[#active]
	active[#active] = nil
	if byEnemy[label.id] == label then
		byEnemy[label.id] = nil
	end
	label.id = 0
	label.gui.Visible = false
	table.insert(free, label)
end

function DamageNumbers.push(id: number, amount: number)
	if not cfg.Enabled or amount <= 0 then
		return
	end
	local now = os.clock()
	local big = average > 0 and amount >= average * cfg.BigRatio
	average = if average == 0 then amount else average + (amount - average) * 0.08

	-- Même ennemi, chiffre encore récent : on additionne
	local current = byEnemy[id]
	if current and now - current.bumpAt <= cfg.Merge then
		current.amount += amount
		current.big = current.big or big or current.amount >= average * cfg.BigRatio * 1.5
		current.bumpAt = now
		-- Reste à l'écran un peu plus longtemps, sans dépasser deux durées de vie
		current.bornAt = math.max(current.bornAt, now - cfg.Life * 0.5)
		style(current)
		return
	end

	local top = EnemyRegistry.getTop(id)
	if not top then
		return -- ennemi hors de l'affichage
	end
	local label = table.remove(free)
	if not label then
		if not big then
			return -- réserve épuisée : chiffre ignoré
		end
		-- Gros coup : reprend le plus ancien chiffre ordinaire
		local oldest, oldestAt = 0, math.huge
		for i, other in active do
			if not other.big and other.bornAt < oldestAt then
				oldest, oldestAt = i, other.bornAt
			end
		end
		if oldest == 0 then
			return
		end
		release(oldest)
		label = table.remove(free) :: Label
	end
	label.id = id
	label.amount = amount
	label.origin = top
	label.bornAt = now
	label.bumpAt = now
	label.big = big
	label.drift = (math.random() - 0.5) * 36
	byEnemy[id] = label
	style(label)
	table.insert(active, label)
end

-- Placement à l'écran : une projection par chiffre affiché (28 au plus)
Trace.connect(RunService.RenderStepped, "Chiffres de dégâts", function()
	if #active == 0 then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local now = os.clock()
	for i = #active, 1, -1 do
		local label = active[i]
		local t = (now - label.bornAt) / cfg.Life
		if t >= 1 then
			release(i)
			continue
		end
		local point, onScreen = camera:WorldToViewportPoint(label.origin + Vector3.new(0, cfg.Rise * t, 0))
		local text = label.gui
		if not onScreen then
			text.Visible = false
			continue
		end
		text.Visible = true
		text.Position = UDim2.fromOffset(point.X + label.drift, point.Y)
		local fade = math.clamp((t - 0.6) / 0.4, 0, 1)
		text.TextTransparency = fade
		text.TextStrokeTransparency = fade
		local bump = math.clamp((now - label.bumpAt) / POP, 0, 1)
		label.scale.Scale = 1 + (if label.big then 0.5 else 0.3) * (1 - bump)
	end
end)

return DamageNumbers
