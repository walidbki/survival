# Animations du Chevalier (squelette de rig_knight.py).
#
# REPERE (angles en degres, Euler XYZ, autour de l'articulation, perso au repos bras baisses) :
#   X = gauche du perso, Y = arriere, Z = haut.
#   epaule X < 0 : bras vers l'avant ; epaule Z : balaie le bras a l'horizontale (Z > 0 vers la gauche)
#   coude X < 0 : plie l'avant-bras vers l'avant
#   Root / Waist / Neck X > 0 : penche en avant ; Z > 0 : tourne vers la gauche
#   hanche X < 0 : cuisse vers l'avant ; genou X > 0 : plie ; cheville X > 0 : pointe du pied vers le bas
#   "Root" = tout le corps : {"rot": (x, y, z), "pos": (x, y, z) en studs}
#   Le bouclier s'oriente seul : droit, face a l'avant du perso, tourne de "ShieldFace".
#
# LECTURE (identique dans le jeu, CharacterAnimator.client.luau) :
#   - entre les cles, courbe de Catmull-Rom (mouvement continu, pas d'arret a chaque cle) ;
#   - Idle / Run selon la vitesse ; une action par-dessus, sur "upper" (haut du corps : on peut
#     frapper en courant) ou "full", avec fondu FADE.
#   L'apercu Blender est calcule avec ces memes regles, image par image.
import bpy, json
from math import radians, cos, sin, pi
from mathutils import Euler, Matrix, Vector

FPS = 30
FADE = 0.1
SHIELD_FACE = (0, 0, 12)
UPPER = ["Waist", "Neck", "RightShoulder", "RightElbow", "RightWrist", "LeftShoulder", "LeftElbow",
         "LeftWrist", "SwordGrip", "ShieldFace"]
JOINTS = ["Root", "Waist", "Neck", "RightShoulder", "RightElbow", "RightWrist", "LeftShoulder", "LeftElbow",
          "LeftWrist", "RightHip", "RightKnee", "RightAnkle", "LeftHip", "LeftKnee", "LeftAnkle",
          "SwordGrip", "ShieldFace"]

def merge(*poses):
    out = {}
    for p in poses:
        out.update(p)
    return out

def leg(side, thigh, knee, foot, root_x=0.0, spread=4):
    """angles 'monde' -> angles d'articulation : cuisse (par rapport a la verticale),
    genou, pied (0 = a plat) ; root_x = inclinaison du bassin"""
    s = 1 if side == "Right" else -1
    hip = thigh - root_x
    ankle = foot - thigh - knee
    return {side + "Hip": (hip, spread * s, 0), side + "Knee": (knee, 0, 0), side + "Ankle": (ankle, -spread * s * 0.5, 0)}

def sword_arm(sh_x, sh_z, elbow, blade):
    """bras d'epee : blade = angle de la lame au-dessus de l'horizontale (avant)"""
    return {"RightShoulder": (sh_x, 0, sh_z), "RightElbow": (elbow, 0, 0),
            "RightWrist": (-blade - sh_x - elbow, 0, 0)}

# ---------------------------------------------------------------------------
# Garde (idle) : appuis decales, poids sur la jambe arriere, epee basse devant, bouclier leve
# ---------------------------------------------------------------------------
def guard(b=0.0):
    """b = 0..1 respiration"""
    return merge(
        {"Root": {"rot": (3, 0, -14), "pos": (0.03 * b, 0, -0.09 - 0.04 * b)},
         "Waist": (5 + 2 * b, 0, -6), "Neck": (-6 - 2 * b, 0, 20)},
        leg("Left", -18, 20 + 4 * b, 0, 3, spread=7),
        leg("Right", 8, 24 + 5 * b, 0, 3, spread=7),
        sword_arm(-22 + 2 * b, 8, -48, 28 - 3 * b), {"SwordGrip": (0, 0, -8)},
        {"LeftShoulder": (-38 + 2 * b, -12, 0), "LeftElbow": (-62, 0, 0), "ShieldFace": (0, 0, 18)},
    )

# ---------------------------------------------------------------------------
# Course : cycle de 8 poses (pied droit qui touche le sol en 0, gauche en 4)
#   cuisse / genou / pied du pied droit ; le gauche = decale de 4
# ---------------------------------------------------------------------------
LEAN = 12
THIGH = [-28, -12, 8, 25, 35, 10, -30, -40]
KNEE = [10, 35, 25, 30, 75, 110, 90, 40]
FOOT = [-10, 0, 10, 45, 55, 30, 0, -10]
BOB = [-0.16, -0.17, -0.085, -0.035]         # deux pas par cycle : pieds au sol en appui, envol ~0.1
PELVIS = [10, 7, 0, -7, -10, -7, 0, 7]        # le bassin tourne avec la jambe qui avance
ARM = [25, 18, 0, -18, -30, -22, -3, 15]       # bras d'epee oppose a la jambe droite

def run_pose(i):
    j = (i + 4) % 8
    pz = PELVIS[i]
    a = ARM[i]
    return merge(
        {"Root": {"rot": (LEAN, 0, pz), "pos": (0.05 * sin(i / 8 * 2 * pi), 0, BOB[i % 4])},
         "Waist": (6, 0, -pz * 2), "Neck": (-14 + (2 if i % 4 == 1 else 0), 0, pz)},
        leg("Right", THIGH[i], KNEE[i], FOOT[i], LEAN),
        leg("Left", THIGH[j], KNEE[j], FOOT[j], LEAN),
        {"RightShoulder": (a, 8, 0), "RightElbow": (-65 + min(a, 0) * 0.2, 0, 0), "RightWrist": (15, 0, 0),
         "SwordGrip": (0, 0, -25)},
        {"LeftShoulder": (-28 - a * 0.3, -4, 0), "LeftElbow": (-75, 0, 0), "ShieldFace": (0, 0, 45)},
    )

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------
G = guard()
SH_TUCK = {"LeftShoulder": (-22, -14, 0), "LeftElbow": (-85, 0, 0), "ShieldFace": (0, 0, 25)}

# Balayage (attaque auto, aussi en courant) : coup droit horizontal, de la droite vers la gauche
CLEAVE = [
    (0.0, None),                                                   # pose courante (fondu)
    (0.12, merge(SH_TUCK, {"Waist": (4, 0, -42), "Neck": (-4, 0, 34)},
                 sword_arm(-55, -78, -80, 10), {"SwordGrip": (0, 0, -35)})),          # armer
    (0.18, merge(SH_TUCK, {"Waist": (8, 0, -8), "Neck": (-4, 0, 8)},
                 sword_arm(-80, -20, -25, 2), {"SwordGrip": (0, 0, -5)})),            # frappe
    (0.24, merge(SH_TUCK, {"Waist": (10, 0, 34), "Neck": (-4, 0, -22)},
                 sword_arm(-78, 55, -20, -2), {"SwordGrip": (0, 0, 25)})),            # traverse
    (0.32, merge(SH_TUCK, {"Waist": (9, 0, 42), "Neck": (-4, 0, -26)},
                 sword_arm(-62, 75, -55, -8), {"SwordGrip": (0, 0, 40)})),            # accompagne
    (0.52, None),
]

# Charge (0.35 s) : epaule et bouclier en avant, buste couche ; jambes = course acceleree
CHARGE = [
    (0.0, None),
    (0.08, merge({"Waist": (26, 0, -22), "Neck": (-30, 0, 22)},
                 sword_arm(30, 10, -60, 20), {"SwordGrip": (0, 0, 0)},
                 {"LeftShoulder": (-62, -4, 0), "LeftElbow": (-55, 0, 0), "ShieldFace": (-8, 0, 0)})),
    (0.35, merge({"Waist": (24, 0, -20), "Neck": (-28, 0, 20)},
                 sword_arm(34, 10, -60, 20), {"SwordGrip": (0, 0, 0)},
                 {"LeftShoulder": (-60, -4, 0), "LeftElbow": (-55, 0, 0), "ShieldFace": (-8, 0, 0)})),
    (0.5, None),
]

# Fracas : epee levee a deux temps, abattue au sol en flechissant, remontee
def slam_low(k):
    return merge(
        {"Root": {"rot": (18, 0, 0), "pos": (0, 0, -0.37 + 0.04 * k)},
         "Waist": (30 - 3 * k, 0, 0), "Neck": (-26, 0, 0)},
        leg("Left", -52, 92, 0, 18, spread=6), leg("Right", 22, 88, 30, 18, spread=6),
        sword_arm(-62, 0, -6, -55), {"SwordGrip": (0, 0, 0)},
        {"LeftShoulder": (-10, -30, 0), "LeftElbow": (-70, 0, 0), "ShieldFace": (0, 0, 35)})

SLAM = [
    (0.0, None),
    (0.16, merge({"Root": {"rot": (-6, 0, 0), "pos": (0, 0, 0.04)}, "Waist": (-14, 0, 0), "Neck": (-4, 0, 0)},
                 leg("Left", -12, 8, 0, -6), leg("Right", 6, 6, 0, -6),
                 sword_arm(-178, 0, -45, 105), {"SwordGrip": (0, 0, 0)},
                 {"LeftShoulder": (-50, -32, 0), "LeftElbow": (-55, 0, 0), "ShieldFace": (0, 0, 40)})),
    (0.25, slam_low(0)),
    (0.45, slam_low(1)),
    (0.78, None),
]

# Bouclier epineux / Forteresse : bouclier plante devant, epee armee au-dessus (haut du corps)
SHIELD = [
    (0.0, None),
    (0.12, merge({"Waist": (10, 0, -28), "Neck": (-8, 0, 26)},
                 sword_arm(-120, -25, -70, 60), {"SwordGrip": (0, 0, -10)},
                 {"LeftShoulder": (-72, -6, 0), "LeftElbow": (-28, 0, 0), "ShieldFace": (0, 0, 0)})),
    (0.5, merge({"Waist": (9, 0, -26), "Neck": (-8, 0, 24)},
                sword_arm(-115, -25, -72, 58), {"SwordGrip": (0, 0, -10)},
                {"LeftShoulder": (-70, -6, 0), "LeftElbow": (-30, 0, 0), "ShieldFace": (0, 0, 0)})),
    (0.78, None),
]

# Esquive (0.2 s de deplacement) : impulsion basse, buste couche, puis recuperation
DODGE = [
    (0.0, None),
    (0.06, merge({"Root": {"rot": (22, 0, 0), "pos": (0, 0, -0.51)}, "Waist": (14, 0, 0), "Neck": (-28, 0, 0)},
                 leg("Right", -55, 90, 0, 22), leg("Left", 35, 55, 30, 22),
                 sword_arm(30, 10, -55, 0), {"SwordGrip": (0, 0, 0)},
                 {"LeftShoulder": (-55, -10, 0), "LeftElbow": (-55, 0, 0), "ShieldFace": (-10, 0, 0)})),
    (0.2, merge({"Root": {"rot": (14, 0, 0), "pos": (0, 0, -0.38)}, "Waist": (12, 0, 0), "Neck": (-22, 0, 0)},
                leg("Right", -38, 80, 0, 14), leg("Left", 28, 60, 20, 14),
                sword_arm(20, 10, -60, 10), {"SwordGrip": (0, 0, 0)},
                {"LeftShoulder": (-50, -10, 0), "LeftElbow": (-60, 0, 0), "ShieldFace": (-6, 0, 0)})),
    (0.42, None),
]

ANIMS = {
    "Idle": {"Loop": True, "Keys": [(0, guard(0)), (1.2, guard(1)), (2.4, guard(0))]},
    "Run": {"Loop": True, "Speed": 16, "Keys": [(i * 0.06, run_pose(i % 8)) for i in range(9)]},
    "Cleave": {"Layer": "upper", "Keys": CLEAVE},
    "Charge": {"Layer": "upper", "Keys": CHARGE},
    "Slam": {"Layer": "full", "Keys": SLAM},
    "Shield": {"Layer": "upper", "Keys": SHIELD},
    "Dodge": {"Layer": "full", "Keys": DODGE},
}

# ---------------------------------------------------------------------------
# Echantillonnage (Catmull-Rom sur les angles, comme dans le jeu)
# ---------------------------------------------------------------------------
ZERO = ((0, 0, 0), (0, 0, 0))

def chan(pose, j):
    v = pose.get(j)
    if v is None:
        return (SHIELD_FACE, (0, 0, 0)) if j == "ShieldFace" else ZERO
    if isinstance(v, dict):
        return tuple(v.get("rot", (0, 0, 0))), tuple(v.get("pos", (0, 0, 0)))
    return tuple(v), (0, 0, 0)

def cr(p0, p1, p2, p3, t):
    t2, t3 = t * t, t * t * t
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)

def sample(keys, t, loop, length):
    """keys = [(t, {joint: (rot, pos)})] complets -> {joint: (rot, pos)}"""
    n = len(keys)
    if loop:
        t %= length
    t = min(max(t, keys[0][0]), keys[-1][0])
    i = max(k for k in range(n - 1) if keys[k][0] <= t) if t < keys[-1][0] else n - 2
    def at(k):
        if loop:
            if k < 0:
                return keys[n - 1 + k][1]          # la derniere cle = la premiere
            if k >= n:
                return keys[k - n + 1][1]
        return keys[min(max(k, 0), n - 1)][1]
    k0, k1 = keys[i], keys[i + 1]
    u = (t - k0[0]) / max(k1[0] - k0[0], 1e-6)
    out = {}
    for j in JOINTS:
        a, b, c, d = at(i - 1)[j], at(i)[j], at(i + 1)[j], at(i + 2)[j]
        out[j] = tuple(tuple(cr(a[x][y], b[x][y], c[x][y], d[x][y], u) for y in range(3)) for x in range(2))
    return out

def full(pose):
    return {j: chan(pose, j) for j in JOINTS}

def prepared(name, base=None):
    """cles completes ; les cles None d'une action = pose de garde (remplacee au fondu)"""
    a = ANIMS[name]
    return [(t, full(p if p is not None else G)) for t, p in a["Keys"]]

def lerp_pose(p, q, w):
    out = {}
    for j in JOINTS:
        out[j] = tuple(tuple(p[j][x][y] + (q[j][x][y] - p[j][x][y]) * w for y in range(3)) for x in range(2))
    return out

def R(e):
    return Euler([radians(a) for a in e], "XYZ").to_matrix()

def compose(base_name, base_t, action=None, action_t=0.0):
    """pose finale = locomotion + action (fondu d'entree / sortie)"""
    a = ANIMS[base_name]
    keys = prepared(base_name)
    length = keys[-1][0]
    pose = sample(keys, base_t, a.get("Loop", False), length)
    if action:
        akeys = prepared(action)
        alen = akeys[-1][0]
        ap = sample(akeys, action_t, False, alen)
        w = min(1, action_t / FADE, max(0, (alen - action_t) / FADE))
        joints = UPPER if ANIMS[action].get("Layer") == "upper" else JOINTS
        blended = lerp_pose(pose, ap, w)
        for j in joints:
            pose[j] = blended[j]
    return pose

# ---------------------------------------------------------------------------
# Apercu dans Blender : tout a la suite, une cle par image
# ---------------------------------------------------------------------------
PREVIEW = [  # (marqueur, locomotion, duree, action, debut de l'action)
    ("Idle", "Idle", 2.4, None, 0),
    ("Run", "Run", 1.44, None, 0),
    ("Run + Cleave", "Run", 1.2, "Cleave", 0.1),
    ("Cleave", "Idle", 0.7, "Cleave", 0.05),
    ("Charge", "Run", 0.6, "Charge", 0.05),
    ("Slam", "Idle", 0.95, "Slam", 0.05),
    ("Shield", "Idle", 0.95, "Shield", 0.05),
    ("Run + Shield", "Run", 1.0, "Shield", 0.1),
    ("Dodge", "Idle", 0.6, "Dodge", 0.05),
]

def apply(scene, rig, joint_bone, pose, frame, last):
    for joint, bone in joint_bone.items():
        if joint in ("ShieldGrip",):
            continue
        pb = rig.pose.bones[bone]
        rot, pos = pose[joint]
        B = pb.bone.matrix_local.to_3x3()
        q = (B.inverted() @ R(rot) @ B).to_quaternion()
        if bone in last and q.dot(last[bone]) < 0:
            q.negate()
        last[bone] = q
        pb.rotation_quaternion = q
        pb.location = B.inverted() @ Vector(pos)
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        pb.keyframe_insert("location", frame=frame)
    # bouclier : droit, face a l'avant du perso (tourne de ShieldFace)
    chain = Matrix.Identity(3)
    for j in ("Root", "Waist", "LeftShoulder", "LeftElbow"):
        chain = chain @ R(pose[j][0])
    g = chain.inverted() @ R(pose["ShieldFace"][0])
    pb = rig.pose.bones["ShieldGrip"]
    B = pb.bone.matrix_local.to_3x3()
    q = (B.inverted() @ g @ B).to_quaternion()
    if "ShieldGrip" in last and q.dot(last["ShieldGrip"]) < 0:
        q.negate()
    last["ShieldGrip"] = q
    pb.rotation_quaternion = q
    pb.keyframe_insert("rotation_quaternion", frame=frame)

def build_preview():
    scene = bpy.context.scene
    scene.render.fps = FPS
    rig = bpy.data.objects["KnightRig"]
    joint_bone = json.loads(scene["joint_bone"])
    rig.animation_data_clear()
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    scene.timeline_markers.clear()
    frame, last = 1, {}
    for label, base, dur, action, at in PREVIEW:
        scene.timeline_markers.new(label, frame=frame)
        n = round(dur * FPS)
        for k in range(n):
            t = k / FPS
            act_t = t - at
            alen = ANIMS[action]["Keys"][-1][0] if action else 0
            use = action if action and 0 <= act_t <= alen else None
            # pendant la course, le temps de la course avance a vitesse normale
            apply(scene, rig, joint_bone, compose(base, t, use, act_t), frame + k, last)
        frame += n + 8
    for fc in rig.animation_data.action.fcurves if hasattr(rig.animation_data.action, "fcurves") else []:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
    scene.frame_start, scene.frame_end = 1, frame
    scene.frame_set(1)
    return [(m.name, m.frame) for m in scene.timeline_markers]

if __name__ == "__main__":
    print("MARKERS", build_preview())
