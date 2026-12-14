class_name MatchCameraRig
extends Node3D
## 3D 인게임 시점 전환 리그 (타자 시점 / 투수 시점 / 타격 후 구장 전체 하이앵글 광각 뷰).

enum CameraMode {
	BATTER_VIEW,
	PITCHER_VIEW,
	WIDE_FIELD_TRACKING,
}

var camera: Camera3D = null
var current_mode: CameraMode = CameraMode.BATTER_VIEW
var _cam_tween: Tween = null
var _target_look_at: Vector3 = Vector3(0.0, 0.95, -18.44)
var _is_tracking_ball: bool = false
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
	set_camera_mode(CameraMode.BATTER_VIEW, 0.0)


func set_camera_mode(mode: CameraMode, transition_sec: float = 0.45) -> void:
	current_mode = mode
	_is_tracking_ball = (mode == CameraMode.WIDE_FIELD_TRACKING)

	var dst_pos: Vector3 = Vector3.ZERO
	var dst_look: Vector3 = Vector3.ZERO
	var dst_fov: float = 50.0

	match mode:
		CameraMode.BATTER_VIEW:
			# 포수 뒤에서 스트라이크 존과 투수를 정면으로 응시하는 정통 타격 시점
			dst_pos = Vector3(0.0, 1.44, 3.35)
			dst_look = Vector3(0.0, 1.02, -18.44)
			dst_fov = 42.0
		CameraMode.PITCHER_VIEW:
			# 레퍼런스 이미지 스타일: 투수가 우측 전경에 크게 보이고 홈플레이트·포수·주심·타자를 정면 응시하는 숄더뷰
			dst_pos = Vector3(1.16, 1.54, -21.25)
			dst_look = Vector3(-0.24, 0.96, 0.0)
			dst_fov = 38.0
		CameraMode.WIDE_FIELD_TRACKING:
			# 레퍼런스 이미지 스타일: 홈플레이트~내야~외야~전광판이 대칭으로 한눈에 보이는 하이앵글 광각 뷰
			dst_pos = Vector3(0.0, 31.0, 23.0)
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


## 광각 뷰 유지 상태에서 타구 방향에 따라 살짝 패닝하여 시인성을 높인다.
func gently_pan_toward_ball(ball_world_pos: Vector3, delta: float) -> void:
	if not _is_tracking_ball or camera == null:
		return
	if _cam_tween != null and _cam_tween.is_running():
		return
	var desired_look: Vector3 = Vector3(
		clampf(ball_world_pos.x * 0.25, -24.0, 24.0),
		0.0,
		clampf(lerpf(-56.0, ball_world_pos.z * 0.65, 0.35), -88.0, -32.0)
	)
	_target_look_at = _target_look_at.lerp(desired_look, clampf(delta * 3.5, 0.0, 1.0))
	camera.look_at(_target_look_at, Vector3.UP)
