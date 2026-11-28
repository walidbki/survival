# Chevalier : modeles Tripo entiers (assets/knight/{body,shield,sword}/*.fbx) + squelette.
#   - corps = UN mesh skinne (pas de decoupe) : os R15 (LowerTorso, UpperTorso, Head, bras, jambes)
#     + HumanoidRootPart ; poids calcules ici (os principal de la zone + ses voisins, selon la
#     distance) pour que la cape et la tunique ne suivent pas les jambes ;
#   - la T-pose du FBX est convertie en pose de repos bras baisses (ARM_DROP) ;
#   - epee (os SwordGrip, enfant de RightHand) et bouclier (os ShieldGrip, enfant de LeftLowerArm)
#     restent des meshes a part, rigides.
#   - hauteur 5 studs (1 unite Blender = 1 stud), pieds au sol, face vers -Y.
# Lancer dans Blender : exec(open(r"<ce fichier>").read()) puis knight_anims.py.
import bpy, json, os
from math import radians
from mathutils import Matrix, Vector
from mathutils.geometry import intersect_point_line

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))) \
    if "__file__" in globals() else r"C:\Users\Boukh\Desktop\Dev claude\Roblox\survival"
SRC = os.path.join(ROOT, "assets", "knight")
S = 5.0
SWORD_LEN = 2.8
SHIELD_H = 2.1
ARM_DROP = 72
COLL = "Knight"

if bpy.context.object and bpy.context.object.mode != "OBJECT":
    bpy.ops.object.mode_set(mode="OBJECT")
if bpy.context.window:
    scene = bpy.data.scenes.get("KnightTripo") or bpy.data.scenes.new("KnightTripo")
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

def import_fbx(folder, name):
    d = os.path.join(SRC, folder)
    fbx = next(f for f in os.listdir(d) if f.endswith(".fbx"))
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(d, fbx))
    new = [o for o in bpy.data.objects if o not in before]
    mesh = next(o for o in new if o.type == "MESH")
    for o in new:
        if o is not mesh:
            bpy.data.objects.remove(o, do_unlink=True)
    for c in list(mesh.users_collection):
        c.objects.unlink(mesh)
    coll.objects.link(mesh)
    mesh.data.transform(mesh.matrix_world)
    mesh.matrix_world = Matrix.Identity(4)
    mesh.name = name
    mesh.data.name = name
    return mesh

body = import_fbx("body", "Body")
shield = import_fbx("shield", "Shield")
sword = import_fbx("sword", "Sword")
body.data.transform(Matrix.Scale(S, 4))

# main gauche supprimee : cachee par le bouclier, elle depassait (demande de l'utilisateur)
import bmesh
bm = bmesh.new(); bm.from_mesh(body.data)
bmesh.ops.delete(bm, context="FACES", geom=[f for f in bm.faces
    if all(v.co.x / S >= 0.395 and v.co.z / S > 0.56 for v in f.verts)])
bmesh.ops.delete(bm, context="VERTS", geom=[v for v in bm.verts if not v.link_faces])
bm.to_mesh(body.data); bm.free()

# --- os (coordonnees du FBX d'origine, hauteur 1 ; droite du perso = -X) ---
P = lambda x, y, z: Vector((x, y, z)) * S
BONES = [  # nom, parent, tete, queue
    ("HumanoidRootPart", None, P(0, 0, 0.42), P(0, 0, 0.45)),
    ("LowerTorso", "HumanoidRootPart", P(0, -0.02, 0.45), P(0, -0.02, 0.53)),
    ("UpperTorso", "LowerTorso", P(0, -0.02, 0.53), P(0, -0.02, 0.77)),
    ("Head", "UpperTorso", P(0, -0.02, 0.77), P(0, -0.02, 1.0)),
    ("RightUpperArm", "UpperTorso", P(-0.245, -0.04, 0.655), P(-0.31, -0.07, 0.655)),
    ("RightLowerArm", "RightUpperArm", P(-0.31, -0.07, 0.655), P(-0.395, -0.10, 0.645)),
    ("RightHand", "RightLowerArm", P(-0.395, -0.10, 0.645), P(-0.48, -0.12, 0.64)),
    ("LeftUpperArm", "UpperTorso", P(0.245, -0.04, 0.655), P(0.31, -0.07, 0.655)),
    ("LeftLowerArm", "LeftUpperArm", P(0.31, -0.07, 0.655), P(0.395, -0.10, 0.645)),
    ("LeftHand", "LeftLowerArm", P(0.395, -0.10, 0.645), P(0.48, -0.12, 0.64)),
    # hanches juste sous la ceinture, genoux aux genouilleres dorees, chevilles au-dessus des bottes
    ("RightUpperLeg", "LowerTorso", P(-0.11, -0.03, 0.45), P(-0.13, -0.06, 0.25)),
    ("RightLowerLeg", "RightUpperLeg", P(-0.13, -0.06, 0.25), P(-0.13, -0.04, 0.07)),
    ("RightFoot", "RightLowerLeg", P(-0.13, -0.04, 0.07), P(-0.13, -0.18, 0.02)),
    ("LeftUpperLeg", "LowerTorso", P(0.11, -0.03, 0.45), P(0.13, -0.06, 0.25)),
    ("LeftLowerLeg", "LeftUpperLeg", P(0.13, -0.06, 0.25), P(0.13, -0.04, 0.07)),
    ("LeftFoot", "LeftLowerLeg", P(0.13, -0.04, 0.07), P(0.13, -0.18, 0.02)),
]
# articulation (nom des animations) -> os qu'elle fait tourner
JOINT_BONE = {"Root": "LowerTorso", "Waist": "UpperTorso", "Neck": "Head",
              "RightShoulder": "RightUpperArm", "RightElbow": "RightLowerArm", "RightWrist": "RightHand",
              "LeftShoulder": "LeftUpperArm", "LeftElbow": "LeftLowerArm", "LeftWrist": "LeftHand",
              "RightHip": "RightUpperLeg", "RightKnee": "RightLowerLeg", "RightAnkle": "RightFoot",
              "LeftHip": "LeftUpperLeg", "LeftKnee": "LeftLowerLeg", "LeftAnkle": "LeftFoot",
              "SwordGrip": "SwordGrip", "ShieldGrip": "ShieldGrip"}
PARENT = {n: p for n, p, h, t in BONES}

# --- poids : os principal selon la zone (coordonnees d'origine) + voisins proches ---
def zone(c):
    """-> (os principal, {os autorise: facteur} ou None = voisins du principal)"""
    x, y, z = c / S
    ax = abs(x)
    side = "Right" if x < 0 else "Left"
    if z > 0.765 and ax < 0.14:
        return "Head", None
    if ax > 0.245 and z > 0.56:
        b = "UpperArm" if ax < 0.31 else "LowerArm" if ax < 0.395 else "Hand"
        return side + b, None
    if y > 0.06 and z < 0.56:                       # cape : torse, un peu poussee par les cuisses
        main = "LowerTorso" if z < 0.53 else "UpperTorso"
        return main, {"LowerTorso": 1, "UpperTorso": 1, "RightUpperLeg": 0.35, "LeftUpperLeg": 0.35}
    if z >= 0.53:
        return "UpperTorso", None
    if z >= 0.45:
        return "LowerTorso", None
    if ax < 0.075 and y < -0.06:                    # pan de tunique devant, entre les jambes
        return "LowerTorso", {"LowerTorso": 1, "RightUpperLeg": 0.3, "LeftUpperLeg": 0.3}
    b = "UpperLeg" if z >= 0.25 else "LowerLeg" if z >= 0.07 else "Foot"
    return side + b, None

heads = {n: h for n, p, h, t in BONES}
tails = {n: t for n, p, h, t in BONES}
children = {}
for n, p, h, t in BONES:
    children.setdefault(p, []).append(n)

def seg_dist(v, n):
    pt, f = intersect_point_line(v, heads[n], tails[n])
    f = min(max(f, 0), 1)
    return (v - (heads[n] + (tails[n] - heads[n]) * f)).length

groups = {n: body.vertex_groups.new(name=n) for n, p, h, t in BONES if n != "HumanoidRootPart"}
for v in body.data.vertices:
    main, allowed = zone(v.co)
    if allowed is None:
        allowed = {n: 1 for n in ({main, PARENT[main]} | set(children.get(main, []))) - {"HumanoidRootPart", None}}
    ws = {}
    for n, k in allowed.items():
        d = seg_dist(v.co, n)
        ws[n] = k / max(d, 0.02) ** 6 * (2.5 if n == main else 1)
    tot = sum(ws.values())
    for n, w in ws.items():
        if w / tot > 0.02:
            groups[n].add([v.index], w / tot, "REPLACE")

# --- armature ---
arm_data = bpy.data.armatures.new("KnightRig")
rig = bpy.data.objects.new("KnightRig", arm_data)
coll.objects.link(rig)
arm_data.display_type = "STICK"
rig.show_in_front = True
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

# --- T-pose -> bras baisses, puis cette pose devient le repos ---
def set_world_rot(pb, R):
    B = pb.bone.matrix_local.to_3x3()
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = (B.inverted() @ R @ B).to_quaternion()

set_world_rot(rig.pose.bones["RightUpperArm"], Matrix.Rotation(radians(-ARM_DROP), 3, "Y"))
set_world_rot(rig.pose.bones["LeftUpperArm"], Matrix.Rotation(radians(ARM_DROP), 3, "Y"))
bpy.context.view_layer.update()
bpy.context.view_layer.objects.active = body
for o in bpy.context.view_layer.objects:
    o.select_set(o is body)
bpy.ops.object.modifier_apply(modifier="Armature")
bpy.context.view_layer.objects.active = rig
for o in bpy.context.view_layer.objects:
    o.select_set(o is rig)
bpy.ops.object.mode_set(mode="POSE")
bpy.ops.pose.select_all(action="SELECT")
bpy.ops.pose.armature_apply(selected=False)
bpy.ops.object.mode_set(mode="OBJECT")
mod = body.modifiers.new("Armature", "ARMATURE")
mod.object = rig

# --- os des armes : alignes sur le monde (repere des animations) ---
def vcenter(group):
    gi = body.vertex_groups[group].index
    vs = [v.co for v in body.data.vertices if any(g.group == gi and g.weight > 0.8 for g in v.groups)]
    return sum(vs, Vector()) / len(vs)

hand_c = vcenter("RightHand")
farm_c = vcenter("LeftLowerArm")
bpy.ops.object.mode_set(mode="EDIT")
b = arm_data.edit_bones.new("SwordGrip"); b.head = hand_c; b.tail = hand_c + Vector((0, 0, 0.3)); b.roll = 0
b.parent = arm_data.edit_bones["RightHand"]
b = arm_data.edit_bones.new("ShieldGrip"); b.head = farm_c; b.tail = farm_c + Vector((0, 0, 0.3)); b.roll = 0
b.parent = arm_data.edit_bones["LeftLowerArm"]
bpy.ops.object.mode_set(mode="OBJECT")

# epee : poignee (z = 0.82 du FBX) dans la main, lame vers l'avant (-Y), garde verticale
sw = sword.data
sw.transform(Matrix.Translation((0, 0, -0.82)))
sw.transform(Matrix.Scale(SWORD_LEN, 4))
sw.transform(Matrix(((0, 1, 0), (0, 0, 1), (1, 0, 0))).to_4x4())
sw.transform(Matrix.Translation(hand_c))
# bouclier : face vers l'avant (-Y), pointe en bas, a l'exterieur de l'avant-bras gauche
sh = shield.data
sh.transform(Matrix.Translation((0, 0, -0.5)))
sh.transform(Matrix.Scale(SHIELD_H, 4))
sh.transform(Matrix.Translation(farm_c + Vector((0.4, -0.1, 0))))

for ob, bone in ((sword, "SwordGrip"), (shield, "ShieldGrip")):
    mw = ob.matrix_world.copy()
    ob.parent = rig
    ob.parent_type = "BONE"
    ob.parent_bone = bone
    bpy.context.view_layer.update()
    ob.matrix_world = mw

# --- textures 1024 (Roblox ne va pas au-dela) ---
for img in bpy.data.images:
    if img.size[0] > 1024:
        img.scale(1024, 1024)

scene["joint_bone"] = json.dumps(JOINT_BONE)
for o in bpy.context.view_layer.objects:
    o.select_set(False)
print("RIG ok :", len(arm_data.bones), "os ;", sum(len(p.vertices) - 2 for p in body.data.polygons), "triangles corps")
