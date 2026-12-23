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
const ULT_EXTRA_MULT := 1.35
const NORMAL_SKILL_MULT := 0.42
const FALLBACK_IV := {"hp": 10, "atk": 10, "def": 10}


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


static func make_mon(species_id: int, level: int) -> Dictionary:
	## index.html makeMon(): 종족 기본 스킬 3단일·2범위 + 주머니 + rollIV + calcStats(fullHeal).
	var data = _data()
	var sp: Dictionary = data.get_species(species_id) if data != null else {}
	var iv := roll_iv(species_id)
	var raw_single: Array = sp.get("single", [])
	var raw_aoe: Array = sp.get("aoe", [])
	var single: Array = raw_single.slice(0, 3)
	var aoe: Array = raw_aoe.slice(0, 2)
	var pouch: Array = []
	for key in ["single", "aoe", "extraPouch"]:
		var ids: Variant = sp.get(key, [])
		if typeof(ids) != TYPE_ARRAY:
			continue
		for id in ids:
			if not pouch.has(id):
				pouch.append(id)
	var pp_map := {}
	for id in pouch:
		var sk: Dictionary = data.get_skill(str(id)) if data != null else {}
		pp_map[str(id)] = int(sk.get("pp", 10))

	var mon := {
		"uid": _new_uid(),
		"speciesId": species_id,
		"name": str(sp.get("name", "몬스터")),
		"level": level,
		"hp": 10, "maxHp": 10, "atk": 10, "def": 10, "spd": 10,
		"exp": 0,
		"nextExp": level * 26,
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
	## index.html normalizeMon(): 구버전/불러오기 데이터의 누락 필드를 보정한다.
	var data = _data()
	var sp: Dictionary = data.get_species(int(mon.get("speciesId", 1))) if data != null else {}
	if sp.is_empty() and data != null:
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

	var single_raw: Variant = mon.get("single")
	if typeof(single_raw) != TYPE_ARRAY or (single_raw as Array).size() < 3:
		mon["single"] = sp.get("single", []).slice(0, 3)
	var aoe_raw: Variant = mon.get("aoe")
	if typeof(aoe_raw) != TYPE_ARRAY or (aoe_raw as Array).size() < 2:
		mon["aoe"] = sp.get("aoe", []).slice(0, 2)
	var pouch_raw: Variant = mon.get("pouch")
	if typeof(pouch_raw) != TYPE_ARRAY or (pouch_raw as Array).is_empty():
		var fresh_pouch: Array = []
		for key in ["single", "aoe", "extraPouch"]:
			var ids: Variant = sp.get(key, [])
			if typeof(ids) != TYPE_ARRAY:
				continue
			for id in ids:
				if not fresh_pouch.has(id):
					fresh_pouch.append(id)
		mon["pouch"] = fresh_pouch
	if typeof(mon.get("ppMap")) != TYPE_DICTIONARY:
		mon["ppMap"] = {}
	var pp_map: Dictionary = mon["ppMap"]
	var pouch: Array = mon["pouch"]
	for id in pouch:
		if typeof(pp_map.get(id)) != TYPE_INT and typeof(pp_map.get(id)) != TYPE_FLOAT and typeof(pp_map.get(str(id))) != TYPE_INT and typeof(pp_map.get(str(id))) != TYPE_FLOAT:
			var sk: Dictionary = data.get_skill(str(id)) if data != null else {}
			pp_map[str(id)] = int(sk.get("pp", 10))
	if int(mon.get("level", 1)) < 1:
		mon["level"] = 1
	if int(mon.get("nextExp", 0)) <= 0:
		mon["nextExp"] = int(mon.get("level", 1)) * 26
	sync_mon_stats(mon, false)
	return mon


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


static func add_exp(mon: Dictionary, amount: int) -> void:
	mon["exp"] = int(mon.get("exp", 0)) + amount


static func process_level_ups(mon: Dictionary) -> int:
	## index.html의 `while (exp >= nextExp) { ... syncMonStats(false) }` 루프.
	var ups := 0
	var guard := 0
	while int(mon.get("exp", 0)) >= maxi(1, int(mon.get("nextExp", 26))):
		mon["exp"] = int(mon.get("exp", 0)) - int(mon.get("nextExp", 26))
		mon["level"] = int(mon.get("level", 1)) + 1
		mon["nextExp"] = int(mon["level"]) * 26
		sync_mon_stats(mon, false)
		ups += 1
		guard += 1
		if guard > 1000:
			break
	return ups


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
			ys = [32, 46, 60, 74, 86]
	return Vector2(float(xs[idx % 5]), float(ys[idx % ys.size()]))


# ---- 디펜스 확률 드롭 ----

static func _roll_floor(minv: int, maxv: int, floor_ratio: float) -> int:
	## index.html rollHarness(): randInt(Math.round(min + (max-min)×f), max)
	return randi_range(int(round(float(minv) + float(maxv - minv) * floor_ratio)), maxv)


static func roll_harness(slot: String, grade: String, town_name: String) -> Dictionary:
	## index.html rollHarness() 그대로 — 등급 rollFloor만큼 옵션 하한을 올린다.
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
		"hp": _roll_floor(hp_min, hp_max, f),
		"atk": _roll_floor(atk_min, atk_max, f),
		"def": _roll_floor(def_min, def_max, f),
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
