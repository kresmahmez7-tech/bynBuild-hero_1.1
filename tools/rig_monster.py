"""Rig and animate the ORIGINAL creepy_monster.glb without changing its shape.

  blender -b --python tools/rig_monster.py -- assets/user/creepy_monster.glb
        [--yaw 180] [--landmarks tools/landmarks.json] [--out file.glb] [--force]

Writes <name>_rigged.glb next to the input. The input file is never modified.
Assumes an upright two-legged creature, ideally in an A or T pose. Vertices,
UVs and materials are kept; only transforms are applied and a skeleton, skin
weights and nine clips are added. Check the result by eye: automatic joint
placement usually needs small corrections through --landmarks (a JSON object of
joint name -> [x, y, z] in Blender space, metres, front = -Y, +X = its left).
"""
import bpy, sys, os, json, argparse
from math import radians
from mathutils import Vector, Matrix

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import rig_lib

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ap = argparse.ArgumentParser()
ap.add_argument("source")
ap.add_argument("--out")
ap.add_argument("--yaw", type=float, default=0.0, help="turn the model so its face looks to -Y")
ap.add_argument("--landmarks")
ap.add_argument("--force", action="store_true", help="replace an existing skeleton")
args = ap.parse_args(argv)

source = os.path.abspath(args.source)
out = os.path.abspath(args.out or os.path.splitext(source)[0] + "_rigged.glb")
if out == source:
    raise SystemExit("Refusing to overwrite the original file.")

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=source)

armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]
if armatures and not args.force:
    clips = [a.name for a in bpy.data.actions]
    raise SystemExit("This model already has a skeleton (clips: %s). Use it as is, or pass --force." % clips)

meshes = [o for o in bpy.data.objects if o.type == "MESH"]
if not meshes:
    raise SystemExit("No mesh in file.")
# bake object transforms into the vertices (keeps the look)
for o in meshes:
    world = o.matrix_world.copy()
    for m in [m for m in o.modifiers if m.type == "ARMATURE"]:
        o.modifiers.remove(m)
    o.parent = None
    o.data = o.data.copy()
    o.data.transform(Matrix.Rotation(radians(args.yaw), 4, "Z") @ world)
    o.matrix_world = Matrix.Identity(4)
    o.vertex_groups.clear()
for o in list(bpy.data.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o)
for a in list(bpy.data.actions):
    bpy.data.actions.remove(a)

bpy.ops.object.select_all(action="DESELECT")
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
body = bpy.context.view_layer.objects.active

verts = [v.co.copy() for v in body.data.vertices]
lo = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
hi = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
# feet on the ground, centred
body.data.transform(Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z)))
verts = [v.co.copy() for v in body.data.vertices]
H = hi.z - lo.z


def band(z0, z1, pred=lambda v: True):
    return [v for v in verts if z0 * H <= v.z <= z1 * H and pred(v)]


def mean(vs, fallback):
    if not vs:
        return Vector(fallback)
    s = Vector()
    for v in vs:
        s += v
    return s / len(vs)


def centre_y(z, width=0.06):
    vs = band(z - 0.02, z + 0.02, lambda v: abs(v.x) < width * H)
    return (min(v.y for v in vs) + max(v.y for v in vs)) / 2 if vs else 0.0


# legs: vertex clusters of the left side near each height
def leg(z):
    return mean(band(z - 0.02, z + 0.02, lambda v: 0 < v.x < 0.2 * H), (0.06 * H, 0, z * H))


ankle = leg(0.05); knee = leg(0.27); hip = leg(0.48)
ankle.z, knee.z, hip.z = 0.045 * H, 0.27 * H, 0.49 * H
front = min((v.y for v in band(0.0, 0.05, lambda v: v.x > 0)), default=ankle.y - 0.08 * H)
toe = Vector((ankle.x, front * 0.8, 0.012 * H))
# arm: the hand is the outermost part in the lower-to-middle band (A or T pose)
half_w = max(v.x for v in verts)
tip_set = [v for v in verts if v.x > half_w * 0.93]
tip = mean(tip_set, (0.22 * H, 0, 0.3 * H))
shoulder = Vector((0.115 * H, centre_y(0.79), 0.79 * H))
along = tip - shoulder
elbow = shoulder + along * 0.42
wrist = shoulder + along * 0.73
knuckle = shoulder + along * 0.83
for p in (elbow, wrist, knuckle):
    near = [v for v in verts if v.x > 0.1 * H and abs((v - p).dot(along.normalized())) < 0.015 * H]
    if near:
        c = mean(near, p)
        p.x, p.y, p.z = c.x, c.y, c.z

L = {
    "hips": (0, centre_y(0.50), 0.50 * H), "spine": (0, centre_y(0.58), 0.58 * H),
    "chest": (0, centre_y(0.69), 0.69 * H), "neck": (0, centre_y(0.82), 0.82 * H),
    "head": (0, centre_y(0.87), 0.87 * H), "head_top": (0, centre_y(0.95), 0.99 * H),
    "jaw": (0, centre_y(0.88), 0.88 * H), "jaw_tip": (0, centre_y(0.88) - 0.07 * H, 0.845 * H),
    "clavicle": (0.02 * H, centre_y(0.80), 0.80 * H), "shoulder": tuple(shoulder),
    "elbow": tuple(elbow), "wrist": tuple(wrist), "knuckle": tuple(knuckle), "finger_tip": tuple(tip),
    "hip": tuple(hip), "knee": tuple(knee), "ankle": tuple(ankle), "toe": tuple(toe),
}
if args.landmarks:
    with open(args.landmarks, encoding="utf-8") as f:
        L.update(json.load(f))
with open(os.path.splitext(out)[0] + "_landmarks.json", "w", encoding="utf-8") as f:
    json.dump({k: [round(c, 3) for c in v] for k, v in L.items()}, f, indent=1)

rig = rig_lib.make_armature(L)


def keep_largest_island(obj):
    """Specks and thin loose shells make heat weighting fail; drop them from the proxy."""
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    seen, islands = set(), []
    for start in bm.verts:
        if start in seen:
            continue
        seen.add(start)
        stack, island = [start], []
        while stack:
            v = stack.pop()
            island.append(v)
            for e in v.link_edges:
                o = e.other_vert(v)
                if o not in seen:
                    seen.add(o)
                    stack.append(o)
        islands.append(island)
    biggest = max(islands, key=len)
    bmesh.ops.delete(bm, geom=[v for i in islands if i is not biggest for v in i], context="VERTS")
    bm.to_mesh(obj.data)
    bm.free()


def skin_via_proxy():
    """Heat weighting fails on meshes with loose parts. Weight a watertight voxel
    copy instead, then transfer to the untouched original."""
    proxy = body.copy()
    proxy.data = body.data.copy()
    bpy.context.collection.objects.link(proxy)
    bpy.ops.object.select_all(action="DESELECT")
    proxy.select_set(True)
    bpy.context.view_layer.objects.active = proxy
    proxy.data.remesh_voxel_size = H / 130.0
    bpy.ops.object.voxel_remesh()
    keep_largest_island(proxy)
    failed = rig_lib.skin(proxy, rig)
    if failed > 0.3 * len(proxy.data.vertices):
        print("WARNING: heat weighting failed even on the proxy; weights are distance based.")
    mod = body.modifiers.new("transfer", "DATA_TRANSFER")
    mod.object = proxy
    mod.use_vert_data = True
    mod.data_types_verts = {"VGROUP_WEIGHTS"}
    mod.vert_mapping = "POLYINTERP_NEAREST"
    for b in rig.data.bones:
        if b.use_deform:
            body.vertex_groups.new(name=b.name)
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(proxy)
    body.parent = rig
    body.modifiers.new("Armature", "ARMATURE").object = rig
    bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    bpy.ops.object.vertex_group_normalize_all(lock_active=False)


skin_via_proxy()
rig_lib.Animator(rig, L).bake_all()
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animation_mode="NLA_TRACKS")
print("Rigged model written to", out)
