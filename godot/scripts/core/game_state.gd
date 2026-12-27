extends Node
## GameState 오토로드 — 진행 상태와 user://save.json 저장/불러오기.
## HTML5 버전의 state(메타·플레이어·파티·가방·도감·거점·발견 마을·하네스 가방)를
## 한 파일로 합쳤다. 필드 이름은 HTML5 버전과 1:1로 맞춰 이관 시 대조하기 쉽게 했다.

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const GardenRules := preload("res://scripts/garden/garden_rules.gd")
const GuideRules := preload("res://scripts/core/guide_rules.gd")

signal gold_changed(amount: int)
signal party_changed()
signal town_discovered(town_id: String)
signal base_claimed(town_id: String)
signal harness_bag_changed()
signal bag_changed()
signal garden_changed()

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 1
const START_GOLD := 400
const START_TOWN_ID := "gold"
const START_BAG := {"ball": 8, "potion": 4, "berry": 1, "scroll": 1}
const MAX_HARNESS_BAG := 30
## 놓아줄 때 레벨당 돌려받는 골드. 볼 값(100G)보다 싸게 두어 잡아서 되파는 벌이가 되지 않게 한다.
const RELEASE_GOLD_PER_LEVEL := 5
const HARNESS_SLOT_ORDER := ["head", "body", "gloves", "legs"]
const SKILL_SLOT_COUNTS := {"single": 3, "aoe": 2}

var started: bool = false
var gold: int = START_GOLD
var tx: int = 0
var ty: int = 0
var dir: String = "down"

## 파티/도감/가방/하네스 데이터는 index.html의 몬스터·하네스 딕셔너리 구조를 그대로 담는다.
var party: Array[Dictionary] = []
var bag: Dictionary = {"ball": 8, "potion": 4, "berry": 1, "scroll": 1}
var dex: Dictionary = {"seen": {}, "caught": {}}
var bases: Dictionary = {}
var discovered: Dictionary = {"gold": true}
var harness_bag: Array[Dictionary] = []
## 보스 id → 마지막으로 이긴 유닉스 초
var bosses: Dictionary = {}
## 보스 id → 이긴 횟수. 이길수록 다음 도전이 강해지고 보상도 좋아진다.
var boss_wins: Dictionary = {}
var garden: Dictionary = {}
## 첫 할 일 안내 진행: {"step": 단계 번호, "crafted"·"defended": 해낸 일}
var guide: Dictionary = GuideRules.new_guide()


func _ready() -> void:
	new_game()


func new_game() -> void:
	started = false
	gold = START_GOLD
	dir = "down"
	party.clear()
	bag = START_BAG.duplicate(true)
	dex = {"seen": {}, "caught": {}}
	bases = {}
	bosses = {}
	boss_wins = {}
	discovered = {"gold": true}
	harness_bag.clear()
	garden = GardenRules.new_garden()
	guide = GuideRules.new_guide()
	_place_at_town_spawn(START_TOWN_ID)
	gold_changed.emit(gold)
	party_changed.emit()
	harness_bag_changed.emit()
	bag_changed.emit()


func _place_at_town_spawn(town_id: String) -> void:
	var town: Dictionary = GameData.get_town(town_id)
	var spawn: Array = town.get("spawn", [0, 0])
	tx = int(spawn[0]) if spawn.size() >= 2 else 0
	ty = int(spawn[1]) if spawn.size() >= 2 else 0


# ---- 상태 변경 헬퍼 (시그널 포함) ----

func add_gold(amount: int) -> void:
	gold += amount
	gold_changed.emit(gold)


func spend_gold(amount: int) -> bool:
	if amount < 0 or gold < amount:
		return false
	gold -= amount
	gold_changed.emit(gold)
	return true


func add_mon(mon: Dictionary) -> void:
	party.append(mon)
	party_changed.emit()


func is_locked(mon: Dictionary) -> bool:
	## 놓아주기 잠금. 직접 바꾼 적이 없으면 희귀색만 잠겨 있다.
	return bool(mon.get("locked", mon.get("rare", false)))


func toggle_lock(party_idx: int) -> void:
	var mon: Dictionary = party[party_idx]
	mon["locked"] = not is_locked(mon)
	save_game()
	party_changed.emit()


func move_to_front(party_idx: int) -> void:
	party.push_front(party.pop_at(party_idx))
	save_game()
	party_changed.emit()


func release_value(mon: Dictionary) -> int:
	return int(mon["level"]) * RELEASE_GOLD_PER_LEVEL


func release_error(party_idx: int) -> String:
	## 놓아줄 수 없는 까닭. 놓아줄 수 있으면 "".
	if party_idx < 0 or party_idx >= party.size():
		return "도트몬을 찾을 수 없어요."
	var mon: Dictionary = party[party_idx]
	if is_locked(mon):
		return "잠겨 있어요. 잠금을 먼저 풀어 주세요."
	var others := party.duplicate()
	others.remove_at(party_idx)
	if not others.any(BattleRules.can_fight):
		return "싸울 수 있는 도트몬이 1마리는 남아야 해요."
	if harness_bag.size() + _worn_gear(mon).size() > MAX_HARNESS_BAG:
		return "장비 가방이 가득 차서 장비를 돌려받을 수 없어요."
	return ""


func release_mon(party_idx: int, now: int = -1) -> String:
	## 도트몬을 놓아주고 골드와 장비를 돌려받는다. 성공하면 "", 실패하면 안내 문구를 돌려준다.
	var error := release_error(party_idx)
	if error != "":
		return error
	tick_garden(now)  # 일하던 몫을 먼저 정산한다
	var mon: Dictionary = party.pop_at(party_idx)
	for item in _worn_gear(mon):
		harness_bag.push_front(item)
	add_gold(release_value(mon))
	save_game()
	harness_bag_changed.emit()
	party_changed.emit()
	return ""


func _worn_gear(mon: Dictionary) -> Array:
	return mon["harness"].values().filter(func(item: Variant) -> bool: return typeof(item) == TYPE_DICTIONARY)


func dex_state(species_id: int) -> String:
	## 도감 기록 단계: "caught"(포획) | "seen"(발견) | ""(미발견)
	for state in ["caught", "seen"]:
		if dex.get(state, {}).has(str(species_id)):
			return state
	return ""


func record_rare(mon: Dictionary) -> void:
	## 색이 다른 개체를 얻었으면 도감에 따로 기록한다.
	if not bool(mon.get("rare", false)):
		return
	if typeof(dex.get("rare")) != TYPE_DICTIONARY:
		dex["rare"] = {}
	dex["rare"][str(mon["speciesId"])] = true


func dex_has_rare(species_id: int) -> bool:
	return dex.get("rare", {}).has(str(species_id))


func dex_count(state: String) -> int:
	## 해당 단계에 이른 종 수. 포획한 종은 발견에도 포함한다.
	return GameData.species.keys().filter(func(id: String) -> bool:
		var current := dex_state(int(id))
		return current == "caught" or (current != "" and current == state)).size()


func discover_town(town_id: String) -> bool:
	if discovered.get(town_id, false):
		return false
	discovered[town_id] = true
	town_discovered.emit(town_id)
	return true


func claim_base(town_id: String) -> bool:
	if bases.get(town_id, false):
		return false
	bases[town_id] = true
	discover_town(town_id)
	base_claimed.emit(town_id)
	return true


func add_harness(harness: Dictionary) -> int:
	## 최신 항목을 맨 앞에 넣는다. MAX_HARNESS_BAG(30)을 넘으면 원래 있던 것 중 가장 낮은 것을
	## 분해해 부품으로 돌려준다. 반환: 얻은 부품 수(넘치지 않았으면 -1).
	harness_bag.push_front(harness)
	var gained := -1
	while harness_bag.size() > MAX_HARNESS_BAG:
		var item: Dictionary = harness_bag.pop_at(_weakest_bag_index())
		var parts := clampi(GardenRules.dismantle_parts(item), 0, maxi(0, _part_room()))
		garden["stock"]["part"] = int(garden["stock"]["part"]) + parts
		gained = maxi(gained, 0) + parts
	harness_bag_changed.emit()
	if gained > 0:
		garden_changed.emit()
	return gained


func _weakest_bag_index() -> int:
	## 방금 넣은 0번을 빼고: 등급이 낮고, 강화가 낮고, 오래된(뒤쪽) 순.
	var ranks: Dictionary = GameData.harness.get("gradeRank", {})
	var worst := 1
	var worst_key := [INF, INF]
	for i in range(1, harness_bag.size()):
		var key := [float(ranks.get(str(harness_bag[i].get("grade", "C")), 0)), float(GardenRules.plus_of(harness_bag[i]))]
		if key <= worst_key:
			worst = i
			worst_key = key
	return worst


func _part_room() -> int:
	return int(GameData.garden["stockCap"]) - int(garden["stock"]["part"])


func boss_rest_left(boss_id: String, now: int = -1) -> int:
	## 이긴 보스가 다시 나타날 때까지 남은 초. 0이면 도전할 수 있다.
	if not bosses.has(boss_id):
		return 0
	var elapsed := _now(now) - int(bosses[boss_id])
	return clampi(GameData.boss_rest_seconds - elapsed, 0, GameData.boss_rest_seconds)


func boss_now(boss_id: String) -> Dictionary:
	## 이긴 횟수만큼 강해진 지금의 보스 정보. 만렙에 닿으면 더 강해지지 않는다.
	var boss: Dictionary = GameData.bosses[boss_id].duplicate()
	var rule: Dictionary = GameData.boss_rematch
	var room := BattleRules.MAX_LEVEL - int(boss["level"])
	var wins := int(boss_wins.get(boss_id, 0))
	var steps := mini(wins, ceili(room / float(rule["level"])))
	var levels := mini(steps * int(rule["level"]), room)
	boss["level"] = int(boss["level"]) + levels
	boss["minionLevel"] = int(boss["minionLevel"]) + levels
	boss["gold"] = int(round(float(boss["gold"]) * (1.0 + steps * float(rule["gold"]))))
	boss["gearBonus"] = steps * float(rule["gear"])
	if wins >= int(rule["sGradeWins"]):
		boss["grade"] = "S"
	return boss


func use_bag_item(item_id: String, count: int = 1) -> bool:
	if count <= 0:
		return false
	var have := int(bag.get(item_id, 0))
	if have < count:
		return false
	bag[item_id] = have - count
	bag_changed.emit()
	return true


# ---- 정원 (규칙은 garden_rules.gd) ----

func _now(now: int) -> int:
	return now if now >= 0 else int(Time.get_unix_time_from_system())


func tick_garden(now: int = -1) -> void:
	## 마지막 정산 이후의 생산을 반영한다. now는 유닉스 초(생략하면 현재 시각).
	GardenRules.tick(garden, party, _now(now))
	garden_changed.emit()


func assign_job(party_idx: int, facility_id: String, now: int = -1) -> String:
	## 도트몬을 시설에 배정한다(facility_id가 ""이면 해제). 성공하면 "", 실패하면 안내 문구를 돌려준다.
	if party_idx < 0 or party_idx >= party.size():
		return "도트몬을 찾을 수 없어요."
	var mon: Dictionary = party[party_idx]
	var current := str(mon.get("job", ""))
	if facility_id == current:
		return ""
	if facility_id != "":
		var fac := GardenRules.facility(facility_id)
		if fac.is_empty():
			return "없는 시설이에요."
		if claimed_base_count() <= 0:
			return "거점을 먼저 활성화해 주세요."
		if claimed_base_count() < int(fac["bases"]):
			return "거점 %d곳을 활성화해야 %s에 배정할 수 있어요." % [int(fac["bases"]), str(fac["name"])]
		if int(mon.get("hp", 0)) <= 0:
			return "기절한 도트몬은 일할 수 없어요."
		if party.filter(func(m: Dictionary) -> bool: return str(m.get("job", "")) == facility_id).size() >= int(fac["seats"]):
			return "%s 자리가 가득 찼어요." % str(fac["name"])
		if current == "" and party.filter(BattleRules.can_fight).size() <= 1:
			return "싸울 수 있는 도트몬이 최소 1마리는 남아야 해요."
	tick_garden(now)
	mon["job"] = facility_id
	party_changed.emit()
	return ""


func evolve_mon(party_idx: int, now: int = -1) -> String:
	## 파티 도트몬을 진화시킨다. 성공하면 "", 실패하면 안내 문구를 돌려준다.
	if party_idx < 0 or party_idx >= party.size():
		return "도트몬을 찾을 수 없어요."
	var mon: Dictionary = party[party_idx]
	if not BattleRules.can_evolve(mon):
		return "아직 진화할 수 없어요."
	tick_garden(now)  # 속성이 바뀌면 적성도 바뀌므로 진화 전 생산을 먼저 정산한다
	BattleRules.evolve(mon)
	for key in ["seen", "caught"]:
		if typeof(dex.get(key)) != TYPE_DICTIONARY:
			dex[key] = {}
		dex[key][str(mon["speciesId"])] = true
	record_rare(mon)
	save_game()
	party_changed.emit()
	return ""


func craft_harness(slot: String, grade: String) -> String:
	## 정원 공방 제작. 성공하면 "", 실패하면 안내 문구를 돌려주고 아무것도 소모하지 않는다.
	var recipe := GardenRules.recipe(grade)
	if recipe.is_empty() or not HARNESS_SLOT_ORDER.has(slot):
		return "제작할 수 없는 장비예요."
	if harness_bag.size() >= MAX_HARNESS_BAG:
		return "장비 가방이 가득 찼어요."
	if gold < int(recipe["gold"]):
		return "골드가 부족해요."
	if not GardenRules.pay_recipe(garden, grade):
		return "재료가 부족해요."
	spend_gold(int(recipe["gold"]))
	add_harness(BattleRules.roll_harness(slot, grade, "정원"))
	guide["crafted"] = true
	garden_changed.emit()
	return ""


func enhance_harness(item: Dictionary) -> String:
	## 가방이나 착용 중인 하네스를 한 단계 강화한다. 실패 확률은 없고, 안내 문구를 돌려줄 때는 아무것도 쓰지 않는다.
	var is_item := func(v: Variant) -> bool: return is_same(v, item)
	var wearer := {}
	for mon in party:
		if _worn_gear(mon).any(is_item):
			wearer = mon
	if wearer.is_empty() and not harness_bag.any(is_item):
		return "강화할 장비를 찾을 수 없어요."
	var cost := GardenRules.enhance_cost(item)
	if cost.is_empty():
		return "이미 최대로 강화했어요."
	if gold < int(cost["gold"]):
		return "골드가 부족해요."
	if not GardenRules.pay_enhance(garden, item):
		return "재료가 부족해요."
	spend_gold(int(cost["gold"]))
	GardenRules.apply_enhance(item)
	harness_bag_changed.emit()
	garden_changed.emit()
	if not wearer.is_empty():
		BattleRules.sync_mon_stats(wearer, false)
		party_changed.emit()
	return ""


func dismantle_harness(bag_idx: int) -> String:
	## 가방의 하네스를 부품으로 바꾼다. 성공하면 "", 실패하면 안내 문구.
	if bag_idx < 0 or bag_idx >= harness_bag.size():
		return "분해할 장비를 찾을 수 없어요."
	var parts := GardenRules.dismantle_parts(harness_bag[bag_idx])
	if parts > _part_room():
		return "부품 창고가 가득 찼어요."
	harness_bag.remove_at(bag_idx)
	garden["stock"]["part"] = int(garden["stock"]["part"]) + parts
	harness_bag_changed.emit()
	garden_changed.emit()
	return ""


# ---- 첫 할 일 안내 (단계와 조건은 guide_rules.gd) ----

func guide_step() -> Dictionary:
	## 지금 할 일. 모두 끝냈으면 빈 딕셔너리.
	var step := int(guide["step"])
	return GuideRules.STEPS[step] if step < GuideRules.STEPS.size() else {}


func advance_guide() -> String:
	## 지금 할 일을 끝냈으면 보상을 주고 다음 단계로 넘긴 뒤 보상 문구를 돌려준다. 아니면 "".
	var step := guide_step()
	if step.is_empty() or not GuideRules.is_done(step["id"], self):
		return ""
	guide["step"] = int(guide["step"]) + 1
	add_gold(int(step.get("gold", 0)))
	for id in step.get("bag", {}):
		bag[id] = int(bag.get(id, 0)) + int(step["bag"][id])
	for id in step.get("stock", {}):
		garden["stock"][id] = int(garden["stock"][id]) + int(step["stock"][id])
	bag_changed.emit()
	save_game()
	return step["reward_text"]


# ---- UI용 상태 변경 API (장비·스킬·소모품) ----

func equip_harness(party_idx: int, slot: String, bag_idx: int) -> bool:
	## 하네스 가방의 bag_idx 장비를 party_idx 몬스터의 slot에 장착한다.
	## index.html openSlotEquipScreen(): 가방에서 꺼내고, 기존 장비는 가방 맨 뒤로 push.
	if party_idx < 0 or party_idx >= party.size():
		return false
	if not HARNESS_SLOT_ORDER.has(slot):
		return false
	if bag_idx < 0 or bag_idx >= harness_bag.size():
		return false
	var picked: Dictionary = harness_bag[bag_idx]
	if str(picked.get("slot", "")) != slot:
		return false
	var mon: Dictionary = party[party_idx]
	var harness: Dictionary = _ensure_harness(mon)
	var prev: Variant = harness.get(slot)
	harness_bag.remove_at(bag_idx)
	if typeof(prev) == TYPE_DICTIONARY:
		var prev_item: Dictionary = prev
		harness_bag.append(prev_item)
	harness[slot] = picked
	# index.html openSlotEquipScreen(): 착용 직후 syncMonStats(false) + saveGame(false).
	# 스탯을 먼저 동기화한 뒤 시그널을 보내 UI가 갱신된 HP·maxHp·atk·def·spd를 바로 표시하게 한다.
	BattleRules.sync_mon_stats(mon, false)
	save_game()
	harness_bag_changed.emit()
	party_changed.emit()
	return true


func unequip_harness(party_idx: int, slot: String) -> bool:
	## index.html openSlotEquipScreen() 해제: 해제 장비는 가방 맨 앞으로 unshift.
	## index.html은 해제 시 30개 한도를 막지 않는다 (한도는 add_harness 드롭 때만 적용).
	if party_idx < 0 or party_idx >= party.size():
		return false
	if not HARNESS_SLOT_ORDER.has(slot):
		return false
	var mon: Dictionary = party[party_idx]
	var harness: Variant = mon.get("harness")
	if typeof(harness) != TYPE_DICTIONARY:
		return false
	var harness_dict: Dictionary = harness
	var cur: Variant = harness_dict.get(slot)
	if typeof(cur) != TYPE_DICTIONARY:
		return false
	var cur_item: Dictionary = cur
	harness_dict[slot] = null
	harness_bag.push_front(cur_item)
	# index.html openSlotEquipScreen(): 해제 직후 syncMonStats(false) + saveGame(false).
	BattleRules.sync_mon_stats(mon, false)
	save_game()
	harness_bag_changed.emit()
	party_changed.emit()
	return true


func swap_skill(party_idx: int, kind: String, idx: int, skill_id: String) -> bool:
	## 스킬 주머니(pouch)의 skill_id를 kind("single"/"aoe")의 idx 슬롯에 장착한다.
	## index.html openMonDetail(): 주머니 스킬만, 같은 kind 슬롯끼리만 교체한다.
	## 레벨별 해금으로 슬롯이 비어 있을 수 있어(idx가 현재 장착 수보다 뒤면) 다음 빈자리에 붙인다.
	if party_idx < 0 or party_idx >= party.size():
		return false
	if not SKILL_SLOT_COUNTS.has(kind):
		return false
	var cap := int(SKILL_SLOT_COUNTS[kind])
	if idx < 0 or idx >= cap:
		return false
	var skill: Dictionary = GameData.get_skill(skill_id)
	if skill.is_empty() or str(skill.get("kind", "")) != kind:
		return false
	var mon: Dictionary = party[party_idx]
	if not _mon_pouch(mon).has(skill_id):
		return false
	var slots: Variant = mon.get(kind)
	var slot_arr: Array = []
	if typeof(slots) == TYPE_ARRAY:
		for v in slots:
			if typeof(v) != TYPE_STRING and typeof(v) != TYPE_STRING_NAME:
				continue
			var sid := str(v)
			if sid != "" and not slot_arr.has(sid):
				slot_arr.append(sid)
	if slot_arr.size() > cap:
		slot_arr.resize(cap)
	if idx < slot_arr.size():
		slot_arr[idx] = skill_id
	elif slot_arr.size() < cap:
		slot_arr.append(skill_id)
	else:
		return false
	mon[kind] = slot_arr
	party_changed.emit()
	return true


func use_bag_item_on_lead(item_id: String) -> bool:
	## index.html openBag() 소모품 탭: potion=선두 HP +35, berry=선두 HP 완전 회복,
	## scroll=선두 신뢰도 +5 (gainTrust: Lv.5 이하 +1 보너스, 최대 100).
	## index.html은 HP 만땅/기절 여부를 가리지 않고 소모한다. party가 비었을 때만 막는다.
	if party.is_empty():
		return false
	if item_id != "potion" and item_id != "berry" and item_id != "scroll":
		return false
	if not use_bag_item(item_id, 1):
		return false
	var lead: Dictionary = party[0]
	if item_id == "potion":
		var max_hp := int(lead.get("maxHp", 0))
		lead["hp"] = mini(max_hp, int(lead.get("hp", 0)) + 35)
	elif item_id == "berry":
		lead["hp"] = int(lead.get("maxHp", 0))
	elif item_id == "scroll":
		var trust := int(lead.get("trust", 0))
		var bonus := 1 if int(lead.get("level", 99)) <= 5 else 0
		lead["trust"] = mini(100, trust + 5 + bonus)
	party_changed.emit()
	return true


func _ensure_harness(mon: Dictionary) -> Dictionary:
	## index.html normalizeMon(): harness가 없으면 4슬롯 빈 딕셔너리로 보정.
	var harness: Variant = mon.get("harness")
	if typeof(harness) == TYPE_DICTIONARY:
		return harness
	var fresh: Dictionary = {"head": null, "body": null, "gloves": null, "legs": null}
	mon["harness"] = fresh
	return fresh


func _mon_pouch(mon: Dictionary) -> Array:
	## pouch가 없으면 현재 레벨까지 해금된 스킬로 보정한다(레벨별 스킬 해금).
	var pouch: Variant = mon.get("pouch")
	if typeof(pouch) == TYPE_ARRAY:
		var pouch_arr: Array = pouch
		if not pouch_arr.is_empty():
			return pouch_arr
	var derived: Array = []
	var level := maxi(1, int(mon.get("level", 1)))
	for id in BattleRules.unlocked_skill_ids(int(mon.get("speciesId", 0)), level):
		var sid := str(id)
		if sid != "" and not derived.has(sid):
			derived.append(sid)
	return derived


func claimed_base_count() -> int:
	var count := 0
	for town_id in bases:
		if bases[town_id]:
			count += 1
	return count


# ---- 저장 / 불러오기 ----

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"started": started,
		"gold": gold,
		"player": {"tx": tx, "ty": ty, "dir": dir},
		"party": party,
		"bag": bag,
		"dex": dex,
		"bases": bases,
		"discovered": discovered,
		"harness_bag": harness_bag,
		"bosses": bosses,
		"boss_wins": boss_wins,
		"garden": garden,
		"guide": guide,
	}


func save_game() -> bool:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("GameState: 저장 파일을 열 수 없습니다 (%s)" % SAVE_PATH)
		return false
	file.store_string(JSON.stringify(to_dict(), "\t"))
	file.close()
	return true


func load_game() -> bool:
	if not has_save():
		return false
	var text := FileAccess.get_file_as_string(SAVE_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("GameState: 저장 파일을 해석할 수 없습니다 (%s)" % SAVE_PATH)
		return false
	from_dict(parsed)
	return true


func from_dict(raw: Dictionary) -> void:
	## JSON.parse_string()은 숫자를 전부 float로 돌려주므로 정수값은 int로 되돌린 뒤 반영한다.
	var data: Dictionary = _normalize_numbers(raw)
	started = bool(data.get("started", false))
	gold = int(data.get("gold", START_GOLD))
	var player: Variant = data.get("player", {})
	if typeof(player) == TYPE_DICTIONARY:
		tx = int(player.get("tx", tx))
		ty = int(player.get("ty", ty))
		dir = str(player.get("dir", "down"))
		if dir == "":
			dir = "down"

	party.clear()
	for entry in data.get("party", []):
		if typeof(entry) == TYPE_DICTIONARY:
			## 불러오기 시 현재 레벨 기준으로 해금된 스킬만 갖도록 보정한다.
			party.append(BattleRules.normalize_mon(entry))
			if GardenRules.facility(str(entry.get("job", ""))).is_empty():
				entry["job"] = ""
			for item in _worn_gear(entry):
				GardenRules.sanitize_gear(item)
	garden = GardenRules.sanitize(data.get("garden"))

	var loaded_bag: Variant = data.get("bag", {})
	if typeof(loaded_bag) == TYPE_DICTIONARY:
		bag = loaded_bag
	else:
		bag = START_BAG.duplicate(true)

	var loaded_dex: Variant = data.get("dex", {"seen": {}, "caught": {}})
	dex = loaded_dex if typeof(loaded_dex) == TYPE_DICTIONARY else {"seen": {}, "caught": {}}

	var loaded_bases: Variant = data.get("bases", {})
	bases = loaded_bases if typeof(loaded_bases) == TYPE_DICTIONARY else {}

	var loaded_discovered: Variant = data.get("discovered", {})
	discovered = loaded_discovered if typeof(loaded_discovered) == TYPE_DICTIONARY else {}
	discovered[START_TOWN_ID] = true
	for town_id in bases:
		if bases[town_id]:
			discovered[town_id] = true

	harness_bag.clear()
	for entry in data.get("harness_bag", []):
		if typeof(entry) == TYPE_DICTIONARY:
			GardenRules.sanitize_gear(entry)
			harness_bag.append(entry)

	var loaded_bosses: Variant = data.get("bosses", {})
	bosses = loaded_bosses if typeof(loaded_bosses) == TYPE_DICTIONARY else {}
	boss_wins = {}
	var loaded_wins: Variant = data.get("boss_wins")
	if typeof(loaded_wins) == TYPE_DICTIONARY:
		boss_wins = loaded_wins
	else:
		for boss_id in bosses:  # 횟수를 세기 전의 저장
			boss_wins[boss_id] = 1

	GuideRules.sanitize(data.get("guide"), self)

	gold_changed.emit(gold)
	party_changed.emit()
	harness_bag_changed.emit()
	bag_changed.emit()


func _normalize_numbers(value: Variant) -> Variant:
	## JSON 숫자(float) 중 정수값을 int로 복원한다. (예: 8.0 → 8)
	if typeof(value) == TYPE_FLOAT:
		var f: float = value
		if is_finite(f) and f == floor(f):
			return int(f)
		return f
	if typeof(value) == TYPE_DICTIONARY:
		var out_dict: Dictionary = {}
		for key in value:
			out_dict[key] = _normalize_numbers(value[key])
		return out_dict
	if typeof(value) == TYPE_ARRAY:
		var out_arr: Array = []
		for item in value:
			out_arr.append(_normalize_numbers(item))
		return out_arr
	return value
