extends RefCounted
## 정원 생산 규칙 — 화면과 분리된 정적 함수 모음. 수치는 data/garden.json에서 읽는다.
##
## 정원 상태: { "stock": {자원 id: 개수}, "progress": {시설 id: 0~1 진행도}, "last_tick": 유닉스 초 }
## 배정은 몬스터 딕셔너리의 "job"(시설 id, 없으면 "")에 둔다.
## 접속 중 갱신과 미접속 정산이 같은 advance()를 쓴다.

const STEP_SECONDS := 1.0
const EPS := 1e-6


static func _config() -> Dictionary:
	return ((Engine.get_main_loop() as SceneTree).root.get_node("GameData")).garden


static func facility(facility_id: String) -> Dictionary:
	return _config()["facilities"].get(facility_id, {})


static func recipe(grade: String) -> Dictionary:
	return _config()["recipes"].get(grade, {})


static func resource_name(resource_id: String) -> String:
	return str(_config()["resources"][resource_id]["name"])


static func new_garden() -> Dictionary:
	var stock := {}
	for id in _config()["resources"]:
		stock[id] = 0
	return {"stock": stock, "progress": {}, "last_tick": 0}


static func sanitize(raw: Variant) -> Dictionary:
	## 저장값 보정: 없는 값·잘못된 타입은 기본값, 재고는 0~상한으로 자른다.
	var out := new_garden()
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	var stock: Variant = raw.get("stock")
	if typeof(stock) == TYPE_DICTIONARY:
		for id in out["stock"]:
			out["stock"][id] = clampi(int(_number(stock.get(id))), 0, int(_config()["stockCap"]))
	var progress: Variant = raw.get("progress")
	if typeof(progress) == TYPE_DICTIONARY:
		for id in _config()["facilities"]:
			out["progress"][id] = clampf(_number(progress.get(id)), 0.0, 1.0)
	out["last_tick"] = int(_number(raw.get("last_tick")))
	return out


static func _number(value: Variant) -> float:
	return float(value) if typeof(value) in [TYPE_INT, TYPE_FLOAT] else 0.0


static func unit_seconds(mon: Dictionary, facility_id: String) -> float:
	## 몬스터 1마리가 1개를 만드는 데 걸리는 초. 적성 속성이 맞으면 빠르고, 레벨마다 조금씩 빨라진다.
	var cfg := _config()
	var data := (Engine.get_main_loop() as SceneTree).root.get_node("GameData")
	var el := str(data.get_species(int(mon.get("speciesId", 1))).get("el", ""))
	var rate := 1.0 + float(cfg["levelBonus"]) * float(int(mon.get("level", 1)) - 1)
	if el == str(facility(facility_id).get("el", "")):
		rate *= float(cfg["aptitudeMult"])
	return float(cfg["unitSeconds"]) / rate


static func advance(garden: Dictionary, party: Array, seconds: float) -> void:
	## seconds 동안의 생산을 garden에 반영한다. 1초씩 진행해 채광 → 제련이 자연스럽게 이어진다.
	var facilities: Dictionary = _config()["facilities"]
	var cap := int(_config()["stockCap"])
	var rates := {}
	for mon in party:
		var job := str(mon.get("job", ""))
		if facilities.has(job):
			rates[job] = float(rates.get(job, 0.0)) + 1.0 / unit_seconds(mon, job)
	if rates.is_empty():
		return
	var stock: Dictionary = garden["stock"]
	var progress: Dictionary = garden["progress"]
	var remaining := seconds
	while remaining > 0.0:
		var dt := minf(STEP_SECONDS, remaining)
		remaining -= dt
		for id in facilities:
			if not rates.has(id):
				continue
			var fac: Dictionary = facilities[id]
			if int(stock[fac["output"]]) >= cap or not _can_consume(stock, fac):
				continue
			var p := float(progress.get(id, 0.0)) + float(rates[id]) * dt
			if p >= 1.0 - EPS:
				p = maxf(0.0, p - 1.0)
				_spend_materials(stock, fac["input"])
				stock[fac["output"]] = int(stock[fac["output"]]) + 1
			progress[id] = p


static func tick(garden: Dictionary, party: Array, now: int) -> void:
	## 마지막 정산 이후 흐른 시간만큼 생산한다. 첫 정산이거나 시계가 뒤로 갔으면 기준 시각만 맞춘다.
	var last := int(garden["last_tick"])
	garden["last_tick"] = now
	if last > 0 and now > last:
		advance(garden, party, float(mini(now - last, int(_config()["maxOfflineSeconds"]))))


static func _has_materials(stock: Dictionary, materials: Dictionary) -> bool:
	for id in materials:
		if int(stock[id]) < int(materials[id]):
			return false
	return true


static func _can_consume(stock: Dictionary, fac: Dictionary) -> bool:
	## 재료를 쓰고도 keep만큼 남아야 일한다 — 제련소가 C등급 제작용 광석까지 녹이지 않게 한다.
	var keep: Dictionary = fac.get("keep", {})
	for id in fac["input"]:
		if int(stock[id]) < int(fac["input"][id]) + int(keep.get(id, 0)):
			return false
	return true


static func _spend_materials(stock: Dictionary, materials: Dictionary) -> void:
	for id in materials:
		stock[id] = int(stock[id]) - int(materials[id])


static func pay_recipe(garden: Dictionary, grade: String) -> bool:
	var materials: Dictionary = recipe(grade)["materials"]
	if not _has_materials(garden["stock"], materials):
		return false
	_spend_materials(garden["stock"], materials)
	return true


static func apply_raid_loss(garden: Dictionary) -> Dictionary:
	## 방어 실패: 자원별로 일정 비율을 잃는다. 반환: { 자원 id: 잃은 개수 } (0개는 제외).
	var lost := {}
	for id in garden["stock"]:
		var n := int(floor(float(garden["stock"][id]) * float(_config()["raidLossRatio"])))
		if n > 0:
			garden["stock"][id] = int(garden["stock"][id]) - n
			lost[id] = n
	return lost
