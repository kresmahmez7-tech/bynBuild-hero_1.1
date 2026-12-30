class_name Item
extends StaticBody3D
## A pickup: fuse, key, battery or bottle.

var kind := "fuse"
var _t := 0.0
var _visual := Node3D.new()

static func make(kind_: String) -> Item:
	var it := Item.new()
	it.kind = kind_
	it.add_to_group("items")
	it.collision_layer = Lib.ITEM
	it.collision_mask = 0
	var cs := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = 0.38
	cs.shape = s
	it.add_child(cs)
	it.add_child(it._visual)
	var brass := Lib.flat(Color(0.75, 0.55, 0.2), 0.3, 0.9)
	match kind_:
		"fuse":
			it._cyl(0.05, 0.22, Vector3.ZERO, Lib.flat(Color(1.0, 0.55, 0.15), 0.2, 0.0, 2.2))
			it._cyl(0.065, 0.05, Vector3(0, 0.13, 0), brass)
			it._cyl(0.065, 0.05, Vector3(0, -0.13, 0), brass)
		"key":
			Lib.box(it._visual, Vector3(0, 0, 0), Vector3(0.03, 0.2, 0.02), Lib.flat(Color(1, 0.8, 0.35), 0.3, 0.8, 0.8))
			Lib.box(it._visual, Vector3(0, 0.13, 0), Vector3(0.1, 0.09, 0.02), Lib.flat(Color(1, 0.8, 0.35), 0.3, 0.8, 0.8))
			Lib.box(it._visual, Vector3(0.04, -0.07, 0), Vector3(0.06, 0.03, 0.02), brass)
		"battery":
			it._cyl(0.055, 0.17, Vector3.ZERO, Lib.flat(Color(0.2, 0.75, 0.35), 0.4, 0.3, 0.9))
			it._cyl(0.022, 0.03, Vector3(0, 0.1, 0), brass)
		"bottle":
			var glass := Lib.flat(Color(0.16, 0.42, 0.25), 0.05, 0.4, 0.35)
			it._cyl(0.055, 0.2, Vector3.ZERO, glass)
			it._cyl(0.02, 0.1, Vector3(0, 0.15, 0), glass)
	return it

func _cyl(r: float, h: float, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 10
	m.rings = 1
	mi.mesh = m
	mi.material_override = mat
	mi.position = at
	_visual.add_child(mi)

func _process(delta: float) -> void:
	_t += delta
	_visual.rotation.y = _t * 1.3
	_visual.position.y = sin(_t * 2.0) * 0.03

func prompt(_player: Node) -> String:
	return {"fuse": "خذ الصمام الكهربائي", "key": "خذ المفتاح", "battery": "خذ البطارية", "bottle": "خذ الزجاجة (للتشتيت)"}[kind]

func interact(player: Node) -> void:
	if kind == "bottle" and player.bottles >= 3:
		player.message.emit("لا يمكنك حمل أكثر من 3 زجاجات")
		return
	player.collect(kind)
	queue_free()
