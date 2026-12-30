class_name Outdoors
extends Node3D
## Forest, ground, camp (slot for soviet.glb), generator and exit gate.

const SOVIET := "res://assets/user/soviet.glb"
const GATE_POS := Vector3(-36, 0, 20)
const GENERATOR_POS := Vector3(-30.5, 0, 16.5)
const CAMP := Vector3(29, 0, 8)
const START := Vector3(0, 0, 31)

var has_soviet := false
var gate_leaves: Array[Node3D] = []
var gate_body: StaticBody3D
var chunks: Array[GeometryInstance3D] = []
var grass: Array[MultiMeshInstance3D] = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 1986
	_ground()
	_forest()
	_rocks_and_grass()
	_camp()
	_gate()
	for leaf: Node3D in gate_leaves:
		Lib.merge(leaf)
	Lib.merge(self)

func _ground() -> void:
	var mat := Lib.pbr("ground", "forrest_ground_01", 3.0, Color(0.6, 0.62, 0.58))
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	for x in 4:
		for z in 4:
			var mi := MeshInstance3D.new()
			var p := PlaneMesh.new()
			p.size = Vector2(30, 30)
			mi.mesh = p
			mi.material_override = mat
			mi.position = Vector3(-45 + x * 30, 0, -45 + z * 30)
			add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = Vector3(130, 1, 130)
	cs.shape = s
	cs.position.y = -0.5
	body.add_child(cs)
	for side in 4:
		var w := CollisionShape3D.new()
		var ws := BoxShape3D.new()
		ws.size = Vector3(96, 6, 1)
		w.shape = ws
		w.rotation.y = side * PI / 2.0
		w.position = Vector3(0, 3, 45.5).rotated(Vector3.UP, side * PI / 2.0) + Vector3(0, 0, 0)
		body.add_child(w)
	add_child(body)

func _clear_of(x: float, z: float) -> bool:
	if House.RECT.grow(4.5).has_point(Vector2(x, z)):
		return false
	var p := Vector3(x, 0, z)
	if p.distance_to(CAMP) < 8.0 or p.distance_to(GATE_POS) < 6.0 or p.distance_to(GENERATOR_POS) < 4.0 or p.distance_to(START) < 3.5:
		return false
	# footpaths
	for seg: Array in [[START, Vector3(0, 0, 2)], [Vector3(0, 0, 9), CAMP], [Vector3(0, 0, 9), GENERATOR_POS], [GENERATOR_POS, GATE_POS]]:
		var c := Geometry3D.get_closest_point_to_segment(p, seg[0], seg[1])
		if c.distance_to(p) < 2.2:
			return false
	return true

func _foliage_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/tex/pine_branch.png")
	m.albedo_color = Color(0.55, 0.66, 0.6)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.45
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	m.metallic_specular = 0.0
	# per-vertex lighting: foliage fills the screen, keep it cheap for phones
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	return m

func _quad(st: SurfaceTool, corners: Array, normal: Vector3) -> void:
	var uvs := [Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(normal)
		st.set_uv(uvs[i])
		st.add_vertex(corners[i])

func _tree_mesh(height: float, dead: bool, foliage: Material) -> ArrayMesh:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.05
	trunk.bottom_radius = 0.28
	trunk.height = height
	trunk.radial_segments = 7
	trunk.rings = 2
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(trunk, 0, Transform3D(Basis.IDENTITY, Vector3(0, height * 0.5, 0)))
	if dead:
		var limb := CylinderMesh.new()
		limb.top_radius = 0.01
		limb.bottom_radius = 0.07
		limb.height = 1.8
		limb.radial_segments = 5
		limb.rings = 1
		for i in 9:
			var b := Basis(Vector3.UP, i * 2.4) * Basis(Vector3.RIGHT, _rng.randf_range(0.8, 1.35))
			st.append_from(limb, 0, Transform3D(b, Vector3(0, 2.6 + i * (height - 3.2) / 9.0, 0) + b * Vector3(0, 0.85, 0)))
	st.generate_tangents()
	var bark := Lib.pbr("bark", "bark_brown_02", 1.0, Color(0.55, 0.5, 0.46))
	var mesh := st.commit()
	mesh.surface_set_material(0, bark)
	if not dead:
		var f := SurfaceTool.new()
		f.begin(Mesh.PRIMITIVE_TRIANGLES)
		var levels := 11
		for i in levels:
			var k := float(i) / (levels - 1)
			var y := lerpf(2.4, height - 0.5, k)
			var r := lerpf(2.7, 0.7, k)
			for j in 5:
				var a := j * TAU / 5.0 + i * 0.9 + _rng.randf_range(-0.3, 0.3)
				var d := Vector3(cos(a), 0, sin(a))
				var side := Vector3(-d.z, 0, d.x) * r * 0.42
				var base := Vector3(0, y + 0.3, 0)
				var tip := d * r * _rng.randf_range(0.8, 1.15) + Vector3(0, y - r * 0.32, 0)
				_quad(f, [base - side, tip - side, tip + side, base + side], (Vector3.UP + d * 0.7).normalized())
		# crown
		for j in 2:
			var s := Vector3(cos(j * PI / 2.0), 0, sin(j * PI / 2.0)) * 0.55
			_quad(f, [Vector3(0, height - 1.4, 0) - s, Vector3(0, height + 0.5, 0) - s, Vector3(0, height + 0.5, 0) + s, Vector3(0, height - 1.4, 0) + s], Vector3.UP)
		f.commit(mesh)
		mesh.surface_set_material(1, foliage)
	return mesh

func _multi(mesh: Mesh, xforms: Array, vis: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.visibility_range_end = vis
	add_child(mi)
	chunks.append(mi)
	return mi

func _forest() -> void:
	var foliage := _foliage_mat()
	var meshes: Array[ArrayMesh] = [_tree_mesh(11.0, false, foliage), _tree_mesh(8.0, false, foliage), _tree_mesh(7.0, true, foliage)]
	var cells := {}
	var body := StaticBody3D.new()
	add_child(body)
	var shape := CylinderShape3D.new()
	shape.radius = 0.3
	shape.height = 4.0
	var step := 4.3
	var n := int(94.0 / step)
	for ix in n + 1:
		for iz in n + 1:
			var x := -47.0 + ix * step + _rng.randf_range(-1.5, 1.5)
			var z := -47.0 + iz * step + _rng.randf_range(-1.5, 1.5)
			if not _clear_of(x, z):
				continue
			var roll := _rng.randf()
			var kind := 0 if roll < 0.52 else (1 if roll < 0.87 else 2)
			var s := _rng.randf_range(0.8, 1.2)
			var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, -0.05, z))
			var key := Vector3i(int((x + 48) / 32), int((z + 48) / 32), kind)
			if not cells.has(key):
				cells[key] = []
			(cells[key] as Array).append(xf)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.position = Vector3(x, 2.0, z)
			body.add_child(cs)
	# a wall of trees beyond the fence so the world has no visible edge
	for i in 150:
		var a := i * TAU / 150.0
		var p := Vector3(cos(a), 0, sin(a))
		p *= 49.0 / maxf(absf(p.x), absf(p.z))
		p += Vector3(_rng.randf_range(-2, 2), 0, _rng.randf_range(-2, 2))
		var key := Vector3i(int(clampf((p.x + 48) / 32, 0, 2)), int(clampf((p.z + 48) / 32, 0, 2)), i % 2)
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(Transform3D(Basis(Vector3.UP, a * 7.0).scaled(Vector3.ONE * 1.15), p))
	for key: Vector3i in cells:
		# the centre of the chunk, so that far chunks can be hidden in the fog
		var centre := Vector3(-48 + key.x * 32 + 16, 0, -48 + key.y * 32 + 16)
		var local: Array = []
		for xf: Transform3D in cells[key]:
			local.append(Transform3D(xf.basis, xf.origin - centre))
		var mi := _multi(meshes[key.z], local, 85.0)
		mi.position = centre

func _rocks_and_grass() -> void:
	var rock := SphereMesh.new()
	rock.radius = 0.6
	rock.height = 0.8
	rock.radial_segments = 8
	rock.rings = 4
	rock.material = Lib.pbr("plaster", "white_rough_plaster", 1.0, Color(0.16, 0.18, 0.17))
	var rocks: Array = []
	for i in 90:
		var x := _rng.randf_range(-44, 44)
		var z := _rng.randf_range(-44, 44)
		if _clear_of(x, z):
			var b := Basis.from_euler(Vector3(_rng.randf() * 0.4, _rng.randf() * TAU, _rng.randf() * 0.4))
			var s := _rng.randf_range(0.25, 0.9)
			rocks.append(Transform3D(b.scaled(Vector3(s * 1.3, s * 0.8, s)), Vector3(x, 0.02, z)))
	_multi(rock, rocks, 55.0)
	var gm := StandardMaterial3D.new()
	gm.albedo_texture = load("res://assets/tex/grass.png")
	gm.albedo_color = Color(0.5, 0.56, 0.48)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	gm.alpha_scissor_threshold = 0.5
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	gm.roughness = 1.0
	gm.metallic_specular = 0.0
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 2:
		var s := Vector3(cos(j * PI / 2.0), 0, sin(j * PI / 2.0)) * 0.45
		_quad(st, [-s, -s + Vector3(0, 0.65, 0), s + Vector3(0, 0.65, 0), s], Vector3.UP)
	var tuft := st.commit()
	tuft.surface_set_material(0, gm)
	for cx in 5:
		for cz in 5:
			var list: Array = []
			var origin := Vector3(-45 + cx * 18 + 9.0, 0, -45 + cz * 18 + 9.0)
			for i in 80:
				var p := origin + Vector3(_rng.randf_range(-9, 9), 0, _rng.randf_range(-9, 9))
				if not House.RECT.grow(1.0).has_point(Vector2(p.x, p.z)):
					list.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.5, 1.2)), p - origin))
			var mi := _multi(tuft, list, 26.0)
			mi.position = origin
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			grass.append(mi)

func _camp() -> void:
	var dark := Lib.pbr("planks", "weathered_planks", 1.5, Color(0.45, 0.45, 0.42))
	has_soviet = ResourceLoader.exists(SOVIET)
	if has_soviet:
		var model: Node3D = (load(SOVIET) as PackedScene).instantiate()
		add_child(model)
		var box := Lib.local_aabb(model)
		var s := minf(1.0, 10.0 / maxf(box.size.x, box.size.z))
		model.scale = Vector3.ONE * s
		model.position = CAMP + Vector3(3, -box.position.y * s, -2) - Vector3(box.get_center().x, 0, box.get_center().z) * s
		for n: Node in model.find_children("*", "MeshInstance3D", true, false):
			(n as MeshInstance3D).create_trimesh_collision()
	else:
		# TEMPORARY: a clearly marked block where soviet.glb will go.
		Lib.box(self, CAMP + Vector3(3.5, 1.1, -2), Vector3(3.2, 2.2, 2.4), Lib.flat(Color(0.2, 0.25, 0.18), 0.9), true)
		Lib.label3d(self, CAMP + Vector3(3.5, 2.7, -2), "عنصر مؤقت\nsoviet.glb", 0.005)
	# a tent frame, a work table and a cold campfire
	for x: float in [-1.6, 1.6]:
		var side := Lib.box(self, CAMP + Vector3(-3 + x * 0.55, 0.9, -2), Vector3(0.05, 2.3, 2.6), Lib.flat(Color(0.17, 0.2, 0.15), 1.0), true)
		side.rotation.z = signf(x) * 0.78
	Lib.box(self, CAMP + Vector3(0, 0.78, 0.5), Vector3(1.4, 0.08, 0.8), dark, true)
	for x: float in [-0.6, 0.6]:
		Lib.box(self, CAMP + Vector3(x, 0.37, 0.5), Vector3(0.08, 0.74, 0.6), dark)
	for i in 8:
		var a := i * TAU / 8.0
		Lib.box(self, CAMP + Vector3(-1.5 + cos(a) * 0.55, 0.08, 2.2 + sin(a) * 0.55), Vector3(0.22, 0.16, 0.22), Lib.flat(Color(0.14, 0.14, 0.14), 1.0))
	Lib.box(self, CAMP + Vector3(-1.5, 0.06, 2.2), Vector3(0.5, 0.06, 0.5), Lib.flat(Color(1.0, 0.25, 0.03), 0.8, 0.0, 1.6))
	var l := OmniLight3D.new()
	l.position = CAMP + Vector3(-1.5, 0.6, 2.2)
	l.light_color = Color(1.0, 0.4, 0.12)
	l.light_energy = 1.4
	l.omni_range = 9.0
	add_child(l)

func _gate() -> void:
	var rust := Lib.flat(Color(0.18, 0.09, 0.05), 0.55, 0.75)
	gate_body = StaticBody3D.new()
	add_child(gate_body)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.4, 3, 4.4)
	cs.shape = sh
	cs.position = GATE_POS + Vector3(0, 1.5, 0)
	gate_body.add_child(cs)
	for s: float in [-1.0, 1.0]:
		Lib.box(self, GATE_POS + Vector3(0, 1.7, s * 2.35), Vector3(0.45, 3.4, 0.45), Lib.pbr("plaster", "white_rough_plaster", 1.0, Color(0.22, 0.2, 0.18)), true)
		for k in 9:
			Lib.box(self, GATE_POS + Vector3(0, 1.5, s * (4.8 + k * 1.2)), Vector3(0.1, 3.0, 0.1), rust, true)
		Lib.box(self, GATE_POS + Vector3(0, 2.4, s * 9.6), Vector3(0.08, 0.1, 14.4), rust, true)
		var leaf := Node3D.new()
		leaf.position = GATE_POS + Vector3(0, 0, s * 2.1)
		add_child(leaf)
		for k in 7:
			Lib.box(leaf, Vector3(0, 1.4, -s * (0.15 + k * 0.3)), Vector3(0.07, 2.8, 0.07), rust)
		for y: float in [0.4, 2.3]:
			Lib.box(leaf, Vector3(0, y, -s * 1.05), Vector3(0.1, 0.12, 2.1), rust)
		gate_leaves.append(leaf)
	Lib.label3d(self, GATE_POS + Vector3(0.3, 3.5, 0), "المخرج", 0.008, Color(1, 0.3, 0.2))

func open_gate() -> void:
	var t := create_tween().set_parallel()
	t.tween_property(gate_leaves[0], "rotation:y", -1.6, 3.0).set_delay(1.0)
	t.tween_property(gate_leaves[1], "rotation:y", 1.6, 3.0).set_delay(1.0)
	gate_body.queue_free()
