# Panneau "Chevalier" dans Blender (vue 3D > barre laterale N) : un bouton par animation.
# Le bouton limite la lecture a la plage de l'animation (marqueurs poses par knight_anims.py)
# et la joue en boucle. "Tout" rejoue tout a la suite, "Stop" arrete.
# Lancer dans Blender : exec(open(r"<ce fichier>").read())
# (copie aussi dans le .blend comme texte "knight_anim_panel.py", enregistre a l'ouverture)
import bpy

GAP = 8  # images vides entre deux animations dans la timeline (knight_anims.py)

def ranges(scene):
    ms = sorted(scene.timeline_markers, key=lambda m: m.frame)
    out = []
    for i, m in enumerate(ms):
        end = ms[i + 1].frame - GAP if i + 1 < len(ms) else scene.frame_end - GAP
        out.append((m.name, m.frame, max(end, m.frame + 1)))
    return out

class KNIGHT_OT_play(bpy.types.Operator):
    bl_idname = "knight.play_anim"
    bl_label = "Jouer"
    index: bpy.props.IntProperty(default=-1)

    def execute(self, context):
        scene = context.scene
        screen = context.screen
        if self.index < 0:
            scene.use_preview_range = False
            start = scene.frame_start
        else:
            name, start, end = ranges(scene)[self.index]
            scene.use_preview_range = True
            scene.frame_preview_start = start
            scene.frame_preview_end = end
        scene.frame_set(start)
        if not screen.is_animation_playing:
            bpy.ops.screen.animation_play()
        return {"FINISHED"}

class KNIGHT_OT_stop(bpy.types.Operator):
    bl_idname = "knight.stop_anim"
    bl_label = "Stop"

    def execute(self, context):
        if context.screen.is_animation_playing:
            bpy.ops.screen.animation_cancel(restore_frame=False)
        return {"FINISHED"}

class KNIGHT_PT_anims(bpy.types.Panel):
    bl_label = "Animations du Chevalier"
    bl_space_type = "VIEW_3D"
    bl_region_type = "UI"
    bl_category = "Chevalier"

    def draw(self, context):
        layout = self.layout
        scene = context.scene
        seen = set()
        col = layout.column(align=True)
        for i, (name, start, end) in enumerate(ranges(scene)):
            if name in seen:          # meme animation montree deux fois : un seul bouton
                continue
            seen.add(name)
            playing = scene.use_preview_range and scene.frame_preview_start == start
            op = col.operator("knight.play_anim", text=f"{name}  ({(end - start) / scene.render.fps:.2f} s)",
                              icon="PLAY" if not playing else "RADIOBUT_ON", depress=playing)
            op.index = i
        row = layout.row(align=True)
        row.operator("knight.play_anim", text="Tout", icon="SEQUENCE").index = -1
        row.operator("knight.stop_anim", text="Stop", icon="PAUSE")

CLASSES = (KNIGHT_OT_play, KNIGHT_OT_stop, KNIGHT_PT_anims)
for c in CLASSES:
    if hasattr(bpy.types, c.__name__):
        bpy.utils.unregister_class(getattr(bpy.types, c.__name__))
    bpy.utils.register_class(c)
