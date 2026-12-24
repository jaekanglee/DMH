extends Node
## 희귀 색 몬스터 테스트 — 출현 확률·포획·진화·저장·도감·화면 표시.
## 실행: godot --headless --path godot res://tests/test_rare.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")
const BattlePacked := preload("res://scenes/battle/Battle.tscn")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const GardenScript := preload("res://scripts/garden/garden.gd")
const SAVE_PATH := "user://save.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_every_species_has_art()
	_test_chance()
	_test_catch_keeps_color()
	_test_evolve_keeps_color()
	_test_screens_use_rare_art()
	_test_dex()
	if had_save:
		FileAccess.open(SAVE_PATH, FileAccess.WRITE).store_string(save_text)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _setup(ids: Array, rare: bool = false, level: int = 5) -> void:
	GameState.new_game()
	GameState.started = true
	GameState.claim_base("gold")
	for id in ids:
		var mon := BattleRules.make_mon(id, level)
		mon["rare"] = rare
		GameState.add_mon(mon)


func _uses(root: Node, tex: Texture2D) -> bool:
	return root.find_children("*", "", true, false).any(func(n: Node) -> bool: return (n is TextureRect or n is Sprite2D) and n.texture == tex)


func _test_every_species_has_art() -> void:
	for id in GameData.species:
		var plain := UiKit.load_species_texture(int(id))
		var rare := UiKit.load_species_texture(int(id), true)
		_check(rare != null and rare != plain and rare.get_size() == plain.get_size(), "%s: rare art" % id)


func _test_chance() -> void:
	seed(11)
	var n := 0
	for i in range(20000):
		n += 1 if BattleRules.roll_rare() else 0
	_check(n > 130 and n < 270, "chance: about 1%% (got %d/20000)" % n)
	_check(not BattleRules.make_mon(1, 5).get("rare", false), "chance: starters and rewards are plain")


func _battle(enemy_rare: bool) -> Control:
	var b = BattlePacked.instantiate()
	b.zone = "금빛마을"
	add_child(b)
	b.enemies[0]["mon"]["rare"] = enemy_rare
	b._spawn_enemy_views(b.enemies.size())
	b._refresh_ui()
	return b


func _test_catch_keeps_color() -> void:
	_setup([1, 4])
	var tries := 0
	while GameState.party.size() < 3 and tries < 40:
		tries += 1
		GameState.bag["ball"] = 5
		var b := _battle(true)
		b._begin_combat_phase()
		b.current_side = "ally"
		b.current_idx = 0
		b.current_unit = b.allies[0]
		b.phase = "ball_select"
		b.enemies[0]["mon"]["hp"] = 1
		b._throw_ball_at(0)
		b.free()
	var id := int(GameState.party[2]["speciesId"])
	_check(GameState.party[2]["rare"], "catch: keeps the color")
	_check(GameState.dex["rare"].has(str(id)), "catch: recorded in the dex")
	GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
	_check(GameState.party[2]["rare"] and GameState.dex_has_rare(id), "catch: saved")
	GameState.from_dict({"dex": {"seen": {}, "caught": {}}})
	_check(not GameState.dex_has_rare(id), "old save: no rare records")


func _test_evolve_keeps_color() -> void:
	_setup([5], true, 7)
	GameState.evolve_mon(0)
	_check(int(GameState.party[0]["speciesId"]) == 7 and GameState.party[0]["rare"], "evolve: keeps the color")
	_check(GameState.dex_has_rare(7), "evolve: new form recorded")


func _test_screens_use_rare_art() -> void:
	_setup([1, 4], true)
	var tex := UiKit.load_species_texture(1, true)
	var b := _battle(true)
	var enemy_tex := UiKit.load_species_texture(int(b.enemies[0]["mon"]["speciesId"]), true)
	_check(_uses(b._ui_root, tex) and _uses(b._ui_root, enemy_tex), "deploy cards")
	_check(_uses(b._stage, enemy_tex), "battle: enemy on stage")
	_check(b._ui_root.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return "색이 다른" in l.text), "deploy: announces a rare enemy")
	b._begin_combat_phase()
	_check(_uses(b._stage, tex) and _uses(b._ui_root, tex), "battle: ally and turn order")
	b.free()
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	add_child(w)
	w._open_party_list("detail")
	_check(_uses(w._overlay, tex), "party list")
	w._open_appraiser()
	_check(_uses(w._overlay, tex), "appraiser")
	w._open_monster_detail(0)
	_check(_uses(w._overlay, tex), "detail")
	w._open_slot_equip(0, "head")
	_check(_uses(w._overlay, tex), "equip")
	w.free()
	GameState.assign_job(1, "wood")
	var g = GardenScript.new()
	add_child(g)
	_check(_uses(g, tex) and _uses(g, UiKit.load_species_texture(4, true)), "garden list and workers")
	g.free()


func _test_dex() -> void:
	_setup([1])
	GameState.dex["caught"] = {"1": true, "4": true}
	GameState.dex["rare"] = {"1": true}
	var p = load("res://scenes/ui/DexPanel.tscn").instantiate()
	add_child(p)
	var rare_tex := UiKit.load_species_texture(1, true)
	_check(p.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return "희귀 1/%d" % GameData.species_count() in l.text), "dex: progress")
	p.select(1)
	_check(_uses(p.detail, rare_tex), "dex: shows the rare color when caught")
	p.select(4)
	_check(not _uses(p.detail, UiKit.load_species_texture(4, true)), "dex: hides uncaught rare colors")
	p.free()
