// Génère src/world/Arena.model.json à partir de src/shared/ArenaConfig.json.
//
//   node tools/generate_arena.js
//
// Guide technique §2 : arène compacte, limites cachées par un relief qui
// bloque le regard + brouillard. Tout le décor est statique, ancré, sans
// collision ni ombre ; seul le mur invisible (Wall) arrête le joueur.
// La génération est déterministe (graine ArenaConfig.Seed).
//
// Couches du sol (le sol de base a son dessus à GroundTop, sous Y = 0, pour que
// les effets posés à Y ≈ 0.03 par les scripts restent au-dessus de tout) :
// les disques plats sont empilés tous les 0.03 studs pour éviter le scintillement.
//
// Les rochers et arbres sont des Parts provisoires : ils seront remplacés par
// le kit modulaire en meshes (guide §2.1).

const fs = require("fs");
const path = require("path");

const root = path.join(__dirname, "..");
const cfg = JSON.parse(fs.readFileSync(path.join(root, "src/shared/ArenaConfig.json"), "utf8"));
const configLuau = fs.readFileSync(path.join(root, "src/shared/Config.luau"), "utf8");

function readCamera(key) {
	const m = configLuau.match(new RegExp(`Config\\.Camera\\s*=\\s*{[^}]*?${key}\\s*=\\s*([\\d.]+)`));
	if (!m) throw new Error(`Config.Camera.${key} introuvable dans Config.luau`);
	return parseFloat(m[1]);
}

// --- Aléatoire déterministe -------------------------------------------------
function makeRng(start) {
	let seed = start >>> 0;
	return function () {
		seed = (seed + 0x6d2b79f5) >>> 0;
		let t = seed;
		t = Math.imul(t ^ (t >>> 15), t | 1);
		t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
		return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
	};
}
// `rand` est réassigné le temps de tirer les arbres de l'arène (graine à part) : ajouter
// ou régler les arbres ne change pas le reste de la map.
const mainRand = makeRng(cfg.Seed);
const treeRand = makeRng(cfg.Seed ^ 0x9e3779b9);
let rand = mainRand;
const range = (a, b) => a + rand() * (b - a);
const pick = (list) => list[Math.floor(rand() * list.length)];

// --- Géométrie ---------------------------------------------------------------
const R = cfg.Radius; // rayon jouable
const WALL_R = R + 2; // centre du mur invisible
const G = cfg.GroundTop;
const L = {
	scree: [G + 0.03, G + 0.06], // éboulis sous la bordure (alternés, hors de l'arène)
	farGrass: [G + 0.09, G + 0.12], // herbe sombre plus loin (hors de l'arène)
	grassPatch: G + 0.03, // décals dans l'arène : même hauteur que les éboulis, sans chevauchement
	dirtPatch: G + 0.06,
	path: [G + 0.09, G + 0.12],
	plazaRim: G + 0.15,
	plaza: G + 0.18,
	detail: G + 0.21,
	treeBase: G + 0.24,
};

const yawM = (a) => {
	const c = Math.cos(a), s = Math.sin(a);
	return [[c, 0, s], [0, 1, 0], [-s, 0, c]];
};
const rotX = (a) => {
	const c = Math.cos(a), s = Math.sin(a);
	return [[1, 0, 0], [0, c, -s], [0, s, c]];
};
const rotZ = (a) => {
	const c = Math.cos(a), s = Math.sin(a);
	return [[c, -s, 0], [s, c, 0], [0, 0, 1]];
};
const mul = (A, B) => A.map((row) => [0, 1, 2].map((j) => row[0] * B[0][j] + row[1] * B[1][j] + row[2] * B[2][j]));
const IDENTITY = [[1, 0, 0], [0, 1, 0], [0, 0, 1]];
const UPRIGHT_CYL = rotZ(Math.PI / 2); // l'axe X du cylindre devient vertical

const r3 = (n) => Math.round(n * 1000) / 1000;
const color = (rgb, jitter = 0) => {
	const k = 1 + (jitter ? range(-jitter, jitter) : 0);
	return rgb.map((c) => r3(Math.min(255, Math.max(0, c * k)) / 255));
};
const cframe = (pos, m = IDENTITY) => ({ CFrame: { position: pos.map(r3), orientation: m.map((row) => row.map((n) => Math.round(n * 1e6) / 1e6)) } });

const DECOR = { Anchored: true, Locked: true, CanCollide: false, CanTouch: false, CanQuery: false, CastShadow: false };
// Support invisible d'un Texture. Forme et matière explicites : la synchro live de Rojo
// réutilise les instances de même nom et garderait sinon une ancienne forme (ex. cylindre).
const DECAL_PART = { ...DECOR, Transparency: 1, Shape: "Block", Material: "SmoothPlastic", Color: [1, 1, 1] };

function part(name, props, className = "Part") {
	return { name, className, properties: { ...DECOR, ...props } };
}

// Texture peinte de la matière (MaterialVariant de cfg.Ground), si elle existe
const variantOf = (material) => (cfg.Ground && cfg.Ground.Materials[material] ? { MaterialVariant: cfg.Ground.Materials[material].Name } : {});

function disc(name, x, z, radius, top, rgb, material, jitter = 0.04) {
	return part(name, {
		...variantOf(material),
		Shape: "Cylinder",
		Size: [0.2, r3(radius * 2), r3(radius * 2)],
		CFrame: cframe([x, top - 0.1, z], UPRIGHT_CYL),
		Color: color(rgb, jitter),
		Material: material,
	});
}

// --- Caméra : évite les décors qui cacheraient le joueur près du bord --------
const camYaw = (readCamera("Yaw") * Math.PI) / 180;
const camPitch = (readCamera("Pitch") * Math.PI) / 180;
const camDist = readCamera("Distance");
const camDir = [Math.sin(camYaw), Math.cos(camYaw)]; // direction (x, z) du joueur vers la caméra
const camHoriz = camDist * Math.cos(camPitch);
const camHeight = camDist * Math.sin(camPitch);
const FOCUS_Y = 2.5; // hauteur visée sur le personnage

// Hauteur max d'un objet de rayon `radius` posé en (x, z) pour ne jamais couper
// la ligne de vue caméra → joueur, pour un joueur collé au bord de l'arène.
function heightLimit(x, z, radius) {
	const a0 = Math.atan2(z, x);
	let limit = Infinity;
	for (let i = -24; i <= 24; i++) {
		const a = a0 + (i / 24) * 0.9;
		const qx = Math.cos(a) * R, qz = Math.sin(a) * R;
		// projection de l'objet sur le segment horizontal joueur → caméra
		const rx = x - qx, rz = z - qz;
		const t = (rx * camDir[0] + rz * camDir[1]) / camHoriz;
		if (t <= 0 || t > 1.2) continue;
		const lateral = Math.abs(rx * camDir[1] - rz * camDir[0]);
		if (lateral > radius + 2) continue;
		// marge de 55 % : le côté caméra reste bas et lisible (pas seulement « pas masquant »)
		limit = Math.min(limit, FOCUS_Y + camHeight * t * 0.45);
	}
	return limit;
}
// 1 = côté caméra, -1 = côté opposé
const camSide = (a) => Math.cos(a) * camDir[0] + Math.sin(a) * camDir[1];

// --- Mur invisible ------------------------------------------------------------
const wall = [];
for (let i = 0; i < cfg.WallSegments; i++) {
	const a = (i / cfg.WallSegments) * Math.PI * 2;
	const len = ((2 * Math.PI * WALL_R) / cfg.WallSegments) * 1.08;
	const x = Math.cos(a) * WALL_R, z = Math.sin(a) * WALL_R;
	// la face du segment (axe X local) est tangente au cercle
	wall.push({
		name: "Wall",
		className: "Part",
		properties: {
			Anchored: true,
			Locked: true,
			CanCollide: true,
			CanTouch: false,
			CastShadow: false,
			Transparency: 1,
			Size: [r3(len), cfg.WallHeight, 4],
			CFrame: cframe([x, G + cfg.WallHeight / 2, z], yawM(-a + Math.PI / 2)),
		},
	});
}

// --- Sol -------------------------------------------------------------------
// Textures peintes (assets/vfx/ground, voir tools/prepare_ground.py), IDs dans cfg.Ground.
// - Matières : un MaterialVariant par matière (Grass, LeafyGrass, Ground, Cobblestone,
//   Pebble), déclaré dans MaterialService (default.project.json, écrit plus bas).
// - Décals : Parts invisibles très fines portant un Texture (face du dessus) qui affiche
//   une case d'un atlas (StudsPerTile = taille × colonnes, OffsetStuds = case).
const GT = cfg.Ground;
if (!GT) throw new Error("ArenaConfig.Ground manquant (IDs des textures du sol)");

const ground = [
	part("Base", {
		Size: [cfg.GroundSize, 20, cfg.GroundSize],
		CFrame: cframe([0, G - 10, 0]),
		Color: [1, 1, 1],
		Material: "Grass",
		...variantOf("Grass"),
		CanCollide: true,
		CanQuery: true,
	}),
];

// Décal : case (col, row) d'un atlas cols×rows, carré de `size` studs, tourné de `yaw`
function decal(name, atlasId, cols, rows, col, row, x, z, size, top, yaw, tint = [1, 1, 1], transparency = 0) {
	return {
		name,
		className: "Part",
		properties: {
			...DECAL_PART,
			Size: [r3(size), 0.05, r3(size)],
			CFrame: cframe([x, top - 0.025, z], yawM(yaw)),
		},
		children: [
			{
				name: "Texture",
				className: "Texture",
				properties: {
					Face: "Top",
					Texture: atlasId,
					StudsPerTileU: r3(size * cols),
					StudsPerTileV: r3(size * rows),
					OffsetStudsU: r3(col * size),
					OffsetStudsV: r3(row * size),
					Color3: tint.map(r3),
					Transparency: transparency,
				},
			},
		],
	};
}

// Orientation qui garde le « haut » d'une image vers le haut de l'écran (fleurs, champignons…)
const SCREEN_UP_YAW = camYaw + Math.PI;
const tintJitter = (k) => {
	const f = 1 + range(-k, k);
	return [f, f, f];
};

// Place centrale (pavés) et son pourtour de terre
ground.push(disc("PlazaRim", 0, 0, cfg.PlazaRadius + 3, L.plazaRim, [255, 255, 255], "Ground", 0));
ground.push(disc("Plaza", 0, 0, cfg.PlazaRadius, L.plaza, [255, 255, 255], "Cobblestone", 0));

// Chemins : bande peinte (terre + bords d'herbe) découpée en segments qui suivent la courbe.
// OffsetStudsU suit la distance parcourue : la texture est continue d'un segment à l'autre.
const pathPoints = [];
const halfW = cfg.PathWidth / 2;
const STRIP_W = cfg.PathWidth * 1.6; // la bande inclut les bords d'herbe
const STRIP_TILE = STRIP_W * GT.PathAspect; // longueur d'une répétition de l'image
const SEG = 7;
const pathBase = range(0, Math.PI * 2);
for (let k = 0; k < cfg.PathCount; k++) {
	const a = pathBase + (k / cfg.PathCount) * Math.PI * 2 + range(-0.25, 0.25);
	const dir = [Math.cos(a), Math.sin(a)];
	const perp = [-dir[1], dir[0]];
	const amp = range(6, 14), freq = range(0.025, 0.045), phase = range(0, Math.PI * 2);
	const at = (r) => {
		const fade = Math.max(0, Math.min(1, (r - cfg.PlazaRadius) / 30));
		const lat = Math.sin(r * freq + phase) * amp * fade;
		return [dir[0] * r + perp[0] * lat, dir[1] * r + perp[1] * lat];
	};
	let dist = range(0, STRIP_TILE), i = 0;
	for (let r = cfg.PlazaRadius - 1; r < R + 6; r += SEG, i++) {
		const p0 = at(r), p1 = at(r + SEG);
		const dx = p1[0] - p0[0], dz = p1[1] - p0[1];
		const len = Math.hypot(dx, dz);
		const cx = (p0[0] + p1[0]) / 2, cz = (p0[1] + p1[1]) / 2;
		pathPoints.push([cx, cz]);
		// axe X local le long du chemin
		const yaw = Math.atan2(-dz, dx);
		ground.push({
			name: "Path",
			className: "Part",
			properties: {
				...DECAL_PART,
				Size: [r3(len + 1.2), 0.05, r3(STRIP_W)],
				CFrame: cframe([cx, L.path[i % 2] - 0.025, cz], yawM(yaw)),
			},
			children: [
				{
					name: "Texture",
					className: "Texture",
					properties: {
						Face: "Top",
						Texture: GT.Path,
						StudsPerTileU: r3(STRIP_TILE),
						StudsPerTileV: r3(STRIP_W),
						OffsetStudsU: r3(dist % STRIP_TILE),
						OffsetStudsV: 0,
					},
				},
			],
		});
		dist += len;
	}
}
const nearPath = (x, z, margin) => pathPoints.some(([px, pz]) => (px - x) ** 2 + (pz - z) ** 2 < (halfW + margin) ** 2);
const nearPlaza = (x, z, margin) => Math.hypot(x, z) < cfg.PlazaRadius + 3 + margin;

// --- Arbres-obstacles dans l'arène : positions ---------------------------------
// Base ronde (rayon r) = zone de collision. Hors place, chemins et abords du mur.
const TC = cfg.Trees;
const arenaTrees = [];
if (TC) {
	rand = treeRand;
	const rMax = R - TC.EdgeMargin;
	for (let t = 0; t < 10000 && arenaTrees.length < TC.Count; t++) {
		const d = Math.sqrt(range((TC.MinCenter / rMax) ** 2, 1)) * rMax; // uniforme en surface
		const a = range(0, Math.PI * 2);
		const x = Math.cos(a) * d, z = Math.sin(a) * d;
		const r = range(TC.BaseRadius[0], TC.BaseRadius[1]);
		if (nearPath(x, z, r + TC.PathMargin)) continue;
		if (arenaTrees.some((o) => Math.hypot(o.x - x, o.z - z) < TC.Spacing)) continue;
		arenaTrees.push({ x, z, r, isPine: rand() < TC.PineRatio, height: range(TC.Height[0], TC.Height[1]) });
	}
	rand = mainRand;
}
const underTree = (x, z, margin) => arenaTrees.some((o) => (o.x - x) ** 2 + (o.z - z) ** 2 < (o.r + margin) ** 2);

// Décals sans chevauchement à l'intérieur de l'arène
function scatter(count, rMin, rMax, accept, tries = 6000) {
	const placed = [];
	for (let t = 0; t < tries && placed.length < count; t++) {
		const radius = range(rMin, rMax);
		const d = Math.sqrt(rand()) * (R - 2 - radius);
		const a = range(0, Math.PI * 2);
		const x = Math.cos(a) * d, z = Math.sin(a) * d;
		if (placed.some((p) => (p.x - x) ** 2 + (p.z - z) ** 2 < (p.radius + radius) ** 2)) continue;
		if (accept && !accept(x, z, radius)) continue;
		placed.push({ x, z, radius });
	}
	return placed;
}

// Variations d'herbe (grandes taches douces) : cassent la répétition de la texture de base
for (const p of scatter(70, 8, 16)) {
	const cell = Math.floor(rand() * 4);
	ground.push(decal("GrassPatch", GT.DecalGrass, 2, 2, cell % 2, Math.floor(cell / 2), p.x, p.z, p.radius * 2, L.grassPatch, range(0, Math.PI * 2), tintJitter(0.06).map((v, i) => v * [0.8, 0.86, 0.74][i]), 0.2));
}

// Taches de terre, loin de la place
for (const p of scatter(22, 6, 11, (x, z, r) => !nearPlaza(x, z, r))) {
	const cell = Math.floor(rand() * 4);
	ground.push(decal("DirtPatch", GT.DecalDirt, 2, 2, cell % 2, Math.floor(cell / 2), p.x, p.z, p.radius * 2, L.dirtPatch, range(0, Math.PI * 2), tintJitter(0.05)));
}

// Fleurs et petits détails, hors chemins et place (orientés vers le haut de l'écran)
// Atlas détails (4×2) : cailloux, feuilles, champignons, mousse / herbe haute, branche, flaque, pierres
const DETAIL_SIZE = [3, 3.2, 3.2, 3.6, 3.4, 3.6, 6, 4];
const ok = (x, z, r) => !nearPath(x, z, r + 1) && !nearPlaza(x, z, r + 1);
const smalls = scatter(110, 1.6, 3.2, ok);
// (les tirages sont faits même sous un arbre : le reste de la map ne bouge pas)
smalls.forEach((p, i) => {
	const yaw = SCREEN_UP_YAW + range(-0.25, 0.25);
	let d;
	if (i % 2 === 0) {
		const cell = Math.floor(rand() * 4);
		d = decal("Flowers", GT.DecalFlowers, 2, 2, cell % 2, Math.floor(cell / 2), p.x, p.z, range(3.2, 4.6), L.detail, yaw);
	} else {
		const cell = Math.floor(rand() * 8);
		d = decal("Detail", GT.DecalDetails, 4, 2, cell % 4, Math.floor(cell / 4), p.x, p.z, DETAIL_SIZE[cell] * range(0.85, 1.15), L.detail, yaw);
	}
	if (!underTree(p.x, p.z, p.radius + 1)) ground.push(d);
});

// Base ronde des arbres : tache de terre (montre la zone bloquée) + cylindre invisible
// qui arrête le joueur. Les ennemis sont arrêtés côté serveur (TreeObstacles.luau).
const treeCollisions = [];
rand = treeRand;
for (const t of arenaTrees) {
	const cell = Math.floor(rand() * 4);
	ground.push(decal("TreeBase", GT.DecalDirt, 2, 2, cell % 2, Math.floor(cell / 2), t.x, t.z, t.r * 3, L.treeBase, range(0, Math.PI * 2), tintJitter(0.05).map((v) => v * 0.85)));
	treeCollisions.push({
		name: "TreeCollision",
		className: "Part",
		properties: {
			...DECOR,
			CanCollide: true,
			Transparency: 1,
			Shape: "Cylinder",
			Material: "SmoothPlastic",
			Size: [16, r3(t.r * 2), r3(t.r * 2)],
			CFrame: cframe([t.x, G + 8, t.z], UPRIGHT_CYL),
		},
	});
}
rand = mainRand;

// --- Bordure : éboulis, rochers en anneaux, arbres -------------------------
const border = [];

// Éboulis plats sous les rochers (cachent l'herbe entre les blocs)
{
	const n = Math.round((2 * Math.PI * (WALL_R + 40)) / 30);
	for (let i = 0; i < n; i++) {
		const a = (i / n) * Math.PI * 2 + range(-0.02, 0.02);
		const radius = range(20, 28);
		const d = WALL_R + radius * 0.9 + range(0, 50);
		border.push(disc("Scree", Math.cos(a) * d, Math.sin(a) * d, radius, L.scree[i % 2], [255, 255, 255], "Pebble", 0.06));
	}
	// second anneau, plus loin
	for (let i = 0; i < n; i++) {
		const a = ((i + 0.5) / n) * Math.PI * 2;
		const radius = range(22, 28);
		const d = WALL_R + 60 + radius;
		border.push(disc("FarGrass", Math.cos(a) * d, Math.sin(a) * d, radius, L.farGrass[i % 2], [255, 255, 255], "LeafyGrass", 0.06));
	}
}

// Kit modulaire (guide §2.1) : meshes de assets/environment/EnvKit.blend, envoyés sur Roblox.
// Chaque objet = une Part invisible portant un SpecialMesh : même MeshId partagé par
// toutes les copies, texture « peinte » en niveaux de gris teintée par VertexColor.
//
// La caméra ne tourne jamais : chaque mesh est une variante pré-tournée dont on a retiré
// les faces que la caméra ne peut pas voir (dos, dessous, partie enterrée). Les objets sont
// donc posés SANS rotation aléatoire (seulement ±TILT, couvert par la marge du découpage).
// Pour chaque variante, Kit donne en mètres (repère Roblox) :
//   Full = taille avant découpage, Culled = taille après, Offset = décalage du centre.
const KIT = cfg.Kit;
if (!KIT) throw new Error("ArenaConfig.Kit manquant (IDs des meshes du kit)");

// Couleurs multipliées par la texture du kit (> 1 autorisé pour éclaircir)
const TINT = {
	rock: [[0.7, 0.67, 0.62], [0.76, 0.71, 0.63], [0.62, 0.62, 0.62], [0.72, 0.69, 0.6]],
	pine: [[0.36, 0.62, 0.38], [0.3, 0.55, 0.36], [0.4, 0.66, 0.4]],
	leaves: [[0.46, 0.7, 0.34], [0.54, 0.74, 0.36], [0.42, 0.66, 0.34]],
	trunk: [[0.62, 0.46, 0.32], [0.56, 0.42, 0.3]],
	bush: [[0.44, 0.66, 0.34], [0.5, 0.7, 0.36], [0.4, 0.62, 0.32]],
};
const tint = (list) => {
	const k = 1 + range(-0.05, 0.05);
	return pick(list).map((c) => r3(c * k));
};

// Variante au hasard d'un modèle (« Rock_A » -> « Rock_A_0 », « Rock_A_1 »…)
const VARIANTS = {};
for (const name of Object.keys(KIT)) {
	const base = name.replace(/_\d+$/, "");
	(VARIANTS[base] = VARIANTS[base] || []).push(name);
}
const variant = (base) => pick(VARIANTS[base]);

// size = taille voulue de l'objet complet en studs [x, y, z] ; base au sol, enfoncée de `sink` × hauteur
function kitMesh(kind, x, z, size, m, vertexColor, sink = 0.1, baseY = G) {
	const k = KIT[kind];
	const s = size.map((v, i) => v / k.Full[i]); // studs par mètre, par axe
	const off = [0, 1, 2].map((i) => k.Offset[i] * s[i]);
	const roff = m.map((row) => row[0] * off[0] + row[1] * off[1] + row[2] * off[2]);
	const cy = baseY + size[1] / 2 - size[1] * sink;
	return {
		name: kind,
		className: "Part",
		properties: {
			...DECOR,
			Size: k.Culled.map((v, i) => r3(Math.max(v * s[i], 0.05))),
			CFrame: cframe([x + roff[0], cy + roff[1], z + roff[2]], m),
		},
		children: [
			{
				name: "Mesh",
				className: "SpecialMesh",
				properties: {
					MeshType: "FileMesh",
					MeshId: k.MeshId,
					TextureId: k.TextureId,
					Scale: [0, 1, 2].map((i) => Math.round(((s[i] * k.Culled[i]) / k.MeshSize[i]) * 1e5) / 1e5),
					VertexColor: vertexColor,
				},
			},
		],
	};
}

// Taille de l'objet complet pour une hauteur donnée (proportions du mesh, légère variation)
function kitSize(kind, height, spread = 0.15) {
	const n = KIT[kind].Full;
	const s = height / n[1];
	return [n[0] * s * range(1 - spread, 1 + spread), height, n[2] * s * range(1 - spread, 1 + spread)];
}

// Petite rotation seulement : le découpage des faces suppose l'orientation d'origine
const TILT = 0.12;
const smallTilt = (amount) => mul(yawM(range(-TILT, TILT)), mul(rotX(range(-amount, amount)), rotZ(range(-amount, amount))));

// Anneaux de rochers, du plus bas (contre le mur) au plus haut (au loin)
const RINGS = [
	{ dMin: 1, dMax: 12, hMin: 3, hMax: 8, spacing: 10, parts: 1, kinds: ["Rock_A", "Rock_B", "Rock_C", "Bush", "Bush"] },
	{ dMin: 10, dMax: 38, hMin: 8, hMax: 22, spacing: 16, parts: 2, kinds: ["Rock_A", "Rock_C", "Cliff_B"] },
	{ dMin: 36, dMax: 85, hMin: 24, hMax: 50, spacing: 25, parts: 2, kinds: ["Cliff_A", "Cliff_B", "Cliff_B"] },
	// derrière la caméra, cet anneau n'est jamais vu : on l'omet de ce côté
	{ dMin: 85, dMax: 150, hMin: 45, hMax: 80, spacing: 34, parts: 1, kinds: ["Cliff_A", "Cliff_B"], skipCamSide: 0.4 },
];
for (const ring of RINGS) {
	const mid = WALL_R + (ring.dMin + ring.dMax) / 2;
	const n = Math.round((2 * Math.PI * mid) / ring.spacing);
	for (let i = 0; i < n; i++) {
		const a = (i / n) * Math.PI * 2 + (range(-0.4, 0.4) / n) * Math.PI;
		if (ring.skipCamSide !== undefined && camSide(a) > ring.skipCamSide) continue;
		for (let p = 0; p < ring.parts; p++) {
			const kind = variant(pick(ring.kinds));
			let h = range(ring.hMin, ring.hMax) * (p ? 0.65 : 1);
			let size = kitSize(kind, h);
			const dist = WALL_R + range(ring.dMin, ring.dMax) + Math.max(size[0], size[2]) * 0.3;
			const aa = a + (p ? range(-0.5, 0.5) * (ring.spacing / mid) : 0);
			const x = Math.cos(aa) * dist, z = Math.sin(aa) * dist;
			const limit = heightLimit(x, z, Math.max(size[0], size[2]) * 0.5) / 1.1;
			if (limit < h) {
				h = limit;
				size = kitSize(kind, h);
			}
			if (h < 1.5) continue;
			const isBush = kind.startsWith("Bush");
			border.push(kitMesh(kind, x, z, size, smallTilt(isBush ? 0.04 : TILT), tint(isBush ? TINT.bush : TINT.rock), isBush ? 0.15 : 0.12));
		}
	}
}

// Arbres : sapins et feuillus (tronc + feuillage, deux meshes teintés séparément)
{
	let placed = 0;
	const spots = [];
	for (let t = 0; t < 4000 && placed < 70; t++) {
		const a = range(0, Math.PI * 2);
		const d = WALL_R + range(3, 75);
		const x = Math.cos(a) * d, z = Math.sin(a) * d;
		const isPine = rand() < 0.6;
		const height = isPine ? range(18, 30) : range(14, 22);
		const canopyH = height * (isPine ? 0.8 : 0.55);
		const canopyKind = variant(isPine ? "Pine" : "Broadleaf");
		const canopy = kitSize(canopyKind, canopyH, 0.1);
		if (heightLimit(x, z, Math.max(canopy[0], canopy[2]) * 0.5) < height) continue;
		if (spots.some((s) => Math.hypot(s[0] - x, s[1] - z) < 12)) continue;
		spots.push([x, z]);
		placed++;
		const yaw = smallTilt(0);
		const trunkH = height * (isPine ? 0.35 : 0.6);
		const trunkW = height * 0.08;
		border.push(kitMesh(variant("Trunk"), x, z, [trunkW, trunkH, trunkW], yaw, tint(TINT.trunk), 0.05));
		const canopyBase = G + height - canopyH;
		border.push(kitMesh(canopyKind, x, z, canopy, yaw, tint(isPine ? TINT.pine : TINT.leaves), 0, canopyBase));
	}
}

// --- Décor du kit : visibilité puis données pour le client ---------------------
// 1) On retire les objets que la caméra ne peut jamais montrer : pour un ensemble de
//    positions du joueur couvrant l'arène, on teste la sphère englobante de chaque objet
//    contre le champ de la caméra (écran jusqu'à 21:9) et la distance de brouillard.
// 2) Les objets restants ne sont PAS mis dans le Workspace (des centaines d'instances à
//    répliquer et construire d'un coup = gel de ~3 s au démarrage) : ils sont écrits en
//    données compactes (src/shared/BorderData.json) que BorderBuilder.client.luau
//    transforme en objets par petits paquets, après l'arrivée du joueur.
const camFov = (readCamera("FieldOfView") * Math.PI) / 180;
const tanY = Math.tan(camFov / 2) * 1.05; // petite marge
const tanX = tanY * 2.3; // écrans larges (21:9)
const FOG_LIMIT = cfg.Fog.End; // au-delà, totalement dans le brouillard
// Repère caméra : rotation = Ry(yaw) * Rx(-pitch), caméra reculée de Distance sur +Z local
const camRot = mul(yawM(camYaw), rotX(-camPitch));
const col = (m, j) => [m[0][j], m[1][j], m[2][j]];
const camRight = col(camRot, 0);
const camUp = col(camRot, 1);
const camLook = col(camRot, 2).map((v) => -v);
const dot3 = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

// Positions du joueur testées : anneaux de l'arène, du bord vers le centre
const viewPoints = [];
for (const r of [R, R - 20, R - 50, R - 100, R - 160]) {
	const n = Math.max(12, Math.round((2 * Math.PI * r) / 12));
	for (let i = 0; i < n; i++) {
		const a = (i / n) * Math.PI * 2;
		viewPoints.push([Math.cos(a) * r, FOCUS_Y, Math.sin(a) * r]);
	}
}
const camPositions = viewPoints.map((f) => [f[0] - camLook[0] * camDist, f[1] - camLook[1] * camDist, f[2] - camLook[2] * camDist]);

// Caméras depuis lesquelles l'objet est dans le champ
function visibleCams(center, radius) {
	const out = [];
	for (const cp of camPositions) {
		const d = [center[0] - cp[0], center[1] - cp[1], center[2] - cp[2]];
		const z = dot3(d, camLook);
		if (z + radius <= 0 || z - radius > FOG_LIMIT) continue;
		const x = Math.abs(dot3(d, camRight));
		const y = Math.abs(dot3(d, camUp));
		const zc = Math.max(z, 0.1);
		if (x - radius * 1.2 <= zc * tanX && y - radius * 1.2 <= zc * tanY) out.push(cp);
	}
	return out;
}

// Occultation : chaque objet gardé devient un obstacle « cœur » (sphère inscrite prudente).
// Un objet est caché si, depuis toutes les caméras qui l'ont dans le champ, la vue vers
// plusieurs points de sa surface traverse un obstacle déjà gardé. Les objets sont traités
// du plus proche du centre au plus éloigné : seuls des objets gardés servent d'obstacle.
const OCC_CELL = 20;
const occGrid = new Map();
const occKey = (cx, cz) => cx + "," + cz;
function addOccluder(center, r) {
	const cx = Math.floor(center[0] / OCC_CELL), cz = Math.floor(center[2] / OCC_CELL);
	const span = Math.ceil(r / OCC_CELL);
	for (let i = -span; i <= span; i++)
		for (let j = -span; j <= span; j++) {
			const k = occKey(cx + i, cz + j);
			if (!occGrid.has(k)) occGrid.set(k, []);
			occGrid.get(k).push({ c: center, r });
		}
}
function segmentBlocked(a, b, self) {
	const dx = b[0] - a[0], dy = b[1] - a[1], dz = b[2] - a[2];
	const len = Math.hypot(dx, dy, dz);
	const steps = Math.ceil(Math.hypot(dx, dz) / (OCC_CELL / 2)) + 1;
	const seen = new Set();
	for (let s = 0; s <= steps; s++) {
		const t = s / steps;
		const k = occKey(Math.floor((a[0] + dx * t) / OCC_CELL), Math.floor((a[2] + dz * t) / OCC_CELL));
		const cell = occGrid.get(k);
		if (!cell) continue;
		for (const o of cell) {
			if (o === self || seen.has(o)) continue;
			seen.add(o);
			// distance du centre de la sphère au segment, avant le point visé
			const px = o.c[0] - a[0], py = o.c[1] - a[1], pz = o.c[2] - a[2];
			const u = (px * dx + py * dy + pz * dz) / (len * len);
			if (u <= 0 || u >= 0.97) continue;
			const qx = px - dx * u, qy = py - dy * u, qz = pz - dz * u;
			if (qx * qx + qy * qy + qz * qz < o.r * o.r) return true;
		}
	}
	return false;
}

const kitKinds = Object.keys(KIT).sort();
const kindIndex = Object.fromEntries(kitKinds.map((k, i) => [k, i + 1]));
const borderData = [];
const keptBorder = [];
let culled = 0, occluded = 0;
const kitObjects = [];
for (const obj of border) {
	const mesh = obj.children && obj.children[0];
	if (!mesh || mesh.className !== "SpecialMesh") keptBorder.push(obj); // disques d'éboulis : restent dans le modèle
	else kitObjects.push(obj);
}
kitObjects.sort((a, b) => Math.hypot(a.properties.CFrame.CFrame.position[0], a.properties.CFrame.CFrame.position[2]) - Math.hypot(b.properties.CFrame.CFrame.position[0], b.properties.CFrame.CFrame.position[2]));
for (const obj of kitObjects) {
	const mesh = obj.children[0];
	const cf = obj.properties.CFrame.CFrame;
	const size = obj.properties.Size;
	const radius = Math.hypot(size[0], size[1], size[2]) / 2;
	const cams = visibleCams(cf.position, radius);
	if (cams.length === 0) {
		culled++;
		continue;
	}
	// Points de la surface visés : sommet, et les quatre côtés à mi-hauteur
	const c = cf.position;
	const hx = size[0] * 0.45, hy = size[1] * 0.45, hz = size[2] * 0.45;
	const probes = [[c[0], c[1] + hy, c[2]], [c[0] + hx, c[1], c[2]], [c[0] - hx, c[1], c[2]], [c[0], c[1], c[2] + hz], [c[0], c[1], c[2] - hz]];
	const seen = cams.some((cp) => probes.some((pt) => !segmentBlocked(cp, pt, null)));
	if (!seen) {
		occluded++;
		continue;
	}
	addOccluder(c, Math.min(size[0], size[1], size[2]) * 0.38);
	const o = cf.orientation;
	const vc = mesh.properties.VertexColor;
	// [type, x, y, z, R00, R01, R02, R10, R11, R12, R20, R21, R22, sx, sy, sz, r, g, b]
	borderData.push([
		kindIndex[obj.name],
		...cf.position.map(r3),
		...o[0].map(r3), ...o[1].map(r3), ...o[2].map(r3),
		...size.map(r3),
		...vc.map(r3),
	]);
}
const borderMeshCount = borderData.length;
border.length = 0;
border.push(...keptBorder);
{
	const json = '{"_comment":"Généré par tools/generate_arena.js. Décor du kit construit par BorderBuilder.client.luau. Kinds = noms dans ArenaConfig.Kit ; Objects = [type (index dans Kinds, à partir de 1), x, y, z, matrice de rotation par lignes (9), taille x, y, z, couleur r, g, b].",\n"Kinds":'
		+ JSON.stringify(kitKinds) + ',\n"Objects":[\n'
		+ borderData.map((e) => JSON.stringify(e)).join(",\n") + "\n]}\n";
	fs.writeFileSync(path.join(root, "src/shared/BorderData.json"), json);
}
console.log(`Décor du kit : ${borderMeshCount} objets gardés, ${culled} hors champ et ${occluded} cachés retirés`);

// --- Arbres-obstacles : meshes et données (src/shared/ArenaTrees.json) ------------
// Lu par ArenaTrees.client.luau (construit les meshes, rend le feuillage transparent
// quand il cache le joueur) et par TreeObstacles.luau (collision des ennemis).
{
	rand = treeRand;
	const trees = [];
	const objects = [];
	const toRow = (treeIndex, obj) => {
		const cf = obj.properties.CFrame.CFrame;
		const o = cf.orientation;
		return [treeIndex, kindIndex[obj.name], ...cf.position.map(r3), ...o[0].map(r3), ...o[1].map(r3), ...o[2].map(r3), ...obj.properties.Size.map(r3), ...obj.children[0].properties.VertexColor.map(r3)];
	};
	arenaTrees.forEach((t, i) => {
		const canopyH = t.height * (t.isPine ? 0.8 : 0.6);
		const canopyKind = variant(t.isPine ? "Pine" : "Broadleaf");
		const canopy = kitSize(canopyKind, canopyH, 0.1);
		const m = smallTilt(0);
		const trunkH = t.height * (t.isPine ? 0.35 : 0.55);
		const trunkW = t.r * 0.8;
		const canopyBase = G + t.height - canopyH;
		objects.push(toRow(i + 1, kitMesh(variant("Trunk"), t.x, t.z, [trunkW, trunkH, trunkW], m, tint(TINT.trunk), 0.05)));
		objects.push(toRow(i + 1, kitMesh(canopyKind, t.x, t.z, canopy, m, tint(t.isPine ? TINT.pine : TINT.leaves), 0, canopyBase)));
		// [x, z, rayon de la base, hauteur, centre Y du feuillage, rayon du feuillage]
		trees.push([t.x, t.z, t.r, t.height, canopyBase + canopyH / 2, Math.max(canopy[0], canopy[2], canopyH) / 2].map(r3));
	});
	rand = mainRand;
	const json = '{"_comment":"Généré par tools/generate_arena.js (ArenaConfig.Trees). Trees = [x, z, rayon de la base (collision), hauteur, centre Y du feuillage, rayon du feuillage]. Objects = [arbre (index dans Trees), type (index dans Kinds), x, y, z, rotation (9), taille x, y, z, couleur r, g, b].",\n"FadeTransparency":'
		+ JSON.stringify(TC ? TC.FadeTransparency : 0.7) + ',\n"Kinds":' + JSON.stringify(kitKinds)
		+ ',\n"Trees":[\n' + trees.map((e) => JSON.stringify(e)).join(",\n")
		+ '\n],\n"Objects":[\n' + objects.map((e) => JSON.stringify(e)).join(",\n") + "\n]}\n";
	fs.writeFileSync(path.join(root, "src/shared/ArenaTrees.json"), json);
	console.log(`Arbres de l'arène : ${trees.length} (${objects.length} meshes)`);
}

// --- Écriture -------------------------------------------------------------------
const model = {
	className: "Model",
	children: [
		{ name: "Wall", className: "Folder", children: wall },
		{ name: "Ground", className: "Folder", children: ground },
		{ name: "Border", className: "Folder", children: border },
		{ name: "Trees", className: "Folder", children: treeCollisions },
	],
};

const lines = ['{"className":"Model","children":['];
model.children.forEach((folder, fi) => {
	lines.push(`{"name":"${folder.name}","className":"Folder","children":[`);
	folder.children.forEach((c, ci) => lines.push(JSON.stringify(c) + (ci < folder.children.length - 1 ? "," : "")));
	lines.push("]}" + (fi < model.children.length - 1 ? "," : ""));
});
lines.push("]}");

const outDir = path.join(root, "src/world");
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, "Arena.model.json"), lines.join("\n") + "\n");
console.log(`Arena.model.json : ${wall.length} murs, ${ground.length} pièces de sol, ${border.length} pièces de bordure (+ ${borderMeshCount} objets du kit en données) (${wall.length + ground.length + border.length} au total)`);

// Brouillard (§2.2) et matériaux du sol : recopiés dans default.project.json
{
	const projectPath = path.join(root, "default.project.json");
	const project = JSON.parse(fs.readFileSync(projectPath, "utf8"));
	project.tree.Lighting = project.tree.Lighting || { $className: "Lighting" };
	project.tree.Lighting.$properties = {
		...(project.tree.Lighting.$properties || {}),
		FogStart: cfg.Fog.Start,
		FogEnd: cfg.Fog.End,
		FogColor: cfg.Fog.Color.map((c) => r3(c / 255)),
	};
	// Textures du sol : un MaterialVariant par matière (motif « Organic » pour casser la
	// répétition) ; les pièces du sol y font référence par leur propriété MaterialVariant
	const ms = { $className: "MaterialService" };
	for (const [base, m] of Object.entries(cfg.Ground.Materials)) {
		ms[m.Name] = {
			$className: "MaterialVariant",
			$properties: { BaseMaterial: base, ColorMap: m.ColorMap, StudsPerTile: m.StudsPerTile, MaterialPattern: "Organic" },
		};
	}
	project.tree.MaterialService = ms;
	fs.writeFileSync(projectPath, JSON.stringify(project, null, 2) + "\n");
}
