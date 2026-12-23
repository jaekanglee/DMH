class_name HarnessRig
extends Node2D
## 모듈형 하네스(장비) 레이어 렌더러 — HarnessRig Stage 1.
##
## 구조(scenes/gear/HarnessRig.tscn):
##   HarnessRig (Node2D, texture_filter=NEAREST)
##   ├─ HeadAnchor   (Marker2D) └─ HeadLayer   (Sprite2D, centered=false)
##   ├─ BodyAnchor   (Marker2D) └─ BodyLayer   (Sprite2D, centered=false)
##   ├─ GlovesAnchor (Marker2D) ├─ GlovesLeft  (Sprite2D, centered=false)
##   │                          └─ GlovesRight (Sprite2D, centered=false, flip_h=true)
##   └─ LegsAnchor   (Marker2D) ├─ LegsLeft    (Sprite2D, centered=false)
##                              └─ LegsRight   (Sprite2D, centered=false, flip_h=true)
##
## 로딩 우선순위: Stage 2 오버라이드 res://assets/harness/{species_id}/{slot}.png
##                → Stage 1 공통 res://assets/harness/common/{slot}.png + 종별 앵커.
## 앵커: res://assets/harness/anchors/{species_id}.json (파생 캐시, 최초 1회 로드 후 캐시).
##   pos = 96×96 캔버스 픽셀 (부위 가로 중심 x, 위쪽 top y)
##   spread = gloves/legs 좌우 한 쌍 각각의 중심 오프셋(px)
##   visible:false 슬롯(m5 gloves, m7 legs)은 오버라이드 PNG가 있을 때만 표시한다.
##
## ★ visible:false는 '그리기'만 숨긴다 — 능력치 합산·세트(4슬롯/동일등급) 판정은
##   호출 측(인벤토리·전투·UI)의 책임이다. 이 리그는 장비 딕셔너리를 읽어 표시만 한다.
##
## 좌우 반전은 최상위(예: MonsterSprite) 부모의 scale.x = -1로 처리한다. 그러면
## 앵커·레이어가 부모 기준으로 함께 반전된다. 이 리그는 스스로를 뒤집지 않는다.
##
## 사용:
##   var rig: HarnessRig = preload("res://scenes/gear/HarnessRig.tscn").instantiate()
##   add_child(rig)
##   rig.set_harness(species_id, mon.get("harness", {}))
## harness 항목 형식(index.html rollHarness와 동일): { "head": {"grade":"S", ...}, ... }

const SPRITE_DIR := "res://assets/sprites/"
const HARNESS_DIR := "res://assets/harness/"
const COMMON_DIR := "res://assets/harness/common/"
const ANCHOR_DIR := "res://assets/harness/anchors/"
const TINT_SHADER_PATH := "res://shaders/harness_tint.gdshader"

const SLOT_ORDER := ["head", "body", "gloves", "legs"]
const PAIR_SLOTS := ["gloves", "legs"]
const CANVAS_SIZE := 96.0
const GRID_CELL := 6.0  # 16×16 논리 그리드 셀 크기(px)

## common/{slot}.png(96×96) 안에서 각 피스의 기준점(피스 상단 중앙, 픽셀).
## godot/tools/build_harness_layers.py의 16×16 논리 그리드 배치와 1:1로 맞춰야 한다.
##   head        논리 (8.0, 2.0)  cols 4..11, rows 2..3
##   body        논리 (8.0, 8.0)  cols 4..11, rows 8..11
##   gloves_left 논리 (2.5, 8.0)  cols 1..3,  rows 8..10  (오른쪽은 flip_h 미러 → x = 96-15 = 81)
##   legs_left   논리 (2.5, 13.0) cols 1..3,  rows 13..14 (오른쪽은 flip_h 미러 → x = 81)
const PIECE_REF := {
	"head": Vector2(48.0, 12.0),
	"body": Vector2(48.0, 48.0),
	"gloves_left": Vector2(15.0, 48.0),
	"gloves_right": Vector2(81.0, 48.0),
	"legs_left": Vector2(15.0, 78.0),
	"legs_right": Vector2(81.0, 78.0),
}

## GameData.harness.gradePalette를 읽지 못했을 때의 안전 폴백(harness.json과 동일 값).
const FALLBACK_GRADE_PALETTE := {
	"C": {"main": "#9ca3af", "dark": "#4b5563", "light": "#e5e7eb", "gem": "#d1d5db"},
	"B": {"main": "#34d399", "dark": "#047857", "light": "#d1fae5", "gem": "#fde047"},
	"A": {"main": "#38bdf8", "dark": "#0369a1", "light": "#e0f2fe", "gem": "#a78bfa"},
	"S": {"main": "#facc15", "dark": "#b45309", "light": "#fef9c3", "gem": "#fb7185"},
}

## false로 두면 셰이더를 끄고 sprite.modulate = main_color 폴백을 사용한다.
@export var use_tint_shader: bool = true
## 텍스처 필터는 리그 전체에 NEAREST 고정(픽셀 아트 크리스프).
@export var keep_nearest_filter: bool = true

## 종별 앵커 문서 캐시(모든 인스턴스 공유). 키: species_id(int) → Dictionary.
static var _anchor_cache: Dictionary = {}

var _tint_shader: Shader = null
var _materials: Dictionary = {}  # slot(String) → ShaderMaterial
var _last_species_id: int = -1
var _last_harness: Dictionary = {}
var _ready_done: bool = false

@onready var _head_anchor: Marker2D = $HeadAnchor
@onready var _head_layer: Sprite2D = $HeadAnchor/HeadLayer
@onready var _body_anchor: Marker2D = $BodyAnchor
@onready var _body_layer: Sprite2D = $BodyAnchor/BodyLayer
@onready var _gloves_anchor: Marker2D = $GlovesAnchor
@onready var _gloves_left: Sprite2D = $GlovesAnchor/GlovesLeft
@onready var _gloves_right: Sprite2D = $GlovesAnchor/GlovesRight
@onready var _legs_anchor: Marker2D = $LegsAnchor
@onready var _legs_left: Sprite2D = $LegsAnchor/LegsLeft
@onready var _legs_right: Sprite2D = $LegsAnchor/LegsRight


func _ready() -> void:
	if keep_nearest_filter:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	if ResourceLoader.exists(TINT_SHADER_PATH):
		_tint_shader = load(TINT_SHADER_PATH) as Shader
	if _tint_shader == null:
		push_warning("[HarnessRig] 틴팅 셰이더 없음: %s — modulate 폴백을 사용합니다" % TINT_SHADER_PATH)
	else:
		for slot in SLOT_ORDER:
			var mat := ShaderMaterial.new()
			mat.shader = _tint_shader
			_materials[slot] = mat

	_ready_done = true
	if _last_species_id >= 0:
		_apply(_last_species_id, _last_harness)
	else:
		_set_all_hidden()


## 공개 진입점: 종 ID와 하네스(장비) 딕셔너리를 받아 4슬롯 표시를 갱신한다.
## harness 형식: {"head": {"grade": "S", ...}, "body": ..., "gloves": ..., "legs": ...}
## 슬롯 키가 없으면 그 부위를 숨긴다. 노드가 아직 트리에 없으면 _ready에서 재적용한다.
func set_harness(species_id: int, harness: Dictionary) -> void:
	_last_species_id = species_id
	_last_harness = harness if harness != null else {}
	if _ready_done:
		_apply(species_id, _last_harness)


## 모든 레이어를 숨긴다(장비 없는 상태).
func clear_harness() -> void:
	_last_species_id = -1
	_last_harness = {}
	if _ready_done:
		_set_all_hidden()


## 마지막으로 적용된 종 ID(-1이면 비어 있음).
func get_species_id() -> int:
	return _last_species_id


func _apply(species_id: int, harness: Dictionary) -> void:
	var anchor_doc: Dictionary = _get_anchor_doc(species_id)
	var anchor_slots: Dictionary = anchor_doc.get("slots", {})

	for slot in SLOT_ORDER:
		var raw: Variant = harness.get(slot, null)
		var entry: Dictionary = raw if raw is Dictionary else {}
		var slot_anchor: Dictionary = anchor_slots.get(slot, {})

		var equipped: bool = not entry.is_empty()
		var override_path := "%s%d/%s.png" % [HARNESS_DIR, species_id, slot]
		var has_override: bool = ResourceLoader.exists(override_path)
		var anchor_visible: bool = bool(slot_anchor.get("visible", true))
		# visible:false는 오버라이드 PNG가 없을 때만 숨긴다.
		var shown: bool = equipped and (anchor_visible or has_override)

		var tex: Texture2D = null
		if shown:
			var path: String = override_path if has_override else (COMMON_DIR + slot + ".png")
			if ResourceLoader.exists(path):
				tex = load(path) as Texture2D
			if tex == null:
				# 텍스처를 못 찾으면 표시하지 않는다(경고만).
				push_warning("[HarnessRig] 레이어 텍스처 없음: %s" % path)
				shown = false

		var grade := "C"
		if equipped:
			grade = str(entry.get("grade", "C")).to_upper()
		var palette: Dictionary = _palette_for(grade)
		var tintable: bool = bool(slot_anchor.get("tintable", true))

		var pos := Vector2.ZERO
		if slot_anchor.has("pos") and slot_anchor["pos"] is Array and slot_anchor["pos"].size() >= 2:
			pos = Vector2(float(slot_anchor["pos"][0]), float(slot_anchor["pos"][1]))
		var scl := Vector2.ONE
		if slot_anchor.has("scale") and slot_anchor["scale"] is Array and slot_anchor["scale"].size() >= 2:
			scl = Vector2(float(slot_anchor["scale"][0]), float(slot_anchor["scale"][1]))
		var spread := float(slot_anchor.get("spread", 0.0))

		_apply_slot(slot, shown, tex, pos, scl, spread, palette, tintable)


func _apply_slot(slot: String, shown: bool, tex: Texture2D, pos: Vector2, scl: Vector2,
		spread: float, palette: Dictionary, tintable: bool) -> void:
	match slot:
		"head":
			_head_anchor.position = pos
			_head_anchor.scale = scl
			_head_anchor.visible = shown
			_head_layer.texture = tex
			_head_layer.position = -PIECE_REF["head"]
			_head_layer.visible = shown
			_apply_tint(slot, _head_layer, palette, tintable)
		"body":
			_body_anchor.position = pos
			_body_anchor.scale = scl
			_body_anchor.visible = shown
			_body_layer.texture = tex
			_body_layer.position = -PIECE_REF["body"]
			_body_layer.visible = shown
			_apply_tint(slot, _body_layer, palette, tintable)
		"gloves":
			_gloves_anchor.position = pos
			_gloves_anchor.scale = scl
			_gloves_anchor.visible = shown
			_gloves_left.texture = tex
			_gloves_right.texture = tex
			_gloves_left.flip_h = false
			_gloves_right.flip_h = true
			# 왼쪽: 중심 (-spread, 0) · 오른쪽: flip_h 미러 피스 기준점(81, 48) 사용
			_gloves_left.position = Vector2(-spread, 0.0) - PIECE_REF["gloves_left"]
			_gloves_right.position = Vector2(spread, 0.0) - PIECE_REF["gloves_right"]
			_gloves_left.visible = shown
			_gloves_right.visible = shown
			_apply_tint(slot, _gloves_left, palette, tintable)
			_apply_tint(slot, _gloves_right, palette, tintable)
		"legs":
			_legs_anchor.position = pos
			_legs_anchor.scale = scl
			_legs_anchor.visible = shown
			_legs_left.texture = tex
			_legs_right.texture = tex
			_legs_left.flip_h = false
			_legs_right.flip_h = true
			_legs_left.position = Vector2(-spread, 0.0) - PIECE_REF["legs_left"]
			_legs_right.position = Vector2(spread, 0.0) - PIECE_REF["legs_right"]
			_legs_left.visible = shown
			_legs_right.visible = shown
			_apply_tint(slot, _legs_left, palette, tintable)
			_apply_tint(slot, _legs_right, palette, tintable)


func _set_all_hidden() -> void:
	for anchor in [_head_anchor, _body_anchor, _gloves_anchor, _legs_anchor]:
		if anchor != null:
			anchor.visible = false


## 레이어 스프라이트에 등급 팔레트를 적용한다.
## 셰이더 활성: ShaderMaterial(main/dark/light/gem) · 셰이더 비활성/부재: modulate = main_color.
func _apply_tint(slot: String, sprite: Sprite2D, palette: Dictionary, tintable: bool) -> void:
	if sprite == null:
		return
	var main_col := _to_color(str(palette.get("main", "#9ca3af")), Color(0.611765, 0.639216, 0.686275))

	if not tintable:
		# tintable=false 메타(예: 고유색 시그니처 장비) — 원본 색 그대로 표시.
		sprite.material = null
		sprite.modulate = Color.WHITE
		return

	if use_tint_shader and _materials.has(slot):
		var mat: ShaderMaterial = _materials[slot]
		mat.set_shader_parameter("main_color", main_col)
		mat.set_shader_parameter("dark_color", _to_color(str(palette.get("dark", "#4b5563")), Color(0.294118, 0.333333, 0.388235)))
		mat.set_shader_parameter("light_color", _to_color(str(palette.get("light", "#e5e7eb")), Color(0.898039, 0.905882, 0.921569)))
		mat.set_shader_parameter("gem_color", _to_color(str(palette.get("gem", "#d1d5db")), Color(0.819608, 0.835294, 0.858824)))
		mat.set_shader_parameter("tint_enabled", true)
		sprite.material = mat
		sprite.modulate = Color.WHITE
	else:
		# 셰이더를 끈 경우의 폴백: 그레이스케일 텍스처 × 등급 대표색(main_color)
		sprite.material = null
		sprite.modulate = main_col


func _palette_for(grade: String) -> Dictionary:
	var key := grade.to_upper()
	if key == "":
		key = "C"
	var game_data := get_node_or_null("/root/GameData")
	if game_data != null and game_data.harness is Dictionary:
		var palette_table: Dictionary = game_data.harness.get("gradePalette", {})
		if palette_table.has(key) and palette_table[key] is Dictionary:
			return palette_table[key]
	if FALLBACK_GRADE_PALETTE.has(key):
		return FALLBACK_GRADE_PALETTE[key]
	return FALLBACK_GRADE_PALETTE["C"]


func _to_color(hex: String, fallback: Color) -> Color:
	var s := hex.strip_edges()
	if s.is_empty():
		return fallback
	return Color.from_string(s, fallback)


func _get_anchor_doc(species_id: int) -> Dictionary:
	if _anchor_cache.has(species_id):
		return _anchor_cache[species_id]

	var doc: Dictionary = {}
	var path := "%s%d.json" % [ANCHOR_DIR, species_id]
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) == TYPE_DICTIONARY:
			doc = parsed
	if doc.is_empty():
		# 앵커 캐시 파일이 없으면 GameData.harness.defaultAnchor로 기본값 생성.
		doc = _default_anchor_doc(species_id)

	_anchor_cache[species_id] = doc
	return doc


func _default_anchor_doc(species_id: int) -> Dictionary:
	var defaults: Dictionary = {}
	var game_data := get_node_or_null("/root/GameData")
	if game_data != null and game_data.harness is Dictionary:
		defaults = game_data.harness.get("defaultAnchor", {})

	var slots: Dictionary = {}
	for slot in SLOT_ORDER:
		var d: Dictionary = defaults.get(slot, {})
		var px := Vector2(float(d.get("x", 8.0)) * GRID_CELL, float(d.get("y", 0.0)) * GRID_CELL)
		var entry := {
			"pos": [px.x, px.y],
			"scale": [1.0, 1.0],
			"visible": true,
			"tintable": true,
			"override": false,
		}
		if slot in PAIR_SLOTS:
			entry["spread"] = float(d.get("spread", 0.0)) * GRID_CELL
		slots[slot] = entry

	return {
		"species_id": species_id,
		"sprite": SPRITE_DIR + ("m%d.png" % species_id),
		"canvas": [int(CANVAS_SIZE), int(CANVAS_SIZE)],
		"slots": slots,
	}
