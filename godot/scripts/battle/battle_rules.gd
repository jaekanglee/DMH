extends RefCounted
## index.html에서 옮긴 몬스터·능력치·피해·궁극기·하네스 드롭 공용 규칙 모음.
##
## 월드(world)·야생 전투(battle)·타운 디펜스(defense)·메인(main)이 함께 쓴다.
## 모든 수식은 index.html의 calcStats · makeMon · normalizeMon · gainTrust ·
## doSideDmg · resolveFusionUlt · rollHarness · 디펜스 보상 블록과 1:1로 맞췄다.
##
## 오토로드(GameData/GameState)는 정적 함수에서도 안전하게 접근하도록
## Engine.get_main_loop()의 루트 노드에서 찾는다(ui_style.gd와 같은 방식).

const SLOT_ORDER: Array[String] = ["head", "body", "gloves", "legs"]
const STAB_MULT := 1.18
## AV(행동치) 턴 큐 — 유닛마다 av = AV_BASE / spd, 가장 작은 유닛이 먼저 행동한다.
## 선택 시 생존 유닛 전원의 av에서 min_av를 빼고, 행동이 끝난 유닛만 av를 초기값으로 되돌린다.
const AV_BASE := 10000.0
const AV_EPS := 1e-6
const ULT_EXTRA_MULT := 1.35
const NORMAL_SKILL_MULT := 0.42
const FALLBACK_IV := {"hp": 10, "atk": 10, "def": 10}

## 몬스터 만렙 상한 — 이 레벨에 도달하면 경험치를 더 쌓지 않고 exp = 0으로 고정한다.
const MAX_LEVEL := 50
## 야생 승리 보상: 적 레벨 1당 경험치·골드. 경험치는 내 레벨이 적보다 1 높을 때마다 줄고, 최소 비율은 보장한다.
const EXP_PER_ENEMY_LEVEL := 5.0
const EXP_DROP_PER_LEVEL := 0.2
const EXP_MIN_RATIO := 0.1
const GOLD_PER_ENEMY_LEVEL := 8
## 야생에서 색이 다른 희귀 개체가 나올 확률. 능력치는 보통 개체와 같다.
const RARE_CHANCE := 0.01
## 레벨별 스킬 해금 테이블 — 종족의 (field, index) 스킬이 해당 레벨에 해금된다.
## 배열이 짧은 종(종 4~11은 extraPouch가 2개(7단계), 종 1·2·3·12는 3개(8단계))은 그 단계를 건너뛴다.
const SKILL_UNLOCK_TABLE: Array = [
	{"level": 1, "field": "single", "index": 0},
	{"level": 3, "field": "single", "index": 1},
	{"level": 5, "field": "aoe", "index": 0},
	{"level": 8, "field": "extraPouch", "index": 0},
	{"level": 10, "field": "single", "index": 2},
	{"level": 14, "field": "aoe", "index": 1},
	{"level": 18, "field": "extraPouch", "index": 1},
	{"level": 22, "field": "extraPouch", "index": 2},
]
const SKILL_SLOT_CAPS := {"single": 3, "aoe": 2}


static func _data() -> Variant:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameData")
	return null


static func _state() -> Variant:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameState")
	return null


static func _new_uid() -> String:
	return "%s%s" % [str(Time.get_ticks_usec()), str(randi_range(1000, 9999))]


static func can_fight(mon: Dictionary) -> bool:
	## 출전 가능 여부 — 기절하지 않았고 정원에서 작업 중이 아니어야 한다. 야생 전투·디펜스·월드 공용.
	return int(mon.get("hp", 0)) > 0 and str(mon.get("job", "")) == ""


# ---- 개체값(IV) · 신뢰도 · 능력치 ----

static func roll_iv(species_id: int) -> Dictionary:
	var data = _data()
	var sp: Dictionary = data.get_species(species_id) if data != null else {}
	var r: Dictionary = sp.get("ivRange", {"hp": [2, 28], "atk": [4, 28], "def": [2, 24]})
	var hp_r: Array = r.get("hp", [2, 28])
	var atk_r: Array = r.get("atk", [4, 28])
	var def_r: Array = r.get("def", [2, 24])
	return {
		"hp": randi_range(int(hp_r[0]), int(hp_r[1])),
		"atk": randi_range(int(atk_r[0]), int(atk_r[1])),
		"def": randi_range(int(def_r[0]), int(def_r[1])),
	}


static func iv_grade(iv: Dictionary) -> String:
	var avg := (float(iv.get("hp", 0)) + float(iv.get("atk", 0)) + float(iv.get("def", 0))) / 3.0
	if avg >= 25.0:
		return "S"
	if avg >= 19.0:
		return "A"
	if avg >= 12.0:
		return "B"
	return "C"


static func trust_mult(trust: int) -> float:
	## 신뢰도 1당 +1.2% 배율 (최대 신뢰도 100 → ×2.20). index.html trustMult().
	return 1.0 + float(mini(100, maxi(0, trust))) * 0.012


static func harness_bonus(mon: Dictionary) -> Dictionary:
	var out := {"hp": 0, "atk": 0, "def": 0}
	var eq: Variant = mon.get("harness", {})
	if typeof(eq) != TYPE_DICTIONARY:
		return out
	var eq_dict: Dictionary = eq
	for slot in SLOT_ORDER:
		var raw: Variant = eq_dict.get(slot)
		if typeof(raw) == TYPE_DICTIONARY:
			var item: Dictionary = raw
			out["hp"] = int(out["hp"]) + int(item.get("hp", 0))
			out["atk"] = int(out["atk"]) + int(item.get("atk", 0))
			out["def"] = int(out["def"]) + int(item.get("def", 0))
	return out


static func calc_stats(mon: Dictionary) -> Dictionary:
	## index.html calcStats(): 레벨·개체값·신뢰도 배율·하네스 합산.
	var data = _data()
	var sp: Dictionary = data.get_species(int(mon.get("speciesId", 1))) if data != null else {}
	var iv: Variant = mon.get("iv")
	var iv_dict: Dictionary = iv if typeof(iv) == TYPE_DICTIONARY else FALLBACK_IV
	var trust := int(mon.get("trust", 0))
	var tm := trust_mult(trust)
	var hb := harness_bonus(mon)
	var lv := int(mon.get("level", 1))
	var max_hp := int(round((float(sp.get("hp", 10)) + float(lv - 1) * 6.0 + float(iv_dict.get("hp", 10)) * 1.1) * tm)) + int(hb["hp"])
	var atk := int(round((float(sp.get("atk", 5)) + float(lv - 1) * 2.1 + float(iv_dict.get("atk", 10)) * 0.45) * tm)) + int(hb["atk"])
	var def := int(round((float(sp.get("def", 5)) + float(lv - 1) * 1.7 + float(iv_dict.get("def", 10)) * 0.4) * tm)) + int(hb["def"])
	var spd := int(round((float(sp.get("spd", 5)) + float(lv - 1) * 1.4) * (1.0 + float(trust) * 0.005)))
	return {"maxHp": max_hp, "atk": atk, "def": def, "spd": spd, "mult": tm}


static func sync_mon_stats(mon: Dictionary, full_heal: bool = false) -> void:
	## index.html syncMonStats() 이식.
	## 단, 원본의 `m.hp || st.maxHp` 폴백(기절한 HP 0을 만땅으로 되살리는 부작용) 대신
	## 기절(HP 0) 상태는 그대로 보존한다.
	var st := calc_stats(mon)
	var prev_max := int(mon.get("maxHp", int(st["maxHp"])))
	var diff: int = int(st["maxHp"]) - prev_max
	mon["maxHp"] = int(st["maxHp"])
	mon["atk"] = int(st["atk"])
	mon["def"] = int(st["def"])
	mon["spd"] = int(st["spd"])
	if full_heal:
		mon["hp"] = int(st["maxHp"])
	else:
		var cur := int(mon.get("hp", int(st["maxHp"])))
		if cur <= 0:
			mon["hp"] = 0
		else:
			mon["hp"] = clampi(cur + maxi(0, diff), 1, int(st["maxHp"]))


# ---- 레벨별 스킬 해금 ----

static func _skill_kind(skill_id: String) -> String:
	var data = _data()
	var sk: Dictionary = data.get_skill(skill_id) if data != null else {}
	return "aoe" if str(sk.get("kind", "single")) == "aoe" else "single"


static func _resolved_species(species_id: int) -> Dictionary:
	var data = _data()
	if data == null:
		return {}
	var sp: Dictionary = data.get_species(species_id)
	if sp.is_empty():
		sp = data.get_species(1)
	return sp


static func get_learnset(species_id: int) -> Array:
	## 종족의 레벨별 스킬 해금 목록. [{ "level": int, "skill_id": String, "kind": String, "source": "single" | "aoe" | "extraPouch" }]
	## (레벨 오름차순, skill_id 중복 제거). "source"는 어느 필드에서 해금됐는지 — canonical 장착 슬롯은 "single"·"aoe"뿐이다.
	## UI(상세 패널·해금 안내)에서도 이 함수를 그대로 읽는다.
	var out: Array = []
	var data = _data()
	var sp: Dictionary = data.get_species(species_id) if data != null else {}
	if sp.is_empty():
		return out
	var seen := {}
	for row in SKILL_UNLOCK_TABLE:
		var field := str(row["field"])
		var ids: Variant = sp.get(field, [])
		if typeof(ids) != TYPE_ARRAY:
			continue
		var arr: Array = ids
		var idx := int(row["index"])
		if idx < 0 or idx >= arr.size():
			continue
		var skill_id := str(arr[idx])
		if skill_id == "" or seen.has(skill_id):
			continue
		seen[skill_id] = true
		out.append({"level": int(row["level"]), "skill_id": skill_id, "kind": _skill_kind(skill_id), "source": field})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["level"]) < int(b["level"]))
	return out


static func unlocked_skill_ids(species_id: int, level: int) -> Array[String]:
	## 해당 레벨까지 해금되는 스킬 id 목록(해금 순서). Lv.1의 single[0]을 항상 포함한다.
	var out: Array[String] = []
	var lv := clampi(level, 1, MAX_LEVEL)
	for row in get_learnset(species_id):
		if int(row["level"]) <= lv:
			out.append(str(row["skill_id"]))
	return out


static func _canonical_unlocked_ids(species_id: int, level: int) -> Array[String]:
	## 장착 슬롯 후보 — canonical("single"·"aoe") 해금 스킬만. "extraPouch" 유래 해금은 pouch 전용이라 제외한다.
	var out: Array[String] = []
	var lv := clampi(level, 1, MAX_LEVEL)
	for row in get_learnset(species_id):
		if int(row["level"]) > lv:
			continue
		var source := str(row.get("source", ""))
		if source != "single" and source != "aoe":
			continue
		out.append(str(row["skill_id"]))
	return out


static func _unlocked_set(species_id: int, level: int) -> Dictionary:
	## 장착 허용 검증(_sanitize_equipped)용 해금 집합 — 해금된 전체 스킬(canonical + extraPouch)을 허용한다.
	## 수동으로 장착한 extraPouch 스킬을 보존하기 위한 것으로, 자동 장착 후보는 _canonical_unlocked_ids() 쪽이다.
	var out := {}
	for skill_id in unlocked_skill_ids(species_id, level):
		out[skill_id] = true
	return out


static func build_unlocked_loadout(species_id: int, level: int) -> Dictionary:
	## 레벨 기준 스킬 구성 { "single": Array, "aoe": Array, "pouch": Array }.
	## canonical("single"·"aoe") 해금 스킬만 해금 순서대로 kind별 빈 슬롯(단일 최대 3 · 범위 최대 2)에 자동 장착하고,
	## "extraPouch" 유래 해금은 장착 슬롯을 선점하지 않고 pouch에만 추가한다.
	var single: Array = []
	var aoe: Array = []
	var pouch: Array = []
	var lv := clampi(level, 1, MAX_LEVEL)
	for row in get_learnset(species_id):
		if int(row["level"]) > lv:
			continue
		var skill_id := str(row["skill_id"])
		if not pouch.has(skill_id):
			pouch.append(skill_id)
		# canonical(single·aoe) 해금만 장착 슬롯에 자동 장착한다. extraPouch 유래 해금은 pouch 전용.
		var source := str(row.get("source", ""))
		if source != "single" and source != "aoe":
			continue
		var kind := str(row["kind"])
		if kind == "single" and source == "single":
			if single.size() < int(SKILL_SLOT_CAPS["single"]) and not single.has(skill_id):
				single.append(skill_id)
		elif kind == "aoe" and source == "aoe":
			if aoe.size() < int(SKILL_SLOT_CAPS["aoe"]) and not aoe.has(skill_id):
				aoe.append(skill_id)
	# 최소 single[0] 1개는 항상 보장
	if single.is_empty():
		var sp := _resolved_species(species_id)
		var raw_single: Variant = sp.get("single", [])
		if typeof(raw_single) == TYPE_ARRAY and not (raw_single as Array).is_empty():
			var base_id := str((raw_single as Array)[0])
			if base_id != "":
				single.append(base_id)
				if not pouch.has(base_id):
					pouch.append(base_id)
	return {"single": single, "aoe": aoe, "pouch": pouch}


static func _sanitize_equipped(raw: Variant, kind: String, unlocked_set: Dictionary, used: Dictionary) -> Array:
	## 장착 슬롯 배열에서 빈 칸("")·중복·잠긴 스킬·다른 kind 스킬을 걸러 최대 슬롯 수로 자른다.
	var out: Array = []
	var cap := int(SKILL_SLOT_CAPS.get(kind, 0))
	if typeof(raw) != TYPE_ARRAY or cap <= 0:
		return out
	for v in raw:
		if typeof(v) != TYPE_STRING and typeof(v) != TYPE_STRING_NAME:
			continue
		var skill_id := str(v)
		if skill_id == "" or out.has(skill_id) or used.has(skill_id):
			continue
		if not unlocked_set.has(skill_id):
			continue
		if _skill_kind(skill_id) != kind:
			continue
		out.append(skill_id)
		used[skill_id] = true
		if out.size() >= cap:
			break
	return out


static func _auto_equip_unlocked(mon: Dictionary, unlocked: Array[String]) -> void:
	## 아직 장착하지 않은 canonical 해금 스킬을 kind별 빈 슬롯에 해금 순서대로 채운다. 꽉 찬 종류는 pouch에만 둔다.
	## unlocked에는 _canonical_unlocked_ids() 결과(canonical "single"·"aoe" 해금만)를 넘긴다 — extraPouch 유래는 장착하지 않는다.
	var single: Array = []
	var aoe: Array = []
	if typeof(mon.get("single")) == TYPE_ARRAY:
		single = mon["single"]
	if typeof(mon.get("aoe")) == TYPE_ARRAY:
		aoe = mon["aoe"]
	for skill_id in unlocked:
		if single.has(skill_id) or aoe.has(skill_id):
			continue
		var kind := _skill_kind(skill_id)
		if kind == "single" and single.size() < int(SKILL_SLOT_CAPS["single"]):
			single.append(skill_id)
		elif kind == "aoe" and aoe.size() < int(SKILL_SLOT_CAPS["aoe"]):
			aoe.append(skill_id)
	mon["single"] = single
	mon["aoe"] = aoe


static func unlock_skills_for_level(mon: Dictionary) -> Array[String]:
	## 현재 레벨까지 해금돼야 할 스킬 중 아직 안 배운(pouch에 없는) 스킬을 배우게 하고,
	## 장착 슬롯에서 잠긴 스킬을 걸러낸 뒤 빈 슬롯에 자동 장착한다. 새로 배운 skill_id 목록을 반환.
	var learned: Array[String] = []
	if mon.is_empty():
		return learned
	var data = _data()
	var species_id := int(mon.get("speciesId", 0))
	var level := clampi(int(mon.get("level", 1)), 1, MAX_LEVEL)
	var learnset := get_learnset(species_id)
	if learnset.is_empty():
		return learned
	var pouch: Array = []
	var raw_pouch: Variant = mon.get("pouch")
	if typeof(raw_pouch) == TYPE_ARRAY:
		for v in raw_pouch:
			if typeof(v) != TYPE_STRING and typeof(v) != TYPE_STRING_NAME:
				continue
			var sid := str(v)
			if sid != "" and not pouch.has(sid):
				pouch.append(sid)
	var unlocked_set := _unlocked_set(species_id, level)
	var used := {}
	var single := _sanitize_equipped(mon.get("single"), "single", unlocked_set, used)
	var aoe := _sanitize_equipped(mon.get("aoe"), "aoe", unlocked_set, used)
	mon["pouch"] = pouch
	mon["single"] = single
	mon["aoe"] = aoe
	var pp_map: Dictionary = {}
	if typeof(mon.get("ppMap")) == TYPE_DICTIONARY:
		pp_map = mon["ppMap"]
	else:
		mon["ppMap"] = pp_map
	for row in learnset:
		if int(row["level"]) > level:
			continue
		var skill_id := str(row["skill_id"])
		if pouch.has(skill_id):
			continue
		pouch.append(skill_id)
		learned.append(skill_id)
		var sk: Dictionary = data.get_skill(skill_id) if data != null else {}
		pp_map[skill_id] = int(sk.get("pp", 10))
	_auto_equip_unlocked(mon, _canonical_unlocked_ids(species_id, level))
	return learned


static func summarize_learned_notes(learned_notes: Array[String]) -> String:
	## 승리 메시지에 붙는 스킬 습득 요약 1줄. 승리 문구 + 이 줄로 전체 메시지를 최대 2줄로 유지한다.
	## 2건까지는 그대로 이어 붙이고, 3건 이상이면 첫 건만 남기고 "외 N개 습득!"으로 축약한다.
	if learned_notes.is_empty():
		return ""
	if learned_notes.size() <= 2:
		return " · ".join(learned_notes)
	return "%s · 외 %d개 습득!" % [learned_notes[0], learned_notes.size() - 1]


static func roll_rare() -> bool:
	return randf() < RARE_CHANCE


static func make_mon(species_id: int, level: int) -> Dictionary:
	## index.html makeMon() + 레벨별 스킬 해금: 현재 레벨까지 해금된 스킬만 장착·주머니에 넣는다.
	var data = _data()
	var sp: Dictionary = data.get_species(species_id) if data != null else {}
	var iv := roll_iv(species_id)
	var lv := clampi(level, 1, MAX_LEVEL)
	var loadout := build_unlocked_loadout(species_id, lv)
	var single: Array = loadout["single"]
	var aoe: Array = loadout["aoe"]
	var pouch: Array = loadout["pouch"]
	var pp_map := {}
	for id in pouch:
		var sk: Dictionary = data.get_skill(str(id)) if data != null else {}
		pp_map[str(id)] = int(sk.get("pp", 10))

	var mon := {
		"uid": _new_uid(),
		"speciesId": species_id,
		"name": str(sp.get("name", "몬스터")),
		"level": lv,
		"hp": 10, "maxHp": 10, "atk": 10, "def": 10, "spd": 10,
		"exp": 0,
		"nextExp": lv * 26,
		"trust": 0,
		"iv": iv,
		"ivRevealed": false,
		"single": single,
		"aoe": aoe,
		"pouch": pouch,
		"ppMap": pp_map,
		"harness": {"head": null, "body": null, "gloves": null, "legs": null},
	}
	sync_mon_stats(mon, true)
	return mon


static func normalize_mon(mon: Dictionary) -> Dictionary:
	## index.html normalizeMon() + 레벨별 스킬 해금 보정.
	## 현재 레벨까지 해금된 스킬만 pouch·장착 슬롯에 남기고, 빈 슬롯은 자동 장착하며 최소 single[0] 1개는 보장한다.
	var data = _data()
	var species_id := int(mon.get("speciesId", 1))
	var sp: Dictionary = data.get_species(species_id) if data != null else {}
	if sp.is_empty() and data != null:
		species_id = 1
		sp = data.get_species(1)
	if str(mon.get("uid", "")) == "":
		mon["uid"] = _new_uid()
	if typeof(mon.get("iv")) != TYPE_DICTIONARY:
		mon["iv"] = roll_iv(int(mon.get("speciesId", 1)))
	if typeof(mon.get("ivRevealed")) != TYPE_BOOL:
		mon["ivRevealed"] = false
	var trust_raw: Variant = mon.get("trust")
	if typeof(trust_raw) == TYPE_INT or typeof(trust_raw) == TYPE_FLOAT:
		mon["trust"] = int(trust_raw)
	else:
		mon["trust"] = 0
	if typeof(mon.get("harness")) != TYPE_DICTIONARY:
		mon["harness"] = {"head": null, "body": null, "gloves": null, "legs": null}
	var level_raw: Variant = mon.get("level")
	if typeof(level_raw) != TYPE_INT and typeof(level_raw) != TYPE_FLOAT:
		mon["level"] = 1
	var raw_level := int(mon.get("level", 1))
	mon["level"] = clampi(raw_level, 1, MAX_LEVEL)
	var level := int(mon["level"])
	if raw_level > MAX_LEVEL:
		## 만렙 초과 구세이브는 만렙으로 클램프하고 exp·nextExp를 만렙 기준으로 함께 맞춘다.
		mon["exp"] = 0
		mon["nextExp"] = MAX_LEVEL * 26
	elif level >= MAX_LEVEL:
		mon["exp"] = 0

	var unlocked := unlocked_skill_ids(species_id, level)
	var unlocked_set := {}
	for sid in unlocked:
		unlocked_set[sid] = true
	## 장착 슬롯 검증은 전체 해금(unlocked_set) 기준, 자동 장착 후보는 canonical 해금만 쓴다(extraPouch 유래는 pouch 전용).
	var equip_ids := _canonical_unlocked_ids(species_id, level)

	var pouch: Array = []
	var pouch_raw: Variant = mon.get("pouch")
	if typeof(pouch_raw) == TYPE_ARRAY:
		for v in pouch_raw:
			if typeof(v) != TYPE_STRING and typeof(v) != TYPE_STRING_NAME:
				continue
			var sid := str(v)
			if sid != "" and unlocked_set.has(sid) and not pouch.has(sid):
				pouch.append(sid)
	for sid in unlocked:
		if not pouch.has(sid):
			pouch.append(sid)

	var used := {}
	var single := _sanitize_equipped(mon.get("single"), "single", unlocked_set, used)
	var aoe := _sanitize_equipped(mon.get("aoe"), "aoe", unlocked_set, used)
	mon["pouch"] = pouch
	mon["single"] = single
	mon["aoe"] = aoe
	_auto_equip_unlocked(mon, equip_ids)

	# 최소 single[0] 1개는 항상 보장 (종족 데이터가 비정상이어도 단일기 슬롯이 비지 않게)
	var final_single: Array = mon["single"]
	if final_single.is_empty():
		var raw_single: Variant = sp.get("single", [])
		if typeof(raw_single) == TYPE_ARRAY and not (raw_single as Array).is_empty():
			var base_id := str((raw_single as Array)[0])
			if base_id != "":
				final_single.append(base_id)
				if not pouch.has(base_id):
					pouch.append(base_id)

	if typeof(mon.get("ppMap")) != TYPE_DICTIONARY:
		mon["ppMap"] = {}
	var pp_map: Dictionary = mon["ppMap"]
	for id in pouch:
		var key := str(id)
		if typeof(pp_map.get(key)) != TYPE_INT and typeof(pp_map.get(key)) != TYPE_FLOAT:
			var sk: Dictionary = data.get_skill(key) if data != null else {}
			pp_map[key] = int(sk.get("pp", 10))
	if int(mon.get("nextExp", 0)) <= 0:
		mon["nextExp"] = int(mon.get("level", 1)) * 26
	sync_mon_stats(mon, false)
	return mon


static func evolution_of(mon: Dictionary) -> Dictionary:
	## 다음 진화 {"to": 종 id, "level": 필요 레벨}. 진화하지 않는 종이면 빈 딕셔너리.
	return _data().evolutions.get(str(int(mon.get("speciesId", 0))), {})


static func can_evolve(mon: Dictionary) -> bool:
	var evo := evolution_of(mon)
	return not evo.is_empty() and int(mon.get("level", 1)) >= int(evo["level"])


static func evolve(mon: Dictionary) -> void:
	## 종만 바꾸고 레벨·개체값·신뢰도·장비는 그대로 둔다. 스킬은 새 종이 현재 레벨까지 배우는 것으로 맞춘다.
	mon["speciesId"] = int(evolution_of(mon)["to"])
	mon["name"] = str(_data().get_species(int(mon["speciesId"]))["name"])
	normalize_mon(mon)


static func gain_trust(mon: Dictionary, amount: int = 1) -> int:
	## index.html gainTrust(): Lv.5 이하면 +1 보너스, 최대 100. 실제로 오른 양을 반환.
	if mon.is_empty():
		return 0
	var bonus := 1 if int(mon.get("level", 1)) <= 5 else 0
	var prev := int(mon.get("trust", 0))
	var next_trust := mini(100, prev + amount + bonus)
	mon["trust"] = next_trust
	if next_trust > prev:
		sync_mon_stats(mon, false)
		return next_trust - prev
	return 0


static func exp_from(enemy_level: int, mon_level: int) -> int:
	## 적 1마리를 이겼을 때 mon_level 몬스터가 받는 경험치.
	var ratio := clampf(1.0 - EXP_DROP_PER_LEVEL * float(mon_level - enemy_level), EXP_MIN_RATIO, 1.0)
	return maxi(1, int(round(float(enemy_level) * EXP_PER_ENEMY_LEVEL * ratio)))


static func add_exp(mon: Dictionary, amount: int) -> void:
	## 만렙(MAX_LEVEL) 이상이면 경험치를 더 쌓지 않고 0으로 고정한다.
	if mon.is_empty():
		return
	if int(mon.get("level", 1)) >= MAX_LEVEL:
		mon["exp"] = 0
		return
	mon["exp"] = int(mon.get("exp", 0)) + amount


static func process_level_ups(mon: Dictionary) -> int:
	## 기존 호출처 호환: 오른 레벨 수만 반환한다.
	return int(process_level_ups_with_unlocks(mon).get("levels_gained", 0))


static func process_level_ups_with_unlocks(mon: Dictionary) -> Dictionary:
	## index.html의 `while (exp >= nextExp) { ... syncMonStats(false) }` 루프 + 레벨별 스킬 해금.
	## 만렙(MAX_LEVEL)에 도달하면 루프를 멈추고 exp를 0으로 고정한다.
	## 반환: { "levels_gained": int, "learned_skills": Array[String] } (learned_skills는 해금 순서).
	var ups := 0
	var learned: Array[String] = []
	var guard := 0
	while int(mon.get("level", 1)) < MAX_LEVEL and int(mon.get("exp", 0)) >= maxi(1, int(mon.get("nextExp", 26))):
		mon["exp"] = int(mon.get("exp", 0)) - int(mon.get("nextExp", 26))
		mon["level"] = int(mon.get("level", 1)) + 1
		mon["nextExp"] = int(mon["level"]) * 26
		for sid in unlock_skills_for_level(mon):
			if not learned.has(sid):
				learned.append(sid)
		sync_mon_stats(mon, false)
		ups += 1
		guard += 1
		if guard > 1000:
			break
	if int(mon.get("level", 1)) >= MAX_LEVEL:
		mon["level"] = MAX_LEVEL
		mon["exp"] = 0
	return {"levels_gained": ups, "learned_skills": learned}


static func heal_party() -> void:
	## index.html healParty(): 파티 전원 HP·PP 만땅 + 스탯 재동기화.
	var state = _state()
	var data = _data()
	if state == null:
		return
	for i in range(state.party.size()):
		var mon: Dictionary = state.party[i]
		sync_mon_stats(mon, true)
		var pp_map: Variant = mon.get("ppMap")
		if typeof(pp_map) == TYPE_DICTIONARY:
			var pp_dict: Dictionary = pp_map
			for id in pp_dict.keys():
				var sk: Dictionary = data.get_skill(str(id)) if data != null else {}
				if not sk.is_empty():
					pp_dict[id] = int(sk.get("pp", 10))
	state.party_changed.emit()


# ---- 전투 공식 ----

static func skill_cooldown_for(sk: Dictionary) -> int:
	## skills.json의 파생 turnCooldown(0~3)을 그대로 쓴다. 없으면 index skillCooldownFor()로 계산.
	if sk.has("turnCooldown"):
		return int(sk["turnCooldown"])
	var power := float(sk.get("power", 20))
	if str(sk.get("kind", "single")) == "aoe":
		return 3 if power >= 50.0 else 2
	return 2 if power >= 55.0 else (1 if power >= 40.0 else 0)


static func support_targets(units: Array, sk: Dictionary) -> Array:
	## 지원 스킬(effect가 있는 스킬) 대상: 범위면 생존 동료 전원, 단일이면 HP 비율이 가장 낮은 생존 동료 1명.
	var living := units.filter(func(u: Dictionary) -> bool: return int(u["mon"].get("hp", 0)) > 0)
	if str(sk.get("kind", "single")) == "aoe" or living.is_empty():
		return living
	var weakest: Dictionary = living[0]
	for u in living:
		if hp_ratio(u) < hp_ratio(weakest):
			weakest = u
	return [weakest]


static func hp_ratio(unit: Dictionary) -> float:
	return float(unit["mon"].get("hp", 0)) / maxf(1.0, float(unit["mon"].get("maxHp", 1)))


static func apply_support(unit: Dictionary, sk: Dictionary) -> int:
	## 회복 또는 보호막을 걸고 실제로 늘어난 양을 돌려준다. 보호막은 겹치지 않고 큰 쪽만 남는다.
	var mon: Dictionary = unit["mon"]
	var amount := maxi(1, int(round(float(mon["maxHp"]) * float(sk["power"]) / 100.0)))
	if str(sk["effect"]) == "shield":
		var shield := int(unit.get("shield", 0))
		unit["shield"] = maxi(shield, amount)
		return int(unit["shield"]) - shield
	var hp := int(mon["hp"])
	mon["hp"] = mini(int(mon["maxHp"]), hp + amount)
	return int(mon["hp"]) - hp


static func take_damage(unit: Dictionary, dmg: int) -> int:
	## 보호막이 먼저 막고 남은 피해만 HP에서 뺀다. HP에 들어간 피해를 돌려준다.
	var shield := int(unit.get("shield", 0))
	unit["shield"] = maxi(0, shield - dmg)
	var through := maxi(0, dmg - shield)
	unit["mon"]["hp"] = maxi(0, int(unit["mon"].get("hp", 0)) - through)
	return through


static func skill_power_text(sk: Dictionary) -> String:
	var power := int(round(float(sk.get("power", 20))))
	match str(sk.get("effect", "")):
		"heal":
			return "회복 %d%%" % power
		"shield":
			return "보호 %d%%" % power
	return "위력 %d" % power


static func do_side_dmg(att: Dictionary, def: Dictionary, power: float, el: String, is_ult: bool = false) -> Dictionary:
	## index.html doSideDmg() 그대로:
	## base = (lv×1.15 + power×0.42) × (atk / max(5, def)) × elMult × STAB × (0.9~1.1)
	## dmg  = max(2, round(base × (isUlt ? 1.35 : 0.42)))
	var data = _data()
	var att_sp: Dictionary = data.get_species(int(att.get("speciesId", 1))) if data != null else {}
	var def_sp: Dictionary = data.get_species(int(def.get("speciesId", 1))) if data != null else {}
	var mult: float = data.element_multiplier(el, str(def_sp.get("el", "neutral"))) if data != null else 1.0
	var stab := STAB_MULT if str(att_sp.get("el", "")) == el else 1.0
	var lv := float(att.get("level", 1))
	var atk := float(att.get("atk", 5))
	var def_val := float(def.get("def", 5))
	var base := (lv * 1.15 + power * 0.42) * (atk / maxf(5.0, def_val)) * mult * stab * (0.9 + randf() * 0.2)
	var dmg := maxi(2, int(round(base * (ULT_EXTRA_MULT if is_ult else NORMAL_SKILL_MULT))))
	return {"dmg": dmg, "mult": mult}


static func resolve_fusion_ult(selected_mons: Array) -> Dictionary:
	## index.html resolveFusionUlt(): 같은 속성만 → MONO_ULT_MAP(배율 1.25 + n×0.14),
	## 섞이면 FUSION_ULT_MAP(7종) 매칭 쌍, 없으면 원소 공명 폭발(×1.42).
	var data = _data()
	var table: Dictionary = data.fusion_ults if data != null else {}
	var els: Array = []
	for mon_variant in selected_mons:
		if typeof(mon_variant) != TYPE_DICTIONARY:
			continue
		var mon: Dictionary = mon_variant
		var sp: Dictionary = data.get_species(int(mon.get("speciesId", 1))) if data != null else {}
		var el := str(sp.get("el", "neutral"))
		if not els.has(el):
			els.append(el)
	els.sort()
	var n := selected_mons.size()
	if els.size() == 1:
		var mono: Dictionary = table.get("mono", {})
		var m: Dictionary = mono.get(els[0], mono.get("neutral", {"name": "초광속 일섬", "col1": "#e2e8f0", "col2": "#facc15"}))
		var formula: Dictionary = table.get("monoFormula", {"base": 1.25, "perUnit": 0.14})
		var mult := float(formula.get("base", 1.25)) + float(n) * float(formula.get("perUnit", 0.14))
		return {
			"name": "%s (×%d)" % [str(m.get("name", "")), n],
			"col1": str(m.get("col1", "#facc15")),
			"col2": str(m.get("col2", "#ffffff")),
			"mult": mult,
			"kind": "mono",
		}
	if els.size() >= 2:
		var fusion: Dictionary = table.get("fusion", {})
		for i in range(els.size()):
			for j in range(i + 1, els.size()):
				var key := "%s+%s" % [str(els[i]), str(els[j])]
				if fusion.has(key):
					var f: Dictionary = fusion[key]
					return {
						"name": str(f.get("name", "")),
						"col1": str(f.get("col1", "#facc15")),
						"col2": str(f.get("col2", "#38bdf8")),
						"mult": float(f.get("mult", 1.5)),
						"kind": str(f.get("kind", "fusion")),
					}
		var fb: Dictionary = table.get("fallbackResonance", {"name": "원소 공명 폭발", "mult": 1.42, "kind": "resonance"})
		var e1: Dictionary = data.get_element(str(els[0])) if data != null else {}
		var e2: Dictionary = data.get_element(str(els[1])) if data != null else {}
		return {
			"name": str(fb.get("name", "원소 공명 폭발")),
			"col1": str(e1.get("color", "#facc15")),
			"col2": str(e2.get("color", "#38bdf8")),
			"mult": float(fb.get("mult", 1.42)),
			"kind": str(fb.get("kind", "resonance")),
		}
	return {"name": "원소 공명 폭발", "col1": "#facc15", "col2": "#38bdf8", "mult": 1.42, "kind": "resonance"}


const ALLY_BASE_X := [48, 30, 52, 26, 40]
const ENEMY_BASE_X := [112, 130, 108, 134, 120]


static func side_slot_pos(side: String, idx: int, count: int) -> Vector2:
	## index.html sideSlotPos()의 160×144 논리 좌표. (변환은 battle.gd가 한다)
	## 5마리 세로 범위는 stage_slot_position의 STAGE_Y_SCALE(1.3)과 함께 안전 영역에 맞춘 값이다.
	var xs: Array = ALLY_BASE_X if side == "ally" else ENEMY_BASE_X
	var ys: Array
	match count:
		1:
			ys = [54]
		2:
			ys = [42, 64]
		3:
			ys = [36, 54, 72]
		4:
			ys = [32, 48, 62, 76]
		_:
			ys = [34, 46, 58, 70, 82]
	return Vector2(float(xs[idx % 5]), float(ys[idx % ys.size()]))


# ---- 포지션(역할) · 진형(앞열/후열) ----

const ROLE_TANK := "tank"
const ROLE_RANGED := "ranged"
const ROLE_SUPPORT := "support"
const ROLE_DEFAULT := "ranged"
const ROLE_LABELS := {"tank": "탱커", "ranged": "원딜", "support": "서포터"}
const ROLE_SHORT_LABELS := {"tank": "탱", "ranged": "원", "support": "서"}
const ROW_FRONT := "front"
const ROW_BACK := "back"
## 앞열에 선 탱커가 받는 피해 배율(-12%). 앞열 비탱커·후열은 1.0.
const TANK_FRONT_DAMAGE_MULT := 0.88
## 적 AI 단일 공격 표적 가중치 — 앞열 탱커가 표적이 될 확률을 높여 진형에 의미를 준다.
const TARGET_WEIGHT_FRONT_TANK := 2.0
const TARGET_WEIGHT_FRONT := 1.5
const TARGET_WEIGHT_BACK := 1.0
## 출전 편성 5슬롯(앞열 2 + 후열 3)의 160×144 논리 좌표.
## 0·1 = 앞열(적과 가까운 오른쪽), 2·3·4 = 후열(왼쪽). 세로는 STAGE_Y_SCALE과 함께 안전 영역에 맞춘다.
## 같은 열 안에서 x를 서로 10 논리(×4.2 ≈ 42px) 이상 엇갈리게 두어 HP바·턴 화살표가 다른 유닛의 머리·몸통 위에 겹치지 않는다.
const FORMATION_SLOTS := [
	{"row": "front", "x": 57.0, "y": 30.0},
	{"row": "front", "x": 70.0, "y": 78.0},
	{"row": "back", "x": 15.0, "y": 30.0},
	{"row": "back", "x": 28.0, "y": 54.0},
	{"row": "back", "x": 41.0, "y": 78.0},
]
const FORMATION_SLOT_COUNT := 5
const FRONT_SLOT_COUNT := 2
## 편성 좌표의 세로 기준점(중앙) — stage_slot_position이 이 값을 중심으로 스케일한다.
const FORMATION_Y_MID := 54.0


static func get_role(species_id_or_mon: Variant) -> String:
	## 종족 데이터의 role("tank" | "ranged" | "support")을 읽는다. 종 ID(int/float) 또는 mon Dictionary 모두 허용.
	## 데이터가 없거나 알 수 없는 값이면 기본 "ranged".
	var data = _data()
	var sp: Dictionary = {}
	if data != null:
		var sid := 0
		if typeof(species_id_or_mon) == TYPE_DICTIONARY:
			sid = int((species_id_or_mon as Dictionary).get("speciesId", 0))
		elif typeof(species_id_or_mon) == TYPE_INT or typeof(species_id_or_mon) == TYPE_FLOAT:
			sid = int(species_id_or_mon)
		if sid > 0:
			sp = data.get_species(sid)
	var role := str(sp.get("role", ROLE_DEFAULT))
	if not ROLE_LABELS.has(role):
		return ROLE_DEFAULT
	return role


static func role_label(role: String) -> String:
	## 탱커 | 원딜 | 서포터
	return str(ROLE_LABELS.get(role, ROLE_LABELS[ROLE_DEFAULT]))


static func role_short_label(role: String) -> String:
	## 폭이 좁은 카드용 한 글자 배지: 탱 | 원 | 서
	return str(ROLE_SHORT_LABELS.get(role, ROLE_SHORT_LABELS[ROLE_DEFAULT]))


static func preferred_row(role: String) -> String:
	## 탱커 → 앞열("front"), 원딜·서포터 → 후열("back").
	return ROW_FRONT if role == ROLE_TANK else ROW_BACK


static func row_damage_taken_mult(row: String, role: String) -> float:
	## 앞열 탱커는 받는 피해 0.88(-12%), 앞열 비탱커·후열은 1.0(변화 없음).
	if row == ROW_FRONT and role == ROLE_TANK:
		return TANK_FRONT_DAMAGE_MULT
	return 1.0


static func enemy_hit_damage(raw_dmg: int, target: Dictionary) -> int:
	## 적 단일 공격이 아군 target에게 들어가는 최종 피해 — 진형·포지션 배율(row_damage_taken_mult) 적용.
	var mon_v: Variant = target.get("mon")
	var mon: Dictionary = mon_v if typeof(mon_v) == TYPE_DICTIONARY else {}
	var role := get_role(mon)
	var row := str(target.get("row", preferred_row(role)))
	return maxi(1, int(round(float(raw_dmg) * row_damage_taken_mult(row, role))))


static func slot_row(slot: int) -> String:
	## 출전 슬롯(0~4)의 진형: 0·1 앞열, 2·3·4 후열.
	return ROW_FRONT if slot >= 0 and slot < FRONT_SLOT_COUNT else ROW_BACK


static func slot_matches_role(slot: int, role: String) -> bool:
	## 슬롯 진형이 포지션 추천 진형과 일치하는가(탱커+앞열 / 원딜·서포터+후열).
	return slot_row(slot) == preferred_row(role)


static func formation_slot_lp(side: String, slot: int) -> Vector2:
	## 편성 슬롯(slot 0~4)의 160×144 논리 좌표. 적군은 아군 진형을 좌우 반전(x=160-x)해 마주 본다.
	var s := clampi(slot, 0, FORMATION_SLOTS.size() - 1)
	var entry: Dictionary = FORMATION_SLOTS[s]
	var lx := float(entry["x"])
	if side == "enemy":
		lx = 160.0 - lx
	return Vector2(lx, float(entry["y"]))


static func enemy_target_weight(unit: Dictionary) -> float:
	## 적 AI 단일 공격의 표적 가중치 — 앞열 탱커 2.0, 앞열 비탱커 1.5, 후열 1.0.
	var mon_v: Variant = unit.get("mon")
	var mon: Dictionary = mon_v if typeof(mon_v) == TYPE_DICTIONARY else {}
	var role := get_role(mon)
	var row := str(unit.get("row", preferred_row(role)))
	if row == ROW_FRONT:
		return TARGET_WEIGHT_FRONT_TANK if role == ROLE_TANK else TARGET_WEIGHT_FRONT
	return TARGET_WEIGHT_BACK


static func pick_enemy_target_idx(units: Array, roll: float) -> int:
	## 생존 아군 중 가중치(enemy_target_weight)로 표적 1명을 고른다. roll은 [0,1) 결정적 난수(테스트용).
	## 생존자가 없으면 -1.
	var weights: Array[float] = []
	var total := 0.0
	for u_v in units:
		var w := 0.0
		if typeof(u_v) == TYPE_DICTIONARY:
			var u: Dictionary = u_v
			var mon_v: Variant = u.get("mon")
			if typeof(mon_v) == TYPE_DICTIONARY and int((mon_v as Dictionary).get("hp", 0)) > 0:
				w = enemy_target_weight(u)
		weights.append(w)
		total += w
	if total <= 0.0:
		return -1
	var r := clampf(roll, 0.0, 0.999999) * total
	var acc := 0.0
	var last := -1
	for i in range(weights.size()):
		if weights[i] <= 0.0:
			continue
		last = i
		acc += weights[i]
		if r < acc:
			return i
	return last


# ---- AV(행동치) 개별 턴 큐 ----

static func av_speed(mon: Dictionary) -> float:
	## AV 계산에 쓰는 속도(0 이하 방지).
	return maxf(1.0, float(mon.get("spd", 10)))


static func initial_av(mon: Dictionary) -> float:
	## 전투 시작·행동 종료 시 되돌아가는 기본 행동치.
	return AV_BASE / av_speed(mon)


static func is_unit_alive(unit: Dictionary) -> bool:
	## 사망(hp <= 0) 유닛은 AV 큐·미리보기에서 즉시 빠진다.
	var mon_v: Variant = unit.get("mon")
	if typeof(mon_v) != TYPE_DICTIONARY:
		return false
	return int((mon_v as Dictionary).get("hp", 0)) > 0


static func _av_candidate(av: float, spd: float, tie_roll: float, order: int) -> Dictionary:
	return {"av": av, "spd": spd, "roll": tie_roll, "order": order}


static func _av_comes_before(a: Dictionary, b: Dictionary) -> bool:
	## 공정 동점 처리(아군 우선 편향 없음): ① av 오름차순(1e-6 오차 허용)
	## ② 기본 spd 내림차순 ③ tie_roll 오름차순 ④ 입력 순서.
	var da := float(a.get("av", 0.0))
	var db := float(b.get("av", 0.0))
	if absf(da - db) > AV_EPS:
		return da < db
	var sa := float(a.get("spd", 0.0))
	var sb := float(b.get("spd", 0.0))
	if absf(sa - sb) > AV_EPS:
		return sa > sb
	var ra := float(a.get("roll", 0.5))
	var rb := float(b.get("roll", 0.5))
	if absf(ra - rb) > AV_EPS:
		return ra < rb
	return int(a.get("order", 0)) < int(b.get("order", 0))


static func _pick_earliest(candidates: Array) -> Dictionary:
	var best: Dictionary = {}
	for c_v in candidates:
		var c: Dictionary = c_v
		if best.is_empty() or _av_comes_before(c, best):
			best = c
	return best


static func peek_next_unit(units: Array) -> Dictionary:
	## 생존 유닛 중 다음에 행동할 유닛(av 차감 전). 없으면 빈 Dictionary.
	## units의 각 원소는 { "mon": Dictionary, "av": float, "tie_roll": float } 형태.
	var cands: Array = []
	var order := 0
	for u_v in units:
		var idx := order
		order += 1
		if typeof(u_v) != TYPE_DICTIONARY:
			continue
		var u: Dictionary = u_v
		if not is_unit_alive(u):
			continue
		var mon: Dictionary = u.get("mon", {})
		cands.append(_av_candidate(float(u.get("av", 0.0)), av_speed(mon), float(u.get("tie_roll", 0.5)), idx))
	var best := _pick_earliest(cands)
	if best.is_empty():
		return {}
	return units[int(best["order"])]


static func advance_av_queue(units: Array) -> Dictionary:
	## 다음 행동 유닛을 선택하고 그 유닛의 av(min_av)만큼 모든 생존 유닛의 av를 차감한다.
	## 선택된 유닛의 av 재설정은 행동이 끝난 뒤 reset_unit_av()로 한다(턴 밀기/당기기 훅을 위해 분리).
	## 반환: 선택된 유닛 Dictionary(없으면 {}).
	var next := peek_next_unit(units)
	if next.is_empty():
		return {}
	var min_av := float(next.get("av", 0.0))
	if min_av > 0.0:
		for u_v in units:
			if typeof(u_v) != TYPE_DICTIONARY:
				continue
			var u: Dictionary = u_v
			if is_unit_alive(u):
				u["av"] = maxf(0.0, float(u.get("av", 0.0)) - min_av)
	return next


static func reset_unit_av(unit: Dictionary, spd_mult: float = 1.0) -> float:
	## 행동이 끝난 유닛의 av를 AV_BASE / spd로 재설정한다(spd_mult는 추후 속도 버프 훅).
	var mon_v: Variant = unit.get("mon")
	var mon: Dictionary = mon_v if typeof(mon_v) == TYPE_DICTIONARY else {}
	var spd := av_speed(mon) * maxf(0.01, spd_mult)
	var av := AV_BASE / spd
	unit["av"] = av
	return av


static func shift_unit_av(unit: Dictionary, delta_av: float) -> float:
	## 턴 밀기(양수 av 증가)/당기기(음수 av 감소) 훅. 0 미만으로는 내려가지 않는다.
	var av := maxf(0.0, float(unit.get("av", 0.0)) + delta_av)
	unit["av"] = av
	return av


static func preview_turn_order(units: Array, count: int = 6) -> Array:
	## 실제 AV 시뮬레이션으로 다음 count턴의 행동 순서를 계산한다(실제 유닛의 av는 변경하지 않음).
	## 빠른 유닛이 연속으로 두 번 나오는 경우도 그대로 재현된다.
	var sim: Array = []
	var order := 0
	for u_v in units:
		var idx := order
		order += 1
		if typeof(u_v) != TYPE_DICTIONARY:
			continue
		var u: Dictionary = u_v
		if not is_unit_alive(u):
			continue
		var mon: Dictionary = u.get("mon", {})
		sim.append({
			"av": float(u.get("av", 0.0)),
			"spd": av_speed(mon),
			"roll": float(u.get("tie_roll", 0.5)),
			"order": idx,
			"unit": u,
		})
	var out: Array = []
	var steps := maxi(0, count)
	var guard := 0
	var guard_max := steps * maxi(1, sim.size()) + 16
	while out.size() < steps and not sim.is_empty() and guard < guard_max:
		guard += 1
		var best := _pick_earliest(sim)
		if best.is_empty():
			break
		var min_av := float(best["av"])
		for c_v in sim:
			var c: Dictionary = c_v
			c["av"] = maxf(0.0, float(c["av"]) - min_av)
		best["av"] = AV_BASE / maxf(1.0, float(best["spd"]))
		out.append(best["unit"])
	return out


# ---- 스킬 쿨다운 ----

static func tick_cooldowns(cds: Dictionary) -> void:
	## 유닛의 자기 턴 시작 시 쿨다운을 1씩 감소(0 미만 불가).
	for k in cds.keys():
		cds[k] = maxi(0, int(cds[k]) - 1)


# ---- 디펜스 확률 드롭 ----

static func _roll_floor(minv: int, maxv: int, floor_ratio: float) -> int:
	## index.html rollHarness(): randInt(Math.round(min + (max-min)×f), max)
	return randi_range(int(round(float(minv) + float(maxv - minv) * floor_ratio)), maxv)


static func roll_harness(slot: String, grade: String, town_name: String, bonus: float = 0.0) -> Dictionary:
	## index.html rollHarness() 그대로 — 등급 rollFloor만큼 옵션 하한을 올린다. bonus는 능력치에 더하는 비율.
	var data = _data()
	var hdata: Dictionary = data.harness if data != null else {}
	var floor_map: Dictionary = hdata.get("rollFloor", {"C": 0.0, "B": 0.25, "A": 0.5, "S": 0.78})
	var f := float(floor_map.get(grade, 0.0))
	var slots: Dictionary = hdata.get("slots", {})
	var meta: Dictionary = slots.get(slot, {"baseName": "수호의 하네스"})
	var hp_min := 12 if slot == "body" else 4
	var hp_max := 42 if slot == "body" else 18
	var atk_min := 4 if slot == "gloves" else 1
	var atk_max := 14 if slot == "gloves" else 6
	var def_min := 4 if (slot == "head" or slot == "legs") else 1
	var def_max := 14 if (slot == "head" or slot == "legs") else 6
	return {
		"id": "h_%s" % _new_uid(),
		"slot": slot,
		"grade": grade,
		"name": "%s %s" % [town_name, str(meta.get("baseName", "수호의 하네스"))],
		"hp": int(round(_roll_floor(hp_min, hp_max, f) * (1.0 + bonus))),
		"atk": int(round(_roll_floor(atk_min, atk_max, f) * (1.0 + bonus))),
		"def": int(round(_roll_floor(def_min, def_max, f) * (1.0 + bonus))),
	}


static func make_guardian_mon(species_id: int, level: int, grade: String) -> Dictionary:
	## index.html 디펜스 보상: 수호 도트몬 합류 시 등급 ivGradeFloor만큼 IV 하한을 올려 다시 롤.
	var mon := make_mon(species_id, level)
	var data = _data()
	var hdata: Dictionary = data.harness if data != null else {}
	var floors: Dictionary = hdata.get("ivGradeFloor", {"C": 0.0, "B": 0.2, "A": 0.45, "S": 0.72})
	var f := float(floors.get(grade, 0.0))
	var sp: Dictionary = data.get_species(species_id) if data != null else {}
	var r: Dictionary = sp.get("ivRange", {"hp": [2, 28], "atk": [4, 28], "def": [2, 24]})
	var iv := {}
	for key in ["hp", "atk", "def"]:
		var rr: Array = r.get(key, [2, 24])
		iv[key] = _roll_floor(int(rr[0]), int(rr[1]), f)
	mon["iv"] = iv
	sync_mon_stats(mon, true)
	return mon


static func rand_int(a: int, b: int) -> int:
	return randi_range(a, b)
