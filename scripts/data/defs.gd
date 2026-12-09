class_name Defs
extends RefCounted
## 게임 데이터 정의: 자원, 건물, 생존자 이름. 밸런스 수치는 모두 여기서 조정한다.
## 수치 단위는 "초당"이다 (게임 속 하루 = GameState.SECONDS_PER_DAY 초).

const RESOURCES: Array[String] = ["food", "water", "scrap", "fuel"]

const RESOURCE_NAMES := {
	"food": "식량",
	"water": "물",
	"scrap": "고철",
	"fuel": "연료",
}

const RESOURCE_COLORS := {
	"food": Color(0.55, 0.78, 0.36),
	"water": Color(0.42, 0.68, 0.92),
	"scrap": Color(0.74, 0.7, 0.66),
	"fuel": Color(0.93, 0.55, 0.25),
}

## 생존자 1명이 초당 소비하는 양
const SURVIVOR_UPKEEP := {"food": 0.03, "water": 0.035}

## 모닥불이 초당 태우는 연료: 기본 + 레벨당 추가
const CAMPFIRE_FUEL_BASE := 0.03
const CAMPFIRE_FUEL_PER_LEVEL := 0.01
## 모닥불 둘레를 뒤져 저절로 모이는 고철 (레벨당, 초당). 일꾼이 없어도 고철이 끊기지 않게 한다.
const CAMPFIRE_SCRAP_PER_LEVEL := 0.05

## 불이 꺼졌을 때, 식량이나 물이 바닥났을 때 생산 효율 배율 (겹치면 곱한다)
const PENALTY_NO_FIRE := 0.5
const PENALTY_STARVING := 0.5

## 새 생존자가 찾아오는 간격(초). 쉼터에 자리가 있고 식량·물이 남아 있어야 한다.
const ARRIVAL_SECONDS := 240.0

## 모닥불 레벨에 따른 건설 칸 수 (모닥불 칸 제외)
static func building_plots(campfire_level: int) -> int:
	return 3 + campfire_level * 2


## type: 내부 이름. name: 화면 이름. cost: 1레벨 건설 비용. growth: 업그레이드 비용 배율.
## slots: 1레벨 일자리 수(레벨마다 +1). produce/consume: 일꾼 1명당 초당 양.
## capacity: 1레벨 수용 인원(레벨마다 +capacity_per_level).
const BUILDINGS := {
	"campfire": {
		"name": "모닥불",
		"desc": "마을의 중심. 레벨이 곧 마을 등급이고, 올리면 건설 칸이 늘어난다.",
		"buildable": false,
		"cost": {"scrap": 60, "fuel": 20},
		"growth": 1.8,
		"slots": 0,
		"height": 30,
	},
	"shelter": {
		"name": "쉼터",
		"desc": "생존자가 머무는 곳. 수용 인원만큼 사람이 찾아온다.",
		"buildable": true,
		"cost": {"scrap": 40},
		"growth": 1.6,
		"slots": 0,
		"capacity": 4,
		"capacity_per_level": 2,
		"height": 40,
	},
	"garden": {
		"name": "텃밭",
		"desc": "식량을 기른다. 물을 조금 쓴다.",
		"buildable": true,
		"cost": {"scrap": 30},
		"growth": 1.6,
		"slots": 2,
		"produce": {"food": 0.14},
		"consume": {"water": 0.02},
		"height": 20,
	},
	"water_collector": {
		"name": "빗물 수집기",
		"desc": "빗물을 모아 거른다.",
		"buildable": true,
		"cost": {"scrap": 30},
		"growth": 1.6,
		"slots": 2,
		"produce": {"water": 0.17},
		"height": 46,
	},
	"scrapyard": {
		"name": "고철 작업장",
		"desc": "폐허에서 쓸 만한 고철을 골라낸다.",
		"buildable": true,
		"cost": {"scrap": 25},
		"growth": 1.6,
		"slots": 2,
		"produce": {"scrap": 0.2},
		"height": 36,
	},
	"woodpile": {
		"name": "장작 패는 곳",
		"desc": "모닥불에 넣을 연료를 마련한다.",
		"buildable": true,
		"cost": {"scrap": 25},
		"growth": 1.6,
		"slots": 2,
		"produce": {"fuel": 0.12},
		"height": 26,
	},
}

## 빈 칸에 지을 수 있는 건물 순서 (건설 메뉴 표시 순서)
const BUILD_MENU: Array[String] = ["shelter", "garden", "water_collector", "scrapyard", "woodpile"]

## 자동 배치 순서. 한 바퀴에 한 명씩 돌아가며 채운다.
const JOB_PRIORITY: Array[String] = ["water_collector", "garden", "woodpile", "scrapyard"]

const SURVIVOR_NAMES: Array[String] = [
	"민수", "지아", "순자 할머니", "도윤", "하린", "재석", "은비", "태오", "말순", "현우",
	"서연", "강철", "보람", "준호", "나래", "석구", "유나", "동현", "미진", "한결",
	"초롱", "덕배", "수아", "기철", "예린", "봉팔", "다온", "영식", "소율", "만복",
]


static func building_name(type: String) -> String:
	return BUILDINGS[type]["name"]


static func slots(type: String, level: int) -> int:
	var base: int = BUILDINGS[type].get("slots", 0)
	return base + level - 1 if base > 0 else 0


static func capacity(type: String, level: int) -> int:
	var def: Dictionary = BUILDINGS[type]
	if not def.has("capacity"):
		return 0
	return int(def["capacity"]) + int(def.get("capacity_per_level", 0)) * (level - 1)


## 1레벨로 지을 때(level=0) 또는 level에서 level+1로 올릴 때의 비용
static func cost(type: String, level: int) -> Dictionary:
	var def: Dictionary = BUILDINGS[type]
	var mult := pow(float(def["growth"]), float(maxi(level, 0)))
	var out := {}
	for res: String in def["cost"]:
		out[res] = ceili(float(def["cost"][res]) * mult)
	return out


static func format_cost(c: Dictionary) -> String:
	var parts: PackedStringArray = []
	for res: String in RESOURCES:
		if c.has(res):
			parts.append("%s %d" % [RESOURCE_NAMES[res], c[res]])
	return ", ".join(parts)


## 큰 수를 1.2K, 3.4M처럼 줄여 쓴다.
static func format_amount(v: float) -> String:
	var a := absf(v)
	if a < 1000.0:
		return str(int(floor(v)))
	var units := ["K", "M", "B", "T"]
	var i := -1
	while a >= 1000.0 and i < units.size() - 1:
		a /= 1000.0
		i += 1
	return "%s%.1f%s" % ["-" if v < 0 else "", a, units[i]]
