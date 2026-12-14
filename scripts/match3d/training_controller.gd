class_name TrainingController
extends Node3D
## 커리어 훈련 화면: 장소(불펜·배팅 케이지 / 헬스장) → 능력치 하나 선택 → 반복 훈련.
## 투수는 "구종" 장소에서 동료에게 구종을 배운다(규칙은 PitchLessons).
## 매 동작의 정확도를 CareerManager.train_rep에 넘겨 고른 능력치만 올린다.

enum Phase { IDLE, WINDUP, FLIGHT, SHOW_RESULT }

const CAREER_SCENE: String = "res://scenes/ui/career_dashboard_scene.tscn"
const RESULT_HOLD_SEC: float = 0.6

var place: String = "" # FIELD / GYM / PITCH(구종 배우기) / 빈 문자열 = 선택 전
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
var _mentor_list_open: bool = false

var _stadium: Node3D = null
var _gym: Node3D = null
var _barbell: Node3D = null
var _lift: float = 0.0 # 0 = 바닥, 1 = 머리 위
var _pitcher_slot: CharacterVisualSlot = null
var _batter_slot: CharacterVisualSlot = null
var _catcher_slot: CharacterVisualSlot = null
var _gym_slot: CharacterVisualSlot = null
var _mentor_slot: CharacterVisualSlot = null
var _camera_rig: MatchCameraRig = null
var _ball: FieldTracker3D = null

var _root: Control = null
var _title_lbl: Label = null
var _xp_bar: ProgressBar = null
var _bonus_lbl: Label = null
var _energy_lbl: Label = null
var _select_bg: TextureRect = null
var _cards: GridContainer = null
var _card_scroll: ScrollContainer = null
var _train_ui: Control = null
var _zone: StrikeZoneWidget = null
var _gauge: PitchReleaseGauge = null
var _action_btn: Button = null
var _result_lbl: Label = null
var _event_dialog: EventPopupDialog = null


func _ready() -> void:
	_rng.randomize()
	_mgr = GameSession.ensure_career_manager()
	_player = _mgr.state.player
	if _player == null:
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(CAREER_SCENE)
		return
	_build_world()
	_build_ui()
	show_places()


# =====================================================================
# 화면 구성
# =====================================================================

func _build_world() -> void:
	Match3DController.build_environment(self)
	_stadium = Match3DController.STADIUM_SLOT_SCENE.instantiate() as Node3D
	add_child(_stadium)
	_camera_rig = MatchCameraRig.new()
	add_child(_camera_rig)
	_ball = FieldTracker3D.new()
	add_child(_ball)
	_ball.set_tracking_visible(false)
	_ball.hide_ball()

	var team: TeamData = _mgr.state.league.get_team(_player.team_id)
	var main_col: Color = team.primary_color if team != null else Color(0.16, 0.34, 0.66)
	var sub_col: Color = team.secondary_color if team != null else Color.WHITE
	_opponent = PlayerData.create_sample_pitcher("배팅볼 투수")
	_opponent.velocity = 60
	_opponent.movement = 55
	var thrower: PlayerData = _player if _player.is_pitcher() else _opponent

	_pitcher_slot = _add_character(CharacterVisualSlot.CharacterRole.PITCHER, thrower, main_col, sub_col)
	_pitcher_slot.position = Vector3(0.0, 0.25, -GameConfig.MOUND_DISTANCE_M)
	_catcher_slot = _add_character(CharacterVisualSlot.CharacterRole.CATCHER, thrower, main_col, sub_col)
	_catcher_slot.position = Vector3(0.0, 0.0, 1.48)
	_catcher_slot.rotation_degrees.y = 180.0
	if not _player.is_pitcher():
		var left: bool = _player.bats == PlayerData.Handedness.LEFT
		_batter_slot = _add_character(CharacterVisualSlot.CharacterRole.BATTER, _player, main_col, sub_col)
		_batter_slot.position = Vector3(1.2 if left else -1.2, 0.0, 0.15)
		_batter_slot.rotation_degrees.y = -90.0 if left else 90.0
	_mentor_slot = _add_character(CharacterVisualSlot.CharacterRole.PITCHER, thrower, main_col, sub_col)
	_mentor_slot.position = Vector3(2.1, 0.0, -17.6)
	_mentor_slot.rotation_degrees.y = -100.0
	_build_gym(main_col, sub_col)


func _add_character(char_role: CharacterVisualSlot.CharacterRole, p: PlayerData, main_col: Color, sub_col: Color) -> CharacterVisualSlot:
	var slot: CharacterVisualSlot = Match3DController.CHARACTER_SLOT_SCENE.instantiate() as CharacterVisualSlot
	add_child(slot)
	var is_left: bool = (p.bats if char_role == CharacterVisualSlot.CharacterRole.BATTER else p.throws) == PlayerData.Handedness.LEFT
	slot.configure(char_role, main_col, sub_col, is_left, (absi(p.player_id.hash()) % 69) + 1, p.pitching_form, p.batting_form)
	if char_role != CharacterVisualSlot.CharacterRole.CATCHER:
		slot.fit_body(p)
	return slot


func _build_gym(main_col: Color, sub_col: Color) -> void:
	_gym = Node3D.new()
	add_child(_gym)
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
	_gym_slot.scale = Vector3.ONE # 바벨 높이에 맞춘 기본 체형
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

	var page: VBoxContainer = VBoxContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_theme_constant_override("separation", 24)
	_root.add_child(page)
	MobileSafeAreaHelper.apply_safe_margins(page, 24.0, 24.0, 18.0, 24.0)
	_root.add_child(_train_ui)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 20)
	page.add_child(bar)
	var back: Button = UiThemeHelper.make_big_button("뒤로", Color(0.22, 0.28, 0.38, 0.96), Vector2(120.0, 72.0), 24)
	back.pressed.connect(_on_back)
	bar.add_child(back)
	_title_lbl = _make_label(30)
	bar.add_child(_title_lbl)
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.custom_minimum_size = Vector2(0.0, 22.0)
	_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_xp_bar.add_theme_stylebox_override("background", _bar_box(Color(0.04, 0.07, 0.12, 0.85)))
	_xp_bar.add_theme_stylebox_override("fill", _bar_box(UiThemeHelper.COL_GOLD))
	bar.add_child(_xp_bar)
	_bonus_lbl = _make_label(22, UiThemeHelper.COL_GOLD)
	bar.add_child(_bonus_lbl)
	_energy_lbl = _make_label(26, UiThemeHelper.COL_EMERALD)
	bar.add_child(_energy_lbl)

	_card_scroll = ScrollContainer.new()
	_card_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(_card_scroll)
	_cards = GridContainer.new()
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("h_separation", 20)
	_cards.add_theme_constant_override("v_separation", 20)
	_card_scroll.add_child(_cards)

	_zone = StrikeZoneWidget.new()
	_zone.set_anchors_preset(Control.PRESET_CENTER)
	_train_ui.add_child(_zone)
	_zone.swing_tapped.connect(_on_swing_tapped)

	_gauge = PitchReleaseGauge.new()
	_gauge.set_anchors_preset(Control.PRESET_CENTER)
	_train_ui.add_child(_gauge)
	_gauge.release_completed.connect(_on_gauge_released)

	_result_lbl = _make_label(34, UiThemeHelper.COL_GOLD)
	_result_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.08))
	_result_lbl.add_theme_constant_override("outline_size", 12)
	_result_lbl.anchor_top = 0.42
	_result_lbl.anchor_bottom = 0.42
	_result_lbl.offset_left = 48.0
	_result_lbl.offset_right = 440.0
	_train_ui.add_child(_result_lbl)

	_action_btn = UiThemeHelper.make_big_button("", Color(0.78, 0.22, 0.18, 0.95), Vector2(180.0, 180.0), 32)
	for st: String in ["normal", "hover", "pressed"]:
		(_action_btn.get_theme_stylebox(st) as StyleBoxFlat).set_corner_radius_all(90)
	_action_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_action_btn.offset_left = -228.0
	_action_btn.offset_right = -48.0
	_action_btn.offset_top = -224.0
	_action_btn.offset_bottom = -44.0
	_action_btn.button_down.connect(_on_action_down)
	_train_ui.add_child(_action_btn)

	_event_dialog = EventPopupDialog.new()
	_event_dialog.choice_resolved.connect(func(_eid: String, summary: String) -> void:
		_mgr.state.add_log("[시나리오] " + summary)
		_refresh_status()
	)
	add_child(_event_dialog)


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
	var b: Button = UiThemeHelper.make_big_button(text, col, Vector2(160.0, 170.0))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.mouse_filter = Control.MOUSE_FILTER_PASS # 카드 위에서도 손가락으로 목록을 밀 수 있게
	b.pressed.connect(on_press)
	_cards.add_child(b)


# =====================================================================
# 장소 → 능력치 → 훈련 흐름
# =====================================================================

func show_places() -> void:
	place = ""
	stat_key = ""
	_clear_cards(3)
	_add_card("불펜" if _player.is_pitcher() else "배팅 케이지", Color(0.14, 0.44, 0.74, 0.96), show_stats.bind("FIELD"))
	if _player.is_pitcher():
		_add_card("구종 배우기", Color(0.46, 0.28, 0.66, 0.96), show_pitches)
	_add_card("헬스장", Color(0.74, 0.38, 0.14, 0.96), show_stats.bind("GYM"))
	_refresh_status()


func show_stats(new_place: String) -> void:
	place = new_place
	stat_key = ""
	_clear_cards(CareerManager.get_training_stats(_player.is_pitcher(), place).size())
	var col: Color = Color(0.14, 0.44, 0.74, 0.96) if place == "FIELD" else Color(0.74, 0.38, 0.14, 0.96)
	for pair: Array in CareerManager.get_training_stats(_player.is_pitcher(), place):
		_add_card("%s\n%d" % [pair[0], int(_player.get(String(pair[1])))], col, start_training.bind(String(pair[1]), String(pair[0])))
	_refresh_status()


func show_pitches() -> void:
	place = "PITCH"
	stat_key = ""
	_mentor_list_open = false
	_clear_cards(4)
	for cat: PitchTypeData.PitchCategory in PitchLessons.ALL_PITCHES:
		var grade: int = PitchLessons.own_grade(_mgr.state, cat)
		var text: String = PitchTypeData.create_preset(cat).display_name.get_slice("/", 0)
		text += "\n%s %d" % [PitchLessons.grade_letter(grade), grade] if grade > 0 else "\n미습득"
		var col: Color = Color(0.46, 0.28, 0.66, 0.96) if grade > 0 else Color(0.24, 0.26, 0.36, 0.96)
		if PitchLessons.is_learning(_mgr.state, cat):
			text += "\n배우는 중"
		_add_card(text, col, show_mentors.bind(cat))
	_refresh_status()


## 이 구종을 가르쳐 줄 수 있는 동료 목록. 오늘 시간이 되는 동료만 누를 수 있다.
func show_mentors(cat: PitchTypeData.PitchCategory) -> void:
	place = "PITCH"
	_lesson_cat = cat
	stat_key = ""
	_mentor_list_open = true
	_clear_cards(4)
	var mentors: Array[PlayerData] = PitchLessons.get_mentors(_mgr.state, cat)
	# 오늘 가능한 동료를 먼저 보여준다 (같은 날이면 가치가 높은 순 유지)
	for wait: int in range(PitchLessons.MENTOR_CYCLE_DAYS):
		for m: PlayerData in mentors:
			if PitchLessons.days_until_free(_mgr.state, m) == wait:
				var grade: int = PitchLessons.find_pitch(m, cat).grade
				_add_card("%s\n%s %d\n%s" % [m.display_name, PitchLessons.grade_letter(grade), grade, "오늘" if wait == 0 else "%d일 뒤" % wait],
					Color(0.46, 0.28, 0.66, 0.96), start_lesson.bind(m))
				(_cards.get_child(-1) as Button).disabled = wait > 0
	if _cards.get_child_count() > 0 and (_cards.get_child(0) as Button).disabled:
		_add_card("하루 쉬기", Color(0.16, 0.54, 0.38, 0.96), _rest_one_day) # 오늘 되는 동료가 없을 때
	if _cards.get_child_count() == 0:
		_add_card("가르쳐 줄\n동료가 없어요", Color(0.24, 0.26, 0.36, 0.96), show_pitches)
	if PitchLessons.is_learning(_mgr.state, cat):
		_add_card("그만 배우기", Color(0.50, 0.22, 0.22, 0.96), func() -> void:
			PitchLessons.stop_lesson(_mgr.state, cat)
			show_pitches()
		)
	_refresh_status()


func start_lesson(mentor: PlayerData) -> void:
	_mentor = mentor
	_lesson_throws = 0
	_lesson_hits = 0
	PitchLessons.start_lesson(_mgr.state, _lesson_cat, mentor)
	start_training("PITCH", "")


func _clear_cards(columns: int = 1) -> void:
	_cards.columns = columns
	for c: Node in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()


func start_training(key: String, label: String) -> void:
	stat_key = key
	stat_label = label
	phase = Phase.IDLE
	_clear_cards()
	_result_lbl.text = ""
	_zone.clear_markers()
	_ball.hide_ball()

	var gym: bool = place == "GYM"
	var pitching: bool = not gym and _player.is_pitcher()
	_stadium.visible = not gym
	_pitcher_slot.visible = not gym
	_catcher_slot.visible = pitching
	_mentor_slot.visible = place == "PITCH"
	if _batter_slot != null:
		_batter_slot.visible = not gym
	_gym.visible = gym
	_zone.visible = not gym
	_gauge.visible = gym or pitching
	_set_centered(_gauge, Vector2(105.0, 46.0), 230.0 if gym else -150.0)
	_gauge.set_expected_speed(0.0 if gym else _player.get_max_velocity_kmh() + PitchAndBatPhysics.form_velocity_bonus(_player.pitching_form))
	if gym:
		_camera_rig.set_fixed_view(Vector3(1.6, 1.7, 5.0), Vector3(0.0, 0.95, 0.0), 42.0)
		_lift = 0.0
		_set_lift(0.0)
	elif pitching:
		_camera_rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
		_zone.set_mode(StrikeZoneWidget.ZoneMode.PITCHING)
		_zone.set_command_radius(PitchAndBatPhysics.get_command_radius_norm(_player))
		_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE # 목표는 포수 미트가 정한다
		_set_centered(_zone, Vector2(105.0, 125.0), 19.0)
		_pick_target()
	else:
		_camera_rig.set_camera_mode(MatchCameraRig.CameraMode.BATTER_VIEW, 0.0)
		_zone.set_mode(StrikeZoneWidget.ZoneMode.BATTING)
		_zone.set_pci(Vector2.ZERO, PitchAndBatPhysics.get_pci_radius_norm(_player, _swing_mode()))
		_set_centered(_zone, Vector2(160.0, 192.0), 30.0)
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
	_energy_lbl.text = "기력 %d" % _mgr.state.stamina_energy
	_bonus_lbl.text = "2배 %d회" % _mgr.state.training_points if _mgr.state.training_points > 0 else ""
	_xp_bar.modulate.a = 1.0 if training else 0.0 # 숨기지 않고 자리만 유지해 오른쪽 정렬을 지킨다
	if training and place == "PITCH":
		_refresh_lesson_status()
	elif training:
		_title_lbl.text = "%s %d" % [stat_label, int(_player.get(stat_key))]
		_xp_bar.value = float(_mgr.state.training_xp.get(stat_key, 0.0))
		if _is_exhausted():
			_action_btn.text = "쉬기"
		elif place == "GYM":
			_action_btn.text = "들기"
		else:
			_action_btn.text = "던지기" if _player.is_pitcher() else "투구"
	elif place == "PITCH":
		var learning: int = _mgr.state.pitch_lessons.size()
		_title_lbl.text = "%s%s" % [
			PitchTypeData.create_preset(_lesson_cat).display_name.get_slice("/", 0) if _mentor_list_open else "구종",
			"  ·  집중력 %d%%" % int(round(100.0 / learning)) if learning > 1 else "",
		]
	elif place == "GYM":
		_title_lbl.text = "헬스장"
	elif place == "FIELD":
		_title_lbl.text = "불펜" if _player.is_pitcher() else "배팅 케이지"
	else:
		_title_lbl.text = "훈련"


## 구종 훈련 중 상단: 구종과 가치, 5구 미션 진행도
func _refresh_lesson_status() -> void:
	var grade: int = PitchLessons.own_grade(_mgr.state, _lesson_cat)
	var mission: Dictionary = PitchLessons.get_mission(PitchLessons.find_pitch(_mentor, _lesson_cat).grade)
	_title_lbl.text = "%s %s   성공 %d/%d   남은 공 %d" % [
		PitchTypeData.create_preset(_lesson_cat).display_name.get_slice("/", 0),
		str(grade) if grade > 0 else "도전",
		_lesson_hits, int(mission["hits"]), PitchLessons.THROWS_PER_SESSION - _lesson_throws,
	]
	var lesson: Dictionary = _mgr.state.pitch_lessons.get(str(int(_lesson_cat)), {}) as Dictionary
	_xp_bar.value = float(lesson.get("xp", 0.0)) * 100.0
	_action_btn.text = "쉬기" if _is_exhausted() else "던지기"


func _finish_lesson_pitch(quality: float) -> void:
	_mgr.state.stamina_energy -= CareerManager.TRAIN_REP_COST
	var mentor_grade: int = PitchLessons.find_pitch(_mentor, _lesson_cat).grade
	var mission: Dictionary = PitchLessons.get_mission(mentor_grade)
	var hit: bool = quality >= float(mission["quality"])
	_lesson_throws += 1
	_lesson_hits += 1 if hit else 0
	_show_result("성공" if hit else "아쉬움", UiThemeHelper.COL_GOLD if hit else UiThemeHelper.COL_TEXT_MUTED)

	var passed: bool = _lesson_hits >= int(mission["hits"])
	if passed or _lesson_throws >= PitchLessons.THROWS_PER_SESSION:
		var res: Dictionary = PitchLessons.finish_session(_mgr.state, _lesson_cat, _mentor, passed)
		_lesson_throws = 0
		_lesson_hits = 0
		_timer = RESULT_HOLD_SEC * 2.5
		if bool(res["acquired"]):
			_show_result("구종 습득!", UiThemeHelper.COL_EMERALD)
		elif int(res["gained"]) > 0:
			_show_result("구종 가치 +%d" % int(res["gained"]), UiThemeHelper.COL_EMERALD)
		else:
			_show_result("미션 성공" if passed else "미션 실패", UiThemeHelper.COL_EMERALD if passed else Color(1.0, 0.6, 0.4))
	_refresh_status()


func _is_exhausted() -> bool:
	# 구종 미션은 남은 공을 모두 던질 체력이 있어야 시작·진행한다
	var throws: int = PitchLessons.THROWS_PER_SESSION - _lesson_throws if place == "PITCH" else 1
	return _mgr.state.stamina_energy < CareerManager.TRAIN_REP_COST * throws


func _on_back() -> void:
	if phase != Phase.IDLE:
		return
	_gauge.cancel_charge()
	if place == "PITCH" and not stat_key.is_empty():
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
		_rest_one_day()
	elif place == "GYM" or _player.is_pitcher():
		_result_lbl.text = ""
		_gauge.start_charge(PitchReleaseGauge.SPEED_HARD if stat_key == "composure" else PitchReleaseGauge.SPEED_NORMAL) # 위기: 바늘이 더 빠르다
		_action_btn.text = "지금!"
	else:
		_begin_windup()


func _on_gauge_released(accuracy: float, _grade: String) -> void:
	_release_acc = accuracy
	if place == "GYM":
		_finish_rep(accuracy)
	else:
		_begin_windup()


func _rest_one_day() -> void:
	var res: Dictionary = _mgr.advance_pro_days(1)
	if bool(res.get("season_ended", false)):
		get_tree().change_scene_to_file(CAREER_SCENE)
		return
	_show_result("하루 휴식", UiThemeHelper.COL_EMERALD)
	_refresh_status()
	if place == "PITCH":
		show_mentors(_lesson_cat) # 날이 바뀌면 동료 일정도 바뀐다
	var ev: Dictionary = res.get("triggered_event", {}) as Dictionary
	if not ev.is_empty():
		_event_dialog.present_event(ev, _mgr.state.league, _mgr.state.season_sim, _mgr.state)


func _swing_mode() -> String:
	return "POWER" if stat_key == "power" else "CONTACT"


func _pick_target() -> void:
	_zone.set_pitch_target(Vector2(_rng.randf_range(-0.8, 0.8), _rng.randf_range(-0.8, 0.8)))


func _begin_windup() -> void:
	_result_lbl.text = ""
	_zone.clear_markers()
	if _batter_slot != null:
		_batter_slot.play_idle()
	phase = Phase.WINDUP
	_timer = _pitcher_slot.get_recommended_windup_sec()
	_pitcher_slot.play_pitch_windup(_timer)


func _release_ball() -> void:
	_pitcher_slot.play_pitch_release()
	if _batter_slot != null:
		_batter_slot.play_bat_load()
	SoundManager.play("pitch_whoosh", _rng.randf_range(0.94, 1.06))
	var thrower: PlayerData = _player
	var target: Vector2 = _zone.pitch_target_norm
	var acc: float = _release_acc
	if not _player.is_pitcher():
		thrower = _opponent
		# 선구 훈련만 볼을 섞어 던진다
		var reach: float = 1.5 if stat_key == "eye" else 0.75
		target = Vector2(_rng.randf_range(-reach, reach), _rng.randf_range(-reach, reach))
		acc = 1.0
	_pitch_info = PitchAndBatPhysics.compute_pitch_trajectory(thrower, _pick_pitch(thrower), target, acc, _pitcher_slot.get_release_world_position(), _rng, _gauge.power if _player.is_pitcher() else -1.0)
	_elapsed = 0.0
	_camera_rig.play_release_fx(float(_pitch_info["speed_kmh"]))
	phase = Phase.FLIGHT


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
	if place == "GYM" and _gym.visible:
		# 힘을 주며 살짝 들썩이다가, 누르면 끝까지 들어 올리고 천천히 내린다
		var goal: float = 0.15 * _gauge._progress if _gauge.is_charging() else 0.0
		if phase == Phase.SHOW_RESULT and _timer > RESULT_HOLD_SEC * 0.35:
			goal = 1.0
		_lift = move_toward(_lift, goal, delta * 3.2)
		_set_lift(smoothstep(0.0, 1.0, _lift))
	match phase:
		Phase.WINDUP:
			_timer -= delta
			if _timer <= 0.0:
				_release_ball()
		Phase.FLIGHT:
			_process_flight(delta)
		Phase.SHOW_RESULT:
			_timer -= delta
			if _timer <= 0.0:
				phase = Phase.IDLE
				_gauge.cancel_charge() # 바늘을 처음 자리로
				if place == "GYM":
					pass
				elif _player.is_pitcher():
					_zone.clear_markers()
					_pick_target()
					if place == "PITCH" and not PitchLessons.is_learning(_mgr.state, _lesson_cat):
						show_pitches() # 동료의 구종 가치까지 다 배웠다


func _process_flight(delta: float) -> void:
	_elapsed += delta
	var flight: float = float(_pitch_info["flight_time_sec"])
	var t: float = _elapsed / flight
	var pos: Vector3 = _camera_rig.get_pitch_view_position(_pitch_info, t, _zone)
	_ball.set_ball_world_position(pos, false, delta)
	_camera_rig.fx.trail_ball(pos, _camera_rig.camera)
	if not _player.is_pitcher():
		_zone.update_live_ball(PitchAndBatPhysics.apparent_zone_norm(_pitch_info, t), t)
	if _elapsed < flight + 0.16:
		return

	_ball.hide_ball()
	SoundManager.play("mitt_pop")
	var actual: Vector2 = _pitch_info["actual_zone_norm"] as Vector2
	var is_strike: bool = bool(_pitch_info["is_strike"])
	_zone.show_pitch_result(actual, is_strike)
	if _player.is_pitcher():
		var closeness: float = clampf(1.0 - actual.distance_to(_zone.pitch_target_norm), 0.0, 1.0)
		_finish_rep((_release_acc + closeness) * 0.5)
	else:
		# 지켜본 공: 선구 훈련에서 볼을 골라내면 성공
		_finish_rep(0.95 if stat_key == "eye" and not is_strike else 0.1)


func _on_swing_tapped(aim: Vector2) -> void:
	if phase != Phase.FLIGHT:
		return
	_zone.set_pci(aim, _zone.pci_radius_norm)
	_batter_slot.play_bat_swing(_swing_mode())
	var timing: float = _elapsed - float(_pitch_info["flight_time_sec"])
	var eval: Dictionary = PitchAndBatPhysics.evaluate_swing(_player, _opponent, _pitch_info, aim, timing, _swing_mode(), _rng)
	var outcome: String = String(eval["outcome"])
	_zone.show_pitch_result(_pitch_info["actual_zone_norm"] as Vector2, bool(_pitch_info["is_strike"]))
	_ball.hide_ball()
	var quality: float = 0.1
	if outcome != "SWINGING_STRIKE":
		SoundManager.play("bat_foul" if outcome == "FOUL" else "bat_hit")
		_camera_rig.play_contact_fx(_camera_rig.get_pitch_view_position(_pitch_info, 1.0, _zone), 0.1 if outcome == "FOUL" else 0.7)
		quality = 1.0 - 0.35 * clampf(float(eval["pci_err_ratio"]), 0.0, 1.0) - 0.35 * clampf(absf(timing) / 0.22, 0.0, 1.0)
		if outcome == "FOUL":
			quality *= 0.5
	if stat_key == "eye" and not bool(_pitch_info["is_strike"]):
		quality = 0.1 # 볼에 배트가 나가면 실패
	_finish_rep(quality)


func _finish_rep(quality: float) -> void:
	phase = Phase.SHOW_RESULT
	_timer = RESULT_HOLD_SEC
	if place == "PITCH":
		_finish_lesson_pitch(quality)
		return
	var res: Dictionary = _mgr.train_rep(stat_key, quality, place)
	if not bool(res["ok"]):
		_show_result(String(res["reason"]), Color(1.0, 0.6, 0.4))
	elif bool(res["injured"]):
		_show_result("부상 5일", Color(1.0, 0.4, 0.35))
	elif not String(res["revealed"]).is_empty():
		_show_result("재능 발견\n%s" % res["revealed"], UiThemeHelper.COL_GOLD)
	elif bool(res["leveled"]):
		_show_result("%s +1" % stat_label, UiThemeHelper.COL_EMERALD)
	elif quality >= 0.8:
		_show_result("완벽", UiThemeHelper.COL_GOLD)
	elif quality >= 0.5:
		_show_result("좋음", UiThemeHelper.COL_CYAN)
	else:
		_show_result("아쉬움", UiThemeHelper.COL_TEXT_MUTED)
	_refresh_status()


func _show_result(text: String, col: Color) -> void:
	_result_lbl.text = text
	_result_lbl.add_theme_color_override("font_color", col)
