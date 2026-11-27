-- Accès en lecture aux ennemis affichés, pour les autres scripts client (marque du Rôdeur…).
-- EnemyVisuals.client.luau y range sa table `visuals` (id -> { part, renderPos, halfHeight, … }).
-- Ne rien modifier depuis l'extérieur : seulement lire.

local EnemyRegistry = {
	visuals = {} :: { [number]: any },
}

-- Position affichée du dessus d'un ennemi, ou nil s'il n'est pas (ou plus) affiché
function EnemyRegistry.getTop(id: number): Vector3?
	local visual = EnemyRegistry.visuals[id]
	if not visual or not visual.part or not visual.part.Parent then
		return nil
	end
	local pos = visual.renderPos
	if not pos then
		return nil
	end
	return pos + Vector3.new(0, (visual.halfHeight or 1) * 2, 0)
end

return EnemyRegistry
