class_name FieldTracker3D
extends Node3D
## 레퍼런스 이미지 2 스타일 광각 구장 트래커:
## - 9인 야수 메탈릭 링 + 팀 컬러 원형 토큰 + 상단 "이름 #등번호" 라벨
## - 포구 야수 황금 링 강조 + 내야 땅볼 1루 송구 애니메이션
## - 빛나는 공 마커 + 지면 투영 링 + 3D 궤적 트레일 + 루상 주자 토큰

var _fielder_nodes: Dictionary = {} # pos_code -> { "root": Node3D, "home": Vector3, "ring": MeshInstance3D, "core": MeshInstance3D }
var _ball_marker_root: Node3D = null
var _ball_core_mesh: MeshInstance3D = null
var _ball_halo_mesh: MeshInstance3D = null
var _ground_ring_mesh: MeshInstance3D = null
var _trail_dots_root: Node3D = null
var _result_fx_ring: MeshInstance3D = null
var _runner_uniform := StandardMaterial3D.new()
var _live_tokens: Dictionary = {}
var _arriving: Dictionary = {}
var _runner_markers: Array[MeshInstance3D] = []

var _mat_ring_silver: StandardMaterial3D = null
var _mat_ring_gold: StandardMaterial3D = null
var _mat_ring_error: StandardMaterial3D = null
var _mat_core_defense: StandardMaterial3D = null
var _mat_trail_dot: StandardMaterial3D = null
var _mat_throw_dot: StandardMaterial3D = null
var _trail_spawn_accum: float = 0.0
var _throw_tween: Tween = null
var _runner_anim_root: Node3D = null
var _infield_in_active: bool = false


func _ready() -> void:
	_init_materials()
	_runner_uniform.albedo_color = Color("168a9c")
	_build_ball_marker()
	_build_trail_container()
	_build_result_fx_ring()
	_build_runner_markers()
	_runner_anim_root = Node3D.new()
	_runner_anim_root.name = "RunnerAnimTokens"
	add_child(_runner_anim_root)
	setup_fielders(PitchAndBatPhysics.get_default_fielders())
	set_tracking_visible(false)


func _init_materials() -> void:
	_mat_ring_silver = _make_emissive_mat(Color(0.84, 0.88, 0.94, 1.0), 0.35)
	_mat_ring_silver.metallic = 0.75
	_mat_ring_silver.roughness = 0.25
	_mat_ring_gold = _make_emissive_mat(Color(1.0, 0.84, 0.18, 1.0), 1.6)
	_mat_ring_gold.metallic = 0.65
	_mat_ring_error = _make_emissive_mat(Color(1.0, 0.18, 0.22, 1.0), 2.2)
	_mat_core_defense = _make_emissive_mat(Color(0.58, 0.18, 0.16, 1.0), 0.28)
	_mat_trail_dot = _make_emissive_mat(Color(1.0, 0.94, 0.38, 1.0), 1.5)
	_mat_throw_dot = _make_emissive_mat(Color(0.32, 0.90, 1.0, 1.0), 1.8)


func _make_emissive_mat(col: Color, energy: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.32
	return mat


func set_defense_team_color(col: Color) -> void:
	if _mat_core_defense != null:
		_mat_core_defense.albedo_color = col
		_mat_core_defense.emission = col


func _build_ball_marker() -> void:
	_ball_marker_root = Node3D.new()
	_ball_marker_root.name = "BallMarkerRoot"
	add_child(_ball_marker_root)

	_ball_core_mesh = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	_ball_core_mesh.mesh = sphere
	_ball_core_mesh.material_override = _make_emissive_mat(Color(1.0, 1.0, 1.0, 1.0), 1.6)
	_ball_marker_root.add_child(_ball_core_mesh)

	_ball_halo_mesh = MeshInstance3D.new()
	var halo_sphere: SphereMesh = SphereMesh.new()
	halo_sphere.radius = 0.90
	halo_sphere.height = 1.80
	_ball_halo_mesh.mesh = halo_sphere
	var halo_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.85, 0.22, 0.55), 1.8)
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ball_halo_mesh.material_override = halo_mat
	_ball_marker_root.add_child(_ball_halo_mesh)

	_ground_ring_mesh = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 1.05
	torus.outer_radius = 1.45
	_ground_ring_mesh.mesh = torus
	_ground_ring_mesh.material_override = _make_emissive_mat(Color(1.0, 0.95, 0.35, 1.0), 1.5)
	add_child(_ground_ring_mesh)


func _build_trail_container() -> void:
	_trail_dots_root = Node3D.new()
	_trail_dots_root.name = "BallTrailDots"
	add_child(_trail_dots_root)


func _build_result_fx_ring() -> void:
	_result_fx_ring = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 2.0
	torus.outer_radius = 2.9
	_result_fx_ring.mesh = torus
	_result_fx_ring.visible = false
	add_child(_result_fx_ring)


func _build_runner_markers() -> void:
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	var runner_positions: Array[Vector3] = [
		Vector3(diag - 1.2, 0.35, -diag + 0.6),
		Vector3(0.0, 0.35, -diag * 2.0 + 1.2),
		Vector3(-diag + 1.2, 0.35, -diag + 0.6),
	]
	var runner_mat: StandardMaterial3D = _make_emissive_mat(Color(0.20, 0.85, 1.0, 1.0), 1.4)
	for pos: Vector3 in runner_positions:
		var m: MeshInstance3D = MeshInstance3D.new()
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 1.55
		cyl.bottom_radius = 1.65
		cyl.height = 0.42
		m.mesh = cyl
		m.material_override = runner_mat
		m.position = pos
		m.visible = false
		add_child(m)
		_runner_markers.append(m)


func update_base_runners(bases: Array[bool], show_runners: bool = true) -> void:
	for i: int in range(mini(3, _runner_markers.size())):
		_runner_markers[i].visible = show_runners and (i < bases.size()) and bases[i] and not _arriving.has(i)


func _get_base_world_pos(base_idx: int) -> Vector3:
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	match base_idx:
		0:
			return Vector3(0.0, 0.40, 0.0) # 홈
		1:
			return Vector3(diag - 0.8, 0.40, -diag + 0.5) # 1루
		2:
			return Vector3(0.0, 0.40, -diag * 2.0 + 0.9) # 2루
		3:
			return Vector3(-diag + 0.8, 0.40, -diag + 0.5) # 3루
		_:
			return Vector3(0.0, 0.40, 0.0) # 득점(홈)


# 광각 화면에서는 단순화한 유니폼과 모자를 사용하고 실제 이동 거리에 맞춰 걷는다.
class FieldPlayer extends Node3D:
	var legs: Array[Node3D] = []
	var arms: Array[Node3D] = []
	var last: Vector3
	var stride: float = 0.0

	func _process(_delta: float) -> void:
		if not is_visible_in_tree():
			return
		var step: Vector3 = global_position - last
		last = global_position
		step.y = 0
		var swing: float = 0
		if step.length() > 0.001 and step.length() < 3:
			rotation.y = atan2(step.x, step.z)
			stride += step.length() * 1.8
			swing = sin(stride) * 0.75
		for i: int in range(2):
			legs[i].rotation.x = swing
			arms[i].rotation.x = -swing - 0.35
			swing = -swing


func _add_field_player(parent: Node3D, uniform: Material) -> void:
	var figure := FieldPlayer.new()
	parent.add_child(figure)
	figure.position.y = 0.34
	figure.last = figure.global_position
	var white := _make_emissive_mat(Color("e0e5ea"), 0.15)
	var skin := _make_emissive_mat(Color("d89d76"), 0.12)
	for side: int in [-1, 1]:
		var hip := Node3D.new()
		hip.position = Vector3(side * 0.23, 1.0, 0)
		figure.add_child(hip)
		figure.legs.append(hip)
		_uniform_part(hip, Vector3(0.38, 0.95, 0.42), Vector3(0,-0.48,0), white)
		var shoulder := Node3D.new()
		shoulder.position = Vector3(side * 0.62, 1.85, 0)
		figure.add_child(shoulder)
		figure.arms.append(shoulder)
		_uniform_part(shoulder, Vector3(0.32, 0.94, 0.38), Vector3(0,-0.42,0), uniform)
	_uniform_part(figure, Vector3(1.03, 1.07, 0.65), Vector3(0,1.52,0), uniform)
	_uniform_part(figure, Vector3(0.85, 0.72, 0.81), Vector3(0,2.38,0), skin)
	_uniform_part(figure, Vector3(1.02, 0.32, 1.05), Vector3(0,2.85,0.1), uniform)


func _uniform_part(parent: Node3D, dimensions: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.material_override = mat
	item.position = pos
	parent.add_child(item)


func _make_runner_token(name_text: String) -> MeshInstance3D:
	var token := MeshInstance3D.new()
	token.mesh = _runner_markers[0].mesh
	token.material_override = _runner_markers[0].material_override
	_runner_anim_root.add_child(token)
	_add_field_player(token, _runner_uniform)
	var label := Label3D.new()
	label.font = GameConfig.display_font
	label.text = name_text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.00048
	label.font_size = 60
	label.outline_size = 14
	label.position.y = 0.6
	label.offset.y = -23
	label.no_depth_test = true
	label.modulate = Color("7bffff")
	token.add_child(label)
	return token


## 루 사이의 위치 (1.5 = 1루와 2루의 가운데)
func _runner_pos(progress: float) -> Vector3:
	var base: int = floori(progress)
	return _get_base_world_pos(base).lerp(_get_base_world_pos(base + 1), progress - base) + Vector3.UP * 0.5


func show_live_runner(start: int, progress: float, name_text: String) -> void:
	if not _live_tokens.has(start):
		_live_tokens[start] = _make_runner_token(name_text)
		if start > 0:
			_runner_markers[start - 1].hide()
	_live_tokens[start].position = _runner_pos(progress)


## 아웃된 주자는 바로 치운다
func drop_live_runner(start: int) -> void:
	if _live_tokens.has(start):
		_live_tokens[start].queue_free()
		_live_tokens.erase(start)


## 결과가 나온 뒤에도 아직 달리고 있는 주자가 있는지
func is_running() -> bool:
	return _runner_anim_root.get_child_count() > 0


func clear_live_runners() -> void:
	for token: MeshInstance3D in _live_tokens.values():
		token.queue_free()
	_live_tokens.clear()


## 결과가 정해진 뒤에도 주자가 자기 주력대로 끝까지 달린다.
## moves: [출발 루, 도착 루, 지금 위치(없으면 출발 루)], legs: 루별 주자가 한 루를 가는 시간(초), [0]은 타자
## retired: 송구로 잡힐 주자 [출발 루, 지금 위치, 공이 도착할 때까지 남은 시간]
## 반환: 모두 도착할 때까지 걸리는 시간(초)
func animate_runners_advance(moves: Array[Array], legs: Array[float] = [], retired: Array[Array] = []) -> float:
	finish_runners()
	var longest: float = 0.0
	for mv: Array in moves:
		var end_b: int = int(mv[1])
		var progress: float = mv[2] if mv.size() > 2 else float(mv[0])
		if progress >= end_b:
			continue
		var sec: float = (end_b - progress) * _leg_sec(legs, int(mv[0]))
		longest = maxf(longest, sec)
		var token: MeshInstance3D = _make_runner_token("")
		var tw: Tween = token.create_tween()
		tw.tween_method(func(at: float) -> void: token.position = _runner_pos(minf(at, 3.999)), progress, float(end_b), sec)
		if end_b < 4:
			_arriving[end_b - 1] = token
			tw.tween_callback(func() -> void:
				if _arriving.get(end_b - 1) == token:
					_arriving.erase(end_b - 1)
					_runner_markers[end_b - 1].visible = true
			)
		tw.tween_callback(token.queue_free)
	for out: Array in retired:
		var sec: float = float(out[2])
		if sec <= 0.0:
			continue
		var token: MeshInstance3D = _make_runner_token("")
		var from: float = float(out[1])
		var reach: float = minf(from + sec / _leg_sec(legs, int(out[0])), floorf(from) + 0.97) # 베이스를 밟기 전에 잡힌다
		var tw: Tween = token.create_tween()
		tw.tween_method(func(at: float) -> void: token.position = _runner_pos(at), from, reach, sec)
		tw.tween_callback(token.queue_free)
	return longest


func _leg_sec(legs: Array[float], start: int) -> float:
	return legs[start] if start < legs.size() else 4.2


## 달리던 주자를 모두 치운다 (다음 공으로 넘어갈 때)
func finish_runners() -> void:
	clear_live_runners()
	_arriving.clear()
	for c: Node in _runner_anim_root.get_children():
		c.queue_free()


## 단일 주자 도루 이동 애니메이션 (from_base: 1 또는 2 -> to_base: 2 또는 3).
func animate_steal_runner(from_base: int, to_base: int, sec: float) -> void:
	if _runner_anim_root == null:
		return
	var token: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 1.50
	cyl.bottom_radius = 1.60
	cyl.height = 0.50
	token.mesh = cyl
	token.material_override = _make_emissive_mat(Color(1.0, 0.86, 0.20, 1.0), 2.0)
	token.position = _get_base_world_pos(from_base)
	_runner_anim_root.add_child(token)
	var tw: Tween = token.create_tween()
	tw.tween_property(token, "position", _get_base_world_pos(to_base), sec)
	tw.tween_callback(token.queue_free)


## 전진수비 ON/OFF 시 내야수 4인(1B/2B/3B/SS) 3D 배치 이동.
func set_infield_in(enabled: bool) -> void:
	_infield_in_active = enabled
	for pos_code: String in ["1B", "2B", "3B", "SS"]:
		if not _fielder_nodes.has(pos_code):
			continue
		var info: Dictionary = _fielder_nodes[pos_code] as Dictionary
		var root: Node3D = info["root"] as Node3D
		var base_home: Vector3 = info.get("base_home", info["home"]) as Vector3
		var shifted: Vector3 = base_home + (Vector3(0.0, 0.0, 6.5) if enabled else Vector3.ZERO)
		info["home"] = shifted
		root.position = shifted


func setup_fielders(fielders: Array[Dictionary]) -> void:
	for key: Variant in _fielder_nodes.keys():
		var info: Dictionary = _fielder_nodes[key] as Dictionary
		var root_node: Node3D = info["root"] as Node3D
		if is_instance_valid(root_node):
			root_node.queue_free()
	_fielder_nodes.clear()

	for f: Dictionary in fielders:
		var pos_code: String = String(f["pos"])
		var world_pos: Vector3 = f["world"] as Vector3
		var player_lbl: String = String(f.get("label", "%s" % String(f.get("name", pos_code))))

		var root: Node3D = Node3D.new()
		root.name = "Fielder_%s" % pos_code
		root.position = Vector3(world_pos.x, 0.25, world_pos.z)
		root.visible = _ball_halo_mesh.visible # 토큰은 광각 트래킹 중에만 표시
		add_child(root)

		# 레퍼런스 이미지 스타일: 외곽 메탈릭 실버/골드 토러스 링 + 내부 팀 컬러 코어 디스크
		var ring: MeshInstance3D = MeshInstance3D.new()
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = 1.45
		torus.outer_radius = 2.05
		ring.mesh = torus
		ring.material_override = _mat_ring_silver
		ring.position = Vector3(0.0, 0.22, 0.0)
		root.add_child(ring)

		var core: MeshInstance3D = MeshInstance3D.new()
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 1.48
		cyl.bottom_radius = 1.55
		cyl.height = 0.34
		core.mesh = cyl
		core.material_override = _mat_core_defense
		core.position = Vector3(0.0, 0.12, 0.0)
		root.add_child(core)
		_add_field_player(root, _mat_core_defense)

		var lbl: Label3D = Label3D.new()
		lbl.font = GameConfig.display_font
		lbl.text = player_lbl
		lbl.font_size = 64
		lbl.pixel_size = 0.00045 # 거리와 상관없이 화면에서 같은 크기(약 20px)
		lbl.fixed_size = true
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.position = Vector3(0.0, 3.7, 0.0)
		lbl.offset.y = 10
		lbl.modulate = Color(0.98, 0.99, 1.0, 0.98)
		lbl.outline_size = 12
		root.add_child(lbl)

		_fielder_nodes[pos_code] = {
			"root": root,
			"home": Vector3(world_pos.x, 0.25, world_pos.z),
			"base_home": Vector3(world_pos.x, 0.25, world_pos.z),
			"ring": ring,
			"core": core,
		}
	if _infield_in_active:
		set_infield_in(true)


func reset_fielders_to_home() -> void:
	if _throw_tween != null and _throw_tween.is_valid():
		_throw_tween.kill()
	for key: Variant in _fielder_nodes.keys():
		var info: Dictionary = _fielder_nodes[key] as Dictionary
		var root: Node3D = info["root"] as Node3D
		var home: Vector3 = info["home"] as Vector3
		var ring: MeshInstance3D = info["ring"] as MeshInstance3D
		root.position = home
		ring.material_override = _mat_ring_silver
	clear_trail()
	_result_fx_ring.visible = false


func set_tracking_visible(is_wide_tracking: bool) -> void:
	for key: Variant in _fielder_nodes.keys():
		var info: Dictionary = _fielder_nodes[key] as Dictionary
		var root: Node3D = info["root"] as Node3D
		root.visible = is_wide_tracking
	_ball_halo_mesh.visible = is_wide_tracking
	_ground_ring_mesh.visible = is_wide_tracking


func set_ball_world_position(pos: Vector3, record_trail: bool = false, delta: float = 0.016) -> void:
	_ball_marker_root.visible = true
	_ball_marker_root.global_position = pos
	_ground_ring_mesh.global_position = Vector3(pos.x, 0.12, pos.z)
	if record_trail:
		_trail_spawn_accum += delta
		if _trail_spawn_accum >= 0.035:
			_trail_spawn_accum = 0.0
			_spawn_trail_dot(pos, _mat_trail_dot)


func hide_ball() -> void:
	_ball_marker_root.visible = false
	_ground_ring_mesh.visible = false


func clear_trail() -> void:
	_trail_spawn_accum = 0.0
	for child: Node in _trail_dots_root.get_children():
		child.queue_free()


func _spawn_trail_dot(pos: Vector3, mat: Material) -> void:
	var dot: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.36
	sm.height = 0.72
	dot.mesh = sm
	dot.material_override = mat
	dot.position = pos
	_trail_dots_root.add_child(dot)


func cover_base(code: String, base: int, duration: float) -> void:
	if not _fielder_nodes.has(code):
		return
	var root: Node3D = _fielder_nodes[code].root
	var target: Vector3 = _get_base_world_pos(base)
	target.y = 0.25
	root.create_tween().tween_property(root, "position", target, maxf(0.1, duration))


func move_active_fielder(pos_code: String, target_world: Vector3, duration_sec: float) -> void:
	if not _fielder_nodes.has(pos_code):
		return
	var info: Dictionary = _fielder_nodes[pos_code] as Dictionary
	var root: Node3D = info["root"] as Node3D
	var ring: MeshInstance3D = info["ring"] as MeshInstance3D
	ring.material_override = _mat_ring_gold
	var dst: Vector3 = Vector3(target_world.x, 0.25, target_world.z)
	var tw: Tween = create_tween()
	tw.tween_property(root, "position", dst, maxf(duration_sec, 0.25)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func trigger_play_fx(play_result: Dictionary) -> void:
	var code: String = String(play_result.get("result_code", ""))
	var f_pos: String = String(play_result.get("fielder_pos", ""))
	var target: Vector3 = play_result.get("fielder_target", Vector3.ZERO) as Vector3

	if play_result.has("throw_base"):
		_show_fx_ring(_get_base_world_pos(play_result.throw_base), Color.ORANGE if play_result.throw_out else Color.CYAN)
	elif code == "ERROR":
		if _fielder_nodes.has(f_pos):
			var info: Dictionary = _fielder_nodes[f_pos] as Dictionary
			var ring: MeshInstance3D = info["ring"] as MeshInstance3D
			ring.material_override = _mat_ring_error
		_show_fx_ring(target, Color(1.0, 0.15, 0.20, 1.0))
	elif code == "HOME_RUN":
		_show_fx_ring(target, Color(1.0, 0.88, 0.15, 1.0))
	elif code == "GROUND_OUT":
		if play_result.get("force_second", false):
			var second: Vector3 = _get_base_world_pos(2) + Vector3.UP * 0.75
			_throw_tween = create_tween()
			var sec: float = play_result.get("throw_sec", 0.9)
			_throw_tween.tween_interval(minf(0.5, sec * 0.5))
			_throw_tween.tween_property(_ball_marker_root, "global_position", second, maxf(0.2, sec - 0.5))
			_throw_tween.tween_callback(_show_fx_ring.bind(second, Color.ORANGE))
			if play_result.double_play:
				_throw_tween.tween_callback(_play_throw_to_first.bind(second, "2B", play_result.get("relay_sec", 0.9)))
		else:
			_play_throw_to_first(target, f_pos, play_result.get("throw_sec", 0.9))
	elif not bool(play_result.get("is_out", false)):
		_show_fx_ring(target, Color(0.22, 0.96, 0.55, 1.0))
	else:
		_show_fx_ring(target, Color(0.35, 0.75, 1.0, 1.0))


func _play_throw_to_first(from_world: Vector3, fielder_pos: String, sec: float = 0.9) -> void:
	if fielder_pos == "1B" or not _fielder_nodes.has("1B"):
		_show_fx_ring(from_world, Color(0.35, 0.85, 1.0, 1.0))
		return
	var fb_info: Dictionary = _fielder_nodes["1B"] as Dictionary
	var fb_root: Node3D = fb_info["root"] as Node3D
	var fb_ring: MeshInstance3D = fb_info["ring"] as MeshInstance3D
	fb_ring.material_override = _mat_ring_gold
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	var first_base_pos: Vector3 = Vector3(diag, 1.15, -diag)
	var start_pos: Vector3 = Vector3(from_world.x, 1.15, from_world.z)

	# 1루수 토큰이 베이스로 커버 이동
	var fb_tw: Tween = create_tween()
	fb_tw.tween_property(fb_root, "position", Vector3(diag, 0.25, -diag), 0.38).set_trans(Tween.TRANS_SINE)

	# 송구 궤적 점 6개 + 공 마커 이동
	for k: int in range(1, 6):
		var frac: float = float(k) / 6.0
		var pt: Vector3 = start_pos.lerp(first_base_pos, frac) + Vector3(0.0, sin(PI * frac) * 1.4, 0.0)
		_spawn_trail_dot(pt, _mat_throw_dot)
	if _throw_tween != null and _throw_tween.is_valid():
		_throw_tween.kill()
	_throw_tween = create_tween()
	_throw_tween.tween_interval(minf(0.5, sec * 0.5)) # 공을 꺼내 던질 자세를 잡는 시간
	_throw_tween.tween_property(_ball_marker_root, "global_position", first_base_pos, maxf(0.2, sec - 0.5))
	_throw_tween.tween_callback(func() -> void: _show_fx_ring(first_base_pos, Color(0.35, 0.88, 1.0, 1.0)))


## 견제구: 마운드에서 해당 루로 공을 던지고 내야수가 베이스로 들어간다.
func play_pickoff_throw(base: int) -> void:
	var base_pos: Vector3 = _get_base_world_pos(base)
	move_active_fielder(["1B", "SS", "3B"][base - 1], base_pos, 0.45)
	set_ball_world_position(Vector3(0.0, 1.5, -18.0))
	_ground_ring_mesh.visible = false
	_throw_tween = create_tween()
	_throw_tween.tween_interval(0.25)
	_throw_tween.tween_property(_ball_marker_root, "global_position", base_pos + Vector3(0.0, 0.8, 0.0), 0.4)
	_throw_tween.tween_callback(func() -> void: _show_fx_ring(base_pos, Color(0.35, 0.88, 1.0, 1.0)))


func _show_fx_ring(world_pos: Vector3, col: Color) -> void:
	_result_fx_ring.visible = true
	_result_fx_ring.position = Vector3(world_pos.x, 0.35, world_pos.z)
	_result_fx_ring.scale = Vector3(0.4, 1.0, 0.4)
	_result_fx_ring.material_override = _make_emissive_mat(col, 2.0)
	var tw: Tween = create_tween()
	tw.tween_property(_result_fx_ring, "scale", Vector3(2.8, 1.0, 2.8), 0.55).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
