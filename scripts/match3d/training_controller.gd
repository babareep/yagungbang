class_name TrainingController
extends Node3D
## 기술 훈련·배팅 케이지·헬스장에서는 능력치를 키우고, 자유 불펜은 기록 없이 반복한다.
## 투수는 "구종" 장소에서 동료에게 구종을 배운다(규칙은 PitchLessons).
## 매 동작의 정확도를 CareerManager.train_rep에 넘겨 고른 능력치만 올린다.

enum Phase { IDLE, WINDUP, FLIGHT, SHOW_RESULT }

const CAREER_SCENE: String = "res://scenes/ui/career_dashboard_scene.tscn"
const RESULT_HOLD_SEC: float = 0.6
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
const DRILLS: Array[String] = ["미트 맞히기", "코너 공략", "구속 맞히기", "구종과 코스", "위기 탈출"]
const DRILL_GROWTH: Array[float] = [0.8, 1.0, 1.1, 1.15, 1.3] # 어려운 불펜 훈련일수록 같은 점수에 더 오른다
const DRILL_STARS: Array[String] = ["★", "★★", "★★", "★★★", "★★★"]
var _drill: int = 0
var _drill_menu: bool = false
var _attempts: int = 0
var _successes: int = 0
var _goal_speed: int = 0
var _goal_pitch: PitchTypeData
var _selected: PitchTypeData
var _mission: Label
var _pitch_choices: GridContainer
var _rival: PlayerData
var _duel_result: String = ""
var _swing_time: float = -1.0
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
var _xp_lbl: Label = null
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
var _candidates: Array[PlayerData] = []
var _index := 0
var _preview := preload("res://scripts/ui/player_carousel.gd").new()
var _name_label: Label
var _details: Label
var _choose: Button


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
	slot.configure(char_role, main_col, sub_col, is_left, p.jersey_number(), p.pitching_form, p.batting_form)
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
	_root.add_child(_train_ui) # 화면 전체를 누르는 스윙이 "뒤로" 버튼을 가리지 않도록 아래에 깐다
	_root.add_child(page)
	MobileSafeAreaHelper.apply_safe_margins(page, 24.0, 24.0, 18.0, 24.0)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 20)
	page.add_child(bar)
	var back: Button = UiThemeHelper.make_big_button("뒤로", Color(0.22, 0.28, 0.38, 0.96), Vector2(120.0, 72.0), 24)
	back.pressed.connect(_on_back)
	bar.add_child(back)
	_title_lbl = _make_label(30)
	_title_lbl.add_theme_font_override("font", GameConfig.display_font)
	bar.add_child(_title_lbl)
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.custom_minimum_size = Vector2(0.0, 36.0)
	_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_xp_bar.add_theme_stylebox_override("background", _bar_box(Color(0.04, 0.07, 0.12, 0.85)))
	_xp_bar.add_theme_stylebox_override("fill", _bar_box(UiThemeHelper.COL_GOLD))
	bar.add_child(_xp_bar)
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
	# 3D 미리보기는 선택 화면을 닫아도 재사용한다.
	_preview.hide()
	_root.add_child(_preview)
	_preview.stepped.connect(_browse_player)

	_zone = StrikeZoneWidget.new()
	_zone.set_anchors_preset(Control.PRESET_CENTER)
	_train_ui.add_child(_zone)
	_zone.swing_tapped.connect(_on_swing_tapped)
	_zone.swing_started.connect(func() -> void: _swing_time = _elapsed if phase == Phase.FLIGHT else -1.0)

	_mission = _make_label(23, Color("83ffe3"))
	_mission.position = Vector2(38, 155)
	_mission.add_theme_constant_override("outline_size", 8)
	_mission.add_theme_color_override("font_outline_color", Color("07182e"))
	_train_ui.add_child(_mission)
	_pitch_choices = GridContainer.new()
	_pitch_choices.columns = 2
	_pitch_choices.position = Vector2(38, 406)
	_train_ui.add_child(_pitch_choices)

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
	b.pressed.connect(on_press)
	_cards.add_child(b)


# =====================================================================
# 장소 → 능력치 → 훈련 흐름
# =====================================================================

func show_places() -> void:
	place = ""
	stat_key = ""
	_clear_cards(2)
	_add_card("기술 훈련" if _player.is_pitcher() else "배팅 케이지", Color(0.14, 0.44, 0.74, 0.96), show_stats.bind("FIELD"))
	_add_card("헬스장", Color(0.74, 0.38, 0.14, 0.96), show_stats.bind("GYM"))
	if _player.is_pitcher():
		_add_card("구종 배우기", Color(0.46, 0.28, 0.66, 0.96), show_pitches)
		_add_card("자유 불펜", Color("116a73"), _show_teammates)
	_refresh_status()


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
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 20)
	_cards.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 22)
	_preview.reparent(row, false)
	_preview.show()
	row.add_child(info)
	_name_label = _make_label(40, UiThemeHelper.COL_GOLD)
	_name_label.add_theme_font_override("font", GameConfig.display_font)
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(_name_label)
	_details = _make_label(26)
	_details.add_theme_constant_override("line_spacing", 12)
	info.add_child(_details)
	_choose = UiThemeHelper.make_big_button("", Color("116a73"), Vector2(300, 100), 29)
	_choose.pressed.connect(_choose_player)
	info.add_child(_choose)
	_browse_player(0)


func _browse_player(step: int) -> void:
	_index = posmod(_index + step, _candidates.size())
	var p := _candidates[_index]
	_preview.display(_candidates, _index, _mgr.state.league.get_team(p.team_id), step)
	_name_label.text = "#%d  %s    %d / %d" % [p.jersey_number(), p.display_name, _index + 1, _candidates.size()]
	var hands := {PlayerData.Handedness.LEFT: "좌", PlayerData.Handedness.RIGHT: "우", PlayerData.Handedness.SWITCH: "양"}
	_details.text = "%s   ·   %s투%s타   ·   종합 %d\n%d세    %dcm    %dkg\n\n" % [
		p.role_label(), hands[p.throws], hands[p.bats], roundi(p.overall()), p.age, p.height_cm, p.weight_kg]
	if place == "FREE":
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
	if place == "FREE":
		_start_bullpen(_candidates[_index])
	else:
		start_lesson(_candidates[_index])


func _start_bullpen(hitter: PlayerData) -> void:
	_rival = hitter
	_drill = 0
	_selected = _player.pitch_repertoire[0] if not _player.pitch_repertoire.is_empty() else _pick_pitch(_player)
	var team: TeamData = _mgr.state.league.get_team(_player.team_id)
	_set_rival_slot(team.primary_color, team.secondary_color)
	start_training("free", "자유 불펜")


func show_stats(new_place: String) -> void:
	_drill_menu = false
	_drill = 0
	place = new_place
	stat_key = ""
	_clear_cards(CareerManager.get_training_stats(_player.is_pitcher(), place).size())
	var col: Color = Color(0.14, 0.44, 0.74, 0.96) if place == "FIELD" else Color(0.74, 0.38, 0.14, 0.96)
	for pair: Array in CareerManager.get_training_stats(_player.is_pitcher(), place):
		var pick: Callable = _show_drills if _player.is_pitcher() and place == "FIELD" else start_training
		_add_card("%s\n%d" % [pair[0], int(_player.get(String(pair[1])))], col, pick.bind(String(pair[1]), String(pair[0])))
	_refresh_status()


func _show_drills(key: String, label: String) -> void:
	_drill_menu = true
	stat_key = ""
	_clear_cards(3)
	var hints: Array[String] = ["민트색 미트에 조준", "네 모서리를 번갈아", "목표에서 ±2 km/h", "지정 구종으로 조준", "구석에 정확히 던지기"]
	for i: int in range(DRILLS.size()):
		_add_card("\n%s" % DRILLS[i], Color("10334a") if i % 2 == 0 else Color("152941"), _start_drill.bind(i, key, label))
		var card: Button = _cards.get_child(-1)
		var hint := _make_label(20, Color("a1d2dd"))
		hint.text = "%s\n%s  성장 ×%.2f" % [hints[i], DRILL_STARS[i], DRILL_GROWTH[i]]
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		hint.offset_left = -170
		hint.offset_right = 170
		hint.offset_top = -96
		card.add_child(hint)
		UiIcons.reserve(card, 0) # 훈련마다 따로 그린다
		card.draw.connect(_draw_drill_icon.bind(card, i))
	_refresh_status()
	_title_lbl.text = "%s 훈련   ·   5구 중 3구 성공하면 보너스" % label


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
## 이미 배우는 중이면 그 동료만 나온다: 그 동료의 구종 가치에 닿아야 다른 동료를 고를 수 있다.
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
	if _preview.get_parent() != _root:
		_preview.hide()
		_preview.reparent(_root, false)
	_cards.columns = columns
	for c: Node in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()


func start_training(key: String, label: String) -> void:
	stat_key = key
	stat_label = label
	_attempts = 0
	_successes = 0
	_zone.mitt = Vector2.INF
	_mission.text = ""
	_pitch_choices.visible = false
	_duel_result = ""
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
		_batter_slot.visible = place == "FREE" or (not gym and not pitching)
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
		_camera_rig.left_pitcher = _player.throws == PlayerData.Handedness.LEFT
		_camera_rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
		if place == "PITCH" or _drill == 4:
			_prepare_rival(PitchLessons.find_pitch(_mentor, _lesson_cat).grade if place == "PITCH" else roundi(_player.overall()))
		if place == "FREE" or (place == "FIELD" and _drill == 3):
			_build_pitch_choices()
		_zone.set_mode(StrikeZoneWidget.ZoneMode.PITCHING)
		_zone.set_command_radius(PitchAndBatPhysics.get_command_radius_norm(_player))
		_zone.mouse_filter = Control.MOUSE_FILTER_STOP
		_zone.set_pitch_target(Vector2.ZERO)
		_set_centered(_zone, Vector2(105.0, 125.0), 19.0)
		_pick_target()
	else:
		_camera_rig.set_camera_mode(MatchCameraRig.CameraMode.BATTER_VIEW, 0.0)
		_zone.mouse_filter = Control.MOUSE_FILTER_STOP
		_zone.set_mode(StrikeZoneWidget.ZoneMode.BATTING)
		_zone.set_pci(Vector2.ZERO, PitchAndBatPhysics.get_pci_radius_norm(_player, _swing_mode()))
		_set_centered(_zone, Vector2(160.0, 192.0), 30.0)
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
	_energy_lbl.text = "기력 %d" % _mgr.state.stamina_energy
	_bonus_lbl.text = "성장 2배 %d회 남음" % _mgr.state.training_points if _mgr.state.training_points > 0 else ""
	_xp_bar.modulate.a = 1.0 if training else 0.0 # 숨기지 않고 자리만 유지해 오른쪽 정렬을 지킨다
	if place == "FREE":
		_xp_bar.modulate.a = 0.0
		_bonus_lbl.text = "기력 소모 · 능력치 성장 없음"
		_title_lbl.text = "자유 불펜  ·  " + ("#%d %s" % [_rival.jersey_number(), _rival.display_name] if training else "상대할 팀 타자 선택")
		UiIcons.set_text(_action_btn, "던지기")
	elif training and place == "PITCH":
		_refresh_lesson_status()
	elif training:
		_title_lbl.text = "%s %d" % [stat_label, int(_player.get(stat_key))]
		_xp_bar.value = float(_mgr.state.training_xp.get(stat_key, 0.0))
		_xp_lbl.text = "%.1f / 100" % _xp_bar.value
		if _is_exhausted():
			UiIcons.set_text(_action_btn, "마치기")
		elif place == "GYM":
			UiIcons.set_text(_action_btn, "들기")
		else:
			UiIcons.set_text(_action_btn, "던지기" if _player.is_pitcher() else "투구")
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
	_xp_lbl.text = "목표 %d  ·  다음 +1까지 %d%%" % [PitchLessons.find_pitch(_mentor, _lesson_cat).grade, floori(_xp_bar.value)] if grade > 0 else "미션 성공하면 습득"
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
		if bool(res["acquired"]):
			_show_result("구종 습득!", UiThemeHelper.COL_EMERALD)
		elif int(res["gained"]) > 0:
			_show_result("구종 가치 +%d" % int(res["gained"]), UiThemeHelper.COL_EMERALD)
		else:
			_show_result(("미션 성공" if passed else "미션 실패") + ("\n성장 +%d%%" % roundi(float(res["xp"]) * 100.0) if float(res["xp"]) > 0.0 else ""), UiThemeHelper.COL_EMERALD if passed else Color(1.0, 0.6, 0.4))
	_refresh_status()


func _is_exhausted() -> bool:
	if place == "FREE":
		return false
	# 구종 미션은 남은 공을 모두 던질 체력이 있어야 시작·진행한다
	var throws: int = PitchLessons.THROWS_PER_SESSION - _lesson_throws if place == "PITCH" else 1
	return _mgr.state.stamina_energy < CareerManager.TRAIN_REP_COST * throws


func _on_back() -> void:
	if phase != Phase.IDLE:
		return
	_gauge.cancel_charge()
	if place == "FREE" and not stat_key.is_empty():
		_show_teammates()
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
		get_tree().change_scene_to_file(CAREER_SCENE) # 기력은 하루가 지나야 찬다. 훈련장에서는 쉬지 않는다
	elif place == "GYM" or _player.is_pitcher():
		_result_lbl.text = ""
		var speed := PitchReleaseGauge.SPEED_HARD if stat_key == "composure" else PitchReleaseGauge.SPEED_NORMAL
		_gauge.start_charge(PitchReleaseGauge.SPEED_MATCH if place == "FREE" else speed)
		UiIcons.set_text(_action_btn, "지금!")
	else:
		_begin_windup()


func _on_gauge_released(accuracy: float, _grade: String) -> void:
	_release_acc = accuracy
	if place == "GYM":
		_finish_rep(accuracy)
	else:
		_begin_windup()


func _swing_mode() -> String:
	return "POWER" if stat_key == "power" else "CONTACT"


func _prepare_rival(grade: int) -> void:
	_rival = PlayerData.create_sample_batter("상대 타자", "CF")
	for key: String in ["contact", "power", "speed", "eye", "fielding", "clutch"]:
		_rival.set(key, grade)
	_set_rival_slot(Color("9d2943"), Color.WHITE)


func _set_rival_slot(primary: Color, secondary: Color) -> void:
	if _batter_slot != null:
		_batter_slot.queue_free()
	_batter_slot = _add_character(CharacterVisualSlot.CharacterRole.BATTER, _rival, primary, secondary)
	var left := _rival.bats == PlayerData.Handedness.LEFT
	_batter_slot.position = Vector3(1.2 if left else -1.2, 0, 0.15)
	_batter_slot.rotation_degrees.y = -90 if left else 90


func _build_pitch_choices() -> void:
	_pitch_choices.visible = true
	for child: Node in _pitch_choices.get_children():
		_pitch_choices.remove_child(child)
		child.queue_free()
	for pitch: PitchTypeData in _player.pitch_repertoire:
		var btn := UiThemeHelper.make_big_button(pitch.display_name, Color("135d69"), Vector2(145, 62), 19)
		btn.pressed.connect(func() -> void:
			if phase == Phase.IDLE and not _gauge.is_charging():
				_selected = pitch
				if place == "FREE":
					_pick_target()
				else:
					_update_drill_hint()
		)
		_pitch_choices.add_child(btn)


## 헬스장·배팅 케이지의 5회 미션. 불펜은 _update_drill_hint가 쓴다.
func _update_mission() -> void:
	if place == "GYM" or not _player.is_pitcher():
		_mission.text = "미션  %d / %d회\n성공 %d회  ·  3회면 보너스" % [_attempts, MISSION_REPS, _successes]


func _update_drill_hint() -> void:
	var expected: float = _player.get_max_velocity_kmh() + PitchAndBatPhysics.form_velocity_bonus(_player.pitching_form)
	_gauge.set_expected_speed(expected * _selected.velocity_ratio)
	_zone.set_command_radius(PitchAndBatPhysics.get_command_radius_norm(_player, 1.0, _selected))
	if place == "FREE":
		return
	if place == "PITCH":
		_mission.text = "상대 타자  종합 %d\n미트에 정확히 던지면 이긴다" % roundi(_rival.overall())
		return
	var hint: String = "민트색 목표로 드래그"
	if _drill == 2:
		hint = "스트라이크  ·  %d ±2 km/h" % _goal_speed
	elif _drill == 3:
		hint = "목표 %s  ·  선택 %s" % [_goal_pitch.display_name, _selected.display_name]
	elif _drill == 4:
		hint = "2사 만루  ·  종합 %d 타자\n존 구석에 정확히 던지면 이긴다" % roundi(_rival.overall())
	_mission.text = "%s   %d / 5구\n성공 %d회  ·  목표 3회\n%s" % [DRILLS[_drill], _attempts, _successes, hint]


func _pick_target() -> void:
	_zone.aim_enabled = true
	_duel_result = ""
	if place == "FREE":
		_mission.text = "%s  ·  %d구\n코스를 정하고 던지기 두 번" % [_selected.display_name, _attempts]
		_update_drill_hint()
		return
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
	if target.is_finite() and target.distance_to(_zone.mitt) < 0.45:
		target = Vector2(0.7, -0.7) if target.length() < 0.4 else -target
	_zone.mitt = target
	_zone.mitt_radius = 0.22 if place == "FIELD" and _drill == 1 else 0.30
	_zone.queue_redraw()
	_update_drill_hint()


func _begin_windup() -> void:
	_result_lbl.text = ""
	_zone.clear_markers()
	if _batter_slot != null and _batter_slot.visible:
		_batter_slot.play_idle()
	_zone.aim_enabled = false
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
	elif not (place == "FIELD" and _drill == 2): # 구속 맞히기는 일부러 약하게도 던지니 코스는 흔들지 않는다
		target += command_miss(acc, _gauge.power, _zone.command_radius_norm)
	PitchAndBatPhysics.set_batter_zone(_rival if place == "FREE" else (null if _player.is_pitcher() else _player))
	_pitch_info = PitchAndBatPhysics.compute_pitch_trajectory(thrower, _selected if _player.is_pitcher() else _pick_pitch(thrower), target, 1.0, _pitcher_slot.get_release_world_position(), _rng, _gauge.power if _player.is_pitcher() else -1.0)
	_elapsed = 0.0
	_camera_rig.play_release_fx(float(_pitch_info["speed_kmh"]))
	phase = Phase.FLIGHT


## 훈련에서는 운이 아니라 내가 게이지를 멈춘 자리만큼 빗나간다: 세면 위로, 약하면 아래로.
## 제구가 좋을수록(radius가 작을수록) 덜 빗나간다.
static func command_miss(acc: float, power: float, radius: float) -> Vector2:
	var ratio: float = 0.0
	if acc < PitchAndBatPhysics.GOOD_RELEASE:
		ratio = lerpf(1.6, 1.1, acc / PitchAndBatPhysics.GOOD_RELEASE)
	elif acc < 1.0 - 0.05 / 0.34: # 빨간 구간 밖
		ratio = 0.9 * (1.0 - acc) / (1.0 - PitchAndBatPhysics.GOOD_RELEASE)
	return Vector2(0.0, radius * ratio * (1.0 if power > 0.8 else -1.0))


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
	if place == "GYM" and _gym.visible:
		# 힘을 주며 살짝 들썩이다가, 누르면 끝까지 들어 올리고 천천히 내린다
		var goal: float = 0.15 * _gauge._progress if _gauge.is_charging() else 0.0
		if phase == Phase.SHOW_RESULT and _timer > RESULT_HOLD_SEC * 0.35:
			goal = 1.0
		_lift = move_toward(_lift, goal, delta * 3.2)
		_set_lift(smoothstep(0.0, 1.0, _lift))
	match phase:
		Phase.WINDUP:
			_ball.set_ball_world_position(_pitcher_slot.get_release_world_position())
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
				if place != "FREE" and _attempts == MISSION_REPS:
					_attempts = 0
					_successes = 0
				_update_mission()
				if place == "GYM":
					pass
				elif _player.is_pitcher():
					_pitcher_slot.play_idle()
					if _batter_slot != null and _batter_slot.visible:
						_batter_slot.play_idle()
					if place != "FREE":
						_zone.clear_markers()
					_pick_target()
					if place == "PITCH" and not PitchLessons.is_learning(_mgr.state, _lesson_cat):
						show_pitches() # 동료의 구종 가치까지 다 배웠다


func _process_flight(delta: float) -> void:
	_elapsed += delta
	var flight: float = float(_pitch_info["flight_time_sec"])
	var t: float = minf(_elapsed / flight, 1.0)
	var pos: Vector3 = _camera_rig.get_pitch_view_position(_pitch_info, t, _zone)
	_ball.set_ball_world_position(pos, false, delta)
	_camera_rig.fx.trail_ball(pos, _camera_rig.camera)
	if not _player.is_pitcher():
		var local: Vector2 = _zone.get_global_transform_with_canvas().affine_inverse() * _camera_rig.camera.unproject_position(pos)
		_zone.update_live_ball(_zone.local_to_norm_unclamped(local), t)
	elif _batter_slot != null and _batter_slot.visible and _elapsed >= flight and _duel_result.is_empty():
		_duel_result = _practice_swing() if place == "FREE" else _face_batter()
	if _elapsed < flight + 0.16 or _zone.swing_pending():
		return

	_ball.hide_ball()
	SoundManager.play("bat_hit" if _duel_result in ["안타", "범타"] or _duel_result.begins_with("타구") else ("bat_foul" if _duel_result == "파울" else "mitt_pop"))
	var actual: Vector2 = _pitch_info["actual_zone_norm"] as Vector2
	var is_strike: bool = bool(_pitch_info["is_strike"])
	_zone.show_pitch_result(actual, is_strike)
	if place == "FREE":
		_attempts += 1
		_show_result("%s  %d km/h\n%s" % [_selected.display_name, roundi(_pitch_info.speed_kmh), _duel_result], UiThemeHelper.COL_GOLD)
		phase = Phase.SHOW_RESULT
		_timer = RESULT_HOLD_SEC
		_refresh_status()
	elif _player.is_pitcher():
		var score: Array = _score_pitch(actual, is_strike)
		_finish_rep(score[0], score[1])
		if not _duel_result.is_empty():
			_result_lbl.text = _duel_result + "\n" + _result_lbl.text
	else:
		# 지켜본 공: 선구 훈련에서 볼을 골라내면 성공
		_finish_rep(0.95 if stat_key == "eye" and not is_strike else 0.1)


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


## 타자와의 승부는 운이 아니라 공의 점수를 그대로 보여준다
func _practice_swing() -> String:
	var actual: Vector2 = _pitch_info.actual_zone_norm
	var chance := 0.72 if _pitch_info.is_strike else lerpf(0.45, 0.14, _rival.eye / 100.0)
	if actual.length() > 1.45:
		chance *= 0.25
	if _rng.randf() >= chance:
		return "스트라이크" if _pitch_info.is_strike else "볼"
	var error := PitchAndBatPhysics.get_ai_aim_error(_rival, _player, _pitch_info)
	var aim := actual + Vector2(_rng.randf_range(-error, error), _rng.randf_range(-error, error))
	var timing := _rng.randf_range(-0.2, 0.2) * lerpf(1.25, 0.65, _rival.contact / 100.0)
	_batter_slot.play_bat_swing("CONTACT", Vector3.INF, Vector2.ZERO, aim)
	var result := PitchAndBatPhysics.evaluate_swing(_rival, _player, _pitch_info, aim, timing, "CONTACT", _rng)
	match result.outcome:
		"SWINGING_STRIKE": return "헛스윙"
		"FOUL": return "파울"
	return "타구 %d km/h" % roundi(result.exit_velocity_kmh)


func _face_batter() -> String:
	var strike: bool = _pitch_info.is_strike
	var score: Array = _score_pitch(_pitch_info.actual_zone_norm, strike)
	if not score[1] and not strike:
		return "볼"
	_batter_slot.play_bat_swing("CONTACT", Vector3.INF, Vector2.ZERO, _pitch_info.actual_zone_norm)
	if score[1]:
		return "헛스윙" if score[0] >= 0.85 else "범타"
	return "안타"


func _on_swing_tapped(aim: Vector2) -> void:
	if phase == Phase.IDLE or phase == Phase.WINDUP: # 공이 오기 전에 누르면 빈 스윙만 한다
		_batter_slot.play_bat_swing(_swing_mode(), Vector3.INF, _zone.swing_direction, aim if aim.is_finite() else Vector2.ZERO)
		return
	if phase != Phase.FLIGHT:
		return
	var aimed: bool = aim.is_finite()
	if not aimed: # 빈 곳을 누르면 능력치대로 공을 겨눈다
		var error: float = PitchAndBatPhysics.get_ai_aim_error(_player, _opponent, _pitch_info)
		aim = _pitch_info["actual_zone_norm"] + Vector2(_rng.randf_range(-error, error), _rng.randf_range(-error, error))
	_zone.set_pci(aim, _zone.pci_radius_norm)
	var cam: Camera3D = _camera_rig.camera
	var depth: float = (_camera_rig.get_pitch_view_position(_pitch_info, 1.0, _zone) - cam.global_position).dot(-cam.global_basis.z)
	_batter_slot.play_bat_swing(_swing_mode(), cam.project_position(_zone.get_global_transform_with_canvas() * _zone.norm_to_local(aim), depth), _zone.swing_direction, aim)
	var timing: float = (_swing_time if _swing_time >= 0 else _elapsed) - float(_pitch_info["flight_time_sec"])
	var eval: Dictionary = PitchAndBatPhysics.evaluate_swing(_player, _opponent, _pitch_info, aim, timing, _swing_mode(), _rng, _zone.swing_direction)
	var outcome: String = String(eval["outcome"])
	_zone.show_pitch_result(_pitch_info["actual_zone_norm"] as Vector2, bool(_pitch_info["is_strike"]))
	_ball.hide_ball()
	var quality: float = 0.1
	if outcome != "SWINGING_STRIKE":
		SoundManager.play("bat_foul" if outcome == "FOUL" else "bat_hit")
		_camera_rig.play_contact_fx(_camera_rig.get_pitch_view_position(_pitch_info, 1.0, _zone), 0.1 if outcome == "FOUL" else 0.7)
		# 점수는 조준과 타이밍만 본다. 자동 조준은 운이 섞이니 늘 같은 점수로 친다.
		var miss: float = aim.distance_to(_pitch_info["actual_zone_norm"]) / (_zone.pci_radius_norm * PitchAndBatPhysics.CONTACT_LIMIT) if aimed else 0.4
		quality = 1.0 - 0.45 * clampf(miss, 0.0, 1.0) - 0.45 * clampf(absf(timing) / 0.18, 0.0, 1.0)
	if stat_key == "eye" and not bool(_pitch_info["is_strike"]):
		quality = 0.1 # 볼에 배트가 나가면 실패
	_finish_rep(quality)


func _finish_rep(quality: float, success: bool = quality >= 0.6) -> void:
	phase = Phase.SHOW_RESULT
	_timer = RESULT_HOLD_SEC
	if place == "PITCH":
		_finish_lesson_pitch(quality)
		return
	var growth: float = DRILL_GROWTH[_drill] if _drill_shown() else 1.0
	var res: Dictionary = _mgr.train_rep(stat_key, quality, place, growth)
	if not bool(res["ok"]):
		_show_result(String(res["reason"]), Color(1.0, 0.6, 0.4))
		_refresh_status()
		return
	_attempts += 1
	_successes += int(success)
	var leveled: bool = res["leveled"]
	var text: String = "%d점  +%.1f" % [roundi(quality * 100.0), res["gain"]]
	var col: Color = UiThemeHelper.COL_GOLD if quality >= 0.8 else (UiThemeHelper.COL_CYAN if success else UiThemeHelper.COL_TEXT_MUTED)
	if _drill_shown():
		_update_drill_hint()
	_update_mission()
	if _attempts == MISSION_REPS:
		var bonus: Dictionary = _mgr.training_mission_bonus(stat_key, _successes, growth)
		leveled = leveled or bonus["leveled"]
		_timer = RESULT_HOLD_SEC * 3.0
		_mission.text = "%d/%d 성공\n%s" % [_successes, MISSION_REPS, "미션 통과  보너스 +%.1f" % bonus["gain"] if _successes >= 3 else "다시 도전"]
	if bool(res["injured"]):
		text = "부상 5일"
		col = Color(1.0, 0.4, 0.35)
	elif not String(res["revealed"]).is_empty():
		text = "재능 발견\n%s" % res["revealed"]
		col = UiThemeHelper.COL_GOLD
	elif leveled:
		text = "%s +1" % stat_label
		col = UiThemeHelper.COL_EMERALD
	_show_result(text, col)
	_refresh_status()


func _drill_shown() -> bool:
	return place == "FIELD" and _player.is_pitcher()


func _show_result(text: String, col: Color) -> void:
	_result_lbl.text = text
	_result_lbl.add_theme_color_override("font_color", col)
