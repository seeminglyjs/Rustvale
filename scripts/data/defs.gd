class_name Defs
extends RefCounted
## 게임 데이터 정의: 자원, 건물, 생존자 이름. 밸런스 수치는 모두 여기서 조정한다.
## 수치 단위는 "초당"이다 (게임 속 하루 = GameState.SECONDS_PER_DAY 초).

const RESOURCES: Array[String] = ["food", "water", "scrap", "fuel", "wood"]

const RESOURCE_NAMES := {
	"food": "식량",
	"water": "물",
	"scrap": "고철",
	"fuel": "연료",
	"wood": "목재",
}

const RESOURCE_COLORS := {
	"food": Color(0.55, 0.78, 0.36),
	"water": Color(0.42, 0.68, 0.92),
	"scrap": Color(0.74, 0.7, 0.66),
	"fuel": Color(0.93, 0.55, 0.25),
	"wood": Color(0.78, 0.6, 0.4),
}

# --- 희귀 광물 -----------------------------------------------------------------

## 광부가 잔해를 깨다가, 원정대가 원정에서 가끔 찾는다. weight 가 클수록 흔하다.
const MINERALS := {
	"copper": {"name": "구리(동)", "weight": 45, "color": Color(0.85, 0.5, 0.3)},
	"silver": {"name": "은", "weight": 25, "color": Color(0.82, 0.84, 0.88)},
	"gold": {"name": "금", "weight": 15, "color": Color(0.95, 0.8, 0.3)},
	"rare_earth": {"name": "희토류", "weight": 10, "color": Color(0.6, 0.85, 0.7)},
	"diamond": {"name": "금강석", "weight": 5, "color": Color(0.7, 0.9, 1.0)},
}
const MINERAL_ORDER: Array[String] = ["copper", "silver", "gold", "rare_earth", "diamond"]


## 흔한 정도에 따라 광물 하나를 뽑는다
static func roll_mineral() -> String:
	var total := 0
	for id: String in MINERAL_ORDER:
		total += int(MINERALS[id]["weight"])
	var pick := randi() % total
	for id: String in MINERAL_ORDER:
		pick -= int(MINERALS[id]["weight"])
		if pick < 0:
			return id
	return MINERAL_ORDER[0]


## { 광물: 개수 } 또는 [광물, 광물 …] 을 "구리(동) 2, 은 1" 로
static func format_minerals(m: Variant) -> String:
	var counts := {}
	if m is Array:
		for id: String in m:
			counts[id] = int(counts.get(id, 0)) + 1
	else:
		counts = m
	var parts: PackedStringArray = []
	for id: String in MINERAL_ORDER:
		if int(counts.get(id, 0)) > 0:
			parts.append("%s %d" % [MINERALS[id]["name"], counts[id]])
	return ", ".join(parts)


# --- 개량 ---------------------------------------------------------------------

## 희귀 광물로 마을 연장과 시설을 고친다. 단계마다 효과가 쌓이고, 값은 (지금 단계 + 1)배로 오른다.
## mineral/count: 드는 광물. cost: 함께 드는 자원. per_level: 단계마다 오르는 양. max: 최고 단계.
const UPGRADES := {
	"axe": {"name": "구리 날 도끼", "desc": "나무 베는 속도 +%d%%", "mineral": "copper", "count": 1,
		"cost": {"scrap": 15, "wood": 10}, "per_level": 0.2, "max": 5},
	"pipes": {"name": "구리 배관", "desc": "빗물 수집기와 물 긷기 +%d%%", "mineral": "copper", "count": 2,
		"cost": {"scrap": 25, "wood": 10}, "per_level": 0.15, "max": 5},
	"pick": {"name": "은 도금 곡괭이", "desc": "잔해 깨는 속도 +%d%%", "mineral": "silver", "count": 1,
		"cost": {"scrap": 20, "wood": 15}, "per_level": 0.2, "max": 5},
	"stove": {"name": "금박 단열 난로", "desc": "난로 연료 소모 -%d%%", "mineral": "gold", "count": 1,
		"cost": {"scrap": 40, "wood": 20}, "per_level": 0.1, "max": 5},
	"alloy": {"name": "희토류 합금 연장", "desc": "모든 일 능률 +%d%%", "mineral": "rare_earth", "count": 1,
		"cost": {"scrap": 60, "wood": 30}, "per_level": 0.08, "max": 5},
	"drill": {"name": "금강석 날", "desc": "광부가 희귀 광물을 찾을 확률 +%d%%p", "mineral": "diamond", "count": 1,
		"cost": {"scrap": 80, "wood": 40}, "per_level": 0.1, "max": 3},
}
const UPGRADE_ORDER: Array[String] = ["axe", "pipes", "pick", "stove", "alloy", "drill"]


## level 단계에서 한 단계 더 올리는 값: { "res": {자원: 양}, "mineral": 광물 id, "count": 개수 }
static func upgrade_cost(id: String, level: int) -> Dictionary:
	var def: Dictionary = UPGRADES[id]
	var out := {}
	for k: String in def["cost"]:
		out[k] = int(def["cost"][k]) * (level + 1)
	return {"res": out, "mineral": String(def["mineral"]), "count": int(def["count"]) * (level + 1)}


# --- 직업 ---------------------------------------------------------------------

## 사람마다 직업이 하나 있다. 언제든 바꿀 수 있지만 경험치는 직업별로 따로 쌓인다
## (다른 직업으로 갔다가 돌아오면 예전 경험치를 이어서 쓴다).
const ROLES := {
	"worker": {"name": "일꾼", "desc": "건물에서 일하고, 남는 손은 연못에서 물을 긷고 나무꾼·광부의 물자를 나른다. 물이 모자라는데 비가 안 오면 알아서 물을 길으러 간다.",
		"perk": "숙련 단계마다 일 능률 +10%"},
	"lumberjack": {"name": "나무꾼", "desc": "마을 땅의 나무를 베어 목재를 모은다. 나무가 사라진 자리는 빈 땅이 된다.",
		"perk": "숙련 단계마다 나무 한 그루에서 목재 +2"},
	"miner": {"name": "광부", "desc": "마을 땅에 동굴이 있으면 동굴에서 희귀 광물을 캐고, 없으면 잔해 더미를 깨서 고철을 모은다.",
		"perk": "숙련 단계마다 희귀 광물을 얻을 확률 +10%"},
	"scout": {"name": "원정대", "desc": "원정을 나간다. 원정대만 마을 밖으로 나갈 수 있다.",
		"perk": "숙련 단계마다 원정에서 희귀 광물을 찾을 확률 +10%"},
}
const ROLE_ORDER: Array[String] = ["worker", "lumberjack", "miner", "scout"]
## 숙련 단계별로 필요한 누적 경험치 (일한 시간, 초). 1단계부터 시작한다.
# 하루가 1440초라서: 2단계 하루, 3단계 사흘, 4단계 이레, 5단계 보름
const XP_LEVELS: Array[int] = [0, 1440, 4320, 10080, 21600]
const WORKER_BONUS_PER_LEVEL := 0.1
## 나무 한 그루를 베는 데 걸리는 시간(초)과 얻는 목재
const CHOP_SECONDS := 60.0
const WOOD_PER_TREE := 3
const WOOD_PER_LEVEL := 1
## 새로 온 사람이 나무꾼을 맡는 기준: 마을 사람 이만큼에 나무꾼 한 명 (모자랄 때만. 직업은 언제든 바꿀 수 있다)
const PEOPLE_PER_LUMBERJACK := 5
## 잔해 더미 하나를 깨는 데 걸리는 시간(초)과 얻는 고철
const MINE_SECONDS := 60.0
const SCRAP_PER_ROCK := 8
const ORE_CHANCE_PER_LEVEL := 0.05
## 동굴에서 한 번 캘 때(MINE_SECONDS) 나오는 고철과 희귀 광물을 찾을 기본 확률. 동굴은 캐도 없어지지 않는다.
const SCRAP_PER_CAVE := 3
const CAVE_ORE_CHANCE := 0.12
## 마을 땅에 벨 나무나 깰 잔해가 없으면 숲 가장자리까지 나간다: 이만큼 느려지고, 땅은 비워지지 않는다.
const EDGE_SPEED := 0.5
## 건물 일자리가 없는 일꾼: 물자를 날라 나무꾼·광부의 속도를 올리고(1명당, 2명까지), 땅에 연못이 있으면 물을 긷는다(초당).
const HAUL_BONUS := 0.25
const HAUL_MAX := 2
## 일손이 모자라 다른 직업이 일꾼 일을 도울 때의 능률 (일꾼 1단계 = 1.0)
const HELP_SKILL := 0.8
const FETCH_WATER := 0.08
const SCOUT_RARE_PER_LEVEL := 0.1


static func role_level(xp: float) -> int:
	var level := 1
	for i in XP_LEVELS.size():
		if xp >= XP_LEVELS[i]:
			level = i + 1
	return level


## 다음 단계까지 [지금 쌓은 양, 필요한 양]. 최고 단계면 [0, 0].
static func role_progress(xp: float) -> Array:
	var level := role_level(xp)
	if level >= XP_LEVELS.size():
		return [0, 0]
	return [int(xp) - XP_LEVELS[level - 1], XP_LEVELS[level] - XP_LEVELS[level - 1]]

## 생존자 1명이 초당 소비하는 양
const SURVIVOR_UPKEEP := {"food": 0.03, "water": 0.035}

## 모닥불이 초당 태우는 연료: 기본 + 레벨당 추가
const CAMPFIRE_FUEL_BASE := 0.03
const CAMPFIRE_FUEL_PER_LEVEL := 0.01
## 모닥불 둘레를 뒤져 저절로 모이는 고철 (레벨당, 초당). 일꾼이 없어도 고철이 끊기지 않게 한다.
const CAMPFIRE_SCRAP_PER_LEVEL := 0.05

## 불이 꺼졌을 때, 식량이나 물이 바닥났을 때 생산 효율 배율 (겹치면 곱한다)
## 연료가 떨어지면 난로에 목재를 그대로 넣는다: 연료 1 대신 드는 목재 (장작으로 패면 0.5면 된다)
const WOOD_BURN := 1.0
## 밤에는 난로가 연료를 이만큼 더 태운다
const NIGHT_FUEL := 1.5
## 사람별 건강(0~100). 초당 깎이는 양: 물이 없을 때, 식량이 없을 때, 불이 꺼졌을 때(밤에는 두 배).
const HEALTH_THIRST := 0.05
const HEALTH_HUNGER := 0.03
const HEALTH_COLD := 0.012
## 모자란 것이 없을 때 초당 회복량 (0에서 100까지 이틀 반쯤). 앓아누워 쉬면 두 배.
const HEALTH_RECOVER := 0.028
## 이 밑으로 떨어지면 지쳐서 일이 느려지고(TIRED), 더 떨어지면 아파서 더 느려지고(ILL), 앓아누워 일을 못 한다(SICK).
## 앓아누운 사람은 HEALTH_BACK 까지 낫고서야 다시 일한다.
const HEALTH_TIRED := 70.0
const HEALTH_ILL := 40.0
const HEALTH_SICK := 20.0
const HEALTH_BACK := 40.0
const HEALTH_TIRED_WORK := 0.9
const HEALTH_ILL_WORK := 0.7
## 나무를 베거나 캐다가 다칠 확률(한 번 끝낼 때마다)과 다쳤을 때 깎이는 건강. 원정에서 돌아오면 깎이는 건강.
const INJURY_CHANCE := 0.012
const INJURY_HEALTH := 12.0
const EXPEDITION_WEAR := 8.0
## 병: 마을에 있는 사람은 하루에 이 확률로 병이 난다(비가 오는 동안은 두 배). 건강이 뚝 떨어지고,
## 다 나을(지치지 않을) 때까지 저절로 낫는 속도가 느리다. 약을 주면 바로 낫는다.
const ILLNESS_PER_DAY := 0.08
const ILLNESS_HEALTH := 45.0
const ILLNESS_RECOVER := 0.25
const PENALTY_NO_FIRE := 0.5
const PENALTY_STARVING := 0.6

## 새 생존자가 찾아오는 간격(초). 쉼터에 자리가 있고 식량·물이 남아 있어야 한다.
const ARRIVAL_SECONDS := 1440.0  # 하루에 한 번
## 이 인원을 넘으면 새 식구가 사람 수에 비례해 뜸하게 온다 (8명이면 이틀에 한 번, 16명이면 나흘에 한 번)
const ARRIVAL_POP := 4.0

## 땅 격자. 칸 (x, y) 는 화면에서 ((x - y) * TILE_W / 2, (x + y) * TILE_H / 2) 에 놓인다.
## 띠가 가로로 길기 때문에 땅은 "|x - y| 가 land_half_width 이하, x + y 가 land_rows 범위 안"인 칸들이다.
## 그 바깥은 아직 개척하지 않은 숲이고, 무엇이 서 있는지는 wild_object 가 칸마다 정해 둔다.
const TILE_W := 32
const TILE_H := 16
## 땅의 세로 가운데 (x + y 값). 모닥불이 이 줄에 놓인다.
const LAND_CENTER_V := 12
## 땅 바깥으로 숲을 보여 주는 거리 (x - y 단위, 한 단위 = 16px). 멀수록 어두워지다가 사라진다.
const WILD_RANGE := 14

## 모닥불 레벨에 따른 땅의 반폭 (x - y 의 최댓값). 레벨이 오르면 마을이 좌우로 넓어진다.
static func land_half_width(campfire_level: int) -> int:
	return 12 + campfire_level * 4


## 모닥불 레벨에 따른 땅의 세로 범위: x + y 가 [x, y) 안. 레벨이 오르면 위아래로도 조금씩 넓어진다.
static func land_rows(campfire_level: int) -> Vector2i:
	var half := 12 + (campfire_level - 1) * 2
	return Vector2i(LAND_CENTER_V - half, LAND_CENTER_V + half)


static func is_land_at(cell: Vector2i, campfire_level: int) -> bool:
	var rows := land_rows(campfire_level)
	var v := cell.x + cell.y
	return v >= rows.x and v < rows.y and absi(cell.x - cell.y) <= land_half_width(campfire_level)


## 땅 가장자리에서 얼마나 떨어졌는가 (x - y 단위, 땅 안이면 0)
static func wild_distance(cell: Vector2i, campfire_level: int) -> float:
	var rows := land_rows(campfire_level)
	var v := cell.x + cell.y
	var du := maxf(absi(cell.x - cell.y) - land_half_width(campfire_level), 0.0)
	var dv := maxf(maxf(rows.x - v, v - rows.y + 1), 0.0)
	return Vector2(du, dv * 0.5).length()  # 세로 한 칸은 가로의 절반 거리


static func cell_hash(cell: Vector2i) -> int:
	var h := (cell.x * 73856093) ^ (cell.y * 19349663) ^ 0x5bd1e995
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))


## 연못은 POND_GRID 칸짜리 구역마다 하나 있을 수도 없을 수도 있다. 물가는 둥글게 굽이치는 곡선이다.
const POND_GRID := 10
static var _water_cache := {}
static var _pond_cache := {}


## 구역 grid 의 연못. 없으면 빈 Dictionary. 좌표 단위는 칸(칸 (x, y)의 가운데가 (x + 0.5, y + 0.5)).
## { center: Vector2, radius: float, phase: Vector2 }
static func pond_at(grid: Vector2i) -> Dictionary:
	if _pond_cache.has(grid):
		return _pond_cache[grid]
	var pond := {}
	if cell_hash(grid + Vector2i(1009, 31)) % 5 < 2:
		var center := Vector2(grid.x * POND_GRID + 2.5 + cell_hash(grid + Vector2i(53, 7)) % 6,
				grid.y * POND_GRID + 2.5 + cell_hash(grid + Vector2i(7, 271)) % 6)
		var home := LAND_CENTER_V / 2.0
		var radius := 2.2 + float(cell_hash(grid + Vector2i(89, 613)) % 18) / 10.0
		if center.distance_to(Vector2(home, home)) >= radius + 5.5:  # 처음 마을 자리는 비운다
			pond = {"center": center, "radius": radius, "phase": Vector2(cell_hash(grid + Vector2i(3, 3)) % 628,
					cell_hash(grid + Vector2i(17, 5)) % 628) / 100.0}
	_pond_cache[grid] = pond
	return pond


## 연못 안쪽으로 얼마나 들어왔는지(칸 단위). 0보다 크면 물, 0이 물가.
static func pond_depth(pond: Dictionary, p: Vector2) -> float:
	var d: Vector2 = p - pond["center"]
	var angle := d.angle()
	var phase: Vector2 = pond["phase"]
	var r: float = pond["radius"]
	var edge := r * (1.0 + 0.16 * sin(angle * 2.0 + phase.x) + 0.1 * sin(angle * 3.0 + phase.y)
			+ 0.05 * sin(angle * 7.0 + phase.x * 2.0))
	return edge - d.length()


## 강은 처음 마을의 오른쪽 숲을 위에서 아래로 굽이쳐 흐른다. 마을 등급이 2가 되면 땅에 들어온다.
## RIVER_U 는 강 한가운데의 x - y, RIVER_HALF 는 강 폭의 절반(칸).
const RIVER_U := 22.0
const RIVER_HALF := 1.25
## 강이 땅에 들어오면 물 긷는 속도가 이만큼 빨라진다 (흐르는 물이라 고르고 뜨기 쉽다).
const RIVER_FETCH := 1.5


## 다리가 놓인 칸: 처음 마을과 같은 높이에서 강 한가운데.
const BRIDGE_CELL := Vector2i(17, -5)
## 강 건너 깊은 동굴(2x2)의 맨 위 칸: 다리 동쪽 끝 바로 너머. 다리를 고쳐야 광부가 갈 수 있다.
## 광맥이 드러나 있어서 한 번 캘 때 고철이 더 나오고 희귀 광물을 찾을 확률이 높다.
const DEEP_CAVE_CELL := Vector2i(20, -8)
const DEEP_CAVE_SCRAP := 5
const DEEP_CAVE_ORE := 0.12
## 다리를 고칠 수 있는 마을 등급, 고친 다리가 줄여 주는 원정 시간
const BRIDGE_LEVEL := 2
const BRIDGE_EXPEDITION := 0.15


## 세로 위치 v(= x + y)에서 강 한가운데의 x - y
static func river_center(v: float) -> float:
	return RIVER_U + 2.4 * sin(v * 0.16 + 1.3) + 0.8 * sin(v * 0.41 + 4.0)


## 강 안쪽으로 얼마나 들어왔는지(칸 단위). 0보다 크면 물.
static func river_depth(p: Vector2) -> float:
	var v := p.x + p.y
	var half := RIVER_HALF * (1.0 + 0.2 * sin(v * 0.29 + 2.0))
	return half - absf(p.x - p.y - river_center(v)) / 1.4142


## 그 칸이 강인지 (연못은 아님)
static func is_river(cell: Vector2i) -> bool:
	return river_depth(Vector2(cell) + Vector2(0.5, 0.5)) > 0.15


## 칸 좌표 p 에서 가장 깊은 물(연못이나 강) 깊이 (물이 아니면 음수)
static func water_depth(p: Vector2) -> float:
	var gx := floori(p.x / POND_GRID)
	var gy := floori(p.y / POND_GRID)
	var best := river_depth(p)
	for ax in range(gx - 1, gx + 2):
		for ay in range(gy - 1, gy + 2):
			var pond := pond_at(Vector2i(ax, ay))
			if not pond.is_empty():
				best = maxf(best, pond_depth(pond, p))
	return best


## 그 칸이 물(연못이나 강)인지: 칸 가운데가 물에 잠겼는지로 정한다. 물 위에는 아무것도 지을 수 없다.
static func is_water(cell: Vector2i) -> bool:
	if not _water_cache.has(cell):
		_water_cache[cell] = water_depth(Vector2(cell) + Vector2(0.5, 0.5)) > 0.15
	return _water_cache[cell]


## 동굴 입구(2x2)가 놓이는 칸. 폐건물과 같은 4칸 간격 자리 가운데 다른 것들이다.
static func _is_cave_anchor(cell: Vector2i) -> bool:
	if posmod(cell.x, 4) != 0 or posmod(cell.y, 4) != 0 or cell_hash(cell) % 6 != 1:
		return false
	for dx in 3:
		for dy in 3:
			if is_water(cell + Vector2i(dx, dy)):
				return false
	return true


static func _is_ruin_anchor(cell: Vector2i) -> bool:
	if posmod(cell.x, 4) != 0 or posmod(cell.y, 4) != 0 or cell_hash(cell) % 6 != 0:
		return false
	for dx in 3:
		for dy in 3:
			if is_water(cell + Vector2i(dx, dy)):
				return false  # 물에 걸친 폐건물은 없다
	return true


## 개척하기 전 그 칸에 서 있는 것: "", "tree", "rock", "ruin"(그 칸이 3x3 폐건물의 맨 위 칸).
## 땅이 넓어지면 여기 정해진 대로 실제 나무·잔해·폐건물이 된다.
static func wild_object(cell: Vector2i) -> String:
	if is_water(cell):
		return ""
	var deep := cell - DEEP_CAVE_CELL
	if deep.x >= -1 and deep.x <= 2 and deep.y >= -1 and deep.y <= 2:
		return ""  # 깊은 동굴 자리와 그 둘레
	if _is_ruin_anchor(cell):
		return "ruin"
	if _is_cave_anchor(cell):
		return "cave"
	# 폐건물이 차지하는 칸과 그 둘레 한 칸은 비운다
	var ax := floori(cell.x / 4.0) * 4
	var ay := floori(cell.y / 4.0) * 4
	if (_is_ruin_anchor(Vector2i(ax, ay)) or _is_cave_anchor(Vector2i(ax, ay))) and cell.x - ax < 3 and cell.y - ay < 3:
		return ""
	var r := cell_hash(cell) % 100
	if r < 34:
		return "tree"
	if r < 39:
		return "rock"
	return ""


## type: 내부 이름. name: 화면 이름. size: 차지하는 칸(한 변). cost: 1레벨 건설 비용.
## growth: 업그레이드 비용 배율. max_level: 있으면 그 레벨까지만. slots: 1레벨 일자리 수(레벨마다 +1).
## produce/consume: 일꾼 1명당 초당 양. capacity: 1레벨 수용 인원(레벨마다 +capacity_per_level).
## store: 1레벨에 쌓아 둘 수 있는 양(레벨마다 그만큼 더). 마을의 저장 한도는 모든 건물의 합이다.
## flat: 땅에 깔리는 것(길). repeat: 놓은 뒤에도 계속 이어서 놓는다.
## salvage: 치울 때 얻는 자원(없으면 건설 비용의 절반을 돌려받는다).
## repair: 폐건물을 고쳐서 바꿀 수 있는 건물과 비용 [{ into, cost }].
## clearable: 그 위에 건물을 놓으면 저절로 치워진다 (나무, 잔해 더미).
const BUILDINGS := {
	"campfire": {
		"name": "마을 광장",
		"desc": "마을의 중심. 무너진 건물 1층에 난로를 놓았다. 레벨이 곧 마을 등급이고, 올리면 땅이 넓어지고 본관이 조금씩 고쳐진다.",
		"buildable": false,
		"size": 3,
		"store": {"food": 150, "water": 150, "scrap": 200, "fuel": 100, "wood": 150},
		"cost": {"scrap": 60, "fuel": 20, "wood": 30},
		"growth": 1.45,   # 10단계(본관을 다 고친 모습)까지 한두 달이면 닿게. 1.8 이면 10단계에 고철 12,000 이 든다
		"slots": 0,
	},
	"shelter": {
		"name": "쉼터",
		"desc": "생존자가 머무는 곳. 수용 인원만큼 사람이 찾아온다.",
		"buildable": true,
		"size": 3,
		"cost": {"scrap": 40, "wood": 20},
		"growth": 1.6,
		"slots": 0,
		"capacity": 4,
		"capacity_per_level": 2,
	},
	"garden": {
		"name": "텃밭",
		"desc": "식량을 기른다. 물을 조금 쓴다.",
		"buildable": true,
		"size": 2,
		"store": {"food": 120},
		"cost": {"scrap": 20, "wood": 15},
		"growth": 1.6,
		"slots": 2,
		"produce": {"food": 0.14},
		"consume": {"water": 0.02},
	},
	"herb_garden": {
		"name": "약초밭",
		"desc": "약초를 길러 말려서 약을 만든다. 물을 조금 쓴다. 약이 셋 모이면 쉰다.",
		"buildable": true,
		"size": 2,
		"cost": {"scrap": 25, "wood": 30},
		"growth": 1.6,
		"slots": 1,
		"consume": {"water": 0.01},
		"makes_gear": "medicine",
	},
	"water_collector": {
		"name": "빗물 수집기",
		"desc": "비가 올 때만 빗물을 모은다. 비가 그치면 일꾼은 다른 일을 한다.",
		"needs_rain": true,
		"buildable": true,
		"size": 2,
		"store": {"water": 150},
		"cost": {"scrap": 30},
		"growth": 1.6,
		"slots": 2,
		"produce": {"water": 0.17},
	},
	"fishing_spot": {
		"name": "낚시터",
		"desc": "물고기를 잡아 말린다. 물을 쓰지 않고 비가 안 와도 된다. 연못이나 강 바로 옆에만 지을 수 있다.",
		"buildable": true,
		"size": 2,
		"store": {"food": 80},
		"cost": {"scrap": 15, "wood": 25},
		"growth": 1.6,
		"slots": 1,
		"produce": {"food": 0.1},
		"needs_shore": true,
	},
	"kitchen": {
		"name": "공동 부엌",
		"desc": "남는 식량과 물로 따뜻한 밥을 지어 나눈다. 밥을 먹는 동안 모두 더 빨리 회복하고 일도 조금 잘한다. 식량과 물이 하루 반치 넘게 있을 때만 짓는다.",
		"buildable": true,
		"size": 2,
		"store": {"food": 60, "water": 60},
		"cost": {"scrap": 30, "wood": 25},
		"growth": 1.0,
		"max_level": 1,
		"slots": 1,
		"consume": {"food": 0.02, "water": 0.02},
		"meal": true,
	},
	"nursery": {
		"name": "식림지",
		"desc": "묘목을 심어 나무로 기른다. 마을 땅에 벨 나무가 없으면 나무꾼이 여기서 제 속도로 벤다. 물을 조금 쓴다. 나무가 셋 자라 있으면 쉰다.",
		"buildable": true,
		"size": 2,
		"store": {"wood": 60},
		"cost": {"scrap": 20, "wood": 15},
		"growth": 1.6,
		"slots": 1,
		"consume": {"water": 0.01},
		"grows_trees": true,
	},
	"scrapyard": {
		"name": "고철 작업장",
		"desc": "폐허에서 쓸 만한 고철을 골라낸다.",
		"buildable": true,
		"size": 3,
		"store": {"scrap": 250},
		"cost": {"scrap": 25, "wood": 10},
		"growth": 1.6,
		"slots": 2,
		"produce": {"scrap": 0.2},
	},
	"woodpile": {
		"name": "장작 패는 곳",
		"desc": "나무꾼이 가져온 목재를 패서 난로에 넣을 연료로 만든다. 목재가 없으면 쉰다.",
		"buildable": true,
		"size": 2,
		"store": {"wood": 120, "fuel": 80},
		"cost": {"scrap": 15, "wood": 15},
		"growth": 1.6,
		"slots": 2,
		"produce": {"fuel": 0.12},
		"consume": {"wood": 0.06},
	},
	"path": {
		"name": "돌길",
		"desc": "마을에 길을 낸다. 놓은 뒤에도 계속 이어서 깔 수 있다.",
		"buildable": true,
		"size": 1,
		"cost": {"scrap": 2},
		"growth": 1.0,
		"max_level": 1,
		"slots": 0,
		"flat": true,
		"repeat": true,
	},
	"wall": {
		"name": "벽",
		"desc": "함석과 널을 덧대 세운 울. 나란히 놓으면 저절로 이어진다. 사람은 돌아서 다닌다.",
		"buildable": true,
		"size": 1,
		"cost": {"scrap": 3, "wood": 2},
		"growth": 2.0,
		"max_level": 3,
		"slots": 0,
		"repeat": true,
	},
	"gate": {
		"name": "출입문",
		"desc": "벽 사이에 놓는 문. 열려 있어서 사람이 지나다닌다. 옆의 벽을 따라 방향이 정해진다.",
		"buildable": true,
		"size": 1,
		"cost": {"scrap": 5, "wood": 10},
		"growth": 2.0,
		"max_level": 3,
		"slots": 0,
		"walkable": true,
	},
	"lamp": {
		"name": "가로등",
		"desc": "밤이 되면 불이 켜져 둘레를 밝힌다.",
		"buildable": true,
		"size": 1,
		"cost": {"scrap": 8},
		"growth": 1.0,
		"max_level": 1,
		"slots": 0,
	},
	"crate": {
		"name": "나무 상자",
		"desc": "고철과 목재를 조금 더 쌓아 둘 수 있다. 여럿 놓으면 그만큼 늘어난다.",
		"buildable": true,
		"size": 1,
		"store": {"scrap": 30, "wood": 30},
		"cost": {"wood": 8},
		"growth": 1.0,
		"max_level": 1,
		"slots": 0,
	},
	"tree": {
		"name": "나무",
		"desc": "나무꾼이 베면 목재가 된다. 직접 베거나 건물을 위에 놓아도 치워지지만 목재는 덜 나온다.",
		"buildable": false,
		"size": 1,
		"cost": {},
		"growth": 1.0,
		"max_level": 1,
		"slots": 0,
		"salvage": {"wood": 2},
		"clearable": true,
		"remove_label": "베어 내기",
	},
	"ruin": {
		"name": "폐건물",
		"desc": "오래전에 버려진 집. 고쳐서 쓰거나, 뒤져서 헐면 쓸 만한 것이 나온다.",
		"buildable": false,
		"size": 3,
		"cost": {},
		"growth": 1.0,
		"max_level": 1,
		"slots": 0,
		"salvage": {"scrap": 30, "fuel": 10},
		"remove_label": "뒤져서 헐기",
		# 헐지 않고 고쳐서 쓸 수도 있다. 새로 짓는 것보다 싸다.
		"repair": [
			{"into": "shelter", "cost": {"scrap": 20, "wood": 10}},
			{"into": "scrapyard", "cost": {"scrap": 12, "wood": 5}},
		],
	},
	"cave": {
		"name": "동굴",
		"desc": "광맥이 드러난 굴. 광부가 들어가 희귀 광물을 캔다. 캐도 없어지지 않고, 치울 수도 없다.",
		"buildable": false,
		"size": 2,
		"cost": {},
		"growth": 1.0,
		"max_level": 1,
		"slots": 0,
		"permanent": true,
	},
	"bridge": {
		"name": "다리",
		"desc": "강을 가로지르던 옛 다리. 가운데가 무너져 물에 처박혔다. 고치면 원정대가 강을 돌아가지 않아도 된다.",
		"buildable": false,
		"size": 1,
		"cost": {"wood": 60, "scrap": 30},
		"growth": 1.0,
		"max_level": 2,
		"slots": 0,
		"permanent": true,
	},
	"rock": {
		"name": "잔해 더미",
		"desc": "광부가 깨면 고철이 나온다. 직접 치워도 되지만 덜 나온다.",
		"buildable": false,
		"size": 1,
		"cost": {},
		"growth": 1.0,
		"max_level": 1,
		"slots": 0,
		"salvage": {"scrap": 4},
		"clearable": true,
		"remove_label": "치우기",
	},
}

## 건축 메뉴의 종류별 탭과 그 안의 건물 순서
const BUILD_CATEGORIES: Array[Dictionary] = [
	{"id": "living", "name": "주거", "types": ["shelter"]},
	{"id": "production", "name": "생산", "types": ["garden", "fishing_spot", "water_collector", "scrapyard", "woodpile", "herb_garden", "kitchen", "nursery"]},
	{"id": "decor", "name": "꾸미기", "types": ["path", "wall", "gate", "lamp", "crate"]},
]

## 자동 배치 순서. 한 바퀴에 한 명씩 돌아가며 채운다.
const JOB_PRIORITY: Array[String] = ["water_collector", "garden", "fishing_spot", "woodpile", "herb_garden", "nursery", "kitchen", "scrapyard"]

# --- 원정 ---------------------------------------------------------------------

const EXPEDITION_KINDS := {"materials": "건축 자재", "supplies": "생존 물품", "gear": "생존자 장비"}
const RISK_NAMES: Array[String] = ["", "낮음", "보통", "높음"]
## 위험도별로 "험한 꼴을 당해 대부분 두고 돌아올" 확률과 그때 가져오는 비율
const RISK_POOR_CHANCE: Array[float] = [0.0, 0.08, 0.18, 0.3]
const POOR_LOOT_RATIO := 0.4
## 위험도별로 원정대 한 사람이 다쳐서 돌아올 확률과, 다쳤을 때 깎이는 건강 (원정의 고됨 EXPEDITION_WEAR 에 더해서).
## 죽지는 않는다. 허탕을 친 원정에서는 다칠 확률이 두 배다.
const RISK_INJURY_CHANCE: Array[float] = [0.0, 0.05, 0.15, 0.3]
const EXPEDITION_INJURY := 30.0
const EXPEDITION_MAX_PARTY := 3

## minutes: 걸리는 시간(실제 분). level: 필요한 마을 등급. supplies: 1명이 들고 나가는 물자.
## loot: 1명이 가져오는 자원 [최소, 최대]. gear: 장비별로 원정 한 번에 하나 얻을 확률.
const EXPEDITIONS := {
	"junkyard": {
		"name": "폐차장", "kind": "materials", "minutes": 15, "risk": 1, "level": 1,
		"desc": "녹슨 차들이 쌓인 곳. 고철을 넉넉히 뜯어 올 수 있다.",
		"supplies": {"food": 4, "water": 4},
		"loot": {"scrap": [25, 45], "fuel": [3, 9]},
		"gear": {"tools": 0.15},
	},
	"mart": {
		"name": "버려진 마트", "kind": "supplies", "minutes": 20, "risk": 1, "level": 1,
		"desc": "선반 깊숙이 통조림과 생수가 남아 있다.",
		"supplies": {"food": 3, "water": 4},
		"loot": {"food": [18, 32], "water": [14, 26]},
		"gear": {"backpack": 0.2, "medicine": 0.3},
	},
	"clinic": {
		"name": "동네 의원", "kind": "supplies", "minutes": 40, "risk": 2, "level": 2,
		"desc": "약장은 대부분 털렸지만 서랍과 창고에 약이 남아 있다.",
		"supplies": {"food": 7, "water": 8},
		"loot": {"water": [6, 14]},
		"gear": {"medicine": 1.0},
	},
	"site": {
		"name": "무너진 공사장", "kind": "materials", "minutes": 45, "risk": 2, "level": 2,
		"desc": "철근과 자재가 그대로 남은 공사 현장. 발밑을 조심해야 한다.",
		"supplies": {"food": 8, "water": 9},
		"loot": {"scrap": [70, 110], "fuel": [8, 16]},
		"gear": {"tools": 0.3},
	},
	"outdoor": {
		"name": "등산용품점", "kind": "gear", "minutes": 60, "risk": 2, "level": 2,
		"desc": "배낭과 신발, 쓸 만한 장비를 찾을 수 있다.",
		"supplies": {"food": 10, "water": 12},
		"loot": {"food": [4, 10]},
		"gear": {"backpack": 0.7, "boots": 0.6},
	},
	"police": {
		"name": "경찰서", "kind": "gear", "minutes": 120, "risk": 3, "level": 3,
		"desc": "누군가 이미 다녀갔을지도 모른다. 남아 있다면 좋은 장비가 있다.",
		"supplies": {"food": 18, "water": 20},
		"loot": {"scrap": [30, 60], "fuel": [15, 30]},
		"gear": {"backpack": 0.5, "boots": 0.6, "tools": 0.6, "medicine": 0.5},
	},
}
const EXPEDITION_ORDER: Array[String] = ["junkyard", "mart", "clinic", "site", "outdoor", "police"]

## 장비. slot 이 있는 것은 생존자의 장비 칸에 끼워야 효과가 있다 (한 칸에 하나). 약은 쓰면 없어지는 것이라 칸이 없다.
## who: 알아서 나눠 줄 때 받는 사람 (scout 원정대, work 원정대가 아닌 사람)
const GEAR := {
	"backpack": {"name": "배낭", "slot": "bag", "who": "scout", "desc": "원정에서 멘 사람이 가져오는 양 +20%"},
	"boots": {"name": "튼튼한 신발", "slot": "clothes", "who": "scout", "desc": "원정에서 신은 사람은 다칠 확률이 절반. 원정대가 모두 신으면 걸리는 시간 -20%"},
	"tools": {"name": "연장 세트", "slot": "tool", "who": "work", "desc": "가진 사람의 일 능률 +20% (마을 일)"},
	"medicine": {"name": "약", "desc": "생존자 메뉴에서 아픈 사람에게 주면 건강 +45. 앓아누운 사람은 바로 일어난다. 쓰면 없어진다"},
}
const GEAR_ORDER: Array[String] = ["backpack", "boots", "tools", "medicine"]
## 생존자의 장비 칸
const GEAR_SLOTS := {"tool": "도구", "clothes": "옷·신발", "bag": "가방"}
const GEAR_SLOT_ORDER: Array[String] = ["tool", "clothes", "bag"]
## 약초밭에서 일꾼 한 명이 약 하나를 만드는 데 걸리는 시간(초, 게임 하루 반)과 약초밭이 쌓아 두는 약의 수
const MEAL_DAYS := 1.5      # 식량과 물이 이만큼(며칠치) 넘게 있어야 밥을 짓는다
const MEAL_RECOVER := 1.5   # 밥을 먹는 동안 건강 회복 배수
const MEAL_WORK := 0.1      # 밥을 먹는 동안 일 능률 덧셈
const NURSERY_SECONDS := 60.0   # 일꾼 한 명이 나무 한 그루를 길러 내는 시간 (나무꾼 한 명이 베는 시간과 같다)
const NURSERY_STOCK := 3        # 다 자란 나무를 이만큼까지 세워 둔다
const HERB_SECONDS := 2160.0
const HERB_STOCK := 3
## 약 하나가 올려 주는 건강
const MEDICINE_HEAL := 45.0
const BACKPACK_BONUS := 0.2
const BOOTS_BONUS := 0.2
const BOOTS_INJURY := 0.5   # 신발을 신은 원정대원이 다칠 확률 배수
const TOOLS_BONUS := 0.2    # 연장 세트를 가진 사람의 일 능률 덧셈


static func format_gear(g: Dictionary) -> String:
	var parts: PackedStringArray = []
	for id: String in GEAR_ORDER:
		if int(g.get(id, 0)) > 0:
			parts.append("%s %d" % [GEAR[id]["name"], g[id]])
	return ", ".join(parts)


static func format_minutes(seconds: float) -> String:
	var m := ceili(seconds / 60.0)
	if m >= 60:
		return "%d시간 %d분" % [m / 60, m % 60] if m % 60 > 0 else "%d시간" % (m / 60)
	return "%d분" % m


# --- 결정 이벤트 --------------------------------------------------------------

## 다음 결정할 일이 생길 때까지(초): 이 범위에서 고른다 (게임 0.75~1.5일 = 실제 18~36분)
const EVENT_GAP := Vector2(1080.0, 2160.0)
## 새 게임에서 첫 결정할 일이 생기는 때 (실제 10분)
const FIRST_EVENT_SECONDS := 600.0
## 이 시간(초) 안에 고르지 않으면 기본 선택지로 저절로 정한다 (실제 3시간: 자리를 오래 비워도 막히지 않게)
const DECISION_SECONDS := 10800.0
## 대기열에 쌓아 두는 최대 개수. 차 있으면 새 일은 생기지 않는다.
const DECISION_MAX := 3

## 결정 이벤트. text 와 result 의 {who} 는 그 일에 나오는 사람, fail 의 {hurt} 는 다친 사람.
## weight: 뽑힐 몫. needs: 생기는 조건 (room 잘 곳이 남음, rain 비가 옴, lumberjack 나무꾼이 있음, people 마을에 두 명 이상).
## 선택지: label, result(고른 뒤 알림), cost(내는 자원), gear_cost(내는 장비), lose(잃는 자원: 있는 만큼만),
##   gain(얻는 자원: 수 또는 [최소, 최대]), gear(얻는 장비 개수), gear_chance(장비를 얻을 확률), mineral_chance(희귀 광물 하나를 얻을 확률),
##   join(그 사람이 합류), odds(잘될 확률, 없으면 1), hurt(안 되면 한 사람이 다치는 양), fail(안 됐을 때 알림).
## default: 시간이 지나면 고르는 선택지. 그것을 고를 수 없으면(자원이 모자람 등) 고를 수 있는 마지막 선택지를 고른다.
## 마지막 선택지는 언제나 아무것도 내지 않는 것으로 둔다.
const EVENTS := {
	"wanderer": {
		"title": "문 앞의 방랑자", "weight": 3, "needs": ["room"],
		"text": "{who}이(가) 마을 어귀에 서 있다. 며칠을 굶은 얼굴이다.",
		"choices": [
			{"label": "받아들인다", "cost": {"food": 6, "water": 6}, "join": true, "result": "{who}이(가) 마을에 합류했습니다."},
			{"label": "먹을 것만 나눠 준다", "cost": {"food": 4, "water": 4}, "gain": {"scrap": [20, 35]},
				"result": "{who}이(가) 고마워하며 고철 더미가 있는 곳을 알려 주었습니다."},
			{"label": "돌려보낸다", "result": "{who}은(는) 말없이 떠났습니다."},
		],
		"default": 2,
	},
	"trader": {
		"title": "떠돌이 상인", "weight": 3, "needs": [],
		"text": "손수레를 끄는 상인이 들렀다. 고철을 받고 물건을 내놓겠다고 한다.",
		"choices": [
			{"label": "약을 산다", "cost": {"scrap": 40}, "gear": {"medicine": 1}, "result": "상인에게서 약을 샀습니다."},
			{"label": "통조림과 생수를 산다", "cost": {"scrap": 30}, "gain": {"food": 20, "water": 15}, "result": "통조림과 생수를 샀습니다."},
			{"label": "연장 세트를 산다", "cost": {"scrap": 90}, "gear": {"tools": 1}, "result": "연장 세트를 샀습니다."},
			{"label": "그냥 보낸다", "result": "상인은 다음 마을로 떠났습니다."},
		],
		"default": 3,
	},
	"signal": {
		"title": "정체 모를 신호", "weight": 2, "needs": ["people"],
		"text": "낡은 무전기에서 밤마다 같은 신호가 들린다. 숲 너머 어딘가다.",
		"choices": [
			{"label": "한 사람을 보내 찾아본다", "odds": 0.6, "gain": {"scrap": [30, 60], "fuel": [8, 16]}, "mineral_chance": 0.5,
				"result": "버려진 대피소를 찾아 물자를 챙겨 왔습니다.", "hurt": 25.0,
				"fail": "{hurt}이(가) 숲에서 길을 잃고 헤매다 다쳐서 돌아왔습니다."},
			{"label": "무시한다", "result": "신호는 며칠 뒤 끊겼습니다."},
		],
		"default": 1,
	},
	"traveler": {
		"title": "다친 여행자", "weight": 2, "needs": [],
		"text": "다리를 다친 여행자가 도움을 청한다. 약이 있으면 금방 걸을 수 있겠다.",
		"choices": [
			{"label": "약을 준다", "gear_cost": {"medicine": 1}, "mineral_chance": 1.0, "result": "여행자가 고맙다며 반짝이는 돌을 건넸습니다."},
			{"label": "물과 먹을 것만 준다", "cost": {"food": 3, "water": 3}, "result": "여행자는 절뚝이며 길을 떠났습니다."},
			{"label": "모른 척한다", "result": "여행자는 혼자 길을 떠났습니다."},
		],
		"default": 1,
	},
	"cache": {
		"title": "숲속의 창고", "weight": 2, "needs": ["lumberjack"],
		"text": "나무꾼이 숲에서 반쯤 묻힌 창고를 찾았다. 녹슨 문이 꽉 닫혀 있다.",
		"choices": [
			{"label": "통나무를 지렛대 삼아 연다", "cost": {"wood": 10}, "gain": {"scrap": [25, 45]}, "gear_chance": {"tools": 0.3},
				"result": "창고 문을 뜯어 열었습니다."},
			{"label": "그냥 둔다", "result": "창고는 숲속에 그대로 남았습니다."},
		],
		"default": 1,
	},
	"leak": {
		"title": "새는 지붕", "weight": 2, "needs": ["rain"],
		"text": "빗물이 창고 지붕으로 새어 들어온다. 쌓아 둔 식량이 젖고 있다.",
		"choices": [
			{"label": "고철로 지붕을 막는다", "cost": {"scrap": 15}, "result": "지붕을 막았습니다. 식량은 무사합니다."},
			{"label": "그냥 둔다", "lose": {"food": 8}, "result": "젖은 식량을 버렸습니다."},
		],
		"default": 0,
	},
}


# --- 날씨 ---------------------------------------------------------------------

## 날씨는 이 길이(초)의 구간마다 정해진다. 하루(1440초 = 실제 24분)의 절반.
const RAIN_SLOT := 720.0
## 구간마다 비가 올 확률(%). 맑은 구간이 RAIN_MAX_DRY 번 이어지면 다음은 반드시 비가 온다.
const RAIN_CHANCE := 40
const RAIN_MAX_DRY := 1
## 비가 올 때 빗물 수집기 생산 배수 (비가 오는 시간이 절반쯤이라 평균은 예전과 비슷하다)
const RAIN_BOOST := 2.0


static func _slot_wet(slot: int) -> bool:
	return slot <= 0 or cell_hash(Vector2i(slot, 7717)) % 100 < RAIN_CHANCE


## 게임 시간 t(초)에 비가 오는지. 시간만으로 정해지므로 꺼져 있던 동안의 날씨도 똑같이 계산된다.
static func is_raining_at(t: float) -> bool:
	var slot := int(floor(t / RAIN_SLOT))
	if _slot_wet(slot):
		return true
	for back in range(1, RAIN_MAX_DRY + 1):
		if _slot_wet(slot - back):
			return false
	return true


## [t, t + seconds] 가운데 비가 온 시간의 비율
static func rain_share(t: float, seconds: float) -> float:
	if seconds <= 0.0:
		return 1.0 if is_raining_at(t) else 0.0
	var wet := 0.0
	var at := t
	var end := t + seconds
	while at < end:
		var next := minf((floor(at / RAIN_SLOT) + 1.0) * RAIN_SLOT, end)
		if is_raining_at(at):
			wet += next - at
		at = next
	return wet / seconds


const SURVIVOR_WOMEN: Array[String] = ["지아", "순자 할머니", "하린", "은비", "말순", "서연", "보람", "나래", "유나", "미진",
	"초롱", "수아", "예린", "다온", "소율"]


static func gender_of(survivor_name: String) -> String:
	if SURVIVOR_NAMES.has(survivor_name):
		return "여" if SURVIVOR_WOMEN.has(survivor_name) else "남"
	return "여" if hash(survivor_name) % 2 == 0 else "남"


const SURVIVOR_NAMES: Array[String] = [
	"민수", "지아", "순자 할머니", "도윤", "하린", "재석", "은비", "태오", "말순", "현우",
	"서연", "강철", "보람", "준호", "나래", "석구", "유나", "동현", "미진", "한결",
	"초롱", "덕배", "수아", "기철", "예린", "봉팔", "다온", "영식", "소율", "만복",
]


static func building_name(type: String) -> String:
	return BUILDINGS[type]["name"]


static func building_size(type: String) -> int:
	return int(BUILDINGS[type]["size"])


## 마을 광장 본관의 모습 단계 (1~10). 무너진 건물을 조금씩 고쳐 간다. 레벨 10부터는 같은 모습이다.
const PLAZA_STAGES: Array[String] = ["", "무너진 건물에 난로를 놓음", "잔해를 치우고 입구에 천막", "마당에 돌을 깔고 2층 창을 막음",
	"2층에 유리창, 비계를 세움", "무너진 꼭대기 층을 다시 쌓고 옥탑을 올림", "3층에 유리창, 별채 지붕을 고침", "아래 세 층을 칠하고 간판을 닮",
	"전부 칠하고 옥상에 물탱크와 난간", "옥상 텃밭과 태양광, 마당에 등불과 게시판", "깃발과 새 간판, 진열창과 화단"]
const PLAZA_MAX_STAGE := 10

static func plaza_stage(level: int) -> int:
	return clampi(level, 1, PLAZA_MAX_STAGE)


## 그림 파일 이름 (res://assets/sprites/<이름>.png). 쉼터는 레벨에 따라 모습이 바뀐다.
static func sprite_name(type: String, level: int) -> String:
	if type == "shelter":
		return "shelter_1" if level <= 2 else ("shelter_2" if level <= 4 else "shelter_3")
	if type == "campfire":
		return "plaza_%d" % plaza_stage(level)
	if type == "ruin":
		return "ruin_1"
	if type == "bridge":
		return "bridge_broken" if level <= 1 else "bridge_fixed"
	if type == "cave" and level >= 2:
		return "cave_deep"
	if type == "wall":
		return "wall" if level <= 1 else "wall_%d" % mini(level, 3)   # 건설 메뉴와 놓을 때 보이는 그림(기둥과 양쪽 조각). 마을에서는 화면이 이웃을 보고 조각을 이어 붙인다
	if type == "gate":
		return ("gate" if level <= 1 else "gate_%d" % mini(level, 3)) + "_x"      # 방향은 화면이 옆의 벽을 보고 고른다
	if STAGED.has(type):
		var stage := building_stage(level)
		return type if stage == 1 else "%s_%d" % [type, stage]
	return type


## 레벨이 오르면 모습이 달라지는 건물 (그림 <이름>, <이름>_2, <이름>_3)
const STAGED: Array[String] = ["garden", "herb_garden", "water_collector", "fishing_spot", "nursery", "scrapyard", "woodpile"]
const STAGE_LEVELS: Array[int] = [3, 6]   # 이 레벨에서 2단계, 3단계 모습이 된다

static func building_stage(level: int) -> int:
	return 1 if level < STAGE_LEVELS[0] else (2 if level < STAGE_LEVELS[1] else 3)


## 벽·출입문의 단계 이름 (레벨 1~3)
const FENCE_STAGES: Array[String] = ["", "널과 함석", "철판을 덧댐", "철조망을 두름"]
const STORAGE_HINT := "저장하는 건물을 더 짓거나 레벨을 올리세요."

## 그 건물이 쌓아 둘 수 있는 양 (레벨에 비례)
static func storage(type: String, level: int) -> Dictionary:
	var out := {}
	var base: Dictionary = BUILDINGS[type].get("store", {})
	for k: String in base:
		out[k] = int(base[k]) * maxi(level, 1)
	return out


## 레벨까지 쳐서 치울 때 얻는 자원. 벽과 출입문은 단계를 올리는 데 든 것도 절반 돌려받는다 (다른 건물은 건설 비용의 절반만).
static func salvage_at(type: String, level: int) -> Dictionary:
	if type != "wall" and type != "gate":
		return salvage(type)
	var out := {}
	for l in maxi(level, 1):
		var c := cost(type, l)
		for res: String in c:
			out[res] = float(out.get(res, 0.0)) + float(c[res]) * 0.5
	for res: String in out:
		out[res] = floori(out[res])
	return out


static func max_level(type: String) -> int:
	return int(BUILDINGS[type].get("max_level", 0))


## 치울 때 얻는 자원
static func salvage(type: String) -> Dictionary:
	var def: Dictionary = BUILDINGS[type]
	if def.has("salvage"):
		return def["salvage"]
	var out := {}
	for res: String in def["cost"]:
		out[res] = floori(float(def["cost"][res]) * 0.5)
	return out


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
