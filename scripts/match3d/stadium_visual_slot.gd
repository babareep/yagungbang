class_name StadiumVisualSlot
extends Node3D
## 외부 .glb/.gltf 야구장 모델 교체 슬롯 + 업그레이드된 잠실형(파크팩터 1.00) 3D 야구장.
## 좌표계: 홈플레이트 (0,0,0), 투수 마운드 (0, 0.25, -18.44), 중앙 펜스 (0, 0, -125).

@export var custom_stadium_scene: PackedScene = null

var _stadium_root: Node3D = null
var _scoreboard_label: Label3D = null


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


func rebuild_stadium() -> void:
	_rows.clear()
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
	var mat_stand: StandardMaterial3D = _make_mat(Color("29485b"), 0.8)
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
		b_mesh.size = Vector3(PitchAndBatPhysics.BASE_BAG_M, 0.1, PitchAndBatPhysics.BASE_BAG_M)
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

		# Close the foul territory between the backstop and the last outfield panel.
		var along := Vector3(side,0,-1).normalized()
		var out := Vector3(side,0,1).normalized()
		var tangent := (_pole_point(SEGMENTS)-_pole_point(SEGMENTS-1)).normalized()
		tangent.x *= side
		var corner := Vector3(pole_pos.x,0,pole_pos.z)
		var joint := corner + tangent * RAIL / tangent.dot(out)
		var start := out*RAIL + along*(RAIL-sqrt(2.0)*BACK)
		var yaw := -side*PI/4
		for ends in [[start,joint],[joint,corner]]:
			var delta: Vector3 = ends[1]-ends[0]
			var mid_rail: Vector3 = (ends[0]+ends[1])*0.5
			var angle := atan2(delta.x,delta.z)
			var size := Vector3(0.36,1.24,delta.length()+0.08)
			_stand_block(mid_rail+Vector3.UP*.62,angle,size,mat_fence)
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
	_stand_block(Vector3(0, 1.5, BACK), 0, Vector3(36, 3, 0.5), mat_fence)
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
	var fence_h: float = GameConfig.FENCE_HEIGHT_M
	for i: int in range(segments):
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
		wall.material_override = mat_fence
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
		_fence_sign(i, mid + face * 0.36, atan2(face.x, face.z), seg_len)

		# 중앙 시야 보호막과 짙은 녹색 계단식 외야석
		var outward: Vector3 = Vector3(-seg_vec.z, 0, seg_vec.x).normalized()
		if outward.dot(mid) < 0:
			outward = -outward
		if absf(mid.x) < 15:
			_stand_block(mid + outward * 8 + Vector3.UP * 7, yaw, Vector3(10, 14, seg_len + 2), mat_stand_upper)
		else:
			for row: int in range(14):
				var tone: Color = Color("226757") if row % 2 == 0 else Color("34836b")
				_seat_row(mid + outward * (3.5 + row * 1.05), yaw, seg_len + row * 0.06, 3.0 + row * 0.65, tone)
		_stand_block(mid + outward * 2.5 + Vector3.UP * 1.7, yaw, Vector3(1.5, 3.4, seg_len + 0.5), mat_stand)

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
	_scoreboard_label.font = GameConfig.display_font
	_scoreboard_label.font_size = 76
	_scoreboard_label.pixel_size = 0.028
	_scoreboard_label.position = Vector3(0.0, 24.0, -GameConfig.FENCE_CENTER_M - 8.9)
	_scoreboard_label.modulate = Color(1.0, 0.92, 0.35, 1.0)
	_scoreboard_label.outline_size = 10
	_stadium_root.add_child(_scoreboard_label)

	for side: int in [-1, 1]:
		_stand_block(Vector3(side * 12.0, 14.5, -GameConfig.FENCE_CENTER_M - 10.0), 0, Vector3(1.6, 10, 2), mat_stand_upper)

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
		hm.size = Vector3(7.0, 3.2, 1.0)
		head.mesh = hm
		head.material_override = mat_light_glow
		head.look_at_from_position(Vector3(tpos.x, 36.5, tpos.z), Vector3(0.0, 0.0, -40.0), Vector3.UP)
		_stadium_root.add_child(head)


const FENCE_MARKS: Dictionary = {0: "100m", 6: "115m", 12: "125m", 18: "115m", 23: "100m"}
const FENCE_ADS: Array[Array] = [ # 실제 회사 이름은 쓰지 않는다
	["별별치킨", Color("d8352a"), Color.WHITE], ["구름커피", Color("f4f1e6"), Color("5b3a22")], ["바로택배", Color("1f5fc4"), Color.WHITE],
	["새벽우유", Color("eef6ff"), Color("1d58a8")], ["야궁빵", Color("ffc531"), Color("15233c")], ["달빛호텔", Color("2a2552"), Color("ffe08a")],
]


## 담장 한 칸에 거리 표시나 광고판을 붙인다
func _fence_sign(idx: int, pos: Vector3, yaw: float, width: float) -> void:
	var text: String = FENCE_MARKS.get(idx, "")
	var ink: Color = Color(1.0, 0.94, 0.45)
	if text.is_empty():
		if idx % 2 == 0:
			return
		var ad: Array = FENCE_ADS[(idx / 2) % FENCE_ADS.size()]
		text = ad[0]
		ink = ad[2]
		_stand_block(pos + Vector3.UP * 1.4, yaw, Vector3(width * 0.96, 1.9, 0.1), _make_mat(ad[1], 0.6, 0.12))
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font = GameConfig.display_font
	lbl.font_size = 96
	lbl.pixel_size = 0.0155
	lbl.outline_size = 0
	lbl.modulate = ink
	lbl.position = pos + Vector3.UP * 1.4 + Vector3(sin(yaw), 0.0, cos(yaw)) * 0.12
	lbl.rotation.y = yaw
	_stadium_root.add_child(lbl)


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
	if not _rows.has(tone):
		var batch := MultiMeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.material = _make_mat(tone)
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
