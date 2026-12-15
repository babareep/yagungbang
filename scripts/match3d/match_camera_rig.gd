class_name MatchCameraRig
extends Node3D
## 3D 인게임 시점 전환 리그 (타자 시점 / 투수 시점 / 타격 후 구장 전체 하이앵글 광각 뷰).

enum CameraMode {
	BATTER_VIEW,
	PITCHER_VIEW,
	WIDE_FIELD_TRACKING,
}

var left_pitcher: bool = false
const BATTER_FOV: float = 27.0
const PITCHER_FOV: float = 6.4

var camera: Camera3D = null
var fx: MatchFx = null
var current_mode: CameraMode = CameraMode.BATTER_VIEW
var _cam_tween: Tween = null
var _target_look_at: Vector3 = Vector3(0.0, 0.95, -18.44)
var _is_tracking_ball: bool = false
var _linger: float = 0.0
var _shake_timer: float = 0.0
var _shake_duration: float = 0.0
var _shake_intensity: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "MainCamera3D"
	camera.near = 0.1
	camera.far = 450.0
	add_child(camera)
	camera.current = true
	fx = MatchFx.new()
	add_child(fx)
	set_camera_mode(CameraMode.BATTER_VIEW, 0.0)


## 경기 외 화면(헬스장 등)용 고정 시점
func set_fixed_view(pos: Vector3, look: Vector3, fov: float) -> void:
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_is_tracking_ball = false
	_target_look_at = look
	camera.global_transform = Transform3D(Basis.IDENTITY, pos).looking_at(look, Vector3.UP)
	camera.fov = fov


func set_camera_mode(mode: CameraMode, transition_sec: float = 0.45) -> void:
	current_mode = mode
	_is_tracking_ball = (mode == CameraMode.WIDE_FIELD_TRACKING)
	if _is_tracking_ball and transition_sec < 0.0: # 지금 자리에서 공을 따라 부드럽게 빠져나간다
		if _cam_tween != null and _cam_tween.is_valid():
			_cam_tween.kill()
		return

	var dst_pos: Vector3 = Vector3.ZERO
	var dst_look: Vector3 = Vector3.ZERO
	var dst_fov: float = 50.0

	match mode:
		CameraMode.BATTER_VIEW:
			# 포수 뒤에서 스트라이크 존과 투수를 정면으로 응시하는 정통 타격 시점
			dst_pos = Vector3(0.0, 1.50, 4.0)
			dst_look = Vector3(0.0, -0.2, -18.44) # 조금 숙여서 크게 당긴 존이 화면 안에 들어온다
			dst_fov = BATTER_FOV # 좁게 당겨서 실제 크기 존이 손가락으로 누르기 좋게 크게 보인다
		CameraMode.PITCHER_VIEW:
			# 투구폼 전체가 보이도록 투수 전신을 투구 손 반대쪽에 두고 홈플레이트를 정면으로 본다
			# 멀리서 당겨 찍는 중계 화면이라야 홈플레이트가 크게 보인다
			dst_pos = Vector3(-4.2 if left_pitcher else 4.2, 5.2, -56.0)
			dst_look = Vector3(0.0, 0.82, 0.0)
			dst_fov = PITCHER_FOV
		CameraMode.WIDE_FIELD_TRACKING:
			# 레퍼런스 이미지 스타일: 홈플레이트~내야~외야~전광판이 대칭으로 한눈에 보이는 하이앵글 광각 뷰
			dst_pos = Vector3(0.0, 42.0, 41.0)
			dst_look = Vector3(0.0, 0.5, -52.0)
			dst_fov = 56.0

	var dst_basis: Basis = Transform3D(Basis.IDENTITY, dst_pos).looking_at(dst_look, Vector3.UP).basis
	var dst_xform: Transform3D = Transform3D(dst_basis, dst_pos)
	_target_look_at = dst_look

	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()

	if transition_sec <= 0.01:
		camera.global_transform = dst_xform
		camera.fov = dst_fov
		return

	_cam_tween = create_tween().set_parallel(true)
	_cam_tween.tween_property(camera, "global_transform", dst_xform, transition_sec).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_cam_tween.tween_property(camera, "fov", dst_fov, transition_sec).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if camera == null:
		return
	if _shake_timer > 0.0:
		_shake_timer -= delta
		var ratio: float = clampf(_shake_timer / maxf(_shake_duration, 0.01), 0.0, 1.0)
		var mag: float = _shake_intensity * ratio
		camera.h_offset = _rng.randf_range(-mag, mag)
		camera.v_offset = _rng.randf_range(-mag, mag)
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0


func trigger_shake(intensity: float = 0.08, duration_sec: float = 0.22) -> void:
	_shake_intensity = intensity
	_shake_duration = duration_sec
	_shake_timer = duration_sec


## 화면을 순간적으로 당겼다가 제자리로 돌린다. 시야 전환 중에는 끼어들지 않는다.
func punch_zoom(amount_deg: float, in_sec: float, out_sec: float) -> void:
	if _cam_tween != null and _cam_tween.is_running():
		return
	var base_fov: float = BATTER_FOV
	if current_mode == CameraMode.PITCHER_VIEW:
		base_fov = PITCHER_FOV
		amount_deg *= PITCHER_FOV / 30.0
	_cam_tween = create_tween()
	_cam_tween.tween_property(camera, "fov", base_fov - amount_deg, in_sec).set_trans(Tween.TRANS_SINE)
	_cam_tween.tween_property(camera, "fov", base_fov, out_sec).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 화면에 그릴 공 위치. 화면의 존에 표시된 코스로 정확히 도착하도록 맞춘다.
func get_pitch_view_position(pitch_info: Dictionary, t_norm: float, zone: StrikeZoneWidget) -> Vector3:
	var pos: Vector3 = PitchAndBatPhysics.sample_pitch_position(pitch_info, t_norm)
	if current_mode == CameraMode.WIDE_FIELD_TRACKING:
		return pos
	var from: Vector3 = pitch_info["release_world"] as Vector3
	var to: Vector3 = pitch_info["plate_world"] as Vector3
	var depth: float = (to - camera.global_position).dot(-camera.global_transform.basis.z)
	var to_canvas: Transform2D = zone.get_global_transform_with_canvas()
	var target: Vector2 = pitch_info["actual_zone_norm"] as Vector2
	var seen: Vector3 = camera.project_position(to_canvas * zone.norm_to_local(target), depth)
	var seen_side: Vector3 = camera.project_position(to_canvas * zone.norm_to_local(target + Vector2.RIGHT), depth)
	var ratio: float = seen.distance_to(seen_side) / GameConfig.STRIKE_ZONE_HALF_WIDTH_M
	if current_mode == CameraMode.PITCHER_VIEW:
		ratio *= 0.55 # 투수 쪽에서는 가까운 공이 크게 보여 화면 밖으로 나가지 않게 줄인다
	return from.lerp(seen, t_norm) + (pos - from.lerp(to, t_norm)) * ratio


## 공을 놓는 순간: 짧은 흔들림 + 집중선. speed_kmh가 빠를수록 세다.
func play_release_fx(speed_kmh: float) -> void:
	var power: float = clampf((speed_kmh - 100.0) / 55.0, 0.15, 1.0)
	fx.clear_trail()
	fx.speed_lines(0.35 + power * 0.75)
	trigger_shake(0.05 * power, 0.18)


## 배트에 맞는 순간: 불꽃 + 흔들림 + 당기기. power 0~1
func play_contact_fx(pos: Vector3, power: float) -> void:
	fx.clear_trail()
	fx.impact(pos, power)
	if power >= 0.5:
		fx.speed_lines(power, Color(1.0, 0.9, 0.55))
	trigger_shake(lerpf(0.02, 0.10, power), 0.22)
	punch_zoom(lerpf(1.0, 5.0, power), 0.05, 0.25)


## 광각 뷰 유지 상태에서 타구 방향에 따라 살짝 패닝하여 시인성을 높인다.
## in_hand: 야수가 공을 쥐고 있으면 송구 동작이 보이게 가까이 간다
func gently_pan_toward_ball(ball_pos: Vector3, delta: float, in_hand: bool = false) -> void:
	if not _is_tracking_ball or camera == null:
		return
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	# 던진 직후에는 팔을 끝까지 휘두르는 모습까지 보고 나서 공을 따라간다
	_linger = 0.22 if in_hand else maxf(0.0, _linger - delta)
	if _linger > 0.0 and not in_hand:
		return
	var ground: Vector3 = Vector3(ball_pos.x, 0.0, ball_pos.z).limit_length(112.0)
	var look: Vector3 = Vector3(ground.x * 0.92 + 4.0, minf(ball_pos.y, 40.0) * 0.4, minf(ground.z * 0.94, -15.0))
	var pos: Vector3 = Vector3(look.x * 0.85, 20.0 + look.y * 0.3, look.z + 30.0)
	if in_hand:
		look = Vector3(ball_pos.x, 0.6, ball_pos.z)
		pos = look + Vector3(-ball_pos.x * 0.06, 5.0, 10.5)
	var k: float = 1.0 - exp(-(5.0 if in_hand else 3.2) * delta)
	_target_look_at = _target_look_at.lerp(look, k)
	camera.global_position = camera.global_position.lerp(pos, k)
	camera.look_at(_target_look_at, Vector3.UP)
	camera.fov = lerpf(camera.fov, 46.0, k)