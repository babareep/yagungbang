class_name TrainingController
extends Node3D
## 기술 훈련·배팅 케이지·헬스장에서는 능력치를 키우고, 자유 불펜은 기록 없이 반복한다.
## 헬스장 말고는 경기 화면(Match3DController)을 그대로 열고, 공마다 오는 practice_pitch로 점수만 매긴다.
## 투수는 "구종" 장소에서 동료에게 구종을 배운다(규칙은 PitchLessons).
## 매 동작의 정확도를 CareerManager.train_rep에 넘겨 고른 능력치만 올린다.

enum Phase { IDLE, SHOW_RESULT }

const CAREER_SCENE: String = "res://scenes/ui/career_dashboard_scene.tscn"
const RESULT_HOLD_SEC: float = 0.6
const CAGE_GROWTH := 1.75
const TECH_GROWTH := 1.50
const MISSION_REPS: int = 5

var place: String = "" # FIELD / GYM / PITCH(구종 배우기) / FREE(자유 불펜)
var stat_key: String = ""
var stat_label: String = ""
var phase: Phase = Phase.IDLE

var _mgr: CareerManager = null
var _player: PlayerData = null
var _opponent: PlayerData = null # 배팅 케이지에서 공을 던져주는 투수
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _pitch_info: Dictionary = {}
var _elapsed: float = 0.0
var _timer: float = 0.0
var _release_acc: float = 0.85
var _lesson_cat: PitchTypeData.PitchCategory = PitchTypeData.PitchCategory.FOUR_SEAM
var _mentor: PlayerData = null
var _lesson_throws: int = 0
var _lesson_hits: int = 0
var _lesson_quality: float = 0.0 # 이번 미션에서 던진 공들의 점수 합
const DRILLS: Array[String] = ["미트 맞히기", "코너 공략", "구속 맞히기", "구종과 코스", "강타자 코너 공략"]
const DRILL_GROWTH: Array[float] = [0.8, 1.0, 1.1, 1.15, 1.3] # 어려운 불펜 훈련일수록 같은 점수에 더 오른다
const DRILL_STARS: Array[String] = ["★", "★★", "★★", "★★★", "★★★"]
const BAT_DRILLS: Array[String] = ["배팅볼", "강속구 공략", "변화구 공략"] # 타자의 오늘의 훈련
const BAT_DRILL_GROWTH: Array[float] = [1.0, 1.1, 1.1]
var _drill: int = 0
var _daily: Dictionary = {} # 진행 중인 오늘의 훈련 카드 (아니면 비어 있다)
var _bundle: int = 1 # 한 번이 평소 훈련 몇 번어치인지
var _push: int = 0 # 연속 성공 도전 중이면 몇 번째 도전인지 (1~3)
var _won: int = 0 # 성공한 도전 횟수
var _missed: bool = false # 도전에 실패했다
var _stake: bool = false # 아직 받지 않은 미션 보너스가 있다
var _daily_btn: Button = null
var _popup_layer: CanvasLayer = null
var _drill_menu: bool = false
var _attempts: int = 0
var _successes: int = 0
var _goal_speed: int = 0
var _goal_pitch: PitchTypeData
var _selected: PitchTypeData
var _mission: Label
var _status_card := PanelContainer.new()
var _energy_bar := ProgressBar.new()
var _energy_text := Label.new()
var _rival: PlayerData
var _mentor_list_open: bool = false
var _tired_popup: CanvasLayer = null

var _world: Node3D
var _bullpen: Match3DController
var _gym: Node3D = null
var _barbell: Node3D = null
var _lift: float = 0.0 # 0 = 바닥, 1 = 머리 위
var _treadmill: Node3D = null # 주루 훈련: 바벨 대신 러닝머신
var _belt: MeshInstance3D = null
var _stride: float = 0.0
var _gym_slot: CharacterVisualSlot = null
var _camera_rig: MatchCameraRig = null

var _root: Control = null
var _page: VBoxContainer = null
var _picker_row: BoxContainer = null
var _requested_columns: int = 1
var _title_lbl: Label = null
var _xp_anim: Tween
var _direct_total := 0.0
var _auto_total := 0.0
var _streak := 0
var _bonus_gain := 0.0
var _peak := 0
var _start_value := 0
var _xp_bar: ProgressBar = null
var _xp_lbl: Label = null
var _bonus_lbl: Label = null
var _energy_lbl: Label = null
var _select_bg: TextureRect = null
var _cards: GridContainer = null
var _card_scroll: ScrollContainer = null
var _train_ui: Control = null
var _zone: StrikeZoneWidget = null # 훈련 중인 경기 화면의 존
var _gauge: PitchReleaseGauge = null
var _action_btn: Button = null
var _result_lbl: Label = null
var _candidates: Array[PlayerData] = []
var _index := 0
var _preview := preload("res://scripts/ui/player_carousel.gd").new()
var _name_label: Label
var _details: Label
var _choose: Button


var _coach_cell := -1

func _ready() -> void:
	_rng.randomize()
	_mgr = GameSession.ensure_career_manager()
	_player = _mgr.state.player
	if _player == null:
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(CAREER_SCENE)
		return
	_opponent = PlayerData.create_sample_pitcher("배팅볼 투수")
	_opponent.velocity = 60
	_opponent.movement = 55
	_build_ui()
	show_places()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")
	if GameSession.has_meta("coach_cell"):
		_coach_cell = int(GameSession.get_meta("coach_cell"))
		GameSession.remove_meta("coach_cell")
		place = "FIELD"
		start_training("control" if _player.is_pitcher() else "contact", "제구" if _player.is_pitcher() else "컨택")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if not kev.pressed or kev.echo:
			return
		if kev.keycode == KEY_ESCAPE:
			_on_back()
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_SPACE or kev.keycode == KEY_ENTER:
			if _train_ui != null and _train_ui.visible and _action_btn != null and _action_btn.visible and not _action_btn.disabled:
				_on_action_down()
				get_viewport().set_input_as_handled()


# =====================================================================
# 화면 구성
# =====================================================================

func _build_world() -> void:
	_world = Node3D.new()
	add_child(_world)
	Match3DController.build_environment(_world)
	_camera_rig = MatchCameraRig.new()
	_world.add_child(_camera_rig)
	var team: TeamData = _mgr.state.league.get_team(_player.team_id)
	_build_gym(team.primary_color if team != null else Color(0.16, 0.34, 0.66), team.secondary_color if team != null else Color.WHITE)


func _add_character(char_role: CharacterVisualSlot.CharacterRole, p: PlayerData, main_col: Color, sub_col: Color) -> CharacterVisualSlot:
	var slot: CharacterVisualSlot = Match3DController.CHARACTER_SLOT_SCENE.instantiate() as CharacterVisualSlot
	slot.gym_kit = true
	_world.add_child(slot)
	var is_left: bool = (p.bats if char_role == CharacterVisualSlot.CharacterRole.BATTER else p.throws) == PlayerData.Handedness.LEFT
	slot.configure(char_role, main_col, sub_col, is_left, p.jersey_number(), p.pitching_form, p.batting_form)
	if char_role != CharacterVisualSlot.CharacterRole.CATCHER:
		slot.fit_body(p)
	return slot


func _build_gym(main_col: Color, sub_col: Color) -> void:
	_gym = Node3D.new()
	_world.add_child(_gym)
	_add_gym_box(Vector3(14.0, 0.1, 10.0), Vector3(0.0, -0.05, 0.0), Color(0.16, 0.18, 0.22))
	_add_gym_box(Vector3(14.0, 6.0, 0.1), Vector3(0.0, 3.0, -3.0), Color(0.24, 0.30, 0.40))
	_add_gym_box(Vector3(14.0, 0.25, 0.12), Vector3(0.0, 2.4, -2.95), main_col)
	_add_gym_box(Vector3(3.2, 0.06, 2.2), Vector3(0.0, 0.03, 0.0), main_col.darkened(0.35))
	for side: float in [-1.0, 1.0]:
		for shelf_y: float in [0.4, 0.9]:
			_add_gym_box(Vector3(2.0, 0.12, 0.5), Vector3(side * 3.6, shelf_y, -2.4), Color(0.10, 0.11, 0.14))
		for i: int in range(4):
			_add_gym_box(Vector3(0.22, 0.24, 0.3), Vector3(side * 3.6 - 0.75 + i * 0.5, 1.08, -2.4), Color(0.75, 0.78, 0.84))

	_gym_slot = _add_character(CharacterVisualSlot.CharacterRole.BATTER, _player, main_col, sub_col)
	if _gym_slot.athlete == null:
		_gym_slot.scale = Vector3.ONE
	else:
		_gym_slot.position.y = 0.06
	_gym_slot.reparent(_gym)
	_gym_slot.set_process(false) # 대기 동작이 바벨 드는 자세를 덮어쓰지 않도록 끈다
	_gym_slot._reset_all_bones()
	if _gym_slot._bat_pivot != null:
		_gym_slot._bat_pivot.visible = false

	_barbell = Node3D.new()
	_gym.add_child(_barbell)
	var metal: StandardMaterial3D = _make_mat(Color(0.82, 0.84, 0.88))
	var plate: StandardMaterial3D = _make_mat(Color(0.80, 0.18, 0.18))
	_add_bar(0.025, 2.4, 0.0, metal)
	for side2: float in [-1.0, 1.0]:
		_add_bar(0.36, 0.12, side2 * 0.98, plate)
		_add_bar(0.26, 0.10, side2 * 1.10, metal)
	_set_lift(0.0)

	# 러닝머신: 옆에서 보이게 X 방향으로 놓고 앞쪽(+X)에 계기판
	_treadmill = Node3D.new()
	_gym.add_child(_treadmill)
	for part: Array in [[Vector3(2.3, 0.16, 0.9), Vector3(0.0, 0.08, 0.0), Color(0.12, 0.13, 0.16)],
			[Vector3(0.08, 1.15, 0.08), Vector3(1.05, 0.70, 0.40), Color(0.55, 0.58, 0.64)],
			[Vector3(0.08, 1.15, 0.08), Vector3(1.05, 0.70, -0.40), Color(0.55, 0.58, 0.64)],
			[Vector3(0.30, 0.22, 0.90), Vector3(1.10, 1.30, 0.0), main_col]]:
		var box := MeshInstance3D.new()
		box.mesh = BoxMesh.new()
		(box.mesh as BoxMesh).size = part[0]
		box.material_override = _make_mat(part[2])
		box.position = part[1]
		_treadmill.add_child(box)
	_belt = MeshInstance3D.new()
	_belt.mesh = BoxMesh.new()
	(_belt.mesh as BoxMesh).size = Vector3(2.0, 0.02, 0.62)
	_belt.material_override = _make_mat(Color(0.05, 0.05, 0.06))
	_belt.position.y = 0.17
	_treadmill.add_child(_belt)
	_treadmill.visible = false


## 러닝머신 위에서 달리기. pace 0~1 (게이지를 누를수록 빨라진다)
func _set_run(pace: float, delta: float) -> void:
	_gym_slot.rotation.y = PI * 0.5
	_gym_slot.position.y = 0.18 + (0.06 if _gym_slot.athlete != null else 0.0)
	var a: float = lerpf(0.35, 1.0, pace)
	_stride += delta * lerpf(6.0, 12.0, pace)
	if _gym_slot.athlete == null:
		return
	_gym_slot.athlete.bar = Vector3.INF
	_gym_slot.athlete.stride_angle = _stride
	_gym_slot.athlete.stride_intensity = a
	var s: float = sin(_stride)
	var swing: float = 10.0 + 43.0 * a
	_gym_slot._apply_pose(CharacterVisualSlot._make_pose(0.0, Vector3(0.0, s*s * 0.06 * a, 0.0), Vector3(6.0 + 16.0 * a, s * 12.0 * a, 0.0), Vector2.ZERO,
		Vector3(-swing * s, 0.0, 3.0), Vector3(swing * s, 0.0, -3.0),
		Vector3(0.15, 0.02 + 0.12 * maxf(-s, 0.0) * a, 0.06 - 0.24 * s * a), Vector3(-0.15, 0.02 + 0.12 * maxf(s, 0.0) * a, 0.06 + 0.24 * s * a)))


func _side_step(delta: float) -> void:
	_stride += delta * (2.0 + _lift * 3.0)
	var wave := sin(_stride)
	var push := cos(_stride)
	_gym_slot.position.x = 0.58 * wave
	if _gym_slot.athlete != null:
		_gym_slot.athlete.bar = Vector3.INF
	var step := sin(2.0*_stride)
	_gym_slot._apply_pose(CharacterVisualSlot._make_pose(0.0,Vector3(0,-0.13+0.04*push*push,0),
		Vector3(21,0,-5*push),Vector2.ZERO,Vector3(-38,0,24),Vector3(-38,0,-24),
		Vector3(0.28+step*0.09,maxf(0,step)*0.09,0.09),Vector3(-0.28+step*0.09,maxf(0,-step)*0.09,0.09)))


func _make_mat(col: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	return m


func _add_gym_box(box_size: Vector3, pos: Vector3, col: Color) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = box_size
	mi.mesh = mesh
	mi.material_override = _make_mat(col)
	mi.position = pos
	_gym.add_child(mi)


func _add_bar(radius: float, length: float, x: float, mat: Material) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mi.mesh = mesh
	mi.material_override = mat
	mi.rotation_degrees.z = 90.0
	mi.position.x = x
	_barbell.add_child(mi)


## 바벨과 팔을 0(바닥) ~ 1(머리 위) 높이로 맞춘다.
func _set_lift(t: float) -> void:
	_barbell.position = Vector3(0.0, lerpf(0.42, 2.0, t), lerpf(0.50, 0.12, t))
	if _gym_slot.athlete != null:
		var pose := _gym_slot._standing_pose()
		var drive := smoothstep(0.0,0.64,t)
		pose.torso = Vector3(39.0 * (1.0 - drive),0,0)
		pose.shift = Vector3.DOWN * (0.39 * (1.0 - drive))
		pose.leg_l = Vector3(0,0,18)
		pose.leg_r = Vector3(0,0,-18)
		pose.yaw = 0.0
		pose.look = Vector2.ZERO
		_barbell.position.y = lerpf(0.42, 0.06 + 2.0 * _gym_slot.scale.y, t)
		_barbell.position.z *= _gym_slot.scale.y
		_gym_slot.athlete.bar = _gym_slot.to_local(_barbell.global_position)
		_gym_slot._apply_pose(pose)
		return
	var arm_up: float = lerpf(-40.0, 62.0, t)
	_gym_slot._set_bone_euler_deg("torso", Vector3(lerpf(28.0, 0.0, t), 0.0, 0.0))
	_gym_slot._set_bone_euler_deg("arm-left", Vector3(0.0, 0.0, arm_up))
	_gym_slot._set_bone_euler_deg("arm-right", Vector3(0.0, 0.0, -arm_up))


func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameConfig.apply_korean_theme(_root)
	layer.add_child(_root)
	_select_bg = UiThemeHelper.make_gradient_background()
	_root.add_child(_select_bg)

	_train_ui = Control.new()
	_train_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_train_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_page = VBoxContainer.new()
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_theme_constant_override("separation", 24)
	_root.add_child(_train_ui) # 화면 전체를 누르는 스윙이 "뒤로" 버튼을 가리지 않도록 아래에 깐다
	_root.add_child(_page)
	MobileSafeAreaHelper.apply_safe_margins(_page, 24.0, 24.0, 18.0, 24.0)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 20)
	bar.draw.connect(func() -> void:
		bar.draw_rect(Rect2(Vector2(-8,-4),bar.size+Vector2(16,8)),Color("112d53da")))
	_page.add_child(bar)
	var back: Button = UiThemeHelper.make_big_button("뒤로", Color(0.22, 0.28, 0.38, 0.96), Vector2(120.0, 72.0), 24)
	back.pressed.connect(_on_back)
	bar.add_child(back)
	_title_lbl = _make_label(30)
	_title_lbl.add_theme_font_override("font", GameConfig.display_font)
	bar.add_child(_title_lbl)
	var spacer := Control.new() # 성장 막대는 아래 줄로 내려 글자가 길어도 좁아지지 않게 한다
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.custom_minimum_size = Vector2(0.0, 40.0)
	_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_xp_bar.add_theme_stylebox_override("background", _bar_box(Color(0.04, 0.07, 0.12, 0.85)))
	_xp_bar.add_theme_stylebox_override("fill", _bar_box(UiThemeHelper.COL_GOLD))
	_xp_lbl = _make_label(22, Color.WHITE)
	_xp_lbl.add_theme_constant_override("outline_size", 8)
	_xp_lbl.add_theme_color_override("font_outline_color", Color("07182e"))
	_xp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_xp_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_xp_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_xp_bar.add_child(_xp_lbl)
	_bonus_lbl = _make_label(22, UiThemeHelper.COL_GOLD)
	bar.add_child(_bonus_lbl)
	_energy_lbl = _make_label(26, UiThemeHelper.COL_EMERALD)
	bar.add_child(_energy_lbl)
	_page.add_child(_xp_bar)

	_daily_btn = UiThemeHelper.make_big_button("", UiThemeHelper.COBALT, Vector2(0.0, 104.0), 34)
	_daily_btn.pressed.connect(show_daily)
	_page.add_child(_daily_btn)

	_card_scroll = ScrollContainer.new()
	_card_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.add_child(_card_scroll)
	_cards = GridContainer.new()
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("h_separation", 20)
	_cards.add_theme_constant_override("v_separation", 20)
	_card_scroll.add_child(_cards)
	# 3D 미리보기는 선택 화면을 닫아도 재사용한다.
	_preview.hide()
	_root.add_child(_preview)
	_preview.stepped.connect(_browse_player)

	_train_ui.add_child(_status_card)
	UiThemeHelper.montage(_status_card,3,0.12,6)
	_status_card.position = Vector2(28, 174)
	_status_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color("091629ec")))
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_card.add_child(stack)
	_energy_text.add_theme_font_size_override("font_size", 25)
	stack.add_child(_energy_text)
	_energy_bar.custom_minimum_size = Vector2(270, 16)
	_energy_bar.show_percentage = false
	_energy_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_energy_bar.add_theme_stylebox_override("background", _bar_box(Color("35425a")))
	stack.add_child(_energy_bar)
	_mission = _make_label(22, Color.WHITE)
	stack.add_child(_mission)

	_gauge = PitchReleaseGauge.new()
	_gauge.set_anchors_preset(Control.PRESET_CENTER)
	_train_ui.add_child(_gauge)
	_gauge.release_completed.connect(_on_gauge_released)

	_result_lbl = _make_label(30, UiThemeHelper.COL_GOLD)
	_result_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(_result_lbl)

	_action_btn = UiThemeHelper.make_big_button("", Color("116a73"), Vector2(180.0, 180.0), 32)
	UiIcons.style(_action_btn, 60)
	for st: String in ["normal", "hover", "pressed"]:
		(_action_btn.get_theme_stylebox(st) as StyleBoxFlat).set_corner_radius_all(90)
	_action_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_action_btn.offset_left = -228.0
	_action_btn.offset_right = -48.0
	_action_btn.offset_top = -224.0
	_action_btn.offset_bottom = -44.0
	_action_btn.button_down.connect(_on_action_down)
	_train_ui.add_child(_action_btn)


func _make_label(font_size: int, col: Color = UiThemeHelper.COL_TEXT_MAIN) -> Label:
	var l: Label = Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	return l


func _bar_box(col: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(11)
	return sb


func _add_card(text: String, col: Color, on_press: Callable) -> void:
	var b: Button = UiThemeHelper.make_card_button(text, col, Vector2(160.0, 170.0))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.mouse_filter = Control.MOUSE_FILTER_PASS # 카드 위에서도 손가락으로 목록을 밀 수 있게
	if place == "" and stat_key == "":
		b.custom_minimum_size.y = 128.0 # 위에 오늘의 훈련이 있어 낮게 잡는다
		UiThemeHelper.ticket(b,_cards.get_child_count())
		UiIcons.style(b,52)
	b.pressed.connect(on_press)
	_cards.add_child(b)


# =====================================================================
# 장소 → 능력치 → 훈련 흐름
# =====================================================================

func show_places() -> void:
	_task = ""
	place = ""
	stat_key = ""
	_clear_cards(2)
	_add_card("기술 훈련" if _player.is_pitcher() else "배팅 케이지", Color(0.14, 0.44, 0.74, 0.96), show_stats.bind("FIELD"))
	_add_card("실전 챌린지", Color("125e72"), _challenge_menu)
	_add_card("헬스장", Color(0.74, 0.38, 0.14, 0.96), show_stats.bind("GYM"))
	if _player.is_pitcher():
		_add_card("개인 구종 연구", Color("453776"), _research_menu)
		_add_card("구종 배우기", Color(0.46, 0.28, 0.66, 0.96), show_pitches)
		_add_card("자유 불펜", Color("116a73"), _show_teammates)
	else:
		_add_card("자유 타격", Color("116a73"), _lab_menu)
	var ready := DailyTraining.bundle(_mgr) > 0
	var finished := DailyTraining.done(_mgr)
	_daily_btn.text = "오늘의 훈련  ·  완료" if finished else ("오늘의 훈련  ·  5번으로 끝내기" if ready else "오늘의 훈련  ·  기력 15부터")
	_daily_btn.disabled = finished or not ready
	_daily_btn.show()
	_refresh_status()
	var days := _mgr.days_to_start() if _player.is_pitcher() else -1
	if days in [0,1,2]:
		_bonus_lbl.text = ("오늘 선발" if days == 0 else "등판 %d일 전" % days)+"  ·  "+("휴식 추천" if _mgr.state.stamina_energy-3 < (55 if days==2 else 70) else "가벼운 기술 훈련 추천")


## 오늘의 훈련 카드 3장
func show_daily() -> void:
	place = "DAILY"
	stat_key = ""
	var menu := DailyTraining.menu(_mgr)
	_clear_cards(menu.size())
	var reps := DailyTraining.bundle(_mgr) * DailyTraining.REPS
	var doubled := mini(_mgr.state.training_points, reps) # 성장 2배는 남은 횟수만큼만
	for card: Dictionary in menu:
		var growth := 1.0
		var drill_name := "헬스장"
		if card.place == "FIELD":
			growth = TECH_GROWTH * DRILL_GROWTH[card.drill] if _player.is_pitcher() else CAGE_GROWTH * BAT_DRILL_GROWTH[card.drill]
			drill_name = DRILLS[card.drill] if _player.is_pitcher() else BAT_DRILLS[card.drill]
		_add_card("%s   %d\n%s\n5번  약 +%.0f XP" % [card.label, int(_player.get(card.stat)), drill_name, _mgr.preview_training(card.stat, growth) * (reps + doubled) / (2.0 if doubled > 0 else 1.0)], UiThemeHelper.COBALT if card.place == "FIELD" else UiThemeHelper.B_CARD, _start_daily.bind(card))
		(_cards.get_child(-1) as Button).add_theme_font_size_override("font_size", 27)
	_refresh_status()
	_title_lbl.text = "오늘의 훈련  ·  하나만 고르기"
	_bonus_lbl.text = "기력 -%d" % DailyTraining.energy_cost(_mgr)


func _start_daily(card: Dictionary) -> void:
	_bundle = DailyTraining.bundle(_mgr)
	if _bundle == 0 or DailyTraining.done(_mgr):
		show_places()
		return
	_daily = card
	place = card.place
	_drill = card.drill
	_push = 0
	_won = 0
	_missed = false
	_stake = false
	start_training(card.stat, card.label)


## 걸어 둔 미션 보너스를 받는다. 도중에 나가도 놓치지 않는다
func _take_stake() -> void:
	if not _stake:
		return
	_stake = false
	var share: float = _push_keep() if _missed else DailyTraining.PUSH_BONUS[_won]
	for _i: int in range(_bundle):
		_bonus_gain += float(_mgr.training_mission_bonus(stat_key, _successes, _rep_growth() * share).gain)


func _push_keep() -> float:
	return SupportTeam.PUSH_KEEP[SupportTeam.grade(_mgr.state, "coach")]


## 오늘의 훈련을 끝내고 훈련 첫 화면으로
func _leave_daily() -> void:
	_take_stake()
	_daily = {}
	_bundle = 1
	_push = 0
	_drill = 0
	if _bullpen != null:
		_close_bullpen()
	show_places()


## 5번을 마쳤거나 도전에 성공했을 때: 받고 끝낼지, 보너스를 걸고 더 갈지
func _daily_next() -> void:
	if _bullpen != null:
		_bullpen.process_mode = Node.PROCESS_MODE_DISABLED # 고르는 동안 다음 공이 오지 않게
	if not _stake or _missed or _won == DailyTraining.PUSH_GOAL.size():
		_take_stake()
		var lines := "%s  %d → %d\n성장 +%.1f" % [stat_label, _start_value, int(_player.get(stat_key)), _direct_total + _bonus_gain]
		if _bonus_gain > 0.0:
			lines += "   보너스 +%.1f 포함" % _bonus_gain
		_popup_layer = _show_popup("아깝다!  보너스 %d%%만" % roundi(_push_keep() * 100.0) if _missed else ("3연속 성공!" if _won == 3 else "오늘의 훈련 완료"), lines, [["확인", _close_daily_popup.bind(true)]])
		return
	_popup_layer = _show_popup("%d/5 성공" % _successes if _won == 0 else "%d연속 성공!" % _won,
		"지금 받으면 보너스 ×%.1f\n%d점을 넘기면 ×%.1f  ·  못 넘기면 ×%.1f" % [DailyTraining.PUSH_BONUS[_won], DailyTraining.PUSH_GOAL[_won], DailyTraining.PUSH_BONUS[_won + 1], _push_keep()],
		[["받고 끝내기", _stop_push], ["한 번 더", _close_daily_popup.bind(false)]])


func _stop_push() -> void:
	_popup_layer.queue_free()
	_popup_layer = null
	_take_stake()
	_push = 0
	_daily_next()


func _close_daily_popup(finish: bool) -> void:
	_popup_layer.queue_free()
	_popup_layer = null
	phase = Phase.IDLE
	if finish:
		_leave_daily()
		return
	_push = _won + 1
	_result_lbl.text = ""
	if _bullpen != null:
		_bullpen.process_mode = Node.PROCESS_MODE_INHERIT
		if _player.is_pitcher():
			_pick_target()
	_refresh_status()
	_update_mission()


## 도전하는 한 번. 기력도 성장도 없고 걸어 둔 보너스만 오간다
func _finish_push(quality: float) -> void:
	var points := roundi(quality * 100.0)
	var passed := points >= DailyTraining.PUSH_GOAL[_push - 1]
	_timer = RESULT_HOLD_SEC * 2.0
	if passed:
		_won += 1
	else:
		_missed = true
	_show_result("%d점  %s" % [points, "성공!" if passed else "아쉬움"], UiThemeHelper.COL_GOLD if passed else UiThemeHelper.COL_TEXT_MUTED)
	UiThemeHelper.reveal(_result_lbl)


func _push_hint() -> String:
	return "보너스 도전  %d / 3\n%d점을 넘기면 ×%.1f" % [_push, DailyTraining.PUSH_GOAL[_push - 1], DailyTraining.PUSH_BONUS[_push]]


## 지금 훈련의 성장 배율
func _rep_growth() -> float:
	if place != "FIELD":
		return 1.0
	return DRILL_GROWTH[_drill] * TECH_GROWTH if _player.is_pitcher() else CAGE_GROWTH * BAT_DRILL_GROWTH[_drill]


## 배팅 케이지 투수. 오늘의 훈련에서는 강속구나 변화구만 던지기도 한다
func _cage_pitcher() -> PlayerData:
	if _daily.is_empty() or _drill == 0:
		return _opponent
	var arm: PlayerData = _opponent.duplicate(true)
	arm.velocity = 88 if _drill == 1 else 60
	arm.pitch_repertoire.clear()
	for cat: PitchTypeData.PitchCategory in ([PitchTypeData.PitchCategory.FOUR_SEAM] if _drill == 1 else [PitchTypeData.PitchCategory.SLIDER, PitchTypeData.PitchCategory.CURVEBALL, PitchTypeData.PitchCategory.CHANGEUP]):
		arm.pitch_repertoire.append(PitchTypeData.create_preset(cat))
	return arm


func _show_teammates() -> void:
	place = "FREE"
	stat_key = ""
	_candidates = _mgr.state.league.get_team_players(_player.team_id).filter(
		func(p: PlayerData) -> bool: return not p.is_pitcher())
	_candidates.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.overall() > b.overall())
	_show_player_picker(_rival)


func _show_player_picker(previous: PlayerData) -> void:
	_clear_cards(1)
	_refresh_status()
	if _candidates.is_empty():
		_add_card("선택할 동료가 없어요", Color("27374d"), _on_back)
		return
	_index = maxi(0, _candidates.find(previous))
	_picker_row = BoxContainer.new()
	_picker_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picker_row.add_theme_constant_override("separation", 20)
	_cards.add_child(_picker_row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 22)
	_preview.reparent(_picker_row, false)
	_preview.show()
	_picker_row.add_child(info)
	_name_label = _make_label(40, UiThemeHelper.COL_GOLD)
	_name_label.add_theme_font_override("font", GameConfig.display_font)
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(_name_label)
	_details = _make_label(26)
	_details.add_theme_constant_override("line_spacing", 12)
	info.add_child(_details)
	_choose = UiThemeHelper.make_big_button("", Color("116a73"), Vector2(300, 100), 29)
	_choose.pressed.connect(_choose_player)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	info.add_child(actions)
	_choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(_choose)
	if place == "PITCH" and PitchLessons.is_learning(_mgr.state, _lesson_cat):
		var pause := UiThemeHelper.make_big_button("학습 중단", Color("894337"), Vector2(168, 100), 26)
		pause.pressed.connect(_pause_lesson)
		actions.add_child(pause)
	_browse_player(0)


func _pause_lesson() -> void:
	PitchLessons.pause_lesson(_mgr.state, _lesson_cat)
	GameSession.autosave_career()
	show_pitches()


func _browse_player(step: int) -> void:
	_index = posmod(_index + step, _candidates.size())
	var p := _candidates[_index]
	_preview.display(_candidates, _index, _mgr.state.league.get_team(p.team_id), step)
	_name_label.text = "#%d  %s    %d / %d" % [p.jersey_number(), p.display_name, _index + 1, _candidates.size()]
	var hands := {PlayerData.Handedness.LEFT: "좌", PlayerData.Handedness.RIGHT: "우", PlayerData.Handedness.SWITCH: "양"}
	_details.text = "%s   ·   %s투%s타\n%d세    %dcm    %dkg\n\n" % [
		p.role_label(), hands[p.throws], hands[p.bats], p.age, p.height_cm, p.weight_kg]
	if place == "PITCHERS":
		var names := PackedStringArray()
		for pt in p.pitch_repertoire: names.append(pt.display_name)
		_details.text += "최고 %.0f km/h   ·   제구 %d   ·   변화 %d\n%s" % [p.get_max_velocity_kmh(),p.control,p.movement," / ".join(names)]
		_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiIcons.set_text(_choose,"이 투수 상대하기")
	elif place == "FREE":
		_details.text += "컨택 %d     파워 %d\n선구 %d     주루 %d" % [p.contact, p.power, p.eye, p.speed]
		UiIcons.set_text(_choose, "이 타자 상대하기", "contact")
	else:
		var grade := PitchLessons.find_pitch(p, _lesson_cat).grade
		var wait := PitchLessons.days_until_free(_mgr.state, p)
		_details.text += "%s   %s %d    ·    내 가치 %d\n구속 %d     제구 %d     변화 %d" % [
			PitchTypeData.name_of(_lesson_cat), PitchLessons.grade_letter(grade), grade,
			PitchLessons.own_grade(_mgr.state, _lesson_cat), p.velocity, p.control, p.movement]
		_choose.disabled = wait > 0
		UiIcons.set_text(_choose, "이 선수에게 배우기" if wait == 0 else "%d일 뒤 가능" % wait, "movement")


func _choose_player() -> void:
	if place == "PITCHERS":
		_launch_lab(_candidates[_index])
	elif _task == "duel":
		_rival = _candidates[_index]
		place = "TASK"
		start_training("stuff", "구위")
	elif place == "FREE":
		_start_bullpen(_candidates[_index])
	else:
		start_lesson(_candidates[_index])


func _start_bullpen(hitter: PlayerData) -> void:
	_rival = hitter
	_open_match(_player, hitter)


## 경기 화면을 그대로 연다. 내가 타자면 타석에, 투수면 마운드에 선다.
var _practice_report: AcceptDialog

func _open_match(pitcher: PlayerData, batter: PlayerData, take: bool = false) -> void:
	if is_instance_valid(_practice_report):
		_practice_report.hide()
		_practice_report.queue_free()
	_clear_cards()
	_root.hide()
	if _world != null:
		remove_child(_world)
		_world.queue_free()
		_world = null
	_bullpen = Match3DController.new()
	_bullpen.challenge_mode = _task
	if _coach_cell >= 0: _bullpen.coach_target = _coach_target()
	if place in ["LAB","FREE"] and _task.is_empty():
		_report.clear()
		_bullpen.practice_pitch.connect(_record_rep)
		if place == "LAB": _bullpen.batting_lab = _settings.duplicate()
	if _task == "research":
		_bullpen.research_pitch = _research
	_bullpen.bullpen_team = _mgr.state.league.get_team(_player.team_id)
	_bullpen.current_pitcher = pitcher
	_bullpen.current_batter = batter
	_bullpen.practice_batting = batter == _player
	_bullpen.practice_take = take
	_bullpen.bullpen_closed.connect(_close_bullpen)
	add_child(_bullpen)


func _close_bullpen() -> void:
	_coach_cell = -1
	var drill: bool = _zone != null
	if drill:
		_zone = null
		_status_card.reparent(_train_ui, false)
		_status_card.position = Vector2(28, 174)
		var at: int = _xp_bar.get_meta("index", -1)
		_xp_bar.reparent(_page, false)
		_page.move_child(_xp_bar, at)
		_xp_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_bullpen.queue_free()
	_bullpen = null
	phase = Phase.IDLE
	_root.show()
	if not _daily.is_empty():
		_leave_daily()
		return
	if _task == "research":
		_task = ""
		_research_menu()
	elif not _task.is_empty():
		_challenge_menu()
	elif place in ["LAB","FREE"]:
		if place == "LAB": _lab_menu()
		else: _show_teammates()
		if not _report.is_empty(): _report_popup()
	elif place == "PITCH":
		show_mentors(_lesson_cat)
	elif _player.is_pitcher():
		_show_drills(stat_key, stat_label)
	else:
		show_stats(place)


## 훈련: 경기 화면을 열고 미션 글과 점수를 그 위에 띄운다
func _start_match_drill() -> void:
	if _player.is_pitcher():
		var duel: bool = place == "PITCH" or _drill == 4 or not _task.is_empty()
		if duel and _task != "duel":
			_prepare_rival(PitchLessons.find_pitch(_mentor, _lesson_cat).grade if place == "PITCH" else roundi(_player.overall()))
		var me: PlayerData = _player
		if place == "PITCH": # 배우는 구종만 던지는 복사본. 내 선수의 구종 목록은 건드리지 않는다
			me = _player.duplicate()
			me.pitch_repertoire = [_pick_pitch(_player)]
		_open_match(me, _rival if duel else PlayerData.create_sample_batter("훈련 타자", "CF"), not duel)
		_bullpen.pitch_drill = _task != "escape"
		if _task == "research":
			var only: Array[PitchTypeData] = [_bullpen._pitch_tiles()[_player.pitch_repertoire.find(_research)]]
			_bullpen.hud.populate_pitch_repertoire(only, _player.get_max_velocity_kmh())
	else:
		_open_match(_cage_pitcher(), _player)
	if not _task.is_empty():
		_bullpen.reset_challenge()
	if _task == "tunnel":
		var trail := Control.new()
		trail.name = "TunnelPaths"
		trail.position = Vector2(20, 415)
		trail.size = Vector2(294, 118)
		trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bullpen.hud.root_control.add_child(trail)
		trail.draw.connect(_draw_tunnel.bind(trail))
	_bullpen.practice_pitch.connect(_on_practice_pitch)
	_zone = _bullpen.hud.strike_zone_widget
	_status_card.reparent(_bullpen.hud.root_control, false)
	_status_card.position = Vector2(20, 222)
	# 경기 화면을 띄우면 훈련 화면이 숨으므로 노란 성장 막대도 경기 화면 위쪽 가운데로 옮긴다
	_xp_bar.set_meta("index", _xp_bar.get_index())
	_xp_bar.reparent(_bullpen.hud.root_control, false)
	_xp_bar.anchor_left = 0.5
	_xp_bar.anchor_right = 0.5
	_xp_bar.offset_left = -280.0
	_xp_bar.offset_right = 280.0
	_xp_bar.offset_top = 14.0
	_xp_bar.offset_bottom = 54.0
	UiIcons.set_text(_bullpen.hud._exit_btn, "마치기")
	_bullpen.hud.set_broadcast("구종 훈련 · 미트에 던지기" if place == "PITCH" else "%s 훈련  ·  5번 중 2번 성공하면 보너스" % stat_label, "기력을 쓰고 능력치가 오릅니다.")
	if not _daily.is_empty():
		_bullpen.hud.set_broadcast("오늘의 훈련  ·  %s" % (DRILLS[_drill] if _player.is_pitcher() else BAT_DRILLS[_drill]), "5번에 하루치를 몰아서 합니다.")
	if not _task.is_empty():
		_bullpen.hud.set_broadcast(TASKS[_task][0], TASKS[_task][3])
		_zone.mitt = Vector2.INF
	elif _player.is_pitcher():
		_pick_target()
	_update_mission()
	_refresh_status()


## 경기 화면에서 공 하나가 끝났다. 점수는 조준한 자리와 타이밍(게이지)만 본다.
func _on_practice_pitch(info: Dictionary) -> void:
	_pitch_info = info.pitch
	if not _task.is_empty():
		_task_result(info)
		return
	var strike: bool = _pitch_info.is_strike
	if _player.is_pitcher():
		_release_acc = info.acc
		_selected = info.selected
		var score: Array = _score_pitch(info.target, strike)
		_finish_rep(score[0], score[1])
		_bullpen._state_timer = _timer
		return
	var quality: float = 0.1
	if info.get("swing", false) and info.get("outcome", "SWINGING_STRIKE") != "SWINGING_STRIKE":
		# 자동 조준은 운이 섞이니 늘 같은 점수로 친다
		var miss: float = (info.aim as Vector2).distance_to(_pitch_info.actual_zone_norm) / float(info.radius) if info.get("aimed", false) else 0.4
		quality = 1.0 - 0.45 * clampf(miss, 0.0, 1.0) - 0.45 * clampf(absf(float(info.timing)) / 0.18, 0.0, 1.0)
	if stat_key == "eye" and not strike:
		quality = 0.1 if info.get("swing", false) else 0.95 # 볼은 골라내야 성공
	_finish_rep(quality)


func show_stats(new_place: String) -> void:
	_drill_menu = false
	_drill = 0
	place = new_place
	stat_key = ""
	_clear_cards(CareerManager.get_training_stats(_player.is_pitcher(), place).size())
	var col := UiThemeHelper.COBALT if place == "FIELD" else UiThemeHelper.B_CARD
	for pair: Array in CareerManager.get_training_stats(_player.is_pitcher(), place):
		if int(_player.get(String(pair[1]))) >= 99:
			_add_card("%s 99\n최고 단계" % pair[0],col,show_places)
			(_cards.get_child(-1) as Button).disabled = true
			continue
		var pick: Callable = _show_drills if _player.is_pitcher() and place == "FIELD" else start_training
		var key := String(pair[1])
		var boost := 1.0
		if place == "FIELD": boost = TECH_GROWTH*DRILL_GROWTH[0] if _player.is_pitcher() else CAGE_GROWTH
		var estimate := _mgr.preview_training(key,boost)
		_add_card("%s   %d\n+%.1f XP" % [pair[0],int(_player.get(key)),estimate],col,pick.bind(key,String(pair[0])))
		var card := _cards.get_child(-1) as Button
		card.add_theme_font_size_override("font_size",27)
		card.tooltip_text = "기력 -3 · 80점 기준 예상 성장 (미션 보너스 제외)"
	_refresh_status()
	_bonus_lbl.text = "80점 기준  ·  기력 -3" + ("  ·  기본 과제" if place=="FIELD" and _player.is_pitcher() else "")


func _show_drills(key: String, label: String) -> void:
	_drill_menu = true
	stat_key = ""
	_clear_cards(3)
	var hints: Array[String] = ["민트색 미트에 조준", "네 모서리를 번갈아", "목표에서 ±2 km/h", "지정 구종으로 조준", "구석에 정확히 던지기"]
	for i: int in range(DRILLS.size()):
		_add_card("\n%s" % DRILLS[i], Color("10334a") if i % 2 == 0 else Color("152941"), _start_drill.bind(i, key, label))
		var card: Button = _cards.get_child(-1)
		var hint := _make_label(20, Color("a1d2dd"))
		hint.text = "%s\n%s  성장 ×%.2f" % [hints[i], DRILL_STARS[i], DRILL_GROWTH[i] * TECH_GROWTH]
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		hint.offset_left = -170
		hint.offset_right = 170
		hint.offset_top = -96
		card.add_child(hint)
		UiIcons.reserve(card, 0) # 훈련마다 따로 그린다
		card.draw.connect(_draw_drill_icon.bind(card, i))
	_refresh_status()
	_title_lbl.text = "%s 훈련   ·   5구 중 2구 성공하면 보너스" % label


## 포수가 볼 때 공이 휘는 모양 (던지는 손에 맞춰 좌우가 바뀐다)
func _draw_pitch_path(card: Button, cat: PitchTypeData.PitchCategory) -> void:
	var m: Vector2 = PitchAndBatPhysics.get_movement_m(_player, PitchTypeData.create_preset(cat)) * Vector2(-1.0 if _player.throws == PlayerData.Handedness.LEFT else 1.0, -1.0)
	var start: Vector2 = UiIcons.icon_rect(card).position + Vector2(24.0, 2.0)
	var end: Vector2 = start + Vector2(m.x * 55.0, minf(26.0 + m.y * 14.0, 38.0))
	var points := PackedVector2Array()
	for i: int in range(17):
		var t: float = i / 16.0
		points.append(Vector2(lerpf(start.x, end.x, pow(t, 2.2)), lerpf(start.y, end.y, t)))
	card.draw_polyline(points, Color("7fe3d2"), 4.0, true)
	card.draw_circle(end, 8.0, Color.WHITE)


func _draw_drill_icon(card: Button, index: int) -> void:
	var ink := Color("6ce9cb")
	var gold := Color("ffd77a")
	card.draw_set_transform(Vector2(card.size.x / 2, card.size.y * 0.35))
	match index:
		0:
			for radius: float in [8, 18, 29]:
				card.draw_arc(Vector2.ZERO, radius, 0, TAU, 40, ink, 3, true)
			card.draw_circle(Vector2.ZERO, 5, gold)
		1:
			card.draw_rect(Rect2(-25, -29, 50, 58), ink, false, 3)
			for corner: Vector2 in [Vector2(-25, -29), Vector2(25, 29)]:
				card.draw_circle(corner, 7, gold)
		2:
			card.draw_arc(Vector2(0, 12), 30, PI, TAU, 32, ink, 5, true)
			card.draw_line(Vector2(0,12), Vector2(17,-10), gold, 5, true)
			card.draw_circle(Vector2(0,12), 6, gold)
		3:
			card.draw_arc(Vector2(-16,-14), 34, 0, PI * 0.6, 24, ink, 4, true)
			card.draw_circle(Vector2(18,-14), 8, gold)
		4:
			for base: Vector2 in [Vector2(-24, 0), Vector2(0,-24), Vector2(24,0), Vector2(0,24)]:
				card.draw_set_transform(Vector2(card.size.x / 2, card.size.y * 0.35) + base, PI / 4)
				card.draw_rect(Rect2(-7,-7,14,14), ink if base.y > 0 else gold)
	card.draw_set_transform(Vector2.ZERO)


func _start_drill(index: int, key: String, label: String) -> void:
	_drill = index
	_drill_menu = false
	start_training(key, label)


func show_pitches() -> void:
	place = "PITCH"
	stat_key = ""
	_mentor_list_open = false
	PitchLessons.drop_ended_lessons(_mgr.state)
	_clear_cards(4)
	for cat: PitchTypeData.PitchCategory in PitchLessons.available_pitches(_mgr.state):
		var grade: int = PitchLessons.own_grade(_mgr.state, cat)
		var text: String = PitchTypeData.name_of(cat)
		text += "\n%s %d" % [PitchLessons.grade_letter(grade), grade] if grade > 0 else "\n미습득"
		var col: Color = Color(0.46, 0.28, 0.66, 0.96) if grade > 0 else Color(0.24, 0.26, 0.36, 0.96)
		if PitchLessons.is_learning(_mgr.state, cat):
			text += "\n배우는 중"
		_add_card(text, col, show_mentors.bind(cat))
		var card: Button = _cards.get_child(-1)
		UiIcons.reserve(card, 48)
		card.draw.connect(_draw_pitch_path.bind(card, cat))
	_refresh_status()


## 이 구종을 가르쳐 줄 수 있는 동료 목록. 오늘 시간이 되는 동료만 누를 수 있다.
## 이미 배우는 중이면 그 동료와 학습 중단 버튼이 나온다.
func show_mentors(cat: PitchTypeData.PitchCategory) -> void:
	place = "PITCH"
	_lesson_cat = cat
	stat_key = ""
	_mentor_list_open = true
	PitchLessons.drop_ended_lessons(_mgr.state)
	_candidates = PitchLessons.get_mentors(_mgr.state, cat)
	var locked := PitchLessons.active_mentor(_mgr.state, cat)
	if locked != null:
		_candidates = [locked]
	else:
		_candidates.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
			var diff := PitchLessons.days_until_free(_mgr.state, a) - PitchLessons.days_until_free(_mgr.state, b)
			return diff < 0 if diff != 0 else PitchLessons.find_pitch(a, cat).grade > PitchLessons.find_pitch(b, cat).grade)
	_show_player_picker(locked)


func start_lesson(mentor: PlayerData) -> void:
	_lesson_throws = 0
	_lesson_hits = 0
	_lesson_quality = 0.0
	PitchLessons.start_lesson(_mgr.state, _lesson_cat, mentor)
	_mentor = PitchLessons.active_mentor(_mgr.state, _lesson_cat)
	start_training("PITCH", "")


func _clear_cards(columns: int = 1) -> void:
	_daily_btn.hide()
	_requested_columns = columns
	if _preview.get_parent() != _root:
		_preview.hide()
		_preview.reparent(_root, false)
	_picker_row = null
	_cards.columns = _effective_columns(columns)
	for c: Node in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()


func _effective_columns(req: int) -> int:
	if req <= 1:
		return 1
	if _root != null and _root.is_inside_tree() and ResponsiveLayout.is_portrait(_root):
		return 1 if req <= 2 else 2
	return req


func _apply_responsive_layout() -> void:
	if _root == null or not _root.is_inside_tree():
		return
	var portrait_mode: bool = ResponsiveLayout.is_portrait(_root)
	if _page != null:
		var pad: float = 16.0 if portrait_mode else 24.0
		MobileSafeAreaHelper.apply_safe_margins(_page, pad, pad, 14.0, pad)
	if _cards != null:
		_cards.columns = _effective_columns(_requested_columns)
	if _picker_row != null and is_instance_valid(_picker_row):
		_picker_row.vertical = portrait_mode
	if _action_btn != null:
		var sz: float = 148.0 if portrait_mode else 180.0
		_action_btn.offset_left = -(sz + 28.0)
		_action_btn.offset_right = -28.0
		_action_btn.offset_top = -(sz + 32.0)
		_action_btn.offset_bottom = -32.0


func start_training(key: String, label: String) -> void:
	if _xp_anim: _xp_anim.kill()
	if _bullpen != null:
		_close_bullpen()
	stat_key = key
	stat_label = label
	_attempts = 0
	_successes = 0
	_mission.text = ""
	phase = Phase.IDLE
	_result_lbl.text = ""
	if _is_exhausted():
		_show_tired_popup()
		return
	if place != "GYM":
		_start_match_drill()
		return
	if _world == null:
		_build_world()
	_clear_cards()
	_gauge.visible = true
	_set_centered(_gauge, Vector2(105.0, 46.0), 230.0)
	_gauge.set_expected_speed(0.0)
	_camera_rig.set_fixed_view(Vector3(1.6, 1.7, 5.0), Vector3(0.0, 0.95, 0.0), 42.0)
	_lift = 0.0
	var running: bool = stat_key in ["speed","stamina"]
	_gym_slot.position.x = 0.0
	_stride = 0.0
	_treadmill.visible = running
	_barbell.visible = not running and stat_key != "fielding"
	if not running:
		_gym_slot.rotation.y = 0.0
		_gym_slot.position.y = 0.06 if _gym_slot.athlete != null else 0.0
		if _gym_slot.athlete != null:
			_gym_slot.athlete.stride_intensity = 0.0
		_set_lift(0.0)
	_update_mission()
	_refresh_status()


func _set_centered(c: Control, half: Vector2, center_y: float) -> void:
	c.offset_left = -half.x
	c.offset_right = half.x
	c.offset_top = center_y - half.y
	c.offset_bottom = center_y + half.y


func _refresh_status() -> void:
	var training: bool = not stat_key.is_empty()
	_select_bg.visible = not training
	_card_scroll.visible = not training
	_train_ui.visible = training
	var energy := _mgr.state.stamina_energy
	var tint := Color("ff6969") if energy < 30 else UiThemeHelper.COL_EMERALD
	_energy_lbl.text = "기력 %d" % energy
	_energy_lbl.add_theme_color_override("font_color", tint)
	_energy_text.text = _energy_line()
	_energy_text.add_theme_color_override("font_color", tint)
	_energy_bar.value = energy
	_energy_bar.add_theme_stylebox_override("fill", _bar_box(tint))
	_status_card.reset_size()
	_bonus_lbl.text = "성장 2배 %d회 남음" % _mgr.state.training_points if _mgr.state.training_points > 0 else ""
	_xp_bar.visible = training
	if place in ["LAB","PITCHERS"]:
		_title_lbl.text = "자유 타격" if place == "LAB" else "상대 투수 선택"
		_bonus_lbl.text = "기력 소모 · 성장 없음"
	elif place == "FREE":
		_xp_bar.visible = false
		_bonus_lbl.text = "기력 소모 · 능력치 성장 없음"
		_title_lbl.text = "자유 불펜  ·  상대할 팀 타자 선택"
	elif training and _task == "research":
		var xp := float(_mgr.state.progress.get("pitch_xp", {}).get(str(int(_research.category)), 0.0))
		_xp_bar.value = xp * 100
		_xp_lbl.text = "%s  %d  ·  다음 +1까지 %d%%" % [_research.display_name, _research.grade, floori(xp * 100)]
		_bonus_lbl.text = ""
	elif training and place == "PITCH":
		_refresh_lesson_status()
	elif training:
		_title_lbl.text = "%s %d" % [stat_label, int(_player.get(stat_key))]
		_xp_bar.value = float(_mgr.state.training_xp.get(stat_key, 0.0))
		_xp_lbl.text = "%s %d → %d까지 %d%%" % [stat_label, int(_player.get(stat_key)), int(_player.get(stat_key)) + 1, floori(_xp_bar.value)]
		if int(_player.get(stat_key)) >= 99 and _task.is_empty():
			_xp_bar.value = 100
			_xp_lbl.text = "%s 99  ·  MAX" % stat_label
		if _is_exhausted():
			UiIcons.set_text(_action_btn, "마치기")
		elif place == "GYM":
			UiIcons.set_text(_action_btn, {"speed":"달리기","stamina":"지구력 달리기","fielding":"사이드 스텝"}.get(stat_key,"들기"))
		else:
			UiIcons.set_text(_action_btn, "던지기" if _player.is_pitcher() else "다음 공")
	elif place == "PITCH":
		var learning: int = _mgr.state.pitch_lessons.size()
		_title_lbl.text = "%s%s" % [
			PitchTypeData.name_of(_lesson_cat) if _mentor_list_open else "구종",
			"  ·  집중력 %d%%" % int(round(100.0 / learning)) if learning > 1 else "",
		]
	elif place == "GYM":
		_title_lbl.text = "헬스장"
	elif place == "FIELD":
		_title_lbl.text = "기술 훈련" if _player.is_pitcher() else "배팅 케이지"
	else:
		_title_lbl.text = "훈련"


## 구종 훈련 중 상단: 구종과 가치, 5구 미션 진행도
func _refresh_lesson_status() -> void:
	var grade: int = PitchLessons.own_grade(_mgr.state, _lesson_cat)
	var mission: Dictionary = PitchLessons.get_mission(PitchLessons.find_pitch(_mentor, _lesson_cat).grade)
	_title_lbl.text = "%s %s   성공 %d/%d   남은 공 %d" % [
		PitchTypeData.name_of(_lesson_cat),
		str(grade) if grade > 0 else "도전",
		_lesson_hits, int(mission["hits"]), PitchLessons.THROWS_PER_SESSION - _lesson_throws,
	]
	var lesson: Dictionary = _mgr.state.pitch_lessons.get(str(int(_lesson_cat)), {}) as Dictionary
	_xp_bar.value = float(lesson.get("xp", 0.0)) * 100.0
	_xp_lbl.text = "%s %d → %d까지 %d%%  ·  목표 %d" % [PitchTypeData.name_of(_lesson_cat), grade, grade + 1, floori(_xp_bar.value), PitchLessons.find_pitch(_mentor, _lesson_cat).grade] if grade > 0 else "%s: 미션 성공하면 습득" % PitchTypeData.name_of(_lesson_cat)
	UiIcons.set_text(_action_btn, "마치기" if _is_exhausted() else "던지기")


func _finish_lesson_pitch(quality: float) -> void:
	_mgr.state.stamina_energy -= CareerManager.TRAIN_REP_COST
	var mentor_grade: int = PitchLessons.find_pitch(_mentor, _lesson_cat).grade
	var mission: Dictionary = PitchLessons.get_mission(mentor_grade)
	var hit: bool = quality >= float(mission["quality"])
	_lesson_throws += 1
	_lesson_hits += 1 if hit else 0
	_lesson_quality += quality
	_show_result("%d점 %s" % [roundi(quality * 100.0), "성공" if hit else "아쉬움"], UiThemeHelper.COL_GOLD if hit else UiThemeHelper.COL_TEXT_MUTED)

	var passed: bool = _lesson_hits >= int(mission["hits"])
	if passed or _lesson_throws >= PitchLessons.THROWS_PER_SESSION:
		var res: Dictionary = PitchLessons.finish_session(_mgr.state, _lesson_cat, _mentor, passed, _lesson_quality / _lesson_throws)
		_lesson_throws = 0
		_lesson_hits = 0
		_lesson_quality = 0.0
		_timer = RESULT_HOLD_SEC * 2.5
		if not PitchLessons.is_learning(_mgr.state, _lesson_cat):
			_show_result("전수 완료! 연구 +10%", UiThemeHelper.COL_EMERALD)
		elif bool(res["acquired"]):
			_show_result("구종 습득!", UiThemeHelper.COL_EMERALD)
		elif int(res["gained"]) > 0:
			_show_result("구종 가치 +%d" % int(res["gained"]), UiThemeHelper.COL_EMERALD)
		else:
			_show_result(("미션 성공" if passed else "미션 실패") + ("\n성장 +%d%%" % roundi(float(res["xp"]) * 100.0) if float(res["xp"]) > 0.0 else ""), UiThemeHelper.COL_EMERALD if passed else Color(1.0, 0.6, 0.4))
	_refresh_status()
	_update_drill_hint()


func _is_exhausted() -> bool:
	return place != "FREE" and _push == 0 and _mgr.state.stamina_energy < CareerManager.TRAIN_REP_COST


## 미션 글 맨 위: 남은 기력과 한 번에 드는 기력
func _energy_line() -> String:
	if _push > 0:
		return "기력 %d  ·  소모 없음" % _mgr.state.stamina_energy
	return "기력 %d  ·  1회 -%d" % [_mgr.state.stamina_energy, CareerManager.TRAIN_REP_COST * _bundle]


## 기력을 다 쓰면 바로 알려주고, 확인을 누르면 로비로 나간다 (훈련장에서는 쉬지 않는다)
func _show_tired_popup() -> void:
	if _tired_popup != null:
		return
	if place == "PITCH" and _lesson_throws > 0: # 던진 만큼은 실패한 미션으로 조금이라도 오른다
		PitchLessons.finish_session(_mgr.state, _lesson_cat, _mentor, false, _lesson_quality / _lesson_throws)
		_lesson_throws = 0
	_tired_popup = _show_popup("기력을 다 썼어요", "오늘은 쉬어야 합니다.\n기력은 하루가 지나면 다시 찹니다.",
		[["확인", func() -> void: get_tree().change_scene_to_file(CAREER_SCENE)]])


## 화면 전체를 막는 알림. choices: [글, 누르면 할 일]
func _show_popup(title_text: String, body_text: String, choices: Array) -> CanvasLayer:
	var popup := CanvasLayer.new()
	popup.layer = 50
	add_child(popup)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(dim)
	popup.add_child(dim)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.add_theme_constant_override("separation", 18)
	dim.add_child(v)
	var title := _make_label(40, UiThemeHelper.COL_GOLD)
	title.text = title_text
	title.add_theme_font_override("font", GameConfig.display_font)
	var body := _make_label(26)
	body.text = body_text
	for l: Label in [title, body]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	v.add_child(row)
	for choice: Array in choices:
		var btn := UiThemeHelper.make_big_button(choice[0], Color("116a73"), Vector2(320.0, 84.0), 30)
		btn.pressed.connect(choice[1])
		row.add_child(btn)
	return popup


func _on_back() -> void:
	if phase != Phase.IDLE:
		return
	_gauge.cancel_charge()
	if not _daily.is_empty():
		_leave_daily()
	elif _bullpen != null:
		_close_bullpen()
	elif place == "PITCHERS":
		_lab_menu()
	elif place == "DETAIL":
		_research_menu()
	elif _task == "duel":
		_challenge_menu()
	elif _drill_menu:
		show_stats("FIELD")
	elif place == "FIELD" and _player.is_pitcher() and not stat_key.is_empty():
		_show_drills(stat_key, stat_label)
	elif place == "PITCH" and not stat_key.is_empty():
		show_mentors(_lesson_cat)
	elif _mentor_list_open and place == "PITCH":
		show_pitches()
	elif not stat_key.is_empty():
		show_stats(place)
	elif not place.is_empty():
		show_places()
	else:
		get_tree().change_scene_to_file(CAREER_SCENE)


func _on_action_down() -> void:
	if phase != Phase.IDLE:
		return
	if _gauge.is_charging(): # 두 번째 누름: 그 자리에서 멈춘다
		_gauge.release_pitch()
	elif _is_exhausted():
		_show_tired_popup()
	else:
		_result_lbl.text = ""
		_gauge.start_charge(PitchReleaseGauge.SPEED_NORMAL)
		UiIcons.set_text(_action_btn, "지금!")


func _on_gauge_released(accuracy: float, _grade: String) -> void:
	_release_acc = accuracy
	_finish_rep(accuracy)


func _prepare_rival(grade: int) -> void:
	_rival = PlayerData.create_sample_batter("상대 타자", "CF")
	for key: String in ["contact", "power", "speed", "eye", "fielding", "clutch"]:
		_rival.set(key, grade)


## 헬스장·배팅 케이지의 5회 미션. 불펜은 _update_drill_hint가 쓴다.
func _update_mission() -> void:
	if _push > 0:
		_mission.text = _push_hint()
		return
	if not _task.is_empty():
		_task_hint()
		return
	if place == "GYM" or not _player.is_pitcher():
		var progress := "미션 %d/%d" % [_attempts, MISSION_REPS]
		if place == "FIELD":
			progress += "  ·  성장 ×%.2f" % _rep_growth()
		_mission.text = "%s  %.0f / 100\n%s\n성공 %d회  ·  2회면 보너스" % [stat_label, float(_mgr.state.training_xp.get(stat_key, 0.0)), progress, _successes]


func _update_drill_hint() -> void:
	if _push > 0:
		_mission.text = _push_hint()
		if _drill == 2: _mission.text += "\n스트라이크  ·  %d km/h" % _goal_speed
		elif _drill == 3: _mission.text += "\n%s(으)로 던지기" % _goal_pitch.display_name
		return
	if place == "PITCH":
		_refresh_lesson_status()
		var target := PitchLessons.find_pitch(_mentor, _lesson_cat).grade
		var grade := PitchLessons.own_grade(_mgr.state, _lesson_cat)
		_mission.text = "%s  %d / 목표 %d\n성공 %d / %d회   ·   남은 공 %d\n%s" % [
			PitchTypeData.name_of(_lesson_cat), grade, target, _lesson_hits,
			PitchLessons.get_mission(target).hits, PitchLessons.THROWS_PER_SESSION - _lesson_throws,
			"다음 +1까지  %d%% 진행" % floori(_xp_bar.value) if grade > 0 else "미트에 맞혀 구종 습득"]
		return
	var hint: String = "민트색 목표로 조준"
	if _drill == 2:
		hint = "스트라이크  ·  %d ±2 km/h" % _goal_speed
	elif _drill == 3:
		hint = "%s(으)로 목표에 던지기" % _goal_pitch.display_name
	elif _drill == 4:
		hint = "2사 만루  ·  종합 %d 타자\n존 구석에 정확히 던지면 이긴다" % roundi(_rival.overall())
	_mission.text = "%s  %.0f / 100\n%s   %d / 5구\n성공 %d회  ·  목표 2회\n%s" % [stat_label, float(_mgr.state.training_xp.get(stat_key, 0.0)), DRILLS[_drill], _attempts, _successes, hint]


func _coach_target() -> Vector2:
	return Vector2((_coach_cell % 3 - 1) * 0.67, (1 - _coach_cell / 3) * 0.67)


func _pick_target() -> void:
	_goal_pitch = _pick_pitch(_player)
	_selected = _goal_pitch
	var target := Vector2(_rng.randf_range(-0.86, 0.86), _rng.randf_range(-0.86, 0.86))
	if place == "FIELD":
		if _drill == 1:
			target = Vector2(0.8 if _attempts % 2 else -0.8, 0.8 if _attempts % 4 < 2 else -0.8)
		elif _drill == 2:
			var speed: float = (_player.get_max_velocity_kmh() + PitchAndBatPhysics.form_velocity_bonus(_player.pitching_form)) * _selected.velocity_ratio
			_goal_speed = roundi(speed + PitchAndBatPhysics.power_velocity_offset(_rng.randf_range(0.38, 0.94)))
			target = Vector2.INF
		elif _drill == 3 and not _player.pitch_repertoire.is_empty():
			_goal_pitch = _player.pitch_repertoire[_rng.randi_range(0, _player.pitch_repertoire.size() - 1)]
			_selected = _player.pitch_repertoire[0]
		elif _drill == 4:
			target = Vector2.INF
	if _coach_cell >= 0:
		target = _coach_target() + Vector2(_rng.randf_range(-0.12,0.12),_rng.randf_range(-0.12,0.12))
	elif target.is_finite() and target.distance_to(_zone.mitt) < 0.45:
		target = Vector2(0.7, -0.7) if target.length() < 0.4 else -target
	_zone.mitt = target
	_zone.mitt_radius = 0.22 if place == "FIELD" and _drill == 1 else 0.30
	if _push > 0:
		_zone.mitt_radius *= DailyTraining.PUSH_ZONE[_push - 1]
	_zone.queue_redraw()
	_update_drill_hint()


## 코스(0~1) 7할 + 릴리즈(0~1) 3할. 미트 한가운데 1.0, 미트 끝 0.75.
static func pitch_quality(dist: float, mitt_radius: float, acc: float) -> float:
	return 0.7 * clampf(1.15 - 0.4 * dist / mitt_radius, 0.0, 1.0) + 0.3 * acc


## 변화 훈련은 변화구만, 구속·구위 훈련은 직구(첫 번째 구종)만 던진다.
func _pick_pitch(thrower: PlayerData) -> PitchTypeData:
	if place == "PITCH":
		return PitchTypeData.create_preset(_lesson_cat, maxi(PitchLessons.own_grade(_mgr.state, _lesson_cat), PitchLessons.START_GRADE))
	var rep: Array[PitchTypeData] = thrower.pitch_repertoire
	if rep.is_empty():
		return PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, 70)
	if stat_key == "velocity" or stat_key == "stuff":
		return rep[0]
	if stat_key == "movement" and rep.size() > 1:
		return rep[_rng.randi_range(1, rep.size() - 1)]
	return rep[_rng.randi_range(0, rep.size() - 1)]


func _process(delta: float) -> void:
	if place == "GYM" and _world != null and _gym.visible:
		# 힘을 주며 살짝 들썩이다가, 누르면 끝까지 들어 올리고 천천히 내린다
		var goal: float = 0.15 * _gauge._progress if _gauge.is_charging() else 0.0
		if phase == Phase.SHOW_RESULT and _timer > RESULT_HOLD_SEC * 0.35:
			goal = 1.0
		_lift = move_toward(_lift, goal, delta * 3.2)
		if stat_key in ["speed","stamina"]:
			var pace := smoothstep(0.0,1.0,_lift)
			_set_run(0.25+0.45*pace if stat_key=="stamina" else pace, delta)
		elif stat_key == "fielding":
			_side_step(delta)
		else:
			_set_lift(smoothstep(0.0, 1.0, _lift))
	if phase == Phase.SHOW_RESULT and _popup_layer == null:
		_timer -= delta
		if _timer <= 0.0:
			phase = Phase.IDLE
			_gauge.cancel_charge() # 바늘을 처음 자리로
			if not _task.is_empty():
				if _bullpen != null and _bullpen.challenge_done:
					if _bullpen.state == Match3DController.MatchState.BALL_IN_PLAY_TRACKING or _bullpen._state_timer > 0.0:
						phase = Phase.SHOW_RESULT
						_timer = 0.12
					else:
						_close_bullpen()
				return
			if not _daily.is_empty() and _attempts == MISSION_REPS:
				phase = Phase.SHOW_RESULT # 창이 떠 있는 동안 던지지 못하게
				if _bullpen != null and (_bullpen.state == Match3DController.MatchState.BALL_IN_PLAY_TRACKING or _bullpen._state_timer > 0.0):
					_timer = 0.12
				else:
					_daily_next()
				return
			if _attempts == MISSION_REPS:
				_attempts = 0
				_successes = 0
			_update_mission()
			if _bullpen != null and _player.is_pitcher():
				_pick_target()
				if place == "PITCH" and not PitchLessons.is_learning(_mgr.state, _lesson_cat):
					_close_bullpen() # 동료의 구종 가치까지 다 배웠다
					show_pitches()
			if _is_exhausted():
				_show_tired_popup()


## 던진 공의 [점수(0~1), 성공 여부]. 조준과 게이지만으로 정해진다.
func _score_pitch(actual: Vector2, is_strike: bool) -> Array:
	if place == "FIELD" and _drill == 2:
		var off: int = absi(roundi(_pitch_info.speed_kmh) - _goal_speed)
		return [clampf(1.0 - off * 0.12, 0.0, 1.0) * (1.0 if is_strike else 0.5), is_strike and off <= 2]
	if place == "FIELD" and _drill == 4:
		if not is_strike:
			return [0.2, false]
		var corner: float = minf(maxf(absf(actual.x), absf(actual.y)) / 0.8, 1.0)
		var duel: float = 0.5 * corner + 0.5 * _release_acc
		return [duel, duel >= 0.55 + (_rival.overall() - 60.0) * 0.004] # 상대가 강할수록 더 잘 던져야 한다
	var dist: float = _zone.mitt.distance_to(actual)
	var quality: float = pitch_quality(dist, _zone.mitt_radius, _release_acc)
	if place == "FIELD" and _drill == 3 and _selected.category != _goal_pitch.category:
		return [0.15, false]
	if place == "PITCH":
		return [quality, quality >= float(PitchLessons.get_mission(PitchLessons.find_pitch(_mentor, _lesson_cat).grade)["quality"])]
	return [quality, dist <= _zone.mitt_radius]


func _finish_rep(quality: float, success: bool = quality >= 0.6) -> void:
	phase = Phase.SHOW_RESULT
	_timer = RESULT_HOLD_SEC
	if place == "PITCH":
		_finish_lesson_pitch(quality)
		return
	if _push > 0:
		_finish_push(quality)
		return
	var growth: float = _rep_growth()
	if _xp_anim: _xp_anim.kill()
	var before := float(_mgr.state.training_xp.get(stat_key,0))
	var old_value := int(_player.get(stat_key))
	var res: Dictionary = _mgr.train_rep(stat_key, quality, place, growth)
	if res.ok and not _daily.is_empty():
		DailyTraining.mark(_mgr)
		for _i: int in range(_bundle - 1):
			var more: Dictionary = _mgr.train_rep(stat_key, quality, place, growth)
			if not more.ok:
				break
			res.gain += more.gain
			res.auto_gain += more.auto_gain
			res.leveled = res.leveled or more.leveled
			res.injured = res.injured or more.injured
			if res.revealed == "": res.revealed = more.revealed
	if not bool(res["ok"]):
		_show_result(String(res["reason"]), Color(1.0, 0.6, 0.4))
		_refresh_status()
		return
	_attempts += 1
	_successes += int(success)
	if _attempts == 1:
		_direct_total = 0
		_auto_total = 0
		_streak = 0
		_peak = 0
		_start_value = old_value
		_bonus_gain = 0.0
	_streak = _streak+1 if success else 0
	_peak = maxi(_peak,_streak)
	_direct_total += float(res.gain)
	_auto_total += float(res.auto_gain)
	var leveled: bool = res["leveled"]
	var text: String = "%d점  +%.1f" % [roundi(quality * 100.0), res["gain"]]
	var col: Color = UiThemeHelper.COL_GOLD if quality >= 0.8 else (UiThemeHelper.COL_CYAN if success else UiThemeHelper.COL_TEXT_MUTED)
	if _drill_shown():
		_update_drill_hint()
	_update_mission()
	if _attempts == MISSION_REPS and not _daily.is_empty():
		_stake = _successes >= 2 # 보너스는 바로 받지 않고 걸 수 있다
		_timer = RESULT_HOLD_SEC * 2.0
	elif _attempts == MISSION_REPS:
		var bonus: Dictionary = _mgr.training_mission_bonus(stat_key, _successes, growth)
		leveled = leveled or bonus["leveled"]
		_timer = RESULT_HOLD_SEC * 3.0
		_bonus_gain = float(bonus.gain)
		_direct_total += float(bonus.gain)
	elif _streak >= 2:
		text += "  ×%d 연속" % _streak
	if bool(res["injured"]):
		text = "부상 5일"
		col = Color(1.0, 0.4, 0.35)
	elif not String(res["revealed"]).is_empty():
		text = "재능 발견\n%s" % res["revealed"]
		col = UiThemeHelper.COL_GOLD
	elif leveled:
		text = "%s +%d" % [stat_label, int(_player.get(stat_key)) - old_value]
		col = UiThemeHelper.COL_EMERALD
	_show_result(text, col)
	_refresh_status()
	if _attempts == MISSION_REPS:
		_mission.text = "%d/5 성공  ·  최고 %d연속\n직접 +%.1f   자동 기준 +%.1f\n%s  %d → %d" % [_successes,_peak,_direct_total,_auto_total,stat_label,_start_value,int(_player.get(stat_key))]
		if _successes >= 2: _mission.text = "통과  ·  " + _mission.text
		if _bonus_gain>0: _mission.text += "   보너스 +%.1f 포함" % _bonus_gain
		UiThemeHelper.reveal(_status_card)
		if _successes>=2: UiThemeHelper.pulse()
	elif _streak>=2: UiThemeHelper.reveal(_result_lbl)
	if leveled:
		UiThemeHelper.reveal(_xp_lbl)
		var new_value := int(_player.get(stat_key))
		var target_text := _xp_lbl.text
		var count := create_tween()
		var old_key := stat_key
		count.tween_method(func(val: float) -> void:
			if stat_key == old_key and phase == Phase.SHOW_RESULT:
				_xp_lbl.text = "%s   %d    +%d" % [stat_label,roundi(val),new_value-old_value],float(old_value),float(new_value),0.32)
		count.tween_callback(func() -> void:
			if stat_key == old_key and phase == Phase.SHOW_RESULT: _xp_lbl.text = target_text)
	var target := _xp_bar.value
	_xp_bar.value = 0 if leveled else before
	_xp_anim = create_tween()
	_xp_anim.tween_property(_xp_bar,"value",target,0.23).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _drill_shown() -> bool:
	return place == "FIELD" and _player.is_pitcher()


func _show_result(text: String, col: Color) -> void:
	_result_lbl.text = text
	_result_lbl.add_theme_color_override("font_color", col)

# 실전 과제는 경기 판정을 그대로 읽는다. 별도의 안타·홈런 추첨은 하지 않는다.
const TASKS := {
	"tunnel": ["피치 터널", "movement", "변화", "두 구종을 비슷하게 출발"],
	"duel": ["타자 속이기", "stuff", "구위", "헛스윙 또는 볼에 스윙 유도"],
	"escape": ["위기 탈출", "control", "제구", "2사 만루 · 아웃으로 탈출"],
	"direction": ["방향 타격", "contact", "컨택", "좌우로 번갈아 보내기"],
	"derby": ["홈런 더비", "power", "파워", "10구 동안 담장 넘기기"],
	"gap": ["갭 히팅", "contact", "컨택", "좌중간·우중간 12~32°"],
	"eye": ["선구안", "eye", "선구", "볼은 참고 스트라이크 치기"],
	"situation": ["상황 타격", "contact", "컨택", "무사 2루 · 우측 땅볼 또는 안타"],
	"research": ["개인 구종 연구", "movement", "변화", "헛스윙·약한 타구·코너 공략"]
}
var _task := ""
var _research: PitchTypeData
var _combo := 0
var _points := 0
var _longest := 0
var _best_combo := 0
var _total_distance := 0
var _base_growth := 0.0
var _last_path: Dictionary = {}


func _challenge_menu() -> void:
	_task = ""
	place = "TASK"
	stat_key = ""
	_clear_cards(3)
	var modes := ["tunnel", "duel", "escape"] if _player.is_pitcher() else ["direction", "gap", "derby", "eye", "situation"]
	for mode: String in modes:
		var task: Array = TASKS[mode]
		var best: int = _mgr.state.progress.get("records", {}).get(mode, 0)
		_add_card("%s\n%s  ·  최고 %d점" % [task[0], task[2], best], Color("754320") if mode in ["derby", "escape"] else (Color("374e87") if mode in ["direction", "tunnel"] else Color("165c78")), _launch_task.bind(mode))
	_refresh_status()
	_title_lbl.text = "실전 챌린지  ·  투구당 기력 3"


func _launch_task(mode: String) -> void:
	if _player.is_injured() or (mode != "research" and int(_player.get(TASKS[mode][1])) >= 99):
		_title_lbl.text = "부상 회복 후 도전할 수 있어요" if _player.is_injured() else "이미 최고 능력치입니다"
		return
	_task = mode
	place = "TASK"
	_drill = 0
	_combo = 0
	_best_combo = 0
	_points = 0
	_longest = 0
	_total_distance = 0
	_base_growth = 0.0
	_last_path = {}
	if mode == "duel":
		_show_teammates()
		_title_lbl.text = "타자 속이기  ·  상대 선택"
		_bonus_lbl.text = "구위 훈련  ·  기력 3"
		return
	start_training(TASKS[mode][1], TASKS[mode][2])


func _research_menu() -> void:
	_task = ""
	place = "LAB"
	stat_key = ""
	_clear_cards(3)
	for pt: PitchTypeData in _player.pitch_repertoire:
		var rec := PitchLessons.research_record(_mgr.state, pt.category)
		var label := "전수 완료 +10%" if rec.get("trained", false) else "개인 연구"
		if rec.has("signature"):
			label = "★ " + String(rec.signature)
		_add_card("%s  %d\n%s" % [pt.display_name, pt.grade, label], Color("443977"), _research_detail.bind(pt))
	_refresh_status()
	_title_lbl.text = "개인 구종 연구  ·  보유 구종"
	_bonus_lbl.text = "훈련권 미사용"


func _research_detail(pt: PitchTypeData) -> void:
	_research = pt
	place = "DETAIL"
	stat_key = ""
	_clear_cards(2)
	var rec := PitchLessons.research_record(_mgr.state, pt.category)
	var xp := float(_mgr.state.progress.get("pitch_xp", {}).get(str(int(pt.category)), 0.0))
	if pt.grade < 99:
		_add_card("연구 시작\n5구 · 다음 +1까지 %d%%" % floori(xp * 100), Color("116a73"), _launch_task.bind("research"))
	else:
		_add_card("★ 시그니처 이름\n%s" % rec.get("signature", "최대 두 구종"), Color("995829"), _name_pitch)
	if pt.grade >= 85:
		for kind: String in ["fast", "break", "sharp", ""]:
			var title: String = {"fast":"고속형\n+4 km/h · 변화 감소", "break":"변화형\n변화 강화 · -3 km/h", "sharp":"예리한 변화\n늦은 변화 · 제구 감소", "":"기본형\n특화 해제"}[kind]
			var chosen: bool = rec.get("type", "") == kind
			_add_card(("✓ " if chosen else "") + title, Color("886119") if chosen else Color("29456b"), _specialize.bind(kind))
	_refresh_status()
	var whiffs := roundi(100.0 * int(rec.get("misses", 0)) / maxi(1, int(rec.get("swings", 0))))
	_bonus_lbl.text = "직접 경기  %d구  ·  %dK  ·  헛스윙 %d%%" % [int(rec.get("pitches", 0)), int(rec.get("ks", 0)), whiffs]
	_title_lbl.text = "%s  %d  ·  %s" % [pt.display_name, pt.grade, "특화 선택" if pt.grade >= 85 else "85 특화  /  99 시그니처"]


func _specialize(kind: String) -> void:
	var rec := PitchLessons.research_record(_mgr.state, _research.category)
	rec["type"] = kind
	GameSession.autosave_career()
	_research_detail(_research)


func _name_pitch() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "시그니처 구종 이름"
	var input := LineEdit.new()
	input.max_length = 10
	input.placeholder_text = "최대 10자"
	input.custom_minimum_size = Vector2(460, 72)
	input.add_theme_font_size_override("font_size", 26)
	dialog.add_child(input)
	dialog.get_ok_button().custom_minimum_size = Vector2(180, 64)
	dialog.confirmed.connect(func() -> void:
		if PitchLessons.sign_pitch(_mgr.state, _research, input.text):
			GameSession.autosave_career()
			_research_detail(_research)
		else:
			_title_lbl.text = "이름을 입력하세요  ·  시그니처는 최대 2개")
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
	input.grab_focus()


func _task_hint() -> void:
	var goal: String = TASKS[_task][3]
	if _task == "direction":
		goal = "좌측으로 보내기 ↙" if _attempts % 2 == 0 else "우측으로 보내기 ↘"
	if _task == "tunnel":
		goal = "첫 구종 선택" if _attempts % 2 == 0 else "다른 구종으로 궤적 겹치기"
	if _task == "research":
		goal = _research.display_name + " · " + _research_goal()
	_mission.text = "%s  %d/%d\n%s\n성공 %d  ·  콤보 %d" % [TASKS[_task][0], _attempts, _task_size(), goal, _successes, _combo]


func _task_size() -> int:
	return 10 if _task == "derby" else (6 if _task == "tunnel" else 5)


func _task_result(info: Dictionary) -> void:
	var hit: Dictionary = info.get("hit", {})
	var play: Dictionary = info.get("play", {})
	var fair: bool = hit.get("outcome", "") == "IN_PLAY"
	var miss: bool = hit.get("outcome", "") == "SWINGING_STRIKE"
	var strike: bool = info.pitch.is_strike
	var angle := float(hit.get("spray_angle_deg", 0))
	var launch := float(hit.get("launch_angle_deg", 0))
	var dist := roundi(float(play.get("distance_m", 0)))
	var result: String = play.get("result_code", "")
	var quality := 0.15
	var success := false
	var detail := ""
	match _task:
		"tunnel":
			_bullpen.hud.root_control.get_node("TunnelPaths").queue_redraw()
			if _attempts % 2 == 0:
				_last_path = info.pitch
				quality = 0.5 * float(info.acc)
				detail = "첫 공  " + String(info.pitch.pitch_name)
			else:
				quality = PitchAndBatPhysics.tunnel_score(_last_path, info.pitch)
				success = quality >= 0.60
				detail = "%d점 · %d㎝" % [roundi(100 * quality), roundi((_last_path.plate_world as Vector3).distance_to(info.pitch.plate_world) * 100)]
		"duel":
			success = miss or (not strike and info.get("swing", false))
		"research":
			var spot: Vector2 = info.pitch.actual_zone_norm
			var weak := fair and (float(hit.exit_velocity_kmh) < 120.0 or launch < 0)
			var family: String = PitchTypeData.TABLE[_research.category][7]
			var corner: bool = strike and not info.get("swing", false) and spot.length() > 0.6
			match family:
				"sinker":
					success = fair and launch < 5 or miss
				"cutter":
					success = weak or miss
				"split", "slider":
					success = miss or (not strike and info.get("swing", false))
				"change":
					success = miss or float(info.get("timing", 0.0)) < -0.07
				"curve":
					success = miss or (strike and not info.get("swing", false))
				_:
					success = miss or corner
			quality = 1.0 if success else (0.45 if strike else 0.1)
		"escape":
			success = info.get("escaped", false) or miss or (strike and not info.get("swing", false))
		"direction":
			success = fair and angle * (-1 if _attempts % 2 == 0 else 1) >= 8.0
		"gap":
			success = fair and absf(angle) >= 12 and absf(angle) <= 32 and dist >= 55
		"derby":
			success = result == "HOME_RUN"
			_longest = maxi(_longest, dist)
			_total_distance += dist
			detail = "%dm · 최장 %dm" % [dist, _longest]
		"eye":
			success = (strike and fair) or (not strike and not info.get("swing", false))
		"situation":
			success = fair and ((angle >= 8 and launch < 8) or result in ["SINGLE","DOUBLE","TRIPLE","HOME_RUN"])
	if _task not in ["tunnel", "research"]:
		quality = 1.0 if success else (0.45 if fair and not _player.is_pitcher() else 0.15)
	var multiplier := TECH_GROWTH if _player.is_pitcher() else CAGE_GROWTH
	if _task == "research":
		var gain := PitchLessons.research_pitch(_mgr.state, _research, quality)
		detail = "가치 +%.3f" % gain
	else:
		var res := _mgr.train_rep(stat_key, quality, "FIELD", multiplier)
		if not res.ok:
			_bullpen._state_timer = RESULT_HOLD_SEC
			_show_result(res.reason, UiThemeHelper.COL_GOLD)
			return
		_base_growth += lerpf(0.2, 2.1, quality) * multiplier
	_attempts += 1
	_successes += int(success)
	if _task != "tunnel" or _attempts % 2 == 0:
		_combo = _combo + 1 if success else 0
		_best_combo = maxi(_best_combo, _combo)
		_points += roundi(quality * 100)
	_timer = RESULT_HOLD_SEC
	phase = Phase.SHOW_RESULT
	_bullpen.challenge_done = _is_exhausted() or _player.is_injured()
	_refresh_status()
	_task_hint()
	if _attempts == _task_size() or (_task == "research" and _research.grade == 99):
		_bullpen.challenge_done = true
		var score := mini(100, roundi(float(_points) / (3 if _task == "tunnel" else _attempts)) + maxi(0, _best_combo - 1) * 2)
		var rank := "SS" if score >= 95 else ("S" if score >= 85 else ("A" if score >= 75 else ("B" if score >= 60 else ("C" if score >= 40 else "D"))))
		var records: Dictionary = _mgr.state.progress.get("records", {})
		var best := score > int(records.get(_task, 0))
		records[_task] = maxi(score, int(records.get(_task, 0)))
		_mgr.state.progress["records"] = records
		if _task != "research" and _successes >= 2:
			var rate: float = {"SS":0.25,"S":0.18,"A":0.12,"B":0.07,"C":0.03,"D":0.0}[rank]
			_mgr._gain_training_xp(stat_key, _base_growth * rate)
		_mission.text = "%s  %d점  %s\n성공 %d  ·  최대 콤보 %d" % [rank, score, "최고 기록!" if best else "", _successes, _best_combo]
		detail = "최장 %dm · 총 %dm" % [_longest, _total_distance] if _task == "derby" else "도전 완료"
		_timer = 2.0
		GameSession.autosave_career()
	_show_result(detail if detail else ("성공!" if success else "다시 도전"), UiThemeHelper.COL_GOLD if success else UiThemeHelper.COL_CYAN)
	if _player.is_pitcher() and _bullpen.pitch_drill:
		_bullpen._state_timer = _timer


func _research_goal() -> String:
	match PitchTypeData.TABLE[_research.category][7]:
		"sinker": return "땅볼 / 헛스윙"
		"cutter": return "약타 / 헛스윙"
		"split", "slider": return "유인구 / 헛스윙"
		"change": return "조기 스윙 / 헛스윙"
		"curve": return "루킹 / 헛스윙"
	return "코너 루킹 / 헛스윙"


func _draw_tunnel(chart: Control) -> void:
	if _last_path.is_empty():
		return
	chart.draw_style_box(_bar_box(Color("0b192deb")), Rect2(Vector2.ZERO, chart.size))
	chart.draw_string(GameConfig.display_font, Vector2(12, 24), "옆에서 본 궤적  ·  목표 60점", HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
	var paths := [_last_path]
	if _attempts % 2 == 0:
		paths.append(_pitch_info)
	var origin: Vector3 = _last_path.release_world
	for i in paths.size():
		var line := PackedVector2Array()
		for step in 33:
			var u := step / 32.0
			var point := PitchAndBatPhysics.sample_pitch_position(paths[i], u)
			line.append(Vector2(14 + u * 264, clampf(48 + (origin.y - point.y) * 36, 33, 109)))
		var ink := Color.WHITE if i == 0 else UiThemeHelper.COL_CYAN
		chart.draw_polyline(line, ink, 3, true)
		chart.draw_circle(line[-1], 4.0, ink)

var _settings := {"speed":140,"zone":0,"wait":1.8,"real":false}
var _options := [0,10,0,0,0,1]
var _report := {}

func _lab_option(title: String, items: Array, index: int) -> void:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_child(col)
	var label := _make_label(22, UiThemeHelper.B_INK)
	label.add_theme_stylebox_override("normal",UiThemeHelper.panel_box(UiThemeHelper.ICE,UiThemeHelper.B_INK,4,12,3))
	label.text = title
	col.add_child(label)
	var menu := OptionButton.new()
	col.add_child(menu)
	menu.custom_minimum_size.y = 58
	menu.add_theme_font_size_override("font_size",23)
	menu.get_popup().add_theme_font_size_override("font_size",23)
	menu.get_popup().add_theme_constant_override("v_separation",22)
	menu.get_popup().max_size.y = 440
	for item in items: menu.add_item(str(item))
	menu.select(_options[index])
	menu.item_selected.connect(func(i: int) -> void: _options[index] = i)


func _next_arm() -> PlayerData:
	var lg := _mgr.state.league
	for g: Dictionary in lg.schedule:
		if g.played or g.day < lg.current_day or _player.team_id not in [g.home,g.away]: continue
		var tid: String = g.away if g.home == _player.team_id else g.home
		return LineupBuilder.pick_starting_pitcher(lg,tid,RosterRules.get_active_roster(lg,tid),false)
	return null


func _lab_menu() -> void:
	place = "LAB"
	stat_key = ""
	_clear_cards(3)
	_refresh_status()
	var pitches := []
	for cat in PitchTypeData.PitchCategory.values():
		pitches.append(PitchTypeData.name_of(cat))
	pitches.append_array(["직구 + 슬라이더","변화구 혼합","전 구종 혼합"])
	_lab_option("구종",pitches,0)
	var speeds := []
	for speed in range(90,171,5): speeds.append("%d km/h" % speed)
	_lab_option("고정 구속",speeds,1)
	_lab_option("도착 위치",["가운데","왼쪽 위","오른쪽 아래","존 안 무작위","실전 볼 배합"],2)
	_lab_option("던지는 손",["우투","좌투"],3)
	_lab_option("투구폼",["오버핸드","스리쿼터","사이드암","언더핸드","노와인드업"],4)
	_lab_option("다음 투구까지",["빠르게  0.8초","보통  1.8초","천천히  3초"],5)
	for i in 3:
		var start := UiThemeHelper.make_big_button(["입문  110","강속구  160","선구안  혼합"][i],Color("34496a"),Vector2(0,56),21)
		_cards.add_child(start)
		start.pressed.connect(func() -> void:
			_options = [[0,4,0,0,0,2],[0,14,3,0,0,1],[20,9,4,1,1,1]][i].duplicate()
			_lab_menu())
	var next := _next_arm()
	for i in 3:
		var txt: String = ["설정대로 시작","팀 투수 선택","예상 선발  "+next.display_name if next else "예정 경기 없음"][i]
		var b := UiThemeHelper.make_big_button(txt,UiThemeHelper.COBALT if i==0 else UiThemeHelper.B_CARD,Vector2(0,72),23)
		b.disabled = i == 2 and next == null
		_cards.add_child(b)
		b.pressed.connect(func() -> void:
			if i == 1:
				place = "PITCHERS"
				_candidates = _mgr.state.league.get_team_players(_player.team_id).filter(func(p: PlayerData) -> bool: return p.is_pitcher())
				_show_player_picker(null)
			else: _launch_lab(next if i==2 else null))
	var note := _make_label(18)
	note.text = "선수 선택 시 실제 구종·구속·폼 적용"
	_cards.add_child(note)


func _launch_lab(real: PlayerData) -> void:
	place = "LAB"
	var arm: PlayerData = real.duplicate(true) if real else _opponent.duplicate(true)
	_settings = {"speed":0 if real else _options[1]*5+90,"zone":4 if real else _options[2],"wait":[0.8,1.8,3.0][_options[5]],"real":real != null}
	if not real:
		arm.throws = _options[3] as PlayerData.Handedness
		arm.pitching_form = _options[4] as PlayerData.PitchingForm
		arm.pitch_repertoire.clear()
		var cats: Array = [_options[0]]
		match int(_options[0]):
			20: cats = [0,2]
			21: cats = [2,3,4,5,9]
			22: cats = PitchTypeData.PitchCategory.values()
		for cat in cats: arm.pitch_repertoire.append(PitchTypeData.create_preset(cat))
	_open_match(arm,_player)


func _record_rep(info: Dictionary) -> void:
	var p: Dictionary = info.pitch
	var k := str(p.pitch_name)
	var r: Dictionary = _report.get(k,{"n":0,"swings":0,"miss":0,"solid":0,"strike":0,"low":999.0,"high":0.0,"late":0,"early":0,"breaks":0.0})
	r.n += 1
	r.low = minf(r.low,p.speed_kmh)
	r.high = maxf(r.high,p.speed_kmh)
	r.strike += int(p.is_strike)
	r.breaks += ((p.break_norm as Vector2)*Vector2(GameConfig.STRIKE_ZONE_HALF_WIDTH_M,PitchAndBatPhysics.zone_half_h)).length()*100
	r.error = float(r.get("error",0)) + (((p.actual_zone_norm as Vector2)-(info.target as Vector2))*Vector2(GameConfig.STRIKE_ZONE_HALF_WIDTH_M,PitchAndBatPhysics.zone_half_h)).length()*100
	var timing := float(info.get("timing",0))
	if info.get("swing",false):
		r.swings += 1
		r.miss += int(info.get("outcome","SWINGING_STRIKE")=="SWINGING_STRIKE")
		r.solid += int(info.get("hit",{}).get("hit_quality","") in ["PERFECT","BARREL","SOLID"])
		r.early += int(timing < -0.05)
		r.late += int(timing > 0.05)
	_report[k] = r
	if place == "LAB":
		var result := "스트라이크" if p.is_strike else "볼"
		if info.get("swing",false):
			var hit: Dictionary = info.get("hit",{})
			result = {"WHIFF":"헛스윙","FOUL":"파울","PERFECT":"정타","BARREL":"강한 정타","SOLID":"정타","WEAK":"빗맞음","BUNT":"번트"}.get(hit.get("hit_quality",""),"헛스윙")
			if not info.has("timing"):
				r.early += 1
				result += "  ·  너무 빠름"
			if info.has("timing"):
				result += "  ·  %s" % ("빠름" if timing < -0.05 else ("늦음" if timing > 0.05 else "좋음"))
			if info.get("aimed",false):
				var dy: float = info.aim.y - p.actual_zone_norm.y
				result += "  ·  " + ("공 위" if dy > 0.15 else ("공 아래" if dy < -0.15 else "중심 높이"))
		_bullpen.hud.show_banner("%s %.0f   %s" % [k,p.speed_kmh,result],Color("ffdc58"),1.2)


func _report_popup() -> void:
	var dlg := AcceptDialog.new()
	_practice_report = dlg
	add_child(dlg)
	dlg.title = "이번 연습 기록   ·   구속 km/h"
	dlg.ok_button_text = "설정으로"
	dlg.get_ok_button().custom_minimum_size = Vector2(180,52)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	var list := ItemList.new()
	list.add_theme_stylebox_override("panel",_bar_box(Color("102036")))
	list.add_theme_color_override("font_color",Color("edf6ff"))
	list.add_theme_font_size_override("font_size",20)
	list.add_theme_constant_override("v_separation",14)
	dlg.add_child(list)
	for k: String in _report:
		var r: Dictionary = _report[k]
		var speeds := "%.0f~%.0f" % [r.low,r.high] if roundi(r.low)!=roundi(r.high) else "%.0f" % r.low
		var line := "%s  %s  ·  %d구  스윙 %d  정타 %d  헛스윙 %d" % [k,speeds,r.n,r.swings,r.solid,r.miss]
		if _player.is_pitcher():
			line += "  ·  스트라이크 %d%%  오차 %.0fcm  직구 대비 %.0fcm" % [roundi(100.0*r.strike/r.n),r.error/r.n,r.breaks/r.n]
		else:
			line += "  ·  빠름 %d  늦음 %d" % [r.early,r.late]
		list.add_item(line)
		if r.late > r.early and not _player.is_pitcher(): list.add_item("  → 구속을 5km/h 낮추고 타이밍을 앞당겨 보세요.")
		elif r.early > r.late and not _player.is_pitcher(): list.add_item("  → 공이 더 들어올 때까지 기다려 보세요.")
		elif _player.is_pitcher() and r.strike*2 < r.n: list.add_item("  → 코너보다 한 칸 안쪽을 겨냥해 보세요.")
	dlg.popup_centered_clamped(Vector2i(940,mini(480,135+list.item_count*46)),0.94)
