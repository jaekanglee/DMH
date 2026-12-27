extends RefCounted
## 저장 코드 — 진행 상황을 글자로 옮긴다. "DMH1.<gzip JSON의 base64>.<sha256 앞 8자리>"
## 붙여 넣은 글은 무엇이든 올 수 있으므로, 모두 확인한 뒤에만 GameState에 반영한다.

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const WorldMap := preload("res://scripts/world/world_map.gd")

const PREFIX := "DMH1"
const BACKUP_PATH := "user://save.bak.json"
const MAX_TEXT := 2_000_000
const MAX_BYTES := 1_048_576
const MAX_DEPTH := 16
const MAX_NUMBER := 1.0e12

const ERR_EMPTY := "코드를 붙여 넣어 주세요."
const ERR_PREFIX := "저장 코드가 아니에요. DMH1.로 시작하는 코드를 처음부터 끝까지 다시 복사해 주세요."
const ERR_CUT := "코드가 잘렸거나 바뀌었어요. 처음부터 끝까지 다시 복사해 주세요."
const ERR_CONTENT := "코드 내용이 올바르지 않아요. 원래 기기에서 코드를 새로 복사해 주세요."
const ERR_FUTURE := "더 새로운 버전에서 만든 코드예요. 게임을 새로고침한 뒤 다시 해 주세요."
const ERR_WRITE := "저장하지 못해서 불러오기를 멈췄어요. 저장 공간을 확인한 뒤 다시 해 주세요."


static func export_code() -> String:
	var bytes := JSON.stringify(GameState.to_dict()).to_utf8_buffer()
	var body := Marshalls.raw_to_base64(bytes.compress(FileAccess.COMPRESSION_GZIP))
	return "%s.%s.%s" % [PREFIX, body, _checksum(body)]


static func read_code(text: String) -> Dictionary:
	## {"data": Dictionary} 또는 {"error": 안내 문구}. 상태는 바꾸지 않는다.
	if text.length() > MAX_TEXT:
		return {"error": ERR_CONTENT}
	# 메신저가 넣는 줄바꿈·공백(폭 없는 공백 포함)은 모두 지운다.
	var blank := RegEx.create_from_string("[\\s\\x{00A0}\\x{200B}-\\x{200D}\\x{2028}\\x{2029}\\x{3000}\\x{FEFF}]+")
	var code := blank.sub(text, "", true)
	if code == "":
		return {"error": ERR_EMPTY}
	if not code.begins_with(PREFIX + "."):
		return {"error": ERR_PREFIX}
	var parts := code.split(".")
	if parts.size() != 3 or parts[1] == "" or parts[2] != _checksum(parts[1]):
		return {"error": ERR_CUT}
	var packed := Marshalls.base64_to_raw(parts[1])
	# gzip 머리표가 없으면 풀어 보지 않는다.
	if packed.size() < 18 or packed[0] != 0x1f or packed[1] != 0x8b:
		return {"error": ERR_CONTENT}
	var bytes := packed.decompress_dynamic(MAX_BYTES, FileAccess.COMPRESSION_GZIP)
	if bytes.is_empty():
		return {"error": ERR_CONTENT}
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {"error": ERR_CONTENT}
	var data: Dictionary = json.data
	if not _is_num(data.get("version")):
		return {"error": ERR_CONTENT}
	if data["version"] > GameState.SAVE_VERSION:
		return {"error": ERR_FUTURE}
	if not _shallow(data, 0) or not _valid(data):
		return {"error": ERR_CONTENT}
	_fix_position(data)
	return {"data": data}


static func import_code(text: String) -> String:
	## 성공하면 "", 실패하면 안내 문구. 지금 저장은 BACKUP_PATH에 남긴다.
	var read := read_code(text)
	if read.has("error"):
		return read["error"]
	if GameState.has_save() and DirAccess.copy_absolute(GameState.SAVE_PATH, BACKUP_PATH) != OK:
		return ERR_WRITE
	var before: Dictionary = GameState.to_dict().duplicate(true)
	GameState.from_dict(read["data"])
	if not GameState.save_game():
		GameState.from_dict(before)
		return ERR_WRITE
	return ""


static func summary(data: Dictionary) -> String:
	## read_code()가 돌려준 data의 한 줄 요약.
	var top := 1
	for mon in data["party"]:
		top = maxi(top, clampi(int(mon["level"]), 1, BattleRules.MAX_LEVEL))
	var gold := str(int(data.get("gold", GameState.START_GOLD)))
	var at := gold.length() - 3
	while at > 0 and gold[at - 1] != "-":
		gold = gold.insert(at, ",")
		at -= 3
	return "도트몬 %d마리 · 최고 Lv.%d · %s골드" % [data["party"].size(), top, gold]


static func _checksum(body: String) -> String:
	return body.sha256_text().left(8)


# ---- 내용 확인: from_dict와 화면들이 믿고 쓰는 값의 타입을 본다 ----

static func _is_num(value: Variant) -> bool:
	return (typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT) and is_finite(value) and absf(value) <= MAX_NUMBER


static func _is_count(value: Variant) -> bool:
	return _is_num(value) and value >= 0


static func _is_type(value: Variant, kind: String) -> bool:
	match kind:
		"n":
			return _is_num(value)
		"s":
			return typeof(value) == TYPE_STRING
		"b":
			return typeof(value) == TYPE_BOOL
		"d":
			return typeof(value) == TYPE_DICTIONARY
		"a":
			return typeof(value) == TYPE_ARRAY
	return false


static func _fields(dict: Dictionary, kinds: Dictionary) -> bool:
	## 있는 값만 타입을 확인한다.
	for key in kinds:
		if dict.has(key) and not _is_type(dict[key], kinds[key]):
			return false
	return true


static func _shallow(value: Variant, depth: int) -> bool:
	if typeof(value) != TYPE_DICTIONARY and typeof(value) != TYPE_ARRAY:
		return true
	if depth >= MAX_DEPTH:
		return false
	for child in (value.values() if typeof(value) == TYPE_DICTIONARY else value):
		if not _shallow(child, depth + 1):
			return false
	return true


static func _all_values(dict: Dictionary, check: Callable) -> bool:
	return dict.values().all(check)


static func _valid(data: Dictionary) -> bool:
	if not _fields(data, {"started": "b", "gold": "n", "player": "d", "party": "a", "bag": "d", "dex": "d",
			"bases": "d", "discovered": "d", "harness_bag": "a", "bosses": "d", "boss_wins": "d", "guide": "d"}):
		return false
	if not _fields(data.get("player", {}), {"tx": "n", "ty": "n", "dir": "s"}):
		return false
	var party: Array = data.get("party", [])
	if party.is_empty() or not party.all(_valid_mon):
		return false
	if not data.get("harness_bag", []).all(_valid_gear):
		return false
	var is_bool := func(v: Variant) -> bool: return typeof(v) == TYPE_BOOL
	for key in ["bag", "bosses"]:
		if not _all_values(data.get(key, {}), _is_num):
			return false
	if not _all_values(data.get("boss_wins", {}), _is_count):
		return false
	for key in ["bases", "discovered"]:
		if not _all_values(data.get(key, {}), is_bool):
			return false
	if not _fields(data.get("dex", {}), {"seen": "d", "caught": "d", "rare": "d"}):
		return false
	var guide: Dictionary = data.get("guide", {})
	return _fields(guide, {"crafted": "b", "defended": "b"}) and _is_count(guide.get("step", 0))


static func _valid_mon(mon: Variant) -> bool:
	if typeof(mon) != TYPE_DICTIONARY:
		return false
	for key in ["speciesId", "name", "level", "exp"]:
		if not mon.has(key):
			return false
	if not _fields(mon, {"speciesId": "n", "name": "s", "level": "n", "exp": "n", "nextExp": "n", "trust": "n",
			"hp": "n", "maxHp": "n", "atk": "n", "def": "n", "spd": "n", "uid": "s", "job": "s",
			"ivRevealed": "b", "locked": "b", "rare": "b", "iv": "d", "ppMap": "d", "harness": "d",
			"single": "a", "aoe": "a", "pouch": "a"}):
		return false
	var id: float = mon["speciesId"]
	if id != floorf(id) or not GameData.species.has(str(int(id))):
		return false
	if not _all_values(mon.get("iv", {}), _is_num) or not _all_values(mon.get("ppMap", {}), _is_num):
		return false
	return _all_values(mon.get("harness", {}), func(item: Variant) -> bool: return item == null or _valid_gear(item))


static func _valid_gear(item: Variant) -> bool:
	return typeof(item) == TYPE_DICTIONARY \
		and _fields(item, {"id": "s", "slot": "s", "grade": "s", "name": "s", "hp": "n", "atk": "n", "def": "n",
			"plus": "n", "base": "d"}) \
		and _all_values(item.get("base", {}), _is_num) \
		and GameState.HARNESS_SLOT_ORDER.has(item.get("slot")) and ["C", "B", "A", "S"].has(item.get("grade"))


static func _fix_position(data: Dictionary) -> void:
	## 지도 밖 좌표(또는 좌표 없음)는 시작 마을로 옮긴다. 지도 안의 벽·물은 월드가 보정한다.
	var player: Dictionary = data.get("player", {})
	var x := int(player.get("tx", -1))
	var y := int(player.get("ty", -1))
	if x < 0 or y < 0 or x >= WorldMap.MAP_W or y >= WorldMap.MAP_H:
		var spawn: Array = GameData.get_town(GameState.START_TOWN_ID)["spawn"]
		player["tx"] = spawn[0]
		player["ty"] = spawn[1]
	data["player"] = player
