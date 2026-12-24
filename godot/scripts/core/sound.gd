extends Node
## Sound 오토로드 — 효과음·배경음악·음소거.
## 소리 파일은 tools/build_sounds.py가 만든다. 모든 버튼은 여기서 한꺼번에 클릭음을 붙인다.

signal played(id: String)

const AUDIO_DIR := "res://assets/audio/"
const SFX_IDS := ["select", "hit", "super", "hurt", "heal", "catch", "resist", "encounter", "alarm", "win", "lose",
	"levelup", "evolve", "craft", "coin", "ult"]
const MUSIC_IDS := ["field", "garden", "battle"]
const SETTINGS_PATH := "user://settings.cfg"
const VOICES := 6
const SFX_DB := -8.0
const MUSIC_DB := -14.0
## 전체 공격처럼 같은 소리가 한꺼번에 겹치면 한 번만 낸다.
const REPEAT_GAP_MS := 40

## id → AudioStream. 프로젝트를 처음 불러올 때도 스크립트가 열리도록 preload 대신 실행할 때 읽는다.
var sfx: Dictionary = {}
var music: Dictionary = {}
var muted := false
var current_music := ""

var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _last_ms: Dictionary = {}
var _music_player: AudioStreamPlayer


func _ready() -> void:
	for id in SFX_IDS:
		sfx[id] = load(AUDIO_DIR + id + ".wav")
	for id in MUSIC_IDS:
		music[id] = load(AUDIO_DIR + "bgm_" + id + ".ogg")
		music[id].loop = true
	for i in range(VOICES):
		_voices.append(_make_player(SFX_DB))
	_music_player = _make_player(MUSIC_DB)
	load_settings()
	get_tree().node_added.connect(_on_node_added)
	GameState.town_discovered.connect(func(_id: String) -> void: play("win"))
	GameState.base_claimed.connect(func(_id: String) -> void: play("win"))


func _make_player(volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.volume_db = volume_db
	add_child(player)
	return player


func play(id: String) -> void:
	played.emit(id)
	var now := Time.get_ticks_msec()
	if now - int(_last_ms.get(id, -REPEAT_GAP_MS)) < REPEAT_GAP_MS:
		return
	_last_ms[id] = now
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % VOICES
	voice.stream = sfx[id]
	voice.play()


func play_music(id: String) -> void:
	if id == current_music:
		return
	current_music = id
	_music_player.stream = music[id]
	_music_player.play()


func set_muted(value: bool) -> void:
	_apply_mute(value)
	var cfg := ConfigFile.new()
	cfg.set_value("sound", "muted", value)
	cfg.save(SETTINGS_PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	_apply_mute(bool(cfg.get_value("sound", "muted", false)))


func _apply_mute(value: bool) -> void:
	muted = value
	AudioServer.set_bus_mute(0, value)


func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		node.pressed.connect(play.bind("select"))
