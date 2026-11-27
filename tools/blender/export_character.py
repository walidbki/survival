# Exporte un personnage construit par build_<perso>.py vers Roblox :
#   - une texture "palette" (une case 64 px par matiere) : couleur + metal/rugosite ;
#   - chaque piece garde UNE matiere (la palette), ses faces sont placees sur leur case ;
#   - les faces de la matiere "Glow" sont separees en "<Piece>Glow" (Neon dans Roblox) ;
#   - un GLB (Y en haut) + un JSON de rig pour le jeu (coordonnees Roblox : X droite du perso,
#     Y haut, -Z devant ; 1 unite Blender = 1 stud).
# Lancer : blender -b <Perso.blend> --python tools/blender/export_character.py -- \
#          <Collection> <sortie.glb> <dossier_palette> <rig.json>
import bpy, bmesh, json, sys, os, zlib, struct
from mathutils import Vector

COLL, GLB, PAL_DIR, RIG_JSON = sys.argv[sys.argv.index("--") + 1:][:4]
GRID, SW = 4, 64           # 4 x 4 cases de 64 px -> 256 px
SIZE = GRID * SW
GLOW = "Glow"

col = bpy.data.collections[COLL]
objs = sorted([o for o in col.objects if o.type == "MESH"], key=lambda o: o.name)

def principled(m):
    return next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")

def to_srgb(c):
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055

# --- palette ---
names = sorted({s.material.name for o in objs for s in o.material_slots if s.material} - {GLOW})
assert len(names) <= GRID * GRID, f"trop de matieres : {len(names)}"
slot = {n: i for i, n in enumerate(names)}

def write_png(path, pixel):  # pixel(x, y) -> (r, g, b) 0..255
    raw = bytearray()
    for y in range(SIZE):
        raw.append(0)
        for x in range(SIZE):
            raw.extend(pixel(x, y))
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(data)

props = {}
for n in names:
    b = principled(bpy.data.materials[n])
    rgb = tuple(round(to_srgb(c) * 255) for c in b.inputs["Base Color"].default_value[:3])
    props[n] = (rgb, b.inputs["Roughness"].default_value, b.inputs["Metallic"].default_value)

def cell(x, y):  # y image = 0 en haut
    i = (y // SW) * GRID + (x // SW)
    return names[i] if i < len(names) else None

os.makedirs(PAL_DIR, exist_ok=True)
base_png = os.path.join(PAL_DIR, f"{COLL}_palette.png")
mr_png = os.path.join(PAL_DIR, f"{COLL}_palette_mr.png")
write_png(base_png, lambda x, y: props[cell(x, y)][0] if cell(x, y) else (128, 128, 128))
write_png(mr_png, lambda x, y: (255, round(props[cell(x, y)][1] * 255), round(props[cell(x, y)][2] * 255))
          if cell(x, y) else (255, 200, 0))

def uv_of(n):  # centre de la case (UV : v = 0 en bas de l'image)
    i = slot[n]
    cx, cy = i % GRID, i // GRID
    return ((cx + 0.5) / GRID, 1 - (cy + 0.5) / GRID)

# --- materiau palette ---
pal = bpy.data.materials.new(f"{COLL}Palette")
pal.use_nodes = True
nt = pal.node_tree
bsdf = principled(pal)
tb = nt.nodes.new("ShaderNodeTexImage"); tb.image = bpy.data.images.load(base_png); tb.interpolation = "Closest"
tm = nt.nodes.new("ShaderNodeTexImage"); tm.image = bpy.data.images.load(mr_png); tm.interpolation = "Closest"
tm.image.colorspace_settings.name = "Non-Color"
sep = nt.nodes.new("ShaderNodeSeparateColor")
nt.links.new(tb.outputs["Color"], bsdf.inputs["Base Color"])
nt.links.new(tm.outputs["Color"], sep.inputs[0])
nt.links.new(sep.outputs[1], bsdf.inputs["Roughness"])
nt.links.new(sep.outputs[2], bsdf.inputs["Metallic"])

glow_mat = bpy.data.materials.get(GLOW)

# --- UV + separation des faces qui brillent ---
export = []
glow_parent = {}
for o in objs:
    me = o.data
    mats = [s.material.name if s.material else None for s in o.material_slots]
    has_glow = GLOW in mats
    if has_glow:
        gme = me.copy()
        gme.name = o.name + "Glow"
        gob = bpy.data.objects.new(o.name + "Glow", gme)
        gob.matrix_world = o.matrix_world.copy()
        col.objects.link(gob)
        gbm = bmesh.new(); gbm.from_mesh(gme)
        bmesh.ops.delete(gbm, geom=[f for f in gbm.faces if mats[f.material_index] != GLOW], context="FACES")
        for f in gbm.faces:
            f.material_index = 0
        gbm.to_mesh(gme); gbm.free()
        gme.materials.clear(); gme.materials.append(glow_mat)
        export.append(gob)
        glow_parent[gob.name] = o.name
    bm = bmesh.new(); bm.from_mesh(me)
    if has_glow:
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if mats[f.material_index] == GLOW], context="FACES")
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        u = uv_of(mats[f.material_index])
        f.material_index = 0
        for l in f.loops:
            l[uv].uv = u
    bm.to_mesh(me); bm.free()
    me.materials.clear(); me.materials.append(pal)
    me.name = o.name
    export.append(o)

# --- rig JSON (coordonnees Roblox : (x, y, z) Blender -> (-x, z, y)) ---
def rb(v):
    return [round(-v[0], 4), round(v[2], 4), round(v[1], 4)]

def world_center(o):
    vs = [o.matrix_world @ v.co for v in o.data.vertices]
    return Vector([(min(v[i] for v in vs) + max(v[i] for v in vs)) / 2 for i in range(3)])

rig = json.loads(bpy.context.scene["rig"])
tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in export}
out = {
    "Parts": {o.name: {"Center": rb(world_center(o)), "Triangles": tris[o.name]} for o in export},
    "Glow": glow_parent,
    "Root": {"Center": rb(rig["Root"]["Center"]),
             "Size": [rig["Root"]["Size"][0], rig["Root"]["Size"][2], rig["Root"]["Size"][1]]},
    "HipHeight": round(rig["Root"]["Center"][2] - rig["Root"]["Size"][2] / 2, 4),
    "Joints": [{"Name": n, "Part0": a, "Part1": b, "Pos": rb(p)} for n, a, b, p in rig["Joints"]],
    "Height": round(max((o.matrix_world @ v.co).z for o in export for v in o.data.vertices), 4),
}
with open(RIG_JSON, "w", encoding="utf-8") as f:
    json.dump(out, f, indent=2, ensure_ascii=False)

# --- export GLB : seulement les pieces du personnage ---
for o in bpy.context.scene.objects:
    o.select_set(False)
for o in export:
    o.select_set(True)
bpy.context.view_layer.objects.active = export[0]
bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True,
                          export_apply=True, export_materials="EXPORT", export_cameras=False,
                          export_lights=False)
print("EXPORT", GLB, len(export), "meshes,", sum(tris.values()), "triangles, palette", names)
