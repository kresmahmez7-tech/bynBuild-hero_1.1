extends Node
## Autoload "Settings": graphics and control options, saved to user://.

signal changed

const PATH := "user://nightmare.cfg"
## 0 low, 1 medium, 2 high
var quality := 1
var sensitivity := 1.0
var volume := 0.9
var button_scale := 1.0
var show_fps := false
var auto_resolution := true

func _ready() -> void:
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		quality = 0
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		quality = clampi(int(cfg.get_value("s", "quality", quality)), 0, 2)
		sensitivity = float(cfg.get_value("s", "sensitivity", sensitivity))
		volume = float(cfg.get_value("s", "volume", volume))
		button_scale = float(cfg.get_value("s", "button_scale", button_scale))
		show_fps = bool(cfg.get_value("s", "show_fps", show_fps))
		auto_resolution = bool(cfg.get_value("s", "auto_resolution", auto_resolution))
	_apply_volume()

func save_and_apply() -> void:
	var cfg := ConfigFile.new()
	for key: String in ["quality", "sensitivity", "volume", "button_scale", "show_fps", "auto_resolution"]:
		cfg.set_value("s", key, get(key))
	cfg.save(PATH)
	_apply_volume()
	changed.emit()

func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.001)))

func base_render_scale() -> float:
	return [0.65, 0.85, 1.0][quality]
