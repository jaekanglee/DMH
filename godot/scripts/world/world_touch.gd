extends CanvasLayer
## 월드 터치 조작 — 좌하단 360° 가상 조이스틱 + 우하단 A(상호작용) 버튼.
## 마우스(에뮬레이션 포함)와 터치를 모두 받는다. 데스크톱에서는 WASD/방향키도 함께 동작.

signal action_pressed()

const JOY_SIZE := 150.0
const JOY_CENTER := Vector2(75.0, 75.0)
const JOY_BASE_R := 34.0
const JOY_KNOB_R := 14.0
const JOY_MAX := 40.0
const JOY_DEADZONE := 0.14
const ACTION_SIZE := 60.0
const EDGE_MARGIN := 8.0


class Joystick extends Control:
	var move_vec: Vector2 = Vector2.ZERO
	var _active: bool = false
	var _knob: Vector2 = Vector2.ZERO

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		# 좌하단 앵커: 와이드 화면(aspect=expand)에서도 화면 왼쪽·아래 끝에 붙는다.
		anchor_left = 0.0
		anchor_right = 0.0
		anchor_top = 1.0
		anchor_bottom = 1.0
		offset_left = EDGE_MARGIN
		offset_right = EDGE_MARGIN + JOY_SIZE
		offset_top = -(EDGE_MARGIN + JOY_SIZE)
		offset_bottom = -EDGE_MARGIN
		custom_minimum_size = Vector2(JOY_SIZE, JOY_SIZE)

	func reset() -> void:
		_active = false
		move_vec = Vector2.ZERO
		_knob = Vector2.ZERO
		queue_redraw()

	func _center() -> Vector2:
		return size * 0.5

	func _update_from_local(local_pos: Vector2) -> void:
		var d := local_pos - _center()
		var dist := d.length()
		if dist > 40.0:
			d = d / dist * 40.0
		_knob = d
		var nx := d.x / 40.0
		var ny := d.y / 40.0
		var mag := sqrt(nx * nx + ny * ny)
		if mag < 0.14:
			move_vec = Vector2.ZERO
		else:
			var scaled := (mag - 0.14) / 0.86
			move_vec = Vector2(nx / mag, ny / mag) * scaled
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_active = true
					_update_from_local(mb.position)
				else:
					reset()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if _active:
				_update_from_local(mm.position)
		elif event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.pressed and not _active:
				_active = true
				_update_from_local(st.position)
			elif not st.pressed:
				reset()
		elif event is InputEventScreenDrag:
			var sd := event as InputEventScreenDrag
			if _active:
				_update_from_local(sd.position)

	func _draw() -> void:
		var c := _center()
		draw_circle(c, JOY_BASE_R + 6.0, Color(0.0, 0.0, 0.0, 0.22))
		draw_arc(c, JOY_BASE_R, 0.0, TAU, 40, Color(1.0, 1.0, 1.0, 0.45), 2.0, true)
		draw_circle(c, JOY_BASE_R, Color(1.0, 1.0, 1.0, 0.08))
		draw_circle(c + _knob, JOY_KNOB_R, Color(1.0, 1.0, 1.0, 0.42))
		draw_arc(c + _knob, JOY_KNOB_R, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.78), 1.5, true)


var _joystick: Joystick = null
var _action_button: Button = null
var _interactive: bool = true


func _ready() -> void:
	layer = 15
	_joystick = Joystick.new()
	_joystick.name = "Joystick"
	add_child(_joystick)

	_action_button = Button.new()
	_action_button.name = "ActionA"
	_action_button.text = "A"
	_action_button.focus_mode = Control.FOCUS_NONE
	_action_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_action_button.add_theme_font_size_override("font_size", 18)
	_action_button.add_theme_color_override("font_color", Color(1.0, 0.98, 0.85))
	_action_button.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.85))
	_action_button.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	var normal := _round_style(Color(1.0, 0.83, 0.28, 0.9), 2, 30, Color(0.06, 0.09, 0.12, 0.62))
	var hover := _round_style(Color(1.0, 0.9, 0.45, 1.0), 2, 30, Color(0.12, 0.16, 0.2, 0.78))
	var pressed := _round_style(Color(1.0, 0.95, 0.6, 1.0), 2, 30, Color(0.98, 0.8, 0.08, 0.55))
	_action_button.add_theme_stylebox_override("normal", normal)
	_action_button.add_theme_stylebox_override("hover", hover)
	_action_button.add_theme_stylebox_override("pressed", pressed)
	_action_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# 우하단 앵커: 뷰포트 폭이 얼마든 오른쪽·아래 끝에 붙는다.
	_action_button.anchor_left = 1.0
	_action_button.anchor_right = 1.0
	_action_button.anchor_top = 1.0
	_action_button.anchor_bottom = 1.0
	_action_button.offset_left = -(EDGE_MARGIN + ACTION_SIZE)
	_action_button.offset_right = -EDGE_MARGIN
	_action_button.offset_top = -(EDGE_MARGIN + ACTION_SIZE)
	_action_button.offset_bottom = -EDGE_MARGIN
	_action_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_action_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_action_button.custom_minimum_size = Vector2(ACTION_SIZE, ACTION_SIZE)
	_action_button.pressed.connect(_on_action_pressed)
	add_child(_action_button)


func _round_style(border: Color, border_width: int, radius: int, bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	return sb


func _on_action_pressed() -> void:
	if not _interactive:
		return
	action_pressed.emit()


func get_move_vector() -> Vector2:
	if not _interactive or _joystick == null:
		return Vector2.ZERO
	return _joystick.move_vec


func set_interactive(on: bool) -> void:
	_interactive = on
	visible = on
	if _joystick != null:
		_joystick.reset()
	if _action_button != null:
		_action_button.disabled = not on
