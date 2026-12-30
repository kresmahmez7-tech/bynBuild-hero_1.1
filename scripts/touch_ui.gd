class_name TouchUI
extends Control
## Virtual stick (bottom left), look area (right) and large buttons. Handles many
## fingers at once; the mouse acts as one more finger on desktop.

var player: Player
var game: Node

const MOUSE_ID := 100
var _stick_finger := -1
var _look_finger := -1
var _stick_origin := Vector2.ZERO
var _stick := Vector2.ZERO
var _held := {}
var _buttons := {}
var _u := 1.0

const LABELS := {"interact": "تفاعل", "jump": "قفز", "crouch": "انحناء", "run": "جري", "light": "كشاف", "tool": "رمي", "pause": "II"}
const KEYS := {"interact": "E", "jump": "Space", "crouch": "C", "run": "Shift", "light": "F", "tool": "Q", "pause": "Esc"}

var show_keys := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	show_keys = not DisplayServer.is_touchscreen_available()

func radius_stick() -> float:
	return 92.0 * _u

## Button name -> [centre, radius], anchored to the screen corners.
func layout() -> Dictionary:
	var s := size
	_u = Settings.button_scale
	if s.x < s.y:
		_u *= 0.92
	var br := s - Vector2(26, 26)
	return {
		"interact": [br + Vector2(-70, -72) * _u, 66.0 * _u],
		"run": [br + Vector2(-212, -58) * _u, 54.0 * _u],
		"jump": [br + Vector2(-60, -218) * _u, 54.0 * _u],
		"crouch": [br + Vector2(-186, -184) * _u, 50.0 * _u],
		"light": [br + Vector2(-58, -340) * _u, 46.0 * _u],
		"tool": [br + Vector2(-174, -304) * _u, 46.0 * _u],
		"pause": [Vector2(s.x - 52, 52), 30.0],
	}

func release_all() -> void:
	_stick_finger = -1
	_look_finger = -1
	_held.clear()
	_set_stick(Vector2.ZERO)
	Input.action_release("jump")

func _local(p: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * p

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or get_tree().paused:
		return
	if event is InputEventScreenTouch:
		var t: InputEventScreenTouch = event
		show_keys = false
		if t.pressed:
			_down(t.index, _local(t.position))
		else:
			_up(t.index)
	elif event is InputEventScreenDrag:
		var d: InputEventScreenDrag = event
		_move(d.index, _local(d.position), d.relative)
	elif event.device != InputEvent.DEVICE_ID_EMULATION and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var b: InputEventMouseButton = event
			if b.pressed:
				_down(MOUSE_ID, _local(b.position))
			else:
				_up(MOUSE_ID)
		elif event is InputEventMouseMotion:
			var m: InputEventMouseMotion = event
			_move(MOUSE_ID, _local(m.position), m.relative)

func _down(id: int, p: Vector2) -> void:
	_buttons = layout()
	for key: String in _buttons:
		var b: Array = _buttons[key]
		if p.distance_to(b[0]) <= b[1] * 1.12:
			_held[id] = key
			_press(key)
			# the finger that presses a button can still drag to look
			return
	if p.x < size.x * 0.45 and p.y > size.y * 0.3 and _stick_finger == -1:
		_stick_finger = id
		_stick_origin = p.clamp(Vector2(radius_stick() + 12, radius_stick() + 12), size - Vector2(radius_stick() + 12, radius_stick() + 12))
		_set_stick((p - _stick_origin).limit_length(radius_stick()))
	elif _look_finger == -1:
		_look_finger = id

func _move(id: int, p: Vector2, relative: Vector2) -> void:
	if id == _stick_finger:
		_set_stick((p - _stick_origin).limit_length(radius_stick()))
	elif id == _look_finger or (_held.has(id) and _held[id] != "pause"):
		if player:
			player.look(relative)

func _up(id: int) -> void:
	if id == _stick_finger:
		_stick_finger = -1
		_set_stick(Vector2.ZERO)
	if id == _look_finger:
		_look_finger = -1
	if _held.has(id):
		if _held[id] == "jump":
			Input.action_release("jump")
		_held.erase(id)

func _press(key: String) -> void:
	if key == "pause":
		game.toggle_pause()
		return
	if player == null or player.frozen or not player.alive:
		return
	match key:
		"interact": player.use_focus()
		"jump": Input.action_press("jump")
		"crouch": player.toggle_crouch()
		"run": player.toggle_run()
		"light": player.toggle_flashlight()
		"tool": player.throw_bottle()
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(18)

func _set_stick(v: Vector2) -> void:
	_stick = v
	var n := v / radius_stick()
	var pairs := {"move_left": -n.x, "move_right": n.x, "move_up": -n.y, "move_down": n.y}
	for action: String in pairs:
		var strength: float = pairs[action]
		if strength > 0.12:
			Input.action_press(action, minf(strength * 1.15, 1.0))
		elif Input.is_action_pressed(action) and (_stick_finger != -1 or v == Vector2.ZERO):
			Input.action_release(action)

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	if player == null:
		return
	_buttons = layout()
	var font := get_theme_default_font()
	var r := radius_stick()
	var home := Vector2(r + 44, size.y - r - 40)
	var origin := _stick_origin if _stick_finger != -1 else home
	var a := 0.55 if _stick_finger != -1 else 0.3
	draw_circle(origin, r, Color(0, 0, 0, 0.25))
	draw_arc(origin, r, 0, TAU, 48, Color(0.85, 0.88, 0.95, a), 3.0, true)
	draw_circle(origin + _stick, r * 0.4, Color(0.85, 0.88, 0.95, a * 0.8))
	for key: String in _buttons:
		var b: Array = _buttons[key]
		var c: Vector2 = b[0]
		var br: float = b[1]
		var on: bool = _held.values().has(key) or (key == "run" and player.run_toggle) or (key == "crouch" and player.crouch_toggle) or (key == "light" and player.light_on)
		var usable := not (key == "interact" and player.focus == null)
		draw_circle(c, br, Color(0.75, 0.16, 0.1, 0.55) if on else Color(0, 0, 0, 0.38))
		draw_arc(c, br, 0, TAU, 40, Color(0.9, 0.9, 0.95, 0.75 if usable else 0.28), 2.5, true)
		var text: String = LABELS[key]
		if key == "tool":
			text = "رمي %d" % player.bottles
		var fs := int(br * 0.42) if key != "pause" else 24
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-w * 0.5, fs * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95 if usable else 0.4))
		if show_keys and key != "pause":
			var kw := font.get_string_size(KEYS[key], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(font, c + Vector2(-kw * 0.5, br - 9), KEYS[key], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.85, 0.5, 0.8))
