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
## 표시 정책(기본): 공통 파츠 PNG 4장 덧씌우기는 12종 체형과 어울리지 않아 기본 OFF
## (show_part_overlays = false). 대신 착용 장비의 최고 등급 오라/반짝이만 절제해 그린다
## (C·미장착은 표시 없음 → 원본 도트 그대로, B 초록 · A 파랑 · S 금빛).
## 머리 장비는 예외로, 종별 위치에 맞춘 전용 도트(assets/harness/head)를 항상 그린다.
## 장비 스탯 합산·세트 판정·드롭은 이 리그가 관여하지 않는다(표시 전용).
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
const HEAD_GEAR_DIR := "res://assets/harness/head/"
## 머리 장비 그림(48×40) 안에서 머리에 닿는 점. tools/build_head_gear.py의 CX·CY와 같아야 한다.
const HEAD_GEAR_REF := Vector2(24.0, 30.0)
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

## 등급 오라 기준(최고 등급). C·미장착은 오라 없음.
const AURA_GRADE_RANK := {"C": 0, "B": 1, "A": 2, "S": 3}
const AURA_STYLES := {
	"B": {"color": "#34d399", "sparkles": 2, "glow_alpha": 0.020, "sparkle_alpha": 0.50},
	"A": {"color": "#38bdf8", "sparkles": 3, "glow_alpha": 0.026, "sparkle_alpha": 0.62},
	"S": {"color": "#facc15", "sparkles": 4, "glow_alpha": 0.034, "sparkle_alpha": 0.78},
}
## 96×96 캔버스 기준 몸통 중심. 발밑 링(y>=60)과 겹치지 않게 위쪽 위주로 둔다.
const AURA_CENTER := Vector2(48.0, 48.0)
## 반짝이 후보 위치(몸통 중심 기준 오프셋). 앞에서부터 등급별 개수만큼 사용한다.
const SPARKLE_OFFSETS := [
	Vector2(-31.0, -30.0), Vector2(31.0, -27.0), Vector2(-36.0, -2.0), Vector2(36.0, 0.0),
	Vector2(-18.0, -40.0), Vector2(19.0, -41.0), Vector2(-29.0, 17.0), Vector2(30.0, 15.0),
]

## false(기본)면 공통 파츠 PNG 4장(머리·몸·장갑·다리) 덧씌우기를 그리지 않는다.
## true로 켜면 기존 파츠 레이어 표시(리그 노드·public API는 그대로 유지한다).
@export var show_part_overlays: bool = false:
	set(value):
		if show_part_overlays == value:
			return
		show_part_overlays = value
		if _ready_done and _last_species_id >= 0:
			_apply(_last_species_id, _last_harness)
## 장비 등급 오라/반짝이(B/A/S) 표시 여부. C·미장착은 어느 쪽이든 표시 없음.
@export var show_grade_aura: bool = true:
	set(value):
		if show_grade_aura == value:
			return
		show_grade_aura = value
		if _ready_done and _last_species_id >= 0:
			_apply(_last_species_id, _last_harness)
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
var _top_grade: String = ""
var _full_set: bool = false
var _aura_active: bool = false
var _aura_color: Color = Color.WHITE
var _sparkle_count: int = 0
var _aura_node: Node2D = null
var _head_gear: Sprite2D = null
var _aura_t: float = 0.0


## 등급 오라·반짝이 전용 캔버스(가법 혼합). 리그 자체 z는 건드리지 않아 UI·전투 어디서나 보인다.
class AuraCanvas extends Node2D:
	var host = null

	func _draw() -> void:
		if host != null:
			host._draw_aura(self)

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

	_head_gear = Sprite2D.new()
	_head_gear.name = "HeadGear"
	_head_gear.centered = false
	_head_gear.visible = false
	add_child(_head_gear)
	_ensure_aura_node()
	set_process(false)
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
		# show_part_overlays=false(기본)면 파츠 덧씌우기 레이어는 텍스처도 읽지 않고 숨긴다.
		var shown: bool = show_part_overlays and equipped and (anchor_visible or has_override)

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

	_update_head_gear(species_id, harness.get("head"))
	_update_aura(harness)


func _update_head_gear(species_id: int, item: Variant) -> void:
	## 공통 파츠를 켜면 머리가 겹치므로 전용 도트는 숨긴다.
	var fit: Dictionary = GameData.head_gear.get(str(species_id), {})
	_head_gear.visible = item is Dictionary and not item.is_empty() and not fit.is_empty() and not show_part_overlays
	if _head_gear.visible:
		_head_gear.texture = load("%s%s_%s.png" % [HEAD_GEAR_DIR, _normalize_grade(str(item.get("grade", "C"))), fit["size"]])
		_head_gear.position = Vector2(float(fit["x"]), float(fit["y"])) - HEAD_GEAR_REF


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
	_head_gear.visible = false
	_reset_aura()


## ---- 등급 오라/반짝이 (표시 전용) ----

## 착용 슬롯 중 최고 등급(C < B < A < S). 미장착이면 "".
static func top_grade_of(harness: Variant) -> String:
	var hd: Dictionary = harness if typeof(harness) == TYPE_DICTIONARY else {}
	var best := ""
	var best_rank := -1
	for slot in SLOT_ORDER:
		var raw: Variant = hd.get(slot, null)
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		if entry.is_empty():
			continue
		var g := _normalize_grade(str(entry.get("grade", "C")))
		var r := int(AURA_GRADE_RANK.get(g, 0))
		if r > best_rank:
			best_rank = r
			best = g
	return best


## 4슬롯 모두 착용했고 등급이 전부 같으면(동일 등급 세트) true.
static func is_full_set_of(harness: Variant, grade: String) -> bool:
	var target := _normalize_grade(grade)
	if target == "":
		return false
	var hd: Dictionary = harness if typeof(harness) == TYPE_DICTIONARY else {}
	for slot in SLOT_ORDER:
		var raw: Variant = hd.get(slot, null)
		if not (raw is Dictionary):
			return false
		var entry: Dictionary = raw
		if entry.is_empty():
			return false
		if _normalize_grade(str(entry.get("grade", "C"))) != target:
			return false
	return true


static func _normalize_grade(grade: String) -> String:
	var g := grade.strip_edges().to_upper()
	if not AURA_GRADE_RANK.has(g):
		return "C"
	return g


func _ensure_aura_node() -> void:
	if _aura_node != null and is_instance_valid(_aura_node):
		return
	var canvas := AuraCanvas.new()
	canvas.name = "GradeAura"
	canvas.host = self
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	canvas.material = mat
	add_child(canvas)
	_aura_node = canvas
	_aura_node.visible = false


func _reset_aura() -> void:
	_top_grade = ""
	_full_set = false
	_aura_active = false
	_aura_color = Color.WHITE
	_sparkle_count = 0
	if _aura_node != null and is_instance_valid(_aura_node):
		_aura_node.visible = false
		_aura_node.queue_redraw()
	set_process(false)


func _update_aura(harness: Dictionary) -> void:
	_top_grade = top_grade_of(harness)
	_full_set = _top_grade != "" and is_full_set_of(harness, _top_grade)
	var style: Dictionary = AURA_STYLES.get(_top_grade, {})
	_aura_active = show_grade_aura and not style.is_empty()
	if _aura_active:
		var fallback := Color.from_string(str(style.get("color", "#ffffff")), Color.WHITE)
		_aura_color = _to_color(str(_palette_for(_top_grade).get("main", "")), fallback)
		_sparkle_count = int(style.get("sparkles", 0)) + (1 if _full_set else 0)
	else:
		_aura_color = Color.WHITE
		_sparkle_count = 0
	if _aura_node == null or not is_instance_valid(_aura_node):
		_ensure_aura_node()
	if _aura_node != null and is_instance_valid(_aura_node):
		_aura_node.visible = _aura_active
		_aura_node.queue_redraw()
	set_process(_aura_active)


## 오라·반짝이 상태(테스트·디버그용 조회).
func get_top_grade() -> String:
	return _top_grade


func is_full_set() -> bool:
	return _full_set


func is_aura_active() -> bool:
	return _aura_active


func get_aura_color() -> Color:
	return _aura_color


func get_sparkle_count() -> int:
	return _sparkle_count


func _process(delta: float) -> void:
	if not _aura_active:
		return
	_aura_t += delta
	if _aura_node != null and is_instance_valid(_aura_node):
		_aura_node.queue_redraw()


func _draw_aura(canvas: CanvasItem) -> void:
	if not _aura_active or not AURA_STYLES.has(_top_grade):
		return
	var style: Dictionary = AURA_STYLES[_top_grade]
	var col := _aura_color
	var pulse := 0.5 + 0.5 * sin(_aura_t * 2.4)
	var glow_a := float(style.get("glow_alpha", 0.02)) * (1.25 if _full_set else 1.0)
	# 1) 몸통 주변의 아주 부드러운 글로우(동심 타원 누적, 외곽일수록 옅게). 링 테두리는 그리지 않는다.
	var layers := 6
	for i in range(layers):
		var t := float(i) / float(layers - 1)  # 0=외곽 → 1=안쪽
		var radius := lerpf(47.0, 22.0, t) * (1.0 + 0.02 * pulse)
		var alpha := glow_a * (0.55 + 0.45 * t) * (0.85 + 0.15 * pulse)
		canvas.draw_colored_polygon(_aura_ellipse_points(Vector2(radius * 1.04, radius), AURA_CENTER, 28), Color(col.r, col.g, col.b, alpha))
	# 2) 작은 4각 별 반짝이(알파 낮게, 위아래/회전은 S만)
	var count: int = clampi(_sparkle_count, 0, SPARKLE_OFFSETS.size())
	var is_s: bool = _top_grade == "S"
	var size_mul := 1.2 if _full_set else 1.0
	for i in range(count):
		var offset: Vector2 = SPARKLE_OFFSETS[i]
		var phase := float(i) * 1.37
		var tw := 0.5 + 0.5 * sin(_aura_t * 3.1 + phase)
		var alpha := clampf(float(style.get("sparkle_alpha", 0.5)) * (0.35 + 0.65 * tw) * (1.2 if _full_set else 1.0), 0.0, 1.0)
		var pos := AURA_CENTER + offset
		var rot := 0.0
		if is_s:
			pos.y += sin(_aura_t * 2.8 + phase) * 1.6
			rot = _aura_t * 0.9 + phase
		var s := (3.4 if is_s else 2.9) * size_mul
		_draw_sparkle(canvas, pos, s, rot, Color(col.r, col.g, col.b, alpha))


func _draw_sparkle(canvas: CanvasItem, center: Vector2, s: float, rot: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in range(8):
		var a := rot + TAU * float(k) / 8.0
		var r := s if k % 2 == 0 else s * 0.34
		pts.append(center + Vector2(cos(a), sin(a)) * r)
	canvas.draw_colored_polygon(pts, col)
	var cross_col := Color(col.r, col.g, col.b, col.a * 0.5)
	var h := Vector2(cos(rot), sin(rot)) * s * 1.45
	var v := Vector2(-sin(rot), cos(rot)) * s * 1.45
	canvas.draw_line(center - h, center + h, cross_col, 0.8, true)
	canvas.draw_line(center - v, center + v, cross_col, 0.8, true)


func _aura_ellipse_points(radii: Vector2, center: Vector2, segments: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts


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
