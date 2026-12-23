extends Control
## Godot 4.3 이관 스타터 메인 씬.
## GameData 오토로드가 res://data/*.json을 실제로 읽었는지(개수·오류)와
## 종족 스프라이트 12종이 로드되는지 확인한다. 가로 640x360(창 1280x720) 미리보기.

const SPRITE_DIR := "res://assets/sprites/"

var counts_label: Label
var status_label: Label


func _ready() -> void:
	_build_ui()
	_refresh_status()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#101a18")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var root := MarginContainer.new()
	root.add_theme_constant_override("margin_left", 18)
	root.add_theme_constant_override("margin_top", 12)
	root.add_theme_constant_override("margin_right", 18)
	root.add_theme_constant_override("margin_bottom", 12)
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	root.add_child(column)

	var title := Label.new()
	title.text = "DOT MONSTER HUNTER — Godot 4 Starter (640x360 landscape)"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color("#ffd447"))
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "index.html에서 추출한 JSON 데이터 로드 확인 · 종족 스프라이트 미리보기"
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color("#b9c7c2"))
	column.add_child(subtitle)

	counts_label = Label.new()
	counts_label.add_theme_font_size_override("font_size", 13)
	counts_label.add_theme_color_override("font_color", Color("#f4ffe6"))
	column.add_child(counts_label)

	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 11)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status_label)

	# 가용 폭 604px(640 − 좌우 마진 18×2) 안에 6열이 딱 들어가게 맞춘다.
	# 6열 × 셀 92px + 간격 6px × 5 = 552 + 30 = 582px ≤ 604px (오버플로 0)
	const GRID_COLUMNS := 6
	const CELL_WIDTH := 92.0
	const GRID_H_SEPARATION := 6
	var grid := GridContainer.new()
	grid.columns = GRID_COLUMNS
	grid.add_theme_constant_override("h_separation", GRID_H_SEPARATION)
	grid.add_theme_constant_override("v_separation", 2)
	column.add_child(grid)

	for id in range(1, 13):
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		cell.custom_minimum_size = Vector2(CELL_WIDTH, 0)

		var rect := TextureRect.new()
		rect.custom_minimum_size = Vector2(56, 56)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var sprite_path := SPRITE_DIR + "m%d.png" % id
		if ResourceLoader.exists(sprite_path):
			rect.texture = load(sprite_path)
		cell.add_child(rect)

		var name_label := Label.new()
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 10)
		name_label.add_theme_color_override("font_color", Color("#d7e6e0"))
		name_label.text = "%d %s" % [id, GameData.get_species(id).get("name", "?")]
		cell.add_child(name_label)

		grid.add_child(cell)

	var hint := Label.new()
	hint.text = "다음 단계: scenes/world · scenes/battle · scenes/defense · scenes/ui — godot/docs/MIGRATION_SPEC.md 참고"
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color("#7f9a92"))
	column.add_child(hint)


func _refresh_status() -> void:
	var counts := {
		"species": GameData.species_count(),
		"skills": GameData.skill_count(),
		"elements": GameData.element_count(),
		"towns": GameData.town_count(),
		"fusion_ults": GameData.fusion_ult_count(),
		"mono_ults": GameData.mono_ult_count(),
	}
	counts_label.text = "SPECIES %d · SKILLS %d · ELEMENTS %d · TOWNS %d · FUSION ULT %d · MONO ULT %d" % [
		counts["species"], counts["skills"], counts["elements"], counts["towns"],
		counts["fusion_ults"], counts["mono_ults"]
	]

	if GameData.load_errors.is_empty():
		status_label.text = "GameData 로드 성공 (오류 0건) · 골드 %dG · 시작 마을 %s · 저장 경로 %s" % [
			GameState.gold,
			str(GameData.get_town(GameState.START_TOWN_ID).get("name", "?")),
			ProjectSettings.globalize_path(GameState.SAVE_PATH),
		]
		status_label.add_theme_color_override("font_color", Color("#8ae378"))
	else:
		status_label.text = "GameData 로드 오류: " + " / ".join(GameData.load_errors)
		status_label.add_theme_color_override("font_color", Color("#ff8a8a"))

	print("[Main] %s | errors=%d" % [counts_label.text, GameData.load_errors.size()])
