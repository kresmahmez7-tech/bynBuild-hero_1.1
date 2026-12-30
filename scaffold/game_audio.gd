extends Node
## Pool of one-shot sound players. Optional: any AudioStreamPlayer works too.
##   GameAudio.play(preload("res://hit.wav"))
##   GameAudio.play(hit, -6.0, &"SFX")
## Browsers stay silent until the first click, tap or key; the engine resumes
## audio on that input by itself.

const POOL_SIZE := 8
var _players: Array[AudioStreamPlayer] = []

func _ready() -> void:
    for _i in POOL_SIZE:
        var p := AudioStreamPlayer.new()
        add_child(p)
        _players.append(p)

## Older games call this on the first input. It is no longer needed.
func unlock() -> void:
    pass

func play(stream: AudioStream, volume_db: float = 0.0, bus: StringName = &"Master") -> void:
    if stream == null:
        return
    var player := _players[0]
    for candidate in _players:
        if not candidate.playing:
            player = candidate
            break
    player.stream = stream
    player.volume_db = volume_db
    player.bus = bus
    player.play()
