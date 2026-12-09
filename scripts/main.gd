extends Control
## 작업표시줄 위에 붙는 투명한 띠 창.
## - 창을 주 모니터 작업 영역 맨 아래에 화면 폭만큼 깐다.
## - 마을이 그려진 곳만 클릭을 받고, 나머지 투명한 곳은 클릭이 뒤 창으로 통과한다.
## - 띠를 접으면 오른쪽 아래에 불씨 손잡이만 남는다 (H 키, 트레이 아이콘, 접기 버튼).

## 창 전체 높이(논리 픽셀). 아래쪽 BAND_H 는 마을 띠, 그 위는 패널이 뜨는 빈 공간.
const LOGICAL_H := 300
const BAND_H := 100.0
const HANDLE_SIZE := 40.0
const HANDLE_MARGIN := 10.0

const COL_ACCENT := Color(0.88, 0.4, 0.17)
const COL_PANEL := Color(0.13, 0.11, 0.1, 0.98)
const COL_TEXT_DIM := Color(0.72, 0.66, 0.6)
const COL_BAD := Color(0.95, 0.42, 0.35)
const COL_GOOD := Color(0.6, 0.85, 0.45)

var _village: VillageView
var _hud: PanelContainer
var _hud_text: RichTextLabel
var _buttons: HBoxContainer
var _toast: Label
var _toast_tween: Tween
var _handle: Control
var _tray: StatusIndicator

var _blocker: Control
var _panel: PanelContainer
var _panel_kind := ""
var _panel_plot := -1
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
	var screen := DisplayServer.get_primary_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var s := _ui_scale(screen)
	var px_h := int(round(LOGICAL_H * s))
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	win.content_scale_size = Vector2i(int(round(usable.size.x / s)), LOGICAL_H)
	win.size = Vector2i(usable.size.x, px_h)
	win.position = Vector2i(usable.position.x, usable.end.y - px_h)


## 화면 DPI에 맞춘 배율 (100% = 1.0, 150% = 1.5 …), 0.25 단위
func _ui_scale(screen: int) -> float:
	var dpi := DisplayServer.screen_get_dpi(screen)
	return clampf(snappedf(dpi / 96.0, 0.25), 1.0, 3.0)


func _band_top() -> float:
	return size.y - BAND_H


# --- UI 만들기 --------------------------------------------------------------

func _build_ui() -> void:
	_village = VillageView.new()
	_village.plot_clicked.connect(_open_plot_panel)
	add_child(_village)

	_hud = PanelContainer.new()
	_hud.add_theme_stylebox_override("panel", _panel_style(Color(0.1, 0.09, 0.08, 0.82), 8))
	_hud_text = RichTextLabel.new()
	_hud_text.bbcode_enabled = true
	_hud_text.fit_content = true
	_hud_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hud_text.scroll_active = false
	_hud_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_text.add_theme_font_size_override("normal_font_size", 13)
	_hud.add_child(_hud_text)
	add_child(_hud)

	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 4)
	_buttons.add_child(_small_button("메뉴", _open_menu_panel))
	_buttons.add_child(_small_button("접기", set_collapsed.bind(true)))
	add_child(_buttons)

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

	_tray = StatusIndicator.new()
	_tray.icon = load("res://icon.svg")
	_tray.tooltip = "Rustvale"
	_tray.pressed.connect(_on_tray_pressed)
	add_child(_tray)


func _small_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_stylebox_override("normal", _panel_style(Color(0.1, 0.09, 0.08, 0.82), 6))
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
	var g := size.y - VillageView.GROUND_H
	_village.position = Vector2(0, _band_top())
	_village.size = Vector2(w, BAND_H)

	_place_hud()

	_buttons.reset_size()
	_buttons.position = Vector2(w - _buttons.size.x - 8, g - _buttons.size.y - 4)

	_toast.size = Vector2(w, 24)
	_toast.position = Vector2(0, _band_top() - 26)

	_handle.position = Vector2(w - HANDLE_SIZE - HANDLE_MARGIN, size.y - HANDLE_SIZE - 2)
	_update_passthrough()


# --- 클릭 통과 영역 -----------------------------------------------------------

## 띠의 실제로 보이는 부분(땅 + 건물 윤곽 + HUD + 버튼)만 클릭을 받도록
## 창의 마우스 통과 다각형을 갱신한다. 패널이 열려 있으면 창 전체가 클릭을 받는다.
func _update_passthrough() -> void:
	var win := get_window()
	var poly := PackedVector2Array()
	if _panel != null:
		pass  # 빈 다각형 = 창 전체가 클릭을 받음 (패널 밖 클릭으로 닫기)
	elif _collapsed:
		var r := Rect2(_handle.position, _handle.size)
		poly = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	else:
		var g := size.y - VillageView.GROUND_H
		var blocks: Array[Rect2] = [Rect2(_hud.position, _hud.size), Rect2(_buttons.position, _buttons.size)]
		var rects := _village.plot_rects()
		for i: int in rects:
			var r: Rect2 = rects[i]
			blocks.append(Rect2(r.position + _village.position, r.size))
		poly = _skyline(blocks, g, size.x, size.y)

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
	var pts := PackedVector2Array([Vector2(0, bottom)])
	for j in xs.size() - 1:
		var x0 := xs[j]
		var x1 := xs[j + 1]
		if x1 - x0 < 0.5:
			continue
		var mid := (x0 + x1) * 0.5
		var top := base_y
		for b in blocks:
			if b.position.x <= mid and mid <= b.end.x:
				top = minf(top, b.position.y)
		pts.append(Vector2(x0, top))
		pts.append(Vector2(x1, top))
	pts.append(Vector2(w, bottom))
	return pts


# --- 접기 / 펼치기 ------------------------------------------------------------

func set_collapsed(on: bool) -> void:
	if on == _collapsed:
		return
	_collapsed = on
	_close_panel()
	if _anim:
		_anim.kill()
	var band_nodes: Array[CanvasItem] = [_village, _hud, _buttons]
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
		_anim.tween_property(_village, "position:y", _band_top(), 0.3).from(size.y)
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
			KEY_ESCAPE:
				_close_panel()


## 손잡이 불씨: 평소엔 잔잔하게, 식량·물·연료가 바닥나면 붉게 깜빡인다.
func _draw_handle() -> void:
	var c := Vector2(HANDLE_SIZE * 0.5, HANDLE_SIZE * 0.5 + 4)
	var alarm := not GameState.fire_lit or GameState.starving
	var pulse := 0.5 + 0.5 * sin(_time * (6.0 if alarm else 2.0))
	var flame := COL_BAD if alarm else COL_ACCENT
	_handle.draw_circle(c, 18.0, Color(0.1, 0.08, 0.07, 0.85))
	_handle.draw_circle(c, 18.0 + pulse * 2.0, Color(flame, 0.25 + 0.2 * pulse), false, 2.0)
	var h := 16.0 + pulse * 3.0
	_handle.draw_colored_polygon(PackedVector2Array([c + Vector2(-7, 6), c + Vector2(-4, 6 - h * 0.6),
			c + Vector2(0, 6 - h), c + Vector2(4, 6 - h * 0.55), c + Vector2(7, 6)]), flame)
	_handle.draw_colored_polygon(PackedVector2Array([c + Vector2(-3.5, 6), c + Vector2(0, 6 - h * 0.5),
			c + Vector2(3.5, 6)]), Color(0.95, 0.75, 0.3))


# --- HUD / 알림 ------------------------------------------------------------

func _on_state_changed() -> void:
	_refresh_hud()
	_refresh_panel()
	_update_passthrough()


func _refresh_hud() -> void:
	var gs := GameState
	var head := "[color=#%s]Rustvale[/color]  %d일차 · 생존자 %d/%d" % [
		COL_ACCENT.to_html(false), gs.get_day(), gs.survivors.size(), gs.capacity()]
	if not gs.fire_lit:
		head += "  [color=#%s]불 꺼짐[/color]" % COL_BAD.to_html(false)
	var parts: PackedStringArray = []
	for k: String in Defs.RESOURCES:
		var per_min := float(gs.rates.get(k, 0.0)) * 60.0
		var rate_col := COL_BAD if per_min < -0.05 else COL_TEXT_DIM
		var amount_col := COL_BAD if float(gs.res[k]) <= 0.0 else Color.WHITE
		parts.append("[color=#%s]%s[/color] [color=#%s]%s[/color] [color=#%s]%s/분[/color]" % [
			Color(Defs.RESOURCE_COLORS[k]).to_html(false), Defs.RESOURCE_NAMES[k],
			amount_col.to_html(false), Defs.format_amount(gs.res[k]),
			rate_col.to_html(false), _fmt_rate(per_min)])
	_hud_text.text = head + "\n" + "   ".join(parts)
	_place_hud.call_deferred()


## RichTextLabel 크기는 글이 바뀐 뒤에야 정해지므로 HUD 위치를 따로 다시 잡는다.
func _place_hud() -> void:
	_hud.reset_size()
	var pos := Vector2(8, size.y - VillageView.GROUND_H - _hud.size.y - 4)
	if not pos.is_equal_approx(_hud.position):
		_hud.position = pos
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
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)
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


func _place_panel(anchor_x: float) -> void:
	if _panel == null:
		return
	_panel.reset_size()
	var w := _panel.size.x
	_panel.position = Vector2(clampf(anchor_x - w * 0.5, 8.0, size.x - w - 8.0),
			maxf(_band_top() - _panel.size.y + 10.0, 4.0))


func _label(text: String, color := Color.WHITE, font_size := 13) -> Label:
	var l := Label.new()
	l.text = text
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


func _open_plot_panel(plot: int) -> void:
	var anchor_x := _village.plot_center_x(plot)
	if GameState.plots.has(plot):
		var type: String = GameState.plots[plot]["type"]
		var box := _new_panel("building", Defs.building_name(type), anchor_x)
		_panel_plot = plot
		var desc := _label(Defs.BUILDINGS[type]["desc"], COL_TEXT_DIM, 12)
		box.add_child(desc)
		var info := _label("")
		box.add_child(info)
		_panel_refs["info"] = info
		var up := _panel_button("", func() -> void: GameState.upgrade(_panel_plot))
		box.add_child(up)
		_panel_refs["upgrade"] = up
	else:
		var box := _new_panel("empty", "빈 터 — 무엇을 지을까요?", anchor_x)
		_panel_plot = plot
		var buttons := {}
		for type: String in Defs.BUILD_MENU:
			var b := _panel_button("", _build_and_show.bind(plot, type))
			b.tooltip_text = Defs.BUILDINGS[type]["desc"]
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			box.add_child(b)
			buttons[type] = b
		_panel_refs["build"] = buttons
	_refresh_panel()


func _build_and_show(plot: int, type: String) -> void:
	if GameState.build(plot, type):
		_open_plot_panel(plot)


func _refresh_panel() -> void:
	match _panel_kind:
		"building":
			_refresh_building_panel()
		"empty":
			var buttons: Dictionary = _panel_refs["build"]
			for type: String in buttons:
				var cost := Defs.cost(type, 0)
				var b: Button = buttons[type]
				b.text = "%s  —  %s" % [Defs.building_name(type), Defs.format_cost(cost)]
				b.disabled = not GameState.can_afford(cost)


func _refresh_building_panel() -> void:
	var gs := GameState
	if not gs.plots.has(_panel_plot):
		_close_panel()
		return
	var p: Dictionary = gs.plots[_panel_plot]
	var type: String = p["type"]
	var level: int = p["level"]
	var def: Dictionary = Defs.BUILDINGS[type]
	(_panel_refs["title"] as Label).text = "%s  Lv.%d" % [def["name"], level]

	var lines: PackedStringArray = []
	if type == "campfire":
		lines.append("마을 등급 %d · 건설 칸 %d" % [level, Defs.building_plots(level)])
		lines.append("연료 소모 %.1f/분" % ((Defs.CAMPFIRE_FUEL_BASE + Defs.CAMPFIRE_FUEL_PER_LEVEL * (level - 1)) * 60.0))
		lines.append("주변 수색: 고철 %.1f/분" % (Defs.CAMPFIRE_SCRAP_PER_LEVEL * level * gs.efficiency * 60.0))
		lines.append("불이 타는 중" if gs.fire_lit else "불이 꺼짐 — 생산 효율 절반")
	var cap := Defs.capacity(type, level)
	if cap > 0:
		lines.append("수용 %d명" % cap)
	var slots := Defs.slots(type, level)
	if slots > 0:
		var workers := gs.workers_at(_panel_plot)
		lines.append("일꾼 %d/%d: %s" % [workers.size(), slots, ", ".join(workers) if not workers.is_empty() else "없음"])
		var produce: Dictionary = def.get("produce", {})
		for k: String in produce:
			lines.append("생산: %s %.1f/분 (1명당 %.1f)" % [Defs.RESOURCE_NAMES[k],
					float(produce[k]) * workers.size() * gs.efficiency * 60.0, float(produce[k]) * 60.0])
		var consume: Dictionary = def.get("consume", {})
		for k: String in consume:
			lines.append("소비: %s %.1f/분" % [Defs.RESOURCE_NAMES[k], float(consume[k]) * workers.size() * 60.0])
	(_panel_refs["info"] as Label).text = "\n".join(lines)

	var cost := Defs.cost(type, level)
	var up: Button = _panel_refs["upgrade"]
	up.text = "Lv.%d로 올리기  —  %s" % [level + 1, Defs.format_cost(cost)]
	up.disabled = not gs.can_afford(cost)


func _open_menu_panel() -> void:
	var box := _new_panel("menu", "Rustvale", size.x - 140.0)
	var pin := CheckButton.new()
	pin.text = "항상 위에 표시"
	pin.focus_mode = Control.FOCUS_NONE
	pin.button_pressed = get_window().always_on_top
	pin.toggled.connect(func(on: bool) -> void: get_window().always_on_top = on)
	box.add_child(pin)
	box.add_child(_panel_button("띠 접기 (H)", set_collapsed.bind(true)))
	box.add_child(_panel_button("게임 종료", _quit))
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
	box.add_child(_panel_button("확인", _close_panel))
	GameState.offline_summary = {}


func _quit() -> void:
	GameState.save_game()
	get_tree().quit()


