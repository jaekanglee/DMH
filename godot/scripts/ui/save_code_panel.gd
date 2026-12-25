extends Control
## 저장 옮기기 — 저장 코드를 복사하거나, 붙여 넣은 코드로 불러온다.
## 웹에서는 캔버스 글자 칸·클립보드가 iOS Safari에서 불안정해 HTML 창(textarea)을 띄운다.

signal closed()
signal imported()

const UiKit := preload("res://scripts/ui/ui_style.gd")
const SaveCode := preload("res://scripts/core/save_code.gd")

## 첫 화면에서 열면 불러오기만 한다.
var import_only := false

var _message: Label
var _actions: HBoxContainer
var _confirm: HBoxContainer
var _pending := ""
var _web_callback: JavaScriptObject = null  # 참조를 놓으면 콜백이 사라진다

## z-index는 화면 돌리기 안내(#dmh-rot, 9999)보다 아래. 입력 이벤트는 게임 캔버스로 넘기지 않는다.
const WEB_OVERLAY := """(function (o) {
	var old = document.getElementById('dmh-save');
	if (old) old.remove();
	var make = function (tag, css, text) {
		var el = document.createElement(tag);
		el.style.cssText = css;
		if (text) el.textContent = text;
		return el;
	};
	var root = make('div', 'position:fixed;left:0;top:0;width:100%;height:100%;z-index:9000;display:flex;flex-direction:column;box-sizing:border-box;gap:8px;padding:10px max(14px,env(safe-area-inset-right)) 10px max(14px,env(safe-area-inset-left));background:#101a18;color:#f8fafc;font-family:sans-serif;touch-action:manipulation');
	root.id = 'dmh-save';
	var bar = make('div', 'display:flex;align-items:center;gap:8px');
	bar.appendChild(make('div', 'flex:1;font-size:17px;font-weight:700;color:#facc15', o.title));
	var area = make('textarea', 'flex:1;min-height:0;width:100%;box-sizing:border-box;padding:8px;font:16px monospace;color:#f8fafc;background:#10161c;border:2px solid #38bdf8;border-radius:8px;resize:none;word-break:break-all;-webkit-user-select:text;user-select:text;-webkit-touch-callout:default');
	area.value = o.code;
	area.readOnly = o.code !== '';
	area.placeholder = o.placeholder;
	['autocomplete', 'autocorrect', 'autocapitalize'].forEach(function (a) { area.setAttribute(a, 'off'); });
	area.spellcheck = false;
	var note = make('div', 'font-size:13px;min-height:17px;color:#cbd5e1', o.hint);
	var close = function (result) {
		root.remove();
		var canvas = document.querySelector('canvas');
		if (canvas) canvas.focus();
		window.dmhSaveDone(result);
	};
	var button = function (text, primary, action) {
		var b = make('button', 'font-size:16px;font-weight:700;padding:8px 18px;border-radius:8px;border:2px solid #38bdf8;cursor:pointer;color:' + (primary ? '#06121a;background:#38bdf8' : '#f8fafc;background:#1b2530'), text);
		b.type = 'button';
		b.addEventListener('click', action);
		bar.appendChild(b);
	};
	var copy = function () {
		var done = function () { note.textContent = o.copied; };
		var fallback = function () {
			area.focus();
			area.setSelectionRange(0, area.value.length);
			var ok = false;
			try { ok = document.execCommand('copy'); } catch (e) {}
			note.textContent = ok ? o.copied : o.failed;
		};
		if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(area.value).then(done, fallback);
		else fallback();
	};
	if (o.code !== '') {
		button('복사', true, copy);
		button('닫기', false, function () { close(null); });
	} else {
		button('다음', true, function () { close(area.value); });
		button('취소', false, function () { close(null); });
	}
	['keydown', 'keyup', 'keypress', 'paste', 'copy', 'cut', 'touchstart', 'touchmove', 'touchend', 'touchcancel',
		'pointerdown', 'pointermove', 'pointerup', 'mousedown', 'mousemove', 'mouseup', 'click', 'wheel', 'contextmenu'
	].forEach(function (type) {
		root.addEventListener(type, function (e) { e.stopPropagation(); });
	});
	root.appendChild(bar);
	root.appendChild(note);
	root.appendChild(area);
	document.body.appendChild(root);
})"""


func _ready() -> void:
	name = "SaveCodePanel"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	if OS.has_feature("web"):
		_web_callback = JavaScriptBridge.create_callback(_on_web_done)
		JavaScriptBridge.get_interface("window").dmhSaveDone = _web_callback
	if import_only:
		_on_import_pressed.call_deferred()


func _exit_tree() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("var el = document.getElementById('dmh-save'); if (el) el.remove();", true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = UiKit.COLOR_BG if import_only else UiKit.COLOR_BACKDROP
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var outer := MarginContainer.new()
	outer.add_theme_constant_override("margin_left", 14)
	outer.add_theme_constant_override("margin_right", 14)
	outer.add_theme_constant_override("margin_top", 10)
	outer.add_theme_constant_override("margin_bottom", 10)
	add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var window := PanelContainer.new()
	window.name = "Window"
	window.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 16, UiKit.COLOR_PANEL_BG, 14, 10))
	outer.add_child(window)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	window.add_child(column)

	var title_row := HBoxContainer.new()
	column.add_child(title_row)
	var title := UiKit.make_label("저장 옮기기", 16, UiKit.COLOR_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var close_btn := UiKit.make_button("닫기")
	close_btn.name = "CloseButton"
	close_btn.pressed.connect(func() -> void: closed.emit())
	title_row.add_child(close_btn)

	var intro := UiKit.make_label("저장 코드를 복사해 다른 브라우저나 홈 화면 앱에 붙여 넣으면 이어서 할 수 있어요.", 11, UiKit.COLOR_TEXT_MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(intro)

	_actions = _make_row(column)
	var copy_btn := _make_action(_actions, "CopyButton", "코드 복사", _on_copy_pressed)
	copy_btn.visible = not import_only
	_make_action(_actions, "ImportButton", "코드로 불러오기", _on_import_pressed)

	_message = UiKit.make_label("", 12, UiKit.COLOR_TEXT)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_message)

	_confirm = _make_row(column)
	_make_action(_confirm, "ConfirmButton", "불러오기", _on_confirm_pressed)
	_make_action(_confirm, "CancelButton", "취소", _on_cancel_pressed)
	_confirm.visible = false


func _make_row(column: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	column.add_child(row)
	return row


func _make_action(row: HBoxContainer, node_name: String, text: String, action: Callable) -> Button:
	var btn := UiKit.make_button(text, node_name != "CancelButton")
	btn.name = node_name
	btn.add_theme_font_size_override("font_size", 13)
	btn.custom_minimum_size = Vector2(150, 36)
	btn.pressed.connect(action)
	row.add_child(btn)
	return btn


func _say(text: String, color: Color = UiKit.COLOR_TEXT) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", color)


func _on_copy_pressed() -> void:
	var code := SaveCode.export_code()
	_on_cancel_pressed()
	if OS.has_feature("web"):
		_open_web({"title": "저장 코드", "code": code, "hint": "복사해서 메모장이나 메신저에 보관해 주세요."})
		return
	DisplayServer.clipboard_set(code)
	_say("코드를 복사했어요. 메모장이나 메신저에 붙여 넣어 보관해 주세요.", UiKit.COLOR_GREEN)


func _on_import_pressed() -> void:
	_on_cancel_pressed()
	if OS.has_feature("web"):
		_open_web({"title": "코드로 불러오기", "code": "", "hint": "아래 칸에 저장 코드를 붙여 넣고 다음을 눌러 주세요."})
		return
	var has_clipboard := DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	load_text(DisplayServer.clipboard_get() if has_clipboard else "")


func load_text(text: String) -> void:
	## 코드를 확인하고, 덮어쓰기 전에 무엇을 불러오는지 묻는다.
	var read := SaveCode.read_code(text)
	if read.has("error"):
		_on_cancel_pressed()
		_say(read["error"], UiKit.COLOR_RED)
		return
	_pending = text
	var warning := "" if GameState.party.is_empty() else "\n지금 진행은 사라져요."
	_say("불러올 저장: %s%s" % [SaveCode.summary(read["data"]), warning], UiKit.COLOR_GOLD_SOFT)
	_actions.visible = false
	_confirm.visible = true


func _on_cancel_pressed() -> void:
	_pending = ""
	_say("")
	_actions.visible = true
	_confirm.visible = false


func _on_confirm_pressed() -> void:
	var error := SaveCode.import_code(_pending)
	if error != "":
		_on_cancel_pressed()
		_say(error, UiKit.COLOR_RED)
		return
	imported.emit()


func _open_web(options: Dictionary) -> void:
	options.merge({"placeholder": "DMH1.로 시작하는 코드", "copied": "복사했어요!",
		"failed": "복사하지 못했어요. 코드를 길게 눌러 직접 복사해 주세요."})
	JavaScriptBridge.eval(WEB_OVERLAY + "(" + JSON.stringify(options) + ");", true)


func _on_web_done(args: Array) -> void:
	if args.size() > 0 and typeof(args[0]) == TYPE_STRING:
		load_text(args[0])
	elif import_only:
		closed.emit()
