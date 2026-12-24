extends Node
## 소리 테스트 — 파일·음소거 저장·장면별 음악·게임 사건별 효과음.
## 실행: godot --headless --path godot res://tests/test_sound.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")
const MainPacked := preload("res://scenes/Main.tscn")
const BattlePacked := preload("res://scenes/battle/Battle.tscn")
const DefensePacked := preload("res://scenes/defense/Defense.tscn")
const GardenScript := preload("res://scripts/garden/garden.gd")
const FILES := ["user://save.json", "user://settings.cfg"]

var passed := 0
var failed := 0
var heard: Array[String] = []


func _ready() -> void:
	var backup := {}
	for path in FILES:
		if FileAccess.file_exists(path):
			backup[path] = FileAccess.get_file_as_string(path)
	Sound.played.connect(func(id: String) -> void: heard.append(id))
	_test_files()
	_test_mute_is_remembered()
	_test_buttons_click()
	_test_scene_music()
	_test_battle_sounds()
	_test_defense_sounds()
	_test_garden_craft()
	for path in FILES:
		if backup.has(path):
			FileAccess.open(path, FileAccess.WRITE).store_string(backup[path])
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s (heard %s)" % [label, heard])


func _setup(ids: Array, level: int = 5) -> void:
	GameState.new_game()
	GameState.started = true
	for id in ids:
		GameState.add_mon(BattleRules.make_mon(id, level))
	GameState.claim_base("gold")
	heard.clear()


func _test_files() -> void:
	for id in Sound.SFX_IDS:
		_check(Sound.sfx[id] is AudioStream, "file: %s" % id)
	for id in Sound.MUSIC_IDS:
		_check(Sound.music[id].loop, "file: music %s loops" % id)


func _test_mute_is_remembered() -> void:
	Sound.set_muted(true)
	_check(AudioServer.is_bus_mute(0), "mute: silences everything")
	AudioServer.set_bus_mute(0, false)
	Sound.load_settings()
	_check(Sound.muted and AudioServer.is_bus_mute(0), "mute: remembered after restart")
	var menu = load("res://scenes/ui/MenuDrawer.tscn").instantiate()
	add_child(menu)
	var btn: Button = menu.find_child("SoundButton", true, false)
	_check(btn != null and btn.text == "소리 꺼짐", "mute: menu shows the state")
	btn.pressed.emit()
	_check(not Sound.muted and btn.text == "소리 켜짐", "mute: menu button turns sound on")
	menu.free()


func _test_buttons_click() -> void:
	heard.clear()
	var btn := UiKit.make_button("x")
	add_child(btn)
	btn.pressed.emit()
	_check(heard == ["select"], "click: every button makes a sound")
	btn.free()


func _test_scene_music() -> void:
	_setup([1, 4])
	var main = MainPacked.instantiate()
	add_child(main)
	_check(Sound.current_music == "field", "music: world")
	main._on_world_garden_requested()
	_check(Sound.current_music == "garden", "music: garden")
	heard.clear()
	main._on_world_battle_requested("금빛마을")
	_check(Sound.current_music == "battle" and heard.has("encounter"), "music: battle")
	main._on_battle_finished({})
	_check(Sound.current_music == "field", "music: back to the world")
	heard.clear()
	main._on_world_defense_requested("gold")
	_check(Sound.current_music == "battle" and heard.has("alarm"), "music: defense")
	main.free()


func _battle(level: int) -> Control:
	_setup([1, 4], level)
	var b = BattlePacked.instantiate()
	b.zone = "금빛마을"
	add_child(b)
	b._begin_combat_phase()
	heard.clear()
	return b


func _test_battle_sounds() -> void:
	var b := _battle(5)
	b._play_hit_feedback([], "bolt", false)
	b._play_hit_feedback([], "bolt", true)
	b._apply_enemy_hit(b.enemies[0], b.allies[0], 10.0, "neutral")
	_check(heard == ["hit", "super", "hurt"], "battle: hit sounds")
	heard.clear()
	b.party_gauge = b._gauge_max()
	b._fire_ult_all()
	_check(heard.has("ult"), "battle: ultimate")
	b.free()

	b = _battle(5)
	for e in b.enemies:
		e["mon"]["hp"] = 0
	GameState.party[0]["exp"] = 0
	GameState.party[1]["exp"] = 0
	b._check_battle_outcome()
	_check(heard == ["win"], "battle: win")
	b.free()

	b = _battle(5)
	for e in b.enemies:
		e["mon"]["hp"] = 0
	GameState.party[0]["exp"] = int(GameState.party[0]["nextExp"])
	b._check_battle_outcome()
	_check(heard == ["levelup"], "battle: level up replaces the win sound")
	b.free()

	b = _battle(5)
	for a in b.allies:
		a["mon"]["hp"] = 0
	b._check_battle_outcome()
	_check(heard == ["lose"], "battle: lose")
	b.free()

	var results := {}
	for i in range(60):
		b = _battle(5)
		b.current_side = "ally"
		b.current_idx = 0
		b.current_unit = b.allies[0]
		b.phase = "ball_select"
		b.enemies[0]["mon"]["hp"] = 1
		b._throw_ball_at(0)
		if not heard.is_empty():
			results[heard[0]] = true
		b.free()
	_check(results.has("catch") and results.has("resist"), "battle: catch and resist")


func _test_defense_sounds() -> void:
	_setup([1, 4])
	var d = DefensePacked.instantiate()
	add_child(d)
	d.set_process(false)
	heard.clear()
	d._remove_enemy_at(0, true)
	_check(heard == ["hit"], "defense: raider down")
	d.enemies[0]["x"] = d.CORE_X
	d.enemies[0]["y"] = d.CORE_Y
	d._process(0.01)
	_check(heard.has("hurt"), "defense: core damaged")
	heard.clear()
	d._finish_win()
	_check(heard == ["win"], "defense: win")
	d.free()
	d = DefensePacked.instantiate()
	add_child(d)
	d.set_process(false)
	heard.clear()
	d._finish_lose()
	_check(heard == ["lose"], "defense: lose")
	d.free()


func _test_garden_craft() -> void:
	_setup([1])
	GameState.garden["stock"] = {"ore": 10, "wood": 10, "ingot": 0}
	var g = GardenScript.new()
	add_child(g)
	g.set_process(false)
	g._craft("head", "C")
	g._craft("head", "C")
	_check(heard == ["craft"], "garden: only a finished craft sounds")
	g.free()
