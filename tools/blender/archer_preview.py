# Apercu des animations du Rodeur a valider dans Blender : sol, lumiere, vue isometrique du jeu,
# nom de l'animation en cours au-dessus du perso, lecture en boucle.
# En tache de fond, apres rig_archer.py et archer_anims.py :
#   blender -b --factory-startup --python tools/blender/rig_archer.py
#           --python tools/blender/archer_anims.py --python tools/blender/archer_preview.py -- <sortie.blend>
import bpy, os, sys
from math import radians
from mathutils import Euler, Vector

OUT = sys.argv[sys.argv.index("--") + 1]
scene = bpy.context.scene
scene.name = "ArcherTripo"

for o in list(scene.objects):                       # cube / camera / lampe par defaut
    if o.name not in bpy.data.collections["Archer"].objects:
        bpy.data.objects.remove(o, do_unlink=True)

# --- squelette discret (os dans le corps, visibles en fil de fer) ---
rig_ob = bpy.data.objects["ArcherRig"]
rig_ob.show_in_front = False

# --- sol ---
bpy.ops.mesh.primitive_plane_add(size=14, location=(0, 0, 0))
ground = bpy.context.active_object
ground.name = "Ground"
gm = bpy.data.materials.new("GroundMat")
gm.diffuse_color = (0.33, 0.45, 0.27, 1)
bsdf = next(n for n in gm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
bsdf.inputs[0].default_value = (0.33, 0.45, 0.27, 1)
ground.data.materials.append(gm)

# --- lumiere ---
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = Euler((radians(50), 0, radians(30)))
scene.collection.objects.link(sun)

# --- camera du jeu (Config.Camera : Yaw 45, Pitch 35, FOV 30) ---
cam = bpy.data.objects.new("GameCamera", bpy.data.cameras.new("GameCamera"))
cam.data.angle = radians(30)
scene.collection.objects.link(cam)
scene.camera = cam
d = Vector((-0.58, -0.58, 0.57)).normalized()
target = Vector((0, 0, 3.0))
cam.location = target + d * 30
cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()

# --- nom de l'animation au-dessus du perso (visible seulement pendant son passage) ---
marks = sorted((m.frame, m.name) for m in scene.timeline_markers)
ends = [f for f, _ in marks[1:]] + [scene.frame_end + 1]
LABEL = {"Idle": "Idle (repos)", "Run": "Run (course)", "Shoot": "Shoot (tir sur place)", "RunShoot": "Tir en courant",
         "Mark": "Mark (Marque du chasseur)", "Trap": "Trap (piege en courant)", "Dodge": "Dodge (esquive)"}
texts = []
for (f0, name), f1 in zip(marks, ends):
    cu = bpy.data.curves.new("Label_" + name, "FONT")
    cu.body = LABEL.get(name, name)
    cu.align_x = "CENTER"
    cu.size = 0.55
    t = bpy.data.objects.new("Label_%d_%s" % (f0, name), cu)
    t.location = (0, 0, 5.9)
    t.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    tm = bpy.data.materials.new("LabelMat")
    tm.diffuse_color = (1, 0.95, 0.6, 1)
    cu.materials.append(tm)
    scene.collection.objects.link(t)
    for fr, hide in ((1, True), (f0, False), (f1, True)):
        t.hide_viewport = hide
        t.hide_render = hide
        t.keyframe_insert("hide_viewport", frame=fr)
        t.keyframe_insert("hide_render", frame=fr)
    for fc in t.animation_data.action.fcurves if hasattr(t.animation_data.action, "fcurves") else []:
        for k in fc.keyframe_points:
            k.interpolation = "CONSTANT"
    texts.append(t)

# --- rendu / lecture ---
scene.render.fps = 30
scene.render.resolution_x, scene.render.resolution_y = 1280, 720
try:
    scene.render.engine = "BLENDER_EEVEE"
except TypeError:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.sync_mode = "FRAME_DROP"   # lecture a vitesse reelle
scene.frame_set(1)

# --- vue 3D : textures, vue de la camera du jeu, timeline avec marqueurs ---
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type == "VIEW_3D":
            sp = area.spaces[0]
            sp.shading.type = "MATERIAL"
            sp.overlay.show_relationship_lines = False
            sp.overlay.show_extras = False
            r3 = sp.region_3d
            r3.view_location = target
            r3.view_rotation = (-d).to_track_quat("-Z", "Y")
            r3.view_distance = 14
            r3.view_perspective = "PERSP"
            sp.lens = 50
            sp.show_region_ui = True          # barre laterale (N) ouverte : onglet "Rodeur"

# --- boutons : panneau "Rodeur" dans la barre laterale de la vue 3D ---
# Script integre au .blend (enregistre a l'ouverture si Blender autorise les scripts du fichier ;
# sinon : bouton "Allow Execution" du bandeau, ou lancer Blender avec --python-text ArcherButtons).
BUTTONS = r'''
import bpy

ORDER = [("Idle", "Repos"), ("Run", "Course"), ("Shoot", "Tir sur place"), ("RunShoot", "Tir en courant"),
         ("Mark", "Marque du chasseur"), ("Trap", "Piege en courant"), ("Dodge", "Esquive (roulade)")]

def segment(scene, name):
    marks = sorted((m.frame, m.name) for m in scene.timeline_markers)
    for i, (f, n) in enumerate(marks):
        if n == name:
            end = marks[i + 1][0] - 6 if i + 1 < len(marks) else scene.frame_end
            return f, end
    return None

def play(context):
    scr = context.screen
    if scr and not scr.is_animation_playing:
        bpy.ops.screen.animation_play()

class ARCHER_OT_play(bpy.types.Operator):
    bl_idname = "archer.play"
    bl_label = "Jouer"
    bl_description = "Joue cette animation en boucle"
    anim: bpy.props.StringProperty()

    def execute(self, context):
        sc = context.scene
        if self.anim == "ALL":
            sc.use_preview_range = False
            sc.frame_set(sc.frame_start)
        else:
            seg = segment(sc, self.anim)
            if not seg:
                self.report({"WARNING"}, "animation introuvable : " + self.anim)
                return {"CANCELLED"}
            sc.use_preview_range = True
            sc.frame_preview_start, sc.frame_preview_end = seg
            sc.frame_set(seg[0])
        sc["archer_current"] = self.anim
        play(context)
        return {"FINISHED"}

class ARCHER_OT_speed(bpy.types.Operator):
    bl_idname = "archer.speed"
    bl_label = "Vitesse"
    bl_description = "Vitesse de lecture"
    fps: bpy.props.IntProperty()

    def execute(self, context):
        context.scene.render.fps = self.fps
        return {"FINISHED"}

class ARCHER_OT_stop(bpy.types.Operator):
    bl_idname = "archer.stop"
    bl_label = "Pause / lecture"

    def execute(self, context):
        bpy.ops.screen.animation_play()
        return {"FINISHED"}

class ARCHER_PT_panel(bpy.types.Panel):
    bl_label = "Animations du Rodeur"
    bl_space_type = "VIEW_3D"
    bl_region_type = "UI"
    bl_category = "Rodeur"

    def draw(self, context):
        sc = context.scene
        cur = sc.get("archer_current", "ALL")
        col = self.layout.column(align=True)
        col.scale_y = 1.6
        for name, label in ORDER:
            op = col.operator("archer.play", text="%s  (%s)" % (name, label), depress=(cur == name))
            op.anim = name
        col.separator()
        op = col.operator("archer.play", text="Tout a la suite", depress=(cur == "ALL"))
        op.anim = "ALL"
        row = self.layout.row(align=True)
        row.scale_y = 1.3
        row.operator("archer.stop", text="Pause / lecture", icon="PAUSE")
        self.layout.label(text="Vitesse :")
        row = self.layout.row(align=True)
        for fps, txt in ((30, "Normale"), (10, "Ralenti x3"), (3, "Image par image")):
            op = row.operator("archer.speed", text=txt, depress=(sc.render.fps == fps))
            op.fps = fps

CLASSES = (ARCHER_OT_play, ARCHER_OT_speed, ARCHER_OT_stop, ARCHER_PT_panel)
for c in CLASSES:
    try:
        bpy.utils.unregister_class(getattr(bpy.types, c.__name__))
    except Exception:
        pass
    bpy.utils.register_class(c)
'''
txt = bpy.data.texts.get("ArcherButtons") or bpy.data.texts.new("ArcherButtons")
txt.clear()
txt.write(BUTTONS)
txt.use_module = True

os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=OUT)
print("SAVED", OUT, "frames", scene.frame_start, scene.frame_end, "markers", marks)
