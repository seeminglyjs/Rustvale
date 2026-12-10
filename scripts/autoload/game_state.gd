extends Node
## 마을 전체 상태(자원·생존자·건물)를 들고 있는 전역 싱글턴.
## 건물은 땅 격자 위에 놓인다 (격자 규칙은 Defs 참고).
## 1초마다 simulate()로 생산과 소비를 돌리고, 다시 켜면 꺼져 있던 시간만큼
## (최대 MAX_OFFLINE_SECONDS) 같은 규칙으로 몰아서 진행한 뒤 요약을 남긴다.

signal changed
## 띠 위에 잠깐 띄울 알림 한 줄
signal notice(text: String)

const SAVE_PATH := "user://save.json"
## 바로 앞의 저장 (저장 파일이 깨졌을 때 여기서 읽는다)
const BACKUP_PATH := "user://save.bak.json"
const SAVE_VERSION := 3
const TICK_SECONDS := 1.0
const OFFLINE_STEP_SECONDS := 10.0
const AUTOSAVE_SECONDS := 30.0
const MAX_OFFLINE_SECONDS := 8.0 * 60.0 * 60.0
## 게임 속 하루의 길이(초). 실제 24분 = 1일, 즉 게임 1시간 = 실제 1분.
const SECONDS_PER_DAY := 1440.0
## 하루는 아침 이 시각에 시작한다. 밤은 NIGHT_FROM 시부터 다음 날 시작까지.
const DAY_START_HOUR := 6.0
const NIGHT_FROM := 22.0
## 오프라인 요약을 보여 줄 최소 시간(초)
const SUMMARY_MIN_SECONDS := 60.0
## 자동 배치가 "넉넉하다"고 보는 생존 자원 순변화(초당). 이보다 낮으면 그 자원부터 채운다.
const NEED_MARGIN := 0.005
## 쌓아 둔 양이 이 시간(초)을 버티면 그 자원은 급하지 않다고 본다 (반나절)
const NEED_RUNWAY := 720.0
## 일꾼 배치를 다시 살피는 간격(초): 쌓인 양에 따라 급한 일이 바뀐다
const REASSIGN_SECONDS := 60.0
## 식량·물은 이만큼(며칠치) 쌓이면 더 모으지 않는다. 연료는 목재를 써서 만드니 더 적게.
const STOCK_DAYS := 3.0
## 식량은 날씨를 타지 않고 꾸준히 나오니 이틀치면 된다 (물은 비가 올 때만 모이니 사흘치를 둔다)
const STOCK_DAYS_FOOD := 2.0
const STOCK_DAYS_MADE := 1.5
## 고철은 먹어 없어지지 않아서 "며칠치"가 없다. 일손을 나눌 때는 이만큼을 하루치로 쳐서 다른 일과 견준다
## (전에는 늘 맨 뒤로 밀려, 약초밭·식림지가 있으면 고철 작업장에 사람이 한 번도 붙지 않았다).
const SCRAP_DAY := 50.0
const HERB_IDLE_DAYS := 2.0
## 나무꾼은 목재가 이만큼은 쌓여 있어야 다른 일을 도우러 간다
const HELP_WOOD_STOCK := 40.0

var res: Dictionary = {}
var caps := {}   # 자원마다 저장 한도 (_update_caps 가 채운다)
## [{ "name": String, "job": int(건물 id, -1이면 쉬는 중), "joined": float(합류한 elapsed),
##    "away": bool(원정 중), "role": String(Defs.ROLES), "xp": { 직업: float }, "progress": float(베기·깨기 진행) }]
var survivors: Array[Dictionary] = []
## 건물 id → { "type": String, "level": int, "x": int, "y": int }. (x, y) 는 차지하는 칸들 중 맨 위 칸.
## id 0 은 항상 모닥불. 나무와 잔해 더미도 건물로 다룬다.
var buildings: Dictionary = {}
## 마을이 세워진 뒤 흐른 게임 시간(초)
var elapsed: float = 0.0

## 현재 초당 순변화량 (UI 표시용, simulate가 갱신)
var rates: Dictionary = {}
var efficiency: float = 1.0
var fire_lit: bool = true
## 연료가 떨어져 난로에 목재를 그대로 넣고 있는지
var burning_wood: bool = false
var _reassign_timer := 0.0
var starving: bool = false

## 다시 켰을 때 꺼져 있던 동안의 요약. 없으면 빈 Dictionary.
## { "seconds": float, "delta": {res: float}, "arrivals": Array[String] }
var offline_summary: Dictionary = {}

## 진행 중인 원정 [{ "dest": String, "members": Array(이름), "remaining": float, "total": float }]
var expeditions: Array[Dictionary] = []
## 돌아온 원정의 결과. 플레이어가 확인하면 지운다 (자원과 장비는 돌아온 순간 이미 더해져 있다).
## [{ "dest", "members", "loot": {자원: int}, "gear": Array(장비 id), "poor": bool }]
var reports: Array[Dictionary] = []
## 아무도 끼지 않은(남는) 장비: id → 개수. 생존자가 낀 장비는 그 사람의 "gear" { 칸: id } 에 있다.
var gear: Dictionary = {}
## 남는 장비를 알아서 나눠 주는지 (설정에서 끄면 생존자 메뉴에서 직접 끼우고 뺀다)
var auto_gear: bool = true
## 약초밭에서 다음 약 하나까지 쌓인 일(초)
var herb_progress: float = 0.0
var auto_medicine: bool = true      # 병났거나 아픈 사람에게 약을 알아서 준다 (설정에서 끌 수 있다)
var nursery_progress: float = 0.0   # 식림지에서 다음 나무가 자란 정도 (초)
var nursery_trees: int = 0          # 식림지에 다 자라 서 있는 나무
## 가진 희귀 광물: id → 개수 (Defs.MINERALS)
var minerals: Dictionary = {}
## 광물로 한 개량: id → 단계 (Defs.UPGRADES)
var upgrades: Dictionary = {}
## 결정 대기열: 플레이어가 고를 일 [{ "id": String(Defs.EVENTS), "until": float(이 elapsed 까지 안 고르면 기본 선택), "who": String }]
var decisions: Array[Dictionary] = []
## 마지막으로 정한 일의 결과 한 줄
var last_decision_result := ""
## 다음 결정할 일이 생길 때까지 남은 시간(초)
var _event_timer := Defs.FIRST_EVENT_SECONDS
## 자리를 비운 동안 저절로 정한 일 (요약에 보여 준다)
var _decided_log: Array[String] = []

## 이번 계산 구간에서 비가 온 시간의 비율 (0~1)
var _rain_share := 1.0

## 나무꾼·광부가 지금 향하는 건물 id { "tree": id, "rock": id } (없으면 -1)
var gather_targets := {"tree": -1, "rock": -1}
## 물자 나르는 일꾼 덕분에 빨라진 배수
var _haul := 1.0
var _pond_checked_level := -1
var _pond_on_land := false
var _river_on_land := false

var _next_id := 1
var _occupied: Dictionary = {}  # Vector2i → 건물 id
var _tick_accum := 0.0
var _arrival_timer := 0.0
var _arrivals_log: Array[String] = []
var _quiet := false  # 오프라인 진행 중에는 알림을 보내지 않는다


func _ready() -> void:
	if not load_game():
		new_game()
	_update_rates()
	var autosave := Timer.new()
	autosave.wait_time = AUTOSAVE_SECONDS
	autosave.autostart = true
	autosave.timeout.connect(save_game)
	add_child(autosave)


func _process(delta: float) -> void:
	_tick_accum += delta
	var ticked := false
	while _tick_accum >= TICK_SECONDS:
		_tick_accum -= TICK_SECONDS
		simulate(TICK_SECONDS)
		ticked = true
	if ticked:
		changed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()


# --- 새 게임 ---------------------------------------------------------------

func new_game() -> void:
	res = {"food": 20.0, "water": 20.0, "scrap": 35.0, "fuel": 15.0, "wood": 15.0}
	minerals = {}
	upgrades = {}
	buildings = {}
	_occupied = {}
	_next_id = 1
	_place_starting_village(["shelter", "garden", "water_collector", "woodpile"])
	if _nearest_of("cave") < 0:  # 처음 땅에 동굴이 하나는 있게 한다 (난로에서 오른쪽으로 조금 떨어진 숲속)
		var c := Defs.LAND_CENTER_V / 2
		var spot := find_spot("cave", Vector2i(c + 5, c - 5))
		if spot.x > -9999:
			_add_building("cave", 1, spot)
	_ensure_bridge()
	herb_progress = 0.0
	nursery_progress = 0.0
	nursery_trees = 0
	expeditions.clear()
	reports.clear()
	decisions.clear()
	_event_timer = Defs.FIRST_EVENT_SECONDS
	gear = {}
	survivors.clear()
	for n: String in ["민수", "지아", "순자 할머니"]:
		survivors.append(_new_survivor(n, 0.0, "lumberjack" if n == "민수" else "worker"))
	elapsed = 0.0
	_arrival_timer = 0.0
	assign_jobs()


## 땅 한가운데에 모닥불을 놓고, 그 둘레에 건물들을 놓고, 남은 땅은 숲(나무·잔해·폐건물)으로 채운다.
## types 의 원소는 건물 이름 또는 { "type", "level" }.
func _place_starting_village(types: Array, campfire_level := 1) -> void:
	var c := Defs.LAND_CENTER_V / 2
	var center := Vector2i(c, c)
	buildings[0] = {"type": "campfire", "level": campfire_level, "x": c - 1, "y": c - 1}
	_rebuild_occupied()
	for t in types:
		var type: String = t if t is String else t["type"]
		var level: int = 1 if t is String else int(t["level"])
		var spot := find_spot(type, center, 2)
		if spot.x > -9999:
			_add_building(type, level, spot)
	_claim_wild(0, center)


## 새로 땅이 된 칸(old_level 때는 땅이 아니던 칸)에 서 있던 것들을 실제 나무·잔해·폐건물로 만든다.
## clear_around 가 있으면 그 둘레는 빈 터로 둔다 (마을을 처음 세울 때).
func _claim_wild(old_level: int, clear_around := Vector2i(-10000, -10000)) -> void:
	var level := campfire_level()
	var rows := Defs.land_rows(level)
	var half := Defs.land_half_width(level)
	for v in range(rows.x, rows.y):
		for u in range(-half, half + 1):
			if posmod(u + v, 2) == 1:
				continue
			var cell := Vector2i((u + v) / 2, (v - u) / 2)
			if old_level > 0 and Defs.is_land_at(cell, old_level):
				continue
			var d := cell - clear_around
			if absi(d.x - d.y) < 13 and absi(d.x + d.y) < 9:
				continue
			var type := Defs.wild_object(cell)
			if type != "" and can_place(type, cell, -1, false):
				_add_building(type, 1, cell)


# --- 조회 ------------------------------------------------------------------

func get_day() -> int:
	return int(elapsed / SECONDS_PER_DAY) + 1


## 지금 시각 (0~24)
func hour() -> float:
	return fposmod(DAY_START_HOUR + elapsed / (SECONDS_PER_DAY / 24.0), 24.0)


func is_night() -> bool:
	var h := hour()
	return h >= NIGHT_FROM or h < DAY_START_HOUR


## 화면을 어둡게 할 정도 (0 낮 ~ 1 한밤). 해 질 녘과 새벽 한 시간 동안 서서히 바뀐다.
func darkness() -> float:
	var h := hour()
	if h >= NIGHT_FROM - 1.0:
		return clampf(h - (NIGHT_FROM - 1.0), 0.0, 1.0)
	if h < DAY_START_HOUR:
		return clampf(DAY_START_HOUR - h, 0.0, 1.0)
	return 0.0


func campfire_level() -> int:
	return int(buildings[0]["level"])


## 지을 수 있는 땅인지 (개척한 범위 안이고 물이 아님)
func is_land(cell: Vector2i) -> bool:
	return Defs.is_land_at(cell, campfire_level()) and not Defs.is_water(cell)


## 그 칸에 있는 건물 id. 없으면 -1.
func building_at(cell: Vector2i) -> int:
	return _occupied.get(cell, -1)


## 그 칸에 건물을 놓을 수 있는가. 나무·잔해 더미는 건물을 놓으면 저절로 치워지므로 빈 칸으로 친다
## (allow_clear 가 false 면 그것들도 막힌 것으로 본다). ignore_id 는 옮기는 중인 건물.
func cell_free(cell: Vector2i, ignore_id := -1, allow_clear := true) -> bool:
	if not is_land(cell):
		return false
	var other: int = _occupied.get(cell, -1)
	if other < 0 or other == ignore_id:
		return true
	return allow_clear and Defs.BUILDINGS[buildings[other]["type"]].get("clearable", false)


## type 건물을 cell(맨 위 칸)에 놓을 수 있는가.
func can_place(type: String, cell: Vector2i, ignore_id := -1, allow_clear := true) -> bool:
	var n := Defs.building_size(type)
	for dx in n:
		for dy in n:
			if not cell_free(cell + Vector2i(dx, dy), ignore_id, allow_clear):
				return false
	if Defs.BUILDINGS[type].get("needs_shore", false) and not _touches_water(cell, n):
		return false
	return true


## cell 에서 시작하는 n x n 자리가 물 칸과 변으로 맞닿았는지
func _touches_water(cell: Vector2i, n: int) -> bool:
	for i in n:
		for edge: Vector2i in [Vector2i(i, -1), Vector2i(i, n), Vector2i(-1, i), Vector2i(n, i)]:
			if Defs.is_water(cell + edge):
				return true
	return false


## 건물을 놓을 자리에 있던 나무·잔해 더미를 치우고 거기서 나온 자원을 더한다.
func _clear_for(type: String, cell: Vector2i, ignore_id := -1) -> void:
	var n := Defs.building_size(type)
	var gained := {}
	for dx in n:
		for dy in n:
			var other: int = _occupied.get(cell + Vector2i(dx, dy), -1)
			if other < 0 or other == ignore_id or not buildings.has(other):
				continue
			var gain := Defs.salvage(buildings[other]["type"])
			for k: String in gain:
				res[k] = float(res[k]) + float(gain[k])
				gained[k] = int(gained.get(k, 0)) + int(gain[k])
			buildings.erase(other)
	if not gained.is_empty():
		_rebuild_occupied()
		_notice("자리를 치웠습니다: %s" % Defs.format_cost(gained))


## near 에서 가까운 순서로 type 을 놓을 수 있는 칸을 찾는다. gap 만큼 다른 건물과 띄운다.
## 없으면 Vector2i(-10000, -10000).
func find_spot(type: String, near: Vector2i, gap := 0) -> Vector2i:
	var n := Defs.building_size(type)
	var best := Vector2i(-10000, -10000)
	var best_d := INF
	var half := Defs.land_half_width(campfire_level())
	var rows := Defs.land_rows(campfire_level())
	for v in range(rows.x, rows.y):
		for u in range(-half, half + 1):
			if posmod(u + v, 2) == 1:
				continue
			var cell := Vector2i((u + v) / 2, (v - u) / 2)
			if not can_place(type, cell, -1, false):
				continue
			var crowded := false
			for dx in range(-gap, n + gap):
				for dy in range(-gap, n + gap):
					if _occupied.has(cell + Vector2i(dx, dy)):
						crowded = true
			if crowded:
				continue
			# 화면에서의 거리 (가로가 세로의 두 배)
			var d := cell - near
			var dist := absf(d.x - d.y) * 0.5 + absf(d.x + d.y) * 1.2
			if dist < best_d:
				best_d = dist
				best = cell
	return best


func capacity() -> int:
	var total := 0
	for i: int in buildings:
		total += Defs.capacity(buildings[i]["type"], buildings[i]["level"])
	return total


func workers_at(id: int) -> Array[String]:
	var out: Array[String] = []
	for s in survivors:
		if s["job"] == id:
			out.append(s["name"])
	return out


func _new_survivor(survivor_name: String, joined: float, role := "worker") -> Dictionary:
	return {"name": survivor_name, "job": -1, "joined": joined, "away": false,
			"role": role if Defs.ROLES.has(role) else "worker", "xp": {}, "progress": 0.0,
			"health": 100.0, "sick": false, "gear": {}}


# --- 직업 --------------------------------------------------------------------

func role_of(s: Dictionary) -> String:
	return s.get("role", "worker")


func role_xp(s: Dictionary, role := "") -> float:
	return float(s["xp"].get(role if role != "" else role_of(s), 0.0))


func role_level(s: Dictionary, role := "") -> int:
	return Defs.role_level(role_xp(s, role))


## 직업을 바꾼다. 경험치는 직업별로 남아 있어서 돌아오면 이어서 쓴다. 원정 중에는 바꿀 수 없다.
func set_role(index: int, role: String) -> bool:
	if index < 0 or index >= survivors.size() or not Defs.ROLES.has(role):
		return false
	var s: Dictionary = survivors[index]
	if s["away"]:
		notice.emit("원정 중에는 직업을 바꿀 수 없습니다.")
		return false
	if role_of(s) == role:
		return false
	s["role"] = role
	s["progress"] = 0.0
	assign_jobs()
	_after_action()
	notice.emit("%s: 이제 %s (숙련 %d단계)" % [s["name"], Defs.ROLES[role]["name"], role_level(s)])
	return true


## 지금 하고 있는 일을 한 줄로
func activity_of(s: Dictionary) -> String:
	if s["away"]:
		return "원정 중"
	if is_sick(s):
		return "앓아누워 쉬는 중"
	if is_helping(s):
		var where := "물 긷기"
		if buildings.has(s["job"]):
			where = Defs.building_name(buildings[s["job"]]["type"])
		return "일손이 모자라 돕는 중: %s" % where
	match role_of(s):
		"lumberjack":
			return "나무 베는 중" if gather_targets.get("tree", -1) >= 0 else "숲 가장자리에서 나무 베는 중 (느림)"
		"miner":
			if mining_cave():
				return "동굴 안에서 광물 캐는 중"
			return "잔해 깨는 중" if gather_targets.get("rock", -1) >= 0 else "숲 가장자리에서 잔해 찾는 중 (느림)"
		"scout":
			return "마을에서 대기 중"
	if buildings.has(s["job"]):
		var type: String = buildings[s["job"]]["type"]
		if type == "woodpile" and float(res.get("wood", 0.0)) <= 0.0:
			return "장작 패는 곳 (목재가 없어 쉬는 중)"
		return Defs.building_name(type)
	if stock_days("water") >= STOCK_DAYS:
		return "물자 나르기 (물은 넉넉함)"
	if land_has_river():
		return "강에서 물 긷기, 물자 나르기"
	return "연못에서 물 긷기, 물자 나르기" if _land_has_pond() else "숲 속 연못에서 물 긷기 (멀어서 느림), 물자 나르기"


## 화면에서 그 사람이 서 있을 건물 id (없으면 난로 0)
func work_building(s: Dictionary) -> int:
	if is_sick(s):
		return 0
	match acting_role(s):
		"lumberjack":
			return maxi(int(gather_targets.get("tree", -1)), 0)
		"miner":
			return maxi(int(gather_targets.get("rock", -1)), 0)
		"scout":
			return 0
	return int(s["job"]) if buildings.has(s["job"]) else 0


## 난로에서 가장 가까운 그 종류의 건물(나무·잔해). 없으면 -1.
func _nearest_of(type: String, skip_deep := false) -> int:
	var fire := Vector2(buildings[0]["x"], buildings[0]["y"])
	var best := -1
	var best_d := INF
	for id: int in buildings:
		var b: Dictionary = buildings[id]
		if b["type"] != type or (skip_deep and int(b["level"]) >= 2):
			continue
		var d := fire.distance_squared_to(Vector2(b["x"], b["y"]))
		if d < best_d or (d == best_d and id < best):
			best_d = d
			best = id
	return best


## 건물 일이 없는 일꾼 한 사람이 초당 긷는 물. 마을 땅에 연못이 없으면 숲 속 연못까지 다녀오느라 느리다.
func _fetch_rate() -> float:
	if land_has_river():
		return Defs.FETCH_WATER * Defs.RIVER_FETCH
	return Defs.FETCH_WATER * (1.0 if _land_has_pond() else Defs.EDGE_SPEED)


## 나무꾼·광부가 다음에 갈 곳. 광부는 마을 땅에 동굴이 있으면 동굴로 간다.
func _gather_target(type: String) -> int:
	if type == "rock":
		if bridge_fixed() and deep_cave() >= 0:
			return deep_cave()   # 다리를 건널 수 있으면 광맥이 좋은 강 건너 동굴로 간다
		var cave := _nearest_of("cave", true)
		if cave >= 0:
			return cave
	var found := _nearest_of(type)
	if type == "tree" and found < 0 and (nursery_trees > 0 or nursery_power() > 0.0):
		return _nearest_of("nursery")   # 땅에 벨 나무가 없으면 식림지에서 기른 나무를 벤다 (자라는 중이면 곁에서 기다린다)
	return found


func _cave_scrap() -> int:
	return Defs.DEEP_CAVE_SCRAP if is_deep_cave(int(gather_targets.get("rock", -1))) else Defs.SCRAP_PER_CAVE


## 광부가 지금 동굴에서 캐고 있는지
func mining_cave() -> bool:
	var id := int(gather_targets.get("rock", -1))
	return buildings.has(id) and buildings[id]["type"] == "cave"


## 광부 한 사람이 한 번 캘 때 희귀 광물을 찾을 확률
func ore_chance(s: Dictionary, in_cave: bool) -> float:
	var deep := Defs.DEEP_CAVE_ORE if in_cave and is_deep_cave(int(gather_targets.get("rock", -1))) else 0.0
	return (Defs.CAVE_ORE_CHANCE if in_cave else 0.0) + deep + Defs.ORE_CHANCE_PER_LEVEL * (role_level(s, "miner") - 1) + upgrade_bonus("drill")


## 먹을 것·물·연료가 곧 바닥나는데 일꾼이 모자라면, 다른 직업도 하던 일을 두고 일꾼 일을 돕는다.
func is_helping(s: Dictionary) -> bool:
	return bool(s.get("helping", false)) and not s.get("away", false)


## 지금 실제로 하는 일의 직업 (돕는 중이면 일꾼)
func acting_role(s: Dictionary) -> String:
	return "worker" if is_helping(s) else role_of(s)


func _land_has_pond() -> bool:
	var level := campfire_level()
	if level != _pond_checked_level:
		_pond_checked_level = level
		_pond_on_land = false
		_river_on_land = false
		var half := Defs.land_half_width(level)
		var rows := Defs.land_rows(level)
		for v in range(rows.x, rows.y):
			for u in range(-half, half + 1):
				if posmod(u + v, 2) == 0 and Defs.is_water(Vector2i((u + v) / 2, (v - u) / 2)):
					_pond_on_land = true
					if Defs.is_river(Vector2i((u + v) / 2, (v - u) / 2)):
						_river_on_land = true
	return _pond_on_land


## 마을 땅에 강이 흐르는지
func land_has_river() -> bool:
	return _land_has_pond() and _river_on_land


## 일한 만큼 경험치를 쌓고, 나무꾼과 광부가 다 베거나 깬 것을 땅에서 치운다.
func _tick_roles(seconds: float) -> void:
	var removed := false
	for s in survivors:
		var role := role_of(s)
		if s["away"]:
			s["xp"]["scout"] = role_xp(s, "scout") + seconds
			continue
		if is_sick(s):
			continue
		if role == "scout" or is_helping(s):
			continue  # 원정대는 원정을 나가야 경험이 쌓인다. 일손을 돕는 동안에는 제 일의 경험이 쌓이지 않는다
		var before := role_level(s)
		s["xp"][role] = role_xp(s) + seconds
		if role_level(s) > before:
			_notice("%s: %s 숙련 %d단계!" % [s["name"], Defs.ROLES[role]["name"], role_level(s)])
		if role != "lumberjack" and role != "miner":
			continue
		var type := "tree" if role == "lumberjack" else "rock"
		var need := Defs.CHOP_SECONDS if role == "lumberjack" else Defs.MINE_SECONDS
		s["progress"] = float(s["progress"]) + seconds * _haul * efficiency * _gather_speed(role) * work_power(s)
		while true:
			var target := _gather_target(type)
			var in_cave: bool = target >= 0 and buildings[target]["type"] == "cave"
			var cost := need if target >= 0 else need / Defs.EDGE_SPEED
			if target >= 0 and buildings[target]["type"] == "nursery" and nursery_trees <= 0:
				s["progress"] = 0.0   # 다음 나무가 자랄 때까지 기다린다 (자란 뒤에 베기 시작한다)
				break
			if float(s["progress"]) < cost:
				break
			s["progress"] = float(s["progress"]) - cost
			if target >= 0 and buildings[target]["type"] == "nursery":
				nursery_trees = maxi(nursery_trees - 1, 0)
				removed = true
				if nursery_trees == Defs.NURSERY_STOCK - 1:
					assign_jobs()   # 자리가 났으니 다시 기른다
			elif target >= 0 and not in_cave:
				buildings.erase(target)
				_rebuild_occupied()
				removed = true
			if randf() < Defs.INJURY_CHANCE:
				_hurt(s, Defs.INJURY_HEALTH)
				_notice("%s이(가) %s 다쳤습니다." % [s["name"], "나무를 베다" if role == "lumberjack" else "돌을 캐다"])
			if role == "miner" and randf() < ore_chance(s, in_cave):
				var found_id := Defs.roll_mineral()
				minerals[found_id] = int(minerals.get(found_id, 0)) + 1
				_notice("%s이(가) %s %s을(를) 찾았습니다!" % [s["name"], "동굴에서" if in_cave else "잔해 속에서", Defs.MINERALS[found_id]["name"]])
	if removed:
		_update_rates()


## 마을에 있는(원정 중이 아닌) 생존자 수
func present_count() -> int:
	var n := 0
	for s in survivors:
		if not s.get("away", false):
			n += 1
	return n


## 남는(아무도 끼지 않은) 장비의 수
func gear_count(id: String) -> int:
	return int(gear.get(id, 0))


## 마을이 가진 장비의 수 (남는 것 + 생존자가 낀 것)
func gear_total(id: String) -> int:
	var n := gear_count(id)
	for s in survivors:
		for slot: String in s.get("gear", {}):
			if s["gear"][slot] == id:
				n += 1
	return n


## 마을이 가진 장비 모두: id → 개수 (남는 것 + 생존자가 낀 것)
func gear_totals() -> Dictionary:
	var out := {}
	for id: String in Defs.GEAR_ORDER:
		if gear_total(id) > 0:
			out[id] = gear_total(id)
	return out


## 그 칸에 끼우는 장비 id (칸마다 한 가지)
func gear_for_slot(slot: String) -> String:
	for id: String in Defs.GEAR_ORDER:
		if Defs.GEAR[id].get("slot", "") == slot:
			return id
	return ""


func set_auto_gear(on: bool) -> void:
	auto_gear = on
	_after_action()


## 그 사람이 그 장비를 끼고 있는지
func has_gear(s: Dictionary, id: String) -> bool:
	return (s.get("gear", {}) as Dictionary).values().has(id)


## 그 사람이 그 칸에 낀 장비 id (없으면 "")
func equipped(s: Dictionary, slot: String) -> String:
	return String(s.get("gear", {}).get(slot, ""))


## 남는 장비 하나를 index 번째 사람에게 끼운다. 그 칸에 다른 것이 있으면 빼서 남는 쪽에 둔다. 원정 중이면 못 한다.
func equip(index: int, id: String) -> bool:
	if index < 0 or index >= survivors.size() or not Defs.GEAR.has(id) or not Defs.GEAR[id].has("slot"):
		return false
	var s: Dictionary = survivors[index]
	if s.get("away", false) or gear_count(id) <= 0:
		return false
	var slot: String = Defs.GEAR[id]["slot"]
	_take_off(s, slot)
	_put_on(s, id)
	_after_action()
	return true


## index 번째 사람의 그 칸에서 장비를 빼 남는 쪽에 둔다.
func unequip(index: int, slot: String) -> bool:
	if index < 0 or index >= survivors.size():
		return false
	var s: Dictionary = survivors[index]
	if s.get("away", false) or equipped(s, slot) == "":
		return false
	_take_off(s, slot)
	_after_action()
	return true


func _put_on(s: Dictionary, id: String) -> void:
	gear[id] = gear_count(id) - 1
	if gear_count(id) <= 0:
		gear.erase(id)
	if not s.has("gear"):
		s["gear"] = {}
	s["gear"][Defs.GEAR[id]["slot"]] = id


func _take_off(s: Dictionary, slot: String) -> void:
	var id := equipped(s, slot)
	if id == "":
		return
	s["gear"].erase(slot)
	gear[id] = gear_count(id) + 1


## 그 장비가 그 사람에게 쓸모 있는지: 배낭·신발은 원정대, 연장 세트는 마을 일을 하는 사람
func _gear_suits(s: Dictionary, id: String) -> bool:
	var scout := role_of(s) == "scout"
	return scout if Defs.GEAR[id]["who"] == "scout" else not scout


## 남는 장비를 알아서 나눠 준다 (auto_gear 일 때). 쓸모없는 사람이 낀 것(직업을 바꾼 경우)은 먼저 거둔다.
## 숙련 단계가 높은 사람부터 받는다 (원정대는 숙련이 높은 사람부터 뽑히므로 원정에 나갈 사람이 먼저 받는다).
## 원정 중인 사람의 장비는 건드리지 않는다.
func _distribute_gear() -> void:
	if not auto_gear:
		return
	for s in survivors:
		if s.get("away", false):
			continue
		for slot: String in (s.get("gear", {}) as Dictionary).keys():
			if not _gear_suits(s, s["gear"][slot]):
				_take_off(s, slot)
	var order: Array[Dictionary] = []
	for s in survivors:
		if not s.get("away", false):
			order.append(s)
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return role_xp(a) > role_xp(b))
	for id: String in Defs.GEAR_ORDER:
		if not Defs.GEAR[id].has("slot"):
			continue
		for s in order:
			if gear_count(id) <= 0:
				break
			if _gear_suits(s, id) and equipped(s, Defs.GEAR[id]["slot"]) == "":
				_put_on(s, id)


## 일 능률: 건강에 따른 배수에 연장 세트를 더한다
func work_power(s: Dictionary) -> float:
	return health_work(s) * (1.0 + (Defs.TOOLS_BONUS if has_gear(s, "tools") else 0.0))


func can_afford(cost: Dictionary) -> bool:
	for k: String in cost:
		if res.get(k, 0.0) < float(cost[k]):
			return false
	return true


# --- 개량 ------------------------------------------------------------------

func upgrade_level(id: String) -> int:
	return int(upgrades.get(id, 0))


## 그 개량이 지금 주는 효과 (단계 x 단계당 양). 예: 도끼 2단계 = 0.4
func upgrade_bonus(id: String) -> float:
	return float(Defs.UPGRADES[id]["per_level"]) * upgrade_level(id)


## 한 단계 올릴 수 없는 이유. 올릴 수 있으면 "".
func upgrade_blocker(id: String) -> String:
	var level := upgrade_level(id)
	if level >= int(Defs.UPGRADES[id]["max"]):
		return "최고 단계"
	var cost := Defs.upgrade_cost(id, level)
	if int(minerals.get(cost["mineral"], 0)) < int(cost["count"]):
		return "%s 부족" % Defs.MINERALS[cost["mineral"]]["name"]
	if not can_afford(cost["res"]):
		return "자원 부족"
	return ""


func buy_upgrade(id: String) -> bool:
	if not Defs.UPGRADES.has(id) or upgrade_blocker(id) != "":
		return false
	var cost := Defs.upgrade_cost(id, upgrade_level(id))
	_pay(cost["res"])
	minerals[cost["mineral"]] = int(minerals.get(cost["mineral"], 0)) - int(cost["count"])
	if int(minerals[cost["mineral"]]) <= 0:
		minerals.erase(cost["mineral"])
	upgrades[id] = upgrade_level(id) + 1
	assign_jobs()
	_after_action()
	notice.emit("%s %d단계" % [Defs.UPGRADES[id]["name"], upgrade_level(id)])
	return true


## 난로가 초당 태우는 연료 (단열 개량 반영)
func fire_fuel() -> float:
	return (Defs.CAMPFIRE_FUEL_BASE + Defs.CAMPFIRE_FUEL_PER_LEVEL * (campfire_level() - 1)) * (1.0 - upgrade_bonus("stove")) * (Defs.NIGHT_FUEL if is_night() else 1.0)


## 나무꾼·광부의 도구 개량 배수
func _gather_speed(role: String) -> float:
	return 1.0 + upgrade_bonus("axe" if role == "lumberjack" else "pick")


# --- 행동 ------------------------------------------------------------------

## type 건물을 cell(맨 위 칸)에 짓는다. 지은 건물 id 를 돌려준다 (실패하면 -1).
func build(type: String, cell: Vector2i) -> int:
	if not Defs.BUILDINGS[type].get("buildable", false):
		return -1
	if not can_place(type, cell):
		notice.emit("여기에는 지을 수 없어요.")
		return -1
	var cost := Defs.cost(type, 0)
	if not can_afford(cost):
		notice.emit("자원이 모자랍니다.")
		return -1
	_pay(cost)
	_clear_for(type, cell)
	var id := _add_building(type, 1, cell)
	assign_jobs()
	_after_action()
	if not Defs.BUILDINGS[type].get("repeat", false):
		notice.emit("%s을(를) 지었습니다." % Defs.building_name(type))
	return id


func move(id: int, cell: Vector2i) -> bool:
	if not buildings.has(id):
		return false
	var b: Dictionary = buildings[id]
	if not can_place(b["type"], cell, id):
		notice.emit("여기에는 놓을 수 없어요.")
		return false
	_clear_for(b["type"], cell, id)
	b["x"] = cell.x
	b["y"] = cell.y
	_rebuild_occupied()
	_after_action()
	return true


## 건물을 치운다. 모닥불은 치울 수 없다. 얻는 자원은 Defs.salvage 참고.
func demolish(id: int) -> bool:
	if id == 0 or not buildings.has(id):
		return false
	var type: String = buildings[id]["type"]
	if Defs.BUILDINGS[type].get("permanent", false):
		return false
	var gain := Defs.salvage_at(type, int(buildings[id]["level"]))
	for k: String in gain:
		res[k] = float(res[k]) + float(gain[k])
	buildings.erase(id)
	_rebuild_occupied()
	assign_jobs()
	_after_action()
	if not gain.is_empty():
		notice.emit("%s 정리: %s" % [Defs.building_name(type), Defs.format_cost(gain)])
	return true


## 폐건물을 고쳐 다른 건물(같은 크기)로 쓴다. option 은 Defs 의 "repair" 목록 중 하나.
func repair(id: int, option: Dictionary) -> bool:
	if not buildings.has(id):
		return false
	var b: Dictionary = buildings[id]
	if not Defs.BUILDINGS[b["type"]].get("repair", []).has(option):
		return false
	var cost: Dictionary = option["cost"]
	if not can_afford(cost):
		notice.emit("자원이 모자랍니다.")
		return false
	_pay(cost)
	b["type"] = String(option["into"])
	b["level"] = 1
	assign_jobs()
	_after_action()
	notice.emit("폐건물을 고쳐 %s(으)로 씁니다." % Defs.building_name(b["type"]))
	return true


## 그 벽·출입문과 이어져 있고 레벨이 같은 벽·출입문들 (한꺼번에 올린다)
func fence_group(id: int) -> Array[int]:
	var out: Array[int] = []
	if not buildings.has(id) or not buildings[id]["type"] in ["wall", "gate"]:
		return out
	var level := int(buildings[id]["level"])
	var seen := {id: true}
	var queue: Array[int] = [id]
	while not queue.is_empty():
		var at: int = queue.pop_back()
		out.append(at)
		var c := Vector2i(buildings[at]["x"], buildings[at]["y"])
		for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var nb: int = _occupied.get(c + step, -1)
			if nb >= 0 and not seen.has(nb) and buildings.has(nb) and buildings[nb]["type"] in ["wall", "gate"] and int(buildings[nb]["level"]) == level:
				seen[nb] = true
				queue.append(nb)
	return out


func fence_cost(id: int) -> Dictionary:
	var total := {}
	for i in fence_group(id):
		var cost := Defs.cost(buildings[i]["type"], buildings[i]["level"])
		for k: String in cost:
			total[k] = int(total.get(k, 0)) + int(cost[k])
	return total


## 이어진 벽과 문을 한 단계 올린다 (철판을 덧대고, 그다음 철조망을 두른다)
func upgrade_fence(id: int) -> bool:
	var group := fence_group(id)
	if group.is_empty() or int(buildings[id]["level"]) >= Defs.max_level(buildings[id]["type"]):
		return false
	var cost := fence_cost(id)
	if not can_afford(cost):
		return false
	_pay(cost)
	for i in group:
		buildings[i]["level"] = int(buildings[i]["level"]) + 1
	_after_action()
	notice.emit("벽 %d칸: %s." % [group.size(), Defs.FENCE_STAGES[int(buildings[id]["level"])]])
	return true


func upgrade(id: int) -> bool:
	if not buildings.has(id):
		return false
	var p: Dictionary = buildings[id]
	var cap := Defs.max_level(p["type"])
	if cap > 0 and int(p["level"]) >= cap:
		return false
	if p["type"] == "bridge" and campfire_level() < Defs.BRIDGE_LEVEL:
		return false  # 강까지 손이 닿아야 고친다
	var cost := Defs.cost(p["type"], p["level"])
	if not can_afford(cost):
		return false
	_pay(cost)
	p["level"] = int(p["level"]) + 1
	if id == 0:
		_claim_wild(int(p["level"]) - 1)
	assign_jobs()
	_after_action()
	if id == 0:
		notice.emit("마을 등급 %d! 땅이 넓어졌습니다." % p["level"])
	elif p["type"] == "bridge":
		notice.emit("다리를 고쳤습니다. 원정이 %d%% 빨라집니다." % int(Defs.BRIDGE_EXPEDITION * 100.0))
	else:
		notice.emit("%s Lv.%d" % [Defs.building_name(p["type"]), p["level"]])
	return true


## 강 위에 옛 다리가 하나 있게 한다 (새 게임, 다리가 생기기 전 저장 파일).
func _ensure_bridge() -> void:
	if _nearest_of("bridge") < 0:
		_add_building("bridge", 1, Defs.BRIDGE_CELL)
	if deep_cave() < 0:
		_add_building("cave", 2, Defs.DEEP_CAVE_CELL)   # 강 건너 깊은 동굴 (레벨 2 동굴)


## 강 건너 깊은 동굴의 id (없으면 -1)
func deep_cave() -> int:
	for id: int in buildings:
		if buildings[id]["type"] == "cave" and int(buildings[id]["level"]) >= 2:
			return id
	return -1


## 그 건물이 깊은 동굴인지
func is_deep_cave(id: int) -> bool:
	return buildings.has(id) and buildings[id]["type"] == "cave" and int(buildings[id]["level"]) >= 2


## 다리를 고쳤는지
func bridge_fixed() -> bool:
	var id := _nearest_of("bridge")
	return id >= 0 and int(buildings[id]["level"]) >= 2


func _add_building(type: String, level: int, cell: Vector2i) -> int:
	var id := _next_id
	_next_id += 1
	buildings[id] = {"type": type, "level": level, "x": cell.x, "y": cell.y}
	_rebuild_occupied()
	return id


## 광장이 2x2 에서 3x3 칸으로 커졌다: 예전 저장 파일에서 새로 차지하게 된 칸에 있던 것을 치우거나 옆으로 옮긴다.
func _fit_plaza() -> void:
	var p: Dictionary = buildings[0]
	var n := Defs.building_size("campfire")
	var movers: Array[int] = []
	for id: int in buildings.keys():
		if id == 0:
			continue
		var b: Dictionary = buildings[id]
		var m := Defs.building_size(b["type"])
		if int(b["x"]) + m <= int(p["x"]) or int(b["x"]) >= int(p["x"]) + n or int(b["y"]) + m <= int(p["y"]) or int(b["y"]) >= int(p["y"]) + n:
			continue
		if Defs.BUILDINGS[b["type"]].get("buildable", false):
			movers.append(id)
		else:
			buildings.erase(id)   # 나무·바위·잔해는 치운다
	for id in movers:
		var b: Dictionary = buildings[id]
		buildings.erase(id)
		_rebuild_occupied()
		var spot := find_spot(b["type"], Vector2i(int(p["x"]) + 1, int(p["y"]) + 1), 1)
		if spot.x > -9999:
			b["x"] = spot.x
			b["y"] = spot.y
		buildings[id] = b
	_rebuild_occupied()


func _rebuild_occupied() -> void:
	_occupied = {}
	for id: int in buildings:
		var b: Dictionary = buildings[id]
		var n := Defs.building_size(b["type"])
		for dx in n:
			for dy in n:
				_occupied[Vector2i(int(b["x"]) + dx, int(b["y"]) + dy)] = id


## 생존자를 일자리에 다시 배치한다.
## 한 명씩 배치하면서, 물·식량·연료 중 순변화가 NEED_MARGIN 아래인 것이 있으면
## 가장 모자란 자원을 만드는 건물에 먼저 보낸다. 모두 넉넉하면 일꾼이 적은 건물부터 채운다.
func assign_jobs() -> void:
	_distribute_gear()
	var was_helping := {}
	var pool: Array = []  # 일꾼 먼저, 그다음 급할 때 도울 사람들 (쉬는 원정대 → 광부 → 나무꾼)
	for role: String in ["worker", "scout", "miner", "lumberjack"]:
		for s in survivors:
			if role_of(s) == role and not s.get("away", false) and not is_sick(s):
				pool.append(s)
	for s in survivors:
		was_helping[s["name"]] = bool(s.get("helping", false))
		s["helping"] = false
		s["job"] = -1
	var order: Array[int] = []
	var keys := buildings.keys()
	keys.sort()
	var raining := is_raining()
	for t: String in Defs.JOB_PRIORITY:
		if Defs.BUILDINGS[t].get("needs_rain", false) and not raining:
			continue  # 비가 안 오면 수집기에는 사람을 두지 않는다
		for i: int in keys:
			if buildings[i]["type"] == t:
				order.append(i)
	var free := {}
	for i in order:
		free[i] = Defs.slots(buildings[i]["type"], buildings[i]["level"])

	# 일꾼이 없을 때의 생존 자원 순변화 (효율 패널티는 무시)
	var net := {"food": 0.0, "water": 0.0, "fuel": 0.0}
	for k: String in Defs.SURVIVOR_UPKEEP:
		net[k] -= float(Defs.SURVIVOR_UPKEEP[k]) * present_count()
	net["fuel"] -= fire_fuel()

	var assigned := {}
	for s in pool:
		# 건물 일자리는 일꾼이 맡는다. 다른 직업은 곧 바닥날 것이 있을 때만 돕는다
		# (3분 안에 바닥날 때 시작해서 6분치가 쌓일 때까지 계속 도와서 들락날락하지 않게 한다)
		var helper := role_of(s) != "worker"
		var limit := NEED_RUNWAY * (1.0 if not helper else (0.5 if was_helping[s["name"]] else 0.25))
		# 나무꾼의 목재가 곧 연료라서, 나무꾼은 연료 때문에는 돕지 않고 목재가 넉넉할 때만 돕는다
		var keeps_wood := role_of(s) == "lumberjack"
		if keeps_wood and float(res.get("wood", 0.0)) < HELP_WOOD_STOCK and not starving:
			continue  # (식량이나 물이 아예 바닥났으면 목재가 없어도 돕는다)
		var target := -1
		# 모자라는 것 가운데 쌓아 둔 양이 가장 빨리 바닥날 것부터 (넉넉히 쌓였으면 건너뛴다)
		var needs: Array = []
		for k: String in net:
			# 물은 비가 올 때만 모을 수 있으니, 비가 오는 동안에는 맑은 반나절을 넘길 만큼 더 쌓아 둔다
			var enough := limit * (2.5 if k == "water" and raining and not helper else 1.0)
			if keeps_wood and k == "fuel":
				continue
			if net[k] < NEED_MARGIN and _runway(k, net[k]) < enough:
				needs.append(k)
		needs.sort_custom(func(a, b): return _runway(a, net[a]) < _runway(b, net[b]))
		var fetch := false
		for k: String in needs:
			target = _free_producer(order, free, k)
			if target >= 0:
				break
			if k == "water":
				fetch = true  # 물을 모을 건물이 없으면(비가 안 오면) 건물 일을 맡기지 않고 연못에서 긷게 둔다
				break
		if helper and not fetch and target < 0:
			continue
		if helper:
			s["helping"] = true
			if not was_helping[s["name"]]:
				_notice("일손이 모자라 %s이(가) %s 일을 잠시 두고 돕습니다." % [s["name"], Defs.ROLES[role_of(s)]["name"]])
		if fetch:
			net["water"] += _fetch_rate()
			continue
		if target < 0:
			# 생존 자원이 넉넉하면 일꾼이 가장 적은 건물부터 (같으면 우선순위 순서)
			var least := INF
			for i in order:
				if free[i] <= 0 or _stocked(i):
					continue
				# 만드는 것이 가장 적게(며칠치인지로 따져서) 쌓인 건물부터. 이미 사람이 있으면 조금 뒤로 미룬다.
				# 먹고 마시고 때는 것이 모두 넉넉하면, 쌓아 둘수록 좋은 것(고철)을 만드는 건물로 간다.
				var days: float = _stock_days(i) + 0.25 * int(assigned.get(i, 0))
				if target < 0 or days < least:
					least = days
					target = i
		if target < 0:
			continue  # 남은 일자리가 없다
		s["job"] = target
		free[target] -= 1
		assigned[target] = assigned.get(target, 0) + 1
		var def: Dictionary = Defs.BUILDINGS[buildings[target]["type"]]
		var produce: Dictionary = def.get("produce", {})
		var consume: Dictionary = def.get("consume", {})
		for k: String in produce:
			if net.has(k):
				net[k] += float(produce[k]) * (Defs.RAIN_BOOST if def.get("needs_rain", false) else 1.0)
		for k: String in consume:
			if net.has(k):
				net[k] -= float(consume[k])


## 그 건물이 만드는 것이 이미 넉넉히 쌓여 있는지. 넉넉하면 급하지 않을 때는 사람을 두지 않는다.
## 먹고 마시는 것은 사흘치, 다른 자원을 써서 만드는 것(장작 패는 곳의 연료)은 하루 반치까지만 쌓는다
## (목재를 연료로 다 바꿔 버리지 않게). 고철처럼 줄지 않는 것은 얼마든지 쌓는다.
func _stocked(id: int) -> bool:
	var def: Dictionary = Defs.BUILDINGS[buildings[id]["type"]]
	if def.has("makes_gear"):
		return gear_count(def["makes_gear"]) >= Defs.HERB_STOCK or float(res.get("water", 0.0)) <= 0.0
	if def.get("meal", false):
		return minf(stock_days("food"), stock_days("water")) < Defs.MEAL_DAYS   # 남을 때만 밥을 짓는다
	if def.get("grows_trees", false):
		return nursery_trees >= Defs.NURSERY_STOCK or float(res.get("water", 0.0)) <= 0.0
	var days := _stock_days(id)
	var full: bool = not def.get("produce", {}).is_empty()
	for k: String in def.get("produce", {}):
		if not storage_full(k):
			full = false
	if full:
		return true   # 쌓아 둘 곳이 꽉 찼다: 더 만들어도 버려진다
	if def.get("produce", {}).has("scrap"):
		return false   # 고철은 쌓아 둘수록 좋다: 다른 것이 다 넉넉하면 여기로 온다
	if days == INF:
		return false
	if not def.get("consume", {}).is_empty() and def["produce"].has("fuel"):
		# 하루 반치를 두고, 마을 등급을 올리는 데 연료가 그보다 많이 들면 그만큼까지 팬다
		# (전에는 하루 반치에서 멈춰서 연료 567이 드는 10등급에 영영 닿지 못하고 목재만 쌓였다)
		return days >= STOCK_DAYS_MADE and float(res.get("fuel", 0.0)) >= _fuel_goal()
	for k: String in def.get("produce", {}):
		if stock_days(k) < (STOCK_DAYS_FOOD if k == "food" else STOCK_DAYS):
			return false
	return true


## 자원 하나가 지금 며칠치 쌓여 있는지. 줄지 않는 자원이면 아주 큰 값.
func stock_days(k: String) -> float:
	var drain := fire_fuel() if k == "fuel" else float(Defs.SURVIVOR_UPKEEP.get(k, 0.0)) * present_count()
	return float(res.get(k, 0.0)) / (drain * SECONDS_PER_DAY) if drain > 0.0 else INF


## 그 건물이 만드는 것이 지금 며칠치 쌓여 있는지 (여러 가지를 만들면 가장 적은 것). 쓰이지 않는 것만 만들면 아주 큰 값.
func _stock_days(id: int) -> float:
	if Defs.BUILDINGS[buildings[id]["type"]].has("makes_gear"):
		# 약 하나를 하루치로 친다. 지금 약이 필요한 사람이 없으면 미리 쌓아 두는 일이라 이틀치만큼 뒤로 미룬다
		# (전에는 약이 없으면 늘 맨 앞이라, 약초밭이 텃밭보다 일손을 많이 가져갔다).
		return float(gear_count(Defs.BUILDINGS[buildings[id]["type"]]["makes_gear"])) + (0.0 if _someone_needs_medicine() else HERB_IDLE_DAYS)
	if Defs.BUILDINGS[buildings[id]["type"]].get("meal", false):
		return Defs.MEAL_DAYS   # 먹고 마실 것이 하루 반치를 넘으면 그다음은 밥 짓기
	if Defs.BUILDINGS[buildings[id]["type"]].get("grows_trees", false):
		return 1.0 + nursery_trees   # 먹고 마실 것이 하루치를 넘으면 나무를 기른다
	var days := INF
	for k: String in Defs.BUILDINGS[buildings[id]["type"]].get("produce", {}):
		days = minf(days, float(res.get(k, 0.0)) / SCRAP_DAY if k == "scrap" else stock_days(k))
	return days


## 다음 마을 등급에 드는 연료 (저장 한도를 넘지 않게)
func _fuel_goal() -> float:
	return minf(float(Defs.cost("campfire", campfire_level()).get("fuel", 0)), storage_cap("fuel") - 1.0)


## 병났거나, 아프거나, 앓아누운 사람이 마을에 있는지 (약이 바로 쓰일 사람)
func _someone_needs_medicine() -> bool:
	for s in survivors:
		if not s.get("away", false) and (s.get("ill", false) or s.get("sick", false) or health(s) < Defs.HEALTH_ILL):
			return true
	return false


## 지금 쌓아 둔 양으로 버티는 시간(초). 줄지 않으면 아주 큰 값.
func _runway(resource: String, rate: float) -> float:
	return float(res.get(resource, 0.0)) / maxf(-rate, 0.0001)


func _free_producer(order: Array[int], free: Dictionary, resource: String) -> int:
	for i in order:
		if free[i] > 0 and Defs.BUILDINGS[buildings[i]["type"]].get("produce", {}).has(resource):
			return i
	return -1


# --- 시뮬레이션 -------------------------------------------------------------

## seconds 만큼 마을을 진행시킨다. 실시간 틱과 오프라인 진행이 같은 규칙을 쓴다.
func is_raining() -> bool:
	return Defs.is_raining_at(elapsed)


## 생존자의 건강 상태 [글, 나쁜 상태인지]. 지금은 마을 형편(물·식량·불)에서 나온다.
func health_of(s: Dictionary) -> Array:
	var hp := health(s)
	var state := "건강"
	if is_sick(s):
		state = "앓아누움"
	elif hp < Defs.HEALTH_ILL:
		state = "아픔"
	elif hp < Defs.HEALTH_TIRED:
		state = "지침"
	var text := "%s %d" % [state, int(round(hp))]
	if s.get("away", false):
		return [text + " (원정 중)", hp < Defs.HEALTH_TIRED]
	var why: PackedStringArray = []
	if float(res.get("water", 0.0)) <= 0.0:
		why.append("목마름")
	if float(res.get("food", 0.0)) <= 0.0:
		why.append("굶주림")
	if not fire_lit:
		why.append("추위에 떪")
	if s.get("ill", false):
		why.append("병남")
	if not why.is_empty():
		text += " · " + ", ".join(why)
	elif hp < 100.0:
		text += " · 회복 중"
	if not is_sick(s) and health_work(s) < 1.0:
		text += " (일 능률 %d%%)" % int(round(health_work(s) * 100.0))
	return [text, hp < Defs.HEALTH_TIRED or not why.is_empty()]


func health(s: Dictionary) -> float:
	return float(s.get("health", 100.0))


## 앓아누워서 일을 못 하는지 (마을에 있을 때만)
func is_sick(s: Dictionary) -> bool:
	return bool(s.get("sick", false)) and not s.get("away", false)


## 건강에 따른 일 능률 배수
func health_work(s: Dictionary) -> float:
	if is_sick(s):
		return 0.0
	if starving or not fire_lit:
		return 1.0  # 지금 굶거나 추운 동안에는 마을 전체 능률이 이미 깎여 있다. 건강은 그 뒤에 남는 후유증이다
	var hp := health(s)
	var meal := 1.0 + (Defs.MEAL_WORK if cooking() else 0.0)
	if hp < Defs.HEALTH_ILL:
		return Defs.HEALTH_ILL_WORK * meal
	return (Defs.HEALTH_TIRED_WORK if hp < Defs.HEALTH_TIRED else 1.0) * meal


## 공동 부엌에서 지금 밥을 짓고 있는지 (일꾼이 있고 식량과 물이 있을 때)
func cooking() -> bool:
	if float(res.get("food", 0.0)) <= 0.0 or float(res.get("water", 0.0)) <= 0.0:
		return false
	for s in survivors:
		if s["away"] or bool(s.get("sick", false)) or not buildings.has(s["job"]):
			continue
		if Defs.BUILDINGS[buildings[s["job"]]["type"]].get("meal", false):
			return true
	return false


## 마을에 있으면서 일할 수 있는(앓아눕지 않은) 사람 수
func _able_count() -> int:
	var n := 0
	for s in survivors:
		if not s.get("away", false) and not s.get("sick", false):
			n += 1
	return n


## 약초밭에서 일하는 사람 수만큼 일이 쌓여 약이 된다.
## 식림지에서 벨 때 나무꾼이 내는 속도의 몫: 기르는 것보다 빨리 베면 나무가 자라는 만큼만 벤다.
## (그래도 숲 가장자리에서 베는 것보다 느려지지는 않는다.) 땅의 나무를 벨 때는 1.
func _nursery_share() -> float:
	var id := int(gather_targets.get("tree", -1))
	if not buildings.has(id) or buildings[id]["type"] != "nursery" or nursery_trees > 1:
		return 1.0
	var demand := 0.0
	for s in survivors:
		if not s["away"] and not is_sick(s) and acting_role(s) == "lumberjack":
			demand += work_power(s) * _haul * efficiency * _gather_speed("lumberjack") / Defs.CHOP_SECONDS
	if demand <= 0.0:
		return 1.0
	return clampf(nursery_power() / Defs.NURSERY_SECONDS / demand, Defs.EDGE_SPEED, 1.0)


## 지금 식림지에서 나무를 기르는 빠르기 (일꾼 한 명이 제 능률로 일하면 1)
func nursery_power() -> float:
	if nursery_trees >= Defs.NURSERY_STOCK or float(res.get("water", 0.0)) <= 0.0:
		return 0.0
	var power := 0.0
	for s in survivors:
		if s["away"] or is_sick(s) or not buildings.has(s["job"]):
			continue
		if Defs.BUILDINGS[buildings[s["job"]]["type"]].get("grows_trees", false):
			power += work_power(s) * efficiency
	return power


func _tick_nursery(seconds: float) -> void:
	var power := nursery_power()
	if power <= 0.0:
		return
	nursery_progress += power * seconds
	while nursery_progress >= Defs.NURSERY_SECONDS:
		nursery_progress -= Defs.NURSERY_SECONDS
		nursery_trees += 1
		_update_rates()
		if nursery_trees >= Defs.NURSERY_STOCK:
			nursery_progress = 0.0
			assign_jobs()
			break


func _tick_herbs(seconds: float) -> void:
	var power := herb_power()
	if power <= 0.0:
		return
	herb_progress += power * seconds
	while herb_progress >= Defs.HERB_SECONDS:
		herb_progress -= Defs.HERB_SECONDS
		gear["medicine"] = gear_count("medicine") + 1
		_notice("약초밭에서 약을 하나 만들었습니다. (가진 약 %d)" % gear_count("medicine"))
		if gear_count("medicine") >= Defs.HERB_STOCK:
			herb_progress = 0.0
			assign_jobs()
			break


## 지금 약초밭에서 약을 만드는 빠르기 (일꾼 한 명이 제 능률로 일하면 1)
func herb_power() -> float:
	if gear_count("medicine") >= Defs.HERB_STOCK or float(res.get("water", 0.0)) <= 0.0:
		return 0.0
	var power := 0.0
	for s in survivors:
		if s["away"] or is_sick(s) or not buildings.has(s["job"]):
			continue
		if Defs.BUILDINGS[buildings[s["job"]]["type"]].has("makes_gear"):
			power += work_power(s) * efficiency
	return power


## index 번째 생존자에게 약을 줄 수 있는지: 약이 있고, 마을에 있고, 지쳤거나 아프거나 앓아누웠을 때.
func can_give_medicine(index: int) -> bool:
	if index < 0 or index >= survivors.size() or gear_count("medicine") <= 0:
		return false
	var s: Dictionary = survivors[index]
	return not s.get("away", false) and (s.get("sick", false) or health(s) < Defs.HEALTH_TIRED)


## 약을 하나 써서 건강을 올린다. 앓아누운 사람은 일어날 만큼 나으면 바로 일어난다.
func give_medicine(index: int) -> bool:
	if not can_give_medicine(index):
		return false
	var s: Dictionary = survivors[index]
	gear["medicine"] = gear_count("medicine") - 1
	s["health"] = minf(health(s) + Defs.MEDICINE_HEAL, 100.0)
	s["ill"] = false
	if s.get("sick", false) and health(s) >= Defs.HEALTH_BACK:
		s["sick"] = false
		_notice("%s이(가) 약을 먹고 자리에서 일어났습니다." % s["name"])
	else:
		_notice("%s에게 약을 주었습니다." % s["name"])
	assign_jobs()
	_after_action()
	return true


func _hurt(s: Dictionary, amount: float) -> void:
	s["health"] = clampf(health(s) - amount, 0.0, 100.0)


## 사람마다 건강을 깎거나 회복시킨다. 앓아눕거나 일어나면 일손을 다시 나눈다.
func _tick_health(seconds: float) -> void:
	var loss := 0.0
	if float(res.get("water", 0.0)) <= 0.0:
		loss += Defs.HEALTH_THIRST
	if float(res.get("food", 0.0)) <= 0.0:
		loss += Defs.HEALTH_HUNGER
	if not fire_lit:
		loss += Defs.HEALTH_COLD * (2.0 if is_night() else 1.0)
	var changed := false
	var meal := Defs.MEAL_RECOVER if cooking() else 1.0
	for s in survivors:
		if s.get("away", false):
			continue  # 원정 중에는 들고 나간 것으로 버틴다
		var before := health_work(s)
		if loss > 0.0:
			# 굶주림·목마름·추위만으로는 앓아눕기 직전까지만 깎인다 (다치거나 원정까지 겹쳐야 눕는다)
			s["health"] = maxf(health(s) - loss * seconds, minf(health(s), Defs.HEALTH_SICK))
		else:
			var slow := Defs.ILLNESS_RECOVER if s.get("ill", false) else 1.0
			s["health"] = minf(health(s) + Defs.HEALTH_RECOVER * (2.0 if s.get("sick", false) else 1.0) * meal * slow * seconds, 100.0)
			if s.get("ill", false) and health(s) >= Defs.HEALTH_TIRED:
				s["ill"] = false
				_notice("%s의 병이 나았습니다." % s["name"])
			elif not s.get("ill", false) and randf() < Defs.ILLNESS_PER_DAY * (2.0 if is_raining() else 1.0) * seconds / SECONDS_PER_DAY:
				s["ill"] = true
				_hurt(s, Defs.ILLNESS_HEALTH)
				_notice("%s이(가) 병이 났습니다. 약을 주면 바로 낫습니다." % s["name"])
		if not s.get("sick", false) and health(s) < Defs.HEALTH_SICK and _able_count() > 1:
			# 마지막 한 사람은 아파도 눕지 않는다 (모두 누우면 마을이 다시 일어설 수 없다)
			s["sick"] = true
			_notice("%s이(가) 앓아누웠습니다. 나을 때까지 일을 못 합니다." % s["name"])
		elif s.get("sick", false) and health(s) >= Defs.HEALTH_BACK:
			s["sick"] = false
			_notice("%s이(가) 자리에서 일어났습니다." % s["name"])
		if health_work(s) != before:
			changed = true
	if changed:
		assign_jobs()
		_update_rates()
	if auto_medicine and gear_count("medicine") > 0:
		# 병났거나, 아프거나, 앓아누운 사람에게만 준다 (조금 지친 데에는 아낀다)
		for i in survivors.size():
			var s: Dictionary = survivors[i]
			if can_give_medicine(i) and (s.get("ill", false) or s.get("sick", false) or health(s) < Defs.HEALTH_ILL):
				give_medicine(i)


func simulate(seconds: float) -> void:
	var was_raining := is_raining()
	var was_night := is_night()
	_rain_share = Defs.rain_share(elapsed, seconds)
	_update_rates()
	for k: String in Defs.RESOURCES:
		var now := float(res[k])
		var next := now + float(rates[k]) * seconds
		if caps.has(k) and next > now:
			next = minf(next, maxf(float(caps[k]), now))   # 한도까지만 만든다 (원정·철거로 넘치게 얻은 것은 그대로 둔다)
		res[k] = maxf(next, 0.0)
	elapsed += seconds

	var was_lit := fire_lit
	var was_burning_wood := burning_wood
	_reassign_timer += seconds
	if _reassign_timer >= REASSIGN_SECONDS:
		_reassign_timer = 0.0
		assign_jobs()
	var was_starving := starving
	_rain_share = 1.0 if is_raining() else 0.0
	if is_raining() != was_raining:
		assign_jobs()  # 비가 오면 수집기로, 그치면 다른 일로
		_notice("비가 내리기 시작합니다." if is_raining() else "비가 그쳤습니다.")
	if is_night() != was_night:
		assign_jobs()  # 밤에는 연료가 더 들어 일손 배치가 달라진다
		_notice("밤이 되었습니다. 난로가 연료를 더 태웁니다." if is_night() else "날이 밝았습니다.")
	_update_rates()
	if burning_wood and not was_burning_wood:
		_notice("연료가 떨어져 난로에 통나무를 그대로 넣습니다. 장작으로 팰 때보다 목재가 두 배 듭니다.")
	if was_lit and not fire_lit:
		_notice("광장의 난로가 꺼졌습니다! 연료나 목재가 필요해요.")
	elif not was_lit and fire_lit:
		_notice("광장의 난로가 다시 타오릅니다.")
	if not was_starving and starving:
		_notice("식량이나 물이 바닥났습니다.")

	_tick_health(seconds)
	_tick_herbs(seconds)
	_tick_nursery(seconds)
	_tick_roles(seconds)
	_tick_expeditions(seconds)
	_tick_decisions(seconds)

	_arrival_timer += seconds
	while _arrival_timer >= arrival_seconds():
		_arrival_timer -= arrival_seconds()
		_try_arrival()


## 새 식구가 찾아오는 간격(초): 마을이 클수록 뜸해진다 (ARRIVAL_POP 명까지는 하루에 한 번, 그 뒤로는 사람 수에 비례)
func arrival_seconds() -> float:
	return Defs.ARRIVAL_SECONDS * maxf(1.0, float(survivors.size()) / Defs.ARRIVAL_POP)


## 자원마다 쌓아 둘 수 있는 양: 건물들의 저장량을 모두 더한 것 (저장하는 건물이 없는 자원은 한도가 없다)
func _update_caps() -> void:
	caps = {}
	for id: int in buildings:
		var b: Dictionary = buildings[id]
		if not Defs.BUILDINGS[b["type"]].has("store"):
			continue
		var st := Defs.storage(b["type"], int(b["level"]))
		for k: String in st:
			caps[k] = float(caps.get(k, 0.0)) + float(st[k])


func storage_cap(k: String) -> float:
	return float(caps.get(k, INF))


## 그 비용 가운데 저장 한도보다 커서, 지금 한도로는 다 모을 수 없는 자원들
func over_storage(cost: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k: String in cost:
		if caps.has(k) and float(cost[k]) > float(caps[k]) and float(res.get(k, 0.0)) < float(cost[k]):
			out.append(k)
	return out


func storage_full(k: String) -> bool:
	return caps.has(k) and float(res.get(k, 0.0)) >= float(caps[k]) - 0.5


func _update_rates() -> void:
	_update_caps()
	burning_wood = float(res.get("fuel", 0.0)) <= 0.0 and float(res.get("wood", 0.0)) > 0.0
	fire_lit = float(res.get("fuel", 0.0)) > 0.0 or burning_wood
	starving = float(res.get("food", 0.0)) <= 0.0 or float(res.get("water", 0.0)) <= 0.0
	efficiency = 1.0
	if not fire_lit:
		efficiency *= Defs.PENALTY_NO_FIRE
	if starving:
		efficiency *= Defs.PENALTY_STARVING
	efficiency *= 1.0 + upgrade_bonus("alloy")

	var r := {}
	for k: String in Defs.RESOURCES:
		r[k] = 0.0
	# 일꾼: 건물마다 일하는 사람의 능률을 더한다 (숙련 단계가 높을수록 한 사람 몫이 커진다)
	var power := {}
	var idle := 0
	var idle_power := 0.0
	for s in survivors:
		if s["away"] or acting_role(s) != "worker" or is_sick(s):
			continue
		var skill := (Defs.HELP_SKILL if is_helping(s) else 1.0 + Defs.WORKER_BONUS_PER_LEVEL * (role_level(s) - 1)) * work_power(s)
		if buildings.has(s["job"]):
			power[s["job"]] = float(power.get(s["job"], 0.0)) + skill
		else:
			idle += 1
			idle_power += skill
	var wood_use := 0.0
	var fuel_from_wood := 0.0
	for i: int in buildings:
		var n: float = power.get(i, 0.0)
		if n <= 0.0:
			continue
		var def: Dictionary = Defs.BUILDINGS[buildings[i]["type"]]
		var produce: Dictionary = def.get("produce", {})
		var consume: Dictionary = def.get("consume", {})
		var weather := _rain_share * Defs.RAIN_BOOST * (1.0 + upgrade_bonus("pipes")) if def.get("needs_rain", false) else 1.0
		for k: String in produce:
			r[k] += float(produce[k]) * n * efficiency * weather
			if consume.has("wood"):
				fuel_from_wood += float(produce[k]) * n * efficiency
		for k: String in consume:
			r[k] -= float(consume[k]) * n
			if k == "wood":
				wood_use += float(consume[k]) * n

	# 일자리가 없는 일꾼: 물자를 나르고, 땅에 연못이 있으면 물을 긷는다
	_haul = 1.0 + Defs.HAUL_BONUS * mini(idle, Defs.HAUL_MAX)
	if stock_days("water") < STOCK_DAYS:   # 물이 넉넉하면 긷지 않고 짐만 나른다
		r["water"] += _fetch_rate() * idle_power * efficiency * (1.0 + upgrade_bonus("pipes"))

	# 나무꾼과 광부
	gather_targets = {"tree": _gather_target("tree"), "rock": _gather_target("rock")}
	for s in survivors:
		if s["away"]:
			continue
		var level := role_level(s)
		match acting_role(s):
			"lumberjack":
				var speed := work_power(s) * _haul * efficiency * _gather_speed("lumberjack") * (_nursery_share() if gather_targets["tree"] >= 0 else Defs.EDGE_SPEED)
				r["wood"] += (Defs.WOOD_PER_TREE + Defs.WOOD_PER_LEVEL * (level - 1)) / Defs.CHOP_SECONDS * speed
			"miner":
				var speed := work_power(s) * _haul * efficiency * _gather_speed("miner") * (1.0 if gather_targets["rock"] >= 0 else Defs.EDGE_SPEED)
				r["scrap"] += (_cave_scrap() if mining_cave() else Defs.SCRAP_PER_ROCK) / Defs.MINE_SECONDS * speed

	# 목재가 바닥나면 장작 패는 곳은 들어오는 만큼만 돌아간다
	if wood_use > 0.0 and float(res.get("wood", 0.0)) <= 0.0:
		var income := float(r["wood"]) + wood_use
		var share := clampf(income / wood_use, 0.0, 1.0)
		r["wood"] += wood_use * (1.0 - share)
		r["fuel"] -= fuel_from_wood * (1.0 - share)
	for k: String in Defs.SURVIVOR_UPKEEP:
		r[k] -= float(Defs.SURVIVOR_UPKEEP[k]) * present_count()  # 원정 중인 사람은 들고 나간 것을 먹는다
	if burning_wood:
		r["wood"] -= fire_fuel() * Defs.WOOD_BURN
	else:
		r["fuel"] -= fire_fuel()
	r["scrap"] += Defs.CAMPFIRE_SCRAP_PER_LEVEL * campfire_level() * efficiency
	rates = r


# --- 원정 --------------------------------------------------------------------

## count 명이 dest 로 갈 때 들고 나가는 물자
func expedition_supplies(dest: String, count: int) -> Dictionary:
	var out := {}
	var per: Dictionary = Defs.EXPEDITIONS[dest]["supplies"]
	for k: String in per:
		out[k] = int(per[k]) * count
	return out


## count 명이 dest 에 다녀오는 데 걸리는 시간(초). 뽑힐 사람들이 모두 신발을 신었으면 가장 빠르다.
func expedition_seconds(dest: String, count: int) -> float:
	var base := float(Defs.EXPEDITIONS[dest]["minutes"]) * 60.0
	var shod := 0
	var ready := _scouts_ready()
	for i in mini(count, ready.size()):
		if has_gear(ready[i], "boots"):
			shod += 1
	return base * (1.0 - Defs.BOOTS_BONUS * shod / float(maxi(count, 1))) * (1.0 - (Defs.BRIDGE_EXPEDITION if bridge_fixed() else 0.0))


## 보낼 수 없는 이유. 보낼 수 있으면 "".
func expedition_blocker(dest: String, count: int) -> String:
	var def: Dictionary = Defs.EXPEDITIONS[dest]
	if campfire_level() < int(def["level"]):
		return "마을 등급 %d 필요" % def["level"]
	for e in expeditions:
		if e["dest"] == dest:
			return "이미 다녀오는 중"
	if _scouts_ready().size() < count:
		return "원정대 직업인 사람이 %d명 필요 (지금 %d명)" % [count, _scouts_ready().size()]
	if not can_afford(expedition_supplies(dest, count)):
		return "들고 갈 물자가 모자랍니다"
	return ""


## 원정대를 보낸다. 쉬는 사람부터, 그다음 덜 급한 일을 하는 사람부터 뽑는다.
func send_expedition(dest: String, count: int) -> bool:
	var why := expedition_blocker(dest, count)
	if why != "":
		notice.emit(why)
		return false
	var pool := _scouts_ready()
	var members: Array = []
	for i in count:
		pool[i]["away"] = true
		pool[i]["job"] = -1
		members.append(pool[i]["name"])
	_pay(expedition_supplies(dest, count))
	var total := expedition_seconds(dest, count)
	expeditions.append({"dest": dest, "members": members, "remaining": total, "total": total})
	assign_jobs()
	_after_action()
	notice.emit("%s(으)로 원정대가 떠났습니다: %s" % [Defs.EXPEDITIONS[dest]["name"], ", ".join(PackedStringArray(members))])
	return true


## 마을에 있는 원정대 직업 사람들 (숙련 단계가 높은 순)
func _scouts_ready() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in survivors:
		if not s["away"] and role_of(s) == "scout":
			out.append(s)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return role_xp(a) > role_xp(b))
	return out


## (지금은 쓰지 않음) 원정에 먼저 뽑힐수록 큰 값: 쉬는 사람이 가장 크고, 자동 배치 우선순위가 높은 일일수록 작다.
func _job_rank(s: Dictionary) -> int:
	if not buildings.has(s["job"]):
		return 100
	return Defs.JOB_PRIORITY.find(buildings[s["job"]]["type"])


func _tick_expeditions(seconds: float) -> void:
	var i := 0
	while i < expeditions.size():
		var e: Dictionary = expeditions[i]
		e["remaining"] = float(e["remaining"]) - seconds
		if float(e["remaining"]) <= 0.0:
			expeditions.remove_at(i)
			_finish_expedition(e)
		else:
			i += 1


func _finish_expedition(e: Dictionary) -> void:
	var def: Dictionary = Defs.EXPEDITIONS[e["dest"]]
	var members: Array = e["members"]
	var poor := randf() < Defs.RISK_POOR_CHANCE[int(def["risk"])]
	var by_name := {}
	for s in survivors:
		by_name[s["name"]] = s
	var loot := {}
	for k: String in def["loot"]:
		var total := 0.0
		for m in members.size():
			var share := randf_range(float(def["loot"][k][0]), float(def["loot"][k][1]))
			if by_name.has(members[m]) and has_gear(by_name[members[m]], "backpack"):
				share *= 1.0 + Defs.BACKPACK_BONUS
			total += share
		if poor:
			total *= Defs.POOR_LOOT_RATIO
		loot[k] = int(round(total))
		res[k] = float(res[k]) + loot[k]
	# 숙련된 원정대는 희귀한 재료를 찾아내기도 한다
	var rare: Array = []
	for s in survivors:
		if members.has(s["name"]) and not poor and randf() < Defs.SCOUT_RARE_PER_LEVEL * (role_level(s, "scout") - 1):
			var id := Defs.roll_mineral()
			rare.append(id)
			minerals[id] = int(minerals.get(id, 0)) + 1
	var found: Array = []
	if not poor:
		for id: String in def.get("gear", {}):
			if randf() < float(def["gear"][id]):
				gear[id] = gear_count(id) + 1
				found.append(id)
	var hurt: Array = []
	for s in survivors:
		if members.has(s["name"]):
			s["away"] = false
			_hurt(s, Defs.EXPEDITION_WEAR)   # 원정은 고되다
			var careful := Defs.BOOTS_INJURY if has_gear(s, "boots") else 1.0   # 튼튼한 신발을 신으면 덜 다친다
			if randf() < Defs.RISK_INJURY_CHANCE[int(def["risk"])] * (2.0 if poor else 1.0) * careful:
				_hurt(s, Defs.EXPEDITION_INJURY)   # 위험한 곳일수록 다쳐서 돌아온다
				hurt.append(s["name"])
	reports.append({"dest": e["dest"], "members": members, "loot": loot, "gear": found, "poor": poor, "minerals": rare, "hurt": hurt})
	assign_jobs()
	_notice("%s 원정대가 돌아왔습니다. 광장의 말풍선에서 결과를 보세요." % def["name"])


func dismiss_report(index: int) -> void:
	if index >= 0 and index < reports.size():
		reports.remove_at(index)
		_after_action()


func dismiss_all_reports() -> void:
	if not reports.is_empty():
		reports.clear()
		_after_action()


## 플레이어가 보아야 할 것의 수: 결정할 일과 확인하지 않은 원정 결과 (광장 말풍선에 뜬다)
func waiting_count() -> int:
	return decisions.size() + reports.size()


func _try_arrival() -> void:
	if survivors.size() >= capacity() or starving:
		return
	var who := _free_name()
	var role := _add_newcomer(who)
	_notice("%s이(가) 마을에 합류했습니다.%s" % [who, " 나무꾼 일을 맡습니다." if role == "lumberjack" else ""])


## 아직 마을에 없는 이름 하나 (방랑자 이벤트에서 기다리는 사람의 이름도 피한다)
func _free_name() -> String:
	var used := {}
	for s in survivors:
		used[s["name"]] = true
	for d in decisions:
		used[d.get("who", "")] = true
	var pool: Array[String] = []
	for n in Defs.SURVIVOR_NAMES:
		if not used.has(n):
			pool.append(n)
	return pool.pick_random() if not pool.is_empty() else "생존자 %d" % (survivors.size() + 1)


## 새 식구를 들인다. 맡은 직업을 돌려준다.
func _add_newcomer(who: String) -> String:
	# 식구가 늘면 목재도 더 든다: 다섯 명에 한 명꼴로 나무꾼이 되도록, 모자라면 새 식구가 나무꾼을 맡는다 (직업은 언제든 바꿀 수 있다)
	var loggers := 0
	for s in survivors:
		if role_of(s) == "lumberjack":
			loggers += 1
	var role := "lumberjack" if loggers * Defs.PEOPLE_PER_LUMBERJACK < survivors.size() + 1 else "worker"
	survivors.append(_new_survivor(who, elapsed, role))
	assign_jobs()
	_arrivals_log.append(who)
	return role


# --- 결정 이벤트 ----------------------------------------------------------------

## 새 결정할 일이 생길 때가 되었는지 보고, 기한이 지난 일은 기본 선택지로 정한다.
func _tick_decisions(seconds: float) -> void:
	_event_timer -= seconds
	if _event_timer <= 0.0:
		_event_timer = randf_range(Defs.EVENT_GAP.x, Defs.EVENT_GAP.y)
		_try_event()
	var i := 0
	while i < decisions.size():
		if elapsed >= float(decisions[i]["until"]):
			_decide(i, auto_choice(i), true)
		else:
			i += 1


## 대기열에 자리가 있으면, 지금 생길 수 있는 일 가운데 하나를 고른다 (이미 기다리는 일과 같은 것은 빼고).
func _try_event() -> void:
	if decisions.size() >= Defs.DECISION_MAX:
		return
	var waiting := {}
	for d in decisions:
		waiting[d["id"]] = true
	var pool: Array[String] = []
	var total := 0
	for id: String in Defs.EVENTS:
		if not waiting.has(id) and _event_ready(id):
			pool.append(id)
			total += int(Defs.EVENTS[id]["weight"])
	if pool.is_empty():
		return
	var pick := randi() % total
	var chosen := pool[0]
	for id in pool:
		pick -= int(Defs.EVENTS[id]["weight"])
		if pick < 0:
			chosen = id
			break
	add_decision(chosen)


## 결정할 일을 대기열에 넣는다 (시험할 때도 쓴다).
func add_decision(id: String) -> void:
	var d := {"id": id, "until": elapsed + Defs.DECISION_SECONDS, "who": ""}
	if id == "wanderer":
		d["who"] = _free_name()
	decisions.append(d)
	_notice("결정할 일: %s · 광장의 말풍선을 눌러 보세요." % Defs.EVENTS[id]["title"])


func _event_ready(id: String) -> bool:
	for need: String in Defs.EVENTS[id].get("needs", []):
		match need:
			"room":
				if survivors.size() >= capacity():
					return false
			"rain":
				if not is_raining():
					return false
			"people":
				if _able_count() < 2:
					return false
			"lumberjack":
				var found := false
				for s in survivors:
					if role_of(s) == "lumberjack" and not s.get("away", false):
						found = true
				if not found:
					return false
	return true


## 결정할 일의 글 ({who} 를 이름으로 바꾼다)
func decision_text(index: int, key := "text") -> String:
	var d: Dictionary = decisions[index]
	return String(Defs.EVENTS[d["id"]][key]).replace("{who}", String(d.get("who", "")))


## 그 선택지를 고를 수 없는 이유. 고를 수 있으면 "".
func choice_blocker(index: int, choice: int) -> String:
	if index < 0 or index >= decisions.size():
		return "없는 일"
	var choices: Array = Defs.EVENTS[decisions[index]["id"]]["choices"]
	if choice < 0 or choice >= choices.size():
		return "없는 선택지"
	var c: Dictionary = choices[choice]
	var short: Dictionary = {}
	for k: String in c.get("cost", {}):
		if float(res.get(k, 0.0)) < float(c["cost"][k]):
			short[k] = c["cost"][k]
	if not short.is_empty():
		return "%s 모자람" % ", ".join(PackedStringArray(short.keys().map(func(k: String) -> String: return Defs.RESOURCE_NAMES[k])))
	for id: String in c.get("gear_cost", {}):
		if gear_count(id) < int(c["gear_cost"][id]):
			return "%s 없음" % Defs.GEAR[id]["name"]
	if c.get("gear", {}).has("tools") and gear_total("tools") >= survivors.size():
		return "연장 세트가 이미 모두에게 있음"
	if c.get("join", false) and survivors.size() >= capacity():
		return "잘 곳이 없음 (거처를 더 지으세요)"
	if c.has("hurt") and _able_count() < 2:
		return "보낼 사람이 없음"
	return ""


## 시간이 지났을 때 고를 선택지: 기본 선택지, 그것을 못 고르면 고를 수 있는 마지막 선택지
func auto_choice(index: int) -> int:
	var def: Dictionary = Defs.EVENTS[decisions[index]["id"]]
	var pick := int(def.get("default", 0))
	if choice_blocker(index, pick) == "":
		return pick
	for c in range((def["choices"] as Array).size() - 1, -1, -1):
		if choice_blocker(index, c) == "":
			return c
	return (def["choices"] as Array).size() - 1


## 플레이어가 선택지를 고른다.
func choose(index: int, choice: int) -> bool:
	if choice_blocker(index, choice) != "":
		return false
	_decide(index, choice, false)
	_after_action()
	return true


## 선택지를 따르고 대기열에서 뺀다. 결과를 알림으로 보내고, 저절로 정한 것이면 요약에 남긴다.
func _decide(index: int, choice: int, auto: bool) -> void:
	var d: Dictionary = decisions[index]
	decisions.remove_at(index)
	var def: Dictionary = Defs.EVENTS[d["id"]]
	var c: Dictionary = def["choices"][choice]
	var who := String(d.get("who", ""))
	var ok := _can_follow(c)
	if not ok:
		c = def["choices"][(def["choices"] as Array).size() - 1]   # 기한이 지났는데 어느 것도 못 고르면 마지막(아무것도 내지 않는) 것
	_pay(c.get("cost", {}))
	for id: String in c.get("gear_cost", {}):
		gear[id] = gear_count(id) - int(c["gear_cost"][id])
		if gear_count(id) <= 0:
			gear.erase(id)
	var got: PackedStringArray = []
	for k: String in c.get("lose", {}):
		var lost := minf(float(res.get(k, 0.0)), float(c["lose"][k]))
		res[k] = float(res[k]) - lost
		if lost >= 1.0:
			got.append("%s -%d" % [Defs.RESOURCE_NAMES[k], int(lost)])
	var text := String(c["result"])
	if randf() < float(c.get("odds", 1.0)):
		for k: String in Defs.RESOURCES:
			if not c.get("gain", {}).has(k):
				continue
			var g: Variant = c["gain"][k]
			var amount := randi_range(int(g[0]), int(g[1])) if g is Array else int(g)
			res[k] = float(res[k]) + amount
			got.append("%s +%d" % [Defs.RESOURCE_NAMES[k], amount])
		var found: Dictionary = (c.get("gear", {}) as Dictionary).duplicate()
		for id: String in c.get("gear_chance", {}):
			if randf() < float(c["gear_chance"][id]):
				found[id] = int(found.get(id, 0)) + 1
		for id: String in Defs.GEAR_ORDER:
			if found.has(id):
				gear[id] = gear_count(id) + int(found[id])
				got.append("%s +%d" % [Defs.GEAR[id]["name"], int(found[id])])
		if randf() < float(c.get("mineral_chance", 0.0)):
			var m := Defs.roll_mineral()
			minerals[m] = int(minerals.get(m, 0)) + 1
			got.append(Defs.MINERALS[m]["name"])
		if c.get("join", false):
			if who == "" or _name_taken(who):
				who = _free_name()
			_add_newcomer(who)
	else:
		var hurt_name := _hurt_someone(float(c.get("hurt", 0.0)))
		text = String(c.get("fail", text)).replace("{hurt}", hurt_name)
	text = text.replace("{who}", who)
	if not got.is_empty():
		text += " (%s)" % ", ".join(got)
	_distribute_gear()
	_update_rates()
	last_decision_result = text
	if auto:
		_decided_log.append("%s: %s" % [def["title"], c["label"]])
		_notice("시간이 지나 저절로 정했습니다 — %s: %s. %s" % [def["title"], c["label"], text])
	else:
		_notice(text)


## 그 선택지를 지금 따를 수 있는지 (자원·장비·잘 곳만 본다)
func _can_follow(c: Dictionary) -> bool:
	if not can_afford(c.get("cost", {})):
		return false
	for id: String in c.get("gear_cost", {}):
		if gear_count(id) < int(c["gear_cost"][id]):
			return false
	return not (c.get("join", false) and survivors.size() >= capacity())


func _name_taken(n: String) -> bool:
	for s in survivors:
		if s["name"] == n:
			return true
	return false


## 마을에서 일할 수 있는 사람 하나를 골라 다치게 한다. 다친 사람 이름을 돌려준다.
func _hurt_someone(amount: float) -> String:
	var pool: Array[Dictionary] = []
	for s in survivors:
		if not s.get("away", false) and not s.get("sick", false):
			pool.append(s)
	if pool.is_empty() or amount <= 0.0:
		return "누군가"
	var s: Dictionary = pool.pick_random()
	_hurt(s, amount)
	return String(s["name"])


func _pay(cost: Dictionary) -> void:
	for k: String in cost:
		res[k] = float(res[k]) - float(cost[k])


func _after_action() -> void:
	_distribute_gear()
	_update_rates()
	changed.emit()
	save_game()


func _notice(text: String) -> void:
	if not _quiet:
		notice.emit(text)


# --- 저장 / 불러오기 ---------------------------------------------------------

func save_game() -> void:
	var building_list := []
	for i: int in buildings:
		var b: Dictionary = buildings[i]
		building_list.append({"id": i, "type": b["type"], "level": b["level"], "x": b["x"], "y": b["y"]})
	var data := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"res": res,
		"survivors": survivors,
		"buildings": building_list,
		"next_id": _next_id,
		"elapsed": elapsed,
		"arrival_timer": _arrival_timer,
		"expeditions": expeditions,
		"reports": reports,
		"gear": gear,
		"herb_progress": herb_progress,
		"nursery_progress": nursery_progress,
		"auto_medicine": auto_medicine,
		"auto_gear": auto_gear,
		"nursery_trees": nursery_trees,
		"minerals": minerals,
		"upgrades": upgrades,
		"decisions": decisions,
		"event_timer": _event_timer,
	}
	# 임시 파일에 다 쓴 뒤에 바꿔 넣는다: 쓰는 도중에 꺼져도 저장 파일이 반쯤 쓰인 채로 남지 않는다.
	var tmp := SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_error("저장 실패: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var dir := DirAccess.open("user://")
	if _read_save(SAVE_PATH) != null:
		dir.copy(SAVE_PATH, BACKUP_PATH)   # 읽을 수 있는 직전 저장을 하나 남겨 둔다
	var err := dir.rename(tmp, SAVE_PATH)
	if err != OK:
		push_error("저장 실패: %s" % error_string(err))


## 저장 파일을 읽어 Dictionary 로. 없거나 읽을 수 없으면 null.
func _read_save(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if typeof(data) == TYPE_DICTIONARY and data.has("version") else null


## 읽지 못한 저장 파일을 지우지 않고 옆에 남겨 둔다 (새 게임이 덮어쓰기 전에).
func _keep_aside(why: String) -> void:
	var kept := "user://save_%s_%d.json" % [why, int(Time.get_unix_time_from_system())]
	DirAccess.open("user://").copy(SAVE_PATH, kept)
	push_warning("저장 파일을 읽지 못해 %s 에 남겨 두었습니다." % kept)


## 저장 파일을 읽어 상태를 채운다. 없거나 읽을 수 없는 형식이면 false.
## 저장 파일이 깨졌으면 바로 앞의 저장(save.bak.json)을 읽는다. 못 읽은 파일은 지우지 않고 옆에 남긴다.
## 버전 2(가로 한 줄 칸) 세이브는 건물과 레벨을 살려 격자 위에 다시 놓는다.
func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var data = _read_save(SAVE_PATH)
	if data == null:
		_keep_aside("broken")
		data = _read_save(BACKUP_PATH)   # 깨졌으면 바로 앞의 저장으로
		if data == null:
			return false
		push_warning("저장 파일이 깨져 바로 앞의 저장을 불러옵니다.")
	var version := int(data.get("version", 0))
	if version != SAVE_VERSION and version != 2:
		_keep_aside("v%d" % version)   # 다른 판의 게임에서 쓰던 것: 새로 시작하되 지우지는 않는다
		push_warning("세이브 형식이 달라 새로 시작합니다.")
		return false

	res = {}
	for k: String in Defs.RESOURCES:
		res[k] = float(data["res"].get(k, 0.0))
	buildings = {}
	_occupied = {}
	_next_id = 1
	if version == 2:
		var old := []
		var campfire_level := 1
		for p: Dictionary in data["plots"]:
			if int(p["i"]) == 0:
				campfire_level = int(p["level"])
			else:
				old.append({"type": String(p["type"]), "level": int(p["level"])})
		_place_starting_village(old, campfire_level)
	else:
		for p: Dictionary in data["buildings"]:
			var id := int(p["id"])
			if not Defs.BUILDINGS.has(String(p["type"])):
				continue
			if String(p["type"]) in ["tree", "rock"] and Defs.is_water(Vector2i(int(p["x"]), int(p["y"]))):
				continue  # 강이 생기기 전 저장 파일: 강 자리에 서 있던 나무와 바위는 치운다
			buildings[id] = {"type": String(p["type"]), "level": int(p["level"]), "x": int(p["x"]), "y": int(p["y"])}
			_next_id = maxi(_next_id, id + 1)
		_next_id = maxi(_next_id, int(data.get("next_id", 1)))
		if not buildings.has(0):
			return false
		_rebuild_occupied()
		_fit_plaza()
		_ensure_bridge()
	survivors.clear()
	for s: Dictionary in data["survivors"]:
		var loaded := _new_survivor(String(s["name"]), float(s.get("joined", 0.0)), String(s.get("role", "worker")))
		loaded["away"] = bool(s.get("away", false))
		loaded["progress"] = float(s.get("progress", 0.0))
		loaded["health"] = clampf(float(s.get("health", 100.0)), 0.0, 100.0)
		loaded["sick"] = bool(s.get("sick", false))
		loaded["ill"] = bool(s.get("ill", false))
		for slot: String in s.get("gear", {}):
			var id := String(s["gear"][slot])
			if Defs.GEAR.has(id) and Defs.GEAR[id].get("slot", "") == slot:
				loaded["gear"][slot] = id
		for role: String in s.get("xp", {}):
			if Defs.ROLES.has(role):
				loaded["xp"][role] = float(s["xp"][role])
		survivors.append(loaded)
	expeditions.clear()
	for e: Dictionary in data.get("expeditions", []):
		if Defs.EXPEDITIONS.has(String(e["dest"])):
			expeditions.append({"dest": String(e["dest"]), "members": Array(e["members"]),
					"remaining": float(e["remaining"]), "total": float(e["total"])})
	reports.clear()
	for r: Dictionary in data.get("reports", []):
		if Defs.EXPEDITIONS.has(String(r["dest"])):
			var loot := {}
			for k: String in r["loot"]:
				loot[k] = int(r["loot"][k])
			reports.append({"dest": String(r["dest"]), "members": Array(r["members"]), "loot": loot,
					"gear": Array(r["gear"]), "poor": bool(r["poor"]), "minerals": Array(r.get("minerals", [])),
					"hurt": Array(r.get("hurt", []))})
	minerals = {}
	for id: String in data.get("minerals", {}):
		if Defs.MINERALS.has(id):
			minerals[id] = int(data["minerals"][id])
	upgrades = {}
	for id: String in data.get("upgrades", {}):
		if Defs.UPGRADES.has(id):
			upgrades[id] = clampi(int(data["upgrades"][id]), 0, int(Defs.UPGRADES[id]["max"]))
	herb_progress = float(data.get("herb_progress", 0.0))
	nursery_progress = float(data.get("nursery_progress", 0.0))
	auto_medicine = bool(data.get("auto_medicine", true))
	auto_gear = bool(data.get("auto_gear", true))
	nursery_trees = clampi(int(data.get("nursery_trees", 0)), 0, Defs.NURSERY_STOCK) if _nearest_of("nursery") >= 0 else 0
	gear = {}
	for id: String in data.get("gear", {}):
		if Defs.GEAR.has(id):
			gear[id] = int(data["gear"][id])
	decisions.clear()
	for d: Dictionary in data.get("decisions", []):
		if Defs.EVENTS.has(String(d.get("id", ""))) and decisions.size() < Defs.DECISION_MAX:
			decisions.append({"id": String(d["id"]), "until": float(d.get("until", 0.0)), "who": String(d.get("who", ""))})
	_event_timer = float(data.get("event_timer", randf_range(Defs.EVENT_GAP.x, Defs.EVENT_GAP.y)))
	# 원정이 사라졌는데 떠난 것으로 남은 사람이 없게 한다
	var traveling := {}
	for e in expeditions:
		for m in e["members"]:
			traveling[m] = true
	for s in survivors:
		s["away"] = traveling.has(s["name"])
	elapsed = float(data.get("elapsed", 0.0))
	_arrival_timer = float(data.get("arrival_timer", 0.0))
	assign_jobs()

	var saved_at := float(data.get("saved_at", 0.0))
	var away := clampf(Time.get_unix_time_from_system() - saved_at, 0.0, MAX_OFFLINE_SECONDS)
	if saved_at > 0.0 and away >= 1.0:
		_apply_offline(away)
	return true


func _apply_offline(seconds: float) -> void:
	var before := res.duplicate()
	_arrivals_log.clear()
	_decided_log.clear()
	_quiet = true
	var remaining := seconds
	while remaining > 0.0:
		var step := minf(OFFLINE_STEP_SECONDS, remaining)
		simulate(step)
		remaining -= step
	_quiet = false
	if seconds < SUMMARY_MIN_SECONDS:
		return
	var delta := {}
	for k: String in Defs.RESOURCES:
		delta[k] = float(res[k]) - float(before[k])
	offline_summary = {"seconds": seconds, "delta": delta, "arrivals": _arrivals_log.duplicate(), "decided": _decided_log.duplicate()}
