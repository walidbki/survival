-- Format réseau compact de l'état des ennemis (serveur -> clients).
--
-- Le serveur simule à basse fréquence (Config.Enemy.SimRate) et envoie à chaque
-- tick l'état complet des ennemis vivants dans un buffer de 8 octets par ennemi :
--   u16 id | i16 x*8 | i16 z*8 | u8 orientation | u8 index de variante
-- Les positions sont au 1/8 de stud près, sur ±4096 studs.
-- Les événements du tick (touches, morts, attaques) voyagent à côté, en listes d'IDs.

local EnemyProtocol = {}

local RECORD_SIZE = 8
local POS_SCALE = 8
local TWO_PI = 2 * math.pi

export type Record = {
	id: number,
	x: number,
	z: number,
	yaw: number, -- radians ; CFrame.Angles(0, yaw, 0).LookVector = direction regardée
	variant: number,
}

local function quantize(v: number): number
	return math.clamp(math.round(v * POS_SCALE), -32768, 32767)
end

-- `count` enregistrements lus par `get(i)` -> (id, x, z, yaw, variant)
function EnemyProtocol.encode(count: number, get: (number) -> (number, number, number, number, number)): buffer
	local b = buffer.create(count * RECORD_SIZE)
	for i = 1, count do
		local id, x, z, yaw, variant = get(i)
		local offset = (i - 1) * RECORD_SIZE
		buffer.writeu16(b, offset, id)
		buffer.writei16(b, offset + 2, quantize(x))
		buffer.writei16(b, offset + 4, quantize(z))
		buffer.writeu8(b, offset + 6, math.round(((yaw % TWO_PI) / TWO_PI) * 256) % 256)
		buffer.writeu8(b, offset + 7, variant)
	end
	return b
end

function EnemyProtocol.decode(b: buffer, callback: (id: number, x: number, z: number, yaw: number, variant: number) -> ())
	for offset = 0, buffer.len(b) - RECORD_SIZE, RECORD_SIZE do
		callback(
			buffer.readu16(b, offset),
			buffer.readi16(b, offset + 2) / POS_SCALE,
			buffer.readi16(b, offset + 4) / POS_SCALE,
			buffer.readu8(b, offset + 6) / 256 * TWO_PI,
			buffer.readu8(b, offset + 7)
		)
	end
end

-- Octet de variante : index de variante sur 5 bits (1..31), pouvoir d'élite sur les 3 bits
-- du haut (0 = pas une élite, sinon index dans Config.Elites.Affixes)
function EnemyProtocol.packVariant(variantIndex: number, affix: number): number
	return bit32.bor(bit32.band(variantIndex, 31), bit32.lshift(bit32.band(affix, 7), 5))
end

function EnemyProtocol.unpackVariant(byte: number): (number, number)
	return bit32.band(byte, 31), bit32.rshift(byte, 5)
end

-- Direction horizontale -> angle compatible avec CFrame.Angles(0, yaw, 0)
function EnemyProtocol.yawFromDirection(direction: Vector3): number
	return math.atan2(-direction.X, -direction.Z)
end

return EnemyProtocol
