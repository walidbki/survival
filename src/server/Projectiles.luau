-- Projectiles ennemis (Cracheur, salve des boss), côté serveur.
--
-- Données seulement : ligne droite au sol, vitesse constante. Touchent le premier joueur
-- dont le corps est à moins de `radius`. L'affichage est fait par HazardVisuals.client.luau,
-- qui reçoit l'apparition (position, vitesse, durée) et simule le vol de son côté.
--
-- Remotes.ProjectileEvents : (spawns, removes, reset)
--   spawns  = { id, x, z, vx, vz, life, radius, ... } (7 nombres par projectile)
--   removes = { id, ... } (touché : disparaît avec un éclat)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local remote = ReplicatedStorage.Remotes.ProjectileEvents :: RemoteEvent
local arenaRadius = (require(ReplicatedStorage.Shared.ArenaConfig) :: any).Radius :: number

local PLAYER_RADIUS = 1.2
local MAX_PROJECTILES = 120

type Projectile = { id: number, position: Vector3, velocity: Vector3, radius: number, damage: number, expire: number }

local Projectiles = {}

local list: { Projectile } = {}
local nextId = 0
local spawns: { number } = {}
local removes: { number } = {}
local resetPending = false

-- hurt(player, amount) : appelé quand un projectile touche (fourni par Combat.server.luau)
local hurt: (Player, number) -> () = function() end

function Projectiles.init(hurtPlayer: (Player, number) -> ())
	hurt = hurtPlayer
end

function Projectiles.spawn(origin: Vector3, velocity: Vector3, radius: number, damage: number, life: number)
	if #list >= MAX_PROJECTILES then
		return
	end
	nextId = nextId % 65535 + 1
	local now = os.clock()
	local p = {
		id = nextId,
		position = Vector3.new(origin.X, 0, origin.Z),
		velocity = Vector3.new(velocity.X, 0, velocity.Z),
		radius = radius,
		damage = damage,
		expire = now + life,
	}
	table.insert(list, p)
	table.insert(spawns, p.id)
	table.insert(spawns, math.round(p.position.X * 10) / 10)
	table.insert(spawns, math.round(p.position.Z * 10) / 10)
	table.insert(spawns, math.round(p.velocity.X * 10) / 10)
	table.insert(spawns, math.round(p.velocity.Z * 10) / 10)
	table.insert(spawns, math.round(life * 10) / 10)
	table.insert(spawns, radius)
end

-- targets : joueur -> position au sol
function Projectiles.update(dt: number, now: number, targets: { [Player]: Vector3 })
	for i = #list, 1, -1 do
		local p = list[i]
		p.position += p.velocity * dt
		local hit: Player? = nil
		for player, position in targets do
			if (position - p.position).Magnitude <= p.radius + PLAYER_RADIUS then
				hit = player
				break
			end
		end
		local gone = hit ~= nil or now >= p.expire or p.position.Magnitude > arenaRadius
		if hit then
			hurt(hit, p.damage)
			table.insert(removes, p.id)
		end
		if gone then
			list[i] = list[#list]
			list[#list] = nil
		end
	end
end

function Projectiles.flush()
	if #spawns == 0 and #removes == 0 and not resetPending then
		return
	end
	remote:FireAllClients(spawns, removes, resetPending)
	spawns = {}
	removes = {}
	resetPending = false
end

function Projectiles.reset()
	table.clear(list)
	table.clear(spawns)
	table.clear(removes)
	resetPending = true
end

return Projectiles
