class_name VillageView
extends Control
## 띠 아래쪽의 마을(땅, 건물, 생존자)을 직접 그리고, 칸 클릭을 알린다.
## 좌표는 논리 픽셀. 0번 칸(모닥불)이 가운데, 홀수 칸은 오른쪽, 짝수 칸은 왼쪽으로 뻗어 나간다.

signal plot_clicked(plot: int)

const GROUND_H := 18.0
const PLOT_W := 112.0
const EMPTY_PLOT_H := 36.0

const COL_GROUND := Color(0.29, 0.2, 0.15, 0.96)
const COL_GROUND_EDGE := Color(0.55, 0.33, 0.2)
const COL_LABEL := Color(0.93, 0.88, 0.8)
const COL_OUTLINE := Color(0.08, 0.06, 0.05, 0.85)
const COL_HOVER := Color(1.0, 0.75, 0.4, 0.9)

var _hovered := -1
var _time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


# --- 배치 ------------------------------------------------------------------

func ground_top() -> float:
	return size.y - GROUND_H


func plot_center_x(plot: int) -> float:
	var step := 0
	if plot > 0:
		step = (plot + 1) / 2 if plot % 2 == 1 else -(plot / 2)
	return size.x * 0.5 + step * PLOT_W


func _plot_height(plot: int) -> float:
	if GameState.plots.has(plot):
		var def: Dictionary = Defs.BUILDINGS[GameState.plots[plot]["type"]]
		return maxf(float(def["height"]) + 18.0, 40.0)
	return EMPTY_PLOT_H


## 열린 칸들의 클릭 영역 (땅 위 부분). 클릭 통과 영역 계산에도 쓴다.
func plot_rects() -> Dictionary:
	var out := {}
	var g := ground_top()
	for i in GameState.unlocked_plots():
		var cx := plot_center_x(i)
		if cx - PLOT_W * 0.5 < 0.0 or cx + PLOT_W * 0.5 > size.x:
			continue  # 화면 밖 칸은 나중에 스크롤로 다룬다
		var h := _plot_height(i)
		out[i] = Rect2(cx - PLOT_W * 0.5 + 4.0, g - h, PLOT_W - 8.0, h)
	return out


func _plot_at(p: Vector2) -> int:
	var rects := plot_rects()
	for i: int in rects:
		var r: Rect2 = rects[i]
		r.size.y += GROUND_H  # 땅에 적힌 이름도 클릭되게
		if r.has_point(p):
			return i
	return -1


# --- 입력 ------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_hovered = _plot_at(event.position)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hovered >= 0 else Control.CURSOR_ARROW
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var i := _plot_at(event.position)
		if i >= 0:
			plot_clicked.emit(i)
			accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hovered = -1


# --- 그리기 ----------------------------------------------------------------

func _draw() -> void:
	var g := ground_top()
	draw_rect(Rect2(0, g, size.x, GROUND_H), COL_GROUND)
	draw_line(Vector2(0, g), Vector2(size.x, g), COL_GROUND_EDGE, 2.0)

	var rects := plot_rects()
	var font := get_theme_default_font()
	for i: int in rects:
		var cx := plot_center_x(i)
		var r: Rect2 = rects[i]
		if i == _hovered:
			draw_rect(r.grow(1.0), COL_HOVER, false, 1.5)
		var label := ""
		if GameState.plots.has(i):
			var p: Dictionary = GameState.plots[i]
			_draw_building(p["type"], int(p["level"]), cx, g)
			label = "%s %d" % [Defs.building_name(p["type"]), p["level"]]
		else:
			_draw_empty_plot(cx, g, i == _hovered)
			label = "빈 터"
		draw_string(font, Vector2(cx - PLOT_W * 0.5, g + 13.0), label,
				HORIZONTAL_ALIGNMENT_CENTER, PLOT_W, 11, COL_LABEL)

	_draw_survivors(g)


func _draw_building(type: String, level: int, cx: float, g: float) -> void:
	match type:
		"campfire": _draw_campfire(cx, g, level)
		"shelter": _draw_shelter(cx, g, level)
		"garden": _draw_garden(cx, g, level)
		"water_collector": _draw_water_collector(cx, g)
		"scrapyard": _draw_scrapyard(cx, g)
		"woodpile": _draw_woodpile(cx, g)


func _poly(points: Array, color: Color) -> void:
	var arr := PackedVector2Array(points)
	draw_colored_polygon(arr, color)
	arr.append(arr[0])
	draw_polyline(arr, COL_OUTLINE, 1.0)


func _draw_campfire(cx: float, g: float, level: int) -> void:
	var lit := GameState.fire_lit
	if lit:
		draw_circle(Vector2(cx, g - 12), 30.0, Color(1.0, 0.55, 0.2, 0.12))
	for dx in [-14.0, -7.0, 7.0, 14.0]:
		draw_circle(Vector2(cx + dx, g - 2), 3.5, Color(0.45, 0.43, 0.42))
	draw_line(Vector2(cx - 14, g - 2), Vector2(cx + 10, g - 10), Color(0.38, 0.24, 0.14), 4.0)
	draw_line(Vector2(cx + 14, g - 2), Vector2(cx - 10, g - 10), Color(0.45, 0.28, 0.16), 4.0)
	if lit:
		var f := 1.0 + 0.12 * sin(_time * 9.0) + 0.08 * sin(_time * 13.7)
		var h := (16.0 + 3.0 * mini(level, 6)) * f
		_poly([Vector2(cx - 9, g - 6), Vector2(cx - 6, g - 6 - h * 0.6), Vector2(cx, g - 6 - h),
				Vector2(cx + 5, g - 6 - h * 0.55), Vector2(cx + 9, g - 6)], Color(0.88, 0.4, 0.17))
		var h2 := h * 0.55
		draw_colored_polygon(PackedVector2Array([Vector2(cx - 5, g - 6), Vector2(cx, g - 6 - h2),
				Vector2(cx + 5, g - 6)]), Color(0.95, 0.7, 0.24))
	else:
		for k in 3:
			var rise := fmod(_time * 8.0 + k * 9.0, 27.0)
			draw_circle(Vector2(cx + sin(_time + k) * 3.0, g - 10 - rise), 3.0 + rise * 0.1,
					Color(0.6, 0.6, 0.6, 0.5 - rise / 60.0))


func _draw_shelter(cx: float, g: float, level: int) -> void:
	if level <= 1:
		_poly([Vector2(cx - 24, g), Vector2(cx, g - 34), Vector2(cx + 24, g)], Color(0.76, 0.64, 0.45))
		_poly([Vector2(cx - 6, g), Vector2(cx, g - 14), Vector2(cx + 6, g)], Color(0.25, 0.18, 0.13))
	elif level <= 3:
		_poly([Vector2(cx - 24, g), Vector2(cx - 24, g - 26), Vector2(cx + 24, g - 26), Vector2(cx + 24, g)],
				Color(0.55, 0.4, 0.27))
		_poly([Vector2(cx - 29, g - 24), Vector2(cx, g - 40), Vector2(cx + 29, g - 24)], Color(0.62, 0.3, 0.18))
		draw_rect(Rect2(cx - 5, g - 14, 10, 14), Color(0.22, 0.15, 0.1))
		draw_rect(Rect2(cx + 10, g - 20, 8, 7), Color(0.95, 0.78, 0.4))
	else:
		_poly([Vector2(cx - 30, g), Vector2(cx - 30, g - 32), Vector2(cx + 30, g - 32), Vector2(cx + 30, g)],
				Color(0.62, 0.27, 0.2))
		for k in 6:
			var x := cx - 26 + k * 10.0
			draw_line(Vector2(x, g - 30), Vector2(x, g - 2), Color(0.48, 0.2, 0.15), 1.5)
		draw_rect(Rect2(cx - 6, g - 16, 12, 16), Color(0.2, 0.14, 0.1))
		draw_rect(Rect2(cx + 12, g - 24, 9, 7), Color(0.95, 0.78, 0.4))


func _draw_garden(cx: float, g: float, level: int) -> void:
	draw_rect(Rect2(cx - 28, g - 6, 56, 6), Color(0.33, 0.22, 0.13))
	var n := mini(4 + level, 8)
	for k in n:
		var x := cx - 24 + k * (48.0 / maxf(n - 1, 1))
		var sway := sin(_time * 2.0 + k) * 1.5
		var tip := Vector2(x + sway, g - 15)
		draw_line(Vector2(x, g - 6), tip, Color(0.35, 0.6, 0.25), 2.0)
		draw_circle(tip + Vector2(-2, 2), 2.5, Color(0.5, 0.78, 0.35))
		draw_circle(tip + Vector2(2, 3), 2.0, Color(0.45, 0.72, 0.3))
	for x in [cx - 31, cx + 31]:
		draw_line(Vector2(x, g), Vector2(x, g - 14), Color(0.45, 0.3, 0.18), 2.0)


func _draw_water_collector(cx: float, g: float) -> void:
	_poly([Vector2(cx - 11, g), Vector2(cx - 11, g - 26), Vector2(cx + 11, g - 26), Vector2(cx + 11, g)],
			Color(0.38, 0.47, 0.55))
	for y in [g - 8, g - 19]:
		draw_line(Vector2(cx - 11, y), Vector2(cx + 11, y), Color(0.27, 0.33, 0.4), 2.0)
	_poly([Vector2(cx - 20, g - 42), Vector2(cx + 20, g - 42), Vector2(cx + 4, g - 28), Vector2(cx - 4, g - 28)],
			Color(0.6, 0.6, 0.6))
	var drop := fmod(_time * 14.0, 14.0)
	draw_circle(Vector2(cx, g - 42 + drop), 2.0, Color(0.45, 0.72, 0.95, 1.0 - drop / 14.0))


func _draw_scrapyard(cx: float, g: float) -> void:
	_poly([Vector2(cx - 28, g), Vector2(cx - 16, g - 18), Vector2(cx - 4, g - 12), Vector2(cx + 6, g - 24),
			Vector2(cx + 16, g - 10), Vector2(cx + 20, g)], Color(0.5, 0.48, 0.46))
	draw_rect(Rect2(cx - 18, g - 10, 8, 5), Color(0.62, 0.33, 0.2))
	draw_rect(Rect2(cx + 2, g - 16, 6, 6), Color(0.58, 0.36, 0.24))
	draw_line(Vector2(cx + 24, g), Vector2(cx + 24, g - 36), Color(0.75, 0.55, 0.2), 3.0)
	draw_line(Vector2(cx + 24, g - 36), Vector2(cx + 4, g - 32), Color(0.75, 0.55, 0.2), 3.0)
	var swing := sin(_time * 1.5) * 2.0
	draw_line(Vector2(cx + 6, g - 32), Vector2(cx + 6 + swing, g - 24), Color(0.3, 0.3, 0.3), 1.0)


func _draw_woodpile(cx: float, g: float) -> void:
	var rows := [[-12.0, -4.0, 4.0, 12.0], [-8.0, 0.0, 8.0], [-4.0, 4.0]]
	for row_i in rows.size():
		for x: float in rows[row_i]:
			var c := Vector2(cx - 6 + x, g - 5 - row_i * 8.0)
			draw_circle(c, 4.5, Color(0.47, 0.3, 0.17))
			draw_circle(c, 2.0, Color(0.78, 0.6, 0.4))
	draw_rect(Rect2(cx + 16, g - 8, 12, 8), Color(0.42, 0.28, 0.17))
	draw_line(Vector2(cx + 22, g - 8), Vector2(cx + 28, g - 20), Color(0.5, 0.35, 0.2), 2.0)
	draw_rect(Rect2(cx + 25, g - 23, 7, 5), Color(0.7, 0.72, 0.75))


func _draw_empty_plot(cx: float, g: float, hovered: bool) -> void:
	var col := Color(0.62, 0.45, 0.28) if not hovered else Color(0.85, 0.6, 0.35)
	draw_line(Vector2(cx, g), Vector2(cx, g - 18), col.darkened(0.3), 3.0)
	draw_rect(Rect2(cx - 16, g - 30, 32, 13), col)
	draw_rect(Rect2(cx - 16, g - 30, 32, 13), COL_OUTLINE, false, 1.0)
	draw_line(Vector2(cx - 4, g - 23.5), Vector2(cx + 4, g - 23.5), COL_OUTLINE, 2.0)
	draw_line(Vector2(cx, g - 27.5), Vector2(cx, g - 19.5), COL_OUTLINE, 2.0)


func _draw_survivors(g: float) -> void:
	var rects := plot_rects()
	var per_plot := {}
	for s in GameState.survivors:
		var plot: int = s["job"] if rects.has(s["job"]) else 0
		var k: int = per_plot.get(plot, 0)
		per_plot[plot] = k + 1
		var cx := plot_center_x(plot)
		# 일꾼은 건물 양옆에, 쉬는 사람은 모닥불 둘레에 선다
		var side := 1.0 if k % 2 == 0 else -1.0
		var x := cx + side * (PLOT_W * 0.5 - 12.0 - (k / 2) * 9.0)
		var hs := absi(String(s["name"]).hash())
		var bob := absf(sin(_time * 3.0 + hs % 7)) * -1.5
		var shirt := Color.from_hsv(float(hs % 360) / 360.0, 0.45, 0.75)
		draw_line(Vector2(x - 1.5, g), Vector2(x - 1.5, g - 4 + bob), Color(0.2, 0.17, 0.15), 1.5)
		draw_line(Vector2(x + 1.5, g), Vector2(x + 1.5, g - 4 + bob), Color(0.2, 0.17, 0.15), 1.5)
		draw_rect(Rect2(x - 3, g - 11 + bob, 6, 7), shirt)
		draw_circle(Vector2(x, g - 14 + bob), 3.0, Color(0.93, 0.78, 0.62))
