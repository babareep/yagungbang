class_name StadiumVisualSlot
extends Node3D
## 외부 .glb/.gltf 야구장 모델 교체 슬롯 + 업그레이드된 KBO 통일 규격(파크팩터 1.00) 3D 야구장.
## 좌표계: 홈플레이트 (0,0,0), 투수 마운드 (0, 0.25, -18.44), 중앙 펜스 (0, 0, -122).

@export var custom_stadium_scene: PackedScene = null

var _stadium_root: Node3D = null
var _scoreboard_label: Label3D = null


func _ready() -> void:
	rebuild_stadium()


func set_custom_stadium(scene_res: PackedScene) -> void:
	custom_stadium_scene = scene_res
	if is_inside_tree():
		rebuild_stadium()


func update_scoreboard_display(away_name: String, away_r: int, home_name: String, home_r: int, inning: int, is_top: bool, outs: int) -> void:
	if _scoreboard_label == null or not is_instance_valid(_scoreboard_label):
		return
	_scoreboard_label.text = "%s  %d  :  %d  %s\n%d회%s  |  %d OUT" % [
		away_name, away_r, home_r, home_name, inning, "초" if is_top else "말", outs,
	]


func rebuild_stadium() -> void:
	for child: Node in get_children():
		child.queue_free()

	_stadium_root = Node3D.new()
	_stadium_root.name = "StadiumRoot"
	add_child(_stadium_root)
	_scoreboard_label = null

	if custom_stadium_scene != null:
		var ext: Node = custom_stadium_scene.instantiate()
		_stadium_root.add_child(ext)
	else:
		_build_kbo_unified_prototype_stadium()


func _make_mat(col: Color, roughness: float = 0.85, emission_energy: float = 0.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = roughness
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = emission_energy
	return mat


func _build_kbo_unified_prototype_stadium() -> void:
	var mat_grass: StandardMaterial3D = _make_mat(Color(0.12, 0.43, 0.17, 1.0), 0.92)
	var mat_grass_stripe: StandardMaterial3D = _make_mat(Color(0.15, 0.49, 0.20, 1.0), 0.92)
	var mat_dirt: StandardMaterial3D = _make_mat(Color(0.60, 0.41, 0.24, 1.0), 0.95)
	var mat_warning_track: StandardMaterial3D = _make_mat(Color(0.50, 0.28, 0.18, 1.0), 0.95)
	var mat_white: StandardMaterial3D = _make_mat(Color(0.96, 0.96, 0.96, 1.0), 0.5)
	var mat_fence: StandardMaterial3D = _make_mat(Color(0.06, 0.22, 0.15, 1.0), 0.65)
	var mat_yellow: StandardMaterial3D = _make_mat(Color(0.98, 0.84, 0.12, 1.0), 0.35, 0.35)
	var mat_stand: StandardMaterial3D = _make_mat(Color(0.17, 0.21, 0.28, 1.0), 0.8)
	var mat_stand_upper: StandardMaterial3D = _make_mat(Color(0.12, 0.16, 0.22, 1.0), 0.82)
	var mat_dugout: StandardMaterial3D = _make_mat(Color(0.11, 0.18, 0.30, 1.0), 0.6)
	var mat_light_pole: StandardMaterial3D = _make_mat(Color(0.70, 0.74, 0.78, 1.0), 0.5)
	var mat_light_glow: StandardMaterial3D = _make_mat(Color(1.0, 0.97, 0.88, 1.0), 0.2, 2.2)

	# 1. 기본 그라운드 + 외야 워닝트랙 베이스
	var field_base: MeshInstance3D = MeshInstance3D.new()
	var field_mesh: BoxMesh = BoxMesh.new()
	field_mesh.size = Vector3(260.0, 0.4, 240.0)
	field_base.mesh = field_mesh
	field_base.material_override = mat_grass
	field_base.position = Vector3(0.0, -0.2, -75.0)
	_stadium_root.add_child(field_base)

	# 잔디 스트라이프
	for i: int in range(-6, 7):
		if i % 2 == 0:
			var stripe: MeshInstance3D = MeshInstance3D.new()
			var s_mesh: BoxMesh = BoxMesh.new()
			s_mesh.size = Vector3(11.0, 0.02, 160.0)
			stripe.mesh = s_mesh
			stripe.material_override = mat_grass_stripe
			stripe.position = Vector3(float(i) * 13.5, 0.01, -68.0)
			_stadium_root.add_child(stripe)

	# 2. 내야 흙 영역 & 내야 잔디 다이아몬드
	var infield_dirt: MeshInstance3D = MeshInstance3D.new()
	var dirt_cyl: CylinderMesh = CylinderMesh.new()
	dirt_cyl.top_radius = 29.2
	dirt_cyl.bottom_radius = 29.7
	dirt_cyl.height = 0.05
	infield_dirt.mesh = dirt_cyl
	infield_dirt.material_override = mat_dirt
	infield_dirt.position = Vector3(0.0, 0.015, -19.5)
	_stadium_root.add_child(infield_dirt)

	var inner_grass: MeshInstance3D = MeshInstance3D.new()
	var ig_mesh: BoxMesh = BoxMesh.new()
	ig_mesh.size = Vector3(23.0, 0.06, 23.0)
	inner_grass.mesh = ig_mesh
	inner_grass.material_override = mat_grass_stripe
	inner_grass.position = Vector3(0.0, 0.025, -19.4)
	inner_grass.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	_stadium_root.add_child(inner_grass)

	# 홈-투수 흙길 & 베이스패스
	var pitch_path: MeshInstance3D = MeshInstance3D.new()
	var pp_mesh: BoxMesh = BoxMesh.new()
	pp_mesh.size = Vector3(2.2, 0.055, 18.0)
	pitch_path.mesh = pp_mesh
	pitch_path.material_override = mat_dirt
	pitch_path.position = Vector3(0.0, 0.028, -9.2)
	_stadium_root.add_child(pitch_path)

	# 3. 투수 마운드 (18.44m) + 로진백
	var mound: MeshInstance3D = MeshInstance3D.new()
	var mound_mesh: CylinderMesh = CylinderMesh.new()
	mound_mesh.top_radius = 2.4
	mound_mesh.bottom_radius = 3.1
	mound_mesh.height = 0.25
	mound.mesh = mound_mesh
	mound.material_override = mat_dirt
	mound.position = Vector3(0.0, 0.125, -GameConfig.MOUND_DISTANCE_M)
	_stadium_root.add_child(mound)

	var rubber: MeshInstance3D = MeshInstance3D.new()
	var rub_mesh: BoxMesh = BoxMesh.new()
	rub_mesh.size = Vector3(0.61, 0.03, 0.15)
	rubber.mesh = rub_mesh
	rubber.material_override = mat_white
	rubber.position = Vector3(0.0, 0.26, -GameConfig.MOUND_DISTANCE_M)
	_stadium_root.add_child(rubber)

	var rosin: MeshInstance3D = MeshInstance3D.new()
	var r_mesh: BoxMesh = BoxMesh.new()
	r_mesh.size = Vector3(0.24, 0.08, 0.16)
	rosin.mesh = r_mesh
	rosin.material_override = mat_white
	rosin.position = Vector3(-0.75, 0.24, -GameConfig.MOUND_DISTANCE_M - 0.85)
	_stadium_root.add_child(rosin)

	# 4. 홈 서클 + 홈플레이트 + 타자석/포수석 라인 + 베이스
	var home_circle: MeshInstance3D = MeshInstance3D.new()
	var hc_mesh: CylinderMesh = CylinderMesh.new()
	hc_mesh.top_radius = 4.2
	hc_mesh.bottom_radius = 4.3
	hc_mesh.height = 0.05
	home_circle.mesh = hc_mesh
	home_circle.material_override = mat_dirt
	home_circle.position = Vector3(0.0, 0.02, 0.0)
	_stadium_root.add_child(home_circle)

	var home_plate: MeshInstance3D = MeshInstance3D.new()
	var hp_mesh: BoxMesh = BoxMesh.new()
	hp_mesh.size = Vector3(0.43, 0.04, 0.43)
	home_plate.mesh = hp_mesh
	home_plate.material_override = mat_white
	home_plate.position = Vector3(0.0, 0.045, 0.0)
	home_plate.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	_stadium_root.add_child(home_plate)

	# 좌·우 타자석 박스 라인
	for b_side: float in [-0.88, 0.88]:
		_add_box_line(Vector3(b_side, 0.05, 0.0), Vector3(0.95, 0.015, 1.85), mat_white)
		_add_box_line(Vector3(b_side, 0.055, 0.0), Vector3(0.84, 0.016, 1.74), mat_dirt)

	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	var base_positions: Array[Vector3] = [
		Vector3(diag, 0.05, -diag),
		Vector3(0.0, 0.05, -diag * 2.0),
		Vector3(-diag, 0.05, -diag),
	]
	for bpos: Vector3 in base_positions:
		var base_node: MeshInstance3D = MeshInstance3D.new()
		var b_mesh: BoxMesh = BoxMesh.new()
		b_mesh.size = Vector3(0.55, 0.08, 0.55)
		base_node.mesh = b_mesh
		base_node.material_override = mat_white
		base_node.position = bpos
		base_node.rotation_degrees = Vector3(0.0, 45.0, 0.0)
		_stadium_root.add_child(base_node)

	# 1루/3루 양측 덕아웃 + 내야 관중석 스탠드
	for side: int in [-1, 1]:
		var line_len: float = GameConfig.FENCE_LEFT_LINE_M
		var angle_rad: float = deg_to_rad(45.0 * float(side))
		var mid_pos: Vector3 = Vector3(sin(angle_rad) * line_len * 0.5, 0.06, -cos(angle_rad) * line_len * 0.5)
		var line: MeshInstance3D = MeshInstance3D.new()
		var l_mesh: BoxMesh = BoxMesh.new()
		l_mesh.size = Vector3(0.18, 0.02, line_len)
		line.mesh = l_mesh
		line.material_override = mat_white
		line.position = mid_pos
		line.rotation_degrees = Vector3(0.0, -45.0 * float(side), 0.0)
		_stadium_root.add_child(line)

		# 파울 폴대
		var pole_pos: Vector3 = Vector3(sin(angle_rad) * line_len, 8.0, -cos(angle_rad) * line_len)
		var pole: MeshInstance3D = MeshInstance3D.new()
		var p_mesh: CylinderMesh = CylinderMesh.new()
		p_mesh.top_radius = 0.22
		p_mesh.bottom_radius = 0.28
		p_mesh.height = 16.0
		pole.mesh = p_mesh
		pole.material_override = mat_yellow
		pole.position = pole_pos
		_stadium_root.add_child(pole)

		# 덕아웃
		var dugout: MeshInstance3D = MeshInstance3D.new()
		var dg_mesh: BoxMesh = BoxMesh.new()
		dg_mesh.size = Vector3(3.2, 2.4, 16.0)
		dugout.mesh = dg_mesh
		dugout.material_override = mat_dugout
		dugout.position = Vector3(17.5 * float(side), 1.2, -9.0)
		dugout.rotation_degrees = Vector3(0.0, -45.0 * float(side), 0.0)
		_stadium_root.add_child(dugout)

	# 6. KBO 통일 규격 외야 곡선 펜스 + 워닝트랙 + 거리 표지판 + 다층 관중석
	var segments: int = 24
	var fence_h: float = GameConfig.FENCE_HEIGHT_M
	for i: int in range(segments):
		var deg_a: float = lerpf(-45.0, 45.0, float(i) / float(segments))
		var deg_b: float = lerpf(-45.0, 45.0, float(i + 1) / float(segments))
		var dist_a: float = GameConfig.get_fence_distance_m(deg_a)
		var dist_b: float = GameConfig.get_fence_distance_m(deg_b)
		var pa: Vector3 = Vector3(sin(deg_to_rad(deg_a)) * dist_a, 0.0, -cos(deg_to_rad(deg_a)) * dist_a)
		var pb: Vector3 = Vector3(sin(deg_to_rad(deg_b)) * dist_b, 0.0, -cos(deg_to_rad(deg_b)) * dist_b)
		var seg_vec: Vector3 = pb - pa
		var seg_len: float = seg_vec.length()
		var mid: Vector3 = (pa + pb) * 0.5
		var yaw: float = atan2(seg_vec.x, seg_vec.z)
		var inward: Vector3 = -mid.normalized()

		# 워닝트랙 (펜스 앞 4.2m 흙)
		var wt: MeshInstance3D = MeshInstance3D.new()
		var wt_mesh: BoxMesh = BoxMesh.new()
		wt_mesh.size = Vector3(4.2, 0.03, seg_len + 0.6)
		wt.mesh = wt_mesh
		wt.material_override = mat_warning_track
		wt.position = Vector3(mid.x + inward.x * 2.1, 0.02, mid.z + inward.z * 2.1)
		wt.rotation = Vector3(0.0, yaw, 0.0)
		_stadium_root.add_child(wt)

		var wall: MeshInstance3D = MeshInstance3D.new()
		var w_mesh: BoxMesh = BoxMesh.new()
		w_mesh.size = Vector3(0.55, fence_h, seg_len + 0.35)
		wall.mesh = w_mesh
		wall.material_override = mat_fence
		wall.position = Vector3(mid.x, fence_h * 0.5, mid.z)
		wall.rotation = Vector3(0.0, yaw, 0.0)
		_stadium_root.add_child(wall)

		var top_bar: MeshInstance3D = MeshInstance3D.new()
		var tb_mesh: BoxMesh = BoxMesh.new()
		tb_mesh.size = Vector3(0.68, 0.30, seg_len + 0.35)
		top_bar.mesh = tb_mesh
		top_bar.material_override = mat_yellow
		top_bar.position = Vector3(mid.x, fence_h + 0.14, mid.z)
		top_bar.rotation = Vector3(0.0, yaw, 0.0)
		_stadium_root.add_child(top_bar)

		# 1층 + 2층 외야 관중석
		var outward: Vector3 = mid.normalized()
		var stand: MeshInstance3D = MeshInstance3D.new()
		var st_mesh: BoxMesh = BoxMesh.new()
		st_mesh.size = Vector3(12.0, 8.5, seg_len + 1.5)
		stand.mesh = st_mesh
		stand.material_override = mat_stand
		stand.position = Vector3(mid.x + outward.x * 8.0, 4.25, mid.z + outward.z * 8.0)
		stand.rotation = Vector3(0.0, yaw, 0.0)
		_stadium_root.add_child(stand)

		var stand2: MeshInstance3D = MeshInstance3D.new()
		var st2_mesh: BoxMesh = BoxMesh.new()
		st2_mesh.size = Vector3(10.0, 7.5, seg_len + 2.0)
		stand2.mesh = st2_mesh
		stand2.material_override = mat_stand_upper
		stand2.position = Vector3(mid.x + outward.x * 18.0, 10.5, mid.z + outward.z * 18.0)
		stand2.rotation = Vector3(0.0, yaw, 0.0)
		_stadium_root.add_child(stand2)

	# 외야 펜스 거리 표지판 (98m / 115m / 122m)
	for dist_mark: Dictionary in [
		{"deg": -43.0, "txt": "98m"},
		{"deg": -22.5, "txt": "115m"},
		{"deg": 0.0, "txt": "122m"},
		{"deg": 22.5, "txt": "115m"},
		{"deg": 43.0, "txt": "98m"},
	]:
		var deg_m: float = float(dist_mark["deg"])
		var d_m: float = GameConfig.get_fence_distance_m(deg_m) - 0.55
		var lbl3d: Label3D = Label3D.new()
		lbl3d.text = String(dist_mark["txt"])
		lbl3d.font_size = 76
		lbl3d.pixel_size = 0.022
		lbl3d.position = Vector3(sin(deg_to_rad(deg_m)) * d_m, 1.85, -cos(deg_to_rad(deg_m)) * d_m)
		lbl3d.rotation_degrees = Vector3(0.0, -deg_m, 0.0)
		lbl3d.modulate = Color(1.0, 0.94, 0.45, 0.96)
		lbl3d.outline_size = 8
		_stadium_root.add_child(lbl3d)

	# 7. 외야 중앙 대형 KBO 전광판 + 실시간 스코어 텍스트
	var board: MeshInstance3D = MeshInstance3D.new()
	var bd_mesh: BoxMesh = BoxMesh.new()
	bd_mesh.size = Vector3(32.0, 14.0, 1.8)
	board.mesh = bd_mesh
	board.material_override = _make_mat(Color(0.04, 0.07, 0.12, 1.0), 0.35)
	board.position = Vector3(0.0, 24.0, -GameConfig.FENCE_CENTER_M - 10.0)
	_stadium_root.add_child(board)

	var board_frame: MeshInstance3D = MeshInstance3D.new()
	var bf_mesh: BoxMesh = BoxMesh.new()
	bf_mesh.size = Vector3(33.2, 15.2, 1.2)
	board_frame.mesh = bf_mesh
	board_frame.material_override = _make_mat(Color(0.18, 0.48, 0.92, 1.0), 0.3, 0.6)
	board_frame.position = Vector3(0.0, 24.0, -GameConfig.FENCE_CENTER_M - 10.5)
	_stadium_root.add_child(board_frame)

	_scoreboard_label = Label3D.new()
	_scoreboard_label.text = "원정  0  :  0  홈\n1회초  |  0 OUT"
	_scoreboard_label.font_size = 76
	_scoreboard_label.pixel_size = 0.028
	_scoreboard_label.position = Vector3(0.0, 24.0, -GameConfig.FENCE_CENTER_M - 8.9)
	_scoreboard_label.modulate = Color(1.0, 0.92, 0.35, 1.0)
	_scoreboard_label.outline_size = 10
	_stadium_root.add_child(_scoreboard_label)

	# 8. 조명탑 4기
	var tower_positions: Array[Vector3] = [
		Vector3(-68.0, 0.0, -95.0),
		Vector3(68.0, 0.0, -95.0),
		Vector3(-42.0, 0.0, -25.0),
		Vector3(42.0, 0.0, -25.0),
	]
	for tpos: Vector3 in tower_positions:
		var pole: MeshInstance3D = MeshInstance3D.new()
		var pm: CylinderMesh = CylinderMesh.new()
		pm.top_radius = 0.55
		pm.bottom_radius = 0.85
		pm.height = 36.0
		pole.mesh = pm
		pole.material_override = mat_light_pole
		pole.position = Vector3(tpos.x, 18.0, tpos.z)
		_stadium_root.add_child(pole)

		var head: MeshInstance3D = MeshInstance3D.new()
		var hm: BoxMesh = BoxMesh.new()
		hm.size = Vector3(7.0, 3.2, 1.0)
		head.mesh = hm
		head.material_override = mat_light_glow
		head.look_at_from_position(Vector3(tpos.x, 36.5, tpos.z), Vector3(0.0, 0.0, -40.0), Vector3.UP)
		_stadium_root.add_child(head)


func _add_box_line(pos: Vector3, size_v: Vector3, mat: Material) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size_v
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	_stadium_root.add_child(mi)
