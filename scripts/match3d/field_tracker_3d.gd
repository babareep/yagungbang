class_name FieldTracker3D
extends Node3D
## 레퍼런스 이미지 2 스타일 광각 구장 트래커:
## - 9인 야수 메탈릭 링 + 팀 컬러 원형 토큰 + 상단 "이름 #등번호" 라벨
## - 포구 야수 황금 링 강조 + 내야 땅볼 1루 송구 애니메이션
## - 빛나는 공 마커 + 지면 투영 링 + 3D 궤적 트레일 + 루상 주자 토큰

signal pivot_out

var holder: String = "" # 공을 글러브에 쥐고 있는 야수: 공이 그 글러브를 따라간다
var run_m: Dictionary = {} # player_id -> 이번 경기에 뛴 거리(m). 야수 체력에 쓴다
var _fielder_nodes: Dictionary = {} # pos_code -> { "root": Node3D, "home": Vector3, "player": FieldPlayer }
var _ball_marker_root: Node3D = null
var _ball_core_mesh: MeshInstance3D = null
var _ball_halo_mesh: MeshInstance3D = null
var _ground_ring_mesh: MeshInstance3D = null
var _ball_shadow: MeshInstance3D = null
var _ring_tween: Tween
var _trail_dots_root: Node3D = null
var _result_fx_ring: MeshInstance3D = null
var defer_rings: bool = false # 켜져 있으면 결과 원을 바로 띄우지 않고 release_ring까지 기다린다
var _pending_ring: Array = []
var _defense_color: Color = Color(0.58, 0.18, 0.16)
var _defense_accent: Color = Color.WHITE
var _offense_color: Color = Color("168a9c")
var _offense_accent: Color = Color.WHITE
var _base_runners: Array[FieldPlayer] = []
var _umpires: Array[FieldPlayer] = [] # 1루·2루·3루·홈 심판
var _live_tokens: Dictionary = {}
var _arriving: Dictionary = {}
var _runner_markers: Array[Node3D] = []

var _mat_trail_dot: StandardMaterial3D = null
var _trail_spawn_accum: float = 0.0
var _throw_tween: Tween = null
signal relay_started(target: Vector3)
var in_hand: bool = false: # 야수가 공을 쥐고 있다. 이때는 손이 보이게 공을 실제 크기로 줄인다
	set(v):
		in_hand = v
		_ball_marker_root.scale = Vector3.ONE * (HELD_SCALE if v else BALL_PLAY_SCALE)
		_ground_ring_mesh.visible = false # 공 둘레 링은 쓰지 않는다(사용자 요청)
var cutoff_pos: Vector3 = Vector3.ZERO # 중계 야수가 서 있는 곳


## 투구 때와 타구 때 공 크기는 같다 (예전 호출부를 위해 남겨 둔다)
func set_pitch_size(_on: bool) -> void:
	if not in_hand:
		_ball_marker_root.scale = Vector3.ONE * BALL_PLAY_SCALE
var _fielder_tweens: Array[Tween] = []
var _runner_anim_root: Node3D = null
var _infield_in_active: bool = false


func _ready() -> void:
	_init_materials()
	_build_ball_marker()
	_build_trail_container()
	_build_result_fx_ring()
	_build_runner_markers()
	_runner_anim_root = Node3D.new()
	_runner_anim_root.name = "RunnerAnimTokens"
	add_child(_runner_anim_root)
	for i: int in 4: # 타자와 주자 셋. 타격 순간에 만들면 화면이 멈칫한다
		_idle_runners.append(_new_runner())
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	for i: int in range(4):
		var spot: Vector3 = [Vector3(diag + 4.0, 0.05, -diag + 0.5), Vector3(-4.0, 0.05, -diag * 2.0 - 5.5), Vector3(-diag - 4.0, 0.05, -diag + 0.5), Vector3(-1.8, 0.05, 3.2)][i]
		var ump: FieldPlayer = FieldPlayer.create(CharacterVisualSlot.CharacterRole.UMPIRE, Color(0.10, 0.12, 0.15), Color(0.85, 0.88, 0.92), 0, i < 3) # 루심은 마스크를 쓰지 않는다
		ump.position = spot
		add_child(ump)
		_umpires.append(ump)
	setup_fielders(PitchAndBatPhysics.get_default_fielders())
	set_tracking_visible(false)


func _init_materials() -> void:
	_mat_trail_dot = _make_emissive_mat(Color(1.0, 1.0, 1.0, 1.0), 1.2)


## 야구공 실밥 무늬 (구의 위도·경도 그림). 실밥 곡선은 테니스공 곡선 a·cos t + b·cos 3t 꼴이다
static func _seam_texture() -> ImageTexture:
	var w: int = 512
	var h: int = 256
	var img := Image.create(w, h, true, Image.FORMAT_RGB8)
	img.fill(Color(0.93, 0.91, 0.86))
	var a: float = 0.7
	var b: float = 0.3
	var c: float = 2.0 * sqrt(a * b)
	var n: int = 216 # 실밥 수(실제 공은 108쌍)
	for k: int in range(n):
		var t: float = TAU * float(k) / float(n)
		var p := Vector3(a * cos(t) + b * cos(3.0 * t), c * sin(2.0 * t), a * sin(t) - b * sin(3.0 * t))
		var tan := Vector3(-a * sin(t) - 3.0 * b * sin(3.0 * t), 2.0 * c * cos(2.0 * t), a * cos(t) - 3.0 * b * cos(3.0 * t)).normalized()
		var side: Vector3 = p.cross(tan).normalized()
		for s: float in [-1.0, 1.0]: # 솔기 양쪽으로 비스듬한 실밥
			for i: int in range(6):
				var q: Vector3 = (p + side * s * (0.025 + 0.012 * i) + tan * 0.010 * i).normalized()
				_seam_dot(img, q, Color(0.78, 0.10, 0.10))
		for i: int in range(3): # 솔기 선
			_seam_dot(img, (p + tan * 0.012 * i).normalized(), Color(0.80, 0.78, 0.72))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 구 위의 한 점을 SphereMesh UV 그림에 찍는다 (극 쪽은 가로로 넓게)
static func _seam_dot(img: Image, d: Vector3, col: Color) -> void:
	var u: float = fposmod(atan2(d.x, d.z) / TAU, 1.0)
	var v: float = acos(clampf(d.y, -1.0, 1.0)) / PI
	var cx: int = int(u * img.get_width())
	var cy: int = int(v * img.get_height())
	var rx: int = int(ceil(1.5 / maxf(sqrt(maxf(1.0 - d.y * d.y, 0.0)), 0.15)))
	for y: int in range(cy - 1, cy + 2):
		for x: int in range(cx - rx, cx + rx + 1):
			if y >= 0 and y < img.get_height():
				img.set_pixel(posmod(x, img.get_width()), y, col)


## 공을 돌린다. 축은 월드 기준, 0이면 멈춘다
func set_spin(axis: Vector3, rpm: float) -> void:
	_spin_axis = axis.normalized() if axis.length() > 0.001 else Vector3.ZERO
	_spin_rev = rpm / 60.0 * SPIN_VIEW


func _make_emissive_mat(col: Color, energy: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.32
	if col.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


## 야수와 주자에게 유니폼을 입힌다. 색이 그대로면 다시 만들지 않는다.
func set_team_colors(defense: Color, defense_accent: Color, offense: Color, offense_accent: Color) -> void:
	_defense_color = defense
	_defense_accent = defense_accent
	for info: Dictionary in _fielder_nodes.values():
		_dress(info.player, defense, defense_accent)
	_offense_color = offense
	_offense_accent = offense_accent
	for p: FieldPlayer in _base_runners:
		_dress(p, offense, offense_accent)


func dress_roster(defense: Dictionary, pitcher: PlayerData) -> void:
	for code: String in _fielder_nodes:
		var data: PlayerData = pitcher if code == "P" else defense.get(code)
		if data == null:
			continue
		var actor: FieldPlayer = _fielder_nodes[code].player
		var left := data.throws == PlayerData.Handedness.LEFT and code != "C"
		if actor.is_left_handed != left:
			actor.configure(actor.role,_defense_color,_defense_accent,left,data.jersey_number())
		if actor.athlete != null:
			actor.fit_body(data)


func dress_runner(base: int, data: PlayerData) -> void:
	var actor: FieldPlayer = _base_runners[base - 1]
	if actor.athlete != null and data != null:
		actor.fit_body(data)


func _dress(p: FieldPlayer, primary: Color, accent: Color) -> void:
	if p.jersey_primary_color != primary or p.jersey_accent_color != accent:
		p.configure(p.role, primary, accent, false, p.jersey_number)


## 야수의 동작: throw, catch, dive
func act(code: String, kind: String, toward: Vector3 = Vector3.INF, wind: float = 0.5) -> void:
	if _fielder_nodes.has(code):
		_fielder_nodes[code].player.act(kind, toward, wind)


func field_ball(code: String, kind: String, height: float, lead: float) -> void:
	if _fielder_nodes.has(code):
		_fielder_nodes[code].player.field_ball(kind,height,lead)


## 펜스 점프 (홈런 강탈 시도): 접촉 0.5초 전에 호출한다
func act_wall(code: String, wall: Dictionary) -> void:
	if _fielder_nodes.has(code):
		_fielder_nodes[code].player.begin_wall(wall)


## 그 루의 심판이 판정 동작을 한다
func umpire_call(base: int, is_out: bool) -> void:
	if base >= 1 and base <= 4:
		_umpires[base - 1].act("out" if is_out else "safe", _get_base_world_pos(base))


func slide_live_runner(start: int, returning: bool = false) -> void:
	if _live_tokens.has(start):
		var runner: FieldPlayer = _live_tokens[start].get_child(0)
		runner.act("head_slide" if returning and runner.athlete != null else "slide")


## 지금 화면에 그린 공의 반지름(m)
func ball_radius() -> float:
	return BALL_VIS_R * _ball_marker_root.scale.x


func ball_position() -> Vector3:
	return _ball_marker_root.global_position


const BALL_VIS_SCALE: float = 0.6 # 화면 속 공 크기 (예전 0.11m 공의 0.6배)
const BALL_VIS_R: float = 0.11 * BALL_VIS_SCALE
const BALL_PLAY_SCALE: float = 0.56 # 투구와 인플레이 타구 모두 실제 공 크기(반지름 3.7cm)로 그린다
const HELD_SCALE: float = 0.4
const SPIN_VIEW: float = 0.3 # 실제 회전수의 0.3배로 보여 준다. 그대로면 화면 주사율보다 빨라 멈춘 듯 보인다
var _spin_axis: Vector3 = Vector3.ZERO
var _spin_rev: float = 0.0 # 손에 쥐고 있을 때 (반지름 2.6cm: 손가락 사이에 숨는 크기)


func _build_ball_marker() -> void:
	_ball_marker_root = Node3D.new()
	_ball_marker_root.name = "BallMarkerRoot"
	_ball_marker_root.scale = Vector3.ONE * BALL_PLAY_SCALE
	add_child(_ball_marker_root)

	_ball_core_mesh = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = BALL_VIS_R
	sphere.height = BALL_VIS_R * 2.0
	_ball_core_mesh.mesh = sphere
	var leather := StandardMaterial3D.new() # 빛을 그대로 받는 가죽과 빨간 실밥
	leather.albedo_texture = _seam_texture()
	leather.roughness = 0.65
	_ball_core_mesh.material_override = leather
	_ball_marker_root.add_child(_ball_core_mesh)

	_ball_halo_mesh = MeshInstance3D.new()
	var halo_sphere: SphereMesh = SphereMesh.new()
	halo_sphere.radius = 0.24 * BALL_VIS_SCALE
	halo_sphere.height = 0.48 * BALL_VIS_SCALE
	_ball_halo_mesh.mesh = halo_sphere
	var halo_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 1.0, 1.0, 0.45), 1.4)
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ball_halo_mesh.material_override = halo_mat
	_ball_marker_root.add_child(_ball_halo_mesh)

	_ground_ring_mesh = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.84
	torus.outer_radius = 0.90
	_ground_ring_mesh.mesh = torus
	_ground_ring_mesh.material_override = _make_emissive_mat(Color(1.0, 1.0, 1.0, 0.5), 1.2)
	add_child(_ground_ring_mesh)

	# 작은 공은 해 그림자가 잘 안 맺혀서 바로 아래 땅에 둥근 그림자를 둔다
	_ball_shadow = MeshInstance3D.new()
	var blob := CylinderMesh.new()
	blob.top_radius = 0.13
	blob.bottom_radius = 0.13
	blob.height = 0.005
	_ball_shadow.mesh = blob
	var shade := StandardMaterial3D.new()
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.albedo_color = Color(0.0, 0.0, 0.0, 0.45)
	_ball_shadow.material_override = shade
	_ball_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball_shadow.visible = false
	add_child(_ball_shadow)


func _build_trail_container() -> void:
	_trail_dots_root = Node3D.new()
	_trail_dots_root.name = "BallTrailDots"
	add_child(_trail_dots_root)


func _build_result_fx_ring() -> void:
	_result_fx_ring = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 1.41
	torus.outer_radius = 1.49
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
	for pos: Vector3 in runner_positions:
		var m := Node3D.new()
		m.position = pos
		m.visible = false
		add_child(m)
		_runner_markers.append(m)
		var p: FieldPlayer = FieldPlayer.create(CharacterVisualSlot.CharacterRole.BATTER, _offense_color, _offense_accent, 30 + _runner_markers.size())
		m.add_child(p)
		if p.athlete != null:
			p.position.y = -pos.y
		_base_runners.append(p)


func update_base_runners(bases: Array[bool], show_runners: bool = true) -> void:
	for i: int in range(mini(3, _runner_markers.size())):
		_runner_markers[i].visible = show_runners and (i < bases.size()) and bases[i] and not _arriving.has(i)


func _get_base_world_pos(base_idx: int) -> Vector3:
	var diag: float = GameConfig.BASE_PATH_M * 0.70710678
	match base_idx:
		5:
			return cutoff_pos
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
func _process(_delta: float) -> void:
	if _spin_axis != Vector3.ZERO and _ball_marker_root.visible:
		# 실밥 무늬는 반 바퀴마다 비슷해 보여서, 한 화면에 55도 넘게 돌면 거꾸로 돌거나 멈춘 듯 보인다
		_ball_core_mesh.rotate(_spin_axis, minf(TAU * _spin_rev * _delta, deg_to_rad(55.0)))
	if holder != "" and _ball_marker_root.visible:
		set_ball_world_position(hand_position(holder, true))
	# 글러브에 든 공은 글러브에 가려 안 보인다 (송구로 손을 떠나면 다시 보인다)
	_ball_core_mesh.visible = holder == ""
	_ball_halo_mesh.transparency = 0.0 if holder == "" else 1.0
	for info: Dictionary in _fielder_nodes.values():
		var now: Vector3 = (info["root"] as Node3D).position
		var moved: float = PitchAndBatPhysics._ground_dist(now, info["last"] as Vector3)
		info["last"] = now
		if moved < 3.0 and info["pid"] != "": # 자리로 돌려놓는 순간이동은 빼고 실제로 뛴 거리만 센다
			run_m[info["pid"]] = float(run_m.get(info["pid"], 0.0)) + moved
	if _ball_halo_mesh.visible:
		_declutter_labels()



## 이름표가 겹치면 공에서 가까운 선수의 이름만 남긴다
func _declutter_labels() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var labels: Array[Label3D] = []
	for info: Dictionary in _fielder_nodes.values():
		labels.append(info.label)
	var ball: Vector3 = _ball_marker_root.global_position
	labels.sort_custom(func(a: Label3D,b: Label3D) -> bool: return a.global_position.distance_squared_to(ball) < b.global_position.distance_squared_to(ball))
	for i in range(2,labels.size()): labels[i].hide()
	labels.resize(mini(2,labels.size()))
	for token: Node3D in _live_tokens.values():
		labels.append(token.get_meta("label"))
	labels.sort_custom(func(a: Label3D, b: Label3D) -> bool: return a.global_position.distance_squared_to(ball) < b.global_position.distance_squared_to(ball))
	var used: Array[Rect2] = []
	for lbl: Label3D in labels:
		lbl.hide()
		if cam.is_position_behind(lbl.global_position):
			continue
		var width: float = 22.0 * lbl.text.length() + 8.0
		var box := Rect2(cam.unproject_position(lbl.global_position) - Vector2(width * 0.5, 14.0 + signf(lbl.offset.y) * 8.0), Vector2(width, 28.0))
		if box.position.y < 62 or box.end.y > get_viewport().get_visible_rect().size.y-64:
			continue
		lbl.visible = not used.any(func(r: Rect2) -> bool: return r.intersects(box))
		if lbl.visible:
			used.append(box)


var _idle_runners: Array[FieldPlayer] = [] # 뛰지 않는 주자 모델. 만드는 데 오래 걸려서 돌려 쓴다


func _new_runner() -> FieldPlayer:
	var runner := FieldPlayer.create(CharacterVisualSlot.CharacterRole.BATTER, _offense_color, _offense_accent, 41)
	add_child(runner) # 트리에 들어가야 모델이 만들어진다
	remove_child(runner)
	return runner


## 다 뛴 주자: 모델은 남겨 두고 표식만 지운다
func _drop_token(token: Node3D) -> void:
	if token.is_queued_for_deletion():
		return
	var runner: FieldPlayer = token.get_child(0)
	token.remove_child(runner)
	_idle_runners.append(runner)
	token.queue_free()


func _exit_tree() -> void:
	for runner: FieldPlayer in _idle_runners:
		runner.free()
	_idle_runners.clear()


func _make_runner_token(name_text: String) -> Node3D:
	var token := Node3D.new()
	_runner_anim_root.add_child(token)
	var runner: FieldPlayer = _new_runner() if _idle_runners.is_empty() else _idle_runners.pop_back()
	token.add_child(runner)
	runner.transform = Transform3D(Basis.from_scale(Vector3.ONE * runner.size_boost), Vector3.ZERO)
	runner.cancel_act()
	runner._last = Vector3.INF
	runner.configure(runner.role, _offense_color, _offense_accent, false, 40 + _runner_anim_root.get_child_count())
	if runner.athlete != null:
		runner.position.y = -_runner_pos(0).y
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
	token.set_meta("label", label)
	return token


## 루 사이의 위치 (1.5 = 1루와 2루의 가운데)
func _runner_pos(progress: float) -> Vector3:
	var base: int = floori(progress)
	var a: Vector3 = _get_base_world_pos(base)
	var b: Vector3 = _get_base_world_pos(base + 1)
	# 루에 닿는 순간(정수 진행도)에 베이스 가장자리에 있도록 반 칸 뒤로 민다
	var back: Vector3 = (b - a).normalized() * PitchAndBatPhysics.BASE_BAG_M * 0.5
	return a.lerp(b, progress - base) - back + Vector3.UP * 0.5


func show_live_runner(start: int, progress: float, name_text: String, data: PlayerData = null) -> void:
	if not _live_tokens.has(start):
		_live_tokens[start] = _make_runner_token(name_text)
		var actor: FieldPlayer = _live_tokens[start].get_child(0)
		if data != null and actor.athlete != null:
			actor.fit_body(data)
		if start > 0:
			_runner_markers[start - 1].hide()
	_live_tokens[start].position = _runner_pos(progress)
	_live_tokens[start].visible = _ball_halo_mesh.visible # 타석 화면에서는 진짜 타자가 보인다


## 아웃된 주자는 바로 치운다
func drop_live_runner(start: int) -> void:
	if _live_tokens.has(start):
		if _live_tokens[start].get_child(0)._act == "slide":
			show_tag_contact(start)
			return
		_drop_token(_live_tokens[start])
		_live_tokens.erase(start)


## 결과가 나온 뒤에도 아직 달리고 있는 주자가 있는지
func is_running() -> bool:
	return _runner_anim_root.get_child_count() > 0


func clear_live_runners() -> void:
	for start: int in _live_tokens.keys():
		drop_live_runner(start)


## 결과가 정해진 뒤에도 주자가 자기 주력대로 끝까지 달린다.
## moves: [출발 루, 도착 루, 지금 위치(없으면 출발 루)], legs: 루별 주자가 한 루를 가는 시간(초), [0]은 타자
## 반환: 모두 도착할 때까지 걸리는 시간(초)
func animate_runners_advance(moves: Array[Array], legs: Array[float] = []) -> float:
	finish_runners()
	var longest: float = 0.0
	for mv: Array in moves:
		var end_b: int = int(mv[1])
		var progress: float = mv[2] if mv.size() > 2 else float(mv[0])
		if progress >= end_b:
			continue
		var sec: float = (end_b - progress) * _leg_sec(legs, int(mv[0]))
		longest = maxf(longest, sec)
		var token: Node3D = _make_runner_token("")
		var tw: Tween = token.create_tween()
		tw.tween_method(func(at: float) -> void: token.position = _runner_pos(minf(at, 3.999)), progress, float(end_b), sec)
		if end_b < 4:
			_arriving[end_b - 1] = token
			tw.tween_callback(func() -> void:
				if _arriving.get(end_b - 1) == token:
					_arriving.erase(end_b - 1)
					_runner_markers[end_b - 1].visible = true
			)
		tw.tween_callback(_drop_token.bind(token))
	return longest


func _leg_sec(legs: Array[float], start: int) -> float:
	return legs[start] if start < legs.size() else 4.2


## 달리던 주자를 모두 치운다 (다음 공으로 넘어갈 때)
func finish_runners() -> void:
	clear_live_runners()
	_arriving.clear()
	for c: Node in _runner_anim_root.get_children():
		_drop_token(c)


## 태그 직후 주자를 바로 지우지 않고 글러브가 닿은 장면을 잠깐 남긴다.
func show_tag_contact(start: int) -> void:
	if not _live_tokens.has(start):
		return
	var runner: Node3D = _live_tokens[start]
	_live_tokens.erase(start)
	runner.reparent(self)
	runner.create_tween().tween_callback(_drop_token.bind(runner)).set_delay(0.4)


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
		shifted = inside_fence(shifted)
		info["home"] = shifted
		root.position = shifted
		info["last"] = shifted


func setup_fielders(fielders: Array[Dictionary]) -> void:
	if fielders.size() == _fielder_nodes.size() and fielders.all(func(f: Dictionary) -> bool: return _fielder_nodes.has(f.pos)):
		for f: Dictionary in fielders: # 자리는 그대로고 선수만 바뀐다
			var info: Dictionary = _fielder_nodes[f.pos]
			var spot := inside_fence(f["world"] as Vector3)
			spot.y = 0.25
			info.home = spot
			info.base_home = spot
			info.last = spot
			info.label.text = String(f.get("label", "%s" % String(f.get("name", f.pos))))
			info.fielding = float(f.get("fielding", 60))
			info.arm = float(f.get("arm", 60))
			info.pid = String(f.get("player_id", ""))
		refresh_ranges(fielders)
		reset_fielders_to_home()
		set_tracking_visible(_ball_halo_mesh.visible)
		if _infield_in_active:
			set_infield_in(true)
		return
	var players: Dictionary = {} # 선수 모델은 만드는 데 오래 걸려서 다시 쓴다
	for key: Variant in _fielder_nodes.keys():
		var info: Dictionary = _fielder_nodes[key] as Dictionary
		players[key] = info.player
		info.root.remove_child(info.player)
		info.root.queue_free()
	_fielder_nodes.clear()

	for f: Dictionary in fielders:
		var pos_code: String = String(f["pos"])
		var world_pos := inside_fence(f["world"] as Vector3)
		var player_lbl: String = String(f.get("label", "%s" % String(f.get("name", pos_code))))

		var root: Node3D = Node3D.new()
		root.name = "Fielder_%s" % pos_code
		root.position = Vector3(world_pos.x, 0.25, world_pos.z)
		add_child(root)

		# 다이빙 캐치 범위. 안이 찬 옅은 원이라 잔디 위의 공이 비쳐 보인다.
		# 원은 야수 발밑에 붙어 함께 움직인다.
		var radius: float = PitchAndBatPhysics.field_range(f).dive
		var zone := MeshInstance3D.new()
		zone.name = "FieldRange"
		var disc := CylinderMesh.new()
		disc.top_radius = radius
		disc.bottom_radius = radius
		disc.height = 0.02
		disc.radial_segments = 48
		zone.mesh = disc
		zone.position.y = -0.2
		var fill := StandardMaterial3D.new()
		fill.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fill.albedo_color = Color(0.70, 0.95, 0.86, 0.07)
		zone.material_override = fill
		zone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		zone.visible = false
		root.add_child(zone)

		var player: FieldPlayer = players.get(pos_code)
		players.erase(pos_code)
		if player == null:
			player = FieldPlayer.create(CharacterVisualSlot.CharacterRole.CATCHER if pos_code == "C" and AthleteRig.enabled else CharacterVisualSlot.CharacterRole.PITCHER, _defense_color, _defense_accent, 10 + _fielder_nodes.size())
		player.outfield = pos_code in ["LF","CF","RF"]
		root.add_child(player)
		if player.athlete != null:
			player.position.y = -root.position.y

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
			"player": player,
			"label": lbl,
			"fielding": float(f.get("fielding", 60)),
			"arm": float(f.get("arm", 60)),
			"zone": zone,
			"pid": String(f.get("player_id", "")),
			"last": root.position,
		}
	for leftover: FieldPlayer in players.values():
		leftover.queue_free()
	set_tracking_visible(_ball_halo_mesh.visible)
	if _infield_in_active:
		set_infield_in(true)


## 지친 야수는 다이빙 범위도 줄어든다: 타구마다 원 크기를 다시 맞춘다
func refresh_ranges(fielders: Array[Dictionary]) -> void:
	for f: Dictionary in fielders:
		if _fielder_nodes.has(f.pos):
			var disc: CylinderMesh = _fielder_nodes[f.pos].zone.mesh
			var radius: float = PitchAndBatPhysics.field_range(f).dive
			if absf(disc.top_radius - radius) > 0.05: # 크기를 바꾸면 원을 다시 만든다. 눈에 띌 때만 바꾼다
				disc.top_radius = radius
				disc.bottom_radius = radius


func reset_fielders_to_home() -> void:
	if _throw_tween != null and _throw_tween.is_valid():
		_throw_tween.kill()
	for tw: Tween in _fielder_tweens:
		tw.kill()
	_fielder_tweens.clear()
	for key: Variant in _fielder_nodes.keys():
		var info: Dictionary = _fielder_nodes[key] as Dictionary
		var root: Node3D = info["root"] as Node3D
		var home: Vector3 = info["home"] as Vector3
		root.position = home
		(info["player"] as FieldPlayer).cancel_act()
	clear_trail()
	in_hand = false
	holder = ""
	_result_fx_ring.visible = false


func set_tracking_visible(is_wide_tracking: bool) -> void:
	for key: Variant in _fielder_nodes.keys():
		var info: Dictionary = _fielder_nodes[key] as Dictionary
		var root: Node3D = info["root"] as Node3D
		# 타석·투구 화면에서도 야수는 서 있다. 투수·포수는 따로 그려지므로 빼고, 이름표는 광각에서만
		root.visible = is_wide_tracking or not (String(key) in ["P", "C"])
		for child: Node in root.get_children():
			if child != info["player"]:
				(child as Node3D).visible = is_wide_tracking
		(info["zone"] as Node3D).visible = false # 공이 가까이 오면 켠다
	for i: int in _umpires.size():
		_umpires[i].visible = is_wide_tracking or i < 3 # 주심은 타석 화면을 가린다
	_ball_halo_mesh.visible = is_wide_tracking
	_ground_ring_mesh.visible = false # 공 둘레 링은 쓰지 않는다(사용자 요청)


func set_ball_world_position(pos: Vector3, record_trail: bool = false, delta: float = 0.016) -> void:
	_ball_marker_root.visible = true
	_ball_marker_root.global_position = pos
	FieldPlayer.focus = pos
	_ground_ring_mesh.global_position = Vector3(pos.x, 0.12, pos.z)
	_ball_shadow.visible = true
	_ball_shadow.global_position = Vector3(pos.x, 0.02, pos.z)
	# 수비 범위는 공 가까이 있는 야수만 보여준다
	for info: Dictionary in _fielder_nodes.values():
		var zone: MeshInstance3D = info["zone"]
		zone.visible = _ball_halo_mesh.visible and PitchAndBatPhysics._ground_dist(zone.global_position, pos) < (zone.mesh as CylinderMesh).top_radius + 6.0
	_ball_shadow.scale = Vector3.ONE * clampf(1.2 - pos.y * 0.05, 0.6, 1.2) # 높이 뜰수록 작게
	if record_trail:
		_trail_spawn_accum += delta
		if _trail_spawn_accum >= 0.035:
			_trail_spawn_accum = 0.0
			_spawn_trail_dot(pos, _mat_trail_dot)


func hide_ball() -> void:
	holder = ""
	_ball_marker_root.visible = false
	_ground_ring_mesh.visible = false
	_ball_shadow.visible = false
	for info: Dictionary in _fielder_nodes.values():
		(info["zone"] as Node3D).visible = false


func clear_trail() -> void:
	_trail_spawn_accum = 0.0
	for child: Node in _trail_dots_root.get_children():
		child.queue_free()


func _spawn_trail_dot(pos: Vector3, mat: Material) -> void:
	var dot: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.15
	sm.height = 0.30
	dot.mesh = sm
	dot.material_override = mat
	dot.position = pos
	_trail_dots_root.add_child(dot)


func cover_base(code: String, base: int, duration: float) -> void:
	run_fielder(code, _get_base_world_pos(base), duration)


## 야수를 그 자리까지 달리게 한다
func run_fielder(code: String, target: Vector3, duration: float) -> void:
	if not _fielder_nodes.has(code):
		return
	var root: Node3D = _fielder_nodes[code].root
	var tw: Tween = root.create_tween()
	target = inside_fence(target)
	tw.tween_property(root, "position", Vector3(target.x, 0.25, target.z), maxf(0.1, duration))
	_fielder_tweens.append(tw)


## 펜스까지 달려가 점프하고(wait_until까지 머문 뒤) 공을 주우러 가는 한 야수의 이동. 같은 야수에게 이동 Tween을 두 개 걸지 않는다.
func run_fielder_via(code: String, via: Vector3, via_sec: float, wait_until: float, target: Vector3, total_sec: float) -> void:
	if not _fielder_nodes.has(code):
		return
	var root: Node3D = _fielder_nodes[code].root
	var tw: Tween = root.create_tween()
	via = inside_fence(via)
	target = inside_fence(target)
	tw.tween_property(root, "position", Vector3(via.x, 0.25, via.z), maxf(0.1, via_sec))
	tw.tween_interval(maxf(0.0, wait_until - via_sec))
	tw.tween_property(root, "position", Vector3(target.x, 0.25, target.z), maxf(0.25, total_sec - maxf(wait_until, via_sec)))
	_fielder_tweens.append(tw)


func move_active_fielder(pos_code: String, target_world: Vector3, duration_sec: float) -> void:
	if not _fielder_nodes.has(pos_code):
		return
	run_fielder(pos_code, target_world, maxf(duration_sec, 0.25))


## 공을 쥔 글러브와 실제 주자의 몸통이 닿는지 확인한다.
func try_tag(code: String, start: int) -> bool:
	if not _fielder_nodes.has(code) or not _live_tokens.has(start):
		return false
	var runner: Vector3 = _live_tokens[start].global_position
	var fielder: FieldPlayer = _fielder_nodes[code].player
	if PitchAndBatPhysics._ground_dist(fielder.global_position, runner) > 4.0:
		return false
	fielder.act("tag", runner)
	var glove := fielder.hand_position(true)
	var body := Vector3(runner.x, clampf(glove.y, runner.y - 0.25, runner.y + 1.5), runner.z)
	return fielder._act_time >= 0.08 and glove.distance_to(body) <= 0.8


func throw_in_progress() -> bool:
	return _throw_tween != null and _throw_tween.is_running()


func trigger_play_fx(play_result: Dictionary) -> void:
	var code: String = String(play_result.get("result_code", ""))
	var f_pos: String = String(play_result.get("fielder_pos", ""))
	var target: Vector3 = play_result.get("fielder_target", Vector3.ZERO) as Vector3

	if play_result.has("throw_base"):
		_show_fx_ring(_get_base_world_pos(play_result.throw_base), Color.ORANGE if play_result.throw_out else Color.CYAN)
	elif code == "ERROR":
		_show_fx_ring(target, Color(1.0, 0.15, 0.20, 1.0))
	elif code == "HOME_RUN":
		_show_fx_ring(target, Color(1.0, 0.88, 0.15, 1.0))
	elif code == "GROUND_OUT":
		var sec: float = play_result.get("throw_sec", 0.9)
		_throw_tween = create_tween()
		_throw_tween.tween_callback(set.bind("holder", f_pos)) # 몸을 날려 잡았으면 일어선 뒤 던진다. 그동안 공은 글러브에
		_throw_tween.tween_interval(float(play_result.get("get_up", 0.0)))
		if play_result.get("force_second", false):
			var pivot: String = play_result.get("cover_second", "2B")
			_queue_throw(f_pos, pivot, 2, sec)
			if play_result.double_play:
				_throw_tween.tween_callback(pivot_out.emit)
				_queue_throw(pivot, play_result.get("cover_first", "1B"), 1, play_result.get("relay_sec", 0.9))
		elif f_pos == "1B":
			run_fielder(f_pos, _get_base_world_pos(1), sec) # 1루수는 공을 쥐고 직접 베이스를 밟는다
			_throw_tween.tween_method(func(_t: float) -> void: set_ball_world_position(hand_position(f_pos, true)), 0.0, 1.0, sec)
			_throw_tween.tween_callback(_show_fx_ring.bind(_get_base_world_pos(1), Color.ORANGE))
			_throw_tween.tween_callback(umpire_call.bind(1, true))
		else:
			_queue_throw(f_pos, "1B", 1, sec)
	elif not bool(play_result.get("is_out", false)):
		_show_fx_ring(target, Color(0.22, 0.96, 0.55, 1.0))
	else:
		_show_fx_ring(target, Color(0.35, 0.75, 1.0, 1.0))
	if ["LF", "CF", "RF"].has(f_pos) and code != "HOME_RUN" and not play_result.has("throw_base"):
		_throw_tween = create_tween() # 외야수가 공을 내야로 돌려보낸다
		_throw_tween.tween_interval(0.35)
		_queue_throw(f_pos, play_result.get("cover_second", "2B"), 2, 0.6 + maxf(0.4, target.distance_to(_get_base_world_pos(2)) / 30.0), false)


func hand_position(code: String, glove: bool) -> Vector3:
	return _fielder_nodes[code].player.hand_position(glove) if _fielder_nodes.has(code) else _ball_marker_root.global_position


## 공을 놓을 때까지 걸리는 시간: 외야에서 멀리 던질 때는 크게 구르고, 루에서 이어 던질 때는 짧게 돈다
## 송구에서 공을 놓기까지의 시간: 공은 투구처럼 송구 속도(어깨·수비)대로 날아가고 남는 시간이 꺼내서 던지는 동작이다.
## shortcut: 베이스 커버를 오래 기다리는 송구는 동작을 1.2초로 자르고 공이 그만큼 느리게 간다. 어색하면 기다렸다 던지게 바꾼다.
static func wind_sec(sec: float, dist: float, arm: float = 60.0, fielding: float = 60.0) -> float:
	return clampf(sec - dist / PitchAndBatPhysics.throw_speed_mps(arm, fielding), minf(0.12, sec * 0.5), 1.2)


## 손에서 떠난 공의 위치. 멀리 가는 공일수록 높이 뜬다.
static func throw_arc(from: Vector3, to: Vector3, t: float, flight: float) -> Vector3:
	return from.lerp(to, t) + Vector3.UP * sin(PI * t) * minf(1.2 * flight * flight, 4.5)


static func bounced_throw(start: Vector3, glove: Vector3, t: float, flight: float, wide: float) -> Vector3:
	var offset := (glove-start).cross(Vector3.UP).normalized()*wide
	var bounce := start.lerp(glove,0.82)+offset
	bounce.y = 0.04
	if t<0.82: return throw_arc(start,bounce,t/0.82,flight*0.62)
	var tail := (t-0.82)/0.18
	if wide!=0 and tail<0.5: return bounce.lerp(glove+offset,tail*2)
	return bounce.lerp(glove,tail)+offset*(1-tail) if wide==0 else (glove+offset).lerp(glove,(tail-0.5)*2)

## 쥐고 → 던지고 → 받는 장면을 _throw_tween 뒤에 잇는다
func _queue_throw(thrower: String, catcher: String, base: int, sec: float, is_play: bool = true) -> void:
	var to: Vector3 = _get_base_world_pos(base)
	var info: Dictionary = _fielder_nodes.get(thrower, {})
	var dist: float = PitchAndBatPhysics._ground_dist(info.root.position, to) if not info.is_empty() else 20.0
	var wind: float = wind_sec(sec, dist, info.get("arm", 60.0), info.get("fielding", 60.0))
	var from: Array[Vector3] = [Vector3.INF]
	cover_base(catcher, base, 0.4)
	_throw_tween.tween_callback(act.bind(thrower, "throw", to, wind))
	_throw_tween.tween_callback(set.bind("holder", ""))
	_throw_tween.tween_callback(set.bind("in_hand", true))
	_throw_tween.tween_method(func(_t: float) -> void: set_ball_world_position(hand_position(thrower, false)), 0.0, 1.0, wind)
	_throw_tween.tween_callback(func() -> void:
		from[0] = hand_position(thrower, false)
		if is_play: relay_started.emit(to)
		in_hand = false
		act(catcher, "receive", from[0])
	)
	var flight: float = maxf(0.2, sec - wind)
	_throw_tween.tween_method(func(t: float) -> void: set_ball_world_position(throw_arc(from[0], hand_position(catcher, true), t, flight)), 0.0, 1.0, flight)
	_throw_tween.tween_callback(set.bind("holder", catcher))
	_throw_tween.tween_callback(set.bind("in_hand", true))
	if is_play:
		_throw_tween.tween_callback(_show_fx_ring.bind(to, Color.ORANGE))
		_throw_tween.tween_callback(umpire_call.bind(base, true))


## 판정이 다 끝난 뒤(delay초 뒤) 미뤄 둔 결과 원을 띄운다
func release_ring(delay: float) -> void:
	defer_rings = false
	if _pending_ring.is_empty():
		return
	var ring: Array = _pending_ring
	_pending_ring = []
	create_tween().tween_callback(_show_fx_ring.bind(ring[0], ring[1])).set_delay(maxf(delay, 0.01))


## 도루는 포수가, 견제는 투수가 송구한다. 포구 자체는 아웃이 아니다.
func start_base_throw(cover: String, base: int, sec: float, pickoff: bool) -> void:
	_throw_tween = create_tween()
	_throw_tween.set_meta("relay", true)
	var flight := minf(sec, 1.5)
	_throw_tween.tween_interval(sec - flight)
	_queue_throw("P" if pickoff else "C", cover, base, flight, false)


## 야수는 담장을 뚫지 못한다: 담장 앞면에서 몸 두께만큼 앞(펜스 점프 자리)에 멈춘다
static func inside_fence(p: Vector3) -> Vector3:
	if absf(PitchAndBatPhysics._fence_gap(p) + PitchAndBatPhysics.WALL_FOOT_M) <= 0.1: # 펜스 점프 자리는 그대로 둔다
		return p
	return StadiumVisualSlot.playable(p)


## 타구가 땅에 닿은 자국: 흙먼지처럼 툭 퍼졌다가 2초쯤 남고 사라진다
func mark_bounce(world_pos: Vector3) -> void:
	var mark := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.45
	disc.bottom_radius = 0.45
	disc.height = 0.02
	mark.mesh = disc
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.95, 0.75, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mark.material_override = mat
	add_child(mark)
	mark.global_position = Vector3(world_pos.x, 0.06, world_pos.z)
	mark.scale = Vector3(0.3, 1.0, 0.3)
	var tw := mark.create_tween()
	tw.tween_property(mark, "scale", Vector3(1.6, 1.0, 1.6), 0.2).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.6)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.5)
	tw.tween_callback(mark.queue_free)


func _show_fx_ring(world_pos: Vector3, col: Color) -> void:
	if defer_rings:
		_pending_ring = [world_pos, col]
		return
	_result_fx_ring.visible = true
	_result_fx_ring.position = Vector3(world_pos.x, 0.35, world_pos.z)
	_result_fx_ring.scale = Vector3(0.4, 1.0, 0.4)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.darkened(0.12), 1.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA # 처음엔 불투명, 사라질 때만 옅어진다
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_result_fx_ring.material_override = mat
	if _ring_tween != null and _ring_tween.is_valid():
		_ring_tween.kill()
	# 툭 커졌다가 살짝 줄고, 잠깐 머문 뒤 퍼지며 옅어져 사라진다
	_ring_tween = create_tween()
	_ring_tween.tween_property(_result_fx_ring, "scale", Vector3(3.4, 1.0, 3.4), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_ring_tween.tween_property(_result_fx_ring, "scale", Vector3(2.8, 1.0, 2.8), 0.16).set_ease(Tween.EASE_IN_OUT)
	_ring_tween.tween_interval(0.7)
	_ring_tween.tween_property(_result_fx_ring, "scale", Vector3(3.6, 1.0, 3.6), 0.4).set_ease(Tween.EASE_OUT)
	_ring_tween.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.4)
	_ring_tween.tween_callback(_result_fx_ring.hide)
