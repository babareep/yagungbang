class_name GmDashboardController
extends Control
## 감독·구단 운영 모드(GM + 매니저) 메인 대시보드 컨트롤러.

var _header_card: PanelContainer = null
var _team_emblem: PanelContainer = null
var _team_emblem_label: Label = null
var _team_title_label: Label = null
var _date_record_label: Label = null
var _cash_label: Label = null
var _today_card: PanelContainer = null
var _today_game_label: Label = null
var _standings_list: ItemList = null
var _news_list: ItemList = null

var _tabs: TabContainer = null
var _lineup_panel: LineupRotationPanel = null
var _roster_panel: RosterSwapPanel = null
var _foreign_panel: ForeignManagerPanel = null
var _saber_panel: SabermetricsPanel = null
var _front_office_panel: FrontOfficePanel = null
var _postseason_panel: PostseasonPanel = null
var _live_dialog: LiveManageDialog = null
var _event_dialog: EventPopupDialog = null
var _save_dialog: SaveLoadDialog = null
var _event_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _root_vbox: VBoxContainer = null
var _header_box: BoxContainer = null
var _action_flow: HFlowContainer = null
var _home_split: BoxContainer = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(self)
	GameSession.ensure_gm_session()
	_build_ui()
	_bind_and_refresh_all()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	# 첫 프레임에 탭과 버튼의 최소 높이가 결정된 뒤 안전 영역을 다시 맞춘다.
	get_tree().process_frame.connect(_apply_responsive_layout, CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func _build_ui() -> void:
	add_child(UiThemeHelper.make_gradient_background())

	_root_vbox = VBoxContainer.new()
	_root_vbox.add_theme_constant_override("separation", 8)
	add_child(_root_vbox)
	_root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MobileSafeAreaHelper.apply_safe_margins(_root_vbox, 12.0, 12.0, 8.0, 8.0)

	# --- 상단 헤더: 구단 컬러 액센트 바 + 정보 + 경기 개입 버튼 ---
	_header_card = PanelContainer.new()
	UiThemeHelper.montage(_header_card,1,0.18,5)
	_header_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(UiThemeHelper.COL_GOLD))
	_root_vbox.add_child(_header_card)

	_header_box = BoxContainer.new()
	_header_box.add_theme_constant_override("separation", 10)
	_header_card.add_child(_header_box)

	var brand_row: HBoxContainer = HBoxContainer.new()
	brand_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand_row.add_theme_constant_override("separation", 10)
	_header_box.add_child(brand_row)

	# 구단 색 동그라미 (A안 "최근 플레이" 카드와 같은 모양)
	_team_emblem = PanelContainer.new()
	_team_emblem.custom_minimum_size = Vector2(60.0, 60.0)
	_team_emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_team_emblem_label = Label.new()
	_team_emblem_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_team_emblem_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_team_emblem_label.add_theme_font_override("font", GameConfig.display_font)
	_team_emblem_label.add_theme_font_size_override("font_size", 20)
	_team_emblem.add_child(_team_emblem_label)
	brand_row.add_child(_team_emblem)

	var info_vbox: VBoxContainer = VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	info_vbox.add_theme_constant_override("separation", 2)
	brand_row.add_child(info_vbox)

	# 글이 길어도 버튼을 화면 밖으로 밀지 않게 넘치면 … 으로 줄인다
	_team_title_label = Label.new()
	_team_title_label.text = "서울 썬더스"
	_team_title_label.add_theme_font_override("font", GameConfig.display_font)
	_team_title_label.add_theme_font_size_override("font_size", 30)
	_team_title_label.add_theme_color_override("font_color", Color.WHITE)
	_team_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_vbox.add_child(_team_title_label)

	_date_record_label = Label.new()
	_date_record_label.add_theme_font_size_override("font_size", 22)
	_date_record_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_vbox.add_child(_date_record_label)

	_cash_label = Label.new()
	_cash_label.add_theme_font_size_override("font_size", 20)
	_cash_label.add_theme_color_override("font_color", UiThemeHelper.COL_EMERALD)
	_cash_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_vbox.add_child(_cash_label)

	_action_flow = HFlowContainer.new()
	_action_flow.alignment = FlowContainer.ALIGNMENT_END
	_action_flow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_action_flow.add_theme_constant_override("h_separation", 8)
	_action_flow.add_theme_constant_override("v_separation", 6)
	_header_box.add_child(_action_flow)

	# 경기 개입 버튼군 (높이 64 이상)
	var play3d_btn: Button = UiThemeHelper.make_button("직접 플레이", UiThemeHelper.COBALT, Vector2(120.0, 64.0))
	play3d_btn.pressed.connect(_on_play_3d_pressed)
	_action_flow.add_child(play3d_btn)

	var live_btn: Button = UiThemeHelper.make_button("작전 관전", UiThemeHelper.B_CARD, Vector2(104.0, 64.0))
	live_btn.pressed.connect(_on_live_manage_pressed)
	_action_flow.add_child(live_btn)

	var sim1_btn: Button = UiThemeHelper.make_button("1일", UiThemeHelper.COL_GM, Vector2(72.0, 64.0))
	sim1_btn.pressed.connect(func() -> void: _advance_days(1))
	_action_flow.add_child(sim1_btn)

	var sim7_btn: Button = UiThemeHelper.make_button("7일", Color(0.15, 0.42, 0.72, 0.96), Vector2(72.0, 64.0))
	sim7_btn.pressed.connect(func() -> void: _advance_days(7))
	_action_flow.add_child(sim7_btn)

	var sim30_btn: Button = UiThemeHelper.make_button("30일", Color(0.22, 0.32, 0.62, 0.96), Vector2(72.0, 64.0))
	sim30_btn.pressed.connect(func() -> void: _advance_days(30))
	_action_flow.add_child(sim30_btn)

	var save_btn: Button = UiThemeHelper.make_button("저장", Color(0.26, 0.36, 0.50, 0.96), Vector2(80.0, 64.0))
	save_btn.pressed.connect(func() -> void: _save_dialog.save_or_choose("GM"))
	_action_flow.add_child(save_btn)

	var lobby_btn: Button = UiThemeHelper.make_button("로비", Color(0.22, 0.26, 0.35, 0.96), Vector2(80.0, 64.0))
	lobby_btn.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn"))
	_action_flow.add_child(lobby_btn)
	for button: Button in _action_flow.get_children():
		button.add_theme_font_size_override("font_size", 20)

	# --- 메인 탭 컨테이너 ---
	_tabs = TabContainer.new()
	_tabs.add_theme_font_size_override("font_size", 20)
	_tabs.get_tab_bar().custom_minimum_size.y = 64
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_child(_tabs)

	_build_home_tab()

	_lineup_panel = LineupRotationPanel.new()
	_lineup_panel.name = "라인업"
	_lineup_panel.lineup_changed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_lineup_panel)

	_roster_panel = RosterSwapPanel.new()
	_roster_panel.name = "1·2군"
	_roster_panel.roster_changed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_roster_panel)

	_foreign_panel = ForeignManagerPanel.new()
	_foreign_panel.name = "외국인"
	_foreign_panel.foreign_roster_changed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_foreign_panel)

	_saber_panel = SabermetricsPanel.new()
	_saber_panel.name = "기록실"
	_tabs.add_child(_saber_panel)

	_front_office_panel = FrontOfficePanel.new()
	_front_office_panel.name = "프런트"
	_front_office_panel.market_action_completed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_front_office_panel)

	_postseason_panel = PostseasonPanel.new()
	_postseason_panel.name = "포스트시즌"
	UiThemeHelper.montage(_postseason_panel,2,0.12,6)
	_postseason_panel.season_rolled_over.connect(func(_next_yr: int) -> void:
		_bind_and_refresh_all()
	)
	_tabs.add_child(_postseason_panel)

	_live_dialog = LiveManageDialog.new()
	_live_dialog.match_finished.connect(func(summary: String) -> void:
		GameSession.season_sim.news_log.append(summary)
		_refresh_all()
	)
	add_child(_live_dialog)

	_event_rng.randomize()
	_event_dialog = EventPopupDialog.new()
	_event_dialog.choice_resolved.connect(func(_eid: String, summary: String) -> void:
		GameSession.season_sim.news_log.append("[시나리오] " + summary)
		_refresh_all()
	)
	add_child(_event_dialog)

	_save_dialog = SaveLoadDialog.new()
	_save_dialog.slot_loaded.connect(func(mode: String) -> void:
		if mode == "CAREER":
			get_tree().change_scene_to_file("res://scenes/ui/career_dashboard_scene.tscn")
		else:
			_bind_and_refresh_all()
	)
	add_child(_save_dialog)


func _build_home_tab() -> void:
	var home_vbox: VBoxContainer = VBoxContainer.new()
	home_vbox.name = "홈"
	home_vbox.add_theme_constant_override("separation", 12)
	_tabs.add_child(home_vbox)

	_today_card = PanelContainer.new()
	UiThemeHelper.montage(_today_card,2,0.19,5)
	_today_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(UiThemeHelper.COL_CYAN))
	home_vbox.add_child(_today_card)
	_today_game_label = Label.new()
	_today_game_label.add_theme_font_size_override("font_size", 20)
	_today_game_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_today_card.add_child(_today_game_label)

	_home_split = BoxContainer.new()
	_home_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_home_split.add_theme_constant_override("separation", 12)
	home_vbox.add_child(_home_split)

	var left_p: PanelContainer = PanelContainer.new()
	left_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_p.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	_home_split.add_child(left_p)
	var lv: VBoxContainer = VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	left_p.add_child(lv)
	lv.add_child(UiThemeHelper.make_section_title("정규시즌 순위"))
	lv.add_child(UiThemeHelper.make_table_header("순위   구단            승-패-무       승률     게임차"))
	_standings_list = ItemList.new()
	_standings_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_standings_list.add_theme_font_size_override("font_size", 20)
	lv.add_child(_standings_list)

	var right_p: PanelContainer = PanelContainer.new()
	right_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_p.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	_home_split.add_child(right_p)
	var rv: VBoxContainer = VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right_p.add_child(rv)
	rv.add_child(UiThemeHelper.make_section_title("구단 소식"))
	rv.add_child(UiThemeHelper.make_table_header("최신 순"))
	_news_list = ItemList.new()
	_news_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_news_list.add_theme_font_size_override("font_size", 20)
	rv.add_child(_news_list)


func _bind_and_refresh_all() -> void:
	_lineup_panel.bind_session(GameSession.league, GameSession.season_sim)
	_roster_panel.bind_session(GameSession.league, GameSession.season_sim)
	_foreign_panel.bind_session(GameSession.league, GameSession.season_sim)
	_saber_panel.bind_session(GameSession.league)
	_front_office_panel.bind_session(GameSession.league, GameSession.season_sim)
	_postseason_panel.bind_session(GameSession.league, GameSession.season_sim)
	_refresh_all()


func _refresh_all() -> void:
	GameSession.autosave_gm()
	var lg: LeagueState = GameSession.league
	var team: TeamData = lg.get_team(lg.user_team_id)
	var fin: Dictionary = FuturesAndFinanceManager.recalculate_team_finances(lg, lg.user_team_id)

	var standings: Array[Dictionary] = lg.get_standings()
	var my_rank: int = 1
	for i: int in range(standings.size()):
		if String(standings[i]["team_id"]) == lg.user_team_id:
			my_rank = i + 1
			break

	if team != null:
		_header_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(team.primary_color.lightened(0.25)))
		var em: StyleBoxFlat = StyleBoxFlat.new()
		em.bg_color = team.primary_color
		em.border_color = team.secondary_color
		em.set_border_width_all(3)
		em.set_corner_radius_all(30)
		_team_emblem.add_theme_stylebox_override("panel", em)
		_team_emblem_label.text = team.team_id
		_team_emblem_label.add_theme_color_override("font_color", UiThemeHelper.COL_INK if team.primary_color.get_luminance() > 0.45 else Color.WHITE)
	_team_title_label.text = "%s · %d위" % [team.team_name if team != null else "", my_rank]
	_date_record_label.text = "%s · %d승 %d패 %d무 · %d/144경기" % [
		lg.current_date_string(),
		team.wins if team != null else 0,
		team.losses if team != null else 0,
		team.draws if team != null else 0,
		lg.team_games_played(lg.user_team_id),
	]
	var streak_str: String = ""
	if team != null and team.streak != 0:
		streak_str = " · %d연승" % team.streak if team.streak > 0 else " · %d연패" % absi(team.streak)
	_cash_label.text = "현금 %s · 연봉 %s · 팬 여론 %d%s" % [
		UiThemeHelper.format_krw_eok(int(fin.get("cash_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("total_payroll_krw", 0))),
		team.public_opinion if team != null else 50,
		streak_str,
	]

	var today_g: Dictionary = GameSession.get_today_user_game()
	if GameSession.season_sim.is_season_over():
		_today_game_label.text = "정규시즌이 끝났어요. [포스트시즌] 탭에서 가을야구를 시작하세요."
	elif today_g.is_empty():
		_today_game_label.text = "오늘(%s)은 쉬는 날이에요. 선수단을 정비하고 '1일'을 눌러 넘기세요." % lg.current_date_string()
	else:
		var away_t: TeamData = lg.get_team(String(today_g["away"]))
		var home_t: TeamData = lg.get_team(String(today_g["home"]))
		_today_game_label.text = "오늘 경기  %s (원정) vs %s (홈)" % [
			away_t.team_name if away_t != null else "",
			home_t.team_name if home_t != null else "",
		]

	_standings_list.clear()
	for i: int in range(standings.size()):
		var r: Dictionary = standings[i]
		var mine: bool = String(r["team_id"]) == lg.user_team_id
		var idx: int = _standings_list.add_item("%s%2d   %-8s   %d-%d-%d   %.3f   %.1f" % [
			"★ " if mine else "   ", i + 1, String(r["team_name"]), int(r["w"]), int(r["l"]), int(r["d"]), float(r["pct"]), float(r["gb"]),
		])
		if mine:
			_standings_list.set_item_custom_fg_color(idx, UiThemeHelper.COL_GOLD)

	_news_list.clear()
	var logs: Array[String] = GameSession.season_sim.news_log
	var start_idx: int = maxi(0, logs.size() - 40)
	for j: int in range(logs.size() - 1, start_idx - 1, -1):
		_news_list.add_item(logs[j])

	_lineup_panel.refresh()
	_roster_panel.refresh()
	_foreign_panel.refresh()
	_saber_panel.refresh()
	_front_office_panel.refresh()
	_postseason_panel.refresh()


func _advance_days(days: int) -> void:
	GameSession.season_sim.simulate_days(days)
	_refresh_all()
	# 시뮬 진행 시 일정 확률로 GM 돌발 시나리오 팝업 (외국인 리스크 / 노사 파업 / 실책 등)
	if not GameSession.season_sim.is_season_over() and _event_rng.randf() < clampf(float(days) * 0.08, 0.08, 0.55):
		var ev: Dictionary = GameSession.gm_event_engine.pick_random_event("GM")
		if not ev.is_empty():
			_event_dialog.present_event(ev, GameSession.league, GameSession.season_sim, null)


func _on_live_manage_pressed() -> void:
	var today_g: Dictionary = GameSession.get_today_user_game()
	if today_g.is_empty():
		_advance_days(1)
		return
	_live_dialog.start_live_game(GameSession.league, GameSession.season_sim, today_g)


func _on_play_3d_pressed() -> void:
	GameSession.active_game_dict = GameSession.get_today_user_game()
	GameSession.return_scene_path = "res://scenes/ui/gm_dashboard_scene.tscn"
	get_tree().change_scene_to_file("res://scenes/match3d/match_3d_scene.tscn")


func _apply_responsive_layout() -> void:
	if not is_inside_tree():
		return
	var compact: bool = ResponsiveLayout.is_compact(self)
	var portrait_mode: bool = ResponsiveLayout.is_portrait(self)
	if _root_vbox != null:
		_root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		MobileSafeAreaHelper.apply_safe_margins(_root_vbox, 12.0, 12.0, 8.0, 8.0)
	if _header_box != null:
		_header_box.vertical = compact
	if _action_flow != null:
		_action_flow.alignment = FlowContainer.ALIGNMENT_BEGIN if compact else FlowContainer.ALIGNMENT_END
		_action_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_action_flow.custom_minimum_size.x = 0 if compact else 675
		_action_flow.size_flags_stretch_ratio = 1.15
	if _home_split != null:
		_home_split.vertical = portrait_mode
