-- Calcul de la position des boules de feu, identique côté serveur (dégâts)
-- et côté client (affichage), basé sur l'heure serveur synchronisée.
-- Le nombre, le rayon et la vitesse viennent des stats du joueur
-- (attributs du Player, voir Config.PlayerStats et Progression.luau).

local Config = require(script.Parent.Config)

local FireballOrbit = {}

-- Lit une stat du joueur (attribut répliqué), ou sa valeur de départ
function FireballOrbit.getStat(player: Player, name: string): number
	local value = player:GetAttribute(name)
	if type(value) == "number" then
		return value
	end
	return Config.PlayerStats[name]
end

-- Remplit `out` (réutilisable) avec les positions des boules de feu autour de `center`.
function FireballOrbit.getPositions(
	center: Vector3,
	serverTime: number,
	count: number,
	radius: number,
	speed: number,
	out: { Vector3 }?
): { Vector3 }
	local positions = out or table.create(count)
	table.clear(positions)
	local base = serverTime * speed
	local height = Config.Fireball.HeightOffset
	for i = 1, count do
		local angle = base + (i - 1) * (2 * math.pi / count)
		positions[i] = center + Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)
	end
	return positions
end

-- Positions des boules d'un joueur d'après ses stats
function FireballOrbit.getPlayerPositions(player: Player, center: Vector3, serverTime: number, out: { Vector3 }?): { Vector3 }
	return FireballOrbit.getPositions(
		center,
		serverTime,
		math.floor(FireballOrbit.getStat(player, "FireballCount")),
		FireballOrbit.getStat(player, "OrbitRadius"),
		FireballOrbit.getStat(player, "OrbitSpeed"),
		out
	)
end

return FireballOrbit
