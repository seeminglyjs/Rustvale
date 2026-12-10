class_name VillageView
extends Control
## 아이소메트릭 마을(땅 타일, 건물, 생존자)과 그 바깥의 숲을 그리고,
## 줌·이동, 건물 클릭, 드래그 앤 드롭 배치를 처리한다.
##
## 좌표는 두 가지다.
## - 세계 좌표: 칸 (0, 0) 의 위쪽 꼭짓점이 원점. 격자 규칙은 Defs 참고.
## - 화면 좌표: 이 컨트롤 안의 논리 픽셀. 화면 = _anchor() + (세계 - _cam) * _zoom.
## 그림은 res://assets/sprites 의 PNG. 물체 스프라이트는
## "이미지 아래쪽 가운데 = 차지하는 칸들의 맨 아래 꼭짓점"으로 맞춰져 있다.
##
## 그리기는 네 겹으로 나눈다. 뒤·앞 겹은 바뀔 때만 다시 그리고, 가운데 겹만 매 프레임 그린다.
## - _back:  땅 타일 + 바깥 숲(땅 뒤쪽과 옆쪽)
## - _main:  건물, 생존자, 땅 가장자리에 붙은 숲 (기준 y 순서로 섞어 그린다), 배치 미리보기
## - _front: 땅 앞쪽(아래쪽)의 숲
## - _overlay: 화면 좌표로 그리는 글자 (건물 이름)

signal building_clicked(id: int)
## 광장 위의 결정 말풍선을 눌렀다
signal decision_clicked
## 배치 모드가 시작되거나 끝났다 (창의 클릭 통과 영역을 다시 잡아야 한다)
signal placement_changed
## 줌이나 위치가 바뀌었다 (창의 클릭 통과 영역을 다시 잡아야 한다)
signal view_changed

const HALF_W := Defs.TILE_W / 2
const HALF_H := Defs.TILE_H / 2
## 줌 1 일 때 땅의 가운데가 놓이는 높이 (컨트롤 아래쪽에서부터)
const ANCHOR_FROM_BOTTOM := 104.0
## 사람 그림(키 24px)은 세계 그림보다 촘촘하다. 세계 단위로는 PERSON_SCALE 배로 그리고,
## 대신 기본 배율을 그만큼 키워서(1.5) 기본 화면에서 사람이 픽셀 그대로 보이게 한다.
## 사람 키는 세계 단위로 16px쯤: 나무의 1/3, 집의 1/5쯤이다.
const PERSON_SCALE := 2.0 / 3.0
const ZOOM_STEPS: Array[float] = [0.75, 1.125, 1.5, 2.25, 3.0, 4.5]
const DEFAULT_ZOOM_INDEX := 2
## 끌어 놓기·화면 끌기로 볼 최소 이동 거리
const DRAG_THRESHOLD := 12.0
const PAN_THRESHOLD := 5.0
const FIRE_FRAMES := 30
const FIRE_FPS := 10.0
const SMOKE_PUFFS := 7
## 사람 시트: 32x32 칸이 가로 10칸(서기 2, 걷기 4, 작업 4), 세로 4줄(앞·뒤·오른쪽·왼쪽).
const PERSON_SIZE := Vector2(32, 32)
const PERSON_FEET := Vector2(16, 30)
const FACE_FRONT := 0
const FACE_BACK := 1
const FACE_RIGHT := 2
const FACE_LEFT := 3
const WORK_FPS := 6.0
const WORK_SLOTS := 7  # 작업 4장 뒤에 숨 고르는 3칸
const WORK_HIT_FRAME := 1
const WALK_SPEED := 22.0      # 나무꾼·광부가 다음 일감으로 걸어가는 빠르기 (px/초)
const NURSERY_SPOTS: Array[Vector2] = [Vector2(-19, -17), Vector2(-9, -22), Vector2(-14, -10)]   # 식림지에서 나무가 서는 자리 (건물 아래 꼭짓점에서)
const NURSERY_TREE_SCALE := 0.42   # 밭(묘목, 울타리, 시렁)이 가려지지 않게 작게, 왼쪽 뒤 가장자리에 모아 세운다
const HAUL_SPEED := 15.0      # 짐 나르는 사람이 걷는 빠르기 (px/초)
const NIGHT_LIT: Array[String] = ["campfire", "shelter", "scrapyard", "lamp"]   # 밤 불빛 그림(<이름>_lights)이 있는 건물
const WATER_SEARCH := 18      # 난로에서 이만큼 떨어진 칸까지 물가를 찾는다
## 임펙트(pixelfx): 장 수, 한 장 크기, 기준점
const FX := {
	"fx_spark": {"frames": 8, "size": Vector2(68, 40), "pivot": Vector2(22, 32), "fps": 15.0},
	"fx_thud": {"frames": 14, "size": Vector2(64, 44), "pivot": Vector2(32, 36), "fps": 15.0},
	"fx_poof": {"frames": 14, "size": Vector2(56, 46), "pivot": Vector2(28, 40), "fps": 10.0},
}
const HAIR_COLORS: Array[Color] = [Color(0.3, 0.2, 0.15), Color(0.16, 0.14, 0.14), Color(0.62, 0.42, 0.22),
		Color(0.85, 0.78, 0.7), Color(0.72, 0.3, 0.18)]
## 땅 가장자리에서 이 거리 안의 숲은 건물과 겹칠 수 있어 가운데 겹에서 순서를 맞춰 그린다
const EDGE_RANGE := 4.0

const COL_OK := Color(0.55, 0.9, 0.45, 0.5)
const COL_BAD := Color(0.95, 0.35, 0.3, 0.5)
const COL_LABEL := Color(0.97, 0.93, 0.85)
const COL_OUTLINE := Color(0.08, 0.06, 0.05)

var _textures := {}
var _hovered := -1
var _time := 0.0
var _falls: Array[Dictionary] = []   # 쓰러지는 나무 {tex, at, base, start, dir}
var _dust: Array[Dictionary] = []    # 나무가 쓰러진 자리의 흙먼지 {pos, start}
var _hit_time := {}                  # 건물 id → 마지막으로 연장에 맞은 때
var _work_on := {}                   # 건물 id → { left: 일하는 사람이 왼쪽에 섰는지, p: 얼마나 베었는지(0~1) }
const HIT_SHAKE := 0.22
var _fx: Array[Dictionary] = []      # 지금 재생 중인 임펙트 {name, pos, start}
var _hit_cycle := {}                 # 생존자 이름 → 마지막으로 임펙트를 낸 작업 회차
var _haulers := {}                   # 일자리 없는 일꾼 이름 → 나르는 상태 {phase, pos, to, wait, carry, next, trip, dir}
var _shore := {}                     # 난로 칸 → 가장 가까운 물가 (없으면 Vector2.INF)
var _trek_paths := {}                # "목적지:out|in" → {at, path}: 원정대가 드나드는 길
var _nursery_seen := 0               # 지난번에 본 식림지 나무 수 (줄면 쓰러지는 모습을 낸다)
var _walkers := {}                   # 나무꾼·광부 이름 → {pos, t}: 다음 나무·바위·굴까지 걸어가는 중인 자리
var _bubble_shown := false           # 결정 말풍선이 떠 있는지 (바뀌면 클릭 받는 영역을 다시 잰다)
var _used_top := {}                  # 그림 → 실제로 칠해진 맨 윗줄 (그림 위쪽의 빈 여백을 건너뛴다)
var _gather_seen := {}               # "tree"/"rock" → {id, pos}: 사라지면 그 자리에 먼지를 낸다

var _back: Node2D
## 땅과 바깥 숲(_back)은 거의 바뀌지 않는데 그림이 수천 장이라, 매 장면 그리면 느리다.
## 따로 둔 그림판(_back_port)에 한 번만 그려 두고, 화면에는 그 한 장(_back_view)만 보여 준다.
var _back_port: SubViewport
var _back_view: Sprite2D
var _calm_ticks := 0
var _back_key := -1   # 그려 둔 땅이 어떤 상태의 것인지 (달라지면 다시 그린다)
var _main: Node2D
var _front: Node2D
var _overlay: Node2D

var _zoom_index := DEFAULT_ZOOM_INDEX
var _zoom := ZOOM_STEPS[DEFAULT_ZOOM_INDEX]
var _cam := Vector2.ZERO

# 숲 캐시 (모닥불 레벨이 바뀌면 다시 만든다)
var _wild_level := -1
var _wild_tiles: Array[Dictionary] = []   # { pos, tex, mod }
var _wild_blobs: Array[Dictionary] = []   # 타일 위 얼룩 (흙 자리, 짙은 풀)
var _wild_tufts: Array[Dictionary] = []   # 풀 뭉치, 돌멩이
var _ponds: Array[Dictionary] = []        # 연못 그림 { tex, pos, mod }
var _wild_back: Array[Dictionary] = []    # { y, pos, tex, mod }  기준 y 순서
var _wild_edge: Array[Dictionary] = []
var _wild_front: Array[Dictionary] = []

# 화면 끌기
var _press_pos := Vector2.ZERO
var _pressed := false
var _panning := false

# 배치 모드: 새로 짓기(_place_move < 0) 또는 옮기기
var _place_type := ""
var _place_move := -1
var _place_start := Vector2.ZERO
var _place_dragged := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_back_port = SubViewport.new()
	_back_port.transparent_bg = true
	_back_port.disable_3d = true
	_back_port.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_back_port.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_back_port)
	_back = Node2D.new()
	_back.draw.connect(_draw_back)
	_back_port.add_child(_back)
	_back_view = Sprite2D.new()
	_back_view.centered = false
	_back_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_back_view.texture = _back_port.get_texture()
	var premult := CanvasItemMaterial.new()   # 그림판의 그림은 투명도가 이미 곱해져 있다: 그대로 겹쳐야 가장자리가 어두워지지 않는다
	premult.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_back_view.material = premult
	add_child(_back_view)
	_main = _add_layer(_draw_main)
	_front = _add_layer(_draw_front)
	_overlay = _add_layer(_draw_overlay)
	_cam = _home()
	resized.connect(_apply_view)
	GameState.changed.connect(_on_state_changed)
	_apply_view()
	_bake_back()


## 그리는 층은 Node2D 로 둔다. 크기 없는 Control 은 위치가 화면 밖(음수)으로 나가면 통째로 그려지지 않는다.
func _add_layer(draw_func: Callable) -> Node2D:
	var layer := Node2D.new()
	layer.draw.connect(draw_func)
	add_child(layer)
	return layer


func _process(delta: float) -> void:
	_time += delta
	_tick_haulers(delta)
	# 밤에는 땅과 건물을 푸르스름하게 어둡게 한다 (글자와 비는 그대로)
	var tint := Color.WHITE.lerp(Color(0.46, 0.52, 0.78), GameState.darkness())
	_back_view.modulate = tint
	_main.modulate = tint
	_front.modulate = tint
	_main.queue_redraw()
	_overlay.queue_redraw()


func _on_state_changed() -> void:
	var grew := GameState.campfire_level() != _wild_level   # 땅을 다시 그리면 _wild_level 이 맞춰지므로 먼저 본다
	_calm_ticks += 1
	if _bubble_shown != (GameState.waiting_count() > 0):
		_bubble_shown = GameState.waiting_count() > 0
		_rects_stale = true
	if _bake_back() or _calm_ticks >= 10:  # 길을 깔거나 땅이 넓어졌을 수 있다. 건물이 그대로면 정렬과 영역도 그대로 둔다
		# 그림만 바뀌는 일(폐건물을 치우는 단계 등)도 있으니 열 번에 한 번은 그냥 다시 잰다
		_calm_ticks = 0
		_sorted_stale = true
		_rects_stale = true
	if grew:
		_front.queue_redraw()
		view_changed.emit()


func _tex(sprite: String) -> Texture2D:
	if not _textures.has(sprite):
		_textures[sprite] = load("res://assets/sprites/%s.png" % sprite)
	return _textures[sprite]


func building_texture(type: String, level: int) -> Texture2D:
	return _tex(Defs.sprite_name(type, level))


# --- 줌과 위치 ---------------------------------------------------------------

func _anchor() -> Vector2:
	return Vector2(roundf(size.x * 0.5), size.y - ANCHOR_FROM_BOTTOM)


## 처음 보는 자리: 모닥불이 있는 땅 한가운데
func _home() -> Vector2:
	return Vector2(0, Defs.LAND_CENTER_V * HALF_H + HALF_H * 0.5)


func _to_screen(world: Vector2) -> Vector2:
	return _anchor() + (world - _cam) * _zoom


func _to_world(screen: Vector2) -> Vector2:
	return (screen - _anchor()) / _zoom + _cam


func _rect_to_screen(r: Rect2) -> Rect2:
	return Rect2(_to_screen(r.position), r.size * _zoom)


func get_zoom() -> float:
	return _zoom


## 줌을 한 단계 바꾼다 (steps > 0 이면 확대). pivot(화면 좌표) 아래의 지점이 그대로 있도록 위치를 맞춘다.
func zoom_by(steps: int, pivot: Vector2) -> void:
	var index := clampi(_zoom_index + steps, 0, ZOOM_STEPS.size() - 1)
	if index == _zoom_index:
		return
	var world := _to_world(pivot)
	_zoom_index = index
	_zoom = ZOOM_STEPS[index]
	_cam = world - (pivot - _anchor()) / _zoom
	_apply_view()


func reset_view() -> void:
	_zoom_index = DEFAULT_ZOOM_INDEX
	_zoom = ZOOM_STEPS[_zoom_index]
	_cam = _home()
	_apply_view()


func _apply_view() -> void:
	# 땅과 둘레 숲 밖으로는 나가지 않는다
	var bounds := _content_world_rect()
	_cam = _cam.clamp(bounds.position, bounds.end)
	var offset := (_anchor() - _cam * _zoom).round()
	for layer: Node2D in [_back_view, _main, _front]:
		layer.position = offset
		layer.scale = Vector2(_zoom, _zoom)
	_rects_stale = true
	view_changed.emit()


# --- 좌표 (세계) --------------------------------------------------------------

## 칸의 위쪽 꼭짓점 (세계 좌표)
func _cell_world(cell: Vector2i) -> Vector2:
	return Vector2((cell.x - cell.y) * HALF_W, (cell.x + cell.y) * HALF_H)


## 화면 좌표 p 아래의 칸
func cell_at(p: Vector2) -> Vector2i:
	var q := _to_world(p)
	var a := q.x / HALF_W
	var b := q.y / HALF_H
	return Vector2i(floori((a + b) * 0.5), floori((b - a) * 0.5))


## 칸의 가운데 (화면 좌표)
func cell_center(cell: Vector2i) -> Vector2:
	return _to_screen(_cell_world(cell) + Vector2(0, HALF_H))


## 건물이 차지하는 칸들의 맨 아래 꼭짓점 (스프라이트 기준점)
func _base_point(cell: Vector2i, n: int) -> Vector2:
	return _cell_world(cell + Vector2i(n - 1, n - 1)) + Vector2(0, Defs.TILE_H)


func _building_base(b: Dictionary) -> Vector2:
	return _base_point(Vector2i(b["x"], b["y"]), Defs.building_size(b["type"]))


func _building_tex(b: Dictionary) -> Texture2D:
	var type: String = b["type"]
	var cell := Vector2i(b["x"], b["y"])
	if type == "gate":
		# 울이 이어지는 방향으로 선다: 양옆(x)에 벽이 없고 위아래(y)에 있으면 돌려 세운다
		var along_x := _fence_at(cell + Vector2i(1, 0)) or _fence_at(cell + Vector2i(-1, 0))
		var along_y := _fence_at(cell + Vector2i(0, 1)) or _fence_at(cell + Vector2i(0, -1))
		var gate_name := Defs.sprite_name("gate", int(b["level"])).trim_suffix("_x")
		return _tex(gate_name + ("_y" if along_y and not along_x else "_x"))
	if type == "ruin":
		return _tex("ruin_%d" % (1 + Defs.cell_hash(cell) % 2))
	if type == "rock":
		return _tex("rock_%d" % (Defs.cell_hash(cell) % 3))   # 바위는 자리마다 모양이 다르다
	if type == "cave" and int(b["level"]) < 2 and Defs.cell_hash(cell) % 2 == 1:
		return _tex("cave_1")
	if type == "tree" and Defs.cell_hash(cell) % 3 == 0:
		return _tex("tree_dry")
	if type == "campfire" and not GameState.fire_lit:
		return _tex("plaza_%d_off" % Defs.plaza_stage(int(b["level"])))
	return building_texture(type, b["level"])


func _sprite_rect(b: Dictionary) -> Rect2:
	var tex := _building_tex(b)
	var base := _building_base(b)
	return Rect2(base - Vector2(tex.get_width() * 0.5, tex.get_height()), tex.get_size())


func _land_world_rect() -> Rect2:
	var level := GameState.campfire_level()
	var half := (Defs.land_half_width(level) + 1) * HALF_W
	var rows := Defs.land_rows(level)
	return Rect2(-half, rows.x * HALF_H, half * 2.0, (rows.y - rows.x + 1) * HALF_H)


## 땅과 둘레 숲을 합친 범위 (세계 좌표)
func _content_world_rect() -> Rect2:
	return _land_world_rect().grow(Defs.WILD_RANGE * HALF_W)


## 화면에서 무언가 그려지는 사각형들 (클릭 통과 영역 계산용). 땅과 숲, 그 위로 솟은 건물 그림.
var _rects: Array[Rect2] = []
var _rects_stale := true


func content_rects() -> Array[Rect2]:
	if not _rects_stale:
		return _rects   # 화면을 움직이거나 마을이 바뀌기 전에는 그대로다 (건물마다 다시 재지 않는다)
	_rects_stale = false
	var view := Rect2(Vector2.ZERO, size)
	var out: Array[Rect2] = []
	_rects = out
	var content := _rect_to_screen(_content_world_rect().grow(-3.0 * HALF_W)).intersection(view)
	if content.has_area():
		out.append(content)
	for id: int in GameState.buildings:
		var b: Dictionary = GameState.buildings[id]
		if not Defs.BUILDINGS[b["type"]].get("flat", false):
			var r := _rect_to_screen(_sprite_rect(b)).intersection(view)
			if r.has_area():
				out.append(r)
	var bubble := bubble_rect().grow(4.0).intersection(view)
	if bubble.has_area():
		out.append(bubble)
	return out


## 결정할 일이나 확인할 원정 결과가 있을 때 광장 위에 뜨는 말풍선의 자리 (화면 좌표). 없으면 빈 사각형.
func bubble_rect() -> Rect2:
	if GameState.waiting_count() == 0:
		return Rect2()
	var b: Dictionary = GameState.buildings[0]
	var tex := _building_tex(b)
	if not _used_top.has(tex):
		_used_top[tex] = tex.get_image().get_used_rect().position.y
	var r := _sprite_rect(b)
	var top := _to_screen(Vector2(r.get_center().x, r.position.y + float(_used_top[tex])))
	return Rect2(roundf(top.x - 13.0), maxf(roundf(top.y - 30.0), 4.0), 26.0, 20.0)


## 패널을 띄울 기준 x (화면 좌표)
func building_anchor_x(id: int) -> float:
	return _to_screen(_building_base(GameState.buildings[id])).x


func _building_at_point(p: Vector2) -> int:
	# 앞에 그려진 건물부터: 그림 사각형 안이면 그 건물
	var w := _to_world(p)
	var best := -1
	var best_y := -INF
	for id: int in GameState.buildings:
		var b: Dictionary = GameState.buildings[id]
		if Defs.BUILDINGS[b["type"]].get("flat", false):
			continue
		var base := _building_base(b)
		if _sprite_rect(b).grow_individual(-4, -2, -4, 0).has_point(w) and base.y > best_y:
			best = id
			best_y = base.y
	if best >= 0:
		return best
	return GameState.building_at(cell_at(p))


# --- 배치 모드 ---------------------------------------------------------------

func is_placing() -> bool:
	return _place_type != ""


## 건물 배치를 시작한다. 건축 메뉴에서 누른 채 끌고 와서 놓거나, 눌러서 고른 뒤 땅을 눌러 놓는다.
## move_id 가 있으면 이미 있는 건물을 옮긴다. 오른쪽 클릭이나 Esc 로 그만둔다.
func begin_placement(type: String, move_id := -1) -> void:
	_place_type = type
	_place_move = move_id
	_place_start = get_local_mouse_position()
	_place_dragged = false
	_hovered = -1
	_pressed = false
	_panning = false
	placement_changed.emit()


func cancel_placement() -> void:
	if _place_type == "":
		return
	_place_type = ""
	_place_move = -1
	placement_changed.emit()


func _placement_cell() -> Vector2i:
	var n := Defs.building_size(_place_type)
	return cell_at(get_local_mouse_position()) - Vector2i(n / 2, n / 2)


func _input(event: InputEvent) -> void:
	if _place_type == "":
		return
	if event is InputEventMouseMotion:
		if get_local_mouse_position().distance_to(_place_start) > DRAG_THRESHOLD:
			_place_dragged = true
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			return  # 놓을 자리를 찾는 동안에도 줌은 된다
		get_viewport().set_input_as_handled()
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			cancel_placement()
		elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_drop()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		cancel_placement()


func _drop() -> void:
	var dragged := _place_dragged
	_place_dragged = true  # 다음부터는 땅 밖을 누르면 그만둔다
	if not GameState.is_land(cell_at(get_local_mouse_position())):
		if dragged:
			cancel_placement()
		return  # 메뉴에서 눌러 고르기만 한 경우: 계속 들고 있는다
	var cell := _placement_cell()
	if _place_move >= 0:
		if GameState.move(_place_move, cell):
			cancel_placement()
		return
	if GameState.build(_place_type, cell) < 0:
		if not GameState.can_afford(Defs.cost(_place_type, 0)):
			cancel_placement()
		return
	var again: bool = Defs.BUILDINGS[_place_type].get("repeat", false)
	if not again or not GameState.can_afford(Defs.cost(_place_type, 0)):
		cancel_placement()


# --- 입력 ------------------------------------------------------------------

## 휠: 줌. 빈 곳을 누른 채 끌기(또는 가운데 단추로 끌기): 화면 이동. 건물 클릭: 패널 열기.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					zoom_by(1, event.position)
				accept_event()
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					zoom_by(-1, event.position)
				accept_event()
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
				if _place_type != "":
					return
				if event.pressed:
					_pressed = true
					_panning = event.button_index == MOUSE_BUTTON_MIDDLE
					_press_pos = event.position
				elif _pressed:
					_pressed = false
					if not _panning and event.button_index == MOUSE_BUTTON_LEFT:
						var id := _building_at_point(event.position)
						if bubble_rect().grow(4.0).has_point(event.position):
							decision_clicked.emit()
						elif id >= 0:
							building_clicked.emit(id)
					_panning = false
				accept_event()
	elif event is InputEventMouseMotion:
		if _place_type != "":
			return
		if _pressed:
			if not _panning and event.position.distance_to(_press_pos) > PAN_THRESHOLD:
				_panning = true
			if _panning:
				_cam -= event.relative / _zoom
				_apply_view()
				mouse_default_cursor_shape = Control.CURSOR_MOVE
				return
		_hovered = _building_at_point(event.position)
		var on_bubble := bubble_rect().grow(4.0).has_point(event.position)
		if on_bubble:
			_hovered = -1
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hovered >= 0 or on_bubble else Control.CURSOR_ARROW


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hovered = -1


# --- 숲 (아직 개척하지 않은 땅) ------------------------------------------------

## 땅 바깥 WILD_RANGE 안의 칸들에 무엇을 그릴지 미리 정해 둔다. 멀수록 어둡고, 끝에서는 사라진다.
func _rebuild_wild() -> void:
	var level := GameState.campfire_level()
	_wild_level = level
	_wild_tiles.clear()
	_wild_blobs.clear()
	_wild_tufts.clear()
	_ponds.clear()
	var reach_cells := Defs.WILD_RANGE + Defs.land_half_width(level)
	var g := Defs.POND_GRID
	for gx in range(floori(-reach_cells * 1.0 / g) - 1, ceili((reach_cells + Defs.LAND_CENTER_V) * 1.0 / g) + 1):
		for gy in range(floori(-reach_cells * 1.0 / g) - 1, ceili((reach_cells + Defs.LAND_CENTER_V) * 1.0 / g) + 1):
			var pond := Defs.pond_at(Vector2i(gx, gy))
			if pond.is_empty():
				continue
			var d := Defs.wild_distance(Vector2i(pond["center"]), level)
			if d > Defs.WILD_RANGE + 2:
				continue
			var sprite := _pond_sprite(Vector2i(gx, gy))
			_ponds.append({"tex": sprite["tex"], "pos": sprite["pos"], "mod": _wild_color(maxf(d, 0.0)) if d > 0.0 else Color.WHITE})
	var rows := Defs.land_rows(level)
	for k in range(floori((rows.x - Defs.WILD_RANGE * 2.0) / RIVER_CHUNK) - 1, ceili((rows.y + Defs.WILD_RANGE * 2.0) / RIVER_CHUNK) + 1):
		var river := _river_sprite(k, level)
		_ponds.append({"tex": river["tex"], "pos": river["pos"], "mod": Color.WHITE})
	_wild_back.clear()
	_wild_edge.clear()
	_wild_front.clear()
	var half := Defs.land_half_width(level)
	var reach := Defs.WILD_RANGE
	for v in range(rows.x - reach * 2, rows.y + reach * 2):
		for u in range(-half - reach, half + reach + 1):
			if posmod(u + v, 2) == 1:
				continue
			var cell := Vector2i((u + v) / 2, (v - u) / 2)
			var d := Defs.wild_distance(cell, level)
			if d <= 0.0 or d > reach:
				continue
			var mod := _wild_color(d)
			var top := _cell_world(cell)
			_wild_tiles.append({"pos": top - Vector2(HALF_W, 0), "tex": _grass_tex(cell), "mod": mod})
			var blob := _cell_blob(cell)
			if not blob.is_empty():
				blob["mod"] = mod
				_wild_blobs.append(blob)
			for tuft in _cell_tufts(cell):
				tuft["mod"] = mod
				_wild_tufts.append(tuft)
			var type := Defs.wild_object(cell)
			if type == "":
				continue
			var n := Defs.building_size(type)
			if n > 1 and not _all_wild(cell, n, level):
				continue  # 땅에 걸친 폐건물은 그리지 않는다 (땅이 더 넓어지면 온전히 나타난다)
			var b := {"type": type, "level": 1, "x": cell.x, "y": cell.y}
			var r := _sprite_rect(b)
			var item := {"y": _building_base(b).y - n * HALF_H, "pos": r.position, "tex": _building_tex(b), "mod": mod}
			if v >= rows.y:
				_wild_front.append(item)
			elif d <= EDGE_RANGE and v >= rows.x:
				_wild_edge.append(item)
			else:
				_wild_back.append(item)
	var by_y := func(a: Dictionary, b: Dictionary) -> bool: return a["y"] < b["y"]
	_wild_back.sort_custom(by_y)
	_wild_edge.sort_custom(by_y)
	_wild_front.sort_custom(by_y)


func _all_wild(cell: Vector2i, n: int, level: int) -> bool:
	for dx in n:
		for dy in n:
			if Defs.is_land_at(cell + Vector2i(dx, dy), level):
				return false
	return true


func _wild_color(d: float) -> Color:
	var t := clampf(d / Defs.WILD_RANGE, 0.0, 1.0)
	var bright := lerpf(0.8, 0.1, smoothstep(0.0, 0.85, t))
	return Color(bright * 0.92, bright, bright * 1.06, 1.0 - smoothstep(0.6, 1.0, t))


# --- 그리기 ----------------------------------------------------------------

## 땅을 그림판에 다시 그려 둔다. 땅에 영향을 주는 것(마을 등급, 건물의 종류와 자리)이 그대로면 아무것도 하지 않는다.
func _bake_back() -> bool:
	var state: Array[int] = [GameState.campfire_level()]
	for id: int in GameState.buildings:
		var b: Dictionary = GameState.buildings[id]
		state.append(hash(b["type"]))
		state.append((int(b["x"]) * 4096 + int(b["y"])) * 16 + int(b.get("level", 1)))   # 단계가 오르면 그림 크기가 달라진다
	var key := hash(state)
	if key == _back_key:
		return false
	_back_key = key
	if GameState.campfire_level() != _wild_level:
		_rebuild_wild()
	# 그림판은 땅과 둘레 숲을 다 담을 만큼만: 그려지는 것들의 자리를 모아 크기를 정한다
	var area := _content_world_rect()
	for list: Array[Dictionary] in [_wild_tiles, _wild_blobs, _ponds, _wild_tufts, _wild_back]:
		for t in list:
			area = area.merge(Rect2(t["pos"], (t["tex"] as Texture2D).get_size()))
	area = Rect2(area.position.floor(), area.size.ceil() + Vector2.ONE)
	_back_port.size = Vector2i(area.size)
	_back.position = -area.position
	_back_view.offset = area.position
	_back.queue_redraw()
	_back_port.render_target_update_mode = SubViewport.UPDATE_ONCE
	return true


func _draw_back() -> void:
	if GameState.campfire_level() != _wild_level:
		_rebuild_wild()
	for list: Array[Dictionary] in [_wild_tiles, _wild_blobs]:
		for t in list:
			_back.draw_texture(t["tex"], t["pos"], t["mod"])
	_draw_ground()
	for p in _ponds:  # 물은 풀과 흙 위에, 물풀과 나무보다는 아래에
		_back.draw_texture(p["tex"], p["pos"], p["mod"])
	for t in _wild_tufts:
		_back.draw_texture(t["tex"], t["pos"], t["mod"])
	_draw_ground_tufts()
	for w in _wild_back:
		_back.draw_texture(w["tex"], w["pos"], w["mod"])


func _draw_front() -> void:
	if GameState.campfire_level() != _wild_level:
		_rebuild_wild()
	for w in _wild_front:
		_front.draw_texture(w["tex"], w["pos"], w["mod"])


# 땅은 풀 타일(변형 4종) 위에 얼룩과 작은 덧그림을 칸마다 정해진 대로 흩뿌려, 같은 무늬가 반복돼 보이지 않게 한다.

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


func _grass_tex(cell: Vector2i) -> Texture2D:
	return _tex("tile_grass_%d" % (Defs.cell_hash(cell) % 4))


func _near_shore(cell: Vector2i) -> bool:
	for n in NEIGHBORS:
		if Defs.is_water(cell + n) != Defs.is_water(cell):
			return true
	return false


## 그 칸에 깔리는 얼룩: 흙이 드러난 자리, 짙은 풀, 밝은 풀. 없으면 빈 Dictionary.
func _cell_blob(cell: Vector2i) -> Dictionary:
	if Defs.is_water(cell) or _near_shore(cell):
		return {}  # 얼룩이 물 위로 번지지 않게
	var h := Defs.cell_hash(cell + Vector2i(31, 7))
	var r := h % 100
	var sprite := ""
	if r < 9:
		sprite = "decal_dirt_%d" % ((h / 100) % 3)
	elif r < 30:
		sprite = "decal_shade_%d" % ((h / 100) % 3)
	elif r < 37:
		sprite = "decal_light_0"
	if sprite == "":
		return {}
	var tex := _tex(sprite)
	var center := _cell_world(cell) + Vector2(((h / 1000) % 9) - 4, HALF_H)
	return {"tex": tex, "pos": (center - tex.get_size() * 0.5).round()}


## 그 칸에 놓이는 작은 덧그림들: 풀 뭉치가 대부분이고 가끔 꽃, 돌멩이, 나뭇조각.
func _cell_tufts(cell: Vector2i) -> Array[Dictionary]:
	const PICK: Array[int] = [0, 1, 2, 3, 0, 1, 2, 4, 5, 6, 3, 7]
	var out: Array[Dictionary] = []
	var h := Defs.cell_hash(cell + Vector2i(5, 91))
	if not Defs.is_water(cell) and _near_shore(cell):
		return out  # 물가에 걸친 칸에는 풀 뭉치를 두지 않는다 (물 위에 뜰 수 있다)
	if Defs.is_water(cell):
		# 물 위: 연잎, 부들, 물풀이 대부분이고 가끔 버려진 타이어·쓰레기 봉지·그루터기
		const WATER_PICK: Array[int] = [0, 1, 0, 2, 3, 1, 4, 0, 2, 5, 3, 6, 1, 7]
		if h % 5 < 2:
			return out
		if Defs.river_depth(Vector2(cell) + Vector2(0.5, 0.5)) > 0.6:
			return out  # 강 한가운데는 물살이 있어 아무것도 떠 있지 않다
		var pick := WATER_PICK[(h >> 5) % WATER_PICK.size()]
		if pick >= 5 and (h >> 11) % 3 != 0:  # 잡동사니는 드물게
			pick = 0
		var wtex := _tex("decal_water_%d" % pick)
		var at := _cell_world(cell) + Vector2(((h >> 14) % 13) - 6, HALF_H + ((h >> 18) % 5) - 2)
		out.append({"tex": wtex, "pos": (at - Vector2(wtex.get_width() * 0.5, wtex.get_height() - 3)).round()})
		return out
	for i in h % 3:
		var k := h >> (3 + i * 9)
		var tex := _tex("decal_tuft_%d" % PICK[k % PICK.size()])
		var offset := Vector2(((k >> 4) % 21) - 10, ((k >> 9) % 7) - 3)
		out.append({"tex": tex, "pos": _cell_world(cell) + Vector2(0, HALF_H) + offset - Vector2(4, 7)})
	return out


func _draw_ground() -> void:
	var gs := GameState
	var level := gs.campfire_level()
	var half := Defs.land_half_width(level)
	var rows := Defs.land_rows(level)
	var fire: Dictionary = gs.buildings[0]
	var fire_c := Vector2(fire["x"] + 1.0, fire["y"] + 1.0)   # 3x3 칸의 가운데 칸
	var cells: Array[Vector2i] = []
	for v in range(rows.x, rows.y):
		for u in range(-half, half + 1):
			if posmod(u + v, 2) == 0:
				cells.append(Vector2i((u + v) / 2, (v - u) / 2))

	for cell in cells:
		_back.draw_texture(_grass_tex(cell), _cell_world(cell) - Vector2(HALF_W, 0))
	for cell in cells:
		var blob := _cell_blob(cell)
		if not blob.is_empty():
			_back.draw_texture(blob["tex"], blob["pos"])

	# 사람이 쓰는 건물 둘레는 밟혀서 흙이 드러난다
	for id: int in gs.buildings:
		var b: Dictionary = gs.buildings[id]
		var def: Dictionary = Defs.BUILDINGS[b["type"]]
		if id != 0 and (not def.get("buildable", false) or def.get("flat", false) or int(def["size"]) < 2):
			continue
		var n := int(def["size"])
		for dx in range(-1, n + 1):
			for dy in range(-1, n + 1):
				var c := Vector2i(int(b["x"]) + dx, int(b["y"]) + dy)
				var corner := (dx == -1 or dx == n) and (dy == -1 or dy == n)
				if corner or not gs.is_land(c):
					continue
				var tex := _tex("decal_dirt_%d" % (Defs.cell_hash(c) % 3))
				_back.draw_texture(tex, (_cell_world(c) + Vector2(0, HALF_H) - tex.get_size() * 0.5).round())

	var path := _tex("tile_path")
	for cell in cells:
		var id := gs.building_at(cell)
		if id >= 0 and Defs.BUILDINGS[gs.buildings[id]["type"]].get("flat", false):
			_back.draw_texture(path, _cell_world(cell) - Vector2(HALF_W, 0))


## 마을 땅의 풀 뭉치와 물 위 덧그림 (연못 그림 위에 그려야 한다)
func _draw_ground_tufts() -> void:
	var gs := GameState
	var level := gs.campfire_level()
	var half := Defs.land_half_width(level)
	var rows := Defs.land_rows(level)
	var fire: Dictionary = gs.buildings[0]
	var fire_c := Vector2(fire["x"] + 1.0, fire["y"] + 1.0)
	for v in range(rows.x, rows.y):
		for u in range(-half, half + 1):
			if posmod(u + v, 2) == 1:
				continue
			var cell := Vector2i((u + v) / 2, (v - u) / 2)
			if gs.building_at(cell) < 0 and Vector2(cell).distance_to(fire_c) > 2.2:
				for tuft in _cell_tufts(cell):
					_back.draw_texture(tuft["tex"], tuft["pos"])


# --- 연못 그림 ---------------------------------------------------------------
# 연못은 타일이 아니라 연못마다 한 장의 그림으로 만든다. 물가가 칸 모양대로 각지지 않고 픽셀 단위로 굽이친다.

const WATER_DEEP := [Color8(18, 44, 50), Color8(24, 58, 62)]
const WATER_MID := Color8(32, 72, 74)
const WATER_LINE := Color8(70, 118, 112)
const ALGAE := [Color8(52, 92, 60), Color8(78, 120, 62), Color8(112, 150, 70)]
const BANK := [Color8(30, 42, 28), Color8(44, 60, 36)]
static var _pond_textures := {}
static var _pond_noise: FastNoiseLite


## 구역 grid 의 연못 그림 { tex, pos(월드 좌표 왼쪽 위) }. 한 번 만들면 계속 쓴다.
func _pond_sprite(grid: Vector2i) -> Dictionary:
	if _pond_textures.has(grid):
		return _pond_textures[grid]
	var pond := Defs.pond_at(grid)
	if _pond_noise == null:
		_pond_noise = FastNoiseLite.new()
		_pond_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		_pond_noise.frequency = 0.09
	var c: Vector2 = pond["center"]
	var reach: float = float(pond["radius"]) * 1.4 + 0.6
	var center_w := Vector2((c.x - c.y) * HALF_W, (c.x + c.y) * HALF_H)
	var w := int(reach * 2.0 * Defs.TILE_W)
	var h := int(reach * 2.0 * Defs.TILE_H)
	var origin := (center_w - Vector2(w, h) * 0.5).round()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for py in h:
		for px in w:
			var wx := origin.x + px + 0.5
			var wy := origin.y + py + 0.5
			var p := Vector2(wx / Defs.TILE_W + wy / Defs.TILE_H, wy / Defs.TILE_H - wx / Defs.TILE_W)
			var col := _water_pixel(Defs.pond_depth(pond, p), _pond_noise.get_noise_2d(wx, wy * 2.0), px, py)
			if col.a <= 0.0:
				continue
			img.set_pixel(px, py, col)
	var out := {"tex": ImageTexture.create_from_image(img), "pos": origin}
	_pond_textures[grid] = out
	return out


## 물 그림의 한 점 색. d 는 물 안쪽으로 들어온 깊이(칸), n 은 잡음(-1 ~ 1). 그리지 않는 점은 투명.
func _water_pixel(d: float, n: float, px: int, py: int) -> Color:
	if d < -0.2:
		return Color(0, 0, 0, 0)
	var checker := (px + py) % 2 == 0
	d += n * 0.1
	var col: Color
	if d < -0.07:
		col = BANK[1] if checker and n > 0.0 else BANK[0]  # 물가 둑의 그늘
		if d < -0.14 and checker:
			return Color(0, 0, 0, 0)
	elif d < 0.0:
		col = BANK[0]
	elif d < 0.09:
		col = WATER_LINE if n > -0.35 else WATER_MID  # 물가의 밝은 물결선 (군데군데 끊긴다)
	elif d < 0.85:
		# 얕은 물: 물풀 얼룩이 한 칸 걸러 찍혀 물과 섞인다
		var k := n + (0.85 - d) * 0.9
		if k > 0.75:
			col = ALGAE[1] if checker else ALGAE[0]
			if k > 1.2 and (px * 7 + py * 13) % 11 == 0:
				col = ALGAE[2]
		elif k > 0.35:
			col = ALGAE[0] if checker else WATER_MID
		else:
			col = WATER_MID
	elif d < 1.1:
		col = WATER_MID if checker else WATER_DEEP[1]
	else:
		col = WATER_DEEP[0] if n < -0.15 else WATER_DEEP[1]
		if n > 0.55 and py % 3 == 0:
			col = WATER_MID  # 잔물결
	return col


const RIVER_CHUNK := 4   # 강 그림 한 토막의 세로 길이 (x + y 단위)
const RIVER_REACH := 6.5 # 강 한가운데(RIVER_U)에서 좌우로 그리는 폭 (x - y 단위)
static var _river_textures := {}


## 강 그림의 k 번째 토막 { tex, pos }. 숲 쪽은 멀수록 어두워지도록 색을 미리 입혀 둔다 (등급마다 다시 만든다).
func _river_sprite(k: int, level: int) -> Dictionary:
	var key := Vector2i(k, level)
	if _river_textures.has(key):
		return _river_textures[key]
	if _pond_noise == null:
		_pond_noise = FastNoiseLite.new()
		_pond_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		_pond_noise.frequency = 0.09
	var w := int(RIVER_REACH * 2.0 * HALF_W)
	var h := RIVER_CHUNK * HALF_H
	var origin := Vector2((Defs.RIVER_U - RIVER_REACH) * HALF_W, k * RIVER_CHUNK * HALF_H)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for py in h:
		for px in w:
			var wx := origin.x + px + 0.5
			var wy := origin.y + py + 0.5
			var p := Vector2(wx / Defs.TILE_W + wy / Defs.TILE_H, wy / Defs.TILE_H - wx / Defs.TILE_W)
			var d := Defs.river_depth(p)
			if d < -0.25:
				continue
			# 강물은 흐르는 쪽(아래)으로 길게 늘인 잡음을 써서 결이 세로로 선다
			# 깊이를 부풀려서 물풀 낀 얕은 물은 물가에만 남기고 가운데는 깊은 물길이 되게 한다.
			var col := _water_pixel(d * 1.7 if d > 0.0 else d, _pond_noise.get_noise_2d(wx * 1.6, wy * 0.7), int(origin.x) + px, int(origin.y) + py)
			if col.a <= 0.0:
				continue
			var wild := Defs.wild_distance(Vector2i(floori(p.x), floori(p.y)), level)
			img.set_pixel(px, py, col * _wild_color(wild) if wild > 0.0 else col)
	var out := {"tex": ImageTexture.create_from_image(img), "pos": origin}
	_river_textures[key] = out
	return out


const FLOW_STREAKS := 46


## 강 위를 떠내려가는 밝은 물결 줄기. 매 장면 다시 그려서 물이 흐르는 것처럼 보인다.
func _draw_river_flow() -> void:
	var level := GameState.campfire_level()
	var rows := Defs.land_rows(level)
	var v0 := float(rows.x - Defs.WILD_RANGE * 2)
	var span := float(rows.y - rows.x + Defs.WILD_RANGE * 4)
	for i in FLOW_STREAKS:
		var h := Defs.cell_hash(Vector2i(i * 7 + 3, 911))
		var lane := (float(h % 100) / 100.0 - 0.5) * 1.5            # 강 한가운데에서 벗어난 정도 (x - y 단위)
		var speed := 1.6 + float((h >> 8) % 60) / 60.0 - absf(lane)  # 가운데가 빠르다
		var t := fposmod(float((h >> 15) % 1000) / 1000.0 + _time * speed / span, 1.0)
		var v := v0 + t * span
		var length := 0.5 + float((h >> 4) % 5) * 0.12
		var a := Vector2((Defs.river_center(v) + lane) * HALF_W, v * HALF_H)
		var b := Vector2((Defs.river_center(v + length) + lane) * HALF_W, (v + length) * HALF_H)
		var cell := Vector2i(floori((a.x / HALF_W + v) * 0.5), floori((v - a.x / HALF_W) * 0.5))
		var wild := Defs.wild_distance(cell, level)
		if wild > Defs.WILD_RANGE:
			continue
		var col := WATER_LINE.lightened(0.18) * (_wild_color(wild) if wild > 0.0 else Color.WHITE)
		col.a *= 0.9 * sin(t * PI) ** 0.3 * (0.6 + 0.4 * sin(_time * 2.0 + i))
		_main.draw_line(a.round(), b.round(), col, 1.0)


const SPLASH_BLOCK := Vector2(30, 15)   # 이만한 땅마다 빗방울 하나가 번갈아 떨어진다
const SPLASH_SECONDS := 0.5


## 비 오는 날 땅과 물에 떨어지는 빗방울. 물에서는 동그란 물결이 퍼지고, 땅에서는 물방울이 튄다.
## 자리는 땅에 붙어 있어서(땅을 토막으로 나눠 토막마다 하나) 화면을 끌어도 따라 움직이지 않는다.
func _draw_rain_splashes() -> void:
	var view := Rect2((-_main.position) / _zoom, size / _zoom).intersection(_content_world_rect().grow(-3.0 * HALF_W))
	if not view.has_area():
		return
	var level := GameState.campfire_level()
	var bx0 := floori(view.position.x / SPLASH_BLOCK.x)
	var by0 := floori(view.position.y / SPLASH_BLOCK.y)
	var sparse := _zoom < 1.0   # 멀리 줄이면 토막이 많아진다: 절반만 쓴다 (작아서 티가 나지 않는다)
	for bx in range(bx0, floori(view.end.x / SPLASH_BLOCK.x) + 1):
		for by in range(by0, floori(view.end.y / SPLASH_BLOCK.y) + 1):
			if sparse and (bx + by) & 1 == 1:
				continue
			var h := Defs.cell_hash(Vector2i(bx * 3 + 811, by * 5 - 97))
			var period := 0.8 + float(h % 70) / 100.0
			var clock := _time + float((h >> 7) % 1000) / 1000.0 * period
			var t := fposmod(clock, period) / SPLASH_SECONDS
			if t >= 1.0:
				continue
			var h2 := Defs.cell_hash(Vector2i(bx * 7 + floori(clock / period) * 13, by * 11 + 5))   # 떨어질 때마다 자리가 바뀐다
			var at := (Vector2(bx, by) + Vector2(float(h2 % 97) / 97.0, float((h2 >> 8) % 89) / 89.0)) * SPLASH_BLOCK
			if not view.has_point(at):
				continue
			var p := Vector2((at.x / HALF_W + at.y / HALF_H) * 0.5, (at.y / HALF_H - at.x / HALF_W) * 0.5)
			var wild := Defs.wild_distance(Vector2i(p.floor()), level)
			if wild > Defs.WILD_RANGE:
				continue
			var shade: Color = (_wild_color(wild) if wild > 0.0 else Color.WHITE)
			var depth := Defs.water_depth(p)
			at = at.round()
			if depth > 0.25:
				# 물: 납작한 동그라미가 퍼지며 옅어진다 (두 겹)
				_main.draw_set_transform(at, 0.0, Vector2(1.0, 0.5))
				_main.draw_arc(Vector2.ZERO, 1.0 + t * 6.0, 0.0, TAU, 14, Color(0.84, 0.95, 1.0, 0.85 * (1.0 - t)) * shade, 1.0)
				if t > 0.35:
					_main.draw_arc(Vector2.ZERO, 0.5 + (t - 0.35) * 4.0, 0.0, TAU, 10, Color(0.84, 0.95, 1.0, 0.6 * (1.0 - t)) * shade, 1.0)
				_main.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			elif depth < -0.1:
				# 땅: 떨어진 자리에 점 하나, 좌우로 작은 물방울이 튀어 올랐다 떨어진다
				var col := Color(0.82, 0.92, 1.0, 0.8 * (1.0 - t * t)) * shade
				var hop := sin(t * PI) * 3.0
				_main.draw_rect(Rect2(at + Vector2(-1, 0), Vector2(2, 1)), col)
				_main.draw_rect(Rect2((at + Vector2(-1.0 - t * 3.0, -hop)).round(), Vector2.ONE), col)
				_main.draw_rect(Rect2((at + Vector2(1.0 + t * 3.0, -hop)).round(), Vector2.ONE), col)


var _sorted_buildings: Array[Dictionary] = []   # { y, id, base } 기준 y 순서. 땅에 까는 것(길)은 빠진다
var _sorted_stale := true


func _sort_buildings() -> void:
	_sorted_stale = false
	_sorted_buildings.clear()
	for id: int in GameState.buildings:
		var b: Dictionary = GameState.buildings[id]
		if Defs.BUILDINGS[b["type"]].get("flat", false):
			continue
		var base := _building_base(b)
		_sorted_buildings.append({"y": base.y - Defs.building_size(b["type"]) * HALF_H, "id": id, "base": base})
	_sorted_buildings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["y"] < b["y"])


func _draw_main() -> void:
	_draw_river_flow()
	if GameState.is_raining():
		_draw_rain_splashes()
	# 화면 아래쪽에 있는 것이 위에 그려지도록 기준 y 순서로 그린다.
	# 건물·생존자를 정렬한 뒤, 이미 정렬돼 있는 가장자리 숲과 번갈아 가며 그린다.
	# 화면에 보이지 않는 것은 건너뛴다 (그림은 아래 가운데가 기준이라 아래쪽과 좌우로 넉넉히 잡는다)
	var seen := Rect2((-_main.position) / _zoom, size / _zoom).grow_individual(140.0, 40.0, 140.0, 240.0)
	# 건물은 자리가 거의 바뀌지 않는다: 순서를 매겨 둔 목록(_sorted_buildings)을 쓰고, 움직이는 것(사람, 쓰러지는 나무)만 매번 정렬해 끼워 넣는다
	if _sorted_stale:
		_sort_buildings()
	var moving: Array[Dictionary] = []
	for s: Dictionary in _survivor_spots():
		moving.append({"y": s["pos"].y + float(s.get("sort", 0.0)), "survivor": s})
	# 쓰러지는 나무와 밑동도 서 있던 자리의 순서대로 그린다 (앞에 있는 건물·사람에게 가려진다)
	_falls = _falls.filter(func(f: Dictionary) -> bool: return _time - float(f["start"]) < FALL_SECONDS + float(f.get("stay", STUMP_STAY)) + STUMP_FADE)
	for f in _falls:
		moving.append({"y": float(f["base"].y) - 0.01, "fall": f})
	moving.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["y"] < b["y"])
	var items: Array[Dictionary] = []
	var m := 0
	for it in _sorted_buildings:
		if not seen.has_point(it["base"]) or not GameState.buildings.has(it["id"]):
			continue
		while m < moving.size() and moving[m]["y"] < it["y"]:
			items.append(moving[m])
			m += 1
		items.append(it)
	while m < moving.size():
		items.append(moving[m])
		m += 1
	var e := 0
	var edge_seen := seen.grow_individual(60.0, 160.0, 0.0, 0.0)   # 가장자리 숲은 그림의 왼쪽 위가 기준이다
	for it in items:
		while e < _wild_edge.size() and _wild_edge[e]["y"] <= it["y"]:
			if edge_seen.has_point(_wild_edge[e]["pos"]):
				_main.draw_texture(_wild_edge[e]["tex"], _wild_edge[e]["pos"], _wild_edge[e]["mod"])
			e += 1
		if it.has("id"):
			_draw_building(it["id"])
		elif it.has("fall"):
			_draw_fall(it["fall"])
		else:
			_draw_survivor(it["survivor"])
	while e < _wild_edge.size():
		if edge_seen.has_point(_wild_edge[e]["pos"]):
			_main.draw_texture(_wild_edge[e]["tex"], _wild_edge[e]["pos"], _wild_edge[e]["mod"])
		e += 1
	_draw_dust()
	_draw_fx()

	if _place_type != "":
		_draw_placement()


func _draw_building(id: int) -> void:
	var b: Dictionary = GameState.buildings[id]
	var type: String = b["type"]
	var mod := Color.WHITE
	if id == _place_move:
		mod = Color(1, 1, 1, 0.35)
	elif id == _hovered and _place_type == "":
		mod = Color(1.25, 1.2, 1.1)
	var r := _sprite_rect(b)
	if type == "bridge" or type == "cave":   # 아직 숲 속에 있으면 둘레 숲처럼 어둡게
		var wild := Defs.wild_distance(Vector2i(b["x"], b["y"]), GameState.campfire_level())
		if wild > 0.0:
			mod *= _wild_color(wild * 0.35)   # 길잡이가 되는 것들이라 둘레 숲보다 덜 어둡게
	var jolt := Vector2.ZERO
	if _hit_time.has(id) and type != "nursery":   # 방금 도끼·곡괭이에 맞았다: 잠깐 떨린다
		var dt := _time - float(_hit_time[id])
		if dt < HIT_SHAKE:
			jolt.x = roundf(sin(dt * 75.0) * 1.6 * (1.0 - dt / HIT_SHAKE))
	if type == "wall":
		# 벽: 뒤쪽 이웃으로 가는 조각 → 기둥 → 앞쪽 이웃으로 가는 조각 순서로 그린다 (게임의 +y 는 그림의 -y 쪽)
		var wc := Vector2i(b["x"], b["y"])
		var wall_name := Defs.sprite_name("wall", int(b["level"]))   # 단계마다 조각 그림이 다르다 (wall, wall_2, wall_3)
		for piece: Array in [[Vector2i(-1, 0), "_xn"], [Vector2i(0, -1), "_yp"], [Vector2i.ZERO, "_post"], [Vector2i(1, 0), "_xp"], [Vector2i(0, 1), "_yn"]]:
			if piece[0] == Vector2i.ZERO or _fence_at(wc + piece[0]):
				_main.draw_texture(_tex(wall_name + piece[1]), r.position, mod)
	else:
		_main.draw_texture(_building_tex(b), r.position + jolt, mod)
	# 밤 불빛: 우리 건물의 창과 등불은 해 질 녘에 켜지고 새벽에 꺼진다 (폐건물은 캄캄한 채로). 화면을 어둡게 하는 색을 되돌려 환하게 그린다.
	var dark := GameState.darkness()
	if dark > 0.3 and NIGHT_LIT.has(type) and (type != "campfire" or GameState.fire_lit):
		var night := Color.WHITE.lerp(Color(0.46, 0.52, 0.78), dark)
		var glow := Color(1.0 / night.r, 1.0 / night.g, 1.0 / night.b, smoothstep(0.3, 0.7, dark))
		if type == "lamp":
			# 가로등: 등갓 둘레의 빛무리와 땅에 비친 둥근 빛 (기울어진 땅이라 납작한 타원)
			var warm := Color(1.0 / night.r, 0.72 / night.g, 0.34 / night.b)
			var base_at := _building_base(b)
			_main.draw_set_transform(base_at + Vector2(-3, -3), 0.0, Vector2(1.0, 0.5))
			_main.draw_circle(Vector2.ZERO, 30.0, Color(warm, 0.07 * glow.a))
			_main.draw_circle(Vector2.ZERO, 18.0, Color(warm, 0.08 * glow.a))
			_main.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			_main.draw_circle(base_at + Vector2(-3, -36), 11.0, Color(warm, 0.10 * glow.a))
			_main.draw_circle(base_at + Vector2(-3, -36), 6.0, Color(warm, 0.14 * glow.a))
		_main.draw_texture(_tex(Defs.sprite_name(type, b["level"]) + "_lights"), r.position + jolt, glow)
	if type == "nursery":
		# 다 자란 나무: 밭 위에 어린 나무를 그루 수만큼 세운다. 맨 나중 것이 도끼에 맞으면 떨린다.
		var young := _tex("tree")
		var size := Vector2(young.get_size()) * NURSERY_TREE_SCALE
		for i in mini(GameState.nursery_trees, NURSERY_SPOTS.size()):
			var foot: Vector2 = _building_base(b) + NURSERY_SPOTS[i]
			var shake := Vector2.ZERO
			if i == GameState.nursery_trees - 1 and _hit_time.has(id):
				var dt := _time - float(_hit_time[id])
				if dt < HIT_SHAKE:
					shake.x = roundf(sin(dt * 75.0) * 1.6 * (1.0 - dt / HIT_SHAKE))
			_main.draw_texture_rect(young, Rect2((foot + shake - Vector2(size.x * 0.5, size.y - 4.0)).round(), size), false, mod)
	if type == "tree" and _work_on.has(id):
		# 도끼 자국: 베어 갈수록 밑동 옆구리에 밝은 속살이 깊게 파인다
		var w: Dictionary = _work_on[id]
		var side := -1.0 if w["left"] else 1.0
		var deep := 1.0 + floorf(float(w["p"]) * 3.0)
		var at := _gather_point(id) + jolt + Vector2(side * 3.0, -5.0)
		var cut := Rect2(at, Vector2(deep, 2))   # 선 쪽에서 안쪽으로 파 들어간다
		if side > 0.0:
			cut.position.x -= deep - 1.0
		_main.draw_rect(cut, Color8(222, 190, 132))
		_main.draw_rect(Rect2(cut.position + Vector2(0, 2), Vector2(deep, 1)), Color8(60, 38, 24))
	if type == "cave" and id == int(GameState.gather_targets.get("rock", -1)):
		_draw_cave_work(_building_base(b))
	if type == "campfire" and GameState.fire_lit:
		var base := _building_base(b)
		# 쇠살 문 사이로 일렁이는 불빛
		var flick := 0.5 + 0.5 * sin(_time * 9.0) * sin(_time * 5.3)
		_main.draw_circle(base + Vector2(-19, -22), 26.0 + flick * 2.0, Color(1.0, 0.62, 0.25, 0.08))
		# 1층 입구로 새는 난로 불빛
		_main.draw_rect(Rect2(base + Vector2(-23, -29), Vector2(8, 11)), Color(1.0, 0.85, 0.4, 0.22 * flick))
		# 굴뚝 연기: 올라가며 퍼지고 옅어진다
		var chimney := base + Vector2(28, -92)   # 본관 오른쪽 면을 타고 오르는 연통 끝
		for i in SMOKE_PUFFS:
			var t := fposmod(_time * 0.22 + float(i) / SMOKE_PUFFS, 1.0)
			var drift := Vector2(sin(t * 5.0 + i * 1.9) * 2.5 + t * 9.0, -t * 34.0)
			var puff := (chimney + drift).round()
			var radius := 1.5 + t * 4.5
			_main.draw_circle(puff, radius, Color(0.78, 0.78, 0.8, (1.0 - t) * 0.42 * mod.a))
			_main.draw_circle(puff + Vector2(-1, -1), radius * 0.55, Color(0.92, 0.92, 0.94, (1.0 - t) * 0.3 * mod.a))


## 광부가 굴 안에서 캐는 동안: 입구 안쪽에서 등불 빛이 일렁이고, 곡괭이가 닿을 때마다 불티와 광석이 반짝인다.
func _draw_cave_work(base: Vector2) -> void:
	var miners := 0
	for s in GameState.survivors:
		if not s.get("away", false) and GameState.acting_role(s) == "miner":
			miners += 1
	if miners == 0:
		return
	var mouth := Rect2(base + Vector2(-11, -25), Vector2(21, 12))   # 그림에서 굴이 뚫린 자리
	var center := mouth.get_center() + Vector2(0, 1)
	const GOLD := Color(1.0, 0.9, 0.38)
	const PALE := Color(1.0, 0.98, 0.78)
	for m in miners:
		# 곡괭이가 닿는 박자마다: 빛덩이가 번쩍 → 가시 돋친 빛고리로 퍼짐 → 금 간 듯한 불티가 튀며 사라짐
		var beat := _time * WORK_FPS / WORK_SLOTS + m * 0.37
		var n := int(beat)
		var phase := (beat - n) / 0.62
		if phase >= 1.0:
			continue
		var seed := absi(hash(n * 31 + m * 7))
		var at := center + Vector2(seed % 7 - 3, (seed / 7) % 5 - 2)
		var turn := (seed % 628) / 100.0
		if phase < 0.22:
			var k := phase / 0.22
			_main.draw_circle(at, 2.0 + 3.5 * k, Color(GOLD, 0.35))
			_main.draw_circle(at, 1.2 + 2.2 * k, Color(PALE, 0.95))
		if phase < 0.6:
			var k := phase / 0.6
			var radius := 2.5 + 4.5 * k
			var fade := 1.0 - k
			_main.draw_arc(at, radius, turn, turn + TAU * (1.0 - 0.25 * k), 14, Color(GOLD, 0.25 * fade), 2.5)   # 번지는 빛
			_main.draw_arc(at, radius, turn, turn + TAU * (1.0 - 0.25 * k), 14, Color(PALE, fade), 1.0)
			for i in 3:   # 빛고리에서 뻗는 가시
				var dir := Vector2.from_angle(turn + i * TAU / 3.0 + 0.4)
				_main.draw_line(at + dir * radius, at + dir * (radius + 4.0 * (1.0 - k * 0.5)), Color(PALE, fade), 1.0)
		if phase > 0.18:
			var k := (phase - 0.18) / 0.82
			var fade := 1.0 - k
			for i in 6:   # 튀는 불티: 한 번 꺾인 짧은 선
				var h := absi(hash(seed + i * 13))
				var dir := Vector2.from_angle(turn + i * TAU / 6.0 + (h % 60) / 100.0)
				var reach := 4.0 + (h % 5) + 7.0 * k
				var a0 := at + dir * (reach - 2.5)
				var a1 := at + dir * reach + dir.orthogonal() * ((h / 9) % 3 - 1)
				_main.draw_line(a0, a1, Color(GOLD, fade), 1.0)
				if i % 2 == 0:
					_main.draw_line(a1, a1 + dir.rotated(0.7) * 2.0, Color(GOLD, fade * 0.8), 1.0)
		# 돌가루: 칠 때마다 굴 천장에서 부스러기가 떨어지고, 바닥에 닿으면 먼지가 살짝 인다
		const GRIT: Array[Color] = [Color(0.74, 0.70, 0.62), Color(0.52, 0.49, 0.45), Color(0.36, 0.33, 0.31)]
		var drop := (beat - n) / 0.9
		if drop < 1.0:
			var floor_y := mouth.end.y + 3.0
			for i in 7:
				var h := absi(hash(seed + 101 + i * 29))
				var start := (h % 30) / 100.0                    # 알갱이마다 조금씩 늦게 떨어진다
				var t := (drop - start) / 0.55
				if t < 0.0:
					continue
				var x := mouth.position.x + 1.0 + h % int(mouth.size.x - 2) + sin(t * 3.0 + i) * 0.6
				var y := mouth.position.y - 1.0 + (floor_y - mouth.position.y) * minf(t * t, 1.0)   # 점점 빨라진다
				var c: Color = GRIT[(h / 7) % GRIT.size()]
				if t < 1.0:
					var grain := Vector2(2, 2) if (h / 3) % 4 == 0 else Vector2.ONE
					_main.draw_rect(Rect2(Vector2(x, y).round(), grain), c)
				elif t < 1.9:                                    # 바닥에 닿아 이는 먼지
					var k := (t - 1.0) / 0.9
					_main.draw_circle(Vector2(x, floor_y - k * 2.5), 1.0 + k * 1.8, Color(0.72, 0.68, 0.60, 0.32 * (1.0 - k)))


## 비: 보이는 땅 위에만 빗줄기를 긋는다 (투명한 바깥까지 긋으면 바탕화면에 비가 오는 것처럼 보인다).
func _draw_rain() -> void:
	var area := Rect2()
	for r in content_rects():
		area = r if area.size == Vector2.ZERO else area.merge(r)
	if area.size.x < 8.0:
		return
	var col := Color(0.72, 0.84, 0.95, 0.38)
	for i in 110:
		var seed_x := float((i * 7919) % 1000) / 1000.0
		var speed := 260.0 + float((i * 104729) % 120)
		var y := fposmod(float((i * 613) % 1000) / 1000.0 * area.size.y + _time * speed, area.size.y)
		var p := area.position + Vector2(fposmod(seed_x * area.size.x - y * 0.25, area.size.x), y)
		_overlay.draw_line(p, p + Vector2(-2.5, 10.0), col, 1.0)


func _draw_overlay() -> void:
	if GameState.is_raining():
		_draw_rain()
	_draw_bubble()
	if _place_type != "" or _panning or not GameState.buildings.has(_hovered):
		return
	var b: Dictionary = GameState.buildings[_hovered]
	var text := Defs.building_name(b["type"])
	if Defs.max_level(b["type"]) != 1:
		text += " Lv.%d" % b["level"]
	var r := _rect_to_screen(_sprite_rect(b))
	var font := get_theme_default_font()
	var pos := Vector2(r.get_center().x - 80.0, maxf(r.position.y - 4.0, 12.0))
	_overlay.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 160.0, 12, 4, COL_OUTLINE)
	_overlay.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 160.0, 12, COL_LABEL)


## 결정 말풍선: 크림색 풍선에 꼬리, 안에 느낌표(여러 개면 개수). 광장 건물 꼭대기 위에서 살짝 위아래로 흔들린다.
func _draw_bubble() -> void:
	var r := bubble_rect()
	if not r.has_area() or _place_type != "":
		return
	r.position.y += roundf(sin(_time * 3.0) * 1.5)
	var fill := Color(0.97, 0.93, 0.85)
	var c := r.get_center()
	var tail := PackedVector2Array([Vector2(c.x - 5, r.end.y - 2), Vector2(c.x + 4, r.end.y - 2), Vector2(c.x - 1, r.end.y + 6)])
	var tail_line := PackedVector2Array([Vector2(c.x - 7, r.end.y - 2), Vector2(c.x + 6, r.end.y - 2), Vector2(c.x - 1, r.end.y + 9)])
	_overlay.draw_colored_polygon(tail_line, COL_OUTLINE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = COL_OUTLINE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.draw(_overlay.get_canvas_item(), r)
	_overlay.draw_colored_polygon(tail, fill)
	var n := GameState.waiting_count()
	var text := "!" if n == 1 else str(n)   # 여러 개면 개수
	var font := get_theme_default_font()
	var pos := Vector2(r.position.x, r.position.y + 15.0)
	_overlay.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 14, Color(0.85, 0.36, 0.14))


func _draw_placement() -> void:
	var n := Defs.building_size(_place_type)
	var mouse := get_local_mouse_position()
	var cell := _placement_cell()
	var on_land := GameState.is_land(cell_at(mouse))
	var ok := GameState.can_place(_place_type, cell, _place_move)
	if on_land:
		for dx in n:
			for dy in n:
				var c := cell + Vector2i(dx, dy)
				var free := GameState.cell_free(c, _place_move)
				var top := _cell_world(c)
				_main.draw_colored_polygon(PackedVector2Array([top, top + Vector2(HALF_W, HALF_H),
						top + Vector2(0, Defs.TILE_H), top + Vector2(-HALF_W, HALF_H)]), COL_OK if free else COL_BAD)
	var level := 1
	if _place_move >= 0 and GameState.buildings.has(_place_move):
		level = GameState.buildings[_place_move]["level"]
	var tex: Texture2D = _tex("tile_path") if Defs.BUILDINGS[_place_type].get("flat", false) \
			else building_texture(_place_type, level)
	var base := _base_point(cell, n) if on_land else _to_world(mouse) + Vector2(0, tex.get_height() * 0.4)
	var tint := Color(1, 1, 1, 0.75) if ok or not on_land else Color(1.0, 0.55, 0.5, 0.75)
	_main.draw_texture(tex, base - Vector2(tex.get_width() * 0.5, tex.get_height()), tint)


# --- 생존자 ----------------------------------------------------------------

## 나를 것이 있는 곳들: 나무꾼이 베는 나무, 광부가 캐는 곳, 가장 가까운 물가
func _haul_targets(home: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var roles := {}
	for s in GameState.survivors:
		if not s.get("away", false):
			roles[GameState.acting_role(s)] = true
	for pair: Array in [["lumberjack", "tree", "log"], ["miner", "rock", "ore"]]:
		var id := int(GameState.gather_targets.get(pair[1], -1))
		if roles.has(pair[0]) and id >= 0 and GameState.buildings.has(id):
			var at := _gather_point(id) + Vector2(0, 7)
			if _river_side(at) == _river_side(home) or GameState.bridge_fixed():   # 다리를 고치기 전에는 강 건너로 가지 않는다
				out.append({"pos": at, "carry": pair[2]})
	var shore := _nearest_shore(home)
	if shore != Vector2.INF and GameState.stock_days("water") < GameState.STOCK_DAYS:   # 물이 넉넉하면 길으러 가지 않는다
		out.append({"pos": shore, "carry": "bucket"})
	return out


## 세계 좌표 p 가 강의 어느 쪽인지 (-1 왼쪽, 1 오른쪽)
func _river_side(p: Vector2) -> int:
	return 1 if p.x / HALF_W > Defs.river_center(p.y / HALF_H) else -1


const BRIDGE_HALF := 45.0   # 다리 가운데에서 양 끝까지 (px)
const BRIDGE_DECK := -4.0   # 다리 가운데(물 높이)에서 사람이 걷는 상판까지


## 고친 다리의 가운데 (세계 좌표). 다리가 없거나 무너져 있으면 Vector2.INF.
func _bridge_center() -> Vector2:
	if not GameState.bridge_fixed():
		return Vector2.INF
	for id: int in GameState.buildings:
		if GameState.buildings[id]["type"] == "bridge":
			return _building_base(GameState.buildings[id]) - Vector2(0, HALF_H)
	return Vector2.INF


## from 에서 to 로 가는 길이 강을 건너면 다리의 가까운 끝, 먼 끝을 차례로 돌려준다. 건너지 않으면 빈 배열.
func _bridge_route(from: Vector2, to: Vector2) -> Array:
	var c := _bridge_center()
	if c == Vector2.INF or _river_side(from) == _river_side(to):
		return []
	var side := float(_river_side(from))
	return [c + Vector2(side * BRIDGE_HALF, BRIDGE_DECK), c + Vector2(-side * BRIDGE_HALF, BRIDGE_DECK)]


## 난로에서 가장 가까운 물가(물 칸과 맞닿은 땅 칸에서 물 쪽으로 조금 나간 자리)
func _nearest_shore(home: Vector2) -> Vector2:
	var c := cell_at(home)
	if _shore.has(c):
		return _shore[c]
	var best := Vector2.INF
	var best_d := INF
	for dx in range(-WATER_SEARCH, WATER_SEARCH + 1):
		for dy in range(-WATER_SEARCH, WATER_SEARCH + 1):
			var cell := c + Vector2i(dx, dy)
			if Defs.is_water(cell):
				continue
			for nb: Vector2i in NEIGHBORS:
				if not Defs.is_water(cell + nb):
					continue
				var p := cell_center(cell).lerp(cell_center(cell + nb), 0.35)
				var d := p.distance_squared_to(home)
				if d < best_d:
					best_d = d
					best = p
	_shore[c] = best
	return best


## 일자리 없는 일꾼을 움직인다: 난로 옆 → 나를 것이 있는 곳 → 짐을 들고 난로 옆으로.
func _tick_haulers(delta: float) -> void:
	if not GameState.buildings.has(0):
		return
	var home := _building_base(GameState.buildings[0]) - Vector2(0, Defs.TILE_H)
	var here := {}
	var k := 0
	for s in GameState.survivors:
		if s.get("away", false) or GameState.acting_role(s) != "worker" or GameState.buildings.has(s["job"]) or GameState.is_sick(s):
			continue
		var who: String = s["name"]
		here[who] = true
		var slot := home + Vector2(-22.0 + k * 10.0, 12.0 + (k % 2) * 5.0)   # 난로 앞에 짐을 내려놓는 자리
		k += 1
		if not _haulers.has(who):
			_haulers[who] = {"phase": 0, "pos": slot, "to": slot, "wait": 0.4 + k * 0.9, "carry": "", "next": "", "trip": k, "dir": Vector2.DOWN}
		var h: Dictionary = _haulers[who]
		if h["wait"] > 0.0:
			h["wait"] -= delta
			continue
		var via: Array = h.get("via", [])   # 강을 건널 때 거쳐 가는 다리 양 끝
		var goal: Vector2 = via[0] if not via.is_empty() else h["to"]
		var gap: Vector2 = goal - h["pos"]
		var step := HAUL_SPEED * delta
		if gap.length() > step:
			h["dir"] = gap.normalized()
			h["pos"] += h["dir"] * step
			continue
		h["pos"] = goal
		if not via.is_empty():
			via.pop_front()
			continue
		match int(h["phase"]):
			0:  # 난로 옆: 다음에 갈 곳을 고른다
				var targets := _haul_targets(home)
				if targets.is_empty():
					h["wait"] = 2.0
					continue
				var t: Dictionary = targets[int(h["trip"]) % targets.size()]
				h["trip"] = int(h["trip"]) + 1
				h["to"] = t["pos"] + Vector2((int(h["trip"]) % 3 - 1) * 5.0, 0)
				h["via"] = _route(h["pos"], h["to"])
				h["next"] = t["carry"]
				h["phase"] = 1
			1:  # 도착: 짐을 들고 돌아간다
				h["carry"] = h["next"]
				h["wait"] = 0.9
				h["to"] = slot
				h["via"] = _route(h["pos"], slot)
				h["phase"] = 2
			2:  # 난로 옆에 내려놓는다
				h["carry"] = ""
				h["wait"] = 0.7
				h["phase"] = 0
	for who: String in _haulers.keys():
		if not here.has(who):
			_haulers.erase(who)


## 나무·잔해의 밑동이 있는 점
func _gather_point(id: int) -> Vector2:
	var b: Dictionary = GameState.buildings[id]
	if b["type"] == "cave":
		return _building_base(b) - Vector2(0, 2)  # 굴 입구 앞
	if b["type"] == "nursery":
		return _building_base(b) + NURSERY_SPOTS[clampi(GameState.nursery_trees - 1, 0, NURSERY_SPOTS.size() - 1)]   # 맨 나중에 자란 나무
	return _building_base(b) - Vector2(0, Defs.building_size(b["type"]) * HALF_H)


## 베던 나무나 깨던 잔해가 없어지면 그 자리에 먼지를 한 번 낸다
func _watch_gather_targets() -> void:
	# 식림지 나무가 한 그루 베였다: 그 자리에서 어린 나무가 쓰러진다
	var grown := GameState.nursery_trees
	var plot := GameState._nearest_of("nursery")
	if grown < _nursery_seen and plot >= 0 and _nursery_seen <= NURSERY_SPOTS.size():
		var young := _tex("tree")
		var foot: Vector2 = _building_base(GameState.buildings[plot]) + NURSERY_SPOTS[_nursery_seen - 1]
		var size := Vector2(young.get_size()) * NURSERY_TREE_SCALE
		_falls.append({"tex": young, "at": (foot - Vector2(size.x * 0.5, size.y - 4.0)).round(), "base": foot + Vector2(0, 12), "start": _time,
				"dir": 1.0 if bool(_work_on.get(plot, {}).get("left", true)) else -1.0, "scale": NURSERY_TREE_SCALE, "stay": 1.5})
	_nursery_seen = grown
	for kind: String in ["tree", "rock"]:
		var id := int(GameState.gather_targets.get(kind, -1))
		var seen: Dictionary = _gather_seen.get(kind, {})
		if not seen.is_empty() and seen["id"] != id and not GameState.buildings.has(seen["id"]):
			if kind == "tree" and seen.has("tex"):
				# 다 벤 나무: 도끼질한 반대쪽으로 기울어 쓰러진다 (먼지는 땅에 닿을 때)
				_falls.append({"tex": seen["tex"], "at": seen["at"], "base": seen["pos"], "start": _time, "dir": 1.0 if seen["left"] else -1.0})
			else:
				_spawn_fx("fx_poof", seen["pos"] + Vector2(0, 2))
		if id >= 0:
			var b: Dictionary = GameState.buildings[id]
			_gather_seen[kind] = {"id": id, "pos": _gather_point(id), "tex": _building_tex(b), "at": _sprite_rect(b).position,
					"left": bool(_work_on.get(id, {}).get("left", true))}
		else:
			_gather_seen[kind] = {}


const FALL_SECONDS := 0.85
const STUMP_ROWS := 10        # 나무 그림 맨 아래에서 이만큼이 밑동으로 남는다
const STUMP_STAY := 6.0       # 밑동이 그대로 남아 있는 시간
const STUMP_FADE := 3.0       # 그 뒤 흐려지며 사라지는 시간


## 쓰러지는 나무들: 밑동은 제자리에 남고, 잘린 자리 위쪽만 그 자리를 축으로 점점 빨리 기울어 넘어간다.
## 넘어간 윗부분은 땅에 닿으며 흐려지고 낮은 흙먼지와 잎·부스러기가 인다. 밑동은 한동안 남았다가 흐려지며 사라진다.
func _draw_fall(f: Dictionary) -> void:
	var age := _time - float(f["start"])
	var tex: Texture2D = f["tex"]
	var at: Vector2 = f["at"]
	var dir: float = f["dir"]
	var sc := float(f.get("scale", 1.0))                 # 식림지의 어린 나무는 작게
	var w := float(tex.get_width())
	var top_src := float(tex.get_height() - STUMP_ROWS)  # 그림에서 밑동 위쪽의 높이
	var top_h := top_src * sc
	var stump_h := float(STUMP_ROWS) * sc
	var cut := at + Vector2(w * sc * 0.5, top_h)         # 잘린 자리 (윗부분이 꺾이는 축)
	# 밑동: 줄기 둘레만 남긴다 (넓게 깔린 나무 그늘은 뺀다)
	var fade := 1.0 - clampf((age - FALL_SECONDS - float(f.get("stay", STUMP_STAY))) / STUMP_FADE, 0.0, 1.0)
	_main.draw_texture_rect_region(tex, Rect2(cut + Vector2(-11, 0) * sc, Vector2(22, STUMP_ROWS) * sc),
			Rect2(w * 0.5 - 11.0, top_src, 22, STUMP_ROWS), Color(1, 1, 1, fade))
	_main.draw_rect(Rect2(cut + Vector2(-4, -1) * sc, Vector2(8, 2) * sc), Color(Color8(206, 172, 116), fade))   # 잘린 단면
	_main.draw_rect(Rect2(cut + Vector2(-3, -1) * sc, Vector2(6, 1) * sc), Color(Color8(232, 204, 148), fade))
	var t := age / FALL_SECONDS
	if t >= 1.0:
		if not f.get("landed", false):
			f["landed"] = true
			for k in 3:
				var landed := cut + Vector2(dir * top_h * (0.3 + 0.25 * k), stump_h - 3.0 * sc)
				_spawn_fx("fx_chips", landed + Vector2(0, -2), (k % 2 == 0) == (dir < 0.0))
				_dust.append({"pos": landed + Vector2(0, 1), "start": _time + k * 0.05})
		return
	var angle := dir * deg_to_rad(84.0) * t * t          # 처음엔 천천히, 갈수록 빨리
	_main.draw_set_transform(cut, angle, Vector2.ONE)
	_main.draw_texture_rect_region(tex, Rect2(Vector2(-w * sc * 0.5, -top_h), Vector2(w * sc, top_h)), Rect2(0, 0, w, top_src),
			Color(1, 1, 1, 1.0 - smoothstep(0.8, 1.0, t)))
	_main.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 나무가 땅에 닿은 자리에서 낮게 퍼지다 사라지는 흙먼지
func _draw_dust() -> void:
	var live: Array[Dictionary] = []
	for d in _dust:   # 낮게 퍼지다 사라지는 흙먼지
		var t := (_time - float(d["start"])) / 0.9
		if t >= 1.0:
			continue
		live.append(d)
		if t < 0.0:
			continue
		for side: float in [-1.0, 1.0]:
			var at: Vector2 = d["pos"] + Vector2(side * (2.0 + t * 9.0), -t * 4.0)
			_main.draw_circle(at.round(), 2.0 + t * 3.0, Color(0.70, 0.63, 0.50, 0.6 * (1.0 - t)))
			_main.draw_circle((at + Vector2(-side * 2.0, 1.0)).round(), 1.5 + t * 2.0, Color(0.56, 0.50, 0.40, 0.5 * (1.0 - t)))
	_dust = live


func _spawn_fx(fx_name: String, pos: Vector2, flip := false) -> void:
	_fx.append({"name": fx_name, "pos": pos, "start": _time, "flip": flip})


func _draw_fx() -> void:
	var keep: Array[Dictionary] = []
	for f in _fx:
		if f["name"] == "fx_chips":
			if _draw_chips(f):
				keep.append(f)
			continue
		var def: Dictionary = FX[f["name"]]
		var frame := int((_time - float(f["start"])) * float(def["fps"]))
		if frame >= int(def["frames"]):
			continue
		keep.append(f)
		var size: Vector2 = def["size"]
		var pivot: Vector2 = def["pivot"]
		var pos: Vector2 = f["pos"]
		var dst := Rect2((pos - pivot).round(), size)
		if f["flip"]:
			dst = Rect2(Vector2(roundf(pos.x + pivot.x), roundf(pos.y - pivot.y)), Vector2(-size.x, size.y))
		_main.draw_texture_rect_region(_tex(f["name"]), dst, Rect2(frame * size.x, 0, size.x, size.y))
	_fx = keep


const CHIP_COLORS: Array[Color] = [Color8(222, 190, 132), Color8(184, 140, 84), Color8(142, 98, 58)]
const LEAF_COLORS: Array[Color] = [Color8(96, 142, 62), Color8(132, 166, 74), Color8(168, 150, 70)]
const CHIP_SECONDS := 0.5
const LEAF_SECONDS := 1.3


## 도끼가 박힌 자리에서 나무 부스러기 몇 조각이 튀어 떨어지고, 흔들린 가지에서 잎이 한두 장 내려온다.
## 다 끝났으면 false.
func _draw_chips(f: Dictionary) -> bool:
	var age := _time - float(f["start"])
	if age >= LEAF_SECONDS:
		return false
	var pos: Vector2 = f["pos"]
	var away := 1.0 if f["flip"] else -1.0   # 부스러기는 도끼 든 사람 쪽으로 더 튄다
	var seed_id := int(float(f["start"]) * 100.0)
	if age < CHIP_SECONDS:
		for i in 5:
			var h := Defs.cell_hash(Vector2i(seed_id + i * 31, i * 7 + 5))
			var vel := Vector2(away * (6.0 + h % 16) * (1.0 if i < 4 else -0.6), -(14.0 + (h >> 5) % 16))
			var at := pos + vel * age + Vector2(0, 70.0 * age * age)
			if at.y > pos.y + 5.0:
				continue  # 땅에 떨어졌다
			var col := CHIP_COLORS[(h >> 10) % 3]
			col.a = 1.0 - smoothstep(0.7, 1.0, age / CHIP_SECONDS)
			_main.draw_rect(Rect2(at.round(), Vector2(2, 1) if (h >> 13) % 3 == 0 else Vector2.ONE), col)
	for i in 1 + seed_id % 2:
		var h := Defs.cell_hash(Vector2i(seed_id + 97 + i * 13, 3))
		var start := 0.1 + 0.15 * i
		if age < start:
			continue
		var t := (age - start) / (LEAF_SECONDS - start)
		var from := pos + Vector2(float(h % 17) - 8.0, -24.0 - float((h >> 6) % 10))
		var at := from + Vector2(sin(t * 7.0 + i * 2.0) * 2.5, t * 20.0)   # 살랑살랑 흔들리며 내려온다
		var col := LEAF_COLORS[(h >> 12) % 3]
		col.a = 1.0 - smoothstep(0.75, 1.0, t)
		_main.draw_rect(Rect2(at.round(), Vector2(2, 1)), col)
	return true


## 생존자들이 설 자리와 지금 하는 동작.
## 나무꾼·광부는 베는 나무·깨는 잔해 옆에 서서 도구를 휘두르고, 일꾼은 일하는 건물 앞(왼쪽 아래 변)을 오가다 멈춰서 일한다.
## 쉬는 사람은 난로 둘레를 서성인다.
func _survivor_spots() -> Array[Dictionary]:
	_watch_gather_targets()
	_work_on.clear()
	var out: Array[Dictionary] = []
	var per_building := {}
	for s in GameState.survivors:
		if s.get("away", false):
			var trek := _trek_spot(s)   # 원정 중: 막 떠났거나 곧 돌아올 때만 걸어가는 모습이 보인다
			if not trek.is_empty():
				out.append(trek)
			continue
		var role: String = GameState.role_of(s)
		var job: int = GameState.work_building(s)
		var k: int = per_building.get(job, 0)
		per_building[job] = k + 1
		var hs := absi(String(s["name"]).hash())
		var spot := {"name": s["name"], "hash": hs, "role": role, "anim": "idle", "face": FACE_FRONT}
		if _haulers.has(s["name"]):
			# 일자리 없는 일꾼: 나무꾼·광부가 모은 것과 물을 난로 옆으로 나른다
			var h: Dictionary = _haulers[s["name"]]
			var walking: bool = h["wait"] <= 0.0 and h["pos"] != h["to"]
			spot["pos"] = h["pos"]
			spot["anim"] = "walk" if walking else "idle"
			spot["face"] = _face_of(h["dir"]) if walking else FACE_FRONT
			spot["carry"] = h["carry"]
			var bridge := _bridge_center()
			if bridge != Vector2.INF and absf(h["pos"].x - bridge.x) <= BRIDGE_HALF and absf(h["pos"].y - bridge.y - BRIDGE_DECK) < 3.0:
				spot["sort"] = 12.0   # 다리 위: 발은 상판 가운데에 있지만 다리 그림보다 앞에 그린다
			out.append(spot)
			continue
		if job != 0 and (role == "lumberjack" or role == "miner") and not GameState.is_helping(s):
			# 밑동 왼쪽(둘째 사람은 오른쪽)에 서서 그쪽을 보고 친다
			var at := _gather_point(job)
			var left := k % 2 == 0
			var in_cave: bool = GameState.buildings[job]["type"] == "cave"
			# 몸이 밑동에 겹치지 않게 한 걸음 떨어져서, 연장 끝이 밑동 옆구리에 닿는다. 굴은 입구로 들어간다.
			var stand := at if in_cave else at + Vector2(-11.0 if left else 11.0, 2.0 + (k / 2) * 3.0)
			# 다음 나무·바위·굴까지는 걸어서 간다 (강 건너면 다리로)
			var w: Dictionary = _walkers.get(s["name"], {"pos": stand, "t": _time, "goal": stand, "path": []})
			var dt := clampf(_time - float(w["t"]), 0.0, 0.1)
			var here: Vector2 = w["pos"]
			if w.get("goal", Vector2.INF) != stand:   # 일감이 바뀌었다: 건물·나무·물을 돌아가는 길을 새로 찾는다
				w["goal"] = stand
				w["path"] = _route(here, stand)
			var path: Array = w.get("path", [])
			var next: Vector2 = path[0] if not path.is_empty() else stand
			var moved := here.move_toward(next, WALK_SPEED * dt)
			if moved == next and not path.is_empty():
				path.pop_front()
			w["pos"] = moved
			w["t"] = _time
			_walkers[s["name"]] = w
			var bridge := _bridge_center()
			var on_deck := bridge != Vector2.INF and absf(moved.x - bridge.x) <= BRIDGE_HALF and absf(moved.y - bridge.y - BRIDGE_DECK) < 3.0
			if moved.distance_to(stand) > 0.5:
				spot["pos"] = moved
				spot["anim"] = "walk"
				spot["face"] = _face_of(next - here)
				if on_deck:
					spot["sort"] = 12.0
				out.append(spot)
				continue
			if in_cave:
				continue  # 굴 안에 들어가 캐는 중이라 보이지 않는다 (입구가 반짝인다 → _draw_cave_work)
			spot["pos"] = stand
			spot["face"] = FACE_RIGHT if left else FACE_LEFT
			spot["anim"] = "work"
			spot["hit"] = at + Vector2(-3.0 if left else 3.0, -4.0)
			spot["target"] = job
			if k == 0:
				_work_on[job] = {"left": left, "p": clampf(float(s.get("progress", 0.0)) / (Defs.CHOP_SECONDS if role == "lumberjack" else Defs.MINE_SECONDS), 0.0, 1.0)}
			spot["hit_fx"] = "fx_chips" if role == "lumberjack" else "fx_spark"   # 나무는 부스러기, 돌은 불꽃
			out.append(spot)
			continue
		var b: Dictionary = GameState.buildings[job]
		var base := _building_base(b)
		# 건물의 변을 따라 천천히 왔다 갔다 한다. 방향을 바꿀 때는 잠깐 멈춘다.
		var t := _time * (0.22 + (hs % 5) * 0.03) + hs % 100
		var swing := sin(t)
		var moving := absf(cos(t)) > 0.35
		var pos: Vector2
		var dir := Vector2(HALF_W, -HALF_H).normalized()  # 왼쪽 아래 변과 나란한 방향
		if job == 0:
			var a := k * 1.9 + 0.6
			pos = base - Vector2(0, Defs.TILE_H) + Vector2(cos(a) * 34.0, sin(a) * 17.0)
			dir = Vector2(-sin(a), cos(a) * 0.5)
			pos += dir * swing * 5.0
			# 걸을 때는 가는 쪽을, 멈추면 앞(화면 쪽)을 본다
			if moving:
				spot["face"] = _face_of(dir * cos(t))
			spot["anim"] = "walk" if moving else "idle"
		else:
			var n := Defs.building_size(b["type"])
			# 건물 그림 밖, 둘레의 빈 칸에 선다 (다른 건물·나무·물이 있는 칸은 피한다). 그 변을 따라서만 조금 오간다.
			var stand := _work_stand(b, k)
			var sx: float = stand["side"]
			dir = Vector2(sx * HALF_W, -HALF_H if stand["front"] else HALF_H).normalized()
			pos = stand["pos"] + dir * swing * 3.0
			# 멈추면 건물 쪽을 보고 일한다: 앞쪽에 섰으면 옆모습이거나 등을, 뒤쪽에 섰으면 옆모습이거나 앞을 보인다
			var toward := FACE_LEFT if sx > 0.0 else FACE_RIGHT
			spot["face"] = _face_of(dir * cos(t)) if moving else ((FACE_BACK if stand["front"] else FACE_FRONT) if (hs + k) % 2 == 1 else toward)
			spot["anim"] = "walk" if moving else "work"
		spot["pos"] = pos
		out.append(spot)
	return out


func _cell_of(p: Vector2) -> Vector2i:
	var a := p.x / HALF_W
	var b := p.y / HALF_H
	return Vector2i(floori((a + b) * 0.5), floori((b - a) * 0.5))


func _cell_blocked(c: Vector2i) -> bool:
	if Defs.is_water(c):
		return true
	var id: int = GameState.building_at(c)
	return id >= 0 and not Defs.BUILDINGS[GameState.buildings[id]["type"]].get("walkable", false)   # 출입문은 지나다닌다


## 그 칸에 벽이나 출입문이 있는지 (벽 조각을 그쪽으로 잇는다)
func _fence_at(c: Vector2i) -> bool:
	var id: int = GameState.building_at(c)
	return id >= 0 and GameState.buildings[id]["type"] in ["wall", "gate"]


## from 에서 to 까지 걸어갈 때 거쳐 갈 점들 (to 는 넣지 않는다). 건물·나무·물이 있는 칸은 돌아가고,
## 강 건너편이면 다리 양 끝을 거친다. 곧장 갈 수 있으면 빈 배열.
func _route(from: Vector2, to: Vector2) -> Array:
	var bridge := _bridge_route(from, to)
	if not bridge.is_empty():
		var out: Array = _land_route(from, bridge[0])
		out.append(bridge[0])
		out.append(bridge[1])
		out.append_array(_land_route(bridge[1], to))
		return out
	return _land_route(from, to)


func _land_route(from: Vector2, to: Vector2) -> Array:
	var start := _cell_of(from)
	var goal := _cell_of(to)
	if start == goal:
		return []
	var prev := {start: start}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size() and head < 4000 and not prev.has(goal):
		var c := queue[head]
		head += 1
		for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var nb := c + step
			if prev.has(nb) or absi(nb.x - start.x) > 45 or absi(nb.y - start.y) > 45:
				continue
			if nb != goal and _cell_blocked(nb):
				continue
			prev[nb] = c
			queue.append(nb)
	if not prev.has(goal):
		return []   # 길이 없다: 곧장 간다
	var points: Array = []
	var c: Vector2i = prev[goal]
	while c != start:
		points.push_front(Vector2((c.x - c.y) * HALF_W, (c.x + c.y + 1) * HALF_H))
		c = prev[c]
	# 막힌 칸을 스치지 않고 곧장 갈 수 있는 구간은 가운데 점을 뺀다 (지그재그로 걷지 않게)
	var out: Array = []
	var at := from
	var i := 0
	while i < points.size():
		var far := -1
		for j in range(points.size() - 1, i - 1, -1):
			if _walkable_line(at, points[j], start, goal):
				far = j
				break
		if far < 0:
			far = i
		if far == points.size() - 1 and _walkable_line(at, to, start, goal):
			break
		out.append(points[far])
		at = points[far]
		i = far + 1
	return out


## a 에서 b 까지 곧장 걸어도 막힌 칸을 밟지 않는지 (출발 칸과 도착 칸은 봐준다)
func _walkable_line(a: Vector2, b: Vector2, start: Vector2i, goal: Vector2i) -> bool:
	var n := maxi(int(a.distance_to(b) / 3.0), 1)
	for k in n + 1:
		var c := _cell_of(a.lerp(b, float(k) / n))
		if c != start and c != goal and _cell_blocked(c):
			return false
	return true


## 원정대가 마을을 드나드는 길: 난로 앞에서 시작해, 다리를 고쳤으면 다리를 건너 강 너머로, 아니면 서쪽 숲으로.
## 건물·나무·물이 있는 칸은 돌아서 간다 (칸에서 칸으로 걷는다).
func _trek_path() -> Array[Vector2]:
	var fire: Dictionary = GameState.buildings[0]
	var start := Vector2i(int(fire["x"]) + 1, int(fire["y"]) + 3)   # 본관 입구 앞
	var bridge := _bridge_center()
	var tail: Array[Vector2] = []
	var goal: Vector2i
	if bridge != Vector2.INF:
		var near := bridge + Vector2(-BRIDGE_HALF, BRIDGE_DECK)
		tail = [near, bridge + Vector2(BRIDGE_HALF, BRIDGE_DECK), bridge + Vector2(BRIDGE_HALF + 70.0, 20.0)]
		var a := (near.x - HALF_W) / HALF_W
		var b := near.y / HALF_H
		goal = Vector2i(floori((a + b) * 0.5), floori((b - a) * 0.5))
	else:
		var u := -(Defs.land_half_width(GameState.campfire_level()) + 4)
		var v := start.x + start.y
		@warning_ignore("integer_division")
		goal = Vector2i((u + v) / 2, (v - u) / 2)
	# 너비 우선 탐색: 막힌 칸(건물·나무·물)을 피해 가장 짧은 길
	var from := {start: start}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size() and head < 6000 and not from.has(goal):
		var c := queue[head]
		head += 1
		for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var nb := c + step
			if from.has(nb) or absi(nb.x - start.x) > 40 or absi(nb.y - start.y) > 40:
				continue
			if nb != goal and (Defs.is_water(nb) or GameState.building_at(nb) >= 0):
				continue
			from[nb] = c
			queue.append(nb)
	var out: Array[Vector2] = []
	if from.has(goal):
		var c := goal
		while c != start:
			out.push_front(Vector2((c.x - c.y) * HALF_W, (c.x + c.y + 1) * HALF_H))
			c = from[c]
	out.push_front(Vector2((start.x - start.y) * HALF_W, (start.x + start.y + 1) * HALF_H))
	out.append_array(tail)
	if out.size() < 2:
		out.append(out[0] + Vector2(-200, 0))
	return out


## 원정 중인 사람이 지금 보인다면 그 모습. 떠난 직후에는 길을 따라 걸어 나가고, 돌아오기 직전에는 짐을 지고 걸어 들어온다.
func _trek_spot(s: Dictionary) -> Dictionary:
	for e: Dictionary in GameState.expeditions:
		var at: int = (e["members"] as Array).find(s["name"])
		if at < 0:
			continue
		# 길은 떠날 때와 돌아올 때 한 번씩만 찾는다
		var key := "%s:%s" % [e["dest"], "out" if float(e["remaining"]) > float(e["total"]) * 0.5 else "in"]
		if not _trek_paths.has(key) or int(_trek_paths[key]["at"]) != int(e["total"] * 1000.0):
			_trek_paths[key] = {"at": int(e["total"] * 1000.0), "path": _trek_path()}
		var path: Array[Vector2] = _trek_paths[key]["path"]
		var length := 0.0
		for i in path.size() - 1:
			length += path[i].distance_to(path[i + 1])
		var gone := (float(e["total"]) - float(e["remaining"])) * WALK_SPEED - at * 9.0   # 한 줄로 조금씩 떨어져 걷는다
		var back := float(e["remaining"]) * WALK_SPEED + at * 9.0
		var leaving := gone < length
		if not leaving and back >= length:
			return {}
		var d := maxf(gone, 0.0) if leaving else back
		var pos := path[0]
		var dir := Vector2.RIGHT
		for i in path.size() - 1:
			var seg := path[i].distance_to(path[i + 1])
			if d <= seg or i == path.size() - 2:
				pos = path[i].lerp(path[i + 1], clampf(d / seg, 0.0, 1.0))
				dir = (path[i + 1] - path[i]) * (1.0 if leaving else -1.0)
				break
			d -= seg
		var spot := {"name": s["name"], "hash": absi(String(s["name"]).hash()), "role": "scout", "pos": pos,
				"anim": "idle" if leaving and gone < 0.0 else "walk", "face": _face_of(dir), "carry": "" if leaving else "ore"}
		var bridge := _bridge_center()
		if bridge != Vector2.INF and absf(pos.x - bridge.x) <= BRIDGE_HALF and absf(pos.y - bridge.y - BRIDGE_DECK) < 3.0:
			spot["sort"] = 12.0
		return spot
	return {}


## 건물 b 에서 일하는 k 번째 사람이 설 자리 { pos, side(-1 왼쪽 / 1 오른쪽), front(건물 앞쪽인지) }.
## 건물에 맞닿은 칸 가운데 비어 있는 칸을 앞쪽(아래 변, 아래 꼭짓점에 가까운 칸)부터 고른다.
## 맞닿은 칸이 모두 막혀 있으면 왼쪽 아래 변 앞에 선다.
func _work_stand(b: Dictionary, k: int) -> Dictionary:
	var n := Defs.building_size(b["type"])
	var x := int(b["x"])
	var y := int(b["y"])
	var cells: Array = []
	for i in range(n - 1, -1, -1):
		cells.append([Vector2i(x + i, y + n), -1.0, true])    # 왼쪽 아래 변 앞
		cells.append([Vector2i(x + n, y + i), 1.0, true])     # 오른쪽 아래 변 앞
	for i in range(n - 1, -1, -1):
		cells.append([Vector2i(x - 1, y + i), -1.0, false])   # 왼쪽 위 변 뒤
		cells.append([Vector2i(x + i, y - 1), 1.0, false])    # 오른쪽 위 변 뒤
	var free: Array = cells.filter(func(c: Array) -> bool: return not Defs.is_water(c[0]) and GameState.building_at(c[0]) < 0)
	if free.is_empty():
		var along := (k + 0.8) * 11.0
		return {"pos": _building_base(b) + Vector2(-along - 5.0, -along * 0.5 + 10.0), "side": -1.0, "front": true}
	# 바로 앞(화면 아래쪽) 칸에 나무나 건물이 있으면 그 그림에 가려진다. 가려지지 않는 칸이 있으면 그 칸만 쓴다.
	var clear: Array = free.filter(func(c: Array) -> bool:
		for front: Vector2i in [Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(2, 2)]:
			var id := GameState.building_at(c[0] + front)
			if id >= 0 and id != GameState.building_at(Vector2i(x, y)):
				return false
		return true)
	if not clear.is_empty():
		free = clear
	var pick: Array = free[k % free.size()]
	var cell: Vector2i = pick[0]
	# 칸 한가운데에서 건물 쪽으로 조금 다가선다 (여러 명이 같은 칸에 서면 조금씩 비켜 선다)
	@warning_ignore("integer_division")
	var crowd := float(k / free.size()) * 5.0
	var center := Vector2((cell.x - cell.y) * HALF_W, (cell.x + cell.y + 1) * HALF_H)
	var lean := Vector2(-float(pick[1]) * 3.0, -1.5 if pick[2] else 1.5)
	return {"pos": center + lean + Vector2(crowd, crowd * 0.5), "side": pick[1], "front": pick[2]}


## 움직이는 방향에 맞는 시트 줄. 등각 화면이라 대부분 옆모습이고, 거의 위아래로 갈 때만 앞·뒤를 쓴다.
func _face_of(v: Vector2) -> int:
	if absf(v.x) >= absf(v.y) * 0.8:
		return FACE_RIGHT if v.x >= 0.0 else FACE_LEFT
	return FACE_FRONT if v.y >= 0.0 else FACE_BACK


func _draw_survivor(s: Dictionary) -> void:
	var hs: int = s["hash"]
	var who: String = s["name"]
	var frame := 0
	match s["anim"]:
		"idle":
			frame = int(_time * 1.6 + hs % 2) % 2
		"walk":
			frame = 2 + int(_time * 7.0 + hs % 4) % 4
		"work":
			var beat := int(_time * WORK_FPS) + hs % WORK_SLOTS
			var slot := beat % WORK_SLOTS
			frame = 6 + (slot if slot < 4 else 0)
			if s.has("hit") and slot >= WORK_HIT_FRAME:
				@warning_ignore("integer_division")
				var cycle := beat / WORK_SLOTS
				if _hit_cycle.get(who, -1) != cycle:
					_hit_cycle[who] = cycle
					_spawn_fx(s["hit_fx"], s["hit"], s["face"] == FACE_LEFT)
					_hit_time[int(s.get("target", -1))] = _time   # 맞은 나무·바위가 흔들린다
	@warning_ignore("integer_division")
	var hair := 3 if who.contains("할머니") or who.contains("할아버지") else (hs / 7) % 3
	var tex := _tex("person_%s_%s_%d" % [s["role"], "f" if Defs.gender_of(who) == "여" else "m", hair])
	var pos: Vector2 = s["pos"]
	var src := Rect2(frame * PERSON_SIZE.x, int(s["face"]) * PERSON_SIZE.y, PERSON_SIZE.x, PERSON_SIZE.y)
	var size := PERSON_SIZE * PERSON_SCALE
	pos = (pos / PERSON_SCALE).round() * PERSON_SCALE  # 사람 픽셀 격자에 맞춘다
	var carry: String = s.get("carry", "")
	var load_tex: Texture2D = _tex("carry_" + carry) if carry != "" else null
	# 짐은 가슴 앞에 든다. 뒤돌아 걸을 때는 몸에 가려지도록 먼저 그린다.
	var side := 4.0 if s["face"] == FACE_RIGHT else (-4.0 if s["face"] == FACE_LEFT else 0.0)
	var bob := float(frame % 2) if s["anim"] == "walk" else 0.0
	var load_pos := Vector2.ZERO
	if load_tex != null:
		load_pos = (pos + Vector2(side, -7.0 - bob) - Vector2(load_tex.get_size()) * 0.5).round()
		if s["face"] == FACE_BACK:
			_main.draw_texture(load_tex, load_pos + Vector2(0, -2))
	_main.draw_texture_rect_region(tex, Rect2(pos - PERSON_FEET * PERSON_SCALE, size), src)
	if load_tex != null and s["face"] != FACE_BACK:
		_main.draw_texture(load_tex, load_pos)
