"""Shared skeleton + procedural animation library (Blender 4.5).

Used by tools/build_placeholder_monster.py (temporary monster) and
tools/rig_monster.py (rigs the original creepy_monster.glb without altering it).

Space: Blender, Z up, character faces -Y, +X is the character's left.
"""
import bpy
from math import sin, cos, pi, radians, sqrt
from mathutils import Vector, Quaternion, Matrix

FPS = 30
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


def mirror(p):
    return (-p[0], p[1], p[2])


def bone_table(L):
    """L: landmark dict. Returns {name: (head, tail, parent)} in parent-first order."""
    t = {}
    t["root"] = ((0, 0, 0), (0, 0, 0.25), None)
    t["hips"] = (L["hips"], L["spine"], "root")
    t["spine"] = (L["spine"], L["chest"], "hips")
    t["chest"] = (L["chest"], L["neck"], "spine")
    t["neck"] = (L["neck"], L["head"], "chest")
    t["head"] = (L["head"], L["head_top"], "neck")
    t["jaw"] = (L["jaw"], L["jaw_tip"], "head")
    for s, f in (("L", lambda p: p), ("R", mirror)):
        t["shoulder." + s] = (f(L["clavicle"]), f(L["shoulder"]), "chest")
        t["upper_arm." + s] = (f(L["shoulder"]), f(L["elbow"]), "shoulder." + s)
        t["forearm." + s] = (f(L["elbow"]), f(L["wrist"]), "upper_arm." + s)
        t["hand." + s] = (f(L["wrist"]), f(L["knuckle"]), "forearm." + s)
        t["fingers." + s] = (f(L["knuckle"]), f(L["finger_tip"]), "hand." + s)
        t["thigh." + s] = (f(L["hip"]), f(L["knee"]), "hips")
        t["shin." + s] = (f(L["knee"]), f(L["ankle"]), "thigh." + s)
        t["foot." + s] = (f(L["ankle"]), f(L["toe"]), "shin." + s)
    return t


def make_armature(L, name="MonsterRig"):
    table = bone_table(L)
    data = bpy.data.armatures.new(name)
    rig = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(rig)
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for n, (h, tl, p) in table.items():
        b = data.edit_bones.new(n)
        b.head, b.tail = h, tl
        if (b.tail - b.head).length < 0.01:
            b.tail = b.head + Vector((0, 0, 0.05))
        if p:
            b.parent = data.edit_bones[p]
    bpy.ops.object.mode_set(mode="OBJECT")
    data.bones["root"].use_deform = False
    return rig


def _seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (p - (a + ab * t)).length


def skin(mesh_obj, rig):
    """Bone-heat weights; any vertex heat fails on gets distance-based weights."""
    bpy.ops.object.select_all(action="DESELECT")
    mesh_obj.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    try:
        bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    except RuntimeError as err:
        print("Heat weighting failed:", err)
    if mesh_obj.parent != rig:
        mesh_obj.parent = rig
    if not any(m.type == "ARMATURE" for m in mesh_obj.modifiers):
        mesh_obj.modifiers.new("Armature", "ARMATURE").object = rig
    segs = [(b.name, rig.matrix_world @ b.head_local, rig.matrix_world @ b.tail_local)
            for b in rig.data.bones if b.use_deform]
    groups = {n: (mesh_obj.vertex_groups.get(n) or mesh_obj.vertex_groups.new(name=n)) for n, _, _ in segs}
    fixed = 0
    for v in mesh_obj.data.vertices:
        if sum(g.weight for g in v.groups) > 0.01:
            continue
        p = mesh_obj.matrix_world @ v.co
        best = sorted((max(_seg_dist(p, a, b), 1e-3), n) for n, a, b in segs)[:3]
        w = [(n, 1.0 / d ** 5) for d, n in best]
        total = sum(x for _, x in w)
        for n, x in w:
            groups[n].add([v.index], x / total, "REPLACE")
        fixed += 1
    bpy.context.view_layer.objects.active = mesh_obj
    bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    bpy.ops.object.vertex_group_normalize_all(lock_active=False)
    print("vertices given distance weights:", fixed, "of", len(mesh_obj.data.vertices))
    return fixed


def q(axis, deg):
    return Quaternion(axis, radians(deg))


def smooth(u):
    u = max(0.0, min(1.0, u))
    return u * u * (3 - 2 * u)


def keyed(t, keys):
    """Piecewise smooth interpolation of [(time, value), ...]."""
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t <= t1:
            return v0 + (v1 - v0) * smooth((t - t0) / (t1 - t0))
    return keys[-1][1]


class Animator:
    def __init__(self, rig, L):
        self.rig = rig
        self.L = {k: Vector(v) for k, v in L.items()}
        self.rest = {b.name: b.matrix_local.to_quaternion() for b in rig.data.bones}
        self.order = [b.name for b in rig.data.bones]  # parent-first
        self.parent = {b.name: (b.parent.name if b.parent else None) for b in rig.data.bones}
        self.leg = (self.L["knee"] - self.L["hip"]).length + (self.L["ankle"] - self.L["knee"]).length
        for pb in rig.pose.bones:
            pb.rotation_mode = "QUATERNION"
        rig.animation_data_create()

    # ---- pose building -----------------------------------------------------
    def leg_ik(self, side, hips_pos, d_hips, ankle_target, foot_pitch):
        sx = 1 if side == "L" else -1
        def m(v):
            return Vector((v.x * sx, v.y, v.z))
        hip_r, knee_r, ankle_r = m(self.L["hip"]), m(self.L["knee"]), m(self.L["ankle"])
        hip = hips_pos + d_hips @ (hip_r - self.L["hips"])
        a, b = (knee_r - hip_r).length, (ankle_r - knee_r).length
        d = ankle_target - hip
        dist = max(min(d.length, (a + b) * 0.999), abs(a - b) + 0.01)
        dn = d.normalized()
        cos_a = max(-1.0, min(1.0, (a * a + dist * dist - b * b) / (2 * a * dist)))
        pole = Vector((0.08 * sx, -1, 0))
        perp = (pole - dn * pole.dot(dn)).normalized()
        knee = hip + dn * (a * cos_a) + perp * (a * sqrt(max(0.0, 1 - cos_a * cos_a)))
        ankle = hip + dn * dist
        d_thigh = (knee_r - hip_r).rotation_difference(knee - hip)
        d_shin = (ankle_r - knee_r).rotation_difference(ankle - knee)
        return d_thigh, d_shin, q(X, foot_pitch)

    def solve(self, p):
        """p: {'rot': {bone: quat (world axes, relative to parent)},
               'hips': Vector offset, 'feet': {side: (offset, pitch, lift)}}"""
        rot = p.get("rot", {})
        world = {}
        for n in self.order:
            parent = self.parent[n]
            base = world[parent] if parent else Quaternion()
            world[n] = base @ rot.get(n, Quaternion())
        offset = p.get("hips", Vector())
        hips_pos = self.L["hips"] + offset
        for side, sx in (("L", 1), ("R", -1)):
            off, pitch = p.get("feet", {}).get(side, (Vector(), 0.0))
            ankle = self.L["ankle"].copy()
            ankle.x *= sx
            ankle += off
            t, s, f = self.leg_ik(side, hips_pos, world["hips"], ankle, pitch)
            world["thigh." + side], world["shin." + side], world["foot." + side] = t, s, f
        return world, offset

    def bake(self, name, seconds, fn, loop=False):
        action = bpy.data.actions.new(name + ("-loop" if loop else ""))
        action.use_fake_user = True
        self.rig.animation_data.action = action
        frames = max(2, int(round(seconds * FPS)))
        last = {}
        for i in range(frames + 1):
            u = i / frames
            world, offset = self.solve(fn(u % 1.0 if loop else u, u * seconds))
            for n in self.order:
                pb = self.rig.pose.bones[n]
                parent = self.parent[n]
                dp = world[parent] if parent else Quaternion()
                R = self.rest[n]
                quat = R.inverted() @ dp.inverted() @ world[n] @ R
                if n in last:
                    quat.make_compatible(last[n])
                last[n] = quat.copy()
                pb.rotation_quaternion = quat
                pb.keyframe_insert("rotation_quaternion", frame=i + 1)
                if n == "hips":
                    pb.location = R.inverted() @ (dp.inverted() @ offset)
                    pb.keyframe_insert("location", frame=i + 1)
        self.rig.animation_data.action = None
        track = self.rig.animation_data.nla_tracks.new()
        track.name = action.name
        track.strips.new(action.name, 1, action)
        track.mute = True
        return action

    # ---- clips -------------------------------------------------------------
    def base_pose(self, hunch=1.0):
        """Predatory stoop shared by all clips."""
        r = {
            "hips": q(X, 6 * hunch), "spine": q(X, 16 * hunch), "chest": q(X, 14 * hunch),
            "neck": q(X, 4 * hunch), "head": q(X, -34 * hunch), "jaw": q(X, 6),
        }
        for s, sx in (("L", 1), ("R", -1)):
            r["shoulder." + s] = q(Y, -4 * sx)
            r["upper_arm." + s] = q(X, -30 * hunch) @ q(Y, -4 * sx)
            r["forearm." + s] = q(X, -20)
            r["hand." + s] = q(X, -8)
            r["fingers." + s] = q(X, -18)
        return r

    def add(self, r, bone, quat):
        r[bone] = quat @ r.get(bone, Quaternion())

    def gait(self, t, stride, duty, lift, run):
        feet = {}
        h = self.L["ankle"].z
        for side, shift in (("L", 0.0), ("R", 0.5)):
            u = (t + shift) % 1.0
            if u < duty:
                k = u / duty
                y = -stride / 2 + stride * k
                z = 0.0
                pitch = keyed(k, [(0, -14), (0.2, 0), (0.75, 0), (1.0, 24)])
                z += max(0.0, k - 0.75) * 4 * h * 0.8
            else:
                k = (u - duty) / (1 - duty)
                y = stride / 2 - stride * smooth(k)
                z = sin(pi * k) ** 1.0 * lift + (1 - k) ** 3 * h * 0.8
                pitch = keyed(k, [(0, 24), (0.45, 40 if run else 18), (1.0, -14)])
            feet[side] = (Vector((0, y, z)), pitch)
        return feet

    def clip_idle(self, t, sec, heavy=False):
        b = sin(t * 2 * pi * (2 if heavy else 1))
        r = self.base_pose(1.15 if heavy else 1.0)
        amp = 2.4 if heavy else 1.0
        self.add(r, "spine", q(X, 1.6 * b * amp))
        self.add(r, "chest", q(X, -3.6 * b * amp))
        self.add(r, "head", q(X, 2.0 * b * amp) @ q(Y, 4 * sin(t * 2 * pi)) @ q(Z, 5 * sin(t * 2 * pi + 1)))
        if heavy:
            self.add(r, "jaw", q(X, 10 + 9 * b))
        for s, sx in (("L", 1), ("R", -1)):
            self.add(r, "shoulder." + s, q(Y, -2.5 * b * amp * sx))
            self.add(r, "upper_arm." + s, q(X, 2.0 * sin(t * 2 * pi - 0.6 * sx)))
            self.add(r, "fingers." + s, q(X, -10 * max(0, sin(t * 4 * pi + sx))))
        twitch = max(0.0, 1 - abs(t - 0.63) * 22)
        self.add(r, "head", q(Y, 16 * twitch))
        return {"rot": r, "hips": Vector((0.012 * sin(t * 2 * pi), 0, -0.05 * self.leg - 0.008 * b * amp)),
                "feet": {"L": (Vector((0.03, -0.06, 0)), 0), "R": (Vector((-0.03, 0.08, 0)), 0)}}

    def clip_walk(self, t, sec):
        w = 2 * pi * t
        r = self.base_pose(1.1)
        self.add(r, "hips", q(Z, 6 * cos(w)) @ q(Y, 3.5 * sin(w)))
        self.add(r, "spine", q(Z, -4 * cos(w)) @ q(X, 2 * cos(2 * w)))
        self.add(r, "chest", q(Z, -7 * cos(w)) @ q(Y, -3 * sin(w)))
        self.add(r, "head", q(Z, 5 * cos(w)) @ q(Y, 4 * sin(w + 0.7)) @ q(X, -2 * cos(2 * w)))
        for s, sx, ph in (("L", 1, 0.0), ("R", -1, pi)):
            swing = cos(w + ph)
            self.add(r, "upper_arm." + s, q(X, 17 * swing))
            self.add(r, "forearm." + s, q(X, -10 * max(0, -cos(w + ph - 0.7))))
            self.add(r, "hand." + s, q(X, 9 * cos(w + ph - 1.0)))
        bob = -0.075 * self.leg + 0.035 * self.leg * cos(2 * w - 0.6 * pi)
        return {"rot": r, "hips": Vector((0.035 * sin(w), 0, bob)),
                "feet": self.gait(t, self.stride_walk, 0.62, 0.13 * self.leg, False)}

    def clip_run(self, t, sec):
        w = 2 * pi * t
        r = self.base_pose(1.0)
        self.add(r, "hips", q(X, 12) @ q(Z, 9 * cos(w)))
        self.add(r, "spine", q(X, 8 + 5 * cos(2 * w)) @ q(Z, -6 * cos(w)))
        self.add(r, "chest", q(Z, -10 * cos(w)))
        self.add(r, "head", q(X, -18) @ q(Z, 6 * cos(w)) @ q(Y, 5 * sin(2 * w)))
        self.add(r, "jaw", q(X, 20 + 6 * sin(2 * w)))
        for s, sx, ph in (("L", 1, 0.0), ("R", -1, pi)):
            swing = cos(w + ph)
            self.add(r, "upper_arm." + s, q(X, -12 + 48 * swing) @ q(Y, -10 * sx))
            self.add(r, "forearm." + s, q(X, -38 - 18 * cos(w + ph - 1.2)))
            self.add(r, "fingers." + s, q(X, -14))
        bob = -0.10 * self.leg + 0.06 * self.leg * cos(2 * w + 0.35 * 2 * pi)
        return {"rot": r, "hips": Vector((0.03 * sin(w), -0.05, bob)),
                "feet": self.gait(t, self.stride_run, 0.40, 0.30 * self.leg, True)}

    def clip_attack(self, t, sec):
        r = self.base_pose()
        K = keyed
        self.add(r, "spine", q(X, K(t, [(0, 0), (0.34, -24), (0.50, 28), (0.66, 30), (1, 0)])))
        self.add(r, "chest", q(X, K(t, [(0, 0), (0.34, -14), (0.50, 16), (0.66, 14), (1, 0)])))
        self.add(r, "head", q(X, K(t, [(0, 0), (0.34, 14), (0.50, -30), (0.66, -24), (1, 0)])))
        self.add(r, "jaw", q(X, K(t, [(0, 0), (0.3, 34), (0.46, 40), (0.6, 5), (1, 0)])))
        for s, sx in (("L", 1), ("R", -1)):
            d = 0.035 if s == "R" else 0.0
            self.add(r, "upper_arm." + s,
                     q(Y, K(t, [(0, 0), (0.34, -38 * sx), (0.50 + d, 14 * sx), (0.7, 10 * sx), (1, 0)])) @
                     q(X, K(t, [(0, 0), (0.34 + d, -135), (0.50 + d, -48), (0.66, -26), (1, 0)])))
            self.add(r, "forearm." + s, q(X, K(t, [(0, 0), (0.34, -55), (0.50, -8), (0.68, -22), (1, 0)])))
            self.add(r, "fingers." + s, q(X, K(t, [(0, 0), (0.3, 30), (0.52, -45), (1, 0)])))
        lunge = K(t, [(0, 0), (0.34, 0.10), (0.50, -0.34), (0.68, -0.32), (1, 0)])
        step = K(t, [(0, 0), (0.3, 0), (0.5, -0.45), (0.75, -0.45), (1, 0)])
        lift = max(0.0, sin(pi * max(0, min(1, (t - 0.3) / 0.2)))) * 0.18 + max(0.0, sin(pi * max(0, min(1, (t - 0.76) / 0.22)))) * 0.1
        return {"rot": r, "hips": Vector((0, lunge * self.leg, K(t, [(0, -0.05), (0.34, -0.04), (0.5, -0.18), (0.7, -0.15), (1, -0.05)]) * self.leg)),
                "feet": {"L": (Vector((0.04, step * self.leg, lift * self.leg)), 0),
                         "R": (Vector((-0.04, 0.12 * self.leg, 0)), K(t, [(0.3, 0), (0.5, 22), (0.8, 0)]))}}

    def clip_scream(self, t, sec):
        r = self.base_pose()
        K = keyed
        e = K(t, [(0, 0), (0.1, -0.35), (0.28, 1.0), (0.82, 1.0), (1, 0)])
        shake = sin(sec * 41) * max(0.0, e) * (1 if t < 0.84 else 0)
        self.add(r, "spine", q(X, -22 * e) @ q(Z, 2.0 * shake))
        self.add(r, "chest", q(X, -20 * e + 1.6 * shake))
        self.add(r, "neck", q(X, -12 * e))
        self.add(r, "head", q(X, -8 * e) @ q(Z, 8 * shake) @ q(Y, 5 * sin(sec * 23) * max(0, e)))
        self.add(r, "jaw", q(X, K(t, [(0, 0), (0.12, 4), (0.28, 52), (0.82, 50), (1, 0)]) + 3 * shake))
        for s, sx in (("L", 1), ("R", -1)):
            self.add(r, "upper_arm." + s, q(Y, -52 * e * sx) @ q(X, 30 * e + 2 * shake))
            self.add(r, "forearm." + s, q(X, -46 * e))
            self.add(r, "hand." + s, q(Y, -20 * e * sx))
            self.add(r, "fingers." + s, q(X, 26 * e + 8 * shake))
        return {"rot": r, "hips": Vector((0, 0.02 * e, (-0.05 - 0.07 * abs(e)) * self.leg)),
                "feet": {"L": (Vector((0.14, -0.08, 0)), 0), "R": (Vector((-0.14, 0.10, 0)), 0)}}

    def clip_turn(self, t, sec, side):
        r = self.base_pose()
        K = keyed
        yaw = K(t, [(0, 0), (0.35, 1.0), (0.7, 0.6), (1, 0)]) * side
        self.add(r, "head", q(Z, 46 * K(t, [(0, 0), (0.22, 1), (0.7, 0.5), (1, 0)]) * side) @ q(Y, 8 * yaw))
        self.add(r, "neck", q(Z, 12 * yaw))
        self.add(r, "chest", q(Z, 18 * yaw))
        self.add(r, "spine", q(Z, 10 * yaw))
        for s, sx in (("L", 1), ("R", -1)):
            self.add(r, "upper_arm." + s, q(Y, -10 * abs(yaw) * sx) @ q(X, 12 * yaw * sx))
        up_a = max(0.0, sin(pi * max(0, min(1, t / 0.55))))
        up_b = max(0.0, sin(pi * max(0, min(1, (t - 0.42) / 0.55))))
        first, second = ("L", "R") if side > 0 else ("R", "L")
        feet = {first: (Vector((0, 0.0, up_a * 0.14 * self.leg)), up_a * 14),
                second: (Vector((0, 0.0, up_b * 0.12 * self.leg)), up_b * 14)}
        return {"rot": r, "hips": Vector((0.04 * yaw, 0, -0.07 * self.leg)), "feet": feet}

    def clip_search(self, t, sec):
        r = self.base_pose(1.25)
        K = keyed
        look = K(t, [(0, 0), (0.18, 1), (0.34, 0.9), (0.55, -1), (0.72, -0.85), (1, 0)])
        sniff = sin(sec * 17) * max(0.0, 1 - abs(t - 0.84) * 9)
        self.add(r, "spine", q(Z, 9 * look) @ q(X, K(t, [(0, 0), (0.6, 4), (0.84, 14), (1, 0)])))
        self.add(r, "chest", q(Z, 16 * look))
        self.add(r, "neck", q(Z, 18 * look) @ q(X, -6 * abs(look)))
        self.add(r, "head", q(Z, 34 * look) @ q(Y, 16 * look) @ q(X, 6 * sniff))
        self.add(r, "jaw", q(X, 8 + 6 * sin(sec * 3.1)))
        reach = K(t, [(0, 0), (0.2, 0), (0.38, 1), (0.55, 0), (1, 0)])
        self.add(r, "upper_arm.L", q(X, -55 * reach) @ q(Y, -8 * reach))
        self.add(r, "forearm.L", q(X, -30 * reach))
        self.add(r, "fingers.L", q(X, 20 * reach * sin(sec * 9)))
        return {"rot": r, "hips": Vector((0.06 * look, 0, -0.12 * self.leg)),
                "feet": {"L": (Vector((0.08, -0.14, 0)), 0), "R": (Vector((-0.08, 0.12, 0)), 0)}}

    def bake_all(self):
        bpy.context.scene.render.fps = FPS
        self.stride_walk = 0.78 * self.leg
        self.stride_run = 1.18 * self.leg
        walk_t, run_t = 1.2, 0.66
        self.bake("idle", 3.2, self.clip_idle, True)
        self.bake("breathe", 2.6, lambda t, s: self.clip_idle(t, s, True), True)
        self.bake("walk", walk_t, self.clip_walk, True)
        self.bake("run", run_t, self.clip_run, True)
        self.bake("attack", 1.25, self.clip_attack)
        self.bake("scream", 2.3, self.clip_scream)
        self.bake("turn_left", 0.9, lambda t, s: self.clip_turn(t, s, 1))
        self.bake("turn_right", 0.9, lambda t, s: self.clip_turn(t, s, -1))
        self.bake("search", 4.4, self.clip_search, True)
        # ground speed (m/s) at which each gait does not slide
        speeds = {"walk": self.stride_walk / (0.62 * walk_t), "run": self.stride_run / (0.40 * run_t)}
        for pb in self.rig.pose.bones:
            pb.rotation_quaternion = Quaternion()
            pb.location = Vector()
        print("gait speeds m/s:", speeds, "height ref leg:", self.leg)
        return speeds
