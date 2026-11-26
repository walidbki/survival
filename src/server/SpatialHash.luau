-- Grille spatiale (guide technique §3.5).
--
-- Le plan XZ est découpé en cellules carrées. Chaque tick, on y range les
-- ennemis, puis une recherche locale ne parcourt que les cellules voisines au
-- lieu de comparer chaque ennemi à tous les autres.
-- Les tableaux des cellules sont réutilisés d'un tick à l'autre (pas d'allocation).

local SpatialHash = {}
SpatialHash.__index = SpatialHash

export type Item = { position: Vector3 }

export type SpatialHash<T> = typeof(setmetatable(
	{} :: {
		cellSize: number,
		cells: { [number]: { T } },
		used: { number },
	},
	SpatialHash
))

-- Les coordonnées de cellule tiennent sur ±32768 : largement assez pour la map.
local function key(cx: number, cz: number): number
	return (cx + 32768) * 65536 + (cz + 32768)
end

function SpatialHash.new<T>(cellSize: number): SpatialHash<T>
	return setmetatable({
		cellSize = cellSize,
		cells = {},
		used = {},
	}, SpatialHash) :: any
end

-- Vide la grille en gardant les tableaux des cellules pour le prochain tick
function SpatialHash.clear<T>(self: SpatialHash<T>)
	for _, k in self.used do
		table.clear(self.cells[k])
	end
	table.clear(self.used)
end

function SpatialHash.insert<T>(self: SpatialHash<T>, item: T, position: Vector3)
	local size = self.cellSize
	local k = key(math.floor(position.X / size), math.floor(position.Z / size))
	local cell = self.cells[k]
	if not cell then
		cell = {}
		self.cells[k] = cell
	end
	if #cell == 0 then
		table.insert(self.used, k)
	end
	table.insert(cell, item)
end

-- Remplit `out` (vidé d'abord, réutilisable) avec les éléments des cellules qui
-- touchent le carré [position ± radius]. L'appelant vérifie la distance exacte.
function SpatialHash.query<T>(self: SpatialHash<T>, position: Vector3, radius: number, out: { T }): { T }
	table.clear(out)
	local size = self.cellSize
	local x0, x1 = math.floor((position.X - radius) / size), math.floor((position.X + radius) / size)
	local z0, z1 = math.floor((position.Z - radius) / size), math.floor((position.Z + radius) / size)
	local cells = self.cells
	for cx = x0, x1 do
		for cz = z0, z1 do
			local cell = cells[key(cx, cz)]
			if cell then
				table.move(cell, 1, #cell, #out + 1, out)
			end
		end
	end
	return out
end

return SpatialHash
