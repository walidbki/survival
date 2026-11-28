# Exporte le Rodeur skinne (rig_archer.py + archer_anims.py) vers le jeu, meme format que
# export_skinned_character.py (Chevalier) :
#   - GLB : corps skinne (arc et carquois compris) + squelette, pose de repos ;
#   - src/shared/ArcherRig.json : HumanoidRootPart, HipHeight, os, articulation -> os ;
#   - src/shared/ArcherAnims.json : cles des animations (angles Euler XYZ en degres, repere Blender
#     du perso) ECHANTILLONNEES a 30 images/s depuis les courbes de Blender : le jeu (Catmull-Rom
#     entre les cles) rejoue donc exactement l'apercu valide dans Blender.
# Lancer en tache de fond (chemins absolus) :
#   blender -b --factory-startup --python tools/blender/rig_archer.py \
#           --python tools/blender/export_archer.py -- <sortie.glb> <rig.json> <anims.json>
import bpy, json, os, sys
from math import degrees, radians
from mathutils import Euler, Vector

GLB, RIG_JSON, ANIMS_JSON = sys.argv[sys.argv.index("--") + 1:][:3]
RATE = 30

# --- animations : archer_anims.py (meme dossier) pose aussi les cles de l'apercu ---
here = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.path.join(os.getcwd(), "tools", "blender")
lib = {"__name__": "lib", "__file__": os.path.join(here, "archer_anims.py")}
exec(compile(open(lib["__file__"], encoding="utf-8").read(), lib["__file__"], "exec"), lib)

scene = bpy.context.scene
rig = bpy.data.objects["ArcherRig"]
joint_bone = json.loads(scene["joint_bone"])
JOINTS = list(joint_bone)
FPS = lib["FPS"]

def key_alone(anim):
    """pose les cles d'une seule animation a partir de l'image 1 (comme dans l'apercu)"""
    rig.animation_data_clear()
    lib["last"].clear()
    for t, pose in anim["Keys"]:
        f = 1 + t * FPS
        for j in JOINTS:
            rot, pos = lib["split"](pose.get(j, (0, 0, 0)))
            lib["set_joint"](j, rot, pos)
        for j in JOINTS:
            pb = rig.pose.bones[joint_bone[j]]
            pb.keyframe_insert("rotation_quaternion", frame=f)
            pb.keyframe_insert("location", frame=f)

def read_pose(prev):
    out = {}
    for j in JOINTS:
        pb = rig.pose.bones[joint_bone[j]]
        B = pb.bone.matrix_local.to_3x3()
        Rw = B @ pb.rotation_quaternion.to_matrix() @ B.inverted()
        e = Rw.to_euler("XYZ", prev[j]) if j in prev else Rw.to_euler("XYZ")
        prev[j] = e
        v = [round(degrees(a), 3) for a in e]
        pos = B @ pb.location
        if pos.length > 1e-5:
            v += [round(p, 4) for p in pos]
        out[j] = v
    return out

anims = {}
for name, a in lib["ANIMS"].items():
    length = a["Keys"][-1][0]
    key_alone(a)
    n = max(1, round(length * RATE))
    prev, keys = {}, []
    for i in range(n + 1):
        t = length * i / n
        f = 1 + t * FPS
        scene.frame_set(int(f), subframe=f - int(f))
        keys.append({"T": round(t, 4), "P": read_pose(prev)})
    anims[name] = {"Loop": a.get("Loop", False), "Layer": a.get("Layer", "full"), "Speed": a.get("Speed"),
                   "Length": length, "Keys": keys}
with open(ANIMS_JSON, "w", encoding="utf-8") as f:
    json.dump({"Fade": lib["FADE"], "ShieldFace": [0, 0, 0], "Upper": lib["UPPER"], "Joints": JOINTS,
               "Anims": anims}, f, separators=(",", ":"))

# --- pose de repos ---
rig.animation_data_clear()
for pb in rig.pose.bones:
    pb.rotation_quaternion = (1, 0, 0, 0)
    pb.location = (0, 0, 0)
bpy.context.view_layer.update()

def rb(v):  # Blender -> Roblox
    return [round(-v[0], 4), round(v[2], 4), round(v[1], 4)]

body = bpy.data.objects["Body"]
info = json.loads(scene["rig"])
root_center = Vector(info["Root"]["Center"])
rig_out = {
    "Root": {"Center": rb(root_center), "Size": [2, 2, 1]},
    "HipHeight": round(root_center.z - 1, 4),
    "JointBone": joint_bone,
    "Bones": {b.name: rb(b.head_local) for b in rig.data.bones},
    "Height": round(max((body.matrix_world @ v.co).z for v in body.data.vertices), 4),
    "Triangles": {"Body": sum(len(p.vertices) - 2 for p in body.data.polygons)},
}
with open(RIG_JSON, "w", encoding="utf-8") as f:
    json.dump(rig_out, f, indent=1)

# --- GLB ---
keep = {"ArcherRig", "Body"}
for o in list(scene.objects):
    if o.name not in keep:
        bpy.data.objects.remove(o, do_unlink=True)
for o in scene.objects:
    o.select_set(o.name in keep)
bpy.context.view_layer.objects.active = rig
bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, use_active_scene=True,
                          export_yup=True, export_apply=False, export_skins=True, export_animations=False,
                          export_materials="EXPORT", export_image_format="JPEG", export_cameras=False,
                          export_lights=False)
print("EXPORT", GLB, os.path.getsize(GLB) // 1024, "Ko", rig_out["Triangles"],
      {n: len(a["Keys"]) for n, a in anims.items()}, os.path.getsize(ANIMS_JSON) // 1024, "Ko json")
