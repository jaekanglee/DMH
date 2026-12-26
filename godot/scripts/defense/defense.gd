extends Control
## 실시간 탑다운 타운 디펜스 — index.html startDefense · spawnRaider · stepDefense 이식.
##
## · 코어 HP 120 · 코어 주위 링 6자리에 파티 앞에서부터 출전 가능한(기절·정원 작업 중 제외) 최대 6마리 자동 배치
## · 웨이브 12 + 보유 거점 수×2 (즉시 2마리, 이후 1.05~1.75초 간격)
## · 적: maxHp = round(90 + lv×45) · 속도 12~16 · 코어 10m 이내 도달 시 코어 피해 8 + lv×2 후 소멸
## · 4방향(상·하·좌·우) 외곽 등장 + 붉게 점멸하는 쉐브론 경고
## · 수비 자동 시전: 초 단위 쿨타임 = 스킬 cd × 0.72 · 적 2마리 이상이면 42% 확률로 범위 스킬
## · 지휘 스킬: 반경 78 · 범위 안의 모든 습격 적 HP -24 (범위 안에 적이 0마리면 사용 횟수·쿨타임 소비 없이 안내만) · 쿨타임 8초 · 1x/2x 배속
## · 거대 보스: 첫 방어를 이긴 뒤부터, 무리를 다 잡으면 1마리 등장. 체력 절반에서 보호막 → 궁극기로 깨면 잠시 멈춘다
## · 융합 궁극기: 수비대가 스킬을 쓸 때마다 게이지가 차고, 가득 차면 버튼 한 번에 전원 참여. 절제 점수는 깎지 않는다
## · 평가(0~100, 보스전 시간·보스 거리는 제외): HP 35 + 최소 침범 거리 25 + 시간 20 + 스킬 절제 20 → S/A/B/C
## · 보상: 골드 · 파티 EXP(습격 레벨 비례)/신뢰도 +2 · 등급별 확률 하네스 드롭(미드롭 +40G) · 수호 도트몬 합류(파티 6마리↑ +80G)
## 결과는 defense_finished(result)로 Main에 알린다.

signal defense_finished(result: Dictionary)

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const GardenRules := preload("res://scripts/garden/garden_rules.gd")
const UnitViewScript := preload("res://scripts/battle/unit_view.gd")
const DefenseFieldScript := preload("res://scripts/defense/defense_field.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")

const CORE_X := 80.0
const CORE_Y := 68.0
const CORE_HP := 120.0
const CORE_HIT_RADIUS := 10.0
const FIELD_SCALE := 1.9
const RING_POS := [[56.0, 56.0], [104.0, 56.0], [56.0, 88.0], [104.0, 88.0], [80.0, 44.0], [80.0, 98.0]]
const MAX_DEFENDERS := 6
const WAVE_BASE := 12
const WAVE_PER_BASE := 2
const RAIDER_HP_BASE := 90.0
const RAIDER_HP_PER_LEVEL := 65.0
## 수비대 피해량은 체력만큼 빨리 늘지 않으므로 이 레벨부터는 체력을 완만하게 늘린다.
const RAIDER_HP_BEND_LEVEL := 5
const RAIDER_HP_PER_HIGH_LEVEL := 40.0
const DEFENDER_CD_SCALE := 0.72
const AOE_CHANCE := 0.42
## 범위 스킬은 대기 시간이 단일 스킬의 2배가 넘어, 이만큼 맞힐 때만 쓴다.
const AOE_MIN_TARGETS := 3
const COMMAND_RADIUS := 78.0
const COMMAND_DAMAGE := 24.0
const COMMAND_COOLDOWN := 8.0
const INITIAL_SPAWN_TIMER := 0.4
const COMMAND_EMPTY_NOTICE := "범위 안에 습격 적이 없어요!"
const NOTICE_SECONDS := 1.6
## 거대 보스 — 체력은 출전 수에 비례한다. 느리게 걸어와 코어 옆에 버티고 때린다.
const BOSS_HP_MULT := 3
const BOSS_SPEED := 2.8
const BOSS_REACH := 24.0
const BOSS_HIT_SECONDS := 3.0
const BOSS_SHIELD_HP := 0.5
const BOSS_SHIELD_SECONDS := 10.0
const BOSS_SHIELD_TAKEN := 0.2
const BOSS_STUN_SECONDS := 4.0
const BOSS_STUN_TAKEN := 1.5
const BOSS_GOLD_MULT := 1.3
const BOSS_SCALE := 0.6
const ULT_MAX := 100.0
## 스킬 1번에 차는 게이지 = ULT_GAIN ÷ 출전 수
const ULT_GAIN := 8.0
const ULT_RAIDER_RATIO := 0.3
const ULT_BOSS_RATIO := 0.12
## 융합 배율이 이 값일 때 위 비율만큼 깎는다.
const ULT_BASE_MULT := 1.5
const DEFENDER_SCALE := 0.27
const RAIDER_SCALE := 0.3125

## Main이 씬을 만들고 add_child 하기 전에 지정한다.
var town_id: String = "gold"

var town: Dictionary = {}
var core_hp: float = CORE_HP
var core_max: float = CORE_HP
var defenders: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var effects: Array[Dictionary] = []
var to_spawn: int = 0
var spawned: int = 0
var killed: int = 0
var wave_total: int = 0
var spawn_timer: float = INITIAL_SPAWN_TIMER
var speed: int = 1
var finished: bool = false
var elapsed: float = 0.0
var min_dist: float = 90.0
var skill_uses: int = 0
var command_cd: float = 0.0
var ult_gauge: float = 0.0
## enemies에도 들어 있는 보스. 나오기 전에는 비어 있다.
var boss: Dictionary = {}
var boss_enabled: bool = false
## 무리를 다 잡은 시각. 시간 점수에 쓴다.
var wave_time: float = 0.0

var _anim_t: float = 0.0
var _field = null
var _chip_wave: Label = null
var _chip_core: Label = null
var _chip_skill: Label = null
var _info_label: Label = null
var _notice_label: Label = null
var _notice_t: float = 0.0
var _speed_btn: Button = null
var _command_btn: Button = null
var _ult_btn: Button = null


static func raider_hp(level: int) -> int:
	var low := mini(level, RAIDER_HP_BEND_LEVEL)
	return int(round(RAIDER_HP_BASE + float(low) * RAIDER_HP_PER_LEVEL + float(level - low) * RAIDER_HP_PER_HIGH_LEVEL))


static func raid_gold(raiders: int, average_level: float) -> float:
	## 평가 점수 배율을 곱하기 전 기본 골드.
	return 150.0 + float(raiders) * (9.0 + average_level * 3.0)


static func raid_exp(average_level: float) -> int:
	return int(round(average_level * 8.0))


static func wave_count(base_count: int) -> int:
	return WAVE_BASE + base_count * WAVE_PER_BASE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	town = GameData.get_town(town_id)
	if town.is_empty():
		town_id = "gold"
		town = GameData.get_town("gold")

	var bg := ColorRect.new()
	bg.color = Color("#1d3f22")
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 필드(논리 좌표계: 코어 80,68 → 화면 중앙 (뷰포트 폭/2, 160))
	_field = DefenseFieldScript.new()
	var vp := get_viewport_rect().size
	var core_screen := Vector2(vp.x * 0.5, vp.y * 0.5 - 20.0)
	_field.position = core_screen - Vector2(CORE_X, CORE_Y) * FIELD_SCALE
	_field.scale = Vector2(FIELD_SCALE, FIELD_SCALE)
	add_child(_field)
	_field.effects = effects

	_build_hud()
	_start_defense()


func _build_hud() -> void:
	# 상단 중앙: 방어 진행 · 코어 HP · 스킬 사용 횟수 칩
	var top_bar := HBoxContainer.new()
	top_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	top_bar.add_theme_constant_override("separation", 6)
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_bar)
	top_bar.anchor_left = 0.0
	top_bar.anchor_right = 1.0
	top_bar.anchor_top = 0.0
	top_bar.anchor_bottom = 0.0
	top_bar.offset_left = 0.0
	top_bar.offset_right = 0.0
	top_bar.offset_top = 6.0
	top_bar.offset_bottom = 30.0

	var chip_bg := Color(0.063, 0.086, 0.11, 0.78)
	_chip_wave = _make_chip(top_bar, chip_bg, UiKit.COLOR_BORDER_SOFT, UiKit.COLOR_TEXT)
	_chip_core = _make_chip(top_bar, chip_bg, Color(0.98, 0.8, 0.08, 0.55), UiKit.COLOR_GOLD_SOFT)
	_chip_skill = _make_chip(top_bar, chip_bg, Color(0.22, 0.74, 0.97, 0.5), UiKit.COLOR_CYAN_SOFT)

	# 상단 칩 바로 아래: 지휘 스킬 무효 안내 (잠깐 떴다 사라짐)
	_notice_label = UiKit.make_label("", 11, UiKit.COLOR_GOLD_SOFT)
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice_label.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.07, 0.92))
	_notice_label.add_theme_constant_override("outline_size", 4)
	_notice_label.visible = false
	add_child(_notice_label)
	_notice_label.anchor_left = 0.0
	_notice_label.anchor_right = 1.0
	_notice_label.anchor_top = 0.0
	_notice_label.anchor_bottom = 0.0
	_notice_label.offset_left = 0.0
	_notice_label.offset_right = 0.0
	_notice_label.offset_top = 34.0
	_notice_label.offset_bottom = 52.0

	# 하단 바: 최소 침범 거리 · 경과 시간 + 지휘 스킬 · 배속
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 6)
	add_child(bottom)
	bottom.anchor_left = 0.0
	bottom.anchor_right = 1.0
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_left = 8.0
	bottom.offset_right = -8.0
	bottom.offset_top = -36.0
	bottom.offset_bottom = -6.0

	var info_panel := PanelContainer.new()
	info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 1, 10, chip_bg, 8, 3))
	info_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(info_panel)
	_info_label = UiKit.make_label("", 11, UiKit.COLOR_TEXT_MUTED)
	_info_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_panel.add_child(_info_label)

	_ult_btn = UiKit.make_button("궁극기", true)
	_ult_btn.add_theme_font_size_override("font_size", 11)
	_ult_btn.custom_minimum_size = Vector2(78, 26)
	## 누를 수 있을 때(normal)만 금색으로 빛난다.
	_ult_btn.add_theme_stylebox_override("normal", UiKit.style_box(UiKit.COLOR_GOLD, 2, 10, Color(0.98, 0.8, 0.08, 0.45), 8, 3))
	_ult_btn.pressed.connect(_use_ult)
	bottom.add_child(_ult_btn)

	_command_btn = UiKit.make_button("지휘 스킬", true)
	_command_btn.add_theme_font_size_override("font_size", 11)
	_command_btn.custom_minimum_size = Vector2(78, 26)
	_command_btn.pressed.connect(_use_command_skill)
	bottom.add_child(_command_btn)

	_speed_btn = UiKit.make_button("1x")
	_speed_btn.add_theme_font_size_override("font_size", 11)
	_speed_btn.custom_minimum_size = Vector2(42, 26)
	_speed_btn.pressed.connect(_toggle_speed)
	bottom.add_child(_speed_btn)


func _make_chip(parent: HBoxContainer, bg: Color, border: Color, text_col: Color) -> Label:
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override("panel", UiKit.style_box(border, 1, 10, bg, 8, 3))
	parent.add_child(pill)
	var label := UiKit.make_label("", 11, text_col)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(label)
	return label


func _start_defense() -> void:
	## index.html startDefense(): 수비 6자리 배치 + 웨이브 수 + 즉시 2마리 선스폰.
	for m in GameState.party:
		var i := defenders.size()
		if i >= MAX_DEFENDERS:
			break
		if not BattleRules.can_fight(m):
			continue
		BattleRules.normalize_mon(m)
		var pos: Array = RING_POS[i]
		var d := {
			"mon": m,
			"x": float(pos[0]),
			"y": float(pos[1]),
			"cd": 0.2 + float(i) * 0.12,
			"pulse": 0.0,
			"view": null,
		}
		var v = UnitViewScript.new()
		_field.add_child(v)
		v.position = Vector2(d["x"], d["y"])
		v.shadow_size = Vector2(13.0, 5.5)
		v.shadow_y = 11.0
		v.hp_offset_y = -20.0
		v.setup(m, DEFENDER_SCALE, 1, false)
		d["view"] = v
		defenders.append(d)

	wave_total = wave_count(GameState.claimed_base_count())
	to_spawn = wave_total
	spawned = 0
	killed = 0
	core_hp = CORE_HP
	core_max = CORE_HP
	spawn_timer = INITIAL_SPAWN_TIMER
	elapsed = 0.0
	min_dist = 90.0
	skill_uses = 0
	## 첫 할 일 안내로 처음 막을 때는 보스 없이 끝낸다.
	boss_enabled = bool(GameState.guide.get("defended", false))
	for i in range(2):
		if to_spawn > 0:
			_spawn_raider()
			to_spawn -= 1
	_update_hud_numbers()


func _spawn_raider() -> void:
	## index.html spawnRaider(): 상·하·좌·우 4방향 외곽 등장.
	var pool: Array = town.get("pool", [4, 5, 6, 7])
	var wl: Array = town.get("waveLv", [2, 4])
	var sp_id := int(pool[randi() % pool.size()])
	var lv := BattleRules.rand_int(int(wl[0]), int(wl[1]))
	var side := randi() % 4
	var x := CORE_X
	var y := CORE_Y
	if side == 0:
		x = CORE_X + float(BattleRules.rand_int(-28, 28))
		y = -18.0
	elif side == 1:
		x = CORE_X + float(BattleRules.rand_int(-28, 28))
		y = 152.0
	elif side == 2:
		x = -18.0
		y = CORE_Y + float(BattleRules.rand_int(-24, 24))
	else:
		x = 178.0
		y = CORE_Y + float(BattleRules.rand_int(-24, 24))
	var max_hp := raider_hp(lv)
	var sp: Dictionary = GameData.get_species(sp_id)
	var el := str(sp.get("el", "neutral"))
	## 디펜스 적도 레벨 기준으로 해금된 스킬을 보유한다(빈 슬롯 자동 장착 포함).
	var loadout: Dictionary = BattleRules.build_unlocked_loadout(sp_id, lv)
	var e := {
		"speciesId": sp_id,
		"el": el,
		"level": lv,
		"single": loadout["single"],
		"aoe": loadout["aoe"],
		"pouch": loadout["pouch"],
		"x": x,
		"y": y,
		"hp": max_hp,
		"maxHp": max_hp,
		"speed": 12.0 + randf() * 4.0,
		"hitFlash": 0.0,
		"view": null,
	}
	var v = UnitViewScript.new()
	_field.add_child(v)
	v.position = Vector2(x, y)
	v.ally = false
	v.hp_width = 24.0
	v.hp_height = 4.0
	v.hp_offset_y = -20.0
	v.hp_fixed_color = Color(1.0, 0.302, 0.302, 1.0)  # #ff4d4d
	v.shadow_size = Vector2(13.0, 5.5)
	v.shadow_y = 11.0
	v.setup(e, RAIDER_SCALE, 1, true)
	e["view"] = v
	enemies.append(e)
	spawned += 1


func _spawn_boss() -> void:
	wave_time = elapsed
	var sp_id := int(town["giant"])
	var sp: Dictionary = GameData.get_species(sp_id)
	var lv := int(town["waveLv"][1])
	var max_hp := raider_hp(lv) * BOSS_HP_MULT * defenders.size()
	## 느리고 커서 위·아래에서 나오면 한참 화면 밖에 걸린다. 좌우에서만 나온다.
	var pos: Vector2 = [Vector2(-18.0, CORE_Y), Vector2(178.0, CORE_Y)].pick_random()
	boss = {
		"speciesId": sp_id,
		"name": "거대 %s" % str(sp["name"]),
		"el": str(sp["el"]),
		"level": lv,
		"x": pos.x,
		"y": pos.y,
		"hp": max_hp,
		"maxHp": max_hp,
		"speed": BOSS_SPEED,
		"hitFlash": 0.0,
		"hit": 0.0,
		"shield": 0.0,
		"shielded": false,
		"stun": 0.0,
		"view": null,
	}
	var v = UnitViewScript.new()
	_field.add_child(v)
	v.position = pos
	v.ally = false
	v.hp_width = 44.0
	v.hp_height = 5.0
	v.hp_offset_y = -41.0
	v.hp_fixed_color = Color(1.0, 0.302, 0.302, 1.0)
	v.shadow_size = Vector2(26.0, 9.0)
	v.shadow_y = 24.0
	v.setup(boss, BOSS_SCALE, 1, true)
	boss["view"] = v
	enemies.append(boss)
	_field.boss = boss
	Sound.play("alarm")
	_show_notice("%s 등장!" % boss["name"], 18)


func _step_boss(dist: float, dt: float) -> bool:
	## 보호막·기절 시간을 줄이고, 코어 옆이면 때린다. 걸어가야 하면 true.
	boss["shield"] = maxf(0.0, float(boss["shield"]) - dt)
	if float(boss["stun"]) > 0.0:
		boss["stun"] = maxf(0.0, float(boss["stun"]) - dt)
		return false
	if dist >= BOSS_REACH:
		return true
	boss["hit"] = float(boss["hit"]) - dt
	if float(boss["hit"]) <= 0.0:
		boss["hit"] = BOSS_HIT_SECONDS
		core_hp -= 8.0 + float(boss["level"]) * 2.0
		Sound.play("hurt")
	return false


func _check_boss_shield() -> void:
	if boss.is_empty() or bool(boss["shielded"]):
		return
	var hp := float(boss["hp"])
	if hp > 0.0 and hp <= float(boss["maxHp"]) * BOSS_SHIELD_HP:
		boss["shielded"] = true
		boss["shield"] = BOSS_SHIELD_SECONDS
		Sound.play("resist")
		_show_notice("보스가 보호막을 켰어요! 궁극기로 깨요!")


func _process(delta: float) -> void:
	_anim_t += delta
	_field.anim_t = _anim_t
	_field.core_hp_ratio = core_hp / maxf(1.0, core_max)
	_field.queue_redraw()
	if _notice_t > 0.0:
		_notice_t = maxf(0.0, _notice_t - delta)
		if _notice_label != null and _notice_t <= 0.0:
			_notice_label.visible = false
	if finished:
		return
	var dt := delta * float(speed)

	# 웨이브 스폰 (1.05~1.75초 간격)
	if to_spawn > 0:
		spawn_timer -= dt
		if spawn_timer <= 0.0:
			_spawn_raider()
			to_spawn -= 1
			spawn_timer = 1.05 + randf() * 0.7

	# 경과 시간 · 적 이동 · 코어 피해
	elapsed += dt
	command_cd = maxf(0.0, command_cd - dt)
	for i in range(enemies.size() - 1, -1, -1):
		var e: Dictionary = enemies[i]
		if float(e["hitFlash"]) > 0.0:
			e["hitFlash"] = maxf(0.0, float(e["hitFlash"]) - dt)
		var dx := CORE_X - float(e["x"])
		var dy := CORE_Y - float(e["y"])
		var dist := sqrt(dx * dx + dy * dy)
		if dist < 0.001:
			dist = 1.0
		var is_boss: bool = is_same(e, boss)
		if dist < min_dist and not is_boss:
			min_dist = dist
		if is_boss and not _step_boss(dist, dt):
			e["view"].refresh_hp()
		elif dist < CORE_HIT_RADIUS:
			Sound.play("hurt")
			core_hp -= 8.0 + float(e["level"]) * 2.0
			_remove_enemy_at(i, false)
		else:
			e["x"] = float(e["x"]) + (dx / dist) * float(e["speed"]) * dt
			e["y"] = float(e["y"]) + (dy / dist) * float(e["speed"]) * dt
			var v = e.get("view")
			if v != null and is_instance_valid(v):
				v.position = Vector2(float(e["x"]), float(e["y"]))
				v.refresh_hp()

	# 수비 몬스터 자동 시전
	for d in defenders:
		if float(d["pulse"]) > 0.0:
			d["pulse"] = maxf(0.0, float(d["pulse"]) - dt)
		d["cd"] = float(d["cd"]) - dt
		if float(d["cd"]) <= 0.0 and not enemies.is_empty():
			_defender_cast(d)

	_check_boss_shield()

	# 쓰러뜨린 적 정리
	for i in range(enemies.size() - 1, -1, -1):
		if float(enemies[i]["hp"]) <= 0.0:
			_remove_enemy_at(i, true)

	# 이펙트 수명
	for i in range(effects.size() - 1, -1, -1):
		effects[i]["t"] = float(effects[i]["t"]) - dt
		if float(effects[i]["t"]) <= 0.0:
			effects.remove_at(i)

	_update_hud_numbers()

	# 승패 판정
	if core_hp <= 0.0:
		_finish_lose()
	elif to_spawn == 0 and enemies.is_empty():
		if boss_enabled and boss.is_empty():
			_spawn_boss()
		else:
			_finish_win()


func _remove_enemy_at(i: int, was_killed: bool) -> void:
	if i < 0 or i >= enemies.size():
		return
	var e: Dictionary = enemies[i]
	var v = e.get("view")
	if v != null and is_instance_valid(v):
		v.queue_free()
	enemies.remove_at(i)
	if was_killed:
		if not is_same(e, boss):
			killed += 1
		Sound.play("hit")


func _defender_cast(d: Dictionary) -> void:
	## index.html stepDefense() 수비 자동 시전: 최근접 적. 범위 안에 3마리 이상 모이면 42% 확률로 범위 스킬.
	var target_idx := 0
	var min_d := 99999.0
	for i in range(enemies.size()):
		var e: Dictionary = enemies[i]
		var dd := Vector2(float(e["x"]) - float(d["x"]), float(e["y"]) - float(d["y"])).length()
		if dd < min_d:
			min_d = dd
			target_idx = i
	var mon: Dictionary = d["mon"]
	var pool: Array = []
	if randf() < AOE_CHANCE:
		var center := Vector2(float(enemies[target_idx]["x"]), float(enemies[target_idx]["y"]))
		pool = _castable(mon.get("aoe", [])).filter(func(id: Variant) -> bool:
			var aoe: Dictionary = GameData.get_skill(str(id))
			return aoe.has("effect") or enemies.filter(func(e: Dictionary) -> bool:
				return Vector2(float(e["x"]), float(e["y"])).distance_to(center) <= float(aoe.get("radius", 46))).size() >= AOE_MIN_TARGETS)
	if pool.is_empty():
		pool = _castable(mon.get("single", []))
	if pool.is_empty():
		pool = ["tackle"]
	var sk_id := str(pool[randi() % pool.size()])
	var sk: Dictionary = GameData.get_skill(sk_id)
	var col := _el_color(str(sk.get("el", "neutral")))
	d["cd"] = (float(sk.get("cd", 2.4)) if not sk.is_empty() else 2.4) * DEFENDER_CD_SCALE
	ult_gauge = minf(ULT_MAX, ult_gauge + ULT_GAIN / float(defenders.size()))
	d["pulse"] = 0.25
	var dv = d.get("view")
	if dv != null and is_instance_valid(dv):
		dv.hop(-4.0, 0.1)

	if sk.has("effect"):
		core_hp = minf(core_max, core_hp + float(sk["core"]))
		effects.append({"type": "aoe", "x": CORE_X, "y": CORE_Y, "r": 18.0, "col": Color("#4ade80"), "t": 0.32})
		return

	var target: Dictionary = enemies[target_idx]
	var power := float(sk.get("power", 20))
	var kind := str(sk.get("kind", "single"))
	var el := str(sk.get("el", "neutral"))
	if kind == "aoe":
		var r := float(sk.get("radius", 46))
		effects.append({"type": "aoe", "x": float(target["x"]), "y": float(target["y"]), "r": r, "col": col, "t": 0.32})
		for e in enemies:
			var dd := Vector2(float(e["x"]) - float(target["x"]), float(e["y"]) - float(target["y"])).length()
			if dd <= r:
				var mult: float = GameData.element_multiplier(el, str(e["el"]))
				var dmg := maxf(4.0, float(round((float(mon.get("atk", 5)) * 0.9 + power * 0.42) * mult)))
				_hurt(e, dmg)
				e["hitFlash"] = 0.14
				_flash_enemy(e)
	else:
		effects.append({"type": "line", "x1": float(d["x"]), "y1": float(d["y"]), "x2": float(target["x"]), "y2": float(target["y"]), "col": col, "t": 0.2})
		var mult2: float = GameData.element_multiplier(el, str(target["el"]))
		var dmg2 := maxf(5.0, float(round((float(mon.get("atk", 5)) * 1.15 + power * 0.5) * mult2)))
		_hurt(target, dmg2)
		target["hitFlash"] = 0.14
		_flash_enemy(target)


func _hurt(e: Dictionary, dmg: float) -> void:
	## 수비대 공격 피해. 보스는 보호막 중에는 덜, 기절 중에는 더 받는다.
	if is_same(e, boss):
		if float(boss["shield"]) > 0.0:
			dmg *= BOSS_SHIELD_TAKEN
		elif float(boss["stun"]) > 0.0:
			dmg *= BOSS_STUN_TAKEN
	e["hp"] = float(e["hp"]) - dmg


func _castable(ids: Array) -> Array:
	## 디펜스에서는 도트몬이 피해를 입지 않으므로 지원 스킬은 코어를 회복한다. 회복할 것이 없으면 고르지 않는다.
	var core_hurt := core_hp > 0.0 and core_hp < core_max
	return ids.filter(func(id: Variant) -> bool: return core_hurt or not GameData.get_skill(str(id)).has("effect"))


func _flash_enemy(e: Dictionary) -> void:
	var v = e.get("view")
	if v != null and is_instance_valid(v):
		v.flash(0.14)
		v.refresh_hp()


func _el_color(el_id: String) -> Color:
	var info: Dictionary = GameData.get_element(el_id)
	return Color.from_string(str(info.get("color", "#7d8590")), UiKit.COLOR_TEXT_DIM)


func _command_targets() -> Array[Dictionary]:
	## 코어 주변 반경 COMMAND_RADIUS(78) 안에 있는 습격 적 목록.
	var in_range: Array[Dictionary] = []
	for e in enemies:
		var dd := Vector2(float(e["x"]) - CORE_X, float(e["y"]) - CORE_Y).length()
		if dd <= COMMAND_RADIUS:
			in_range.append(e)
	return in_range


func _show_notice(text: String, font_size: int = 11) -> void:
	_notice_t = NOTICE_SECONDS if text != "" else 0.0
	if _notice_label != null:
		_notice_label.text = text
		_notice_label.add_theme_font_size_override("font_size", font_size)
		_notice_label.visible = text != ""


func _use_command_skill() -> void:
	## 지휘 스킬: 반경 78 안에 습격 적이 1마리 이상 있을 때만 발동 · 해당 적 모두 HP -24 · 사용 횟수 기록.
	## (MIGRATION_SPEC §3.3: 반경 78 안의 모든 습격 적 -24)
	## 범위 안에 적이 0마리면 사용 횟수(절제 점수)·쿨타임을 소비하지 않고 안내만 띄운다.
	if finished or command_cd > 0.0:
		return
	var in_range := _command_targets()
	if in_range.is_empty():
		_show_notice(COMMAND_EMPTY_NOTICE)
		return
	skill_uses += 1
	command_cd = COMMAND_COOLDOWN
	Sound.play("ult")
	_show_notice("")
	effects.append({"type": "aoe", "x": CORE_X, "y": CORE_Y, "r": COMMAND_RADIUS, "col": Color("#ffd447"), "t": 0.35})
	for e in in_range:
		e["hp"] = float(e["hp"]) - COMMAND_DAMAGE
		e["hitFlash"] = 0.2
		_flash_enemy(e)
	_update_hud_numbers()


func _use_ult() -> void:
	## 융합 궁극기: 수비대 전원의 속성으로 이름·색·배율을 정하고 화면의 모든 적을 때린다.
	if finished or ult_gauge < ULT_MAX or enemies.is_empty():
		return
	ult_gauge = 0.0
	var ult := BattleRules.resolve_fusion_ult(defenders.map(func(d: Dictionary) -> Dictionary: return d["mon"]))
	var mult := float(ult["mult"]) / ULT_BASE_MULT
	Sound.play("ult")
	_show_notice("%s!" % str(ult["name"]), 18)
	effects.append({"type": "aoe", "x": CORE_X, "y": CORE_Y, "r": 170.0, "col": Color.from_string(str(ult["col1"]), UiKit.COLOR_GOLD), "t": 0.6})
	effects.append({"type": "aoe", "x": CORE_X, "y": CORE_Y, "r": 100.0, "col": Color.from_string(str(ult["col2"]), UiKit.COLOR_CYAN), "t": 0.6})
	for d in defenders:
		d["view"].hop(-10.0, 0.16)
	for e in enemies:
		var is_boss: bool = is_same(e, boss)
		e["hp"] = float(e["hp"]) - float(e["maxHp"]) * (ULT_BOSS_RATIO if is_boss else ULT_RAIDER_RATIO) * mult
		_flash_enemy(e)
	if not boss.is_empty() and float(boss["shield"]) > 0.0:
		boss["shield"] = 0.0
		boss["stun"] = BOSS_STUN_SECONDS
		Sound.play("super")
		_show_notice("%s! 보호막이 깨졌어요!" % str(ult["name"]), 18)
	_update_hud_numbers()


func _toggle_speed() -> void:
	if finished:
		return
	speed = 2 if speed == 1 else 1
	if _speed_btn != null:
		_speed_btn.text = "%dx" % speed


func _update_hud_numbers() -> void:
	if _chip_wave != null:
		_chip_wave.text = "%s 방어 · %d/%d" % [str(town.get("name", town_id)), killed, wave_total]
		if not boss.is_empty():
			_chip_wave.text = str(boss["name"])
	if _chip_core != null:
		_chip_core.text = "코어 %d/%d" % [maxi(0, int(round(core_hp))), int(core_max)]
	if _ult_btn != null:
		_ult_btn.disabled = ult_gauge < ULT_MAX
		_ult_btn.text = "궁극기 %d%%" % int(ult_gauge) if ult_gauge < ULT_MAX else "궁극기!"
	if _command_btn != null:
		_command_btn.disabled = command_cd > 0.0
		_command_btn.text = "지휘 %d초" % ceili(command_cd) if command_cd > 0.0 else "지휘 스킬"
	if _chip_skill != null:
		_chip_skill.text = "스킬 %d회" % skill_uses
	if _info_label != null:
		_info_label.text = "최소침범 %dm · %.0f초" % [int(round(min_dist)), elapsed]


# ---- 평가 & 보상 ----

func _finish_win() -> void:
	## index.html 승리 블록: 점수/등급 → 골드·경험치·신뢰도 → 확률 하네스 드롭 → 확률 수호 도트몬.
	if finished:
		return
	finished = true
	Sound.play("win")
	GameState.guide["defended"] = true
	var tname := str(town.get("name", town_id))

	# Quality Score (0~100): HP 35 + 최소 침범 거리 25 + 시간 20 + 스킬 절제 20
	var hp_ratio := maxf(0.0, core_hp / core_max)
	var hp_score := int(round(hp_ratio * 35.0))
	var dist_score := int(round(clampf((min_dist - 8.0) / 48.0, 0.0, 1.0) * 25.0))
	var time_score := int(round(clampf((48.0 - (elapsed if boss.is_empty() else wave_time)) / 34.0, 0.0, 1.0) * 20.0))
	var skill_score := int(round(maxf(0.0, 20.0 - float(skill_uses) * 5.0)))
	var total_score := hp_score + dist_score + time_score + skill_score
	var thresholds: Dictionary = GameData.harness.get("gradeScoreThresholds", {"S": 85, "A": 70, "B": 52, "C": 0})
	var grade := "C"
	if total_score >= int(thresholds.get("S", 85)):
		grade = "S"
	elif total_score >= int(thresholds.get("A", 70)):
		grade = "A"
	elif total_score >= int(thresholds.get("B", 52)):
		grade = "B"

	var raid_lv: Array = town.get("waveLv", [2, 4])
	var average_level := (float(raid_lv[0]) + float(raid_lv[1])) * 0.5
	var reward := int(round(raid_gold(wave_total, average_level) * (1.0 + float(total_score) / 150.0) * (1.0 if boss.is_empty() else BOSS_GOLD_MULT)))
	GameState.add_gold(reward)
	var learned_notes: Array[String] = []
	for m in GameState.party:
		BattleRules.add_exp(m, raid_exp(average_level))
		BattleRules.gain_trust(m, 2)
		var lvl_res: Dictionary = BattleRules.process_level_ups_with_unlocks(m)
		var learned: Array = lvl_res.get("learned_skills", [])
		if not learned.is_empty():
			var mon_name := str(m.get("name", "몬스터"))
			for raw_id in learned:
				var sk: Dictionary = GameData.get_skill(str(raw_id))
				learned_notes.append("%s [%s] 습득!" % [mon_name, str(sk.get("name", str(raw_id)))])
	GameState.party_changed.emit()

	# 확률적 하네스 드롭 (등급별 S 80% · A 55% · B 32% · C 15%)
	var harness_rate: float = GameData.get_harness_drop_rate("harness", grade)
	var harness_msg := ""
	if randf() < harness_rate:
		var slot: String = str(BattleRules.SLOT_ORDER[randi() % BattleRules.SLOT_ORDER.size()])
		var new_h := BattleRules.roll_harness(slot, grade, tname)
		GameState.add_harness(new_h)
		var slot_meta: Dictionary = GameData.harness.get("slots", {}).get(slot, {})
		harness_msg = "하네스 획득! [%s] %s (%s: 생+%d 공+%d 방+%d)" % [
			grade, str(new_h.get("name", "")), str(slot_meta.get("label", slot)),
			int(new_h.get("hp", 0)), int(new_h.get("atk", 0)), int(new_h.get("def", 0))
		]
	else:
		GameState.add_gold(40)
		harness_msg = "하네스 미드롭 (%d%% 확률) · 위로금 +40G" % int(round(harness_rate * 100.0))

	# 확률적 수호 도트몬 합류 (S 50% · A 30% · B 15% · C 5%) · 파티 6마리 이상이면 +80G
	var mon_rate: float = GameData.get_harness_drop_rate("mon", grade)
	var mon_msg := ""
	if GameState.party.size() >= 6:
		GameState.add_gold(80)
		mon_msg = "파티가 가득 차서 골드 보너스 +80G 지급!"
	elif randf() < mon_rate:
		var reward_mon_id := int(town.get("rewardMon", 1))
		var wl: Array = town.get("waveLv", [2, 4])
		var g_mon := BattleRules.make_guardian_mon(reward_mon_id, maxi(2, int(wl[0])), grade)
		GameState.add_mon(g_mon)
		if typeof(GameState.dex.get("caught")) != TYPE_DICTIONARY:
			GameState.dex["caught"] = {}
		GameState.dex["caught"][str(reward_mon_id)] = true
		mon_msg = "수호 도트몬 [%s] 합류! (%s등급 개체값 보정)" % [str(g_mon.get("name", "")), grade]
	else:
		mon_msg = "수호 도트몬은 이번엔 발걸음을 돌렸어요 (%d%% 확률)" % int(round(mon_rate * 100.0))

	GameState.save_game()
	var lines := [
		"%s 방어 성공! [평가 %s등급 · %d점]" % [tname, grade, total_score],
		"HP %d/35 · 침범방지 %d/25 · 속도 %d/20 · 절제 %d/20" % [hp_score, dist_score, time_score, skill_score],
		harness_msg,
		"%s · +%dG" % [mon_msg, reward],
	]
	if not boss.is_empty():
		lines.insert(1, "%s 격파! 골드 +30%%" % boss["name"])
	if not learned_notes.is_empty():
		lines.append(" · ".join(learned_notes))
	defense_finished.emit({
		"result": "win",
		"town_id": town_id,
		"town_name": tname,
		"grade": grade,
		"score": total_score,
		"hp_score": hp_score,
		"dist_score": dist_score,
		"time_score": time_score,
		"skill_score": skill_score,
		"reward": reward,
		"harness_msg": harness_msg,
		"mon_msg": mon_msg,
		"next_raid_delay": float(BattleRules.rand_int(30, 52)),
		"lines": lines,
	})


func _finish_lose() -> void:
	if finished:
		return
	finished = true
	Sound.play("lose")
	var lines := ["거점이 뚫렸지만 마을 사람들이 도와줬어요! 파트너를 키워 다시 막아 봅시다."]
	GameState.tick_garden()
	var lost := GardenRules.apply_raid_loss(GameState.garden)
	if not lost.is_empty():
		var parts: Array[String] = []
		for id in lost:
			parts.append("%s -%d" % [GardenRules.resource_name(id), int(lost[id])])
		lines.append("정원 창고를 털렸어요: %s" % " · ".join(parts))
	GameState.save_game()
	defense_finished.emit({
		"result": "lose",
		"town_id": town_id,
		"town_name": str(town.get("name", town_id)),
		"next_raid_delay": float(BattleRules.rand_int(28, 45)),
		"lines": lines,
	})
