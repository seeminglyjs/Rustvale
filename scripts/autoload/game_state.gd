extends Node
## 마을 전체의 상태(자원·생존자·경과 시간)를 들고 있는 전역 싱글턴.
## 일정 간격(TICK_SECONDS)마다 생산을 돌리고, 게임을 껐다 켜면
## 꺼져 있던 시간만큼(최대 MAX_OFFLINE_SECONDS) 진행을 몰아서 반영한다.

signal changed

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 1
const TICK_SECONDS := 1.0
const AUTOSAVE_SECONDS := 30.0
const MAX_OFFLINE_SECONDS := 8.0 * 60.0 * 60.0
## 게임 속 하루의 길이(초). 5분 = 1일.
const SECONDS_PER_DAY := 300.0

## 생존자 1명이 1초에 만드는/쓰는 양
const SCRAP_PER_SURVIVOR := 0.2
const FOOD_GATHER_PER_SURVIVOR := 0.08
const FOOD_EAT_PER_SURVIVOR := 0.05

var survivors: int = 3
var scrap: float = 0.0
var food: float = 10.0
## 마을이 세워진 뒤 흐른 게임 시간(초)
var elapsed: float = 0.0
## 마지막으로 켰을 때 반영된 오프라인 시간(초). UI 안내용.
var last_offline_seconds: float = 0.0

var _tick_accum := 0.0


func _ready() -> void:
	load_game()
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


## seconds 만큼 마을을 진행시킨다. 실시간 틱과 오프라인 진행이 같은 규칙을 쓴다.
func simulate(seconds: float) -> void:
	elapsed += seconds
	scrap += survivors * SCRAP_PER_SURVIVOR * seconds
	food += survivors * (FOOD_GATHER_PER_SURVIVOR - FOOD_EAT_PER_SURVIVOR) * seconds
	food = maxf(food, 0.0)


func get_day() -> int:
	return int(elapsed / SECONDS_PER_DAY) + 1


func save_game() -> void:
	var data := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"survivors": survivors,
		"scrap": scrap,
		"food": food,
		"elapsed": elapsed,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("저장 실패: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(data, "\t"))


func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("세이브 파일을 읽지 못해 새로 시작합니다.")
		return
	survivors = int(data.get("survivors", survivors))
	scrap = float(data.get("scrap", scrap))
	food = float(data.get("food", food))
	elapsed = float(data.get("elapsed", elapsed))

	var saved_at := float(data.get("saved_at", 0.0))
	if saved_at > 0.0:
		var away := Time.get_unix_time_from_system() - saved_at
		last_offline_seconds = clampf(away, 0.0, MAX_OFFLINE_SECONDS)
		if last_offline_seconds > 0.0:
			simulate(last_offline_seconds)
