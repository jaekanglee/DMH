extends Node
## 머리 장비 표시 테스트 — 종별 위치·등급별 그림·벗기.
## 실행: godot --headless --path godot res://tests/test_head_gear.tscn

const RigScene := preload("res://scenes/gear/HarnessRig.tscn")

var passed := 0
var failed := 0


func _ready() -> void:
	_test_every_species_fits()
	_test_show_and_hide()
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _test_every_species_fits() -> void:
	## 새 종을 추가할 때 위치를 빠뜨리지 않도록 모든 종을 확인한다.
	var rig = RigScene.instantiate()
	add_child(rig)
	var hat: Sprite2D = rig.get_node("HeadGear")
	for id in GameData.species:
		var sprite: Image = (load("res://assets/sprites/m%s.png" % id) as Texture2D).get_image()
		var seen := {}
		for grade in ["C", "B", "A", "S"]:
			rig.set_harness(int(id), {"head": {"grade": grade}})
			seen[hat.texture] = true
			if not hat.visible or hat.texture == null:
				_check(false, "%s %s: shown" % [id, grade])
		_check(seen.size() == 4, "%s: each grade looks different" % id)
		## 모자 기준점(머리에 닿는 자리) 바로 아래에는 몸이 있어야 한다.
		var foot := Vector2i(hat.position + Vector2(24, 30))
		var on_head := false
		for dy in range(0, 5):
			on_head = on_head or sprite.get_pixel(foot.x, foot.y + dy).a > 0.5
		_check(on_head, "%s: hat rests on the body" % id)
	rig.free()


func _test_show_and_hide() -> void:
	var rig = RigScene.instantiate()
	rig.set_harness(1, {"head": {"grade": "S"}})
	add_child(rig)
	var hat: Sprite2D = rig.get_node("HeadGear")
	_check(hat.visible, "applied before entering the tree")
	rig.set_harness(1, {"head": null, "body": {"grade": "S"}})
	_check(not hat.visible, "hidden without head gear")
	rig.set_harness(1, {"head": {"grade": "B"}})
	_check(hat.visible, "shown again")
	rig.clear_harness()
	_check(not hat.visible, "hidden when cleared")
	rig.free()
