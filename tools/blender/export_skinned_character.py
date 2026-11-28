# Exporte le Chevalier skinne (rig_knight.py + knight_anims.py) vers le jeu :
#   - GLB : corps skinne + squelette (pose de repos), epee et bouclier attaches aux os ;
#   - src/shared/KnightRig.json : HumanoidRootPart, HipHeight, positions des os (reperes) ;
#   - src/shared/KnightAnims.json : cles des animations (angles Euler XYZ en degres, repere
#     Blender du perso ; le jeu les convertit) + reglages de lecture.
# Lancer en tache de fond :
#   blender -b --factory-startup --python tools/blender/rig_knight.py --python tools/blender/knight_anims.py \
#           --python tools/blender/export_skinned_character.py -- <sortie.glb> <rig.json> <anims.json>
import bpy, json, os, sys
from mathutils import Vector

GLB, RIG_JSON, ANIMS_JSON = sys.argv[sys.argv.index("--") + 1:][:3]

# --- animations : relues depuis knight_anims.py (meme dossier) ---
here = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.path.join(os.getcwd(), "tools", "blender")
lib = {"__name__": "lib", "__file__": os.path.join(here, "knight_anims.py")}
exec(compile(open(lib["__file__"], encoding="utf-8").read(), lib["__file__"], "exec"), lib)

def chan_list(pose):
    out = {}
    for j in lib["JOINTS"]:
        rot, pos = pose[j]
        v = [round(a, 3) for a in rot]
        if any(abs(p) > 1e-6 for p in pos):
            v += [round(p, 4) for p in pos]
        out[j] = v
    return out

anims = {}
for name, a in lib["ANIMS"].items():
    keys = lib["prepared"](name)
    anims[name] = {"Loop": a.get("Loop", False), "Layer": a.get("Layer", "full"), "Speed": a.get("Speed"),
                   "Length": keys[-1][0], "Keys": [{"T": round(t, 4), "P": chan_list(p)} for t, p in keys]}
with open(ANIMS_JSON, "w", encoding="utf-8") as f:
    json.dump({"Fade": lib["FADE"], "ShieldFace": list(lib["SHIELD_FACE"]), "Upper": lib["UPPER"],
               "Joints": lib["JOINTS"], "Anims": anims}, f, separators=(",", ":"))

# --- pose de repos ---
scene = bpy.context.scene
rig = bpy.data.objects["KnightRig"]
rig.animation_data_clear()
for pb in rig.pose.bones:
    pb.rotation_quaternion = (1, 0, 0, 0)
    pb.location = (0, 0, 0)
bpy.context.view_layer.update()

def rb(v):  # Blender -> Roblox
    return [round(-v[0], 4), round(v[2], 4), round(v[1], 4)]

body = bpy.data.objects["Body"]
root_center = Vector((0, 0, 2.3))
rig_out = {
    "Root": {"Center": rb(root_center), "Size": [2, 2, 1]},
    "HipHeight": round(root_center.z - 1, 4),
    "JointBone": json.loads(scene["joint_bone"]),
    "Bones": {b.name: rb(b.head_local) for b in rig.data.bones},
    "Height": round(max((body.matrix_world @ v.co).z for v in body.data.vertices), 4),
    "Triangles": {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in (body, *[
        bpy.data.objects[n] for n in ("Sword", "Shield")])},
}
with open(RIG_JSON, "w", encoding="utf-8") as f:
    json.dump(rig_out, f, indent=1)

# --- GLB ---
keep = {"KnightRig", "Body", "Sword", "Shield"}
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
print("EXPORT", GLB, os.path.getsize(GLB) // 1024, "Ko", rig_out["Triangles"])
