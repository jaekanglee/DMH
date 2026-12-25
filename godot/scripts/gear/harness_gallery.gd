extends Control
## HarnessRig Stage 1 스모크 테스트 갤러리 — 12종 × 등급 C/B/A/S 매트릭스.
## Godot 4.3 에디터에서 scenes/gear/HarnessGallery.tscn 을 열어 F6(현재 씬 실행)으로 확인한다.
## 종족 스프라이트 위에 HarnessRig(공통 레이어 + anchors/{id}.json + 등급 팔레트 셰이더)를
## 4등급 모두 올려, 12종 전부에서 장비 위치·틴팅·숨김 슬롯(m5 장갑, m7 다리)을 눈으로 검증한다.

const RIG_SCENE := "res://scenes/gear/HarnessRig.tscn"
const SPRITE_DIR := "res://assets/sprites/"

const GRADES := ["C", "B", "A", "S"]
const SPECIES_COUNT := 12

const ROW_LABEL_WIDTH := 124.0
const CELL_SIZE := Vector2(100.0, 104.0)
const SPRITE_SCALE := 1.0


func _ready() -> void:
	_build()


func _build() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	var bg := ColorRect.new()
	bg.color = Color("#101a18")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var root := MarginContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("margin_left", 10)
	root.add_theme_constant_override("margin_top", 8)
	root.add_theme_constant_override("margin_right", 10)
	root.add_theme_constant_override("margin_bottom", 10)
	scroll.add_child(root)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	root.add_child(column)

	var title := Label.new()
	title.text = "HarnessRig Stage 1 — 12종 × C/B/A/S 갤러리"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color("#ffd447"))
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = ("공통 그레이스케일 레이어 × 종별 앵커 × 등급 팔레트 틴팅 · "
		+ "m5 장갑 / m7 다리는 visible:false · 좌우 반전은 부모 scale.x = -1")
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color("#96aca4"))
	column.add_child(subtitle)

	# 열 헤더
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 2)
	column.add_child(header)
	var corner := Label.new()
	corner.custom_minimum_size = Vector2(ROW_LABEL_WIDTH, 0)
	corner.text = "종족"
	corner.add_theme_font_size_override("font_size", 12)
	corner.add_theme_color_override("font_color", Color("#b9c7c2"))
	header.add_child(corner)
	for grade in GRADES:
		var col_label := Label.new()
		col_label.custom_minimum_size = Vector2(CELL_SIZE.x, 0)
		col_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col_label.text = "등급 %s" % grade
		col_label.add_theme_font_size_override("font_size", 12)
		col_label.add_theme_color_override("font_color", _grade_color(grade))
		header.add_child(col_label)

	var rig_scene: PackedScene = load(RIG_SCENE)
	if rig_scene == null:
		title.text = "HarnessRig.tscn 로드 실패: %s" % RIG_SCENE
		return

	var cells_created := 0
	for species_id in range(1, SPECIES_COUNT + 1):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		column.add_child(row)

		var name_label := Label.new()
		name_label.custom_minimum_size = Vector2(ROW_LABEL_WIDTH, CELL_SIZE.y)
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var species_name := str(GameData.get_species(species_id).get("name", "?"))
		name_label.text = "#%d %s" % [species_id, species_name]
		name_label.add_theme_font_size_override("font_size", 12)
		name_label.add_theme_color_override("font_color", Color("#e9f4ee"))
		row.add_child(name_label)

		for grade in GRADES:
			var cell := _build_cell(species_id, grade, rig_scene)
			row.add_child(cell)
			cells_created += 1

	print("[HarnessGallery] species=%d grades=%d cells=%d (HarnessRig Stage 1)" % [
		SPECIES_COUNT, GRADES.size(), cells_created])


func _build_cell(species_id: int, grade: String, rig_scene: PackedScene) -> Control:
	var cell := Control.new()
	cell.custom_minimum_size = CELL_SIZE

	var sprite := TextureRect.new()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	sprite.position = Vector2(2, 0)
	sprite.size = Vector2(96, 96)
	var sprite_path := "%sm%d.png" % [SPRITE_DIR, species_id]
	if ResourceLoader.exists(sprite_path):
		sprite.texture = load(sprite_path)
	cell.add_child(sprite)

	var holder := Node2D.new()
	holder.position = Vector2(2, 0)
	holder.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	cell.add_child(holder)

	var rig = rig_scene.instantiate()
	holder.add_child(rig)
	rig.set_harness(species_id, _make_harness(grade))

	var caption := Label.new()
	caption.position = Vector2(0, 96)
	caption.size = Vector2(CELL_SIZE.x, 8 + 10)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.text = grade
	caption.add_theme_font_size_override("font_size", 10)
	caption.add_theme_color_override("font_color", _grade_color(grade))
	cell.add_child(caption)
	return cell


func _make_harness(grade: String) -> Dictionary:
	## index.html rollHarness()와 같은 슬롯/등급 구조(표시용 더미 수치).
	return {
		"head": {"slot": "head", "grade": grade, "name": "갤러리 머리 하네스", "hp": 6, "atk": 2, "def": 6},
		"body": {"slot": "body", "grade": grade, "name": "갤러리 몸통 하네스", "hp": 18, "atk": 2, "def": 2},
		"gloves": {"slot": "gloves", "grade": grade, "name": "갤러리 장갑 하네스", "hp": 6, "atk": 6, "def": 2},
		"legs": {"slot": "legs", "grade": grade, "name": "갤러리 다리 하네스", "hp": 6, "atk": 2, "def": 6},
	}


func _grade_color(grade: String) -> Color:
	var palette: Dictionary = {}
	if GameData.harness is Dictionary:
		palette = GameData.harness.get("gradePalette", {})
	if palette.has(grade) and palette[grade] is Dictionary:
		return Color.from_string(str(palette[grade].get("main", "#ffffff")), Color.WHITE)
	return Color.WHITE
