"""TEMPORARY stand-in monster. NOT the user's creepy_monster.glb."""
import bpy, bmesh, sys, os, random
from math import sin, cos, pi
from mathutils import Vector, noise, Matrix

sys.path.append(os.path.join(os.getcwd(), "tools"))
import importlib, rig_lib
importlib.reload(rig_lib)

random.seed(7)

LANDMARKS = {
    "hips": (0, 0.04, 1.16), "spine": (0, 0.05, 1.36), "chest": (0, 0.03, 1.62),
    "neck": (0, -0.01, 1.96), "head": (0, -0.07, 2.08), "head_top": (0, -0.09, 2.34),
    "jaw": (0, -0.08, 2.09), "jaw_tip": (0, -0.24, 1.98),
    "clavicle": (0.05, 0.0, 1.88), "shoulder": (0.27, 0.02, 1.86), "elbow": (0.40, 0.07, 1.36),
    "wrist": (0.47, -0.01, 0.89), "knuckle": (0.49, -0.04, 0.77), "finger_tip": (0.50, -0.09, 0.52),
    "hip": (0.125, 0.04, 1.14), "knee": (0.155, -0.03, 0.62), "ankle": (0.165, 0.05, 0.10),
    "toe": (0.18, -0.17, 0.03),
}
L = {k: Vector(v) for k, v in LANDMARKS.items()}


def skin_tube(name, points, edges, root=0):
    me = bpy.data.meshes.new(name)
    me.from_pydata([p for p, _ in points], edges, [])
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    ob.modifiers.new("Skin", "SKIN")
    data = me.skin_vertices[0].data
    for i, (_, r) in enumerate(points):
        data[i].radius = r
        data[i].use_root = (i == root)
    return ob


pts, edges = [], []
def node(p, rx, ry=None):
    pts.append((Vector(p), (rx, ry if ry else rx)))
    return len(pts) - 1

def chain(start, items):
    prev = start
    for p, rx, ry in items:
        n = node(p, rx, ry)
        edges.append((prev, n))
        prev = n
    return prev

pelvis = node((0, 0.04, 1.14), 0.125, 0.09)
waist = chain(pelvis, [((0, 0.075, 1.27), 0.075, 0.062), ((0, 0.07, 1.40), 0.078, 0.066)])
ribs = chain(waist, [((0, 0.04, 1.53), 0.150, 0.125), ((0, 0.04, 1.68), 0.190, 0.145), ((0, 0.04, 1.81), 0.175, 0.115)])
top = chain(ribs, [((0, 0.02, 1.91), 0.08, 0.07), ((0, -0.03, 2.02), 0.058, 0.058), ((0, -0.06, 2.09), 0.06, 0.06)])
for s in (1, -1):
    m = lambda p: Vector((p[0] * s, p[1], p[2]))
    chain(ribs, [(m((0.17, 0.02, 1.87)), 0.082, 0.072), (m((0.28, 0.025, 1.84)), 0.076, 0.068),
                 (m((0.33, 0.045, 1.64)), 0.043, 0.04), (m(L["elbow"]), 0.052, 0.052),
                 (m((0.43, 0.05, 1.20)), 0.05, 0.043), (m(L["wrist"]), 0.025, 0.022)])
    wrist = len(pts) - 1
    palm = chain(wrist, [(m((0.485, -0.035, 0.80)), 0.045, 0.02)])
    for k, (fx, fy, ln) in enumerate([(0.455, -0.075, 0.30), (0.48, -0.07, 0.34), (0.51, -0.05, 0.31), (0.535, -0.02, 0.24)]):
        base = m((fx, fy + 0.01, 0.74))
        chain(palm, [(base, 0.017, 0.017), (m((fx + 0.008, fy - 0.035, 0.74 - ln * 0.5)), 0.015, 0.015),
                     (m((fx + 0.012, fy - 0.045, 0.74 - ln)), 0.006, 0.006)])
    chain(palm, [(m((0.43, -0.07, 0.77)), 0.018, 0.018), (m((0.41, -0.11, 0.66)), 0.006, 0.006)])
    chain(pelvis, [(m((0.115, 0.04, 1.10)), 0.085, 0.08), (m((0.14, 0.01, 0.88)), 0.062, 0.062),
                   (m(L["knee"]), 0.055, 0.055), (m((0.16, 0.02, 0.45)), 0.055, 0.058),
                   (m(L["ankle"]), 0.032, 0.035)])
    ankle = len(pts) - 1
    chain(ankle, [(m((0.165, 0.08, 0.045)), 0.04, 0.035)])
    ball = chain(ankle, [(m((0.175, -0.10, 0.045)), 0.055, 0.03)])
    for dx in (-0.045, 0.0, 0.045):
        chain(ball, [(m((0.18 + dx, -0.20, 0.028)), 0.02, 0.018), (m((0.18 + dx * 1.4, -0.27, 0.012)), 0.006, 0.006)])

body = skin_tube("body", pts, edges, pelvis)
bpy.ops.object.modifier_apply(modifier="Skin")
sub = body.modifiers.new("sub", "SUBSURF")
sub.levels = 2
bpy.ops.object.modifier_apply(modifier="sub")

dec = body.modifiers.new("dec", "DECIMATE")
dec.ratio = 0.5
bpy.ops.object.modifier_apply(modifier="dec")

# anatomy: ribs, sternum, vertebrae, collarbones, sinew
me = body.data
normals = [v.normal.copy() for v in me.vertices]
for v, n in zip(me.vertices, normals):
    p = v.co
    d = noise.noise(p * 14.0) * 0.008 + noise.noise(p * 40.0) * 0.003
    if 1.45 < p.z < 1.82 and abs(p.x) < 0.22:
        rib = sin((p.z + abs(p.x) * 0.45) * 72.0)
        d += max(0.0, rib) * 0.020 - 0.006
        if p.y < 0 and abs(p.x) < 0.025:
            d += 0.014
    if p.y > 0.06 and 1.18 < p.z < 1.95 and abs(p.x) < 0.045:
        d += max(0.0, sin(p.z * 85.0)) * 0.034 * (1 - abs(p.x) / 0.045)
    if p.y < 0 and 1.84 < p.z < 1.9 and abs(p.x) < 0.24:
        d += 0.012
    if abs(p.x) > 0.25 and p.z > 0.9:
        d += noise.noise(Vector((p.x * 45, p.y * 45, p.z * 6))) * 0.008
    v.co = p + n * d
me.update()


def material(name, col, rough=0.6, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1)
    b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    return m


def ico(name, sub_level):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub_level, radius=1.0)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


# ---- skull with deep eye sockets, nasal slits, open upper jaw
C = Vector((0, -0.085, 2.18))
skull = ico("skull", 4)
for v in skull.data.vertices:
    d = v.co.normalized()
    p = Vector((d.x * 0.118, d.y * 0.142, d.z * 0.165))
    if d.z < -0.15:
        p.x *= 1.0 + d.z * 0.28
    if d.z < -0.55 and d.y < 0.3:
        p.z = -0.55 * 0.165 + (d.z + 0.55) * 0.02
    front = max(0.0, -d.y)
    for sx in (-1, 1):
        e = Vector((0.40 * sx, -0.88, 0.08)).normalized()
        k = max(0.0, 1 - (d - e).length / 0.34)
        p -= d * (k ** 0.6) * 0.05
        brow = Vector((0.36 * sx, -0.82, 0.38)).normalized()
        p += d * max(0.0, 1 - (d - brow).length / 0.3) * 0.018
        cheek = Vector((0.55 * sx, -0.7, -0.4)).normalized()
        p -= d * max(0.0, 1 - (d - cheek).length / 0.4) * 0.026
        slit = Vector((0.08 * sx, -0.97, -0.2)).normalized()
        p -= d * max(0.0, 1 - (d - slit).length / 0.1) * 0.02
    p += d * (noise.noise(d * 5.0) * 0.008 + noise.noise(d * 14.0) * 0.003)
    v.co = C + p

jaw = ico("jawmesh", 3)
for v in jaw.data.vertices:
    d = v.co.normalized()
    z = d.z if d.z < 0 else d.z * 0.12
    p = Vector((d.x * 0.086 * (1 - max(0, -d.y) * 0.3), d.y * 0.105, z * 0.062))
    p += d * noise.noise(d * 7.0) * 0.006
    v.co = Vector((0, -0.14, 2.055)) + p

teeth_mat = material("Teeth", (0.45, 0.38, 0.24), 0.35)
mouth_mat = material("Mouth", (0.055, 0.004, 0.004), 0.3)
eye_mat = material("Eyes", (0.8, 0.75, 0.6), 0.1, (1.0, 0.72, 0.45), 2.6)
pupil_mat = material("Pupil", (0.0, 0.0, 0.0), 0.05)
nail_mat = material("Claws", (0.025, 0.018, 0.012), 0.3)


def cone(base, tip, r, mat, group):
    d = tip - base
    bpy.ops.mesh.primitive_cone_add(vertices=5, radius1=r, depth=d.length, location=base + d * 0.5)
    o = bpy.context.object
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d)
    bpy.ops.object.transform_apply(location=True, rotation=True)
    o.data.materials.append(mat)
    o.vertex_groups.new(name=group).add(range(len(o.data.vertices)), 1.0, "REPLACE")
    return o


def ball(at, scale, mat, group, level=2):
    o = ico("b", level)
    for v in o.data.vertices:
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2])) + at
    o.data.materials.append(mat)
    o.vertex_groups.new(name=group).add(range(len(o.data.vertices)), 1.0, "REPLACE")
    return o


rigid = []
for i in range(13):
    a = (i / 12 - 0.5) * 2.5
    x, y = sin(a) * 0.072, -0.15 - cos(a) * 0.066
    ln = 0.028 + random.random() * 0.03 + (0.022 if i in (3, 9) else 0)
    rigid.append(cone(Vector((x, y, 2.098)), Vector((x * 1.03, y - 0.004, 2.098 - ln)), 0.0075, teeth_mat, "head"))
    y2 = -0.145 - cos(a) * 0.076
    rigid.append(cone(Vector((x * 0.95, y2, 2.052)), Vector((x, y2 - 0.003, 2.052 + ln * 0.8)), 0.0065, teeth_mat, "jaw"))
rigid.append(ball(Vector((0, -0.13, 2.076)), (0.07, 0.078, 0.016), mouth_mat, "head", 2))
rigid.append(ball(Vector((0, -0.145, 2.058)), (0.062, 0.075, 0.012), mouth_mat, "jaw", 2))
for sx in (-1, 1):
    rigid.append(ball(Vector((0.044 * sx, -0.184, 2.194)), (0.017, 0.014, 0.014), eye_mat, "head"))
    rigid.append(ball(Vector((0.044 * sx, -0.198, 2.194)), (0.0055, 0.004, 0.0065), pupil_mat, "head", 1))
    for fx, fy, ln in [(0.455, -0.075, 0.30), (0.48, -0.07, 0.34), (0.51, -0.05, 0.31), (0.535, -0.02, 0.24)]:
        tip = Vector(((fx + 0.012) * sx, fy - 0.045, 0.745 - ln))
        rigid.append(cone(tip, tip + Vector((0.003 * sx, -0.035, -0.07)), 0.0085, nail_mat,
                          "fingers." + ("L" if sx > 0 else "R")))
# lank hair strands
hair_mat = material("Hair", (0.008, 0.006, 0.005), 0.75)
for i in range(70):
    a = random.uniform(-0.75 * pi, 0.75 * pi)
    el = random.uniform(0.35, 1.3)
    d = Vector((sin(a) * cos(el), cos(a) * cos(el), sin(el)))
    base = C + Vector((d.x * 0.115, d.y * 0.14, d.z * 0.162))
    tip = base + Vector((d.x * 0.07, d.y * 0.09 + 0.03, -random.uniform(0.16, 0.5)))
    rigid.append(cone(base, tip, 0.0065, hair_mat, "head"))

# ---- baked pale, bruised, veined skin
def skin_material(name, obj, size):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(island_margin=0.004, angle_limit=1.15)
    bpy.ops.object.mode_set(mode="OBJECT")
    mat = material(name, (0.3, 0.27, 0.24), 0.48)
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    nt = mat.node_tree
    n, lk = nt.nodes, nt.links
    bsdf = n["Principled BSDF"]
    geo = n.new("ShaderNodeNewGeometry")
    def nz(scale, detail=5.0):
        t = n.new("ShaderNodeTexNoise")
        t.inputs["Scale"].default_value = scale
        t.inputs["Detail"].default_value = detail
        lk.new(geo.outputs["Position"], t.inputs["Vector"])
        return t.outputs["Fac"]
    def ramp(src, stops):
        r = n.new("ShaderNodeValToRGB")
        els = r.color_ramp.elements
        els[0].position, els[0].color = stops[0][0], (*stops[0][1], 1)
        els[1].position, els[1].color = stops[1][0], (*stops[1][1], 1)
        for pos, c in stops[2:]:
            e = els.new(pos)
            e.color = (*c, 1)
        lk.new(src, r.inputs["Fac"])
        return r.outputs["Color"]
    def mix(a, b, fac, mode="MIX"):
        m = n.new("ShaderNodeMix")
        m.data_type = "RGBA"
        m.blend_type = mode
        if isinstance(fac, float):
            m.inputs[0].default_value = fac
        else:
            lk.new(fac, m.inputs[0])
        lk.new(a, m.inputs[6])
        lk.new(b, m.inputs[7])
        return m.outputs[2]
    base = ramp(nz(5.0), [(0.35, (0.13, 0.11, 0.10)), (0.52, (0.33, 0.29, 0.25)), (0.7, (0.44, 0.39, 0.33))])
    bruise = ramp(nz(2.6), [(0.5, (1, 1, 1)), (0.66, (0.42, 0.24, 0.26))])
    col = mix(base, bruise, 0.9, "MULTIPLY")
    grime = ramp(nz(19.0), [(0.42, (0.45, 0.4, 0.36)), (0.6, (1, 1, 1))])
    col = mix(col, grime, 0.8, "MULTIPLY")
    vor = n.new("ShaderNodeTexVoronoi")
    vor.feature = "DISTANCE_TO_EDGE"
    vor.inputs["Scale"].default_value = 11.0
    warp = n.new("ShaderNodeTexNoise")
    warp.inputs["Scale"].default_value = 7.0
    add = n.new("ShaderNodeVectorMath")
    lk.new(geo.outputs["Position"], warp.inputs["Vector"])
    lk.new(geo.outputs["Position"], add.inputs[0])
    sc = n.new("ShaderNodeVectorMath")
    sc.operation = "SCALE"
    sc.inputs["Scale"].default_value = 0.35
    lk.new(warp.outputs["Color"], sc.inputs[0])
    lk.new(sc.outputs[0], add.inputs[1])
    lk.new(add.outputs[0], vor.inputs["Vector"])
    veins = ramp(vor.outputs["Distance"], [(0.008, (0.36, 0.34, 0.45)), (0.045, (1, 1, 1))])
    col = mix(col, veins, 0.85, "MULTIPLY")
    lk.new(col, bsdf.inputs["Base Color"])
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.8
    bump.inputs["Distance"].default_value = 0.02
    lk.new(nz(48.0, 3.0), bump.inputs["Height"])
    lk.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    sc_ = bpy.context.scene
    sc_.render.engine = "CYCLES"
    sc_.cycles.device = "CPU"
    sc_.cycles.samples = 6
    col_img = bpy.data.images.new(name + "_col", size, size)
    nor_img = bpy.data.images.new(name + "_nor", size, size)
    nor_img.colorspace_settings.name = "Non-Color"
    tc, tn = n.new("ShaderNodeTexImage"), n.new("ShaderNodeTexImage")
    tc.image, tn.image = col_img, nor_img
    n.active = tc
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, margin=6)
    n.active = tn
    bpy.ops.object.bake(type="NORMAL", margin=6)
    col_img.pack(); nor_img.pack()
    lk.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    nm = n.new("ShaderNodeNormalMap")
    lk.new(tn.outputs["Color"], nm.inputs["Color"])
    lk.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


# one atlas for body, skull and jaw
n_body = len(body.data.vertices)
skull.vertex_groups.new(name="head").add(range(len(skull.data.vertices)), 1.0, "REPLACE")
jaw.vertex_groups.new(name="jaw").add(range(len(jaw.data.vertices)), 1.0, "REPLACE")

rig = rig_lib.make_armature(LANDMARKS)
rig_lib.skin(body, rig)
# the neck stump hands over to the head
for v in body.data.vertices:
    if v.co.z > 2.07 and abs(v.co.x) < 0.12:
        for g in body.vertex_groups:
            g.remove([v.index])
        body.vertex_groups["head"].add([v.index], 1.0, "REPLACE")

bpy.ops.object.select_all(action="DESELECT")
for o in (skull, jaw, body):
    o.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.join()
skin_material("Skin", body, 1024)
for p in body.data.polygons:
    p.use_smooth = True
bpy.ops.object.select_all(action="DESELECT")
for o in rigid:
    o.select_set(True)
body.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.join()
body.name = "PlaceholderMonster"

anim = rig_lib.Animator(rig, LANDMARKS)
anim.bake_all()
print("tris", sum(len(p.vertices) - 2 for p in body.data.polygons))
