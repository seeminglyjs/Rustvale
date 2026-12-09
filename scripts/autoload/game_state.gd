extends Node
## 마을 전체 상태(자원·생존자·건물)를 들고 있는 전역 싱글턴.
## 1초마다 simulate()로 생산과 소비를 돌리고, 다시 켜면 꺼져 있던 시간만큼
## (최대 MAX_OFFLINE_SECONDS) 같은 규칙으로 몰아서 진행한 뒤 요약을 남긴다.

signal changed
## 띠 위에 잠깐 띄울 알림 한 줄
signal notice(text: String)

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 2
const TICK_SECONDS := 1.0
const OFFLINE_STEP_SECONDS := 10.0
const AUTOSAVE_SECONDS := 30.0
const MAX_OFFLINE_SECONDS := 8.0 * 60.0 * 60.0
## 게임 속 하루의 길이(초). 5분 = 1일.
const SECONDS_PER_DAY := 300.0
## 오프라인 요약을 보여 줄 최소 시간(초)
const SUMMARY_MIN_SECONDS := 60.0
## 자동 배치가 "넉넉하다"고 보는 생존 자원 순변화(초당). 이보다 낮으면 그 자원부터 채운다.
const NEED_MARGIN := 0.005

var res: Dictionary = {}
## [{ "name": String, "job": int(칸 번호, -1이면 쉬는 중), "joined": float(합류한 elapsed) }]
var survivors: Array[Dictionary] = []
## 칸 번호 → { "type": String, "level": int }. 0번 칸은 항상 모닥불.
var plots: Dictionary = {}
## 마을이 세워진 뒤 흐른 게임 시간(초)
var elapsed: float = 0.0

## 현재 초당 순변화량 (UI 표시용, simulate가 갱신)
var rates: Dictionary = {}
var efficiency: float = 1.0
var fire_lit: bool = true
var starving: bool = false

## 다시 켰을 때 꺼져 있던 동안의 요약. 없으면 빈 Dictionary.
## { "seconds": float, "delta": {res: float}, "arrivals": Array[String] }
var offline_summary: Dictionary = {}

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
	res = {"food": 20.0, "water": 20.0, "scrap": 35.0, "fuel": 15.0}
	plots = {
		0: {"type": "campfire", "level": 1},
		1: {"type": "shelter", "level": 1},
		2: {"type": "garden", "level": 1},
		3: {"type": "water_collector", "level": 1},
		4: {"type": "woodpile", "level": 1},
	}
	survivors.clear()
	for n: String in ["민수", "지아", "순자 할머니"]:
		survivors.append({"name": n, "job": -1, "joined": 0.0})
	elapsed = 0.0
	_arrival_timer = 0.0
	assign_jobs()


# --- 조회 ------------------------------------------------------------------

func get_day() -> int:
	return int(elapsed / SECONDS_PER_DAY) + 1


func campfire_level() -> int:
	return int(plots[0]["level"])


## 모닥불 칸을 포함해 열린 칸 수. 칸 번호 0..unlocked_plots()-1 이 열려 있다.
func unlocked_plots() -> int:
	return 1 + Defs.building_plots(campfire_level())


func capacity() -> int:
	var total := 0
	for i: int in plots:
		total += Defs.capacity(plots[i]["type"], plots[i]["level"])
	return total


func workers_at(plot: int) -> Array[String]:
	var out: Array[String] = []
	for s in survivors:
		if s["job"] == plot:
			out.append(s["name"])
	return out


func can_afford(cost: Dictionary) -> bool:
	for k: String in cost:
		if res.get(k, 0.0) < float(cost[k]):
			return false
	return true


# --- 행동 ------------------------------------------------------------------

func build(plot: int, type: String) -> bool:
	if plot <= 0 or plot >= unlocked_plots() or plots.has(plot):
		return false
	if not Defs.BUILDINGS[type].get("buildable", false):
		return false
	var cost := Defs.cost(type, 0)
	if not can_afford(cost):
		return false
	_pay(cost)
	plots[plot] = {"type": type, "level": 1}
	assign_jobs()
	_after_action()
	notice.emit("%s을(를) 지었습니다." % Defs.building_name(type))
	return true


func upgrade(plot: int) -> bool:
	if not plots.has(plot):
		return false
	var p: Dictionary = plots[plot]
	var cost := Defs.cost(p["type"], p["level"])
	if not can_afford(cost):
		return false
	_pay(cost)
	p["level"] = int(p["level"]) + 1
	assign_jobs()
	_after_action()
	if plot == 0:
		notice.emit("마을 등급 %d! 건설 칸이 늘었습니다." % p["level"])
	else:
		notice.emit("%s Lv.%d" % [Defs.building_name(p["type"]), p["level"]])
	return true


## 생존자를 일자리에 다시 배치한다.
## 한 명씩 배치하면서, 물·식량·연료 중 순변화가 NEED_MARGIN 아래인 것이 있으면
## 가장 모자란 자원을 만드는 건물에 먼저 보낸다. 모두 넉넉하면 일꾼이 적은 건물부터 채운다.
func assign_jobs() -> void:
	for s in survivors:
		s["job"] = -1
	var order: Array[int] = []
	var keys := plots.keys()
	keys.sort()
	for t: String in Defs.JOB_PRIORITY:
		for i: int in keys:
			if plots[i]["type"] == t:
				order.append(i)
	if order.is_empty():
		return
	var free := {}
	for i in order:
		free[i] = Defs.slots(plots[i]["type"], plots[i]["level"])

	# 일꾼이 없을 때의 생존 자원 순변화 (효율 패널티는 무시)
	var net := {"food": 0.0, "water": 0.0, "fuel": 0.0}
	for k: String in Defs.SURVIVOR_UPKEEP:
		net[k] -= float(Defs.SURVIVOR_UPKEEP[k]) * survivors.size()
	net["fuel"] -= Defs.CAMPFIRE_FUEL_BASE + Defs.CAMPFIRE_FUEL_PER_LEVEL * (campfire_level() - 1)

	var assigned := {}
	for s in survivors:
		var target := -1
		var needs: Array = net.keys()
		needs.sort_custom(func(a, b): return net[a] < net[b])
		for k: String in needs:
			if net[k] >= NEED_MARGIN:
				break
			target = _free_producer(order, free, k)
			if target >= 0:
				break
		if target < 0:
			# 생존 자원이 넉넉하면 일꾼이 가장 적은 건물부터 (같으면 우선순위 순서)
			var fewest := 1 << 30
			for i in order:
				if free[i] > 0 and assigned.get(i, 0) < fewest:
					fewest = assigned.get(i, 0)
					target = i
		if target < 0:
			break  # 남은 일자리가 없다
		s["job"] = target
		free[target] -= 1
		assigned[target] = assigned.get(target, 0) + 1
		var def: Dictionary = Defs.BUILDINGS[plots[target]["type"]]
		var produce: Dictionary = def.get("produce", {})
		var consume: Dictionary = def.get("consume", {})
		for k: String in produce:
			if net.has(k):
				net[k] += float(produce[k])
		for k: String in consume:
			if net.has(k):
				net[k] -= float(consume[k])


func _free_producer(order: Array[int], free: Dictionary, resource: String) -> int:
	for i in order:
		if free[i] > 0 and Defs.BUILDINGS[plots[i]["type"]].get("produce", {}).has(resource):
			return i
	return -1


# --- 시뮬레이션 -------------------------------------------------------------

## seconds 만큼 마을을 진행시킨다. 실시간 틱과 오프라인 진행이 같은 규칙을 쓴다.
func simulate(seconds: float) -> void:
	_update_rates()
	for k: String in Defs.RESOURCES:
		res[k] = maxf(float(res[k]) + float(rates[k]) * seconds, 0.0)
	elapsed += seconds

	var was_lit := fire_lit
	var was_starving := starving
	_update_rates()
	if was_lit and not fire_lit:
		_notice("모닥불이 꺼졌습니다! 연료가 필요해요.")
	elif not was_lit and fire_lit:
		_notice("모닥불이 다시 타오릅니다.")
	if not was_starving and starving:
		_notice("식량이나 물이 바닥났습니다.")

	_arrival_timer += seconds
	while _arrival_timer >= Defs.ARRIVAL_SECONDS:
		_arrival_timer -= Defs.ARRIVAL_SECONDS
		_try_arrival()


func _update_rates() -> void:
	fire_lit = float(res.get("fuel", 0.0)) > 0.0
	starving = float(res.get("food", 0.0)) <= 0.0 or float(res.get("water", 0.0)) <= 0.0
	efficiency = 1.0
	if not fire_lit:
		efficiency *= Defs.PENALTY_NO_FIRE
	if starving:
		efficiency *= Defs.PENALTY_STARVING

	var r := {}
	for k: String in Defs.RESOURCES:
		r[k] = 0.0
	var counts := {}
	for s in survivors:
		if s["job"] >= 0:
			counts[s["job"]] = counts.get(s["job"], 0) + 1
	for i: int in plots:
		var n: int = counts.get(i, 0)
		if n == 0:
			continue
		var def: Dictionary = Defs.BUILDINGS[plots[i]["type"]]
		var produce: Dictionary = def.get("produce", {})
		var consume: Dictionary = def.get("consume", {})
		for k: String in produce:
			r[k] += float(produce[k]) * n * efficiency
		for k: String in consume:
			r[k] -= float(consume[k]) * n
	for k: String in Defs.SURVIVOR_UPKEEP:
		r[k] -= float(Defs.SURVIVOR_UPKEEP[k]) * survivors.size()
	r["fuel"] -= Defs.CAMPFIRE_FUEL_BASE + Defs.CAMPFIRE_FUEL_PER_LEVEL * (campfire_level() - 1)
	r["scrap"] += Defs.CAMPFIRE_SCRAP_PER_LEVEL * campfire_level() * efficiency
	rates = r


func _try_arrival() -> void:
	if survivors.size() >= capacity() or starving:
		return
	var used := {}
	for s in survivors:
		used[s["name"]] = true
	var pool: Array[String] = []
	for n in Defs.SURVIVOR_NAMES:
		if not used.has(n):
			pool.append(n)
	var who: String = pool.pick_random() if not pool.is_empty() else "생존자 %d" % (survivors.size() + 1)
	survivors.append({"name": who, "job": -1, "joined": elapsed})
	assign_jobs()
	_arrivals_log.append(who)
	_notice("%s이(가) 마을에 합류했습니다." % who)


func _pay(cost: Dictionary) -> void:
	for k: String in cost:
		res[k] = float(res[k]) - float(cost[k])


func _after_action() -> void:
	_update_rates()
	changed.emit()
	save_game()


func _notice(text: String) -> void:
	if not _quiet:
		notice.emit(text)


# --- 저장 / 불러오기 ---------------------------------------------------------

func save_game() -> void:
	var plot_list := []
	for i: int in plots:
		plot_list.append({"i": i, "type": plots[i]["type"], "level": plots[i]["level"]})
	var data := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"res": res,
		"survivors": survivors,
		"plots": plot_list,
		"elapsed": elapsed,
		"arrival_timer": _arrival_timer,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("저장 실패: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(data, "\t"))


## 저장 파일을 읽어 상태를 채운다. 없거나 버전이 다르면 false.
func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != SAVE_VERSION:
		push_warning("세이브 형식이 달라 새로 시작합니다.")
		return false

	res = {}
	for k: String in Defs.RESOURCES:
		res[k] = float(data["res"].get(k, 0.0))
	plots = {}
	for p: Dictionary in data["plots"]:
		plots[int(p["i"])] = {"type": String(p["type"]), "level": int(p["level"])}
	survivors.clear()
	for s: Dictionary in data["survivors"]:
		survivors.append({"name": String(s["name"]), "job": -1, "joined": float(s.get("joined", 0.0))})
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
	offline_summary = {"seconds": seconds, "delta": delta, "arrivals": _arrivals_log.duplicate()}
