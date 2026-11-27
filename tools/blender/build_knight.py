# Construit le Chevalier low-poly (pieces nommees comme un rig R15) et fait des rendus.
# Lancer : blender -b --python tools/blender/build_knight.py -- <dossier_sortie_absolu>
# Unites : 1 metre Blender = 1 stud. Le personnage regarde vers -Y, haut = +Z.
# Style : chevalier noir (acier sombre, rouge sang, bronze), heaume a cornes, yeux qui brillent.
# Formes arrondies : biseaux a plusieurs segments, cylindres a 12 cotes, ombrage lisse
# (aretes vives seulement au-dela de SHARP_ANGLE).
import bpy, bmesh, math, sys, os
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else os.getcwd()
os.makedirs(OUT, exist_ok=True)
rad = math.radians
SHARP_ANGLE = 38

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# --- materiaux ---
def srgb(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)

MATS = {}
def mat(name, hexcol, rough=0.55, metal=0.0, glow=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    rgb = srgb(hexcol)
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if glow > 0:
        for key in ("Emission Color", "Emission"):
            if key in b.inputs:
                b.inputs[key].default_value = (*rgb, 1)
                break
        if "Emission Strength" in b.inputs:
            b.inputs["Emission Strength"].default_value = glow
    m.diffuse_color = (*rgb, 1)
    MATS[name] = m

mat("Plate", "5E6672", 0.3, 0.75)       # acier sombre
mat("PlateDark", "2A2E35", 0.38, 0.6)   # acier noirci
mat("Mail", "3A3F47", 0.6, 0.4)
mat("Trim", "B5832B", 0.32, 0.8)        # bronze
mat("Blood", "8A1820", 0.75)            # rouge sang (cape, tabard)
mat("BloodDark", "5A0F15", 0.8)
mat("Leather", "3A2418", 0.85)
mat("Fur", "2B2420", 0.95)
mat("Void", "08090B", 0.9)
mat("Glow", "FF4A1C", 0.5, 0.0, 8.0)
mat("Horn", "D9CCAE", 0.55)
mat("HornTip", "4A4038", 0.6)
mat("Blade", "DCE3EA", 0.22, 0.7)

# --- constructeur de pieces ---
class Part:
    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []

    def _finish(self, before, matname):
        if matname not in self.mats:
            self.mats.append(matname)
        idx = self.mats.index(matname)
        for f in set(self.bm.faces) - before:
            f.material_index = idx

    def _bevel(self, verts, b, seg):
        if b > 0:
            edges = list({e for v in verts for e in v.link_edges})
            bmesh.ops.bevel(self.bm, geom=edges, offset=b, segments=seg, profile=0.5,
                            affect="EDGES", clamp_overlap=True)

    def box(self, matname, size, M, bevel=0.0, taper=(1, 1), seg=1):
        before = set(self.bm.faces)
        v = bmesh.ops.create_cube(self.bm, size=1)["verts"]
        for p in v:
            tx, ty = taper if p.co.z > 0 else (1, 1)
            p.co = Vector((p.co.x * size[0] * tx, p.co.y * size[1] * ty, p.co.z * size[2]))
        bmesh.ops.transform(self.bm, matrix=M, verts=v)
        self._bevel(v, bevel, seg)
        self._finish(before, matname)

    def cyl(self, matname, r1, r2, depth, M, seg=12, scale=(1, 1, 1), bevel=0.0):
        """r1 = bas (-Z), r2 = haut (+Z)."""
        before = set(self.bm.faces)
        v = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=seg,
                                  radius1=r1, radius2=r2, depth=depth,
                                  matrix=Matrix.Rotation(math.pi / seg, 4, "Z"))["verts"]
        for p in v:
            p.co = Vector((p.co.x * scale[0], p.co.y * scale[1], p.co.z * scale[2]))
        bmesh.ops.transform(self.bm, matrix=M, verts=v)
        bmesh.ops.remove_doubles(self.bm, verts=v, dist=0.0005)
        if bevel > 0:  # arrondit seulement les bords des bouchons
            v = [x for x in v if x.is_valid]
            caps = [e for e in {e for x in v for e in x.link_edges}
                    if len(e.link_faces) == 2 and e.calc_face_angle(0) > rad(60)]
            bmesh.ops.bevel(self.bm, geom=caps, offset=bevel, segments=1, profile=0.5,
                            affect="EDGES", clamp_overlap=True)
        self._finish(before, matname)

    def spike(self, matname, start, direction, length, r1, r2=0.0, M=Matrix(), seg=8):
        d = Vector(direction).normalized()
        center = Vector(start) + d * (length / 2)
        rot = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        self.cyl(matname, r1, max(r2, 0.0), length, M @ Matrix.Translation(center) @ rot, seg=seg)
        return Vector(start) + d * length

    def curve(self, matname, start, dirs, length, r0, r_end, M=Matrix(), seg=8, tipmat=None):
        """Suite de cones qui suit une courbe (cornes)."""
        q, n = Vector(start), len(dirs)
        for i, d in enumerate(dirs):
            ra = r0 + (r_end - r0) * i / n
            rb = r0 + (r_end - r0) * (i + 1) / n
            m = tipmat if (tipmat and i == n - 1) else matname
            q = self.spike(m, q, d, length / n * 1.04, ra, rb, M=M, seg=seg)
            q = q - Vector(d).normalized() * (length / n * 0.04)
        return q

    def ball(self, matname, r, M, scale=(1, 1, 1), seg=10, rings=6, cut_below=None):
        before = set(self.bm.faces)
        v = bmesh.ops.create_uvsphere(self.bm, u_segments=seg, v_segments=rings, radius=r)["verts"]
        if cut_below is not None:
            for p in v:
                if p.co.z < cut_below:
                    p.co.z = cut_below
        for p in v:
            p.co = Vector((p.co.x * scale[0], p.co.y * scale[1], p.co.z * scale[2]))
        bmesh.ops.transform(self.bm, matrix=M, verts=v)
        bmesh.ops.remove_doubles(self.bm, verts=v, dist=0.001)
        self._finish(before, matname)

    def rivet(self, pos, M=Matrix(), r=0.04, matname="Trim"):
        self.ball(matname, r, M @ Matrix.Translation(pos), seg=5, rings=3)

    def loft(self, matname, stations, section, M):
        """Forme le long de Z : stations = [(z, w, t)], section(w, t) -> contour (x, y).
        Une station de largeur 0 = pointe."""
        before = set(self.bm.faces)
        rings = []
        for z, w, t in stations:
            if w <= 1e-6:
                rings.append([self.bm.verts.new((0, 0, z))])
            else:
                rings.append([self.bm.verts.new((x, y, z)) for x, y in section(w, t)])
        for ring in (rings[0], rings[-1]):
            if len(ring) > 2:
                self.bm.faces.new(ring)
        for a, b in zip(rings, rings[1:]):
            n = len(a)
            for i in range(n):
                j = (i + 1) % n
                if len(b) == 1:
                    self.bm.faces.new((a[i], a[j], b[0]))
                elif len(a) == 1:
                    self.bm.faces.new((a[0], b[j], b[i]))
                else:
                    self.bm.faces.new((a[i], a[j], b[j], b[i]))
        new = list(set(self.bm.faces) - before)
        bmesh.ops.recalc_face_normals(self.bm, faces=new)
        bmesh.ops.transform(self.bm, matrix=M, verts=[v for r in rings for v in r])
        self._finish(before, matname)

    def prism(self, matname, outline, thick, M, bend=0.0, bevel=0.0):
        """Contour 2D (x, z) extrude sur Y ; bend courbe les cotes vers -Y (y -= bend * x^2)."""
        before = set(self.bm.faces)
        front = [self.bm.verts.new((x, -thick / 2, z)) for x, z in outline]
        back = [self.bm.verts.new((x, thick / 2, z)) for x, z in outline]
        self.bm.faces.new(front)
        self.bm.faces.new(back)
        n = len(outline)
        for i in range(n):
            j = (i + 1) % n
            self.bm.faces.new((front[i], front[j], back[j], back[i]))
        new = list(set(self.bm.faces) - before)
        bmesh.ops.recalc_face_normals(self.bm, faces=new)
        if bevel > 0:
            fs, bs = set(front), set(back)  # contours avant et arriere
            rims = [e for e in {e for f in new for e in f.edges}
                    if set(e.verts) <= fs or set(e.verts) <= bs]
            bmesh.ops.bevel(self.bm, geom=rims, offset=bevel, segments=2, profile=0.5,
                            affect="EDGES", clamp_overlap=True)
        allv = list({v for f in set(self.bm.faces) - before for v in f.verts})
        for v in allv:
            v.co.y -= bend * v.co.x * v.co.x
        bmesh.ops.triangulate(self.bm, faces=[f for f in set(self.bm.faces) - before if len(f.verts) > 4])
        bmesh.ops.transform(self.bm, matrix=M, verts=allv)
        self._finish(before, matname)

    def build(self, collection):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(MATS[m])
        try:  # ombrage lisse, aretes vives au-dela de SHARP_ANGLE
            me.shade_smooth()
            me.set_sharp_from_angle(angle=rad(SHARP_ANGLE))
        except AttributeError:
            for p in me.polygons:
                p.use_smooth = False
        ob = bpy.data.objects.new(self.name, me)
        collection.objects.link(ob)
        xs = [v.co for v in me.vertices]
        c = Vector([(min(p[i] for p in xs) + max(p[i] for p in xs)) / 2 for i in range(3)])
        me.transform(Matrix.Translation(-c))
        ob.location = c
        return ob

T = lambda x, y, z: Matrix.Translation((x, y, z))
def TR(x, y, z, rx=0, ry=0, rz=0):
    return T(x, y, z) @ Matrix.Rotation(rad(rz), 4, "Z") @ Matrix.Rotation(rad(ry), 4, "Y") @ Matrix.Rotation(rad(rx), 4, "X")

col = bpy.data.collections.new("Knight")
scene.collection.children.link(col)
parts = {}

# ================= jambes (droite du perso = -X) =================
for side, sx in (("Right", -1), ("Left", 1)):
    x = 0.34 * sx
    p = Part(f"{side}Foot")
    p.box("PlateDark", (0.42, 0.6, 0.3), T(x, -0.04, 0.15), bevel=0.1, taper=(0.85, 0.8), seg=2)
    for y, z, s in ((-0.12, 0.29, 1.0), (-0.22, 0.25, 0.92), (-0.31, 0.2, 0.8)):
        p.box("Plate", (0.38 * s, 0.13, 0.07), TR(x, y, z, rx=-28), bevel=0.03, seg=1)  # lames
    p.box("Leather", (0.44, 0.62, 0.06), T(x, -0.04, 0.03), bevel=0.02)                 # semelle
    parts[p.name] = p.build(col)

    p = Part(f"{side}LowerLeg")
    p.cyl("Plate", 0.19, 0.25, 0.92, T(x, 0, 0.77), bevel=0.03)
    p.cyl("Trim", 0.215, 0.215, 0.06, T(x, 0, 0.38), bevel=0.02)
    p.cyl("PlateDark", 0.24, 0.26, 0.08, T(x, 0, 0.95), bevel=0.02)
    p.ball("Plate", 0.2, T(x, -0.12, 1.2), scale=(1.05, 0.9, 1))
    p.cyl("Trim", 0.13, 0.13, 0.05, TR(x, -0.27, 1.2, rx=90))
    p.spike("PlateDark", (x, -0.29, 1.2), (0, -1, 0.35), 0.24, 0.08)
    for a in (-1, 1):
        p.rivet((x + 0.17 * a, -0.08, 0.8), r=0.03)
    parts[p.name] = p.build(col)

    p = Part(f"{side}UpperLeg")
    p.cyl("Mail", 0.25, 0.29, 0.86, T(x, 0, 1.68), bevel=0.03)
    p.box("Plate", (0.42, 0.12, 0.62), TR(x, -0.24, 1.76, rx=6), bevel=0.06, taper=(1.12, 1), seg=2)
    p.box("PlateDark", (0.46, 0.13, 0.08), TR(x, -0.25, 1.46, rx=6), bevel=0.03)
    p.rivet((x - 0.15, -0.31, 1.9), r=0.03); p.rivet((x + 0.15, -0.31, 1.9), r=0.03)
    parts[p.name] = p.build(col)

# ================= bassin =================
p = Part("LowerTorso")
p.box("Mail", (1.1, 0.7, 0.45), T(0, 0, 2.28), bevel=0.15, seg=2)
p.box("Leather", (1.2, 0.8, 0.2), T(0, 0, 2.5), bevel=0.08, seg=2)
p.box("Trim", (0.28, 0.1, 0.26), T(0, -0.42, 2.5), bevel=0.06)
p.ball("Glow", 0.06, T(0, -0.48, 2.5), seg=8, rings=5)
for sx in (-1, 1):
    # tassettes : deux lames arrondies par cote
    for k, (z, w) in enumerate(((2.22, 0.48), (2.0, 0.44))):
        p.box("PlateDark" if k else "Plate", (w, 0.1, 0.26), TR(0.4 * sx, -0.32 - 0.03 * k, z, rx=12, rz=-18 * sx),
              bevel=0.05, taper=(1.1, 1))
    p.box("Trim", (0.46, 0.11, 0.05), TR(0.4 * sx, -0.36, 1.88, rx=12, rz=-18 * sx), bevel=0.02)
    p.box("PlateDark", (0.1, 0.5, 0.48), TR(0.6 * sx, 0, 2.17, ry=-12 * sx), bevel=0.05)
    # sacoches de ceinture
    p.box("Leather", (0.2, 0.18, 0.24), TR(0.5 * sx, 0.28, 2.38, rz=25 * sx), bevel=0.06)
    p.box("Leather", (0.21, 0.19, 0.08), TR(0.5 * sx, 0.28, 2.5, rz=25 * sx), bevel=0.03)
    p.rivet((0.46 * sx, 0.18, 2.44), r=0.025)
rag = [(-0.28, 0), (0.28, 0), (0.3, -0.72), (0.16, -0.86), (0.04, -0.7), (-0.1, -0.95), (-0.2, -0.74), (-0.3, -0.82)]
p.prism("Blood", rag, 0.05, T(0, -0.44, 2.38), bend=-0.25)
p.prism("Blood", [(x * 1.1, z) for x, z in rag], 0.05, T(0, 0.42, 2.38), bend=0.25)
parts[p.name] = p.build(col)

# ================= torse : cuirasse galbee, col de fourrure, cape qui epouse le dos =================
p = Part("UpperTorso")
p.box("Plate", (1.05, 0.76, 1.15), T(0, 0, 3.17), bevel=0.24, taper=(1.42, 1.1), seg=3)
for sx in (-1, 1):  # galbe des pectoraux
    p.ball("Plate", 0.34, T(0.27 * sx, -0.3, 3.36), scale=(1.05, 0.45, 0.8))
    p.box("Trim", (0.48, 0.05, 0.06), TR(0.27 * sx, -0.47, 3.12, ry=-22 * sx), bevel=0.02)
    for z in (3.5, 3.25):
        p.rivet((0.52 * sx, -0.36, z), r=0.035)
p.box("PlateDark", (0.1, 0.12, 0.9), TR(0, -0.44, 3.22), bevel=0.04, taper=(1.0, 1.1))  # arete
# lames du ventre (faulds) arrondies
for k, z in enumerate((2.78, 2.64)):
    p.cyl("PlateDark" if k else "Plate", 0.47 - 0.02 * k, 0.5 - 0.02 * k, 0.13, T(0, -0.02, z),
          scale=(1.2, 0.86, 1), bevel=0.03)
p.cyl("Trim", 0.45, 0.45, 0.04, T(0, -0.02, 2.57), scale=(1.2, 0.86, 1))
# col de fourrure
p.ball("Fur", 0.5, T(0, 0.06, 3.8), scale=(1.42, 1.12, 0.42), seg=14, rings=7)
# cape : contour detaille, courbee autour du dos
top = [(-0.66 + i * 0.22, 0) for i in range(7)]
bottom = [(0.84, -2.35), (0.62, -2.2), (0.44, -2.6), (0.2, -2.32), (-0.04, -2.72),
          (-0.28, -2.34), (-0.5, -2.6), (-0.68, -2.28), (-0.84, -2.42)]
cape = top + bottom
p.prism("Blood", cape, 0.05, TR(0, 0.56, 3.66, rx=10), bend=0.32)
p.prism("BloodDark", [(x * 0.98, z * 0.99) for x, z in cape], 0.03, TR(0, 0.6, 3.66, rx=10), bend=0.32)
for sx in (-1, 1):  # agrafes
    p.cyl("Trim", 0.09, 0.09, 0.05, TR(0.56 * sx, -0.08, 3.68, rx=90), bevel=0.015)
    p.ball("Glow", 0.035, T(0.56 * sx, -0.11, 3.68), seg=6, rings=4)
parts[p.name] = p.build(col)

# ================= tete : heaume arrondi, crete, joues, yeux, cornes courbes =================
p = Part("Head")
p.cyl("Plate", 0.42, 0.44, 0.66, T(0, 0, 4.15), bevel=0.05)
p.ball("Plate", 0.44, T(0, 0.01, 4.47), scale=(1, 1, 0.95), cut_below=0)     # dome
p.cyl("Plate", 0.2, 0.0, 0.3, T(0, 0.01, 4.98), seg=12)                          # pointe
p.cyl("Trim", 0.465, 0.465, 0.07, T(0, 0, 4.47), bevel=0.02)
for sx in (-1, 1):  # joues bombees
    p.ball("PlateDark", 0.2, T(0.28 * sx, -0.27, 3.98), scale=(0.7, 0.6, 1.2))
    for z in (4.04, 3.92):
        p.rivet((0.36 * sx, -0.31, z), r=0.025)
p.box("PlateDark", (0.12, 0.06, 0.5), T(0, -0.405, 4.1), bevel=0.02)  # nasal
p.box("Void", (0.66, 0.1, 0.12), T(0, -0.37, 4.22), bevel=0.04)
for sx in (-1, 1):
    p.box("Glow", (0.16, 0.06, 0.08), TR(0.18 * sx, -0.41, 4.22, ry=-10 * sx), bevel=0.02)
    # corne courbe : sort sur le cote, monte, puis avance
    dirs = [(sx, 0.05, 0.1), (sx, 0.0, 0.5), (0.6 * sx, -0.05, 1.0), (0.2 * sx, -0.25, 1.0), (-0.05 * sx, -0.6, 0.8)]
    p.cyl("Trim", 0.13, 0.13, 0.07, TR(0.43 * sx, 0, 4.32, ry=90 * sx), bevel=0.02)
    p.curve("Horn", (0.42 * sx, 0.0, 4.32), dirs, 0.95, 0.13, 0.0, tipmat="HornTip")
parts[p.name] = p.build(col)

# ================= bras : epaulieres superposees, coudieres, gantelets =================
for side, sx in (("Right", -1), ("Left", 1)):
    x = 0.95 * sx
    p = Part(f"{side}UpperArm")
    p.cyl("Mail", 0.2, 0.22, 0.66, T(x, 0, 3.2), bevel=0.03)
    px = x + 0.06 * sx
    p.ball("Plate", 0.47, T(px, 0, 3.48), scale=(1.05, 1.1, 0.82), cut_below=-0.08)
    for k, (z, r) in enumerate(((3.36, 0.5), (3.23, 0.47), (3.11, 0.43))):
        p.cyl("PlateDark" if k % 2 == 0 else "Plate", r, r + 0.01, 0.12, T(px + 0.02 * k * sx, 0, z),
              scale=(1.05, 1.1, 1), bevel=0.03)
    p.cyl("Trim", 0.44, 0.44, 0.04, T(px + 0.04 * sx, 0, 3.04), scale=(1.05, 1.1, 1))
    for i in range(5):  # rivets sur le bord
        a = rad(-60 + i * 30)
        p.rivet((px + sx * 0.54 * math.cos(a), 0.57 * math.sin(a), 3.36), r=0.03)
    for y, h in ((-0.22, 0.34), (0.0, 0.46), (0.22, 0.34)):
        b = Vector((px + 0.14 * sx, y, 3.8))
        p.cyl("Trim", 0.11, 0.11, 0.05, T(*b) @ Vector((0.45 * sx, y * 0.4, 1)).to_track_quat("Z", "Y").to_matrix().to_4x4())
        p.spike("PlateDark", b, (0.45 * sx, y * 0.4, 1), h, 0.085)
    parts[p.name] = p.build(col)

    p = Part(f"{side}LowerArm")
    p.cyl("Plate", 0.27, 0.19, 0.66, T(x, 0, 2.55), bevel=0.03)
    p.cyl("PlateDark", 0.29, 0.26, 0.14, T(x, 0, 2.27), bevel=0.04)
    p.cyl("Trim", 0.28, 0.28, 0.04, T(x, 0, 2.36))
    p.ball("Plate", 0.17, T(x, 0.12, 2.86), scale=(1, 0.8, 0.9))   # coudiere
    p.spike("PlateDark", (x, 0.24, 2.86), (0.2 * sx, 1, -0.2), 0.22, 0.07)
    p.box("PlateDark", (0.08, 0.08, 0.42), TR(x - 0.2 * sx, -0.08, 2.55), bevel=0.03)
    parts[p.name] = p.build(col)

    p = Part(f"{side}Hand")
    p.box("PlateDark", (0.3, 0.34, 0.28), T(x, -0.02, 2.06), bevel=0.1, seg=2)
    for k in range(3):  # jointures
        p.box("Plate", (0.32, 0.09, 0.07), T(x, -0.14 + 0.1 * k, 2.17 - 0.06 * k), bevel=0.03)
    parts[p.name] = p.build(col)

# ================= epee lourde (main droite), runes qui brillent =================
base = T(-0.95, -0.06, 2.06) @ Matrix.Rotation(rad(-12), 4, "Y") @ Matrix.Rotation(rad(145), 4, "X")
p = Part("Sword")
# --- lame : section en losange a plat central, silhouette effilee ---
def blade_section(w, t):
    return [(w, 0), (0.42 * w, t), (-0.42 * w, t), (-w, 0), (-0.42 * w, -t), (0.42 * w, -t)]
blade = [(0.34, 0.095, 0.032), (0.42, 0.13, 0.035), (0.9, 0.138, 0.034), (1.5, 0.126, 0.031),
         (1.88, 0.097, 0.025), (2.08, 0.05, 0.016), (2.2, 0.0, 0.0)]
p.loft("Blade", blade, blade_section, base)
for sy in (-1, 1):
    # gorge sombre sur chaque face, runes qui brillent dedans
    p.box("PlateDark", (0.07, 0.008, 1.1), base @ T(0, 0.037 * sy, 1.0), taper=(0.5, 1))
    for k, z in enumerate((0.55, 0.72, 0.89, 1.06, 1.23, 1.4)):
        y = 0.042 * sy
        if k % 3 == 0:    # losange
            p.box("Glow", (0.04, 0.006, 0.04), base @ TR(0, y, z, ry=45))
        elif k % 3 == 1:  # chevron
            for a in (-1, 1):
                p.box("Glow", (0.017, 0.006, 0.07), base @ TR(0.013 * a, y, z, ry=35 * a))
        else:             # trait
            p.box("Glow", (0.017, 0.006, 0.1), base @ T(0, y, z))
    p.box("Trim", (0.09, 0.012, 0.12), base @ T(0, 0.036 * sy, 0.4), taper=(0.25, 1))  # languette
# --- garde : bloc central serti d'une gemme, quillons courbes vers la lame ---
p.box("PlateDark", (0.22, 0.12, 0.13), base @ T(0, 0, 0.28), bevel=0.04, seg=2)
p.box("Trim", (0.24, 0.13, 0.03), base @ T(0, 0, 0.345), bevel=0.012)
for sy in (-1, 1):
    p.cyl("Trim", 0.055, 0.055, 0.02, base @ TR(0, 0.062 * sy, 0.28, rx=90), seg=10)
    p.ball("Glow", 0.04, base @ T(0, 0.07 * sy, 0.28), scale=(1, 0.55, 1.3), seg=6, rings=4)
for sx in (-1, 1):
    dirs = [(sx, 0, -0.15), (sx, 0, 0.1), (sx, 0, 0.45), (0.6 * sx, 0, 1.0)]
    end = p.curve("PlateDark", (0.1 * sx, 0, 0.28), dirs, 0.4, 0.045, 0.022, M=base)
    p.ball("Trim", 0.04, base @ Matrix.Translation(end), seg=8, rings=5)
# --- poignee : cuir enroule, viroles ---
p.cyl("Leather", 0.056, 0.056, 0.42, base, seg=10)
for k in range(7):
    p.cyl("Fur", 0.064, 0.064, 0.032, base @ TR(0, 0, -0.18 + k * 0.06, rx=14), seg=10)
for z in (0.2, -0.21):
    p.cyl("Trim", 0.07, 0.07, 0.04, base @ T(0, 0, z), seg=10, bevel=0.01)
# --- pommeau : collerette, gemme taillee tenue par quatre griffes ---
p.cyl("Trim", 0.08, 0.06, 0.06, base @ T(0, 0, -0.26), seg=10, bevel=0.01)
p.ball("Glow", 0.07, base @ T(0, 0, -0.36), scale=(1, 1, 1.3), seg=6, rings=4)
for a in range(4):
    ca, sa = math.cos(a * math.pi / 2 + math.pi / 4), math.sin(a * math.pi / 2 + math.pi / 4)
    p.curve("Trim", (0.055 * ca, 0.055 * sa, -0.28), [(ca, sa, -1.4), (0.3 * ca, 0.3 * sa, -1), (-ca, -sa, -1.2)],
            0.2, 0.02, 0.008, M=base, seg=6)
p.ball("Trim", 0.03, base @ T(0, 0, -0.46), seg=8, rings=5)
sword_center = base @ Vector((0, 0, 0.75))
sword_face = (base.to_3x3() @ Vector((0, -1, 0))).normalized()
sword_mid = base @ Vector((0, 0, 0.85))
parts[p.name] = p.build(col)

# ================= bouclier epineux (bras gauche) =================
base = T(1.28, -0.1, 2.5) @ Matrix.Rotation(rad(58), 4, "Z")
outline = [(-0.55, 0.65), (0.55, 0.65), (0.55, 0.05), (0.33, -0.45), (0, -0.8), (-0.33, -0.45), (-0.55, 0.05)]
p = Part("Shield")
p.prism("PlateDark", [(x * 1.12, z * 1.1) for x, z in outline], 0.1, base @ T(0, 0.03, 0), bend=-0.12, bevel=0.03)
p.prism("Blood", outline, 0.1, base @ T(0, -0.02, 0), bend=-0.12, bevel=0.03)
p.box("PlateDark", (0.14, 0.06, 1.05), base @ T(0, -0.09, -0.05), bevel=0.025)
for sx in (-1, 1):
    p.box("PlateDark", (0.12, 0.06, 0.75), base @ TR(0.2 * sx, -0.1, 0.15, ry=-38 * sx), bevel=0.025)
p.ball("Trim", 0.18, base @ T(0, -0.09, 0.12), scale=(1, 0.55, 1))
p.cyl("PlateDark", 0.2, 0.2, 0.05, base @ TR(0, -0.07, 0.12, rx=90), bevel=0.015)
p.spike("Plate", (0, -0.17, 0.12), (0, -1, 0), 0.36, 0.1, 0.0, M=base)
edge = [(-0.62, 0.72), (0.62, 0.72), (0.62, 0.1), (0.38, -0.5), (0, -0.88), (-0.38, -0.5), (-0.62, 0.1)]
for (ex, ez) in edge:
    d = Vector((ex, 0, ez - 0.05)).normalized()
    p.ball("Trim", 0.055, base @ T(ex * 0.97, -0.06 + 0.12 * ex * ex, ez * 0.97), seg=6, rings=4)
    p.spike("Plate", (ex, 0.12 * ex * ex, ez), (d.x, -0.25, d.z), 0.26, 0.07, 0.0, M=base)
for i in range(8):  # rivets du bord
    t = i / 8
    a, b = outline[int(t * 7)], outline[(int(t * 7) + 1) % 7]
    f = t * 7 - int(t * 7)
    rx, rz = a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f
    p.rivet((rx * 0.88, -0.07 + 0.11 * rx * rx, rz * 0.88 + 0.01), M=base, r=0.03)
parts[p.name] = p.build(col)

for o in sorted(parts.values(), key=lambda o: o.name):
    print("  ", o.name, sum(len(f.vertices) - 2 for f in o.data.polygons))
tris = sum(sum(len(f.vertices) - 2 for f in o.data.polygons) for o in parts.values())
print("PARTS", sorted(parts), "TRIS", tris)

# ================= rendu =================
try:
    scene.render.engine = "BLENDER_EEVEE"
except TypeError as e:
    print("engine", e)
    scene.render.engine = "BLENDER_EEVEE_NEXT"
try:
    scene.view_settings.view_transform = "Standard"
except TypeError:
    pass
world = bpy.data.worlds.new("W")
world.use_nodes = True
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = (*srgb("B8C4D4"), 1)
bg.inputs[1].default_value = 0.8
scene.world = world

sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.data.angle = rad(8)
sun.rotation_euler = (rad(50), 0, rad(-35))
scene.collection.objects.link(sun)

ground_me = bpy.data.meshes.new("Ground")
gbm = bmesh.new()
bmesh.ops.create_grid(gbm, x_segments=1, y_segments=1, size=30)
gbm.to_mesh(ground_me); gbm.free()
mat("Grass", "6DAA3C", 0.9)
ground_me.materials.append(MATS["Grass"])
ground = bpy.data.objects.new("Ground", ground_me)
scene.collection.objects.link(ground)

cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
scene.collection.objects.link(cam)
scene.camera = cam
target = Vector((0, 0, 2.7))

def shoot(name, yaw, pitch, dist, res, ortho=None, tgt=target, lens=70):
    d = Vector((math.sin(rad(yaw)) * math.cos(rad(pitch)) * -1,
                -math.cos(rad(yaw)) * math.cos(rad(pitch)),
                math.sin(rad(pitch))))
    cam.location = tgt + d * dist
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam.data.type = "ORTHO"; cam.data.ortho_scale = ortho
    else:
        cam.data.type = "PERSP"; cam.data.lens = lens
    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)

shoot("knight_front", -30, 12, 18.5, (900, 1100))
shoot("knight_back", 150, 18, 18.5, (900, 1100))
shoot("knight_head", -25, 10, 9, (700, 700), tgt=Vector((0, -0.1, 4.1)), lens=85)
shoot("knight_sword", -15, 20, 9, (700, 900), tgt=sword_center, lens=85)
# epee seule, vue de face
for o in col.objects:
    o.hide_render = o.name != "Sword"
ground.hide_render = True
bg.inputs[0].default_value = (*srgb("2A2F38"), 1)
sun_rot = sun.rotation_euler.copy()
light_dir = (-sword_face + Vector((0.3, 0, -0.5))).normalized()
sun.rotation_euler = light_dir.to_track_quat("-Z", "Y").to_euler()
cam.location = sword_mid + sword_face * 9
cam.rotation_euler = (-sword_face).to_track_quat("-Z", "Y").to_euler()
cam.data.type = "PERSP"; cam.data.lens = 70
scene.render.resolution_x, scene.render.resolution_y = (600, 1000)
scene.render.filepath = os.path.join(OUT, "knight_sword_alone.png")
bpy.ops.render.render(write_still=True)
for o in col.objects:
    o.hide_render = False
ground.hide_render = False
bg.inputs[0].default_value = (*srgb("B8C4D4"), 1)
sun.rotation_euler = sun_rot
shoot("knight_ingame", 40, 35, 60, (420, 420), ortho=420 / 18, tgt=Vector((0, 0, 2.4)))

# --- articulations du rig R15 (coordonnees Blender), lues par export_character.py ---
RIG = {
    "Root": {"Center": [0, 0, 2.3], "Size": [2, 1, 2]},  # HumanoidRootPart (taille en X, Y, Z Blender)
    "Joints": [
        ["Root", "HumanoidRootPart", "LowerTorso", [0, 0, 2.3]],
        ["Waist", "LowerTorso", "UpperTorso", [0, 0, 2.6]],
        ["Neck", "UpperTorso", "Head", [0, 0, 3.8]],
        ["RightShoulder", "UpperTorso", "RightUpperArm", [-0.95, 0, 3.5]],
        ["RightElbow", "RightUpperArm", "RightLowerArm", [-0.95, 0, 2.86]],
        ["RightWrist", "RightLowerArm", "RightHand", [-0.95, 0, 2.2]],
        ["LeftShoulder", "UpperTorso", "LeftUpperArm", [0.95, 0, 3.5]],
        ["LeftElbow", "LeftUpperArm", "LeftLowerArm", [0.95, 0, 2.86]],
        ["LeftWrist", "LeftLowerArm", "LeftHand", [0.95, 0, 2.2]],
        ["RightHip", "LowerTorso", "RightUpperLeg", [-0.34, 0, 2.1]],
        ["RightKnee", "RightUpperLeg", "RightLowerLeg", [-0.34, 0, 1.22]],
        ["RightAnkle", "RightLowerLeg", "RightFoot", [-0.34, 0, 0.32]],
        ["LeftHip", "LowerTorso", "LeftUpperLeg", [0.34, 0, 2.1]],
        ["LeftKnee", "LeftUpperLeg", "LeftLowerLeg", [0.34, 0, 1.22]],
        ["LeftAnkle", "LeftLowerLeg", "LeftFoot", [0.34, 0, 0.32]],
        ["SwordGrip", "RightHand", "Sword", [-0.95, -0.06, 2.06]],
        ["ShieldGrip", "LeftLowerArm", "Shield", [0.95, 0, 2.5]],
    ],
}
import json
scene["rig"] = json.dumps(RIG)

bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "Knight.blend"))
print("SAVED", OUT)
