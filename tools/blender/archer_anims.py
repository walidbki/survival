# Animations du Rodeur (squelette de rig_archer.py : ArcherRig, mesh entier skinne).
#   ANIMS = source de verite. Rotations en degres (Euler XYZ) autour de l'articulation, dans le
#   repere du perso au repos : X = gauche du perso, Y = arriere, Z = haut (meme convention que
#   knight_anims.py).
#     epaule X < 0 : bras vers l'avant      | coude X < 0 : plie l'avant-bras vers l'avant
#     Root / Waist / Neck X > 0 : penche en avant ; Z > 0 : tourne vers la gauche
#     hanche X < 0 : jambe vers l'avant      | genou X > 0 : plie | cheville X < 0 : pointe levee
#     Cape X > 0 : la cape part vers l'arriere
#   "Root" : {"rot": ..., "pos": (x, y, z)} = tout le corps (decalage en studs).
#   Tir : draw(...) calcule les bras (visee, main droite a la corde) par cinematique inverse.
#   L'arc fait partie de LeftHand : il s'oriente par LeftWrist (calcule d'apres "BowFace").
# Apercu : toutes les animations a la suite dans la timeline (marqueurs), lecture en boucle.
# En tache de fond apres rig_archer.py :  ... --python archer_anims.py
import bpy, json, sys
from math import radians, degrees, cos, sin, pi, atan2, acos
from mathutils import Euler, Matrix, Vector, Quaternion

FPS = 30
scene = bpy.context.scene
rig = json.loads(scene["rig"])
J = {n: Vector(p) for n, a, b, p in rig["Joints"]}       # positions au repos (studs)
PARENT = {n: a for n, a, b, p in rig["Joints"]}

def merge(*poses):
    out = {}
    for p in poses:
        out.update(p)
    return out

def eul(M):
    return tuple(round(degrees(a), 2) for a in M.to_euler("XYZ"))

def R(e):
    return Euler([radians(a) for a in e], "XYZ").to_matrix()

def rotdiff(a, b):
    return a.normalized().rotation_difference(b.normalized()).to_matrix()

# --- tir : bras gauche vise, main droite a la corde --------------------------------------
# Tout est exprime dans le repere de l'UpperTorso au repos (= monde au repos).
GRIP = Vector((1.4, -0.5, 2.05))    # centre du poing gauche au repos (studs)
ARM_L = (GRIP - J["LeftShoulder"]).length
RU = (J["RightElbow"] - J["RightShoulder"]).length
RL = (J["RightWrist"] - J["RightElbow"]).length

def draw(turn, anchor, pull=1.0, lift=4, cant=-10, elbow_up=0.25, root_turn=0):
    """turn = rotation du haut du corps vers la droite (degres) ; la fleche part vers l'avant du
    monde. root_turn = part de turn deja faite par Root (le Root de la pose doit avoir Z = -root_turn) ;
    le reste est fait par Waist. anchor = point d'ancrage de la corde a pleine tension (repere du torse) ; pull = 0..1.2
    (0 = main droite sur la poignee, 1 = ancrage, > 1 = apres le lacher)."""
    f = Vector((sin(radians(turn)), -cos(radians(turn)), sin(radians(lift)))).normalized()
    C = Vector(anchor)
    # poignee G sur la droite (C, f) a ARM_L de l'epaule gauche
    d = C - J["LeftShoulder"]
    b = d.dot(f)
    disc = b * b - (d.length_squared - ARM_L * ARM_L)
    lam = -b + max(disc, 0) ** 0.5
    G = C + f * lam
    t = (G - J["LeftShoulder"]).normalized()
    Ls = rotdiff(GRIP - J["LeftShoulder"], t)
    # arc vertical, corde vers l'archer (la corde est du cote -X au repos), un peu incline
    D = Matrix.Rotation(atan2(f.y, f.x), 3, "Z") @ Matrix.Rotation(radians(cant), 3, "Y")
    grip = Ls.inverted() @ D
    # main droite : sur la ligne de fleche, entre la poignee et l'ancrage
    hand = G + (C - G) * pull
    W = hand + (C - G).normalized() * 0.18           # poignet un peu derriere la main
    S = J["RightShoulder"]
    v = W - S
    dist = min(v.length, RU + RL - 1e-3)
    u = v.normalized()
    pole = ((C - G).normalized() + Vector((0, 0, elbow_up))).normalized()
    side = (pole - u * pole.dot(u)).normalized()
    ca = max(-1, min(1, (RU * RU + dist * dist - RL * RL) / (2 * RU * dist)))
    a = acos(ca)
    E = S + (u * cos(a) + side * sin(a)) * RU
    Rs = rotdiff(J["RightElbow"] - S, E - S)
    fore = Rs @ (J["RightWrist"] - J["RightElbow"])
    Re = Rs.inverted() @ rotdiff(fore, W - E) @ Rs
    return {
        "Waist": (0, 0, -(turn - root_turn)), "Neck": (0, 0, turn * 0.55),
        "LeftShoulder": eul(Ls), "LeftElbow": (0, 0, 0), "LeftWrist": eul(grip),
        "RightShoulder": eul(Rs), "RightElbow": eul(Re), "RightWrist": (0, 0, 0),
    }

ANCHOR = (-0.2, -0.55, 3.05)      # sous le menton, cote droit

# --- repos : arc tenu bas devant, jambes souples -----------------------------------------
LEGS_REST = {
    "RightHip": (-6, 0, 0), "RightKnee": (12, 0, 0), "RightAnkle": (-6, 0, 0),
    "LeftHip": (-10, 0, 0), "LeftKnee": (14, 0, 0), "LeftAnkle": (-4, 0, 0),
}
REST = merge(LEGS_REST, {
    "Root": {"rot": (0, 0, 0), "pos": (0, 0, -0.06)},
    "Waist": (3, 0, 0), "Neck": (-3, 0, 0),
    "LeftShoulder": (-14, -6, 0), "LeftElbow": (-28, 0, 0),
    "RightShoulder": (-6, 6, 0), "RightElbow": (-18, 0, 0),
    "Cape": (4, 0, 0),
})
BREATH = merge(REST, {
    "Root": {"rot": (0, 0, 0), "pos": (0, 0, -0.1)},
    "RightHip": (-8, 0, 0), "RightKnee": (17, 0, 0), "RightAnkle": (-9, 0, 0),
    "LeftHip": (-12, 0, 0), "LeftKnee": (19, 0, 0), "LeftAnkle": (-7, 0, 0),
    "Waist": (5, 0, 0), "Neck": (-5, 0, 2),
    "LeftShoulder": (-12, -7, 0), "RightShoulder": (-4, 8, 0),
    "Cape": (7, 0, 2),
})

# --- course : cycle de 0.4 s, 8 poses (jambe droite posee devant a 0) ---
HIP = [-40, -25, -5, 15, 30, 10, -25, -45]
KNEE = [15, 30, 30, 35, 45, 90, 80, 35]
ANKLE = [-5, -15, -20, -10, 25, 10, -5, -10]
BOB = [-0.05, -0.14, -0.06, 0.06, -0.05, -0.14, -0.06, 0.06]
ARM = [35, 20, -5, -30, -45, -25, 5, 25]

def run_pose(i):
    j = (i + 4) % 8
    twist = 7 * cos(i / 8 * 2 * pi)
    return {
        "Root": {"rot": (12, 0, twist), "pos": (0, 0, BOB[i])},
        "Waist": (4, 0, -twist * 1.6), "Neck": (-14, 0, twist * 0.6),
        "RightHip": (HIP[i], 0, 0), "RightKnee": (KNEE[i], 0, 0), "RightAnkle": (ANKLE[i], 0, 0),
        "LeftHip": (HIP[j], 0, 0), "LeftKnee": (KNEE[j], 0, 0), "LeftAnkle": (ANKLE[j], 0, 0),
        "RightShoulder": (ARM[i], 8, 0), "RightElbow": (-55, 0, 0),
        "LeftShoulder": (-ARM[i] * 0.4 - 20, -8, 0), "LeftElbow": (-45, 0, 0), "BowFace": (-15, 0, 10),
        "Cape": (28 + 6 * sin(i / 8 * 4 * pi), 0, -twist),
    }

READY = draw(62, ANCHOR, pull=0.2)      # arc leve, fleche encochee : pose entre deux tirs
DRAW_HALF = draw(62, ANCHOR, pull=0.45)
DRAW_FULL = draw(68, ANCHOR, pull=1.0)
RELEASE = merge(draw(68, ANCHOR, pull=1.25, elbow_up=0.6), {"RightWrist": (0, 40, 0)})

TUCK_ARMS = {"RightShoulder": (-60, 10, 0), "RightElbow": (-100, 0, 0),
             "LeftShoulder": (-50, -10, 0), "LeftElbow": (-80, 0, 0), "BowFace": (-70, 0, 0)}
TUCK_LEGS = {"RightHip": (-100, 0, 0), "RightKnee": (130, 0, 0), "RightAnkle": (-10, 0, 0),
             "LeftHip": (-100, 0, 0), "LeftKnee": (130, 0, 0), "LeftAnkle": (-10, 0, 0)}

ANIMS = {
    "Idle": {"Loop": True, "Keys": [(0, REST), (1.2, BREATH), (2.4, REST)]},
    "Run": {"Loop": True, "Speed": 19, "Keys": [(i * 0.05, run_pose(i % 8)) for i in range(9)]},
    # Tir automatique : un cycle = un tir (Config.Ranger.ArrowCooldown 0.45 s). Commence et finit
    # arc leve (READY) : en tir continu l'arc reste leve, le fondu du jeu (FADE) le fait monter
    # depuis la pose de base au premier tir et redescendre apres le dernier (le jeu relance Shoot a
# chaque fleche, sans fondu entre deux tirs, et l'accelere si les tirs sont plus rapprochés). Haut du corps
    # seulement : se joue par-dessus Idle ou Run (tir en courant).
    "Shoot": {"Loop": False, "Layer": "upper", "Keys": [
        (0, READY),
        (0.1, DRAW_FULL),
        (0.14, RELEASE),
        (0.3, READY),
        (0.6, READY)]},     # 0.45 -> 0.6 : marge si la fleche suivante arrive un peu en retard
    # Marque du chasseur : un genou flechi, longue tension, tir puissant et recul
    "Mark": {"Loop": False, "Layer": "full", "Keys": [
        (0, REST),
        (0.15, merge(draw(80, ANCHOR, pull=0.5, lift=10, root_turn=40), {
            "Root": {"rot": (6, 0, -40), "pos": (0, 0, -0.35)},
            "RightHip": (-10, 0, 10), "RightKnee": (60, 0, 0), "RightAnkle": (-45, 0, 0),
            "LeftHip": (-55, 0, 0), "LeftKnee": (70, 0, 0), "LeftAnkle": (-15, 0, 0), "Cape": (10, 0, 0)})),
        (0.45, merge(draw(85, (-0.25, -0.5, 3.1), pull=1.05, lift=10, root_turn=40), {
            "Root": {"rot": (2, 0, -40), "pos": (0, 0, -0.4)},
            "RightHip": (-8, 0, 10), "RightKnee": (68, 0, 0), "RightAnkle": (-55, 0, 0),
            "LeftHip": (-58, 0, 0), "LeftKnee": (76, 0, 0), "LeftAnkle": (-18, 0, 0), "Cape": (12, 0, 0)})),
        (0.5, merge(draw(85, (-0.25, -0.5, 3.1), pull=1.4, lift=14, elbow_up=0.7, root_turn=40), {
            "RightWrist": (0, 45, 0),
            "Root": {"rot": (-8, 0, -40), "pos": (0, 0.3, -0.3)},
            "RightHip": (-20, 0, 10), "RightKnee": (50, 0, 0), "RightAnkle": (-30, 0, 0),
            "LeftHip": (-40, 0, 0), "LeftKnee": (50, 0, 0), "LeftAnkle": (-10, 0, 0), "Cape": (-10, 0, 0)})),
        (0.85, REST)]},
    # Piege pose en courant : la main droite le lance au sol d'un coup de poignet
    "Trap": {"Loop": False, "Layer": "upper", "Keys": [
        (0, REST),
        (0.1, merge(REST, {"Waist": (18, 0, -15), "Neck": (-10, 0, 10),
                           "RightShoulder": (-55, 15, 0), "RightElbow": (-70, 0, 0), "RightWrist": (-30, 0, 0)})),
        (0.2, merge(REST, {"Waist": (22, 0, 5), "Neck": (-8, 0, 0),
                           "RightShoulder": (25, 20, 0), "RightElbow": (-10, 0, 0), "RightWrist": (40, 0, 0)})),
        (0.38, REST)]},
    # Esquive : roulade avant (le client fait le deplacement en 0.2 s)
    "Dodge": {"Loop": False, "Layer": "full", "Ground": True, "Keys": [
        (0, REST),
        (0.04, merge(TUCK_ARMS, TUCK_LEGS, {"Root": {"rot": (40, 0, 0), "pos": (0, 0, -0.9)},
                                            "Waist": (40, 0, 0), "Neck": (30, 0, 0), "Cape": (-10, 0, 0)})),
        (0.11, merge(TUCK_ARMS, TUCK_LEGS, {"Root": {"rot": (150, 0, 0), "pos": (0, -0.5, -0.3)},
                                            "Waist": (50, 0, 0), "Neck": (35, 0, 0), "Cape": (-20, 0, 0)})),
        (0.18, merge(TUCK_ARMS, TUCK_LEGS, {"Root": {"rot": (260, 0, 0), "pos": (0, -0.5, -0.4)},
                                            "Waist": (50, 0, 0), "Neck": (35, 0, 0), "Cape": (-20, 0, 0)})),
        (0.25, merge(TUCK_ARMS, {"Root": {"rot": (340, 0, 0), "pos": (0, 0, -0.75)},
                                 "Waist": (25, 0, 0), "Neck": (10, 0, 0), "Cape": (30, 0, 0),
                                 "RightHip": (-80, 0, 0), "RightKnee": (110, 0, 0), "RightAnkle": (-25, 0, 0),
                                 "LeftHip": (-70, 0, 0), "LeftKnee": (100, 0, 0), "LeftAnkle": (-25, 0, 0)})),
        (0.38, merge(REST, {"Root": {"rot": (360, 0, 0), "pos": (0, 0, -0.06)}}))]},
}

def split(v):
    if isinstance(v, dict):
        return v.get("rot", (0, 0, 0)), v.get("pos", (0, 0, 0))
    return v, (0, 0, 0)

BOW_FACE = (0, 0, 8)     # arc vertical par rapport au torse, un peu tourne vers l'avant

def resolve(pose):
    """ajoute LeftWrist pour garder l'arc dans l'orientation "BowFace" (repere du torse)"""
    pose = dict(pose)
    if "LeftWrist" not in pose:
        ls = R(split(pose.get("LeftShoulder", (0, 0, 0)))[0])
        le = R(split(pose.get("LeftElbow", (0, 0, 0)))[0])
        pose["LeftWrist"] = eul((ls @ le).inverted() @ R(pose.get("BowFace", BOW_FACE)))
    pose.pop("BowFace", None)
    return pose

for a in ANIMS.values():
    a["Keys"] = [(t, resolve(p)) for t, p in a["Keys"]]

# --- cles dans Blender (os de ArcherRig, meme conversion que knight_anims.py) ---
scene.render.fps = FPS
rig_ob = bpy.data.objects["ArcherRig"]
body = bpy.data.objects["Body"]
joint_bone = json.loads(scene["joint_bone"])
rig_ob.animation_data_clear()
for pb in rig_ob.pose.bones:
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = (1, 0, 0, 0)
    pb.location = (0, 0, 0)
scene.timeline_markers.clear()

def set_joint(joint, rot, pos, q_world=None):
    pb = rig_ob.pose.bones[joint_bone[joint]]
    B = pb.bone.matrix_local.to_3x3()
    Rw = q_world.to_matrix() if q_world is not None else R(rot)
    q = (B.inverted() @ Rw @ B).to_quaternion()
    if joint in last and q.dot(last[joint]) < 0:   # meme hemisphere : chemin court
        q.negate()
    last[joint] = q
    pb.rotation_quaternion = q
    pb.location = B.inverted() @ Vector(pos)

def lowest():
    dg = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(dg)
    me = ev.to_mesh()
    low = min((ev.matrix_world @ v.co).z for v in me.vertices)
    ev.to_mesh_clear()
    return low

def quat(rot_deg):
    return Euler([radians(a) for a in rot_deg], "XYZ").to_quaternion()

UPPER = ["Waist", "Neck", "RightShoulder", "RightElbow", "RightWrist",
         "LeftShoulder", "LeftElbow", "LeftWrist"]
FADE = 0.1

# --- echantillonnage + melange comme dans le jeu (couche "upper" par-dessus la base) ---
def jq(pose, joint):
    rot, pos = split(pose.get(joint, (0, 0, 0)))
    return quat(rot), Vector(pos)

def sample(anim, t):
    """pose de l'animation a l'instant t : {articulation: (quaternion, position)}"""
    keys = anim["Keys"]
    length = keys[-1][0]
    t = t % length if anim.get("Loop") else min(max(t, 0), length)
    for (t0, p0), (t1, p1) in zip(keys, keys[1:]):
        if t <= t1:
            k = 0 if t1 == t0 else (t - t0) / (t1 - t0)
            out = {}
            for j in joint_bone:
                q0, x0 = jq(p0, j)
                q1, x1 = jq(p1, j)
                if q0.dot(q1) < 0:
                    q1.negate()
                out[j] = (q0.slerp(q1, k), x0.lerp(x1, k))
            return out
    return {j: jq(keys[-1][1], j) for j in joint_bone}

def layered(base, base_t, action, starts, t):
    """base (bouclee) + action "upper" relancee aux instants starts ; tir continu : pas de
    fondu entre deux tirs, fondu au premier et apres le dernier (FADE)"""
    pose = sample(ANIMS[base], base_t)
    act = ANIMS[action]
    length = act["Keys"][-1][0]
    started = [s for s in starts if s <= t]
    if not started:
        return pose
    s0 = started[-1]
    if t - s0 > length:
        return pose
    w = min(1, (t - starts[0]) / FADE)
    if s0 == starts[-1]:
        w = min(w, (length - (t - s0)) / FADE)
    a = sample(act, t - s0)
    for j in UPPER:
        qb, xb = pose[j]
        qa, xa = a[j]
        if qb.dot(qa) < 0:
            qa = -qa
        pose[j] = (qb.slerp(qa, max(w, 0)), xb.lerp(xa, max(w, 0)))
    return pose

# segments composes de l'apercu : nom -> (base, action, instants de tir, duree)
COMBOS = {
    "Shoot": ("Idle", "Shoot", [0.1, 0.55, 1.0], 1.65),                     # tir sur place
    "RunShoot": ("Run", "Shoot", [0.1 + 0.45 * i for i in range(6)], 3.0),   # tir en courant
    "Trap": ("Run", "Trap", [0.2], 0.8),                                      # piege en courant
}
PREVIEW = [("Idle", 2), ("Run", 4), ("Shoot", 1), ("RunShoot", 1), ("Mark", 1),
           ("Trap", 1), ("Run", 2), ("Dodge", 1), ("Dodge", 1)]
frame = 1
last = {}
for name, repeat in PREVIEW:
    scene.timeline_markers.new(name, frame=frame)
    if name in COMBOS:                       # cle a chaque image (melange calcule ici)
        base, action, starts, dur = COMBOS[name]
        n = round(dur * FPS)
        for i in range(n + 1):
            pose = layered(base, i / FPS, action, starts, i / FPS)
            for joint, (q, x) in pose.items():
                set_joint(joint, None, x, q_world=q)
                pb = rig_ob.pose.bones[joint_bone[joint]]
                pb.keyframe_insert("rotation_quaternion", frame=frame + i)
                pb.keyframe_insert("location", frame=frame + i)
        frame += n + 6
        continue
    a = ANIMS[name]
    length = a["Keys"][-1][0]
    for r in range(repeat):
        start = frame + r * round(length * FPS)
        for t, pose in a["Keys"]:
            f = start + round(t * FPS)
            for joint in joint_bone:
                rot, pos = split(pose.get(joint, (0, 0, 0)))
                set_joint(joint, rot, pos)
            if a.get("Ground") and 0 < t < length:
                # recale le corps pour que son point le plus bas touche le sol (z = 0.05)
                bpy.context.view_layer.update()
                rot, pos = split(pose.get("Root", (0, 0, 0)))
                pos = (pos[0], pos[1], round(pos[2] + 0.05 - lowest(), 3))
                pose["Root"] = {"rot": rot, "pos": pos}
                pb = rig_ob.pose.bones[joint_bone["Root"]]
                pb.location = pb.bone.matrix_local.to_3x3().inverted() @ Vector(pos)
            for joint in joint_bone:
                pb = rig_ob.pose.bones[joint_bone[joint]]
                pb.keyframe_insert("rotation_quaternion", frame=f)
                pb.keyframe_insert("location", frame=f)
    frame += repeat * round(length * FPS) + 6
scene.frame_start, scene.frame_end = 1, frame
scene.frame_set(1)
print("ANIMS", {n: a["Keys"][-1][0] for n, a in ANIMS.items()},
      "markers", [(m.name, m.frame) for m in scene.timeline_markers])
