class_name CharacterVisualSlot
extends Node3D
## 외부 캐릭터 슬롯. Pro183 → 기존 Kenney → 프로토타입 순으로 복구한다.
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

var athlete: AthleteRig
var _build_bias: float = 0.0
var _look_id: int = 0
var gym_kit := false
var cap_only: bool = false # 루심처럼 마스크 없이 모자만 쓴다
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
var exhaustion := 0.0
var _rhythm := 1.0
var _idle_time: float = 0.0
var _is_idling: bool = true
var _swinging: bool = false
var _bat_trail: MatchFx.Ribbon = null
var _pose: Dictionary = {} # 현재 GLB 자세 (_make_pose 형식)


func _ready() -> void:
	rebuild_visual()


func _process(delta: float) -> void:
	if not _is_idling or _visual_root == null:
		return
	_idle_time += delta * _rhythm * (1.0 + exhaustion * 1.3)
	var breath := sin(_idle_time * 2.5) * (0.012 + exhaustion * 0.032) - exhaustion * 0.055
	if athlete != null:
		if role in [CharacterRole.BATTER, CharacterRole.PITCHER]:
			var ready := _pose.duplicate()
			var beat := sin(_idle_time * 3.0)
			ready.torso = _pose.torso + Vector3(exhaustion * 3.0, beat * 1.6, 0.0)
			if role == CharacterRole.BATTER:
				ready.bat = _pose.bat + Vector3(beat * 0.055,0,cos(_idle_time*3.0)*0.04)
			athlete.pose(_glb_holder,ready,breath,false)
		else:
			athlete.pose(_glb_holder,_pose,breath,false)
		return
	if _using_external_glb and _glb_holder != null:
		var base_y: float = _get_glb_stance_y_offset()
		_glb_holder.position.y = base_y + (_pose["shift"] as Vector3).y + breath
		if role == CharacterRole.BATTER:
			_place_bat((_pose["bat"] as Vector3) + Vector3(sin(_idle_time * 3.0) * 0.07, 0.0, cos(_idle_time * 2.2) * 0.05))
	elif _torso_pivot != null:
		var base_ty: float = _get_mannequin_torso_y()
		_torso_pivot.position.y = base_ty + breath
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
	_look_id = absi(str(number).hash() * 2654435761)
	pitching_form = p_form
	batting_form = b_form
	if is_inside_tree():
		if athlete == null or not AthleteRig.enabled:
			rebuild_visual()
			return
		# 선수 모델은 만드는 데 오래 걸린다. 같은 몸이면 색과 번호만 바꾼다
		if _built_as != _body_key():
			_switch_body()
		athlete.recolor(self)
		_rest_pose()


## 역할과 던지는(치는) 손이 같으면 몸을 다시 쓸 수 있다
func _body_key() -> String:
	return str([role, is_left_handed, gym_kit, cap_only])


const BODY_FIELDS: Array[String] = ["athlete", "_visual_root", "_glb_holder", "_external_anim_player", "_skeleton", "_bone_idx", "_bone_rest_rot", "_bat_pivot", "_bat_trail", "_release_socket", "_bat_socket"]
var _built_as := ""
var _spare: Dictionary = {} # 몸 이름 -> 쉬고 있는 몸 (좌타자와 우타자가 번갈아 나올 때 다시 쓴다)


## 반대 손 타자의 몸도 경기를 여는 동안 미리 만든다
func warm_other_hand() -> void:
	for i: int in 2:
		configure(role, jersey_primary_color, jersey_accent_color, not is_left_handed, jersey_number, pitching_form, batting_form)


func _switch_body() -> void:
	var resting := {}
	for f: String in BODY_FIELDS:
		resting[f] = get(f)
	_spare[_built_as] = resting
	_visual_root.hide()
	var next: Dictionary = _spare.get(_body_key(), {})
	_spare.erase(_body_key())
	if next.is_empty():
		_build_body()
		return
	for f: String in BODY_FIELDS:
		set(f, next[f])
	_visual_root.show()
	_built_as = _body_key()


## 키와 몸무게에 맞춰 체형을 바꾼다 (183cm 85kg = 기본)
var size_boost: float = 1.0 # 수비 화면에서는 멀리서도 동작이 보이게 크게 그린다 (FieldPlayer.FIELD_SIZE)


func fit_body(p: PlayerData) -> void:
	_rhythm = 0.88 + float(absi(p.player_id.hash()) % 25) * 0.01
	var tall: float = float(p.height_cm) / 183.0
	if role != CharacterRole.BATTER and (self is FieldPlayer or get_parent() is Match3DController):
		tall = 1.0 + (tall - 1.0) * 1.6 # 멀리서도 키 차이가 보이게 키운다. 타자는 스트라이크존과 맞아야 해서 실제 비율 그대로
	tall *= size_boost
	_build_bias = clampf((p.power - p.speed) / 45.0, -1.0, 1.0)
	if athlete != null:
		scale = Vector3.ONE * tall
		athlete.fit(p, _build_bias)
		return
	var wide: float = clampf(pow(float(p.weight_kg) / 85.0 / tall, 0.7) + 0.05 * _build_bias, 0.82, 1.22)
	scale = Vector3(wide, tall, wide)


## 고급은 검은색, 명품은 금색 배트와 장갑
func show_gear(bat: int, gloves: int) -> void:
	if athlete == null or _bat_pivot == null:
		return
	(_bat_pivot.get_child(0) as MeshInstance3D).material_override = _gear_paint(bat)
	for part: Array in athlete._parts:
		if is_instance_valid(part[0]) and String(part[0].name).begins_with("BatGlove"):
			(part[0] as MeshInstance3D).material_override = _gear_paint(gloves)


func _gear_paint(grade: int) -> StandardMaterial3D:
	if grade < 2:
		return null
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Gear.COLORS[grade]
	mat.roughness = 0.35
	mat.metallic = 0.45 if grade == 3 else 0.0
	return mat


func set_custom_model(scene_res: PackedScene) -> void:
	custom_model_scene = scene_res
	if is_inside_tree():
		rebuild_visual()


func is_using_external_glb() -> bool:
	return _using_external_glb


func get_recommended_windup_sec() -> float:
	if pitching_form == PlayerData.PitchingForm.NO_WINDUP:
		return 0.55
	if pitching_form == PlayerData.PitchingForm.UNDERHAND:
		return 1.0
	return 0.9


func rebuild_visual() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	for child: Node in get_children():
		child.queue_free()
	_spare.clear()
	if has_meta("portrait_shadow") or (StadiumVisualSlot.detail and (self is FieldPlayer or get_parent() is Match3DController)):
		_add_contact_shadow()
	_build_body()
	_rest_pose()


## 새 몸을 입었거나 다른 선수가 되었을 때의 처음 자세
func _rest_pose() -> void:
	_update_release_socket_for_form()
	play_idle()


func _build_body() -> void:
	athlete = null
	_external_anim_player = null
	_skeleton = null
	_bone_idx = {}
	_bone_rest_rot = {}
	_glb_holder = null
	_torso_pivot = null
	_throwing_arm_pivot = null
	_glove_arm_pivot = null
	_bat_pivot = null
	_bat_trail = null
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
		if role == CharacterRole.BATTER:
			path = DEFAULT_GLB_PATHS[(_look_id >> 5) % 2]
		if AthleteRig.enabled and ResourceLoader.exists(AthleteRig.PATH):
			path = AthleteRig.PATH
			athlete = AthleteRig.new()
		if not path.is_empty() and ResourceLoader.exists(path):
			scene_to_mount = load(path) as PackedScene

	if scene_to_mount != null:
		_mount_external_model(scene_to_mount)
	else:
		_build_upgraded_mannequin()
	_built_as = _body_key()


func _mount_external_model(scene_res: PackedScene) -> void:
	_using_external_glb = true
	_glb_holder = Node3D.new()
	_glb_holder.name = "GlbModelHolder"
	_visual_root.add_child(_glb_holder)

	var instance: Node = scene_res.instantiate()
	if instance is Node3D and athlete == null:
		var proportions := Vector3(0.90, 1.09, 0.90) if custom_model_scene == null else Vector3.ONE
		(instance as Node3D).scale = proportions * GLB_SCALE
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

	if athlete != null and _skeleton != null and _bone_idx.has("Chest"):
		if role == CharacterRole.BATTER:
			_athlete_bat()
		athlete.setup(self)
	else:
		athlete = null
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


# Turn one continuous 85 cm profile around the handle. The pivot stays
# between the two hands, and the hitting surface ends at +710 mm.
static var _maple: ArrayMesh

static func _wood_bat() -> ArrayMesh:
	if _maple != null:
		return _maple
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile := [
		[-140,0],[-140,21],[-138,24],[-133,25],[-127,23],[-123,17],
		[-114,14],[-98,13],[80,12.6],[140,13],[210,14],[270,16],
		[330,19],[392,22.8],[401,23.4],[402,23.5],[408,24],[409,24.1],
		[462,28],[525,31.4],[581,32.8],[659,33],[699,32.8],[706,31.6],
		[710,28],[710,22],[708,20],[700,18],[695,12],[694,0]]
	const N := 32
	for j in profile.size():
		var y: float = profile[j][0]
		var r: float = profile[j][1]
		var color := Color("e7bc80")
		if j < 15:
			color = Color("24202a") if j > 4 else Color("cca372")
		elif j <= 16:
			color = Color("e5ab4f")
		elif j >= 26:
			color = Color("916138")
		for i in N:
			var a := TAU*i/N
			var grain := .055*sin(a*11 + y*.004)+.035*cos(a*6-y*.003)
			st.set_color(color.darkened(.08+grain).srgb_to_linear())
			st.add_vertex(Vector3(r*cos(a),y,r*sin(a))*.001)
			if j>0:
				var u := (j-1)*N+i
				var v := (j-1)*N+(i+1)%N
				for k in [u,v,u+N,v,v+N,u+N]:
					st.add_index(k)
	st.generate_normals()
	var varnish := StandardMaterial3D.new()
	varnish.vertex_color_use_as_albedo = true
	varnish.roughness = .39
	st.set_material(varnish)
	_maple = st.commit()
	return _maple

func _athlete_bat() -> void:
	_bat_pivot = Node3D.new()
	_bat_pivot.name = "Bat"
	_skeleton.add_child(_bat_pivot)
	var wood := MeshInstance3D.new()
	wood.mesh = _wood_bat()
	_bat_pivot.add_child(wood)
	_bat_trail = MatchFx.Ribbon.new(Color(1,1,1,0.6),0.14)
	_bat_pivot.add_child(_bat_trail)


func _apply_team_tint_to_glb(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.name.to_lower().contains("head") and role == CharacterRole.BATTER:
			# 원본 텍스처의 눈·머리카락은 유지하고 피부 톤만 선수별로 고정한다.
			var source := mi.get_active_material(0) as StandardMaterial3D
			if source != null:
				var face := source.duplicate() as StandardMaterial3D
				var tones: Array[Color] = [Color("fff5ec"), Color("edc6a7"), Color("dca98c"), Color("b88063"), Color("916047")]
				face.albedo_color = tones[(_look_id >> 8) % tones.size()]
				mi.material_override = face
		elif mi.name.to_lower().contains("body"):
			var tint_col: Color = Color(0.18, 0.20, 0.24, 1.0) if role == CharacterRole.UMPIRE else jersey_primary_color.lerp(Color.WHITE, 0.28)
			var src_mat: Material = mi.get_active_material(0)
			if src_mat is StandardMaterial3D:
				var dup: StandardMaterial3D = (src_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				if dup.albedo_texture != null:
					dup.albedo_texture = _uniform_texture(dup.albedo_texture, tint_col, Color(0.30, 0.31, 0.34) if role == CharacterRole.UMPIRE else Color("f1f2f4"))
				else:
					dup.albedo_color = tint_col
				mi.material_override = dup
			else:
				mi.material_override = _make_mat(tint_col, 0.58)
	for child: Node in node.get_children():
		_apply_team_tint_to_glb(child)


static var _uniforms: Dictionary = {} # 유니폼 색 -> 다시 칠한 그림 (팀마다 한 번만 만든다)


## 모델 그림은 32px 색 칸으로 되어 있다. 상의 칸(초록·빨강)은 팀 색으로, 하의 칸(파랑·주황)은 흰색으로 칠한다.
static func _uniform_texture(source: Texture2D, shirt: Color, pants: Color) -> Texture2D:
	var key: String = shirt.to_html() + pants.to_html()
	if _uniforms.has(key):
		return _uniforms[key]
	var img: Image = source.get_image()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	for cell: Array in [[3, 8, 12, shirt], [9, 8, 12, shirt], [11, 9, 11, pants], [5, 9, 11, pants]]:
		for y: int in range(cell[1] * 32, cell[2] * 32):
			var shade: Color = (cell[3] as Color).darkened(0.35 * (y - cell[1] * 32) / float((cell[2] - cell[1]) * 32))
			img.fill_rect(Rect2i(cell[0] * 32, y, 32, 1), shade)
	img.generate_mipmaps()
	_uniforms[key] = ImageTexture.create_from_image(img)
	return _uniforms[key]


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
	cap_mesh.radius = 0.262
	cap_mesh.height = 0.24
	cap_mesh.is_hemisphere = true
	cap.mesh = cap_mesh
	cap.material_override = cap_mat_use
	cap.position = Vector3(0.0, 0.175, 0.0)
	head_attach.add_child(cap)
	# 모자 밑단 파이핑, 상단 단추, 통풍구
	_add_cyl(head_attach, 0.263, 0.263, 0.009, Vector3(0, 0.18, 0), mat_trim)
	_add_cyl(head_attach, 0.018, 0.022, 0.012, Vector3(0, 0.296, 0), mat_trim)
	for side: float in [-1.0, 1.0]:
		for z: float in [-0.07, 0.0, 0.07]:
			var x: float = sqrt(0.262 * 0.262 * (1.0 - pow(0.062 / 0.12, 2)) - z * z)
			_add_cyl(head_attach, 0.012, 0.012, 0.012, Vector3(side * x, 0.237, z), mat_mask, Vector3(0, 0, 90))
	# 모자 챙 (+Z 방향)
	_add_box(head_attach, Vector3(0.28, 0.022, 0.15), Vector3(0.0, 0.195, 0.29), cap_mat_use, Vector3(8.0, 0.0, 0.0))

	if role == CharacterRole.BATTER:
		var woods: Array[Color] = [Color("f2cb87"), Color("713d25"), Color("242534"), Color("be753d")]
		mat_bat.albedo_color = woods[(_look_id >> 3) % woods.size()]
		mat_grip.albedo_color = jersey_accent_color
		var badge := Label3D.new()
		badge.text = str(jersey_number)
		badge.font = GameConfig.display_font
		badge.font_size = 48
		badge.pixel_size = 0.0014
		badge.outline_size = 10
		badge.position = Vector3(0.0, 0.228, -0.266)
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.rotation_degrees.y = 180.0
		head_attach.add_child(badge)
		# 투수 쪽 귀를 가리는 보호대
		_add_box(head_attach, Vector3(0.04, 0.16, 0.18), Vector3(0.235 * side_sign, 0.13, 0.0), mat_helmet)
	elif role == CharacterRole.CATCHER or (role == CharacterRole.UMPIRE and not cap_only):
		for level: float in [0.025, 0.09, 0.18]:
			_add_box(head_attach, Vector3(0.36, 0.014, 0.022), Vector3(0, level, 0.262), mat_mask)
		for x: float in [-0.17, -0.04, 0.04, 0.17]:
			_add_box(head_attach, Vector3(0.015, 0.19, 0.02), Vector3(x, 0.10, 0.264), mat_mask)

	# 2. 상체 유니폼 트림 + 등번호 + 포수 프로텍터
	var torso_attach: Node3D = _attach_bone_holder("torso")
	if role != CharacterRole.UMPIRE:
		_add_box(torso_attach, Vector3(0.22, 0.16, 0.135), Vector3(0.0, 0.09, 0.0), mat_jersey)
		_add_box(torso_attach, Vector3(0.014, 0.11, 0.012), Vector3(0.0, 0.091, 0.115), mat_trim)
		_add_box(torso_attach, Vector3(0.27, 0.045, 0.277), Vector3(0, 0.016, 0.006), mat_mask)
		_add_box(torso_attach, Vector3(0.046, 0.028, 0.013), Vector3(0, 0.016, 0.147), mat_trim)
		for arm: String in ["arm-left", "arm-right"]:
			var attachment := _attach_bone_holder(arm)
			var sign_x: float = 1.0 if arm == "arm-left" else -1.0
			_add_cyl(attachment, 0.066, 0.068, 0.092, Vector3(0.046 * sign_x, 0, 0), mat_jersey, Vector3(0,0,90))
			_add_cyl(attachment, 0.068, 0.068, 0.012, Vector3(0.09 * sign_x, 0, 0), mat_trim, Vector3(0,0,90))
			if role == CharacterRole.BATTER:
				_add_cyl(attachment, 0.052, 0.053, 0.04, Vector3(0.19 * sign_x, 0, 0), mat_grip, Vector3(0,0,90))
		var num_lbl: Label3D = Label3D.new()
		num_lbl.font = GameConfig.display_font
		num_lbl.text = str(jersey_number)
		num_lbl.font_size = 56
		num_lbl.pixel_size = 0.0020
		num_lbl.position = Vector3(0.0, 0.095, -0.11)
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
		glove.position = Vector3(HAND_REACH * side_sign, 0.0, 0.02) # 글러브 낀 손끝
		glove_attach.add_child(glove)
		for finger: int in range(-2, 3):
			_add_cyl(glove, 0.016, 0.021, 0.085, Vector3(finger * 0.026, 0.05, 0), mat_leather, Vector3(0, 0, -finger * 8))
		_add_box(glove, Vector3(0.12, 0.012, 0.074), Vector3(0, 0.063, 0), mat_mask)
	elif role == CharacterRole.BATTER:
		_bat_pivot = Node3D.new()
		_bat_pivot.name = "GlbBatPivot"
		(_skeleton if _skeleton != null else _glb_holder).add_child(_bat_pivot)
		# 원점 = 두 손으로 쥐는 위치, +Y = 배트 끝 방향
		_add_cyl(_bat_pivot, 0.030, 0.014, 0.32, Vector3(0.0, 0.24, 0.0), mat_bat)
		_add_cyl(_bat_pivot, 0.013, 0.013, 0.14, Vector3(0.0, 0.01, 0.0), mat_grip)
		_add_cyl(_bat_pivot, 0.030, 0.030, 0.012, Vector3(0, 0.382, 0), mat_trim)
		_add_cyl(_bat_pivot, 0.029, 0.029, 0.005, Vector3(0, 0.367, 0), mat_mask)
		for band: int in range(6):
			_add_cyl(_bat_pivot, 0.014, 0.014, 0.004, Vector3(0, -0.05 + band * 0.02, 0), mat_mask, Vector3(0, 0, 8))
		_bat_trail = MatchFx.Ribbon.new(Color(1.0, 1.0, 1.0, 0.6), 0.14)
		_bat_pivot.add_child(_bat_trail)
		_add_cyl(_bat_pivot, 0.022, 0.022, 0.015, Vector3(0.0, -0.065, 0.0), mat_grip)
	elif role == CharacterRole.CATCHER:
		var mitt_attach: Node3D = _attach_bone_holder("arm-left")
		var mitt: MeshInstance3D = MeshInstance3D.new()
		var mm: SphereMesh = SphereMesh.new()
		mm.radius = 0.082
		mm.height = 0.145
		mitt.mesh = mm
		mitt.material_override = mat_leather
		mitt.position = Vector3(HAND_REACH, 0.0, 0.03)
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


# =====================================================================
# GLB 자세: 오른손잡이 기준으로 정의하고 왼손잡이는 좌우를 뒤집는다.
# 좌표는 모델 기준 (+Z = 가슴 방향, +X = 왼팔 쪽). 손 위치와 배트 방향은 몸통 기준이라 몸통이 돌면 함께 돈다.
# =====================================================================

const HAND_REACH: float = 0.25 # 어깨에서 손까지 (모델 단위)
const SHOULDER_OFFSET: Vector3 = Vector3(0.0999, 0.1115, 0.0115) # 몸통 본 기준 왼쪽 어깨

## yaw: 몸 전체 방향(도), shift: 위치 이동(m), torso: 몸통 기울기(도), look: 시선(좌우, 상하 도 / 몸 방향과 무관)
## leg_l·leg_r: 다리 각도, hand_l·hand_r: 손 위치, bat: 배트 방향
static func _make_pose(yaw: float, shift: Vector3, torso: Vector3, look: Vector2, leg_l: Vector3, leg_r: Vector3, hand_l: Vector3, hand_r: Vector3, bat: Vector3 = Vector3.UP) -> Dictionary:
	return {"yaw": yaw, "shift": shift, "torso": torso, "look": look, "leg_l": leg_l, "leg_r": leg_r, "hand_l": hand_l, "hand_r": hand_r, "bat": bat, "plant": Vector2.ZERO, "foot_l": Vector3.ZERO, "foot_r": Vector3.ZERO}


## 발을 슬롯 기준 지점(y는 바닥에서 든 높이)에 붙인다. 몸이 돌거나 옮겨가도 발은 미끄러지지 않는다 (새 선수 모델만)
## plant: (왼발, 오른발) 붙이는 정도. 0이면 다리 각도대로 움직인다
static func _planted(p: Dictionary, foot_l: Vector3, foot_r: Vector3, plant := Vector2.ONE) -> Dictionary:
	p["plant"] = plant
	p["foot_l"] = foot_l
	p["foot_r"] = foot_r
	return p


static func _mirror_pose(p: Dictionary) -> Dictionary:
	var flip_rot: Vector3 = Vector3(1.0, -1.0, -1.0)
	var flip_pos: Vector3 = Vector3(-1.0, 1.0, 1.0)
	var m: Dictionary = _make_pose(
		-float(p["yaw"]), (p["shift"] as Vector3) * flip_pos, (p["torso"] as Vector3) * flip_rot, (p["look"] as Vector2) * Vector2(-1.0, 1.0),
		(p["leg_r"] as Vector3) * flip_rot, (p["leg_l"] as Vector3) * flip_rot,
		(p["hand_r"] as Vector3) * flip_pos, (p["hand_l"] as Vector3) * flip_pos, (p["bat"] as Vector3) * flip_pos
	)
	var pl: Vector2 = p.get("plant", Vector2.ZERO)
	m["plant"] = Vector2(pl.y, pl.x)
	m["foot_l"] = (p.get("foot_r", Vector3.ZERO) as Vector3) * flip_pos
	m["foot_r"] = (p.get("foot_l", Vector3.ZERO) as Vector3) * flip_pos
	if p.has("elbow"):
		m["elbow"] = p.elbow # 위팔 방향은 던지는 팔 기준이라 그대로 둔다
	return m


func _apply_pose(p: Dictionary) -> void:
	_pose = p
	if athlete != null:
		athlete.stance = _is_idling
		athlete.pose(_glb_holder,p,0.0,self is FieldPlayer)
		return
	_glb_holder.rotation_degrees = Vector3(0.0, float(p["yaw"]), 0.0)
	_glb_holder.position = (p["shift"] as Vector3) + Vector3(0.0, _get_glb_stance_y_offset(), 0.0)
	if _skeleton == null:
		return
	_set_bone_euler_deg("torso", p["torso"] as Vector3)
	_set_bone_euler_deg("leg-left", p["leg_l"] as Vector3)
	_set_bone_euler_deg("leg-right", p["leg_r"] as Vector3)
	_aim_arm("arm-left", p["hand_l"] as Vector3, 1.0)
	_aim_arm("arm-right", p["hand_r"] as Vector3, -1.0)
	# 시선은 몸이 돌아도 목표(투수·포수)에 고정하되 목이 꺾이지 않을 만큼만 돌린다
	if _bone_idx.has("head"):
		var look: Vector2 = p["look"] as Vector2
		var torso_rot: Vector3 = p["torso"] as Vector3
		var neck_yaw: float = clampf(wrapf(look.x - float(p["yaw"]) - torso_rot.y, -180.0, 180.0), -85.0, 85.0)
		var want: Basis = Basis.from_euler(Vector3(deg_to_rad(look.y), deg_to_rad(torso_rot.y + neck_yaw), 0.0))
		var torso_b: Basis = Basis.from_euler(torso_rot * (PI / 180.0))
		# 모자와 마스크도 머리 본을 따라 함께 줄인다.
		_skeleton.set_bone_pose_scale(int(_bone_idx["head"]), Vector3.ONE * 0.59)
		_skeleton.set_bone_pose_rotation(int(_bone_idx["head"]), (torso_b.inverse() * want).get_rotation_quaternion())
	_place_bat(p["bat"] as Vector3)


## 팔 본은 관절이 하나라 손이 목표 지점에 닿도록 방향을 맞추고 길이를 조금 늘이거나 줄인다.
func _aim_arm(bone_name: String, hand: Vector3, side: float) -> void:
	if not _bone_idx.has(bone_name):
		return
	var reach: Vector3 = hand - SHOULDER_OFFSET * Vector3(side, 1.0, 1.0)
	var idx: int = int(_bone_idx[bone_name])
	_skeleton.set_bone_pose_rotation(idx, Quaternion(Vector3(side, 0.0, 0.0), reach.normalized()))
	_skeleton.set_bone_pose_scale(idx, Vector3(clampf(reach.length() / HAND_REACH, 0.75, 1.6), 0.88, 0.88))


func _place_bat(dir: Vector3) -> void:
	if _bat_pivot == null or _skeleton == null or not _bone_idx.has("torso"):
		return
	var torso_xf: Transform3D = _skeleton.get_bone_global_pose(int(_bone_idx["torso"]))
	var grip: Vector3 = ((_pose["hand_l"] as Vector3) + (_pose["hand_r"] as Vector3)) * 0.5
	_bat_pivot.transform = Transform3D(Basis(Quaternion(Vector3.UP, (torso_xf.basis * dir).normalized())), torso_xf * grip)


## keys: [[도달 시각(초), 자세], ...]. 지금 자세에서 이어서 움직인다.
func _play_poses(keys: Array) -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = create_tween()
	var prev_t: float = 0.0
	var from: Dictionary = _pose
	for key: Array in keys:
		var target: Dictionary = _mirror_pose(key[1] as Dictionary) if is_left_handed else key[1] as Dictionary
		var rates: Vector2 = key[2] if key.size()>2 else Vector2(.45,.45)
		_active_tween.tween_method(_blend_pose.bind(from, target, rates), 0.0, 1.0, float(key[0]) - prev_t)
		prev_t = float(key[0])
		from = target


func _blend_pose(t: float, a: Dictionary, b: Dictionary, rates := Vector2(.45,.45)) -> void:
	if athlete != null:
		# Cubic Hermite endpoints let the wrist carry speed through release.
		t = smoothstep(0,1,t) + t*(1.0-t)*lerpf(rates.x,-rates.y,t)
	var out: Dictionary = {}
	for k: String in b.keys():
		out[k] = lerp(a.get(k, b[k]), b[k], t)
	if a.has("elbow") or b.has("elbow"): # 위팔 지정은 서서히 들어오고 빠진다
		out["elbow"] = lerp(a.get("elbow", Vector3.ZERO) as Vector3, b.get("elbow", Vector3.ZERO) as Vector3, t)
	var d0: Vector3 = (a["bat"] as Vector3).normalized()
	var d1: Vector3 = (b["bat"] as Vector3).normalized()
	out["bat"] = d0.slerp(d1, t)
	_apply_pose(out)
	if _swinging and _bat_trail != null and is_inside_tree():
		_bat_trail.add(_bat_pivot.to_global(Vector3(0.0, 0.14, 0.0)), _bat_pivot.to_global(Vector3(0.0, 0.40, 0.0)))


# --- 타격 (투수는 +X 쪽, 홈플레이트는 +Z 쪽) ---

const BATTER_FRONT_FOOT := Vector3(0.30, 0.0, -0.02) # 타자 기준 앞발(투수 쪽 +X, 홈플레이트 쪽 +Z)
const BATTER_BACK_FOOT := Vector3(-0.30, 0.0, 0.02)


func _batting_stance() -> Dictionary:
	# 손은 뒤쪽 어깨 높이, 배트는 머리 뒤로 비스듬히 세우고 무릎을 살짝 굽힌다. 두 발은 타석 박스 안 제자리에 붙인다
	var grip: Vector3 = Vector3(-0.18, 0.20, 0.16)
	var p: Dictionary = _make_pose(0.0, Vector3(0.0, -0.06, 0.0), Vector3(8.0, -14.0, 0.0), Vector2(84.0, 2.0), Vector3(0.0, 0.0, 18.0), Vector3(0.0, 0.0, -18.0), grip, grip + Vector3(-0.02, 0.05, 0.0), Vector3(-0.45, 0.85, -0.28))
	var front := BATTER_FRONT_FOOT
	match batting_form:
		PlayerData.BattingForm.OPEN_STANCE:
			p["yaw"] = 30.0
			p["leg_l"] = Vector3(10.0, 0.0, 26.0)
			front = Vector3(0.26, 0.0, -0.18)
		PlayerData.BattingForm.CLOSED_STANCE:
			p["yaw"] = -26.0
			p["leg_l"] = Vector3(-16.0, 0.0, 24.0)
			front = Vector3(0.30, 0.0, 0.16)
		PlayerData.BattingForm.HIGH_LEG_KICK:
			p["leg_l"] = Vector3(0.0, 0.0, 8.0)
			p["leg_r"] = Vector3(0.0, 0.0, -10.0)
			p["hand_l"] = Vector3(-0.16, 0.20, 0.20)
			p["hand_r"] = Vector3(-0.18, 0.25, 0.20)
			p["bat"] = Vector3(-0.22, 0.95, 0.05)
		PlayerData.BattingForm.CROUCHED:
			p["shift"] = Vector3(0.0, -0.11, 0.0)
			p["torso"] = Vector3(26.0, -16.0, 0.0)
			p["leg_l"] = Vector3(0.0, 0.0, 40.0)
			p["leg_r"] = Vector3(0.0, 0.0, -40.0)
			p["bat"] = Vector3(-0.75, 0.55, -0.20)
			front = Vector3(0.38, 0.0, 0.0)
	_planted(p, front, BATTER_BACK_FOOT)
	p["torso"].x += _build_bias * 7.0
	p["bat"].x -= _build_bias * 0.24
	p["leg_l"].z += _build_bias * 5.0
	p["leg_r"].z -= _build_bias * 5.0
	return p


## 공이 날아오는 동안 체중을 뒤로 옮기고 앞발을 드는 준비 동작
func _batting_load() -> Dictionary:
	var p: Dictionary = _batting_stance()
	p["yaw"] = float(p["yaw"]) * 0.4 - 8.0
	p["shift"] = (p["shift"] as Vector3) + Vector3(-0.08, 0.0, 0.0)
	p["torso"] = (p["torso"] as Vector3) + Vector3(0.0, -16.0, 0.0)
	p["hand_l"] = (p["hand_l"] as Vector3) + Vector3(-0.04, 0.02, -0.03)
	p["hand_r"] = (p["hand_r"] as Vector3) + Vector3(-0.04, 0.02, -0.03)
	p["bat"] = Vector3(-0.35, 0.80, -0.45)
	var foot: Vector3 = p["foot_l"]
	match batting_form:
		PlayerData.BattingForm.HIGH_LEG_KICK:
			p["leg_l"] = Vector3(-88.0, 0.0, 6.0)
			p["shift"] = Vector3(-0.12, 0.02, 0.0)
			p["foot_l"] = Vector3(foot.x - 0.14, 0.40, foot.z + 0.04)
		PlayerData.BattingForm.CROUCHED:
			p["leg_l"] = Vector3(-12.0, 0.0, 36.0)
			p["foot_l"] = Vector3(foot.x - 0.04, 0.06, foot.z)
		_:
			p["leg_l"] = Vector3(-36.0, 0.0, 16.0)
			p["foot_l"] = Vector3(foot.x - 0.08, 0.13, foot.z + 0.02)
	return p


func play_bat_load(duration_sec: float = 0.3, commit_at := -1.0) -> void:
	if not _using_external_glb or _glb_holder == null or role != CharacterRole.BATTER:
		return
	_is_idling = false
	var coil := _batting_load()
	if athlete == null:
		_play_poses([[duration_sec, coil]])
		return
	var stride := coil.duplicate()
	stride.foot_l = _batting_stance().foot_l + Vector3(0.18, 0.0, 0.03)
	stride.leg_l = Vector3(0,0,30)
	stride.shift.x += 0.09
	stride.yaw += 18.0
	stride.torso.y -= 10.0
	stride.hand_l.y -= 0.035
	stride.hand_r.y -= 0.035
	stride.bat = Vector3(-0.75,0.50,-0.38)
	# Brace before turning. Only commit the barrel if a swing is decided.
	var plant_at := minf(duration_sec,commit_at*.69) if commit_at > 0 else duration_sec
	var keys := [[plant_at*.60,coil],[plant_at,stride]]
	if commit_at > 0:
		var turn := stride.duplicate()
		turn.yaw = 23.0
		turn.torso.y = -7.0
		turn.hand_l = Vector3(-.147,.117,.204)
		turn.hand_r = Vector3(-.19,.146,.214)
		turn.bat = Vector3(-.96,.235,-.19)
		turn.foot_r.y = .025
		var launch := turn.duplicate()
		launch.yaw = 32.0
		launch.torso.y = 18.0
		launch.hand_l = Vector3(-.054,.061,.246)
		launch.hand_r = Vector3(-.104,.071,.25)
		launch.bat = Vector3(-.969,-.104,.206)
		keys.append([lerpf(plant_at,commit_at,.58),turn,Vector2(.36,1.38)])
		keys.append([commit_at,launch,Vector2(.82,1.52)])
	_play_poses(keys)


# --- 투구 (홈플레이트는 +Z 쪽) ---

func _pitching_set() -> Dictionary:
	var hold_l: Vector3 = Vector3(0.03, 0.07, 0.21)
	var hold_r: Vector3 = Vector3(-0.03, 0.06, 0.21)
	var sideways: bool = pitching_form == PlayerData.PitchingForm.NO_WINDUP
	return _make_pose(-80.0 if sideways else -14.0, Vector3.ZERO, Vector3(16.0 if pitching_form == PlayerData.PitchingForm.UNDERHAND else 3.0, 0.0, 0.0), Vector2.ZERO, Vector3(0.0, 0.0, 14.0 if sideways else 6.0), Vector3(0.0, 0.0, -14.0 if sideways else -6.0), hold_l, hold_r)


## 던지는 손 위치: 몸통이 얼마나 기울든 앞에서 봤을 때 팔이 수평에서 up_deg도가 되게 한다 (오른손 기준)
static func _throwing_hand(torso: Vector3, up_deg: float, forward: float, reach: float) -> Vector3:
	var dir: Vector3 = Vector3(-cos(deg_to_rad(up_deg)), sin(deg_to_rad(up_deg)), forward).normalized()
	return SHOULDER_OFFSET * Vector3(-1.0, 1.0, 1.0) + Basis.from_euler(torso * (PI / 180.0)).inverse() * dir * HAND_REACH * reach


## 폼별 [다리 들기, 팔 뒤로 빼기, 릴리즈, 팔로스루] 자세
func _pitching_motion() -> Array[Dictionary]:
	var lift: Dictionary = _pitching_set()
	lift["yaw"] = -88.0
	lift["shift"] = Vector3(0.0, 0.0, -0.04)
	lift["leg_l"] = Vector3(-92.0, 0.0, 0.0)
	lift["leg_r"] = Vector3.ZERO
	# 쓰리쿼터: 팔을 비스듬히(약 50도) 든다
	var arm_deg: float = 50.0 # 릴리즈 때 팔 각도. 수평 = 0, 머리 위 = 90
	var back_deg: float = 38.0 # 뒤로 뺐을 때 팔 각도
	var lean: Vector3 = Vector3(0.0, -8.0, 4.0)
	var rel_torso: Vector3 = Vector3(22.0, 10.0, -14.0)
	var follow_hand: Vector3 = Vector3(0.12, -0.06, 0.24)
	var drop: float = -0.07
	var stride: float = 44.0
	match pitching_form:
		PlayerData.PitchingForm.OVERHAND: # 몸을 반대쪽으로 기울이고 팔을 머리 위로 세운다
			lift["torso"] = Vector3(-10.0, 0.0, 0.0)
			lift["leg_l"] = Vector3(-110.0, 0.0, 0.0)
			arm_deg = 76.0
			back_deg = 62.0
			lean = Vector3(-4.0, -8.0, 16.0)
			rel_torso = Vector3(20.0, 6.0, -26.0)
			follow_hand = Vector3(0.08, -0.14, 0.22)
		PlayerData.PitchingForm.SIDEARM: # 어깨와 팔이 땅과 나란하다
			lift["torso"] = Vector3(10.0, -14.0, 0.0)
			arm_deg = 3.0
			back_deg = 6.0
			lean = Vector3(10.0, -14.0, 0.0)
			rel_torso = Vector3(20.0, 14.0, 4.0)
			follow_hand = Vector3(0.20, 0.06, 0.20)
			drop = -0.10
		PlayerData.PitchingForm.UNDERHAND: # 몸을 깊이 숙이고 팔을 아래에서 위로 올린다
			lift["torso"] = Vector3(6.0, -7.0, 0.0)
			lift["leg_l"] = Vector3(-70.0, 0.0, 0.0)
			arm_deg = -39.0
			back_deg = 4.0
			lean = Vector3(34.0, -14.0, 8.0)
			rel_torso = Vector3(47.0, 14.0, 31.0)
			follow_hand = Vector3(0.16, 0.18, 0.22)
			drop = -0.13
			stride = 50.0
		PlayerData.PitchingForm.NO_WINDUP:
			lift["yaw"] = -80.0
			lift["leg_l"] = Vector3(-34.0, 0.0, 10.0)
	if athlete == null:
		var cock0: Dictionary = _make_pose(-72.0, Vector3(0.0, drop, 0.22), lean, Vector2.ZERO, Vector3(0.0, 0.0, stride + 8.0), Vector3(0.0, 0.0, -26.0), Vector3(0.34, 0.14, 0.06), _throwing_hand(lean, back_deg, -0.2, 1.3))
		var release0: Dictionary = _make_pose(-6.0, Vector3(0.0, drop, 0.42), rel_torso, Vector2.ZERO, Vector3(-stride, 0.0, 6.0), Vector3(stride - 4.0, 0.0, -6.0), Vector3(0.20, 0.02, 0.14), _throwing_hand(rel_torso, arm_deg, 0.35, 1.5))
		var follow0: Dictionary = _make_pose(14.0, Vector3(0.0, drop, 0.52), rel_torso + Vector3(18.0, 26.0, 0.0), Vector2.ZERO, Vector3(-30.0, 0.0, 6.0), Vector3(66.0, 0.0, -10.0), Vector3(0.24, 0.02, 0.02), follow_hand)
		return [lift, cock0, release0, follow0]
	# 새 선수 모델: 디딤발은 투수판에, 내딛는 발은 홈 쪽 키의 약 75%에 붙인다.
	# 다리 들기(무릎을 벨트 위로, 상체는 곧게) → 내딛기(어깨 닫고 공을 머리 뒤로, 글러브는 홈으로) → 릴리즈(앞 무릎 위로 몸을 숙인다) → 팔로스루(상체를 깊이 숙이고 뒷다리가 들린다)
	var reach: float = stride / 44.0 * 1.38
	var pivot := Vector3(0.0, 0.0, 0.04)
	var front := Vector3(-0.08, 0.0, reach)
	lift["shift"] = Vector3(0.0, 0.0, 0.09)
	lift["hand_l"] = Vector3(0.028, 0.185, 0.19)
	lift["hand_r"] = Vector3(-0.025, 0.18, 0.20)
	lift["leg_l"] = (lift["leg_l"] as Vector3) - Vector3(14.0, 0.0, 0.0)
	var knee := 0.21 if pitching_form == PlayerData.PitchingForm.NO_WINDUP else 0.72
	_planted(lift, Vector3(-0.29, knee, 0.30), pivot)
	var cock: Dictionary = _make_pose(-64.0, Vector3(0.0, drop, reach * 0.42), lean + Vector3(4.0, -16.0, 0.0), Vector2.ZERO, Vector3(0.0, 0.0, 30.0), Vector3(0.0, 0.0, -30.0), Vector3(0.32, 0.15, 0.20), _throwing_hand(lean + Vector3(4.0, -16.0, 0.0), back_deg + 22.0, -0.9, 1.05))
	# Bent throwing elbow, glove still pointing at the target.
	var low_slot := pitching_form in [PlayerData.PitchingForm.UNDERHAND, PlayerData.PitchingForm.SIDEARM]
	cock.hand_r = Vector3(-0.31,0.12,-0.10) if low_slot else Vector3(-0.209,0.215,-0.095)
	cock.hand_l = Vector3(0.32,0.12,0.10)
	_planted(cock, front, pivot)
	var release: Dictionary = _make_pose(-4.0, Vector3(0.0, drop, reach * 0.68), rel_torso + Vector3(8.0, 0.0, 0.0), Vector2.ZERO, Vector3(-30.0, 0.0, 6.0), Vector3(30.0, 0.0, -6.0), Vector3(0.14, 0.03, 0.20), _throwing_hand(rel_torso + Vector3(8.0, 0.0, 0.0), arm_deg, 1.0, 1.35))
	release.hand_l = Vector3(.164,.074,.123)
	_planted(release, front, Vector3(0.02, 0.08, 0.48)) # 뒷발은 끌려 나오며 발끝으로 선다
	var follow: Dictionary = _make_pose(22.0, Vector3(0.0, drop, reach * 0.80), rel_torso + Vector3(34.0, 26.0, 0.0), Vector2(0.0, -10.0), Vector3(-20.0, 0.0, 6.0), Vector3(60.0, 0.0, -10.0), Vector3(0.18, -0.02, 0.10), follow_hand + Vector3(0.04, -0.10, 0.0))
	follow.hand_l = Vector3(0.216,0.052,0.105)
	follow.hand_r = Vector3(0.079,-0.064,0.345) if not low_slot else Vector3(0.06,0.06,0.35)
	_planted(follow, front, Vector3(-0.19, 1.265, reach * 0.38)) # 뒷다리가 뒤로 높이 들린다
	var path := _arm_path()
	_set_arm(cock, path.plant)
	_set_arm(release, path.release)
	# 놓는 순간 몸통을 앞으로 깊이 숙이고 글러브 쪽으로 기울여 팔 높이를 만든다
	release.torso += Vector3(14.0, 0.0, {PlayerData.PitchingForm.OVERHAND: -16.0, PlayerData.PitchingForm.SIDEARM: -10.0, PlayerData.PitchingForm.UNDERHAND: 4.0}.get(pitching_form, -18.0))
	_set_arm(follow, path.follow)
	follow.torso.x += 12.0 # 던진 뒤 가슴이 앞 무릎 위로 깊이 숙여진다
	return [lift, cock, release, follow]


## 던지는 팔의 단계별 [위팔, 팔뚝] 방향. 가슴 기준이고 x는 던지는 팔 바깥쪽, y는 위, z는 가슴 앞.
## 바우어 영상: 팔을 아래·뒤로 뺐다가(drive) 팔꿈치를 어깨 높이로 들고 팔뚝을 세운다(plant).
## 몸통이 돌 때 팔뚝이 뒤로 눕고(layback) 팔꿈치부터 앞으로 나와(accel) 거의 펴진 채 놓는다(release).
## 위팔은 어깨선 위로 많이 들지 않는다. 팔 높이는 몸통 기울기가 만든다.
## 해키머 영상(언더): 팔을 뒤로 높이 들었다가 몸을 깊이 숙이며 허리 아래로 휘둘러 놓는다.
func _arm_path() -> Dictionary:
	var e: float = {PlayerData.PitchingForm.OVERHAND: 0.75, PlayerData.PitchingForm.SIDEARM: 0.16}.get(pitching_form, 0.5)
	if pitching_form == PlayerData.PitchingForm.UNDERHAND:
		return {
			"drive": [Vector3(0.5, -0.75, -0.45), Vector3(0.25, -0.9, -0.35)],
			"plant": [Vector3(0.85, 0.5, -0.35), Vector3(0.1, 1.0, 0.05)],
			"layback": [Vector3(1.0, 0.05, -0.2), Vector3(0.1, 0.1, -1.0)],
			"accel": [Vector3(0.85, -0.45, 0.25), Vector3(0.35, -0.5, 0.75)],
			"release": [Vector3(1.0, -0.05, 0.2), Vector3(0.85, 0.0, 0.55)],
			"whip": [Vector3(0.15, -0.75, 0.65), Vector3(-0.2, -0.5, 0.85)],
			"follow": [Vector3(-0.3, -0.75, 0.55), Vector3(-0.6, -0.55, 0.55)],
		}
	return {
		"drive": [Vector3(0.55, -0.7, -0.45), Vector3(0.3, -0.85, -0.45)],
		"plant": [Vector3(1.0, e * 0.6, -0.3), Vector3(0.05, 1.0, -0.05)],
		"layback": [Vector3(1.0, e, 0.0), Vector3(0.0, 0.45, -0.9)],
		"accel": [Vector3(1.0, e, 0.05), Vector3(0.3, 0.8, 0.5)],
		"release": [Vector3(1.0, e, 0.15), Vector3(0.85, e + 0.12, 0.5)], # 위팔은 어깨선 그대로, 팔꿈치는 거의 편다
		"whip": [Vector3(0.2, -0.25, 1.0), Vector3(-0.1, -0.5, 0.9)],
		"follow": [Vector3(-0.35, -0.6, 0.75), Vector3(-0.55, -0.7, 0.4)],
	}


func _set_arm(p: Dictionary, upper_fore: Array) -> void:
	p["hand_r"] = athlete.arm_pose(upper_fore[0], upper_fore[1])
	p["elbow"] = (upper_fore[0] as Vector3).normalized()


## 팔로스루 뒤 타구에 대비하는 자세. 앞발 옆으로 뒷발을 가져와 홈을 바라본다
func _pitch_ready() -> Dictionary:
	var reach: float = (50.0 if pitching_form == PlayerData.PitchingForm.UNDERHAND else 44.0) / 44.0 * 1.38
	var ready := _make_pose(0.0, Vector3(0.0, -0.08, reach - 0.12), Vector3(22.0, 0.0, 0.0), Vector2.ZERO, Vector3(-9.0, 0.0, 18.0), Vector3(6.0, 0.0, -18.0), Vector3(0.07, 0.0, 0.21), Vector3(-0.08, 0.0, 0.21))
	return _planted(ready, Vector3(0.20, 0.0, reach - 0.04), Vector3(-0.30, 0.0, reach - 0.16))


func _standing_pose() -> Dictionary:
	match role:
		CharacterRole.PITCHER:
			return _pitching_set()
		CharacterRole.BATTER:
			return _batting_stance()
		CharacterRole.CATCHER:
			return _make_pose(0.0, Vector3.ZERO, Vector3(20.0, 0.0, 0.0), Vector2.ZERO, Vector3(-62.0, 0.0, 26.0), Vector3(-62.0, 0.0, -26.0), Vector3(0.04, 0.09, 0.28), Vector3(-0.15, -0.01, 0.19))
	return _make_pose(0.0, Vector3.ZERO, Vector3(16.0, 0.0, 0.0), Vector2.ZERO, Vector3(0.0, 0.0, 8.0), Vector3(0.0, 0.0, -8.0), Vector3(0.15, -0.06, 0.16), Vector3(-0.15, -0.06, 0.16))


func _reset_all_bones() -> void:
	if _skeleton == null:
		return
	for bname: String in _bone_idx.keys():
		var idx: int = int(_bone_idx[bname])
		_skeleton.set_bone_pose_position(idx, _skeleton.get_bone_rest(idx).origin)
		_skeleton.set_bone_pose_rotation(idx, _bone_rest_rot[bname] as Quaternion)
		_skeleton.set_bone_pose_scale(idx, Vector3.ONE)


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
	if athlete != null:
		return athlete.hand_world(false)
	var arm: String = "arm-left" if is_left_handed else "arm-right"
	if _skeleton != null and _bone_idx.has(arm):
		var bone: Transform3D = _skeleton.get_bone_global_pose(int(_bone_idx[arm]))
		return _skeleton.to_global(bone * Vector3(HAND_REACH if is_left_handed else -HAND_REACH, 0, 0))
	if _release_socket != null and _release_socket.is_inside_tree():
		return _release_socket.global_position
	return global_position + Vector3(0.25, 1.85, 0.65)


func get_bat_contact_world_position() -> Vector3:
	if athlete != null and _bat_pivot != null:
		return _bat_pivot.to_global(Vector3.UP * athlete.barrel_distance)
	if _bat_socket != null and _bat_socket.is_inside_tree():
		return _bat_socket.global_position
	return global_position + Vector3(0.6, 0.90, 0.0)


func receive_pitch(world: Vector3, progress: float) -> void:
	if athlete == null or role != CharacterRole.CATCHER:
		return
	var local := to_local(world)
	athlete.receive = smoothstep(0.32, 1.0, progress)
	athlete.glove_open = lerpf(0.35, 1.0, smoothstep(0.2, 0.6, progress)) # 공이 오면 미트를 활짝 벌린다
	athlete.block = (1.0 - smoothstep(0.24, 0.56, local.y)) * athlete.receive
	athlete.mitt_target = Vector3(clampf(local.x,-0.5,0.5),clampf(local.y,0.18,1.56),0.61)
	_pose.look = Vector2(rad_to_deg(atan2(local.x,0.95)),clampf((1.0-local.y)*39.0,-25,30)) * athlete.receive
	_pose.torso.x = 20.0 + athlete.block * 23.0
	_apply_pose(_pose)


func play_idle() -> void:
	if athlete != null:
		athlete.receive = 0.0
		athlete.block = 0.0
		athlete.glove_open = 0.35
		athlete.mitt_target = Vector3.INF
	_is_idling = true
	_swinging = false
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	if _bat_pivot != null:
		_bat_pivot.show()
	var side_sign: float = -1.0 if is_left_handed else 1.0

	if _using_external_glb and _glb_holder != null:
		_reset_all_bones()
		# 심판·포수는 왼손잡이로 설정되지 않으므로 좌우 반전은 투수와 타자에게만 쓰인다
		_apply_pose(_mirror_pose(_standing_pose()) if is_left_handed else _standing_pose())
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


var is_trotting: bool = false


## 홈런을 치고 한 팔을 들고 가볍게 뛴다
func play_trot() -> void:
	is_trotting = true
	var a: Dictionary = _make_pose(0.0, Vector3(0.0, 0.05, 0.0), Vector3(6.0, 8.0, 0.0), Vector2.ZERO, Vector3(-46.0, 0.0, 4.0), Vector3(40.0, 0.0, -4.0), Vector3(0.17, -0.02, -0.12), Vector3(-0.15, 0.40, 0.06))
	var b: Dictionary = _make_pose(0.0, Vector3(0.0, 0.05, 0.0), Vector3(6.0, -8.0, 0.0), Vector2.ZERO, Vector3(40.0, 0.0, 4.0), Vector3(-46.0, 0.0, -4.0), Vector3(0.15, 0.0, 0.18), Vector3(-0.17, 0.36, 0.02))
	_loop_poses([[0.17, a], [0.34, b]])


## 소개 카드용: 배트 없이 정면을 보고 선다
func play_portrait() -> void:
	_is_idling = false
	if _bat_pivot != null:
		_bat_pivot.hide()
	if _skeleton != null:
		var hand := Vector3(0.19, -0.085, 0.035)
		_apply_pose(_make_pose(0.0, Vector3.ZERO, Vector3.ZERO, Vector2.ZERO, Vector3(0.0, 0.0, 8.0), Vector3(0.0, 0.0, -8.0), hand, hand * Vector3(-1, 1, 1)))
		# 기본 모델의 양팔을 옆구리 밖에 둔다. 반복 표시해도 어깨가 더 벌어지지 않게 원래 위치를 기준으로 한다.
		if custom_model_scene == null:
			for arm: String in ["arm-left", "arm-right"]:
				if not _bone_idx.has(arm):
					continue
				var idx: int = _bone_idx[arm]
				var shoulder := _skeleton.get_bone_rest(idx).origin
				shoulder.x += signf(shoulder.x) * 0.061
				shoulder.y += 0.026
				_skeleton.set_bone_pose_position(idx, shoulder)
				_skeleton.set_bone_pose_scale(idx, Vector3(_skeleton.get_bone_pose_scale(idx).x, 0.76, 0.76))
				var holder := _skeleton.get_node_or_null("Attach_" + arm)
				if holder != null and not holder.has_node("SleeveCap"):
					var cap := MeshInstance3D.new()
					cap.name = "SleeveCap"
					var mesh := SphereMesh.new()
					mesh.radius = 0.067
					mesh.height = 0.134
					cap.mesh = mesh
					cap.material_override = _make_mat(jersey_primary_color.lerp(Color.WHITE, 0.22), 0.85)
					holder.add_child(cap)


## 배트를 놓고 1루로 뛰어나간다
func play_run_out() -> void:
	if _skeleton == null or _bat_pivot == null:
		return
	if athlete != null:
		_bat_pivot.hide()
	var bat := Node3D.new()
	for child: Node in _bat_pivot.get_children():
		if child is MeshInstance3D and not child is MatchFx.Ribbon:
			bat.add_child(child.duplicate())
	bat.top_level = true
	get_parent().add_child(bat)
	bat.global_transform = _bat_pivot.global_transform
	var land: Vector3 = Vector3(bat.global_position.x * 1.5, 0.04 if athlete != null else 0.12, bat.global_position.z + 0.9)
	var fall: Tween = bat.create_tween()
	fall.set_parallel(true)
	fall.tween_property(bat, "global_position", land, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fall.tween_property(bat, "rotation", Vector3(PI * 0.5, bat.rotation.y + 4.0, PI), 0.5)
	fall.chain().tween_interval(3.0)
	fall.chain().tween_callback(bat.queue_free)
	var left: Dictionary = _make_pose(0.0, Vector3(0.0, 0.04, 0.0), Vector3(20.0, 10.0, 0.0), Vector2.ZERO, Vector3(-56.0, 0.0, 4.0), Vector3(50.0, 0.0, -4.0), Vector3(0.16, 0.0, -0.16), Vector3(-0.15, 0.06, 0.20))
	var right: Dictionary = _make_pose(0.0, Vector3(0.0, 0.04, 0.0), Vector3(20.0, -10.0, 0.0), Vector2.ZERO, Vector3(50.0, 0.0, 4.0), Vector3(-56.0, 0.0, -4.0), Vector3(0.15, 0.06, 0.20), Vector3(-0.16, 0.0, -0.16))
	_loop_poses([[0.13, left], [0.26, right]])


## 두 팔을 들고 제자리에서 뛴다
func play_celebrate() -> void:
	is_trotting = false
	var down: Dictionary = _make_pose(0.0, Vector3(0.0, -0.04, 0.0), Vector3(8.0, 0.0, 0.0), Vector2.ZERO, Vector3(-10.0, 0.0, 10.0), Vector3(-10.0, 0.0, -10.0), Vector3(0.20, 0.24, 0.16), Vector3(-0.20, 0.24, 0.16))
	var up: Dictionary = _make_pose(0.0, Vector3(0.0, 0.34, 0.0), Vector3(-6.0, 0.0, 0.0), Vector2(0.0, -10.0), Vector3(14.0, 0.0, 14.0), Vector3(14.0, 0.0, -14.0), Vector3(0.18, 0.42, 0.04), Vector3(-0.18, 0.42, 0.04))
	var beat: float = 0.24 + (_look_id % 5) * 0.012 # 모두 똑같이 뛰지 않게
	_loop_poses([[beat, up], [beat * 2.0, down]])


func _loop_poses(keys: Array) -> void:
	if _skeleton == null:
		return
	_is_idling = false
	if _bat_pivot != null:
		_bat_pivot.hide()
	_apply_pose(_mirror_pose(keys.back()[1]) if is_left_handed else keys.back()[1])
	_play_poses(keys)
	_active_tween.set_loops()


func play_pitch_windup(duration_sec: float = -1.0) -> void:
	_is_idling = false
	var dur: float = duration_sec if duration_sec > 0.0 else get_recommended_windup_sec()
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	var side_sign: float = -1.0 if is_left_handed else 1.0

	if _using_external_glb and _skeleton != null:
		var m: Array[Dictionary] = _pitching_motion()
		if athlete == null:
			_play_poses([[dur * 0.48, m[0]], [dur * 0.60, m[0]], [dur * 0.9, m[1]], [dur, m[2]]])
			return
		# Move the hips down the mound while the shoulders stay closed.
		var drive := m[0].duplicate()
		drive.shift = Vector3(-.038,-.092,m[1].shift.z * .63)
		drive.foot_l = Vector3(-0.04,0.17,m[1].foot_l.z * 0.59)
		drive.hand_l = Vector3(0.27,0.045,0.11)
		drive.hand_r = Vector3(-0.265,-0.084,0.081)
		drive.leg_l = Vector3(-28,0,23)
		drive.yaw = -73.0
		drive.torso.y = -19.0
		var gather := m[0].duplicate()
		gather.shift.z += .094
		gather.yaw = -85.0
		gather.torso.y = -13.0
		gather.foot_l = Vector3(-0.29,0.38,0.52)
		gather.hand_l = Vector3(0.05,0.008,0.21)
		gather.hand_r = Vector3(-0.06,0.0,0.21)
		# Plant with the belt opening while the chest is still turned away.
		var plant := m[1].duplicate()
		plant.yaw = -49.0
		plant.torso.y = -38.0
		plant.shift.z = plant.foot_l.z*.446
		plant.foot_r.z = .108
		plant.hand_l = Vector3(.28,.119,.139)
		var rotate := plant.duplicate()
		rotate.yaw = -16.0
		rotate.shift.z = plant.foot_l.z*.565
		rotate.foot_r = Vector3(0.01,0.04,0.28)
		rotate.torso = plant.torso.lerp(m[2].torso,.39)
		rotate.torso.y = -31.0
		rotate.hand_l = Vector3(.151,.074,.133)
		var path := _arm_path()
		_set_arm(drive, path.drive)
		_set_arm(rotate, path.layback)
		# The front leg braces. Only now does the chest overtake the hips.
		# Reserve time for the arm even in the short slide-step delivery.
		var fire := minf(.082,dur*.125)
		var brace := dur - fire*2.10
		var peak := m[0].duplicate()
		peak.shift.z -= .048
		peak.torso.y -= 6.0
		var unwind := rotate.duplicate()
		unwind.yaw = -7.0
		unwind.shift = rotate.shift.lerp(m[2].shift,.58)
		unwind.torso = rotate.torso.lerp(m[2].torso,.65)
		unwind.foot_r = rotate.foot_r.lerp(m[2].foot_r,.54)
		unwind.hand_l = Vector3(.147,.055,.13)
		_set_arm(unwind, path.accel)
		_play_poses([[brace*.475,peak,Vector2(.18,.035)], [brace*.675,gather,Vector2(.09,1.34)],
			[brace*.85,drive,Vector2(.9,1.01)], [brace,plant,Vector2(.85,.83)],
			[dur-fire,rotate,Vector2(.88,1.22)], [dur-fire*.49,unwind,Vector2(.82,1.12)],
			[dur,m[2],Vector2(.74,1.29)]])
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
		var m: Array[Dictionary] = _pitching_motion()
		_apply_pose(_mirror_pose(m[2]) if is_left_handed else m[2])
		if athlete != null:
			var settle := m[3].duplicate()
			settle.foot_r = Vector3(-0.47,0.32,m[3].shift.z)
			settle.torso *= 0.62
			settle.hand_r = Vector3(-0.018,-0.092,0.29)
			var whip := m[2].duplicate()
			whip.yaw = 14.0
			whip.shift = m[2].shift.lerp(m[3].shift,0.52)
			whip.torso = m[2].torso.lerp(m[3].torso,0.54)
			whip.foot_r = m[2].foot_r.lerp(m[3].foot_r,0.23)
			whip.hand_l = m[3].hand_l
			var path := _arm_path()
			_set_arm(whip, path.whip)
			_set_arm(settle, path.follow)
			settle.hand_r = settle.hand_r.lerp(Vector3(-0.018,-0.092,0.29), 0.5)
			_play_poses([[.067,whip,Vector2(1.34,.68)],[.228,m[3],Vector2(1.48,.08)],
				[.445,settle,Vector2(.16,1.0)],[.735,_pitch_ready(),Vector2(.8,0)]])
		else:
			_play_poses([[0.23, m[3]]])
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


## aim: 배트가 지나갈 실제 위치, spot: 그 위치의 스트라이크존 좌표(오른쪽·위가 +), direction: 민 방향
func _bunt_pose() -> Dictionary:
	# 몸을 투수 쪽으로 열고 양손을 벌려 배럴을 손잡이보다 살짝 높인다.
	var axis := Vector3(-0.94, 0.12, 0.32).normalized()
	var grip := Vector3(0.08, 0.115, 0.25)
	return _make_pose(28.0, Vector3(0.10, -0.08, 0.16), Vector3(10, 42, 0), Vector2(90, 6),
		Vector3(0, 0, 32), Vector3(0, 0, -32), grip - axis * 0.055, grip + axis * 0.15, axis)


func prepare_bunt() -> void:
	if athlete != null and _bat_pivot != null:
		_bat_pivot.show()
	if not _using_external_glb or _skeleton == null:
		play_bat_swing("BUNT")
		return
	_is_idling = false
	_swinging = false
	_play_poses([[0.16, _bunt_pose()]])


func play_bat_swing(swing_mode: String = "CONTACT", aim: Vector3 = Vector3.INF, direction: Vector2 = Vector2.ZERO, spot: Vector2 = Vector2.ZERO) -> void:
	_is_idling = false
	_swinging = swing_mode != "BUNT"
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	var side_sign: float = -1.0 if is_left_handed else 1.0

	if _using_external_glb and _skeleton != null:
		var high: float = clampf(spot.y, -1.3, 1.3)
		var low: float = maxf(-high, 0.0)
		var outside: float = clampf(spot.x * side_sign, -1.3, 1.3)
		# 높은 공은 몸을 세우고, 낮은 공은 무릎을 굽히고, 바깥쪽은 몸을 숙여 팔을 뻗는다
		var reach := Vector3(0.0, high * 0.07, outside * 0.03)
		if swing_mode == "BUNT":
			var bunt := _bunt_pose()
			_bend(bunt, high, low, outside, reach)
			_contact_pose(bunt, aim)
			return
		var big: float = 1.25 if swing_mode == "POWER" else 1.0
		var drop: float = -0.10 if batting_form == PlayerData.BattingForm.CROUCHED else -0.05
		# 임팩트: 배트가 홈플레이트 위를 지나는 순간 → 팔로스루: 앞쪽 어깨 너머까지 감기
		# 앞발은 투수 쪽으로 내디뎌 단단히 버티고, 뒷발은 발끝으로 돌며 허리가 먼저 열린다. 끝에는 배트를 앞 어깨 너머 높이 감는다
		var stance: Dictionary = _batting_stance()
		var land: Vector3 = (stance["foot_l"] as Vector3) + Vector3(0.18, 0.0, 0.03)
		var back: Vector3 = stance["foot_r"] as Vector3
		var contact: Dictionary = _make_pose(34.0, Vector3(0.06, drop, 0.0), Vector3(12.0, 30.0, 0.0), Vector2(62.0, 12.0), Vector3(0.0, 0.0, 30.0), Vector3(14.0, 0.0, -26.0), Vector3(0.0, 0.04, 0.25), Vector3(-0.05, 0.06, 0.25), Vector3(-0.84, -0.10, 0.52))
		var through: Dictionary = _make_pose(58.0, Vector3(0.10, drop, 0.0), Vector3(4.0, 50.0 * big, -4.0), Vector2(84.0, 4.0), Vector3(0.0, 0.0, 30.0), Vector3(26.0, 0.0, -24.0), Vector3(0.14, 0.16, 0.22), Vector3(0.10, 0.19, 0.22), Vector3(0.85, 0.35, 0.40))
		var finish: Dictionary = _make_pose(72.0, Vector3(0.10, drop, 0.0), Vector3(-6.0 * big, 58.0 * big, -8.0), Vector2(84.0, 0.0), Vector3(0.0, 0.0, 28.0), Vector3(32.0, 0.0, -22.0), Vector3(0.17, 0.33, 0.10), Vector3(0.12, 0.37, 0.12), Vector3(0.30, -0.30, -0.90))
		_planted(contact, land, back + Vector3(0.02, 0.03, 0.02))
		_planted(through, land, back + Vector3(0.04, 0.07, 0.04))
		_planted(finish, land, back + Vector3(0.06, 0.09, 0.06))
		var turn: float = -outside * 12.0 - direction.x * side_sign * 18.0 # 몸쪽·당겨치기는 몸을 빨리 열고, 바깥쪽·밀어치기는 덜 연다
		for pose: Dictionary in [contact, through, finish]:
			_bend(pose, high, low, outside, reach)
			pose.yaw += turn
		through.bat.y += high * 0.45 + direction.y * 0.60
		finish.bat.y += direction.y * 0.70
		for hand: String in ["hand_l", "hand_r"]:
			through[hand].y += direction.y * 0.06
			finish[hand].y += direction.y * 0.10
		if direction.y > 0.0: # 어퍼: 몸을 젖히며 들어 올린다
			through.torso.x -= 14.0
			finish.torso.x -= 16.0
		_contact_pose(contact, aim)
		if athlete != null:
			through.hand_l = Vector3(0.078,0.155,0.33)
			through.hand_r = Vector3(0.044,0.18,0.34)
			through.bat = Vector3(-0.43,through.bat.y,0.88)
			finish.hand_l.x = .103
			finish.hand_r.x = .056
			finish.bat = Vector3(0.84,finish.bat.y + 0.45,0.39)
			var relax := finish.duplicate()
			relax.hand_l.y -= 0.09
			relax.hand_r.y -= 0.09
			relax.hand_l.z += .065
			relax.hand_r.z += .065
			relax.torso.y -= 14.0
			_play_poses([[.074,through,Vector2(1.13,.88)],[.25,finish,Vector2(1.65,.05)],[.62,relax,Vector2(.04,0)]])
		else:
			_play_poses([[0.13, through], [0.32, finish]])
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


func _bend(pose: Dictionary, high: float, low: float, outside: float, reach: Vector3) -> void:
	pose.torso.x += -high * 11.0 + outside * 8.0
	pose.shift.y -= low * 0.10
	pose.shift.z += maxf(outside, 0.0) * 0.18
	pose.leg_l.z += low * 16.0
	pose.leg_r.z -= low * 16.0
	pose.hand_l += reach
	pose.hand_r += reach


# 터치 순간의 조준점을 배트 축에 맞추고 그 자세에서 팔로스루를 시작한다.
func _contact_pose(pose: Dictionary, aim: Vector3) -> void:
	var from: Dictionary = _pose
	var contact: Dictionary = _mirror_pose(pose) if is_left_handed else pose
	_apply_pose(contact)
	if aim.is_finite() and _bat_pivot != null and _bone_idx.has("torso"):
		var torso: Transform3D = _skeleton.get_bone_global_pose(int(_bone_idx["torso"]))
		var local: Vector3 = torso.affine_inverse() * _skeleton.to_local(aim)
		var grip: Vector3 = (contact.hand_l + contact.hand_r) * 0.5
		var dir: Vector3 = (local - grip).normalized()
		var shift: Vector3 = (local - grip - dir * 0.30).limit_length(0.14)
		contact.hand_l += shift
		contact.hand_r += shift
		contact.bat = dir
		_apply_pose(contact)
	if athlete != null and aim.is_finite():
		athlete.align_contact(_glb_holder,contact,aim)
	if _swinging: # 준비 자세에서 공까지 배트가 지나온 길을 한 번에 남긴다
		for i: int in range(1, 7):
			_blend_pose(i / 6.0, from, contact)
	if athlete != null and aim.is_finite():
		if _swinging:
			athlete.align_contact(_glb_holder,contact,aim)
		_pose = contact

static var _foot_quad: PlaneMesh

func _add_contact_shadow() -> void:
	if not _foot_quad:
		_foot_quad = PlaneMesh.new()
		_foot_quad.size = Vector2(1.08,0.68)
		var shade := ShaderMaterial.new()
		shade.shader = Shader.new()
		shade.shader.code = """shader_type spatial;
render_mode unshaded, shadows_disabled;
void fragment(){
	ALBEDO = vec3(0.015,0.022,0.04);
	ALPHA = (1.-smoothstep(0.04,0.50,length(UV-0.5)))*0.36;
}"""
		_foot_quad.material = shade
	var contact := MeshInstance3D.new()
	contact.mesh = _foot_quad
	contact.position.y = 0.055
	contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(contact)

func strikeout_pose() -> void:
	if athlete == null or _pose.is_empty(): return
	var ready := _pitch_ready()
	var pump := ready.duplicate()
	pump.hand_r = Vector3(-0.24,0.29,0.28)
	pump.hand_l = Vector3(0.25,0.08,0.30)
	pump.torso = Vector3(10,-12,0)
	if is_left_handed: pump = _mirror_pose(pump)
	_play_poses([[0.24,ready],[0.42,pump],[0.76,ready]])


func close_mitt() -> void:
	if athlete == null or _pose.is_empty(): return
	athlete.glove_open = 0.1
	if athlete.mitt_target.is_finite(): athlete.mitt_target.z = 0.43
	_apply_pose(_pose)
