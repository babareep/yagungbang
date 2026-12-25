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
	if pitcher.match_style == "컨트롤 아티스트":
		radius *= 0.92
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


## 같은 거리를 구속에 정비례해 이동한다. 기존 145 km/h의 0.42초를 기준으로 한다.
static func screen_flight_sec(speed_kmh: float) -> float:
	return 145.0 * 0.42 / maxf(speed_kmh, 0.01)


static func compute_pitch_trajectory(
	pitcher: PlayerData,
	pitch: PitchTypeData,
	target_zone_norm: Vector2,
	release_accuracy: float,
	release_world: Vector3,
	rng: RandomNumberGenerator,
	power: float = -1.0, # 직접 던질 때 게이지를 멈춘 자리(0~1). 음수면 정확도로 구속을 정한다(AI)
	energy: float = 1.0,
	specialty: String = "",
	practice_speed: int = 0, lock_zone: bool = false
) -> Dictionary:
	var acc: float = clampf(release_accuracy, 0.0, 1.0)
	if specialty == "sharp":
		acc *= 0.92
	var actual_zone_norm: Vector2 = target_zone_norm + roll_command_error(pitcher, acc, rng, energy, pitch)

	# 구속 계산 (퍼펙트 릴리즈 + 투구폼 보정)
	var form_vel_bonus: float = form_velocity_bonus(pitcher.pitching_form)
	var max_vel_kmh: float = pitcher.get_max_velocity_kmh()
	if specialty == "fast":
		max_vel_kmh += 4.0 / pitch.velocity_ratio
	elif specialty == "break":
		max_vel_kmh -= 3.0 / pitch.velocity_ratio
	var acc_vel_bonus: float = lerpf(-3.5, 2.5, acc)
	var speed_kmh: float = clampf(max_vel_kmh * pitch.velocity_ratio + acc_vel_bonus + form_vel_bonus + rng.randf_range(-1.0, 1.0), 60.0, 163.0)
	if power >= 0.0:
		speed_kmh = clampf(max_vel_kmh * pitch.velocity_ratio + form_vel_bonus + power_velocity_offset(power), 60.0, 168.0)
	speed_kmh = maxf(speed_kmh * fatigue_velocity_factor(energy), 60.0)
	if practice_speed > 0:
		speed_kmh = clampf(practice_speed,90,170)
	if lock_zone:
		actual_zone_norm = target_zone_norm
	var speed_mps: float = speed_kmh / 3.6
	var dist_m: float = absf(release_world.z)
	var flight_time_sec: float = screen_flight_sec(speed_kmh)

	var plate_world: Vector3 = zone_norm_to_world(actual_zone_norm, 0.0)
	var hand_sign: float = -1.0 if pitcher.throws == PlayerData.Handedness.LEFT else 1.0
	var movement_ratio: float = clampf(float(pitcher.movement) / 100.0, 0.0, 1.0)
	var moved: Vector2 = get_movement_m(pitcher, pitch)
	var wear := 1.0 - smoothstep(0.0, 0.50, energy)
	var typical: Vector2 = get_movement_m(pitcher, PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, FASTBALL_BASE_GRADE))
	if specialty == "fast":
		moved = typical.lerp(moved, 0.85)
	elif specialty == "break":
		moved = typical.lerp(moved, 1.15)
	if pitch.category == PitchTypeData.PitchCategory.FOUR_SEAM:
		moved *= 1.0 - 0.08 * wear
	else:
		moved = moved.lerp(typical, 0.14 * wear)
	moved.x *= hand_sign
	typical.x *= hand_sign
	# 같은 구종도 매번 조금씩 다르게 움직인다
	var break_m: Vector2 = moved + Vector2(rng.randfn(0.0, 0.04), rng.randfn(0.0, 0.04))
	# 실제 비행시간 동안의 중력. 화면에서는 공이 느리게 오지만 휘는 모양은 실제와 같게 그린다
	var real_sec: float = dist_m / (speed_mps * 0.955)
	var bow_m: Vector2 = break_m + Vector2(0.0, -0.5 * GRAVITY_MPS2 * real_sec * real_sec)
	var late_break: float = pitch.late_break + (0.45 if specialty == "sharp" else 0.0)
	if pitch.category != PitchTypeData.PitchCategory.FOUR_SEAM:
		late_break *= lerpf(0.95, 1.35, movement_ratio) # 변화 능력치가 높을수록 더 늦게 확 꺾인다

	# 너클볼: 투수도 모르는 흔들림. 변화 능력치가 높을수록 크게 흔들린다
	var flutter: Array[Vector3] = []
	if pitch.category == PitchTypeData.PitchCategory.KNUCKLEBALL:
		for _axis: int in range(2):
			flutter.append(Vector3(rng.randf_range(1.5, 4.0) * lerpf(0.7, 1.4, movement_ratio), TAU * rng.randf_range(2.0, 5.0), rng.randf_range(0.0, TAU)))
		var drift: Vector2 = _flutter_at(flutter, real_sec)
		if not lock_zone: actual_zone_norm += Vector2(drift.x / GameConfig.STRIKE_ZONE_HALF_WIDTH_M, drift.y / zone_half_h).limit_length(KNUCKLE_WOBBLE)
		# 흔들려도 화면의 제구 범위 밖으로는 나가지 않는다
		actual_zone_norm = target_zone_norm + (actual_zone_norm - target_zone_norm).limit_length(get_command_radius_norm(pitcher, energy, pitch))
		plate_world = zone_norm_to_world(actual_zone_norm, 0.0)

	var info: Dictionary = {
		"pitch_name": pitch.display_name,
		"pitch_id": pitch.pitch_id,
		"vertical_break_m": pitch.vertical_break_m,
		"horizontal_break_m": pitch.horizontal_break_m,
		"pitch_grade": pitch.grade,
		"wear": wear,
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
static func tunnel_score(first: Dictionary, second: Dictionary) -> float:
	if not first.has("bow_m") or not second.has("bow_m") or first.pitch_id == second.pitch_id:
		return 0.0
	var early := sample_pitch_position(first, 0.30).distance_to(sample_pitch_position(second, 0.30))
	var decision := sample_pitch_position(first, 0.58).distance_to(sample_pitch_position(second, 0.58))
	var gap := sample_pitch_position(first, 1.0).distance_to(sample_pitch_position(second, 1.0))
	var speed := absf(float(first.speed_kmh) - float(second.speed_kmh))
	var split := maxf(smoothstep(0.06, 0.36, gap), smoothstep(4.0, 19.0, speed))
	return split * (0.35 * (1.0 - smoothstep(0.03, 0.19, early)) + 0.25 * (1.0 - smoothstep(0.05, 0.30, decision)) + 0.2 * smoothstep(0.0, 0.38, gap) + 0.2 * smoothstep(0.0, 18.0, speed))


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


## 구종 가치가 휘는 폭에 곱하는 배율 (0이면 0.75배, 100이면 1.8배)
static func grade_break_mult(grade: int) -> float:
	return lerpf(0.75, 1.8, clampf(float(grade) / 100.0, 0.0, 1.0))


const FASTBALL_BASE_GRADE: int = 60 # 이 가치의 직구가 표의 무브먼트대로 움직인다. 타자가 예상하는 보통 직구


## 구종의 좌우·상하 무브먼트(m, 우투 기준). 직구와의 차이를 변화 능력치와 구종 가치만큼 키운다.
## 직구(포심)는 가치에 따라 자기 무브먼트(떠오름·역회전 쪽 휨)가 커진다: 60이 보통, 100이면 1.3배, 0이면 0.54배.
static func get_movement_m(pitcher: PlayerData, pitch: PitchTypeData) -> Vector2:
	var fastball := Vector2(-PitchTypeData.FASTBALL_HB_CM, PitchTypeData.FASTBALL_IVB_CM) / 100.0
	var own := Vector2(pitch.horizontal_break_m, pitch.vertical_break_m)
	if pitch.category == PitchTypeData.PitchCategory.FOUR_SEAM:
		own = fastball * grade_break_mult(pitch.grade) / grade_break_mult(FASTBALL_BASE_GRADE)
	elif pitch.category not in [PitchTypeData.PitchCategory.KNUCKLEBALL, PitchTypeData.PitchCategory.EEPHUS]:
		var life: float = lerpf(0.7, 2.6, clampf(float(pitcher.movement) / 100.0, 0.0, 1.0)) * grade_break_mult(pitch.grade)
		own = fastball + (own - fastball) * life * (1.05 if pitcher.match_style == "마술사" else 1.0)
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
const VERTICAL_SPEED_ERR: float = 0.85 # 타구속도 계산에서 수직 오차를 반영하는 비율


## 접촉점(v: 음수면 배트가 공 위)에 따른 기본 발사각. 기준점 사이를 보간해 경계에서 갑자기 바뀌지 않는다.
const LAUNCH_V: Array[float] = [-1.2, -1.0, -0.45, 0.0, 0.25, 0.52, 1.0, 1.2]
const LAUNCH_DEG: Array[float] = [-45.0, -37.0, -8.0, 7.0, 15.0, 27.0, 62.0, 70.0]


## 구종의 구질이 맞는 자리를 얼마나 어긋나게 하는지 (타격 원 반지름 단위). 위가 +
## 가라앉음 = 위아래 무브먼트 - 팔 쪽 휨의 절반 (cm). 평균(PITCH_SINK_REF_CM)보다 낮으면 공 위를 맞는다. 변화 스탯이 클수록 세다
static func pitch_contact_shift(pitch_info: Dictionary, pitcher: PlayerData, side: float) -> Vector2:
	if not pitch_info.has("vertical_break_m"):
		return Vector2.ZERO
	var move: float = lerpf(0.6, 1.4, clampf(float(pitcher.movement) / 100.0, 0.0, 1.0))
	var ivb_cm: float = float(pitch_info["vertical_break_m"]) * 100.0
	var arm_cm: float = -float(pitch_info.get("horizontal_break_m", 0.0)) * 100.0
	var dv: float = clampf((ivb_cm - arm_cm * 0.5 - PITCH_SINK_REF_CM) / PITCH_SINK_SPAN_CM, -1.0, 1.0) * PITCH_V_SHIFT * move
	var dx: float = (signf(side) if side != 0.0 else 1.0) * PITCH_LATE_X * move if float(pitch_info.get("late_break", 2.0)) > 2.0 else 0.0
	return Vector2(dx, dv)


static func contact_launch_deg(v: float) -> float:
	var x: float = clampf(v, LAUNCH_V[0], LAUNCH_V[LAUNCH_V.size() - 1])
	for k: int in range(1, LAUNCH_V.size()):
		if x <= LAUNCH_V[k]:
			return lerpf(LAUNCH_DEG[k - 1], LAUNCH_DEG[k], inverse_lerp(LAUNCH_V[k - 1], LAUNCH_V[k], x))
	return LAUNCH_DEG[LAUNCH_DEG.size() - 1]


## 접촉 직후 화면에 쓰는 타구 유형 (실제 궤적이 확인돼야 하는 "높은 바운드"는 여기서 말하지 않는다)
static func batted_type_label(launch_deg: float, ev_kmh: float, pressure: float = 0.0) -> String:
	if pressure >= 0.35 and ev_kmh < 130.0:
		if launch_deg < 5.0:
			return "먹힌 땅볼"
		if launch_deg >= 25.0:
			return "먹힌 뜬공"
	if launch_deg < -15.0:
		return "찍어 친 땅볼"
	if launch_deg < 5.0:
		return "강한 땅볼"
	if launch_deg < 12.0:
		return "직선타"
	if launch_deg < 22.0:
		return "라인드라이브"
	if launch_deg < 40.0:
		return "백스핀 장타성 타구" if ev_kmh >= 140.0 else "백스핀 뜬공"
	return "먹힌 뜬공"


static func direction_label(batter: PlayerData, direction: Vector2) -> String:
	if direction.x != 0 and direction.y != 0:
		var side := "당겨" if (direction.x > 0) == (batter.bats == PlayerData.Handedness.LEFT) else "밀어"
		return side + (" 올리기" if direction.y > 0 else " 찍기")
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
	direction = Vector2.ZERO if swing_mode == "BUNT" else direction.limit_length()
	var hand := -1.0 if batter.bats == PlayerData.Handedness.LEFT else 1.0
	var outside := clampf(ball_zone.x * hand, -1.0, 1.0)
	var push := maxf(0.0, direction.x * hand)
	var pull := maxf(0.0, -direction.x * hand)
	var fit := push * outside + direction.y * clampf(-ball_zone.y, -1.0, 1.0) * 0.5
	pci_radius *= 1.0 + clampf(fit * 0.08 - pull * maxf(outside, 0.0) * 0.07, -0.07, 0.08)
	if swing_mode != "BUNT":
		pci_radius *= 1.0 + 0.045 * batter.matchup_edge(pitcher) + 0.05 * float(pitch_info.get("wear", 0.0))
	var plan: String = pitch_info.get("approach","")
	if plan=="CUT": pci_radius *= 1.12
	elif plan=="READ": pci_radius *= 1.07
	elif plan=="FOOLED": pci_radius *= 0.88
	var pci_diff: Vector2 = ball_zone - pci_norm
	var pci_dist: float = pci_diff.length()
	var pci_err_ratio: float = pci_dist / maxf(pci_radius, 0.1)

	var abs_timing: float = absf(timing_error_sec)
	var max_timing_window: float = 0.22 if swing_mode != "POWER" else 0.18
	if batter.batting_form == PlayerData.BattingForm.HIGH_LEG_KICK:
		max_timing_window *= 0.95
	if plan=="CUT": max_timing_window *= 1.09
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
	if (plan=="CUT" and maxf(pci_err_ratio,timing_err_ratio)>0.7 and rng.randf()<0.45) or absf(spray_deg) > 45.0 or (pci_err_ratio > 1.08 and rng.randf() < 0.72):
		if absf(spray_deg) <= 45.0:
			# 배트 끝에 스친 파울: 화면에서도 파울 지역으로 간다. 절반은 뒤쪽 그물로, 절반은 파울 라인 밖 옆으로
			var side: float = signf(spray_deg) if spray_deg != 0.0 else 1.0
			spray_deg = side * (rng.randf_range(115.0, 170.0) if rng.randf() < 0.5 else rng.randf_range(50.0, 95.0))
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
	# 타구속도에서는 수직 오차를 덜 깎는다 (살짝 아래를 친 타구가 너무 느려지지 않게). 중앙이 가장 빠르고 외곽은 여전히 크게 깎인다
	var speed_err: float = Vector2(pci_diff.x, pci_diff.y * VERTICAL_SPEED_ERR).length() / maxf(pci_radius, 0.1)
	var speed_score: float = clampf(clampf(1.0 - speed_err * 0.82, 0.0, 1.0) * 0.62 + timing_score * 0.38, 0.05, 1.0)
	var zone_mult: float = 1.0 + HotColdZones.EFFECT * HotColdZones.value_at(batter, ball_zone) # 타자의 핫·콜드 존
	contact_score = clampf(contact_score * zone_mult, 0.05, 1.0)
	speed_score = clampf(speed_score * zone_mult, 0.05, 1.0)
	# 구질: 가라앉는 공은 배트가 공 위를, 떠오르는 공은 아래를 맞기 쉽고, 늦게 꺾이는 공은 중심을 비켜 맞는다
	pci_diff += pitch_contact_shift(pitch_info, pitcher, pci_diff.x) * maxf(pci_radius, 0.15)
	speed_err = Vector2(pci_diff.x, pci_diff.y * VERTICAL_SPEED_ERR).length() / maxf(pci_radius, 0.1)
	speed_score = clampf(clampf(1.0 - speed_err * 0.82, 0.0, 1.0) * 0.62 + timing_score * 0.38, 0.05, 1.0)
	speed_score = clampf(speed_score * zone_mult, 0.05, 1.0)
	# 접촉점: v가 음수면 배트가 공 위(톱스핀·땅볼), 양수면 아래(백스핀·뜬공). 좌우 오차는 사이드스핀이 된다
	var contact_v: float = clampf(pci_diff.y / maxf(pci_radius, 0.15), -1.2, 1.2)
	# 배트 길이 방향 오차. 좌타자는 손잡이와 끝 방향을 반전한다.
	var along := pci_diff.x*hand/maxf(pci_radius,0.15)+timing_normalized*0.16
	var barrel := "중심" if absf(along)<0.24 else ("배트 끝" if along>0 else "손잡이")
	var spin_y: float = clampf(contact_v, -1.0, 1.0)
	var spin_side: float = clampf(pci_diff.x / maxf(pci_radius, 0.15), -1.0, 1.0) * 0.6

	var power_ratio: float = clampf(float(batter.power) / 100.0, 0.0, 1.0)
	var contact_ratio: float = clampf(float(batter.contact) / 100.0, 0.0, 1.0)
	var stuff_ratio: float = clampf(float(pitcher.stuff) / 100.0, 0.0, 1.0)
	var pitch_grade_ratio: float = clampf(float(pitch_info.get("pitch_grade", 70)) / 100.0, 0.0, 1.0)
	var pitch_speed_kmh: float = float(pitch_info.get("speed_kmh", 145.0))

	var exit_vel_kmh: float = 0.0
	var launch_deg: float = 0.0
	var quality_label: String = "SOLID"
	var pressure := 0.0

	if swing_mode == "BUNT":
		exit_vel_kmh = clampf(lerpf(36.0, 62.0, contact_score) + rng.randf_range(-5.0, 5.0), 28.0, 68.0)
		launch_deg = rng.randf_range(-18.0, -4.0)
		spin_y = -0.3
		spin_side = 0.0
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
		var pitcher_suppress: float = (stuff_ratio * 0.6 + pitch_grade_ratio * 0.4) * 14.0 - 2.5 * float(pitch_info.get("wear", 0.0))
		var rebound := (pitch_speed_kmh - 140.0) * 0.35
		if pitch_info.get("pitch_id", "") in ["four_seam", "two_seam"] and pitch_speed_kmh > 140.0:
			# 150km/h는 파워 70, 160km/h는 90 부근이 기준. 정확히 맞춘 공은 반발을 살린다.
			var gap := 50.0 + (pitch_speed_kmh - 140.0) * 2.0 - batter.power
			var mismatch := smoothstep(-10.0, 38.0, gap) * smoothstep(140.0, 155.0, pitch_speed_kmh)
			var miss := smoothstep(0.10, 0.74, pci_err_ratio * 0.72 + timing_err_ratio * 0.60)
			pressure = mismatch * miss
			rebound *= 1.0 - miss
			# 접촉 방향을 유지하며 위를 찍으면 더 낮게, 아래를 치면 더 높게 뜬다.
			contact_v = clampf(contact_v + pressure * 0.22 * clampf(contact_v / 0.22, -1.0, 1.0), -1.2, 1.2)
			spin_y = clampf(contact_v, -1.0, 1.0)
		var base_ev: float = 129.0 + power_ratio * 17.0 + contact_ratio * 8.0 + rebound + mode_power_bonus - pitcher_suppress - 15.0 * pressure
		exit_vel_kmh = clampf(base_ev * lerpf(0.62, 1.18, speed_score) + rng.randf_range(-4.0, 4.5), 72.0, 184.0)

		# 접촉점(contact_v)으로 발사각 결정: 공 위를 찍으면(음수) 땅볼, 아래를 깎으면(양수) 뜬공. 기준표 사이를 보간한다
		exit_vel_kmh *= 1.0 + pull * maxf(-outside, 0.0) * 0.04
		spin_y = clampf(spin_y + direction.y * 0.15, -1.15, 1.15)
		var mode_lift: float = (8.0 if swing_mode == "POWER" else 4.0) + direction.y * 16.0
		launch_deg = clampf(contact_launch_deg(contact_v) + mode_lift + rng.randf_range(-3.0, 3.0), -45.0, 70.0)
		# 낮게 뻗는 타구에 속도를 더하고, 뜬공과 번트의 비거리는 유지한다.
		exit_vel_kmh = minf(184.0, exit_vel_kmh * (1.0 + 0.08 * (1.0 - smoothstep(5.0, 18.0, launch_deg))))

		# 이미 반영한 좌우 오차는 유지하고 손잡이 쪽 진동 손실만 보정한다.
		exit_vel_kmh *= 1.0+0.012*(1.0-smoothstep(0.0,0.24,absf(along)))-0.052*smoothstep(0.24,0.86,-along)
		exit_vel_kmh = minf(184,exit_vel_kmh)
		if plan=="CUT": exit_vel_kmh *= 0.83
		elif plan=="READ": exit_vel_kmh = minf(184.0,exit_vel_kmh*1.045)
		elif plan=="FOOLED": exit_vel_kmh *= 0.93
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
		"contact_v": contact_v,
		"spin_y": spin_y,
		"spin_side": spin_side,
		"bat_point":Vector2(along,contact_v), "barrel":barrel if swing_mode!="BUNT" else "",
		"fastball_pressure": pressure,
		"batted_type": batted_type_label(launch_deg, exit_vel_kmh, pressure),
	}


## 기본 9인 야수 수비 시프트 포지션(월드 좌표 m) 및 기본 수비력 반환.
static func get_default_fielders(defense_rating_base: int = 72) -> Array[Dictionary]:
	var spots: Array[Dictionary] = [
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
	if not Ballparks.current.is_empty(): # 외야수는 담장이 깊은 만큼 물러서고 얕은 만큼 당겨 선다
		for spot: Dictionary in spots.slice(6):
			var w: Vector3 = spot["world"]
			var usual: float = 122.0 if w.x == 0.0 else 110.0
			spot["world"] = w * lerpf(1.0, GameConfig.get_fence_distance_m(rad_to_deg(atan2(w.x, -w.z))) / usual, 0.7)
	return spots


## 인플레이 타구의 3D 궤적(회전 비행 + 다중 바운드/굴림 + 펜스) 및 야수 수비력/실책 기반 최종 결과 산출.
static func simulate_batted_ball_and_defense(
	batted: Dictionary,
	batter: PlayerData,
	fielders: Array[Dictionary],
	rng: RandomNumberGenerator
) -> Dictionary:
	var ev_kmh: float = float(batted["exit_velocity_kmh"])
	var ev_mps: float = ev_kmh / 3.6
	var launch_deg: float = float(batted["launch_angle_deg"])
	var launch_rad: float = deg_to_rad(launch_deg)
	var spray_deg: float = float(batted["spray_angle_deg"])
	var spray_rad: float = deg_to_rad(spray_deg)

	var horiz_speed: float = ev_mps * cos(launch_rad)
	var vel: Vector3 = Vector3(
		sin(spray_rad) * horiz_speed,
		ev_mps * sin(launch_rad),
		-cos(spray_rad) * horiz_speed
	)
	# 회전 값이 없는 예전 입력은 16° 이상에서 고정 양력, 좌우 회전 0으로 계산한다
	var opts: Dictionary = {
		"carry":float(batted.get("carry",0)),
		"spin_y": float(batted.get("spin_y", 0.0)),
		"spin_side": float(batted.get("spin_side", 0.0)),
		"old_lift": 0.0 if batted.has("spin_y") else (BACKSPIN_LIFT_MPS2 if launch_deg >= 16.0 else 0.0),
		"irr_seed": hash([snappedf(ev_kmh, 0.01), snappedf(launch_deg, 0.01), snappedf(spray_deg, 0.01)]),
	}
	var tr: Dictionary = _trace_ball(Vector3(0.0, 0.92, 0.0), vel, 0.0, opts)
	var points: Array[Vector3] = tr["points"] as Array[Vector3]
	var times: Array[float] = tr["times"] as Array[float]
	var first_landing_pos: Vector3 = tr["first_pos"] as Vector3
	var first_landing_time: float = float(tr["first_time"])
	var is_home_run: bool = bool(tr["is_home_run"])
	var home_run_time: float = float(tr["hr_time"])
	var ground_rule: float = float(tr["ground_rule"])
	var air_end_time: float = float(tr["air_end"])
	var fence_time: float = float(tr["fence_time"])
	var end_pos: Vector3 = points[points.size() - 1]
	var fence_dist: float = GameConfig.get_fence_distance_m(rad_to_deg(atan2(end_pos.x, -end_pos.z)))
	var curve_m: float = _curve_m(points, times, air_end_time, spray_rad) if absf(float(opts["spin_side"])) > 0.0 else 0.0
	var play: Dictionary = {}
	var wall_attempt: Dictionary = {}
	var robbed_deflect: bool = false
	var work_fielders: Array[Dictionary] = fielders

	if is_home_run:
		# 담장에 닿기 전에 이미 닿는 야수가 있으면 그 포구가 먼저다 (낮게 뻗는 라인드라이브)
		var cut: Dictionary = _cut_trace(points, times, home_run_time)
		var pre: Dictionary = _find_fielder(fielders, cut["points"] as Array[Vector3], cut["times"] as Array[float], home_run_time, curve_m, true)
		if not pre.is_empty() and bool(pre["is_air"]):
			is_home_run = false
			play = pre
			points = cut["points"] as Array[Vector3]
			times = cut["times"] as Array[float]
			air_end_time = home_run_time
		else:
			var rob: Dictionary = _wall_robbery(fielders, tr, rng)
			wall_attempt = rob.get("attempt", {}) as Dictionary
			var kind: String = String(rob.get("kind", "NONE"))
			if kind == "SUCCESS":
				return _robbery_catch(rob, cut, ev_kmh, launch_deg)
			if kind == "DEFLECT":
				# 글러브에 맞고 구장 안으로 떨어진다. 시도한 야수는 착지하고 일어난 뒤에 움직인다
				var glove: Vector3 = wall_attempt["glove"] as Vector3
				var n_out: Vector3 = wall_attempt["normal"] as Vector3
				var v_in: Vector3 = tr["hr_vel"] as Vector3
				var out_v: Vector3 = Vector3(v_in.x, 0.0, v_in.z) * 0.18 - n_out * (2.2 + maxf(v_in.dot(n_out), 0.0) * 0.12)
				out_v.y = 1.4
				var t_c: float = float(wall_attempt["contact"])
				var tr2: Dictionary = _trace_ball(glove, out_v, t_c, {"allow_hr": false, "air_end": t_c, "irr_seed": int(opts["irr_seed"]) + 7})
				var cut2: Dictionary = _cut_trace(points, times, t_c)
				points = cut2["points"] as Array[Vector3]
				times = cut2["times"] as Array[float]
				var p2: Array[Vector3] = tr2["points"] as Array[Vector3]
				var t2: Array[float] = tr2["times"] as Array[float]
				for k: int in range(1, p2.size()):
					points.append(p2[k])
					times.append(t2[k])
				tr = tr2
				is_home_run = false
				robbed_deflect = true
				first_landing_pos = tr2["first_pos"] as Vector3
				first_landing_time = float(tr2["first_time"])
				ground_rule = -1.0
				air_end_time = t_c
				fence_time = float(tr2["fence_time"])
				work_fielders = []
				for f: Dictionary in fielders:
					if String(f["pos"]) == String(wall_attempt["pos"]):
						var c: Dictionary = f.duplicate()
						c["world"] = wall_attempt["foot"]
						c["start_at"] = t_c + WALL_LAND_SEC + 0.5
						work_fielders.append(c)
					else:
						work_fielders.append(f)
			else:
				var hr_dist: float = Vector2(end_pos.x, end_pos.z).length()
				var homer: Dictionary = {
					"result_code": "HOME_RUN",
					"home_run_time": home_run_time,
					"result_label": "HOME RUN",
					"bases_gained": 4,
					"is_out": false,
					"is_error": false,
					"distance_m": hr_dist,
					"hang_time_sec": first_landing_time if first_landing_time >= 0.0 else times[times.size() - 1],
					"fielder_pos": "CF",
					"fielder_name": "외야수",
					"fielder_target": Vector3(end_pos.x, 0.0, end_pos.z).limit_length(fence_dist - 1.5),
					"trajectory_points": points,
					"trajectory_times": times,
					"play_by_play": "담장을 훌쩍 넘어가는 초대형 홈런! (타구속도 %.1f km/h, 발사각 %.1f°, 비거리 %.1f m)" % [ev_kmh, launch_deg, hr_dist],
				}
				if not wall_attempt.is_empty(): # 시도한 야수가 펜스까지 달려가 뛰어오른다
					homer["wall_attempt"] = wall_attempt
					homer["fielder_pos"] = String(wall_attempt["pos"])
					homer["fielder_name"] = String(wall_attempt["name"])
					homer["fielder_target"] = wall_attempt["foot"]
				return homer

	var final_dist_m: float = Vector2(first_landing_pos.x, first_landing_pos.z).length()
	if play.is_empty():
		play = _find_fielder(work_fielders, points, times, air_end_time, curve_m)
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
			"fielder_pos": "LF" if end_pos.x < -15.0 else ("RF" if end_pos.x > 15.0 else "CF"),
			"fielder_name": "외야수",
			"fielder_target": Vector3(end_pos.x, 0.0, end_pos.z).limit_length(fence_dist - 1.5),
			"trajectory_points": points,
			"trajectory_times": times,
			"play_by_play": "원바운드로 담장을 넘어갑니다! 인정 2루타. (타구속도 %.1f km/h, 비거리 %.1f m)" % [ev_kmh, final_dist_m],
		}

	# 멀리 몸을 날린 다이빙, 바운드 뒤 높이 뛴 점프는 수비 스탯에 따라 놓친다. 놓치면 공은 계속 가고 다음 야수가 처리한다
	var missed_dive: Dictionary = {}
	var bounce_jump: bool = String(play["action"]) == "jump" and not bool(play["is_air"])
	if (bool(play.get("long_dive", false)) or bounce_jump) and not bool(play["is_air"]):
		var diver: Dictionary = play["fielder"] as Dictionary
		var edge: float = float(play["dive_edge"]) if bool(play.get("long_dive", false)) else float(play["stretch"])
		var miss_p: float = dive_miss_chance(float(diver.get("catching", diver.get("fielding", 70))), edge) * (1.0 if bool(play.get("long_dive", false)) else 0.8)
		if rng.randf() < miss_p:
			missed_dive = {"pos": String(diver["pos"]), "name": String(diver["name"]), "time": float(play["time"]), "point": play["point"], "action": String(play["action"])}
			var others: Array[Dictionary] = []
			for f: Dictionary in work_fielders:
				if f != diver:
					others.append(f)
			var next: Dictionary = _find_fielder(others, points, times, air_end_time, curve_m)
			if not next.is_empty() and float(next["time"]) > float(play["time"]):
				play = next
			else:
				missed_dive = {}
	# 내야를 빠져나간 땅볼: 조금 모자라게 지나간 내야수도 몸을 날린다 (보여 주기만, 결과는 그대로)
	if missed_dive.is_empty() and not bool(play["is_air"]) and String((play["fielder"] as Dictionary)["pos"]) in ["LF", "CF", "RF"]:
		missed_dive = _near_dive(work_fielders, points, times, float(play["time"]))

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
	var bounce_peak: float = 0.0
	for k: int in range(points.size()):
		if first_landing_time >= 0.0 and times[k] > first_landing_time + 0.12:
			bounce_peak = maxf(bounce_peak, points[k].y)

	var runner_first_sec: float = running_time(batter.speed)
	var is_infielder: bool = not ["LF", "CF", "RF"].has(fielder_pos_code)
	var arm: float = float(fielder.get("arm", 60))
	var fielding: float = float(fielder.get("fielding", 60))
	var get_up: float = DIVE_GET_UP_SEC if bool(play.get("long_dive", false)) else (JUMP_LAND_SEC if bounce_jump else 0.0) # 몸을 날리거나 점프했으면 일어서서 던진다
	var thrown_out: bool = not caught_fly and is_infielder and catch_time + get_up + _throw_sec(catch_point, 1, fielder_pos_code, arm, fielding) < runner_first_sec
	var result: Dictionary = {
		"missed_dive": missed_dive,
		"long_dive": bool(play.get("long_dive", false)),
		"arm": arm,
		"fielding": fielding,
		"field_action": play.action,
		"fence_time": fence_time if fence_time <= catch_time else -1.0,
		"high_bounce_m": bounce_peak,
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
	if not wall_attempt.is_empty():
		result["wall_attempt"] = wall_attempt
	if bounce_peak >= HIGH_BOUNCE_M and not robbed_deflect:
		result["play_by_play"] = "높게 튀는 타구! " + String(result["play_by_play"])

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
			if bounce_jump:
				result["play_by_play"] = "%s, 높게 튄 타구를 뛰어올라 잡아 1루에서 아웃! " % fielder_name
		elif launch_deg < 18.0:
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
		if String(missed_dive.get("action", "")) == "jump":
			result["play_by_play"] = "%s, 높게 튄 공에 뛰어올랐지만 글러브 위로 넘어갑니다! 안타!" % String(missed_dive["name"])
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
	if robbed_deflect:
		result["play_by_play"] = "%s, 펜스 앞에서 뛰어올랐지만 공이 글러브에 맞고 튕겨 나옵니다! 홈런을 막았지만 안타!" % String(wall_attempt["name"])
	return result


# --- 타구 비행·바운드·펜스 -------------------------------------------------

const GROUND_Y: float = 0.08
const DIRT_BOUNCE: float = 0.42 # 반발계수와 수평 잔존율, 굴림 감속(m/s²)
const GRASS_BOUNCE: float = 0.29
const DIRT_KEEP: float = 0.87
const GRASS_KEEP: float = 0.76
const DIRT_ROLL: float = 4.5
const GRASS_ROLL: float = 6.5
const SPIN_LIFT_MPS2: float = 6.0 # 백스핀 1.0일 때의 양력 (톱스핀은 반대로 눌러 내린다)
const SPIN_SIDE_MPS2: float = 2.6 # 사이드스핀 1.0일 때의 옆 가속도
const IRREGULAR_BOUNCE: float = 0.02 # 내야 흙의 강한 첫 두 충돌 중 타구당 최대 한 번
const COR_REF_MPS: float = 15.0 # 이 속도보다 세게 땅에 꽂히면 반발계수가 비례해 줄어든다
const JUMP_H_MIN: float = 2.95 # 수비 0의 펜스 점프 글러브 높이(m)
const JUMP_H_MAX: float = 4.05 # 수비 99
const JUMP_H_CURVE: float = 1.5 # 지수 곡률: 클수록 높은 수비에서 더 가파르다
const JUMP_H_CAP: float = 4.30 # 키 보정 뒤 상한. 4m 타구는 아무도 못 잡는다
const PITCH_SINK_REF_CM: float = 10.0 # 이 가라앉음이 기준(어긋남 없음). 투심·슬라이더 근처
const PITCH_SINK_SPAN_CM: float = 25.0 # 이만큼 차이 나면 최대로 어긋난다
const PITCH_V_SHIFT: float = 0.11 # 최대 위아래 어긋남 (타격 원 반지름 단위, 변화 50 기준)
const PITCH_LATE_X: float = 0.07 # 늦게 꺾이는 공(커터·스플리터·포크·자이로)의 좌우 어긋남
const HIGH_BOUNCE_M: float = 2.6 # 이 높이 이상 튀면 "높은 바운드"
const JUMP_LAND_SEC: float = 0.25 # 바운드 공을 뛰어 잡은 뒤 착지해서 던질 준비를 하는 시간
const WALL_SPRINT: float = 1.8 # 펜스를 향해 곧장 전력 질주하는 속도 배율 (보통 추적 속도 대비)
const WALL_RISE_SEC: float = 0.30 # 펜스 점프: 도약해서 글러브 접촉까지
const WALL_LAND_SEC: float = 0.40 # 접촉 뒤 착지까지


## 홈 서클·홈-투수 흙길·마운드·베이스패스·내야 흙·워닝트랙은 흙, 내야 잔디 다이아몬드와 외야는 잔디. 렌더링 노드는 조회하지 않는다.
static func is_dirt_at(x: float, z: float) -> bool:
	if Vector2(x, z).length() < 4.3:
		return true
	if absf(x) < 1.1 and z > -18.2 and z < 0.2:
		return true
	if Vector2(x, z + GameConfig.MOUND_DISTANCE_M).length() < 3.1:
		return true
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	var corners: Array[Vector2] = [Vector2.ZERO, Vector2(diag, -diag), Vector2(0.0, -diag * 2.0), Vector2(-diag, -diag), Vector2.ZERO]
	for k: int in range(4):
		if Geometry2D.get_closest_point_to_segment(Vector2(x, z), corners[k], corners[k + 1]).distance_to(Vector2(x, z)) < 1.3:
			return true
	if absf(x) + absf(z + 19.4) <= 23.0 * 0.70710678:
		return false
	if Vector2(x, z + 19.5).length() <= 29.2:
		return true
	return Vector2(x, z).length() >= GameConfig.get_fence_distance_m(rad_to_deg(atan2(x, -z))) - 4.2


static func _fence_gap(p: Vector3) -> float:
	return Vector2(p.x, p.z).length() - GameConfig.get_fence_distance_m(rad_to_deg(atan2(p.x, -p.z)))


## 선분 a→b가 펜스 안쪽에서 바깥으로 나가는 지점(0~1). 없으면 2.
static func _wall_fraction(a: Vector3, b: Vector3) -> float:
	var ga: float = _fence_gap(a)
	var gb: float = _fence_gap(b)
	if ga < 0.0 and gb >= 0.0:
		return clampf(-ga / maxf(gb - ga, 0.000001), 0.0, 1.0)
	return 2.0


## 그 지점 펜스의 바깥쪽 법선. 인접한 두 방위의 펜스 점으로 구한다.
static func _wall_normal(p: Vector3) -> Vector3:
	var az: float = atan2(p.x, -p.z)
	var d1: float = GameConfig.get_fence_distance_m(rad_to_deg(az - 0.03))
	var d2: float = GameConfig.get_fence_distance_m(rad_to_deg(az + 0.03))
	var p1 := Vector2(sin(az - 0.03) * d1, -cos(az - 0.03) * d1)
	var p2 := Vector2(sin(az + 0.03) * d2, -cos(az + 0.03) * d2)
	var tan: Vector2 = (p2 - p1).normalized()
	var n := Vector2(-tan.y, tan.x)
	if n.dot(Vector2(p.x, p.z)) < 0.0:
		n = -n
	return Vector3(n.x, 0.0, n.y)


## 시각이 늘 늘어나도록 점을 더한다 (같은 시각이면 마지막 점을 바꾼다)
static func _push(points: Array[Vector3], times: Array[float], p: Vector3, t: float) -> void:
	if t > times[times.size() - 1] + 0.0001:
		points.append(p)
		times.append(t)
	else:
		points[points.size() - 1] = p


## 공 하나의 비행을 0.04초 단위로 적분한다. 지면·펜스와 만나는 시각은 구간 안에서 보간해 먼저 닿은 것부터 처리한다.
static func _trace_ball(pos0: Vector3, vel0: Vector3, t0: float, o: Dictionary) -> Dictionary:
	var pos: Vector3 = pos0
	var vel: Vector3 = vel0
	var t: float = t0
	var points: Array[Vector3] = [pos]
	var times: Array[float] = [t]
	var spin_y: float = float(o.get("spin_y", 0.0))
	var spin_side: float = float(o.get("spin_side", 0.0))
	var carry := float(o.get("carry",0))
	var old_lift: float = float(o.get("old_lift", 0.0))
	var allow_hr: bool = bool(o.get("allow_hr", true))
	var irr := RandomNumberGenerator.new()
	irr.seed = int(o.get("irr_seed", 1))
	var irr_used: bool = false
	var air_end: float = float(o.get("air_end", -1.0))
	var fence_time: float = -1.0
	var ground_rule: float = -1.0
	var first_pos: Vector3 = pos0
	var first_time: float = -1.0
	var bounces: int = 0
	var rolling: bool = false
	var is_hr: bool = false
	var hr_time: float = -1.0
	var hr_point: Vector3 = Vector3.ZERO
	var hr_vel: Vector3 = Vector3.ZERO
	var stopped: bool = false
	var dt: float = 0.04
	var end_t: float = t0 + 10.4
	while t < end_t - 0.000001 and not stopped:
		var rem: float = dt
		var guard: int = 0
		while rem > 0.000001 and guard < 8 and not stopped:
			guard += 1
			var wf: float = 2.0
			if rolling:
				var hv := Vector3(vel.x, 0.0, vel.z)
				var hs: float = hv.length()
				if hs < 1.8:
					stopped = true
					break
				var ns: float = maxf(hs - (DIRT_ROLL if is_dirt_at(pos.x, pos.z) else GRASS_ROLL) * rem, 0.0)
				vel = hv / hs * ns
				var rp := Vector3(pos.x + vel.x * rem, GROUND_Y, pos.z + vel.z * rem)
				if not is_hr and ground_rule < 0.0:
					wf = _wall_fraction(pos, rp)
				if wf <= 1.0:
					var rc: Vector3 = pos.lerp(rp, wf)
					var rn: Vector3 = _wall_normal(rc)
					var vn: float = vel.dot(rn)
					vel = (vel - rn * vn) * 0.7 - rn * absf(vn) * 0.30
					pos = rc - rn * 0.1
					pos.y = GROUND_Y
					t += rem * wf
					rem -= rem * wf
					if fence_time < 0.0:
						fence_time = t
					if air_end < 0.0:
						air_end = t
					_push(points, times, pos, t)
					continue
				pos = rp
				t += rem
				rem = 0.0
				continue

			# 공중: 중력 + 공기 저항 + 회전(백스핀 양력, 사이드스핀 휘어짐)
			var speed: float = vel.length()
			var acc: Vector3 = Vector3(0.0, -GRAVITY_MPS2, 0.0) - vel * (DRAG_COEFF * speed)
			acc.z -= carry*2.0*clampf(speed/30.0,0,1)
			if old_lift > 0.0:
				acc.y += old_lift
			else:
				var sf: float = clampf(speed / 35.0, 0.0, 1.0) # 느려질수록 회전 효과도 약해진다
				acc.y += SPIN_LIFT_MPS2 * spin_y * sf
				var hh := Vector2(vel.x, vel.z)
				if spin_side != 0.0 and hh.length() > 1.0:
					var side: Vector3 = Vector3(-hh.y, 0.0, hh.x) / hh.length() * (SPIN_SIDE_MPS2 * spin_side * sf)
					# 파울선 밖으로 더 휘지는 않는다 (이미 페어로 나간 타구를 파울로 바꾸지 않음)
					if absf(rad_to_deg(atan2(pos.x, -pos.z))) > 44.0 and side.x * pos.x > 0.0:
						side = Vector3.ZERO
					acc += side
			var nv: Vector3 = vel + acc * rem
			var np: Vector3 = pos + nv * rem
			var gf: float = 2.0
			if np.y <= GROUND_Y:
				gf = clampf((pos.y - GROUND_Y) / maxf(pos.y - np.y, 0.000001), 0.0, 1.0)
			if not is_hr and ground_rule < 0.0:
				wf = _wall_fraction(pos, np)

			if gf <= 1.0 and gf <= wf:
				# 지면 충돌: 접촉 시각까지 진행하고 반발 뒤 남은 시간을 이어간다
				var tc: float = rem * gf
				vel = vel + acc * tc
				pos = pos.lerp(np, gf)
				pos.y = GROUND_Y
				t += tc
				rem -= tc
				_push(points, times, pos, t)
				if first_time < 0.0:
					first_pos = pos
					first_time = t
				if air_end < 0.0:
					air_end = t
				var dirt: bool = is_dirt_at(pos.x, pos.z)
				var hv2 := Vector2(vel.x, vel.z)
				var vin: float = maxf(-vel.y, 0.0)
				var e: float = DIRT_BOUNCE if dirt else GRASS_BOUNCE
				var keep: float = DIRT_KEEP if dirt else GRASS_KEEP
				if bounces == 0:
					# 위에서 강하게 찍힌 타구(가파른 입사각, 톱스핀)만 첫 바운드가 커진다
					var steep: float = clampf(atan2(vin, maxf(hv2.length(), 0.1)) / deg_to_rad(40.0), 0.0, 1.0)
					e *= 1.0 + steep * (0.20 + 0.45 * maxf(-spin_y, 0.0))
					keep *= 1.0 + 0.05 * maxf(-spin_y, 0.0)
				var vout: float = vin * e * clampf(COR_REF_MPS / maxf(vin, 0.1), 0.45, 1.0) # 세게 부딪칠수록 공과 흙이 더 눌려 덜 튄다
				if dirt and bounces < 2 and not irr_used and vin > 6.0 and irr.randf() < IRREGULAR_BOUNCE:
					irr_used = true # 불규칙 바운드: 방향과 높이가 조금 틀어진다
					hv2 = hv2.rotated(irr.randf_range(0.12, 0.35) * (1.0 if irr.randf() < 0.5 else -1.0))
					vout *= irr.randf_range(0.75, 1.3)
				hv2 *= 1.0 - (1.0 - keep) * clampf(vin / 6.0, 0.2, 1.0) # 작게 튀는 공은 수평 속도를 거의 잃지 않는다
				bounces += 1
				spin_y *= 0.35
				spin_side *= 0.4
				old_lift = 0.0
				if vout < 1.0:
					rolling = true
					vel = Vector3(hv2.x, 0.0, hv2.y)
				else:
					vel = Vector3(hv2.x, vout, hv2.y)
				continue

			if wf <= 1.0:
				var tw: float = rem * wf
				var cp: Vector3 = pos.lerp(np, wf)
				var cv: Vector3 = vel + acc * tw
				var fence_h: float = Ballparks.height_at(rad_to_deg(atan2(cp.x, -cp.z)))
				var never_landed: bool = first_time < 0.0 and fence_time < 0.0
				if cp.y >= fence_h and never_landed and allow_hr:
					is_hr = true
					hr_time = t + tw
					hr_point = cp
					hr_vel = cv
				elif cp.y >= fence_h and first_time >= 0.0 and fence_time < 0.0:
					ground_rule = t + tw # 땅에 한 번 튄 공이 담장을 넘었다
				else:
					var wn: Vector3 = _wall_normal(cp)
					var vn2: float = cv.dot(wn)
					var vt: Vector3 = (cv - wn * vn2) * 0.7
					vel = Vector3(vt.x, minf(cv.y, 1.5), vt.z) - wn * absf(vn2) * 0.35
					pos = cp - wn * 0.1
					t += tw
					rem -= tw
					if fence_time < 0.0:
						fence_time = t
					if air_end < 0.0:
						air_end = t
					_push(points, times, pos, t)
					continue
			vel = nv
			pos = np
			t += rem
			rem = 0.0
		_push(points, times, pos, t)
		if (is_hr or ground_rule >= 0.0) and Vector2(pos.x, pos.z).length() >= GameConfig.get_fence_distance_m(rad_to_deg(atan2(pos.x, -pos.z))) + 16.0:
			break
	return {"points": points, "times": times, "air_end": air_end, "fence_time": fence_time, "ground_rule": ground_rule,
		"first_pos": first_pos, "first_time": first_time, "is_home_run": is_hr, "hr_time": hr_time,
		"hr_point": hr_point, "hr_vel": hr_vel, "bounces": bounces}


## 시각 until까지의 궤적만 남기고, 끝 점은 정확히 그 시각의 위치로 맞춘다.
static func _cut_trace(points: Array[Vector3], times: Array[float], until: float) -> Dictionary:
	var p: Array[Vector3] = []
	var t: Array[float] = []
	for k: int in range(points.size()):
		if times[k] <= until + 0.0001:
			p.append(points[k])
			t.append(times[k])
		else:
			var a: float = inverse_lerp(times[k - 1], times[k], until)
			if until > t[t.size() - 1] + 0.0001:
				p.append(points[k - 1].lerp(points[k], a))
				t.append(until)
			break
	return {"points": p, "times": t}


## 공중에서 처음 날아간 방향의 직선에서 옆으로 벗어난 거리 (사이드스핀으로 늦게 휘는 정도)
static func _curve_m(points: Array[Vector3], times: Array[float], air_end: float, spray_rad: float) -> float:
	var end: Vector3 = points[points.size() - 1]
	for k: int in range(points.size()):
		if air_end >= 0.0 and times[k] >= air_end:
			end = points[k]
			break
	return absf(cos(spray_rad) * end.x + sin(spray_rad) * end.z)


# --- 홈런 강탈 ---------------------------------------------------------------

const WALL_FACE_M: float = 0.38 # 눈에 보이는 담장 앞면(광고판 포함)이 펜스 선보다 그라운드 쪽으로 나온 거리 (stadium_visual_slot의 담장 두께 0.55·광고판 0.36)
const WALL_FOOT_M: float = WALL_FACE_M + 0.45 # 펜스 점프 전에 서는 자리: 담장 앞면에서 0.45 m
const WALL_DEFLECT_SHARE: float = 0.35 # 닿았지만 놓친 경우 중 글러브에 맞고 구장 안으로 떨어지는 비율


## 펜스 점프 최대 글러브 높이(m). 수비에 대한 지수함수: 수비가 높을수록 더 가파르게 오른다. 0이면 JUMP_H_MIN, 99면 JUMP_H_MAX(183cm 기준). 키 1cm당 1cm를 더한다
static func jump_max_height(fielding: float, height_cm: float) -> float:
	var x: float = clampf(fielding, 0.0, 100.0) / 99.0
	var h: float = JUMP_H_MIN + (JUMP_H_MAX - JUMP_H_MIN) * (exp(JUMP_H_CURVE * x) - 1.0) / (exp(JUMP_H_CURVE) - 1.0)
	return minf(h + (height_cm - 183.0) * 0.01, JUMP_H_CAP)


## 담장을 넘는 순간 외야수(좌·중·우)가 도약해 닿을 수 있는지 살핀다. 닿는 한 명만 골라 한 번만 추첨한다.
## kind: NONE(시도 없음) / SUCCESS / DEFLECT(글러브에 맞고 구장 안으로) / MISS_OVER(글러브 위로 넘어감)
static func _wall_robbery(fielders: Array[Dictionary], tr: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var cp: Vector3 = tr["hr_point"] as Vector3
	var t_c: float = float(tr["hr_time"])
	var n_out: Vector3 = _wall_normal(cp)
	var foot: Vector3 = Vector3(cp.x, 0.0, cp.z) - n_out * WALL_FOOT_M
	var best: Dictionary = {}
	var best_key: float = -INF
	for code: String in ["LF", "CF", "RF"]:
		for f: Dictionary in fielders:
			if String(f["pos"]) != code:
				continue
			var zr: Dictionary = field_range(f, true)
			var fielding: float = float(f.get("fielding", 70))
			var prep: float = lerpf(0.20, 0.10, clampf(fielding / 100.0, 0.0, 1.0))
			var arrive: float = float(zr.react) + _ground_dist(f["world"] as Vector3, foot) / (float(zr.speed) * WALL_SPRINT) + prep
			var slack_t: float = (t_c - WALL_RISE_SEC) - arrive
			var slack_h: float = jump_max_height(fielding, float(f.get("height_cm", 183))) - cp.y
			var reach: bool = slack_t >= 0.0 and slack_h >= 0.0
			if not reach and not (slack_t >= -0.10 and slack_h >= -0.25): # 아슬아슬하게 못 미치는 경우까지만 시도한다
				continue
			var c: float = clampf(float(f.get("catching", fielding)) / 100.0, 0.0, 1.0)
			var p: float = clampf(0.15 + 0.50 * c + 0.20 * clampf(slack_h / 0.45, 0.0, 1.0) + 0.15 * clampf(slack_t / 0.5, 0.0, 1.0), 0.05, 0.98)
			var key: float = (10.0 if reach else 0.0) + p
			if key > best_key:
				best_key = key
				best = {"fielder": f, "reach": reach, "p": p, "arrive": arrive, "max_h": cp.y + slack_h}
	if best.is_empty():
		return {"kind": "NONE"}
	var bf: Dictionary = best["fielder"] as Dictionary
	var attempt: Dictionary = {
		"pos": String(bf["pos"]), "name": String(bf["name"]), "foot": foot, "glove": cp, "normal": n_out,
		"arrive": float(best["arrive"]), "jump_start": t_c - WALL_RISE_SEC, "contact": t_c, "land": t_c + WALL_LAND_SEC,
		"height_m": cp.y, "max_h": float(best["max_h"]), "reach": bool(best["reach"]), "p": float(best["p"]), "result": "MISS_OVER",
	}
	if bool(best["reach"]):
		var r: float = rng.randf()
		var p_ok: float = float(best["p"])
		if r < p_ok:
			attempt["result"] = "SUCCESS"
		elif (r - p_ok) / maxf(1.0 - p_ok, 0.0001) < WALL_DEFLECT_SHARE:
			attempt["result"] = "DEFLECT"
	return {"kind": String(attempt["result"]), "attempt": attempt, "fielder": bf}


## 점프 포구 성공: 궤적의 끝을 글러브 접촉점·접촉 시각으로 맞추고 뜬공 아웃으로 돌려준다.
static func _robbery_catch(rob: Dictionary, cut: Dictionary, ev_kmh: float, _launch_deg: float) -> Dictionary:
	var att: Dictionary = rob["attempt"] as Dictionary
	var f: Dictionary = rob["fielder"] as Dictionary
	var pts: Array[Vector3] = cut["points"] as Array[Vector3]
	var glove: Vector3 = att["glove"] as Vector3
	pts[pts.size() - 1] = glove
	var dist: float = Vector2(glove.x, glove.z).length()
	return {
		"missed_dive": {}, "long_dive": false, "arm": float(f.get("arm", 60)), "fielding": float(f.get("fielding", 60)),
		"field_action": "wall_jump", "fence_time": -1.0, "high_bounce_m": 0.0, "robbed": true,
		"result_code": "FLY_OUT", "result_label": "OUT", "bases_gained": 0, "is_out": true, "is_error": false,
		"distance_m": dist, "hang_time_sec": float(att["contact"]),
		"fielder_pos": String(f["pos"]), "fielder_name": String(f["name"]), "fielder_target": att["foot"],
		"trajectory_points": pts, "trajectory_times": cut["times"], "wall_attempt": att,
		"play_by_play": "%s, 펜스를 딛고 뛰어올라 홈런성 타구를 낚아챕니다! 홈런 강탈! (타구속도 %.1f km/h, 비거리 %.1f m)" % [String(f["name"]), ev_kmh, dist],
	}


## 표시 원과 실제 포구 판정이 같은 반응 시간, 달리기 속도, 글러브 도달 거리를 쓴다.
static func field_range(f: Dictionary, high_fly: bool = false) -> Dictionary:
	var battery: bool = f.pos in ["P", "C"]
	var outfield: bool = f.pos in ["LF", "CF", "RF"]
	var rating := clampf(float(f.get("fielding", 70)) / 100.0, 0.0, 1.0)
	var speed := lerpf(4.6, 8.2, clampf(float(f.get("speed", 65)) / 100.0, 0.0, 1.0)) * fielder_legs(f)
	speed *= 0.65 if battery else (1.0 if outfield or high_fly else 0.72)
	var react := lerpf(0.75, 0.42, float(f.get("reaction", rating * 100.0)) / 100.0) + (0.15 if battery else 0.0)
	var reach := lerpf(0.6, 1.4, rating) * (0.75 if battery else 1.0)
	var extra := lerpf(0.08, 0.72, rating) if not battery else 0.0
	var radius: float = reach + extra + speed * maxf(0.0, 1.5 - react)
	# 다이빙 캐치 범위: 화면의 원. 굴러가는 공이 이 안을 지나면 몸을 날린다
	return {"speed": speed, "react": react, "reach": reach, "extra": extra, "height": 2.4 + extra,
		"radius": radius, "dive": 0.0 if battery else radius * DIVE_RANGE_SCALE}


## 야수 체력: 이번 경기에 많이 뛴 야수일수록 느려진다 (체력 스탯이 높으면 덜). 범위 원도 그만큼 줄어든다.
static func fielder_legs(f: Dictionary) -> float:
	var per_km: float = lerpf(FIELD_TIRE_PER_KM * 1.4, FIELD_TIRE_PER_KM * 0.6, clampf(float(f.get("stamina", 75)) / 100.0, 0.0, 1.0))
	return 1.0 + FIELD_FRESH_BONUS - minf(float(f.get("run_m", 0.0)) / 1000.0 * per_km, FIELD_TIRE_MAX)


const FIELD_TIRE_PER_KM: float = 0.20 # 체력 75인 야수가 1km 뛰면 20% 느려진다
const FIELD_TIRE_MAX: float = 0.25
const FIELD_FRESH_BONUS: float = 0.027 # 막 나온 야수는 조금 빠르다: 한 경기 평균 피로와 같아서, 경기 전체로는 체력이 없던 때와 수비력이 같다
const DIVE_RANGE_SCALE: float = 0.65 # 예전 수비 범위(1.5초에 닿는 거리)의 0.65배
const DIVE_GET_UP_SEC: float = 0.4


## 다이빙 캐치 범위(원) 바로 바깥으로 지나간 공에 가장 가까웠던 내야수
static func _near_dive(fielders: Array[Dictionary], points: Array[Vector3], times: Array[float], until_t: float) -> Dictionary:
	var best: Dictionary = {}
	var best_k: float = NEAR_DIVE_SCALE
	for f: Dictionary in fielders:
		if String(f["pos"]) not in ["1B", "2B", "3B", "SS"]:
			continue
		var zone := field_range(f)
		var home: Vector3 = f["world"] as Vector3
		for i: int in range(1, points.size()):
			if times[i - 1] >= until_t or points[i].y > 1.2 or points[i - 1].y > 1.2:
				continue
			var s: float = _closest_on_segment(home, points[i - 1], points[i])
			var t: float = lerpf(times[i - 1], times[i], s)
			var k: float = _ground_dist(home, points[i - 1].lerp(points[i], s)) / maxf(zone.dive, 0.1)
			if k > 1.0 and k < best_k and t >= float(zone.react):
				best_k = k
				var ball: Vector3 = points[i - 1].lerp(points[i], s)
				var d: float = _ground_dist(home, ball)
				# 몸을 쭉 뻗으면 글러브가 약 2.5m 앞까지 가므로, 그만큼 못 미친 곳에서 날아야 공이 글러브 끝을 지나간다
				var reach: Vector3 = home + (Vector3(ball.x, 0.0, ball.z) - Vector3(home.x, 0.0, home.z)).normalized() * maxf(d - 2.5, 0.0)
				best = {"pos": String(f["pos"]), "name": String(f["name"]), "time": t, "point": Vector3(reach.x, 0.0, reach.z), "action": "dive", "near": true}
	return best


const NEAR_DIVE_SCALE: float = 1.6 # 원 반지름의 1.6배 안으로 지나가면 닿지 않아도 몸을 날린다


## 다이빙 캐치 실패 확률. 수비가 낮을수록, 원 가장자리일수록 자주 놓친다.
static func dive_miss_chance(fielding: float, edge: float) -> float:
	return lerpf(0.55, 0.12, clampf(fielding / 100.0, 0.0, 1.0)) * lerpf(0.6, 1.3, clampf(edge, 0.0, 1.0))


## 공이 지나가는 길목에 가장 먼저 닿는 야수를 찾는다. 실제로 뛰어갈 수 있는 거리만 인정한다.
static func _find_fielder(fielders: Array[Dictionary], points_in: Array[Vector3], times_in: Array[float], air_end_time: float, curve_m: float = 0.0, intercept_only: bool = false) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = INF
	var high_fly: bool = air_end_time > 2.5
	for f: Dictionary in fielders:
		var pos_code: String = String(f["pos"])
		var home: Vector3 = f["world"] as Vector3
		var battery: bool = pos_code == "P" or pos_code == "C"
		var zone := field_range(f, high_fly)
		var speed: float = zone.speed
		var react: float = zone.react + float(f.get("start_at", 0.0))
		if curve_m > 0.0 and ["LF", "CF", "RF"].has(pos_code): # 뒤늦게 휜 타구는 방향을 바꾸는 데 시간이 든다
			react += clampf(curve_m * 0.02 * (1.0 - float(f.get("reaction", f.get("fielding", 70))) / 100.0), 0.0, 0.35)
		# 빠른 타구는 점과 점 사이가 몇 m씩 벌어지므로 야수와 가장 가까워지는 지점도 검사한다
		var pts: Array[Vector3] = [points_in[0]]
		var tms: Array[float] = [times_in[0]]
		for k: int in range(1, points_in.size()):
			if _ground_dist(points_in[k - 1], points_in[k]) > 1.2:
				var near_s: float = _closest_on_segment(home, points_in[k - 1], points_in[k])
				if near_s > 0.05 and near_s < 0.95:
					pts.append(points_in[k - 1].lerp(points_in[k], near_s))
					tms.append(lerpf(times_in[k - 1], times_in[k], near_s))
			pts.append(points_in[k])
			tms.append(times_in[k])
		var hit: bool = false
		var reach: float = zone.reach
		var action := "scoop"
		var long_dive := false
		var last: Vector3 = pts[pts.size() - 1]
		var found_time: float = maxf(tms[tms.size() - 1], react + maxf(0.0, _ground_dist(home, last) - reach) / speed)
		var found_point: Vector3 = last
		for i: int in range(1, pts.size()):
			if pts[i].y > zone.height:
				continue
			var gap := _ground_dist(home, pts[i]) - reach - speed * maxf(0.0, tms[i] - react)
			var lift := maxf(0.0, pts[i].y - 2.4)
			var lunge: bool = tms[i] >= react and Vector2(maxf(gap, 0.0), lift).length() <= zone.extra
			# 낮게 굴러가거나 깔린 공이 다이빙 캐치 범위(화면의 원)를 지나면 몸을 날린다
			# 빠른 공은 점과 점 사이가 몇 m씩 벌어지므로, 그 사이에서 야수와 가장 가까운 곳을 본다
			var far_dive: bool = false
			var hit_p: Vector3 = pts[i]
			var hit_t: float = tms[i]
			if not lunge and zone.dive > 0.0 and pts[i].y <= 1.2 and pts[i - 1].y <= 1.2:
				var near: float = _closest_on_segment(home, pts[i - 1], pts[i])
				var near_t: float = lerpf(tms[i - 1], tms[i], near)
				var near_p: Vector3 = pts[i - 1].lerp(pts[i], near)
				if near_t >= react and _ground_dist(home, near_p) <= zone.dive:
					far_dive = true
					hit_p = near_p # 그 자리에서 잡는다 (궤적은 밖에서 이 시각까지 자른다)
					hit_t = near_t
			if gap <= 0.0 and lift <= 0.0:
				action = "catch" if pts[i].y > 1.2 else "scoop"
			elif lunge or far_dive:
				# 다가오거나 내려오는 타구는 잠깐 기다려 보통 자세로 받는다.
				var can_wait := false
				for j in range(i + 1, pts.size()):
					if tms[j] - tms[i] > 0.40 or (tms[i] < air_end_time and tms[j] >= air_end_time):
						break
					if pts[j].y <= 2.4 and _ground_dist(home, pts[j]) <= reach + speed * (tms[j] - react):
						can_wait = true
						break
				if can_wait:
					continue
				action = "jump" if pts[i].y > 1.2 else "dive"
				long_dive = far_dive
			else:
				continue
			found_time = hit_t if long_dive else tms[i]
			found_point = hit_p if long_dive else pts[i]
			hit = true
			break
		if intercept_only and not hit:
			continue
		# 같은 때 닿으면 가까운 야수가 잡고, 높이 뜬 공은 투수·포수가 양보한다
		var score: float = found_time + _ground_dist(home, found_point) * 0.004 + (0.4 if battery and high_fly else 0.0)
		if score < best_score:
			best_score = score
			# 한 번 튄 뒤 높이 받은 공은 뜬공 잡는 동작이 아니라 가슴으로 받는 동작이다 (뜬공처럼 보이는데 안타가 되던 문제)
			best = {"fielder": f, "time": found_time, "point": found_point, "is_air": found_time < air_end_time,
				"action": "receive" if action == "catch" and found_time >= air_end_time else action,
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


const BASE_BAG_M := 1.3 # 루 베이스 한 변. 주자는 베이스 가장자리에 닿을 때 판정한다


static func running_time(speed: int) -> float:
	return lerpf(4.8, 3.9, clampf(float(speed) / 100.0, 0.0, 1.0))


## 공을 잡아 손에서 놓기까지 걸리는 시간의 배율. 수비가 높을수록 빨리 빼서 던진다.
static func transfer_scale(fielding: float) -> float:
	return lerpf(1.6, 0.8, clampf(fielding / 100.0, 0.0, 1.0))


## 송구 속도(m/s): 투구처럼 공이 이 속도로 날아간다. 어깨가 대부분, 수비(던지는 자세)가 조금 더한다. 어깨·수비 60이면 약 116 km/h
static func throw_speed_mps(arm: float, fielding: float) -> float:
	return 22.0 + clampf(arm, 0.0, 100.0) * 0.13 + clampf(fielding, 0.0, 100.0) * 0.04


static func _throw_sec(from: Vector3, base: int, pos_code: String, arm: float = 60.0, fielding: float = 60.0) -> float:
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	var target: Vector3 = [Vector3(diag, 0.0, -diag), Vector3(0.0, 0.0, -diag * 2.0), Vector3(-diag, 0.0, -diag), Vector3.ZERO][base - 1]
	var dist: float = _ground_dist(from, target)
	var sec: float = 0.8 * transfer_scale(fielding) + dist / throw_speed_mps(arm, fielding) + (0.6 if dist > 60.0 else 0.0)
	return minf(sec, dist / 6.5) if base == 1 and pos_code == "1B" else sec
