class_name House
extends Node3D
## The abandoned house. Uses assets/user/haunted_mansion.glb when present,
## otherwise builds a TEMPORARY procedural one-storey house with seven rooms.

const RECT := Rect2(-11, -16, 22, 16)
const H := 3.2
const USER_MODEL := "res://assets/user/haunted_mansion.glb"

var imported := false
## Where items may lie, by room.
var spots := {}
var locked_door: Door
var lamps: Array[OmniLight3D] = []
var _batch: Lib.Batcher

func _ready() -> void:
	if ResourceLoader.exists(USER_MODEL):
		_use_imported()
		return
	_batch = Lib.Batcher.new(RECT)
	_shell()
	_rooms()
	_batch.commit(self)
	_furnish()
	_roof()
	Lib.merge(self, 2)

# --- imported mansion --------------------------------------------------------
func _use_imported() -> void:
	imported = true
	var model: Node3D = (load(USER_MODEL) as PackedScene).instantiate()
	add_child(model)
	var box := Lib.local_aabb(model)
	var scale_ := minf(RECT.size.x / box.size.x, RECT.size.y / box.size.z)
	if scale_ > 0.8 and scale_ < 1.25:
		scale_ = 1.0
	model.scale = Vector3.ONE * scale_
	var c := box.get_center() * scale_
	model.position = Vector3(RECT.get_center().x - c.x, -box.position.y * scale_, RECT.get_center().y - c.z)
	for n: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if not mi.name.to_lower().contains("door"):
			mi.create_trimesh_collision()
	for n: Node in model.find_children("*", "StaticBody3D", true, false):
		(n as StaticBody3D).collision_layer = Lib.WORLD
	# Unknown layout: spread items over the footprint; game.gd moves them to walkable cells.
	for i in 6:
		spots["r%d" % i] = Vector3(randf_range(-9, 9), 0.9, randf_range(-14, -2))

# --- procedural shell ----------------------------------------------------------
func _wall(a: Vector2, b: Vector2, thick: float, mat: Material, openings: Array, offset := 0.0) -> void:
	var dir := (b - a).normalized()
	var side := Vector2(-dir.y, dir.x)
	var length := a.distance_to(b)
	var cuts := openings.duplicate()
	cuts.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	var piece := func(from: float, to: float, y0: float, y1: float) -> void:
		if to - from < 0.01 or y1 - y0 < 0.01:
			return
		var p := a + dir * from + side * (offset - thick * 0.5)
		var q := a + dir * to + side * (offset + thick * 0.5)
		_batch.add(Vector3(p.x, y0, p.y), Vector3(q.x, y1, q.y), mat)
	var at := 0.0
	for o: Array in cuts:
		var from: float = o[0] - o[1] * 0.5
		var to: float = o[0] + o[1] * 0.5
		piece.call(at, from, 0.0, H)
		piece.call(from, to, 0.0, o[2])
		piece.call(from, to, o[3], H)
		at = to
	piece.call(at, length, 0.0, H)

func _shell() -> void:
	var out := Lib.pbr("planks", "weathered_planks", 2.0, Color(0.62, 0.6, 0.58))
	var inner := Lib.pbr("plaster", "white_rough_plaster", 1.6, Color(0.42, 0.39, 0.33))
	var floor_ := Lib.pbr("floor", "weathered_brown_planks", 1.8, Color(0.6, 0.52, 0.46), 0.8)
	var trim := Lib.pbr("floor", "weathered_brown_planks", 1.2, Color(0.28, 0.22, 0.18))
	_batch.add(Vector3(-11.1, -0.3, -16.1), Vector3(11.1, 0.015, 0.1), floor_)
	_batch.add(Vector3(-11.3, H, -16.3), Vector3(11.3, H + 0.12, 0.3), trim)
	var win := func(at: float) -> Array: return [at, 1.6, 1.0, 2.25]
	var door := func(at: float) -> Array: return [at, 1.45, 0.0, 2.4]
	var sides := [
		[Vector2(-11, 0), Vector2(11, 0), [win.call(5.0), door.call(11.0), win.call(17.0)]],
		[Vector2(11, -16), Vector2(-11, -16), [win.call(5.0), door.call(11.0), win.call(17.0)]],
		[Vector2(-11, -16), Vector2(-11, 0), [win.call(3.0), win.call(13.0)]],
		[Vector2(11, 0), Vector2(11, -16), [win.call(3.0), win.call(8.5)]]]
	for s: Array in sides:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var dir := (b - a).normalized()
		# inward normal is (dir.y, -dir.x) for this winding, i.e. negative offset
		_wall(a, b, 0.12, out, s[2], 0.06)
		_wall(a, b, 0.12, inner, s[2], -0.06)
		for o: Array in s[2]:
			if o[2] > 0.5:
				# broken boards across each window
				for k in 3:
					var y: float = 1.2 + k * 0.4 + randf_range(-0.07, 0.07)
					var mid: Vector2 = a + dir * o[0]
					var mi := Lib.box(self, Vector3(mid.x, y, mid.y), Vector3(1.9, 0.13, 0.04), trim)
					mi.rotation = Vector3(0, -dir.angle(), randf_range(-0.14, 0.14))
				var m: Vector2 = a + dir * o[0]
				var half := dir * 0.8
				var blocker := StaticBody3D.new()
				var cs := CollisionShape3D.new()
				var sh := BoxShape3D.new()
				sh.size = Vector3(absf(half.x) * 2.0 + 0.2, 1.3, absf(half.y) * 2.0 + 0.2)
				cs.shape = sh
				blocker.position = Vector3(m.x, 1.6, m.y)
				blocker.add_child(cs)
				add_child(blocker)
	# porch and door frames
	for x: float in [-2.6, 2.6]:
		_batch.add(Vector3(x - 0.1, 0, 1.7), Vector3(x + 0.1, 2.7, 1.9), trim)
	_batch.add(Vector3(-3.0, 2.7, 0.1), Vector3(3.0, 2.85, 2.2), trim)

func _rooms() -> void:
	var inner := Lib.pbr("plaster", "white_rough_plaster", 1.6, Color(0.42, 0.39, 0.33))
	var trim := Lib.pbr("floor", "weathered_brown_planks", 1.2, Color(0.28, 0.22, 0.18))
	var door := func(at: float) -> Array: return [at, 1.45, 0.0, 2.4]
	# corridor walls; distances run from z=-16 towards z=0
	_wall(Vector2(-1.5, -16), Vector2(-1.5, 0), 0.2, inner, [door.call(3.0), door.call(8.0), door.call(13.2)])
	_wall(Vector2(1.5, -16), Vector2(1.5, 0), 0.2, inner, [door.call(2.6), door.call(7.6), door.call(13.0)])
	_wall(Vector2(-11, -5.5), Vector2(-1.5, -5.5), 0.2, inner, [door.call(4.0)])
	_wall(Vector2(-11, -10.5), Vector2(-1.5, -10.5), 0.2, inner, [])
	_wall(Vector2(1.5, -6), Vector2(11, -6), 0.2, inner, [])
	_wall(Vector2(1.5, -11), Vector2(11, -11), 0.2, inner, [door.call(5.5)])
	# wainscot and beams
	for z: float in [-14.0, -11.0, -8.0, -5.0, -2.0]:
		_batch.add(Vector3(-11, H - 0.16, z - 0.09), Vector3(11, H, z + 0.09), trim, false)
	_door(Vector3(-0.725, 0, 0), 0.0, 1.45)
	_door(Vector3(-0.725, 0, -16), 0.0, 1.45)
	for z: float in [-13.0, -8.0, -2.8]:
		var d := _door(Vector3(-1.5, 0, z - 0.725), -PI / 2.0, 1.45)
		if z < -12.0:
			locked_door = d
			d.locked = true
	for z: float in [-13.4, -8.4, -3.0]:
		_door(Vector3(1.5, 0, z - 0.725), -PI / 2.0, 1.45, -1.75)
	_door(Vector3(-7.725, 0, -5.5), 0.0, 1.45)
	_door(Vector3(6.275, 0, -11), 0.0, 1.45)

func _door(at: Vector3, yaw: float, width: float, swing := 1.75) -> Door:
	var d := Door.make(width, 2.38, swing)
	d.position = at
	d.rotation.y = yaw
	add_child(d)
	return d

func _prop(path: String, at: Vector3, yaw: float, solid := true) -> Node3D:
	var n: Node3D = (load(path) as PackedScene).instantiate()
	var box := Lib.local_aabb(n)
	n.position = at - Vector3(0, box.position.y, 0)
	n.rotation.y = yaw
	add_child(n)
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).layers = 2
	if solid:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var s := BoxShape3D.new()
		s.size = box.size
		cs.shape = s
		cs.position = box.get_center()
		body.add_child(cs)
		n.add_child(body)
	return n

func _furnish() -> void:
	const TABLE := "res://assets/props/table/WoodenTable_01_1k.gltf"
	const CHAIR := "res://assets/props/chair/painted_wooden_chair_01_1k.gltf"
	const DRAWER := "res://assets/props/drawer/vintage_wooden_drawer_01_1k.gltf"
	const BED := "res://assets/props/bed/vintage_day_bed_1k.gltf"
	const BARREL := "res://assets/props/barrel/wine_barrel_01_1k.gltf"
	const LANTERN := "res://assets/props/lantern/wooden_lantern_01_1k.gltf"
	# living room
	_prop(DRAWER, Vector3(-10.4, 0, -4.4), PI / 2.0)
	_prop(TABLE, Vector3(-6.0, 0, -2.6), 0.2)
	var c := _prop(CHAIR, Vector3(-4.0, 0, -3.6), 2.0)
	c.rotation.z = 0.0
	_prop(CHAIR, Vector3(-7.8, 0, -1.6), -1.2)
	# dining
	_prop(TABLE, Vector3(-6.4, 0, -8.0), PI / 2.0)
	_prop(CHAIR, Vector3(-7.4, 0, -8.4), PI / 2.0)
	_prop(CHAIR, Vector3(-5.4, 0, -7.6), -1.9)
	_prop(DRAWER, Vector3(-10.4, 0, -8.0), PI / 2.0)
	# locked bedroom
	_prop(BED, Vector3(-8.8, 0, -15.2), 0.0)
	_prop(DRAWER, Vector3(-3.4, 0, -15.4), 0.0)
	_prop(CHAIR, Vector3(-9.8, 0, -11.6), 0.7)
	# kitchen
	_prop(BARREL, Vector3(10.2, 0, -5.2), 0.0)
	_prop(BARREL, Vector3(9.3, 0, -5.3), 1.0)
	_prop(TABLE, Vector3(6.0, 0, -2.4), 0.0)
	_prop(DRAWER, Vector3(10.4, 0, -1.6), -PI / 2.0)
	# study
	_prop(TABLE, Vector3(8.6, 0, -9.6), PI / 2.0)
	_prop(CHAIR, Vector3(7.6, 0, -9.4), PI / 2.0)
	_prop(DRAWER, Vector3(3.6, 0, -10.4), 0.0)
	# storage
	for p: Vector3 in [Vector3(10.2, 0, -15.2), Vector3(10.2, 0, -14.2), Vector3(9.2, 0, -15.2), Vector3(3.0, 0, -15.2), Vector3(6.8, 0, -13.2)]:
		_prop(BARREL, p, randf() * TAU)
	_prop(BED, Vector3(4.0, 0, -11.8), PI, true)
	spots = {
		"living": Vector3(-6.0, 0.85, -2.6), "dining": Vector3(-6.4, 0.85, -8.2),
		"bedroom": Vector3(-7.4, 0.8, -13.4), "kitchen": Vector3(6.0, 0.85, -2.4),
		"study": Vector3(8.6, 0.85, -9.8), "storage": Vector3(8.0, 0.9, -13.6),
	}
	for p: Vector3 in [Vector3(-6.0, 0.55, -2.9), Vector3(8.6, 0.55, -9.0), Vector3(-9.8, 0.0, -15.3), Vector3(1.0, 0.0, -15.4)]:
		_prop(LANTERN, p, randf() * TAU, false)
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 0.45, 0)
		l.light_color = Color(1.0, 0.55, 0.22)
		l.light_energy = 0.9
		l.omni_range = 5.5
		l.shadow_enabled = false
		add_child(l)
		lamps.append(l)
	var red := Color(0.55, 0.03, 0.02)
	for w: Array in [["الضوء يُجمّده...\nلكنه يُغضبه", Vector3(-1.38, 1.7, -5.6), PI / 2.0], ["لا تركض\nإنه يسمع", Vector3(1.38, 1.6, -10.6), -PI / 2.0], ["أغلق الأبواب خلفك", Vector3(-6.0, 2.0, -10.38), 0.0]]:
		var t := Lib.label3d(self, w[1], w[0], 0.0046, red)
		t.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		t.rotation.y = w[2]
		t.shaded = true
		t.outline_size = 0
		t.layers = 2

func _roof() -> void:
	var roof := Lib.pbr("planks", "weathered_planks", 2.0, Color(0.26, 0.24, 0.25))
	var rise := 3.0
	var half := 8.6
	for s: float in [-1.0, 1.0]:
		var mi := Lib.box(self, Vector3(0, H + rise * 0.5 + 0.1, -8.0 + s * half * 0.5), Vector3(23.0, 0.12, Vector2(half, rise).length()), roof)
		mi.rotation.x = s * atan(rise / half)
	for x: float in [-11.0, 11.0]:
		for i in 6:
			var h := rise * (1.0 - (i + 0.5) / 6.0)
			for s: float in [-1.0, 1.0]:
				Lib.box(self, Vector3(x, H + 0.1 + h * 0.5, -8.0 + s * (i + 0.5) * half / 6.0), Vector3(0.14, h, half / 6.0), roof)
	Lib.box(self, Vector3(6, H + 3.0, -10), Vector3(0.9, 2.4, 0.9), Lib.pbr("plaster", "white_rough_plaster", 1.0, Color(0.2, 0.16, 0.14)))

func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for i in lamps.size():
		lamps[i].light_energy = 0.85 + sin(t * 11.0 + i * 2.0) * 0.08 + sin(t * 23.0 + i) * 0.05
