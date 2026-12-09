extends Control
## 첫 화면: 마을 현황을 보여 주고 GameState가 바뀔 때마다 갱신한다.

@onready var _day: Label = $Margin/VBox/Header/Day
@onready var _survivors: Label = $Margin/VBox/Survivors
@onready var _scrap: Label = $Margin/VBox/Scrap
@onready var _food: Label = $Margin/VBox/Food
@onready var _offline: Label = $Margin/VBox/Offline
@onready var _pin: CheckButton = $Margin/VBox/PinToggle


func _ready() -> void:
	GameState.changed.connect(_refresh)
	_pin.button_pressed = get_window().always_on_top
	_pin.toggled.connect(func(on: bool) -> void: get_window().always_on_top = on)
	_show_offline_notice()
	_refresh()


func _refresh() -> void:
	_day.text = "%d일차" % GameState.get_day()
	_survivors.text = "생존자 %d명" % GameState.survivors
	_scrap.text = "고철 %d" % int(GameState.scrap)
	_food.text = "식량 %d" % int(GameState.food)


func _show_offline_notice() -> void:
	var secs := int(GameState.last_offline_seconds)
	if secs < 60:
		return
	var hours := secs / 3600
	var minutes := (secs % 3600) / 60
	var away := "%d시간 %d분" % [hours, minutes] if hours > 0 else "%d분" % minutes
	_offline.text = "자리를 비운 %s 동안에도 마을은 버텼습니다." % away
