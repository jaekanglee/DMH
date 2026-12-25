extends PanelContainer
## 첫 할 일 배너 — 지금 할 일 하나를 보여 주고, 끝내면 보상을 알린 뒤 다음으로 넘어간다.
## blocked가 true를 돌려주는 동안(대화·메뉴)에는 완료 처리를 미뤄 보상 안내를 놓치지 않게 한다.

signal step_completed()

const UiKit := preload("res://scripts/ui/ui_style.gd")
const GuideRules := preload("res://scripts/core/guide_rules.gd")
const CHECK_SECONDS := 0.3
const CELEBRATE_SECONDS := 3.0
const WIDTH := 196.0

var blocked := func() -> bool: return false

var _wait := 0.0
var _title: Label
var _hint: Label


func _ready() -> void:
	name = "GuideBanner"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.x = WIDTH
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 1)
	add_child(col)
	_title = UiKit.make_label("", 11, UiKit.COLOR_GOLD)
	col.add_child(_title)
	_hint = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_hint)
	_show_step()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or blocked.call():
		return
	_wait = CHECK_SECONDS
	var title := str(GameState.guide_step().get("title", ""))
	var reward: String = GameState.advance_guide()
	if reward == "":
		_show_step()
		return
	_wait = CELEBRATE_SECONDS
	_set_style(UiKit.COLOR_GREEN)
	_title.text = "완료! %s" % title
	_hint.text = "보상: %s" % reward
	Sound.play("levelup")
	step_completed.emit()


func _show_step() -> void:
	var step: Dictionary = GameState.guide_step()
	visible = not step.is_empty()
	if not visible:
		return
	_set_style(UiKit.COLOR_GOLD)
	_title.text = "할 일 %d/%d · %s" % [int(GameState.guide["step"]) + 1, GuideRules.STEPS.size(), str(step["title"])]
	_hint.text = str(step["hint"])


func _set_style(color: Color) -> void:
	_title.add_theme_color_override("font_color", color)
	add_theme_stylebox_override("panel", UiKit.style_box(Color(color, 0.5), 1, 10, Color(0.063, 0.086, 0.11, 0.8), 8, 4))
