class_name CareerDashboardController
extends Control
## 선수 커리어 모드 통합 UI:
## - 캐릭터 생성 -> 신인 드래프트(입단 수락 vs 지명 포기 대학 진학)
## - 대학 육성 시뮬레이션(2학년 종료 얼리 드래프트 / 4년제 대졸 재도전)
## - 프로 시즌(2군 -> 1군 콜업 -> 3D 본인 타석/등판 출전 -> 연봉/FA/한국시리즈)
## - 유저 능동적 사건 유발 메뉴 5종 + JSON 시나리오 선택지 팝업 연동

# 프로 시즌 화면: 홈·메뉴 + _pro_tabs 하위 화면(0~3)
const PAGE_HOME: int = -2
const PAGE_MENU: int = -1
const PAGE_INFO: int = 0
const PAGE_TRAITS: int = 1
const PAGE_ISSUES: int = 2
const PAGE_CONTRACT: int = 3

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
var _pro_page: int = PAGE_HOME
var _home_cards: HBoxContainer = null
var _menu_grid: GridContainer = null
var _menu_btn: Button = null
var _pro_log_list: ItemList = null
var _pro_tabs: TabContainer = null
var _spirits_status_lbl: Label = null
var _spirits_mission_lbl: Label = null
var _spirits_traits_list: ItemList = null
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

	_refresh_view()
	# 직접 뛴 경기 다음 날 생긴 이벤트
	if not GameSession.pending_career_event.is_empty():
		_event_dialog.present_event(GameSession.pending_career_event, _mgr.state.league, _mgr.state.season_sim, _mgr.state)
		GameSession.pending_career_event = {}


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
	_pro_panel.add_theme_constant_override("separation", 20)
	add_child(_pro_panel)
	MobileSafeAreaHelper.apply_safe_margins(_pro_panel, 24.0, 24.0, 18.0, 24.0)

	# 상단: 이름·상태 + 메뉴 버튼 하나
	var hh: HBoxContainer = HBoxContainer.new()
	hh.add_theme_constant_override("separation", 20)
	_pro_panel.add_child(hh)
	var info_v: VBoxContainer = VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(info_v)
	_pro_header_lbl = _make_page_label(30, UiThemeHelper.COL_GOLD)
	_pro_header_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(_pro_header_lbl)
	_pro_sub_lbl = _make_page_label(20, UiThemeHelper.COL_TEXT_MUTED)
	_pro_sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(_pro_sub_lbl)
	_menu_btn = UiThemeHelper.make_big_button("메뉴", Color(0.22, 0.28, 0.38, 0.96), Vector2(130.0, 72.0), 24)
	_menu_btn.pressed.connect(func() -> void: _show_pro_page(PAGE_MENU if _pro_page != PAGE_MENU else PAGE_HOME))
	hh.add_child(_menu_btn)

	# 홈: 매일 하는 일 3가지만
	_home_cards = HBoxContainer.new()
	_home_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_home_cards.add_theme_constant_override("separation", 20)
	_pro_panel.add_child(_home_cards)
	_add_big_card(_home_cards, "경기", Color(0.76, 0.22, 0.20, 0.96), _on_career_3d_play)
	_add_big_card(_home_cards, "훈련", Color(0.14, 0.44, 0.74, 0.96), func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/training_scene.tscn")
	)
	_add_big_card(_home_cards, "다음 날", Color(0.16, 0.54, 0.38, 0.96), func() -> void: _advance_career_days(1))

	# 메뉴: 가끔 쓰는 기능
	_menu_grid = GridContainer.new()
	_menu_grid.columns = 4
	_menu_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu_grid.add_theme_constant_override("h_separation", 20)
	_menu_grid.add_theme_constant_override("v_separation", 20)
	_pro_panel.add_child(_menu_grid)
	var base_col: Color = Color(0.17, 0.30, 0.50, 0.96)
	var skip_col: Color = Color(0.16, 0.48, 0.38, 0.96)
	var sys_col: Color = Color(0.28, 0.34, 0.44, 0.96)
	_add_big_card(_menu_grid, "내 정보", base_col, _show_pro_page.bind(PAGE_INFO))
	_add_big_card(_menu_grid, "특수능력", base_col, _show_pro_page.bind(PAGE_TRAITS))
	_add_big_card(_menu_grid, "이슈", base_col, _show_pro_page.bind(PAGE_ISSUES))
	_add_big_card(_menu_grid, "계약", base_col, _show_pro_page.bind(PAGE_CONTRACT))
	_add_big_card(_menu_grid, "7일 진행", skip_col, func() -> void: _advance_career_days(7))
	_add_big_card(_menu_grid, "30일 진행", skip_col, func() -> void: _advance_career_days(30))
	_add_big_card(_menu_grid, "저장", sys_col, func() -> void: _save_dialog.open_for_context("CAREER"))
	_add_big_card(_menu_grid, "로비", sys_col, func() -> void: get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn"))

	# 메뉴에서 여는 하위 화면 (PAGE_INFO ~ PAGE_CONTRACT 순서와 동일)
	_pro_tabs = TabContainer.new()
	_pro_tabs.tabs_visible = false
	_pro_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pro_panel.add_child(_pro_tabs)
	_build_info_page()
	_build_traits_page()
	_build_issues_page()
	_build_contract_page()
	_show_pro_page(PAGE_HOME)


func _show_pro_page(page: int) -> void:
	_pro_page = page
	_home_cards.visible = page == PAGE_HOME
	_menu_grid.visible = page == PAGE_MENU
	_pro_tabs.visible = page >= PAGE_INFO
	_menu_btn.text = "메뉴" if page == PAGE_HOME else ("닫기" if page == PAGE_MENU else "뒤로")
	if page >= PAGE_INFO:
		_pro_tabs.current_tab = page


func _add_big_card(parent: Container, text: String, col: Color, on_press: Callable) -> void:
	var b: Button = UiThemeHelper.make_big_button(text, col)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.pressed.connect(on_press)
	parent.add_child(b)


func _make_page_label(font_size: int, col: Color = UiThemeHelper.COL_TEXT_MAIN) -> Label:
	var l: Label = Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	return l


func _build_info_page() -> void:
	var page: HBoxContainer = HBoxContainer.new()
	page.add_theme_constant_override("separation", 24)
	_pro_tabs.add_child(page)
	_pro_radar = KboRadarChart.new()
	_pro_radar.custom_minimum_size = Vector2(420.0, 360.0)
	page.add_child(_pro_radar)

	var v: VBoxContainer = VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 14)
	page.add_child(v)
	_pro_stats_lbl = _make_page_label(20)
	_pro_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_pro_stats_lbl)

	var form_row: HBoxContainer = HBoxContainer.new()
	form_row.add_theme_constant_override("separation", 12)
	v.add_child(form_row)
	_pro_form_lbl = _make_page_label(20, UiThemeHelper.COL_GOLD)
	form_row.add_child(_pro_form_lbl)
	_pro_form_opt = OptionButton.new()
	_pro_form_opt.custom_minimum_size = Vector2(0.0, 60.0)
	_pro_form_opt.add_theme_font_size_override("font_size", 20)
	_pro_form_opt.get_popup().add_theme_font_size_override("font_size", 24)
	_pro_form_opt.get_popup().add_theme_constant_override("v_separation", 24)
	_pro_form_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pro_form_opt.item_selected.connect(_on_pro_form_changed)
	form_row.add_child(_pro_form_opt)

	_pro_log_list = ItemList.new()
	_pro_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pro_log_list.add_theme_font_size_override("font_size", 18)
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
	var buy_btn: Button = UiThemeHelper.make_big_button("습득", Color(0.72, 0.44, 0.14, 0.96), Vector2(0.0, 76.0), 26)
	buy_btn.pressed.connect(_on_buy_selected_trait)
	page.add_child(buy_btn)


func _build_issues_page() -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	_pro_tabs.add_child(page)
	var actions_def: Array[Array] = [
		["PUBLIC_TRADE_DEMAND", "트레이드 요구", "성공 시 이적 · 실패 시 2군 강등", Color(0.68, 0.34, 0.14, 0.95)],
		["BOYCOTT_HOLD_OUT", "훈련 보이콧", "성공 시 연봉 +25% · 실패 시 징계나 방출", Color(0.72, 0.22, 0.20, 0.95)],
		["INTENTIONAL_BRAWL", "벤치클리어링", "클러치 +4 · 4~10경기 출장정지", Color(0.64, 0.16, 0.28, 0.95)],
		["UMPIRE_PROTEST", "심판 항의", "선구 +2, 클러치 +2 · 2경기 출장정지", Color(0.50, 0.28, 0.58, 0.95)],
		["LEAD_UNION_STRIKE", "파업 주도", "FA 몸값 +18% · 구단 관계 -20", Color(0.24, 0.34, 0.58, 0.95)],
	]
	for ad: Array in actions_def:
		var btn: Button = UiThemeHelper.make_big_button("%s   |   %s" % [ad[1], ad[2]], ad[3] as Color, Vector2(0.0, 76.0), 22)
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_proactive_action.bind(String(ad[0])))
		page.add_child(btn)


func _build_contract_page() -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	_pro_tabs.add_child(page)
	_offseason_lbl = _make_page_label(24)
	_offseason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_offseason_lbl)
	_fa_offers_list = ItemList.new()
	_fa_offers_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fa_offers_list.add_theme_font_size_override("font_size", 24)
	_fa_offers_list.add_theme_constant_override("v_separation", 24)
	page.add_child(_fa_offers_list)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	page.add_child(row)
	_offseason_accept_btn = UiThemeHelper.make_big_button("재계약", Color(0.16, 0.56, 0.40, 0.96), Vector2(0.0, 80.0), 26)
	_offseason_accept_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offseason_accept_btn.pressed.connect(_sign_contract.bind(-1))
	row.add_child(_offseason_accept_btn)
	_fa_sign_btn = UiThemeHelper.make_big_button("선택한 FA 계약", Color(0.72, 0.42, 0.14, 0.96), Vector2(0.0, 80.0), 26)
	_fa_sign_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fa_sign_btn.pressed.connect(func() -> void:
		var sel: PackedInt32Array = _fa_offers_list.get_selected_items()
		if not sel.is_empty():
			_sign_contract(sel[0])
	)
	row.add_child(_fa_sign_btn)


func _sign_contract(offer_idx: int) -> void:
	_mgr.accept_offseason_contract(offer_idx)
	_show_pro_page(PAGE_HOME)
	_refresh_view()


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
	if not GameSession.load_match().is_empty():
		_show_alert("진행 중인 경기", "하던 경기를 먼저 끝내 주세요.")
		return
	var res: Dictionary = _mgr.advance_pro_days(days)
	_refresh_view()
	var ev: Dictionary = res.get("triggered_event", {}) as Dictionary
	if not ev.is_empty():
		_event_dialog.present_event(ev, _mgr.state.league, _mgr.state.season_sim, _mgr.state)
	elif bool(res.get("season_ended", false)):
		_show_pro_page(PAGE_CONTRACT)
		_show_alert("정규시즌 종료!", String(res["reason"]))


func _on_buy_selected_trait() -> void:
	var sel: PackedInt32Array = _spirits_traits_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _spirits_catalog_cache.size():
		return
	var tid: String = String(_spirits_catalog_cache[sel[0]]["id"])
	var res: Dictionary = _mgr.buy_spirits_trait(tid)
	_refresh_view()
	if not bool(res["ok"]):
		_show_alert("특수능력", String(res["reason"]))


func _on_proactive_action(action_id: String) -> void:
	var res: Dictionary = _mgr.trigger_proactive_action(action_id)
	_refresh_view()
	_show_alert(String(res.get("title", "커리어 이슈")), String(res.get("reason", "")))


func _on_career_3d_play() -> void:
	if _mgr.state.stage != CareerState.Stage.PRO_SEASON:
		_show_pro_page(PAGE_CONTRACT)
		return
	var today: Dictionary = _mgr.get_today_match()
	if not bool(today["ok"]):
		return
	GameSession.active_game_dict = today["game"] as Dictionary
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
	GameSession.autosave_career()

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
		var is_off: bool = (st.stage == CareerState.Stage.OFFSEASON)
		_pro_header_lbl.text = "%s  %d" % [p.display_name, int(round(p.overall()))]
		var sub_parts: PackedStringArray = PackedStringArray([
			t2.team_name if t2 != null else "무소속",
			"1군" if p.roster_status == PlayerData.RosterStatus.FIRST_TEAM else "2군",
			st.league.current_date_string(),
			"기력 %d" % st.stamina_energy,
		])
		if st.suspension_games > 0:
			sub_parts.append("출장정지 %d경기" % st.suspension_games)
		_pro_sub_lbl.text = "  ·  ".join(sub_parts)
		var game_card: Button = _home_cards.get_child(0) as Button
		var resuming: bool = not GameSession.load_match().is_empty()
		game_card.text = "계약"
		game_card.disabled = false
		if resuming:
			game_card.text = "경기\n이어하기"
		elif not is_off:
			var today: Dictionary = _mgr.get_today_match()
			game_card.text = "경기\n%s" % today["label"]
			game_card.disabled = not bool(today["ok"])
		(_home_cards.get_child(1) as Button).disabled = is_off or resuming
		(_home_cards.get_child(2) as Button).disabled = is_off or resuming
		_update_radar(_pro_radar, p)
		_sync_pro_form_selector(p)

		if not p.is_pitcher():
			var bl: BattingLine = st.league.get_batting_line(p.player_id)
			_pro_stats_lbl.text = "%d세 · %d년차 · 우승 %d회 · 연봉 %s · 자산 %s\n구단 관계 %d · 잠재력 %d · FA 연차 %d년\nG %d | PA %d | AVG %.3f | OPS %.3f\nHR %d | RBI %d | SB %d | 2군 %dG" % [
				p.age, st.career_season_no, st.championships_won, UiThemeHelper.format_krw_eok(p.annual_salary_krw), UiThemeHelper.format_krw_eok(st.personal_cash_krw),
				st.club_relation, p.potential, p.fa_years_accrued, bl.g, bl.pa, bl.avg(), bl.ops(), bl.hr, bl.rbi, bl.sb, p.futures_games,
			]
		else:
			var pl: PitchingLine = st.league.get_pitching_line(p.player_id)
			_pro_stats_lbl.text = "%d세 · %d년차 · 우승 %d회 · 연봉 %s · 자산 %s\n구단 관계 %d · 잠재력 %d · FA 연차 %d년\nG %d | IP %s | %d승 %d패 %dSV\nERA %.2f | WHIP %.2f | K %d | 2군 %dG" % [
				p.age, st.career_season_no, st.championships_won, UiThemeHelper.format_krw_eok(p.annual_salary_krw), UiThemeHelper.format_krw_eok(st.personal_cash_krw),
				st.club_relation, p.potential, p.fa_years_accrued, pl.g, pl.ip_display(), pl.w, pl.l, pl.sv, pl.era(), pl.whip(), pl.so, p.futures_games,
			]

		_pro_log_list.clear()
		for j: int in range(st.history_log.size() - 1, -1, -1):
			_pro_log_list.add_item(st.history_log[j])

		# 스피리츠 육성 탭 갱신
		if _spirits_status_lbl != null:
			var pts_kr: Dictionary = {"power": "근력", "agility": "민첩", "tech": "기술", "mental": "정신"}
			var pts_parts: PackedStringArray = PackedStringArray()
			for pk: String in pts_kr.keys():
				pts_parts.append("%s %d" % [pts_kr[pk], int(st.spirits_pts.get(pk, 0))])
			_spirits_status_lbl.text = "   ".join(pts_parts)
			_spirits_mission_lbl.text = "미션: %s (+%d)" % [_mgr.get_active_mission_text(), int(st.active_mission.get("reward_pts", 25))]
			_spirits_catalog_cache = CareerManager.get_trait_catalog(p.is_pitcher())
			_spirits_traits_list.clear()
			for tr: Dictionary in _spirits_catalog_cache:
				var owned: bool = st.acquired_traits.has(String(tr["id"]))
				var c: Dictionary = tr["cost"] as Dictionary
				var c_parts: PackedStringArray = PackedStringArray()
				for ck: String in c.keys():
					c_parts.append("%s %d" % [pts_kr[ck], int(c[ck])])
				_spirits_traits_list.add_item("%s%s   |   %s   |   %s" % [
					"완료 · " if owned else "",
					String(tr["name"]),
					String(tr["desc"]).get_slice(" (", 0),
					", ".join(c_parts),
				])

		_offseason_accept_btn.disabled = not is_off
		_fa_sign_btn.disabled = (not is_off) or st.pending_fa_offers.is_empty()
		_fa_offers_list.clear()
		if is_off:
			_offseason_lbl.text = "재계약 제시 %s  ·  FA 제안 %d건" % [
				UiThemeHelper.format_krw_eok(st.pending_salary_offer_krw), st.pending_fa_offers.size(),
			]
			for offer: Dictionary in st.pending_fa_offers:
				_fa_offers_list.add_item("%s %s — 4년 총액 %s" % [
					"[원소속]" if bool(offer["is_origin"]) else "[이적 제안]",
					String(offer["team_name"]),
					UiThemeHelper.format_krw_eok(int(offer["total_4yr_krw"])),
				])
		else:
			_offseason_lbl.text = "시즌이 끝나면 협상이 열립니다."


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
