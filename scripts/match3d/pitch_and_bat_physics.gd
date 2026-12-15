class_name PitchAndBatPhysics
extends RefCounted
## 모바일 정밀형 투구·타격·수비 판정 물리 엔진.
## 3D 씬 노드와 완전히 분리된 순수 연산 계층으로, 단위 테스트 및 밸런싱이 용이하다.

const GRAVITY_MPS2: float = 9.81
const DRAG_COEFF: float = 0.0030
const BACKSPIN_LIFT_MPS2: float = 2.6
const KNUCKLE_WOBBLE: float = 0.35 # 너클볼은 흔들리는 만큼 제구 범위가 넓다
const GOOD_RELEASE: float = 0.64 # 게이지 노란 구간의 끝에 해당하는 정확도
const BALL_RADIUS_M: float = 0.0366
const PLATE_HALF_DEPTH_M: float = 0.2159 # 홈플레이트 중간면에서 끝면까지

# 지금 타석에 선 타자의 존 높이. KBO ABS: 지면에서 키의 27.64% ~ 56.35%
static var zone_center_y: float = 0.7685 # 키 183cm
static var zone_half_h: float = 0.2627


static func set_batter_zone(batter: PlayerData) -> void:
	var h: float = float(batter.height_cm if batter != null else 183) / 100.0
	zone_center_y = h * (0.2764 + 0.5635) * 0.5
	zone_half_h = h * (0.5635 - 0.2764) * 0.5


static func zone_norm_to_world(zone_norm: Vector2, z_pos: float = 0.0) -> Vector3:
	var x: float = zone_norm.x * GameConfig.STRIKE_ZONE_HALF_WIDTH_M
	var y: float = zone_center_y + zone_norm.y * zone_half_h
	return Vector3(x, maxf(y, 0.12), z_pos)


## 공이 존 선을 스치기만 해도 스트라이크 (중간면 기준)
static func is_strike_zone(zone_norm: Vector2) -> bool:
	return absf(zone_norm.x) <= 1.0 + BALL_RADIUS_M / GameConfig.STRIKE_ZONE_HALF_WIDTH_M and absf(zone_norm.y) <= 1.0 + BALL_RADIUS_M / zone_half_h


## ABS 판정: 좌우는 중간면에서 한 번, 상하는 중간면과 끝면 두 곳 모두 선을 스쳐야 스트라이크
static func is_strike_pitch(info: Dictionary) -> bool:
	if not is_strike_zone(info["actual_zone_norm"] as Vector2):
		return false
	var mid: Vector3 = sample_pitch_position(info, 1.0)
	var before: Vector3 = sample_pitch_position(info, 0.98)
	var y_end: float = mid.y + (mid.y - before.y) / maxf(absf(mid.z - before.z), 0.001) * PLATE_HALF_DEPTH_M
	return absf(y_end - zone_center_y) <= zone_half_h + BALL_RADIUS_M


## 타자 쪽으로 크게 빠진 공이 몸에 맞았는지 (우타자는 포수가 볼 때 왼쪽에 선다)
static func hits_batter(batter: PlayerData, zone_norm: Vector2) -> bool:
	var inside: float = zone_norm.x * (1.0 if batter.bats == PlayerData.Handedness.LEFT else -1.0)
	return inside > 2.1 and inside < 4.0 and absf(zone_norm.y) < 2.2


## 타자 컨택 능력치(0~100) 및 스윙 모드·타격폼에 따른 PCI 정규화 반경 계산.
static func get_pci_radius_norm(batter: PlayerData, swing_mode: String) -> float:
	var contact_ratio: float = clampf(float(batter.contact) / 100.0, 0.0, 1.0)
	var base_radius: float = lerpf(0.24, 0.50, contact_ratio)
	match batter.batting_form:
		PlayerData.BattingForm.OPEN_STANCE:
			base_radius *= 1.04
		PlayerData.BattingForm.CROUCHED:
			base_radius *= 1.06
		PlayerData.BattingForm.HIGH_LEG_KICK:
			base_radius *= 0.96
		_:
			pass
	match swing_mode:
		"POWER":
			return base_radius * 0.72
		"BUNT":
			return base_radius * 1.15
		_:
			return base_radius


## 정밀 투구 입력(목표 코스 + 릴리즈 정확도) 기반 투구 궤적 및 도착점 산출.
## 게이지를 멈춘 자리에 따른 구속 차이(km/h). 게이지 숫자와 실제 구속이 같은 식을 쓴다.
static func power_velocity_offset(power: float) -> float:
	return lerpf(-10.0, 5.0, power)


## 던진 공이 들어가는 제구 범위의 반지름(스트라이크존 반폭 = 1). 화면의 주황 원과 같은 값이다.
static func get_command_radius_norm(pitcher: PlayerData, energy: float = 1.0, pitch: PitchTypeData = null) -> float:
	var form_mult: float = 0.92 if pitcher.pitching_form == PlayerData.PitchingForm.NO_WINDUP else 1.0
	var tired: float = 1.0 - clampf(energy, 0.0, 1.0)
	# 지칠수록 점점 더 빨리 넓어진다: 체력 75% 1.2배, 50% 1.5배, 25% 1.9배, 0% 2.3배
	var radius: float = lerpf(0.62, 0.14, clampf(float(pitcher.control) / 100.0, 0.0, 1.0)) * form_mult * (1.0 + 1.3 * pow(tired, 1.3))
	if pitch == null:
		return radius
	return radius * pitch.command_mult + (KNUCKLE_WOBBLE if pitch.category == PitchTypeData.PitchCategory.KNUCKLEBALL else 0.0)


## 목표에서 벗어나는 정도. 언제나 제구 범위 안이다: 게이지가 노란 구간 안이면 범위 안에 무작위로, 놓치면 범위 가장자리 쪽으로 간다.
static func roll_command_error(pitcher: PlayerData, accuracy: float, rng: RandomNumberGenerator, energy: float = 1.0, pitch: PitchTypeData = null) -> Vector2:
	var radius: float = get_command_radius_norm(pitcher, energy, pitch)
	var dist: float = radius * lerpf(1.0, 0.6, (accuracy - GOOD_RELEASE) / (1.0 - GOOD_RELEASE)) * sqrt(rng.randf())
	if accuracy >= 1.0 - 0.05 / 0.34:
		dist *= 0.20
	if accuracy < GOOD_RELEASE:
		dist = radius * rng.randf_range(0.75, 1.0)
	return Vector2.from_angle(rng.randf_range(0.0, TAU)) * dist


static func form_velocity_bonus(form: PlayerData.PitchingForm) -> float:
	match form:
		PlayerData.PitchingForm.OVERHAND:
			return 1.2
		PlayerData.PitchingForm.SIDEARM:
			return -1.0
		PlayerData.PitchingForm.UNDERHAND:
			return -2.5
		PlayerData.PitchingForm.NO_WINDUP:
			return -0.8
	return 0.0


## 공 하나에 쓰는 체력(투구 수 단위). 빨간 칸(0.8) 근처가 예전과 같고, 살살 던지면 덜, 세게 던지면 더 쓴다.
static func pitch_effort(power: float) -> float:
	return 0.55 + 1.2 * power * power


## 지칠수록 구속이 떨어진다 (남은 체력 0%면 12.5% 느려진다: 160 → 140 km/h)
static func fatigue_velocity_factor(energy: float) -> float:
	return 1.0 - 0.125 * pow(1.0 - clampf(energy, 0.0, 1.0), 1.5)


## 화면에서 공이 미트까지 오는 시간. 구속 차이를 크게 느끼게 한다:
## 100km/h대는 아주 느리고, 140km/h대는 치기 쉽고, 155km/h를 넘으면 치기 어렵다. (처음 정한 표보다 1.5배 빠르게)
const FLIGHT_CURVE: Array[Vector2] = [Vector2(90, 1.13), Vector2(100, 0.97), Vector2(120, 0.67), Vector2(140, 0.47), Vector2(150, 0.37), Vector2(155, 0.32), Vector2(160, 0.28), Vector2(170, 0.24)]


static func screen_flight_sec(speed_kmh: float) -> float:
	if speed_kmh <= FLIGHT_CURVE[0].x:
		return FLIGHT_CURVE[0].y
	for i: int in range(1, FLIGHT_CURVE.size()):
		var b: Vector2 = FLIGHT_CURVE[i]
		if speed_kmh <= b.x:
			var a: Vector2 = FLIGHT_CURVE[i - 1]
			return lerpf(a.y, b.y, (speed_kmh - a.x) / (b.x - a.x))
	return FLIGHT_CURVE[-1].y


static func compute_pitch_trajectory(
	pitcher: PlayerData,
	pitch: PitchTypeData,
	target_zone_norm: Vector2,
	release_accuracy: float,
	release_world: Vector3,
	rng: RandomNumberGenerator,
	power: float = -1.0, # 직접 던질 때 게이지를 멈춘 자리(0~1). 음수면 정확도로 구속을 정한다(AI)
	energy: float = 1.0
) -> Dictionary:
	var acc: float = clampf(release_accuracy, 0.0, 1.0)
	var actual_zone_norm: Vector2 = target_zone_norm + roll_command_error(pitcher, acc, rng, energy, pitch)

	# 구속 계산 (퍼펙트 릴리즈 + 투구폼 보정)
	var form_vel_bonus: float = form_velocity_bonus(pitcher.pitching_form)
	var max_vel_kmh: float = pitcher.get_max_velocity_kmh()
	var acc_vel_bonus: float = lerpf(-3.5, 2.5, acc)
	var speed_kmh: float = clampf(max_vel_kmh * pitch.velocity_ratio + acc_vel_bonus + form_vel_bonus + rng.randf_range(-1.0, 1.0), 60.0, 163.0)
	if power >= 0.0:
		speed_kmh = clampf(max_vel_kmh * pitch.velocity_ratio + form_vel_bonus + power_velocity_offset(power), 60.0, 168.0)
	speed_kmh = maxf(speed_kmh * fatigue_velocity_factor(energy), 60.0)
	var speed_mps: float = speed_kmh / 3.6
	var dist_m: float = absf(release_world.z)
	var flight_time_sec: float = screen_flight_sec(speed_kmh)

	var plate_world: Vector3 = zone_norm_to_world(actual_zone_norm, 0.0)
	var hand_sign: float = -1.0 if pitcher.throws == PlayerData.Handedness.LEFT else 1.0
	var movement_ratio: float = clampf(float(pitcher.movement) / 100.0, 0.0, 1.0)
	var moved: Vector2 = get_movement_m(pitcher, pitch)
	var typical: Vector2 = get_movement_m(pitcher, PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM))
	moved.x *= hand_sign
	typical.x *= hand_sign
	# 같은 구종도 매번 조금씩 다르게 움직인다
	var break_m: Vector2 = moved + Vector2(rng.randfn(0.0, 0.04), rng.randfn(0.0, 0.04))
	# 실제 비행시간 동안의 중력. 화면에서는 공이 느리게 오지만 휘는 모양은 실제와 같게 그린다
	var real_sec: float = dist_m / (speed_mps * 0.955)
	var bow_m: Vector2 = break_m + Vector2(0.0, -0.5 * GRAVITY_MPS2 * real_sec * real_sec)
	var late_break: float = pitch.late_break
	if pitch.category != PitchTypeData.PitchCategory.FOUR_SEAM:
		late_break *= lerpf(0.95, 1.35, movement_ratio) # 변화 능력치가 높을수록 더 늦게 확 꺾인다

	# 너클볼: 투수도 모르는 흔들림. 변화 능력치가 높을수록 크게 흔들린다
	var flutter: Array[Vector3] = []
	if pitch.category == PitchTypeData.PitchCategory.KNUCKLEBALL:
		for _axis: int in range(2):
			flutter.append(Vector3(rng.randf_range(1.5, 4.0) * lerpf(0.7, 1.4, movement_ratio), TAU * rng.randf_range(2.0, 5.0), rng.randf_range(0.0, TAU)))
		var drift: Vector2 = _flutter_at(flutter, real_sec)
		actual_zone_norm += Vector2(drift.x / GameConfig.STRIKE_ZONE_HALF_WIDTH_M, drift.y / zone_half_h).limit_length(KNUCKLE_WOBBLE)
		# 흔들려도 화면의 제구 범위 밖으로는 나가지 않는다
		actual_zone_norm = target_zone_norm + (actual_zone_norm - target_zone_norm).limit_length(get_command_radius_norm(pitcher, energy, pitch))
		plate_world = zone_norm_to_world(actual_zone_norm, 0.0)

	var info: Dictionary = {
		"pitch_name": pitch.display_name,
		"pitch_id": pitch.pitch_id,
		"pitch_grade": pitch.grade,
		"speed_kmh": speed_kmh,
		"flight_time_sec": flight_time_sec,
		"release_accuracy": acc,
		"power": power,
		"target_zone_norm": target_zone_norm,
		"actual_zone_norm": actual_zone_norm,
		"break_norm": (moved - typical) / Vector2(GameConfig.STRIKE_ZONE_HALF_WIDTH_M, zone_half_h),
		"release_world": release_world,
		"break_m": break_m,
		"bow_m": bow_m,
		"flutter": flutter,
		"real_sec": real_sec,
		"late_break": late_break,
		"plate_world": plate_world,
	}
	info["is_strike"] = is_strike_pitch(info)
	return info


## AI 타자가 공을 잘못 보는 폭(축마다). 구위가 좋고, 많이 꺾이고, 가운데에서 먼 공일수록 커진다.
static func get_ai_aim_error(batter: PlayerData, pitcher: PlayerData, pitch_info: Dictionary) -> float:
	var miss: float = lerpf(0.46, 0.26, float(batter.contact) / 100.0) + float(pitcher.stuff) / 100.0 * 0.12
	miss += (pitch_info["break_norm"] as Vector2).length() * 0.055
	return miss + maxf(0.0, (pitch_info["actual_zone_norm"] as Vector2).length() - 0.5) * 0.14


## 타자 눈에 보이는 도착 예상 위치. 꺾이기 전 위치에서 시작해 홈플레이트 앞에서 실제 코스로 휜다.
static func apparent_zone_norm(pitch_info: Dictionary, t_norm: float) -> Vector2:
	var t: float = clampf(t_norm, 0.0, 1.0)
	return (pitch_info["actual_zone_norm"] as Vector2) - (pitch_info["break_norm"] as Vector2) * 0.65 * (1.0 - t * t)


## 공의 위치. 출발점과 도착점을 잇는 선에서, 무브먼트와 중력이 만드는 포물선만큼 벗어났다가 돌아온다.
static func sample_pitch_position(pitch_info: Dictionary, t_norm: float) -> Vector3:
	var t: float = clampf(t_norm, 0.0, 1.15)
	var bow: Vector2 = pitch_info["bow_m"] as Vector2
	var bend: float = pow(t, float(pitch_info["late_break"])) - t
	# 중력은 늘 포물선이고, 구종의 무브먼트만 늦게 꺾인다
	var brk: Vector2 = pitch_info["break_m"] as Vector2
	var off: Vector2 = brk * bend + (bow - brk) * (t * t - t)
	var flutter: Array[Vector3] = pitch_info["flutter"]
	if not flutter.is_empty():
		var sec: float = float(pitch_info["real_sec"])
		off += (_flutter_at(flutter, t * sec) - _flutter_at(flutter, sec) * t) * 3.0 # 작은 화면에서도 보이게 키운다
	return (pitch_info["release_world"] as Vector3).lerp(pitch_info["plate_world"] as Vector3, t) + Vector3(off.x, off.y, 0.0)


## 구종의 좌우·상하 무브먼트(m, 우투 기준). 직구와의 차이를 변화 능력치와 구종 가치만큼 키운다.
static func get_movement_m(pitcher: PlayerData, pitch: PitchTypeData) -> Vector2:
	var fastball := Vector2(-PitchTypeData.FASTBALL_HB_CM, PitchTypeData.FASTBALL_IVB_CM) / 100.0
	var own := Vector2(pitch.horizontal_break_m, pitch.vertical_break_m)
	if pitch.category not in [PitchTypeData.PitchCategory.KNUCKLEBALL, PitchTypeData.PitchCategory.EEPHUS]:
		var life: float = lerpf(0.7, 2.6, clampf(float(pitcher.movement) / 100.0, 0.0, 1.0)) * lerpf(0.75, 1.25, float(pitch.grade) / 100.0)
		own = fastball + (own - fastball) * life
	# 팔이 낮을수록 덜 뜨고 옆으로 더 휜다
	var arm_deg: float = {PlayerData.PitchingForm.OVERHAND: 75.0, PlayerData.PitchingForm.SIDEARM: 5.0, PlayerData.PitchingForm.UNDERHAND: -30.0}.get(pitcher.pitching_form, 45.0)
	var k: float = clampf(0.4 * (45.0 - arm_deg) / 45.0, -0.3, 0.8)
	return Vector2(own.x * (1.0 + k), own.y * (1.0 - k))


## 사인파로 흔들리는 힘을 sec초 동안 받았을 때 밀려난 거리 (x, y축마다 [세기, 빠르기, 시작 위치])
static func _flutter_at(flutter: Array[Vector3], sec: float) -> Vector2:
	var out := Vector2.ZERO
	for i: int in range(2):
		var f: Vector3 = flutter[i]
		out[i] = f.x / (f.y * f.y) * (sin(f.z) + f.y * sec * cos(f.z) - sin(f.y * sec + f.z))
	return out


## PCI 오차 + 타이밍 오차 + 투수 구위 vs 타자 파워/컨택으로 타구 물리 산출.
const CONTACT_LIMIT: float = 1.38


static func direction_label(batter: PlayerData, direction: Vector2) -> String:
	if direction.y != 0:
		return "어퍼스윙" if direction.y > 0 else "다운스윙"
	var pull: bool = (direction.x > 0) == (batter.bats == PlayerData.Handedness.LEFT)
	return "당겨치기" if pull else "밀어치기"


static func evaluate_swing(
	batter: PlayerData,
	pitcher: PlayerData,
	pitch_info: Dictionary,
	pci_norm: Vector2,
	timing_error_sec: float,
	swing_mode: String,
	rng: RandomNumberGenerator,
	direction: Vector2 = Vector2.ZERO,
	already_caught: bool = false
) -> Dictionary:
	var ball_zone: Vector2 = pitch_info["actual_zone_norm"] as Vector2
	var pci_radius: float = get_pci_radius_norm(batter, swing_mode)
	var pci_diff: Vector2 = ball_zone - pci_norm
	var pci_dist: float = pci_diff.length()
	var pci_err_ratio: float = pci_dist / maxf(pci_radius, 0.1)

	var abs_timing: float = absf(timing_error_sec)
	var max_timing_window: float = 0.22 if swing_mode != "POWER" else 0.18
	if batter.batting_form == PlayerData.BattingForm.HIGH_LEG_KICK:
		max_timing_window *= 0.95
	var timing_err_ratio: float = abs_timing / max_timing_window

	# 헛스윙 판정
	if already_caught or pci_err_ratio > CONTACT_LIMIT or timing_err_ratio > 1.18:
		return {
			"outcome": "SWINGING_STRIKE",
			"hit_quality": "WHIFF",
			"missed_timing": already_caught or timing_err_ratio > 1.18,
			"pci_err_ratio": pci_err_ratio,
			"timing_error_sec": timing_error_sec,
			"exit_velocity_kmh": 0.0,
			"launch_angle_deg": 0.0,
			"spray_angle_deg": 0.0,
			"swing_mode": swing_mode,
		}

	# 타격 방향(Spray Angle): 우타자 기준 빠르면 좌측(-), 늦으면 우측(+). 좌타자는 반대.
	var handed_sign: float = -1.0 if batter.bats == PlayerData.Handedness.LEFT else 1.0
	var timing_normalized: float = clampf(timing_error_sec / max_timing_window, -1.2, 1.2)
	var spray_deg: float = handed_sign * timing_normalized * 48.0 + rng.randf_range(-6.0, 6.0)

	if swing_mode != "BUNT" and direction.x != 0:
		spray_deg += direction.x * 22.0

	# 파울 판정 (극단적 타이밍 또는 PCI 외곽 스침)
	if absf(spray_deg) > 45.0 or (pci_err_ratio > 1.08 and rng.randf() < 0.72):
		return {
			"outcome": "FOUL",
			"hit_quality": "FOUL",
			"pci_err_ratio": pci_err_ratio,
			"timing_error_sec": timing_error_sec,
			"exit_velocity_kmh": clampf(115.0 + rng.randf_range(-15.0, 20.0), 80.0, 145.0),
			"launch_angle_deg": rng.randf_range(12.0, 58.0),
			"spray_angle_deg": spray_deg,
			"swing_mode": swing_mode,
		}

	# 인플레이 컨택 품질 산출 (0.0 ~ 1.0)
	var pci_score: float = clampf(1.0 - pci_err_ratio * 0.82, 0.0, 1.0)
	var timing_score: float = clampf(1.0 - timing_err_ratio * 0.85, 0.0, 1.0)
	var contact_score: float = clampf(pci_score * 0.62 + timing_score * 0.38, 0.05, 1.0)
	contact_score = clampf(contact_score * (1.0 + HotColdZones.EFFECT * HotColdZones.value_at(batter, ball_zone)), 0.05, 1.0) # 타자의 핫·콜드 존

	var power_ratio: float = clampf(float(batter.power) / 100.0, 0.0, 1.0)
	var contact_ratio: float = clampf(float(batter.contact) / 100.0, 0.0, 1.0)
	var stuff_ratio: float = clampf(float(pitcher.stuff) / 100.0, 0.0, 1.0)
	var pitch_grade_ratio: float = clampf(float(pitch_info.get("pitch_grade", 70)) / 100.0, 0.0, 1.0)
	var pitch_speed_kmh: float = float(pitch_info.get("speed_kmh", 145.0))

	var exit_vel_kmh: float = 0.0
	var launch_deg: float = 0.0
	var quality_label: String = "SOLID"

	if swing_mode == "BUNT":
		exit_vel_kmh = clampf(lerpf(36.0, 62.0, contact_score) + rng.randf_range(-5.0, 5.0), 28.0, 68.0)
		launch_deg = rng.randf_range(-18.0, -4.0)
		spray_deg = clampf(spray_deg * 0.75, -38.0, 38.0)
		quality_label = "BUNT"
	else:
		var mode_power_bonus: float = 12.0 if swing_mode == "POWER" else 0.0
		match batter.batting_form:
			PlayerData.BattingForm.CLOSED_STANCE:
				mode_power_bonus += 2.5
			PlayerData.BattingForm.HIGH_LEG_KICK:
				mode_power_bonus += 3.5
			PlayerData.BattingForm.CROUCHED:
				mode_power_bonus -= 1.5
			_:
				pass
		var pitcher_suppress: float = (stuff_ratio * 0.6 + pitch_grade_ratio * 0.4) * 14.0
		var base_ev: float = 129.0 + power_ratio * 17.0 + contact_ratio * 8.0 + (pitch_speed_kmh - 140.0) * 0.35 + mode_power_bonus - pitcher_suppress
		exit_vel_kmh = clampf(base_ev * lerpf(0.62, 1.18, contact_score) + rng.randf_range(-4.0, 4.5), 72.0, 184.0)

		# PCI 수직 오차로 발사각 결정: 공보다 PCI가 아래(공의 밑부분을 깎음, pci_diff.y > 0) -> 뜬공/홈런
		# PCI가 위(공의 윗부분을 찍음, pci_diff.y < 0) -> 땅볼
		var vert_offset_norm: float = clampf(pci_diff.y / maxf(pci_radius, 0.15), -1.2, 1.2)
		var mode_lift: float = (7.0 if swing_mode == "POWER" else 2.0) + direction.y * 16.0
		launch_deg = clampf(12.0 + vert_offset_norm * 32.0 + mode_lift + rng.randf_range(-5.0, 5.0), -22.0, 66.0)
		# 낮게 뻗는 타구에 속도를 더하고, 뜬공과 번트의 비거리는 유지한다.
		exit_vel_kmh = minf(184.0, exit_vel_kmh * (1.0 + 0.08 * (1.0 - smoothstep(5.0, 18.0, launch_deg))))

		if contact_score >= 0.85 and exit_vel_kmh >= 152.0 and launch_deg >= 16.0 and launch_deg <= 38.0:
			quality_label = "PERFECT"
		elif contact_score >= 0.72 and exit_vel_kmh >= 140.0:
			quality_label = "BARREL"
		elif contact_score >= 0.48:
			quality_label = "SOLID"
		else:
			quality_label = "WEAK"

	return {
		"outcome": "IN_PLAY",
		"hit_quality": quality_label,
		"contact_score": contact_score,
		"pci_err_ratio": pci_err_ratio,
		"timing_error_sec": timing_error_sec,
		"exit_velocity_kmh": exit_vel_kmh,
		"launch_angle_deg": launch_deg,
		"spray_angle_deg": clampf(spray_deg, -44.5, 44.5),
		"swing_mode": swing_mode,
	}


## 기본 9인 야수 수비 시프트 포지션(월드 좌표 m) 및 기본 수비력 반환.
static func get_default_fielders(defense_rating_base: int = 72) -> Array[Dictionary]:
	return [
		{"pos": "P", "name": "투수", "world": Vector3(0.0, 0.0, -18.44), "fielding": defense_rating_base - 4},
		{"pos": "C", "name": "포수", "world": Vector3(0.0, 0.0, 1.6), "fielding": defense_rating_base + 2},
		{"pos": "1B", "name": "1루수", "world": Vector3(20.5, 0.0, -27.0), "fielding": defense_rating_base - 2},
		{"pos": "2B", "name": "2루수", "world": Vector3(10.0, 0.0, -42.0), "fielding": defense_rating_base + 4},
		{"pos": "3B", "name": "3루수", "world": Vector3(-19.5, 0.0, -29.0), "fielding": defense_rating_base + 1},
		{"pos": "SS", "name": "유격수", "world": Vector3(-11.0, 0.0, -41.5), "fielding": defense_rating_base + 6},
		{"pos": "LF", "name": "좌익수", "world": Vector3(-42.0, 0.0, -78.0), "fielding": defense_rating_base},
		{"pos": "CF", "name": "중견수", "world": Vector3(0.0, 0.0, -96.0), "fielding": defense_rating_base + 5},
		{"pos": "RF", "name": "우익수", "world": Vector3(42.0, 0.0, -78.0), "fielding": defense_rating_base},
	]


## 인플레이 타구의 3D 궤적(비행 + 바운드/굴림) 및 야수 수비력/실책 기반 최종 결과 산출.
static func simulate_batted_ball_and_defense(
	batted: Dictionary,
	batter: PlayerData,
	fielders: Array[Dictionary],
	rng: RandomNumberGenerator
) -> Dictionary:
	var ev_kmh: float = float(batted["exit_velocity_kmh"])
	var ev_mps: float = ev_kmh / 3.6
	var launch_rad: float = deg_to_rad(float(batted["launch_angle_deg"]))
	var spray_deg: float = float(batted["spray_angle_deg"])
	var spray_rad: float = deg_to_rad(spray_deg)

	var horiz_speed: float = ev_mps * cos(launch_rad)
	var vel: Vector3 = Vector3(
		sin(spray_rad) * horiz_speed,
		ev_mps * sin(launch_rad),
		-cos(spray_rad) * horiz_speed
	)
	var pos: Vector3 = Vector3(0.0, 0.92, 0.0)

	var points: Array[Vector3] = [pos]
	var times: Array[float] = [0.0]
	var dt: float = 0.04
	var t: float = 0.0
	var first_landing_pos: Vector3 = pos
	var first_landing_time: float = 0.0
	var landed: bool = false
	var is_home_run: bool = false
	var home_run_time := 0.0
	var fence_dist: float = GameConfig.get_fence_distance_m(spray_deg)
	var fence_height: float = GameConfig.FENCE_HEIGHT_M

	var fence_time: float = -1.0
	var ground_rule: float = -1.0 # 땅에 한 번 튄 공이 담장을 넘은 시각. 그 전에 못 잡았으면 인정 2루타
	var air_end_time: float = -1.0 # 땅이나 담장에 처음 닿은 시각. 그 전에 잡아야 뜬공 아웃이다

	for _step: int in range(260):
		t += dt
		if not landed:
			# 공기 저항 + 중력 + 뜬공 백스핀 양력(마그누스 효과)
			var speed: float = vel.length()
			var drag_accel: Vector3 = -vel * (DRAG_COEFF * speed)
			var lift_y: float = BACKSPIN_LIFT_MPS2 if float(batted["launch_angle_deg"]) >= 16.0 else 0.0
			vel += (Vector3(0.0, -GRAVITY_MPS2 + lift_y, 0.0) + drag_accel) * dt
			pos += vel * dt

			var radial_dist: float = Vector2(pos.x, pos.z).length()
			if not is_home_run and radial_dist >= fence_dist:
				var prev: Vector3 = points.back()
				var before: float = Vector2(prev.x, prev.z).length()
				var crossing: float = (fence_dist - before) / maxf(0.001, radial_dist - before)
				if lerpf(prev.y, pos.y, crossing) >= fence_height:
					is_home_run = true
					home_run_time = t - dt + dt * crossing
				else:
					air_end_time = t
					fence_time = t
					pos = _wall_contact(pos, fence_dist)
					vel = Vector3(-vel.x * 0.35, minf(vel.y, 1.5), -vel.z * 0.35)

			if pos.y <= 0.08:
				pos.y = 0.08
				landed = true
				first_landing_pos = pos
				first_landing_time = t
				if air_end_time < 0.0:
					air_end_time = t
				vel.y = maxf(absf(vel.y) * 0.32, 0.0)
				vel.x *= 0.85
				vel.z *= 0.85
		else:
			# 지면 바운드/굴림 감속
			if pos.y > 0.08 or vel.y > 0.1:
				vel.y -= GRAVITY_MPS2 * dt
				pos += vel * dt
				if pos.y <= 0.08:
					pos.y = 0.08
					vel.y = 0.0
			else:
				var horiz_vel: Vector3 = Vector3(vel.x, 0.0, vel.z)
				var hspeed: float = horiz_vel.length()
				if hspeed < 1.8:
					break
				var decel: float = 4.5 * dt
				var new_speed: float = maxf(hspeed - decel, 0.0)
				vel = horiz_vel.normalized() * new_speed
				pos += vel * dt
			# 첫 바운드 도중에도 같은 벽을 적용한다. 한 번 땅에 닿은 공은 홈런이 아니다.
			if not is_home_run and ground_rule < 0.0 and Vector2(pos.x, pos.z).length() >= fence_dist - 0.45:
				if pos.y >= fence_height:
					ground_rule = t
					points.append(pos)
					times.append(t)
					continue
				fence_time = t
				pos = _wall_contact(pos, fence_dist)
				vel = Vector3(-vel.x * 0.30, vel.y, -vel.z * 0.30)

		points.append(pos)
		times.append(t)
		if (is_home_run or ground_rule >= 0.0) and Vector2(pos.x, pos.z).length() >= fence_dist + 16.0:
			break

	var final_dist_m: float = Vector2(first_landing_pos.x, first_landing_pos.z).length()
	if is_home_run:
		var hr_dist: float = Vector2(pos.x, pos.z).length()
		return {
			"result_code": "HOME_RUN",
			"home_run_time": home_run_time,
			"result_label": "HOME RUN",
			"bases_gained": 4,
			"is_out": false,
			"is_error": false,
			"distance_m": hr_dist,
			"hang_time_sec": first_landing_time if landed else t,
			"fielder_pos": "CF",
			"fielder_name": "외야수",
			"fielder_target": Vector3(pos.x, 0.0, pos.z).limit_length(fence_dist - 1.5),
			"trajectory_points": points,
			"trajectory_times": times,
			"play_by_play": "담장을 훌쩍 넘어가는 초대형 홈런! (타구속도 %.1f km/h, 발사각 %.1f°, 비거리 %.1f m)" % [ev_kmh, float(batted["launch_angle_deg"]), hr_dist],
		}

	var play: Dictionary = _find_fielder(fielders, points, times, air_end_time)
	if ground_rule >= 0.0 and float(play["time"]) >= ground_rule:
		return {
			"result_code": "DOUBLE",
			"result_label": "GROUND RULE DOUBLE",
			"ground_rule": true,
			"bases_gained": 2,
			"is_out": false,
			"is_error": false,
			"distance_m": final_dist_m,
			"hang_time_sec": first_landing_time,
			"fielder_pos": "LF" if pos.x < -15.0 else ("RF" if pos.x > 15.0 else "CF"),
			"fielder_name": "외야수",
			"fielder_target": Vector3(pos.x, 0.0, pos.z).limit_length(fence_dist - 1.5),
			"trajectory_points": points,
			"trajectory_times": times,
			"play_by_play": "원바운드로 담장을 넘어갑니다! 인정 2루타. (타구속도 %.1f km/h, 비거리 %.1f m)" % [ev_kmh, final_dist_m],
		}

	# 멀리 몸을 날린 다이빙은 수비 스탯에 따라 놓친다. 놓치면 공은 계속 가고 다음 야수가 처리한다
	var missed_dive: Dictionary = {}
	if bool(play.get("long_dive", false)) and not bool(play["is_air"]):
		var diver: Dictionary = play["fielder"] as Dictionary
		if rng.randf() < dive_miss_chance(float(diver.get("catching", diver.get("fielding", 70))), float(play["dive_edge"])):
			missed_dive = {"pos": String(diver["pos"]), "name": String(diver["name"]), "time": float(play["time"]), "point": play["point"]}
			var others: Array[Dictionary] = []
			for f: Dictionary in fielders:
				if f != diver:
					others.append(f)
			var next: Dictionary = _find_fielder(others, points, times, air_end_time)
			if not next.is_empty() and float(next["time"]) > float(play["time"]):
				play = next
			else:
				missed_dive = {}

	var fielder: Dictionary = play["fielder"] as Dictionary
	var catch_time: float = float(play["time"])
	var catch_point: Vector3 = play["point"] as Vector3
	var caught_fly: bool = bool(play["is_air"])
	var f_rating: float = clampf(float(fielder.get("catching", fielder.get("fielding", 70))), 1.0, 100.0)
	var fielder_pos_code: String = String(fielder["pos"])
	var fielder_name: String = String(fielder["name"])

	# 야수가 공을 잡은 순간까지만 궤적을 남긴다
	while times.size() > 2 and times[times.size() - 1] > catch_time + 0.001:
		points.pop_back()
		times.pop_back()
	if catch_time > times[times.size() - 1]: # 멈춘 공을 야수가 뛰어가서 줍는다
		points.append(catch_point)
		times.append(catch_time)

	var runner_first_sec: float = running_time(batter.speed)
	var is_infielder: bool = not ["LF", "CF", "RF"].has(fielder_pos_code)
	var arm: float = float(fielder.get("arm", 60))
	var fielding: float = float(fielder.get("fielding", 60))
	var get_up: float = DIVE_GET_UP_SEC if bool(play.get("long_dive", false)) else 0.0 # 몸을 날렸으면 일어나서 던진다
	var thrown_out: bool = not caught_fly and is_infielder and catch_time + get_up + _throw_sec(catch_point, 1, fielder_pos_code, arm, fielding) < runner_first_sec
	var result: Dictionary = {
		"missed_dive": missed_dive,
		"long_dive": bool(play.get("long_dive", false)),
		"arm": arm,
		"fielding": fielding,
		"field_action": play.action,
		"fence_time": fence_time if fence_time <= catch_time else -1.0,
		"result_code": "SINGLE",
		"result_label": "SINGLE",
		"bases_gained": 1,
		"is_out": false,
		"is_error": false,
		"distance_m": final_dist_m,
		"hang_time_sec": first_landing_time,
		"fielder_pos": fielder_pos_code,
		"fielder_name": fielder_name,
		"fielder_target": Vector3(catch_point.x, 0.0, catch_point.z),
		"trajectory_points": points,
		"trajectory_times": times,
		"play_by_play": "%s 쪽을 꿰뚫는 깔끔한 안타! (타구속도 %.1f km/h)" % [fielder_name, ev_kmh],
	}

	if caught_fly or thrown_out:
		# 수비력이 낮을수록 강한 타구와 끝까지 뛰어가 겨우 닿은 타구를 놓친다
		var stretch: float = pow(float(play["stretch"]), 4.0) if caught_fly else 0.0
		var hard_hit: float = clampf((ev_kmh - 125.0) / 50.0, 0.0, 1.0)
		if caught_fly and stretch > 0.4 and rng.randf() < stretch * lerpf(0.75, 0.10, f_rating / 100.0):
			result["play_by_play"] = "%s, 몸을 날렸지만 글러브 끝에 닿지 않습니다! 안타!" % fielder_name
			return result
		if rng.randf() < lerpf(0.08, 0.004, f_rating / 100.0) * (1.0 + hard_hit * 1.5):
			result["result_code"] = "ERROR"
			result["result_label"] = "ERROR"
			result["is_error"] = true
			# 글러브에 맞고 튀거나(놓침) 다리 사이로 빠진다(못 잡음). 야수가 굴러간 공을 다시 주워 던진다.
			var through: bool = not caught_fly and rng.randf() < 0.5
			var flat := Vector3(catch_point.x, 0.0, catch_point.z)
			var away: Vector3 = flat.normalized() if flat.length() > 0.1 else Vector3.FORWARD
			away = away.rotated(Vector3.UP, rng.randf_range(-0.9, 0.9))
			var loose: Vector3 = flat + away * (rng.randf_range(4.0, 7.0) if through else rng.randf_range(1.5, 3.0))
			var hop: Vector3 = flat.lerp(loose, 0.5) + Vector3.UP * (0.2 if through else 1.1)
			var hop_sec: float = 0.35 if through else 0.45
			result["drop_time"] = catch_time
			points.append(hop)
			times.append(catch_time + hop_sec)
			points.append(loose)
			times.append(catch_time + hop_sec * 2.0)
			# 놓친 공을 주우러 가는 시간: 첫발 + 남은 거리
			var pick: float = catch_time + 0.35 + _ground_dist(flat, loose) / 5.5
			if pick > times.back():
				points.append(loose)
				times.append(pick)
			result["fielder_target"] = loose
			result["trajectory_points"] = points
			result["trajectory_times"] = times
			result["play_by_play"] = ("%s(%s) 공이 다리 사이로 빠집니다! 실책!" if through else "%s(%s) 글러브에 맞고 공을 놓칩니다! 실책!") % [fielder_name, fielder_pos_code]
			return result
		result["bases_gained"] = 0
		result["is_out"] = true
		if thrown_out:
			result["result_code"] = "GROUND_OUT"
			result["result_label"] = "OUT"
			result["play_by_play"] = "%s 땅볼 타구, 침착하게 1루로 송구하여 아웃 처리합니다." % fielder_name
		elif float(batted["launch_angle_deg"]) < 18.0:
			result["result_code"] = "LINE_OUT"
			result["result_label"] = "OUT"
			result["play_by_play"] = "강하게 맞은 타구가 %s의 글러브로 빨려 들어갑니다! 직선타 아웃!" % fielder_name
		else:
			result["result_code"] = "FLY_OUT"
			result["result_label"] = "OUT"
			result["play_by_play"] = "%s, 뜬공을 따라가 잡아냅니다. (비거리 %.1f m)" % [fielder_name, final_dist_m]
		return result

	# 안타: 공을 주워 던지는 동안 타자가 어디까지 가는지로 정한다
	if not missed_dive.is_empty():
		result["play_by_play"] = "%s, 몸을 날렸지만 공이 글러브를 스치고 빠져나갑니다! 안타!" % String(missed_dive["name"])
	var reach_dist: float = Vector2(catch_point.x, catch_point.z).length()
	result["distance_m"] = maxf(final_dist_m, reach_dist)
	if is_infielder:
		result["result_label"] = "SINGLE"
		result["play_by_play"] = "%s가 공을 잡았지만 타자의 발이 먼저 1루를 밟습니다! 내야 안타!" % fielder_name
	elif catch_time + _throw_sec(catch_point, 3, fielder_pos_code, arm, fielding) > runner_first_sec * 2.95:
		result["result_code"] = "TRIPLE"
		result["result_label"] = "TRIPLE"
		result["bases_gained"] = 3
		result["play_by_play"] = "외야 깊숙한 곳을 가르는 장타! 타자가 3루까지 질주합니다! (비거리 %.1f m)" % reach_dist
	elif catch_time + _throw_sec(catch_point, 2, fielder_pos_code, arm, fielding) > runner_first_sec * 1.85:
		result["result_code"] = "DOUBLE"
		result["result_label"] = "DOUBLE"
		result["bases_gained"] = 2
		result["play_by_play"] = "외야 갭을 가르는 큼지막한 2루타! (타구속도 %.1f km/h, 비거리 %.1f m)" % [ev_kmh, reach_dist]
	return result


## 표시 원과 실제 포구 판정이 같은 반응 시간, 달리기 속도, 글러브 도달 거리를 쓴다.
static func field_range(f: Dictionary, high_fly: bool = false) -> Dictionary:
	var battery: bool = f.pos in ["P", "C"]
	var outfield: bool = f.pos in ["LF", "CF", "RF"]
	var rating := clampf(float(f.get("fielding", 70)) / 100.0, 0.0, 1.0)
	var speed := lerpf(4.6, 8.2, clampf(float(f.get("speed", 65)) / 100.0, 0.0, 1.0))
	speed *= 0.65 if battery else (1.0 if outfield or high_fly else 0.72)
	var react := lerpf(0.75, 0.42, float(f.get("reaction", rating * 100.0)) / 100.0) + (0.15 if battery else 0.0)
	var reach := lerpf(0.6, 1.4, rating) * (0.75 if battery else 1.0)
	var extra := lerpf(0.08, 0.72, rating) if not battery else 0.0
	var radius: float = reach + extra + speed * maxf(0.0, 1.5 - react)
	# 다이빙 캐치 범위: 화면의 원. 굴러가는 공이 이 안을 지나면 몸을 날린다
	return {"speed": speed, "react": react, "reach": reach, "extra": extra, "height": 2.4 + extra,
		"radius": radius, "dive": 0.0 if battery else radius * DIVE_RANGE_SCALE}


const DIVE_RANGE_SCALE: float = 0.65 # 예전 수비 범위(1.5초에 닿는 거리)의 0.65배
const DIVE_GET_UP_SEC: float = 0.4


## 다이빙 캐치 실패 확률. 수비가 낮을수록, 원 가장자리일수록 자주 놓친다.
static func dive_miss_chance(fielding: float, edge: float) -> float:
	return lerpf(0.55, 0.12, clampf(fielding / 100.0, 0.0, 1.0)) * lerpf(0.6, 1.3, clampf(edge, 0.0, 1.0))


## 공이 지나가는 길목에 가장 먼저 닿는 야수를 찾는다. 실제로 뛰어갈 수 있는 거리만 인정한다.
static func _find_fielder(fielders: Array[Dictionary], points: Array[Vector3], times: Array[float], air_end_time: float) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = INF
	var high_fly: bool = air_end_time > 2.5
	for f: Dictionary in fielders:
		var pos_code: String = String(f["pos"])
		var home: Vector3 = f["world"] as Vector3
		var battery: bool = pos_code == "P" or pos_code == "C"
		var zone := field_range(f, high_fly)
		var speed: float = zone.speed
		var react: float = zone.react
		var reach: float = zone.reach
		var action := "scoop"
		var long_dive := false
		var last: Vector3 = points[points.size() - 1]
		var found_time: float = maxf(times[times.size() - 1], react + maxf(0.0, _ground_dist(home, last) - reach) / speed)
		var found_point: Vector3 = last
		for i: int in range(1, points.size()):
			if points[i].y > zone.height:
				continue
			var gap := _ground_dist(home, points[i]) - reach - speed * maxf(0.0, times[i] - react)
			var lift := maxf(0.0, points[i].y - 2.4)
			var lunge: bool = times[i] >= react and Vector2(maxf(gap, 0.0), lift).length() <= zone.extra
			# 낮게 굴러가거나 깔린 공이 다이빙 캐치 범위(화면의 원)를 지나면 몸을 날린다
			# 빠른 공은 점과 점 사이가 몇 m씩 벌어지므로, 그 사이에서 야수와 가장 가까운 곳을 본다
			var far_dive: bool = false
			var hit_p: Vector3 = points[i]
			var hit_t: float = times[i]
			if not lunge and zone.dive > 0.0 and points[i].y <= 1.2 and points[i - 1].y <= 1.2:
				var near: float = _closest_on_segment(home, points[i - 1], points[i])
				var near_t: float = lerpf(times[i - 1], times[i], near)
				var near_p: Vector3 = points[i - 1].lerp(points[i], near)
				if near_t >= react and _ground_dist(home, near_p) <= zone.dive:
					far_dive = true
					hit_p = near_p # 그 자리에서 잡는다 (궤적은 밖에서 이 시각까지 자른다)
					hit_t = near_t
			if gap <= 0.0 and lift <= 0.0:
				action = "catch" if points[i].y > 1.2 else "scoop"
			elif lunge or far_dive:
				# 다가오거나 내려오는 타구는 잠깐 기다려 보통 자세로 받는다.
				var can_wait := false
				for j in range(i + 1, points.size()):
					if times[j] - times[i] > 0.40 or (times[i] < air_end_time and times[j] >= air_end_time):
						break
					if points[j].y <= 2.4 and _ground_dist(home, points[j]) <= reach + speed * (times[j] - react):
						can_wait = true
						break
				if can_wait:
					continue
				action = "jump" if points[i].y > 1.2 else "dive"
				long_dive = far_dive
			else:
				continue
			found_time = hit_t if long_dive else times[i]
			found_point = hit_p if long_dive else points[i]
			break
		# 같은 때 닿으면 가까운 야수가 잡고, 높이 뜬 공은 투수·포수가 양보한다
		var score: float = found_time + _ground_dist(home, found_point) * 0.004 + (0.4 if battery and high_fly else 0.0)
		if score < best_score:
			best_score = score
			best = {"fielder": f, "time": found_time, "point": found_point, "is_air": found_time < air_end_time, "action": action,
				"long_dive": long_dive, "dive_edge": _ground_dist(home, found_point) / maxf(zone.dive, 0.1),
				"stretch": clampf(_ground_dist(home, found_point) / (reach + speed * maxf(0.0, found_time - react)), 0.0, 1.0)}
	return best


## 선분 a→b 위에서 p와 땅 위 거리가 가장 가까운 곳 (0~1)
static func _closest_on_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var len2: float = ab.length_squared()
	if len2 < 0.0001:
		return 1.0
	return clampf(Vector2(p.x - a.x, p.z - a.z).dot(ab) / len2, 0.0, 1.0)


static func _ground_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## 공을 잡아 해당 루까지 보내는 데 걸리는 시간 (1루수는 직접 밟을 수도 있다)
static func _wall_contact(pos: Vector3, distance: float) -> Vector3:
	var edge := Vector2(pos.x, pos.z).normalized() * (distance - 0.55)
	return Vector3(edge.x, pos.y, edge.y)


const BASE_BAG_M := 1.3 # 루 베이스 한 변. 주자는 베이스 가장자리에 닿을 때 판정한다


static func running_time(speed: int) -> float:
	return lerpf(4.8, 3.9, clampf(float(speed) / 100.0, 0.0, 1.0))


## 공을 잡아 손에서 놓기까지 걸리는 시간의 배율. 수비가 높을수록 빨리 빼서 던진다.
static func transfer_scale(fielding: float) -> float:
	return lerpf(1.6, 0.8, clampf(fielding / 100.0, 0.0, 1.0))


static func _throw_sec(from: Vector3, base: int, pos_code: String, arm: float = 60.0, fielding: float = 60.0) -> float:
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	var target: Vector3 = [Vector3(diag, 0.0, -diag), Vector3(0.0, 0.0, -diag * 2.0), Vector3(-diag, 0.0, -diag), Vector3.ZERO][base - 1]
	var dist: float = _ground_dist(from, target)
	var sec: float = 0.8 * transfer_scale(fielding) + dist / (23.0 + arm * 0.15) + (0.6 if dist > 60.0 else 0.0)
	return minf(sec, dist / 6.5) if base == 1 and pos_code == "1B" else sec
