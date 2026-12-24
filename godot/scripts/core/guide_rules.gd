extends RefCounted
## 첫 할 일 안내 — 단계 목록과 완료 조건. 진행 상태는 GameState.guide에 둔다.
## 되도록 현재 상태로 완료를 판정하고, 상태에 남지 않는 일(제작·방어 승리)만 표시(flag)로 기록한다.

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const SQUAD_SIZE := 4

const STEPS := [
	{"id": "catch", "title": "동료 1마리 잡기", "hint": "풀숲에서 야생을 만나면 체력을 깎고 별빛볼을 던져요.",
		"reward_text": "별빛볼 3개", "bag": {"ball": 3}},
	{"id": "base", "title": "거점 코어 활성화하기", "hint": "마을 가운데 코어 앞에서 A를 눌러요.",
		"reward_text": "100G", "gold": 100},
	{"id": "work", "title": "정원에서 일 맡기기", "hint": "코어를 다시 눌러 정원에 가서 시설을 탭하고 동료를 골라요.",
		"reward_text": "광석 5개 · 목재 5개", "stock": {"ore": 5, "wood": 5}},
	{"id": "craft", "title": "첫 장비 만들기", "hint": "광석 10개와 목재 10개가 모이면 정원 공방에서 C등급을 만들어요.",
		"reward_text": "상처약 2개", "bag": {"potion": 2}},
	{"id": "equip", "title": "장비 끼우기", "hint": "메뉴 > 파티에서 동료를 고르고 장비 칸을 탭해요.",
		"reward_text": "신뢰의 간식 1개", "bag": {"scroll": 1}},
	{"id": "squad", "title": "싸울 동료 4마리 모으기", "hint": "정원에서 일하는 동료는 세지 않아요. 별빛볼은 상점에서 팔아요.",
		"reward_text": "별빛볼 3개", "bag": {"ball": 3}},
	{"id": "defend", "title": "금빛마을 습격 막기", "hint": "거점 코어에서 습격 방어 시작을 눌러요.",
		"reward_text": "300G · 황금열매 1개", "gold": 300, "bag": {"berry": 1}},
	{"id": "boss", "title": "첫 보스 이기기", "hint": "물결항구 남쪽 바닷가에 파도 대왕이 있어요. Lv.10쯤에 장비를 갖추고 도전해요.",
		"reward_text": "500G · 황금열매 2개", "gold": 500, "bag": {"berry": 2}},
]


static func new_guide() -> Dictionary:
	return {"step": 0, "crafted": false, "defended": false}


static func is_done(id: String, state: Node) -> bool:
	match id:
		"catch":
			return state.party.size() >= 2
		"base":
			return state.claimed_base_count() > 0
		"work":
			return state.party.any(func(m: Dictionary) -> bool: return str(m.get("job", "")) != "")
		"craft":
			return bool(state.guide["crafted"])
		"equip":
			return state.party.any(func(m: Dictionary) -> bool:
				return m["harness"].values().any(func(item: Variant) -> bool: return typeof(item) == TYPE_DICTIONARY))
		"squad":
			return state.party.filter(BattleRules.can_fight).size() >= SQUAD_SIZE
		"defend":
			return bool(state.guide["defended"])
		"boss":
			return not state.bosses.is_empty()
	return false


static func sanitize(raw: Variant, state: Node) -> Dictionary:
	## 안내가 없던 저장이면 이미 끝낸 단계를 보상 없이 건너뛴 곳에서 시작한다.
	state.guide = new_guide()
	if typeof(raw) == TYPE_DICTIONARY:
		for key in state.guide:
			state.guide[key] = raw.get(key, state.guide[key])
	else:
		while state.guide["step"] < STEPS.size() and is_done(STEPS[state.guide["step"]]["id"], state):
			state.guide["step"] += 1
	return state.guide
