extends Node2D
## 월드 코어 — index.html 오버월드 탐험 이식.
##   · 결정적 144×96 타일맵(WorldMap, 기존 72×48의 4배 면적) 렌더링(카메라 가시 범위 컬링)
##   · 걷기 시트(앞·뒤·옆 8장)와 발밑 흙먼지 — world_player.gd
##   · WASD/방향키 + 터치 조이스틱 360° 이동, 충돌 슬라이딩(±0.28 타일 4점 판정)
##   · 18걸음마다 선두 신뢰도 +1, 구역 전환 토스트, 마을 발견(코어 근처/구역 진입)
##   · 건물 상호작용(A/Enter): 치유의 샘(+) · 상점($) · 감정소(A) · 거점 코어(B) · 표지판(!)
##   · g/f/s 타일 19% 확률 야생 조우 → battle_requested(zone)
##   · 자동 습격 OFF: 거점 보유 시에도 카운트다운으로 자동 진입하지 않음
##     (거점 코어 → 거점 패널의 「습격 방어 시작」으로 직접 진입할 때만 defense_requested(town_id))
##   · WorldHud.tscn + MenuDrawer / BagPanel / DexPanel / MonsterDetailPanel / SlotEquipPanel 마운트·연결
##
## 씬 전환은 씬-로컬 시그널(battle_requested · defense_requested)로만 Main에 알린다.

signal battle_requested(zone: String)
signal defense_requested(town_id: String)
signal garden_requested()
signal save_imported()
signal boss_requested(boss_id: String)

const WorldMap := preload("res://scripts/world/world_map.gd")
const WorldCanvasScript := preload("res://scripts/world/world_canvas.gd")
const WorldPlayerScript := preload("res://scripts/world/world_player.gd")
const WorldTouchScript := preload("res://scripts/world/world_touch.gd")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const DefenseScript := preload("res://scripts/defense/defense.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")
const GuideBanner := preload("res://scripts/ui/guide_banner.gd")

const HUD_SCENE: PackedScene = preload("res://scenes/ui/WorldHud.tscn")
const MENU_SCENE: PackedScene = preload("res://scenes/ui/MenuDrawer.tscn")
const SaveCodePanel := preload("res://scripts/ui/save_code_panel.gd")
const BAG_SCENE: PackedScene = preload("res://scenes/ui/BagPanel.tscn")
const DEX_SCENE: PackedScene = preload("res://scenes/ui/DexPanel.tscn")
const DETAIL_SCENE: PackedScene = preload("res://scenes/ui/MonsterDetailPanel.tscn")
const SLOT_EQUIP_SCENE: PackedScene = preload("res://scenes/ui/SlotEquipPanel.tscn")

const TILE_SIZE := 16.0
const MOVE_SPEED := 4.6           # tiles/sec (index.html)
const PLAYER_HALF := 0.28         # 충돌 4점 반경 (tiles)
const ENCOUNTER_CHANCE := 0.19
const WALK_TRUST_INTERVAL := 18
const CAMERA_ZOOM := 2.5
const BOSS_SPRITE_PX := 44.0
const DEFAULT_RAID_COUNTDOWN := 32.0
## 자동 습격 진입 스위치 — false면 raid_countdown이 0이 되어도 defense_requested를 자동 발동하지 않는다.
const AUTO_RAID_ENABLED := false
const SHOP_ITEMS := [
	{"key": "ball", "name": "별빛볼", "price": 100, "desc": "야생 도트몬 포획용"},
	{"key": "potion", "name": "상처약", "price": 80, "desc": "선두 HP +35 회복"},
	{"key": "berry", "name": "황금열매", "price": 220, "desc": "선두 HP 완전 회복"},
	{"key": "scroll", "name": "신뢰의 간식", "price": 150, "desc": "선두 신뢰도 +5"},
]

## 씬을 다시 만들 때도 유지되는 세션 값 (index.html 전역 변수 walkSteps / raidCountdown)
static var walk_steps: int = 0
static var raid_countdown: float = DEFAULT_RAID_COUNTDOWN
static var pending_dialog: Array = []


static func reset_world_session() -> void:
	walk_steps = 0
	raid_countdown = DEFAULT_RAID_COUNTDOWN
	pending_dialog = []


static func queue_intro_dialog(lines: Array) -> void:
	pending_dialog = lines.duplicate()


static func set_raid_countdown_for_next_world(seconds: float) -> void:
	raid_countdown = seconds


var _rows: Array[String] = []
var _canvas = null
var _player = null
var _camera: Camera2D = null
var _touch = null
var _hud = null
var _ui_layer: CanvasLayer = null
var _dialog_root: Control = null
var _dialog_panel: PanelContainer = null
var _dialog_label: Label = null
var _overlay: Control = null
## 파티 목록 보기 순서("" = 파티 순서)와, 상세를 보고 돌아올 때 되살릴 스크롤 위치
var _party_sort := ""
var _party_scroll := 0

var _free_pos := Vector2.ZERO
var _dir := "down"
var _moving := false
var _walk_speed := 1.0  # 최고 속도 대비 비율(조이스틱을 민 정도)
var _last_tile_key := ""
var _last_zone := ""
var _anim_t := 0.0
var _dialog_open := false
var _dialog_lines: Array = []
var _dialog_cb: Callable = Callable()
var _leaving := false


func _ready() -> void:
	_rows = WorldMap.rows()
	# 세이브 호환: 구 맵(72×48) 좌표·벽/물 위·고립 타일 좌표는 안전한 도로/스폰 타일로 보정한다.
	var safe_tile: Vector2i = WorldMap.sanitize_spawn(_rows, GameState.tx, GameState.ty)
	if safe_tile.x != GameState.tx or safe_tile.y != GameState.ty:
		GameState.tx = safe_tile.x
		GameState.ty = safe_tile.y
	_free_pos = Vector2(float(GameState.tx), float(GameState.ty))
	_dir = str(GameState.dir)
	if _dir == "":
		_dir = "down"

	# ---- 월드 캔버스 (지형 + 건물) ----
	_canvas = WorldCanvasScript.new()
	_canvas.map_rows = _rows
	add_child(_canvas)

	# ---- 구역 보스 ----
	for boss_id in GameData.bosses:
		add_child(_make_boss_sprite(boss_id))

	# ---- 카메라 (index camX/camY: 플레이어 중심 + 맵 경계 클램프) ----
	_camera = Camera2D.new()
	_camera.zoom = Vector2(CAMERA_ZOOM, CAMERA_ZOOM)
	_camera.position = _camera_target()
	_camera.position_smoothing_enabled = false
	add_child(_camera)
	_camera.make_current()
	_canvas.camera = _camera

	# ---- 플레이어 ----
	_player = WorldPlayerScript.new()
	add_child(_player)
	_player.position = _free_pos * TILE_SIZE
	_player.face(_dir)

	# ---- 월드 HUD + 메뉴 서랍 (Gear/UI 씬 그대로 마운트) ----
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	_hud = HUD_SCENE.instantiate()
	hud_layer.add_child(_hud)
	_hud.menu_requested.connect(_on_menu_requested)
	var guide_banner := GuideBanner.new()
	guide_banner.blocked = _is_ui_blocking
	guide_banner.position = Vector2(8.0, 32.0)
	hud_layer.add_child(guide_banner)
	_hud.set_player_tile(GameState.tx, GameState.ty, WorldMap.MAP_W, WorldMap.MAP_H)

	# ---- 터치 조작 (조이스틱 + A) ----
	_touch = WorldTouchScript.new()
	add_child(_touch)
	_touch.action_pressed.connect(_on_action_pressed)

	# ---- 오버레이/대화 레이어 ----
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 30
	add_child(_ui_layer)
	_setup_dialog()

	# ---- 시작 구역 표시/발견/토스트 ----
	_last_zone = ""
	_update_zone(true)
	_last_tile_key = "%d,%d" % [GameState.tx, GameState.ty]
	if GameState.claimed_base_count() > 0 and raid_countdown <= 0.0:
		raid_countdown = float(BattleRules.rand_int(30, 52))

	# ---- 시작 대화(스타터 선택 직후 등) ----
	if not pending_dialog.is_empty():
		var lines: Array = pending_dialog.duplicate()
		pending_dialog.clear()
		_show_dialog(lines)


func _process(delta: float) -> void:
	if _leaving or not is_inside_tree():
		return
	_anim_t += delta
	_canvas.anim_t = _anim_t
	if not _is_ui_blocking():
		_handle_movement(delta)
		if _leaving or not is_inside_tree():
			return
		_update_raid_timer(delta)
		if _leaving or not is_inside_tree():
			return
	else:
		_moving = false

	# 플레이어 표시 — 걷기 시트 + 발밑 흙먼지
	_player.position = _free_pos * TILE_SIZE
	var ground_tile := WorldMap.tile_at(_rows, GameState.tx, GameState.ty)
	_player.update_motion(delta, _dir, _moving, ground_tile, _walk_speed)

	# 부드러운 카메라 추적 + 0.5px 스냅(픽셀 아트 떨림 방지)
	var target := _camera_target()
	var cam_pos := _camera.position.lerp(target, clampf(delta * 9.0, 0.0, 1.0))
	_camera.position = Vector2(round(cam_pos.x * 2.0) / 2.0, round(cam_pos.y * 2.0) / 2.0)


func _camera_target() -> Vector2:
	var target := _free_pos * TILE_SIZE + Vector2(8.0, 8.0)
	var view := get_viewport_rect().size / CAMERA_ZOOM
	var half := view * 0.5
	var map_w := float(WorldMap.MAP_W) * TILE_SIZE
	var map_h := float(WorldMap.MAP_H) * TILE_SIZE
	if map_w <= view.x:
		target.x = map_w * 0.5
	else:
		target.x = clampf(target.x, half.x, map_w - half.x)
	if map_h <= view.y:
		target.y = map_h * 0.5
	else:
		target.y = clampf(target.y, half.y, map_h - half.y)
	return target


# ---- 입력 & 이동 ----

func _solid_at_pos(p: Vector2) -> bool:
	## index.html checkSolidAt(): ±0.28 타일 4점 → 반올림 타일이 고체인지.
	for ox in [-PLAYER_HALF, PLAYER_HALF]:
		for oy in [-PLAYER_HALF, PLAYER_HALF]:
			var tx := int(round(p.x + ox))
			var ty := int(round(p.y + oy))
			if WorldMap.is_solid(WorldMap.tile_at(_rows, tx, ty)):
				return true
	return false


func _handle_movement(delta: float) -> void:
	var vx := 0.0
	var vy := 0.0
	var kx := 0.0
	var ky := 0.0
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		kx -= 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		kx += 1.0
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		ky -= 1.0
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		ky += 1.0
	if kx != 0.0 or ky != 0.0:
		var kl := sqrt(kx * kx + ky * ky)
		vx = kx / kl
		vy = ky / kl
	else:
		var jv: Vector2 = _touch.get_move_vector()
		vx = jv.x
		vy = jv.y

	var mag := sqrt(vx * vx + vy * vy)
	if mag > 0.08:
		var clamped := minf(1.0, mag)
		_walk_speed = clamped
		var nx := (vx / mag) * clamped
		var ny := (vy / mag) * clamped
		var dx := nx * MOVE_SPEED * delta
		var dy := ny * MOVE_SPEED * delta

		# 방향(지배 축)
		if absf(nx) > absf(ny):
			_dir = "right" if nx > 0.0 else "left"
		else:
			_dir = "down" if ny > 0.0 else "up"
		GameState.dir = _dir

		# X축 → Y축 순서로 시도(슬라이딩)
		var prev := _free_pos
		var try_x := Vector2(_free_pos.x + dx, _free_pos.y)
		if not _solid_at_pos(try_x):
			_free_pos.x = try_x.x
		var try_y := Vector2(_free_pos.x, _free_pos.y + dy)
		if not _solid_at_pos(try_y):
			_free_pos.y = try_y.y

		var moved := _free_pos.distance_to(prev)
		_moving = moved > 0.002
		if _moving:
			var ntx := int(round(_free_pos.x))
			var nty := int(round(_free_pos.y))
			var t_key := "%d,%d" % [ntx, nty]
			if t_key != _last_tile_key:
				_last_tile_key = t_key
				GameState.tx = ntx
				GameState.ty = nty
				_hud.set_player_tile(ntx, nty, WorldMap.MAP_W, WorldMap.MAP_H)
				_on_step_complete()
				if _leaving:
					return
	else:
		_moving = false


func _on_step_complete() -> void:
	## index.html onStepComplete(): 걸음 수 → 선두 신뢰도 → 구역/발견 → 야생 조우.
	walk_steps += 1
	if walk_steps % WALK_TRUST_INTERVAL == 0 and not GameState.party.is_empty():
		var lead: Dictionary = GameState.party[0]
		var gained := BattleRules.gain_trust(lead, 1)
		if gained > 0:
			GameState.party_changed.emit()
			GameState.save_game()
			_hud.show_zone_toast("%s 신뢰도 +%d!" % [str(lead.get("name", "몬스터")), gained], "")

	_update_zone(false)
	var t := WorldMap.tile_at(_rows, GameState.tx, GameState.ty)
	if WorldMap.is_encounter_tile(t):
		if randf() < ENCOUNTER_CHANCE:
			_begin_encounter()


func _begin_encounter() -> void:
	if not GameState.party.any(BattleRules.can_fight):
		BattleRules.heal_party()
		GameState.save_game()
		_show_dialog(["기절해서 치유의 샘에서 회복했어요!"])
		return
	_leaving = true
	battle_requested.emit(str(WorldMap.zone_info(GameState.tx, GameState.ty)["name"]))


func _update_zone(initial: bool) -> void:
	var zone := WorldMap.zone_info(GameState.tx, GameState.ty)
	var zone_name := str(zone.get("name", ""))
	var wilds: Dictionary = GameData.spawns[zone_name]
	var subtitle := "%s · 야생 Lv.%d~%d" % [str(zone.get("subtitle", "")), int(wilds["min"]), int(wilds["max"])]
	var discovered_now := false
	var town_id := WorldMap.town_by_name(zone_name)
	if town_id == "":
		town_id = WorldMap.town_near_core(GameState.tx, GameState.ty, 1)
	if town_id != "" and not bool(GameState.discovered.get(town_id, false)):
		GameState.discover_town(town_id)
		GameState.save_game()
		discovered_now = true
		var tw: Dictionary = GameData.get_town(town_id)
		_hud.show_zone_toast("[거점] %s 발견!" % str(tw.get("name", zone_name)), "거점 해금!")
	elif zone_name != _last_zone:
		_hud.show_zone_toast(zone_name, subtitle)
	_last_zone = zone_name
	_hud.set_zone_title(zone_name)


func _update_raid_timer(delta: float) -> void:
	## 자동 습격 진입 OFF — 플레이어가 직접 「습격 방어 시작」을 누를 때만 방어 씬으로 넘어간다.
	if not AUTO_RAID_ENABLED:
		return
	if GameState.claimed_base_count() <= 0:
		return
	raid_countdown -= delta
	if raid_countdown > 0.0:
		return
	var active: Array = []
	for town_id in GameState.bases:
		if bool(GameState.bases[town_id]):
			active.append(str(town_id))
	if active.is_empty():
		raid_countdown = DEFAULT_RAID_COUNTDOWN
		return
	var picked: String = str(active[randi() % active.size()])
	raid_countdown = -1.0  # 다음 월드 진입 시 디펜스 결과에 따라 재설정
	_leaving = true
	defense_requested.emit(picked)


# ---- 상호작용 ----

func _on_action_pressed() -> void:
	if _leaving:
		return
	if _dialog_open:
		_advance_dialog()
		return
	if _is_ui_blocking():
		return
	interact()


func interact() -> void:
	if _dir == "up":
		interact_at(GameState.tx, GameState.ty - 1)
	elif _dir == "down":
		interact_at(GameState.tx, GameState.ty + 1)
	elif _dir == "left":
		interact_at(GameState.tx - 1, GameState.ty)
	else:
		interact_at(GameState.tx + 1, GameState.ty)


func interact_at(fx: int, fy: int) -> void:
	## index.html interactAt(): + 치유 / $ 상점 / A 감정소 / B 거점 코어 / ! 표지판.
	var t := WorldMap.tile_at(_rows, fx, fy)
	match t:
		"+":
			BattleRules.heal_party()
			GameState.save_game()
			Sound.play("heal")
			_show_dialog(["치유의 샘에서 쉬었어요! 파트너 HP와 기술 PP가 가득 찼습니다."])
		"$":
			_open_shop()
		"A":
			_open_appraiser()
		"B":
			var town_id := WorldMap.town_at_core(fx, fy)
			if town_id != "":
				_open_base_dialog(town_id)
		"X":
			_open_boss_dialog(WorldMap.boss_at(fx, fy))
		"!":
			_show_dialog(["안내: 3개 마을(금빛마을·물결항구·별빛고원)을 거점으로 삼아 타운 디펜스를 지켜내세요!"])


# ---- 구역 보스 ----

func _make_boss_sprite(boss_id: String) -> Sprite2D:
	## 타일 한 칸에 발을 딛고 선 큰 몬스터. 쉬는 동안에는 흐리게 보인다.
	var boss: Dictionary = GameData.bosses[boss_id]
	var sprite := Sprite2D.new()
	sprite.name = "Boss_%s" % boss_id
	sprite.texture = UiKit.load_species_texture(int(boss["species"]))
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.scale = Vector2.ONE * BOSS_SPRITE_PX / sprite.texture.get_width()
	sprite.position = Vector2(float(boss["tile"][0]) + 0.5, float(boss["tile"][1]) + 1.0) * TILE_SIZE - Vector2(0.0, BOSS_SPRITE_PX * 0.5)
	if GameState.boss_rest_left(boss_id) > 0:
		sprite.modulate = Color(0.5, 0.55, 0.65, 0.45)
	return sprite


func _open_boss_dialog(boss_id: String) -> void:
	var boss := GameState.boss_now(boss_id)
	var rest := GameState.boss_rest_left(boss_id)
	if rest > 0:
		_show_dialog(["%s: 지쳐서 쉬는 중이에요. %d분 뒤에 다시 도전할 수 있어요." % [boss["name"], ceili(rest / 60.0)]])
		return
	var shell := _make_overlay_shell()
	var column: VBoxContainer = shell["column"]
	_make_title_row(column, "[보스] %s Lv.%d" % [boss["name"], int(boss["level"])], "돌아가기")
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_theme_constant_override("separation", 24)
	column.add_child(body)
	body.add_child(_make_mon_sprite_rect(int(boss["species"]), 150.0))
	var info := VBoxContainer.new()
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 8)
	body.add_child(info)
	var pill_row := HBoxContainer.new()
	pill_row.add_child(_make_el_pill(str(GameData.get_species(int(boss["species"]))["el"]), 10))
	var wins := int(GameState.boss_wins.get(boss_id, 0))
	if wins > 0:
		pill_row.add_child(UiKit.make_pill("%d번 이김" % wins, 11, UiKit.COLOR_GOLD, UiKit.COLOR_GOLD, Color(0.98, 0.8, 0.08, 0.14), 8))
	info.add_child(pill_row)
	info.add_child(UiKit.make_label("부하 %d마리(Lv.%d)와 함께 싸워요." % [boss["minions"].size(), int(boss["minionLevel"])], 12, UiKit.COLOR_TEXT))
	var gear_text := "%s등급 장비" % boss["grade"]
	if float(boss["gearBonus"]) > 0.0:
		gear_text += "(능력치 +%d%%)" % int(round(float(boss["gearBonus"]) * 100.0))
	info.add_child(UiKit.make_label("보상: %s 1개 확정 · %dG" % [gear_text, int(boss["gold"])], 12, UiKit.COLOR_GOLD))
	info.add_child(UiKit.make_label("이길 때마다 더 강해지고 보상도 좋아져요.", 10, UiKit.COLOR_TEXT_MUTED))
	info.add_child(UiKit.make_label("별빛볼로 잡을 수 없고, 이기면 %d분 동안 쉬어요." % int(GameData.boss_rest_seconds / 60.0), 10, UiKit.COLOR_TEXT_MUTED))
	var go_btn := UiKit.make_button("도전하기", false, true)
	go_btn.add_theme_font_size_override("font_size", 13)
	go_btn.custom_minimum_size = Vector2(160.0, 34.0)
	go_btn.pressed.connect(_challenge_boss.bind(boss_id))
	info.add_child(go_btn)
	_open_overlay(shell["root"])


func _challenge_boss(boss_id: String) -> void:
	if _leaving:
		return
	_close_overlay()
	if not GameState.party.any(BattleRules.can_fight):
		_show_dialog(["싸울 수 있는 도트몬이 없어요! 치유의 샘에서 회복한 뒤 다시 도전하세요."])
		return
	_leaving = true
	boss_requested.emit(boss_id)


func _open_base_dialog(town_id: String) -> void:
	var tw: Dictionary = GameData.get_town(town_id)
	if tw.is_empty():
		return
	if not bool(GameState.bases.get(town_id, false)):
		## 거점 활성화 — 자동 습격 OFF이므로 바로 방어 씬으로 넘어가지 않고 안내만 한다.
		GameState.claim_base(town_id)
		raid_countdown = float(BattleRules.rand_int(24, 38))  # 값만 세팅(자동 발동 없음)
		GameState.save_game()
		_show_dialog([
			"%s 거점 코어를 활성화했다!" % str(tw.get("name", "")),
			"거점 코어에서 「정원 가기」로 도트몬에게 일을 맡기고, 준비되면 「습격 방어 시작」으로 방어에 나서세요.",
		])
	else:
		_open_bases_panel()


func _request_defense(town_id: String) -> void:
	if _leaving:
		return
	if not GameState.party.any(BattleRules.can_fight):
		_show_dialog(["싸울 수 있는 도트몬이 없어요! 치유의 샘에서 회복한 뒤 다시 도전하세요."])
		return
	_leaving = true
	defense_requested.emit(town_id)


# ---- 오버레이 공통 ----

func _is_ui_blocking() -> bool:
	return _overlay != null or _dialog_open


func _refresh_touch_enabled() -> void:
	if _touch != null:
		_touch.set_interactive(not _is_ui_blocking())


func _open_overlay(panel: Control) -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = panel
	_ui_layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_refresh_touch_enabled()


func _close_overlay() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null
	_refresh_touch_enabled()


func _make_overlay_shell() -> Dictionary:
	## 배경 어둠 + 둥근 창 + 세로 컬럼까지 공통 껍데기.
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_STOP

	var backdrop := ColorRect.new()
	backdrop.color = UiKit.COLOR_BACKDROP
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var outer := MarginContainer.new()
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_theme_constant_override("margin_left", 14)
	outer.add_theme_constant_override("margin_right", 14)
	outer.add_theme_constant_override("margin_top", 10)
	outer.add_theme_constant_override("margin_bottom", 10)
	root.add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var window := PanelContainer.new()
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	window.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 16, UiKit.COLOR_PANEL_BG, 12, 10))
	outer.add_child(window)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	window.add_child(column)
	return {"root": root, "column": column}


func _make_title_row(column: VBoxContainer, title_text: String, close_text: String = "닫기") -> HBoxContainer:
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	column.add_child(title_row)
	var title := UiKit.make_label(title_text, 14, UiKit.COLOR_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(title)
	var close_btn := UiKit.make_button(close_text)
	close_btn.add_theme_font_size_override("font_size", 11)
	close_btn.pressed.connect(_close_overlay)
	title_row.add_child(close_btn)
	return title_row


func _make_el_pill(el_id: String, font_size: int = 10) -> PanelContainer:
	var info: Dictionary = GameData.get_element(el_id)
	var col: Color = Color.from_string(str(info.get("color", "#7d8590")), UiKit.COLOR_TEXT_DIM)
	return UiKit.make_pill(str(info.get("name", el_id)), font_size, col, col, Color(col.r, col.g, col.b, 0.22), 8)


func _make_mon_sprite_rect(species_id: int, px: float, rare: bool = false) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(px, px)
	rect.size = Vector2(px, px)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture = UiKit.load_species_texture(species_id, rare)
	return rect


# ---- 메뉴 서랍 / 패널 연결 ----

func _on_menu_requested() -> void:
	if _is_ui_blocking() or _leaving:
		return
	var menu = MENU_SCENE.instantiate()
	menu.closed.connect(_close_overlay)
	menu.party_requested.connect(_on_menu_party_requested)
	menu.bag_requested.connect(_on_menu_bag_requested)
	menu.dex_requested.connect(_open_dex_panel)
	menu.save_code_requested.connect(_open_save_code_panel)
	_open_overlay(menu)


func _open_save_code_panel() -> void:
	var panel = SaveCodePanel.new()
	panel.closed.connect(_close_overlay)
	panel.imported.connect(func() -> void: save_imported.emit())
	_open_overlay(panel)


func _on_menu_party_requested() -> void:
	_party_scroll = 0
	_open_party_list("detail")


func _on_menu_bag_requested() -> void:
	_open_bag_panel()


func _open_bag_panel() -> void:
	var panel = BAG_SCENE.instantiate()
	panel.closed.connect(_close_overlay)
	panel.harness_selected.connect(_on_bag_harness_selected)
	panel.open_equip_requested.connect(_on_bag_open_equip_requested)
	_open_overlay(panel)


func _open_dex_panel() -> void:
	var panel = DEX_SCENE.instantiate()
	panel.closed.connect(_close_overlay)
	_open_overlay(panel)


func _on_bag_harness_selected(bag_idx: int) -> void:
	if bag_idx < 0 or bag_idx >= GameState.harness_bag.size():
		return
	var item: Dictionary = GameState.harness_bag[bag_idx]
	var slot := str(item.get("slot", "head"))
	_open_party_list("equip", slot)


func _on_bag_open_equip_requested(slot: String) -> void:
	## 가방 장비 카드의 "부위 장비 화면" 요청.
	## 파티가 1마리면 그 몬스터로 바로 열고, 2마리 이상이면 누구에게 끼울지 먼저 고르게 한다.
	if GameState.party.size() <= 1:
		_open_slot_equip(0, slot)
		return
	_open_equip_target_picker(slot)


func _open_equip_target_picker(slot: String) -> void:
	## 장비 장착 대상 선택 오버레이 — 고르면 선택한 몬스터의 SlotEquipPanel을 연다.
	var shell := _make_overlay_shell()
	var root: Control = shell["root"]
	var column: VBoxContainer = shell["column"]
	root.name = "EquipTargetPicker"
	var slot_meta: Dictionary = UiKit.slot_meta(slot)
	var slot_label := str(slot_meta.get("label", slot))
	_make_title_row(column, "누구에게 끼울까요?")
	var hint := UiKit.make_label("%s 장비를 장착할 도트몬을 골라 주세요." % slot_label, 10, UiKit.COLOR_TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)

	for i in _party_order():
		grid.add_child(_make_party_card(i, "equip", slot))

	_open_overlay(root)


func _open_monster_detail(idx: int) -> void:
	var panel = DETAIL_SCENE.instantiate()
	panel.closed.connect(_on_detail_closed.bind(idx))
	panel.slot_selected.connect(_on_detail_slot_selected)
	_open_overlay(panel)
	panel.set_party_index(idx)


func _on_detail_closed(_idx: int) -> void:
	_open_party_list("detail")


func _on_detail_slot_selected(party_idx: int, slot: String) -> void:
	_open_slot_equip(party_idx, slot)


func _open_slot_equip(party_idx: int, slot: String) -> void:
	var panel = SLOT_EQUIP_SCENE.instantiate()
	panel.closed.connect(_on_slot_equip_closed.bind(party_idx))
	_open_overlay(panel)
	panel.set_target(party_idx, slot)


func _on_slot_equip_closed(party_idx: int) -> void:
	if party_idx >= 0 and party_idx < GameState.party.size():
		_open_monster_detail(party_idx)
	else:
		_close_overlay()


# ---- 파티 목록 (index.html openParty / 장비 장착 대상 선택) ----

func _open_party_list(mode: String = "detail", slot: String = "") -> void:
	var shell := _make_overlay_shell()
	var root: Control = shell["root"]
	var column: VBoxContainer = shell["column"]
	var pick_title := "[파티] 장비를 장착할 도트몬 선택"
	if mode == "equip":
		var slot_meta: Dictionary = UiKit.slot_meta(slot)
		pick_title = "[파티] %s 장비를 장착할 도트몬 선택" % str(slot_meta.get("label", slot))
	var title_text: String = pick_title if mode == "equip" else ("[파티] 도트몬 덱 (%d마리 보유)" % GameState.party.size())
	var title_row := _make_title_row(column, title_text)
	if mode == "detail":
		for option in [["", "파티순"], ["level", "레벨순"], ["element", "속성순"]]:
			var btn := UiKit.make_button(option[1], _party_sort == option[0])
			btn.pressed.connect(_set_party_sort.bind(option[0]))
			title_row.add_child(btn)
			title_row.move_child(btn, -2)

	var hint_text := "전투마다 최대 5마리가 출전해요. 물약은 선두가 받아요. 탭하면 상세 보기와 놓아주기를 할 수 있어요."
	if mode == "equip":
		var slot_meta2: Dictionary = UiKit.slot_meta(slot)
		hint_text = "이 몬스터의 %s 부위에 방금 고른 장비를 장착할 수 있어요." % str(slot_meta2.get("label", slot))
	var hint := UiKit.make_label(hint_text, 10, UiKit.COLOR_TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	if GameState.party.is_empty():
		var empty := UiKit.make_label("파티에 몬스터가 없어요.", 12, UiKit.COLOR_TEXT_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(0, 120)
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		column.add_child(empty)
		_open_overlay(root)
		return

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)

	for i in _party_order():
		grid.add_child(_make_party_card(i, mode, slot))

	_open_overlay(root)
	if mode == "detail":
		await get_tree().process_frame  # 카드 배치가 끝나야 스크롤할 수 있다
		if is_instance_valid(scroll):
			scroll.scroll_vertical = _party_scroll
			scroll.get_v_scroll_bar().value_changed.connect(func(v: float) -> void: _party_scroll = int(v))


func _set_party_sort(sort: String) -> void:
	_party_sort = sort
	_party_scroll = 0
	_open_party_list("detail")


func _party_order() -> Array:
	## 화면에 보일 순서대로 늘어놓은 파티 번호. 실제 파티 순서는 바꾸지 않는다.
	var order := range(GameState.party.size())
	var els: Array = GameData.elements.keys()
	var key := func(i: int) -> Array:
		var mon: Dictionary = GameState.party[i]
		var el := els.find(str(GameData.get_species(int(mon["speciesId"]))["el"])) if _party_sort == "element" else 0
		return [el, -int(mon["level"]), i]
	if _party_sort != "":
		order.sort_custom(func(a: int, b: int) -> bool: return key.call(a) < key.call(b))
	return order


func _make_party_card(idx: int, mode: String, slot: String) -> PanelContainer:
	var raw: Variant = GameState.party[idx]
	var mon: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	var sp: Dictionary = GameData.get_species(int(mon.get("speciesId", 1)))
	var el_id := str(sp.get("el", "neutral"))
	var hp := int(mon.get("hp", 0))
	var max_hp := maxi(1, int(mon.get("maxHp", 1)))
	var dead := hp <= 0

	var card := PanelContainer.new()
	card.name = "PartyCard%d" % idx
	card.set_meta("party_idx", idx)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 62)
	var normal := UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 12, UiKit.COLOR_CARD_BG, 8, 5)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 12, UiKit.COLOR_CARD_BG_HOVER, 8, 5)
	card.add_theme_stylebox_override("panel", normal)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)

	var sprite := _make_mon_sprite_rect(int(mon.get("speciesId", 1)), 44.0, bool(mon.get("rare", false)))
	if dead:
		sprite.modulate = Color(0.45, 0.45, 0.45, 0.8)
	row.add_child(sprite)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(top)
	var name_label := UiKit.make_label("Lv.%d %s" % [int(mon.get("level", 1)), str(mon.get("name", "?"))], 12,
		UiKit.COLOR_TEXT_DIM if dead else UiKit.COLOR_TEXT)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_label)
	top.add_child(_make_el_pill(el_id, 8))
	if bool(mon.get("rare", false)):
		top.add_child(UiKit.make_rare_pill(10))
	if str(mon.get("job", "")) != "":
		top.add_child(UiKit.make_pill("작업 중", 10, UiKit.COLOR_GOLD, UiKit.COLOR_GOLD, Color(0.98, 0.8, 0.08, 0.14), 8))
	if BattleRules.can_evolve(mon):
		top.add_child(UiKit.make_pill("진화 가능", 10, UiKit.COLOR_CYAN, UiKit.COLOR_CYAN, Color(0.22, 0.74, 0.97, 0.16), 8))
	if dead:
		top.add_child(UiKit.make_pill("기절", 10, UiKit.COLOR_RED, UiKit.COLOR_RED, Color(0.97, 0.44, 0.44, 0.16), 8))

	var hp_label := UiKit.make_label("%sHP %d / %d · 신뢰도 %d%s" % ["선두 · " if idx == 0 else "", hp, max_hp,
		int(mon.get("trust", 0)), " · 잠금" if GameState.is_locked(mon) else ""], 10, UiKit.COLOR_TEXT_MUTED)
	hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(hp_label)

	var hp_fill_col: Color = UiKit.COLOR_HP_FILL
	var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
	if ratio <= 0.25:
		hp_fill_col = UiKit.COLOR_RED
	elif ratio <= 0.5:
		hp_fill_col = UiKit.COLOR_GOLD
	var bar := UiKit.make_bar(float(hp), float(max_hp), hp_fill_col, 4.0)
	info.add_child(bar)

	UiKit.ignore_mouse_recursive(card)
	UiKit.set_hover_style(card, normal, hover)
	var bound_idx := idx
	if mode == "equip":
		var bound_slot := slot
		UiKit.attach_click(card, func() -> void: _open_slot_equip(bound_idx, bound_slot))
	else:
		UiKit.attach_click(card, func() -> void: _open_monster_detail(bound_idx))
	return card


# ---- 상점 (index.html openShop: 별빛볼 100G · 상처약 80G · 황금열매 220G · 신뢰의 간식 150G) ----

func _open_shop() -> void:
	var shell := _make_overlay_shell()
	var root: Control = shell["root"]
	var column: VBoxContainer = shell["column"]
	_make_title_row(column, "[상점] (%dG)" % GameState.gold, "나가기")
	var hint := UiKit.make_label("아이템을 탭하면 바로 구매합니다. 별빛볼은 야생 전투에서 포획할 때 사용해요.", 10, UiKit.COLOR_TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	for item in SHOP_ITEMS:
		var key := str(item["key"])
		var price := int(item["price"])
		var row_panel := PanelContainer.new()
		row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var normal := UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 11, UiKit.COLOR_CARD_BG, 8, 6)
		var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 11, UiKit.COLOR_CARD_BG_HOVER, 8, 6)
		row_panel.add_theme_stylebox_override("panel", normal)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_panel.add_child(row)

		var name_col := VBoxContainer.new()
		name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_col.add_theme_constant_override("separation", 0)
		name_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_col)
		var name_label := UiKit.make_label("%s (보유 %d개)" % [str(item["name"]), int(GameState.bag.get(key, 0))], 12, UiKit.COLOR_TEXT)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_col.add_child(name_label)
		var desc_label := UiKit.make_label(str(item["desc"]), 10, UiKit.COLOR_TEXT_DIM)
		desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_col.add_child(desc_label)

		var price_label := UiKit.make_label("%dG" % price, 12, UiKit.COLOR_GOLD)
		price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		price_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(price_label)

		UiKit.ignore_mouse_recursive(row_panel)
		UiKit.set_hover_style(row_panel, normal, hover)
		UiKit.attach_click(row_panel, _on_shop_item_clicked.bind(key, price, hint))
		column.add_child(row_panel)

	_open_overlay(root)


func _on_shop_item_clicked(key: String, price: int, hint_label: Label) -> void:
	if not GameState.spend_gold(price):
		if hint_label != null and is_instance_valid(hint_label):
			hint_label.text = "골드 부족! %dG가 필요해요." % price
			hint_label.add_theme_color_override("font_color", UiKit.COLOR_RED)
		return
	Sound.play("coin")
	GameState.bag[key] = int(GameState.bag.get(key, 0)) + 1
	GameState.bag_changed.emit()
	GameState.save_game()
	_open_shop()


# ---- 감정소 (index.html openAppraiser: 개체값 감정 50G) ----

func _open_appraiser() -> void:
	var shell := _make_overlay_shell()
	var root: Control = shell["root"]
	var column: VBoxContainer = shell["column"]
	_make_title_row(column, "[감정] 개체값 감정 (50G)", "나가기")
	var hint := UiKit.make_label("숨은 개체값(생명력·공격력·방어력)을 50G에 밝혀요. 등급: 평균 25↑ S · 19↑ A · 12↑ B · 그 외 C",
		10, UiKit.COLOR_TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	if GameState.party.is_empty():
		var empty := UiKit.make_label("감정할 몬스터가 없어요.", 12, UiKit.COLOR_TEXT_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(0, 120)
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		column.add_child(empty)
		_open_overlay(root)
		return

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	for i in range(GameState.party.size()):
		var raw: Variant = GameState.party[i]
		var mon: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
		var revealed := bool(mon.get("ivRevealed", false))
		var iv: Dictionary = mon.get("iv", {"hp": 0, "atk": 0, "def": 0})
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT if revealed else UiKit.COLOR_BORDER_FAINT, 1, 12,
			UiKit.COLOR_CARD_BG, 8, 5))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)
		row.add_child(_make_mon_sprite_rect(int(mon.get("speciesId", 1)), 40.0, bool(mon.get("rare", false))))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 1)
		row.add_child(info)
		info.add_child(UiKit.make_label("%s Lv.%d" % [str(mon.get("name", "?")), int(mon.get("level", 1))], 12, UiKit.COLOR_TEXT))
		if revealed:
			var grade := BattleRules.iv_grade(iv)
			info.add_child(UiKit.make_label("생명력 %d · 공격력 %d · 방어력 %d · %s급" % [int(iv.get("hp", 0)), int(iv.get("atk", 0)), int(iv.get("def", 0)), grade],
				11, UiKit.COLOR_GOLD_SOFT))
			row.add_child(UiKit.make_pill("감정 완료 (%s급)" % grade, 10, UiKit.COLOR_GOLD_SOFT, UiKit.COLOR_GOLD,
				Color(0.98, 0.8, 0.08, 0.16), 8))
		else:
			info.add_child(UiKit.make_label("생명력 ??? · 공격력 ??? · 방어력 ???", 11, UiKit.COLOR_TEXT_DIM))
			var btn := UiKit.make_button("개체값 감정 (50G)", true)
			btn.add_theme_font_size_override("font_size", 10)
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var bound_idx := i
			btn.pressed.connect(func() -> void: _appraise_party_mon(bound_idx))
			row.add_child(btn)
		list.add_child(panel)

	_open_overlay(root)


func _appraise_party_mon(party_idx: int) -> void:
	if party_idx < 0 or party_idx >= GameState.party.size():
		return
	var mon: Dictionary = GameState.party[party_idx]
	if bool(mon.get("ivRevealed", false)):
		return
	if not GameState.spend_gold(50):
		_hud.show_zone_toast("골드 부족 (50G)", "감정에는 50G가 필요해요")
		return
	mon["ivRevealed"] = true
	GameState.save_game()
	_open_appraiser()


# ---- 거점 현황 (index.html openBases) ----

func _open_bases_panel() -> void:
	var shell := _make_overlay_shell()
	var root: Control = shell["root"]
	var column: VBoxContainer = shell["column"]
	_make_title_row(column, "[거점] 현황 (%d/%d)" % [GameState.claimed_base_count(), GameData.town_count()])
	var hint := UiKit.make_label("마을은 직접 모험해서 도착해야 해금됩니다! 방어 평가(S~C)가 높을수록 더 좋은 옵션의 하네스와 수호 도트몬을 받아요.",
		10, UiKit.COLOR_TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	for town_id in GameData.towns:
		var tw: Dictionary = GameData.towns[town_id]
		var tid := str(tw.get("id", town_id))
		var disc := bool(GameState.discovered.get(tid, false))
		var on := bool(GameState.bases.get(tid, false))
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 12, UiKit.COLOR_CARD_BG, 9, 6))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 1)
		row.add_child(info)
		var status_text := "미탐험"
		if disc:
			status_text = "거점 활성" if on else "발견됨 (미활성)"
		info.add_child(UiKit.make_label("%s  ·  %s" % [str(tw.get("name", tid)), status_text], 12,
			UiKit.COLOR_GOLD if on else (UiKit.COLOR_TEXT if disc else UiKit.COLOR_TEXT_DIM)))
		if disc:
			var wl: Array = tw.get("waveLv", [2, 4])
			var wave_count := DefenseScript.wave_count(GameState.claimed_base_count())
			info.add_child(UiKit.make_label("권장 Lv %d~%d · 웨이브 %d마리" % [int(wl[0]), int(wl[1]), wave_count], 10, UiKit.COLOR_TEXT_MUTED))
			var go_btn := UiKit.make_button("이동")
			go_btn.add_theme_font_size_override("font_size", 10)
			go_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var bound_tid := tid
			go_btn.pressed.connect(func() -> void: _teleport_to_town(bound_tid))
			row.add_child(go_btn)
			if on:
				var def_btn := UiKit.make_button("습격 방어 시작", false, true)
				def_btn.add_theme_font_size_override("font_size", 10)
				def_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				def_btn.pressed.connect(func() -> void: _start_defense_from_panel(bound_tid))
				row.add_child(def_btn)
			else:
				var claim_btn := UiKit.make_button("거점으로 삼기", true)
				claim_btn.add_theme_font_size_override("font_size", 10)
				claim_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				claim_btn.pressed.connect(func() -> void: _claim_from_panel(bound_tid))
				row.add_child(claim_btn)
		column.add_child(panel)

	if GameState.claimed_base_count() > 0:
		var garden_btn := UiKit.make_button("정원 가기", true)
		garden_btn.pressed.connect(_request_garden)
		column.add_child(garden_btn)

	_open_overlay(root)


func _request_garden() -> void:
	if _leaving:
		return
	_leaving = true
	_close_overlay()
	garden_requested.emit()


func _teleport_to_town(town_id: String) -> void:
	var tw: Dictionary = GameData.get_town(town_id)
	if tw.is_empty():
		return
	var spawn: Array = tw.get("spawn", [14, 34])
	GameState.tx = int(spawn[0])
	GameState.ty = int(spawn[1])
	_free_pos = Vector2(float(GameState.tx), float(GameState.ty))
	_last_tile_key = "%d,%d" % [GameState.tx, GameState.ty]
	_camera.position = _camera_target()
	GameState.save_game()
	_hud.set_player_tile(GameState.tx, GameState.ty, WorldMap.MAP_W, WorldMap.MAP_H)
	_close_overlay()
	_unlock_and_refresh_zone()


func _claim_from_panel(town_id: String) -> void:
	if GameState.claim_base(town_id):
		raid_countdown = float(BattleRules.rand_int(24, 36))
		GameState.save_game()
	_open_bases_panel()


func _start_defense_from_panel(town_id: String) -> void:
	_close_overlay()
	_request_defense(town_id)


func _unlock_and_refresh_zone() -> void:
	_last_zone = ""
	_update_zone(false)


# ---- 대화 상자 (index.html openDialog / advanceDialog) ----

func _setup_dialog() -> void:
	_dialog_root = Control.new()
	_dialog_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(_dialog_root)
	_dialog_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_dialog_panel = PanelContainer.new()
	_dialog_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog_panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_GOLD, 1, 14, Color(0.063, 0.086, 0.11, 0.94), 12, 8))
	_dialog_panel.anchor_left = 0.0
	_dialog_panel.anchor_right = 1.0
	_dialog_panel.anchor_top = 1.0
	_dialog_panel.anchor_bottom = 1.0
	_dialog_panel.offset_left = 22.0
	_dialog_panel.offset_right = -22.0
	_dialog_panel.offset_top = -98.0
	_dialog_panel.offset_bottom = -14.0
	_dialog_panel.visible = false
	_dialog_root.add_child(_dialog_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_dialog_panel.add_child(v)

	_dialog_label = UiKit.make_label("", 12, UiKit.COLOR_TEXT)
	_dialog_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dialog_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_dialog_label)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	var next_btn := UiKit.make_button("계속 ▼", true)
	next_btn.add_theme_font_size_override("font_size", 11)
	next_btn.pressed.connect(_advance_dialog)
	row.add_child(next_btn)


func show_dialog_lines(lines: Array, callback: Callable = Callable()) -> void:
	## Main(디펜스 결과 등)에서 대화 상자를 띄울 때 쓰는 공개 API.
	_show_dialog(lines, callback)


func _show_dialog(lines: Array, callback: Callable = Callable()) -> void:
	if lines.is_empty():
		if callback.is_valid():
			callback.call()
		return
	_dialog_lines = lines.duplicate()
	_dialog_cb = callback
	_dialog_open = true
	_dialog_label.text = str(_dialog_lines[0])
	_dialog_panel.visible = true
	_refresh_touch_enabled()


func _advance_dialog() -> void:
	if not _dialog_open:
		return
	_dialog_lines.pop_front()
	if not _dialog_lines.is_empty():
		_dialog_label.text = str(_dialog_lines[0])
		return
	_dialog_open = false
	_dialog_panel.visible = false
	_refresh_touch_enabled()
	var cb := _dialog_cb
	_dialog_cb = Callable()
	if cb.is_valid():
		cb.call()


# ---- 키보드 보조 (Enter/Space 상호작용·대화 진행, Esc 닫기) ----

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.keycode == KEY_ENTER or key_event.keycode == KEY_SPACE or key_event.keycode == KEY_Z:
		get_viewport().set_input_as_handled()
		_on_action_pressed()
	elif key_event.keycode == KEY_ESCAPE:
		if _dialog_open:
			get_viewport().set_input_as_handled()
			_advance_dialog()
		elif _overlay != null:
			get_viewport().set_input_as_handled()
			_close_overlay()
