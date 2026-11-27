-- Collision des ennemis (et des objets au sol) avec les arbres de l'arène, côté serveur.
--
-- Les ennemis ne sont pas des objets physiques (Combat.server.luau) : ils ne voient pas les
-- cylindres invisibles qui arrêtent le joueur. Chaque arbre est donc ici un cercle au sol
-- (base ronde, src/shared/ArenaTrees.json), rangé dans une grille fixe construite une fois.
--
--   * pushOut(pos, radius)            : sort un point d'un arbre (apparitions, objets).
--   * resolve(pos, prev, radius, side): idem après un déplacement, en glissant le long du
--     tronc ; si l'ennemi arrive pile en face, il contourne du côté `side` (±1) — les
--     hordes se partagent alors des deux côtés au lieu de rester collées derrière.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TreeData = require(ReplicatedStorage.Shared.ArenaTrees) :: any

local CELL = 16
local MAX_RADIUS = 12 -- plus grand rayon d'ennemi (boss) pris en compte par la grille

type Tree = { x: number, z: number, r: number }

local cells: { [number]: { Tree } } = {}
local function key(cx: number, cz: number): number
	return (cx + 32768) * 65536 + (cz + 32768)
end

for _, row in TreeData.Trees do
	local tree: Tree = { x = row[1], z = row[2], r = row[3] }
	local reach = tree.r + MAX_RADIUS
	for cx = math.floor((tree.x - reach) / CELL), math.floor((tree.x + reach) / CELL) do
		for cz = math.floor((tree.z - reach) / CELL), math.floor((tree.z + reach) / CELL) do
			local k = key(cx, cz)
			local list = cells[k]
			if not list then
				list = {}
				cells[k] = list
			end
			table.insert(list, tree)
		end
	end
end

local TreeObstacles = {}

TreeObstacles.count = #TreeData.Trees

-- Sort `position` des arbres qu'il recouvre (corps de rayon `radius`)
function TreeObstacles.pushOut(position: Vector3, radius: number): Vector3
	local list = cells[key(math.floor(position.X / CELL), math.floor(position.Z / CELL))]
	if not list then
		return position
	end
	local x, z = position.X, position.Z
	for _, tree in list do
		local dx, dz = x - tree.x, z - tree.z
		local minD = tree.r + radius
		local d2 = dx * dx + dz * dz
		if d2 < minD * minD then
			local d = math.sqrt(d2)
			if d < 1e-3 then
				dx, dz, d = 1, 0, 1
			end
			x = tree.x + dx / d * minD
			z = tree.z + dz / d * minD
		end
	end
	return Vector3.new(x, position.Y, z)
end

-- Déplacement de `previous` à `position` : si le corps entre dans un arbre, il est remis
-- au bord et glisse le long du tronc (même distance parcourue, sens vers sa destination).
function TreeObstacles.resolve(position: Vector3, previous: Vector3, radius: number, side: number): Vector3
	local list = cells[key(math.floor(position.X / CELL), math.floor(position.Z / CELL))]
	if not list then
		return position
	end
	local x, z = position.X, position.Z
	local mx, mz = x - previous.X, z - previous.Z
	local stepLen = math.sqrt(mx * mx + mz * mz)
	for _, tree in list do
		local dx, dz = x - tree.x, z - tree.z
		local minD = tree.r + radius
		local d2 = dx * dx + dz * dz
		if d2 < minD * minD then
			local d = math.sqrt(d2)
			if d < 1e-3 then
				dx, dz, d = -mx, -mz, math.max(stepLen, 1e-3)
				if stepLen < 1e-3 then
					dx, dz, d = 1, 0, 1
				end
			end
			local nx, nz = dx / d, dz / d
			-- Tangente orientée vers où l'ennemi voulait aller
			local tx, tz = -nz, nx
			local along = mx * tx + mz * tz
			if math.abs(along) < stepLen * 0.35 then
				along = side * stepLen -- arrivé de face : contourne de son côté
			end
			local slide = if along >= 0 then stepLen else -stepLen
			x = tree.x + nx * minD + tx * slide
			z = tree.z + nz * minD + tz * slide
		end
	end
	return Vector3.new(x, position.Y, z)
end

return TreeObstacles
