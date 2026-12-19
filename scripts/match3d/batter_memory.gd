class_name BatterMemory
extends RefCounted
## 상대 타자들이 함께 기억하는 한 투수의 공 (투수가 바뀌거나 경기가 끝날 때만 지운다).
## 존 9칸 색칠(heat)이 곧 기억이다. 예상과 다른 곳·다른 속도로 오면 속고, 진한 칸에 또 오면 노려 친다.

const DECAY: float = 0.90 # 공 하나마다 모든 칸이 옅어지는 비율 (약 10구 기억)
const ADD: float = 0.3 # 던진 칸에 더하는 진하기
const SPEED_MEMORY: float = 0.4 # 예상 구속이 새 공 쪽으로 옮겨 가는 비율
const SIT_AIM: float = 0.4 # 진하기 1인 칸에 또 오면 조준 오차가 이만큼 준다
const REPEAT_KEEP: float = 0.75 # 같은 구종이 연달아 오면 속는 정도가 이 비율로 줄어든다
const TIMES_THROUGH: Array[float] = [1.0, 0.85, 0.7] # 같은 투수와 첫·둘째·셋째 이후 타석
const PAIR_BREAK: float = 0.2 # 높은 직구 다음 낮은 변화구는 보이는 변화가 1.2배
const HIGH_FB_GAP: float = 1.0 # 예상 높이보다 존 높이 절반(정규화 1.0) 이상 높은 직구
const CHASE_MAX: float = 0.2 # 크게 속은 볼에 더 휘두르는 확률의 최대
const READ_MAX: float = 0.45 # 컨택·선구가 가장 낮은 타자가 어긋남에 속는 비율
const READ_MIN: float = 0.2 # 가장 높은 타자
const TIMING_GAIN: float = 2.0 # 구속 차이는 위치보다 더 잘 속는다 (타이밍 허용 폭이 넓어서)
const TIMING_TO_HEIGHT: float = 2.5 # 일찍 휘두르면 아직 덜 떨어진 공 높이로(배트가 공 위로), 늦으면 공 아래로 간다 (초당 존 높이)

var heat: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0])
# 개인별 최근 6구. 다른 타자의 타석은 패턴 횟수에 포함하지 않는다.
var looks: Dictionary = {}
var last_result := {}
var misses := {}

func remember_miss(id: String) -> void:
	if id==_last_batter and previous.has("actual_zone_norm"):
		misses[id] = [last_category,previous.actual_zone_norm]

func remember_result(id: String, code: String) -> void:
	if id==_last_batter and previous.has("actual_zone_norm"):
		last_result[id] = [last_category,previous.actual_zone_norm,code]

var previous: Dictionary = {}
var expected_speed: float = -1.0 # 아직 공을 못 봤으면 -1
var last_category: int = -1
var streak: int = 0 # 같은 구종이 연달아 온 횟수 (첫 공 1)
var last_high: bool = false # 직전 공이 높은 직구였나
var faced: Dictionary = {} # 타자 id → 이 투수와 맞선 타석 수
var _last_batter: String = ""


## 타자 눈에 공이 올 것 같은 자리: 칸 진하기의 무게중심. 기억이 없으면 가운데
func expected_spot() -> Vector2:
	var sum: float = 0.0
	var at := Vector2.ZERO
	for i: int in range(9):
		sum += heat[i]
		at += StrikeZoneWidget.heat_cell_center(i) * heat[i]
	return at / sum if sum > 0.001 else Vector2.ZERO


## 이 타자가 이 투수와 지금 몇 번째 타석인지 (1부터)
func pa_number(batter_id: String) -> int:
	return int(faced.get(batter_id, 0)) + (0 if batter_id == _last_batter else 1)


static func is_fastball(pitch: PitchTypeData) -> bool:
	return pitch.category in [PitchTypeData.PitchCategory.FOUR_SEAM, PitchTypeData.PitchCategory.TWO_SEAM]


## 이번 공을 타자가 얼마나 잘못 읽는지. 공을 던질 때(기억에 넣기 전에) 한 번 부른다.
## aim_shift: 조준이 끌려가는 양(존 좌표), timing_shift: 스윙 시각이 밀리는 양(초, 음수면 일찍), aim_mult: 조준 오차 배율
func deceive(batter: PlayerData, info: Dictionary, pitch: PitchTypeData) -> Dictionary:
	var out := {"aim_shift": Vector2.ZERO, "timing_shift": 0.0, "aim_mult": 1.0, "chase": 0.0, "label": ""}
	var tunnel := PitchAndBatPhysics.tunnel_score(previous, info) if batter.player_id == _last_batter else 0.0
	info["tunnel"] = tunnel
	var weakness := batter.vulnerable_pitch()
	var susceptible := (weakness == "속구" and is_fastball(pitch)) or (weakness == "변화구" and not is_fastball(pitch))
	if expected_speed < 0.0:
		out.aim_mult = 1.07 if susceptible else 1.0
		return out
	var actual: Vector2 = info["actual_zone_norm"] as Vector2
	var read: float = lerpf(READ_MAX, READ_MIN, clampf(float(batter.contact + batter.eye) / 200.0, 0.0, 1.0))
	read *= TIMES_THROUGH[clampi(pa_number(batter.player_id) - 1, 0, TIMES_THROUGH.size() - 1)]
	if int(pitch.category) == last_category:
		read *= pow(REPEAT_KEEP, streak)
	if susceptible:
		read *= 1.10
	elif weakness == "완급 조절" and absf(expected_speed - float(info.speed_kmh)) >= 12.0:
		read *= 1.16
	var cell: int = StrikeZoneWidget.heat_cell(actual)
	out.aim_mult = 1.0 - SIT_AIM * (heat[cell] if cell >= 0 else 0.0)
	if cell >= 0:
		var history: Array = looks.get(batter.player_id, [])
		var repeats := history.count(int(pitch.category) * 9 + cell)
		if repeats >= 2:
			var recognition := minf(0.08, 0.04 * (repeats - 1))
			read *= 1.0 - recognition
			out.aim_mult = maxf(0.56, out.aim_mult * (1.0 - recognition))
	var expected: Vector2 = expected_spot()
	var shift: Vector2 = (expected - actual) * read
	var family: String = PitchTypeData.TABLE[pitch.category][7]
	var strength := clampf(float(pitch.grade) / 100.0, 0.0, 1.0)
	var edge := clampf(absf(actual.x), 0.0, 1.0)
	var low := clampf(-actual.y, 0.0, 1.0)
	var bend: Vector2 = info.get("break_norm", Vector2.ZERO)
	if family in ["slider", "cutter"] or pitch.category == PitchTypeData.PitchCategory.SWEEPER:
		shift.x -= clampf(bend.x, -1.0, 1.0) * edge * read * strength * 0.36
	elif pitch.category in [PitchTypeData.PitchCategory.SINKER, PitchTypeData.PitchCategory.TWO_SEAM, PitchTypeData.PitchCategory.FORKBALL, PitchTypeData.PitchCategory.SPLITTER, PitchTypeData.PitchCategory.SPLINKER]:
		shift.y += low * read * strength * 0.36
	shift *= 1.0 + 0.35 * tunnel
	var high_fb: bool = is_fastball(pitch) and actual.y - expected.y >= HIGH_FB_GAP
	if high_fb: # 직구 가치가 높을수록 더 떠 보인다
		shift.y -= maxf(0.0, float(pitch.grade - 60)) / 40.0 * 0.15
	if last_high and not is_fastball(pitch) and actual.y < -0.33:
		shift -= (info["break_norm"] as Vector2) * PAIR_BREAK * read
	out.timing_shift = (PitchAndBatPhysics.screen_flight_sec(expected_speed) - float(info["flight_time_sec"])) * read * TIMING_GAIN * (1.0 + tunnel * 0.35 + (0.20 * strength if family in ["change", "curve"] else 0.0))
	shift.y -= out.timing_shift * TIMING_TO_HEIGHT
	out.aim_shift = shift
	out.chase = minf(CHASE_MAX, (shift.length() + absf(out.timing_shift) / 0.1) * 0.15)
	if tunnel >= 0.70:
		out.label = "피치 터널 성공!"
	elif high_fb and shift.length() > 0.25:
		out.label = "높은 공에 헛스윙!"
	elif absf(out.timing_shift) > 0.04 or shift.length() > 0.35:
		out.label = "타이밍 뺏음!"
	return out


## 던진 공을 기억에 넣는다 (deceive 다음에)
func note(batter_id: String, info: Dictionary, pitch: PitchTypeData) -> void:
	previous = info
	if batter_id != _last_batter:
		_last_batter = batter_id
		faced[batter_id] = int(faced.get(batter_id, 0)) + 1
	for i: int in range(9):
		heat[i] *= DECAY
	var actual: Vector2 = info["actual_zone_norm"] as Vector2
	var cell: int = StrikeZoneWidget.heat_cell(actual)
	if cell >= 0:
		heat[cell] = minf(heat[cell] + ADD, 1.0)
	var history: Array = looks.get(batter_id, [])
	history.append(int(pitch.category) * 9 + cell if cell >= 0 else -1)
	if history.size() > 6:
		history.pop_front()
	looks[batter_id] = history
	var speed: float = float(info["speed_kmh"])
	expected_speed = speed if expected_speed < 0.0 else lerpf(expected_speed, speed, SPEED_MEMORY)
	streak = streak + 1 if int(pitch.category) == last_category else 1
	last_category = int(pitch.category)
	last_high = actual.y > 0.33 and is_fastball(pitch)

# 실제 투구의 난수열을 건드리지 않는 포수의 예상 배합.
func sign_for(arm: PlayerData, bat: PlayerData, balls: int, strikes: int, release: Vector3) -> Dictionary:
	var zones := HotColdZones.zones(bat)
	var weakness := bat.vulnerable_pitch()
	var pair := _last_batter==bat.player_id and (balls+strikes)>0
	var preview := RandomNumberGenerator.new()
	var best := -INF
	var sign := {}
	for i in arm.pitch_repertoire.size():
		var pitch: PitchTypeData = arm.pitch_repertoire[i]
		var fast := is_fastball(pitch)
		var fit := (weakness=="속구" and fast) or (weakness=="변화구" and not fast)
		for cell in 9:
			var spot := Vector2(cell%3-1,1-cell/3)*(0.51 if balls==3 else 0.71)
			if strikes==2 and balls<3 and cell>=6 and not fast: spot.y = -1.04
			var score := pitch.grade*0.012 - zones[cell]*0.34 - heat[cell]*0.65
			if fit: score += 0.21
			var prior: Array = last_result.get(bat.player_id,[])
			if not prior.is_empty() and prior[0]==pitch.category and spot.distance_to(prior[1])<0.72:
				if prior[2] in ["SINGLE","DOUBLE","TRIPLE","HOME_RUN"]: score -= 0.66
				elif prior[2]=="SO": score += 0.12
			var miss: Array = misses.get(bat.player_id,[])
			if strikes==2 and balls<3 and not miss.is_empty() and miss[0]==pitch.category and spot.distance_to(miss[1])<0.85:
				score += 0.38 if pitch.category!=last_category else 0.08
			if balls>=2: score -= 0.42*pitch.command_mult
			if strikes==2 and spot.y< -1: score += 0.26
			var tunnel := 0.0
			if pair:
				preview.seed = 732
				var sample := PitchAndBatPhysics.compute_pitch_trajectory(arm,pitch,spot,1,release,preview)
				tunnel = PitchAndBatPhysics.tunnel_score(previous,sample)
				score += tunnel*0.75
				if pitch.category==last_category: score -= 0.20*streak
			if score>best:
				best = score
				sign = {"index":i,"spot":spot,"label":pitch.display_name+" · "+str(["좌상","높게","우상","왼쪽","중앙","오른쪽","좌하","낮게","우하"][cell]),"tunnel":tunnel}
	return sign
