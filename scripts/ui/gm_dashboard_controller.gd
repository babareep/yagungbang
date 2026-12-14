class_name GmDashboardController
extends Control
## 감독·구단 운영 모드(GM + 매니저) 메인 대시보드 컨트롤러.

var _header_card: PanelContainer = null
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


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(self)
	GameSession.ensure_gm_session()
	_build_ui()
	_bind_and_refresh_all()


func _build_ui() -> void:
	add_child(UiThemeHelper.make_gradient_background())

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_vbox.add_theme_constant_override("separation", 8)
	add_child(root_vbox)
	MobileSafeAreaHelper.apply_safe_margins(root_vbox, 12.0, 12.0, 8.0, 8.0)

	# --- 상단 헤더: 구단 컬러 액센트 바 + 정보 + 경기 개입 버튼 ---
	_header_card = PanelContainer.new()
	_header_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(UiThemeHelper.COL_GOLD))
	root_vbox.add_child(_header_card)

	var h_hbox: HBoxContainer = HBoxContainer.new()
	h_hbox.add_theme_constant_override("separation", 8)
	_header_card.add_child(h_hbox)

	var info_vbox: VBoxContainer = VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 3)
	h_hbox.add_child(info_vbox)

	_team_title_label = Label.new()
	_team_title_label.text = "서울 썬더스 GM 대시보드"
	_team_title_label.add_theme_font_size_override("font_size", 18)
	_team_title_label.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
	info_vbox.add_child(_team_title_label)

	var sub_row: HBoxContainer = HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 12)
	info_vbox.add_child(sub_row)

	_date_record_label = Label.new()
	_date_record_label.add_theme_font_size_override("font_size", 13)
	sub_row.add_child(_date_record_label)

	_cash_label = Label.new()
	_cash_label.add_theme_font_size_override("font_size", 13)
	_cash_label.add_theme_color_override("font_color", UiThemeHelper.COL_EMERALD)
	sub_row.add_child(_cash_label)

	# 경기 개입 버튼군
	var play3d_btn: Button = UiThemeHelper.make_button("⚾ 3D 직접 플레이", Color(0.74, 0.20, 0.20, 0.96), Vector2(128.0, 42.0))
	play3d_btn.pressed.connect(_on_play_3d_pressed)
	h_hbox.add_child(play3d_btn)

	var live_btn: Button = UiThemeHelper.make_button("작전 관전", Color(0.66, 0.42, 0.14, 0.96), Vector2(88.0, 42.0))
	live_btn.pressed.connect(_on_live_manage_pressed)
	h_hbox.add_child(live_btn)

	var sim1_btn: Button = UiThemeHelper.make_button("1일", Color(0.14, 0.50, 0.36, 0.96), Vector2(56.0, 42.0))
	sim1_btn.pressed.connect(func() -> void: _advance_days(1))
	h_hbox.add_child(sim1_btn)

	var sim7_btn: Button = UiThemeHelper.make_button("7일", Color(0.15, 0.42, 0.72, 0.96), Vector2(56.0, 42.0))
	sim7_btn.pressed.connect(func() -> void: _advance_days(7))
	h_hbox.add_child(sim7_btn)

	var sim30_btn: Button = UiThemeHelper.make_button("30일", Color(0.22, 0.32, 0.62, 0.96), Vector2(62.0, 42.0))
	sim30_btn.pressed.connect(func() -> void: _advance_days(30))
	h_hbox.add_child(sim30_btn)

	var save_btn: Button = UiThemeHelper.make_button("저장/로드", Color(0.26, 0.36, 0.50, 0.96), Vector2(82.0, 42.0))
	save_btn.pressed.connect(func() -> void: _save_dialog.open_for_context("GM"))
	h_hbox.add_child(save_btn)

	var lobby_btn: Button = UiThemeHelper.make_button("로비", Color(0.22, 0.26, 0.35, 0.96), Vector2(58.0, 42.0))
	lobby_btn.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn"))
	h_hbox.add_child(lobby_btn)

	# --- 메인 탭 컨테이너 ---
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(_tabs)

	_build_home_tab()

	_lineup_panel = LineupRotationPanel.new()
	_lineup_panel.name = "라인업 & 로테이션"
	_lineup_panel.lineup_changed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_lineup_panel)

	_roster_panel = RosterSwapPanel.new()
	_roster_panel.name = "1·2군 로스터 & 스왑"
	_roster_panel.roster_changed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_roster_panel)

	_foreign_panel = ForeignManagerPanel.new()
	_foreign_panel.name = "외국인 3+1 & 아시아쿼터"
	_foreign_panel.foreign_roster_changed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_foreign_panel)

	_saber_panel = SabermetricsPanel.new()
	_saber_panel.name = "세이버메트릭스 기록실"
	_tabs.add_child(_saber_panel)

	_front_office_panel = FrontOfficePanel.new()
	_front_office_panel.name = "트레이드 / FA / 드래프트 / 재정"
	_front_office_panel.market_action_completed.connect(func(msg: String) -> void:
		GameSession.season_sim.news_log.append(msg)
		_refresh_all()
	)
	_tabs.add_child(_front_office_panel)

	_postseason_panel = PostseasonPanel.new()
	_postseason_panel.name = "포스트시즌 & 시상식"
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
	home_vbox.name = "구단 홈 & 순위표"
	home_vbox.add_theme_constant_override("separation", 8)
	_tabs.add_child(home_vbox)

	_today_card = PanelContainer.new()
	_today_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(UiThemeHelper.COL_CYAN))
	home_vbox.add_child(_today_card)
	_today_game_label = Label.new()
	_today_game_label.add_theme_font_size_override("font_size", 14)
	_today_card.add_child(_today_game_label)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 10)
	home_vbox.add_child(split)

	var left_p: PanelContainer = PanelContainer.new()
	left_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_p.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	split.add_child(left_p)
	var lv: VBoxContainer = VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left_p.add_child(lv)
	lv.add_child(UiThemeHelper.make_section_title("KBO 10개 구단 정규시즌 순위표 (144경기)"))
	lv.add_child(UiThemeHelper.make_table_header("순위  구단명            경기    승    패    무    승률     게임차"))
	_standings_list = ItemList.new()
	_standings_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_standings_list.add_theme_font_size_override("font_size", 14)
	lv.add_child(_standings_list)

	var right_p: PanelContainer = PanelContainer.new()
	right_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_p.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	split.add_child(right_p)
	var rv: VBoxContainer = VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right_p.add_child(rv)
	rv.add_child(UiThemeHelper.make_section_title("구단 뉴스 · 부상 · 2군 성장 · 외국인 리스크"))
	rv.add_child(UiThemeHelper.make_table_header("최신 순 구단 활동 및 리그 리포트"))
	_news_list = ItemList.new()
	_news_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_news_list.add_theme_font_size_override("font_size", 13)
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
	_team_title_label.text = "%s 감독·구단 운영 대시보드  [현재 %d위]" % [team.team_name if team != null else "", my_rank]
	_date_record_label.text = "%s | %d승 %d패 %d무 | 진행 %d/144경기" % [
		lg.current_date_string(),
		team.wins if team != null else 0,
		team.losses if team != null else 0,
		team.draws if team != null else 0,
		lg.team_games_played(lg.user_team_id),
	]
	var streak_str: String = ""
	if team != null and team.streak != 0:
		streak_str = " | %d연승" % team.streak if team.streak > 0 else " | %d연패" % absi(team.streak)
	_cash_label.text = "현금 %s | 연봉 %s | 팬 여론 %d/100%s" % [
		UiThemeHelper.format_krw_eok(int(fin.get("cash_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("total_payroll_krw", 0))),
		team.public_opinion if team != null else 50,
		streak_str,
	]

	var today_g: Dictionary = GameSession.get_today_user_game()
	if GameSession.season_sim.is_season_over():
		_today_game_label.text = "정규시즌 144경기가 모두 종료되었습니다! [포스트시즌 & 시상식] 탭에서 가을야구를 진행하세요."
	elif today_g.is_empty():
		_today_game_label.text = "오늘(%s)은 휴식일(월요일)입니다. 로스터·외국인·프런트 오피스를 정비한 뒤 '1일 시뮬'을 누르세요." % lg.current_date_string()
	else:
		var away_t: TeamData = lg.get_team(String(today_g["away"]))
		var home_t: TeamData = lg.get_team(String(today_g["home"]))
		_today_game_label.text = "오늘의 경기: %s (원정) vs %s (홈)  —  [3D 직접 플레이] / [작전 관전] / [1일 시뮬] 중 개입 방식을 선택하세요." % [
			away_t.team_name if away_t != null else "",
			home_t.team_name if home_t != null else "",
		]

	_standings_list.clear()
	for i: int in range(standings.size()):
		var r: Dictionary = standings[i]
		var mark: String = "★ " if String(r["team_id"]) == lg.user_team_id else "   "
		_standings_list.add_item("%s%2d위 %-10s | %3d경기 %3d승 %3d패 %2d무 | 승률 %.3f | 게임차 %.1f" % [
			mark, i + 1, String(r["team_name"]), int(r["g"]), int(r["w"]), int(r["l"]), int(r["d"]), float(r["pct"]), float(r["gb"]),
		])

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
