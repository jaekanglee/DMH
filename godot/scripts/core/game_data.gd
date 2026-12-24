extends Node
## GameData 오토로드 — res://data/*.json 정적 데이터 로더.
## 데이터는 index.html(HTML5 단일 파일 버전)에서 godot/tools/extract_data.py로 그대로 추출했다.
## 씬/UI 코드는 여기 정의된 메서드와 시그널만 통해 데이터를 읽는다.

signal data_loaded()

const DATA_DIR := "res://data/"

var species: Dictionary = {}
var skills: Dictionary = {}
var elements: Dictionary = {}
## elements.json의 최상위 `strong`(공격속성 → 유리 방어속성 배열)과 `multipliers`(strong/resisted/neutral 배율).
var element_strong: Dictionary = {}
var element_multipliers: Dictionary = {}
var towns: Dictionary = {}
var harness: Dictionary = {}
var fusion_ults: Dictionary = {}
## 2층 VFX 프리셋(9속성 × 5모양) · 3층 트윈 모션 프리셋(4패턴 + 타격감) — SPECIES_COMBAT_DESIGN §3·§4
var vfx_presets: Dictionary = {}
var motion_presets: Dictionary = {}
## 정원 시설·자원·제작법 (scripts/garden/garden_rules.gd가 읽는다)
var garden: Dictionary = {}
## 진화(종 id → 다음 종·필요 레벨)와 구역별 야생 출현표(WorldMap.zone_info() 이름 → 종·레벨)
var evolutions: Dictionary = {}
var spawns: Dictionary = {}
## 머리 장비 위치·크기(scripts/gear/harness_rig.gd가 읽는다)
var head_gear: Dictionary = {}
## 구역 보스(id → 종·레벨·위치·배율·보상)와 이긴 뒤 다시 나타날 때까지의 초
var bosses: Dictionary = {}
var boss_rest_seconds: int = 0
## 보스를 1번 이길 때마다 더해지는 레벨·골드 비율·장비 능력치 비율, S등급 장비를 주기 시작하는 승수
var boss_rematch: Dictionary = {}

## 로드 실패 사유. 비어 있으면 정상.
var load_errors: PackedStringArray = PackedStringArray()


func _ready() -> void:
	reload()


func reload() -> void:
	load_errors.clear()
	species = _read_section("species.json", "species")
	skills = _read_section("skills.json", "skills")
	_load_elements()
	towns = _read_section("towns.json", "towns")
	harness = _load_json("harness.json")
	fusion_ults = _load_json("fusion_ults.json")
	vfx_presets = _load_json("vfx_presets.json")
	motion_presets = _load_json("motion_presets.json")
	garden = _load_json("garden.json")
	evolutions = _read_section("evolutions.json", "evolutions")
	spawns = _read_section("spawns.json", "spawns")
	head_gear = _read_section("head_gear.json", "head_gear")
	var boss_doc := _load_json("bosses.json")
	bosses = _read_key(boss_doc, "bosses.json", "bosses")
	boss_rest_seconds = int(boss_doc.get("restSeconds", 0))
	boss_rematch = _read_key(boss_doc, "bosses.json", "rematch")
	data_loaded.emit()


func _read_section(file_name: String, key: String) -> Dictionary:
	return _read_key(_load_json(file_name), file_name, key)


func _read_key(doc: Dictionary, file_name: String, key: String) -> Dictionary:
	if not doc.has(key):
		load_errors.append("%s: '%s' 섹션이 없습니다" % [file_name, key])
		return {}
	var section: Variant = doc[key]
	if typeof(section) != TYPE_DICTIONARY:
		load_errors.append("%s: '%s' 섹션이 Dictionary가 아닙니다" % [file_name, key])
		return {}
	return section


func _load_elements() -> void:
	## elements.json은 `elements`(9속성 메타) + `strong`(상성표) + `multipliers`(배율) 3개 키로 나뉘어 있다.
	## 세 키를 모두 보관해야 element_multiplier()가 1.5 / 0.75 / 1.0을 정확히 돌려준다.
	var doc: Dictionary = _load_json("elements.json")
	if doc.is_empty():
		elements = {}
		element_strong = {}
		element_multipliers = {}
		return
	elements = _read_key(doc, "elements.json", "elements")
	element_strong = _read_key(doc, "elements.json", "strong")
	element_multipliers = _read_key(doc, "elements.json", "multipliers")


func _load_json(file_name: String) -> Dictionary:
	var path := DATA_DIR + file_name
	if not FileAccess.file_exists(path):
		load_errors.append("%s 파일이 없습니다" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		load_errors.append("%s JSON 파싱 실패" % path)
		return {}
	return parsed


# ---- 조회 헬퍼 ----

func get_species(id: int) -> Dictionary:
	return species.get(str(id), {})


func get_skill(id: String) -> Dictionary:
	return skills.get(id, {})


func get_element(id: String) -> Dictionary:
	return elements.get(id, {})


func get_town(id: String) -> Dictionary:
	return towns.get(id, {})


func spawn_zones(species_id: int) -> Array:
	## 이 종이 야생으로 나오는 구역 이름(spawns.json 순서).
	return spawns.keys().filter(func(zone: String) -> bool: return spawns[zone]["pool"].has(float(species_id)))


func species_count() -> int:
	return species.size()


func skill_count() -> int:
	return skills.size()


func element_count() -> int:
	return elements.size()


func town_count() -> int:
	return towns.size()


func fusion_ult_count() -> int:
	var table: Dictionary = fusion_ults.get("fusion", {})
	return table.size()


func mono_ult_count() -> int:
	var table: Dictionary = fusion_ults.get("mono", {})
	return table.size()


func element_multiplier(attack_element: String, defend_element: String) -> float:
	var atk_strong: Array = element_strong.get(attack_element, [])
	if atk_strong.has(defend_element):
		return float(element_multipliers.get("strong", 1.5))
	var def_strong: Array = element_strong.get(defend_element, [])
	if def_strong.has(attack_element):
		return float(element_multipliers.get("resisted", 0.75))
	return float(element_multipliers.get("neutral", 1.0))


## ---- 2층 VFX · 3층 모션 프리셋 조회 ----

func get_vfx_shape(shape_id: String) -> Dictionary:
	## 모양(bolt/strike/burst/wave/field) 프리셋. 없거나 모르는 값이면 fallback_shape로 떨어진다.
	var shapes: Dictionary = vfx_presets.get("shapes", {})
	if shapes.has(shape_id):
		return shapes[shape_id]
	var fb := str(vfx_presets.get("fallback_shape", "bolt"))
	return shapes.get(fb, {})


func get_vfx_elements() -> Dictionary:
	return vfx_presets.get("elements", {})


func get_element_palette(el_id: String) -> Dictionary:
	## 속성 팔레트(main/light/dark/particle). 프리셋에 없으면 elements.json color에서 파생한다.
	var table: Dictionary = get_vfx_elements()
	if table.has(el_id):
		return table[el_id]
	var info: Dictionary = get_element(el_id)
	var main: Color = Color.from_string(str(info.get("color", "#7d8590")), Color("#7d8590"))
	return {"main": main.to_html(false), "light": main.lerp(Color.WHITE, 0.55).to_html(false), "dark": main.lerp(Color.BLACK, 0.35).to_html(false), "particle": "dot"}


func get_shape_motion(shape_id: String) -> String:
	var table: Dictionary = motion_presets.get("shape_motion", {})
	return str(table.get(shape_id, "cast"))


func get_hit_feel(shape_id: String) -> Dictionary:
	var table: Dictionary = motion_presets.get("hit_feel", {})
	return table.get(shape_id, table.get("bolt", {}))


func get_harness_drop_rate(kind: String, grade: String) -> float:
	## kind: "harness" 또는 "mon"
	var rates: Dictionary = harness.get("dropRates", {})
	var table: Dictionary = rates.get(kind, {})
	return float(table.get(grade, 0.0))
