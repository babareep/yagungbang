class_name MobileHudOverlay
extends CanvasLayer
## 레퍼런스 이미지 1 & 2 스타일의 실제 야구 게임형 3D 인게임 반응형 HUD.
## 좌상단 스코어보드+타자 스탯카드 / 우상단 유틸+투수 스탯카드 / 중앙 L브래킷 존+곡선 아크 게이지 /
## 우측 베이스 다이아몬드+원형 구종 버튼 / 좌하단 타구 접점 피드백 카드 구성.

signal control_mode_toggled(is_batting_mode: bool)
signal request_pitch_pressed()
signal swing_triggered(swing_mode: String, aim: Vector2)
signal repeat_mode(id: String)
signal swing_mode_selected(swing_mode: String)
signal pitch_type_selected(pitch_index: int)
signal pitch_target_updated(target_norm: Vector2)
signal pitch_release_submitted(accuracy: float, grade_label: String)
signal exit_match_pressed()
signal bullpen_change_requested()
signal skip_attack_requested
signal skip_rest_requested()
signal mission_button_pressed()
signal steal_requested()
signal pinch_hit_requested()
signal pinch_run_requested()
signal ibb_requested()
signal infield_in_toggled(enabled: bool)
signal speed_pressed()
signal menu_pressed()
signal leave_mound_pressed()
signal run_ordered(go: bool) # 주자에게 진루(true)·귀루(false)

var root_control: Control = null
var strike_zone_widget: StrikeZoneWidget = null
var pitch_release_gauge: PitchReleaseGauge = null
var contact_feedback_card: ContactFeedbackCard = null
var base_diamond_widget: BaseDiamondWidget = null
var touch_debug_overlay: MobileTouchDebugOverlay = null

var _is_batting_mode: bool = true
var swing_mode: String = "CONTACT" # 존을 누를 때 사용할 스윙 종류
var _swing_mode_buttons: Dictionary = {} # 스윙 종류 -> Button
var _batting_buttons_box: Control = null
var _run_buttons: Control = null
var batter_intro: BatterIntroCard = null
var _pitch_controls_box: VBoxContainer = null
var _pitch_circle_grid: Control = null
signal sign_requested
var _pitch_hint: Label

var _mode_toggle_btn: Button = null
var _request_pitch_btn: Button = null
var _bullpen_btn: Button = null
var _skip_btn: Button = null
var _mission_btn: Button = null
var _sfx_btn: Button = null
var _exit_btn: Button = null
var _speed_btn: Button = null
var _menu_btn: Button = null
var _mound_btn: Button = null # 커리어 투수: 마운드에서 내려가기
var _menu_layer: Control = null
var _spectating: bool = false
var _watch := Label.new()
var _skip_attack := Button.new()

# 상황별 조건부 작전 버튼 바 (실행 가능한 상황에서만 visible = true)
var _left_top: VBoxContainer = null
var _left_batter := false
var _safe_card_margin := Vector2.ZERO
var _right_top: VBoxContainer = null
var _ticker_panel: PanelContainer = null
var _tactical_bar: VBoxContainer = null
var _batter_card: PanelContainer = null
var _pitcher_card: PanelContainer = null
var _steal_btn: Button = null
var _pinch_hit_btn: Button = null
var _pinch_run_btn: Button = null
var _ibb_btn: Button = null
var _infield_in_btn: Button = null

var _away_name_lbl: Label = null
var _home_name_lbl: Label = null
var _away_score_lbl: Label = null
var _home_score_lbl: Label = null
var _inning_lbl: Label = null
var _scorebug_widget: ScorebugStatusWidget = null

# 타자/투수 미니 능력치 카드 (레퍼런스 이미지 스타일)
var _batter_name_lbl: Label = null
var _batter_grade_lbl: Label = null
var _batter_stats: Array[Label] = []
var _stamina_bar: ProgressBar = null
var _stamina_lbl: Label = null

var _pitcher_name_lbl: Label = null
var _pitcher_grade_lbl: Label = null
var _pitcher_stats: Array[Label] = []

var _pbp_label: Label = null
var _banner_label: Label = null
var _banner_detail := Label.new()
var _hr_panel: PanelContainer
var _call_font: FontVariation = null

var _selected_pitch_idx: int = 0
var _pitch_buttons: Array[Button] = []
var _banner_tween: Tween = null
var _away_name_cache: String = "원정"
var _home_name_cache: String = "홈"


var _left_controls := false
var _compact := true
var _tile_delta := 0
var _inset := 0
var _lift := 0

func focus_pitch(active: bool) -> void:
	if not _compact: return
	_batter_card.visible = not active and not _is_batting_mode
	_pitcher_card.visible = not active and _is_batting_mode

func _ready() -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://touch.cfg")
	_left_controls = bool(cfg.get_value("touch","left",false))
	_compact = bool(cfg.get_value("touch","compact",true))
	_tile_delta = 8*(clampi(int(cfg.get_value("touch","size",1)),0,2)-1)
	_inset = 22*clampi(int(cfg.get_value("touch","inset",0)),0,2)
	_lift = 18*clampi(int(cfg.get_value("touch","lift",0)),0,2)
	layer = 10
	_build_ui()
	base_diamond_widget.left_controls = _left_controls
	if _left_controls:
		base_diamond_widget.set_live(false)
		for part: Control in [_pitch_controls_box,_batting_buttons_box,_run_buttons.get_child(0)]:
			part.anchor_left = 0
			part.anchor_right = 0
			part.grow_horizontal = Control.GROW_DIRECTION_END
	if get_viewport() != null:
		get_viewport().size_changed.connect(_apply_responsive_layout)
	if GameConfig.input_mode != null:
		GameConfig.input_mode.mode_changed.connect(_on_input_mode_changed)
	call_deferred("_apply_responsive_layout")
	_refresh_input_mode_ui()


func _make_card_style(_bg: Color, border: Color = Color(1.0, 1.0, 1.0, 0.22), radius: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color("132f54f2")
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.shadow_color = Color("06152642")
	sb.shadow_size = 5
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


func _make_circle_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(99)
	sb.shadow_size = 4
	sb.shadow_color = Color("05152955")
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


const GRADE_COLORS: Dictionary = {"S": Color("ffd62e"), "A": Color("ff7a45"), "B": Color("6df07f"), "C": Color("6fd3ff"), "D": Color("b3c7e0")}


static func _grade_letter(ovr: float) -> Dictionary:
	var grade := PlayerData.ovr_grade(ovr)
	return {"txt": grade, "col": UiThemeHelper.GRADE_COLORS[grade]}


func _header(label: Label, kind: String, ink: Color) -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.add_theme_color_override("font_color", ink)
	label.draw.connect(func() -> void: label.draw_texture_rect(UiIcons.get_icon(kind), Rect2(2, label.size.y / 2 - 11, 22, 22), false, ink))


## 아이콘 위, 글자 아래의 동그란 버튼
func _round_button(btn: Button, diameter: float) -> void:
	btn.custom_minimum_size = Vector2(diameter, diameter)
	btn.add_theme_font_size_override("font_size", 17)
	_action_style(btn, false)
	UiIcons.set_text(btn, btn.text)
	UiIcons.style(btn, roundi(diameter * 0.36))


func _action_style(btn: Button, active: bool) -> void: # 선택한 동그란 버튼은 금색 테두리
	var bg := Color("126e78") if active else Color("10213af5")
	var edge := Color("ffcf64") if active else Color("48607c")
	btn.add_theme_stylebox_override("normal", _make_circle_style(bg, edge))
	btn.add_theme_stylebox_override("hover", _make_circle_style(bg.lightened(0.07), edge))
	btn.add_theme_stylebox_override("pressed", _make_circle_style(Color("118176"), Color("ffcf64")))
	btn.add_theme_stylebox_override("disabled", _make_circle_style(Color("10213ac0"), Color("29405b")))
	btn.queue_redraw()


func _build_ui() -> void:
	root_control = Control.new()
	root_control.name = "HudRoot"
	root_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameConfig.apply_korean_theme(root_control)
	add_child(root_control)

	# =====================================================================
	# 1. 좌상단: 방송형 스코어보드 + 타자 능력치 카드 + 체력 바 (레퍼런스 1·2)
	# =====================================================================
	_left_top = VBoxContainer.new()
	_left_top.anchor_left = 0.0
	_left_top.anchor_top = 0.0
	_left_top.offset_left = 12.0
	_left_top.offset_top = 10.0
	_left_top.offset_right = 312.0
	_left_top.add_theme_constant_override("separation", 5)
	_left_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_control.add_child(_left_top)

	var sb_card: PanelContainer = PanelContainer.new()
	UiThemeHelper.montage(sb_card,2,0.11,4)
	sb_card.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.10, 0.14, 0.86), Color(1.0, 1.0, 1.0, 0.25), 6))
	_left_top.add_child(sb_card)

	var sb_h: HBoxContainer = HBoxContainer.new()
	sb_h.add_theme_constant_override("separation", 9)
	sb_card.add_child(sb_h)

	var teams_v: VBoxContainer = VBoxContainer.new()
	teams_v.custom_minimum_size = Vector2(96.0, 0.0)
	sb_h.add_child(teams_v)
	var row_a: HBoxContainer = HBoxContainer.new()
	teams_v.add_child(row_a)
	_away_name_lbl = Label.new()
	_away_name_lbl.text = "원정"
	_away_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_away_name_lbl.add_theme_font_size_override("font_size", 18)
	_away_name_lbl.add_theme_color_override("font_color", Color(0.55, 0.86, 1.0, 1.0))
	row_a.add_child(_away_name_lbl)
	_away_score_lbl = Label.new()
	_away_score_lbl.text = "0"
	_away_score_lbl.add_theme_font_size_override("font_size", 21)
	row_a.add_child(_away_score_lbl)

	var row_h: HBoxContainer = HBoxContainer.new()
	teams_v.add_child(row_h)
	_home_name_lbl = Label.new()
	_home_name_lbl.text = "홈"
	_home_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_home_name_lbl.add_theme_font_size_override("font_size", 18)
	_home_name_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.36, 1.0))
	row_h.add_child(_home_name_lbl)
	_home_score_lbl = Label.new()
	_home_score_lbl.text = "0"
	_home_score_lbl.add_theme_font_size_override("font_size", 21)
	row_h.add_child(_home_score_lbl)

	_inning_lbl = Label.new()
	_inning_lbl.text = "1\n초"
	_inning_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inning_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_inning_lbl.custom_minimum_size = Vector2(36.0, 0.0)
	_inning_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.30, 1.0))
	_inning_lbl.add_theme_font_size_override("font_size", 18)
	sb_h.add_child(_inning_lbl)

	_scorebug_widget = ScorebugStatusWidget.new()
	_scorebug_widget.custom_minimum_size = Vector2(138.0, 38.0)
	sb_h.add_child(_scorebug_widget)

	# 타자 능력치 카드
	var bat_card: PanelContainer = PanelContainer.new()
	UiThemeHelper.montage(bat_card,2,0.11,4)
	bat_card.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.11, 0.16, 0.84), Color(1.0, 1.0, 1.0, 0.22), 6))
	_left_top.add_child(bat_card)
	_batter_card = bat_card
	var bat_v: VBoxContainer = VBoxContainer.new()
	bat_v.add_theme_constant_override("separation", 2)
	bat_card.add_child(bat_v)

	_batter_name_lbl = Label.new()
	_batter_name_lbl.text = "타자 김도영 (3B)"
	_batter_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_batter_name_lbl.add_theme_font_size_override("font_size", 20)
	bat_v.add_child(_batter_name_lbl)

	var bat_row: HBoxContainer = HBoxContainer.new()
	bat_row.add_theme_constant_override("separation", 8)
	bat_v.add_child(bat_row)
	_batter_grade_lbl = Label.new()
	_batter_grade_lbl.text = "A"
	_batter_grade_lbl.custom_minimum_size = Vector2(30.0, 0.0)
	_batter_grade_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_batter_grade_lbl.add_theme_font_size_override("font_size", 24)
	_batter_grade_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.18, 1.0))
	bat_row.add_child(_batter_grade_lbl)
	_batter_stats = _stat_columns(bat_row, ["컨택", "파워", "주루", "수비", "선구", "종합"])
	_hot_grid = Control.new()
	_hot_grid.custom_minimum_size = Vector2(36.0, 44.0)
	_hot_grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hot_grid.draw.connect(_draw_hot_grid)
	bat_row.add_child(_hot_grid)

	# 체력 게이지 바
	var stam_card: PanelContainer = PanelContainer.new()
	UiThemeHelper.montage(stam_card,2,0.11,4)
	stam_card.custom_minimum_size = Vector2(138.0, 0.0)
	stam_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	stam_card.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.11, 0.16, 0.80), Color(0.32, 0.88, 0.78, 0.45), 6))
	stam_card.size_flags_horizontal = Control.SIZE_FILL
	var sv: VBoxContainer = VBoxContainer.new()
	sv.add_theme_constant_override("separation", 2)
	stam_card.add_child(sv)
	_stamina_lbl = Label.new()
	_stamina_lbl.text = "       투구 0개     투구 체력 100%"
	_stamina_lbl.add_theme_font_size_override("font_size", 20)
	_stamina_lbl.add_theme_color_override("font_color", Color(0.45, 0.96, 0.82, 1.0))
	sv.add_child(_stamina_lbl)
	_stamina_bar = ProgressBar.new()
	_stamina_bar.min_value = 0.0
	_stamina_bar.max_value = 100.0
	_stamina_bar.value = 100.0
	_stamina_bar.show_percentage = false
	_stamina_bar.custom_minimum_size = Vector2(120.0, 7.0)
	sv.add_child(_stamina_bar)

	# =====================================================================
	# 2. 우상단: 유틸 버튼 바 + 투수 능력치 카드 (레퍼런스 1·2)
	# =====================================================================
	_right_top = VBoxContainer.new()
	_right_top.anchor_left = 1.0
	_right_top.anchor_right = 1.0
	_right_top.anchor_top = 0.0
	_right_top.offset_left = -560.0
	_right_top.offset_right = -12.0
	_right_top.offset_top = 10.0
	_right_top.add_theme_constant_override("separation", 5)
	_right_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_control.add_child(_right_top)

	var util_row: HBoxContainer = HBoxContainer.new()
	util_row.alignment = BoxContainer.ALIGNMENT_END
	util_row.add_theme_constant_override("separation", 5)
	_right_top.add_child(util_row)

	_request_pitch_btn = UiThemeHelper.make_button("다음 공", Color(0.16, 0.54, 0.38, 0.95), Vector2(54.0, 32.0))
	_request_pitch_btn.pressed.connect(func() -> void: request_pitch_pressed.emit())
	util_row.add_child(_request_pitch_btn)

	_mode_toggle_btn = UiThemeHelper.make_button("타격", Color(0.18, 0.42, 0.72, 0.95), Vector2(54.0, 32.0))
	_mode_toggle_btn.pressed.connect(_on_mode_toggle_pressed)
	util_row.add_child(_mode_toggle_btn)

	_bullpen_btn = UiThemeHelper.make_button("교체", Color(0.62, 0.36, 0.14, 0.95), Vector2(52.0, 32.0))
	_bullpen_btn.visible = false
	_bullpen_btn.pressed.connect(func() -> void: bullpen_change_requested.emit())
	util_row.add_child(_bullpen_btn)

	_skip_btn = UiThemeHelper.make_button("끝까지 자동", Color(0.32, 0.36, 0.48, 0.95), Vector2(110, 64))
	_skip_btn.visible = false
	_skip_btn.pressed.connect(func() -> void: skip_rest_requested.emit())
	util_row.add_child(_skip_btn)
	util_row.add_child(_skip_attack)
	_skip_attack.hide()
	_skip_attack.text = "공격 스킵"
	_round_button(_skip_attack, 96)
	_skip_attack.add_theme_font_size_override("font_size", 17)
	_skip_attack.pressed.connect(func() -> void: skip_attack_requested.emit())
	root_control.add_child(_watch)
	_watch.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_watch.position = Vector2(root_control.size.x * 0.5 - 95, 14)
	_watch.custom_minimum_size = Vector2(190, 52)
	_watch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_watch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_watch.text = "관전 모드"
	_watch.add_theme_stylebox_override("normal", UiThemeHelper.panel_box(UiThemeHelper.COL_GOLD))
	_watch.add_theme_color_override("font_color", Color("0e1b30"))
	_watch.add_theme_font_size_override("font_size", 25)
	_watch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_watch.hide()

	_mission_btn = UiThemeHelper.make_button("미션", Color(0.68, 0.48, 0.12, 0.95), Vector2(52.0, 32.0))
	_mission_btn.pressed.connect(func() -> void: mission_button_pressed.emit())
	util_row.add_child(_mission_btn)

	_sfx_btn = UiThemeHelper.make_button("SFX", Color(0.24, 0.32, 0.44, 0.95), Vector2(48.0, 32.0))
	_sfx_btn.toggle_mode = true
	_sfx_btn.button_pressed = true
	_sfx_btn.toggled.connect(func(on: bool) -> void:
		UiIcons.set_text(_sfx_btn, "SFX" if on else "OFF")
		if SoundManager != null:
			SoundManager.set_muted(not on)
	)
	util_row.add_child(_sfx_btn)

	_exit_btn = UiThemeHelper.make_button("종료", Color(0.66, 0.18, 0.20, 0.95), Vector2(52.0, 32.0))
	_exit_btn.pressed.connect(func() -> void: exit_match_pressed.emit())
	util_row.add_child(_exit_btn)

	# 커리어 경기: 위의 작은 버튼들 대신 큰 버튼 2개만 쓴다
	_speed_btn = UiThemeHelper.make_big_button("4배속", Color(0.18, 0.42, 0.72, 0.95), Vector2(120.0, 64.0), 24)
	_speed_btn.visible = false
	_speed_btn.pressed.connect(func() -> void: speed_pressed.emit())
	util_row.add_child(_speed_btn)
	_menu_btn = UiThemeHelper.make_big_button("메뉴", Color(0.24, 0.30, 0.42, 0.95), Vector2(110.0, 64.0), 24)
	_menu_btn.visible = false
	_menu_btn.pressed.connect(func() -> void: menu_pressed.emit())
	util_row.add_child(_menu_btn)
	_mound_btn = UiThemeHelper.make_big_button("강판", Color(0.62, 0.20, 0.20, 0.95), Vector2(110.0, 64.0), 24)
	_mound_btn.visible = false
	_mound_btn.pressed.connect(func() -> void: leave_mound_pressed.emit())
	util_row.add_child(_mound_btn)

	# 투수 능력치 카드
	var pit_card: PanelContainer = PanelContainer.new()
	UiThemeHelper.montage(pit_card,2,0.11,4)
	pit_card.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.11, 0.16, 0.84), Color(1.0, 1.0, 1.0, 0.22), 6))
	_left_top.add_child(pit_card) # 상대 선수 카드만 점수판 밑에 하나 보여준다
	_left_top.add_child(stam_card)
	_pitcher_card = pit_card
	_header(_batter_name_lbl, "bat", Color("ffdb88"))
	_header(_stamina_lbl, "energy", Color("71f5d1"))
	_stamina_bar.add_theme_stylebox_override("fill", UiThemeHelper.panel_box(Color("46ddbd"), Color.TRANSPARENT, 4, 0, 0))
	_stamina_bar.add_theme_stylebox_override("background", UiThemeHelper.panel_box(Color("273f55"), Color.TRANSPARENT, 4, 0, 0))
	for button: Button in [_mode_toggle_btn, _bullpen_btn, _skip_btn, _mission_btn, _sfx_btn, _exit_btn, _speed_btn, _menu_btn, _request_pitch_btn]:
		_round_button(button, 68.0)
	var pit_v: VBoxContainer = VBoxContainer.new()
	pit_v.add_theme_constant_override("separation", 2)
	pit_card.add_child(pit_v)

	_pitcher_name_lbl = Label.new()
	_pitcher_name_lbl.text = "투수 안우진 (SP)"
	_pitcher_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pitcher_name_lbl.add_theme_font_size_override("font_size", 20)
	pit_v.add_child(_pitcher_name_lbl)
	_header(_pitcher_name_lbl, "ball", Color("8ad8ff"))

	var pit_row: HBoxContainer = HBoxContainer.new()
	pit_row.add_theme_constant_override("separation", 8)
	pit_v.add_child(pit_row)
	_pitcher_grade_lbl = Label.new()
	_pitcher_grade_lbl.text = "A"
	_pitcher_grade_lbl.custom_minimum_size = Vector2(30.0, 0.0)
	_pitcher_grade_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pitcher_grade_lbl.add_theme_font_size_override("font_size", 24)
	_pitcher_grade_lbl.add_theme_color_override("font_color", Color(0.36, 0.92, 0.56, 1.0))
	pit_row.add_child(_pitcher_grade_lbl)
	_pitcher_stats = _stat_columns(pit_row, ["제구", "구속", "구위", "변화", "체력", "위기", "종합"])
	var scout_row := HBoxContainer.new()
	scout_row.add_theme_constant_override("separation", 8)
	pit_v.add_child(scout_row)
	_scout_grid = Control.new()
	_scout_grid.custom_minimum_size = Vector2(36.0, 44.0)
	_scout_grid.draw.connect(_draw_scout_grid)
	scout_row.add_child(_scout_grid)
	_scout_lbl = Label.new()
	_scout_lbl.add_theme_font_size_override("font_size", 19)
	_scout_lbl.add_theme_color_override("font_color", Color("ffdb88"))
	_scout_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scout_lbl.custom_minimum_size = Vector2(300.0, 0.0)
	_scout_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scout_row.add_child(_scout_lbl)
	_fold_card(_batter_name_lbl,[bat_row, _duel_detail(bat_row)])
	_fold_card(_pitcher_name_lbl,[pit_row,scout_row,_duel_detail(pit_row)])

	# 조건부 작전 버튼 바 (가능한 상황에서만 개별 버튼 및 바 표시)
	_tactical_bar = VBoxContainer.new()
	_tactical_bar.name = "ConditionalTacticalBar"
	_tactical_bar.position = Vector2(16.0, 232.0)
	_tactical_bar.add_theme_constant_override("separation", 8)
	_tactical_bar.visible = false
	root_control.add_child(_tactical_bar)

	_steal_btn = UiThemeHelper.make_button("도루", Color(0.16, 0.58, 0.42, 0.95), Vector2(58.0, 30.0))
	_steal_btn.visible = false
	_steal_btn.pressed.connect(func() -> void: steal_requested.emit())
	_tactical_bar.add_child(_steal_btn)

	_pinch_hit_btn = UiThemeHelper.make_button("대타", Color(0.72, 0.44, 0.14, 0.95), Vector2(58.0, 30.0))
	_pinch_hit_btn.visible = false
	_pinch_hit_btn.pressed.connect(func() -> void: pinch_hit_requested.emit())
	_tactical_bar.add_child(_pinch_hit_btn)

	_pinch_run_btn = UiThemeHelper.make_button("대주자", Color(0.18, 0.46, 0.78, 0.95), Vector2(66.0, 30.0))
	_pinch_run_btn.visible = false
	_pinch_run_btn.pressed.connect(func() -> void: pinch_run_requested.emit())
	_tactical_bar.add_child(_pinch_run_btn)

	_ibb_btn = UiThemeHelper.make_button("고의사구", Color(0.66, 0.24, 0.24, 0.95), Vector2(74.0, 30.0))
	_ibb_btn.visible = false
	_ibb_btn.pressed.connect(func() -> void: ibb_requested.emit())
	_tactical_bar.add_child(_ibb_btn)

	_infield_in_btn = UiThemeHelper.make_button("전진수비", Color(0.46, 0.30, 0.68, 0.95), Vector2(78.0, 30.0))
	_infield_in_btn.toggle_mode = true
	_infield_in_btn.visible = false
	_infield_in_btn.toggled.connect(func(on: bool) -> void:
		_infield_in_btn.text = "전진 ON" if on else "전진수비"
		infield_in_toggled.emit(on)
	)
	_tactical_bar.add_child(_infield_in_btn)
	for button: Button in _tactical_bar.get_children():
		_round_button(button, 84.0)
		button.add_theme_font_size_override("font_size", 17)

	# =====================================================================
	# 3. 중앙 스트라이크 존 + 상단 아크 릴리즈 게이지 (레퍼런스 1)
	# =====================================================================
	strike_zone_widget = StrikeZoneWidget.new()
	strike_zone_widget.anchor_left = 0.5
	strike_zone_widget.anchor_right = 0.5
	strike_zone_widget.anchor_top = 0.5
	strike_zone_widget.anchor_bottom = 0.5
	strike_zone_widget.pitch_target_changed.connect(func(norm: Vector2) -> void: pitch_target_updated.emit(norm))
	strike_zone_widget.swing_tapped.connect(func(norm: Vector2) -> void:
		swing_triggered.emit(swing_mode, norm)
	)
	root_control.add_child(strike_zone_widget)

	pitch_release_gauge = PitchReleaseGauge.new()
	pitch_release_gauge.anchor_left = 0.5
	pitch_release_gauge.anchor_right = 0.5
	pitch_release_gauge.anchor_top = 0.5
	pitch_release_gauge.anchor_bottom = 0.5
	pitch_release_gauge.offset_left = -105.0
	pitch_release_gauge.offset_right = 105.0
	pitch_release_gauge.offset_top = -278.0
	pitch_release_gauge.offset_bottom = -186.0
	pitch_release_gauge.release_completed.connect(func(acc: float, grade: String) -> void: pitch_release_submitted.emit(acc, grade))
	root_control.add_child(pitch_release_gauge)

	# =====================================================================
	# 4. 좌측 하단: 타구 접점 피드백 카드 (레퍼런스 2)
	# =====================================================================
	contact_feedback_card = ContactFeedbackCard.new()
	contact_feedback_card.anchor_left = 1.0
	contact_feedback_card.anchor_right = 1.0
	contact_feedback_card.offset_left = -274.0
	contact_feedback_card.offset_right = -14.0
	contact_feedback_card.offset_top = 88.0
	contact_feedback_card.offset_bottom = 285.0
	root_control.add_child(contact_feedback_card)
	contact_feedback_card.visibility_changed.connect(_sync_play_cards)

	# =====================================================================
	# 5. 우측 중하단: 베이스 다이아몬드 + 원형 구종 버튼 / 스윙 버튼 (레퍼런스 1·2)
	# =====================================================================
	base_diamond_widget = BaseDiamondWidget.new()
	base_diamond_widget.anchor_top = 1.0
	base_diamond_widget.anchor_bottom = 1.0
	base_diamond_widget.offset_left = 14.0
	base_diamond_widget.offset_right = 228.0
	base_diamond_widget.offset_top = -175.0
	base_diamond_widget.offset_bottom = -55.0
	root_control.add_child(base_diamond_widget)

	# 타격용 우하단 스윙 종류 선택 마름모 타일 3종 (정사각형, 번트·컨택·파워 대각선 맞물림)
	_batting_buttons_box = Control.new()
	_batting_buttons_box.anchor_left = 1.0
	_batting_buttons_box.anchor_right = 1.0
	_batting_buttons_box.anchor_top = 1.0
	_batting_buttons_box.anchor_bottom = 1.0
	_batting_buttons_box.offset_left = -268.0
	_batting_buttons_box.offset_right = -16.0
	_batting_buttons_box.offset_top = -240.0
	_batting_buttons_box.offset_bottom = -52.0
	_batting_buttons_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_control.add_child(_batting_buttons_box)

	var bat_size: float = 124.0+_tile_delta
	var bat_sx: float = bat_size + 4.0
	var bat_sy: float = bat_sx * 0.5
	var bat_defs: Array = [
		["BUNT", "번트", "bunt", "1", Color("164b78"), Vector2(0.0, bat_sy)],
		["CONTACT", "컨택", "contact", "2", Color("0f7c75"), Vector2(bat_sx * 0.5, 0.0)],
		["POWER", "파워", "power", "3", Color("6b2d26"), Vector2(bat_sx, bat_sy)],
	]
	for def: Array in bat_defs:
		var mode_id: String = String(def[0])
		var mode_btn: DiamondPitchButton = DiamondPitchButton.new()
		mode_btn.size = Vector2(bat_size, bat_size)
		mode_btn.position = def[5] as Vector2
		mode_btn.setup_action(String(def[1]), String(def[2]), String(def[3]), def[4] as Color)
		mode_btn.button_down.connect(func() -> void:
			if mode_id==swing_mode: repeat_mode.emit(mode_id)
			select_swing_mode(mode_id))
		_batting_buttons_box.add_child(mode_btn)
		_swing_mode_buttons[mode_id] = mode_btn
	select_swing_mode(swing_mode)

	batter_intro = BatterIntroCard.new()
	batter_intro.position = Vector2(336.0, 12.0)
	root_control.add_child(batter_intro)

	# 우리 팀 안타 때 주자를 움직이는 전체 방향 전환 버튼
	_run_buttons = Control.new()
	_run_buttons.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_run_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_run_buttons.visible = false
	root_control.add_child(_run_buttons)
	var run_size: float = 136.0
	var run_btn := DiamondPitchButton.new()
	run_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	run_btn.offset_left = -204
	run_btn.offset_top = -204
	run_btn.offset_right = -204 + run_size
	run_btn.offset_bottom = -204 + run_size
	run_btn.button_down.connect(func() -> void: run_ordered.emit(_next_go))
	_run_buttons.add_child(run_btn)
	show_run_action(true)

	# 구종을 눌러 게이지 시작 및 투구
	_pitch_controls_box = VBoxContainer.new()
	_pitch_controls_box.anchor_left = 1.0
	_pitch_controls_box.anchor_right = 1.0
	_pitch_controls_box.anchor_top = 1.0
	_pitch_controls_box.anchor_bottom = 1.0
	_pitch_controls_box.offset_left = -316.0
	_pitch_controls_box.offset_right = -14.0
	_pitch_controls_box.offset_top = -238.0
	_pitch_controls_box.offset_bottom = -53.0
	_pitch_controls_box.alignment = BoxContainer.ALIGNMENT_END
	_pitch_controls_box.grow_horizontal = Control.GROW_DIRECTION_END if _left_controls else Control.GROW_DIRECTION_BEGIN
	_pitch_controls_box.grow_vertical = Control.GROW_DIRECTION_BEGIN # 구종이 4개를 넘으면 위로 늘어난다
	_pitch_controls_box.add_theme_constant_override("separation", 8)
	root_control.add_child(_pitch_controls_box)

	_pitch_hint = Label.new()
	_pitch_hint.text = "구종을 눌러 시작"
	_pitch_hint.custom_minimum_size.y = 46
	_pitch_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_pitch_hint.mouse_filter = Control.MOUSE_FILTER_STOP
	_pitch_hint.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed and not pitch_release_gauge.is_charging():
			sign_requested.emit())
	_pitch_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pitch_hint.add_theme_font_size_override("font_size", 20)
	_pitch_hint.add_theme_constant_override("outline_size", 6)
	_pitch_controls_box.add_child(_pitch_hint)

	_pitch_circle_grid = Control.new()
	_pitch_controls_box.add_child(_pitch_circle_grid)

	# =====================================================================
	# 6. 중앙 대형 판정 배너 (레퍼런스 2: "3아웃", "안타!", "홈런!")
	# =====================================================================
	_call_font = FontVariation.new()
	_call_font.base_font = GameConfig.display_font
	_call_font.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(0.22, 1.0), Vector2.ZERO)
	_banner_label = Label.new()
	_banner_label.anchor_left = 0.5
	_banner_label.anchor_right = 0.5
	# 존과 공을 가리지 않도록 상단 점수판과 버튼 사이 빈 자리에 둔다
	_banner_label.offset_left = -280.0
	_banner_label.offset_right = 280.0
	_banner_label.offset_top = 12.0
	_banner_label.offset_bottom = 60.0
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 28)
	_banner_label.add_theme_color_override("font_color", Color(1.0, 0.30, 0.24, 1.0))
	_banner_label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.08, 0.96))
	_banner_label.add_theme_constant_override("outline_size", 8)
	_banner_label.visible = false
	root_control.add_child(_banner_label)
	_banner_detail.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_banner_detail.offset_bottom = 52.0
	_banner_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_detail.add_theme_font_override("font", GameConfig.display_font)
	_banner_detail.add_theme_font_size_override("font_size", 34)
	_banner_detail.add_theme_constant_override("outline_size", 10)
	_banner_detail.add_theme_color_override("font_outline_color", Color("091122"))
	_banner_label.add_child(_banner_detail)

	# =====================================================================
	# 7. 최하단 슬림 중계 티커 바 + 터치 디버거
	# =====================================================================
	_ticker_panel = PanelContainer.new()
	UiThemeHelper.montage(_ticker_panel,2,0.11,4)
	_ticker_panel.anchor_left = 0.0
	_ticker_panel.anchor_right = 1.0
	_ticker_panel.anchor_top = 1.0
	_ticker_panel.anchor_bottom = 1.0
	_ticker_panel.offset_left = 12.0
	_ticker_panel.offset_right = -12.0
	_ticker_panel.offset_top = -44.0
	_ticker_panel.offset_bottom = -6.0
	_ticker_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.05, 0.08, 0.13, 0.82), Color(1.0, 1.0, 1.0, 0.15), 6))
	root_control.add_child(_ticker_panel)

	var ticker_row := HBoxContainer.new()
	ticker_row.add_theme_constant_override("separation", 8)
	_ticker_panel.add_child(ticker_row)
	var live := Label.new()
	live.text = "  LIVE   "
	live.add_theme_color_override("font_color", Color("61ebcf"))
	live.add_theme_font_size_override("font_size", 16)
	ticker_row.add_child(live)
	_pbp_label = Label.new()
	_pbp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pbp_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_pbp_label.text = "중계: 투수가 셋 포지션에서 사인을 교환합니다."
	_pbp_label.add_theme_font_size_override("font_size", 18)
	ticker_row.add_child(_pbp_label)

	touch_debug_overlay = MobileTouchDebugOverlay.new()
	root_control.add_child(touch_debug_overlay)

	for title: Label in [_batter_name_lbl, _pitcher_name_lbl, _inning_lbl, _home_score_lbl, _away_score_lbl, _banner_label, _pitch_hint]:
		title.add_theme_font_override("font", GameConfig.display_font)
	# 버튼이 없는 곳은 어디를 눌러도 스윙이 되도록, 존을 맨 뒤에 깔고 나머지 판은 터치를 통과시킨다
	root_control.move_child(strike_zone_widget, 0)
	for node: Node in root_control.find_children("*", "Control", true, false):
		if not (node is BaseButton or node == strike_zone_widget or node == base_diamond_widget):
			(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_batting_mode(true)


func select_swing_mode(mode_id: String) -> void:
	swing_mode = mode_id
	for id: String in _swing_mode_buttons.keys():
		if _swing_mode_buttons[id] is DiamondPitchButton:
			(_swing_mode_buttons[id] as DiamondPitchButton).set_selected(id == mode_id)
		else:
			_action_style(_swing_mode_buttons[id], id == mode_id)
	swing_mode_selected.emit(mode_id)


func set_gm_match_mode(enabled: bool, away_name: String, home_name: String) -> void:
	_bullpen_btn.visible = false # 실제 가시성은 update_context_actions에서 수비 READY 시에만 활성화
	_skip_btn.visible = enabled
	_away_name_cache = away_name
	_home_name_cache = home_name
	_away_name_lbl.text = away_name
	_home_name_lbl.text = home_name


func set_bullpen_mode(away: String, home: String, batter: PlayerData) -> void:
	set_gm_match_mode(false, away, home)
	set_batting_mode(false)
	_mode_toggle_btn.hide()
	_mission_btn.hide()
	_ibb_btn.disabled = true
	UiIcons.set_text(_exit_btn, "타자 변경")
	_round_button(_exit_btn, 90.0)
	_exit_btn.add_theme_font_size_override("font_size", 17)
	set_broadcast("자유 불펜  ·  #%d %s" % [batter.jersey_number(), batter.display_name], "기력 소모와 시즌 기록 반영 없이 연습합니다.")


func set_career_mode(is_batter: bool) -> void:
	for btn: Button in [_mode_toggle_btn, _skip_btn, _mission_btn, _sfx_btn, _exit_btn]:
		btn.visible = false
	_speed_btn.visible = not is_batter
	_menu_btn.visible = true
	_mound_btn.visible = not is_batter
	for btn: Button in [_speed_btn, _menu_btn, _mound_btn, _request_pitch_btn]:
		_round_button(btn, 80.0)
		btn.add_theme_font_size_override("font_size", 17)
	UiIcons.set_text(_mound_btn, "강판", "exit")


func set_speed_label(speed: int) -> void:
	var base: String = "%d배속" % maxi(1, speed)
	if InputModeManager.is_kbm():
		UiIcons.set_text(_speed_btn, base + " [F]", "speed")
	else:
		UiIcons.set_text(_speed_btn, base, "speed")


## 우리 팀 공격을 지켜보는 동안에는 조작 버튼을 치운다.
func set_watch_mode(on: bool) -> void:
	_watch.visible = on
	_skip_attack.visible = on and _menu_btn.visible and _is_batting_mode


func set_spectating(on: bool) -> void:
	_spectating = on
	set_watch_mode(on)
	_mound_btn.visible = not on and _speed_btn.visible and _menu_btn.visible
	if on:
		_request_pitch_btn.visible = false
		_batting_buttons_box.visible = false
		_pitch_controls_box.visible = false
		pitch_release_gauge.visible = false


## 화면을 덮는 큰 버튼 메뉴. items: [[버튼 글자, Callable], ...]
func menu_open() -> bool:
	return _menu_layer != null


func close_menu() -> void:
	if _menu_layer != null:
		_menu_layer.queue_free()
		_menu_layer = null


var _next_go := true

func show_run_action(go: bool) -> void:
	var btn := _run_buttons.get_child(0) as DiamondPitchButton
	if go == _next_go and not btn.text.is_empty():
		return
	_next_go = go
	btn.setup_action("전체 진루" if go else "전체 귀루", "speed" if go else "back", "Q" if go else "E", Color("0f6852" if go else "47362b"))

func set_run_buttons(on: bool) -> void:
	_run_buttons.visible = on
	if on:
		_batting_buttons_box.hide()
		_pitch_controls_box.hide()
		pitch_release_gauge.hide()
		_request_pitch_btn.hide()
	base_diamond_widget.set_runner_control(on)


const PA_NAMES := {
	"BB": "볼넷", "HBP": "사구", "SO": "삼진", "HOME_RUN": "홈런", "SINGLE": "안타",
	"DOUBLE": "2루타", "TRIPLE": "3루타", "ERROR": "실책", "DP": "병살", "SF": "희비",
	"SH": "희번", "GROUND_OUT": "땅볼", "FLY_OUT": "뜬공", "LINE_OUT": "직선타", "OUT": "아웃"
}


static func build_batting_chart(players: Dictionary, innings: int, pitchers: Array) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "BattingChart"
	scroll.custom_minimum_size = Vector2(1150, 490)
	var tables := VBoxContainer.new()
	tables.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tables.add_theme_constant_override("separation", 12)
	scroll.add_child(tables)
	var grid := GridContainer.new()
	grid.columns = innings + 1
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tables.add_child(grid)
	for col in grid.columns:
		_chart_cell(grid, "타순   선수" if col == 0 else "%d회" % col, Color("344969"), Color.WHITE)
	for slot in range(1, 10):
		for row: Dictionary in players.values():
			if int(row.slot) != slot:
				continue
			var bg := Color("172641") if slot % 2 else Color("1e304d")
			_chart_cell(grid, "%d   %s" % [slot, row.name], bg, Color.WHITE)
			for i in range(1, innings + 1):
				var lines := PackedStringArray()
				var ink := Color("c2cfe1")
				for pa: Dictionary in row.results.get(str(i), []):
					var code: String = pa.code
					var rbi: int = int(pa.rbi)
					var result: String = PA_NAMES.get(code, code)
					lines.append(result + (" %d타점" % rbi if rbi > 0 else ""))
					if code == "HOME_RUN":
						ink = UiThemeHelper.COL_GOLD
					elif (rbi > 0 or code in ["SINGLE", "DOUBLE", "TRIPLE"]) and ink != UiThemeHelper.COL_GOLD:
						ink = Color("76f5ce")
				_chart_cell(grid, "\n".join(lines), bg, ink)
	var pitching := GridContainer.new()
	pitching.columns = 10
	pitching.add_theme_constant_override("h_separation", 2)
	pitching.add_theme_constant_override("v_separation", 2)
	tables.add_child(pitching)
	for title: String in ["투수 기록", "이닝", "투구 수", "타자", "피안타", "피홈런", "사사구", "탈삼진", "실점", "자책"]:
		_chart_cell(pitching, title, Color("344969"), UiThemeHelper.COL_GOLD)
	for app: Dictionary in pitchers:
		var line := PitchingLine.new()
		line.outs = app.outs
		for value: Variant in [app.p.display_name if app.has("p") else app.name, line.ip_display(), app.pitches, app.bf, app.h, app.hr, app.walks, app.so, app.r, app.er]:
			_chart_cell(pitching, str(value), Color("172641"), Color.WHITE)
	return scroll


static func _chart_cell(grid: GridContainer, text: String, bg: Color, ink: Color) -> void:
	var cell := Label.new()
	cell.text = text
	cell.custom_minimum_size = Vector2(170 if grid.get_child_count() % grid.columns == 0 else 78, 39)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.size_flags_vertical = Control.SIZE_FILL
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	cell.add_theme_stylebox_override("normal", style)
	var small := text.contains("타점")
	cell.add_theme_font_size_override("font_size", (15 if grid.columns > 10 else 17) if small else 21)
	cell.add_theme_color_override("font_color", ink)
	grid.add_child(cell)


static func build_box_score(record: Dictionary, away: String, home: String) -> GridContainer:
	var grid := GridContainer.new()
	grid.name = "BoxScore"
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var innings := maxi(9, maxi(record.away_line.size(), record.home_line.size()))
	grid.columns = innings + 4
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	var header: Array = ["박스 스코어"]
	for i in range(1, innings + 1):
		header.append(i)
	header.append_array(["득점", "안타", "실책"])
	var rows: Array = [header]
	for side: String in ["away", "home"]:
		var line: Array = record[side + "_line"]
		var row: Array = [away if side == "away" else home]
		for i in range(innings):
			row.append(str(line[i]) if i < line.size() else "X")
		row.append_array([record[side + "_runs"], record[side + "_hits"], record[side + "_errors"]])
		rows.append(row)
	for r in range(rows.size()):
		for col in range(grid.columns):
			var total := col == innings + 1
			var cell := Label.new()
			cell.text = str(rows[r][col])
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cell.custom_minimum_size = Vector2(162 if col == 0 else (80 if col > innings else 54), 48 if r == 0 else 62)
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color("344969") if r == 0 else Color("172641")
			if total:
				bg.bg_color = UiThemeHelper.COL_GOLD
			cell.add_theme_stylebox_override("normal", bg)
			cell.add_theme_font_size_override("font_size", 21 if r == 0 else 26)
			cell.add_theme_color_override("font_color", Color("101b32") if total else Color.WHITE)
			grid.add_child(cell)
	return grid


func show_menu(title: String, body: String, items: Array, content: Control = null, title_color: Color = UiThemeHelper.COL_GOLD) -> void:
	if _menu_layer != null:
		_menu_layer.queue_free()
	_menu_layer = ColorRect.new()
	(_menu_layer as ColorRect).color = Color(0.02, 0.04, 0.08, 0.82)
	_menu_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	root_control.add_child(_menu_layer)
	if content is VBoxContainer and content.has_meta("postgame"):
		UiThemeHelper.montage(_menu_layer,2,0.27)
	var v: VBoxContainer = VBoxContainer.new()
	v.anchor_left = 0.5
	v.anchor_right = 0.5
	v.anchor_top = 0.5
	v.anchor_bottom = 0.5
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.custom_minimum_size = Vector2(460.0, 0.0)
	v.add_theme_constant_override("separation", 14)
	_menu_layer.add_child(v)
	for pair: Array in [[title, 40, title_color], [body, 24, Color.WHITE]]:
		if pair[0] == "":
			continue
		var lbl: Label = Label.new()
		lbl.text = String(pair[0])
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", int(pair[1]))
		lbl.add_theme_color_override("font_color", pair[2] as Color)
		v.add_child(lbl)
		if content != null and v.get_child_count() == 1:
			v.add_child(content)
	var actions: Container = v
	if content != null:
		actions = HBoxContainer.new()
		v.add_child(actions)
	for item: Array in items:
		var btn: Button = UiThemeHelper.make_big_button(String(item[0]), Color(0.17, 0.34, 0.58, 0.98), Vector2(258 if items.size()>=4 else (300.0 if items.size()>2 and content!=null else 460.0), 76.0), 25 if items.size()>=4 else 28)
		var action: Callable = item[1] as Callable
		btn.pressed.connect(func() -> void:
			get_tree().paused = false
			_menu_layer.queue_free()
			_menu_layer = null
			action.call()
		)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(btn)


var _velocity_factor: float = 1.0 # 지친 만큼 예상 구속도 낮춰 보여준다


func set_pitcher_energy(ratio: float, pitches: int) -> void:
	_velocity_factor = PitchAndBatPhysics.fatigue_velocity_factor(ratio)
	_stamina_bar.value = clampf(ratio, 0.0, 1.0) * 100.0
	var label := "한계" if ratio < 0.2 else ("피로" if ratio < 0.4 else "투구 체력")
	_stamina_lbl.text = "       투구 %d개    %s %d%%" % [pitches, label, roundi(_stamina_bar.value)]
	if ratio < 0.3:
		_stamina_lbl.text = "      %s %d%%   구속·제구↓" % [label, roundi(_stamina_bar.value)]
	_stamina_lbl.add_theme_color_override("font_color", Color("ffbd68") if ratio < 0.3 else Color("71f5d1"))


## 현재 경기 상황(공수·주자·아웃·벤치·불펜·대기상태)에 따라 실행 가능한 작전 버튼만 표시한다.
func update_context_actions(ctx: Dictionary) -> void:
	var is_ready: bool = bool(ctx.get("is_ready", false))
	_set_pitch_ready(is_ready)
	var is_bat: bool = bool(ctx.get("is_batting", false))
	var is_gm: bool = bool(ctx.get("is_gm_match", false))
	var b1: bool = bool(ctx.get("base1", false))
	var b2: bool = bool(ctx.get("base2", false))
	var b3: bool = bool(ctx.get("base3", false))
	var outs_n: int = int(ctx.get("outs", 0))
	var bench_cnt: int = int(ctx.get("bench_batters", 0))
	var bp_cnt: int = int(ctx.get("bullpen_pitchers", 0))
	var infield_on: bool = bool(ctx.get("infield_in", false))

	var can_steal: bool = is_ready and is_bat and int(ctx.get("steal_base", 0)) > 0
	var can_ph: bool = is_ready and is_bat and is_gm and bench_cnt > 0
	var can_pr: bool = is_ready and is_bat and is_gm and (b1 or b2 or b3) and bench_cnt > 0
	var can_ibb: bool = not _ibb_btn.disabled and is_ready and (not is_bat) and ((not b1) or b2 or b3)
	var can_infield_in: bool = is_ready and (not is_bat) and b3 and outs_n < 2
	var can_bullpen: bool = is_ready and (not is_bat) and is_gm and bp_cnt > 0

	base_diamond_widget.pickoff_enabled = (is_ready or bool(ctx.get("windup", false))) and not is_bat and (b1 or b2 or b3)
	_steal_btn.visible = can_steal
	_pinch_hit_btn.visible = can_ph
	_pinch_run_btn.visible = can_pr
	_ibb_btn.visible = can_ibb
	_infield_in_btn.visible = can_infield_in
	if _infield_in_btn.button_pressed != infield_on:
		_infield_in_btn.set_pressed_no_signal(infield_on)
		_infield_in_btn.text = "전진 ON" if infield_on else "전진수비"
	_bullpen_btn.visible = can_bullpen
	_tactical_bar.visible = can_steal or can_ph or can_pr or can_ibb or can_infield_in


func get_tactical_visibility() -> Dictionary:
	return {
		"bar": _tactical_bar.visible,
		"steal": _steal_btn.visible,
		"pinch_hit": _pinch_hit_btn.visible,
		"pinch_run": _pinch_run_btn.visible,
		"ibb": _ibb_btn.visible,
		"infield_in": _infield_in_btn.visible,
		"bullpen": _bullpen_btn.visible,
	}


func set_batting_mode(is_batting: bool) -> void:
	if _is_batting_mode != is_batting:
		pitch_release_gauge.cancel_charge()
		_pitch_hint.text = "구종을 눌러 시작"
	_is_batting_mode = is_batting
	UiIcons.set_text(_mode_toggle_btn, "투수로" if is_batting else "타자로")
	_batter_card.visible = not is_batting
	_pitcher_card.visible = is_batting
	_request_pitch_btn.visible = is_batting
	_batting_buttons_box.visible = is_batting
	_pitch_controls_box.visible = not is_batting
	pitch_release_gauge.visible = not is_batting
	strike_zone_widget.set_mode(StrikeZoneWidget.ZoneMode.BATTING if is_batting else StrikeZoneWidget.ZoneMode.PITCHING)
	strike_zone_widget.custom_minimum_size = Vector2(210.0, 252.0) # 타석에서 줄인 최소 크기를 투구 화면에 되돌린다
	# 타격 시에는 손가락으로 코스를 정확히 누를 수 있도록 존을 키운다
	var half: Vector2 = Vector2(160.0, 192.0) if is_batting else Vector2(105.0, 125.0)
	var center_y: float = 30.0 if is_batting else 19.0
	strike_zone_widget.offset_left = -half.x
	strike_zone_widget.offset_right = half.x
	strike_zone_widget.offset_top = center_y - half.y
	strike_zone_widget.offset_bottom = center_y + half.y
	_place_cards()


# 포수 쪽에서 볼 때 우타자는 화면 왼편이다. 버튼은 고정하고 기록만 옮긴다.
func _place_cards() -> void:
	if _left_top == null or _right_top == null:
		return
	var opposite := AthleteRig.enabled and not _left_batter and _is_batting_mode and not ResponsiveLayout.is_portrait(root_control)
	var safe := -_right_top.offset_right if opposite else 12.0 + _safe_card_margin.x
	_left_top.grow_horizontal = Control.GROW_DIRECTION_BEGIN if opposite else Control.GROW_DIRECTION_END
	_left_top.anchor_left = 1.0 if opposite else 0.0
	_left_top.anchor_right = _left_top.anchor_left
	_left_top.offset_left = -safe - 300 if opposite else safe
	_left_top.offset_right = -safe if opposite else safe + (264 if ResponsiveLayout.is_portrait(root_control) else 300)
	_left_top.offset_top = _safe_card_margin.y + (110.0 if opposite else 10.0)


func set_ceremony(active: bool) -> void:
	_in_ceremony = active
	_sync_play_cards()


var _tracking := false
var _in_ceremony := false
var _feedback_tween: Tween

var _duel_labels: Array[Label] = []

func _duel_detail(row: Control) -> Label:
	var line := Label.new()
	line.add_theme_font_size_override("font_size",20)
	line.add_theme_color_override("font_color",UiThemeHelper.ICE)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size.x = 280
	row.get_parent().add_child(line)
	_duel_labels.append(line)
	return line


func _fold_card(name_label: Label, rows: Array) -> void:
	var parent := name_label.get_parent()
	var line := HBoxContainer.new()
	parent.add_child(line)
	parent.move_child(line,0)
	name_label.reparent(line,false)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var toggle := Button.new()
	toggle.flat = true
	toggle.text = "상세 ＋"
	toggle.custom_minimum_size = Vector2(84,56)
	toggle.add_theme_font_size_override("font_size",20)
	toggle.add_theme_color_override("font_color",Color("8eeed8"))
	line.add_child(toggle)
	for detail: Control in rows:
		detail.hide()
	toggle.pressed.connect(func() -> void:
		var expanded: bool = not rows[0].visible
		for detail: Control in rows: detail.visible = expanded
		toggle.text = "접기 －" if expanded else "상세 ＋")
	name_label.mouse_filter = Control.MOUSE_FILTER_STOP
	name_label.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			toggle.pressed.emit())


func _sync_play_cards() -> void:
	_left_top.visible = not _in_ceremony and not _tracking and not (_is_batting_mode and contact_feedback_card.visible)



func set_free_batting() -> void:
	UiIcons.set_text(_exit_btn, "설정", "exit")
	set_broadcast("자유 타격", "타구를 확인한 뒤 다음 공을 연습하세요.")


func set_controls_for_tracking(is_wide_tracking: bool) -> void:
	_tracking = is_wide_tracking
	_sync_play_cards()
	_request_pitch_btn.visible = not _tracking and _is_batting_mode and not _spectating
	strike_zone_widget.visible = not is_wide_tracking
	pitch_release_gauge.visible = (not is_wide_tracking) and (not _is_batting_mode)
	_batting_buttons_box.visible = (not is_wide_tracking) and _is_batting_mode and not _spectating
	_pitch_controls_box.visible = (not is_wide_tracking) and (not _is_batting_mode)


var _shown_pitches: Array = []

func populate_pitch_repertoire(repertoire: Array[PitchTypeData], max_vel_kmh: float = 150.0) -> void:
	pitch_release_gauge.cancel_charge()
	_pitch_hint.text = "구종을 눌러 시작"
	var shown: Array = [max_vel_kmh, _tile_delta]
	for p: PitchTypeData in repertoire:
		shown.append_array([p.display_name, p.grade, p.velocity_ratio])
	if shown == _shown_pitches and not _pitch_buttons.is_empty(): # 같은 투수면 버튼을 다시 만들지 않는다
		pitch_release_gauge.set_expected_speed(max_vel_kmh * repertoire[0].velocity_ratio * _velocity_factor)
		_select_pitch_button(0)
		return
	_shown_pitches = shown
	for child: Node in _pitch_circle_grid.get_children():
		child.queue_free()
	_pitch_buttons.clear()
	# 정사각형 마름모 타일이 대각선으로 빈틈없이 맞물리도록 배치한다
	var columns: int = maxi(2, ceili(repertoire.size() / 3.0))
	var rows: int = ceili(repertoire.size() / float(columns))
	var tile_size: float = minf(116.0+_tile_delta,414.0/(columns+0.5)-4.0)
	var gap: float = 4.0
	var step_x: float = tile_size + gap
	var step_y: float = step_x * 0.5
	var total_w: float = columns * step_x + (step_x * 0.5 if rows > 1 else 0.0)
	var total_h: float = float(maxi(rows - 1, 0)) * step_y + tile_size
	_pitch_circle_grid.custom_minimum_size = Vector2(total_w, total_h)

	for i: int in range(repertoire.size()):
		var p: PitchTypeData = repertoire[i]
		var col: int = i % columns
		var row: int = i / columns
		var btn: DiamondPitchButton = DiamondPitchButton.new()
		btn.size = Vector2(tile_size, tile_size)
		btn.position = Vector2(col * step_x + (step_x * 0.5 if row % 2 == 1 else 0.0), row * step_y)
		var letter: String = PitchLessons.grade_letter(p.grade)
		btn.setup(p.display_name, letter, GRADE_COLORS[letter] as Color, i)
		btn.button_down.connect(_on_pitch_btn_down.bind(i, max_vel_kmh * p.velocity_ratio))
		_pitch_circle_grid.add_child(btn)
		_pitch_buttons.append(btn)

	if not _pitch_buttons.is_empty():
		pitch_release_gauge.set_expected_speed(max_vel_kmh * repertoire[0].velocity_ratio * _velocity_factor)
		_select_pitch_button(0)


func _select_pitch_button(idx: int) -> void:
	_selected_pitch_idx = idx
	for i: int in range(_pitch_buttons.size()):
		if _pitch_buttons[i] is DiamondPitchButton:
			(_pitch_buttons[i] as DiamondPitchButton).set_selected(i == idx)
		else:
			_action_style(_pitch_buttons[i], i == idx)
	pitch_type_selected.emit(idx)


func update_scoreboard(away_runs: int, home_runs: int, inning: int, is_top: bool, balls: int, strikes: int, outs: int, bases: Array[bool]) -> void:
	_away_name_lbl.text = _away_name_cache
	_home_name_lbl.text = _home_name_cache
	_away_score_lbl.text = str(away_runs)
	_home_score_lbl.text = str(home_runs)
	_inning_lbl.text = "%d\n%s" % [inning, "초" if is_top else "말"]
	if _scorebug_widget != null:
		_scorebug_widget.update_status(balls, strikes, outs, bases)
	if base_diamond_widget != null:
		base_diamond_widget.update_bases(bases)


var _hot_grid: Control = null
var _hot_zones: PackedInt32Array = PackedInt32Array()


## 투수 쪽에서 본 타자의 핫(빨강)·콜드(파랑) 존. 투구 화면처럼 좌우를 뒤집어 그린다
func _draw_hot_grid() -> void:
	if _hot_zones.size() != 9:
		return
	var cell: Vector2 = _hot_grid.size / 3.0
	for i: int in range(9):
		var col: Color = Color(1, 1, 1, 0.08)
		if _hot_zones[i] > 0:
			col = Color(0.95, 0.28, 0.24, 0.9)
		elif _hot_zones[i] < 0:
			col = Color(0.25, 0.55, 1.0, 0.9)
		_hot_grid.draw_rect(Rect2(cell * Vector2(2 - i % 3, i / 3), cell).grow(-1.0), col, true)


var _scout_grid: Control = null
var _scout_lbl: Label = null
var _scout_cells: Array[int] = []


## 타석에서 보는 상대 투수 성향. 많이 상대할수록 더 보인다 (주 무기 → 자주 던지는 코스 → 카운트별 성향)
func set_pitcher_scouting(pitcher: PlayerData, faced: int) -> void:
	var main: String = pitcher.pitch_repertoire[PitchTendency.out_pitch(pitcher)].display_name if not pitcher.pitch_repertoire.is_empty() else "직구"
	_scout_cells.clear()
	if faced >= PitchTendency.REVEAL_ZONES:
		_scout_cells = PitchTendency.favorite_cells(pitcher)
	_scout_grid.visible = not _scout_cells.is_empty()
	if faced >= PitchTendency.REVEAL_COUNT:
		_scout_lbl.text = PitchTendency.summary(pitcher)
	elif faced >= PitchTendency.REVEAL_ZONES:
		_scout_lbl.text = "주 무기 %s  ·  %d타석 상대 (%d타석이면 성향)" % [main, faced, PitchTendency.REVEAL_COUNT]
	else:
		_scout_lbl.text = "주 무기 %s  ·  %d타석 상대 (%d타석이면 코스)" % [main, faced, PitchTendency.REVEAL_ZONES]
	_scout_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_scout_grid.queue_redraw()


## 타자 쪽에서 본 존 3×3. 자주 던지는 칸이 진하다
func _draw_scout_grid() -> void:
	var cell: Vector2 = _scout_grid.size / 3.0
	for i: int in range(9):
		var rank: int = _scout_cells.find(i)
		var col: Color = Color(1.0, 0.42, 0.18, [0.95, 0.7, 0.5][rank]) if rank >= 0 else Color(1, 1, 1, 0.08)
		_scout_grid.draw_rect(Rect2(cell * Vector2(i % 3, i / 3), cell).grow(-1.0), col, true)


func update_matchup(pitcher: PlayerData, batter: PlayerData, history: String = "") -> void:
	var left := batter.bats == PlayerData.Handedness.LEFT
	if left != _left_batter:
		_left_batter = left
		_place_cards()
	var b_ovr: float = batter.overall()
	var b_g: Dictionary = _grade_letter(b_ovr)
	for line in _duel_labels:
		line.text = history if not history.is_empty() else "맞대결 기록 없음"
	var badge := history.get_slice(" ", 0)
	var tag := badge + " · " if badge in ["천적", "우세"] else ""
	_batter_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_batter_name_lbl.text = "       %s · %s%s" % [batter.display_name, tag, batter.play_profile()]
	_batter_grade_lbl.text = String(b_g["txt"])
	_batter_grade_lbl.add_theme_color_override("font_color", b_g["col"] as Color)
	_set_stats(_batter_stats, [batter.contact, batter.power, batter.speed, batter.fielding, batter.eye, floori(b_ovr)])
	_hot_zones = HotColdZones.zones(batter)
	_hot_grid.queue_redraw()

	var p_ovr: float = pitcher.overall()
	var p_g: Dictionary = _grade_letter(p_ovr)
	_pitcher_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_pitcher_name_lbl.text = "       %s · %s %s%s" % [pitcher.display_name, "좌" if pitcher.throws == PlayerData.Handedness.LEFT else "우", tag, pitcher.play_profile()]
	_pitcher_grade_lbl.text = String(p_g["txt"])
	_pitcher_grade_lbl.add_theme_color_override("font_color", p_g["col"] as Color)
	_set_stats(_pitcher_stats, [pitcher.control, pitcher.velocity, pitcher.stuff, pitcher.movement, pitcher.stamina, pitcher.composure, floori(p_ovr)])


func _stat_columns(row: HBoxContainer, names: Array[String]) -> Array[Label]:
	var values: Array[Label] = []
	row.add_theme_constant_override("separation", 3)
	for title: String in names:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		row.add_child(col)
		var key := Label.new()
		key.text = title
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key.add_theme_color_override("font_color", Color("abc2d9"))
		key.add_theme_font_size_override("font_size", 20)
		col.add_child(key)
		var value := Label.new()
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 20)
		col.add_child(value)
		values.append(value)
	return values


func _set_stats(labels: Array[Label], values: Array[int]) -> void:
	for i: int in range(labels.size()):
		labels[i].text = str(values[i])
		labels[i].add_theme_color_override("font_color", Color("78eed4") if values[i] >= 80 else Color.WHITE)


func show_contact_feedback(pitch_name: String, speed_kmh: float, ball_norm: Vector2, is_strike: bool, pci_norm: Vector2, timing_err: float, batted_info: Dictionary) -> void:
	if contact_feedback_card != null:
		# 스윙 장면을 가리지 않도록 조금 늦게 띄운다
		if _feedback_tween and _feedback_tween.is_valid(): _feedback_tween.kill()
		contact_feedback_card.modulate.a = 1
		var tw: Tween = contact_feedback_card.create_tween()
		_feedback_tween = tw
		tw.tween_interval(0.4)
		tw.tween_callback(contact_feedback_card.show_feedback.bind(pitch_name, speed_kmh, ball_norm, is_strike, pci_norm, timing_err, batted_info))
		tw.tween_interval(1.65)
		tw.tween_property(contact_feedback_card,"modulate:a",0.0,0.2)
		tw.tween_callback(contact_feedback_card.hide)


func set_broadcast(statcast_text: String, pbp_text: String) -> void:
	if not pbp_text.is_empty():
		if statcast_text.is_empty() or pbp_text == statcast_text or pbp_text.contains(statcast_text):
			_pbp_label.text = pbp_text
		elif statcast_text.contains(pbp_text):
			_pbp_label.text = statcast_text
		else:
			_pbp_label.text = "%s  |  %s" % [statcast_text, pbp_text]
	elif not statcast_text.is_empty():
		_pbp_label.text = statcast_text


func show_hr_leaders(league: LeagueState, focus: PlayerData) -> void:
	var ids: Array[String] = []
	for id: String in league.season_batting:
		if league.season_batting[id].hr > 0 and league.get_player(id) != null:
			ids.append(id)
	if not ids.has(focus.player_id):
		ids.append(focus.player_id)
	var totals := {}
	for id: String in ids:
		totals[id] = league.season_batting[id].hr if league.season_batting.has(id) else 0
	ids.sort_custom(func(a: String, b: String) -> bool:
		var diff: int = totals[a] - totals[b]
		if diff != 0:
			return diff > 0
		if a == focus.player_id or b == focus.player_id:
			return a != b and a == focus.player_id
		return a < b
	)
	_hr_panel = PanelContainer.new()
	_hr_panel.position = Vector2(12, 220)
	_hr_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hr_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color("081629ef")))
	root_control.add_child(_hr_panel)
	var list := VBoxContainer.new()
	_hr_panel.add_child(list)
	var title := Label.new()
	title.text = "리그 홈런 순위"
	title.add_theme_font_size_override("font_size", 23)
	title.add_theme_color_override("font_color", Color("89ecdc"))
	list.add_child(title)
	var rank := 0
	var previous := -1
	for i in ids.size():
		var player := league.get_player(ids[i])
		var hr: int = totals[ids[i]]
		if hr != previous:
			rank = i + 1
			previous = hr
		if i >= 5:
			if player != focus:
				continue
			list.add_child(HSeparator.new())
		var row := HBoxContainer.new()
		list.add_child(row)
		var team := league.get_team(player.team_id)
		var values := [str(rank), player.display_name, team.short_name if team else "", "%d개" % hr]
		for j in values.size():
			var cell := Label.new()
			cell.text = values[j]
			cell.custom_minimum_size.x = [40, 92, 86, 54][j]
			cell.add_theme_font_size_override("font_size", 21 if j != 2 else 17)
			cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if j == 3 else HORIZONTAL_ALIGNMENT_LEFT
			cell.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD if player == focus else Color.WHITE)
			row.add_child(cell)


## 공이 미트에 꽂힌 뒤 구속을 화면 가운데에 잠깐 크게 보여준다
func show_pitch_speed(kmh: float) -> void:
	var lbl := Label.new()
	lbl.text = "%d km/h" % roundi(kmh)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	lbl.grow_vertical = Control.GROW_DIRECTION_BOTH
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", _call_font)
	lbl.add_theme_font_size_override("font_size", 34)
	lbl.anchor_top = 0.075
	lbl.anchor_bottom = 0.075
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.14, 0.95))
	lbl.add_theme_constant_override("outline_size", 6)
	root_control.add_child(lbl)
	var tw := lbl.create_tween()
	tw.tween_interval(0.9)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.3)
	tw.tween_callback(lbl.queue_free)


## 업적 달성과 특별한 경기 안내: 판정 글씨와 겹치지 않게 타자 카드 아래에 금색 띠로 3초쯤 보여준다. 조작은 막지 않는다.
func show_feat(text: String) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiThemeHelper.b_box(Color("795116"), 14, 0))
	var label := Label.new()
	label.text = "★  " + text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", GameConfig.display_font)
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
	panel.add_child(label)
	root_control.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 176.0
	var tw := panel.create_tween().set_ignore_time_scale()
	tw.tween_property(panel, "scale", Vector2.ONE, 0.25).from(Vector2(0.7, 0.7)).set_trans(Tween.TRANS_BACK)
	tw.tween_interval(3.0)
	tw.tween_property(panel, "modulate:a", 0.0, 0.4)
	tw.tween_callback(panel.queue_free)
	panel.resized.connect(func() -> void: panel.pivot_offset = panel.size * 0.5)


func show_banner(text: String, col: Color = Color(1.0, 0.90, 0.22, 1.0), hold_sec: float = 1.6, detail: String = "") -> void:
	if _hr_panel != null:
		_hr_panel.queue_free()
		_hr_panel = null
	# 영어 판정은 화면 가운데 위에 크고 기울게, 나머지 안내는 위쪽에 작게 쓴다
	var call: bool = text != "" and text == text.to_upper() and text.unicode_at(0) < 128 and not "0123456789".contains(text[0])
	if text in ["OUT", "STRIKE OUT", "DOUBLE PLAY", "TRIPLE PLAY", "FOUL OUT"]:
		col = Color("ff3b30")
	elif text == "SAFE":
		col = Color("2fe06f")
	_banner_label.text = text
	_banner_detail.text = detail
	_banner_detail.visible = not detail.is_empty()
	_banner_label.add_theme_font_override("font", _call_font if call else GameConfig.display_font)
	_banner_label.add_theme_font_size_override("font_size", (54 if text.length() <= 10 else 42) if call else 25)
	_banner_label.add_theme_constant_override("outline_size", 9 if call else 5)
	_banner_label.offset_top = 92.0 if call else 12.0
	_banner_label.offset_bottom = 196.0 if call else 60.0
	_banner_label.add_theme_color_override("font_color", col)
	_banner_label.visible = true
	_banner_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_label.pivot_offset = Vector2(280.0, 52.0)
	_banner_label.scale = Vector2.ONE * (1.12 if call else 1.0)
	_banner_tween.tween_property(_banner_label, "scale", Vector2.ONE, 0.14).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(hold_sec)
	_banner_tween.tween_property(_banner_label, "modulate:a", 0.0, 0.35)
	_banner_tween.tween_callback(func() -> void:
		_banner_label.visible = false
		if _hr_panel != null:
			_hr_panel.queue_free()
			_hr_panel = null
	)


func _on_mode_toggle_pressed() -> void:
	set_batting_mode(not _is_batting_mode)
	control_mode_toggled.emit(_is_batting_mode)


## 첫 번째 누름: 게이지 시작, 두 번째 누름: 그 자리의 힘으로 투구
# 첫 탭은 기존 게이지를 시작한다. 누른 채 이동한 손가락만 릴리스까지 추적한다.
var _aim_finger := -1
var _down_at := Vector2.ZERO
var _origin_aim := Vector2.ZERO
var _drag_pitch := false

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and _aim_finger == -1:
		if _is_batting_mode or not _pitch_controls_box.is_visible_in_tree() or menu_open(): return
		for btn: Button in _pitch_buttons:
			if btn.disabled or not btn.is_visible_in_tree(): continue
			var offset: Vector2 = (event.position-btn.global_position)/btn.size-Vector2(0.5,0.5)
			if absf(offset.x)+absf(offset.y)>0.5: continue
			_aim_finger = event.index
			_down_at = event.position
			_origin_aim = strike_zone_widget.pitch_target_norm
			_drag_pitch = false
			break
	elif event is InputEventScreenDrag and event.index == _aim_finger and pitch_release_gauge.is_charging():
		var delta: Vector2 = event.position-_down_at
		if delta.length()>20: _drag_pitch = true
		if _drag_pitch:
			strike_zone_widget.set_pitch_target(_origin_aim+delta*Vector2(1,-1)/112.0)
			_pitch_hint.text = "놓기 투구 · 원위치 취소"
	elif event is InputEventScreenTouch and not event.pressed and event.index == _aim_finger:
		_aim_finger = -1
		if not pitch_release_gauge.is_charging(): return
		if event.canceled or (_drag_pitch and event.position.distance_to(_down_at)<18):
			pitch_release_gauge.cancel_charge()
			strike_zone_widget.set_pitch_target(_origin_aim)
			_pitch_hint.text = "구종을 눌러 시작"
		elif _drag_pitch:
			pitch_release_gauge.release_pitch()


func _on_pitch_btn_down(idx: int, speed: float) -> void:
	if _is_batting_mode or _pitch_buttons[idx].disabled:
		return
	if pitch_release_gauge.is_charging() and _selected_pitch_idx == idx:
		pitch_release_gauge.release_pitch()
	else:
		pitch_release_gauge.set_expected_speed(speed * _velocity_factor)
		_select_pitch_button(idx)
		pitch_release_gauge.start_charge(PitchReleaseGauge.SPEED_MATCH)
		_pitch_hint.text = "%s 한 번 더! [Space]" % _pitch_buttons[idx].text if InputModeManager.is_kbm() else "다시 탭 또는 끌어서 놓기"


func trigger_pitch_hotkey(idx: int) -> void:
	if idx < 0 or idx >= _pitch_buttons.size() or _pitch_buttons[idx].disabled or _is_batting_mode:
		return
	_pitch_buttons[idx].button_down.emit()


func trigger_selected_pitch() -> void:
	trigger_pitch_hotkey(_selected_pitch_idx)


func _set_pitch_ready(ready_now: bool) -> void:
	for btn: Button in _pitch_buttons:
		btn.disabled = not ready_now
	strike_zone_widget.aim_enabled = ready_now
	if not ready_now and pitch_release_gauge.is_charging():
		pitch_release_gauge.cancel_charge()
	if not pitch_release_gauge.is_charging():
		if ready_now:
			_pitch_hint.text = "구종[1~9] · [Space] 투구" if InputModeManager.is_kbm() else "구종을 눌러 시작"
		else:
			_pitch_hint.text = ""


func _on_input_mode_changed(_new_mode: int) -> void:
	_refresh_input_mode_ui()


func _refresh_input_mode_ui() -> void:
	var kbm: bool = InputModeManager.is_kbm() and GameConfig.show_hotkey_hints
	for mode_id: String in _swing_mode_buttons.keys():
		var btn: Button = _swing_mode_buttons[mode_id] as Button
		btn.queue_redraw()
	if _run_buttons != null:
		for child: Node in _run_buttons.get_children():
			if child is Control:
				(child as Control).queue_redraw()
	for pbtn: Button in _pitch_buttons:
		pbtn.queue_redraw()
	if _pitch_hint != null and not _pitch_hint.text.is_empty():
		if pitch_release_gauge != null and pitch_release_gauge.is_charging() and _selected_pitch_idx < _pitch_buttons.size():
			_pitch_hint.text = "%s 한 번 더! [Space]" % _pitch_buttons[_selected_pitch_idx].text if kbm else "%s 한 번 더!" % _pitch_buttons[_selected_pitch_idx].text
		else:
			_pitch_hint.text = "구종[1~9] · [Space] 투구" if kbm else "구종을 눌러 시작"


func _apply_responsive_layout() -> void:
	if root_control == null or not is_inside_tree():
		return
	var vp: Vector2 = ResponsiveLayout.viewport_size(root_control)
	var win_size: Vector2i = DisplayServer.window_get_size()
	var safe_l: float = 0.0
	var safe_r: float = 0.0
	var safe_t: float = 0.0
	var safe_b: float = 0.0
	if win_size.x > 0 and win_size.y > 0:
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		if safe.size.x > 0 and safe.size.y > 0:
			var sx: float = vp.x / float(win_size.x)
			var sy: float = vp.y / float(win_size.y)
			safe_l = maxf(0.0, float(safe.position.x) * sx)
			safe_t = maxf(0.0, float(safe.position.y) * sy)
			safe_r = maxf(0.0, float(win_size.x - (safe.position.x + safe.size.x)) * sx)
			safe_b = maxf(0.0, float(win_size.y - (safe.position.y + safe.size.y)) * sy)

	var portrait_mode: bool = ResponsiveLayout.is_portrait(root_control)
	_safe_card_margin = Vector2(safe_l,safe_t)
	if _right_top != null:
		_right_top.offset_right = -(12.0 + safe_r)
		_right_top.offset_top = 10.0 + safe_t
	_place_cards()
	if contact_feedback_card != null:
		var cf_w: float = 224.0 if portrait_mode else 260.0
		contact_feedback_card.offset_left = -(14.0 + safe_r + cf_w)
		contact_feedback_card.offset_right = -(14.0 + safe_r)
		contact_feedback_card.offset_top = 92.0 + safe_t
		contact_feedback_card.offset_bottom = 289.0 + safe_t
	if batter_intro != null:
		batter_intro.position = Vector2(12.0 + safe_l, 244.0 + safe_t) if portrait_mode else Vector2(336.0 + safe_l, 12.0 + safe_t)
	if _tactical_bar != null:
		_tactical_bar.position = Vector2(16.0 + safe_l, 260.0 + safe_t) if portrait_mode else Vector2(16.0 + safe_l, 232.0 + safe_t)
	if _ticker_panel != null:
		_ticker_panel.offset_left = 12.0 + safe_l
		_ticker_panel.offset_right = -(12.0 + safe_r)
		_ticker_panel.offset_top = -(44.0 + safe_b)
		_ticker_panel.offset_bottom = -(6.0 + safe_b)
	if base_diamond_widget != null and not base_diamond_widget.live:
		var bd_w: float = 188.0 if portrait_mode else 214.0
		base_diamond_widget.offset_left = -14.0-safe_r-bd_w if _left_controls else 14.0 + safe_l
		base_diamond_widget.offset_right = base_diamond_widget.offset_left + bd_w
		base_diamond_widget.offset_top = -(175.0 + safe_b)
		base_diamond_widget.offset_bottom = -(55.0 + safe_b)
	if _left_controls:
		var run := _run_buttons.get_child(0) as Control
		run.offset_left = 68 + safe_l
		run.offset_right = 204 + safe_l
	var side_margin: float = _inset+((safe_l if _left_controls else safe_r))
	_batting_buttons_box.offset_bottom = -52-safe_b-_lift
	_batting_buttons_box.offset_top = _batting_buttons_box.offset_bottom-(188+_tile_delta*1.5)
	_batting_buttons_box.offset_left = 16+side_margin if _left_controls else -(268+side_margin+2*_tile_delta)
	_batting_buttons_box.offset_right = _batting_buttons_box.offset_left+252+2*_tile_delta
	_pitch_controls_box.offset_left = 14+side_margin if _left_controls else -(316+side_margin)
	_pitch_controls_box.offset_right = _pitch_controls_box.offset_left+302
	_pitch_controls_box.offset_bottom = -53-safe_b-_lift
	_pitch_controls_box.offset_top = _pitch_controls_box.offset_bottom-185
	if _menu_btn != null:
		var kbm_menu: String = "메뉴[Esc]" if InputModeManager.is_kbm() else "메뉴"
		if _menu_btn.visible:
			UiIcons.set_text(_menu_btn, kbm_menu, "menu")

	# 타격/투구 존 중앙 위치·크기 재적용
	if strike_zone_widget != null and pitch_release_gauge != null:
		var half: Vector2 = Vector2(160.0, 192.0) if _is_batting_mode else Vector2(105.0, 125.0)
		var center_y: float = 30.0 if _is_batting_mode else 19.0
		strike_zone_widget.offset_left = -half.x
		strike_zone_widget.offset_right = half.x
		strike_zone_widget.offset_top = center_y - half.y
		strike_zone_widget.offset_bottom = center_y + half.y

static func layout_settings(owner: Control) -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://touch.cfg")
	var dlg := AcceptDialog.new()
	owner.add_child(dlg)
	dlg.title = "경기 조작 배치  ·  투구 화면 미리보기"
	dlg.ok_button_text = "저장"
	dlg.get_ok_button().custom_minimum_size = Vector2(170,62)
	dlg.add_cancel_button("취소").custom_minimum_size = Vector2(170,62)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",18)
	dlg.add_child(row)
	row.add_child(box)
	var preview := Control.new()
	preview.custom_minimum_size = Vector2(460,280)
	preview.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(preview)
	var controls := {}
	for spec in [["left","주 조작 손",["오른손","왼손"],0],["size","버튼 크기",["작게","기본","크게"],1],["inset","좌우 여백",["기본","안쪽","더 안쪽"],0],["lift","높이",["기본","위로","더 위로"],0],["compact","투구 중 선수 카드",["유지","자동 숨김"],1]]:
		var opt := OptionButton.new()
		opt.custom_minimum_size = Vector2(410,61)
		opt.add_theme_font_size_override("font_size",23)
		opt.get_popup().add_theme_font_size_override("font_size",23)
		opt.get_popup().add_theme_constant_override("v_separation",24)
		for label in spec[2]: opt.add_item(spec[1]+"     ·     "+label)
		opt.select(int(cfg.get_value("touch",spec[0],spec[3])))
		controls[spec[0]]=opt
		opt.item_selected.connect(func(_i: int) -> void: preview.queue_redraw())
		box.add_child(opt)
	preview.draw.connect(func() -> void:
		var k := preview.size.x/1280.0
		preview.draw_set_transform(Vector2.ZERO,0,Vector2.ONE*k)
		preview.draw_rect(Rect2(0,0,1280,720),Color("395f57"))
		preview.draw_colored_polygon(PackedVector2Array([Vector2(640,668),Vector2(348,410),Vector2(640,164),Vector2(932,410)]),Color("b58965"))
		preview.draw_rect(Rect2(560,274,160,190),Color.WHITE,false,5)
		preview.draw_rect(Rect2(14,12,308,60),UiThemeHelper.COBALT)
		if controls.compact.selected==0: preview.draw_rect(Rect2(14,78,308,92),Color("849fd1"))
		var left: bool = controls.left.selected==1
		var margin := 14+22*int(controls.inset.selected)
		var step := 120+8*(int(controls.size.selected)-1)
		var x := margin if left else 1280-margin-maxi(302,step*5/2)
		var y := 667-18*int(controls.lift.selected)-step*2
		for i in 5:
			var pt := Vector2(x+step*(0.5+i%2+0.5*((i/2)%2)),y+step*(0.5+0.5*(i/2)))
			var dx := Vector2.RIGHT*(step-4)*0.5
			var dy := Vector2.DOWN*(step-4)*0.5
			preview.draw_colored_polygon(PackedVector2Array([pt-dx,pt-dy,pt+dx,pt+dy]),Color.GOLD if i==0 else Color("94ceec"))
		preview.draw_circle(Vector2(1150 if left else 130,588),70,Color("223750"))
		preview.draw_set_transform(Vector2.ZERO)
		preview.draw_string(GameConfig.display_font,Vector2(0,277),"투구 중  ·  구종 5개 기준",HORIZONTAL_ALIGNMENT_CENTER,460,18,Color.WHITE))
	dlg.confirmed.connect(func() -> void:
		for key in controls:
			cfg.set_value("touch",key,controls[key].selected)
		cfg.save("user://touch.cfg"))
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(956,518),0.95)
