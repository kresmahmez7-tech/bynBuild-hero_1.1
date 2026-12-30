extends Node
## Game flow: loading, menu, play, pause, win, lose. Builds the whole world.

enum Phase { LOADING, MENU, PLAYING, PAUSED, DEAD, WON }

const RED := Color(0.62, 0.06, 0.04)

var phase := Phase.LOADING
var world: Node3D
var house: House
var outdoors: Outdoors
var generator: Generator
var player: Player
var monster: Monster
var nav := Nav.new()
var env := Environment.new()
var moon := DirectionalLight3D.new()
var play_time := 0.0

var _ui := CanvasLayer.new()
var _root := Control.new()
var _touch := TouchUI.new()
var _fx: ColorRect
var _objective := Label.new()
var _prompt := Label.new()
var _message := Label.new()
var _fps := Label.new()
var _bars: Control
var _panel: Control
var _rotate := Label.new()
var _ambience := AudioStreamPlayer.new()
var _heart := AudioStreamPlayer.new()
var _message_time := 0.0
var _creak := 14.0
var _spawn_in := 40.0
var _fps_time := 0.0
var _render_scale := 1.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	_build_ui()
	get_window().size_changed.connect(_fit_window)
	_fit_window()
	Settings.changed.connect(_apply_quality)
	_show_loading(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	await _build_world()
	phase = Phase.MENU
	_show_menu()
	if Settings.has_meta("restart"):
		Settings.remove_meta("restart")
		start_game()

# --- world -------------------------------------------------------------------
func _build_world() -> void:
	world = Node3D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	_environment()
	outdoors = Outdoors.new()
	world.add_child(outdoors)
	_show_loading(0.2)
	await get_tree().process_frame
	house = House.new()
	world.add_child(house)
	_show_loading(0.35)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	await nav.build(get_tree(), world.get_world_3d(), func(k: float) -> void: _show_loading(0.35 + k * 0.6))
	generator = Generator.new()
	generator.position = Outdoors.GENERATOR_POS
	generator.rotation.y = 0.9
	world.add_child(generator)
	generator.powered.connect(_on_powered)
	player = Player.new()
	player.position = Outdoors.START
	world.add_child(player)
	player.set_view(0.0, 0.04)
	player.message.connect(say)
	player.stats_changed.connect(_update_objective)
	player.died.connect(_on_died)
	monster = Monster.new()
	monster.player = player
	monster.nav = nav
	world.add_child(monster)
	player.noise.connect(monster.hear)
	monster.caught_sight.connect(func() -> void: say("لقد رآك... اهرب!"))
	_touch.player = player
	_place_items()
	_apply_quality()

func _environment() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.44, 0.62)
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.055, 0.075, 0.11)
	env.fog_density = 0.034
	env.fog_sky_affect = 0.35
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	moon.rotation_degrees = Vector3(-42, 32, 0)
	moon.light_color = Color(0.55, 0.68, 1.0)
	moon.light_energy = 0.55
	moon.light_cull_mask = 1
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	moon.directional_shadow_max_distance = 34.0
	world.add_child(moon)

func _place_items() -> void:
	var rooms: Array = house.spots.keys()
	var at := {}
	for r: String in rooms:
		var p: Vector3 = house.spots[r]
		if house.imported:
			var c := nav.nearest(p)
			p = nav.point(c) + Vector3.UP * 0.9
		at[r] = p
	if house.imported:
		var names: Array = at.keys()
		_item("fuse", at[names[0]])
		_item("fuse", at[names[1]])
		_item("battery", at[names[2]])
		_item("bottle", at[names[3]])
		_item("battery", at[names[4]])
	else:
		# one fuse behind the locked door, one elsewhere; the key in a third room
		_item("fuse", at["bedroom"])
		var others := ["dining", "study", "storage", "kitchen"]
		others.shuffle()
		_item("fuse", at[others[0]])
		_item("key", at[others[1]])
		_item("battery", at[others[2]])
		_item("bottle", at[others[3]])
		_item("battery", at["living"] + Vector3(0.45, 0, 0))
		_item("bottle", at["bedroom"] + Vector3(2.0, -0.5, 1.0))
	_item("fuse", Outdoors.CAMP + Vector3(0, 1.0, 0.5))
	_item("battery", Outdoors.CAMP + Vector3(0.5, 0.95, 0.4))
	_item("bottle", Outdoors.CAMP + Vector3(-0.5, 0.95, 0.6))
	_item("bottle", Vector3(1.2, 0.6, 12.0))

func _item(kind: String, p: Vector3) -> void:
	var it := Item.make(kind)
	it.position = p
	world.add_child(it)

func _apply_quality() -> void:
	var q := Settings.quality
	_render_scale = Settings.base_render_scale()
	get_viewport().scaling_3d_scale = _render_scale
	get_viewport().msaa_3d = Viewport.MSAA_2X if q == 2 else Viewport.MSAA_DISABLED
	env.glow_enabled = q >= 1
	moon.shadow_enabled = q == 2
	RenderingServer.directional_shadow_atlas_set_size(2048 if q == 2 else 1024, true)
	if player:
		player.flashlight.shadow_enabled = q >= 1
		player.camera.far = [70.0, 95.0, 120.0][q]
	if outdoors:
		for g: MultiMeshInstance3D in outdoors.grass:
			g.visible = true
			g.visibility_range_end = [16.0, 26.0, 36.0][q]
	env.fog_density = [0.04, 0.034, 0.03][q]
	Lib.set_detail(q > 0)
	if house:
		for i in house.lamps.size():
			house.lamps[i].visible = q > 0 or i < 2

# --- flow ----------------------------------------------------------------------
func start_game() -> void:
	if phase != Phase.MENU:
		return
	phase = Phase.PLAYING
	_clear_panel()
	_touch.show()
	_bars.show()
	player.frozen = false
	_ambience.play()
	_update_objective()
	say("اجمع 3 صمامات وشغّل المولّد لتفتح البوابة.\nالبيت المهجور أمامك...", 7.0)
	if DisplayServer.is_touchscreen_available():
		if OS.has_feature("web"):
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func toggle_pause() -> void:
	if phase == Phase.PLAYING:
		phase = Phase.PAUSED
		get_tree().paused = true
		_touch.release_all()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_show_pause()
	elif phase == Phase.PAUSED:
		phase = Phase.PLAYING
		get_tree().paused = false
		_clear_panel()
		if not DisplayServer.is_touchscreen_available():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func restart() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_touch.release_all()
	Settings.set_meta("restart", true)
	get_tree().reload_current_scene()

func _on_powered() -> void:
	outdoors.open_gate()
	say("المولّد يعمل! البوابة تنفتح — اهرب!", 6.0)
	monster.level = 4
	monster.hear(generator.global_position, 500.0)

func _on_died() -> void:
	phase = Phase.DEAD
	_touch.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_touch.release_all()
	Lib.play2d(self, "jumpscare", 2.0)
	# the face, right in front of the camera
	var cam := player.camera
	var fwd := -cam.global_basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	player.set_view(player.rotation.y, 0.12)
	player.light_on = true
	player.flashlight.visible = true
	player.battery = 0.19
	player.fill.light_energy = 0.0
	monster.process_mode = Node.PROCESS_MODE_DISABLED
	monster.global_position = player.global_position + fwd * 1.0 - Vector3.UP * 0.25
	monster.rotation.y = atan2(-fwd.x, -fwd.z)
	monster.process_mode = Node.PROCESS_MODE_ALWAYS
	monster.set_physics_process(false)
	monster.play("scream", 1.3, 0.05)
	await get_tree().create_timer(1.7).timeout
	_show_end(false)

func _win() -> void:
	phase = Phase.WON
	player.frozen = true
	_touch.hide()
	_touch.release_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	monster.process_mode = Node.PROCESS_MODE_DISABLED
	_show_end(true)

func say(text: String, seconds := 3.5) -> void:
	_message.text = text
	_message_time = seconds

func _update_objective() -> void:
	if generator == null:
		return
	var t := "الهدف: الصمامات %d/3" % (generator.installed + player.fuses)
	if generator.on:
		t = "اهرب من البوابة!"
	elif player.fuses > 0:
		t += " — ركّبها في المولّد (%d)" % player.fuses
	elif house.locked_door and house.locked_door.locked and player.has_key:
		t += " — معك المفتاح"
	_objective.text = t
	monster.level = maxi(monster.level, generator.installed + player.fuses)

func _process(delta: float) -> void:
	if phase == Phase.PAUSED or phase == Phase.LOADING:
		return
	if phase == Phase.PLAYING:
		play_time += delta
		_spawn_in -= delta
		if monster.state == Monster.State.DORMANT and (_spawn_in <= 0.0 or player.fuses + generator.installed > 0 or (play_time > 8.0 and House.RECT.has_point(Vector2(player.position.x, player.position.z)))):
			_spawn_monster()
		if generator.on and player.position.distance_to(Outdoors.GATE_POS) < 6.0 and player.position.x < Outdoors.GATE_POS.x - 0.8:
			_win()
		_creak -= delta
		if _creak <= 0.0:
			_creak = randf_range(14.0, 30.0)
			var p := player.position + Vector3(randf_range(-9, 9), 2.5, randf_range(-9, 9))
			if House.RECT.has_point(Vector2(player.position.x, player.position.z)):
				Lib.play3d(world, p, "house_creak", 2.0, 8.0)
		# fail-safe
		if player.position.y < -5.0:
			player.position = Outdoors.START
		_prompt.text = ""
		if player.focus and is_instance_valid(player.focus):
			_prompt.text = player.focus.prompt(player)
		if Input.is_action_just_pressed("pause"):
			toggle_pause()
	_feedback(delta)

func _spawn_monster() -> void:
	var at := Vector3(-18, 0, -24)
	for i in 30:
		var p := nav.random_point(player.position, 18.0, 30.0)
		if not House.RECT.grow(1.0).has_point(Vector2(p.x, p.z)):
			at = p
			break
	monster.activate(at)
	Lib.play3d(world, at + Vector3.UP * 2.0, "scream", 6.0, 20.0)
	say("هناك شيء ما في الغابة...")

func _feedback(delta: float) -> void:
	_message_time -= delta
	_message.visible = _message_time > 0.0
	_message.modulate.a = clampf(_message_time, 0.0, 1.0)
	if monster == null or player == null:
		return
	var danger := 0.0
	if monster.state != Monster.State.DORMANT and phase == Phase.PLAYING:
		var d := monster.global_position.distance_to(player.global_position)
		danger = clampf(1.0 - (d - 2.0) / 16.0, 0.0, 1.0)
		if monster.state in [Monster.State.CHASE, Monster.State.SCREAM, Monster.State.ATTACK]:
			danger = maxf(danger, 0.65)
	if danger > 0.15:
		if not _heart.playing:
			_heart.play()
		_heart.volume_db = linear_to_db(clampf(danger, 0.05, 1.0))
		_heart.pitch_scale = 0.85 + danger * 0.6
	elif _heart.playing:
		_heart.stop()
	var mat := _fx.material as ShaderMaterial
	mat.set_shader_parameter("danger", danger)
	mat.set_shader_parameter("hurt", 1.0 if player.health < 2 else 0.0)
	_bars.queue_redraw()
	_fps.visible = Settings.show_fps
	_fps_time += delta
	if _fps_time > 2.0:
		_fps_time = 0.0
		var fps := Engine.get_frames_per_second()
		_fps.text = "FPS %d  ×%.2f" % [fps, _render_scale]
		# dynamic resolution for weak phones
		if Settings.auto_resolution and phase == Phase.PLAYING and play_time > 4.0:
			if fps < 34.0:
				_render_scale = maxf(_render_scale - 0.1, 0.45)
			elif fps > 55.0:
				_render_scale = minf(_render_scale + 0.05, Settings.base_render_scale())
			get_viewport().scaling_3d_scale = _render_scale

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if phase in [Phase.PLAYING, Phase.PAUSED]:
			toggle_pause()
		else:
			get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if phase == Phase.PLAYING:
			toggle_pause.call_deferred()

func _unhandled_input(event: InputEvent) -> void:
	if phase == Phase.PLAYING and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not DisplayServer.is_touchscreen_available():
		if event is InputEventKey and (event as InputEventKey).pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif phase == Phase.PLAYING and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event is InputEventMouseButton:
		var b: InputEventMouseButton = event
		if b.pressed and b.button_index == MOUSE_BUTTON_LEFT:
			player.use_focus()
	elif phase == Phase.PAUSED and event.is_action_pressed("pause"):
		toggle_pause()

# --- interface ---------------------------------------------------------------
func _fit_window() -> void:
	var s := get_window().size
	var portrait := s.y > s.x
	get_window().content_scale_factor = 1.85 if portrait else 1.0
	_rotate.visible = portrait

func _label(size_: int, color := Color(0.93, 0.91, 0.87)) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size_)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 7)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _place(c: Control, anchor: Rect2, offset: Rect2) -> void:
	_root.add_child(c)
	c.anchor_left = anchor.position.x
	c.anchor_top = anchor.position.y
	c.anchor_right = anchor.end.x
	c.anchor_bottom = anchor.end.y
	c.offset_left = offset.position.x
	c.offset_top = offset.position.y
	c.offset_right = offset.end.x
	c.offset_bottom = offset.end.y

func _build_ui() -> void:
	add_child(_ui)
	_fx = ColorRect.new()
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = load("res://shaders/vignette.gdshader")
	_fx.material = fm
	_ui.add_child(_fx)
	_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars = Control.new()
	_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_bars, Rect2(0, 0, 0, 0), Rect2(22, 20, 220, 80))
	_bars.draw.connect(_draw_bars)
	_bars.hide()
	var obj := _objective
	obj.add_theme_font_size_override("font_size", 22)
	obj.add_theme_color_override("font_outline_color", Color.BLACK)
	obj.add_theme_constant_override("outline_size", 7)
	obj.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	obj.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place(obj, Rect2(1, 0, 0, 0), Rect2(-430, 34, 340, 70))
	_message = _label(26)
	_place(_message, Rect2(0, 0, 1, 0), Rect2(40, 108, -80, 90))
	_prompt = _label(24, Color(1, 0.86, 0.55))
	_place(_prompt, Rect2(0, 0.5, 1, 0), Rect2(40, 34, -80, 40))
	var dot := ColorRect.new()
	dot.color = Color(1, 1, 1, 0.55)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(dot, Rect2(0.5, 0.5, 0, 0), Rect2(-2, -2, 4, 4))
	_root.add_child(_touch)
	_touch.game = self
	_touch.hide()
	_fps = _label(16)
	_place(_fps, Rect2(0.5, 0, 0, 0), Rect2(-100, 6, 200, 22))
	_rotate = _label(17, Color(1, 0.8, 0.45))
	_rotate.text = "⟳ أدر الهاتف بالعرض للعبة أفضل"
	_place(_rotate, Rect2(0, 0, 1, 0), Rect2(10, 250, -20, 30))
	_rotate.hide()
	add_child(_ambience)
	_ambience.stream = Lib.sound("ambience")
	_ambience.volume_db = -7.0
	_ambience.bus = &"Music"
	add_child(_heart)
	_heart.stream = Lib.sound("heartbeat")
	_heart.bus = &"SFX"

func _draw_bars() -> void:
	if player == null:
		return
	var font := _bars.get_theme_default_font()
	var rows := [["البطارية", player.battery, Color(0.95, 0.85, 0.4)], ["اللياقة", player.stamina, Color(0.55, 0.8, 0.95)], ["الصحة", player.health / 2.0, Color(0.85, 0.15, 0.1)]]
	if monster.rage > 0.02 or monster.enraged > 0.0:
		rows.append(["غضب الوحش", 1.0 if monster.enraged > 0.0 else monster.rage, Color(1.0, 0.3, 0.05)])
	var y := 0.0
	for row: Array in rows:
		_bars.draw_rect(Rect2(0, y, 130, 10), Color(0, 0, 0, 0.55))
		_bars.draw_rect(Rect2(0, y, 130 * clampf(row[1], 0, 1), 10), row[2])
		_bars.draw_string(font, Vector2(140, y + 11), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.85))
		y += 19.0

func _clear_panel() -> void:
	if _panel:
		_panel.queue_free()
		_panel = null

func _new_panel(dim: float) -> VBoxContainer:
	_clear_panel()
	var back := ColorRect.new()
	back.color = Color(0.0, 0.005, 0.01, dim)
	_root.add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	back.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var centre := CenterContainer.new()
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(centre)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size.x = 520
	centre.add_child(box)
	_panel = back
	return box

func _button(box: Control, text: String, action: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 58)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 26)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var s := StyleBoxFlat.new()
		s.bg_color = RED if primary else Color(0.1, 0.11, 0.13, 0.95)
		if state == "hover":
			s.bg_color = s.bg_color.lightened(0.12)
		if state == "pressed":
			s.bg_color = s.bg_color.darkened(0.3)
		s.set_corner_radius_all(4)
		s.set_border_width_all(2)
		s.border_color = Color(0.85, 0.3, 0.25) if primary else Color(0.4, 0.42, 0.45)
		if state == "focus":
			s.draw_center = false
			s.border_color = Color(1, 0.9, 0.8)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(action)
	box.add_child(b)
	return b

func _title(box: Control, text: String, size_: int, color: Color) -> void:
	var l := _label(size_, color)
	l.text = text
	l.custom_minimum_size.x = 480
	if size_ > 40:
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(l)

var _loading_label: Label

func _show_loading(k: float) -> void:
	if _loading_label == null:
		var box := _new_panel(1.0)
		_title(box, "NIGHTMARE", 72, Color(0.75, 0.08, 0.05))
		_loading_label = _label(24)
		_loading_label.custom_minimum_size.x = 480
		box.add_child(_loading_label)
	_loading_label.text = "جارٍ بناء الغابة... %d%%" % int(k * 100)

func _show_menu() -> void:
	_loading_label = null
	var box := _new_panel(0.42)
	_title(box, "NIGHTMARE", 80, Color(0.8, 0.07, 0.04))
	_title(box, "شيء ما يسكن الغابة. الضوء يُجمّده... ويُغضبه.", 24, Color(0.85, 0.85, 0.9))
	var start := _button(box, "ابدأ اللعب", start_game, true)
	_button(box, "الإعدادات", _show_settings.bind(false))
	_title(box, "يسار: عصا الحركة  •  يمين: اسحب للنظر\nلوحة المفاتيح: WASD + الفأرة، Shift، Space، C، F، E، Q، Esc", 17, Color(0.7, 0.72, 0.76))
	var missing := []
	if monster.using_placeholder:
		missing.append("الوحش")
	if not house.imported:
		missing.append("البيت")
	if not outdoors.has_soviet:
		missing.append("soviet")
	if not missing.is_empty():
		_title(box, "نسخة بعناصر مؤقتة (لم تُستلم الملفات الأصلية بعد): " + "، ".join(missing), 15, Color(0.9, 0.7, 0.35))
	start.grab_focus()

func _show_pause() -> void:
	var box := _new_panel(0.75)
	_title(box, "إيقاف مؤقت", 46, Color(0.93, 0.9, 0.85))
	_button(box, "متابعة", toggle_pause, true).grab_focus()
	_button(box, "الإعدادات", _show_settings.bind(true))
	_button(box, "إعادة من البداية", restart)

func _show_settings(from_pause: bool) -> void:
	var box := _new_panel(0.85)
	_title(box, "الإعدادات", 40, Color(0.93, 0.9, 0.85))
	var names := ["منخفضة", "متوسطة", "عالية"]
	var cycle: Button
	cycle = _button(box, "جودة الرسوم: " + names[Settings.quality], func() -> void:
		Settings.quality = (Settings.quality + 1) % 3
		Settings.save_and_apply()
		cycle.text = "جودة الرسوم: " + names[Settings.quality])
	cycle.grab_focus()
	for row: Array in [["حساسية النظر", "sensitivity", 0.3, 2.5], ["مستوى الصوت", "volume", 0.0, 1.0], ["حجم أزرار اللمس", "button_scale", 0.75, 1.3]]:
		_title(box, row[0], 20, Color(0.8, 0.8, 0.85))
		var s := HSlider.new()
		s.min_value = row[2]
		s.max_value = row[3]
		s.step = 0.05
		s.value = Settings.get(row[1])
		s.custom_minimum_size = Vector2(340, 34)
		s.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		s.value_changed.connect(func(v: float) -> void:
			Settings.set(row[1], v)
			Settings.save_and_apply())
		box.add_child(s)
	for row: Array in [["دقة تلقائية للأجهزة الضعيفة", "auto_resolution"], ["إظهار FPS", "show_fps"]]:
		var c := CheckButton.new()
		c.text = row[0]
		c.button_pressed = Settings.get(row[1])
		c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		c.toggled.connect(func(v: bool) -> void:
			Settings.set(row[1], v)
			Settings.save_and_apply())
		box.add_child(c)
	_button(box, "رجوع", func() -> void:
		if from_pause:
			_show_pause()
		else:
			_show_menu(), true)

func _show_end(won: bool) -> void:
	var box := _new_panel(0.78 if won else 0.82)
	if won:
		_title(box, "نجوت!", 80, Color(0.6, 0.9, 0.7))
		_title(box, "خرجت من الغابة بعد %d:%02d" % [floori(play_time / 60.0), int(play_time) % 60], 26, Color(0.9, 0.9, 0.9))
	else:
		_title(box, "أمسك بك", 80, Color(0.8, 0.06, 0.03))
		_title(box, "نصيحة: أطفئ الكشاف وانحنِ لتختفي، وارمِ الزجاجات لإبعاده.", 22, Color(0.85, 0.82, 0.8))
	_button(box, "العب من جديد", restart, true).grab_focus()
