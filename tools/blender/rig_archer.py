# Rodeur (archer) : modele Tripo entier (assets/archer/*.fbx) + squelette, comme rig_knight.py.
#   - corps = UN mesh skinne, pas de decoupe : os R15 (LowerTorso, UpperTorso, Head, bras, jambes)
#     + HumanoidRootPart + "Cape" (pan de cape, enfant de LowerTorso) ;
#   - poids : os principal de la zone + voisins selon la distance (articulations souples) ;
#     l'arc est tenu par LeftHand (poids 1 : rigide, il s'oriente avec le poignet), le carquois
#     par UpperTorso, le bas de la cape glisse de LowerTorso vers l'os Cape ;
#   - les bras sont deja baisses dans le modele : sa pose est le repos ;
#   - hauteur 5 studs (1 unite Blender = 1 stud), pieds au sol, face vers -Y.
#   - scene["rig"] : positions des articulations (lues par archer_anims.py) ;
#     scene["joint_bone"] : articulation -> os.
# En tache de fond :
#   blender -b --factory-startup --python tools/blender/rig_archer.py --python tools/blender/archer_anims.py
import bpy, json, os
from mathutils import Matrix, Vector
from mathutils.geometry import intersect_point_line

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))) \
    if "__file__" in globals() else r"C:\Users\Boukh\Desktop\Dev claude\Roblox\survival"
SRC = os.path.join(ROOT, "assets", "archer")
S = 5.0
COLL = "Archer"

if bpy.context.object and bpy.context.object.mode != "OBJECT":
    bpy.ops.object.mode_set(mode="OBJECT")
if bpy.context.window:
    scene = bpy.data.scenes.get("ArcherTripo") or bpy.data.scenes.new("ArcherTripo")
    bpy.context.window.scene = scene
else:
    scene = bpy.context.scene
for o in list(scene.objects):
    bpy.data.objects.remove(o, do_unlink=True)
coll = bpy.data.collections.get(COLL) or bpy.data.collections.new(COLL)
for o in list(coll.objects):
    bpy.data.objects.remove(o, do_unlink=True)
if coll.name not in scene.collection.children:
    scene.collection.children.link(coll)

fbx = next(f for f in os.listdir(SRC) if f.endswith(".fbx"))
before = set(bpy.data.objects)
bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, fbx))
new = [o for o in bpy.data.objects if o not in before]
body = next(o for o in new if o.type == "MESH")
for o in new:
    if o is not body:
        bpy.data.objects.remove(o, do_unlink=True)
for c in list(body.users_collection):
    c.objects.unlink(body)
coll.objects.link(body)
body.data.transform(body.matrix_world)
body.matrix_world = Matrix.Identity(4)
body.name = body.data.name = "Body"
body.data.transform(Matrix.Scale(S, 4))
# (textures ramenees a 1024 px plus bas : Roblox ne va pas au-dela)

# --- os (coordonnees du FBX d'origine, hauteur 1 ; droite du perso = -X, avant = -Y) ---
P = lambda x, y, z: Vector((x, y, z)) * S
BONES = [  # nom, parent, tete, queue
    ("HumanoidRootPart", None, P(0, 0, 0.35), P(0, 0, 0.38)),
    ("LowerTorso", "HumanoidRootPart", P(0, 0, 0.38), P(0, 0, 0.47)),
    ("UpperTorso", "LowerTorso", P(0, 0, 0.47), P(0, -0.01, 0.655)),
    ("Head", "UpperTorso", P(0, -0.01, 0.655), P(0, -0.01, 0.95)),
    # bras courts : epaule sous la cape d'epaule, coude sous la bande doree, poing dore
    ("RightUpperArm", "UpperTorso", P(-0.216, 0.0, 0.584), P(-0.258, -0.014, 0.52)),
    ("RightLowerArm", "RightUpperArm", P(-0.258, -0.014, 0.52), P(-0.278, -0.036, 0.404)),
    ("RightHand", "RightLowerArm", P(-0.278, -0.036, 0.404), P(-0.29, -0.05, 0.31)),
    ("LeftUpperArm", "UpperTorso", P(0.216, -0.034, 0.584), P(0.234, -0.046, 0.52)),
    ("LeftLowerArm", "LeftUpperArm", P(0.234, -0.046, 0.52), P(0.25, -0.07, 0.47)),
    ("LeftHand", "LeftLowerArm", P(0.25, -0.07, 0.47), P(0.29, -0.11, 0.36)),
    # jambes ecartees (pied droit plus a l'exterieur)
    ("RightUpperLeg", "LowerTorso", P(-0.108, -0.032, 0.30), P(-0.122, -0.02, 0.168)),
    ("RightLowerLeg", "RightUpperLeg", P(-0.122, -0.02, 0.168), P(-0.17, -0.032, 0.062)),
    ("RightFoot", "RightLowerLeg", P(-0.17, -0.032, 0.062), P(-0.17, -0.15, 0.02)),
    ("LeftUpperLeg", "LowerTorso", P(0.076, -0.024, 0.30), P(0.082, -0.032, 0.168)),
    ("LeftLowerLeg", "LeftUpperLeg", P(0.082, -0.032, 0.168), P(0.098, -0.04, 0.062)),
    ("LeftFoot", "LeftLowerLeg", P(0.098, -0.04, 0.062), P(0.098, -0.15, 0.02)),
    ("Cape", "LowerTorso", P(-0.02, 0.15, 0.42), P(-0.02, 0.19, 0.10)),
]
JOINT_BONE = {"Root": "LowerTorso", "Waist": "UpperTorso", "Neck": "Head",
              "RightShoulder": "RightUpperArm", "RightElbow": "RightLowerArm", "RightWrist": "RightHand",
              "LeftShoulder": "LeftUpperArm", "LeftElbow": "LeftLowerArm", "LeftWrist": "LeftHand",
              "RightHip": "RightUpperLeg", "RightKnee": "RightLowerLeg", "RightAnkle": "RightFoot",
              "LeftHip": "LeftUpperLeg", "LeftKnee": "LeftLowerLeg", "LeftAnkle": "LeftFoot",
              "Cape": "Cape"}
PARENT = {n: p for n, p, h, t in BONES}
heads = {n: h for n, p, h, t in BONES}
tails = {n: t for n, p, h, t in BONES}
children = {}
for n, p, h, t in BONES:
    children.setdefault(p, []).append(n)

# --- zones (coordonnees d'origine) ---
def on_string(x, y, z):          # corde de l'arc (diagonale dans le plan x-z)
    if not (0.07 < z < 0.89):
        return False
    t = (z - 0.11) / 0.76
    return abs(x - (0.165 + 0.14 * t)) < 0.018 and y < 0.0

def in_quiver(x, y, z):          # carquois en diagonale dans le dos
    if x < -0.2 and z > 0.66 and y > -0.02:     # haut du carquois et fleches (pas le bord de la capuche)
        return True
    xl = 0.02 - (z - 0.54) * 0.97
    return z > 0.5 and y > 0.11 and abs(x - xl) < 0.09

# couleur de la texture sous chaque face (la corde est beige, le bout bas de l'arc dore)
import numpy as np
img = max(bpy.data.images, key=lambda i: i.size[0])
if img.size[0] > 1024:
    img.scale(1024, 1024)
TW, TH = img.size
TEX = np.empty(TW * TH * 4, dtype=np.float32)
img.pixels.foreach_get(TEX)
TEX = TEX.reshape(TH, TW, 4)
UV = body.data.uv_layers.active.data

def face_color(f):
    u = sum(UV[l].uv.x for l in f.loop_indices) / f.loop_total
    v = sum(UV[l].uv.y for l in f.loop_indices) / f.loop_total
    return TEX[int(v % 1 * TH), int(u % 1 * TW), :3]

def is_bow(f):
    """arc + corde (main gauche, +X), teste sur les faces"""
    x, y, z = f.center / S
    r, g, b = face_color(f)
    if x > 0.1 and r > 0.6 and g > 0.5 and b > 0.33:            # corde (beige)
        return True
    if x > 0.24 and z > 0.62:                                    # branche haute
        return True
    if 0.47 <= z <= 0.62 and x > 0.265 and (x > 0.29 or y < -0.12):   # poignee au-dessus du poing
        return True
    if 0.135 <= z < 0.47 and x > 0.205 and y < 0.04:             # branche basse (hors botte)
        return not (0.355 <= z and x < 0.24)
    gold = r > 0.8 and g > 0.45 and b < 0.2
    if z < 0.135 and x > 0.15 and y < 0.04 and gold:                # bout dore
        return True
    if z < 0.25 and x > 0.185 and y < 0.04 and gold:                # bague doree du bas
        return True
    return False

def zone(c):
    """-> (os principal, {os autorise: facteur} ou None = principal + parent + enfants)"""
    x, y, z = c / S
    side = "Right" if x < 0 else "Left"
    rigid = lambda b: (b, {b: 1})
    if in_quiver(x, y, z):
        return rigid("UpperTorso")
    if z > 0.655:
        return "Head", {"Head": 1, "UpperTorso": 0.6 if z < 0.7 else 0.0}
    if x < -0.19 and y < 0.06 and 0.28 < z < 0.555:
        return "RightUpperArm" if z > 0.52 else ("RightLowerArm" if z > 0.405 else "RightHand"), None
    if x > 0.175 and y < 0.06 and 0.28 < z < 0.555:
        return "LeftUpperArm" if z > 0.52 else ("LeftLowerArm" if z > 0.47 else "LeftHand"), None
    if 0.06 < z < 0.42 and (y > 0.09 or x < -0.25 or x > 0.2):    # bas de la cape
        return "Cape", "cape"
    if z >= 0.47:
        return "UpperTorso", {"UpperTorso": 1, "LowerTorso": 1, "Head": 0.3,
                              "RightUpperArm": 0.5, "LeftUpperArm": 0.5}
    if z >= 0.30:
        if abs(x) < 0.075 and y < -0.06:            # pan de tunique devant, entre les jambes
            return "LowerTorso", {"LowerTorso": 1, "RightUpperLeg": 0.3, "LeftUpperLeg": 0.3}
        return "LowerTorso", None
    b = "UpperLeg" if z >= 0.168 else "LowerLeg" if z >= 0.062 else "Foot"
    return side + b, None

def seg_dist(v, n):
    pt, f = intersect_point_line(v, heads[n], tails[n])
    f = min(max(f, 0), 1)
    return (v - (heads[n] + (tails[n] - heads[n]) * f)).length

# --- coutures de fusion ---
# Tripo a fusionne des objets distincts dans le mesh (bout de l'arc / botte, carquois / capuche,
# poing / cuisse, capuche / epaule). S'ils bougent chacun de leur cote, les faces qui les relient
# s'etirent. On separe le mesh SEULEMENT le long de ces coutures (sommets dupliques, rien n'est
# supprime) : chaque face a une classe, deux classes non voisines dans le squelette = couture.
import bmesh
def face_class(f):
    if is_bow(f):
        return "Bow"
    x, y, z = f.center / S
    if in_quiver(x, y, z):
        return "Quiver"
    return zone(f.center)[0]

fclass = [face_class(f) for f in body.data.polygons]
bm = bmesh.new(); bm.from_mesh(body.data); bm.faces.ensure_lookup_table()
# arc = seulement le plus grand morceau d'un seul tenant : les petits ilots (bout de botte dore,
# pointe de cape d'epaule...) pris par erreur repartent dans leur zone
seen, comps = set(), []
for f in bm.faces:
    if fclass[f.index] != "Bow" or f.index in seen:
        continue
    st, c = [f], []
    seen.add(f.index)
    while st:
        g = st.pop(); c.append(g.index)
        for e in g.edges:
            for h in e.link_faces:
                if fclass[h.index] == "Bow" and h.index not in seen:
                    seen.add(h.index); st.append(h)
    comps.append(c)
comps.sort(key=len, reverse=True)
for c in comps[1:]:
    for i in c:
        x, y, z = bm.faces[i].calc_center_median() / S
        fclass[i] = "Quiver" if in_quiver(x, y, z) else zone(bm.faces[i].calc_center_median())[0]
bm.free()
NEAR = {(n, p) for n, p in PARENT.items() if p} | {("Cape", "UpperTorso"), ("Quiver", "UpperTorso")}

def compatible(a, b):
    return a == b or (a, b) in NEAR or (b, a) in NEAR

bm = bmesh.new(); bm.from_mesh(body.data); bm.faces.ensure_lookup_table()
# petits morceaux qui, une fois les coutures ouvertes, ne tiendraient plus qu'a l'arc (bois brun
# du bout de l'arc pris pour la botte) : ils vont avec l'arc
def islands():
    seen, out = set(), []
    for f in bm.faces:
        if fclass[f.index] == "Bow" or f.index in seen:
            continue
        st, c, touch = [f], [], False
        seen.add(f.index)
        while st:
            g = st.pop(); c.append(g.index)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index in seen or h is g:
                        continue
                    if fclass[h.index] == "Bow":
                        touch = True
                    elif compatible(fclass[g.index], fclass[h.index]):
                        seen.add(h.index); st.append(h)
        out.append((c, touch))
    return out
for c, touch in islands():
    if touch and len(c) < 40:
        for i in c:
            fclass[i] = "Bow"
seams = [e for e in bm.edges if len(e.link_faces) == 2
         and not compatible(fclass[e.link_faces[0].index], fclass[e.link_faces[1].index])]
bmesh.ops.split_edges(bm, edges=seams)
bm.to_mesh(body.data); bm.free()
vclasses = [set() for _ in body.data.vertices]
for f in body.data.polygons:
    for vi in f.vertices:
        vclasses[vi].add(fclass[f.index])
print("COUTURES", len(seams), "aretes separees")

groups = {n: body.vertex_groups.new(name=n) for n, p, h, t in BONES if n != "HumanoidRootPart"}
for v in body.data.vertices:
    cl = vclasses[v.index]
    if "Bow" in cl:                       # arc : rigide sur la main gauche
        groups["LeftHand"].add([v.index], 1.0, "REPLACE")
        continue
    if "Quiver" in cl:                    # carquois : rigide sur le torse
        groups["UpperTorso"].add([v.index], 1.0, "REPLACE")
        continue
    main, allowed = zone(v.co)
    if cl and main not in cl and not all(compatible(main, c) for c in cl):
        # la position tombe dans une autre zone que ses faces (pres d'une couture) : on suit les faces
        main = max(cl, key=lambda c: sum(1 for _ in [c]))
        allowed = "cape" if main == "Cape" else None
    if allowed == "cape":
        # haut de la cape : LowerTorso ; vers le bas : os Cape (un peu pousse par les cuisses)
        k = min(max((0.42 - v.co.z / S) / 0.14, 0), 1)
        ws = {"Cape": k, "LowerTorso": 1 - k}
        for leg in ("RightUpperLeg", "LeftUpperLeg"):
            ws[leg] = 0.15 * k / max(seg_dist(v.co, leg), 0.3) ** 2
    else:
        if allowed is None:
            allowed = {n: 1 for n in ({main, PARENT[main]} | set(children.get(main, [])))
                       - {"HumanoidRootPart", None, "Cape"}}
        ws = {}
        for n, k in allowed.items():
            if k <= 0:
                continue
            d = seg_dist(v.co, n)
            ws[n] = k / max(d, 0.02) ** 6 * (2.5 if n == main else 1)
    tot = sum(ws.values())
    for n, w in ws.items():
        if w / tot > 0.02:
            groups[n].add([v.index], w / tot, "REPLACE")

# --- armature ---
arm_data = bpy.data.armatures.new("ArcherRig")
rig = bpy.data.objects.new("ArcherRig", arm_data)
coll.objects.link(rig)
arm_data.display_type = "STICK"
bpy.context.view_layer.objects.active = rig
for o in bpy.context.view_layer.objects:
    o.select_set(o is rig)
bpy.ops.object.mode_set(mode="EDIT")
eb = {}
for n, p, h, t in BONES:
    b = arm_data.edit_bones.new(n)
    b.head, b.tail = h, t
    b.roll = 0
    if p:
        b.parent = eb[p]
    eb[n] = b
bpy.ops.object.mode_set(mode="OBJECT")
mod = body.modifiers.new("Armature", "ARMATURE")
mod.object = rig
body.parent = rig

bone_of = {b: j for j, b in JOINT_BONE.items()}
rig_info = {
    "Root": {"Center": list(heads["HumanoidRootPart"] + Vector((0, 0, 0.65))), "Size": [2, 1, 2]},
    "Joints": [[bone_of[n], bone_of.get(p, p), n, list(heads[n])]
               for n, p, h, t in BONES if n in bone_of],
}
scene["rig"] = json.dumps(rig_info)
scene["joint_bone"] = json.dumps(JOINT_BONE)
for o in bpy.context.view_layer.objects:
    o.select_set(False)
print("RIG ok :", len(arm_data.bones), "os ;", sum(len(p.vertices) - 2 for p in body.data.polygons), "triangles")
