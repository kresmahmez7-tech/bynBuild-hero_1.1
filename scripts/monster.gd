class_name Monster
extends CharacterBody3D
## The stalker. Loads the user's creepy_monster model when it exists, else the
## TEMPORARY stand-in. Sees, hears, searches, opens doors, chases and attacks.

signal caught_sight

enum State { DORMANT, PATROL, IDLE, INVESTIGATE, SEARCH, SCREAM, CHASE, ATTACK }

const RIGGED := "res://assets/user/creepy_monster_rigged.glb"
const ORIGINAL := "res://assets/user/creepy_monster.glb"
const PLACEHOLDER := "res://assets/monster/placeholder_monster.glb"
const HEIGHT := 2.34
## ground speed at which the clips do not slide
const WALK_CLIP_SPEED := 1.10
const RUN_CLIP_SPEED := 4.70

var state := State.DORMANT
var player: Player
var nav: Nav
var using_placeholder := true
var rage := 0.0
var enraged := 0.0
var level := 0
var lit := false

var _anim: AnimationPlayer
var _clips := {}
var _model: Node3D
var _path := PackedVector3Array()
var _at := 0
var _timer := 0.0
var _think := 0.0
var _repath := 0.0
var _sees := false
var _unseen := 0.0
var _last_known := Vector3.ZERO
var _search_left := 0
var _hit_done := false
var _cooldown := 0.0
var _door_wait := 0.0
var _scream_cd := 0.0
var _turn_to := Vector3.ZERO
var _stuck := 0.0
var _last_pos := Vector3.ZERO
var _voice := AudioStreamPlayer3D.new()
var _breath := AudioStreamPlayer3D.new()
var _step_dist := 0.0

func _ready() -> void:
	collision_layer = Lib.MONSTER
	collision_mask = Lib.WORLD
	var cs := CollisionShape3D.new()
	var s := CapsuleShape3D.new()
	s.radius = 0.3
	s.height = 2.0
	cs.shape = s
	cs.position.y = 1.0
	add_child(cs)
	_load_model()
	for p: AudioStreamPlayer3D in [_voice, _breath]:
		p.bus = &"SFX"
		p.position.y = 2.0
		add_child(p)
	_voice.unit_size = 14.0
	_voice.max_distance = 90.0
	_breath.stream = Lib.sound("breath")
	_breath.unit_size = 3.5
	_breath.max_distance = 22.0
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED

func _load_model() -> void:
	var path := PLACEHOLDER
	for candidate: String in [RIGGED, ORIGINAL]:
		if ResourceLoader.exists(candidate):
			path = candidate
			using_placeholder = false
			break
	_model = (load(path) as PackedScene).instantiate()
	add_child(_model)
	if not using_placeholder:
		var box := Lib.local_aabb(_model)
		if box.size.y > 0.01:
			var k := HEIGHT / box.size.y
			_model.scale = Vector3.ONE * k
			_model.position.y = -box.position.y * k
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		push_warning("Monster model has no animations; run tools/rig_monster.py on it.")
		return
	_anim = players[0]
	for want: String in ["idle", "breathe", "walk", "run", "attack", "scream", "turn_left", "turn_right", "search"]:
		for have: String in _anim.get_animation_list():
			if have.to_lower().contains(want):
				_clips[want] = have
				break
		if _clips.has(want) and want in ["idle", "breathe", "walk", "run", "search"]:
			_anim.get_animation(_clips[want]).loop_mode = Animation.LOOP_LINEAR
	for n: Node in _model.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).extra_cull_margin = 1.0

func play(clip: String, speed := 1.0, blend := 0.3) -> void:
	if _anim == null:
		return
	var real: String = _clips.get(clip, _clips.get("idle", ""))
	if real == "":
		return
	if _anim.current_animation != real:
		_anim.play(real, blend, speed)
	_anim.speed_scale = speed
	_anim.playback_default_blend_time = blend

func current_clip() -> String:
	return String(_anim.current_animation) if _anim else ""

func activate(at: Vector3) -> void:
	global_position = at
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	_breath.play()
	_set_state(State.PATROL)

func _shout(sound: String, db := 4.0) -> void:
	_voice.stream = Lib.sound(sound)
	_voice.volume_db = db
	_voice.pitch_scale = randf_range(0.9, 1.05)
	_voice.play()

func _set_state(s: State) -> void:
	state = s
	_timer = 0.0
	_repath = 0.0
	match s:
		State.PATROL:
			# drift towards the player's part of the map, without knowing where they are
			var goal := nav.random_point(player.global_position, 3.0, 17.0 - level * 3.0)
			_go(goal)
		State.SCREAM:
			velocity = Vector3.ZERO
			play("scream", 1.0, 0.2)
			_shout("scream", 8.0)
			_scream_cd = 12.0
			caught_sight.emit()
		State.CHASE:
			_unseen = 0.0
		State.ATTACK:
			_hit_done = false
			velocity = Vector3.ZERO
			play("attack", 1.1, 0.15)
			_shout("attack", 2.0)
		State.IDLE:
			velocity = Vector3.ZERO

func _go(goal: Vector3) -> void:
	_path = nav.path(global_position, goal)
	_at = 0

func hear(at: Vector3, radius: float) -> void:
	if state in [State.DORMANT, State.CHASE, State.ATTACK, State.SCREAM]:
		return
	var d := global_position.distance_to(at)
	if d > radius * (1.0 + level * 0.2):
		return
	_last_known = at
	state = State.INVESTIGATE
	_timer = 0.0
	_go(at)

func _can_see() -> bool:
	if not player.alive:
		return false
	var eye := global_position + Vector3.UP * 1.95
	var target := player.camera.global_position - Vector3.UP * 0.1
	var to := target - eye
	var dist := to.length()
	var reach := (22.0 if player.light_on else 9.5) * (0.55 if player.crouching else 1.0) + level * 2.0
	if state == State.CHASE:
		reach += 6.0
	if dist > reach:
		return false
	var fwd := global_basis.z
	var flat := Vector3(to.x, 0, to.z).normalized()
	if dist > 2.2 and state != State.CHASE and fwd.dot(flat) < 0.3:
		return false
	var q := PhysicsRayQueryParameters3D.create(eye, target, Lib.WORLD | Lib.DOOR)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## True when the flashlight beam rests on the monster.
func _in_beam() -> bool:
	if not player.light_on:
		return false
	var chest := global_position + Vector3.UP * 1.6
	var cam := player.camera.global_position
	var to := chest - cam
	if to.length() > 17.0 or to.normalized().dot(-player.camera.global_basis.z) < 0.92:
		return false
	var q := PhysicsRayQueryParameters3D.create(cam, chest, Lib.WORLD | Lib.DOOR)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _face(dir: Vector3, delta: float, rate := 7.0) -> void:
	if dir.length_squared() < 0.001:
		return
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 1.0 - exp(-rate * delta))

## Walks along the path; returns true when the end is reached.
func _follow(speed: float, delta: float) -> bool:
	while _at < _path.size() and Vector2(_path[_at].x - global_position.x, _path[_at].z - global_position.z).length() < 0.35:
		_at += 1
	if _at >= _path.size():
		velocity = Vector3.ZERO
		return true
	var look_to := _at
	for i in range(mini(_at + 6, _path.size() - 1), _at, -1):
		if nav.clear_line(global_position, _path[i]):
			look_to = i
			break
	_at = look_to
	var dir := _path[_at] - global_position
	dir.y = 0
	dir = dir.normalized()
	if _open_door_ahead(dir):
		velocity = Vector3.ZERO
		return false
	_face(dir, delta)
	var v := Vector3(velocity.x, 0, velocity.z).move_toward(dir * speed, 9.0 * delta)
	velocity = Vector3(v.x, velocity.y, v.z)
	return false

func _open_door_ahead(dir: Vector3) -> bool:
	var from := global_position + Vector3.UP
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 1.0, Lib.DOOR)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit:
		return false
	var door := hit.collider as Door
	if door and not door.is_open:
		# closed doors buy the player a few seconds
		_door_wait = 1.6 if state == State.CHASE else 1.2
		play("attack", 1.0, 0.2)
		door.locked = false
		_pending_door = door
		_shout("door_close", 6.0)
		return true
	return false

var _pending_door: Door

func _physics_process(delta: float) -> void:
	if state == State.DORMANT or player == null:
		return
	_timer += delta
	_cooldown -= delta
	_scream_cd -= delta
	enraged = maxf(enraged - delta, 0.0)
	if not player.alive and state != State.ATTACK:
		velocity = Vector3.ZERO
		play("breathe")
		return
	if _door_wait > 0.0:
		_door_wait -= delta
		if _door_wait <= 0.4 and is_instance_valid(_pending_door):
			_pending_door.set_open(true, true)
			_pending_door = null
		velocity = Vector3.ZERO
		return

	_think -= delta
	if _think <= 0.0:
		_think = 0.12
		_sees = _can_see()
		lit = _in_beam()
	# the flashlight holds it back, but feeds its rage
	if lit and enraged <= 0.0:
		rage = minf(rage + delta / 3.2, 1.0)
		if rage >= 1.0 and state != State.ATTACK:
			rage = 0.0
			enraged = 6.0
			_last_known = player.global_position
			_set_state(State.SCREAM)
	else:
		rage = maxf(rage - delta / 7.0, 0.0)

	var dist := Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z).length()
	if _sees:
		_last_known = player.global_position
		if state in [State.PATROL, State.IDLE, State.INVESTIGATE, State.SEARCH]:
			_set_state(State.SCREAM if _scream_cd <= 0.0 else State.CHASE)
	if lit and state in [State.PATROL, State.IDLE]:
		_last_known = player.global_position
		state = State.INVESTIGATE
		_go(_last_known)
	if state == State.CHASE and dist < 1.6 and _cooldown <= 0.0 and _sees:
		_set_state(State.ATTACK)

	var slow := 0.3 if lit and enraged <= 0.0 else 1.0
	match state:
		State.PATROL:
			var speed := (1.15 + level * 0.15) * slow
			play("walk", speed / WALK_CLIP_SPEED)
			if _follow(speed, delta) or _timer > 22.0:
				_set_state(State.IDLE)
				var roll := randf()
				_turn_to = Vector3.ZERO
				if roll < 0.35:
					play("search")
				elif roll < 0.55:
					play("breathe")
				elif roll < 0.75:
					var side := 1.0 if randf() < 0.5 else -1.0
					_turn_to = Basis(Vector3.UP, side * 2.3) * global_basis.z
					play("turn_left" if side > 0 else "turn_right")
				else:
					play("idle")
		State.IDLE:
			velocity = Vector3.ZERO
			if _turn_to != Vector3.ZERO:
				_face(_turn_to, delta, 4.0)
			if _timer > (4.4 if current_clip().contains("search") else 2.4):
				_set_state(State.PATROL)
		State.INVESTIGATE:
			var speed := (1.9 + level * 0.25) * slow
			play("walk" if speed < 2.6 else "run", speed / (WALK_CLIP_SPEED if speed < 2.6 else RUN_CLIP_SPEED))
			if _follow(speed, delta) or _timer > 16.0:
				_search_left = 2
				state = State.SEARCH
				_timer = 0.0
				_path.clear()
		State.SEARCH:
			if _at < _path.size():
				play("walk", 1.3)
				_follow(1.4 * slow, delta)
				_timer = 0.0
			else:
				velocity = Vector3.ZERO
				play("search", 1.15)
				if _timer > 3.6:
					_timer = 0.0
					if _search_left > 0:
						_search_left -= 1
						_go(nav.random_point(_last_known, 1.5, 6.0))
					else:
						_set_state(State.PATROL)
		State.SCREAM:
			velocity = Vector3.ZERO
			_face(_last_known - global_position, delta)
			if _timer > 1.9:
				_set_state(State.CHASE)
		State.CHASE:
			_unseen = 0.0 if _sees else _unseen + delta
			var speed := (3.7 + level * 0.3 + (0.9 if enraged > 0.0 else 0.0)) * slow
			if speed > 2.4:
				play("run", speed / RUN_CLIP_SPEED, 0.25)
			else:
				play("walk", speed / WALK_CLIP_SPEED, 0.35)
			_repath -= delta
			if _repath <= 0.0:
				_repath = 0.35
				_go(player.global_position if _unseen < 1.5 else _last_known)
			if dist < 2.2 and _sees:
				var d := player.global_position - global_position
				d.y = 0
				_face(d, delta, 12.0)
				velocity = d.normalized() * speed if dist > 0.9 else Vector3.ZERO
			elif _follow(speed, delta) and _unseen > 1.5 or _unseen > 6.0:
				_search_left = 3
				state = State.SEARCH
				_timer = 0.0
				_path.clear()
		State.ATTACK:
			velocity = Vector3.ZERO
			_face(player.global_position - global_position, delta, 10.0)
			if not _hit_done and _timer > 0.55:
				_hit_done = true
				if dist < 2.1 and _sees:
					player.hurt(global_position)
			if _timer > 1.3:
				_cooldown = 1.6
				_set_state(State.CHASE)
				if player.alive and player.health < 2:
					# let the wounded player break away
					_door_wait = 1.3
					play("scream", 1.3)

	if not is_on_floor():
		velocity.y -= 11.0 * delta
	move_and_slide()

	_step_dist += Vector2(velocity.x, velocity.z).length() * delta
	if _step_dist > (1.9 if state == State.CHASE else 0.9):
		_step_dist = 0.0
		var inside := House.RECT.has_point(Vector2(global_position.x, global_position.z))
		Lib.play3d(get_parent(), global_position, "step_wood" if inside else "step_leaves", 6.0 if state == State.CHASE else 0.0, 7.0).pitch_scale = 0.7

	# unstick
	if state in [State.PATROL, State.INVESTIGATE, State.CHASE] and _door_wait <= 0.0:
		_stuck += delta
		if _stuck > 1.5:
			if global_position.distance_to(_last_pos) < 0.25 and _at < _path.size():
				global_position = nav.point(nav.nearest(global_position))
				_repath = 0.0
				if state == State.PATROL:
					_set_state(State.PATROL)
			_stuck = 0.0
			_last_pos = global_position
