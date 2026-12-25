class_name StadiumVisualSlot
extends Node3D
## 외부 .glb/.gltf 야구장 모델 교체 슬롯 + 홈 팀 구장(Ballparks)의 담장대로 짓는 3D 야구장.
## 좌표계: 홈플레이트 (0,0,0), 투수 마운드 (0, 0.25, -18.44), 중앙 펜스 (0, 0, -125).

@export var custom_stadium_scene: PackedScene = null

var _stadium_root: Node3D = null
var _scoreboard_label: Label3D = null
var _wall_label: Label3D = null


const SEGMENTS := 24
const RAIL := 11.5
const BACK := 15.0
const RADIUS := 0.48
static var _limits: Array[Plane] = []

static func _pole_point(i: int) -> Vector3:
	var deg := lerpf(-45.0,45.0,float(i)/SEGMENTS)
	var a := deg_to_rad(deg)
	return Vector3(sin(a),0,-cos(a))*GameConfig.get_fence_distance_m(deg)

# The field is convex. Keeping both tween endpoints inside every plane
# protects the whole path, including a long step at a low frame rate.
static func playable(p: Vector3) -> Vector3:
	if _limits.is_empty():
		_limits.append(Plane(Vector3.BACK,BACK-0.25-RADIUS))
		for side in [-1,1]:
			_limits.append(Plane(Vector3(side,0,1).normalized(),RAIL-0.18-RADIUS))
		for i in SEGMENTS:
			var a := _pole_point(i)
			var b := _pole_point(i+1)
			var normal := Vector3.UP.cross(b-a).normalized()
			_limits.append(Plane(normal,normal.dot(a)-0.41-RADIUS))
	# Intersect the ray from home with the nearest padded wall.
	var fraction := 1.0
	for boundary in _limits:
		var dist := boundary.normal.dot(p)
		if dist > boundary.d:
			fraction = minf(fraction,boundary.d/dist)
	return Vector3(p.x*fraction,p.y,p.z*fraction)

func _barrier(pos: Vector3, yaw: float, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	hit.shape = box
	body.add_child(hit)
	body.position = pos
	body.rotation.y = yaw
	_stadium_root.add_child(body)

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
	if is_instance_valid(_wall_label):
		_wall_label.text = "%s   %d\n%s   %d" % [away_name, away_r, home_name, home_r]


func rebuild_stadium() -> void:
	_limits.clear()
	_rows.clear()
	_ads.clear()
	_shirts = null
	_fans.clear()
	_crowd = null
	load_detail()
	for child: Node in get_children():
		child.queue_free()

	_stadium_root = Node3D.new()
	_stadium_root.name = "StadiumRoot"
	add_child(_stadium_root)
	_scoreboard_label = null
	_wall_label = null

	if custom_stadium_scene != null:
		var ext: Node = custom_stadium_scene.instantiate()
		_stadium_root.add_child(ext)
	else:
		_build_kbo_unified_prototype_stadium()
		if detail and not medium: _build_fans()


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
	var mat_grass := _surface(Color("486d43"),true)
	var mat_grass_stripe := mat_grass if detail else _make_mat(Color("526f4d").darkened(0.32),0.98)
	var mat_dirt := _surface(Color("956f55"),false)
	var mat_warning_track := _surface(Color("805744"),false)
	var mat_white: StandardMaterial3D = _make_mat(Color("e3dfcf"), 0.9)
	_fence = _make_mat(Color(0.06, 0.22, 0.15, 1.0), 0.65)
	var mat_yellow: StandardMaterial3D = _make_mat(Color(0.98, 0.84, 0.12, 1.0), 0.35, 0.35)
	var mat_stand: StandardMaterial3D = _make_mat(Color("29485b"), 0.8)
	var mat_stand_upper: StandardMaterial3D = _make_mat(Color(0.12, 0.16, 0.22, 1.0), 0.82)
	var mat_dugout: StandardMaterial3D = _make_mat(Color(0.11, 0.18, 0.30, 1.0), 0.6)
	var mat_light_pole: StandardMaterial3D = _make_mat(Color(0.70, 0.74, 0.78, 1.0), 0.5)
	_lamps = _make_mat(Color(1.0, 0.97, 0.88, 1.0), 0.2, 2.2)
	_lamps.albedo_color = Color("3a4048")
	_lamps.emission_texture = _bulbs()
	_lamps.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	_lamps.uv1_scale = Vector3(3, 2, 1) # 상자 한 면이 그림 한 장을 다 쓰게
	_lamp_spots.clear()

	# 1. 기본 그라운드 + 외야 워닝트랙 베이스
	var field_base: MeshInstance3D = MeshInstance3D.new()
	var field_mesh: BoxMesh = BoxMesh.new()
	field_mesh.size = Vector3(260.0, 0.4, 240.0)
	field_base.mesh = field_mesh
	field_base.material_override = mat_grass
	field_base.position = Vector3(0.0, -0.2, -75.0)
	_stadium_root.add_child(field_base)

	# 절전 모드의 외야 줄무늬
	for i: int in range(-6, 7) if not detail else []:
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
		b_mesh.size = Vector3(PitchAndBatPhysics.BASE_BAG_M, 0.1, PitchAndBatPhysics.BASE_BAG_M)
		base_node.mesh = b_mesh
		base_node.material_override = mat_white
		base_node.position = bpos
		base_node.rotation_degrees = Vector3(0.0, 45.0, 0.0)
		_stadium_root.add_child(base_node)

	# 1루/3루 양측 덕아웃 + 내야 관중석 스탠드
	for side: int in [-1, 1]:
		var line_len: float = GameConfig.get_fence_distance_m(45.0 * side)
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

		# Close the foul territory between the backstop and the last outfield panel.
		var along := Vector3(side,0,-1).normalized()
		var out := Vector3(side,0,1).normalized()
		var tangent := (_pole_point(SEGMENTS)-_pole_point(SEGMENTS-1) if side > 0 else _pole_point(0)-_pole_point(1)).normalized()
		var corner := Vector3(pole_pos.x,0,pole_pos.z)
		var joint := corner + tangent * RAIL / tangent.dot(out)
		var start := out*RAIL + along*(RAIL-sqrt(2.0)*BACK)
		var yaw := -side*PI/4
		for ends in [[start,joint],[joint,corner]]:
			var delta: Vector3 = ends[1]-ends[0]
			var mid_rail: Vector3 = (ends[0]+ends[1])*0.5
			var angle := atan2(delta.x,delta.z)
			var size := Vector3(0.36,1.24,delta.length()+0.08)
			_stand_block(mid_rail+Vector3.UP*.62,angle,size,_fence)
			_barrier(mid_rail+Vector3.UP*.62,angle,size)
			_stand_block(mid_rail+Vector3.UP*1.21,angle,Vector3(.37,.07,size.z),mat_white)
		# Recessed bench with roof fascia and end posts behind the padded rail.
		var rail := along*19.0 + out*RAIL
		_stand_block(rail+out*1.6+Vector3.UP*1.51,yaw,Vector3(.11,.54,15.4),mat_stand)
		_stand_block(rail+out*1.77+Vector3.UP*1.5,yaw,Vector3(.2,3,16),mat_dugout)
		_stand_block(rail+out*1.55+Vector3.UP*3,yaw,Vector3(3.1,.24,16.4),mat_dugout)
		_stand_block(rail+Vector3.UP*2.95,yaw,Vector3(.08,.12,16.4),mat_yellow)
		_stand_block(rail+out*1.3+Vector3.UP*.92,yaw,Vector3(.7,.2,15),mat_stand)
		for offset in [-7.9,0.0,7.9]:
			_stand_block(rail+along*offset+out*.25+Vector3.UP*2,yaw,Vector3(.18,1.9,.18),mat_dugout)

	# 포수 뒤 백스톱과 하단 관중석
	_barrier(Vector3(0,1.5,BACK),0,Vector3(36,3,.5))
	_stand_block(Vector3(0, 1.5, BACK), 0, Vector3(36, 3, 0.5), _fence)
	for row: int in range(12):
		_seat_row(Vector3(0, 0, 16 + row * 1.05), PI / 2, 34 + row * 2, 3.2 + row * 0.69, Color("264665") if row % 2 else Color("365e85"))
	# 내야 양쪽의 응원석, 상단 좌석과 지붕
	for side: int in [-1, 1]:
		var along := Vector3(side, 0, -1).normalized()
		var outside := Vector3(side, 0, 1).normalized()
		for row: int in range(26):
			var center: Vector3 = along * 44.0 + outside * (14.0 + row * 1.05)
			var height: float = 1.5 + row * 0.64 + (3.0 if row >= 15 else 0.0)
			var color: Color = Color("bd534b") if row < 10 else (Color("286992") if row < 15 else Color("395578"))
			_seat_row(center, -side * PI / 4, 101.0, height, color)
		_seat_backs(side,along,outside)
		var roof: Vector3 = along * 44.0 + outside * 35.0
		_stand_block(roof + Vector3.UP * 24, -side * PI / 4, Vector3(10, 0.6, 102), mat_stand)

	# 6. 잠실형 외야 곡선 펜스 + 워닝트랙 + 거리 표지판 + 다층 관중석
	var segments: int = SEGMENTS
	var look: String = Ballparks.current.get("look", "")
	var center_m: float = GameConfig.get_fence_distance_m(0.0)
	var mat_big := _make_mat(Color("1d5b3c"), 0.6)
	var mat_ivy := _ivy() if look == "ivy" else null
	for i: int in range(segments):
		var fence_h: float = Ballparks.height_at(-45.0 + (i + 0.5) * 90.0 / SEGMENTS)
		var pa := _pole_point(i)
		var pb := _pole_point(i+1)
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
		wall.material_override = mat_big if fence_h > 9.0 else (mat_ivy if mat_ivy else _fence)
		wall.position = Vector3(mid.x, fence_h * 0.5, mid.z)
		wall.rotation = Vector3(0.0, yaw, 0.0)
		_stadium_root.add_child(wall)
		_barrier(wall.position+Vector3.UP*.145,yaw,Vector3(.82,fence_h+.29,seg_len+.35))

		var top_bar: MeshInstance3D = MeshInstance3D.new()
		var tb_mesh: BoxMesh = BoxMesh.new()
		tb_mesh.size = Vector3(0.68, 0.30, seg_len + 0.35)
		top_bar.mesh = tb_mesh
		top_bar.material_override = mat_yellow
		top_bar.position = Vector3(mid.x, fence_h + 0.14, mid.z)
		top_bar.rotation = Vector3(0.0, yaw, 0.0)
		_stadium_root.add_child(top_bar)

		var face: Vector3 = Vector3(-seg_vec.z, 0.0, seg_vec.x).normalized()
		if face.dot(inward) < 0.0:
			face = -face
		if look != "ivy" or FENCE_MARKS.has(i):
			_fence_sign(i, mid + face * 0.36, atan2(face.x, face.z), seg_len, fence_h)
		if look == "wall" and i == 5:
			_wall_board(mid + face * 0.34 + Vector3.UP * 6.2, atan2(face.x, face.z))

		# 중앙 시야 보호막과 짙은 녹색 계단식 외야석
		var outward: Vector3 = Vector3(-seg_vec.z, 0, seg_vec.x).normalized()
		if outward.dot(mid) < 0:
			outward = -outward
		if absf(mid.x) < 15:
			_stand_block(mid + outward * 8 + Vector3.UP * 7, yaw, Vector3(10, 14, seg_len + 2), mat_stand_upper)
		else:
			# 바다 쪽은 관중석 없이 트여 있고, 높은 벽 위에는 네 줄만 앉는다
			for row: int in range(0 if look == "sea" and i >= 17 else (4 if fence_h > 6.0 else 14)):
				var tone: Color = Color("226757") if row % 2 == 0 else Color("34836b")
				_seat_row(mid + outward * (3.5 + row * 1.05), yaw, seg_len + row * 0.06, maxf(3.0, fence_h + 0.3) + row * 0.65, tone)
		if look != "sea" or i < 17:
			_stand_block(mid + outward * 2.5 + Vector3.UP * (fence_h + 0.7) * 0.5, yaw, Vector3(1.5, fence_h + 0.7, seg_len + 0.5), mat_stand)
	if look == "sea": _build_sea()

	# 7. 외야 중앙 대형 KBO 전광판 + 실시간 스코어 텍스트
	var board: MeshInstance3D = MeshInstance3D.new()
	var bd_mesh: BoxMesh = BoxMesh.new()
	bd_mesh.size = Vector3(32.0, 14.0, 1.8)
	board.mesh = bd_mesh
	board.material_override = _make_mat(Color(0.04, 0.07, 0.12, 1.0), 0.35)
	board.position = Vector3(0.0, 24.0, -center_m - 10.0)
	_stadium_root.add_child(board)

	var board_frame: MeshInstance3D = MeshInstance3D.new()
	var bf_mesh: BoxMesh = BoxMesh.new()
	bf_mesh.size = Vector3(33.2, 15.2, 1.2)
	board_frame.mesh = bf_mesh
	board_frame.material_override = _make_mat(Color(0.18, 0.48, 0.92, 1.0), 0.3, 0.6)
	board_frame.position = Vector3(0.0, 24.0, -center_m - 10.5)
	_stadium_root.add_child(board_frame)

	_scoreboard_label = Label3D.new()
	_scoreboard_label.text = "원정  0  :  0  홈\n1회초  |  0 OUT"
	_scoreboard_label.font = GameConfig.display_font
	_scoreboard_label.font_size = 76
	_scoreboard_label.pixel_size = 0.028
	_scoreboard_label.position = Vector3(0.0, 24.0, -center_m - 8.9)
	_scoreboard_label.modulate = Color(1.0, 0.92, 0.35, 1.0)
	_scoreboard_label.outline_size = 10
	_stadium_root.add_child(_scoreboard_label)

	for side: int in [-1, 1]:
		_stand_block(Vector3(side * 12.0, 14.5, -center_m - 10.0), 0, Vector3(1.6, 10, 2), mat_stand_upper)

	# 8. 조명탑 4기
	var tower_positions: Array[Vector3] = [
		Vector3(-86.0, 0.0, -120.0),
		Vector3(86.0, 0.0, -120.0),
		Vector3(-80.0, 0.0, -16.0),
		Vector3(80.0, 0.0, -16.0),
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
		hm.size = Vector3(9.0, 4.4, 1.0)
		head.mesh = hm
		head.material_override = _lamps
		head.look_at_from_position(Vector3(tpos.x, 36.5, tpos.z), Vector3(0.0, 0.0, -40.0), Vector3.UP)
		_stadium_root.add_child(head)
		_lamp_spots.append(head.position)


const FENCE_MARKS: Dictionary = {0: -45.0, 6: -22.5, 12: 0.0, 18: 22.5, 23: 45.0} # 거리를 적는 칸과 그 방향
const FENCE_ADS: Array[Array] = [ # 실제 회사 이름은 쓰지 않는다
	["별별치킨", Color("d8352a"), Color.WHITE], ["구름커피", Color("f4f1e6"), Color("5b3a22")], ["바로택배", Color("1f5fc4"), Color.WHITE],
	["새벽우유", Color("eef6ff"), Color("1d58a8")], ["야궁빵", Color("ffc531"), Color("15233c")], ["달빛호텔", Color("2a2552"), Color("ffe08a")],
]


## 담장 한 칸에 거리 표시나 광고판을 붙인다
func _fence_sign(idx: int, pos: Vector3, yaw: float, width: float, fence_h: float) -> void:
	var text: String = "%dm" % roundi(GameConfig.get_fence_distance_m(FENCE_MARKS[idx])) if FENCE_MARKS.has(idx) else ""
	var fit := minf(1.0, fence_h / 2.4) # 낮은 담장에서는 판도 작게
	var ink: Color = Color(1.0, 0.94, 0.45)
	if text.is_empty():
		if idx % 2 == 0:
			return
		var ad: Array = FENCE_ADS[(idx / 2) % FENCE_ADS.size()]
		text = ad[0]
		ink = ad[2]
		_stand_block(pos + Vector3.UP * 1.4 * fit, yaw, Vector3(width * 0.96, 1.9 * fit, 0.1), _make_mat(ad[1], 0.6, 0.12))
	var lbl := Label3D.new()
	if not FENCE_MARKS.has(idx): _ads.append(lbl)
	lbl.text = text
	lbl.font = GameConfig.display_font
	lbl.font_size = 96
	lbl.pixel_size = 0.0155 * fit
	lbl.outline_size = 0
	lbl.modulate = ink
	lbl.position = pos + Vector3.UP * 1.4 * fit + Vector3(sin(yaw), 0.0, cos(yaw)) * 0.12
	lbl.rotation.y = yaw
	_stadium_root.add_child(lbl)


## 높은 초록 벽에 붙은 점수판. 큰 전광판과 같은 점수를 보여준다.
func _wall_board(pos: Vector3, yaw: float) -> void:
	_stand_block(pos, yaw, Vector3(17.0, 4.4, 0.16), _make_mat(Color("12352a"), 0.7))
	_wall_label = Label3D.new()
	_wall_label.font = GameConfig.display_font
	_wall_label.font_size = 96
	_wall_label.pixel_size = 0.013
	_wall_label.modulate = Color("f2efe0")
	_wall_label.position = pos + Vector3(sin(yaw), 0.0, cos(yaw)) * 0.12
	_wall_label.rotation.y = yaw
	_stadium_root.add_child(_wall_label)


func _ivy() -> Material:
	var mat := _make_mat(Color("3f7a35"), 0.95)
	if detail:
		mat.albedo_texture = _grain
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3.ONE * 0.22
		mat.albedo_color = Color("6fb557")
	return mat


## 오른쪽 담장 너머 바다. 담장과 나란한 판 하나로 그린다.
func _build_sea() -> void:
	var a := _pole_point(17)
	var b := _pole_point(SEGMENTS)
	var out := Vector3.UP.cross(b - a).normalized()
	if out.dot(a) < 0.0: out = -out
	var edge := 0.0
	for i in range(17, SEGMENTS + 1):
		edge = maxf(edge, _pole_point(i).dot(out))
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(170, 95)
	water.mesh = plane
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.rotation.y = atan2(out.x, out.z)
	water.position = out * (edge + 3.0 + 47.5) + Vector3.UP * 0.12
	if detail:
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = """shader_type spatial;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap;
varying vec2 p;
void vertex(){ p = (MODEL_MATRIX*vec4(VERTEX,1.0)).xz; }
void fragment(){
	float w = texture(grain,p*0.021+TIME*0.006).r+texture(grain,p*0.034-vec2(TIME*0.008,0.0)).r-1.0;
	ALBEDO = mix(vec3(0.012,0.085,0.15),vec3(0.05,0.24,0.32),clamp(0.5+w*1.8,0.0,1.0));
	NORMAL = normalize((VIEW_MATRIX*vec4(w*0.5,1.0,w*0.35,0.0)).xyz);
	ROUGHNESS = 0.16;
	SPECULAR = 0.35;
}"""
		mat.set_shader_parameter("grain", _grain)
		water.material_override = mat
	else:
		water.material_override = _make_mat(Color("15506b"), 0.3)
	_stadium_root.add_child(water)


# 같은 색 좌석은 MultiMesh로 묶어 모바일에서도 한 번에 그린다.
var _rows: Dictionary = {}


# One instanced draw for the lower bowl on each side, with gaps for stairs.
func _seat_backs(side: int, along: Vector3, outside: Vector3) -> void:
	var batch := MultiMeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(.13,.51,.50)
	mesh.material = _make_mat(Color.WHITE)
	mesh.material.vertex_color_use_as_albedo = true
	var seats := MultiMesh.new()
	seats.transform_format = MultiMesh.TRANSFORM_3D
	seats.use_colors = true
	seats.mesh = mesh
	seats.instance_count = 10*8*18
	var basis := Basis(Vector3.UP,-side*PI/4)
	for row in 10:
		for group in 8:
			for seat in 18:
				var i := (row*8+group)*18+seat
				var pos := along*(group*12.0+seat*.58-3.0) + outside*(14.28+row*1.05)
				pos.y = 1.72+row*.64
				seats.set_instance_transform(i,Transform3D(basis,pos))
				seats.set_instance_color(i,Color("842e39") if (i+group)%5 else Color("ac4446"))
	batch.multimesh = seats
	_stadium_root.add_child(batch)

func _seat_row(center: Vector3, yaw: float, length: float, height: float, tone: Color) -> void:
	if detail:
		var axis := Basis(Vector3.UP,yaw).z
		for j in int(length/1.1):
			if (j*7+int(height*10))%9 > 1:
				_fans.append(center+axis*(1.1*j-length*0.5+0.55)+Vector3.UP*(height+0.32))
	if not _rows.has(tone):
		var batch := MultiMeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.material = _seat_material(tone)
		batch.multimesh = MultiMesh.new()
		batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		batch.multimesh.mesh = mesh
		batch.multimesh.instance_count = 256
		batch.multimesh.visible_instance_count = 0
		_stadium_root.add_child(batch)
		_rows[tone] = batch.multimesh
	var mm: MultiMesh = _rows[tone]
	var basis := Basis(Vector3.UP, yaw).scaled_local(Vector3(1.08, height, length))
	mm.set_instance_transform(mm.visible_instance_count, Transform3D(basis, center + Vector3.UP * height * 0.5))
	mm.visible_instance_count += 1


## 관중석 줄: 의자 등받이, 의자 사이 틈, 통로를 칠한다. 멀면 뭉개서 반짝임을 막는다.
func _seat_material(tone: Color) -> Material:
	if not detail: return _make_mat(tone)
	if not _seat_shader:
		_seat_shader = Shader.new()
		_seat_shader.code = """shader_type spatial;
uniform vec3 tone : source_color;
varying vec2 m; // 줄을 따라간 거리, 윗면에서 내려온 깊이 (미터)
varying float up;
void vertex(){
	m = vec2((VERTEX.z+0.5)*length(MODEL_MATRIX[2].xyz),(0.5-VERTEX.y)*length(MODEL_MATRIX[1].xyz));
	up = NORMAL.y;
}
void fragment(){
	float seat = fract(m.x/0.55);
	float sharp = 1.0-smoothstep(0.15,0.6,fwidth(m.x/0.55));
	float back = smoothstep(0.05,0.14,seat)*smoothstep(0.95,0.86,seat)*step(m.y,0.44);
	back = mix(0.72,back,sharp);
	float aisle = 1.0-step(1.1,mod(m.x,13.2));
	vec3 concrete = vec3(0.27,0.28,0.29);
	vec3 c = mix(concrete*0.45,tone*(0.8+0.35*(1.0-m.y)),back);
	if(up > 0.5) c = mix(concrete,tone,0.35)*0.75;
	ALBEDO = mix(c,concrete*(up > 0.5 ? 1.15 : 0.7),aisle);
	ROUGHNESS = 0.7;
	SPECULAR = 0.25;
}"""
	var mat := ShaderMaterial.new()
	mat.shader = _seat_shader
	mat.set_shader_parameter("tone",tone)
	return mat


static func _bulbs() -> ImageTexture:
	var img := Image.create(64,32,false,Image.FORMAT_RGB8)
	for y in 32:
		for x in 64:
			var d := Vector2(x%8-3.5,y%8-3.5).length()
			img.set_pixel(x,y,Color.WHITE*clampf(3.9-d,0.06,1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 구장 밖 산등성이와 도시. 밤에는 창문에 불이 켜진다.
func _build_skyline(night: bool, dusk: bool) -> void:
	var ring := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 190
	tube.bottom_radius = 190
	tube.height = 60
	tube.radial_segments = 48
	tube.rings = 0
	tube.cap_top = false
	tube.cap_bottom = false
	ring.mesh = tube
	ring.position = Vector3(0,28,-75)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type spatial;
render_mode unshaded,cull_front,shadows_disabled;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap;
uniform vec3 near_tone : source_color;
uniform vec3 haze : source_color;
uniform float lit;
float hash(float n){ return fract(sin(n*12.9898)*43758.5453); }
void fragment(){
	vec2 p = vec2(UV.x*1194.0,(1.0-UV.y*2.0)*60.0); // 미터. 원통 옆면은 UV 위쪽 절반을 쓴다
	float hill = 17.0+20.0*texture(grain,vec2(UV.x*1.0,0.37)).r+3.0*texture(grain,vec2(UV.x*9.0,0.11)).r;
	float id = floor(p.x/13.0);
	float tall = hash(id) > 0.35 ? 14.0+22.0*hash(id+7.0)*hash(id+3.0) : 0.0;
	float gap = step(1.2,mod(p.x,13.0));
	float trees = 9.0+5.0*texture(grain,vec2(UV.x*22.0,0.7)).r;
	bool tower = p.y < tall*gap;
	if(p.y > max(hill,max(tall*gap,trees))) discard;
	vec3 c = mix(near_tone,haze,0.62);
	if(tower){
		float shade = 0.75+0.5*hash(id+1.0);
		c = mix(near_tone*shade*1.5,haze,0.42);
		vec2 cell = vec2(p.x/1.7,p.y/2.6);
		vec2 f = fract(cell);
		float win = step(0.25,f.x)*step(f.x,0.8)*step(0.3,f.y)*step(f.y,0.8);
		win = mix(win,0.27,smoothstep(0.3,0.9,fwidth(cell.x)));
		float on = step(0.55,hash(dot(floor(cell),vec2(1.0,57.0))));
		c = mix(c*(1.0-win*0.22),vec3(1.0,0.80,0.50),win*on*lit);
	}
	if(p.y < trees) c = mix(near_tone*vec3(0.55,0.75,0.5),haze,0.2);
	ALBEDO = c;
}"""
	mat.set_shader_parameter("grain",_grain)
	mat.set_shader_parameter("near_tone",Color("141c2b") if night else (Color("5a4a56") if dusk else Color("4d6470")))
	mat.set_shader_parameter("haze",Color("2b3856") if night else (Color("eebd98") if dusk else Color("a9c4dc")))
	mat.set_shader_parameter("lit",0.75 if night else (0.3 if dusk else 0.0))
	ring.material_override = mat
	_stadium_root.add_child(ring)


## 조명탑 불빛 번짐. 화면 전체 효과 대신 판 하나로 그려 휴대폰에서도 가볍다.
func _build_halos(strength: float) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(34,34)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0,0.1,0.25,0.5,1.0])
	ramp.colors = PackedColorArray([Color(1,1,1,0.9),Color(1,1,1,0.36),Color(1,1,1,0.12),Color(1,1,1,0.03),Color(1,1,1,0)])
	var glow := GradientTexture2D.new()
	glow.gradient = ramp
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5,0.5)
	glow.fill_to = Vector2(1.0,0.5)
	mat.albedo_texture = glow
	mat.albedo_color = Color(0.9,0.95,1.0,strength)
	quad.material = mat
	for spot in _lamp_spots:
		var halo := MeshInstance3D.new()
		halo.mesh = quad
		halo.position = spot
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stadium_root.add_child(halo)


func _stand_block(pos: Vector3, yaw: float, dimensions: Vector3, mat: Material) -> void:
	var block := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = dimensions
	block.mesh = box
	block.material_override = mat
	block.position = pos
	block.rotation.y = yaw
	_stadium_root.add_child(block)


func _add_box_line(pos: Vector3, size_v: Vector3, mat: Material) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size_v
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	_stadium_root.add_child(mi)

static var detail := true
const FX_PATH := "user://stadium_fx.cfg"
var _fans := PackedVector3Array()
var _crowd: Node3D
var _fence: StandardMaterial3D
var _lamps: StandardMaterial3D
var _lamp_spots: Array[Vector3] = []
static var _seat_shader: Shader
var _ads: Array[Label3D] = []
var _shirts: MultiMesh
static var medium := false

## 휴대폰 화면은 3D를 다 채워 그리기에 너무 촘촘하다. 글씨는 그대로 두고 3D만 줄여 그린다
static func fit_resolution(view: Viewport) -> void:
	if not view is Window: return # 작은 미리보기 화면은 그대로
	var lines := 900.0 if detail and not medium else (720.0 if detail else 600.0)
	var tall := float(mini(DisplayServer.window_get_size().x, DisplayServer.window_get_size().y))
	view.scaling_3d_scale = clampf(lines / maxf(tall, 1.0), 0.4, 1.0)


static func load_detail() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(FX_PATH) == OK:
		detail = cfg.get_value("stadium","detail",true)
		medium = cfg.get_value("stadium","medium",false)


static func toggle_detail() -> void:
	if medium:
		medium = false
		detail = false
	elif detail: medium = true
	else: detail = true
	var cfg := ConfigFile.new()
	cfg.set_value("stadium","detail",detail)
	cfg.set_value("stadium","medium",medium)
	cfg.save(FX_PATH)


func _build_fans() -> void:
	_crowd = Node3D.new()
	_stadium_root.add_child(_crowd)
	var rng := RandomNumberGenerator.new()
	rng.seed = 24
	for head in [false,true]:
		var mi := MultiMeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var shape := CylinderMesh.new()
		shape.radial_segments = 6
		shape.rings = 0
		shape.cap_bottom = false
		shape.top_radius = 0.12 if head else 0.24
		shape.bottom_radius = 0.11 if head else 0.20
		shape.height = 0.24 if head else 0.57
		var mat := _make_mat(Color.WHITE)
		mat.vertex_color_use_as_albedo = true
		shape.material = mat
		mm.mesh = shape
		mm.instance_count = _fans.size()
		var colors := ["bb8261","ebba90","754835"] if head else ["4885c5","eae9d9","a33c4d","1a3359","dae2f1"]
		rng.seed = 24
		for i in _fans.size():
			var scale_y := rng.randf_range(0.8,1.22)
			var offset := Vector3(rng.randf_range(-0.18,0.18),0.30*(scale_y-1.0),rng.randf_range(-0.18,0.18))
			var pose := Basis(Vector3.UP,rng.randf_range(-0.5,0.5)).scaled(Vector3(1,scale_y,1))
			mm.set_instance_transform(i,Transform3D(pose,_fans[i]+offset+Vector3.UP*(0.39*scale_y if head else 0.0)))
			mm.set_instance_color(i,Color(colors[rng.randi()%colors.size()]))
		if not head: _shirts = mm
		mi.multimesh = mm
		_crowd.add_child(mi)


func cheer() -> void:
	if not is_instance_valid(_crowd): return
	var tw := _crowd.create_tween().set_loops(5)
	tw.tween_property(_crowd,"position:y",0.28,0.17)
	tw.tween_property(_crowd,"position:y",0.0,0.22)


# 흙먼지는 처음 만든 몇 개를 돌려 쓴다. 매번 새로 만들면 타격 순간 40ms쯤 멈춘다.
static var _puffs: Array[CPUParticles3D] = []
static var _next_puff := 0

static func dust(source: Node3D) -> void:
	if not detail or not source.is_visible_in_tree(): return
	_puffs.assign(_puffs.filter(func(p) -> bool: return is_instance_valid(p)))
	var puff: CPUParticles3D
	if _puffs.size() >= 4:
		_next_puff = (_next_puff + 1) % _puffs.size()
		puff = _puffs[_next_puff]
		if puff.get_parent() != source.get_parent():
			puff.reparent(source.get_parent(), false)
		puff.global_position = source.global_position+Vector3.UP*0.1
		puff.restart()
		return
	puff = CPUParticles3D.new()
	_puffs.append(puff)
	puff.amount = 10
	puff.one_shot = true
	puff.explosiveness = 0.94
	puff.lifetime = 0.38
	puff.direction = Vector3.UP
	puff.spread = 78
	puff.initial_velocity_min = 0.6
	puff.initial_velocity_max = 1.4
	puff.gravity = Vector3.DOWN*3
	puff.mesh = QuadMesh.new()
	puff.scale_amount_min = 0.12
	puff.scale_amount_max = 0.30
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true # 없으면 먼지 하나가 1m짜리 네모로 그려진다
	mat.albedo_color = Color("eecba663")
	var ramp := Gradient.new()
	ramp.colors = [Color.WHITE, Color(1, 1, 1, 0)]
	var soft := GradientTexture2D.new()
	soft.gradient = ramp
	soft.width = 32
	soft.height = 32
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	mat.albedo_texture = soft
	puff.material_override = mat
	source.get_parent().add_child(puff)
	puff.global_position = source.global_position+Vector3.UP*0.1
	puff.emitting = true

# Shared mipmapped grain keeps the turf stable as the camera pulls out.
static var _grain: ImageTexture
static var _ground_shader: Shader

func _surface(tone: Color, grass: bool) -> Material:
	if not detail: return _make_mat(tone.darkened(0.32),0.98)
	if not _grain:
		var noise := FastNoiseLite.new()
		noise.seed = 188
		noise.frequency = 0.115
		noise.fractal_octaves = 4
		var tile := noise.get_seamless_image(256,256)
		tile.generate_mipmaps()
		_grain = ImageTexture.create_from_image(tile)
		_ground_shader = Shader.new()
		_ground_shader.code = """shader_type spatial;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 tone : source_color;
uniform bool grass;
varying vec2 p;
void vertex(){ p = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz; }
void fragment(){
	float patchiness = texture(grain,p*0.028).r-0.5;
	float mid = texture(grain,p*0.32).r-0.5;
	float lightness = 1.0 + patchiness*0.35 + mid*0.32;
	if(grass){
		vec2 cut = smoothstep(vec2(-0.16),vec2(0.16),sin(p*0.34+mid*0.12));
		// 외야는 펜스를 따라 휜 예초 줄무늬, 내야는 교차 결.
		float radius = length(p);
		float arc = sin(radius * 0.88 + mid*0.14);
		float stripes = mix(cut.x+cut.y-1.0, arc, smoothstep(39.,53.,radius));
		lightness += stripes * 0.17;
		lightness += (texture(grain,p*vec2(3.7,1.1)).r-0.5)*0.68;
	}else{
		float grit = texture(grain,p*2.4).r-0.5;
		vec2 box = vec2(abs(p.x)-0.88,p.y)*vec2(2.7,1.25);
		vec2 landing = (p+vec2(0.0,17.8))*vec2(1.55,0.73);
		float wear = 1.0-smoothstep(0.2,1.12,min(length(box),length(landing))+mid*0.42);
		float drag = texture(grain,p*vec2(0.24,3.3)).r-0.5;
		vec2 lane = abs(vec2(abs(p.x)+p.y,abs(p.x)-p.y-38.8))*0.707;
		float track = 1.0-smoothstep(0.16,0.94,min(lane.x,lane.y)+mid*0.35);
		vec2 bag = vec2(abs(p.x),p.y);
		float dist = min(length(bag-vec2(19.4,-19.4)),length(bag-vec2(0.,-38.8)));
		float slide = 1.0-smoothstep(0.26,1.75,dist+mid*0.65);
		lightness += track*(0.10+grit*0.45) + slide*(0.16+drag*0.65);
		lightness += grit*0.72 + drag*0.23 - wear*(0.23+drag*0.57);
	}
	vec3 c = tone.rgb;
	if(grass){
		// 마른 잎과 짙은 잎이 섞인 색, 가까이서 보이는 잎 결
		c = mix(c*vec3(0.66,0.74,0.66),c*vec3(0.98,0.86,0.66),clamp(0.5+patchiness*1.5+mid*0.8,0.0,1.0));
		float blade = texture(grain,p*vec2(11.0,6.0)).r-0.5;
		lightness += blade*0.55;
		NORMAL = (VIEW_MATRIX*vec4(0.0,1.0,0.0,0.0)).xyz; // 잔디판 옆면이 선으로 보이지 않게
		// 루와 홈 앞은 잔디를 둥글게 깎아 흙이 드러난다
		vec2 q = vec2(abs(p.x),p.y);
		float ring = min(length(q-vec2(19.4,-19.4)),min(length(q-vec2(0.0,-38.8)),length(q)-1.5))+mid*0.25+blade*0.12;
		c = mix(vec3(0.30,0.158,0.09)*1.02,c,smoothstep(4.45,4.6,ring));
	}else{
		float pebble = texture(grain,p*9.0).r-0.5;
		lightness += pebble*0.4;
		c = mix(c*vec3(0.93,0.90,0.88),c*vec3(1.08,1.03,0.96),clamp(0.5+patchiness*2.0,0.0,1.0));
	}
	ALBEDO = c*max(0.35,lightness);
	ROUGHNESS = 0.98;
	SPECULAR = 0.12;
}"""
	var mat := ShaderMaterial.new()
	mat.shader = _ground_shader
	mat.set_shader_parameter("grain",_grain)
	mat.set_shader_parameter("tone",tone)
	mat.set_shader_parameter("grass",grass)
	return mat

static func quality_label() -> String:
	return "절전" if not detail else ("표준" if medium else "고화질")


func dress_park(team: TeamData, night: bool, dusk: bool) -> void:
	if not _fence or not team: return
	_fence.albedo_color = Color("183f3d").lerp(team.primary_color,0.40)
	for i in range(0,_ads.size(),4):
		_ads[i].text = team.short_name + "  야구단"
	if _shirts:
		for i in range(0,_shirts.instance_count,3):
			_shirts.set_instance_color(i,team.primary_color.lightened(0.18))
	_lamps.emission_energy_multiplier = 4.0 if night else (2.0 if dusk else 0.4)
	if detail:
		_build_skyline(night,dusk)
		if night or dusk: _build_halos(0.8 if night else 0.35)
	if night and detail and not medium:
		for side in [-1,1]:
			var tower := OmniLight3D.new()
			tower.position = Vector3(44*side,37,-45)
			tower.omni_range = 110
			tower.light_energy = 0.48
			tower.omni_attenuation = 0.5
			tower.light_color = Color("c6ddff")
			_stadium_root.add_child(tower)


static func cloud_layer(parent: Node3D, dusk: bool) -> void:
	if not detail or medium or not _grain: return
	var cloud := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(680,680)
	cloud.mesh = plane
	cloud.position = Vector3(0,44,-80)
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type spatial;
render_mode cull_disabled,unshaded,depth_draw_never;
uniform sampler2D noise_map : repeat_enable,filter_linear_mipmap;
uniform bool sunset;
void fragment(){
	vec2 p=UV*vec2(0.6,0.78);
	float n=texture(noise_map,p).r*0.76+texture(noise_map,p*3.2).r*0.24;
	ALBEDO=sunset?vec3(1.,0.59,0.39):vec3(0.92,0.96,1.);
	ALPHA=smoothstep(0.49,0.8,n)*0.56*(1.-smoothstep(0.33,0.49,length(UV-0.5)));
}"""
	mat.set_shader_parameter("noise_map",_grain)
	mat.set_shader_parameter("sunset",dusk)
	cloud.material_override = mat
	parent.add_child(cloud)

static var _scuff: ShaderMaterial

static func scuff() -> ShaderMaterial:
	if not _scuff:
		_scuff = ShaderMaterial.new()
		_scuff.shader = Shader.new()
		_scuff.shader.code = """shader_type spatial;
render_mode unshaded;
void fragment(){
	vec2 p = UV-0.5;
	ALBEDO = vec3(0.085,0.043,0.024);
	ALPHA = (1.0-smoothstep(0.16,0.50,length(p)))*(0.19+0.10*sin(p.x*105.0));
}"""
	return _scuff


static func slide_mark(source: Node3D) -> void:
	if not detail or medium or not source.is_visible_in_tree(): return
	var mark := MeshInstance3D.new()
	var strip := PlaneMesh.new()
	strip.size = Vector2(0.52,1.65)
	mark.mesh = strip
	mark.material_override = scuff()
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	source.get_parent().add_child(mark)
	mark.top_level = true
	mark.global_position = source.global_position
	mark.global_position.y = 0.058
	mark.global_rotation.y = source.global_rotation.y
	var fade := mark.create_tween()
	fade.tween_property(mark,"transparency",1.0,1.0).set_delay(4.0)
	fade.tween_callback(mark.queue_free)

func set_occupancy(ratio: float) -> void:
	if not is_instance_valid(_crowd): return
	for child in _crowd.get_children():
		var mesh: MultiMesh=child.multimesh
		for i in mesh.instance_count:
			if float((i*7919)%10007)/10007.0>ratio:
				mesh.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(0,-100,0)))
