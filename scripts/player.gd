class_name Player
extends CharacterBody3D
## First-person body: walk, sprint, crouch, jump, flashlight, interact, throw.

signal noise(position: Vector3, radius: float)
signal message(text: String)
signal stats_changed
signal died

const WALK := 2.7
const RUN := 4.9
const SNEAK := 1.4

var camera := Camera3D.new()
var flashlight := SpotLight3D.new()
var fill := OmniLight3D.new()
var health := 2
var stamina := 1.0
var battery := 1.0
var light_on := true
var crouching := false
var crouch_toggle := false
var run_toggle := false
var sprinting := false
var fuses := 0
var has_key := false
var bottles := 1
var alive := true
var frozen := true
var focus: Object = null

var _shape := CapsuleShape3D.new()
var _cs := CollisionShape3D.new()
var _yaw := 0.0
var _pitch := 0.0
var _eye := 1.62
var _bob := 0.0
var _step := 0.0
var _shake := 0.0
var _focus_wait := 0.0
var _hurt_time := 0.0

func _init() -> void:
	collision_layer = Lib.PLAYER
	collision_mask = Lib.WORLD | Lib.DOOR | Lib.MONSTER
	floor_snap_length = 0.3
	add_to_group("player")

func _ready() -> void:
	_shape.radius = 0.3
	_shape.height = 1.75
	_cs.shape = _shape
	_cs.position.y = 0.875
	add_child(_cs)
	camera.fov = 72.0
	camera.near = 0.08
	camera.far = 110.0
	camera.position.y = _eye
	add_child(camera)
	camera.current = true
	flashlight.position = Vector3(0.18, -0.16, 0.05)
	flashlight.spot_range = 24.0
	flashlight.spot_angle = 31.0
	flashlight.spot_angle_attenuation = 0.8
	flashlight.spot_attenuation = 0.9
	flashlight.light_color = Color(1.0, 0.93, 0.78)
	flashlight.light_energy = 4.0
	flashlight.shadow_bias = 0.06
	camera.add_child(flashlight)
	# a faint glow so the player is never completely blind
	fill.omni_range = 4.0
	fill.light_energy = 0.12
	fill.light_color = Color(0.6, 0.7, 1.0)
	camera.add_child(fill)

func set_view(yaw: float, pitch: float) -> void:
	_yaw = yaw
	_pitch = pitch
	rotation.y = _yaw
	camera.rotation = Vector3(_pitch, 0, 0)

## Turns the view by screen pixels, from mouse or the touch look area.
func look(pixels: Vector2) -> void:
	if frozen or not alive:
		return
	var k := 0.0042 * Settings.sensitivity
	set_view(_yaw - pixels.x * k, clampf(_pitch - pixels.y * k, -1.35, 1.35))

var _captured_for := 0.0

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		# browsers can report one huge jump when the pointer lock engages
		if _captured_for > 0.35 and rel.length() < 250.0:
			look(rel * 0.65)

func _process(delta: float) -> void:
	_captured_for = _captured_for + delta if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else 0.0

func toggle_flashlight() -> void:
	light_on = not light_on
	Lib.play2d(self, "click", -2.0)
	stats_changed.emit()

func toggle_crouch() -> void:
	crouch_toggle = not crouch_toggle
	if crouch_toggle:
		run_toggle = false

func toggle_run() -> void:
	run_toggle = not run_toggle
	if run_toggle:
		crouch_toggle = false

func use_focus() -> void:
	_update_focus()
	if focus:
		focus.interact(self)
		stats_changed.emit()

func throw_bottle() -> void:
	if bottles <= 0:
		message.emit("لا توجد زجاجات للرمي")
		return
	bottles -= 1
	stats_changed.emit()
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = 0.03
	m.bottom_radius = 0.06
	m.height = 0.28
	mi.mesh = m
	mi.material_override = Lib.flat(Color(0.16, 0.42, 0.25), 0.05, 0.4, 0.5)
	var flying := Bottle.new()
	flying.add_child(mi)
	flying.thrower = self
	flying.velocity = -camera.global_basis.z * 13.0 + Vector3.UP * 2.0
	get_parent().add_child(flying)
	flying.global_position = camera.global_position - camera.global_basis.z * 0.4

func collect(kind: String) -> void:
	match kind:
		"fuse":
			fuses += 1
			message.emit("حصلت على صمام — ركّبه في المولّد قرب البوابة")
		"key":
			has_key = true
			message.emit("مفتاح غرفة النوم")
		"battery":
			battery = 1.0
			message.emit("بطارية جديدة")
		"bottle":
			bottles += 1
	Lib.play2d(self, "pickup", -3.0)
	noise.emit(global_position, 3.0)
	stats_changed.emit()

func hurt(from: Vector3) -> void:
	if not alive or _hurt_time > 0.0:
		return
	health -= 1
	_hurt_time = 1.5
	_shake = 1.0
	var away := global_position - from
	away.y = 0
	velocity += away.normalized() * 7.0
	stats_changed.emit()
	if health <= 0:
		alive = false
		died.emit()
	else:
		message.emit("أصابك! اهرب وأغلق الأبواب")

func _update_focus() -> void:
	var from := camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - camera.global_basis.z * 2.5, Lib.WORLD | Lib.DOOR | Lib.ITEM)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	focus = null
	if hit and hit.collider.has_method("interact"):
		focus = hit.collider
		return
	# forgiving for thumbs: the nearest interactable roughly in front
	var best := 0.82
	for group: String in ["items", "doors"]:
		for n: Node in get_tree().get_nodes_in_group(group):
			var at: Vector3 = n.center() if n is Door else (n as Node3D).global_position
			var d := at - from
			if d.length() > 2.3:
				continue
			var score := d.normalized().dot(-camera.global_basis.z)
			if score > best:
				var ray := PhysicsRayQueryParameters3D.create(from, at, Lib.WORLD)
				if not get_world_3d().direct_space_state.intersect_ray(ray):
					best = score
					focus = n

func _indoors() -> bool:
	return House.RECT.has_point(Vector2(global_position.x, global_position.z))

func _physics_process(delta: float) -> void:
	if frozen:
		return
	_hurt_time = maxf(_hurt_time - delta, 0.0)
	var stick := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if not alive:
		stick = Vector2.ZERO
	if Input.is_action_just_pressed("flashlight"):
		toggle_flashlight()
	if Input.is_action_just_pressed("crouch"):
		toggle_crouch()
	if Input.is_action_just_pressed("interact"):
		use_focus()
	if Input.is_action_just_pressed("use_tool"):
		throw_bottle()

	var want_crouch := crouch_toggle
	if not want_crouch and crouching:
		# stand up only when there is head room
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP, global_position + Vector3.UP * 1.9, Lib.WORLD)
		want_crouch = not get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	if want_crouch != crouching:
		crouching = want_crouch
		_shape.height = 1.1 if crouching else 1.75
		_cs.position.y = _shape.height * 0.5

	var wants_run := (Input.is_action_pressed("sprint") or run_toggle) and stick.length() > 0.4 and not crouching
	sprinting = wants_run and stamina > 0.02 and (sprinting or stamina > 0.2)
	stamina = clampf(stamina + (-delta / 7.0 if sprinting else delta / 6.0), 0.0, 1.0)
	if stamina <= 0.02:
		run_toggle = false
	var speed := SNEAK if crouching else (RUN if sprinting else WALK)

	var dir := Vector3(stick.x, 0, stick.y).rotated(Vector3.UP, rotation.y)
	var flat := Vector3(velocity.x, 0, velocity.z)
	flat = flat.move_toward(dir * speed, (14.0 if is_on_floor() else 4.0) * delta)
	velocity.x = flat.x
	velocity.z = flat.z
	if is_on_floor():
		if Input.is_action_just_pressed("jump") and not crouching and alive:
			velocity.y = 4.0
			noise.emit(global_position, 8.0)
	else:
		velocity.y -= 11.0 * delta
	move_and_slide()

	# footsteps and head bob
	var ground_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and ground_speed > 0.5:
		_bob += delta * ground_speed * 2.5
		_step += delta * ground_speed
		var stride := 1.1 if crouching else (1.9 if sprinting else 1.45)
		if _step > stride:
			_step = 0.0
			Lib.play2d(self, "step_wood" if _indoors() else "step_leaves", -20.0 if crouching else (-4.0 if sprinting else -11.0), randf_range(0.88, 1.12))
			noise.emit(global_position, 1.5 if crouching else (15.0 if sprinting else 5.5))

	_eye = lerpf(_eye, 0.98 if crouching else 1.62, 1.0 - exp(-10.0 * delta))
	_shake = maxf(_shake - delta * 1.4, 0.0)
	var t := Time.get_ticks_msec() * 0.001
	var bob_amp := minf(ground_speed / RUN, 1.0) * 0.06
	camera.position = Vector3(cos(_bob * 0.5) * bob_amp * 0.7, _eye + sin(_bob) * bob_amp, 0)
	camera.h_offset = sin(t * 47.0) * _shake * _shake * 0.12
	camera.v_offset = sin(t * 39.0) * _shake * _shake * 0.1
	camera.fov = lerpf(camera.fov, 78.0 if sprinting else 72.0, 1.0 - exp(-6.0 * delta))

	_flashlight(delta, t)
	_focus_wait -= delta
	if _focus_wait <= 0.0:
		_focus_wait = 0.12
		_update_focus()

func _flashlight(delta: float, t: float) -> void:
	if light_on:
		battery = maxf(battery - delta / 260.0, 0.0)
	var energy := 4.0
	if not alive:
		energy = 2.0
	elif battery < 0.15:
		# never fully dark: a dying, flickering beam
		energy = 1.2 + (battery * 8.0) + (-0.8 if fmod(t * 3.7, 2.3) < 0.18 else 0.0)
	flashlight.visible = light_on
	flashlight.light_energy = energy
	# the hand lags behind the head a little
	flashlight.rotation.x = sin(t * 1.7) * 0.008 + sin(_bob) * 0.012
	flashlight.rotation.y = cos(t * 1.3) * 0.008 + cos(_bob * 0.5) * 0.012


class Bottle:
	extends Node3D
	var velocity := Vector3.ZERO
	var thrower: Player
	var _life := 0.0

	func _physics_process(delta: float) -> void:
		velocity.y -= 9.8 * delta
		var to := global_position + velocity * delta
		var q := PhysicsRayQueryParameters3D.create(global_position, to, Lib.WORLD | Lib.DOOR | Lib.MONSTER)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		_life += delta
		rotation.x += delta * 14.0
		if hit or _life > 4.0:
			var at: Vector3 = hit.position if hit else global_position
			Lib.play3d(get_parent(), at, "glass", 6.0, 10.0)
			thrower.noise.emit(at, 34.0)
			queue_free()
		else:
			global_position = to
