class_name CharacterVisualSlot
extends Node3D
## 외부 .glb/.gltf 캐릭터 모델 교체 슬롯 (CC0 Kenney Mini Characters 기본 탑재 + 프로토타입 폴백).
## 투구폼 5종 / 타격폼 5종에 따라 실제 3D 스켈레톤 포즈·애니메이션·릴리즈 포인트를 제어한다.
## 게임 로직은 절대 내부 메시 노드에 직접 접근하지 않고, 이 슬롯의 공개 API만 사용한다.

enum CharacterRole {
	PITCHER,
	BATTER,
	CATCHER,
	UMPIRE,
}

const DEFAULT_GLB_PATHS: Dictionary = {
	CharacterRole.PITCHER: "res://assets/models/characters/character-male-a.glb",
	CharacterRole.BATTER: "res://assets/models/characters/character-male-b.glb",
	CharacterRole.CATCHER: "res://assets/models/characters/character-male-c.glb",
	CharacterRole.UMPIRE: "res://assets/models/characters/character-male-c.glb",
}
const GLB_SCALE: float = 2.55 # Kenney 모델(~0.67m) -> 실제 선수 신장(~1.71m)

@export var custom_model_scene: PackedScene = null
@export var use_external_glb: bool = true
@export var role: CharacterRole = CharacterRole.PITCHER
@export var jersey_primary_color: Color = Color(0.12, 0.30, 0.68, 1.0)
@export var jersey_accent_color: Color = Color(0.95, 0.95, 0.97, 1.0)
@export var is_left_handed: bool = false
@export var jersey_number: int = 17
@export var pitching_form: PlayerData.PitchingForm = PlayerData.PitchingForm.THREE_QUARTER
@export var batting_form: PlayerData.BattingForm = PlayerData.BattingForm.STANDARD

var _visual_root: Node3D = null
var _glb_holder: Node3D = null
var _external_anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _bone_idx: Dictionary = {} # bone_name -> int
var _bone_rest_rot: Dictionary = {} # bone_name -> Quaternion
var _using_external_glb: bool = false

var _release_socket: Marker3D = null
var _bat_socket: Marker3D = null

# 마네킹 폴백 또는 GLB 부속 장비 피벗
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
	if not _is_idling or _visual_root == null:
		return
	_idle_time += delta
	if _using_external_glb and _glb_holder != null:
		var base_y: float = _get_glb_stance_y_offset()
		_glb_holder.position.y = base_y + sin(_idle_time * 2.5) * 0.012
		if role == CharacterRole.BATTER and _bat_pivot != null:
			var side_sign: float = -1.0 if is_left_handed else 1.0
			_bat_pivot.rotation_degrees.z = sin(_idle_time * 3.0) * 3.5 * side_sign
	elif _torso_pivot != null:
		var base_ty: float = _get_mannequin_torso_y()
		_torso_pivot.position.y = base_ty + sin(_idle_time * 2.4) * 0.014
		if role == CharacterRole.BATTER and _bat_pivot != null:
			var side_sign2: float = -1.0 if is_left_handed else 1.0
			_bat_pivot.rotation_degrees.z = sin(_idle_time * 3.1) * 3.5 * side_sign2


func configure(
	new_role: CharacterRole,
	primary: Color,
	accent: Color,
	left_handed: bool = false,
	number: int = 17,
	p_form: PlayerData.PitchingForm = PlayerData.PitchingForm.THREE_QUARTER,
	b_form: PlayerData.BattingForm = PlayerData.BattingForm.STANDARD
) -> void:
	role = new_role
	jersey_primary_color = primary
	jersey_accent_color = accent
	is_left_handed = left_handed
	jersey_number = number
	pitching_form = p_form
	batting_form = b_form
	if is_inside_tree():
		rebuild_visual()


func set_forms(p_form: PlayerData.PitchingForm, b_form: PlayerData.BattingForm) -> void:
	pitching_form = p_form
	batting_form = b_form
	if is_inside_tree():
		_update_release_socket_for_form()
		play_idle()


func set_custom_model(scene_res: PackedScene) -> void:
	custom_model_scene = scene_res
	if is_inside_tree():
		rebuild_visual()


func is_using_external_glb() -> bool:
	return _using_external_glb


func get_recommended_windup_sec() -> float:
	if pitching_form == PlayerData.PitchingForm.NO_WINDUP:
		return 0.30
	if pitching_form == PlayerData.PitchingForm.UNDERHAND:
		return 0.62
	return 0.54


func rebuild_visual() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	for child: Node in get_children():
		child.queue_free()

	_external_anim_player = null
	_skeleton = null
	_bone_idx.clear()
	_bone_rest_rot.clear()
	_glb_holder = null
	_torso_pivot = null
	_throwing_arm_pivot = null
	_glove_arm_pivot = null
	_bat_pivot = null
	_stride_leg_pivot = null
	_release_socket = null
	_bat_socket = null
	_using_external_glb = false

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	var scene_to_mount: PackedScene = custom_model_scene
	if scene_to_mount == null and use_external_glb:
		var path: String = String(DEFAULT_GLB_PATHS.get(role, ""))
		if not path.is_empty() and ResourceLoader.exists(path):
			scene_to_mount = load(path) as PackedScene

	if scene_to_mount != null:
		_mount_external_model(scene_to_mount)
	else:
		_build_upgraded_mannequin()

	_update_release_socket_for_form()
	play_idle()


func _mount_external_model(scene_res: PackedScene) -> void:
	_using_external_glb = true
	_glb_holder = Node3D.new()
	_glb_holder.name = "GlbModelHolder"
	_visual_root.add_child(_glb_holder)

	var instance: Node = scene_res.instantiate()
	if instance is Node3D:
		(instance as Node3D).scale = Vector3.ONE * GLB_SCALE
	_glb_holder.add_child(instance)

	_external_anim_player = _find_animation_player(instance)
	if _external_anim_player != null:
		_external_anim_player.stop()

	_skeleton = _find_skeleton(instance)
	if _skeleton != null:
		for i: int in range(_skeleton.get_bone_count()):
			var bname: String = _skeleton.get_bone_name(i)
			_bone_idx[bname] = i
			_bone_rest_rot[bname] = _skeleton.get_bone_rest(i).basis.get_rotation_quaternion()

	_apply_team_tint_to_glb(instance)
	_attach_baseball_gear_to_glb()

	_release_socket = instance.find_child("ReleasePoint", true, false) as Marker3D
	_bat_socket = instance.find_child("BatPoint", true, false) as Marker3D
	if _release_socket == null:
		_release_socket = Marker3D.new()
		_release_socket.name = "ReleasePoint"
		_visual_root.add_child(_release_socket)
	if _bat_socket == null:
		var side_sign: float = -1.0 if is_left_handed else 1.0
		_bat_socket = Marker3D.new()
		_bat_socket.name = "BatPoint"
		_bat_socket.position = Vector3(0.65 * side_sign, 0.92, 0.0)
		_visual_root.add_child(_bat_socket)


func _apply_team_tint_to_glb(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.name.to_lower().contains("body"):
			var tint_col: Color = Color(0.18, 0.20, 0.24, 1.0) if role == CharacterRole.UMPIRE else jersey_primary_color.lerp(Color.WHITE, 0.28)
			var src_mat: Material = mi.get_active_material(0)
			if src_mat is StandardMaterial3D:
				var dup: StandardMaterial3D = (src_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				dup.albedo_color = tint_col
				mi.material_override = dup
			else:
				mi.material_override = _make_mat(tint_col, 0.58)
	for child: Node in node.get_children():
		_apply_team_tint_to_glb(child)


func _attach_bone_holder(bone_name: String) -> Node3D:
	if _skeleton != null and _bone_idx.has(bone_name):
		var ba: BoneAttachment3D = BoneAttachment3D.new()
		ba.name = "Attach_" + bone_name
		ba.bone_name = bone_name
		_skeleton.add_child(ba)
		return ba
	return _glb_holder


func _attach_baseball_gear_to_glb() -> void:
	var mat_jersey: StandardMaterial3D = _make_mat(jersey_primary_color, 0.50)
	var mat_trim: StandardMaterial3D = _make_mat(jersey_accent_color, 0.42)
	var mat_cap: StandardMaterial3D = _make_mat(Color(0.12, 0.13, 0.16, 1.0) if role == CharacterRole.UMPIRE else jersey_primary_color.darkened(0.18), 0.36)
	var mat_helmet: StandardMaterial3D = _make_mat(jersey_primary_color.darkened(0.10), 0.22, 0.16)
	var mat_leather: StandardMaterial3D = _make_mat(Color(0.50, 0.25, 0.10, 1.0), 0.58)
	var mat_bat: StandardMaterial3D = _make_mat(Color(0.84, 0.65, 0.38, 1.0), 0.30)
	var mat_grip: StandardMaterial3D = _make_mat(Color(0.14, 0.14, 0.16, 1.0), 0.85)
	var mat_mask: StandardMaterial3D = _make_mat(Color(0.10, 0.11, 0.14, 1.0), 0.35, 0.45)

	var side_sign: float = -1.0 if is_left_handed else 1.0

	# 1. 머리 장비 (모자 / 타자 헬멧 / 포수·심판 마스크) - Kenney 로컬 스케일(1.0 = 2.55m)
	var head_attach: Node3D = _attach_bone_holder("head")
	var cap_mat_use: Material = mat_helmet if role == CharacterRole.BATTER else mat_cap
	var cap: MeshInstance3D = MeshInstance3D.new()
	var cap_mesh: SphereMesh = SphereMesh.new()
	cap_mesh.radius = 0.148
	cap_mesh.height = 0.145
	cap.mesh = cap_mesh
	cap.material_override = cap_mat_use
	cap.position = Vector3(0.0, 0.255, 0.0)
	head_attach.add_child(cap)
	# 모자 챙 (+Z 방향)
	_add_box(head_attach, Vector3(0.16, 0.022, 0.14), Vector3(0.0, 0.235, 0.13), cap_mat_use, Vector3(8.0, 0.0, 0.0))

	if role == CharacterRole.BATTER:
		_add_box(head_attach, Vector3(0.04, 0.12, 0.13), Vector3(-0.135 * side_sign, 0.18, 0.0), mat_helmet)
		_add_box(head_attach, Vector3(0.035, 0.06, 0.10), Vector3(-0.13 * side_sign, 0.13, 0.08), mat_helmet)
	elif role == CharacterRole.CATCHER or role == CharacterRole.UMPIRE:
		_add_box(head_attach, Vector3(0.18, 0.19, 0.04), Vector3(0.0, 0.16, 0.155), mat_mask)

	# 2. 상체 유니폼 트림 + 등번호 + 포수 프로텍터
	var torso_attach: Node3D = _attach_bone_holder("torso")
	if role != CharacterRole.UMPIRE:
		_add_box(torso_attach, Vector3(0.22, 0.16, 0.135), Vector3(0.0, 0.09, 0.0), mat_jersey)
		_add_box(torso_attach, Vector3(0.024, 0.15, 0.015), Vector3(0.0, 0.09, 0.072), mat_trim)
		var num_lbl: Label3D = Label3D.new()
		num_lbl.text = str(jersey_number)
		num_lbl.font_size = 56
		num_lbl.pixel_size = 0.0020
		num_lbl.position = Vector3(0.0, 0.095, -0.078)
		num_lbl.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		num_lbl.modulate = jersey_accent_color
		num_lbl.outline_size = 5
		torso_attach.add_child(num_lbl)
	else:
		_add_box(torso_attach, Vector3(0.23, 0.17, 0.14), Vector3(0.0, 0.09, 0.0), _make_mat(Color(0.10, 0.11, 0.14, 1.0), 0.72))

	if role == CharacterRole.CATCHER:
		_add_box(torso_attach, Vector3(0.24, 0.21, 0.05), Vector3(0.0, 0.08, 0.095), _make_mat(jersey_primary_color.darkened(0.25), 0.45))
		_add_box(torso_attach, Vector3(0.16, 0.13, 0.025), Vector3(0.0, 0.09, 0.125), mat_trim)

	# 3. 역할별 글러브 / 배트 / 미트
	if role == CharacterRole.PITCHER:
		var glove_bone: String = "arm-right" if is_left_handed else "arm-left"
		var glove_attach: Node3D = _attach_bone_holder(glove_bone)
		var glove: MeshInstance3D = MeshInstance3D.new()
		var gm: SphereMesh = SphereMesh.new()
		gm.radius = 0.068
		gm.height = 0.125
		glove.mesh = gm
		glove.material_override = mat_leather
		glove.position = Vector3(0.02 * side_sign, -0.10, 0.04)
		glove_attach.add_child(glove)
	elif role == CharacterRole.BATTER:
		_bat_pivot = Node3D.new()
		_bat_pivot.name = "GlbBatPivot"
		_bat_pivot.position = Vector3(0.0, 0.10, 0.06)
		torso_attach.add_child(_bat_pivot)
		_add_cyl(_bat_pivot, 0.017, 0.010, 0.28, Vector3(0.10 * side_sign, 0.18, 0.11), mat_bat, Vector3(12.0, 0.0, -24.0 * side_sign))
		_add_cyl(_bat_pivot, 0.010, 0.008, 0.12, Vector3(0.065 * side_sign, 0.01, 0.09), mat_grip, Vector3(12.0, 0.0, -24.0 * side_sign))
	elif role == CharacterRole.CATCHER:
		var mitt_attach: Node3D = _attach_bone_holder("arm-left")
		var mitt: MeshInstance3D = MeshInstance3D.new()
		var mm: SphereMesh = SphereMesh.new()
		mm.radius = 0.082
		mm.height = 0.145
		mitt.mesh = mm
		mitt.material_override = mat_leather
		mitt.position = Vector3(0.03, -0.06, 0.14)
		mitt_attach.add_child(mitt)


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child: Node in node.get_children():
		var found: AnimationPlayer = _find_animation_player(child)
		if found != null:
			return found
	return null


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child: Node in node.get_children():
		var found: Skeleton3D = _find_skeleton(child)
		if found != null:
			return found
	return null


func _update_release_socket_for_form() -> void:
	if _release_socket == null:
		return
	var side_sign: float = -1.0 if is_left_handed else 1.0
	match pitching_form:
		PlayerData.PitchingForm.OVERHAND:
			_release_socket.position = Vector3(-0.22 * side_sign, 2.02, 0.78)
		PlayerData.PitchingForm.THREE_QUARTER:
			_release_socket.position = Vector3(-0.34 * side_sign, 1.80, 0.78)
		PlayerData.PitchingForm.SIDEARM:
			_release_socket.position = Vector3(-0.62 * side_sign, 1.30, 0.76)
		PlayerData.PitchingForm.UNDERHAND:
			_release_socket.position = Vector3(-0.52 * side_sign, 0.74, 0.80)
		PlayerData.PitchingForm.NO_WINDUP:
			_release_socket.position = Vector3(-0.30 * side_sign, 1.82, 0.75)


func _get_glb_stance_y_offset() -> float:
	if role == CharacterRole.CATCHER:
		return -0.22
	if role == CharacterRole.BATTER and batting_form == PlayerData.BattingForm.CROUCHED:
		return -0.14
	if role == CharacterRole.PITCHER and pitching_form == PlayerData.PitchingForm.UNDERHAND:
		return -0.08
	return 0.0


func _get_mannequin_torso_y() -> float:
	if role == CharacterRole.CATCHER:
		return 0.48
	if role == CharacterRole.BATTER and batting_form == PlayerData.BattingForm.CROUCHED:
		return 0.72
	return 0.86


func _set_bone_euler_deg(bone_name: String, euler_deg: Vector3) -> void:
	if _skeleton == null or not _bone_idx.has(bone_name):
		return
	var idx: int = int(_bone_idx[bone_name])
	var rest_q: Quaternion = _bone_rest_rot.get(bone_name, Quaternion.IDENTITY) as Quaternion
	var delta_q: Quaternion = Quaternion.from_euler(Vector3(deg_to_rad(euler_deg.x), deg_to_rad(euler_deg.y), deg_to_rad(euler_deg.z)))
	_skeleton.set_bone_pose_rotation(idx, rest_q * delta_q)


func _tween_bone_euler(tw: Tween, bone_name: String, from_deg: Vector3, to_deg: Vector3, duration: float, trans: Tween.TransitionType = Tween.TRANS_SINE) -> void:
	if _skeleton == null or not _bone_idx.has(bone_name):
		return
	tw.tween_method(
		func(v: Vector3) -> void: _set_bone_euler_deg(bone_name, v),
		from_deg,
		to_deg,
		duration
	).set_trans(trans)


func _reset_all_bones() -> void:
	if _skeleton == null:
		return
	for bname: String in _bone_idx.keys():
		var idx: int = int(_bone_idx[bname])
		_skeleton.set_bone_pose_rotation(idx, _bone_rest_rot[bname] as Quaternion)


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

	for leg_idx: int in [-1, 1]:
		if leg_idx == 1:
			_stride_leg_pivot = Node3D.new()
			_stride_leg_pivot.position = Vector3(0.14, 0.82, 0.0)
			_visual_root.add_child(_stride_leg_pivot)
			_add_cyl(_stride_leg_pivot, 0.115, 0.095, 0.42, Vector3(0.0, -0.21, 0.0), mat_pants)
			_add_cyl(_stride_leg_pivot, 0.090, 0.072, 0.34, Vector3(0.0, -0.57, 0.0), mat_jersey)
			_add_box(_stride_leg_pivot, Vector3(0.13, 0.09, 0.26), Vector3(0.0, -0.77, 0.05), mat_cleat)
			_add_box(_stride_leg_pivot, Vector3(0.135, 0.025, 0.18), Vector3(0.0, -0.75, 0.02), mat_trim)
		else:
			_add_cyl(_visual_root, 0.115, 0.095, 0.42, Vector3(-0.14, 0.61, 0.0), mat_pants)
			_add_cyl(_visual_root, 0.090, 0.072, 0.34, Vector3(-0.14, 0.25, 0.0), mat_jersey)
			_add_box(_visual_root, Vector3(0.13, 0.09, 0.26), Vector3(-0.14, 0.05, 0.05), mat_cleat)
			_add_box(_visual_root, Vector3(0.135, 0.025, 0.18), Vector3(-0.14, 0.07, 0.02), mat_trim)

	_torso_pivot = Node3D.new()
	_torso_pivot.position = Vector3(0.0, _get_mannequin_torso_y(), 0.0)
	_visual_root.add_child(_torso_pivot)

	_add_box(_torso_pivot, Vector3(0.38, 0.14, 0.24), Vector3(0.0, 0.04, 0.0), mat_pants)
	_add_box(_torso_pivot, Vector3(0.40, 0.055, 0.255), Vector3(0.0, 0.10, 0.0), mat_belt)
	_add_box(_torso_pivot, Vector3(0.08, 0.06, 0.03), Vector3(0.0, 0.10, 0.13), mat_buckle)
	_add_box(_torso_pivot, Vector3(0.40, 0.28, 0.24), Vector3(0.0, 0.24, 0.0), mat_jersey)
	_add_box(_torso_pivot, Vector3(0.49, 0.28, 0.27), Vector3(0.0, 0.45, 0.0), mat_jersey)
	_add_box(_torso_pivot, Vector3(0.04, 0.42, 0.02), Vector3(0.0, 0.35, 0.135), mat_trim)
	_add_box(_torso_pivot, Vector3(0.51, 0.05, 0.28), Vector3(0.0, 0.56, 0.0), mat_trim)

	var num_lbl: Label3D = Label3D.new()
	num_lbl.text = str(jersey_number)
	num_lbl.font_size = 72
	num_lbl.pixel_size = 0.0042
	num_lbl.position = Vector3(0.0, 0.40, -0.142)
	num_lbl.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	num_lbl.modulate = jersey_accent_color
	num_lbl.outline_size = 6
	_torso_pivot.add_child(num_lbl)

	_add_cyl(_torso_pivot, 0.075, 0.085, 0.12, Vector3(0.0, 0.63, 0.0), mat_skin)
	var head: MeshInstance3D = MeshInstance3D.new()
	var head_mesh: SphereMesh = SphereMesh.new()
	head_mesh.radius = 0.145
	head_mesh.height = 0.31
	head.mesh = head_mesh
	head.material_override = mat_skin
	head.position = Vector3(0.0, 0.78, 0.0)
	_torso_pivot.add_child(head)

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
		_add_box(_torso_pivot, Vector3(0.05, 0.16, 0.16), Vector3(-0.145 * side_sign, 0.77, -0.01), mat_helmet)
		_add_box(_torso_pivot, Vector3(0.04, 0.08, 0.12), Vector3(-0.14 * side_sign, 0.71, 0.09), mat_helmet)

	if role == CharacterRole.PITCHER:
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
		_visual_root.add_child(_release_socket)
	elif role == CharacterRole.BATTER:
		_bat_pivot = Node3D.new()
		_bat_pivot.position = Vector3(0.0, 0.46, 0.10)
		_torso_pivot.add_child(_bat_pivot)
		_add_cyl(_bat_pivot, 0.078, 0.065, 0.30, Vector3(0.24 * side_sign, 0.02, 0.18), mat_jersey, Vector3(-68.0, 0.0, 22.0 * side_sign))
		_add_cyl(_bat_pivot, 0.062, 0.052, 0.26, Vector3(0.18 * side_sign, -0.04, 0.26), mat_undershirt, Vector3(-78.0, 0.0, -18.0 * side_sign))
		_add_cyl(_bat_pivot, 0.038, 0.022, 0.62, Vector3(0.26 * side_sign, 0.42, 0.32), mat_bat, Vector3(12.0, 0.0, -24.0 * side_sign))
		_add_cyl(_bat_pivot, 0.022, 0.018, 0.28, Vector3(0.17 * side_sign, 0.04, 0.26), mat_grip, Vector3(12.0, 0.0, -24.0 * side_sign))

		_bat_socket = Marker3D.new()
		_bat_socket.name = "BatPoint"
		_bat_socket.position = Vector3(0.65 * side_sign, 0.92, 0.0)
		_visual_root.add_child(_bat_socket)
	elif role == CharacterRole.UMPIRE:
		var mat_ump: StandardMaterial3D = _make_mat(Color(0.11, 0.12, 0.15, 1.0), 0.72)
		_torso_pivot.position = Vector3(0.0, 0.76, 0.0)
		_add_box(_torso_pivot, Vector3(0.50, 0.54, 0.28), Vector3(0.0, 0.32, 0.0), mat_ump)
		_add_box(_torso_pivot, Vector3(0.24, 0.26, 0.06), Vector3(0.0, 0.78, -0.17), mat_belt)
		_add_cyl(_torso_pivot, 0.075, 0.062, 0.42, Vector3(-0.30, 0.28, -0.08), mat_ump, Vector3(28.0, 0.0, 0.0))
		_add_cyl(_torso_pivot, 0.075, 0.062, 0.42, Vector3(0.30, 0.28, -0.08), mat_ump, Vector3(28.0, 0.0, 0.0))
	else:
		_torso_pivot.position = Vector3(0.0, 0.48, 0.0)
		_add_box(_torso_pivot, Vector3(0.50, 0.56, 0.11), Vector3(0.0, 0.32, -0.17), _make_mat(jersey_primary_color.darkened(0.3), 0.45))
		_add_box(_torso_pivot, Vector3(0.32, 0.34, 0.05), Vector3(0.0, 0.36, -0.22), mat_trim)
		_add_box(_torso_pivot, Vector3(0.24, 0.26, 0.06), Vector3(0.0, 0.78, -0.17), mat_belt)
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
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	var side_sign: float = -1.0 if is_left_handed else 1.0

	if _using_external_glb and _glb_holder != null:
		_glb_holder.position = Vector3(0.0, _get_glb_stance_y_offset(), 0.0)
		_glb_holder.rotation_degrees = Vector3.ZERO
		_reset_all_bones()
		if role == CharacterRole.CATCHER:
			_set_bone_euler_deg("leg-left", Vector3(-62.0, 0.0, 0.0))
			_set_bone_euler_deg("leg-right", Vector3(-62.0, 0.0, 0.0))
			_set_bone_euler_deg("torso", Vector3(24.0, 0.0, 0.0))
			_set_bone_euler_deg("arm-left", Vector3(-55.0, 12.0, 0.0))
			_set_bone_euler_deg("arm-right", Vector3(-42.0, -10.0, 0.0))
		elif role == CharacterRole.UMPIRE:
			_set_bone_euler_deg("torso", Vector3(14.0, 0.0, 0.0))
			_set_bone_euler_deg("arm-left", Vector3(-28.0, 0.0, -14.0))
			_set_bone_euler_deg("arm-right", Vector3(-28.0, 0.0, 14.0))
		elif role == CharacterRole.PITCHER:
			var throw_arm: String = "arm-left" if is_left_handed else "arm-right"
			var glove_arm: String = "arm-right" if is_left_handed else "arm-left"
			_set_bone_euler_deg(glove_arm, Vector3(-55.0, -18.0 * side_sign, 0.0))
			match pitching_form:
				PlayerData.PitchingForm.OVERHAND:
					_set_bone_euler_deg("torso", Vector3(-4.0, 0.0, 0.0))
					_set_bone_euler_deg(throw_arm, Vector3(-45.0, 16.0 * side_sign, 0.0))
				PlayerData.PitchingForm.SIDEARM:
					_set_bone_euler_deg("torso", Vector3(6.0, -12.0 * side_sign, 10.0 * side_sign))
					_set_bone_euler_deg(throw_arm, Vector3(-35.0, 22.0 * side_sign, -24.0 * side_sign))
				PlayerData.PitchingForm.UNDERHAND:
					_set_bone_euler_deg("torso", Vector3(22.0, -16.0 * side_sign, 16.0 * side_sign))
					_set_bone_euler_deg(throw_arm, Vector3(-18.0, 15.0 * side_sign, -32.0 * side_sign))
				PlayerData.PitchingForm.NO_WINDUP:
					_glb_holder.rotation_degrees = Vector3(0.0, -28.0 * side_sign, 0.0)
					_set_bone_euler_deg(throw_arm, Vector3(-52.0, 24.0 * side_sign, 0.0))
				_:
					_set_bone_euler_deg(throw_arm, Vector3(-48.0, 18.0 * side_sign, 0.0))
		elif role == CharacterRole.BATTER:
			var stance_yaw: float = 0.0
			var torso_pitch: float = 8.0
			var bat_pitch: float = 0.0
			match batting_form:
				PlayerData.BattingForm.OPEN_STANCE:
					stance_yaw = 22.0 * side_sign
				PlayerData.BattingForm.CLOSED_STANCE:
					stance_yaw = -20.0 * side_sign
				PlayerData.BattingForm.HIGH_LEG_KICK:
					stance_yaw = -6.0 * side_sign
					bat_pitch = -12.0
				PlayerData.BattingForm.CROUCHED:
					torso_pitch = 24.0
					_set_bone_euler_deg("leg-left", Vector3(-28.0, 0.0, 0.0))
					_set_bone_euler_deg("leg-right", Vector3(-28.0, 0.0, 0.0))
				_:
					pass
			_glb_holder.rotation_degrees = Vector3(0.0, stance_yaw, 0.0)
			_set_bone_euler_deg("torso", Vector3(torso_pitch, -14.0 * side_sign, 0.0))
			_set_bone_euler_deg("arm-left", Vector3(-68.0, -26.0 * side_sign, 0.0))
			_set_bone_euler_deg("arm-right", Vector3(-68.0, 26.0 * side_sign, 0.0))
			if _bat_pivot != null:
				_bat_pivot.rotation_degrees = Vector3(bat_pitch, -32.0 * side_sign, 0.0)
		return

	if _torso_pivot == null:
		return
	_torso_pivot.position.y = _get_mannequin_torso_y()
	_torso_pivot.rotation_degrees = Vector3.ZERO
	if _throwing_arm_pivot != null:
		_throwing_arm_pivot.rotation_degrees = Vector3(15.0, 0.0, 0.0)
	if _glove_arm_pivot != null:
		_glove_arm_pivot.rotation_degrees = Vector3.ZERO
	if _stride_leg_pivot != null:
		_stride_leg_pivot.rotation_degrees = Vector3.ZERO
	if _bat_pivot != null:
		var b_yaw: float = -35.0 * side_sign
		if batting_form == PlayerData.BattingForm.OPEN_STANCE:
			_torso_pivot.rotation_degrees.y = 20.0 * side_sign
		elif batting_form == PlayerData.BattingForm.CLOSED_STANCE:
			_torso_pivot.rotation_degrees.y = -18.0 * side_sign
		elif batting_form == PlayerData.BattingForm.CROUCHED:
			_torso_pivot.rotation_degrees.x = 18.0
		_bat_pivot.rotation_degrees = Vector3(0.0, b_yaw, 0.0)


func play_pitch_windup(duration_sec: float = -1.0) -> void:
	_is_idling = false
	var dur: float = duration_sec if duration_sec > 0.0 else get_recommended_windup_sec()
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	var side_sign: float = -1.0 if is_left_handed else 1.0

	if _using_external_glb and _skeleton != null:
		var throw_arm: String = "arm-left" if is_left_handed else "arm-right"
		var glove_arm: String = "arm-right" if is_left_handed else "arm-left"
		var stride_leg: String = "leg-right" if is_left_handed else "leg-left"

		var leg_lift_x: float = -78.0
		var torso_wind: Vector3 = Vector3(0.0, -36.0 * side_sign, 0.0)
		var arm_wind: Vector3 = Vector3(-150.0, 0.0, -14.0 * side_sign)
		match pitching_form:
			PlayerData.PitchingForm.OVERHAND:
				leg_lift_x = -88.0
				torso_wind = Vector3(-12.0, -34.0 * side_sign, 0.0)
				arm_wind = Vector3(-172.0, 0.0, -4.0 * side_sign)
			PlayerData.PitchingForm.SIDEARM:
				leg_lift_x = -56.0
				torso_wind = Vector3(8.0, -48.0 * side_sign, 20.0 * side_sign)
				arm_wind = Vector3(-65.0, -24.0 * side_sign, -88.0 * side_sign)
			PlayerData.PitchingForm.UNDERHAND:
				leg_lift_x = -46.0
				torso_wind = Vector3(36.0, -52.0 * side_sign, 32.0 * side_sign)
				arm_wind = Vector3(45.0, -18.0 * side_sign, -72.0 * side_sign)
			PlayerData.PitchingForm.NO_WINDUP:
				leg_lift_x = -26.0
				torso_wind = Vector3(2.0, -24.0 * side_sign, 0.0)
				arm_wind = Vector3(-128.0, 0.0, -16.0 * side_sign)
			_:
				pass

		_active_tween = create_tween().set_parallel(true)
		_tween_bone_euler(_active_tween, stride_leg, Vector3.ZERO, Vector3(leg_lift_x, 0.0, 0.0), dur * 0.65)
		_tween_bone_euler(_active_tween, "torso", Vector3.ZERO, torso_wind, dur * 0.65)
		_tween_bone_euler(_active_tween, throw_arm, Vector3(-45.0, 0.0, 0.0), arm_wind, dur * 0.82)
		_tween_bone_euler(_active_tween, glove_arm, Vector3(-55.0, 0.0, 0.0), Vector3(-20.0, 15.0 * side_sign, 0.0), dur * 0.65)
		return

	if _torso_pivot == null or _throwing_arm_pivot == null:
		return
	var leg_deg: float = -30.0 if pitching_form == PlayerData.PitchingForm.NO_WINDUP else -72.0
	var arm_z: float = -62.0 * side_sign if pitching_form == PlayerData.PitchingForm.SIDEARM else (-80.0 * side_sign if pitching_form == PlayerData.PitchingForm.UNDERHAND else 0.0)
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(_stride_leg_pivot, "rotation_degrees:x", leg_deg, dur * 0.65).set_trans(Tween.TRANS_SINE)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", -38.0 * side_sign, dur * 0.65)
	_active_tween.tween_property(_throwing_arm_pivot, "rotation_degrees", Vector3(140.0, 0.0, arm_z), dur * 0.85)
	if _glove_arm_pivot != null:
		_active_tween.tween_property(_glove_arm_pivot, "rotation_degrees:x", -35.0, dur * 0.65)


func play_pitch_release() -> void:
	_is_idling = false
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	var side_sign: float = -1.0 if is_left_handed else 1.0

	if _using_external_glb and _skeleton != null:
		var throw_arm: String = "arm-left" if is_left_handed else "arm-right"
		var glove_arm: String = "arm-right" if is_left_handed else "arm-left"
		var stride_leg: String = "leg-right" if is_left_handed else "leg-left"

		var torso_rel: Vector3 = Vector3(22.0, 42.0 * side_sign, 0.0)
		var arm_rel: Vector3 = Vector3(58.0, 26.0 * side_sign, 16.0 * side_sign)
		match pitching_form:
			PlayerData.PitchingForm.OVERHAND:
				torso_rel = Vector3(26.0, 38.0 * side_sign, 0.0)
				arm_rel = Vector3(72.0, 12.0 * side_sign, 8.0 * side_sign)
			PlayerData.PitchingForm.SIDEARM:
				torso_rel = Vector3(18.0, 56.0 * side_sign, -16.0 * side_sign)
				arm_rel = Vector3(-14.0, 68.0 * side_sign, -22.0 * side_sign)
			PlayerData.PitchingForm.UNDERHAND:
				torso_rel = Vector3(44.0, 52.0 * side_sign, -12.0 * side_sign)
				arm_rel = Vector3(-75.0, 38.0 * side_sign, 18.0 * side_sign)
			_:
				pass

		_active_tween = create_tween().set_parallel(true)
		_tween_bone_euler(_active_tween, stride_leg, Vector3(-60.0, 0.0, 0.0), Vector3(18.0, 0.0, 0.0), 0.14, Tween.TRANS_QUAD)
		_tween_bone_euler(_active_tween, "torso", Vector3(0.0, -34.0 * side_sign, 0.0), torso_rel, 0.16, Tween.TRANS_QUAD)
		_tween_bone_euler(_active_tween, throw_arm, Vector3(-130.0, 0.0, 0.0), arm_rel, 0.15, Tween.TRANS_EXPO)
		_tween_bone_euler(_active_tween, glove_arm, Vector3(-20.0, 0.0, 0.0), Vector3(32.0, 0.0, 0.0), 0.15, Tween.TRANS_QUAD)
		return

	if _torso_pivot == null or _throwing_arm_pivot == null:
		return
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(_stride_leg_pivot, "rotation_degrees:x", 22.0, 0.14).set_trans(Tween.TRANS_QUAD)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", 42.0 * side_sign, 0.16)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:x", 20.0, 0.16)
	_active_tween.tween_property(_throwing_arm_pivot, "rotation_degrees:x", -98.0, 0.15).set_trans(Tween.TRANS_EXPO)
	if _glove_arm_pivot != null:
		_active_tween.tween_property(_glove_arm_pivot, "rotation_degrees:x", 28.0, 0.15)


func play_bat_swing(swing_mode: String = "CONTACT") -> void:
	_is_idling = false
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	var side_sign: float = -1.0 if is_left_handed else 1.0

	if _using_external_glb and _skeleton != null:
		var front_leg: String = "leg-right" if is_left_handed else "leg-left"
		_active_tween = create_tween().set_parallel(true)
		if swing_mode == "BUNT":
			_tween_bone_euler(_active_tween, "torso", Vector3(8.0, -14.0 * side_sign, 0.0), Vector3(16.0, 22.0 * side_sign, 0.0), 0.10)
			if _bat_pivot != null:
				_active_tween.tween_property(_bat_pivot, "rotation_degrees", Vector3(62.0, 15.0 * side_sign, 0.0), 0.10)
			return
		var swing_time: float = 0.14 if swing_mode == "POWER" else 0.12
		var end_yaw: float = 136.0 * side_sign if swing_mode == "POWER" else 116.0 * side_sign
		if batting_form == PlayerData.BattingForm.HIGH_LEG_KICK:
			_tween_bone_euler(_active_tween, front_leg, Vector3(-56.0, 0.0, 0.0), Vector3(14.0, 0.0, 0.0), swing_time, Tween.TRANS_QUAD)
		_tween_bone_euler(_active_tween, "torso", Vector3(8.0, -18.0 * side_sign, 0.0), Vector3(12.0, 58.0 * side_sign, 0.0), swing_time, Tween.TRANS_EXPO)
		_tween_bone_euler(_active_tween, "arm-left", Vector3(-68.0, -24.0 * side_sign, 0.0), Vector3(-48.0, 56.0 * side_sign, 0.0), swing_time, Tween.TRANS_EXPO)
		_tween_bone_euler(_active_tween, "arm-right", Vector3(-68.0, 24.0 * side_sign, 0.0), Vector3(-48.0, 56.0 * side_sign, 0.0), swing_time, Tween.TRANS_EXPO)
		if _bat_pivot != null:
			_active_tween.tween_property(_bat_pivot, "rotation_degrees:y", end_yaw, swing_time).set_trans(Tween.TRANS_EXPO)
		return

	if _torso_pivot == null or _bat_pivot == null:
		return
	if swing_mode == "BUNT":
		_active_tween = create_tween().set_parallel(true)
		_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", 20.0 * side_sign, 0.10)
		_active_tween.tween_property(_bat_pivot, "rotation_degrees", Vector3(65.0, 15.0 * side_sign, 0.0), 0.10)
		return
	var swing_time2: float = 0.14 if swing_mode == "POWER" else 0.12
	var end_yaw2: float = 132.0 * side_sign if swing_mode == "POWER" else 112.0 * side_sign
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(_torso_pivot, "rotation_degrees:y", 56.0 * side_sign, swing_time2).set_trans(Tween.TRANS_EXPO)
	_active_tween.tween_property(_bat_pivot, "rotation_degrees:y", end_yaw2, swing_time2).set_trans(Tween.TRANS_EXPO)
