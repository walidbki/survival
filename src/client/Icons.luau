-- Icônes peintes : une case d'atlas affichée dans un ImageLabel / ImageButton.
--   * Config.Assets.Icons    : atlas des sorts et bonus d'origine (clés Assets.IconCells)
--   * Config.Assets.UiIcons  : atlas survie / évolutions / interface / objets (clés Assets.UiIconCells)
-- Tant que UiIcons n'est pas envoyé, une pastille de couleur le remplace. Jamais d'emoji.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local assets = Config.Assets
local CELL = assets.IconCellSize

local Icons = {}

-- Couleur des pastilles de remplacement
local PLACEHOLDER_COLORS: { [string]: Color3 } = {
	magnet = Color3.fromRGB(90, 160, 255),
	vitality = Color3.fromRGB(240, 70, 90),
	regen = Color3.fromRGB(110, 220, 110),
	revival = Color3.fromRGB(255, 240, 170),
	solarCrown = Color3.fromRGB(255, 220, 80),
	meteorShower = Color3.fromRGB(255, 110, 60),
	eternalPhoenix = Color3.fromRGB(255, 160, 50),
	coin = Color3.fromRGB(255, 200, 50),
	coins = Color3.fromRGB(255, 200, 50),
	skull = Color3.fromRGB(230, 225, 240),
	time = Color3.fromRGB(150, 210, 255),
	trophy = Color3.fromRGB(255, 205, 70),
	chest = Color3.fromRGB(190, 120, 50),
	heal = Color3.fromRGB(120, 240, 140),
	gift = Color3.fromRGB(240, 90, 160),
	shop = Color3.fromRGB(255, 180, 60),
	dodge = Color3.fromRGB(120, 220, 255),
	-- Atlas meta (Config.Assets.KitAtlases.meta) tant qu'il n'est pas envoyé
	["meta:reroll"] = Color3.fromRGB(120, 180, 255),
	["meta:banish"] = Color3.fromRGB(240, 90, 90),
	["meta:skip"] = Color3.fromRGB(170, 160, 200),
	["meta:curse"] = Color3.fromRGB(200, 40, 90),
	["meta:danger"] = Color3.fromRGB(255, 90, 60),
	["meta:daily"] = Color3.fromRGB(255, 200, 80),
	["meta:quest"] = Color3.fromRGB(120, 220, 140),
	["meta:challenge"] = Color3.fromRGB(255, 205, 70),
	["meta:mastery"] = Color3.fromRGB(200, 140, 255),
	["meta:bestiary"] = Color3.fromRGB(120, 200, 60),
	["meta:endless"] = Color3.fromRGB(150, 110, 255),
	["meta:shrine"] = Color3.fromRGB(120, 230, 255),
	["meta:hunt"] = Color3.fromRGB(245, 195, 60),
	["meta:night"] = Color3.fromRGB(70, 80, 160),
	["meta:goldRush"] = Color3.fromRGB(255, 215, 60),
	["meta:swarm"] = Color3.fromRGB(225, 60, 35),
}

local function setProps(instance: Instance, props: { [string]: any }?)
	for k, v in props or {} do
		(instance :: any)[k] = v
	end
end

-- `id` = clé de Config.Assets.IconCells (souvent l'Id du bonus, ex. "meteor")
function Icons.apply(image: ImageLabel | ImageButton, id: string)
	local index = assets.IconCells[id] or assets.IconCells.levelUp
	image.Image = assets.Icons
	image.ImageRectSize = Vector2.new(CELL, CELL)
	image.ImageRectOffset = Vector2.new((index % 4) * CELL, math.floor(index / 4) * CELL)
	image.ScaleType = Enum.ScaleType.Fit
end

function Icons.create(id: string, props: { [string]: any }?): ImageLabel
	local image = Instance.new("ImageLabel")
	image.BackgroundTransparency = 1
	Icons.apply(image, id)
	setProps(image, props)
	return image
end

-- Icône d'interface (Config.Assets.UiIconCells), ou pastille de couleur si l'atlas manque
function Icons.ui(name: string, props: { [string]: any }?): GuiObject
	local index = assets.UiIconCells[name]
	if assets.UiIcons ~= "" and index then
		local image = Instance.new("ImageLabel")
		image.BackgroundTransparency = 1
		image.Image = assets.UiIcons
		image.ImageRectSize = Vector2.new(CELL, CELL)
		image.ImageRectOffset = Vector2.new((index % 4) * CELL, math.floor(index / 4) * CELL)
		image.ScaleType = Enum.ScaleType.Fit
		setProps(image, props)
		return image
	end
	-- Nom du premier atlas (ex. "levelUp")
	if assets.IconCells[name] then
		return Icons.create(name, props)
	end
	-- Remplacement : disque coloré dans la case (carrée, centrée)
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	setProps(holder, props)
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromScale(0.7, 0.7)
	dot.SizeConstraint = Enum.SizeConstraint.RelativeYY
	dot.BackgroundColor3 = PLACEHOLDER_COLORS[name] or Color3.fromRGB(200, 200, 220)
	dot.ZIndex = holder.ZIndex
	dot.Parent = holder
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = dot
	local s = Instance.new("UIStroke")
	s.Thickness = 2
	s.Color = Color3.fromRGB(15, 10, 25)
	s.Parent = dot
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 150))
	g.Parent = dot
	return holder
end

-- Icône d'un atlas de kit (Config.Assets.KitAtlases), ex. Icons.kit("knight", "charge").
-- Atlas pas encore envoyé : pastille de la couleur donnée.
function Icons.kit(atlasName: string, cellName: string, props: { [string]: any }?, color: Color3?): GuiObject
	local atlas = assets.KitAtlases[atlasName]
	local index = atlas and atlas.Cells[cellName]
	if atlas and atlas.Image ~= "" and index then
		local image = Instance.new("ImageLabel")
		image.BackgroundTransparency = 1
		image.Image = atlas.Image
		image.ImageRectSize = Vector2.new(CELL, CELL)
		image.ImageRectOffset = Vector2.new((index % 4) * CELL, math.floor(index / 4) * CELL)
		image.ScaleType = Enum.ScaleType.Fit
		setProps(image, props)
		return image
	end
	if color then
		PLACEHOLDER_COLORS[atlasName .. ":" .. cellName] = color
	end
	return Icons.ui(atlasName .. ":" .. cellName, props)
end

-- Icône d'après une clé : "ui:nom", "knight:nom" (atlas de kit) ou clé d'IconCells
function Icons.forKey(key: string, props: { [string]: any }?, color: Color3?): GuiObject
	local prefix, name = string.match(key, "^(%w+):(.+)$")
	if prefix == "ui" then
		return Icons.ui(name :: string, props)
	elseif prefix and assets.KitAtlases[prefix] then
		return Icons.kit(prefix, name :: string, props, color)
	end
	return Icons.create(if assets.IconCells[key] then key else "levelUp", props)
end

-- Icône d'un bonus / bonus de boutique : champ Icon ("ui:nom", "knight:nom" ou clé d'IconCells),
-- sinon l'Id
function Icons.forUpgrade(upgrade: { Id: string, Icon: string?, Color: Color3? }, props: { [string]: any }?): GuiObject
	local key = upgrade.Icon or upgrade.Id
	if string.find(key, ":", 1, true) then
		return Icons.forKey(key, props, upgrade.Color)
	end
	return Icons.create(if assets.IconCells[key] then key else upgrade.Id, props)
end

return Icons
