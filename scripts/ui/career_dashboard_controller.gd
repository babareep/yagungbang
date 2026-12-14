class_name CareerDashboardController
extends Control
## 선수 커리어 모드 통합 UI:
## - 캐릭터 생성 -> 신인 드래프트(입단 수락 vs 지명 포기 대학 진학)
## - 대학 육성 시뮬레이션(2학년 종료 얼리 드래프트 / 4년제 대졸 재도전)
## - 프로 시즌(2군 -> 1군 콜업 -> 3D 본인 타석/등판 출전 -> 연봉/FA/한국시리즈)
## - 유저 능동적 사건 유발 메뉴 5종 + JSON 시나리오 선택지 팝업 연동

var _mgr: CareerManager = null
var _event_dialog: EventPopupDialog = null
var _alert_dialog: AcceptDialog = null
var _save_dialog: SaveLoadDialog = null

# 단계별 패널 컨테이너
var _create_panel: PanelContainer = null
var _draft_panel: PanelContainer = null
var _college_panel: PanelContainer = null
var _pro_panel: VBoxContainer = null

# 캐릭터 생성 입력
var _name_input: LineEdit = null
var _role_opt: OptionButton = null
var _pos_opt: OptionButton = null
var _arch_opt: OptionButton = null
var _create_form_lbl: Label = null
var _create_form_opt: OptionButton = null

# 드래프트 분기 UI
var _draft_desc_lbl: Label = null
var _accept_draft_btn: Button = null

# 대학 육성 UI
var _college_info_lbl: Label = null
var _college_radar: KboRadarChart = null
var _college_log_list: ItemList = null
var _early_draft_btn: Button = null

# 프로 시즌 메인 UI
var _pro_header_lbl: Label = null
var _pro_sub_lbl: Label = null
var _pro_radar: KboRadarChart = null
var _pro_stats_lbl: Label = null
var _pro_form_lbl: Label = null
var _pro_form_opt: OptionButton = null
var _pro_train_box: HBoxContainer = null
var _pro_log_list: ItemList = null
var _pro_tabs: TabContainer = null
var _spirits_status_lbl: Label = null
var _spirits_stam_bar: ProgressBar = null
var _spirits_mission_lbl: Label = null
var _spirits_traits_list: ItemList = null
var _spirits_feedback_lbl: Label = null
var _spirits_catalog_cache: Array[Dictionary] = []
var _offseason_lbl: Label = null
var _fa_offers_list: ItemList = null
var _offseason_accept_btn: Button = null
var _fa_sign_btn: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(self)
	_mgr = GameSession.ensure_career_manager()
	_build_ui()

	# 3D 타석/등판에서 복귀한 경우 결과 자동 누적
	if not GameSession.pending_career_3d_result.is_empty() and _mgr.state.stage == CareerState.Stage.PRO_SEASON:
		var msg: String = _mgr.apply_3d_appearance_result(GameSession.pending_career_3d_result)
		GameSession.pending_career_3d_result = {}
		_show_alert("3D 출전 기록 반영 완료", msg)

	_refresh_view()


func _build_ui() -> void:
	add_child(UiThemeHelper.make_gradient_background())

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
	_create_panel = PanelContainer.new()
	_create_panel.anchor_left = 0.5
	_create_panel.anchor_right = 0.5
	_create_panel.anchor_top = 0.5
	_create_panel.anchor_bottom = 0.5
	_create_panel.offset_left = -330.0
	_create_panel.offset_right = 330.0
	_create_panel.offset_top = -245.0
	_create_panel.offset_bottom = 245.0
	_create_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.07, 0.11, 0.20, 0.97), UiThemeHelper.COL_BORDER_GOLD, 16, 20, 16))
	add_child(_create_panel)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_create_panel.add_child(v)

	v.add_child(UiThemeHelper.make_section_title("선수 커리어 생성 — KBO 신인 드래프트 도전", Color(1.0, 0.90, 0.30, 1.0)))

	var r1: HBoxContainer = HBoxContainer.new()
	v.add_child(r1)
	var l1: Label = Label.new()
	l1.text = "선수 이름:"
	l1.custom_minimum_size = Vector2(120.0, 0.0)
	r1.add_child(l1)
	_name_input = LineEdit.new()
	_name_input.text = "김태양"
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(_name_input)

	var r2: HBoxContainer = HBoxContainer.new()
	v.add_child(r2)
	var l2: Label = Label.new()
	l2.text = "역할 / 포지션:"
	l2.custom_minimum_size = Vector2(120.0, 0.0)
	r2.add_child(l2)
	_role_opt = OptionButton.new()
	_role_opt.add_item("타자 (야수)")
	_role_opt.add_item("투수")
	_role_opt.item_selected.connect(_on_role_changed)
	r2.add_child(_role_opt)
	_pos_opt = OptionButton.new()
	r2.add_child(_pos_opt)

	var r3: HBoxContainer = HBoxContainer.new()
	v.add_child(r3)
	var l3: Label = Label.new()
	l3.text = "플레이 스타일:"
	l3.custom_minimum_size = Vector2(120.0, 0.0)
	r3.add_child(l3)
	_arch_opt = OptionButton.new()
	_arch_opt.add_item("거포 / 파이어볼러 (파워·구속)")
	_arch_opt.add_item("교타자 / 제구마술사 (컨택·제구)")
	_arch_opt.add_item("5툴 / 변화구 장인 (주루·구위)")
	r3.add_child(_arch_opt)

	var r4: HBoxContainer = HBoxContainer.new()
	v.add_child(r4)
	_create_form_lbl = Label.new()
	_create_form_lbl.text = "타격폼 선택:"
	_create_form_lbl.custom_minimum_size = Vector2(120.0, 0.0)
	r4.add_child(_create_form_lbl)
	_create_form_opt = OptionButton.new()
	_create_form_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r4.add_child(_create_form_opt)

	_on_role_changed(0)

	var btns: HBoxContainer = HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	v.add_child(btns)

	var go_btn: Button = UiThemeHelper.make_button("KBO 신인 드래프트 참가!", Color(0.16, 0.56, 0.40, 0.96), Vector2(260.0, 48.0))
	go_btn.pressed.connect(_on_create_and_draft)
	btns.add_child(go_btn)

	var back_btn: Button = UiThemeHelper.make_button("메인 로비", Color(0.26, 0.30, 0.38, 0.95), Vector2(120.0, 48.0))
	back_btn.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn"))
	btns.add_child(back_btn)


func _on_role_changed(idx: int) -> void:
	_pos_opt.clear()
	_create_form_opt.clear()
	if idx == 1:
		for s: String in ["SP", "RP"]:
			_pos_opt.add_item(s)
		_create_form_lbl.text = "투구폼 선택:"
		for f_lbl: String in PlayerData.get_pitching_form_labels():
			_create_form_opt.add_item(f_lbl)
		_create_form_opt.select(int(PlayerData.PitchingForm.THREE_QUARTER))
	else:
		for s2: String in ["SS", "3B", "CF", "1B", "2B", "LF", "RF", "C"]:
			_pos_opt.add_item(s2)
		_create_form_lbl.text = "타격폼 선택:"
		for f_lbl2: String in PlayerData.get_batting_form_labels():
			_create_form_opt.add_item(f_lbl2)
		_create_form_opt.select(int(PlayerData.BattingForm.STANDARD))


func _build_draft_panel() -> void:
	_draft_panel = PanelContainer.new()
	_draft_panel.anchor_left = 0.5
	_draft_panel.anchor_right = 0.5
	_draft_panel.anchor_top = 0.5
	_draft_panel.anchor_bottom = 0.5
	_draft_panel.offset_left = -350.0
	_draft_panel.offset_right = 350.0
	_draft_panel.offset_top = -180.0
	_draft_panel.offset_bottom = 180.0
	_draft_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.08, 0.13, 0.22, 0.96), Color(0.45, 0.85, 1.0, 0.55), 14))
	add_child(_draft_panel)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_draft_panel.add_child(v)
	v.add_child(UiThemeHelper.make_section_title("KBO 신인 드래프트 지명 결과 — 입단 분기 선택"))

	_draft_desc_lbl = Label.new()
	_draft_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_draft_desc_lbl.add_theme_font_size_override("font_size", 16)
	v.add_child(_draft_desc_lbl)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)

	_accept_draft_btn = UiThemeHelper.make_button("지명 구단 입단 수락\n(프로 2군 출발)", Color(0.16, 0.56, 0.40, 0.96), Vector2(260.0, 64.0))
	_accept_draft_btn.pressed.connect(func() -> void:
		var r: Dictionary = _mgr.accept_draft_offer()
		if not bool(r["ok"]):
			_show_alert("입단 불가", String(r["reason"]))
		_refresh_view()
	)
	row.add_child(_accept_draft_btn)

	var college_btn: Button = UiThemeHelper.make_button("지명 포기 및 대학 진학\n(4년제 육성 / 2학년 종료 얼리 드래프트)", Color(0.70, 0.38, 0.14, 0.96), Vector2(310.0, 64.0))
	college_btn.pressed.connect(func() -> void:
		_mgr.decline_draft_and_enter_college()
		_refresh_view()
	)
	row.add_child(college_btn)


func _build_college_panel() -> void:
	_college_panel = PanelContainer.new()
	_college_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_college_panel.offset_left = 18.0
	_college_panel.offset_right = -18.0
	_college_panel.offset_top = 14.0
	_college_panel.offset_bottom = -14.0
	_college_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	add_child(_college_panel)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_college_panel.add_child(v)

	v.add_child(UiThemeHelper.make_section_title("대학 야구부 육성 시뮬레이션 (상위 라운드 재도전!)", Color(0.50, 0.95, 0.72, 1.0)))

	_college_info_lbl = Label.new()
	_college_info_lbl.add_theme_font_size_override("font_size", 15)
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
	_college_log_list.add_theme_font_size_override("font_size", 14)
	split.add_child(_college_log_list)

	var act_row: HBoxContainer = HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	v.add_child(act_row)

	var b1: Button = UiThemeHelper.make_button("타격/구속 집중 훈련 (1학기)", Color(0.72, 0.24, 0.20, 0.95), Vector2(210.0, 48.0))
	b1.pressed.connect(func() -> void: _do_college_train("PRIMARY"))
	act_row.add_child(b1)

	var b2: Button = UiThemeHelper.make_button("선구·수비/제구 집중 훈련 (1학기)", Color(0.18, 0.46, 0.78, 0.95), Vector2(225.0, 48.0))
	b2.pressed.connect(func() -> void: _do_college_train("CONTROL"))
	act_row.add_child(b2)

	var b3: Button = UiThemeHelper.make_button("전국대학야구대회 출전 (MVP 도전)", Color(0.16, 0.56, 0.38, 0.95), Vector2(235.0, 48.0))
	b3.pressed.connect(func() -> void: _do_college_train("TOURNAMENT"))
	act_row.add_child(b3)

	_early_draft_btn = UiThemeHelper.make_button("얼리 드래프트 선언!", Color(0.76, 0.52, 0.14, 0.96), Vector2(180.0, 48.0))
	_early_draft_btn.pressed.connect(func() -> void:
		_mgr.declare_early_draft()
		_refresh_view()
	)
	act_row.add_child(_early_draft_btn)


func _build_pro_panel() -> void:
	_pro_panel = VBoxContainer.new()
	_pro_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MobileSafeAreaHelper.apply_safe_margins(_pro_panel, 10.0, 10.0, 8.0, 8.0)
	_pro_panel.add_theme_constant_override("separation", 8)
	add_child(_pro_panel)

	# 상단 바
	var hdr: PanelContainer = PanelContainer.new()
	hdr.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.09, 0.14, 0.24, 0.96), Color(1.0, 0.85, 0.28, 0.50)))
	_pro_panel.add_child(hdr)

	var hh: HBoxContainer = HBoxContainer.new()
	hh.add_theme_constant_override("separation", 8)
	hdr.add_child(hh)

	var info_v: VBoxContainer = VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(info_v)
	_pro_header_lbl = UiThemeHelper.make_section_title("선수 커리어 대시보드")
	info_v.add_child(_pro_header_lbl)
	_pro_sub_lbl = Label.new()
	_pro_sub_lbl.add_theme_font_size_override("font_size", 13)
	info_v.add_child(_pro_sub_lbl)

	var play3d_btn: Button = UiThemeHelper.make_button("내 타석/등판 3D 플레이", Color(0.76, 0.22, 0.20, 0.96), Vector2(170.0, 42.0))
	play3d_btn.pressed.connect(_on_career_3d_play)
	hh.add_child(play3d_btn)

	var s1: Button = UiThemeHelper.make_button("1일 진행", Color(0.16, 0.54, 0.38, 0.96), Vector2(82.0, 42.0))
	s1.pressed.connect(func() -> void: _advance_career_days(1))
	hh.add_child(s1)

	var s7: Button = UiThemeHelper.make_button("7일 진행", Color(0.18, 0.46, 0.76, 0.96), Vector2(82.0, 42.0))
	s7.pressed.connect(func() -> void: _advance_career_days(7))
	hh.add_child(s7)

	var s30: Button = UiThemeHelper.make_button("30일 진행", Color(0.24, 0.36, 0.66, 0.96), Vector2(88.0, 42.0))
	s30.pressed.connect(func() -> void: _advance_career_days(30))
	hh.add_child(s30)

	var save_btn: Button = UiThemeHelper.make_button("저장/로드", Color(0.32, 0.42, 0.56, 0.96), Vector2(86.0, 42.0))
	save_btn.pressed.connect(func() -> void: _save_dialog.open_for_context("CAREER"))
	hh.add_child(save_btn)

	var lobby_btn: Button = UiThemeHelper.make_button("로비", Color(0.26, 0.30, 0.38, 0.95), Vector2(64.0, 42.0))
	lobby_btn.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn"))
	hh.add_child(lobby_btn)

	# 메인 탭 3종
	_pro_tabs = TabContainer.new()
	_pro_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pro_panel.add_child(_pro_tabs)

	# 탭 1: 커리어 홈 & 육성
	var home_tab: HBoxContainer = HBoxContainer.new()
	home_tab.name = "커리어 홈 & 능력치 육성"
	home_tab.add_theme_constant_override("separation", 10)
	_pro_tabs.add_child(home_tab)

	var left_p: PanelContainer = PanelContainer.new()
	left_p.custom_minimum_size = Vector2(320.0, 0.0)
	left_p.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	home_tab.add_child(left_p)
	var lv: VBoxContainer = VBoxContainer.new()
	left_p.add_child(lv)
	_pro_radar = KboRadarChart.new()
	_pro_radar.custom_minimum_size = Vector2(260.0, 210.0)
	lv.add_child(_pro_radar)
	_pro_stats_lbl = Label.new()
	_pro_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pro_stats_lbl.add_theme_font_size_override("font_size", 13)
	lv.add_child(_pro_stats_lbl)

	var form_row: HBoxContainer = HBoxContainer.new()
	form_row.add_theme_constant_override("separation", 6)
	lv.add_child(form_row)
	_pro_form_lbl = Label.new()
	_pro_form_lbl.text = "폼:"
	_pro_form_lbl.add_theme_font_size_override("font_size", 13)
	_pro_form_lbl.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
	form_row.add_child(_pro_form_lbl)
	_pro_form_opt = OptionButton.new()
	_pro_form_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pro_form_opt.item_selected.connect(_on_pro_form_changed)
	form_row.add_child(_pro_form_opt)

	var right_v: VBoxContainer = VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.add_theme_constant_override("separation", 8)
	home_tab.add_child(right_v)

	var train_card: PanelContainer = PanelContainer.new()
	train_card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	right_v.add_child(train_card)
	var tv: VBoxContainer = VBoxContainer.new()
	train_card.add_child(tv)
	tv.add_child(UiThemeHelper.make_section_title("훈련 포인트 투자 (클릭 시 능력치 +2)"))
	_pro_train_box = HBoxContainer.new()
	_pro_train_box.add_theme_constant_override("separation", 8)
	tv.add_child(_pro_train_box)

	var log_card: PanelContainer = PanelContainer.new()
	log_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	right_v.add_child(log_card)
	var lgv: VBoxContainer = VBoxContainer.new()
	log_card.add_child(lgv)
	lgv.add_child(UiThemeHelper.make_section_title("커리어 활동 및 시즌 뉴스 피드"))
	_pro_log_list = ItemList.new()
	_pro_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pro_log_list.add_theme_font_size_override("font_size", 13)
	lgv.add_child(_pro_log_list)

	# 탭 2: 프로스피 스피리츠 연습 & 특수능력
	var spirits_tab: VBoxContainer = VBoxContainer.new()
	spirits_tab.name = "스피리츠 연습 & 특수능력"
	spirits_tab.add_theme_constant_override("separation", 8)
	_pro_tabs.add_child(spirits_tab)

	var sp_top: PanelContainer = PanelContainer.new()
	sp_top.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(UiThemeHelper.COL_GOLD))
	spirits_tab.add_child(sp_top)
	var spt_v: VBoxContainer = VBoxContainer.new()
	spt_v.add_theme_constant_override("separation", 4)
	sp_top.add_child(spt_v)

	_spirits_status_lbl = Label.new()
	_spirits_status_lbl.add_theme_font_size_override("font_size", 14)
	_spirits_status_lbl.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
	spt_v.add_child(_spirits_status_lbl)

	var stam_row: HBoxContainer = HBoxContainer.new()
	stam_row.add_theme_constant_override("separation", 10)
	spt_v.add_child(stam_row)
	var sl: Label = Label.new()
	sl.text = "체력 게이지:"
	sl.add_theme_font_size_override("font_size", 13)
	stam_row.add_child(sl)
	_spirits_stam_bar = ProgressBar.new()
	_spirits_stam_bar.min_value = 0.0
	_spirits_stam_bar.max_value = 100.0
	_spirits_stam_bar.value = 88.0
	_spirits_stam_bar.custom_minimum_size = Vector2(220.0, 18.0)
	stam_row.add_child(_spirits_stam_bar)

	_spirits_mission_lbl = Label.new()
	_spirits_mission_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spirits_mission_lbl.add_theme_font_size_override("font_size", 13)
	_spirits_mission_lbl.add_theme_color_override("font_color", UiThemeHelper.COL_CYAN)
	stam_row.add_child(_spirits_mission_lbl)

	_spirits_feedback_lbl = Label.new()
	_spirits_feedback_lbl.text = "연습 카드를 선택해 4종 스피리츠 경험치(근력·민첩·기술·정신)를 모아 특수능력을 습득하세요!"
	_spirits_feedback_lbl.add_theme_color_override("font_color", UiThemeHelper.COL_EMERALD)
	_spirits_feedback_lbl.add_theme_font_size_override("font_size", 13)
	spirits_tab.add_child(_spirits_feedback_lbl)

	var drill_row: HBoxContainer = HBoxContainer.new()
	drill_row.add_theme_constant_override("separation", 8)
	spirits_tab.add_child(drill_row)
	var drills: Array[Dictionary] = [
		{"id": "POWER_DRILL", "lbl": "웨이트·장타/구속\n(근력↑ / 체력-24)", "col": Color(0.74, 0.24, 0.20, 0.96)},
		{"id": "TECH_DRILL", "lbl": "배팅·제구 정밀\n(기술↑ / 체력-24)", "col": Color(0.16, 0.46, 0.78, 0.96)},
		{"id": "AGILITY_DRILL", "lbl": "수비·주루 민첩\n(민첩↑ / 체력-24)", "col": Color(0.16, 0.56, 0.40, 0.96)},
		{"id": "MENTAL_DRILL", "lbl": "멘탈·이미지\n(정신↑ / 체력-24)", "col": Color(0.46, 0.28, 0.64, 0.96)},
		{"id": "REST", "lbl": "휴식 & 컨디션 회복\n(체력+40 / 컨디션↑)", "col": Color(0.24, 0.52, 0.58, 0.96)},
	]
	for dr: Dictionary in drills:
		var did: String = String(dr["id"])
		var dbtn: Button = UiThemeHelper.make_button(String(dr["lbl"]), dr["col"] as Color, Vector2(150.0, 56.0))
		dbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dbtn.pressed.connect(func() -> void:
			var r: Dictionary = _mgr.run_spirits_practice(did)
			_spirits_feedback_lbl.text = String(r["reason"])
			_refresh_view()
		)
		drill_row.add_child(dbtn)

	var tr_head: HBoxContainer = HBoxContainer.new()
	tr_head.add_theme_constant_override("separation", 10)
	spirits_tab.add_child(tr_head)
	tr_head.add_child(UiThemeHelper.make_section_title("스피리츠 특수능력 습득 (경험치 포인트 소모)"))
	var buy_tr_btn: Button = UiThemeHelper.make_button("선택 특수능력 습득!", Color(0.72, 0.44, 0.14, 0.96), Vector2(180.0, 36.0))
	buy_tr_btn.pressed.connect(_on_buy_selected_trait)
	tr_head.add_child(buy_tr_btn)

	_spirits_traits_list = ItemList.new()
	_spirits_traits_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_spirits_traits_list.add_theme_font_size_override("font_size", 13)
	spirits_tab.add_child(_spirits_traits_list)

	# 탭 3: [커리어 액션 / 이슈 유발] 메뉴 (4.1절 핵심 기능!)
	var issues_tab: VBoxContainer = VBoxContainer.new()
	issues_tab.name = "커리어 액션 / 이슈 유발"
	issues_tab.add_theme_constant_override("separation", 10)
	_pro_tabs.add_child(issues_tab)

	issues_tab.add_child(UiThemeHelper.make_section_title("유저 능동적 사건 유발 메뉴 — 리스크와 리턴을 감수하고 직접 판을 흔드세요!", Color(1.0, 0.52, 0.36, 1.0)))

	var actions_def: Array[Dictionary] = [
		{"id": "PUBLIC_TRADE_DEMAND", "title": "1. 공개 트레이드 요구", "desc": "언론/SNS를 통해 공개적으로 이적을 요구합니다. (성공 시 타 구단 이적 / 실패 시 2군 보복 강등, 구단관계 -28)", "col": Color(0.68, 0.34, 0.14, 0.95)},
		{"id": "BOYCOTT_HOLD_OUT", "title": "2. 연봉 협상 결렬 및 훈련 보이콧 (태업)", "desc": "훈련 불참으로 구단을 압박합니다. (성공 시 연봉 +25% & FA 몸값 상승 / 실패 시 벌금·징계 또는 웨이버 방출)", "col": Color(0.72, 0.22, 0.20, 0.95)},
		{"id": "INTENTIONAL_BRAWL", "title": "3. 고의 빈볼 / 마운드 돌진 (벤치클리어링 촉발)", "desc": "상대 벤치와 정면 충돌합니다. (4~10경기 출장정지 + 벌금 800만원 / 클러치 +4, 멘탈 +2)", "col": Color(0.64, 0.16, 0.28, 0.95)},
		{"id": "UMPIRE_PROTEST", "title": "4. 심판 판정 격렬 항의 (퇴장 각오)", "desc": "오심에 격렬히 항의해 퇴장당합니다. (벌금 300만원 + 2경기 징계 / 선구안 +2, 클러치 +2)", "col": Color(0.50, 0.28, 0.58, 0.95)},
		{"id": "LEAD_UNION_STRIKE", "title": "5. 선수노조 파업 주도 (리그 일정 취소 위기)", "desc": "노조 대표로 파업을 강행합니다. (정규시즌 5일 일정 취소, FA 몸값 +18% / 구단주 관계 -20)", "col": Color(0.24, 0.34, 0.58, 0.95)},
	]
	for ad: Dictionary in actions_def:
		var aid: String = String(ad["id"])
		var btn: Button = UiThemeHelper.make_button("%s\n  └ %s" % [String(ad["title"]), String(ad["desc"])], ad["col"] as Color, Vector2(680.0, 62.0))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(func() -> void: _on_proactive_action(aid))
		issues_tab.add_child(btn)

	# 탭 3: 오프시즌(연봉 협상 / FA / 한국시리즈)
	var off_tab: VBoxContainer = VBoxContainer.new()
	off_tab.name = "연봉 협상 & FA 시장"
	off_tab.add_theme_constant_override("separation", 10)
	_pro_tabs.add_child(off_tab)

	_offseason_lbl = Label.new()
	_offseason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_offseason_lbl.add_theme_font_size_override("font_size", 15)
	_offseason_lbl.text = "정규시즌 종료 후 연봉 협상 및 FA 이적/잔류 오퍼가 여기에 표시됩니다."
	off_tab.add_child(_offseason_lbl)

	_fa_offers_list = ItemList.new()
	_fa_offers_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fa_offers_list.add_theme_font_size_override("font_size", 14)
	off_tab.add_child(_fa_offers_list)

	var off_btns: HBoxContainer = HBoxContainer.new()
	off_btns.add_theme_constant_override("separation", 12)
	off_tab.add_child(off_btns)

	_offseason_accept_btn = UiThemeHelper.make_button("원소속 구단 연봉 계약 수락 → 다음 시즌 개막", Color(0.16, 0.56, 0.40, 0.96), Vector2(300.0, 44.0))
	_offseason_accept_btn.pressed.connect(func() -> void:
		_mgr.accept_offseason_contract(-1)
		_refresh_view()
	)
	off_btns.add_child(_offseason_accept_btn)

	_fa_sign_btn = UiThemeHelper.make_button("선택한 FA 구단과 4년 대형 계약!", Color(0.72, 0.42, 0.14, 0.96), Vector2(260.0, 44.0))
	_fa_sign_btn.pressed.connect(func() -> void:
		var sel: PackedInt32Array = _fa_offers_list.get_selected_items()
		if sel.is_empty():
			return
		_mgr.accept_offseason_contract(sel[0])
		_refresh_view()
	)
	off_btns.add_child(_fa_sign_btn)


func _on_create_and_draft() -> void:
	var is_p: bool = (_role_opt.selected == 1)
	var pos: String = _pos_opt.get_item_text(_pos_opt.selected)
	var arch_arr: Array[String] = ["POWER", "CONTACT" if not is_p else "CONTROL", "ALL"]
	var arch: String = arch_arr[clampi(_arch_opt.selected, 0, 2)]
	_mgr.create_player_and_draft(_name_input.text, is_p, pos, arch)
	if _mgr.state.player != null:
		if is_p:
			_mgr.state.player.pitching_form = clampi(_create_form_opt.selected, 0, 4) as PlayerData.PitchingForm
		else:
			_mgr.state.player.batting_form = clampi(_create_form_opt.selected, 0, 4) as PlayerData.BattingForm
	_refresh_view()


func _on_pro_form_changed(idx: int) -> void:
	if _mgr == null or _mgr.state == null or _mgr.state.player == null:
		return
	var p: PlayerData = _mgr.state.player
	if p.is_pitcher():
		p.pitching_form = clampi(idx, 0, 4) as PlayerData.PitchingForm
		_mgr.state.add_log("[폼 변경] 투구폼을 '%s'(으)로 교정했습니다." % p.pitching_form_name())
	else:
		p.batting_form = clampi(idx, 0, 4) as PlayerData.BattingForm
		_mgr.state.add_log("[폼 변경] 타격폼을 '%s'(으)로 교정했습니다." % p.batting_form_name())
	_refresh_view()


func _do_college_train(focus: String) -> void:
	_mgr.train_college_semester(focus)
	_refresh_view()


func _advance_career_days(days: int) -> void:
	var res: Dictionary = _mgr.advance_pro_days(days)
	_refresh_view()
	var ev: Dictionary = res.get("triggered_event", {}) as Dictionary
	if not ev.is_empty():
		_event_dialog.present_event(ev, _mgr.state.league, _mgr.state.season_sim, _mgr.state)
	elif bool(res.get("season_ended", false)):
		_pro_tabs.current_tab = 3
		_show_alert("정규시즌 종료!", String(res["reason"]))


func _on_buy_selected_trait() -> void:
	var sel: PackedInt32Array = _spirits_traits_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _spirits_catalog_cache.size():
		return
	var tid: String = String(_spirits_catalog_cache[sel[0]]["id"])
	var res: Dictionary = _mgr.buy_spirits_trait(tid)
	_spirits_feedback_lbl.text = String(res["reason"])
	_refresh_view()


func _on_proactive_action(action_id: String) -> void:
	var res: Dictionary = _mgr.trigger_proactive_action(action_id)
	_refresh_view()
	_show_alert(String(res.get("title", "커리어 이슈")), String(res.get("reason", "")))


func _on_career_3d_play() -> void:
	if _mgr.state.stage != CareerState.Stage.PRO_SEASON:
		return
	if _mgr.state.suspension_games > 0:
		_show_alert("출장 정지 징계 중", "잔여 출장정지 %d경기가 남아있어 출전할 수 없습니다." % _mgr.state.suspension_games)
		return
	GameSession.is_career_3d_mode = true
	GameSession.return_scene_path = "res://scenes/ui/career_dashboard_scene.tscn"
	get_tree().change_scene_to_file("res://scenes/match3d/match_3d_scene.tscn")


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

	if st.stage == CareerState.Stage.DRAFT_OFFER:
		var t: TeamData = st.league.get_team(st.draft_team_id)
		if st.draft_round > 0 and t != null:
			_draft_desc_lbl.text = "축하합니다! %s 선수(%s, OVR %.1f)는 [%s] 구단에 %d라운드로 지명되었습니다!\n\n즉시 프로에 입단(2군 출발)하거나, 지명을 포기하고 대학 진학 후 상위 라운드(1~2라운드)를 노릴 수 있습니다." % [
				st.player.display_name, st.player.role_label(), st.player.overall(), t.team_name, st.draft_round,
			]
			_accept_draft_btn.disabled = false
		else:
			_draft_desc_lbl.text = "%s 선수(%s, OVR %.1f)는 이번 드래프트에서 아쉽게 미지명되었습니다.\n\n대학 진학을 선택해 기량을 끌어올린 뒤 얼리 드래프트 또는 대졸 드래프트에 재도전하세요!" % [
				st.player.display_name, st.player.role_label(), st.player.overall(),
			]
			_accept_draft_btn.disabled = true

	elif st.stage == CareerState.Stage.COLLEGE:
		_college_info_lbl.text = "%s (%s, %d세) | 대학 %d학년 %d학기 | 종합 OVR %.1f / 잠재력 %d | 전국대회 MVP %d회" % [
			st.player.display_name, st.player.role_label(), st.player.age,
			st.college_year, st.college_semester, st.player.overall(), st.player.potential, st.college_mvps,
		]
		_update_radar(_college_radar, st.player)
		_early_draft_btn.disabled = not _mgr.can_declare_early_draft()
		_college_log_list.clear()
		for i: int in range(st.history_log.size() - 1, -1, -1):
			_college_log_list.add_item(st.history_log[i])

	elif st.stage == CareerState.Stage.PRO_SEASON or st.stage == CareerState.Stage.OFFSEASON:
		var p: PlayerData = st.player
		var t2: TeamData = st.league.get_team(p.team_id)
		var tier_txt: String = "1군 주전" if p.roster_status == PlayerData.RosterStatus.FIRST_TEAM else "2군 (퓨처스)"
		_pro_header_lbl.text = "%s (%s, %d세) — %s [%s] | 시즌 %d년차 | 한국시리즈 우승 %d회" % [
			p.display_name, p.role_label(), p.age,
			t2.team_name if t2 != null else "무소속",
			tier_txt, st.career_season_no, st.championships_won,
		]
		_pro_sub_lbl.text = "%s | 연봉 %s | 개인 자산 %s | 구단 관계 %d/100 | FA 몸값 배율 %.0f%% | 출장정지 %d경기 | 훈련PT %d" % [
			st.league.current_date_string(),
			UiThemeHelper.format_krw_eok(p.annual_salary_krw),
			UiThemeHelper.format_krw_eok(st.personal_cash_krw),
			st.club_relation,
			st.fa_value_mult * 100.0,
			st.suspension_games,
			st.training_points,
		]
		_update_radar(_pro_radar, p)
		_rebuild_training_buttons(p)
		_sync_pro_form_selector(p)

		if not p.is_pitcher():
			var bl: BattingLine = st.league.get_batting_line(p.player_id)
			_pro_stats_lbl.text = "종합 OVR %.1f / POT %d | FA 연차 %d년\n시즌 기록: G %d | PA %d | AVG %.3f | OPS %.3f\nHR %d | RBI %d | SB %d | 2군 %dG" % [
				p.overall(), p.potential, p.fa_years_accrued, bl.g, bl.pa, bl.avg(), bl.ops(), bl.hr, bl.rbi, bl.sb, p.futures_games,
			]
		else:
			var pl: PitchingLine = st.league.get_pitching_line(p.player_id)
			_pro_stats_lbl.text = "종합 OVR %.1f / POT %d | FA 연차 %d년\n시즌 기록: G %d | IP %s | %d승 %d패 %dSV\nERA %.2f | WHIP %.2f | K %d | 2군 %dG" % [
				p.overall(), p.potential, p.fa_years_accrued, pl.g, pl.ip_display(), pl.w, pl.l, pl.sv, pl.era(), pl.whip(), pl.so, p.futures_games,
			]

		_pro_log_list.clear()
		for j: int in range(st.history_log.size() - 1, -1, -1):
			_pro_log_list.add_item(st.history_log[j])

		# 스피리츠 육성 탭 갱신
		if _spirits_status_lbl != null:
			_spirits_status_lbl.text = "컨디션: %s  |  보유 스피리츠 경험치 — 근력 %d / 민첩 %d / 기술 %d / 정신 %d  |  미션 달성 %d회" % [
				st.condition_label(),
				int(st.spirits_pts.get("power", 0)),
				int(st.spirits_pts.get("agility", 0)),
				int(st.spirits_pts.get("tech", 0)),
				int(st.spirits_pts.get("mental", 0)),
				st.missions_completed,
			]
			_spirits_stam_bar.value = float(st.stamina_energy)
			_spirits_mission_lbl.text = "현재 경기 미션: %s (보상 전 경험치 +%d)" % [
				_mgr.get_active_mission_text(), int(st.active_mission.get("reward_pts", 25)),
			]
			_spirits_catalog_cache = CareerManager.get_trait_catalog(p.is_pitcher())
			_spirits_traits_list.clear()
			for tr: Dictionary in _spirits_catalog_cache:
				var owned: bool = st.acquired_traits.has(String(tr["id"]))
				var c: Dictionary = tr["cost"] as Dictionary
				var c_parts: PackedStringArray = PackedStringArray()
				for ck: String in c.keys():
					c_parts.append("%s %d" % [ck, int(c[ck])])
				_spirits_traits_list.add_item("%s %s — %s  [필요: %s]" % [
					"[습득완료]" if owned else "[습득가능]",
					String(tr["name"]),
					String(tr["desc"]),
					", ".join(c_parts),
				])

		var is_off: bool = (st.stage == CareerState.Stage.OFFSEASON)
		_offseason_accept_btn.disabled = not is_off
		_fa_sign_btn.disabled = (not is_off) or st.pending_fa_offers.is_empty()
		_fa_offers_list.clear()
		if is_off:
			_offseason_lbl.text = "오프시즌 협상 테이블 — 원소속 구단 제시 연봉: %s (FA 오퍼 %d건)" % [
				UiThemeHelper.format_krw_eok(st.pending_salary_offer_krw), st.pending_fa_offers.size(),
			]
			for offer: Dictionary in st.pending_fa_offers:
				_fa_offers_list.add_item("%s %s — 4년 총액 %s" % [
					"[원소속]" if bool(offer["is_origin"]) else "[이적 제안]",
					String(offer["team_name"]),
					UiThemeHelper.format_krw_eok(int(offer["total_4yr_krw"])),
				])
		else:
			_offseason_lbl.text = "정규시즌 진행 중입니다. 시즌 종료 후 연봉 협상 및 FA 오퍼가 열립니다."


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
			PackedStringArray(["구속", "제구", "구위", "체력", "위기", "수비"]),
			PackedFloat32Array([p.velocity, p.control, p.stuff, p.stamina, p.composure, p.fielding])
		)
	else:
		chart.set_stat_data(
			PackedStringArray(["컨택", "파워", "선구", "주루", "수비", "클러치"]),
			PackedFloat32Array([p.contact, p.power, p.eye, p.speed, p.fielding, p.clutch])
		)


func _rebuild_training_buttons(p: PlayerData) -> void:
	for c: Node in _pro_train_box.get_children():
		c.queue_free()
	var keys: Array[Array] = [
		["구속", "velocity"], ["제구", "control"], ["구위", "stuff"], ["체력", "stamina"], ["위기", "composure"],
	] if p.is_pitcher() else [
		["컨택", "contact"], ["파워", "power"], ["선구", "eye"], ["주루", "speed"], ["수비", "fielding"],
	]
	for pair: Array in keys:
		var lbl: String = String(pair[0])
		var k: String = String(pair[1])
		var btn: Button = UiThemeHelper.make_button("%s +2\n(현재 %d)" % [lbl, int(p.get(k))], Color(0.18, 0.44, 0.72, 0.95), Vector2(115.0, 48.0))
		btn.disabled = (_mgr.state.training_points <= 0)
		btn.pressed.connect(func() -> void:
			_mgr.spend_training_point(k)
			_refresh_view()
		)
		_pro_train_box.add_child(btn)
