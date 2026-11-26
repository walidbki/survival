-- Traçage des blocages (« hitches ») : journal d'événements horodatés + sections mesurées.
--
--   Trace.mark("Cartes affichées")          -- événement ponctuel
--   local done = Trace.section("Pool météo")  -- section mesurée (visible aussi dans le MicroProfiler)
--   ...
--   done()
--
-- Le journal garde les derniers événements (anneau) ; HitchMonitor (client et serveur)
-- l'affiche quand une image dure trop longtemps, pour voir ce qui s'est passé juste avant.
-- Un module par machine : le client et le serveur ont chacun leur journal.

local RunService = game:GetService("RunService")

local CAPACITY = 200
local SLOW_SECTION = 0.03 -- une section plus longue que ça (s) est notée « lente »

export type Entry = { t: number, label: string, duration: number? }

local Trace = {}

Trace.startClock = os.clock() -- premier require = début de la session sur cette machine
Trace.side = if RunService:IsServer() then "serveur" else "client"

local entries: { Entry } = table.create(CAPACITY)
local head = 0

local function push(entry: Entry)
	head = head % CAPACITY + 1
	entries[head] = entry
end

-- Secondes depuis le début de la session (lisible dans les rapports)
function Trace.since(t: number?): number
	return (t or os.clock()) - Trace.startClock
end

function Trace.mark(label: string)
	push({ t = os.clock(), label = label })
end

-- Début d'une section ; appeler la fonction renvoyée à la fin.
-- onlySlow = true : la section n'entre dans le journal que si elle est lente (pour les
-- sections très fréquentes, ex. chaque tick de simulation). Pas de yield (task.wait,
-- WaitForChild…) entre le début et la fin : utiliser Trace.mark / Trace.done dans ce cas.
function Trace.section(label: string, onlySlow: boolean?): () -> ()
	debug.profilebegin(label)
	local t0 = os.clock()
	return function()
		debug.profileend()
		local d = os.clock() - t0
		if onlySlow and d < SLOW_SECTION then
			return
		end
		push({ t = t0, label = label, duration = d })
		if d >= SLOW_SECTION then
			print(string.format("[Trace %s] %.1fs  %s : %.0f ms", Trace.side, Trace.since(t0), label, d * 1000))
		end
	end
end

-- Connexion mesurée : chaque appel est une section (notée seulement si lente)
function Trace.connect(signal: RBXScriptSignal, label: string, fn: (...any) -> ()): RBXScriptConnection
	return signal:Connect(function(...)
		local done = Trace.section(label, true)
		fn(...)
		done()
	end)
end

-- Événement « label terminé (x ms) » mesuré depuis t0 (peut englober des attentes)
function Trace.done(label: string, t0: number)
	local d = os.clock() - t0
	push({ t = t0, label = label, duration = d })
	if d >= SLOW_SECTION then
		print(string.format("[Trace %s] %.1fs  %s : %.0f ms", Trace.side, Trace.since(t0), label, d * 1000))
	end
end

-- Événements entre `from` et `to` (os.clock), du plus ancien au plus récent
function Trace.between(from: number, to: number): { Entry }
	local out = {}
	for i = 1, CAPACITY do
		local e = entries[(head + i - 1) % CAPACITY + 1]
		if e and e.t >= from and e.t <= to then
			table.insert(out, e)
		end
	end
	table.sort(out, function(a, b)
		return a.t < b.t
	end)
	return out
end

-- Les `n` derniers événements, du plus ancien au plus récent
function Trace.recent(n: number): { Entry }
	local out = Trace.between(-math.huge, math.huge)
	return { table.unpack(out, math.max(1, #out - n + 1), #out) }
end

function Trace.format(e: Entry): string
	if e.duration then
		return string.format("  %6.2fs  %s (%.0f ms)", Trace.since(e.t), e.label, e.duration * 1000)
	end
	return string.format("  %6.2fs  %s", Trace.since(e.t), e.label)
end

return Trace
