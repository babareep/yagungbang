class_name CareerDashboardController
extends Control
## 선수 커리어 모드 통합 UI:
## - 캐릭터 생성 -> 신인 드래프트(입단 수락 vs 지명 포기 대학 진학)
## - 대학 육성 시뮬레이션(2학년 종료 얼리 드래프트 / 4년제 대졸 재도전)
## - 프로 시즌(2군 -> 1군 콜업 -> 3D 본인 타석/등판 출전 -> 연봉/FA/한국시리즈)
## - 유저 능동적 사건 유발 메뉴 5종 + JSON 시나리오 선택지 팝업 연동

# 프로 시즌 화면: 홈·메뉴 + _pro_tabs 하위 화면(0~3)
const PAGE_HOME: int = -2
const B_BLUE: Color = Color("275AB8") # 훈련·메뉴 타일
const PAGE_MENU: int = -1
const PAGE_INFO: int = 0
const PAGE_TRAITS: int = 1
const PAGE_ISSUES: int = 2
const PAGE_CONTRACT: int = 3
const PAGE_TEAM: int = 4
const PAGE_HELP: int = 5
const PAGE_GROWTH := 6
const PAGE_ANALYSIS := 7
const PAGE_ACHIEVE := 8
const PAGE_MATES := 9
const PAGE_LEGENDS := 10
var _analysis := preload("res://scripts/ui/player_report.gd").new()
var _footer := HBoxContainer.new()
var _sections := HBoxContainer.new()
var _return_page := PAGE_MENU
var _growth := VBoxContainer.new()
var _achieve := HBoxContainer.new()
var _legends := HBoxContainer.new()
var _legend_key := 0
var _legend_club := false
var _mates := HBoxContainer.new()
var _mate: PlayerData = null # 동료 화면에서 고른 선수
var _mate_pitchers := false
var _mate_scroll := 0
var _mate_note := "" # 방금 한 합동 훈련 결과
var _menu_notes: Array[Label] = []

var _mgr: CareerManager = null
var _event_dialog: EventPopupDialog = null
var _alert_dialog: AcceptDialog = null
var _player_dialog: AcceptDialog = null
var _player_radar: KboRadarChart = null
var _player_lbl: Label = null
var _save_dialog: SaveLoadDialog = null

# 단계별 패널 컨테이너
var _create_panel: MarginContainer = null
var _draft_panel: PanelContainer = null
var _college_panel: PanelContainer = null
var _pro_panel: VBoxContainer = null

# 캐릭터 생성 (한 화면에 하나씩: 역할 → 몸·재능 → 특성 → 폼)
const CREATE_TITLES: Array[String] = ["선수 만들기", "타고난 몸", "특성 1개", "스타일과 폼"]
const POS_NAMES: Dictionary = {"SP": "선발", "RP": "구원", "SS": "유격수", "3B": "3루수", "CF": "중견수", "1B": "1루수", "2B": "2루수", "LF": "좌익수", "RF": "우익수", "C": "포수", "CL": "마무리", "SU": "셋업", "LR": "롱릴리프", "DH": "지명타자"}
var _create_step: int = 0
var _create_title: Label = null
var _create_body: VBoxContainer = null
var _create_next_btn: Button = null
var _new_name: String = "김태양"
var _new_is_pitcher: bool = true
var _new_pos: String = "SP"
var _new_style: int = 0
var _new_form: int = PlayerData.PitchingForm.THREE_QUARTER
var _new_origin: Dictionary = {} # PlayerTalent.roll_body() 결과 + "trait"
var _rerolls_left: int = PlayerTalent.MAX_REROLLS
var _create_rng: RandomNumberGenerator = RandomNumberGenerator.new()

# 드래프트 분기 UI
var _draft_desc_lbl: Label = null
var _accept_draft_btn: Button = null
var _college_btn: Button = null

# 대학 육성 UI
var _college_info_lbl: Label = null
var _college_radar: KboRadarChart = null
var _college_log_list: ItemList = null
var _early_draft_btn: Button = null

# 프로 시즌 메인 UI
var _pro_header_lbl: Label = null
var _ovr_tile: PanelContainer = null
var _date_tile: PanelContainer = null
var _calendar_dialog: AcceptDialog = null
var _game_dialog: AcceptDialog = null
var _pro_sub_lbl: Label = null
var _cond_chip: PanelContainer = null
var _energy_chip: PanelContainer = null
var _pro_radar: KboRadarChart = null
var _pro_stats_lbl: Label = null
var _pro_form_lbl: Label = null
var _pro_form_opt: OptionButton = null
var _styles: OptionButton
var _comparison: Label
var _pro_page: int = PAGE_HOME
var _cash_button: Button
var _home_cards: BoxContainer = null
var _home: BoxContainer = null
var _portrait := preload("res://scripts/ui/player_portrait.gd").new()
var _portrait_box: VBoxContainer = null # 아바타 + 그 아래 시즌 성적·주요 스탯
var _stat_rows: Array[HBoxContainer] = []
var _team_record: Button
var _menu_scroll: ScrollContainer = null
var _menu_grid: GridContainer = null
var _info_page_box: BoxContainer = null
var _menu_btn: Button = null
var _pro_log_list: ItemList = null
var _pro_tabs: TabContainer = null
var _spirits_status_lbl: Label = null
var _spirits_mission_lbl: Label = null
var _spirits_traits_list: ItemList = null
var _style_keys: Array[String] = []
var _team_lbl: Label = null
var _standings_tree: Tree = null
var _roster_tree: Tree = null
var _roster_btns: Array[Button] = []
var _roster_pitchers: bool = true
var _offseason_lbl: Label = null
var _fa_offers_list: ItemList = null
var _offseason_accept_btn: Button = null
var _fa_sign_btn: Button = null


static var _shown_day_key: int = 0 # 로비가 마지막으로 보여준 날. 바뀌면 달력이 넘어가는 장면을 보여준다

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(self)
	_mgr = GameSession.ensure_career_manager()
	_build_ui()

	_refresh_view()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			if _pro_panel != null and _pro_panel.visible and _pro_page != PAGE_HOME:
				_back_page()
				get_viewport().set_input_as_handled()


func _build_ui() -> void:
	add_child(UiThemeHelper.make_b_background())

	_build_create_panel()
	_build_draft_panel()
	_build_college_panel()
	_build_pro_panel()

	_event_dialog = EventPopupDialog.new()
	_event_dialog.choice_resolved.connect(func(_eid: String, summary: String) -> void:
		_mgr.state.add_log("[시나리오] " + summary)
		_refresh_view()
	)
	add_child(_event_dialog)

	_alert_dialog = AcceptDialog.new()
	_alert_dialog.min_size = Vector2i(520, 200)
	add_child(_alert_dialog)

	_save_dialog = SaveLoadDialog.new()
	_save_dialog.slot_loaded.connect(func(mode: String) -> void:
		if mode == "GM":
			get_tree().change_scene_to_file("res://scenes/ui/gm_dashboard_scene.tscn")
		else:
			_mgr = GameSession.ensure_career_manager()
			_refresh_view()
	)
	add_child(_save_dialog)


func _build_create_panel() -> void:
	_create_rng.randomize()
	_create_panel = MarginContainer.new()
	_create_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		_create_panel.add_theme_constant_override("margin_" + side, 28)
	add_child(_create_panel)
	_create_panel.draw.connect(func() -> void: _create_panel.draw_rect(Rect2(Vector2.ZERO,_create_panel.size),Color("102d5385")))

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	_create_panel.add_child(v)
	_create_title = _make_page_label(34, UiThemeHelper.COL_GOLD)
	v.add_child(_create_title)
	_create_body = VBoxContainer.new()
	_create_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_create_body.add_theme_constant_override("separation", 16)
	v.add_child(_create_body)

	var nav: HBoxContainer = HBoxContainer.new()
	nav.add_theme_constant_override("separation", 16)
	v.add_child(nav)
	var back_btn: Button = UiThemeHelper.make_big_button("뒤로", Color(0.26, 0.30, 0.38, 0.95), Vector2(200.0, 84.0), 26)
	back_btn.pressed.connect(_on_create_back)
	nav.add_child(back_btn)
	_create_next_btn = UiThemeHelper.make_big_button("다음", Color(0.16, 0.56, 0.40, 0.96), Vector2(0.0, 84.0), 30)
	_create_next_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_create_next_btn.pressed.connect(_on_create_next)
	nav.add_child(_create_next_btn)
	_show_create_step(0)


func _show_create_step(step: int) -> void:
	_create_step = step
	_create_title.text = CREATE_TITLES[step]
	UiIcons.set_text(_create_next_btn, "드래프트 참가" if step == 3 else "다음")
	_create_next_btn.disabled = step == 2 and String(_new_origin.get("trait", "")).is_empty()
	for c: Node in _create_body.get_children():
		_create_body.remove_child(c)
		c.queue_free()
	match step:
		0:
			_build_role_step()
		1:
			_build_body_step()
		2:
			_build_trait_step()
		3:
			_build_form_step()


func _on_create_back() -> void:
	if _create_step == 0:
		get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn")
	else:
		_show_create_step(_create_step - 1)


func _on_create_next() -> void:
	if _create_step == 3:
		_on_create_and_draft()
	else:
		_show_create_step(_create_step + 1)


## 고른 것은 금색 테두리로 표시되는 큰 선택 버튼들. 누르면 값을 바꾸고 현재 화면을 다시 그린다.
func _add_choices(labels: Array, selected: int, columns: int, font_size: int, on_pick: Callable) -> void:
	var grid: GridContainer = GridContainer.new()
	grid.columns = columns
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	_create_body.add_child(grid)
	for i: int in range(labels.size()):
		var on: bool = i == selected
		var b: Button = UiThemeHelper.make_big_button(String(labels[i]), Color(0.16, 0.42, 0.72, 0.98) if on else Color(0.13, 0.17, 0.26, 0.96), Vector2(0.0, 72.0), font_size)
		UiIcons.style(b, 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if on:
			for st: String in ["normal", "hover", "pressed"]:
				b.add_theme_stylebox_override(st, UiThemeHelper.panel_box(Color(0.16, 0.42, 0.72, 0.98), UiThemeHelper.COL_GOLD, 12, 12, 8))
		b.pressed.connect(func() -> void:
			on_pick.call(i)
			_show_create_step(_create_step)
		)
		grid.add_child(b)


func _build_role_step() -> void:
	var name_input: LineEdit = LineEdit.new()
	name_input.text = _new_name
	name_input.placeholder_text = "이름"
	name_input.max_length = 8
	name_input.custom_minimum_size = Vector2(0.0, 76.0)
	name_input.add_theme_font_size_override("font_size", 30)
	name_input.text_changed.connect(func(t: String) -> void: _new_name = t)
	_create_body.add_child(name_input)
	_add_choices(["투수", "타자"], 0 if _new_is_pitcher else 1, 2, 34, _pick_role)
	var codes: Array[String] = _position_codes()
	_add_choices(codes.map(func(c: String) -> String: return String(POS_NAMES[c])), codes.find(_new_pos), 2 if _new_is_pitcher else 4, 26, func(i: int) -> void: _new_pos = codes[i])


func _position_codes() -> Array[String]:
	var codes: Array[String] = []
	codes.assign(["SP", "RP"] if _new_is_pitcher else ["C", "1B", "2B", "3B", "SS", "LF", "CF", "RF"])
	return codes


func _pick_role(i: int) -> void:
	if _new_is_pitcher == (i == 0):
		return
	_new_is_pitcher = i == 0
	_new_pos = "SP" if _new_is_pitcher else "SS"
	_new_form = int(PlayerData.PitchingForm.THREE_QUARTER) if _new_is_pitcher else int(PlayerData.BattingForm.STANDARD)
	_new_origin.erase("trait") # 투수와 타자는 고를 수 있는 특성이 다르다


func _build_body_step() -> void:
	if _new_origin.is_empty():
		_new_origin = PlayerTalent.roll_body(_create_rng)
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 15)
	_create_body.add_child(row)

	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 12)
	row.add_child(left)
	var preview := preload("res://scripts/ui/player_portrait.gd").new()
	preview.custom_minimum_size = Vector2(172, 230)
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(preview)
	preview.enable_rotation()
	var model := PlayerData.create_sample_pitcher(_new_name) if _new_is_pitcher else PlayerData.create_sample_batter(_new_name)
	model.height_cm = _new_origin.height
	model.weight_kg = _new_origin.weight
	var kit := TeamData.new()
	kit.primary_color = Color("1c3659")
	kit.secondary_color = UiThemeHelper.COL_GOLD
	preview.display(model,kit)
	for pair: Array in [["%d cm" % int(_new_origin["height"]), 48], ["%d kg" % int(_new_origin["weight"]), 48], ["천재" if bool(_new_origin["genius"]) else "", 40]]:
		var l: Label = _make_page_label(int(pair[1]), UiThemeHelper.COL_GOLD if int(pair[1]) == 40 else UiThemeHelper.COL_TEXT_MAIN)
		l.text = String(pair[0])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		left.add_child(l)

	var right: GridContainer = GridContainer.new()
	right.columns = 3
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.size_flags_stretch_ratio = 1.8
	right.add_theme_constant_override("h_separation", 28)
	right.add_theme_constant_override("v_separation", 22)
	row.add_child(right)
	for t: String in PlayerTalent.TALENTS.keys():
		var name_lbl: Label = _make_page_label(32)
		name_lbl.text = String(PlayerTalent.TALENTS[t])
		right.add_child(name_lbl)
		var hidden: bool = t == String(_new_origin["hidden"])
		var star_lbl: Label = _make_page_label(38, UiThemeHelper.COL_TEXT_MUTED if hidden else UiThemeHelper.COL_GOLD)
		star_lbl.text = "  ?" if hidden else PlayerTalent.stars_text(int((_new_origin["stars"] as Dictionary)[t]))
		right.add_child(star_lbl)
		var what: Label = _make_page_label(20, UiThemeHelper.COL_TEXT_MUTED)
		what.text = "훈련하면 밝혀져요" if hidden else _talent_effect(t)
		right.add_child(what)

	var reroll: Button = UiThemeHelper.make_big_button("다시 뽑기 (%d)" % _rerolls_left, Color(0.72, 0.44, 0.14, 0.96), Vector2(0.0, 84.0), 28)
	reroll.disabled = _rerolls_left <= 0
	reroll.pressed.connect(_on_reroll)
	_create_body.add_child(reroll)


## 이 재능이 빨리 키워 주는 스탯
func _talent_effect(talent: String) -> String:
	var names: Dictionary = {"velocity": "구속", "stuff": "구위", "movement": "변화", "control": "제구", "stamina": "체력", "power": "파워", "contact": "컨택", "speed": "주루", "fielding": "수비"}
	var out: PackedStringArray = PackedStringArray()
	for key: String in PlayerTalent.PITCHER_STATS if _new_is_pitcher else PlayerTalent.BATTER_STATS:
		if (PlayerTalent.STAT_TALENTS.get(key, []) as Array).has(talent):
			out.append(String(names[key]))
	if talent == "quickness" and _new_is_pitcher:
		out.append("구종")
	elif talent == "durability":
		out.append("기력 회복")
	return " · ".join(out)


func _on_reroll() -> void:
	if _rerolls_left <= 0:
		return
	_rerolls_left -= 1
	var picked: String = String(_new_origin.get("trait", ""))
	_new_origin = PlayerTalent.roll_body(_create_rng)
	_new_origin["trait"] = picked
	_show_create_step(1)


func _build_trait_step() -> void:
	var ids: Array[String] = PlayerTalent.get_trait_ids(_new_is_pitcher)
	var labels: Array = ids.map(func(id: String) -> String: return "%s\n%s\n%s" % (PlayerTalent.TRAITS[id] as Array))
	_add_choices(labels, ids.find(String(_new_origin.get("trait", ""))), 3, 22, func(i: int) -> void: _new_origin["trait"] = ids[i])


func _build_form_step() -> void:
	var styles: Array = ["강속구", "제구", "변화구"] if _new_is_pitcher else ["장타", "정교함", "발과 수비"]
	_add_choices(styles, _new_style, 3, 30, func(i: int) -> void: _new_style = i)
	var forms: Array[String] = PlayerData.get_pitching_form_labels() if _new_is_pitcher else PlayerData.get_batting_form_labels()
	_add_choices(forms, _new_form, 5, 24, func(i: int) -> void: _new_form = i)


func _build_draft_panel() -> void:
	_draft_panel = PanelContainer.new()
	_draft_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_draft_panel.offset_left = 18.0
	_draft_panel.offset_right = -18.0
	_draft_panel.offset_top = 14.0
	_draft_panel.offset_bottom = -14.0
	_draft_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.08, 0.13, 0.22, 0.96), Color(0.45, 0.85, 1.0, 0.55), 14))
	add_child(_draft_panel)
	UiThemeHelper.montage(_draft_panel,0,0.16,6)

	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	_draft_panel.add_child(margin)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	margin.add_child(v)

	var title_lbl: Label = UiThemeHelper.make_section_title("신인 드래프트 결과")
	title_lbl.add_theme_font_size_override("font_size", 32)
	v.add_child(title_lbl)

	var card: PanelContainer = PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.06, 0.10, 0.18, 0.90), Color(0.92, 0.78, 0.35, 0.45), 12, 28, 24))
	v.add_child(card)

	_draft_desc_lbl = Label.new()
	_draft_desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_draft_desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_draft_desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_draft_desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_draft_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_draft_desc_lbl.add_theme_font_size_override("font_size", 26)
	card.add_child(_draft_desc_lbl)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	v.add_child(row)

	_accept_draft_btn = UiThemeHelper.make_big_button("지명 구단 입단 수락\n(프로 2군 출발)", Color(0.16, 0.56, 0.40, 0.96), Vector2(280.0, 108.0), 22)
	_accept_draft_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_accept_draft_btn.pressed.connect(func() -> void:
		var r: Dictionary = _mgr.accept_draft_offer()
		if not bool(r["ok"]):
			_show_alert("입단 불가", String(r["reason"]))
		_refresh_view()
	)
	row.add_child(_accept_draft_btn)

	_college_btn = UiThemeHelper.make_big_button("지명 포기 및 대학 진학\n(4년제 육성 / 2학년 종료 얼리 드래프트)", Color(0.70, 0.38, 0.14, 0.96), Vector2(280.0, 108.0), 22)
	_college_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_college_btn.pressed.connect(func() -> void:
		_mgr.decline_draft_and_enter_college()
		_refresh_view()
	)
	row.add_child(_college_btn)


func _build_college_panel() -> void:
	_college_panel = PanelContainer.new()
	_college_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_college_panel.offset_left = 18.0
	_college_panel.offset_right = -18.0
	_college_panel.offset_top = 14.0
	_college_panel.offset_bottom = -14.0
	_college_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	add_child(_college_panel)
	UiThemeHelper.montage(_college_panel,2,0.18,6)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_college_panel.add_child(v)

	v.add_child(UiThemeHelper.make_section_title("대학 야구부", Color(0.50, 0.95, 0.72, 1.0)))

	_college_info_lbl = Label.new()
	_college_info_lbl.add_theme_font_size_override("font_size", 20)
	_college_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_college_info_lbl)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 12)
	v.add_child(split)

	var left_v: VBoxContainer = VBoxContainer.new()
	left_v.custom_minimum_size = Vector2(260.0, 0.0)
	split.add_child(left_v)
	_college_radar = KboRadarChart.new()
	_college_radar.custom_minimum_size = Vector2(240.0, 220.0)
	left_v.add_child(_college_radar)

	_college_log_list = ItemList.new()
	_college_log_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_college_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_college_log_list.add_theme_font_size_override("font_size", 20)
	split.add_child(_college_log_list)

	var act_row: HBoxContainer = HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	v.add_child(act_row)

	var b1: Button = UiThemeHelper.make_button("타격·구속 훈련", Color(0.72, 0.24, 0.20, 0.95), Vector2(210.0, 48.0))
	b1.pressed.connect(func() -> void: _do_college_train("PRIMARY"))
	act_row.add_child(b1)

	var b2: Button = UiThemeHelper.make_button("선구·수비·제구 훈련", Color(0.18, 0.46, 0.78, 0.95), Vector2(225.0, 48.0))
	b2.pressed.connect(func() -> void: _do_college_train("CONTROL"))
	act_row.add_child(b2)

	var b3: Button = UiThemeHelper.make_button("전국대회 출전", Color(0.16, 0.56, 0.38, 0.95), Vector2(235.0, 48.0))
	b3.pressed.connect(func() -> void: _do_college_train("TOURNAMENT"))
	act_row.add_child(b3)

	_early_draft_btn = UiThemeHelper.make_button("얼리 드래프트", Color(0.76, 0.52, 0.14, 0.96), Vector2(180.0, 48.0))
	_early_draft_btn.pressed.connect(func() -> void:
		_mgr.declare_early_draft()
		_refresh_view()
	)
	act_row.add_child(_early_draft_btn)
	for btn: Button in act_row.get_children():
		btn.custom_minimum_size.y = 76
		btn.add_theme_font_size_override("font_size", 20)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _build_pro_panel() -> void:
	_pro_panel = VBoxContainer.new()
	_pro_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pro_panel.add_theme_constant_override("separation", 20)
	add_child(_pro_panel)
	MobileSafeAreaHelper.apply_safe_margins(_pro_panel, 24.0, 24.0, 18.0, 24.0)

	# 상단: 이름·상태 + 메뉴 버튼 하나
	var hh: HBoxContainer = HBoxContainer.new()
	hh.add_theme_constant_override("separation", 12)
	_pro_panel.add_child(hh)
	_ovr_tile = _make_tile(UiThemeHelper.PAPER, 44)
	hh.add_child(_ovr_tile)
	var info_v: VBoxContainer = VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.alignment = BoxContainer.ALIGNMENT_CENTER
	hh.add_child(info_v)
	_pro_header_lbl = _make_page_label(UiThemeHelper.FS_TITLE, UiThemeHelper.B_CREAM)
	_pro_header_lbl.add_theme_font_override("font", GameConfig.display_font)
	_pro_header_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(_pro_header_lbl)
	_pro_sub_lbl = _make_page_label(20, UiThemeHelper.B_MUTED)
	_pro_sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(_pro_sub_lbl)
	_date_tile = _make_tile(UiThemeHelper.B_CREAM, 44)
	_date_tile.mouse_filter = Control.MOUSE_FILTER_STOP
	_date_tile.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_show_calendar(-1))
	# 컨디션과 기력은 머리줄 가운데 칩으로
	var chips: HBoxContainer = HBoxContainer.new()
	chips.add_theme_constant_override("separation", 10)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cash_button = UiThemeHelper.make_b_button("",Color("163665"),22)
	_cash_button.custom_minimum_size = Vector2(190,60)
	_cash_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cash_button.add_theme_color_override("font_color",UiThemeHelper.PAPER)
	_cash_button.pressed.connect(_open_wallet)
	hh.add_child(_cash_button)
	hh.add_child(chips)
	_cond_chip = UiThemeHelper.make_b_pill("", UiThemeHelper.ICE, UiThemeHelper.B_INK)
	chips.add_child(_cond_chip)
	_energy_chip = UiThemeHelper.make_b_pill("", UiThemeHelper.B_CARD, UiThemeHelper.B_CREAM)
	chips.add_child(_energy_chip)
	hh.add_child(_date_tile)
	_menu_btn = UiThemeHelper.make_diamond("menu", 80.0, UiThemeHelper.ICE, "메뉴")
	_menu_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_menu_btn.pressed.connect(func() -> void: _back_page())
	hh.add_child(_menu_btn)

	# 홈: 매일 하는 일 3가지만
	_home = BoxContainer.new()
	_home.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_home.add_theme_constant_override("separation", 20)
	_pro_panel.add_child(_home)
	_portrait_box = VBoxContainer.new()
	_portrait_box.add_theme_constant_override("separation", 6)
	_home.add_child(_portrait_box)
	_portrait_box.add_child(_portrait)
	_portrait.custom_minimum_size = Vector2(380, 300)
	_portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait.enable_rotation()
	_portrait.tapped.connect(_shortcut.bind(PAGE_INFO))
	_tap_area(_ovr_tile,_shortcut.bind(PAGE_GROWTH),"성장 기록")
	_tap_area(_energy_chip,_pick_duration,"자동 훈련 설정")
	_energy_chip.custom_minimum_size.y = 56
	_energy_chip.draw.connect(func() -> void:
		var length := _energy_chip.size.x-22
		var y := _energy_chip.size.y-10
		_energy_chip.draw_rect(Rect2(11,y,length,5),UiThemeHelper.B_INK)
		var energy := _mgr.state.stamina_energy
		_energy_chip.draw_rect(Rect2(11,y,length*clampf(energy/100.0,0,1),5),UiThemeHelper.B_GREEN if energy>=40 else UiThemeHelper.B_YELLOW))
	_portrait_box.draw.connect(_draw_uniform)
	_portrait.resized.connect(_portrait_box.queue_redraw)
	var panel := PanelContainer.new()
	var stat_sb: StyleBoxFlat = UiThemeHelper.b_box(Color("193A67"), 6, 2)
	stat_sb.content_margin_left = 10
	stat_sb.content_margin_right = 10
	panel.add_theme_stylebox_override("panel", stat_sb)
	_portrait_box.add_child(panel)
	UiThemeHelper.montage(panel,3,0.09,4)
	var box := VBoxContainer.new()
	panel.add_child(box)
	for i in 2:
		if i == 1:
			box.add_child(HSeparator.new())
		var row := HBoxContainer.new()
		box.add_child(row)
		_stat_rows.append(row)
		for j in 5:
			var cell := VBoxContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.add_theme_constant_override("separation", 0)
			row.add_child(cell)
			var caption := _make_page_label(20, UiThemeHelper.B_MUTED)
			var number := _make_page_label(UiThemeHelper.FS_BIG, UiThemeHelper.ICE if i == 0 else UiThemeHelper.B_CREAM)
			number.add_theme_font_override("font", GameConfig.display_font)
			for label in [caption, number]:
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				cell.add_child(label)
	var actions := VBoxContainer.new()
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation", 20)
	_home.add_child(actions)
	_team_record = UiThemeHelper.make_b_button("", Color("193A67"), UiThemeHelper.FS_BIG)
	_team_record.custom_minimum_size.y = 148
	_team_record.pressed.connect(_shortcut.bind(PAGE_TEAM))
	_team_record.accessibility_name = "구단 순위와 선수단 보기"
	actions.add_child(_team_record)
	UiThemeHelper.montage(_team_record,2,0.09,7)
	var board := HBoxContainer.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,14)
	board.add_theme_constant_override("separation",20)
	_team_record.add_child(board)
	_rank_label = _score_label(board,46,UiThemeHelper.B_INK)
	_rank_label.custom_minimum_size.x = 118
	_rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rank_label.add_theme_stylebox_override("normal",UiThemeHelper.panel_box(Color("ffe299"),UiThemeHelper.B_INK,7,6,2))
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.add_child(lines)
	var top := _score_row(lines)
	_club_label = _score_label(top,35,UiThemeHelper.PAPER,true)
	_record_label = _score_label(top,29,UiThemeHelper.PAPER)
	var bottom := _score_row(lines)
	_left_label = _score_label(bottom,24,UiThemeHelper.ICE,true)
	for i in 3:
		var score := _score_label(bottom,21,UiThemeHelper.PAPER)
		score.add_theme_stylebox_override("normal",UiThemeHelper.panel_box(Color("102c50"),Color.TRANSPARENT,5,8,4))
		_scores.append(score)
	_score_label(board,36,UiThemeHelper.ICE).text = "›"
	_preview_strip = PanelContainer.new()
	_preview_strip.custom_minimum_size.y = 74
	actions.add_child(_preview_strip)
	var preview := _score_row(_preview_strip)
	var vs := _score_label(preview,24,UiThemeHelper.PAPER)
	_preview_badge = vs
	vs.text = "VS"
	vs.add_theme_stylebox_override("normal",UiThemeHelper.panel_box(UiThemeHelper.COBALT,Color.TRANSPARENT,6,14,5))
	_preview_text = _score_label(preview,30,UiThemeHelper.B_INK,true)
	_preview_caption = _score_label(preview,22,Color("365982"))
	_starter_label = _score_label(preview,29,UiThemeHelper.B_INK,true)
	_starter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_home_cards = BoxContainer.new()
	_home_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_home_cards.add_theme_constant_override("separation", 16)
	actions.add_child(_home_cards)
	_add_big_card(_home_cards, "경기", UiThemeHelper.B_ORANGE, _on_career_3d_play)
	_add_big_card(_home_cards, "훈련", B_BLUE, func() -> void:
		UiThemeHelper.transition(self,"res://scenes/ui/training_scene.tscn","직접 훈련  ·  5회 중 2회 성공하면 보너스" if DailyTraining.done(_mgr) else "오늘의 훈련  ·  5번으로 끝내기")
	)
	_add_big_card(_home_cards, "다음 날", UiThemeHelper.B_GREEN, func() -> void: _advance_career_days(0))

	# 메뉴: 가끔 쓰는 기능 (스크롤 지원)
	_menu_scroll = ScrollContainer.new()
	_menu_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pro_panel.add_child(_menu_scroll)
	_menu_grid = GridContainer.new()
	_menu_grid.columns = 2
	_menu_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu_grid.add_theme_constant_override("h_separation", 16)
	_menu_grid.add_theme_constant_override("v_separation", 16)
	_menu_scroll.add_child(_menu_grid)
	_menu_entry("내 선수","person","업적 · 분석 · 성장 · 계약",_show_pro_page.bind(PAGE_INFO))
	_menu_entry("리그","trophy","순위 · 동료 · 통산 · 일정",_show_pro_page.bind(PAGE_TEAM))
	_menu_entry("자동 진행","skip","기간 · 자동 훈련",_pick_duration)
	_menu_entry("선수 상점","shop","장비 · 전담 팀 · 성과급",_open_wallet)
	_pro_panel.add_child(_footer)
	_footer.add_theme_constant_override("separation",14)
	for item in [["저장",func() -> void: _save_dialog.save_or_choose("CAREER")],["도움말",_show_pro_page.bind(PAGE_HELP)],["로비",func() -> void: get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn")]]:
		var button := UiThemeHelper.make_b_button(item[0],UiThemeHelper.B_CARD,23)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(item[1])
		_footer.add_child(button)
	StadiumVisualSlot.load_detail()
	_detail_btn = UiThemeHelper.make_b_button("설정",UiThemeHelper.B_CARD,21)
	_detail_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_detail_btn.pressed.connect(_graphics_settings)
	hh.add_child(_detail_btn)
	_sections.add_theme_constant_override("separation",10)
	_pro_panel.add_child(_sections)

	# 메뉴에서 여는 하위 화면 (PAGE_INFO ~ PAGE_TEAM 순서와 동일)
	_pro_tabs = TabContainer.new()
	_pro_tabs.tabs_visible = false
	_pro_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pro_panel.add_child(_pro_tabs)
	_build_info_page()
	_build_traits_page()
	_build_issues_page()
	_build_contract_page()
	_build_team_page()
	_build_help_page()
	_pro_tabs.add_child(_growth)
	_pro_tabs.add_child(_analysis)
	_pro_tabs.add_child(_achieve)
	_pro_tabs.add_child(_mates)
	_pro_tabs.add_child(_legends)
	_show_pro_page(PAGE_HOME)


func _show_pro_page(page: int) -> void:
	if _pro_page == PAGE_HOME and page >= PAGE_INFO: _return_page = PAGE_HOME
	_pro_page = page
	_footer.visible = page == PAGE_MENU
	if page == PAGE_MENU:
		_return_page = PAGE_MENU
		_refresh_menu_notes()
	_section_tabs(page)
	if page == PAGE_GROWTH: _fill_growth()
	if page == PAGE_ACHIEVE: _fill_achieve()
	if page == PAGE_MATES: _open_mates()
	if page == PAGE_LEGENDS: _fill_legends()
	if page == PAGE_ANALYSIS: _analysis.display(_mgr.state)
	_detail_btn.visible = page == PAGE_MENU
	_cash_button.visible = page != PAGE_MENU
	_home.visible = page == PAGE_HOME
	if _menu_scroll != null:
		_menu_scroll.visible = page == PAGE_MENU
	_pro_tabs.visible = page >= PAGE_INFO
	_menu_btn.set_meta("diamond_icon", "menu" if page == PAGE_HOME else ("close" if page == PAGE_MENU else "back"))
	_menu_btn.tooltip_text = "메뉴" if page == PAGE_HOME else ("닫기" if page == PAGE_MENU else "뒤로")
	_menu_btn.queue_redraw()
	UiThemeHelper.reveal(_menu_scroll if page==PAGE_MENU else (_home if page==PAGE_HOME else _pro_tabs))
	if page >= PAGE_INFO:
		_pro_tabs.current_tab = page
	if page == PAGE_TEAM:
		_refresh_team_page()
	if page == PAGE_ISSUES: _refresh_news()


func _add_big_card(parent: Container, text: String, col: Color, on_press: Callable) -> void:
	var b: Button = UiThemeHelper.make_b_button(text, col, UiThemeHelper.FS_HEAD)
	var art := -1
	if parent == _home_cards:
		b.set_meta("cover", true)
		art = [0,3,2][parent.get_child_count()]
	UiThemeHelper.ticket(b,parent.get_child_count(),art == 0,art)
	b.add_theme_font_size_override("font_size",clampi(roundi(34*UiThemeHelper.button_scale()),30,36))
	UiIcons.set_text(b, text)
	UiIcons.style(b, 0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.pressed.connect(on_press)
	parent.add_child(b)


func _make_page_label(font_size: int, col: Color = UiThemeHelper.COL_TEXT_MAIN) -> Label:
	var l: Label = Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	return l


## 윗줄 띠 + 큰 숫자 타일: 종합 배지와 한 장짜리 달력에 쓴다
func _make_tile(paper: Color, digit_size: int) -> PanelContainer:
	var tile: PanelContainer = PanelContainer.new()
	tile.custom_minimum_size = Vector2(96.0, 92.0)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	tile.add_child(v)
	var band: Label = _make_page_label(20, Color.WHITE)
	band.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(band)
	var digits: Label = _make_page_label(digit_size)
	digits.add_theme_font_override("font", GameConfig.display_font)
	digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	digits.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	digits.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(digits)
	tile.set_meta("paper", paper)
	return tile


func _set_tile(tile: PanelContainer, band_text: String, digits_text: String, band_col: Color, digits_col: Color) -> void:
	var box: StyleBoxFlat = UiThemeHelper.b_box(tile.get_meta("paper"), 14, 4)
	box.content_margin_left = 0
	box.content_margin_right = 0
	box.content_margin_top = 0
	box.content_margin_bottom = 4
	tile.add_theme_stylebox_override("panel", box)
	var band: Label = tile.get_child(0).get_child(0)
	var strip: StyleBoxFlat = StyleBoxFlat.new()
	strip.bg_color = band_col
	strip.corner_radius_top_left = 10
	strip.corner_radius_top_right = 10
	strip.content_margin_top = 3
	band.add_theme_stylebox_override("normal", strip)
	band.text = band_text
	var digits: Label = tile.get_child(0).get_child(1)
	digits.text = digits_text
	digits.add_theme_color_override("font_color", digits_col)


## 종합 등급 색: 80 이상 금, 70 이상 초록, 60 이상 파랑, 그 아래 회색
static func _ovr_color(ovr: int) -> Color:
	if ovr >= 80:
		return Color(0.78, 0.56, 0.08)
	if ovr >= 70:
		return Color(0.14, 0.58, 0.36)
	return Color(0.16, 0.44, 0.78) if ovr >= 60 else Color(0.40, 0.45, 0.54)


func _build_info_page() -> void:
	_info_page_box = BoxContainer.new()
	_info_page_box.add_theme_constant_override("separation", 20)
	_pro_tabs.add_child(_info_page_box)
	_pro_radar = KboRadarChart.new()
	_pro_radar.custom_minimum_size = Vector2(360.0, 320.0)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",UiThemeHelper.b_box(Color("112846"),16,0))
	_info_page_box.add_child(frame)
	UiThemeHelper.montage(frame,1,0.20,6)
	var profile := VBoxContainer.new()
	frame.add_child(profile)
	_profile_title = _make_page_label(24,UiThemeHelper.COL_GOLD)
	_profile_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	profile.add_child(_profile_title)
	_pro_radar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile.add_child(_pro_radar)
	_profile_badge = _make_page_label(20,UiThemeHelper.COL_EMERALD)
	_profile_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	profile.add_child(_profile_badge)

	var v: VBoxContainer = VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 14)
	_info_page_box.add_child(v)
	_pro_stats_lbl = _make_page_label(22)
	_pro_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_pro_stats_lbl)

	var form_row: HBoxContainer = HBoxContainer.new()
	form_row.add_theme_constant_override("separation", 12)
	v.add_child(form_row)
	_pro_form_lbl = _make_page_label(20, UiThemeHelper.COL_GOLD)
	form_row.add_child(_pro_form_lbl)
	_pro_form_opt = OptionButton.new()
	_pro_form_opt.custom_minimum_size = Vector2(0.0, 64.0)
	_pro_form_opt.add_theme_font_size_override("font_size", 20)
	_pro_form_opt.get_popup().add_theme_font_size_override("font_size", 24)
	_pro_form_opt.get_popup().add_theme_constant_override("v_separation", 24)
	_pro_form_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pro_form_opt.item_selected.connect(_on_pro_form_changed)
	form_row.add_child(_pro_form_opt)
	_styles = OptionButton.new()
	_styles.custom_minimum_size = Vector2(210, 64)
	_styles.add_theme_font_size_override("font_size", 20)
	_styles.get_popup().add_theme_font_size_override("font_size", 21)
	_styles.get_popup().add_theme_constant_override("v_separation", 36)
	_styles.item_selected.connect(func(index: int) -> void:
		_mgr.state.selected_style = String(_styles.get_item_metadata(index))
		_refresh_view())
	form_row.add_child(_styles)
	_comparison = _make_page_label(20, UiThemeHelper.COL_EMERALD)
	_comparison.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_comparison)

	_pro_log_list = ItemList.new()
	_pro_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pro_log_list.add_theme_font_size_override("font_size", 20)
	v.add_child(_pro_log_list)


func _build_traits_page() -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	_pro_tabs.add_child(page)
	_spirits_status_lbl = _make_page_label(22, UiThemeHelper.COL_GOLD)
	page.add_child(_spirits_status_lbl)
	_spirits_mission_lbl = _make_page_label(18, UiThemeHelper.COL_CYAN)
	page.add_child(_spirits_mission_lbl)
	_spirits_traits_list = ItemList.new()
	_spirits_traits_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_spirits_traits_list.add_theme_font_size_override("font_size", 24)
	_spirits_traits_list.add_theme_constant_override("v_separation", 24)
	page.add_child(_spirits_traits_list)
	var buy_btn: Button = UiThemeHelper.make_big_button("이 유형 쓰기", Color(0.72, 0.44, 0.14, 0.96), Vector2(0.0, 76.0), 26)
	buy_btn.pressed.connect(_on_buy_selected_trait)
	page.add_child(buy_btn)


var issue_buttons := {}
var _news := RichTextLabel.new()

func _build_issues_page() -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	_pro_tabs.add_child(page)
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation",16)
	page.add_child(split)
	_news.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_news.add_theme_font_size_override("normal_font_size",22)
	_news.add_theme_constant_override("line_separation",5)
	_news.add_theme_stylebox_override("normal",UiThemeHelper.panel_box())
	_news.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	split.add_child(_news)
	var actions := VBoxContainer.new()
	actions.custom_minimum_size.x = 620
	split.add_child(actions)
	var actions_def: Array[Array] = [
		["PUBLIC_TRADE_DEMAND", "트레이드 요구", "성공 시 이적 · 실패 시 2군 강등", Color(0.68, 0.34, 0.14, 0.95)],
		["BOYCOTT_HOLD_OUT", "훈련 보이콧", "성공 시 연봉 +25% · 실패 시 징계나 방출", Color(0.72, 0.22, 0.20, 0.95)],
		["INTENTIONAL_BRAWL", "벤치클리어링", "클러치 +4 · 4~10경기 출장정지", Color(0.64, 0.16, 0.28, 0.95)],
		["UMPIRE_PROTEST", "심판 항의", "선구 +2, 클러치 +2 · 2경기 출장정지", Color(0.50, 0.28, 0.58, 0.95)],
		["LEAD_UNION_STRIKE", "파업 주도", "FA 몸값 +18% · 구단 관계 -20", Color(0.24, 0.34, 0.58, 0.95)],
	]
	for ad: Array in actions_def:
		var btn := UiThemeHelper.make_b_button("%s   |   %s" % [ad[1], ad[2]], UiThemeHelper.B_CARD,22)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.add_theme_font_size_override("font_size",22)
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		issue_buttons[ad[0]] = btn
		btn.pressed.connect(_on_proactive_action.bind(String(ad[0])))
		actions.add_child(btn)


func _build_contract_page() -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	_pro_tabs.add_child(page)
	UiThemeHelper.montage(page,1,0.14,4)
	_offseason_lbl = _make_page_label(24)
	_offseason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_offseason_lbl)
	_fa_offers_list = ItemList.new()
	_fa_offers_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fa_offers_list.add_theme_font_size_override("font_size", 22)
	_fa_offers_list.add_theme_constant_override("v_separation", 16)
	page.add_child(_fa_offers_list)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	page.add_child(row)
	_offseason_accept_btn = UiThemeHelper.make_big_button("재계약", Color(0.16, 0.56, 0.40, 0.96), Vector2(0.0, 80.0), 26)
	_offseason_accept_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offseason_accept_btn.pressed.connect(_sign_contract.bind(-1))
	row.add_child(_offseason_accept_btn)
	_raise_btn = UiThemeHelper.make_big_button("연봉 협상", Color(0.72, 0.42, 0.14, 0.96), Vector2(0.0, 80.0), 26)
	_raise_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_raise_btn.pressed.connect(_ask_raise)
	row.add_child(_raise_btn)
	_fa_sign_btn = UiThemeHelper.make_big_button("FA 협상", Color(0.72, 0.42, 0.14, 0.96), Vector2(0.0, 80.0), 26)
	_fa_sign_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fa_sign_btn.pressed.connect(func() -> void:
		var sel: PackedInt32Array = _fa_offers_list.get_selected_items()
		if not sel.is_empty():
			_negotiate(sel[0])
	)
	row.add_child(_fa_sign_btn)
	_wait_btn = UiThemeHelper.make_big_button("일주일 기다리기", Color(0.24, 0.34, 0.58), Vector2(0, 80), 26)
	_wait_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wait_btn.pressed.connect(func() -> void:
		if OffSeason.wait_week(_mgr.state, _mgr._rng):
			GameSession.autosave_career()
			_refresh_view())
	row.add_child(_wait_btn)
	_camp_btn = UiThemeHelper.make_big_button("겨울 훈련",UiThemeHelper.COBALT,Vector2(0,80),26)
	_camp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_camp_btn.pressed.connect(_camp)
	row.add_child(_camp_btn)


## 우리 팀: 왼쪽은 10개 구단 순위, 오른쪽은 소속 선수와 올 시즌 기록
func _build_team_page() -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	_pro_tabs.add_child(page)
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	page.add_child(head)
	_team_lbl = _make_page_label(26, UiThemeHelper.COL_GOLD)
	_team_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_team_lbl)
	for pitchers: bool in [true, false]:
		var btn: Button = UiThemeHelper.make_big_button("투수" if pitchers else "타자", Color(0.17, 0.30, 0.50, 0.96), Vector2(120.0, 72.0), 22)
		btn.pressed.connect(func() -> void:
			_roster_pitchers = pitchers
			_refresh_selected_roster()
		)
		head.add_child(btn)
		_roster_btns.append(btn)
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 20)
	page.add_child(row)
	_standings_tree = _make_table(row, [["순위", 50], ["구단", 170], ["승-패-무", 110], ["승률", 75], ["차", 60]], 0.75)
	var highlight := StyleBoxFlat.new()
	highlight.bg_color = UiThemeHelper.COL_GOLD
	highlight.set_corner_radius_all(5)
	for key: String in ["selected", "selected_focus"]:
		_standings_tree.add_theme_stylebox_override(key, highlight)
	_standings_tree.add_theme_color_override("font_selected_color", Color("101b32"))
	_standings_tree.item_selected.connect(_refresh_selected_roster)
	_roster_tree = _make_table(row, [["이름", 124], ["보직", 130], ["종합", 50], ["소속", 50], ["올 시즌", 267]], 1.0)
	for table: Tree in [_standings_tree, _roster_tree]:
		for child: Node in table.get_children(true):
			if child is VScrollBar:
				var track := StyleBoxFlat.new()
				track.bg_color = Color("20304b")
				track.set_corner_radius_all(12)
				track.content_margin_left = 18
				track.content_margin_right = 18
				child.add_theme_stylebox_override("scroll", track)
				var grip := StyleBoxFlat.new()
				grip.bg_color = Color("709cd6")
				grip.set_corner_radius_all(12)
				grip.content_margin_top = 26
				grip.content_margin_bottom = 26
				child.add_theme_stylebox_override("grabber", grip)
				var pressed := grip.duplicate() as StyleBoxFlat
				pressed.bg_color = UiThemeHelper.COL_CYAN
				child.add_theme_stylebox_override("grabber_highlight", pressed)
				child.add_theme_stylebox_override("grabber_pressed", pressed)
	_roster_tree.item_selected.connect(func() -> void:
		var p: Variant = _roster_tree.get_selected().get_metadata(0)
		if p is PlayerData:
			_show_player(p)
		_roster_tree.deselect_all.call_deferred() # 같은 선수를 다시 눌러도 열린다
	)
	_player_dialog = AcceptDialog.new()
	_player_dialog.min_size = Vector2i(1000, 580)
	_player_dialog.get_ok_button().text = "닫기"
	_player_dialog.add_theme_constant_override("buttons_min_width", 200)
	_player_dialog.add_theme_constant_override("buttons_min_height", 64)
	_player_dialog.get_ok_button().add_theme_font_size_override("font_size", 22)
	var box: HBoxContainer = HBoxContainer.new()
	box.add_theme_constant_override("separation", 24)
	_player_dialog.add_child(box)
	_player_radar = KboRadarChart.new()
	_player_radar.custom_minimum_size = Vector2(400.0, 420.0)
	box.add_child(_player_radar)
	_player_lbl = _make_page_label(22) # 줄은 미리 나눠 둔다. 자동 줄바꿈은 창 높이를 터무니없이 키운다.
	_player_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var detail_scroll := ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(detail_scroll)
	_player_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_scroll.add_child(_player_lbl)
	add_child(_player_dialog)


## 우리 팀 선수를 누르면 능력치·구종·올 시즌 기록을 보여준다
func _show_player(p: PlayerData) -> void:
	_update_radar(_player_radar, p)
	var hand: Dictionary = {PlayerData.Handedness.LEFT: "좌", PlayerData.Handedness.RIGHT: "우", PlayerData.Handedness.SWITCH: "양"}
	var lines: Array[String] = [
		"%s (%s)  ·  종합 %d" % [POS_NAMES.get(p.role_label(), p.role_label()), p.role_label(), roundi(p.overall())],
		"%d세  ·  %dcm %dkg  ·  %s투 %s타" % [p.age, p.height_cm, p.weight_kg, hand[p.throws], hand[p.bats]],
	]
	if p.is_pitcher():
		lines.append("구속 %d   제구 %d   구위 %d\n변화 %d   체력 %d   위기 %d" % [p.velocity, p.control, p.stuff, p.movement, p.stamina, p.composure])
		lines.append("최고 구속 %d km/h" % roundi(p.get_max_velocity_kmh()))
		var pitches: PackedStringArray = []
		for pt: PitchTypeData in p.pitch_repertoire:
			pitches.append("%s %s" % [pt.display_name, PitchLessons.grade_letter(pt.grade)])
		lines.append("구종  " + ("  ·  ".join(pitches) if not pitches.is_empty() else "없음"))
	else:
		lines.append("컨택 %d   파워 %d   선구 %d\n주루 %d   수비 %d   클러치 %d" % [p.contact, p.power, p.eye, p.speed, p.fielding, p.clutch])
		lines.append("공략 포인트  ·  " + p.vulnerable_pitch())
		var z: PackedInt32Array = HotColdZones.zones(p)
		var rows: PackedStringArray = []
		for r: int in range(3):
			var row: PackedStringArray = []
			for c: int in range(3):
				row.append(["약", "ㆍ", "강"][z[r * 3 + c] + 1])
			rows.append("  ".join(row))
		lines.append("강한 코스·약한 코스 (타자가 보는 존)\n" + "\n".join(rows))
	if PlayerTalent.TRAITS.has(p.innate_trait):
		lines.append("특성  %s" % PlayerTalent.TRAITS[p.innate_trait][0])
	lines.append("올 시즌  %s" % _season_line(_mgr.state.league, p))
	var history := _mgr.state.versus_line(p)
	if not history.is_empty():
		lines.insert(1, history)
	lines[0] += "  ·  " + p.play_profile()
	(_player_lbl.get_parent() as ScrollContainer).scroll_vertical = 0
	_player_lbl.text = "\n\n".join(lines)
	_player_dialog.title = p.display_name
	_player_dialog.popup_centered()


## 달력: 한 달치 우리 팀 경기 결과. 경기를 누르면 상세 기록이 뜬다. month가 -1이면 오늘이 있는 달
func _show_calendar(month: int) -> void:
	var lg: LeagueState = _mgr.state.league
	var my_team: String = _mgr.state.player.team_id
	var today: Dictionary = KboCalendar.day_to_date(lg.season_year, lg.current_day)
	if month < 0:
		month = int(today["month"])
	if _calendar_dialog != null:
		_calendar_dialog.queue_free()
	_calendar_dialog = AcceptDialog.new()
	_calendar_dialog.title = "%d년 %d월" % [lg.season_year, month]
	_calendar_dialog.get_ok_button().text = "닫기"
	_calendar_dialog.add_theme_constant_override("buttons_min_height", 64)
	_calendar_dialog.get_ok_button().custom_minimum_size = Vector2(200, 64)
	_calendar_dialog.get_ok_button().add_theme_font_size_override("font_size", 22)
	var v := VBoxContainer.new()
	_calendar_dialog.add_child(v)
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 24)
	v.add_child(nav)
	var prev := UiThemeHelper.make_big_button("◀ %d월" % (month - 1), Color(0.22, 0.28, 0.38, 0.96), Vector2(160, 64), 22)
	prev.pressed.connect(_show_calendar.bind(month - 1))
	prev.disabled = month <= KboCalendar.OPENING_MONTH
	nav.add_child(prev)
	var head := _make_page_label(30, UiThemeHelper.COL_GOLD)
	head.text = "%d월 우리 팀 경기" % month
	nav.add_child(head)
	var next := UiThemeHelper.make_big_button("%d월 ▶" % (month + 1), Color(0.22, 0.28, 0.38, 0.96), Vector2(160, 64), 22)
	next.pressed.connect(_show_calendar.bind(month + 1))
	next.disabled = month >= int(today["month"])
	nav.add_child(next)
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for wd: String in KboCalendar.WEEKDAY_KO:
		var l := _make_page_label(20, UiThemeHelper.COL_TEXT_MUTED)
		l.text = wd
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(l)
	var first: int = KboCalendar.day_index_of(lg.season_year, month, 1)
	for _i: int in range(int(KboCalendar.day_to_date(lg.season_year, first)["weekday"])):
		grid.add_child(Control.new())
	var day: int = first
	while int(KboCalendar.day_to_date(lg.season_year, day)["month"]) == month:
		var game: Dictionary = {}
		for gi: int in lg.schedule_by_day.get(day, []):
			var g: Dictionary = lg.schedule[gi]
			if String(g["home"]) == my_team or String(g["away"]) == my_team:
				game = g
		var text: String = str(int(KboCalendar.day_to_date(lg.season_year, day)["day"]))
		var col := Color(0.16, 0.20, 0.28, 0.96)
		if not game.is_empty():
			var home: bool = String(game["home"]) == my_team
			var opp: TeamData = lg.get_team(String(game["away"] if home else game["home"]))
			text += "\n%s%s" % ["vs " if home else "@", opp.team_name.get_slice(" ", 1) if opp != null else "?"]
			if bool(game.get("played", false)):
				var mine: int = int(game["home_runs" if home else "away_runs"])
				var theirs: int = int(game["away_runs" if home else "home_runs"])
				text += "\n%s %d:%d" % ["승" if mine > theirs else ("패" if mine < theirs else "무"), mine, theirs]
				col = Color(0.14, 0.44, 0.30, 0.96) if mine > theirs else (Color(0.55, 0.16, 0.18, 0.96) if mine < theirs else Color(0.35, 0.35, 0.40, 0.96))
		var cell := UiThemeHelper.make_big_button(text, col, Vector2(128, 82), 20)
		if not game.is_empty() and bool(game.get("played", false)):
			cell.pressed.connect(_show_game_detail.bind(game))
		elif day == lg.current_day:
			cell.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
		grid.add_child(cell)
		day += 1
	add_child(_calendar_dialog)
	_calendar_dialog.popup_centered()


## 경기 상세: 경기 뒤에 뜨는 창과 같은 박스 스코어와 팀별 타석 기록(상세 기록)
## view: "" = 박스 스코어, "away"/"home" = 그 팀 상세 기록
func _show_game_detail(game: Dictionary, view: String = "") -> void:
	var lg: LeagueState = _mgr.state.league
	if _game_dialog != null:
		_game_dialog.queue_free()
	_game_dialog = AcceptDialog.new()
	var away_name: String = lg.get_team(String(game["away"])).team_name.get_slice(" ", 1)
	var home_name: String = lg.get_team(String(game["home"])).team_name.get_slice(" ", 1)
	_game_dialog.title = "%s   %s  %d : %d  %s" % [KboCalendar.format_date(lg.season_year, int(game["day"])), away_name, int(game["away_runs"]), int(game["home_runs"]), home_name]
	_game_dialog.get_ok_button().text = "닫기"
	_game_dialog.get_ok_button().custom_minimum_size = Vector2(200, 64)
	_game_dialog.get_ok_button().add_theme_font_size_override("font_size", 22)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_game_dialog.add_child(v)
	var d: Dictionary = _whole_numbers(game.get("detail", {}))
	if d.is_empty():
		var l := _make_page_label(22)
		l.text = "이 경기는 점수만 남아 있습니다."
		v.add_child(l)
	else:
		var record: Dictionary = d.duplicate()
		record["away_runs"] = int(game["away_runs"])
		record["home_runs"] = int(game["home_runs"])
		if view == "" or not d.has("chart"):
			v.add_child(MobileHudOverlay.build_box_score(record, away_name, home_name))
		else:
			var team_id: String = String(game[view])
			v.add_child(MobileHudOverlay.build_batting_chart(d["chart"].get(team_id, {}), maxi(9, (d["away_line"] as Array).size()), d[view + "_apps"]))
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 16)
		v.add_child(row)
		var buttons: Array = [["박스 스코어", ""]]
		if d.has("chart"):
			buttons = [["%s 기록 보기" % away_name, "away"], ["%s 기록 보기" % home_name, "home"], ["박스 스코어", ""]]
		for pair: Array in buttons:
			if pair[1] == view:
				continue
			var b := UiThemeHelper.make_big_button(String(pair[0]), Color(0.17, 0.34, 0.58, 0.98), Vector2(300, 72), 26)
			b.pressed.connect(_show_game_detail.bind(game, String(pair[1])))
			row.add_child(b)
	add_child(_game_dialog)
	_game_dialog.popup_centered()


## 저장 파일(JSON)에서 읽은 숫자는 소수(1.0)가 되므로 정수로 되돌린다
static func _whole_numbers(v: Variant) -> Variant:
	if v is float and is_equal_approx(v, roundf(v)):
		return int(v)
	if v is Dictionary:
		var out: Dictionary = {}
		for k: Variant in v:
			out[k] = _whole_numbers(v[k])
		return out
	if v is Array:
		return (v as Array).map(_whole_numbers)
	return v


## 도움말: 능력치가 경기에 어떻게 쓰이고, 선수가 어떻게 크는지
const HELP: Array[Array] = [
	["투수 능력치", "구속  공이 빠를수록 타자가 늦게 반응한다.\n제구  주황색 제구 범위가 작아져 노린 곳에 모인다.\n구위  공에 힘이 있어 헛스윙과 빗맞은 타구가 는다.\n변화  변화구가 더 크고 더 늦게 꺾인다.\n체력  지치기 전까지 던질 수 있는 투구 수. 지치면 제구 범위가 넓어진다.\n위기  주자가 득점권에 있을 때 힘을 낸다. 보크도 덜 한다."],
	["타자 능력치", "컨택  스윙 원이 커져 공을 맞히기 쉽다.\n파워  타구가 빠르고 멀리 간다.\n선구  자동으로 칠 때 볼을 잘 골라낸다.\n주루  달리는 속도. 진루와 도루, 수비 범위에 쓰인다.\n수비  첫발과 강하고 어려운 타구 처리.\n클러치  득점권에서 잘 친다."],
	["훈련", "기술 훈련·헬스장·배팅 케이지는 한 번에 기력 3을 쓰고, 기력은 다음 날 또는 선수 상점의 회복 관리로 채운다.\n조준과 타이밍 점수가 높을수록 많이 오르고, 막대가 100이 되면 능력치가 1 오른다.\n능력치가 높을수록 천천히 오른다.\n5번 중 2번 성공하면 보너스, 다 성공하면 더 큰 보너스.\n배팅 케이지는 성장과 미션 보너스가 1.75배다.\n기술 훈련은 어려울수록 더 오른다 (×0.8 ~ ×1.3).\n자유 불펜에서는 팀 타자를 골라 기력 소모나 성장 없이 연습한다. 뒤로 가면 타자를 바꿀 수 있다.\n타자는 자유 타격에서 구속과 코스를 정한다. 입문 110부터 시작해 정타가 늘면 5km/h씩 올려 보자. 마치면 구종별 기록을 볼 수 있다."],
	["오늘의 훈련", "하루 한 번, 카드 3장(개인 코치가 있으면 4장) 중 하나를 골라 5번으로 하루치 훈련을 끝낸다. 드는 기력과 오르는 양은 평소처럼 나눠서 할 때와 같다.\n자동 훈련이 남겨 두는 기력은 똑같이 남긴다. 집중 능력치를 골랐으면 그중 하나가 꼭 나온다.\n5번 중 2번 이상 성공하면 보너스를 받고 끝내거나 더 도전할 수 있다. 도전에는 기력이 들지 않는다.\n70점 ×1.3 → 80점 ×1.7 → 90점 ×2.2. 미트는 점점 작아지고, 못 넘기면 보너스가 절반이 된다."],
	["유형과 기록", "특수능력에서 두 능력치가 모두 81 이상인 유형 중 하나를 쓴다. 타자도 같다(파워히터·교타자·선구왕·해결사).\n한 시즌 200탈삼진은 헛스윙 기회 +2%, 200이닝은 투구 소모 -5%, 20승은 경기 능력치 +1을 영구히 얻는다.\n감독 신뢰는 투구 성적과 미션 달성으로 바뀐다. 30 미만은 선발 기회가 줄고 80 이상은 부진할 때도 더 기다려 준다."],
	["특별한 경기", "연속 기록 도전, 1·2위 맞대결과 막판 순위 싸움, 라이벌 맞대결은 특별한 경기다. 홈에 금색으로 목표가 뜬다.\n직접 뛰어 목표를 이루면 성장 2배권 3장을 더 받는다. 자동으로 넘기면 받지 못한다.\n메뉴의 자동 진행에서 특별 경기까지를 고르면 그 경기 앞에서 멈춘다(최대 30일)."],
	["구장", "경기는 홈 팀 구장에서 한다. 구단마다 담장 거리와 높이, 공이 뻗는 정도가 다르고 자동 경기 기록에도 반영된다.\n서울 썬더스 넓은 투수 구장 · 서울 나이츠 짧은 오른쪽 · 인천 작은 구장 · 수원 센 바람 · 대전 공기 옅은 고지대\n광주 가장 깊은 외야 · 대구 짧은 좌우중간 · 부산 오른쪽 7m 담장과 바다 · 창원 1.5m 낮은 담장 · 고양 왼쪽 11m 초록 벽"],
	["동료 훈련", "메뉴의 리그 → 동료 훈련에서 하루 한 번 동료와 합동 훈련을 한다. 기력 10을 쓴다.\n고른 동료 능력치가 오르고 친밀도가 5 쌓인다. 투수끼리, 타자끼리 하면 나도 같은 능력치가 조금 오른다.\n동료 한 명은 한 시즌에 10까지 올릴 수 있다. 오른 능력치는 팀 경기에 그대로 쓰인다.\n친밀도 30은 친한 사이, 70은 단짝. 그 동료에게 구종을 배우면 15%, 30% 더 빨리 오른다.\n밥 사기는 하루 한 번 30만원에 친밀도 +3, 장비 선물은 동료마다 한 시즌에 한 번 500만원에 +10."],
	["1군과 2군", "신인은 2군에서 시작한다. 종합 58을 넘고 최근 2군 성적이 좋으면 1군에 올라간다. 타자는 8경기 OPS .720 이상, 선발은 3경기, 구원은 6경기 평균자책 4.80 이하다. 종합 67부터는 성적을 보지 않는다.\n홈 화면에 콜업까지 남은 것이, 선수 정보에 모든 조건이 나온다. 2군에서는 훈련이 15% 더 잘 된다.\n1군에서 최근 10경기가 크게 부진하고 감독 신뢰가 45보다 낮으면 2군 경고를 받는다. 그 뒤 6경기(선발 2, 구원 4)에도 나아지지 않으면 2군으로 내려가고 10일 뒤부터 다시 올라갈 수 있다. 종합 76부터는 내려가지 않는다.\n조정 과제  2군에 내려가면 훈련을 하루 3번 이상, 평균 70점 이상으로 5일 채운다. 감독 신뢰가 15 오르고 2군 성적 조건이 사라진다.\n동료도 부진하면 2군 선수와 자리를 바꾼다. 9월에는 1군 자리가 29명에서 33명으로 늘어난다."],
	["팀 훈련과 리더", "메뉴의 리그 → 동료 훈련 → 팀 훈련에서 하루 한 번 타격조, 투수조, 수비조 중 하나를 고른다. 1군 동료 최대 13명이 한꺼번에 큰다. 기력은 들지 않는다.\n그날 내 훈련 점수가 높을수록 효과가 크다(×0.6 ~ ×1.4). 여러 날을 넘기면 가장 덜 키운 조를 알아서 훈련한다.\n한 선수는 한 조에서 한 시즌에 10까지, 능력치 73까지만 오른다. 그 위는 동료 훈련으로 한 명씩 키운다.\n리더 효과  경기에서 활약하면 다음 팀 경기에 동료 모두 +1, 크게 활약하면 +2. 친한 동료는 1을 더 받는다.\n활약 기준  타자 2안타나 홈런, 선발 5이닝 3자책 이하, 구원 1이닝 무실점. 3안타·2홈런, 6이닝 1자책 이하, 무실점 세이브는 크게 활약한 것이다."],
	["전담 팀", "선수 상점 → 전담 팀에서 셋 중 둘까지 1년 계약한다. 일반 2천만원, 최고 1억원으로 값은 늘 같다.\n트레이너  하루 기력 회복 +2 / +4, 부상이 두 배로 빨리 낫는다.\n개인 코치  오늘의 훈련 카드가 4장이 된다. 최고는 연속 성공 도전에 실패해도 보너스 80%가 남는다.\n전력 분석원  정규시즌 모든 출전에서 능력치 +1 / +2. 상점의 전력 분석을 따로 살 필요가 없다."],
	["장비", "선수 상점 → 장비에서 다섯 자리를 하나씩 채운다. 일반 300만원, 고급 3천만원, 명품 1억 5천만원이고 1년 동안 쓴다.\n능력치가 오르는 것은 아니고 경기에서만 힘을 보탠다. 자동 경기에도 적용되고 와이파이 맞대결에는 적용되지 않는다.\n타자  배트 파워 · 배팅 장갑 컨택 · 고글 선구 · 스파이크 도루 성공 · 글러브 수비\n투수  글러브 위기 · 스파이크 구위 · 로진백 변화 · 피치컴 제구 · 건강 목걸이 투구 체력\n고급 배트와 장갑은 검은색, 명품은 금색으로 보인다."],
	["연봉과 FA", "연봉은 그해 성적(WAR)과 연차, 타이틀로 정한다. 잘하면 몸값의 85%까지 한 번에 오르고, 부진해도 한 해에 25%까지만 깎인다.\n연봉 협상은 두 번까지 더 부를 수 있다. 많이 부를수록 거절당하기 쉽고, 거절당하면 구단 관계가 2 내려간다.\n두 번 거절당하면 3년차부터 연봉 조정을 신청한다. 이기면 내 요구액, 지면 구단 제시액이다.\nFA는 8시즌(대졸 7시즌)을 채우면 열린다. 등급이 높으면 보상 선수가 필요해 부르는 팀이 준다.\n계약금은 바로 받고 연봉은 해마다 받는다. 옵션은 그해 WAR 목표를 채우면 더 받는다.\nFA 시장은 4주다. 기다리면 값이 오르기도 하고 팀이 떠나기도 한다.\n겨울에는 무료 캠프 한 번, 3천만원 해외 훈련 한 번을 할 수 있다."],
	["업적과 타이틀", "메뉴의 내 선수 → 업적에서 타이틀 순위와 업적을 본다.\n홈런왕, 타격왕, 다승왕 같은 타이틀은 정규시즌을 1위로 마치면 받는다. 타율과 평균자책은 규정 타석과 이닝을 채워야 한다.\n업적은 처음 이룰 때, 타이틀은 받을 때마다 성장 2배권을 준다. 자동으로 넘긴 경기의 기록도 센다. 2군 경기는 세지 않는다."],
	["통산 순위와 영구결번", "메뉴의 리그 → 통산 순위에서 리그와 우리 구단의 통산 순위를 본다. 리그 10위, 구단 3위 안에서 순위가 오르면 알려 주고, 1위가 되면 성장 2배권 3장을 받는다.\n프랜차이즈 스타  한 구단에서 7시즌 이상 뛰며 WAR 30을 쌓으면 된다. 인원 제한은 없고 가장 높은 선수가 간판이다. 내가 되면 원소속 구단이 연봉과 FA 금액을 15% 더 주고, 내가 못한 날에도 동료가 +1을 받는다. 팀을 옮기면 사라진다.\n영구결번  한 구단에서만 10시즌 이상 뛰고 WAR 45를 넘긴 뒤 은퇴하면 내 번호를 아무도 달지 못한다. 팀을 옮긴 적이 있으면 한 구단에서 7시즌과 WAR 60이 필요하다. 다음 선수의 리그에도 이름, 기록, 번호가 남는다."],
	["은퇴와 계승", "32세부터 매년 능력치 -1, 35세부터 -2. 대기만성은 2년 늦게 시작한다. 하락 후 종합이 55 미만이면 은퇴한다.\n통산 150승, 2천 탈삼진, 250세이브, 2천 안타, 300홈런 중 하나를 달성하면 명예의 전당에 오른다.\n계약 화면에서 다음 선수를 만들면 성장 2배 훈련권 3장을 물려받는다."],
	["성장 2배", "선수 상점에서 정규시즌 경기 보너스와 시즌별 기록을 확인하고 회복 관리, 개인 코치, 전력 분석에 현금을 쓸 수 있다.\n경기에서 안타·홈런·탈삼진을 기록하면 받는다.\n직접 플레이 100%, 이닝 자동 70%, 경기 자동 40%를 적립한다.\n직접 훈련할 때만 한 장씩 사용한다. 7일·30일 진행은 고른 강도에 따라 기력을 남기고 70% 효율로 훈련한다. 균형형은 기력 40, 경기 집중은 70을 남긴다. 성장 집중은 가능한 만큼 훈련하고 휴식은 훈련을 쉰다. 선발은 등판 이틀 전부터 55, 전날과 당일에는 70 이상을 우선한다. 메뉴의 '자동 훈련'에서 고른 능력치(최대 3개) 중 가장 낮은 것을, 안 골랐으면 네 개 중 가장 낮은 것을 올린다."],
	["재능과 특성", "재능 별이 많을수록 그 능력치가 빨리 오른다.\n근력 → 구속·구위·파워   유연성 → 변화·제구·컨택\n순발력 → 구속·주루·수비   내구성 → 체력\n타고난 특성은 하나뿐이고, 장점과 작은 단점이 있다."],
	["방향 타격", "탭하면 일반 스윙, 밀면 8방향 스윙. 우타자는 왼쪽으로 당기고 오른쪽으로 밀어 친다. 좌타자는 반대다.\n몸쪽은 당기면 타구가 빨라지고 바깥쪽은 밀면 정타 범위가 넓어진다.\n위로 밀면 어퍼, 아래로 밀면 다운스윙. 대각선은 방향과 높이를 함께 조절한다."],
	["실전 챌린지", "피치 터널은 서로 다른 두 구종을 비슷하게 출발시켜 끝에서 벌리거나 구속 차이를 만든다. 3세트 중 2세트를 60점 이상으로 마쳐 보자.\n타자는 방향 타격과 갭 히팅으로 수비 사이를 노리고 홈런 더비에서 10구 최장 비거리에 도전한다.\n연속 성공은 점수에 반영되고, 2회 이상 성공하면 등급에 따라 성장 보너스가 최대 25% 붙는다."],
	["개인 구종 연구", "이미 배운 구종은 동료 없이도 5구씩 연구할 수 있다. 1구마다 기력 3을 사용하고 진도가 쌓인다. 훈련권은 쓰지 않는다.\n동료에게 끝까지 배우면 연구 효율이 10% 오른다. 가치 85에서 특화를 고르고 99에서는 최대 두 구종에 이름을 붙일 수 있다.\n은퇴 후 다음 투수는 시그니처 구종의 연구 비법을 계승한다. 처음 배우는 구종은 가치 15부터 시작한다."],
	["구종", "투수는 직구와 커브로 시작한다. 나머지 구종은 같은 팀 동료에게 배운다.\n배우는 중인 구종을 눌러 학습을 중단하면 진도는 유지되고 다른 구종에 집중할 수 있다.\n경기에서 많이 던질수록 그 구종 가치가 오르고, 헛스윙을 잡으면 더 오른다."],
	["경기", "투구  구종을 누르면 게이지가 돌고, 같은 구종을 다시 누르면 던진다. 드래그로 조준한다. 강한 투구는 투구 체력을 더 쓴다. 투구 체력은 100%로 시작한다.\n컨디션은 기력으로 정한다. 70 이상 호조 +1, 40 이상 보통, 20 이상 부진 -1, 그 아래 절부진 -3.\n타격  화면 아무 데나 누르면 스윙. 존을 누르면 그 자리로 친다.\n공 위를 맞히면 땅볼, 가운데는 강한 직선타, 아래를 맞히면 뜬공이 된다.\n존의 주황 칸은 상대 타자들이 기억하는 내 공이다. 빨간 테두리 칸은 노리고 있다. 높이·속도·구종을 섞어 속여라.\n주자 있는 베이스를 누르면 견제. 투구 동작 중에 누르면 보크.\n주자 얼굴을 누르면 진루와 귀루가 바뀐다. 오른쪽 버튼은 전체 지시다.\n다음 날은 우리 팀 경기를 하나씩 넘긴다. 내가 못 나가는 날은 경기 버튼이 '관전'이 된다."],
	["친구 대결", "메인 화면의 친구 대결에서 한 사람이 방을 만들고 다른 사람이 방 번호로 들어온다. 같은 와이파이나 핫스팟에 있어야 한다.\n내 커리어 선수가 능력치, 구종, 유니폼, 얼굴 그대로 나온다. 투수면 타석에, 타자면 마운드에 같은 팀에서 가장 잘하는 동료가 선다.\n세 타자가 아웃되면 투구와 타격을 바꾼다. 커리어 기록과 성장에는 반영되지 않는다."],
]


# 첫 화면은 세 단계만 보여주고, 세부 항목은 같은 자리에서 교체한다.
const GUIDE := [
	["처음 시작", "오늘 할 일", [
		["내 차례 확인", "홈의 경기 버튼을 보세요. ‘4경기 뒤 선발’이면 우리 팀이 네 경기를 치른 뒤 내 차례예요. 휴식일에는 줄지 않아요."],
		["한 번 연습", "홈에서 훈련을 열어 보세요. 투수는 기술 훈련에서 미트 맞히기, 타자는 배팅 케이지에서 컨택으로 시작하면 좋아요."],
		["경기와 휴식", "경기 버튼으로 직접 뛰거나 관전하세요. 경기가 끝나도 그날에 머물러요. 남은 기력으로 훈련한 뒤 다음 날을 누르면 일정이 진행되고 기력이 회복돼요."]], ["경기"]],
	["투구", "첫 스트라이크 잡기", [
		["코스 잡기", "스트라이크존 안쪽을 드래그하세요. 주황 원은 공이 들어갈 수 있는 범위예요. 첫 공은 모서리보다 안쪽을 노려 보세요."],
		["두 번 누르기", "직구를 한 번 누르면 게이지가 움직여요. 원하는 힘에서 같은 구종을 다시 눌러 던지세요. 계속 세게 던지면 더 빨리 지쳐요."],
		["다음 공 바꾸기", "타자 카드에서 약한 칸을 확인하세요. 두 스트라이크라면 직구와 비슷하게 출발해 낮게 떨어지는 변화구를 시도해 보세요."]], ["투수 능력치", "구종", "개인 구종 연구"]],
	["타격", "첫 안타 만들기", [
		["컨택 선택", "처음에는 컨택으로 시작하세요. 공을 맞히는 원이 넓어요. 존을 벗어날 것 같으면 누르지 말고 기다리세요."],
		["가볍게 탭", "공이 홈에 닿기 직전, 예상 위치를 한 번 누르세요. 너무 빠르거나 늦으면 다음 공에서 조금씩 조절하세요."],
		["방향 정하기", "짧게 밀면 8방향으로 쳐요. 우타자는 왼쪽으로 당기고 오른쪽으로 밀어요. 좌타자는 반대예요. 대각선 위는 높이, 아래는 낮게 보내요."]], ["타자 능력치", "방향 타격"]],
	["주루와 수비", "공이 맞은 다음", [
		["주자 선택", "얼굴을 누르면 뛰던 주자는 돌아오고, 돌아오던 주자는 다시 뛰어요. 강제 진루 중에는 다음 루까지 가요. 오른쪽 버튼은 전체 지시예요. 뜬공이 잡히면 원래 베이스로 돌아가세요."],
		["아웃 잡기", "땅볼을 잡으면 던질 베이스를 고르세요. 뒤 주자에게 밀려 반드시 뛰어야 하는 주자는 공을 들고 베이스를 먼저 밟으면 아웃이에요."],
		["태그와 중계", "강제로 뛰는 상황이 아니면 공을 가진 야수가 주자를 직접 태그해야 해요. 외야에서 먼 베이스를 노릴 때는 중계 송구를 활용하세요."]], ["경기"]],
	["훈련", "기력 15로 다섯 번", [
		["목표 정하기", "능력치 훈련은 1회에 기력 3이 들어요. 5회 중 2회만 성공해도 보너스를 받아요. 자유 불펜에서는 기력과 성장 없이 연습할 수 있어요."],
		["실전 챌린지", "투수는 두 구종의 초반 궤적을 겹쳐 보세요. 타자는 방향 타격으로 좌우에 한 번씩 보내 보세요. 연속 성공하면 점수가 올라요."],
		["구종 키우기", "소속팀 동료에게 구종을 배워요. 이미 익힌 구종은 학습을 중단해도 개인 연구로 계속 키울 수 있어요."]], ["훈련", "실전 챌린지", "성장 2배"]],
	["커리어", "내 선수와 상대 읽기", [
		["선수 성향", "우리 팀에서 구단을 선택하고 선수 이름을 누르세요. 타자의 강한 칸과 약한 칸, 투수의 구종과 맞대결 기록을 볼 수 있어요."],
		["라이벌과 천적", "라이벌은 같은 자리에서 시즌 기록을 겨루는 선수예요. 직접 맞붙은 상대는 8타수부터 타율에 따라 천적이나 우세로 표시돼요."],
		["최근 흐름", "두 타석 이상 참여한 1군 경기가 3번 쌓이면 최근 5경기까지의 출루나 출루 허용에 따라 경기 능력치가 최대 2만큼 달라져요."]], ["유형과 기록", "재능과 특성", "은퇴와 계승"]]
]
var _guide_nav: VBoxContainer
var _guide_body: VBoxContainer
var _guide_scroll: ScrollContainer


func _guide_button(title: String) -> Button:
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(160, 60)
	button.add_theme_font_size_override("font_size", 23)
	var normal := UiThemeHelper.panel_box(Color("1b304d"), Color("304867"), 11)
	var active := UiThemeHelper.panel_box(Color("104e59"), Color("65ebce"), 11)
	active.set_border_width_all(2)
	for key: String in ["normal", "hover", "pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(key, active if key.contains("pressed") else normal)
	button.add_theme_color_override("font_pressed_color", UiThemeHelper.COL_CYAN)
	button.add_theme_color_override("font_hover_pressed_color", UiThemeHelper.COL_CYAN)
	return button


func _build_help_page() -> void:
	var page := HBoxContainer.new()
	page.add_theme_constant_override("separation", 22)
	_pro_tabs.add_child(page)
	UiThemeHelper.montage(page,3,0.10,4)
	_guide_nav = VBoxContainer.new()
	_guide_nav.custom_minimum_size.x = 227
	_guide_nav.add_theme_constant_override("separation", 10)
	page.add_child(_guide_nav)
	for i in GUIDE.size():
		var button := _guide_button(GUIDE[i][0])
		button.custom_minimum_size.x = 214
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_guide_select.bind(i))
		_guide_nav.add_child(button)
	_guide_scroll = ScrollContainer.new()
	_guide_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_guide_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(_guide_scroll)
	_guide_body = VBoxContainer.new()
	_guide_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guide_body.add_theme_constant_override("separation", 12)
	_guide_scroll.add_child(_guide_body)
	_guide_select(0)


func _guide_select(index: int, topic: String = "") -> void:
	for i in _guide_nav.get_child_count():
		var button := _guide_nav.get_child(i) as Button
		button.button_pressed = i == index
	for child in _guide_body.get_children():
		_guide_body.remove_child(child)
		child.queue_free()
	_guide_scroll.scroll_vertical = 0
	var chapter: Array = GUIDE[index]
	var title := _make_page_label(31, UiThemeHelper.COL_GOLD)
	title.text = chapter[1] if topic.is_empty() else topic
	_guide_body.add_child(title)
	var links := HBoxContainer.new()
	links.add_theme_constant_override("separation", 10)
	_guide_body.add_child(links)
	var topics: Array = ["따라 하기"] + chapter[3]
	for item: String in topics:
		var key := "" if item == "따라 하기" else item
		var b := _guide_button(item)
		b.button_pressed = key == topic
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_guide_select.bind(index, key))
		links.add_child(b)
	if topic.is_empty():
		for i in 3:
			_guide_card(i + 1, chapter[2][i][0], chapter[2][i][1])
		var tip := _make_page_label(21, UiThemeHelper.COL_CYAN)
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip.text = "TIP   " + String([
			"기력은 훈련에 쓰고, 투구 체력은 경기 중 공을 던질 때 줄어요.",
			"초구형 타자는 첫 공을 자주 쳐요. 3볼 0스트라이크에서는 공을 기다리는 타자가 많아요.",
			"빠른 직구에 밀리면 타구가 약해져요. 힘보다 타이밍에 먼저 집중하세요.",
			"포수의 어깨와 수비가 좋으면 도루를 막기 쉬워요. 낮은 포크볼은 포구 능력도 중요해요.",
			"내 선수 → 분석에서 코치 추천을 누르면 8타수 이상 쌓인 코스 중 약한 곳을 연습해요. 자료가 부족하면 기본 훈련으로 시작해요.",
			"내 선수 → 성장에서 시즌 목표를 고르세요. 달성하면 시즌당 한 번 훈련 2배권 3장을 받아요. 타자는 감독 신뢰와 경쟁자 실력에 따라 타순이 최대 두 자리 바뀌어요."
		][index])
		_guide_body.add_child(tip)
		return
	for section: Array in HELP:
		if section[0] != topic:
			continue
		var n := 1
		for line: String in String(section[1]).split("\n", false):
			var parts := line.split("  ", false, 1)
			_guide_card(n, parts[0] if parts.size() == 2 else "", parts[-1])
			n += 1


func _guide_card(number: int, heading: String, body: String) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color("162741"), Color("304a69"), 12, 16, 14))
	_guide_body.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)
	var mark := _make_page_label(26, UiThemeHelper.COL_CYAN)
	mark.text = "%02d" % number
	row.add_child(mark)
	if not heading.is_empty():
		var name_label := _make_page_label(23, UiThemeHelper.COL_GOLD)
		name_label.custom_minimum_size.x = 162
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_label.text = heading
		row.add_child(name_label)
	var description := _make_page_label(22)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	description.text = body
	row.add_child(description)


func _make_table(parent: Container, columns: Array, stretch: float) -> Tree:
	var tree: Tree = Tree.new()
	tree.columns = columns.size()
	tree.hide_root = true
	tree.column_titles_visible = true
	tree.select_mode = Tree.SELECT_ROW
	tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tree.size_flags_stretch_ratio = stretch
	tree.add_theme_font_size_override("font_size", 20)
	tree.add_theme_font_size_override("title_button_font_size", 20)
	tree.add_theme_constant_override("v_separation", 10)
	for i: int in range(columns.size()):
		tree.set_column_title(i, columns[i][0])
		tree.set_column_custom_minimum_width(i, columns[i][1])
		tree.set_column_clip_content(i, true)
	parent.add_child(tree)
	return tree


func _add_row(tree: Tree, cells: Array, mine: bool) -> TreeItem:
	var item: TreeItem = tree.create_item(tree.get_root())
	for i: int in range(cells.size()):
		item.set_text(i, str(cells[i]))
		if mine:
			item.set_custom_color(i, UiThemeHelper.COL_GOLD)
	return item


func _refresh_home_player(p: PlayerData, team: TeamData) -> void:
	if team == null:
		_club_label.text = "우리 팀"
		return
	var lg := _mgr.state.league
	var rank := 0
	for row: Dictionary in lg.get_standings():
		rank += 1
		if row.team_id == p.team_id:
			_rank_label.text = "%d위" % rank
			_club_label.text = team.team_name
			_record_label.text = "%d승  %d패  %d무" % [row.w,row.l,row.d]
			break
	var remaining := 0
	for game: Dictionary in lg.schedule:
		if not game.played and not game.get("cancelled_by_strike",false) and (game.home == p.team_id or game.away == p.team_id):
			remaining += 1
	_left_label.text = "잔여 %d경기" % remaining
	var prev: Array = _mgr.state.progress.get("previous_rank",[])
	if prev.size()==4 and prev[0]==p.team_id and int(prev[1])==lg.season_year and int(prev[2])+1==lg.current_day:
		var delta_rank := int(prev[3])-rank
		if delta_rank: _left_label.text += "   "+("▲" if delta_rank>0 else "▼")+str(absi(delta_rank))
	var recent := PackedStringArray()
	for day in range(lg.current_day, -1, -1):
		for index: int in lg.schedule_by_day.get(day, []):
			var game: Dictionary = lg.schedule[index]
			if not game.played or game.get("cancelled_by_strike",false) or p.team_id not in [game.home, game.away]:
				continue
			var home: bool = game.home == p.team_id
			var ours: int = game.home_runs if home else game.away_runs
			var theirs: int = game.away_runs if home else game.home_runs
			recent.append("%s %d–%d" % ["승" if ours > theirs else ("패" if ours < theirs else "무"), ours, theirs])
			if recent.size() == 3:
				break
		if recent.size() == 3:
			break
	for i in _scores.size():
		var score := _scores[i]
		score.visible = i < recent.size()
		if score.visible:
			score.text = recent[i]
			score.add_theme_color_override("font_color",{"승":Color("94f3cc"),"패":Color("ffb5a5"),"무":UiThemeHelper.PAPER}[recent[i].left(1)])
	_portrait_box.queue_redraw()
	_team_record.queue_redraw()
	var goal := _mgr.state.season_goal()
	var gap := int(goal.opt[2]) - int(goal.value)
	if gap > 0 and gap <= (9 if goal.opt[0]=="outs" else 3):
		_left_label.text = "잔여 %d경기  ·  %s" % [remaining,goal.text]
	elif _mgr.state.stage == CareerState.Stage.PRO_SEASON:
		var chase := Achievements.headline(_mgr.state)
		if chase == "": chase = Legends.headline(_mgr.state)
		if chase != "": _left_label.text = "잔여 %d경기  ·  %s" % [remaining,chase]
	if _mgr.state.stage == CareerState.Stage.PRO_SEASON and CallUp.headline(_mgr.state) != "": _left_label.text = CallUp.headline(_mgr.state)
	_preview_strip.hide()
	var fixture := _mgr.today_team_game()
	if not fixture.is_empty():
		var tid: String = fixture.home if fixture.away == p.team_id else fixture.away
		var rival := lg.get_team(tid)
		var sp := LineupBuilder.pick_starting_pitcher(lg,tid,RosterRules.get_active_roster(lg,tid),false)
		var wins := 0
		var losses := 0
		var ties := 0
		for g: Dictionary in lg.schedule:
			if not g.played or g.get("cancelled_by_strike",false) or tid not in [g.home,g.away] or p.team_id not in [g.home,g.away]: continue
			var diff := (int(g.home_runs)-int(g.away_runs))*(1 if g.home==p.team_id else -1)
			wins += int(diff>0)
			losses += int(diff<0)
			ties += int(diff==0)
		_preview_text.text = rival.team_name
		if wins+losses+ties:
			_preview_text.text += "   %d승 %d패 %d무" % [wins,losses,ties]
		_preview_text.add_theme_font_size_override("font_size",23 if wins+losses+ties else 30)
		_preview_text.size_flags_stretch_ratio = 1.4 if wins+losses+ties else 1.0
		_starter_label.text = sp.display_name if sp else "미정"
		_preview_strip.add_theme_stylebox_override("panel",UiThemeHelper.accent_panel_box(rival.primary_color.lightened(0.22),Color("E0EEFB")))
		_preview_strip.show()
	elif _mgr.state.stage == CareerState.Stage.PRO_SEASON:
		_preview_strip.add_theme_stylebox_override("panel",UiThemeHelper.accent_panel_box(UiThemeHelper.COBALT,Color("E0EEFB")))
		_preview_text.text = "휴식일  ·  "+("회복 추천" if _mgr.state.stamina_energy < 40 else "훈련 추천")
		_preview_text.size_flags_stretch_ratio = 1.2
		_preview_text.add_theme_font_size_override("font_size",23)
		_starter_label.text = goal.text
		_preview_strip.show()
	_preview_caption.text = "시즌 목표" if fixture.is_empty() else "예상 선발"
	_preview_badge.text = "OFF" if fixture.is_empty() else "VS"
	var done := _mgr.today_result()
	if fixture.is_empty() and not done.is_empty() and _preview_strip.visible:
		_preview_text.text = "오늘 경기 끝  ·  " + done
		_preview_badge.text = "END"
	var big := BigGames.today(_mgr)
	if not big.is_empty():
		_preview_strip.add_theme_stylebox_override("panel",UiThemeHelper.accent_panel_box(UiThemeHelper.COL_GOLD,Color("ffe9ad")))
		_preview_badge.text = "★"
		_preview_text.text = big.title
		_preview_text.add_theme_font_size_override("font_size",26)
		_preview_text.size_flags_stretch_ratio = 1.5
		_preview_caption.text = "목표"
		_starter_label.text = "%s  +%d장" % [big.goal,BigGames.TICKETS]
	_starter_label.add_theme_font_size_override("font_size",24 if big else 29)
	_portrait.display(p, team)
	var rows := home_stat_rows(p, lg)
	for i in 2:
		var vals: Dictionary = rows[i]
		for j in 5:
			var cell := _stat_rows[i].get_child(j) as VBoxContainer
			(cell.get_child(0) as Label).text = vals.keys()[j]
			(cell.get_child(1) as Label).text = str(vals.values()[j])


static func home_stat_rows(p: PlayerData, lg: LeagueState) -> Array[Dictionary]:
	var ctx := SabermetricsEngine.build_context(lg)
	if p.is_pitcher():
		var pl := lg.get_pitching_line(p.player_id)
		var war := float(SabermetricsEngine.pitcher_metrics(pl, ctx)["war"])
		return [{"경기": pl.g, "승": pl.w, "패": pl.l, "ERA": "%.2f" % pl.era() if pl.outs else "—", "WAR": "%.1f" % war},
			{"구속": p.velocity, "구위": p.stuff, "변화": p.movement, "제구": p.control, "체력": p.stamina}]
	var bl := lg.get_batting_line(p.player_id)
	var bwar := float(SabermetricsEngine.batter_metrics(bl, p, ctx)["war"])
	return [{"경기": bl.g, "타율": "%.3f" % bl.avg() if bl.ab else "—", "홈런": bl.hr, "OPS": "%.3f" % bl.ops() if bl.pa else "—", "WAR": "%.1f" % bwar},
		{"컨택": p.contact, "파워": p.power, "선구": p.eye, "주루": p.speed, "수비": p.fielding}]


func _refresh_team_page() -> void:
	var lg: LeagueState = _mgr.state.league
	var me: PlayerData = _mgr.state.player
	_standings_tree.clear()
	_standings_tree.create_item()
	_team_lbl.text = "무소속"
	var initial: TreeItem
	var rank: int = 0
	for r: Dictionary in lg.get_standings():
		rank += 1
		var record: String = "%d-%d-%d" % [r["w"], r["l"], r["d"]]
		var row := _add_row(_standings_tree, [rank, r["team_name"], record, "%.3f" % r["pct"], "-" if rank == 1 else "%.1f" % r["gb"]], false)
		row.set_metadata(0, r["team_id"])
		row.set_metadata(1, "%s  %d위  ·  %d승 %d패 %d무" % [r["team_name"], rank, r["w"], r["l"], r["d"]])
		if initial == null or r["team_id"] == me.team_id:
			initial = row
	if initial != null:
		_standings_tree.set_selected(initial, 0)
		_standings_tree.ensure_cursor_is_visible()


func _refresh_selected_roster() -> void:
	var selected := _standings_tree.get_selected()
	if selected == null:
		return
	_standings_tree.queue_redraw()
	var lg: LeagueState = _mgr.state.league
	var me: PlayerData = _mgr.state.player
	_team_lbl.text = selected.get_metadata(1)
	for i: int in range(2):
		_roster_btns[i].modulate.a = 1.0 if (i == 0) == _roster_pitchers else 0.5
	_roster_tree.clear()
	_roster_tree.create_item()
	var tid: String = selected.get_metadata(0)
	var players: Array[PlayerData] = lg.get_team_players(tid).filter(func(p: PlayerData) -> bool: return p.is_pitcher() == _roster_pitchers)
	var ids: Array = lg.custom_rotation_ids.get(tid, [])
	var idx := int(lg.rotation_index.get(tid, 0))
	var scheduled: PlayerData = null
	if tid == me.team_id and ids.has(me.player_id):
		scheduled = lg.get_player(ids[idx % ids.size()])
	var active := RosterRules.get_active_roster(lg, tid, false, scheduled)
	var order: Array[PlayerData] = []
	var positions: Array = []
	_roster_tree.set_column_title(1, "예상 선발·보직" if _roster_pitchers else "예상 타순·수비")
	if _roster_pitchers:
		if scheduled != null:
			var starter := LineupBuilder.career_starter(active, scheduled, me, ids)
			if starter != null:
				order.append(starter)
			for i in range(1, ids.size()):
				var sp := lg.get_player(ids[(idx + i) % ids.size()])
				if sp != null and sp != starter:
					order.append(sp)
		else:
			var members := LineupBuilder.rotation_members(lg, tid, active)
			var next := LineupBuilder.pick_starting_pitcher(lg, tid, active, false)
			if next != null:
				order.append(next)
			var start := members.find(next) + 1
			for i in members.size():
				var sp := members[(start + i) % members.size()]
				if sp != next:
					order.append(sp)
	else:
		var lineup := LineupBuilder.build_lineup(active, lg, tid)
		order.assign(lineup.batters)
		positions = lineup.positions
	players.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
		if order.has(a) or order.has(b):
			return order.has(a) and (not order.has(b) or order.find(a) < order.find(b))
		return a.overall() > b.overall() if a.roster_status == b.roster_status else a.roster_status < b.roster_status
	)
	for p: PlayerData in players:
		var status: String = {PlayerData.RosterStatus.FIRST_TEAM: "1군", PlayerData.RosterStatus.INJURED_LIST: "부상"}.get(p.roster_status, "2군")
		var slot := order.find(p)
		var role: String = POS_NAMES.get(p.role_label(), p.role_label())
		if p.is_injured():
			status = "부상"
		elif role == "선발" and status == "1군" and slot < 0:
			role = "선발 휴식" if p.fatigue > 15.0 else "선발 후보"
		if slot >= 0:
			if _roster_pitchers:
				role = "다음 선발" if slot == 0 else "%d번째 선발" % (slot + 1)
			else:
				role = "%d번 %s" % [slot + 1, POS_NAMES.get(positions[slot], positions[slot])]
		var row := _add_row(_roster_tree, [p.display_name, role, roundi(p.overall()), status, _season_line(lg, p)], p == me)
		row.set_metadata(0, p)
		if slot >= 0 and p != me:
			row.set_custom_color(1, UiThemeHelper.COL_CYAN)
	if not players.is_empty():
		_roster_tree.scroll_to_item(_roster_tree.get_root().get_first_child())


func _season_line(lg: LeagueState, p: PlayerData) -> String:
	if p.is_pitcher():
		var pl: PitchingLine = lg.get_pitching_line(p.player_id)
		return "%d경기 %d승 %d패 · ERA %.2f" % [pl.g, pl.w, pl.l, pl.era()] if pl.g > 0 else "-"
	var bl: BattingLine = lg.get_batting_line(p.player_id)
	return "%d경기 %.3f · 홈런 %d · 타점 %d" % [bl.g, bl.avg(), bl.hr, bl.rbi] if bl.g > 0 else "-"


var _camp_btn: Button
var _raise_btn: Button
var _wait_btn: Button


## 연봉 협상: 얼마를 더 부를지 고른다. 두 번 거절당하면 3년차부터 KBO 연봉 조정을 신청할 수 있다
func _ask_raise() -> void:
	var st := _mgr.state
	var w := OffSeason.winter(st)
	var col := _career_popup("연봉 협상")
	var dlg := col.get_parent() as AcceptDialog
	var info := _make_page_label(23)
	info.text = "구단 제시 %s\n성적으로 본 내 몸값 %s\n남은 협상 %d번" % [_cash_text(st.pending_salary_offer_krw),_cash_text(int(int(w.fair)*st.fa_value_mult)),OffSeason.TRIES-int(w.tries)]
	col.add_child(info)
	var done := func() -> void:
		GameSession.autosave_career()
		_refresh_view()
		dlg.hide()
		if OffSeason.can_ask(st) or OffSeason.can_arbitrate(st): _ask_raise.call_deferred()
	if OffSeason.can_ask(st):
		for rate: float in OffSeason.ASKS:
			var b := UiThemeHelper.make_big_button("%s 요구   ·   수락 %d%%" % [_cash_text(OffSeason.ask_amount(st,rate)),OffSeason.ask_odds(st,rate)],UiThemeHelper.COBALT,Vector2(560,70),22)
			b.pressed.connect(func() -> void:
				OffSeason.ask(st,rate,_mgr._rng)
				done.call())
			col.add_child(b)
	elif OffSeason.can_arbitrate(st):
		info.text += "\n구단이 더는 올려 주지 않습니다. 조정 결과는 바꿀 수 없고 구단 관계가 10 내려갑니다."
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var b := UiThemeHelper.make_big_button("연봉 조정 %s   ·   승리 %d%%" % [_cash_text(OffSeason.arbitration_claim(st)),OffSeason.arbitration_odds(st)],Color(0.72,0.42,0.14),Vector2(560,70),22)
		b.pressed.connect(func() -> void:
			OffSeason.arbitrate(st,_mgr._rng)
			done.call())
		col.add_child(b)
	dlg.popup_centered_clamped(Vector2i(680,430),0.95)


## 겨울 훈련: 구단 캠프는 무료 한 번, 해외 개인 훈련은 내 돈으로 한 번 더
func _camp() -> void:
	var abroad := _mgr.camp_options().is_empty()
	var options := _mgr.train_options(OffSeason.ABROAD_GAIN if abroad else 50.0)
	if options.is_empty() or (abroad and not OffSeason.can_go_abroad(_mgr.state)): return
	var col := _career_popup("해외 개인 훈련  ·  %s" % _cash_text(OffSeason.ABROAD_PRICE) if abroad else "비시즌 캠프  ·  시즌 1회 무료")
	var dlg := col.get_parent() as AcceptDialog
	for key in options:
		var label := "%s   %d   ·   성장 진행도 +%.1f%%" % [_report_labels()[key],_mgr.state.player.get(key),options[key]]
		var btn := UiThemeHelper.make_big_button(label,UiThemeHelper.COBALT,Vector2(540,76),22)
		btn.pressed.connect(func() -> void:
			if abroad: _mgr.train_abroad(key)
			else: _mgr.camp(key)
			dlg.hide()
			_refresh_view()
			GameSession.autosave_career())
		col.add_child(btn)
	dlg.popup_centered_clamped(Vector2i(680,390),0.95)


func _negotiate(idx: int) -> void:
	var terms := _mgr.fa_terms(idx)
	if terms.is_empty(): return
	var offer: Dictionary = _mgr.state.pending_fa_offers[idx]
	var col := _career_popup(offer.team_name + "  ·  FA 협상")
	var dlg := col.get_parent() as AcceptDialog
	var info := _make_page_label(24)
	info.text = OffSeason.offer_text(offer) + "\n같은 보직에서 나와 OVR이 같거나 높은 1군 선수  %d명" % terms.depth
	col.add_child(info)
	if offer.has("negotiated"):
		info.text += "\n역제안 %s  ·  최종 조건" % ("수락" if offer.negotiated else "거절")
	else:
		info.text += "\n수락 시 %s    ·    거절 시 %s" % [_cash_text(terms.up),_cash_text(terms.down)]
		var counter := UiThemeHelper.make_big_button("역제안  ·  수락 확률 %d%%  ·  1회" % terms.odds,UiThemeHelper.COBALT,Vector2(600,72),22)
		counter.pressed.connect(func() -> void:
			if not _mgr.counter_fa(idx): return
			dlg.hide()
			_refresh_view()
			_fa_offers_list.select(idx)
			GameSession.autosave_career()
			_negotiate.call_deferred(idx))
		col.add_child(counter)
	var sign := UiThemeHelper.make_big_button("이 조건으로 계약",Color(0.16,0.56,0.40),Vector2(600,72),22)
	sign.pressed.connect(func() -> void:
		dlg.hide()
		_sign_contract(idx))
	col.add_child(sign)
	dlg.popup_centered_clamped(Vector2i(820,424),0.95)


func _sign_contract(offer_idx: int) -> void:
	if _mgr.state.retired:
		_new_origin.clear()
		_rerolls_left = PlayerTalent.MAX_REROLLS
		_mgr.state.stage = CareerState.Stage.CREATE
		_show_create_step(0)
		_refresh_view()
		return
	_mgr.accept_offseason_contract(offer_idx)
	_show_pro_page(PAGE_HOME)
	_refresh_view()


func _on_create_and_draft() -> void:
	var arch: String = (["POWER", "CONTROL", "ALL"] if _new_is_pitcher else ["POWER", "CONTACT", "ALL"])[_new_style]
	_mgr.create_player_and_draft(_new_name, _new_is_pitcher, _new_pos, arch, 0, _new_origin)
	if _new_is_pitcher:
		_mgr.state.player.pitching_form = _new_form as PlayerData.PitchingForm
	else:
		_mgr.state.player.batting_form = _new_form as PlayerData.BattingForm
	_refresh_view()


func _on_pro_form_changed(idx: int) -> void:
	if _mgr == null or _mgr.state == null or _mgr.state.player == null:
		return
	var p: PlayerData = _mgr.state.player
	if p.is_pitcher():
		if idx == int(p.pitching_form):
			return
		p.pitching_form = clampi(idx, 0, 4) as PlayerData.PitchingForm
		_mgr.state.add_log("[폼 변경] 투구폼을 '%s'(으)로 교정했습니다." % p.pitching_form_name())
	else:
		if idx == int(p.batting_form):
			return
		p.batting_form = clampi(idx, 0, 4) as PlayerData.BattingForm
		_mgr.state.add_log("[폼 변경] 타격폼을 '%s'(으)로 교정했습니다." % p.batting_form_name())
	_mgr.state.change_form()
	_refresh_view()


func _do_college_train(focus: String) -> void:
	_mgr.train_college_semester(focus)
	_refresh_view()


## 날짜가 넘어가면 달력 한 장이 넘어가는 장면 (누르면 바로 닫힌다)
func _play_day_flip(from: Dictionary, to: Dictionary, days: int) -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.96, 0.96, 0.94), Color(0.80, 0.18, 0.18), 16, 0, 0))
	card.custom_minimum_size = Vector2(260.0, 280.0)
	card.size = card.custom_minimum_size
	card.position = (get_viewport_rect().size - card.size) * 0.5
	card.pivot_offset = card.size * 0.5
	dim.add_child(card)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(v)
	var month := Label.new()
	var num := Label.new()
	for pair: Array in [[month, 32, Color(0.80, 0.18, 0.18)], [num, 120, Color(0.10, 0.12, 0.18)]]:
		var l: Label = pair[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", int(pair[1]))
		l.add_theme_color_override("font_color", pair[2] as Color)
		l.add_theme_font_override("font", GameConfig.display_font)
		v.add_child(l)
	var show_date := func(d: Dictionary) -> void:
		month.text = "%d월" % d["month"]
		num.text = str(int(d["day"]))
	show_date.call(from)
	var note := Label.new()
	note.text = "하루가 지났어요" if days == 1 else "%d일이 지났어요" % days
	note.add_theme_font_size_override("font_size", 30)
	note.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.size = Vector2(600.0, 50.0)
	note.position = Vector2((get_viewport_rect().size.x - 600.0) * 0.5, card.position.y + card.size.y + 24.0)
	note.modulate.a = 0.0
	dim.add_child(note)
	var tw := dim.create_tween()
	tw.tween_interval(0.25)
	tw.tween_property(card, "scale:y", 0.0, 0.18).set_ease(Tween.EASE_IN)
	tw.tween_callback(show_date.bind(to))
	tw.tween_property(card, "scale:y", 1.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(note, "modulate:a", 1.0, 0.2)
	tw.tween_interval(0.7)
	tw.tween_property(dim, "modulate:a", 0.0, 0.25)
	tw.tween_callback(dim.queue_free)
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			dim.queue_free())


func _advance_career_days(days: int) -> void:
	if not GameSession.load_match().is_empty():
		_show_alert("진행 중인 경기", "하던 경기를 먼저 끝내 주세요.")
		return
	var res: Dictionary
	var st := _mgr.state
	if st.stage != CareerState.Stage.PRO_SEASON:
		_show_pro_page(PAGE_CONTRACT)
		return
	var until_start := days == -1
	if until_start:
		if _mgr.days_to_start() <= 0: return
		days = maxi(2,SeasonScheduler.last_game_day(st.league)-st.league.current_day+1)
	var until_big := days == -2
	if until_big: days = 30
	var done := 0
	var trained := 0
	st.new_unlocks.clear()
	var before := _progress_snapshot() if days > 1 else {}
	for i in maxi(days, 1):
		if until_start and i > 0 and (_mgr.days_to_start() <= 0 or st.suspension_games > 0): break
		if until_big and i > 0 and not BigGames.today(_mgr).is_empty(): break
		res = _mgr.advance_one_game() if days == 0 else _mgr.advance_pro_days(1, days > 1)
		done += int(res.get("days", 0))
		trained += int(res.get("trained", 0))
		if not res.ok or res.get("season_ended", false):
			break
		var ev: Dictionary = res.get("triggered_event", {})
		if not ev.is_empty():
			_refresh_view()
			_event_dialog.present_event(ev, st.league, st.season_sim, st)
			if days > 1:
				_event_dialog.title = "%d일 진행 · 다음 선발까지" % done if until_start else "%d / %d일 진행 중 · 닫으면 계속" % [done, days]
				await _event_dialog.visibility_changed
				await get_tree().process_frame
	_refresh_view()
	var ended := bool(res.get("season_ended", false))
	if ended:
		_show_pro_page(PAGE_CONTRACT)
		if st.retired:
			_show_farewell()
			return
	if days > 1:
		_progress_report(before,done,trained,String(res.reason) if ended or not res.ok else "")
	elif ended:
		_show_alert("정규시즌 종료!",String(res.reason)+("\n\n★ "+"\n★ ".join(st.new_unlocks) if st.new_unlocks else ""))
	elif st.new_unlocks:
		_show_alert("업적 달성!","★ "+"\n★ ".join(st.new_unlocks))


func _on_buy_selected_trait() -> void:
	var sel: PackedInt32Array = _spirits_traits_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _style_keys.size():
		return
	var key: String = _style_keys[sel[0]]
	if not _mgr.state.unlocked(key):
		_show_alert("특수능력", "%s: 두 능력치(%s)가 모두 81 이상이어야 합니다." % [key, String(_mgr.state.styles()[key][2])])
		return
	_mgr.state.selected_style = key
	_refresh_view()


func _on_proactive_action(action_id: String) -> void:
	var res: Dictionary = _mgr.trigger_proactive_action(action_id)
	_refresh_view()
	_refresh_news()
	_show_alert(String(res.get("title", "커리어 이슈")), String(res.get("reason", "")))


func _on_career_3d_play() -> void:
	if _mgr.state.stage != CareerState.Stage.PRO_SEASON:
		_show_pro_page(PAGE_CONTRACT)
		return
	var today: Dictionary = _mgr.get_today_match()
	var game: Dictionary = today["game"] if bool(today["ok"]) else _mgr.today_team_game()
	if game.is_empty():
		return
	GameSession.active_game_dict = game
	GameSession.career_watch_only = not bool(today["ok"]) # 내가 못 나가는 날은 우리 팀 경기를 관전한다
	GameSession.is_career_3d_mode = true
	GameSession.return_scene_path = "res://scenes/ui/career_dashboard_scene.tscn"
	UiThemeHelper.transition(self,"res://scenes/match3d/match_3d_scene.tscn","경기 준비 중   ·   상대 이름을 누르면 능력치를 확인할 수 있어요")


## 7일·30일 진행 때 훈련할 집중 능력치(최대 3개)를 고른다
func _add_training_modes(col: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",10)
	col.add_child(row)
	var hint := _make_page_label(20, UiThemeHelper.B_MUTED)
	col.add_child(hint)
	var refresh := func() -> void:
		var mode := _mgr.auto_mode()
		for child: Button in row.get_children():
			var selected := child.name == mode
			child.text = ("✓ " if selected else "") + String(CareerManager.AUTO_MODES[child.name])
			var bg := UiThemeHelper.B_YELLOW if selected else UiThemeHelper.B_CARD
			child.add_theme_stylebox_override("normal",UiThemeHelper.b_box(bg,12,3))
			child.add_theme_stylebox_override("hover",UiThemeHelper.b_box(bg.lightened(0.08),12,3))
			for color in ["font_color","font_hover_color"]:
				child.add_theme_color_override(color, UiThemeHelper.B_INK if selected else Color.WHITE)
		hint.text = {"growth":"기력이 3 미만이 될 때까지 훈련합니다.", "balanced":"기력 40 이상을 남겨 보통 이상의 컨디션을 목표로 합니다.", "game":"기력 70 이상을 남겨 호조를 유지합니다.", "rest":"자동 훈련 없이 기력을 회복합니다."}[mode]
		var p := _mgr.state.player
		if p.is_pitcher() and p.pitcher_role == PlayerData.PitcherRole.STARTER and mode in ["growth","balanced"]:
			hint.text += "\n선발 보호   ·   등판 2일 전 55 이상   /   전날·당일 70 이상"
		if mode != "rest":
			hint.text += "\n목표 기력이 부족하면 훈련을 쉽니다. 성장 2배권은 쓰지 않습니다."
	for mode: String in CareerManager.AUTO_MODES:
		var b := UiThemeHelper.make_b_button("",UiThemeHelper.B_CARD,21)
		b.name = mode
		b.add_theme_constant_override("outline_size",0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(166,66)
		row.add_child(b)
		b.pressed.connect(func() -> void:
			_mgr.state.progress["auto_mode"] = mode
			_refresh_menu_notes()
			refresh.call()
			GameSession.autosave_career())
	refresh.call()


func _pick_duration() -> void:
	var col := _career_popup("자동 진행 · 자동 훈련")
	col.add_theme_constant_override("separation",9)
	var dlg := col.get_parent() as AcceptDialog
	var p := _mgr.state.player
	var starter := p.is_pitcher() and p.pitcher_role == PlayerData.PitcherRole.STARTER
	var durations := HBoxContainer.new()
	durations.add_theme_constant_override("separation",10)
	col.add_child(durations)
	var choices := ButtonGroup.new()
	for days in [7,30,-2,-1]:
		if days == -1 and not starter: continue
		var option := UiThemeHelper.make_b_button({-1:"다음 선발까지",-2:"특별 경기까지"}.get(days,"%d일" % days),UiThemeHelper.B_CARD,22)
		option.toggle_mode = true
		option.button_group = choices
		option.set_meta("days",days)
		option.button_pressed = days == 7
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.add_theme_stylebox_override("pressed",UiThemeHelper.b_box(UiThemeHelper.COBALT,12,2))
		option.add_theme_stylebox_override("hover_pressed",UiThemeHelper.b_box(UiThemeHelper.COBALT,12,2))
		option.toggled.connect(func(active: bool) -> void:
			option.text = ("✓ " if active else "") + option.text.trim_prefix("✓ "))
		if option.button_pressed: option.text = "✓ "+option.text
		durations.add_child(option)
	var lbl := _make_page_label(21,UiThemeHelper.ICE)
	lbl.text = "자동 훈련 강도"
	if starter:
		var today := _mgr.get_today_match()
		lbl.text += "     ·     " + ("오늘 선발" if today.ok else str(today.label))
	col.add_child(lbl)
	_add_training_modes(col)
	var focus := _make_page_label(20)
	focus.text = "집중 능력치  ·  최대 3개   /   미선택 시 전체에서 낮은 순으로 훈련 (효율 70%)"
	col.add_child(focus)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",12)
	col.add_child(row)
	var warning := _make_page_label(21,UiThemeHelper.COL_GOLD)
	col.add_child(warning)
	for key: String in _mgr.auto_train_keys():
		var text := "%s %d" % [CareerManager.TRAIN_LABELS[key],int(_mgr.state.player.get(key))]
		var b := UiThemeHelper.make_b_button(text,B_BLUE,22)
		b.add_theme_constant_override("outline_size",0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
		var update := func() -> void:
			var selected := key in _mgr.focus_stats()
			b.text = ("✓ " if selected else "") + text
			b.add_theme_stylebox_override("normal",UiThemeHelper.b_box(Color("116a73") if selected else B_BLUE))
		update.call()
		b.pressed.connect(func() -> void:
			if not _mgr.toggle_focus(key):
				warning.text = "최대 3개까지 선택할 수 있어요."
				return
			warning.text = ""
			update.call()
			GameSession.autosave_career())
	var start := UiThemeHelper.make_b_button("자동 진행 시작",UiThemeHelper.ICE,23)
	col.add_child(start)
	start.pressed.connect(func() -> void:
		var days := int(choices.get_pressed_button().get_meta("days"))
		if days == -1:
			var wait := _mgr.days_to_start()
			if wait < 0 or _mgr.state.suspension_games > 0:
				warning.text = "예정된 선발 등판이 없거나 출전할 수 없는 상태입니다."
				return
			if wait == 0:
				warning.text = "오늘이 선발 등판일입니다. 홈에서 경기를 시작하세요."
				return
		dlg.hide()
		_show_pro_page(PAGE_HOME)
		_advance_career_days.call_deferred(days))
	dlg.popup_centered_clamped(Vector2i(940,575),0.94)


func _show_alert(heading: String, body_txt: String) -> void:
	_alert_dialog.title = heading
	_alert_dialog.dialog_text = body_txt
	_alert_dialog.popup_centered()


func _refresh_view() -> void:
	var st: CareerState = _mgr.state
	_create_panel.visible = (st.stage == CareerState.Stage.CREATE)
	_draft_panel.visible = (st.stage == CareerState.Stage.DRAFT_OFFER)
	_college_panel.visible = (st.stage == CareerState.Stage.COLLEGE)
	_pro_panel.visible = (st.stage == CareerState.Stage.PRO_SEASON or st.stage == CareerState.Stage.OFFSEASON)

	if st.player == null:
		return
	GameSession.autosave_career()

	if st.stage == CareerState.Stage.DRAFT_OFFER:
		_college_btn.visible = not st.went_to_college # 대학은 한 번만
		var t: TeamData = st.league.get_team(st.draft_team_id)
		if st.draft_round > 0 and t != null:
			_draft_desc_lbl.text = "축하합니다! %s 선수(%s, OVR %.1f)는 [%s] 구단에 %d라운드로 지명되었습니다!%s" % [
				st.player.display_name, st.player.role_label(), st.player.overall(), t.team_name, st.draft_round,
				"" if st.went_to_college else "\n\n바로 입단하거나, 대학에 가서 더 높은 순위를 노릴 수 있습니다. 대학은 한 번만 갈 수 있습니다.",
			]
			_accept_draft_btn.disabled = false
		else:
			_draft_desc_lbl.text = "%s 선수(%s, OVR %.1f)는 이번 드래프트에서 아쉽게 미지명되었습니다.\n\n대학 진학을 선택해 기량을 끌어올린 뒤 얼리 드래프트 또는 대졸 드래프트에 재도전하세요!" % [
				st.player.display_name, st.player.role_label(), st.player.overall(),
			]
			_accept_draft_btn.disabled = true

	elif st.stage == CareerState.Stage.COLLEGE:
		_college_info_lbl.text = "%s (%s, %d세) | 대학 %d학년 %d학기 | 종합 OVR %.1f | 전국대회 MVP %d회" % [
			st.player.display_name, st.player.role_label(), st.player.age,
			st.college_year, st.college_semester, st.player.overall(), st.college_mvps,
		]
		_update_radar(_college_radar, st.player)
		_early_draft_btn.disabled = not _mgr.can_declare_early_draft()
		_college_log_list.clear()
		for i: int in range(st.history_log.size() - 1, -1, -1):
			_college_log_list.add_item(st.history_log[i])

	elif st.stage == CareerState.Stage.PRO_SEASON or st.stage == CareerState.Stage.OFFSEASON:
		var p: PlayerData = st.player
		var t2: TeamData = st.league.get_team(p.team_id)
		var is_off: bool = (st.stage == CareerState.Stage.OFFSEASON)
		_pro_header_lbl.text = "#%d  %s" % [p.jersey_number(), p.display_name]
		var ovr: int = roundi(p.overall())
		_set_tile(_ovr_tile, "OVR", str(ovr), UiThemeHelper.COBALT, UiThemeHelper.B_INK)
		var day: Dictionary = KboCalendar.day_to_date(st.league.season_year, st.league.current_day)
		var day_key: int = st.league.season_year * 1000 + st.league.current_day
		if _shown_day_key > 0 and day_key > _shown_day_key and st.league.season_year * 1000 == _shown_day_key - _shown_day_key % 1000:
			_play_day_flip(KboCalendar.day_to_date(st.league.season_year, _shown_day_key % 1000), day, day_key - _shown_day_key)
		_shown_day_key = day_key
		_set_tile(_date_tile, "%d월" % day["month"], str(int(day["day"])), UiThemeHelper.COBALT, UiThemeHelper.B_INK)
		var sub_parts: PackedStringArray = PackedStringArray([
			t2.team_name if t2 != null else "무소속",
			"1군" if p.roster_status == PlayerData.RosterStatus.FIRST_TEAM else "2군",
			"%d 시즌" % st.league.season_year,
		])
		var form := st.recent_form()
		var bonus: int = st.condition_bonus() + form
		var condition := st.condition_label() if form == 0 else ("▲ 상승세" if form > 0 else "▼ 슬럼프")
		(_cond_chip.get_child(0) as Label).text = "컨디션 %s %+d" % [condition, bonus]
		var cond_sb: StyleBoxFlat = _cond_chip.get_theme_stylebox("panel") as StyleBoxFlat
		cond_sb.bg_color = UiThemeHelper.ICE if bonus > 0 else (UiThemeHelper.PAPER if bonus == 0 else Color("ffc2ad"))
		(_energy_chip.get_child(0) as Label).text = "기력 %d  ›" % st.stamina_energy
		_energy_chip.queue_redraw()
		if st.suspension_games > 0:
			sub_parts.append("출장정지 %d경기" % st.suspension_games)
		_pro_sub_lbl.text = "  ·  ".join(sub_parts)
		_refresh_cash(st.personal_cash_krw)
		_cash_button.tooltip_text = "보유 현금 · 선수 상점"
		_refresh_home_player(p, t2)
		if _pro_page == PAGE_MENU: _refresh_menu_notes()
		var game_card: Button = _home_cards.get_child(0) as Button
		var resuming: bool = not GameSession.load_match().is_empty()
		_game_tint(game_card,UiThemeHelper.COBALT)
		UiIcons.set_text(game_card, "은퇴 · 계승" if st.retired else "계약")
		game_card.disabled = false
		if resuming:
			UiIcons.set_text(game_card, "경기\n이어하기")
		elif not is_off:
			var today: Dictionary = _mgr.get_today_match()
			var watch: bool = not bool(today["ok"]) and _mgr.team_game_today() and not _mgr.played_today()
			UiIcons.set_text(game_card, "%s\n%s" % ["관전" if watch else "경기", today["label"]])
			game_card.disabled = not bool(today["ok"]) and not watch
			if watch: _game_tint(game_card,UiThemeHelper.ICE)
			elif game_card.disabled: _game_tint(game_card,Color("d4dce4"))
			elif p.is_pitcher() and p.pitcher_role == PlayerData.PitcherRole.STARTER:
				UiIcons.set_text(game_card,"오늘 선발\n"+str(today.label))
				_game_tint(game_card,Color("ffe299"))
		var recovery := mini(_mgr.daily_recovery(), 100 - st.stamina_energy)
		(_home_cards.get_child(2) as Button).text = "다음 날\n기력 +%d" % recovery if recovery > 0 else "다음 날"
		(_home_cards.get_child(1) as Button).disabled = is_off or resuming
		(_home_cards.get_child(2) as Button).disabled = is_off or resuming
		_update_radar(_pro_radar, p)
		_profile_title.text = "★  %s급    ·    %s" % [PlayerData.ovr_grade(p.overall()),p.play_profile()]
		_profile_badge.text = "◆  %s    ·    우승 %d회" % [st.active_style() if st.active_style()!="" else p.role_label(),st.championships_won]
		_sync_pro_form_selector(p)

		if not p.is_pitcher():
			var bl: BattingLine = st.league.get_batting_line(p.player_id)
			_pro_stats_lbl.text = PlayerTalent.summary(st) + "\n%d세 · %d년차 · 우승 %d회 · 연봉 %s · 자산 %s\n구단 관계 %d · FA 연차 %d년\nG %d | PA %d | AVG %.3f | OPS %.3f\nHR %d | RBI %d | SB %d | 2군 %dG" % [
				p.age, st.career_season_no, st.championships_won, UiThemeHelper.format_krw_eok(p.annual_salary_krw), UiThemeHelper.format_krw_eok(st.personal_cash_krw),
				st.club_relation, p.fa_years_accrued, bl.g, bl.pa, bl.avg(), bl.ops(), bl.hr, bl.rbi, bl.sb, p.futures_games,
			]
		else:
			var pl: PitchingLine = st.league.get_pitching_line(p.player_id)
			_pro_stats_lbl.text = PlayerTalent.summary(st) + "\n%d세 · %d년차 · 우승 %d회 · 연봉 %s · 자산 %s\n구단 관계 %d · FA 연차 %d년\nG %d | IP %s | %d승 %d패 %dSV\nERA %.2f | WHIP %.2f | K %d | 2군 %dG" % [
				p.age, st.career_season_no, st.championships_won, UiThemeHelper.format_krw_eok(p.annual_salary_krw), UiThemeHelper.format_krw_eok(st.personal_cash_krw),
				st.club_relation, p.fa_years_accrued, pl.g, pl.ip_display(), pl.w, pl.l, pl.sv, pl.era(), pl.whip(), pl.so, p.futures_games,
			]

		_styles.clear()
		if true:
			_styles.add_item("유형 선택")
			_styles.set_item_disabled(0, true)
			for key: String in st.styles():
				var data: Array = st.styles()[key]
				var index := _styles.item_count
				_styles.add_item("%s  ·  %s 81+  ·  %s" % [key, data[2], data[3]])
				_styles.set_item_metadata(index, key)
				_styles.set_item_disabled(index, not st.unlocked(key))
				if st.active_style() == key:
					_styles.select(index)
			_styles.fit_to_longest_item = false
			_styles.text = st.active_style() if st.active_style() != "" else "유형 조건"
			_styles.disabled = resuming
			_pro_stats_lbl.text += "\n감독 신뢰 %d" % st.manager_trust
			var records := st.acquired_traits.filter(func(k: String) -> bool: return k in ["탈삼진 머신", "철완", "불패의 에이스"])
			if not records.is_empty():
				_pro_stats_lbl.text += "  ·  " + " / ".join(records)
		_pro_form_opt.disabled = resuming
		if st.form_days > 0:
			_pro_stats_lbl.text += "  ·  적응 %d일 (-1)" % st.form_days
		_pro_stats_lbl.text += CallUp.detail(st)
		var other := st.rival()
		_comparison.text = "내 기록   " + st.season_line(p)
		if other:
			_comparison.text += "\n라이벌   " + st.season_line(other)
		for key: String in ["INTENTIONAL_BRAWL","UMPIRE_PROTEST"]:
			var brawl := key == "INTENTIONAL_BRAWL"
			var effects := {"clutch":4} if brawl else {"eye":2,"clutch":2}
			var hint := String(ScenarioEventEngine.career_choice({"effects":effects},st).hint)
			issue_buttons[key].text = "벤치클리어링   |   %s · 4~10경기 정지 · 벌금 800만원 · 관계 -10" % hint if brawl else "심판 항의   |   %s · 2경기 정지 · 벌금 300만원" % hint
		_pro_log_list.clear()
		if st.progress.has("recent_games"):
			_pro_log_list.add_item("최근 흐름  %+d  ·  최근 최대 5경기 반영" % st.recent_form())
		for entry: String in st.progress.get("hall", []):
			_pro_log_list.add_item("명예의 전당 · " + entry)
		for j: int in range(st.history_log.size() - 1, -1, -1):
			_pro_log_list.add_item(st.history_log[j])

		# 특수능력 탭: 두 능력치가 모두 81 이상이면 열리는 유형
		if _spirits_status_lbl != null:
			_spirits_status_lbl.text = "두 능력치가 모두 81 이상이면 열립니다  ·  지금: %s" % (st.active_style() if st.active_style() != "" else "없음")
			_spirits_mission_lbl.text = "미션: %s (성공하면 성장 2배 +1회)" % _mgr.get_active_mission_text()
			_style_keys.assign(st.styles().keys())
			_spirits_traits_list.clear()
			for key: String in _style_keys:
				var data: Array = st.styles()[key]
				_spirits_traits_list.add_item("%s%s   |   %s 81+   |   %s" % [
					"사용 중 · " if st.active_style() == key else ("" if st.unlocked(key) else "잠김 · "), key, data[2], data[3]])

		var left := p.fa_end_year - st.league.season_year
		UiIcons.set_text(_offseason_accept_btn, "계승 · 다음 선수 만들기" if st.retired else ("다음 시즌" if left>0 else "재계약"))
		_offseason_accept_btn.disabled = not is_off
		_fa_sign_btn.disabled = (not is_off) or st.pending_fa_offers.is_empty()
		var selected := _fa_offers_list.get_selected_items()
		_fa_offers_list.clear()
		_fa_offers_list.visible = not st.retired
		_fa_sign_btn.visible = not st.retired and not st.pending_fa_offers.is_empty()
		var free := not _mgr.camp_options().is_empty()
		UiIcons.set_text(_camp_btn, "겨울 캠프" if free else "해외 훈련")
		_camp_btn.visible = free or OffSeason.can_go_abroad(st)
		var market := is_off and not st.pending_fa_offers.is_empty()
		_raise_btn.visible = not market and (OffSeason.can_ask(st) or OffSeason.can_arbitrate(st))
		UiIcons.set_text(_raise_btn, "연봉 협상" if OffSeason.can_ask(st) else "연봉 조정")
		_wait_btn.visible = market and int(OffSeason.winter(st).get("week", OffSeason.WEEKS)) < OffSeason.WEEKS
		if st.retired:
			_offseason_lbl.text = String(st.progress.retirement) + ("\n" + _honor_text(st) if _honor_text(st) != "" else "") + "\n다음 선수에게 성장 2배 훈련권 3장을 물려줍니다."
		elif is_off:
			var w := OffSeason.winter(st)
			_offseason_lbl.text = "재계약 제시 %s" % _cash_text(st.pending_salary_offer_krw)
			if not w.is_empty():
				var gap := 100.0 * (st.pending_salary_offer_krw - int(w.last)) / maxf(1.0, float(w.last))
				_offseason_lbl.text = "올 시즌 WAR %.1f   ·   고과 %s%s\n연봉 %s  →  제시 %s  (%+.0f%%)" % [w.war, OffSeason.grade_text(w.war), "   ·   " + " · ".join(PackedStringArray(w.titles)) if not w.titles.is_empty() else "",
					_cash_text(int(w.last)), _cash_text(st.pending_salary_offer_krw), gap]
				if not st.pending_fa_offers.is_empty():
					_offseason_lbl.text += "\nFA %s등급   ·   시장 %d/%d주%s" % [w.get("grade", "C"), int(w.week), OffSeason.WEEKS, "   ·   " + ", ".join(PackedStringArray(w.news)) if not w.news.is_empty() else ""]
			for offer: Dictionary in st.pending_fa_offers:
				_fa_offers_list.add_item("%s%s   ·   경쟁자 %d명%s   ·   %s" % [String(offer["team_name"]), (" (원소속 · 프랜차이즈 +15%)" if Legends.is_star(st) else " (원소속)") if bool(offer["is_origin"]) else "",
					OffSeason.depth(st, offer.team_id), "   ·   최종" if offer.has("negotiated") else "", OffSeason.offer_text(offer)])
			for move: String in w.get("moves", []):
				_fa_offers_list.add_item("[FA 이적]  " + move, null, false)
			if not st.pending_fa_offers.is_empty():
				_fa_offers_list.select(0 if selected.is_empty() else mini(selected[0],st.pending_fa_offers.size()-1))
			if left>0:
				_offseason_lbl.text = "FA 보장 연봉 %s   ·   %d년까지 %d시즌 남음" % [_cash_text(p.annual_salary_krw),p.fa_end_year,left]
			elif p.fa_end_year>0:
				_offseason_lbl.text = "FA 계약 만료  ·  "+_offseason_lbl.text
		elif left>=0 and p.fa_end_year>0:
			_offseason_lbl.text = "FA 보장 연봉 %s   ·   %d년 만료   ·   이번 시즌 포함 %d시즌" % [_cash_text(p.annual_salary_krw),p.fa_end_year,left+1]
		else:
			_offseason_lbl.text = "연봉  %s     ·     FA %d년차     ·     구단 관계 %d\n시즌이 끝나면 협상이 열립니다." % [_cash_text(p.annual_salary_krw),p.fa_years_accrued,st.club_relation]


func _sync_pro_form_selector(p: PlayerData) -> void:
	if _pro_form_opt == null:
		return
	_pro_form_opt.clear()
	if p.is_pitcher():
		_pro_form_lbl.text = "투구폼:"
		for lbl: String in PlayerData.get_pitching_form_labels():
			_pro_form_opt.add_item(lbl)
		_pro_form_opt.select(clampi(int(p.pitching_form), 0, 4))
	else:
		_pro_form_lbl.text = "타격폼:"
		for lbl2: String in PlayerData.get_batting_form_labels():
			_pro_form_opt.add_item(lbl2)
		_pro_form_opt.select(clampi(int(p.batting_form), 0, 4))


func _update_radar(chart: KboRadarChart, p: PlayerData) -> void:
	if p.is_pitcher():
		chart.set_stat_data(
			PackedStringArray(["구속", "제구", "구위", "변화", "체력", "위기"]),
			PackedFloat32Array([p.velocity, p.control, p.stuff, p.movement, p.stamina, p.composure])
		)
	else:
		chart.set_stat_data(
			PackedStringArray(["컨택", "파워", "선구", "주루", "수비", "클러치"]),
			PackedFloat32Array([p.contact, p.power, p.eye, p.speed, p.fielding, p.clutch])
		)


func _apply_responsive_layout() -> void:
	if not is_inside_tree():
		return
	var vp: Vector2 = ResponsiveLayout.viewport_size(self)
	var portrait_mode: bool = ResponsiveLayout.is_portrait(self)
	if _pro_panel != null:
		var pad: float = 16.0 if portrait_mode else 24.0
		MobileSafeAreaHelper.apply_safe_margins(_pro_panel, pad, pad, 14.0, pad)
	if _home != null:
		_home.vertical = portrait_mode
	if _portrait != null:
		if portrait_mode:
			_portrait.custom_minimum_size = Vector2(0.0, minf(220.0, vp.y * 0.24))
			_portrait_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			_portrait.custom_minimum_size = Vector2(clampf(vp.x * 0.30, 320.0, 420.0), 290.0)
			_portrait_box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if _team_record != null:
		_team_record.custom_minimum_size = Vector2(0.0, 130.0 if portrait_mode else 148.0)
	if _home_cards != null:
		_home_cards.vertical = vp.x < 560.0
	if _menu_grid != null:
		_menu_grid.columns = 1 if portrait_mode else 2
	if _info_page_box != null:
		_info_page_box.vertical = portrait_mode
	if _pro_radar != null:
		_pro_radar.custom_minimum_size = Vector2(280.0, 240.0) if portrait_mode else Vector2(380.0, 340.0)

func _open_wallet(tab: int = 0) -> void:
	var st := _mgr.state
	var dlg := AcceptDialog.new()
	dlg.title = "선수 상점   ·   보유 %s   /   시즌 성과급 %s" % [_cash_text(st.personal_cash_krw),_cash_text(int(st.progress.get("bonus_"+str(st.league.season_year),0)))]
	dlg.ok_button_text = "닫기"
	dlg.add_theme_constant_override("buttons_min_width",180)
	dlg.add_theme_constant_override("buttons_min_height",56)
	dlg.get_ok_button().add_theme_font_size_override("font_size",21)
	add_child(dlg)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	var col := VBoxContainer.new()
	dlg.add_child(col)
	col.add_theme_constant_override("separation",10)
	var info := _make_page_label(19, UiThemeHelper.COL_GOLD)
	info.text = ("연봉 기준   5K 0.4% / 10K 1%   ·   QS 0.6% / 완봉 2%   ·   구원 1이닝 무실점 0.2%" if st.player.is_pitcher() else "연봉 기준   2안타 0.2% / 3안타 이상 0.4%   ·   홈런당 0.3%   ·   사이클링 추가 3%")
	info.text += "\n관리 서비스는 각각 하루 한 번   ·   비용은 연봉에 비례   ·   현재 기력 %d" % st.stamina_energy
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_font_size_override("font_size",22)
	col.add_child(tabs)
	var sales := VBoxContainer.new()
	sales.name = "선수 관리"
	sales.add_theme_constant_override("separation",14)
	tabs.add_child(sales)
	sales.add_child(info)
	var products := HBoxContainer.new()
	products.size_flags_vertical = Control.SIZE_EXPAND_FILL
	products.add_theme_constant_override("separation",12)
	sales.add_child(products)
	for i in st.SERVICES.size():
		var label: String = st.SERVICES[i]
		var price := st.service_price(i)/10000
		var status := "오늘 이용 완료" if st.progress.get("service"+str(i),"") == st.service_day() else ("잔액 부족" if st.personal_cash_krw < st.service_price(i) else "기력 최대")
		if i == 2 and st.progress.get("scouted",false): status = "분석 적용 대기"
		if i == 2 and SupportTeam.grade(st,"analyst"): status = "분석원 활동 중"
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel",UiThemeHelper.panel_box(Color("182F50"),Color("305377"),14,12,1))
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		products.add_child(tile)
		UiThemeHelper.montage(tile,[3,1,2][i],0.24,5)
		var stack := VBoxContainer.new()
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_theme_constant_override("separation",10)
		tile.add_child(stack)
		var icon := TextureRect.new()
		icon.texture = UiIcons.get_icon(["energy","gym","eye"][i])
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size.y = 54
		icon.modulate = UiThemeHelper.COL_EMERALD
		stack.add_child(icon)
		for text: String in [label.get_slice("  ",0),["기력 +25","성장 2배권 3장","다음 출전 능력치 +1"][i],"%d만원" % price]:
			var l := _make_page_label(22 if text.ends_with("만원") else 20,UiThemeHelper.COL_GOLD if text.ends_with("만원") else Color.WHITE)
			l.text = text
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stack.add_child(l)
		var b := UiThemeHelper.make_b_button("구매하기" if st.service_available(i) else status,UiThemeHelper.COBALT,20)
		b.disabled = not st.service_available(i)
		b.add_theme_color_override("font_disabled_color",UiThemeHelper.B_MUTED)
		stack.add_child(b)
		b.pressed.connect(func() -> void:
			_ask_spend(dlg,"%s   구매할까요?" % label,st.service_price(i),func() -> void:
				st.purchase(i)
				GameSession.autosave_career()
				_refresh_view()
				dlg.hide()
				_open_wallet.call_deferred()))
	_staff_tab(tabs,dlg)
	_gear_tab(tabs,dlg)
	var ledger := ItemList.new()
	ledger.name = "성과급 · 소비"
	ledger.add_theme_font_size_override("font_size",21)
	tabs.add_child(ledger)
	for row: String in st.progress.get("ledger",[]): ledger.add_item(row)
	if ledger.item_count == 0: ledger.add_item("경기 성과급과 상점 구매 내역이 여기에 표시됩니다.")
	tabs.current_tab = tab
	dlg.popup_centered_clamped(Vector2i(940,530),0.94)

## 전담 팀: 셋 중 둘까지 1년 계약
func _staff_tab(tabs: TabContainer, dlg: AcceptDialog) -> void:
	var st := _mgr.state
	var page := VBoxContainer.new()
	page.name = "전담 팀"
	page.add_theme_constant_override("separation",14)
	tabs.add_child(page)
	var info := _make_page_label(21,UiThemeHelper.COL_GOLD)
	info.text = "자리 %d / %d   ·   1년 계약   ·   셋 중 둘만 둘 수 있어요" % [SupportTeam.hired(st),SupportTeam.SEATS]
	page.add_child(info)
	var cards := HBoxContainer.new()
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override("separation",12)
	page.add_child(cards)
	var perks := {
		"trainer":["energy","부상 회복 2배","기력 회복 +2","기력 회복 +4"],
		"coach":["gym","오늘의 훈련 카드 4장","카드 추가","도전 실패해도 80%"],
		"analyst":["eye","정규시즌 매 경기","능력치 +1","능력치 +2"]}
	for role: String in SupportTeam.ROLES:
		var now := SupportTeam.grade(st,role)
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel",UiThemeHelper.panel_box(Color("182F50"),UiThemeHelper.COL_GOLD if now else Color("305377"),14,12,2 if now else 1))
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cards.add_child(tile)
		var stack := VBoxContainer.new()
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_theme_constant_override("separation",8)
		tile.add_child(stack)
		stack.add_child(UiIcons.make_rect(perks[role][0],44,UiThemeHelper.COL_EMERALD))
		(stack.get_child(0) as Control).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		for line: Array in [[SupportTeam.ROLES[role],26,Color.WHITE],[perks[role][1],20,Color.WHITE],["%s · %s까지" % [SupportTeam.GRADES[now],SupportTeam.until_text(st,role)] if now else "계약 없음",20,UiThemeHelper.COL_GOLD if now else UiThemeHelper.B_MUTED]]:
			var l := _make_page_label(line[1],line[2])
			l.text = line[0]
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stack.add_child(l)
		for to: int in [1,2]:
			var why := SupportTeam.blocked(st,role,to)
			var b := UiThemeHelper.make_b_button("%s  %s\n%s" % [SupportTeam.GRADES[to],perks[role][to+1],_cash_text(SupportTeam.PRICES[to]) if why == "" else why],UiThemeHelper.COBALT,20)
			b.custom_minimum_size.y = 78
			b.disabled = why != ""
			b.add_theme_color_override("font_disabled_color",UiThemeHelper.B_MUTED)
			stack.add_child(b)
			b.pressed.connect(func() -> void:
				_ask_spend(dlg,"%s %s   1년 계약을 할까요?" % [SupportTeam.GRADES[to],SupportTeam.ROLES[role]],SupportTeam.PRICES[to],func() -> void:
					SupportTeam.hire(st,role,to)
					GameSession.autosave_career()
					_refresh_view()
					if _pro_page == PAGE_MENU: _refresh_menu_notes()
					dlg.hide()
					_open_wallet.call_deferred(1)))


## 장비: 다섯 자리, 세 등급. 1년 동안 경기에서만 능력을 보탠다
func _gear_tab(tabs: TabContainer, dlg: AcceptDialog) -> void:
	var st := _mgr.state
	var scroll := ScrollContainer.new()
	scroll.name = "장비"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation",8)
	scroll.add_child(rows)
	for slot: String in Gear.slots(st):
		var now := Gear.grade(st,slot)
		var data: Array = Gear.slots(st)[slot]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",10)
		rows.add_child(row)
		row.add_child(UiIcons.make_rect(data[1],40,UiThemeHelper.COL_GOLD if now else UiThemeHelper.COL_EMERALD))
		(row.get_child(0) as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var l := _make_page_label(21,UiThemeHelper.COL_GOLD if now else Color.WHITE)
		l.text = "%s\n%s" % [data[0],Gear.perk(st,slot,now) if now else data[2]]
		l.custom_minimum_size.x = 210
		row.add_child(l)
		for to: int in [1,2,3]:
			var why := Gear.blocked(st,slot,to)
			var b := UiThemeHelper.make_b_button("%s  +%d%s\n%s" % [Gear.GRADES[to],data[4][to],data[5],_cash_text(Gear.PRICES[to]) if why == "" else why],UiThemeHelper.COBALT,20)
			b.custom_minimum_size.y = 64
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.disabled = why != ""
			b.add_theme_color_override("font_disabled_color",UiThemeHelper.COL_GOLD if now == to else UiThemeHelper.B_MUTED)
			row.add_child(b)
			b.pressed.connect(func() -> void:
				_ask_spend(dlg,"%s %s   %s, 1년 동안 쓸까요?" % [Gear.GRADES[to],data[0],Gear.perk(st,slot,to)],Gear.PRICES[to],func() -> void:
					Gear.buy(st,slot,to)
					GameSession.autosave_career()
					_refresh_view()
					dlg.hide()
					_open_wallet.call_deferred(2)))


## 돈을 쓰기 전에 묻는 창
func _ask_spend(parent: Node, question: String, price: int, on_yes: Callable) -> void:
	var ask := ConfirmationDialog.new()
	ask.dialog_text = "%s\n%s   ·   쓰고 나면 %s" % [question,_cash_text(price),_cash_text(_mgr.state.personal_cash_krw-price)]
	ask.title = "확인"
	ask.ok_button_text = "네"
	ask.cancel_button_text = "취소"
	for button in [ask.get_ok_button(),ask.get_cancel_button()]:
		button.custom_minimum_size = Vector2(130,52)
	parent.add_child(ask)
	ask.confirmed.connect(on_yes)
	ask.visibility_changed.connect(func() -> void:
		if not ask.visible: ask.queue_free())
	ask.popup_centered(Vector2i(480,170))


func _cash_text(amount: int) -> String:
	var money := absi(amount)
	var parts := PackedStringArray()
	if money >= 100000000: parts.append("%d억" % (money/100000000))
	if money/10000%10000: parts.append("%d만" % (money/10000%10000))
	if money%10000 or money == 0: parts.append(str(money%10000))
	return ("-" if amount < 0 else "") + " ".join(parts) + "원"


func _career_popup(heading: String) -> VBoxContainer:
	var dlg := AcceptDialog.new()
	dlg.title = heading
	dlg.ok_button_text = "닫기"
	dlg.add_theme_constant_override("buttons_min_width",180)
	dlg.add_theme_constant_override("buttons_min_height",56)
	dlg.get_ok_button().add_theme_font_size_override("font_size",21)
	add_child(dlg)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",14)
	dlg.add_child(col)
	return col


func _report_labels() -> Dictionary:
	return CareerManager.TRAIN_LABELS.merged({"composure":"위기","stamina":"체력","clutch":"클러치","fielding":"수비"})


func _progress_snapshot() -> Dictionary:
	var st := _mgr.state
	var values := {}
	for key: String in _report_labels():
		values[key] = int(st.player.get(key))
	var stats: Dictionary = home_stat_rows(st.player,st.league)[0]
	if stats["WAR"] == "-0.0": stats["WAR"] = "0.0"
	var line := _mgr._season_stats()
	if st.player.is_pitcher():
		stats["탈삼진"] = line.so
	else:
		stats["안타"] = line.h
		stats["타점"] = line.rbi
	var team := Vector3i.ZERO
	for row: Dictionary in st.league.get_standings():
		if row.team_id == st.player.team_id:
			team = Vector3i(row.w,row.l,row.d)
			break
	return {"team":team,"stats":stats,"values":values,"xp":st.training_xp.duplicate(),"cash":st.personal_cash_krw}


func _progress_report(before: Dictionary, days: int, reps: int, notice: String) -> void:
	var after := _progress_snapshot()
	var col := _career_popup("%d일 진행 결과" % days)
	var dlg := col.get_parent() as AcceptDialog
	var top := _make_page_label(23,UiThemeHelper.COL_GOLD)
	var cash := int(after.cash)-int(before.cash)
	top.text = "자동 훈련  %d회     ·     남은 기력  %d     ·     현금  %s%s" % [reps,_mgr.state.stamina_energy,"+" if cash>0 else "",_cash_text(cash)]
	col.add_child(top)
	var team: Vector3i = after.team - before.team
	top.text += "     ·     팀  %d승 %d패 %d무" % [team.x,team.y,team.z]
	var panels := HBoxContainer.new()
	panels.add_theme_constant_override("separation",16)
	col.add_child(panels)
	for growth in [true,false]:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel",UiThemeHelper.b_box(Color("142444"),14,0))
		panels.add_child(panel)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("v_separation",10)
		grid.add_theme_constant_override("h_separation",15)
		panel.add_child(grid)
		_summary_row(grid,["능력치" if growth else "시즌 성적","진행 전","진행 후"],true)
		var metrics: Dictionary = after.values if growth else after.stats
		for k: String in metrics:
			if growth:
				var a := float(before.xp.get(k,0))
				var b := float(after.xp.get(k,0))
				if before.values[k] == metrics[k] and is_equal_approx(a,b): continue
				_summary_row(grid,[_report_labels()[k],"%d · %.1f%%" % [before.values[k],a],"%d · %.1f%%" % [metrics[k],b]])
			else:
				_summary_row(grid,[k,str(before.stats[k]),str(metrics[k])])
		if grid.get_child_count() == 3:
			_summary_row(grid,["변화 없음","—","—"])
	var unlocked := _mgr.state.new_unlocks
	if unlocked:
		var feats := _make_page_label(21,UiThemeHelper.COL_GOLD)
		feats.custom_minimum_size.x = 850
		feats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		feats.text = "★ "+"   ★ ".join(unlocked)
		col.add_child(feats)
	var foot := _make_page_label(18,UiThemeHelper.B_MUTED)
	foot.custom_minimum_size.x = 850
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.text = "능력치 옆 %는 다음 단계까지 쌓은 훈련 진척도입니다. 부상 중이거나 훈련 항목이 모두 최고 단계면 쉽니다."
	if not notice.is_empty(): foot.text += "\n"+notice
	col.add_child(foot)
	dlg.popup_centered_clamped(Vector2i(940,425),0.94)


func _summary_row(grid: GridContainer, cells: Array, heading: bool = false) -> void:
	for i in 3:
		var color := UiThemeHelper.B_MUTED if heading else Color.WHITE
		if i == 2 and not heading and cells[1] != cells[2]: color = UiThemeHelper.COL_GOLD
		var label := _make_page_label(19 if heading else 21,color)
		label.text = str(cells[i])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(label)

var _profile_title: Label
var _profile_badge: Label
var _detail_btn: Button
var _preview_strip: PanelContainer
var _preview_text: Label
var _rank_label: Label
var _club_label: Label
var _record_label: Label
var _left_label: Label
var _preview_caption: Label
var _preview_badge: Label
var _starter_label: Label
var _scores: Array[Label] = []

func _draw_uniform() -> void:
	var st := _mgr.state
	if not st.player or not st.league: return
	var team := st.league.get_team(st.player.team_id)
	if not team: return
	var c := _portrait_box
	var area := _portrait.size
	UiThemeHelper.paper(c,area,str(st.player.jersey_number()))
	c.draw_rect(Rect2(0,0,8,46),team.primary_color)
	c.draw_string(GameConfig.display_font,Vector2(16,35),team.short_name,HORIZONTAL_ALIGNMENT_LEFT,136,26,UiThemeHelper.B_INK)
	var grade := PlayerData.ovr_grade(st.player.overall())
	var accent: Color = UiThemeHelper.ICE
	c.draw_circle(Vector2(area.x-34,34),23,accent)
	c.draw_string(GameConfig.display_font,Vector2(14,area.y-16),st.player.play_profile(),HORIZONTAL_ALIGNMENT_LEFT,165,21,UiThemeHelper.B_INK)
	c.draw_string(GameConfig.display_font,Vector2(area.x-57,43),grade,HORIZONTAL_ALIGNMENT_CENTER,46,23,UiThemeHelper.B_INK)


func _score_row(parent: Control) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation",12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line


func _score_label(parent: Control, px: int, ink: Color, expand := false) -> Label:
	var l := _make_page_label(px,ink)
	l.add_theme_font_override("font",GameConfig.display_font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	if expand:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	parent.add_child(l)
	return l


func _draw_growth(canvas: Control) -> void:
	var st := _mgr.state
	preload("res://scripts/ui/player_report.gd").draw_path(canvas,st.player,true)
	canvas.draw_set_transform(Vector2(0,62))
	var series: Array = st.progress.get("ovr_months",[]).slice(-9)
	var font := GameConfig.display_font
	canvas.draw_string(font,Vector2(12,24),"월별 OVR     ·     현재 %d" % int(st.player.overall()),HORIZONTAL_ALIGNMENT_LEFT,-1,20,UiThemeHelper.B_YELLOW)
	if series.size()<2:
		canvas.draw_string(font,Vector2(12,79),"다음 달부터 종합 능력치 변화를 비교할 수 있어요.",HORIZONTAL_ALIGNMENT_LEFT,-1,20,UiThemeHelper.B_MUTED)
	var prev := Vector2.ZERO
	for i in series.size():
		var pt := Vector2(54+(canvas.size.x-108)*i/maxi(1,series.size()-1),105-56*clampf(float(series[i][1])/99,0,1))
		if i: canvas.draw_line(prev,pt,UiThemeHelper.B_GREEN,3,true)
		canvas.draw_circle(pt,5,UiThemeHelper.B_GREEN)
		canvas.draw_string(font,pt+Vector2(-20,-9),str(int(series[i][1])),HORIZONTAL_ALIGNMENT_CENTER,40,18)
		canvas.draw_string(font,Vector2(pt.x-42,130),str(series[i][0]),HORIZONTAL_ALIGNMENT_CENTER,84,17,UiThemeHelper.B_MUTED)
		prev = pt

func _tap_area(area: Control, action: Callable, tip: String) -> void:
	area.tooltip_text = tip
	area.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	area.mouse_filter = Control.MOUSE_FILTER_STOP
	area.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and Rect2(Vector2.ZERO,area.size).has_point(event.position):
			action.call())


func _back_page() -> void:
	if _pro_page == PAGE_HOME: _show_pro_page(PAGE_MENU)
	elif _pro_page == PAGE_MENU: _show_pro_page(PAGE_HOME)
	else: _show_pro_page(_return_page)


func _shortcut(page: int) -> void:
	_return_page = PAGE_HOME
	_show_pro_page(page)


func _menu_entry(title: String, icon: String, note: String, action: Callable) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0,164)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.tooltip_text = title
	b.accessibility_name = title
	b.pressed.connect(action)
	var index := _menu_grid.get_child_count()
	var paper := UiThemeHelper.PAPER if index in [0,3] else UiThemeHelper.ICE
	for key in ["normal","hover","pressed"]:
		b.add_theme_stylebox_override(key,UiThemeHelper.b_box(paper.darkened(0.14 if key=="pressed" else (0.05 if key=="hover" else 0.0)),10,3))
	_menu_grid.add_child(b)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,10)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(col)
	var symbol := UiIcons.make_rect(icon,50,UiThemeHelper.B_INK)
	symbol.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	symbol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(symbol)
	for caption in [title,note]:
		var label := _make_page_label(36 if caption==title else 22,UiThemeHelper.B_INK)
		label.text = caption
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if caption==title: label.add_theme_font_override("font",GameConfig.display_font)
		else: _menu_notes.append(label)
		col.add_child(label)


func _refresh_menu_notes() -> void:
	var st := _mgr.state
	_menu_notes[0].text = "계약 확인 필요" if st.stage == CareerState.Stage.OFFSEASON else ("새 특수능력 확인" if _has_unseen_style() else ("새 업적 확인" if st.progress.get("achievement_unseen",false) else "업적 · 분석 · 성장 · 계약"))
	_menu_notes[2].text = "기간 선택 · 자동 훈련 " + str(CareerManager.AUTO_MODES[_mgr.auto_mode()])
	_menu_notes[3].text = "보유 %s  ·  전담 팀 %d/%d" % [_cash_text(st.personal_cash_krw),SupportTeam.hired(st),SupportTeam.SEATS]


func _section_tabs(page: int) -> void:
	for old in _sections.get_children():
		_sections.remove_child(old)
		old.queue_free()
	_sections.visible = page >= PAGE_INFO and page != PAGE_HELP
	if not _sections.visible: return
	var items := {"선수 정보":PAGE_INFO,"업적":PAGE_ACHIEVE,"분석":PAGE_ANALYSIS,"특수능력":PAGE_TRAITS,"성장":PAGE_GROWTH,"계약":PAGE_CONTRACT}
	if page in [PAGE_TEAM,PAGE_ISSUES,PAGE_MATES,PAGE_LEGENDS]: items = {"순위 · 선수단":PAGE_TEAM,"동료 훈련":PAGE_MATES,"통산 순위":PAGE_LEGENDS,"경기 일정":-3,"리그 소식":PAGE_ISSUES}
	if page == PAGE_TRAITS:
		var st := _mgr.state
		st.progress["seen_styles"] = st.styles().keys().filter(func(key): return st.unlocked(key))
	for title: String in items:
		var target := int(items[title])
		var b := UiThemeHelper.make_b_button(title,UiThemeHelper.ICE if page==target else UiThemeHelper.B_CARD,22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 56
		if (target == PAGE_TRAITS and _has_unseen_style()) or (target == PAGE_CONTRACT and _mgr.state.stage == CareerState.Stage.OFFSEASON) or (target == PAGE_ACHIEVE and _mgr.state.progress.get("achievement_unseen",false)):
			b.text += "  ●"
		b.pressed.connect(_show_calendar.bind(-1) if target == -3 else _show_pro_page.bind(target))
		_sections.add_child(b)


func _graphics_settings() -> void:
	var col := _career_popup("설정")
	var dlg := col.get_parent() as AcceptDialog
	var b := UiThemeHelper.make_b_button("",UiThemeHelper.COBALT,24)
	col.add_child(b)
	var update := func() -> void: b.text = "구장 그래픽   ·   " + StadiumVisualSlot.quality_label()
	update.call()
	b.pressed.connect(func() -> void:
		StadiumVisualSlot.toggle_detail()
		update.call())
	var touch := UiThemeHelper.make_b_button("",UiThemeHelper.B_CARD,22)
	col.add_child(touch)
	var label := func() -> void: touch.text = "기록 · 훈련 진동    " + ("켜짐" if UiThemeHelper.haptics_on() else "꺼짐")
	label.call()
	touch.pressed.connect(func() -> void:
		UiThemeHelper.switch_haptics()
		label.call())
	var layout := UiThemeHelper.make_b_button("경기 조작 배치",UiThemeHelper.B_CARD,23)
	col.add_child(layout)
	layout.pressed.connect(func() -> void:
		dlg.hide()
		MobileHudOverlay.layout_settings(self))
	dlg.popup_centered(Vector2i(540,365))

func _fill_growth() -> void:
	var st := _mgr.state
	for old in _growth.get_children():
		_growth.remove_child(old)
		old.queue_free()
	var history := ItemList.new()
	history.size_flags_vertical = Control.SIZE_EXPAND_FILL
	history.add_theme_font_size_override("font_size",20)
	var growth := _growth
	var goal := st.season_goal()
	var picker := OptionButton.new()
	picker.custom_minimum_size.y = 56
	picker.add_theme_font_size_override("font_size",23)
	picker.get_popup().add_theme_font_size_override("font_size",23)
	picker.get_popup().add_theme_constant_override("v_separation",24)
	picker.allow_reselect = true
	for opt: Array in st.goal_options():
		picker.add_item("%s %d" % [opt[1], int(opt[2]) / (3 if opt[0]=="outs" else 1)])
	picker.select(st.goal_options().find(goal.opt))
	picker.text = ("★ 달성   " if goal.paid else "시즌 목표 선택   ")+str(goal.text)+"   ·   훈련 2배권 3장"
	picker.disabled = goal.paid or st.stage != CareerState.Stage.PRO_SEASON or not GameSession.load_match().is_empty()
	picker.item_selected.connect(func(i: int) -> void:
		st.progress["goal_"+str(st.league.season_year)] = st.goal_options()[i]
		st.check_records()
		GameSession.autosave_career()
		_fill_growth.call_deferred())
	growth.add_child(picker)
	var trend := Control.new()
	trend.custom_minimum_size.y = 200
	growth.add_child(trend)
	trend.draw.connect(_draw_growth.bind(trend))
	growth.add_child(history)
	for key in st.progress:
		if str(key).begins_with("won_"): history.add_item("★  "+str(key).right(4)+"   "+str(st.progress[key]))
	for title in st.progress.get("firsts",{}):
		history.add_item("★   %s    ·    프로 %s" % [st.progress.firsts[title],title])
	var race := st.competition()
	var peer: PlayerData = race.peer
	history.add_item("감독 신뢰 %d  ·  %s  ·  %s" % [st.manager_trust,race.label,peer.display_name+" OVR "+str(roundi(peer.overall())) if peer else "동일 보직 경쟁자 없음"])
	var other := st.rival()
	if other: history.add_item(st.rival_score(other))
	for year in st.progress.get("rival_years",{}):
		history.add_item(str(year)+"   "+str(st.progress.rival_years[year]))
	for key in CareerState.RECORD_EFFECTS:
		if st.player.is_pitcher() == (key in ["안타 제조기","장타 본능","찬스 메이커"]): continue
		history.add_item(("★ " if key in st.acquired_traits else "☆ ")+key+"   ·   "+CareerState.RECORD_EFFECTS[key])
	var archive: Dictionary = st.progress.get("career_archive",{})
	for year: String in archive:
		history.add_item(year+"   "+String(archive[year]))
	history.add_item("이번 시즌   "+st.season_line(st.player))
	var totals: Dictionary = st.progress.get("milestones",{})
	for key: String in totals:
		history.add_item("통산 달성   ·   %s  %d회" % [key,int(totals[key])])

func _achieve_box(parent: Container, tint: Color) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel",UiThemeHelper.b_box(tint,12,0))
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	return box


## 왼쪽: 타이틀 경쟁과 수상, 오른쪽: 업적 카드
func _fill_achieve() -> void:
	var st := _mgr.state
	st.progress.erase("achievement_unseen")
	for old in _achieve.get_children():
		_achieve.remove_child(old)
		old.queue_free()
	_achieve.add_theme_constant_override("separation",14)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 370
	left.add_theme_constant_override("separation",8)
	_achieve.add_child(left)
	var heading := _make_page_label(24,UiThemeHelper.COL_GOLD)
	heading.text = "%d 타이틀 경쟁" % st.league.season_year
	left.add_child(heading)
	for r in Achievements.race(st):
		var box := _achieve_box(left,Color("795116") if r.rank == 1 else UiThemeHelper.B_CARD)
		var line := HBoxContainer.new()
		box.add_child(line)
		var name_label := _make_page_label(22,Color.WHITE)
		name_label.text = "%s  %s" % [r.title,"%d위" % r.rank if r.rank > 0 else "—"]
		line.add_child(name_label)
		var note := _make_page_label(20,UiThemeHelper.B_MUTED)
		note.text = r.mine if r.rank == 1 else "%s  /  %s %s" % [r.mine,r.leader.display_name if r.best != "0" else "1위",r.best]
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(note)
	var titles: Array = st.progress.get("titles",[])
	var trophy := _make_page_label(20,UiThemeHelper.COL_GOLD)
	trophy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	trophy.size_flags_vertical = Control.SIZE_EXPAND_FILL
	trophy.clip_text = true
	var latest := titles.slice(-6)
	latest.reverse()
	trophy.text = "수상  %d회\n%s" % [titles.size(),"  ·  ".join(latest)] if titles else "1위로 시즌을 마치면 타이틀을 받아요"
	left.add_child(trophy)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_achieve.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",10)
	scroll.add_child(grid)
	for row: Array in Achievements.visible_rows(st):
		var years := Achievements.years(st,row[0])
		var won := not years.is_empty()
		var box := _achieve_box(grid,Color("795116") if won else UiThemeHelper.B_CARD)
		var title := _make_page_label(22,UiThemeHelper.COL_GOLD if won else Color.WHITE)
		title.text = ("★ " if won else "") + str(row[0])
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		box.add_child(title)
		var counted: bool = row[1] in ["season","both","career"]
		var now := Achievements.value(st,row) if counted else 0
		var bar := ProgressBar.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.show_percentage = false
		bar.custom_minimum_size.y = 10
		bar.max_value = float(row[3]) if counted else 1.0
		bar.value = now if counted else int(won)
		box.add_child(bar)
		var info := _make_page_label(20,UiThemeHelper.B_MUTED if not won else Color.WHITE)
		if won: info.text = str(years[-1]) + ("  ·  %d회" % years.size() if years.size() > 1 else "")
		else: info.text = ("%d / %d" % [now,row[3]] if counted else ("시즌 종료 후" if row[1] == "rate" else "한 경기")) + "   2배권 +%d" % row[4]
		info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		box.add_child(info)


func _open_mates() -> void:
	var me := _mgr.state.player
	if _mate == null or _mate.team_id != me.team_id:
		_mate = null
		_mate_pitchers = me.is_pitcher()
	_mate_note = ""
	_mate_scroll = 0
	_fill_mates()


## 왼쪽: 동료 목록(친한 순, 종합 순), 오른쪽: 고른 동료와 올릴 능력치
func _fill_mates() -> void:
	var st := _mgr.state
	for old in _mates.get_children():
		_mates.remove_child(old)
		old.queue_free()
	_mates.add_theme_constant_override("separation",16)
	var list := st.league.get_team_players(st.player.team_id).filter(func(p: PlayerData) -> bool: return p != st.player and p.is_pitcher() == _mate_pitchers)
	list.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
		var x := Teammates.bond(st,a)
		var y := Teammates.bond(st,b)
		return a.overall() > b.overall() if x == y else x > y)
	if _mate not in list: _mate = list[0] if list else null
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 430
	left.add_theme_constant_override("separation",10)
	_mates.add_child(left)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation",10)
	left.add_child(tabs)
	for pitchers: bool in [true,false]:
		var tab := UiThemeHelper.make_b_button("투수" if pitchers else "타자",UiThemeHelper.ICE if pitchers == _mate_pitchers else UiThemeHelper.B_CARD,22)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.custom_minimum_size.y = 56
		tab.pressed.connect(func() -> void:
			_mate_pitchers = pitchers
			_mate_scroll = 0
			_mate_note = ""
			_fill_mates.call_deferred())
		tabs.add_child(tab)
	var no_team := TeamPower.blocked(st)
	var all := UiThemeHelper.make_b_button("팀 훈련   ·   %s" % ("한 조를 함께 키우기" if no_team == "" else no_team),UiThemeHelper.B_GREEN,22)
	all.custom_minimum_size.y = 64
	all.disabled = no_team != ""
	all.pressed.connect(_ask_team_training)
	left.add_child(all)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation",8)
	scroll.add_child(rows)
	for p: PlayerData in list:
		var row := UiThemeHelper.make_b_button("%s  %s  ·  OVR %d  ·  %s" % [p.display_name,POS_NAMES.get(p.role_label(),p.role_label()),roundi(p.overall()),Teammates.level_name(st,p)],UiThemeHelper.ICE if p == _mate else UiThemeHelper.B_CARD,20)
		row.custom_minimum_size.y = 64
		row.clip_text = true
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.pressed.connect(func() -> void:
			_mate = p
			_mate_scroll = scroll.scroll_vertical
			_mate_note = ""
			_fill_mates.call_deferred())
		rows.add_child(row)
	scroll.set_deferred("scroll_vertical",_mate_scroll)
	if _mate == null: return
	var portrait := preload("res://scripts/ui/player_portrait.gd").new()
	portrait.custom_minimum_size = Vector2(200,0)
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mates.add_child(portrait)
	if AthleteRig.enabled: portrait.display(_mate,st.league.get_team(_mate.team_id))
	else: portrait.hide()
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",10)
	_mates.add_child(right)
	var title := _make_page_label(26,UiThemeHelper.COL_GOLD)
	title.text = "%s  ·  %s  ·  친밀도 %d" % [_mate.display_name,Teammates.level_name(st,_mate),Teammates.bond(st,_mate)]
	right.add_child(title)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 12
	bar.value = Teammates.bond(st,_mate)
	right.add_child(bar)
	var info := _make_page_label(20)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "이번 시즌 함께 올린 능력치  %d / %d" % [Teammates.raised(st,_mate),Teammates.SEASON_CAP]
	if st.player.is_pitcher() and _mate.is_pitcher():
		var pitches := PackedStringArray()
		for pt: PitchTypeData in _mate.pitch_repertoire:
			if pt.grade > maxi(PitchLessons.START_GRADE,PitchLessons.own_grade(st,pt.category)): pitches.append(pt.display_name)
		if pitches: info.text += "\n배울 구종  %s%s" % ["  ·  ".join(pitches),"   +%d%%" % roundi((Teammates.lesson_mult(st,_mate)-1.0)*100) if Teammates.level(st,_mate) else ""]
	right.add_child(info)
	var why := Teammates.blocked(st,_mate)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",10)
	right.add_child(grid)
	var labels := _report_labels()
	for key: String in PlayerTalent.role_stats(_mate):
		var xp := float((Teammates.record(st,_mate).get("xp",{}) as Dictionary).get(key,0.0))
		var btn := UiThemeHelper.make_b_button("%s  %d\n%d%%  →  %d%%" % [labels[key],_mate.get(key),int(xp),mini(100,int(xp+Teammates.mate_gain(_mate,key)))],UiThemeHelper.COBALT,22)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 76
		btn.disabled = why != "" or int(_mate.get(key)) >= 99
		btn.pressed.connect(_train_mate.bind(key,scroll))
		grid.add_child(btn)
	var treats := HBoxContainer.new()
	treats.add_theme_constant_override("separation",10)
	right.add_child(treats)
	for gift: bool in [false,true]:
		var deal: Array = Teammates.GIFT if gift else Teammates.MEAL
		var no := Teammates.treat_blocked(st,_mate,gift)
		var give := UiThemeHelper.make_b_button("%s  친밀도 +%d\n%s" % ["장비 선물" if gift else "밥 사기",deal[1],_cash_text(deal[0]) if no == "" else no],UiThemeHelper.B_GREEN,20)
		give.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		give.custom_minimum_size.y = 76
		give.disabled = no != ""
		give.pressed.connect(_treat_mate.bind(gift,scroll))
		treats.add_child(give)
	var foot := _make_page_label(21,UiThemeHelper.COL_GOLD if _mate_note != "" else UiThemeHelper.B_MUTED)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.text = _mate_note if _mate_note != "" else (why if why != "" else "올릴 능력치를 고르세요   ·   하루 한 번   ·   기력 %d" % Teammates.COST)
	right.add_child(foot)


## 팀 훈련: 세 조 중 하나를 골라 1군 동료들을 한꺼번에 키운다
func _ask_team_training() -> void:
	var st := _mgr.state
	var col := _career_popup("팀 훈련   ·   하루 한 번")
	var dlg := col.get_parent() as AcceptDialog
	var info := _make_page_label(21)
	var trained: bool = (st.progress.get("drill",{}) as Dictionary).get("day","") == st.service_day()
	info.text = "오늘 내 훈련 점수 %d점   ·   효과 ×%.2f" % [roundi(TeamPower.my_score(st)*100),0.6+0.8*TeamPower.my_score(st)] if trained else "내 훈련을 먼저 하면 점수만큼 효과가 커져요   ·   지금 ×0.80"
	info.text += "\n리더 효과   ·   %s" % ("다음 경기 동료 +%d" % int(st.progress.lead) if int(st.progress.get("lead",0)) > 0 else "경기에서 활약하면 다음 경기에 동료가 힘을 내요")
	col.add_child(info)
	for group: String in TeamPower.GROUPS:
		var row: Array = TeamPower.GROUPS[group]
		var mates := TeamPower.members(st.league,st.player.team_id,group,st.player)
		var b := UiThemeHelper.make_big_button("%s %d명   ·   %s   ·   올 시즌 %d%%" % [row[0],mates.size(),row[1],roundi(100*TeamPower.filled(st.progress.get("team",{}),st.league.season_year,group,mates))],UiThemeHelper.COBALT,Vector2(660,76),22)
		b.pressed.connect(func() -> void:
			var result := TeamPower.train(st,group,TeamPower.my_score(st))
			dlg.hide()
			if not result.ok: return
			var names: Array[String] = result.names
			_mate_note = "%s %d명 훈련 완료" % [row[0],result.count] + ("   ·   능력치 상승 %s%s" % [", ".join(PackedStringArray(names.slice(0,3)))," 외 %d명" % (names.size()-3) if names.size() > 3 else ""] if names else "")
			UiThemeHelper.pulse()
			GameSession.autosave_career()
			_refresh_view()
			_fill_mates.call_deferred())
		col.add_child(b)
	dlg.popup_centered_clamped(Vector2i(760,440),0.95)


func _train_mate(key: String, scroll: ScrollContainer) -> void:
	var name_text: String = _report_labels()[key]
	var result := _mgr.joint_training(_mate,key)
	if not result.ok: return
	_mate_note = "%s %s" % [_mate.display_name,"%s %d!" % [name_text,_mate.get(key)] if result.leveled else "%s 훈련 완료" % name_text]
	if result.has("mine"): _mate_note += "   ·   나  %s %s" % [name_text,"%d!" % _mgr.state.player.get(key) if result.mine.leveled else "+%.1f%%" % result.mine.gain]
	_mate_note += "   ·   친밀도 +%d" % Teammates.BOND_PER_DAY
	if result.closer: _mate_note += "   ★ %s!" % Teammates.level_name(_mgr.state,_mate)
	_mate_scroll = scroll.scroll_vertical
	UiThemeHelper.pulse()
	GameSession.autosave_career()
	_refresh_view()
	_fill_mates.call_deferred()


func _treat_mate(gift: bool, scroll: ScrollContainer) -> void:
	var result := Teammates.treat(_mgr.state,_mate,gift)
	if not result.ok: return
	_mate_note = "%s   ·   친밀도 +%d" % ["장비를 선물했어요" if gift else "함께 밥을 먹었어요",(Teammates.GIFT if gift else Teammates.MEAL)[1]]
	if result.closer: _mate_note += "   ★ %s!" % Teammates.level_name(_mgr.state,_mate)
	_mate_scroll = scroll.scroll_vertical
	UiThemeHelper.pulse()
	GameSession.autosave_career()
	_refresh_view()
	_fill_mates.call_deferred()


func _has_unseen_style() -> bool:
	var st := _mgr.state
	for key in st.styles():
		if st.unlocked(key) and key not in st.progress.get("seen_styles",[]): return true
	return false


func _refresh_news() -> void:
	_news.clear()
	var st := _mgr.state
	var lg := st.league
	for day in range(lg.current_day,-1,-1):
		for index in lg.schedule_by_day.get(day,[]):
			var g: Dictionary = lg.schedule[index]
			if not g.played or g.get("cancelled_by_strike",false): continue
			var date := KboCalendar.day_to_date(lg.season_year,day)
			_news.add_text("%d/%d   %s  %d – %d  %s\n" % [date.month,date.day,lg.get_team(g.away).short_name,g.away_runs,g.home_runs,lg.get_team(g.home).short_name])
		if _news.get_paragraph_count() > 10: break
	for i in range(st.history_log.size()-1,-1,-1):
		_news.add_text("\n"+str(st.history_log[i])+"\n")
	if _news.get_parsed_text().is_empty(): _news.add_text("경기가 끝나면 리그 결과가 표시됩니다.")
	_news.scroll_to_line(0)

func _game_tint(card: Button, bg: Color) -> void:
	for key in ["normal","hover","pressed","disabled"]:
		var box := card.get_theme_stylebox(key) as StyleBoxFlat
		box.bg_color = bg.darkened(0.1 if key in ["hover","pressed"] else 0.0)
	for key in ["font_color","font_hover_color","font_pressed_color","font_disabled_color"]:
		card.add_theme_color_override(key,UiThemeHelper.PAPER if bg == UiThemeHelper.COBALT else UiThemeHelper.B_INK)
	card.queue_redraw()

var _cash_tween: Tween
var _shown_cash := -1

func _refresh_cash(amount: int) -> void:
	if amount == _shown_cash: return
	if _cash_tween: _cash_tween.kill()
	var set_value := func(value: float) -> void:
		_cash_button.text = "₩  %s  〉" % _cash_text(roundi(value/10000.0)*10000 if value!=amount else amount)
	if _shown_cash>=0 and _cash_button.is_visible_in_tree():
		_cash_tween = create_tween()
		_cash_tween.tween_method(set_value,float(_shown_cash),float(amount),0.32)
	else: set_value.call(float(amount))
	_shown_cash = amount


## 통산 순위: 왼쪽은 순위표, 오른쪽은 내 목표와 구단의 스타·영구결번
func _fill_legends() -> void:
	var st := _mgr.state
	var p := st.player
	var team := st.league.get_team(p.team_id)
	for old in _legends.get_children():
		_legends.remove_child(old)
		old.queue_free()
	if team == null: return
	_legends.add_theme_constant_override("separation",16)
	var keys := Legends.keys(p.is_pitcher())
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.25
	left.add_theme_constant_override("separation",10)
	_legends.add_child(left)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation",8)
	left.add_child(bar)
	for i in keys.size():
		var b := UiThemeHelper.make_b_button(keys[i][1],UiThemeHelper.ICE if i==_legend_key else UiThemeHelper.B_CARD,22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 64
		b.pressed.connect(func() -> void:
			_legend_key = i
			_fill_legends())
		bar.add_child(b)
	var scope := UiThemeHelper.make_b_button("구단" if _legend_club else "리그",UiThemeHelper.COL_GOLD,22)
	scope.custom_minimum_size = Vector2(96,64)
	scope.tooltip_text = "리그와 우리 구단 순위 바꾸기"
	scope.pressed.connect(func() -> void:
		_legend_club = not _legend_club
		_fill_legends())
	bar.add_child(scope)
	var rows := Legends.table(st,p.is_pitcher(),_legend_key,p.team_id if _legend_club else "")
	var now := Legends.standing(rows)
	var tree := _make_table(left,[["순위",80],["선수",0],[keys[_legend_key][1],130]],1.0)
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var show := func(v: float) -> String: return "%.1f" % v if _legend_key == 4 else str(int(v))
	var place := 0
	for i in rows.size():
		if i == 0 or rows[i].v != rows[i-1].v: place = i+1
		if i < 20 or rows[i].id == Legends.ME:
			_add_row(tree,[str(place),rows[i].name+("" if rows[i].on else "  (은퇴)"),show.call(rows[i].v)],rows[i].id==Legends.ME)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_legends.add_child(scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",10)
	scroll.add_child(right)
	var card := func(tint: Color, heading: String, body: String) -> void:
		var box := _achieve_box(right,tint)
		for text: String in [heading,body]:
			var label := _make_page_label(24 if text==heading else 21,UiThemeHelper.COL_GOLD if text==heading else Color.WHITE)
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.text = text
			box.add_child(label)
	var goal := "아직 기록이 없어요"
	if now.rank == 1: goal = "통산 1위  %s" % show.call(now.v)
	elif now.rank > 1: goal = "%d위  %s\n%d위 %s까지 %s" % [now.rank,show.call(now.v),now.next,now.above,show.call(now.gap)]
	card.call(UiThemeHelper.B_CARD,"내 %s 순위" % keys[_legend_key][1],goal)
	var stars := Legends.stars(st,p.team_id)
	var names := PackedStringArray()
	for i in stars.size():
		names.append("%s%s  %d시즌 · WAR %.1f" % ["★ 간판  " if i==0 else "",stars[i].name,stars[i].years,stars[i].war])
	var club := Legends.my_club(st)
	if not Legends.is_star(st):
		names.append("나  %d/%d시즌 · WAR %.1f/%d" % [club[0],Legends.STAR_YEARS,club[1],int(Legends.STAR_WAR)])
	card.call(Color("795116") if Legends.is_star(st) else UiThemeHelper.B_CARD,team.short_name+" 프랜차이즈 스타","\n".join(names))
	var numbers := PackedStringArray()
	for row: Dictionary in st.progress.get("numbers",[]):
		if row.team == p.team_id: numbers.append("#%d  %s%s\n%s" % [int(row.no),row.name,"  (내 선배)" if row.get("mine",false) else "",row.line])
	card.call(UiThemeHelper.B_CARD,team.short_name+" 영구결번","\n".join(numbers) if numbers else "아직 없어요")


func _honor_text(st: CareerState) -> String:
	var mine: Array = st.progress.get("mine",[])
	if mine.is_empty() or (mine[-1][1] as Dictionary).is_empty(): return ""
	return "%s 영구결번 #%d" % [st.league.get_team(mine[-1][1].team).team_name,int(mine[-1][1].no)]


## 은퇴식: 유니폼을 입은 마지막 모습과 통산 기록, 영구결번
func _show_farewell() -> void:
	var st := _mgr.state
	var p := st.player
	var team := st.league.get_team(p.team_id)
	var honor := _honor_text(st)
	var page := PanelContainer.new()
	page.add_theme_stylebox_override("panel",UiThemeHelper.panel_box(Color("0d1c33"),UiThemeHelper.COL_GOLD,0))
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pad := MarginContainer.new()
	for side in ["left","right","top","bottom"]: pad.add_theme_constant_override("margin_"+side,36)
	page.add_child(pad)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",40)
	pad.add_child(row)
	var figure := preload("res://scripts/ui/player_portrait.gd").new()
	figure.custom_minimum_size = Vector2(400,560)
	figure.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(figure)
	figure.display(p,team)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation",14)
	row.add_child(col)
	var say := func(text: String, px: int, ink: Color) -> void:
		var label := _make_page_label(px,ink)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.text = text
		if px > 30: label.add_theme_font_override("font",GameConfig.display_font)
		col.add_child(label)
	say.call(team.team_name+"  ·  은퇴식",26,UiThemeHelper.ICE)
	say.call("#%d  %s" % [p.jersey_number(),p.display_name],58,Color.WHITE)
	if honor != "": say.call("★ "+honor,38,UiThemeHelper.COL_GOLD)
	var record: Dictionary = Legends.book(st).rows.get(Legends.ME,{})
	say.call("%d시즌  ·  우승 %d회  ·  WAR %.1f" % [st.career_season_no,st.championships_won,Legends.war_of(record) if record else 0.0],28,Color.WHITE)
	var keys := Legends.keys(p.is_pitcher())
	for i in 4:
		var now := Legends.standing(Legends.table(st,p.is_pitcher(),i))
		if now.rank > 0: say.call("통산 %s %d   리그 %d위" % [keys[i][1],now.v,now.rank],24,UiThemeHelper.COL_GOLD if now.rank<=10 else Color.WHITE)
	if String(st.progress.get("retirement","")).contains("명예의 전당"): say.call("명예의 전당 헌액",28,UiThemeHelper.COL_GOLD)
	var close := UiThemeHelper.make_big_button("마치기",UiThemeHelper.COBALT,Vector2(260,76),28)
	close.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(page.queue_free)
	col.add_child(close)
