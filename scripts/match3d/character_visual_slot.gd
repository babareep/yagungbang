class_name CharacterVisualSlot
extends Node3D
## 외부 .glb/.gltf 캐릭터 모델 교체 슬롯 + 업그레이드된 하이디테일 로우폴리 KBO 선수 마네킹.
## 게임 로직은 절대 내부 메시 노드에 직접 접근하지 않고, 이 슬롯의 공개 API만 사용한다.

enum CharacterRole {
	PITCHER,
	BATTER,
	CATCHER,
	UMPIRE,
}

@export var custom_model_scene: PackedScene = null
@export var role: CharacterRole = CharacterRole.PITCHER
@export var jersey_primary_color: Color = Color(0.12, 0.30, 0.68, 1.0)
@export var jersey_accent_color: Color = Color(0.95, 0.95, 0.97, 1.0)
@export var is_left_handed: bool = false
@export var jersey_number: int = 17

var _visual_root: Node3D = null
var _external_anim_player: AnimationPlayer = null
var _release_socket: Marker3D = null
var _bat_socket: Marker3D = null

# 마네킹 관절 (슬롯 내부 구현 전용)
var _torso_pivot: Node3D = null
var _throwing_arm_pivot: Node3D = null
var _glove_arm_pivot: Node3D = null
var _bat_pivot: Node3D = null
var _stride_leg_pivot: Node3D = null
var _active_tween: Tween = null
var _idle_time: float = 0.0
var _is_idling: bool = true


func _ready() -> void:
	rebuild_visual()


func _process(delta: float) -> void:
	# 자연스러운 미세 호흡/스탠스 리듬 모션
	if _is_idling and _torso_pivot != null and custom_model_scene == null:
		_idle_time += delta
		_torso_pivot.position.y = (0.48 if role == CharacterRole.CATCHER else 0.86) + sin(_idle_time * 2.4) * 0.014
		if role == CharacterRole.BATTER and _bat_pivot != null:
			var side_sign: float = -1.0 if is_left_handed else 1.0
			_bat_pivot.rotation_degrees.z = sin(_idle_time * 3.1) * 3.5 * side_sign


func configure(new_role: CharacterRole, primary: Color, accent: Color, left_handed: bool = false, number: int = 17) -> void:
	role = new_role
	jersey_primary_color = primary
	jersey_accent_color = accent
	is_left_handed = left_handed
	jersey_number = number
	if is_inside_tree():
		rebuild_visual()


func set_custom_model(scene_res: PackedScene) -> void:
	custom_model_scene = scene_res
	if is_inside_tree():
		rebuild_visual()


func rebuild_visual() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	for child: Node in get_children():
		child.queue_free()

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	if custom_model_scene != null:
		_mount_external_model()
	else:
		_build_upgraded_mannequin()

	play_idle()


func _mount_external_model() -> void:
	var instance: Node = custom_model_scene.instantiate()
	_visual_root.add_child(instance)
	_external_anim_player = _find_animation_player(instance)
	_release_socket = instance.find_child("ReleasePoint", true, false) as Marker3D
	_bat_socket = instance.find_child("BatPoint", true, false) as Marker3D
	if _release_socket == null:
		_release_socket = Marker3D.new()
		_release_socket.name = "ReleasePoint"
		_release_socket.position = Vector3(-0.35 if is_left_handed else 0.35, 1.85, 0.6)
		_visual_root.add_child(_release_socket)
	if _bat_socket == null:
		_bat_socket = Marker3D.new()
		_bat_socket.name = "BatPoint"
		_bat_socket.position = Vector3(0.0, 0.92, 0.0)
		_visual_root.add_child(_bat_socket)


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child: Node in node.get_children():
		var found: AnimationPlayer = _find_animation_player(child)
		if found != null:
			return found
	return null


func _make_mat(col: Color, roughness: float = 0.62, metallic: float = 0.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _add_box(parent: Node3D, size_v: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size_v
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, top_r: float, bot_r: float, h: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _build_upgraded_mannequin() -> void:
	var mat_jersey: StandardMaterial3D = _make_mat(jersey_primary_color, 0.52)
	var mat_trim: StandardMaterial3D = _make_mat(jersey_accent_color, 0.45)
	var mat_pants: StandardMaterial3D = _make_mat(Color(0.94, 0.94, 0.96, 1.0), 0.68)
	var mat_undershirt: StandardMaterial3D = _make_mat(jersey_primary_color.darkened(0.45), 0.7)
	var mat_skin: StandardMaterial3D = _make_mat(Color(0.91, 0.74, 0.60, 1.0), 0.65)
	var mat_cap: StandardMaterial3D = _make_mat(jersey_primary_color.darkened(0.20), 0.42)
	var mat_belt: StandardMaterial3D = _make_mat(Color(0.10, 0.10, 0.12, 1.0), 0.35, 0.2)
	var mat_buckle: StandardMaterial3D = _make_mat(Color(0.84, 0.86, 0.90, 1.0), 0.25, 0.85)
	var mat_leather: StandardMaterial3D = _make_mat(Color(0.52, 0.27, 0.11, 1.0), 0.60)
	var mat_bat: StandardMaterial3D = _make_mat(Color(0.84, 0.65, 0.38, 1.0), 0.30)
	var mat_grip: StandardMaterial3D = _make_mat(Color(0.14, 0.14, 0.16, 1.0), 0.85)
	var mat_cleat: StandardMaterial3D = _make_mat(Color(0.12, 0.13, 0.16, 1.0), 0.45)
	var mat_helmet: StandardMaterial3D = _make_mat(jersey_primary_color.darkened(0.12), 0.22, 0.15)

	# --- 1. 하체 (허벅지 + 양말 + 스파이크 분리 구조) ---
	for leg_idx: int in [-1, 1]:
		var leg_holder: Node3D = Node3D.new()
		if leg_idx == 1:
			_stride_leg_pivot = Node3D.new()
			_stride_leg_pivot.position = Vector3(0.14, 0.82, 0.0)
			_visual_root.add_child(_stride_leg_pivot)
			leg_holder = _stride_leg_pivot
			# 피벗 기준 로컬 오프셋
			_add_cyl(leg_holder, 0.115, 0.095, 0.42, Vector3(0.0, -0.21, 0.0), mat_pants)
			_add_cyl(leg_holder, 0.090, 0.072, 0.34, Vector3(0.0, -0.57, 0.0), mat_jersey)
			_add_box(leg_holder, Vector3(0.13, 0.09, 0.26), Vector3(0.0, -0.77, 0.05), mat_cleat)
			_add_box(leg_holder, Vector3(0.135, 0.025, 0.18), Vector3(0.0, -0.75, 0.02), mat_trim)
		else:
			_add_cyl(_visual_root, 0.115, 0.095, 0.42, Vector3(-0.14, 0.61, 0.0), mat_pants)
			_add_cyl(_visual_root, 0.090, 0.072, 0.34, Vector3(-0.14, 0.25, 0.0), mat_jersey)
			_add_box(_visual_root, Vector3(0.13, 0.09, 0.26), Vector3(-0.14, 0.05, 0.05), mat_cleat)
			_add_box(_visual_root, Vector3(0.135, 0.025, 0.18), Vector3(-0.14, 0.07, 0.02), mat_trim)

	# --- 2. 상체 피벗 (테이퍼드 흉곽 + 벨트 + 어깨 래글런 + 등번호) ---
	_torso_pivot = Node3D.new()
	_torso_pivot.position = Vector3(0.0, 0.86, 0.0)
	_visual_root.add_child(_torso_pivot)

	# 골반 & 벨트 & 버클
	_add_box(_torso_pivot, Vector3(0.38, 0.14, 0.24), Vector3(0.0, 0.04, 0.0), mat_pants)
	_add_box(_torso_pivot, Vector3(0.40, 0.055, 0.255), Vector3(0.0, 0.10, 0.0), mat_belt)
	_add_box(_torso_pivot, Vector3(0.08, 0.06, 0.03), Vector3(0.0, 0.10, 0.13), mat_buckle)

	# 허리 ~ 가슴 흉곽
	_add_box(_torso_pivot, Vector3(0.40, 0.28, 0.24), Vector3(0.0, 0.24, 0.0), mat_jersey)
	_add_box(_torso_pivot, Vector3(0.49, 0.28, 0.27), Vector3(0.0, 0.45, 0.0), mat_jersey)
	# 유니폼 중앙 버튼 라인 + 가슴 파이핑
	_add_box(_torso_pivot, Vector3(0.04, 0.42, 0.02), Vector3(0.0, 0.35, 0.135), mat_trim)
	_add_box(_torso_pivot, Vector3(0.51, 0.05, 0.28), Vector3(0.0, 0.56, 0.0), mat_trim)

	# 등번호 Label3D (투수 시점/타자 시점 양쪽 시인성 확보)
	var num_lbl: Label3D = Label3D.new()
	num_lbl.text = str(jersey_number)
	num_lbl.font_size = 72
	num_lbl.pixel_size = 0.0042
	num_lbl.position = Vector3(0.0, 0.40, -0.142)
	num_lbl.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	num_lbl.modulate = jersey_accent_color
	num_lbl.outline_size = 6
	_torso_pivot.add_child(num_lbl)

	# 목 & 머리
	_add_cyl(_torso_pivot, 0.075, 0.085, 0.12, Vector3(0.0, 0.63, 0.0), mat_skin)
	var head: MeshInstance3D = MeshInstance3D.new()
	var head_mesh: SphereMesh = SphereMesh.new()
	head_mesh.radius = 0.145
	head_mesh.height = 0.31
	head.mesh = head_mesh
	head.material_override = mat_skin
	head.position = Vector3(0.0, 0.78, 0.0)
	_torso_pivot.add_child(head)

	# 모자 또는 타자 헬멧(귀보호대/C-플랩)
	var cap_mat_use: Material = mat_helmet if role == CharacterRole.BATTER else mat_cap
	var cap: MeshInstance3D = MeshInstance3D.new()
	var cap_mesh: SphereMesh = SphereMesh.new()
	cap_mesh.radius = 0.162
	cap_mesh.height = 0.19
	cap.mesh = cap_mesh
	cap.material_override = cap_mat_use
	cap.position = Vector3(0.0, 0.85, 0.0)
	_torso_pivot.add_child(cap)
	_add_box(_torso_pivot, Vector3(0.18, 0.028, 0.16), Vector3(0.0, 0.83, 0.145), cap_mat_use, Vector3(8.0, 0.0, 0.0))

	var side_sign: float = -1.0 if is_left_handed else 1.0
	if role == CharacterRole.BATTER:
		# 투수를 향한 쪽 귀 보호대 + 턱 가드(C-Flap)
		_add_box(_torso_pivot, Vector3(0.05, 0.16, 0.16), Vector3(-0.145 * side_sign, 0.77, -0.01), mat_helmet)
		_add_box(_torso_pivot, Vector3(0.04, 0.08, 0.12), Vector3(-0.14 * side_sign, 0.71, 0.09), mat_helmet)

	# --- 3. 역할별 양팔 / 글러브 / 배트 / 포수 장비 ---
	if role == CharacterRole.PITCHER:
		# 투구 팔 (어깨 소매 + 전완 + 손)
		_throwing_arm_pivot = Node3D.new()
		_throwing_arm_pivot.position = Vector3(-0.30 * side_sign, 0.52, 0.0)
		_torso_pivot.add_child(_throwing_arm_pivot)
		_add_cyl(_throwing_arm_pivot, 0.085, 0.075, 0.24, Vector3(0.0, -0.10, 0.0), mat_jersey)
		_add_cyl(_throwing_arm_pivot, 0.068, 0.055, 0.32, Vector3(0.0, -0.34, 0.0), mat_undershirt)
		var hand_p: MeshInstance3D = MeshInstance3D.new()
		var hm: SphereMesh = SphereMesh.new()
		hm.radius = 0.06
		hm.height = 0.12
		hand_p.mesh = hm
		hand_p.material_override = mat_skin
		hand_p.position = Vector3(0.0, -0.52, 0.0)
		_throwing_arm_pivot.add_child(hand_p)

		# 글러브 팔
		_glove_arm_pivot = Node3D.new()
		_glove_arm_pivot.position = Vector3(0.30 * side_sign, 0.52, 0.0)
		_torso_pivot.add_child(_glove_arm_pivot)
		_add_cyl(_glove_arm_pivot, 0.085, 0.072, 0.24, Vector3(0.0, -0.10, 0.04), mat_jersey, Vector3(-30.0, 0.0, 0.0))
		_add_cyl(_glove_arm_pivot, 0.066, 0.055, 0.28, Vector3(0.0, -0.25, 0.20), mat_undershirt, Vector3(-75.0, 0.0, 0.0))
		var glove: MeshInstance3D = MeshInstance3D.new()
		var gm: SphereMesh = SphereMesh.new()
		gm.radius = 0.115
		gm.height = 0.22
		glove.mesh = gm
		glove.material_override = mat_leather
		glove.position = Vector3(0.0, -0.28, 0.36)
		_glove_arm_pivot.add_child(glove)

		_release_socket = Marker3D.new()
		_release_socket.name = "ReleasePoint"
		_release_socket.position = Vector3(-0.32 * side_sign, 1.88, 0.78)
		_visual_root.add_child(_release_socket)

	elif role == CharacterRole.BATTER:
		_bat_pivot = Node3D.new()
		_bat_pivot.position = Vector3(0.0, 0.46, 0.10)
		_torso_pivot.add_child(_bat_pivot)

		# 양팔 (배트 쥔 스윙 자세)
		_add_cyl(_bat_pivot, 0.078, 0.065, 0.30, Vector3(0.24 * side_sign, 0.02, 0.18), mat_jersey, Vector3(-68.0, 0.0, 22.0 * side_sign))
		_add_cyl(_bat_pivot, 0.062, 0.052, 0.26, Vector3(0.18 * side_sign, -0.04, 0.26), mat_undershirt, Vector3(-78.0, 0.0, -18.0 * side_sign))

		# 알루미늄/우드 배트 (배럴 + 테이핑 + 노브)
		_add_cyl(_bat_pivot, 0.038, 0.022, 0.62, Vector3(0.26 * side_sign, 0.42, 0.32), mat_bat, Vector3(12.0, 0.0, -24.0 * side_sign))
		_add_cyl(_bat_pivot, 0.022, 0.018, 0.28, Vector3(0.17 * side_sign, 0.04, 0.26), mat_grip, Vector3(12.0, 0.0, -24.0 * side_sign))

		_bat_socket = Marker3D.new()
		_bat_socket.name = "BatPoint"
		_bat_socket.position = Vector3(0.65 * side_sign, 0.92, 0.0)
		_visual_root.add_child(_bat_socket)

	elif role == CharacterRole.UMPIRE:
		# 주심 (검은 심판복 + 마스크 + 볼 주머니)
		var mat_ump: StandardMaterial3D = _make_mat(Color(0.11, 0.12, 0.15, 1.0), 0.72)
		_torso_pivot.position = Vector3(0.0, 0.76, 0.0)
		_add_box(_torso_pivot, Vector3(0.50, 0.54, 0.28), Vector3(0.0, 0.32, 0.0), mat_ump)
		_add_box(_torso_pivot, Vector3(0.24, 0.26, 0.06), Vector3(0.0, 0.78, -0.17), mat_belt)
		_add_cyl(_torso_pivot, 0.075, 0.062, 0.42, Vector3(-0.30, 0.28, -0.08), mat_ump, Vector3(28.0, 0.0, 0.0))
		_add_cyl(_torso_pivot, 0.075, 0.062, 0.42, Vector3(0.30, 0.28, -0.08), mat_ump, Vector3(28.0, 0.0, 0.0))
	else:
		# 포수 (앉은 자세 + 흉부 프로텍터 + 레그가드 + 마스크 + 미트)
		_torso_pivot.position = Vector3(0.0, 0.48, 0.0)
		_add_box(_torso_pivot, Vector3(0.50, 0.56, 0.11), Vector3(0.0, 0.32, -0.17), _make_mat(jersey_primary_color.darkened(0.3), 0.45))
		_add_box(_torso_pivot, Vector3(0.32, 0.34, 0.05), Vector3(0.0, 0.36, -0.22), mat_trim)
		# 철망 마스크
		_add_box(_torso_pivot, Vector3(0.24, 0.26, 0.06), Vector3(0.0, 0.78, -0.17), mat_belt)
		# 미트
		var mitt: MeshInstance3D = MeshInstance3D.new()
		var mm: SphereMesh = SphereMesh.new()
		mm.radius = 0.15
		mm.height = 0.28
		mitt.mesh = mm
		mitt.material_override = mat_leather
		mitt.position = Vector3(-0.18, 0.36, -0.44)
		_torso_pivot.add_child(mitt)


func get_release_world_position() -> Vector3:
	if _release_socket != null and _release_socket.is_inside_tree():
		return _release_socket.global_position
	return global_position + Vector3(0.25, 1.85, 0.65)


func get_bat_contact_world_position() -> Vector3:
	if _bat_socket != null and _bat_socket.is_inside_tree():
		return _bat_socket.global_position
	return global_position + Vector3(0.6, 0.90, 0.0)


func play_idle() -> void:
	_is_idling = true
	if _external_anim_player != null and _external_anim_player.has_animation("idle"):
		_external_anim_player.play("idle")
		return
	if _torso_pivot == null:
		return
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_torso_pivot.rotation_degrees = Vector3.ZERO
	if _throwing_arm_pivot != null:
		_throwing_arm_pivot.rotation_degrees = Vector3(15.0, 0.0, 0.0)
	if _glove_arm_pivot != null:
		_glove_arm_pivot.rotation_degrees = Vector3.ZERO
	if _stride_leg_pivot != null:
		_stride_leg_pivot.rotation_degrees = Vector3.ZERO
	if _bat_pivot != null:
		var side_sign: float = -1.0 if is_left_handed else 1.0
		_bat_pivot.rotation_degrees = Vector3(0.0, -35.0 * side_sign, 0.0)


func play_pitch_windup(duration_sec: float = 0.55) -> void:
	_is_idling = false
	if _external_anim_player != null and _external_anim_player.has_animation("windup"):
		_external_anim_player.play("windup")
		return
	if _torso_pivot == null or _throwing_arm_pivot == null:
		return
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(_stride_leg_pivot, "rotation_degrees:x", -72.0, duration_sec * 0.65).set_trans(Tween.TRANS_SINE)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", -38.0 if not is_left_handed else 38.0, duration_sec * 0.65)
	_active_tween.tween_property(_throwing_arm_pivot, "rotation_degrees:x", 140.0, duration_sec * 0.85)
	if _glove_arm_pivot != null:
		_active_tween.tween_property(_glove_arm_pivot, "rotation_degrees:x", -35.0, duration_sec * 0.65)


func play_pitch_release() -> void:
	_is_idling = false
	if _external_anim_player != null and _external_anim_player.has_animation("release"):
		_external_anim_player.play("release")
		return
	if _torso_pivot == null or _throwing_arm_pivot == null:
		return
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(_stride_leg_pivot, "rotation_degrees:x", 22.0, 0.14).set_trans(Tween.TRANS_QUAD)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", 42.0 if not is_left_handed else -42.0, 0.16)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:x", 20.0, 0.16)
	_active_tween.tween_property(_throwing_arm_pivot, "rotation_degrees:x", -98.0, 0.15).set_trans(Tween.TRANS_EXPO)
	if _glove_arm_pivot != null:
		_active_tween.tween_property(_glove_arm_pivot, "rotation_degrees:x", 28.0, 0.15)


func play_bat_swing(swing_mode: String = "CONTACT") -> void:
	_is_idling = false
	if _external_anim_player != null:
		var anim_name: String = "bunt" if swing_mode == "BUNT" else "swing"
		if _external_anim_player.has_animation(anim_name):
			_external_anim_player.play(anim_name)
			return
	if _torso_pivot == null or _bat_pivot == null:
		return
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	var side_sign: float = -1.0 if is_left_handed else 1.0
	if swing_mode == "BUNT":
		_active_tween = create_tween().set_parallel(true)
		_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", 20.0 * side_sign, 0.10)
		_active_tween.tween_property(_bat_pivot, "rotation_degrees", Vector3(65.0, 15.0 * side_sign, 0.0), 0.10)
		return

	var swing_time: float = 0.14 if swing_mode == "POWER" else 0.12
	var end_yaw: float = 132.0 * side_sign if swing_mode == "POWER" else 112.0 * side_sign
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", 56.0 * side_sign, swing_time).set_trans(Tween.TRANS_EXPO)
	_active_tween.tween_property(_bat_pivot, "rotation_degrees:y", end_yaw, swing_time).set_trans(Tween.TRANS_EXPO)
