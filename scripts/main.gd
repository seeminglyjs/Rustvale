extends Control
## 작업표시줄 위에 붙는 투명한 띠 창.
## - 창을 주 모니터 작업 영역 맨 아래에 화면 폭만큼 깐다.
## - 맨 위 가운데에 정보 바(자원 + 메뉴 단추)가 있고, 그 아래로 아이소메트릭 마을이 놓인다.
## - 메뉴 단추를 누르면 아래로 메뉴가 펼쳐지고 다시 누르면 접힌다. 건축은 바 아래에 가로줄로 펼쳐진다.
## - 마을과 바가 그려진 곳만 클릭을 받고, 나머지 투명한 곳은 클릭이 뒤 창으로 통과한다.
## - 띠를 접으면 오른쪽 아래에 불씨 손잡이만 남는다 (H 키, 트레이 아이콘, 접기 버튼).
## - 건축 메뉴에서 건물을 누른 채 끌어다 땅에 놓으면 지어진다 (VillageView 의 배치 모드).

## 창 전체 높이(논리 픽셀)
const LOGICAL_H := 340
## 정보 바와 창 위쪽 끝 사이의 틈
const BAR_TOP := 3.0
const HANDLE_SIZE := 40.0
const HANDLE_MARGIN := 10.0

const COL_ACCENT := Color(0.88, 0.4, 0.17)
const COL_PANEL := Color(0.13, 0.11, 0.1, 0.98)
const COL_TEXT_DIM := Color(0.72, 0.66, 0.6)
const COL_BAD := Color(0.95, 0.42, 0.35)
const COL_GOOD := Color(0.6, 0.85, 0.45)

var _village: VillageView
var _bar: PanelContainer
var _hud_text: RichTextLabel
var _menu_button: Button
var _panel_scroll: ScrollContainer
var _toast: Label
var _toast_tween: Tween
var _handle: Control
var _tray: StatusIndicator

var _blocker: Control
var _panel: PanelContainer
var _panel_kind := ""
var _panel_building := -1
var _build_category := "living"
var _party_size := 2
var _decision_result := ""   # 결정 패널에서 방금 고른 일의 결과 (패널이 알림을 가리므로 패널 안에 보여 준다)
var _panel_refs := {}

var _collapsed := false
var _anim: Tween
var _last_passthrough := PackedVector2Array()
var _time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_window()
	_build_ui()
	get_viewport().size_changed.connect(_layout)
	GameState.changed.connect(_on_state_changed)
	GameState.notice.connect(_show_toast)
	_layout()
	_refresh_hud()
	if not GameState.offline_summary.is_empty():
		_open_summary_panel.call_deferred()


func _process(delta: float) -> void:
	_time += delta
	if _collapsed:
		_handle.queue_redraw()


# --- 창 배치 ---------------------------------------------------------------

func _place_window() -> void:
	var win := get_window()
	var screen := _target_screen()
	win.current_screen = screen
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var s := _ui_scale(screen)
	var px_h := int(round(LOGICAL_H * s))
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	win.content_scale_size = Vector2i(int(round(usable.size.x / s)), LOGICAL_H)
	win.size = Vector2i(usable.size.x, px_h)
	win.position = Vector2i(usable.position.x, usable.end.y - px_h)


## 띠를 띄울 모니터. 기본은 주 모니터이고, 실행할 때 `-- --screen=sub`(주 모니터가 아닌 첫 모니터)나
## `-- --screen=1`(번호)을 주면 그 모니터에 띄운다. 그런 모니터가 없으면 주 모니터.
func _target_screen() -> int:
	var primary := DisplayServer.get_primary_screen()
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--screen="):
			continue
		var value := arg.trim_prefix("--screen=")
		if value == "sub":
			for i in DisplayServer.get_screen_count():
				if i != primary:
					return i
		elif value.is_valid_int() and int(value) >= 0 and int(value) < DisplayServer.get_screen_count():
			return int(value)
	return primary


## 화면 DPI에 맞춘 배율 (100% = 1.0, 150% = 1.5 …), 0.25 단위
func _ui_scale(screen: int) -> float:
	var dpi := DisplayServer.screen_get_dpi(screen)
	return clampf(snappedf(dpi / 96.0, 0.25), 1.0, 3.0)


func _village_height() -> float:
	return size.y


# --- UI 만들기 --------------------------------------------------------------

func _build_ui() -> void:
	_village = VillageView.new()
	_village.building_clicked.connect(_open_building_panel)
	_village.decision_clicked.connect(_open_decisions_panel)
	_village.placement_changed.connect(_on_placement_changed)
	_village.view_changed.connect(_update_passthrough)
	add_child(_village)

	_toast = Label.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 14)
	_toast.add_theme_color_override("font_color", Color(1.0, 0.85, 0.55))
	_toast.add_theme_color_override("font_outline_color", Color(0.1, 0.07, 0.05))
	_toast.add_theme_constant_override("outline_size", 5)
	_toast.modulate.a = 0.0
	add_child(_toast)

	_handle = Control.new()
	_handle.size = Vector2(HANDLE_SIZE, HANDLE_SIZE)
	_handle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_handle.tooltip_text = "Rustvale 펼치기 (H)"
	_handle.draw.connect(_draw_handle)
	_handle.gui_input.connect(_on_handle_input)
	_handle.visible = false
	add_child(_handle)

	_blocker = Control.new()
	_blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_blocker.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_close_panel())
	_blocker.visible = false
	add_child(_blocker)

	# 바는 가림막 위에 둔다: 패널이 열려 있어도 메뉴 단추를 다시 눌러 접을 수 있다.
	_bar = PanelContainer.new()
	_bar.add_theme_stylebox_override("panel", _panel_style(Color(0.1, 0.09, 0.08, 0.92), 6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_bar.add_child(row)
	_hud_text = RichTextLabel.new()
	_hud_text.bbcode_enabled = true
	_hud_text.fit_content = true
	_hud_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hud_text.scroll_active = false
	_hud_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hud_text.add_theme_font_size_override("normal_font_size", 12)
	row.add_child(_hud_text)
	_menu_button = _small_button("", _toggle_nav_menu)
	_menu_button.custom_minimum_size = Vector2(32, 28)
	_menu_button.tooltip_text = "메뉴"
	_menu_button.draw.connect(_draw_menu_icon)
	row.add_child(_menu_button)
	add_child(_bar)

	_tray = StatusIndicator.new()
	_tray.icon = load("res://icon.svg")
	_tray.tooltip = "Rustvale"
	_tray.pressed.connect(_on_tray_pressed)
	add_child(_tray)


## 메뉴 단추 그림: 줄 세 개. 결정할 일이나 확인할 원정 결과가 있으면 점, 다녀오는 중이면 테두리만 있는 점이 붙는다.
func _draw_menu_icon() -> void:
	var c := _menu_button.size * 0.5
	for dy: float in [-5.0, 0.0, 5.0]:
		_menu_button.draw_line(c + Vector2(-7, dy), c + Vector2(7, dy), Color(0.95, 0.9, 0.82), 2.0)
	var dot := Vector2(_menu_button.size.x - 5, 5)
	if GameState.waiting_count() > 0:
		_menu_button.draw_circle(dot, 3.5, COL_ACCENT)
	elif not GameState.expeditions.is_empty():
		_menu_button.draw_circle(dot, 3.0, COL_ACCENT, false, 1.5)


func _small_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.custom_minimum_size = Vector2(52, 28)
	b.add_theme_stylebox_override("normal", _panel_style(Color(0.2, 0.15, 0.12, 0.95), 6))
	b.add_theme_stylebox_override("hover", _panel_style(Color(0.25, 0.16, 0.1, 0.95), 6))
	b.add_theme_stylebox_override("pressed", _panel_style(Color(0.35, 0.2, 0.1, 0.95), 6))
	b.pressed.connect(cb)
	return b


func _panel_style(bg: Color, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(pad)
	sb.border_color = Color(0.45, 0.25, 0.14, 0.9)
	sb.set_border_width_all(1)
	return sb


func _layout() -> void:
	var w := size.x
	if not _collapsed:
		_village.position = Vector2.ZERO
	_village.size = Vector2(w, _village_height())

	_place_bar()

	_toast.size = Vector2(w, 24)
	_toast.position = Vector2(0, _bar.position.y + _bar.size.y + 6)

	_handle.position = Vector2(w - HANDLE_SIZE - HANDLE_MARGIN, size.y - HANDLE_SIZE - 2)
	_update_passthrough()


# --- 클릭 통과 영역 -----------------------------------------------------------

## 띠의 실제로 보이는 부분(땅 + 건물 그림 + 네비게이션 바)만 클릭을 받도록
## 창의 마우스 통과 다각형을 갱신한다. 패널이 열려 있거나 건물을 놓는 중이면 창 전체가 클릭을 받는다.
var _skyline_key := 0
var _skyline_cache := PackedVector2Array()


func _update_passthrough() -> void:
	if _bar == null or _handle == null:
		return  # 아직 UI를 만드는 중
	var win := get_window()
	var poly := PackedVector2Array()
	if _panel != null or _village.is_placing():
		pass  # 빈 다각형 = 창 전체가 클릭을 받음 (패널 밖 클릭으로 닫기, 끌어다 놓기)
	elif _collapsed:
		var r := Rect2(_handle.position, _handle.size)
		poly = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	else:
		var blocks: Array[Rect2] = [Rect2(_bar.position, _bar.size)]
		for r in _village.content_rects():
			blocks.append(Rect2(r.position + _village.position, r.size))
		# 윤곽은 사각형들이 그대로면 다시 만들지 않는다 (1초마다 불리는데 대개 달라진 것이 없다)
		var key := hash([blocks, size])
		if key != _skyline_key:
			_skyline_key = key
			_skyline_cache = _skyline(blocks, size.y - 1.0, size.x, size.y)
		poly = _skyline_cache.duplicate()

	var k := Vector2(win.size) / Vector2(win.content_scale_size)
	for j in poly.size():
		poly[j] = (poly[j] * k).round()
	if poly != _last_passthrough or win.mouse_passthrough_polygon != poly:
		_last_passthrough = poly
		win.mouse_passthrough_polygon = poly


## 바닥선(base_y) 위로 솟은 사각형들의 윤곽을 하나의 다각형으로 만든다.
func _skyline(blocks: Array[Rect2], base_y: float, w: float, bottom: float) -> PackedVector2Array:
	var xs: Array[float] = [0.0, w]
	for b in blocks:
		xs.append(clampf(b.position.x, 0.0, w))
		xs.append(clampf(b.end.x, 0.0, w))
	xs.sort()
	# 왼쪽에서 오른쪽으로 훑으며, 지금 구간에 걸쳐 있는 사각형만 들고 다닌다 (구간마다 모든 사각형을 보지 않는다)
	var order := blocks.duplicate()
	order.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
	var next := 0
	var live: Array[Rect2] = []
	var pts := PackedVector2Array([Vector2(0, bottom)])
	for j in xs.size() - 1:
		var x0 := xs[j]
		var x1 := xs[j + 1]
		if x1 - x0 < 0.5:
			continue
		var mid := (x0 + x1) * 0.5
		var top := base_y
		while next < order.size() and order[next].position.x <= mid:
			live.append(order[next])
			next += 1
		var keep: Array[Rect2] = []
		for b in live:
			if mid <= b.end.x:
				keep.append(b)
				top = minf(top, b.position.y)
		live = keep
		pts.append(Vector2(x0, top))
		pts.append(Vector2(x1, top))
	pts.append(Vector2(w, bottom))
	return pts


# --- 접기 / 펼치기 ------------------------------------------------------------

func set_collapsed(on: bool) -> void:
	if on == _collapsed:
		return
	_collapsed = on
	_village.cancel_placement()
	_close_panel()
	if _anim:
		_anim.kill()
	var band_nodes: Array[CanvasItem] = [_village, _bar]
	_anim = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC)
	if on:
		_toast.modulate.a = 0.0
		for n in band_nodes:
			_anim.tween_property(n, "modulate:a", 0.0, 0.25)
		_anim.tween_property(_village, "position:y", size.y, 0.3)
		_anim.chain().tween_callback(func() -> void:
			for n in band_nodes:
				n.visible = false
			_handle.visible = true)
	else:
		_handle.visible = false
		for n in band_nodes:
			n.visible = true
		_anim.tween_property(_village, "position:y", 0.0, 0.3).from(size.y)
		for n in band_nodes:
			_anim.tween_property(n, "modulate:a", 1.0, 0.25).from(0.0)
	_update_passthrough()


func _on_handle_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		set_collapsed(false)


func _on_tray_pressed(button: int, _pos: Vector2i) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		set_collapsed(false)
		_open_menu_panel()
	else:
		set_collapsed(not _collapsed)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_H:
				set_collapsed(not _collapsed)
			KEY_HOME, KEY_0:
				_village.reset_view()
			KEY_EQUAL, KEY_KP_ADD:
				_village.zoom_by(1, _village.size * 0.5)
			KEY_MINUS, KEY_KP_SUBTRACT:
				_village.zoom_by(-1, _village.size * 0.5)
			KEY_B:
				if not _collapsed:
					_open_build_menu()
			KEY_ESCAPE:
				_close_panel()


## 손잡이 불씨: 평소엔 잔잔하게, 결정할 일이 있으면 불꽃이 커지고, 식량·물·연료가 바닥나면 붉게 깜빡인다.
func _draw_handle() -> void:
	var c := Vector2(HANDLE_SIZE * 0.5, HANDLE_SIZE * 0.5 + 4)
	var alarm := not GameState.fire_lit or GameState.starving
	var waiting := GameState.waiting_count() > 0
	var pulse := 0.5 + 0.5 * sin(_time * (6.0 if alarm else (3.5 if waiting else 2.0)))
	var flame := COL_BAD if alarm else COL_ACCENT
	_handle.draw_circle(c, 18.0, Color(0.1, 0.08, 0.07, 0.85))
	_handle.draw_circle(c, 18.0 + pulse * 2.0, Color(flame, (0.45 if waiting else 0.25) + 0.2 * pulse), false, 2.0)
	var h := (20.0 if waiting else 16.0) + pulse * 3.0
	_handle.draw_colored_polygon(PackedVector2Array([c + Vector2(-7, 6), c + Vector2(-4, 6 - h * 0.6),
			c + Vector2(0, 6 - h), c + Vector2(4, 6 - h * 0.55), c + Vector2(7, 6)]), flame)
	_handle.draw_colored_polygon(PackedVector2Array([c + Vector2(-3.5, 6), c + Vector2(0, 6 - h * 0.5),
			c + Vector2(3.5, 6)]), Color(0.95, 0.75, 0.3))


# --- HUD / 알림 ------------------------------------------------------------

func _on_state_changed() -> void:
	_refresh_hud()
	_menu_button.queue_redraw()
	_refresh_panel()
	_update_passthrough()


func _refresh_hud() -> void:
	var gs := GameState
	var head := "[color=#%s]%d일차 %02d시[/color]%s · 생존자 %d/%d" % [
		COL_ACCENT.to_html(false), gs.get_day(), int(gs.hour()), " 밤" if gs.is_night() else "", gs.survivors.size(), gs.capacity()]
	head += " · [color=#7fb4d8]비[/color]" if gs.is_raining() else " · 맑음"
	if not gs.fire_lit:
		head += " [color=#%s]불 꺼짐[/color]" % COL_BAD.to_html(false)
	var parts: PackedStringArray = [head]
	for k: String in Defs.RESOURCES:
		var per_min := float(gs.rates.get(k, 0.0)) * 60.0
		var rate_col := COL_BAD if per_min < -0.05 else COL_TEXT_DIM
		var full: bool = gs.storage_full(k)
		var amount_col := COL_BAD if float(gs.res[k]) <= 0.0 else (COL_ACCENT if full else Color.WHITE)
		var amount := Defs.format_amount(gs.res[k])
		if gs.caps.has(k):
			amount += "[color=#%s]/%s[/color]" % [COL_TEXT_DIM.to_html(false), Defs.format_amount(gs.caps[k])]
		parts.append("[color=#%s]%s[/color] [color=#%s]%s[/color] [color=#%s]%s[/color]" % [
			Color(Defs.RESOURCE_COLORS[k]).to_html(false), Defs.RESOURCE_NAMES[k],
			amount_col.to_html(false), amount,
			rate_col.to_html(false), "가득" if full and per_min >= 0.0 else _fmt_rate(per_min)])
	var mineral_count := 0
	for id: String in gs.minerals:
		mineral_count += int(gs.minerals[id])
	if mineral_count > 0:  # 종류별 개수는 메뉴를 펼치면 보인다
		parts.append("[color=#b89af0]광물[/color] %d" % mineral_count)
	_hud_text.text = "    ".join(parts)
	_place_bar.call_deferred()


## RichTextLabel 크기는 글이 바뀐 뒤에야 정해지므로 바 위치를 따로 다시 잡는다. 바는 위쪽 가운데에 둔다.
func _place_bar() -> void:
	_bar.reset_size()
	var pos := Vector2(roundf((size.x - _bar.size.x) * 0.5), BAR_TOP)
	if not pos.is_equal_approx(_bar.position):
		_bar.position = pos
		_update_passthrough()


func _on_placement_changed() -> void:
	if _village.is_placing():
		_close_panel()
		_show_toast("놓을 자리에서 손을 떼세요 · 오른쪽 클릭이나 Esc 로 취소")
	_update_passthrough()


func _fmt_rate(v: float) -> String:
	if absf(v) < 10.0:
		return "%+.1f" % v
	return "%+d" % int(round(v))


func _show_toast(text: String) -> void:
	if _collapsed:
		return
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(3.0)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.8)


# --- 패널 -------------------------------------------------------------------

func _close_panel() -> void:
	if _panel:
		_panel.queue_free()
		_panel = null
	_panel_kind = ""
	_panel_refs.clear()
	_blocker.visible = false
	_update_passthrough()


## 패널 틀을 만들고 anchor_x 위쪽(띠 바로 위)에 띄운다. 내용은 반환된 VBox에 채운다.
func _new_panel(kind: String, title: String, anchor_x: float) -> VBoxContainer:
	_close_panel()
	_panel_kind = kind
	_blocker.visible = true
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _panel_style(COL_PANEL, 12))
	_panel.custom_minimum_size.x = 240
	_panel_scroll = ScrollContainer.new()
	_panel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(_panel_scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_scroll.add_child(box)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 16)
	t.add_theme_color_override("font_color", COL_ACCENT)
	box.add_child(t)
	_panel_refs["title"] = t
	add_child(_panel)
	_place_panel.call_deferred(anchor_x)
	_update_passthrough()
	return box


## 패널은 바 바로 아래에 붙는다. 창보다 길면 안쪽이 스크롤된다.
func _place_panel(anchor_x: float, again := true) -> void:
	if _panel == null:
		return
	var panel := _panel
	var top := _bar.position.y + _bar.size.y + 4.0
	var need := (_panel_scroll.get_child(0) as Control).get_combined_minimum_size()
	_panel_scroll.custom_minimum_size = Vector2(need.x, minf(need.y, size.y - top - 34.0))
	_panel.reset_size()
	var w := _panel.size.x
	_panel.position = Vector2(clampf(anchor_x - w * 0.5, 8.0, size.x - w - 8.0), top)
	if again:  # 줄바꿈되는 글의 높이는 한 프레임 뒤에야 정해진다
		await get_tree().process_frame
		if _panel == panel:
			_place_panel(anchor_x, false)


## 한글 낱말 중간에서 줄이 바뀌지 않게 글자 사이에 낱말 이음표(U+2060, 폭 없음)를 끼운다. 줄은 띄어쓰기에서만 바뀐다.
static func _kr(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text[i]
		out += c
		if i + 1 < text.length() and c != " " and c != "\n" and text[i + 1] != " " and text[i + 1] != "\n":
			var a := c.unicode_at(0)
			var b := text.unicode_at(i + 1)
			if (a >= 0xAC00 and a <= 0xD7A3) or (b >= 0xAC00 and b <= 0xD7A3):
				out += char(0x2060)
	return out


func _label(text: String, color := Color.WHITE, font_size := 13) -> Label:
	var l := Label.new()
	l.text = _kr(text)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", font_size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 240
	return l


func _panel_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(cb)
	return b


## 메뉴에서 여는 패널은 모두 메뉴 단추 아래에 놓는다.
func _nav_x(_key: String) -> float:
	return _menu_button.global_position.x + _menu_button.size.x * 0.5


# --- 펼침 메뉴 ----------------------------------------------------------------

func _toggle_nav_menu() -> void:
	if _panel_kind == "nav":
		_close_panel()
	else:
		_open_nav_menu()


func _open_nav_menu() -> void:
	_village.cancel_placement()
	var box := _new_panel("nav", "", _nav_x("menu"))
	(_panel_refs["title"] as Label).visible = false
	_panel.custom_minimum_size.x = 0
	if GameState.waiting_count() > 0:
		var d := _panel_button("결정할 일 ● %d" % GameState.waiting_count(), _open_decisions_panel)
		d.alignment = HORIZONTAL_ALIGNMENT_LEFT
		d.custom_minimum_size = Vector2(150, 30)
		d.add_theme_color_override("font_color", COL_ACCENT)
		box.add_child(d)
	var expedition := "원정"
	if not GameState.expeditions.is_empty():
		expedition = "원정 (%d팀 나가 있음)" % GameState.expeditions.size()
	for item: Array in [
		["건축 (B)", _open_build_menu],
		[expedition, _open_expedition_panel],
		["생존자", _open_survivors_panel],
		["개량 (광물)", _open_upgrades_panel],
		["설정", _open_menu_panel],
		["띠 접기 (H)", set_collapsed.bind(true)],
	]:
		var b := _panel_button(item[0], item[1])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(150, 30)
		box.add_child(b)
	if not GameState.minerals.is_empty():
		box.add_child(HSeparator.new())
		for id: String in Defs.MINERAL_ORDER:
			var n := int(GameState.minerals.get(id, 0))
			if n > 0:
				var l := _label("%s  %d" % [Defs.MINERALS[id]["name"], n], Defs.MINERALS[id]["color"], 12)
				l.custom_minimum_size.x = 0
				box.add_child(l)


# --- 건축 메뉴 ----------------------------------------------------------------

## 바 아래에 가로줄로 펼쳐진다: 종류 탭, 그 옆으로 건물 카드. 카드를 누른 채 땅으로 끌어다 놓으면 지어지고
## (눌렀다 떼고 땅을 눌러도 된다), 고르는 순간 줄은 닫힌다.
func _open_build_menu() -> void:
	_village.cancel_placement()
	var box := _new_panel("build", "", size.x * 0.5)
	(_panel_refs["title"] as Label).visible = false
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var tabs := VBoxContainer.new()
	tabs.add_theme_constant_override("separation", 3)
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(tabs)
	for cat: Dictionary in Defs.BUILD_CATEGORIES:
		var tab := _panel_button(cat["name"], _set_build_category.bind(cat["id"]))
		tab.toggle_mode = true
		tab.button_pressed = cat["id"] == _build_category
		tab.custom_minimum_size = Vector2(60, 26)
		tabs.add_child(tab)
	row.add_child(VSeparator.new())
	var refs := {}
	for cat: Dictionary in Defs.BUILD_CATEGORIES:
		if cat["id"] != _build_category:
			continue
		for type: String in cat["types"]:
			var card := _build_card(type)
			row.add_child(card)
			refs[type] = card
	_panel_refs["cards"] = refs
	_refresh_panel()


func _set_build_category(id: String) -> void:
	_build_category = id
	_open_build_menu.call_deferred()


func _build_card(type: String) -> Button:
	var card := Button.new()
	card.focus_mode = Control.FOCUS_NONE
	card.custom_minimum_size = Vector2(96, 92)
	card.tooltip_text = "%s\n누른 채 땅으로 끌어다 놓으세요." % Defs.BUILDINGS[type]["desc"]
	card.mouse_default_cursor_shape = Control.CURSOR_DRAG
	card.button_down.connect(_start_placing.bind(type))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_END
	card.add_child(v)
	var icon := TextureRect.new()
	# 그림의 빈 둘레를 잘라 내고 보여 준다 (벽처럼 틀에 비해 작은 그림이 메뉴에서 콩알만 해지지 않게)
	var full: Texture2D
	if Defs.BUILDINGS[type].get("flat", false):
		full = load("res://assets/sprites/tile_path.png")   # 땅에 까는 것은 건물 그림이 없다: 바닥 타일을 보여 준다 (없는 그림을 찾다 오류를 남기지 않게 먼저 가른다)
	else:
		full = _village.building_texture(type, 1)
	var used := full.get_image().get_used_rect() if full != null else Rect2i()
	if used.has_area():
		var cut := AtlasTexture.new()
		cut.atlas = full
		cut.region = Rect2(used)
		icon.texture = cut
	else:
		icon.texture = full
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(0, 46)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(icon)
	for text: Array in [[Defs.building_name(type), Color.WHITE], [Defs.format_cost(Defs.cost(type, 0)), COL_TEXT_DIM]]:
		var l := Label.new()
		l.text = text[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", text[1])
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
	return card


func _start_placing(type: String) -> void:
	_village.begin_placement(type)


# --- 건물 패널 ----------------------------------------------------------------

func _open_building_panel(id: int) -> void:
	if not GameState.buildings.has(id):
		return
	var type: String = GameState.buildings[id]["type"]
	var def: Dictionary = Defs.BUILDINGS[type]
	var box := _new_panel("building", Defs.building_name(type), _village.building_anchor_x(id))
	_panel_building = id
	box.add_child(_label(def["desc"], COL_TEXT_DIM, 12))
	var info := _label("")
	box.add_child(info)
	_panel_refs["info"] = info
	if Defs.max_level(type) != 1 and not (type == "bridge" and GameState.bridge_fixed()):
		var up := _panel_button("", func() -> void:
			if GameState.buildings[_panel_building]["type"] in ["wall", "gate"]:
				GameState.upgrade_fence(_panel_building)   # 이어진 벽과 문을 한꺼번에
				return
			GameState.upgrade(_panel_building)
			if GameState.buildings[_panel_building]["type"] == "bridge":
				_open_building_panel(_panel_building))
		box.add_child(up)
		_panel_refs["upgrade"] = up
	var repairs := {}
	for option: Dictionary in def.get("repair", []):
		var rb := _panel_button("고쳐서 %s(으)로 쓰기  —  %s" % [Defs.building_name(option["into"]),
				Defs.format_cost(option["cost"])], _repair_and_show.bind(option))
		box.add_child(rb)
		repairs[rb] = option
	_panel_refs["repairs"] = repairs
	if def.get("buildable", false) or id == 0:
		box.add_child(_panel_button("옮기기", func() -> void:
			_village.begin_placement(GameState.buildings[_panel_building]["type"], _panel_building)))
	if id != 0 and not def.get("permanent", false):
		var down := _panel_button("", func() -> void:
			var target := _panel_building
			_close_panel()
			GameState.demolish(target))
		box.add_child(down)
		_panel_refs["demolish"] = down
	_refresh_panel()


func _repair_and_show(option: Dictionary) -> void:
	var id := _panel_building
	if GameState.repair(id, option):
		_open_building_panel(id)


func _refresh_panel() -> void:
	match _panel_kind:
		"building":
			_refresh_building_panel()
		"expedition":
			_refresh_expedition_panel()
		"survivors":
			_refresh_survivors_panel()
		"upgrades":
			_refresh_upgrades_panel()
		"decisions":
			_refresh_decisions_panel()
		"build":
			var cards: Dictionary = _panel_refs["cards"]
			for type: String in cards:
				(cards[type] as Button).disabled = not GameState.can_afford(Defs.cost(type, 0))


func _refresh_building_panel() -> void:
	var gs := GameState
	if not gs.buildings.has(_panel_building):
		_close_panel()
		return
	var p: Dictionary = gs.buildings[_panel_building]
	var type: String = p["type"]
	var level: int = p["level"]
	var def: Dictionary = Defs.BUILDINGS[type]
	var leveled := Defs.max_level(type) != 1
	(_panel_refs["title"] as Label).text = "%s  Lv.%d" % [def["name"], level] if leveled else String(def["name"])
	if type == "bridge":
		(_panel_refs["title"] as Label).text = "고친 다리" if level >= 2 else "무너진 다리"
	if gs.is_deep_cave(_panel_building):
		(_panel_refs["title"] as Label).text = "깊은 동굴"

	var lines: PackedStringArray = []
	if type == "campfire":
		lines.append("마을 등급 %d — %s" % [level, Defs.PLAZA_STAGES[Defs.plaza_stage(level)]])
		if level < Defs.PLAZA_MAX_STAGE:
			lines.append("다음 단계: %s" % Defs.PLAZA_STAGES[level + 1])
		lines.append("연료 소모 %.1f/분" % (gs.fire_fuel() * 60.0))
		lines.append("주변 수색: 고철 %.1f/분" % (Defs.CAMPFIRE_SCRAP_PER_LEVEL * level * gs.efficiency * 60.0))
		lines.append(("통나무를 그대로 태우는 중 (목재가 두 배로 듦)" if gs.burning_wood else "불이 타는 중") if gs.fire_lit else "불이 꺼짐 — 생산 효율 절반")
	if type == "bridge":
		if level >= 2:
			lines.append("건널 수 있습니다. 원정 시간 -%d%%" % int(Defs.BRIDGE_EXPEDITION * 100.0))
		elif gs.campfire_level() < Defs.BRIDGE_LEVEL:
			lines.append("마을 등급 %d부터 고칠 수 있습니다." % Defs.BRIDGE_LEVEL)
	if type == "nursery":
		if gs.nursery_trees >= Defs.NURSERY_STOCK:
			lines.append("나무가 %d그루 자라 있어 쉬는 중" % gs.nursery_trees)
		elif gs.nursery_power() > 0.0:
			lines.append("다음 나무까지 %s (자란 나무 %d/%d)" % [Defs.format_minutes((Defs.NURSERY_SECONDS - gs.nursery_progress) / gs.nursery_power()), gs.nursery_trees, Defs.NURSERY_STOCK])
		else:
			lines.append("일꾼이 없어 멈춤 (자란 나무 %d/%d)" % [gs.nursery_trees, Defs.NURSERY_STOCK])
	if type == "kitchen":
		if gs.cooking():
			lines.append("밥 짓는 중 — 회복 %d%% 빠르게, 일 능률 +%d%%" % [int((Defs.MEAL_RECOVER - 1.0) * 100.0), int(Defs.MEAL_WORK * 100.0)])
		else:
			lines.append("쉬는 중 (식량 %.1f일치, 물 %.1f일치 — 둘 다 %d일치를 넘어야 짓는다)" % [gs.stock_days("food"), gs.stock_days("water"), int(Defs.MEAL_DAYS)])
	if type == "herb_garden":
		var have := gs.gear_count("medicine")
		if have >= Defs.HERB_STOCK:
			lines.append("약이 %d개 모여서 쉬는 중" % have)
		elif gs.herb_power() > 0.0:
			lines.append("다음 약까지 %s (가진 약 %d/%d)" % [Defs.format_minutes((Defs.HERB_SECONDS - gs.herb_progress) / gs.herb_power()), have, Defs.HERB_STOCK])
		else:
			lines.append("일꾼이 없어 멈춤 (가진 약 %d/%d)" % [have, Defs.HERB_STOCK])
	if gs.is_deep_cave(_panel_building):
		lines.append("강 건너의 광맥. 한 번에 고철 %d, 광물을 찾을 확률 +%d%%p" % [Defs.DEEP_CAVE_SCRAP, int(Defs.DEEP_CAVE_ORE * 100.0)])
		lines.append("광부가 여기서 캐는 중" if gs.bridge_fixed() else "다리를 고쳐야 광부가 건너올 수 있습니다.")
	elif type == "cave":
		var miners: PackedStringArray = []
		for s in gs.survivors:
			if gs.role_of(s) == "miner" and not s["away"]:
				miners.append("%s %d%%" % [s["name"], int(round(gs.ore_chance(s, true) * 100.0))])
		lines.append("한 번 캘 때(%d초) 광물을 찾을 확률" % int(Defs.MINE_SECONDS))
		lines.append(", ".join(miners) if not miners.is_empty() else "광부가 없습니다. 생존자 메뉴에서 광부로 바꾸세요.")
	if type == "wall" or type == "gate":
		lines.append("지금: %s" % Defs.FENCE_STAGES[clampi(level, 1, 3)])
	var cap := Defs.capacity(type, level)
	if cap > 0:
		lines.append("수용 %d명" % cap)
	var stored := Defs.storage(type, level)
	if not stored.is_empty():
		var parts: PackedStringArray = []
		for k: String in stored:
			parts.append("%s %d (마을 %s/%s)" % [Defs.RESOURCE_NAMES[k], int(stored[k]), Defs.format_amount(gs.res[k]), Defs.format_amount(gs.storage_cap(k))])
		lines.append("저장: " + ", ".join(parts))
	var slots := Defs.slots(type, level)
	if slots > 0:
		var workers := gs.workers_at(_panel_building)
		lines.append("일꾼 %d/%d: %s" % [workers.size(), slots, ", ".join(workers) if not workers.is_empty() else "없음"])
		var produce: Dictionary = def.get("produce", {})
		for k: String in produce:
			lines.append("생산: %s %.1f/분 (1명당 %.1f)" % [Defs.RESOURCE_NAMES[k],
					float(produce[k]) * workers.size() * gs.efficiency * 60.0, float(produce[k]) * 60.0])
		var consume: Dictionary = def.get("consume", {})
		for k: String in consume:
			lines.append("소비: %s %.1f/분" % [Defs.RESOURCE_NAMES[k], float(consume[k]) * workers.size() * 60.0])
	var info: Label = _panel_refs["info"]
	info.text = _kr("\n".join(lines))
	info.visible = not lines.is_empty()

	if _panel_refs.has("demolish"):
		# 돌려받는 양은 레벨에 따라 달라질 수 있다 (벽·출입문): 볼 때마다 다시 적는다
		var gain := Defs.salvage_at(type, level)
		var down_text: String = def.get("remove_label", "철거")
		if not gain.is_empty():
			down_text += "  (+%s)" % Defs.format_cost(gain)
		(_panel_refs["demolish"] as Button).text = down_text
	var repairs: Dictionary = _panel_refs.get("repairs", {})
	for rb: Button in repairs:
		rb.disabled = not gs.can_afford(repairs[rb]["cost"])
	if _panel_refs.has("upgrade"):
		var cost := Defs.cost(type, level)
		var up: Button = _panel_refs["upgrade"]
		up.text = "Lv.%d로 올리기  —  %s" % [level + 1, Defs.format_cost(cost)]
		if type == "wall" or type == "gate":
			cost = gs.fence_cost(_panel_building)
			up.visible = level < Defs.max_level(type)
			if up.visible:
				up.text = "이어진 %d칸: %s  —  %s" % [gs.fence_group(_panel_building).size(), Defs.FENCE_STAGES[level + 1], Defs.format_cost(cost)]
		up.disabled = not gs.can_afford(cost)
		var short: Array[String] = gs.over_storage(cost)
		if not short.is_empty():
			# 한도보다 비싸다: 기다려도 모이지 않으니 무엇을 지어야 하는지 알려 준다
			var names: PackedStringArray = []
			for k in short:
				names.append("%s %s" % [Defs.RESOURCE_NAMES[k], Defs.format_amount(gs.storage_cap(k))])
			up.text += "
저장 한도가 모자랍니다 (%s). %s" % [", ".join(names), Defs.STORAGE_HINT]
		if type == "bridge":
			up.text = "다리 고치기  —  %s" % Defs.format_cost(cost)
			up.disabled = up.disabled or gs.campfire_level() < Defs.BRIDGE_LEVEL


# --- 원정 / 생존자 / 메뉴 -----------------------------------------------------

## 원정 패널: 돌아온 원정의 결과, 다녀오는 중인 원정, 보낼 수 있는 목적지.
func _open_expedition_panel() -> void:
	var gs := GameState
	var box := _new_panel("expedition", "원정", _nav_x("expedition"))
	_panel_refs["signature"] = _expedition_signature()
	box.add_child(_label("생존자를 마을 밖으로 보내 물자를 구해 옵니다. 떠난 사람은 돌아올 때까지 마을 일을 하지 못합니다.", COL_TEXT_DIM, 12))
	var totals := gs.gear_totals()
	if not totals.is_empty():
		var gear_label := _label("가진 장비: %s" % Defs.format_gear(totals), COL_GOOD, 12)
		var tips: PackedStringArray = ["배낭과 신발은 그것을 낀 원정대원에게만 효과가 있습니다 (생존자 메뉴에서 확인)."]
		for id: String in Defs.GEAR_ORDER:
			if totals.has(id):
				tips.append("%s — %s" % [Defs.GEAR[id]["name"], Defs.GEAR[id]["desc"]])
		gear_label.tooltip_text = "\n".join(tips)
		gear_label.mouse_filter = Control.MOUSE_FILTER_STOP
		box.add_child(gear_label)

	if not gs.reports.is_empty():
		# 돌아온 원정의 결과는 결정할 일과 함께 광장의 말풍선에서 본다
		box.add_child(_panel_button("돌아온 원정대 %d팀 — 결과 보기" % gs.reports.size(), _open_decisions_panel))

	var active := {}
	for e in gs.expeditions:
		var l := _label("")
		box.add_child(l)
		active[e["dest"]] = l
	_panel_refs["active"] = active

	var party := HBoxContainer.new()
	party.add_theme_constant_override("separation", 6)
	party.add_child(_label_fit("보낼 인원"))
	var minus := _panel_button(" − ", _change_party.bind(-1))
	var count := _label_fit(str(_party_size))
	var plus := _panel_button(" + ", _change_party.bind(1))
	party.add_child(minus)
	party.add_child(count)
	party.add_child(plus)
	box.add_child(party)
	_panel_refs["party"] = count

	var buttons := {}
	for dest: String in Defs.EXPEDITION_ORDER:
		var def: Dictionary = Defs.EXPEDITIONS[dest]
		var b := _panel_button("", func() -> void: GameState.send_expedition(dest, _party_size))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var gear_names: PackedStringArray = []
		for id: String in def.get("gear", {}):
			gear_names.append(Defs.GEAR[id]["name"])
		b.tooltip_text = "%s\n가끔 발견: %s" % [def["desc"], ", ".join(gear_names)]
		box.add_child(b)
		buttons[dest] = b
	_panel_refs["dests"] = buttons
	_refresh_expedition_panel()


## 패널을 통째로 다시 만들어야 하는 변화(원정이 떠나거나 돌아옴, 결과 확인)를 알아채기 위한 값
func _expedition_signature() -> String:
	var gs := GameState
	var dests: PackedStringArray = []
	for e in gs.expeditions:
		dests.append(e["dest"])
	return "%s|%d|%s" % [",".join(dests), gs.reports.size(), Defs.format_gear(gs.gear_totals())]


func _change_party(by: int) -> void:
	_party_size = clampi(_party_size + by, 1, Defs.EXPEDITION_MAX_PARTY)
	_refresh_expedition_panel()


func _refresh_expedition_panel() -> void:
	var gs := GameState
	if _panel_refs.get("signature", "") != _expedition_signature():
		_open_expedition_panel.call_deferred()
		return
	(_panel_refs["party"] as Label).text = "%d명" % _party_size
	var active: Dictionary = _panel_refs["active"]
	for e in gs.expeditions:
		if active.has(e["dest"]):
			(active[e["dest"]] as Label).text = "다녀오는 중: %s (%s) · %s 남음" % [Defs.EXPEDITIONS[e["dest"]]["name"],
					", ".join(PackedStringArray(e["members"])), Defs.format_minutes(e["remaining"])]
	var buttons: Dictionary = _panel_refs["dests"]
	for dest: String in buttons:
		var def: Dictionary = Defs.EXPEDITIONS[dest]
		var b: Button = buttons[dest]
		var why := gs.expedition_blocker(dest, _party_size)
		var text := "%s  [%s]\n%s · 위험 %s (다칠 확률 %d%%) · %s" % [def["name"], Defs.EXPEDITION_KINDS[def["kind"]],
				Defs.format_minutes(gs.expedition_seconds(dest, _party_size)), Defs.RISK_NAMES[int(def["risk"])],
				int(round(Defs.RISK_INJURY_CHANCE[int(def["risk"])] * 100.0)),
				Defs.format_cost(gs.expedition_supplies(dest, _party_size))]
		if why != "":
			text += "\n— %s" % why
		b.text = text
		b.disabled = why != ""


func _label_fit(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	return l


func _open_survivors_panel() -> void:
	var gs := GameState
	var box := _new_panel("survivors", "생존자 %d/%d" % [gs.survivors.size(), gs.capacity()], _nav_x("survivors"))
	box.add_child(_label("직업은 언제든 바꿀 수 있습니다. 경험치는 직업별로 따로 쌓입니다.", COL_TEXT_DIM, 11))
	var spare := {}
	for id: String in gs.gear:
		if Defs.GEAR[id].has("slot"):
			spare[id] = gs.gear[id]
	var gear_hint := "장비는 알아서 나눠 줍니다 (설정에서 끄면 직접 끼우고 뺍니다)." if gs.auto_gear else "장비를 직접 끼우고 뺍니다."
	if not spare.is_empty():
		gear_hint += "\n남는 장비: %s" % Defs.format_gear(spare)
	box.add_child(_label(gear_hint, COL_TEXT_DIM, 11))
	var sig: PackedStringArray = []
	for i in gs.survivors.size():
		var s: Dictionary = gs.survivors[i]
		var role := gs.role_of(s)
		sig.append(_survivor_signature(s))
		var days := int((gs.elapsed - float(s["joined"])) / GameState.SECONDS_PER_DAY)
		var health: Array = gs.health_of(s)
		box.add_child(HSeparator.new())
		box.add_child(_label("%s (%s) · 함께한 지 %d일" % [s["name"], Defs.gender_of(s["name"]), days], COL_ACCENT, 14))
		var prog: Array = Defs.role_progress(gs.role_xp(s))
		var xp_text := "최고 단계" if prog[1] == 0 else "다음 단계까지 %s" % Defs.format_minutes(prog[1] - prog[0])
		box.add_child(_label("%s 숙련 %d단계 (%s)\n%s" % [Defs.ROLES[role]["name"], gs.role_level(s), xp_text,
				gs.activity_of(s)], Color.WHITE, 12))
		box.add_child(_label("건강: %s" % health[0], COL_BAD if health[1] else COL_GOOD, 12))
		if gs.can_give_medicine(i):
			var med := _panel_button("약 주기  (건강 +%d, 남은 약 %d)" % [int(Defs.MEDICINE_HEAL), gs.gear_count("medicine")],
					GameState.give_medicine.bind(i))
			med.add_theme_font_size_override("font_size", 12)
			box.add_child(med)
		_add_gear_row(box, i)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		for r: String in Defs.ROLE_ORDER:
			var other_level := gs.role_level(s, r)
			var b := _panel_button(Defs.ROLES[r]["name"] + (" %d" % other_level if other_level > 1 else ""),
					GameState.set_role.bind(i, r))
			b.toggle_mode = true
			b.button_pressed = r == role
			b.disabled = s["away"]
			b.custom_minimum_size = Vector2(56, 24)
			b.add_theme_font_size_override("font_size", 12)
			b.tooltip_text = "%s\n%s" % [Defs.ROLES[r]["desc"], Defs.ROLES[r]["perk"]]
			row.add_child(b)
		box.add_child(row)
	_panel_refs["signature"] = "|".join(sig)


## 생존자 한 명의 장비 칸 줄: 칸마다 단추 하나. 자동으로 나눠 줄 때는 보기만 한다.
func _add_gear_row(box: VBoxContainer, index: int) -> void:
	var gs := GameState
	var s: Dictionary = gs.survivors[index]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	for slot: String in Defs.GEAR_SLOT_ORDER:
		var id := gs.equipped(s, slot)
		var slot_id := gs.gear_for_slot(slot)
		var text := "%s: %s" % [Defs.GEAR_SLOTS[slot], Defs.GEAR[id]["name"] if id != "" else "—"]
		var b := _panel_button(text, func() -> void: pass)
		b.custom_minimum_size = Vector2(0, 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 11)
		if id != "":
			b.tooltip_text = Defs.GEAR[id]["desc"]
			b.add_theme_color_override("font_color", COL_GOOD)
			b.add_theme_color_override("font_disabled_color", COL_GOOD)
		else:
			b.tooltip_text = "%s 칸 — %s" % [Defs.GEAR_SLOTS[slot], Defs.GEAR[slot_id]["name"]]
			b.add_theme_color_override("font_color", COL_TEXT_DIM)
		if gs.auto_gear or s["away"]:
			b.disabled = true
			if s["away"]:
				b.tooltip_text += "\n원정 중이라 바꿀 수 없습니다."
		elif id != "":
			b.pressed.connect(func() -> void: GameState.unequip(index, slot))
			b.tooltip_text += "\n누르면 뺍니다."
		elif gs.gear_count(slot_id) > 0:
			b.text = "%s: %s 끼우기" % [Defs.GEAR_SLOTS[slot], Defs.GEAR[slot_id]["name"]]
			b.pressed.connect(func() -> void: GameState.equip(index, slot_id))
		else:
			b.disabled = true
			b.tooltip_text += "\n남는 것이 없습니다."
		row.add_child(b)
	box.add_child(row)


func _survivor_signature(s: Dictionary) -> String:
	var gs := GameState
	return "%s:%s:%d:%s:%s:%s:%d:%s:%s:%s" % [s["name"], gs.role_of(s), gs.role_level(s), s["away"], gs.health_of(s)[0],
			gs.can_give_medicine(gs.survivors.find(s)), gs.gear_count("medicine"), s.get("gear", {}), gs.gear, gs.auto_gear]


## 직업이나 단계, 장비가 바뀌면 생존자 패널을 다시 만든다
func _refresh_survivors_panel() -> void:
	var gs := GameState
	var sig: PackedStringArray = []
	for s in gs.survivors:
		sig.append(_survivor_signature(s))
	if "|".join(sig) != _panel_refs.get("signature", ""):
		_open_survivors_panel.call_deferred()


## 돌아온 원정 결과 한 건을 글로 [글, 험한 꼴을 당했는지]
func _report_text(r: Dictionary) -> Array:
	var got: PackedStringArray = []
	if not (r["loot"] as Dictionary).is_empty():
		got.append(Defs.format_cost(r["loot"]))
	for id: String in r["gear"]:
		got.append("%s 발견!" % Defs.GEAR[id]["name"])
	if not (r.get("minerals", []) as Array).is_empty():
		got.append("희귀 광물: %s" % Defs.format_minerals(r["minerals"]))
	var text := "%s (%s)\n%s" % [Defs.EXPEDITIONS[r["dest"]]["name"], ", ".join(PackedStringArray(r["members"])), " · ".join(got)]
	if r["poor"]:
		text += "\n험한 꼴을 당해 대부분 두고 왔습니다."
	if not (r.get("hurt", []) as Array).is_empty():
		text += "\n다쳐서 돌아옴: %s" % ", ".join(PackedStringArray(r["hurt"]))
	return [text, bool(r["poor"])]


## 결정할 일 패널: 돌아온 원정의 결과(확인만 하면 된다), 그 아래 대기열의 일마다 글, 남은 시간, 선택지 단추.
## 고르면 결과가 패널 맨 위에 한 줄로 뜬다.
func _open_decisions_panel(keep_result := false) -> void:
	var gs := GameState
	if not keep_result:
		_decision_result = ""
	_village.cancel_placement()
	var box := _new_panel("decisions", "결정할 일", _village.building_anchor_x(0))
	_panel_refs["signature"] = _decisions_signature()
	if _decision_result != "":
		box.add_child(_label(_decision_result, COL_GOOD, 12))
	for i in gs.reports.size():
		var info := _report_text(gs.reports[i])
		box.add_child(HSeparator.new())
		box.add_child(_label("원정대가 돌아왔습니다", COL_ACCENT, 14))
		box.add_child(_label(info[0], COL_BAD if info[1] else COL_GOOD, 12))
		box.add_child(_panel_button("확인", GameState.dismiss_report.bind(i)))
	if gs.reports.size() > 1:
		box.add_child(_panel_button("원정 결과 모두 확인", GameState.dismiss_all_reports))
	if not gs.decisions.is_empty():
		box.add_child(HSeparator.new())
		box.add_child(_label("고르지 않고 두면 시간이 지나 무난한 쪽으로 저절로 정해집니다.", COL_TEXT_DIM, 11))
	var timers: Array[Label] = []
	var buttons: Array = []
	for i in gs.decisions.size():
		var def: Dictionary = Defs.EVENTS[gs.decisions[i]["id"]]
		box.add_child(HSeparator.new())
		box.add_child(_label(def["title"], COL_ACCENT, 14))
		box.add_child(_label(gs.decision_text(i), Color.WHITE, 12))
		var timer := _label("", COL_TEXT_DIM, 11)
		box.add_child(timer)
		timers.append(timer)
		var row: Array[Button] = []
		for c in (def["choices"] as Array).size():
			var b := _panel_button("", _choose_decision.bind(i, c))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.add_theme_font_size_override("font_size", 12)
			box.add_child(b)
			row.append(b)
		buttons.append(row)
	_panel_refs["timers"] = timers
	_panel_refs["choices"] = buttons
	_refresh_decisions_panel()


func _choose_decision(index: int, choice: int) -> void:
	if GameState.choose(index, choice):
		_decision_result = GameState.last_decision_result
		_open_decisions_panel.call_deferred(true)


## 일이 생기거나 없어지면 패널을 통째로 다시 만든다
func _decisions_signature() -> String:
	var ids: PackedStringArray = []
	for d in GameState.decisions:
		ids.append("%s:%d" % [d["id"], int(d["until"])])
	return "%d|%s" % [GameState.reports.size(), ",".join(ids)]


func _refresh_decisions_panel() -> void:
	var gs := GameState
	if gs.waiting_count() == 0:
		_close_panel()   # 다 정하고 다 확인했다
		return
	if _panel_refs.get("signature", "") != _decisions_signature():
		_open_decisions_panel.call_deferred(true)
		return
	var timers: Array = _panel_refs["timers"]
	var buttons: Array = _panel_refs["choices"]
	for i in gs.decisions.size():
		var def: Dictionary = Defs.EVENTS[gs.decisions[i]["id"]]
		var auto := gs.auto_choice(i)
		(timers[i] as Label).text = _kr("%s 안에 고르지 않으면: %s" % [Defs.format_minutes(float(gs.decisions[i]["until"]) - gs.elapsed),
				def["choices"][auto]["label"]])
		for c in (buttons[i] as Array).size():
			var choice: Dictionary = def["choices"][c]
			var text := String(choice["label"])
			var pay: PackedStringArray = []
			if not (choice.get("cost", {}) as Dictionary).is_empty():
				pay.append(Defs.format_cost(choice["cost"]))
			for id: String in choice.get("gear_cost", {}):
				pay.append("%s %d" % [Defs.GEAR[id]["name"], int(choice["gear_cost"][id])])
			if not pay.is_empty():
				text += "  —  " + ", ".join(pay)
			if choice.has("hurt"):
				text += "  (다칠 수도 있음)"
			var why := gs.choice_blocker(i, c)
			if why != "":
				text += "\n— %s" % why
			var b: Button = buttons[i][c]
			b.text = text
			b.disabled = why != ""


## 개량 패널: 희귀 광물과 자원을 들여 연장·시설을 고친다.
func _open_upgrades_panel() -> void:
	var box := _new_panel("upgrades", "개량", _nav_x("upgrades"))
	box.add_child(_label("광부와 원정대가 찾은 희귀 광물로 연장과 시설을 고칩니다. 효과는 계속 남습니다.", COL_TEXT_DIM, 12))
	var have := _label("", COL_GOOD, 12)
	box.add_child(have)
	_panel_refs["have"] = have
	var buttons := {}
	for id: String in Defs.UPGRADE_ORDER:
		var b := _panel_button("", GameState.buy_upgrade.bind(id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		box.add_child(b)
		buttons[id] = b
	_panel_refs["upgrades"] = buttons
	_refresh_upgrades_panel()


func _refresh_upgrades_panel() -> void:
	var gs := GameState
	var have: Label = _panel_refs["have"]
	have.text = _kr("가진 광물: %s" % (Defs.format_minerals(gs.minerals) if not gs.minerals.is_empty() else "없음"))
	var buttons: Dictionary = _panel_refs["upgrades"]
	for id: String in buttons:
		var def: Dictionary = Defs.UPGRADES[id]
		var level := gs.upgrade_level(id)
		var b: Button = buttons[id]
		var text := "%s  %d/%d단계
" % [def["name"], level, def["max"]]
		text += "지금: " + String(def["desc"]) % int(round(gs.upgrade_bonus(id) * 100.0))
		if level < int(def["max"]):
			var cost := Defs.upgrade_cost(id, level)
			text += "
다음 단계: %s %d, %s" % [Defs.MINERALS[cost["mineral"]]["name"], cost["count"], Defs.format_cost(cost["res"])]
		var why := gs.upgrade_blocker(id)
		if why != "" and level < int(def["max"]):
			text += "  — %s" % why
		b.text = text
		b.disabled = why != ""


func _open_menu_panel() -> void:
	var box := _new_panel("menu", "설정", _nav_x("menu"))
	var pin := CheckButton.new()
	pin.text = "항상 위에 표시"
	pin.focus_mode = Control.FOCUS_NONE
	pin.button_pressed = get_window().always_on_top
	pin.toggled.connect(func(on: bool) -> void: get_window().always_on_top = on)
	box.add_child(pin)
	var meds := CheckButton.new()
	meds.text = "약 자동으로 주기"
	meds.focus_mode = Control.FOCUS_NONE
	meds.button_pressed = GameState.auto_medicine
	meds.toggled.connect(func(on: bool) -> void:
		GameState.auto_medicine = on
		GameState.save_game())
	box.add_child(meds)
	var kit := CheckButton.new()
	kit.text = "장비 자동으로 나눠 주기"
	kit.focus_mode = Control.FOCUS_NONE
	kit.button_pressed = GameState.auto_gear
	kit.tooltip_text = "연장 세트는 마을 일을 하는 사람에게, 배낭과 신발은 원정대에게 숙련이 높은 사람부터 줍니다."
	kit.toggled.connect(GameState.set_auto_gear)
	box.add_child(kit)
	box.add_child(_panel_button("띠 접기 (H)", set_collapsed.bind(true)))
	box.add_child(_panel_button("게임 종료", _quit))
	box.add_child(_panel_button("화면 처음 위치로 (Home)", func() -> void:
		_village.reset_view()
		_close_panel()))
	box.add_child(_label("마우스 휠 = 확대/축소, 빈 곳을 끌기 = 화면 이동", COL_TEXT_DIM, 11))
	box.add_child(_label("트레이 아이콘: 왼쪽 클릭 = 접기/펼치기, 오른쪽 클릭 = 메뉴", COL_TEXT_DIM, 11))


func _open_summary_panel() -> void:
	var s := GameState.offline_summary
	var secs := int(s["seconds"])
	var away := "%d시간 %d분" % [secs / 3600, (secs % 3600) / 60] if secs >= 3600 else "%d분" % (secs / 60)
	var box := _new_panel("summary", "자리를 비운 %s 동안" % away, size.x * 0.5)
	var delta: Dictionary = s["delta"]
	for k: String in Defs.RESOURCES:
		var d := float(delta[k])
		var col := COL_GOOD if d >= 0.0 else COL_BAD
		box.add_child(_label("%s  %s%s" % [Defs.RESOURCE_NAMES[k], "+" if d >= 0.0 else "", Defs.format_amount(d)], col))
	var arrivals: Array = s["arrivals"]
	if not arrivals.is_empty():
		box.add_child(_label("새 식구: %s" % ", ".join(PackedStringArray(arrivals)), COL_ACCENT))
	if not GameState.reports.is_empty():
		box.add_child(_label("돌아온 원정대 %d팀" % GameState.reports.size(), COL_ACCENT))
	var decided: Array = s.get("decided", [])
	if not decided.is_empty():
		box.add_child(_label("저절로 정한 일: %s" % ", ".join(PackedStringArray(decided)), COL_TEXT_DIM, 12))
	if GameState.waiting_count() > 0:
		box.add_child(_panel_button("결정할 일·원정 결과 %d개 보기" % GameState.waiting_count(), _open_decisions_panel))
	box.add_child(_panel_button("확인", _close_panel))
	GameState.offline_summary = {}


func _quit() -> void:
	GameState.save_game()
	get_tree().quit()


