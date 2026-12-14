class_name PitchAndBatPhysics
extends RefCounted
## 모바일 정밀형 투구·타격·수비 판정 물리 엔진.
## 3D 씬 노드와 완전히 분리된 순수 연산 계층으로, 단위 테스트 및 밸런싱이 용이하다.

const GRAVITY_MPS2: float = 9.81
const DRAG_COEFF: float = 0.0052
const BACKSPIN_LIFT_MPS2: float = 1.15


static func zone_norm_to_world(zone_norm: Vector2, z_pos: float = 0.0) -> Vector3:
	var x: float = zone_norm.x * GameConfig.STRIKE_ZONE_HALF_WIDTH_M
	var y: float = GameConfig.STRIKE_ZONE_CENTER_Y_M + zone_norm.y * GameConfig.STRIKE_ZONE_HALF_HEIGHT_M
	return Vector3(x, maxf(y, 0.12), z_pos)


static func is_strike_zone(zone_norm: Vector2) -> bool:
	return absf(zone_norm.x) <= 1.06 and absf(zone_norm.y) <= 1.06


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


static func compute_pitch_trajectory(
	pitcher: PlayerData,
	pitch: PitchTypeData,
	target_zone_norm: Vector2,
	release_accuracy: float,
	release_world: Vector3,
	rng: RandomNumberGenerator,
	power: float = -1.0 # 직접 던질 때 게이지를 멈춘 자리(0~1). 음수면 정확도로 구속을 정한다(AI)
) -> Dictionary:
	var acc: float = clampf(release_accuracy, 0.0, 1.0)
	var control_ratio: float = clampf(float(pitcher.control) / 100.0, 0.0, 1.0)
	var stuff_ratio: float = clampf(float(pitcher.stuff) / 100.0, 0.0, 1.0)

	# 제구 오차(릴리즈 정확도와 투수 제구력이 높을수록 오차 최소화, 노와인드업 안정성 보정)
	var form_ctrl_mult: float = 0.92 if pitcher.pitching_form == PlayerData.PitchingForm.NO_WINDUP else 1.0
	var max_err_norm: float = lerpf(0.75, 0.18, control_ratio) * lerpf(1.35, 0.08, acc) * form_ctrl_mult
	var err_angle: float = rng.randf_range(0.0, TAU)
	var err_mag: float = rng.randf_range(0.0, max_err_norm)
	var actual_zone_norm: Vector2 = Vector2(
		clampf(target_zone_norm.x + cos(err_angle) * err_mag, -1.65, 1.65),
		clampf(target_zone_norm.y + sin(err_angle) * err_mag, -1.65, 1.65)
	)

	# 구속 계산 (퍼펙트 릴리즈 + 투구폼 보정)
	var form_vel_bonus: float = form_velocity_bonus(pitcher.pitching_form)
	var form_hbreak_mult: float = 1.0
	var form_vbreak_mult: float = 1.0
	match pitcher.pitching_form:
		PlayerData.PitchingForm.OVERHAND:
			form_vbreak_mult = 1.08
		PlayerData.PitchingForm.SIDEARM:
			form_hbreak_mult = 1.22
		PlayerData.PitchingForm.UNDERHAND:
			form_hbreak_mult = 1.12
			form_vbreak_mult = 1.18
		_:
			pass
	var max_vel_kmh: float = pitcher.get_max_velocity_kmh()
	var acc_vel_bonus: float = lerpf(-3.5, 2.5, acc)
	var speed_kmh: float = clampf(max_vel_kmh * pitch.velocity_ratio + acc_vel_bonus + form_vel_bonus + rng.randf_range(-1.0, 1.0), 108.0, 163.0)
	if power >= 0.0:
		speed_kmh = clampf(max_vel_kmh * pitch.velocity_ratio + form_vel_bonus + power_velocity_offset(power), 85.0, 168.0)
	var speed_mps: float = speed_kmh / 3.6
	var dist_m: float = absf(release_world.z)
	# 모바일 게임 플레이 가독성을 위한 약간의 체감 타임 스케일 (실제 ~0.42s -> 체감 ~0.58~0.80s)
	var flight_time_sec: float = clampf((dist_m / maxf(speed_mps, 25.0)) * 1.42, 0.48, 0.92)

	var plate_world: Vector3 = zone_norm_to_world(actual_zone_norm, 0.0)
	var hand_sign: float = -1.0 if pitcher.throws == PlayerData.Handedness.LEFT else 1.0
	var break_scale: float = lerpf(0.80, 1.15, (stuff_ratio + acc) * 0.5)
	# 변화 능력치는 직구(포심)를 제외한 변화구의 꺾임 폭만 키운다
	if pitch.category != PitchTypeData.PitchCategory.FOUR_SEAM:
		break_scale *= lerpf(0.4, 2.0, clampf(float(pitcher.movement) / 100.0, 0.0, 1.0))
	var break_m: Vector2 = Vector2(
		pitch.horizontal_break_m * hand_sign * form_hbreak_mult,
		pitch.vertical_break_m * form_vbreak_mult
	) * break_scale
	# 2차 베지어 제어점: 직선 중간점에서 무브먼트 반대 방향으로 볼록하게 휘어지며 홈플레이트 직전 급격히 꺾임
	var mid: Vector3 = release_world.lerp(plate_world, 0.56)
	var control_world: Vector3 = mid + Vector3(
		-break_m.x,
		-break_m.y + 0.14,
		0.0
	)

	return {
		"pitch_name": pitch.display_name,
		"pitch_id": pitch.pitch_id,
		"pitch_grade": pitch.grade,
		"speed_kmh": speed_kmh,
		"flight_time_sec": flight_time_sec,
		"release_accuracy": acc,
		"power": power,
		"target_zone_norm": target_zone_norm,
		"actual_zone_norm": actual_zone_norm,
		"break_norm": break_m / Vector2(GameConfig.STRIKE_ZONE_HALF_WIDTH_M, GameConfig.STRIKE_ZONE_HALF_HEIGHT_M),
		"is_strike": is_strike_zone(actual_zone_norm),
		"release_world": release_world,
		"control_world": control_world,
		"plate_world": plate_world,
	}


## 타자 눈에 보이는 도착 예상 위치. 꺾이기 전 위치에서 시작해 홈플레이트 앞에서 실제 코스로 휜다.
static func apparent_zone_norm(pitch_info: Dictionary, t_norm: float) -> Vector2:
	var t: float = clampf(t_norm, 0.0, 1.0)
	return (pitch_info["actual_zone_norm"] as Vector2) - (pitch_info["break_norm"] as Vector2) * (1.0 - t * t)


static func sample_pitch_position(pitch_info: Dictionary, t_norm: float) -> Vector3:
	var t: float = clampf(t_norm, 0.0, 1.15)
	var p0: Vector3 = pitch_info["release_world"] as Vector3
	var p1: Vector3 = pitch_info["control_world"] as Vector3
	var p2: Vector3 = pitch_info["plate_world"] as Vector3
	if t <= 1.0:
		var u: float = 1.0 - t
		return u * u * p0 + 2.0 * u * t * p1 + t * t * p2
	# 홈플레이트 통과 후 포수 미트까지 연장 직선
	var tangent: Vector3 = (p2 - p1).normalized()
	return p2 + tangent * ((t - 1.0) * 10.0)


## PCI 오차 + 타이밍 오차 + 투수 구위 vs 타자 파워/컨택으로 타구 물리 산출.
static func evaluate_swing(
	batter: PlayerData,
	pitcher: PlayerData,
	pitch_info: Dictionary,
	pci_norm: Vector2,
	timing_error_sec: float,
	swing_mode: String,
	rng: RandomNumberGenerator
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
	if pci_err_ratio > 1.38 or timing_err_ratio > 1.18:
		return {
			"outcome": "SWINGING_STRIKE",
			"hit_quality": "WHIFF",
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
		var base_ev: float = 96.0 + power_ratio * 34.0 + contact_ratio * 10.0 + (pitch_speed_kmh - 140.0) * 0.35 + mode_power_bonus - pitcher_suppress
		exit_vel_kmh = clampf(base_ev * lerpf(0.62, 1.18, contact_score) + rng.randf_range(-4.0, 4.5), 72.0, 184.0)

		# PCI 수직 오차로 발사각 결정: 공보다 PCI가 아래(공의 밑부분을 깎음, pci_diff.y > 0) -> 뜬공/홈런
		# PCI가 위(공의 윗부분을 찍음, pci_diff.y < 0) -> 땅볼
		var vert_offset_norm: float = clampf(pci_diff.y / maxf(pci_radius, 0.15), -1.2, 1.2)
		var mode_lift: float = 7.0 if swing_mode == "POWER" else 2.0
		launch_deg = clampf(12.0 + vert_offset_norm * 32.0 + mode_lift + rng.randf_range(-5.0, 5.0), -22.0, 66.0)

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
		{"pos": "1B", "name": "1루수", "world": Vector3(21.5, 0.0, -24.5), "fielding": defense_rating_base - 2},
		{"pos": "2B", "name": "2루수", "world": Vector3(11.5, 0.0, -39.5), "fielding": defense_rating_base + 4},
		{"pos": "3B", "name": "3루수", "world": Vector3(-20.5, 0.0, -25.5), "fielding": defense_rating_base + 1},
		{"pos": "SS", "name": "유격수", "world": Vector3(-12.5, 0.0, -39.0), "fielding": defense_rating_base + 6},
		{"pos": "LF", "name": "좌익수", "world": Vector3(-42.0, 0.0, -76.0), "fielding": defense_rating_base},
		{"pos": "CF", "name": "중견수", "world": Vector3(0.0, 0.0, -88.0), "fielding": defense_rating_base + 5},
		{"pos": "RF", "name": "우익수", "world": Vector3(42.0, 0.0, -76.0), "fielding": defense_rating_base},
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
	var fence_dist: float = GameConfig.get_fence_distance_m(spray_deg)
	var fence_height: float = GameConfig.FENCE_HEIGHT_M

	var is_grounder_initial: bool = float(batted["launch_angle_deg"]) < 8.0

	for _step: int in range(160):
		t += dt
		if not landed:
			# 공기 저항 + 중력 + 뜬공 백스핀 양력(마그누스 효과)
			var speed: float = vel.length()
			var drag_accel: Vector3 = -vel * (DRAG_COEFF * speed * 0.14)
			var lift_y: float = BACKSPIN_LIFT_MPS2 if float(batted["launch_angle_deg"]) >= 16.0 else 0.0
			vel += (Vector3(0.0, -GRAVITY_MPS2 + lift_y, 0.0) + drag_accel) * dt
			pos += vel * dt

			var radial_dist: float = Vector2(pos.x, pos.z).length()
			if radial_dist >= fence_dist:
				if pos.y >= fence_height:
					is_home_run = true
				else:
					# 펜스 상단/벽면 직격 후 리바운드
					var normal_2d: Vector2 = -Vector2(pos.x, pos.z).normalized()
					pos.x = -normal_2d.x * (fence_dist - 0.5)
					pos.z = -normal_2d.y * (fence_dist - 0.5)
					vel.x = normal_2d.x * absf(vel.x) * 0.35
					vel.z = normal_2d.y * absf(vel.z) * 0.35
					vel.y = minf(vel.y, 1.5)

			if pos.y <= 0.08:
				pos.y = 0.08
				landed = true
				first_landing_pos = pos
				first_landing_time = t
				vel.y = maxf(absf(vel.y) * 0.32, 0.0)
				vel.x *= 0.72
				vel.z *= 0.72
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
				var decel: float = 6.2 * dt
				var new_speed: float = maxf(hspeed - decel, 0.0)
				vel = horiz_vel.normalized() * new_speed
				pos += vel * dt
				var radial_dist2: float = Vector2(pos.x, pos.z).length()
				if radial_dist2 >= fence_dist - 0.6 and not is_home_run:
					var n2: Vector2 = -Vector2(pos.x, pos.z).normalized()
					pos.x = -n2.x * (fence_dist - 0.8)
					pos.z = -n2.y * (fence_dist - 0.8)
					vel = Vector3(n2.x * 2.0, 0.0, n2.y * 2.0)
					break

		points.append(pos)
		times.append(t)
		if is_home_run and Vector2(pos.x, pos.z).length() >= fence_dist + 16.0:
			break
		if landed and (t - first_landing_time) >= 1.85:
			break

	var final_dist_m: float = Vector2(first_landing_pos.x, first_landing_pos.z).length()
	if is_home_run:
		var hr_dist: float = Vector2(pos.x, pos.z).length()
		return {
			"result_code": "HOME_RUN",
			"result_label": "홈런!",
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

	# 담당 야수 탐색: 비행 타구는 첫 낙하지점 기준, 땅볼은 내야 통과 지점/정지 지점 기준
	var intercept_point: Vector3 = first_landing_pos
	var intercept_time: float = first_landing_time
	if is_grounder_initial:
		# 땅볼은 내야 반경(약 32~42m) 통과 시점 또는 정지 지점 기준
		var chosen_idx: int = points.size() - 1
		for idx: int in range(1, points.size()):
			var d: float = Vector2(points[idx].x, points[idx].z).length()
			if d >= 28.0:
				chosen_idx = idx
				break
		intercept_point = points[chosen_idx]
		intercept_time = times[chosen_idx]

	var best_fielder: Dictionary = fielders[0]
	var best_dist: float = 9999.0
	for f: Dictionary in fielders:
		var fpos: Vector3 = f["world"] as Vector3
		var d: float = Vector2(fpos.x - intercept_point.x, fpos.z - intercept_point.z).length()
		if d < best_dist:
			best_dist = d
			best_fielder = f

	var f_rating: float = clampf(float(best_fielder.get("fielding", 70)), 1.0, 100.0)
	var f_speed_mps: float = lerpf(5.6, 8.2, f_rating / 100.0)
	var f_reach_m: float = f_speed_mps * maxf(intercept_time - 0.22, 0.15) + lerpf(1.4, 3.0, f_rating / 100.0)
	var can_reach: bool = best_dist <= f_reach_m

	# 담당 야수 수비력 기반 실책 확률 (수비력 50 -> ~7.5%, 75 -> ~3.2%, 95 -> ~0.9%; 강습 타구 시 가중)
	var ev_pressure: float = clampf((ev_kmh - 125.0) / 55.0, 0.0, 1.0)
	var error_prob: float = clampf(lerpf(0.11, 0.008, f_rating / 100.0) * (1.0 + ev_pressure * 0.65), 0.005, 0.18)

	var fielder_pos_code: String = String(best_fielder["pos"])
	var fielder_name: String = String(best_fielder["name"])

	# 포구 가능 시 아웃 vs 치명적 실책 판정
	if can_reach:
		if rng.randf() < error_prob:
			return {
				"result_code": "ERROR",
				"result_label": "치명적 실책!",
				"bases_gained": 1,
				"is_out": false,
				"is_error": true,
				"distance_m": final_dist_m,
				"hang_time_sec": first_landing_time,
				"fielder_pos": fielder_pos_code,
				"fielder_name": fielder_name,
				"fielder_target": Vector3(intercept_point.x, 0.0, intercept_point.z),
				"trajectory_points": points,
				"trajectory_times": times,
				"play_by_play": "%s(%s) 포구 실책! 공을 뒤로 빠뜨리며 타자가 1루에 살아나갑니다!" % [fielder_name, fielder_pos_code],
			}

		var out_code: String = "FLY_OUT"
		var out_label: String = "뜬공 아웃"
		var pbp: String = "%s 정면으로 향하는 뜬공, 안정적으로 잡아냅니다. (비거리 %.1f m)" % [fielder_name, final_dist_m]
		if is_grounder_initial:
			# 번트/느린 땅볼 + 빠른 주자의 내야 안타 체크
			var batter_speed: float = clampf(float(batter.speed) / 100.0, 0.0, 1.0)
			var infield_hit_chance: float = 0.0
			if ev_kmh < 95.0 and best_dist > 7.0:
				infield_hit_chance = lerpf(0.05, 0.34, batter_speed)
			if rng.randf() < infield_hit_chance:
				return {
					"result_code": "SINGLE",
					"result_label": "내야 안타!",
					"bases_gained": 1,
					"is_out": false,
					"is_error": false,
					"distance_m": final_dist_m,
					"hang_time_sec": first_landing_time,
					"fielder_pos": fielder_pos_code,
					"fielder_name": fielder_name,
					"fielder_target": Vector3(intercept_point.x, 0.0, intercept_point.z),
					"trajectory_points": points,
					"trajectory_times": times,
					"play_by_play": "%s가 전력으로 송구했으나 타자의 빠른 발이 먼저 1루를 밟습니다! 내야 안타!" % fielder_name,
				}
			out_code = "GROUND_OUT"
			out_label = "땅볼 아웃"
			pbp = "%s 땅볼 타구, 침착하게 1루로 송구하여 아웃 처리합니다." % fielder_name
		elif float(batted["launch_angle_deg"]) < 18.0:
			out_code = "LINE_OUT"
			out_label = "직선타 아웃"
			pbp = "강하게 맞은 타구가 %s의 글러브로 빨려 들어갑니다! 직선타 아웃!" % fielder_name

		# 아웃 시 포구 시점까지만 궤적 절단
		var cut_points: Array[Vector3] = []
		var cut_times: Array[float] = []
		for i: int in range(points.size()):
			cut_points.append(points[i])
			cut_times.append(times[i])
			if times[i] >= intercept_time:
				break
		return {
			"result_code": out_code,
			"result_label": out_label,
			"bases_gained": 0,
			"is_out": true,
			"is_error": false,
			"distance_m": final_dist_m,
			"hang_time_sec": first_landing_time,
			"fielder_pos": fielder_pos_code,
			"fielder_name": fielder_name,
			"fielder_target": Vector3(intercept_point.x, 0.0, intercept_point.z),
			"trajectory_points": cut_points,
			"trajectory_times": cut_times,
			"play_by_play": pbp,
		}

	# 안타 등급 산정 (단타 / 2루타 / 3루타)
	var final_pos: Vector3 = points[points.size() - 1]
	var total_reach_dist: float = Vector2(final_pos.x, final_pos.z).length()
	var batter_spd: float = clampf(float(batter.speed) / 100.0, 0.0, 1.0)
	var hit_code: String = "SINGLE"
	var hit_label: String = "안타!"
	var bases: int = 1
	var hit_pbp: String = "%s 쪽을 꿰뚫는 깔끔한 안타! (타구속도 %.1f km/h)" % [fielder_name, ev_kmh]

	if total_reach_dist >= 92.0 and best_dist >= 16.0 and batter_spd >= 0.72 and rng.randf() < 0.35:
		hit_code = "TRIPLE"
		hit_label = "3루타!"
		bases = 3
		hit_pbp = "외야 깊숙한 곳을 가르는 장타! 타자가 3루까지 질주합니다! (비거리 %.1f m)" % total_reach_dist
	elif total_reach_dist >= 76.0 and best_dist >= 11.5:
		hit_code = "DOUBLE"
		hit_label = "2루타!"
		bases = 2
		hit_pbp = "외야 갭을 가르는 큼지막한 2루타! (타구속도 %.1f km/h, 비거리 %.1f m)" % [ev_kmh, total_reach_dist]

	return {
		"result_code": hit_code,
		"result_label": hit_label,
		"bases_gained": bases,
		"is_out": false,
		"is_error": false,
		"distance_m": total_reach_dist,
		"hang_time_sec": first_landing_time,
		"fielder_pos": fielder_pos_code,
		"fielder_name": fielder_name,
		"fielder_target": Vector3(final_pos.x, 0.0, final_pos.z),
		"trajectory_points": points,
		"trajectory_times": times,
		"play_by_play": hit_pbp,
	}
