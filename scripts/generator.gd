class_name Generator
extends StaticBody3D
## Takes the three fuses, then powers the gate.

signal powered

var installed := 0
var on := false
var _lamps: Array[MeshInstance3D] = []

func _ready() -> void:
	collision_layer = Lib.WORLD
	var green := Lib.flat(Color(0.12, 0.2, 0.14), 0.5, 0.6)
	Lib.box(self, Vector3(0, 0.6, 0), Vector3(1.5, 1.0, 0.9), green)
	Lib.box(self, Vector3(0, 0.08, 0), Vector3(1.7, 0.16, 1.0), Lib.flat(Color(0.08, 0.08, 0.08), 0.6, 0.7))
	Lib.box(self, Vector3(0.45, 1.3, -0.2), Vector3(0.12, 0.5, 0.12), Lib.flat(Color(0.15, 0.09, 0.05), 0.5, 0.8))
	for i in 3:
		_lamps.append(Lib.box(self, Vector3(-0.45 + i * 0.3, 0.9, 0.47), Vector3(0.13, 0.13, 0.05), Lib.flat(Color(0.5, 0.04, 0.02), 0.5, 0.0, 1.5)))
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = Vector3(1.6, 1.3, 1.0)
	cs.shape = s
	cs.position.y = 0.65
	add_child(cs)
	Lib.label3d(self, Vector3(0, 1.8, 0), "المولّد", 0.005)

func prompt(player: Node) -> String:
	if on:
		return ""
	if player.fuses > 0:
		return "ركّب الصمام"
	return "المولّد معطّل — ينقصه %d صمامات" % (3 - installed)

func interact(player: Node) -> void:
	if on or player.fuses == 0:
		return
	while player.fuses > 0 and installed < 3:
		player.fuses -= 1
		_lamps[installed].material_override = Lib.flat(Color(0.1, 1.0, 0.3), 0.5, 0.0, 2.5)
		installed += 1
	Lib.play3d(get_parent(), global_position + Vector3.UP, "pickup", 4.0)
	player.stats_changed.emit()
	if installed >= 3:
		on = true
		Lib.play3d(get_parent(), global_position + Vector3.UP, "generator", 8.0, 14.0)
		powered.emit()
