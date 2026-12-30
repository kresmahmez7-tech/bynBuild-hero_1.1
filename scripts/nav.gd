class_name Nav
extends RefCounted
## Walkability grid sampled from physics, so it also works for an imported
## mansion. Doors are not obstacles here: the monster opens them.

const CELL := 0.6
const HALF := 46.0

var grid := AStarGrid2D.new()
var space: PhysicsDirectSpaceState3D
var walkable: Array[Vector2i] = []
var _sweep := PhysicsShapeQueryParameters3D.new()

func build(tree: SceneTree, world: World3D, progress: Callable) -> void:
	space = world.direct_space_state
	var n := int(HALF * 2.0 / CELL)
	grid.region = Rect2i(0, 0, n, n)
	grid.cell_size = Vector2(CELL, CELL)
	grid.offset = Vector2(-HALF, -HALF)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var q := PhysicsShapeQueryParameters3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.36
	shape.height = 1.5
	q.shape = shape
	q.collision_mask = Lib.WORLD
	var started := Time.get_ticks_usec()
	for y in n:
		for x in n:
			var p := Vector3(-HALF + x * CELL, 1.15, -HALF + y * CELL)
			q.transform = Transform3D(Basis.IDENTITY, p)
			if space.intersect_shape(q, 1).is_empty():
				walkable.append(Vector2i(x, y))
			else:
				grid.set_point_solid(Vector2i(x, y))
		if Time.get_ticks_usec() - started > 12000:
			progress.call(float(y) / n)
			await tree.process_frame
			started = Time.get_ticks_usec()
	var s := SphereShape3D.new()
	s.radius = 0.32
	_sweep.shape = s
	_sweep.collision_mask = Lib.WORLD

func cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(roundi((p.x + HALF) / CELL), 0, grid.region.size.x - 1), clampi(roundi((p.z + HALF) / CELL), 0, grid.region.size.y - 1))

func point(c: Vector2i) -> Vector3:
	return Vector3(-HALF + c.x * CELL, 0, -HALF + c.y * CELL)

func nearest(p: Vector3) -> Vector2i:
	var c := cell(p)
	if not grid.is_point_solid(c):
		return c
	for r in range(1, 8):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var o := c + Vector2i(dx, dy)
				if grid.is_in_boundsv(o) and not grid.is_point_solid(o):
					return o
	return c

func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var ids := grid.get_id_path(nearest(from), nearest(to), true)
	for c: Vector2i in ids:
		out.append(point(c))
	return out

func clear_line(a: Vector3, b: Vector3) -> bool:
	_sweep.transform = Transform3D(Basis.IDENTITY, Vector3(a.x, 0.9, a.z))
	_sweep.motion = Vector3(b.x - a.x, 0, b.z - a.z)
	return space.cast_motion(_sweep)[0] >= 0.999

func random_point(around: Vector3, min_r: float, max_r: float) -> Vector3:
	for i in 40:
		var c: Vector2i = walkable.pick_random()
		var p := point(c)
		var d := p.distance_to(around)
		if d >= min_r and d <= max_r:
			return p
	return point(walkable.pick_random())
