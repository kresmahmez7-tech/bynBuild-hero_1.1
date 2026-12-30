class_name Door
extends AnimatableBody3D
## A hinged door. The node origin is the hinge; the leaf extends along +X.

var is_open := false
var locked := false
var width := 1.3
var opening := 1.75
var _yaw0 := 0.0
var _tween: Tween

static func make(width_: float, height: float, swing := 1.75) -> Door:
	var d := Door.new()
	d.width = width_
	d.opening = swing
	d.collision_layer = Lib.DOOR
	d.collision_mask = 0
	d.sync_to_physics = false
	var wood := Lib.pbr("floor", "weathered_brown_planks", 1.4, Color(0.55, 0.45, 0.4))
	var iron := Lib.flat(Color(0.09, 0.08, 0.07), 0.45, 0.8)
	Lib.box(d, Vector3(width_ * 0.5, height * 0.5, 0), Vector3(width_ - 0.04, height - 0.04, 0.08), wood)
	for y: float in [0.45, height - 0.45]:
		Lib.box(d, Vector3(width_ * 0.42, y, 0), Vector3(width_ * 0.8, 0.09, 0.11), iron)
	Lib.box(d, Vector3(width_ - 0.16, 1.05, 0), Vector3(0.07, 0.07, 0.2), Lib.flat(Color(0.55, 0.42, 0.2), 0.35, 0.9))
	Lib.merge(d, 2)
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = Vector3(width_, height, 0.12)
	cs.shape = s
	cs.position = Vector3(width_ * 0.5, height * 0.5, 0)
	d.add_child(cs)
	d.add_to_group("doors")
	return d

func _ready() -> void:
	_yaw0 = rotation.y

func center() -> Vector3:
	return global_transform * Vector3(width * 0.5, 1.0, 0) if not is_open else global_position

func prompt(player: Node) -> String:
	if locked:
		return "افتح القفل" if player.has_key else "الباب مقفل — تحتاج مفتاحاً"
	return "أغلق الباب" if is_open else "افتح الباب"

func interact(player: Node) -> void:
	if locked:
		if not player.has_key:
			Lib.play3d(get_parent(), global_position + Vector3.UP, "click", 4.0)
			return
		locked = false
		Lib.play3d(get_parent(), global_position + Vector3.UP, "pickup", 0.0)
	set_open(not is_open)
	player.noise.emit(global_position, 9.0)

func set_open(open: bool, slam := false) -> void:
	if open == is_open:
		return
	is_open = open
	Lib.play3d(get_parent(), global_position + Vector3.UP, "door_open" if open else "door_close", 6.0 if slam else 0.0)
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "rotation:y", _yaw0 + (opening if open else 0.0), 0.22 if slam else 0.75).set_trans(Tween.TRANS_SINE)
