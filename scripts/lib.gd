class_name Lib
extends RefCounted
## Shared layers, materials, sounds and a batched box builder.

const WORLD := 1
const PLAYER := 2
const MONSTER := 4
const DOOR := 8
const ITEM := 16

static var _mats := {}
static var _sounds := {}

static func sound(name: String) -> AudioStream:
	if not _sounds.has(name):
		var s: AudioStreamMP3 = load("res://assets/audio/%s.mp3" % name)
		if name in ["breath", "heartbeat", "ambience"]:
			s.loop = true
		_sounds[name] = s
	return _sounds[name]

static func play2d(parent: Node, name: String, db := 0.0, pitch := 1.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = sound(name)
	p.volume_db = db
	p.pitch_scale = pitch
	p.bus = &"SFX"
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

static func play3d(parent: Node, pos: Vector3, name: String, db := 0.0, unit := 6.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = sound(name)
	p.volume_db = db
	p.unit_size = unit
	p.max_distance = 70.0
	p.pitch_scale = randf_range(0.93, 1.07)
	p.bus = &"SFX"
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	return p

## tex: folder and file prefix of a Poly Haven set. metres: size of one tile.
static func pbr(folder: String, prefix: String, metres: float, tint := Color.WHITE, rough := 1.0) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [folder, tint, metres]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		var base := "res://assets/tex/%s/%s_" % [folder, prefix]
		m.albedo_texture = load(base + "diff_1k.jpg")
		m.albedo_color = tint
		m.normal_enabled = true
		m.normal_texture = load(base + "nor_gl_1k.jpg")
		m.roughness = rough
		m.roughness_texture = load(base + "arm_1k.jpg")
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.metallic_specular = 0.3
		m.uv1_scale = Vector3.ONE / metres
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_mats[key] = m
	return _mats[key]

## Low quality drops normal maps.
static func set_detail(on: bool) -> void:
	for m: StandardMaterial3D in _mats.values():
		if m.normal_texture:
			m.normal_enabled = on

static func flat(color: Color, rough := 0.8, metal := 0.0, emit := 0.0) -> StandardMaterial3D:
	var key := "f%s|%s|%s|%s" % [color, rough, metal, emit]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		m.metallic = metal
		if emit > 0.0:
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = emit
		_mats[key] = m
	return _mats[key]

static func box(parent: Node, pos: Vector3, size: Vector3, mat: Material, collide := false, layer := WORLD) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = layer
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)
	return mi

static func label3d(parent: Node, pos: Vector3, text: String, px := 0.004, color := Color(1, 0.8, 0.3)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.pixel_size = px
	l.font_size = 48
	l.outline_size = 10
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	parent.add_child(l)
	return l

## Joins the direct MeshInstance3D children that share a material, to save draw
## calls. Children that carry colliders keep their node and lose only the mesh.
static func merge(root: Node3D, layer := 1) -> void:
	var tools := {}
	for n: Node in root.get_children():
		var mi := n as MeshInstance3D
		if mi == null or not mi.mesh is BoxMesh or mi.material_override == null:
			continue
		var mat := mi.material_override
		if not tools.has(mat):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[mat] = st
		(tools[mat] as SurfaceTool).append_from(mi.mesh, 0, mi.transform)
		if mi.get_child_count() == 0:
			mi.queue_free()
		else:
			mi.mesh = null
	for mat: Material in tools:
		var out := MeshInstance3D.new()
		out.mesh = (tools[mat] as SurfaceTool).commit()
		out.material_override = mat
		out.layers = layer
		root.add_child(out)

static func local_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		var xf := mi.transform
		var p := mi.get_parent()
		while p != root and p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var box_ := xf * mi.get_aabb()
		out = box_ if first else out.merge(box_)
		first = false
	return out


## Merges many boxes into one mesh per material and per inside/outside, with
## world-space UVs, and makes one static box collider for each.
class Batcher:
	var tools := {}
	var body := StaticBody3D.new()
	var inside := Rect2()

	func _init(inner: Rect2) -> void:
		inside = inner
		body.collision_layer = 1
		body.collision_mask = 0

	func add(a: Vector3, b: Vector3, mat: Material, collide := true) -> void:
		var lo := a.min(b)
		var hi := a.max(b)
		var c := (lo + hi) * 0.5
		var h := (hi - lo) * 0.5
		var faces := [
			[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
			[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
			[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
			[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
			[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
			[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)]]
		for f: Array in faces:
			var n: Vector3 = f[0]
			var r: Vector3 = f[1] * (f[1] as Vector3).abs().dot(h)
			var u: Vector3 = f[2] * (f[2] as Vector3).abs().dot(h)
			var o := c + n * n.abs().dot(h)
			var probe := o + n * 0.06
			var is_in := inside.has_point(Vector2(probe.x, probe.z)) and probe.y < 3.3 and probe.y > -0.05
			var key := [mat, is_in]
			if not tools.has(key):
				var nt := SurfaceTool.new()
				nt.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[key] = nt
			var st: SurfaceTool = tools[key]
			var quad := [o - r - u, o - r + u, o + r + u, o + r - u]
			for i: int in [0, 1, 2, 0, 2, 3]:
				var p: Vector3 = quad[i]
				st.set_normal(n)
				st.set_uv(Vector2(p.dot(f[1]), -p.dot(f[2])))
				st.add_vertex(p)
		if collide:
			var cs := CollisionShape3D.new()
			var s := BoxShape3D.new()
			s.size = hi - lo
			cs.shape = s
			cs.position = c
			body.add_child(cs)

	func commit(parent: Node) -> void:
		for key: Array in tools:
			var st: SurfaceTool = tools[key]
			st.generate_tangents()
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			mi.material_override = key[0]
			mi.layers = 2 if key[1] else 1
			parent.add_child(mi)
		tools.clear()
		parent.add_child(body)
