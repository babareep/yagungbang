class_name GmDashboardController
extends Control

const ClubOps = preload("res://scripts/sim/gm_operations.gd")
## 감독·구단 운영 모드(GM + 매니저) 메인 대시보드 컨트롤러.

var _header_card: PanelContainer = null
var _team_emblem: PanelContainer = null
var _team_emblem_label: Label = null
var _team_title_label: Label = null
var _date_record_label: Label = null
var _cash_label: Label = null
var _today_card: PanelContainer = null
var _today_game_label: Label = null
var _standings_list: Tree = null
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
	var sim := GameSession.season_sim
	if sim.postseason_mgr.champion_team_id!="": _postseason_panel.celebrate.call_deferred()
	if not sim.paused_game.is_empty():
		var saved := sim.paused_game
		var fall := bool(saved.game.get("fall",false))
		_live_dialog.start_live_game.call_deferred(sim.autumn if fall else sim.league,sim,saved.game if fall else GameSession.get_today_user_game(),saved.key)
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

	_buttons()
	for button: Button in _action_flow.get_children():
		button.add_theme_font_size_override("font_size", 20)

	# --- 메인 탭 컨테이너 ---
	_tabs = TabContainer.new()
	_tabs.tabs_visible = false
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
		_page(0)
		_winter.call_deferred()
	)
	_tabs.add_child(_postseason_panel)
	_postseason_panel.manage_fall.connect(func(game: Dictionary) -> void:
		_live_dialog.start_live_game(GameSession.season_sim.autumn,GameSession.season_sim,game,false))

	_live_dialog = LiveManageDialog.new()
	_live_dialog.match_finished.connect(func(summary: String) -> void:
		GameSession.season_sim.news_log.append(summary)
		_refresh_all()
	)
	_live_dialog.visibility_changed.connect(func() -> void:
		if not _live_dialog.visible and not GameSession.live_match:
			_after_game.call_deferred())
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

	var shortcuts := HBoxContainer.new()
	shortcuts.add_theme_constant_override("separation",14)
	home_vbox.add_child(shortcuts)
	for item in [["오늘 경기",_game_menu],["라인업",_page.bind(1)],["다음 날",_advance_days.bind(1)]]:
		var btn := UiThemeHelper.make_button(item[0],UiThemeHelper.COBALT if shortcuts.get_child_count()==0 else UiThemeHelper.B_CARD, Vector2(0,76))
		btn.add_theme_font_size_override("font_size",25)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(item[1])
		shortcuts.add_child(btn)
		if shortcuts.get_child_count()==1: _play = btn
		if shortcuts.get_child_count()==3: _next = btn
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
	_standings_list = Tree.new()
	_standings_list.columns = 5
	_standings_list.hide_root = true
	_standings_list.column_titles_visible = true
	_standings_list.select_mode = Tree.SELECT_ROW
	_standings_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_standings_list.add_theme_font_size_override("font_size", 20)
	_standings_list.add_theme_font_size_override("title_button_font_size", 20)
	_standings_list.add_theme_constant_override("v_separation", 4)
	for col: Array in [[0, "순위", 60], [1, "구단", 190], [2, "승-패-무", 120], [3, "승률", 80], [4, "차", 60]]:
		_standings_list.set_column_title(col[0], col[1])
		_standings_list.set_column_custom_minimum_width(col[0], col[2])
		_standings_list.set_column_expand(col[0], col[0] == 1)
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
	var winter: bool=lg.gm_strategy.get("winter",false)
	UiIcons.set_text(_play,"스토브리그" if winter else "오늘 경기")
	_play.disabled = today_g.is_empty() and not winter
	_next.disabled = winter or GameSession.season_sim.is_season_over()
	if winter:
		_today_game_label.text="스토브리그 · 선수 계약과 캠프를 마치면 정규시즌을 시작하세요."
	elif GameSession.season_sim.is_season_over():
		_today_game_label.text = "정규시즌이 끝났어요. 리그 정보의 포스트시즌에서 가을야구를 시작하세요."
	elif today_g.is_empty():
		_today_game_label.text = "오늘(%s)은 쉬는 날이에요. 선수단을 정비하고 '다음 날'을 눌러 넘기세요." % lg.current_date_string()
	else:
		var away_t: TeamData = lg.get_team(String(today_g["away"]))
		var home_t: TeamData = lg.get_team(String(today_g["home"]))
		_today_game_label.text = "오늘 경기  %s (원정) vs %s (홈)" % [
			away_t.team_name if away_t != null else "",
			home_t.team_name if home_t != null else "",
		]

	_standings_list.clear()
	_standings_list.create_item()
	for i: int in range(standings.size()):
		var r: Dictionary = standings[i]
		var mine: bool = String(r["team_id"]) == lg.user_team_id
		var row: TreeItem = _standings_list.create_item()
		var cells: Array[String] = [str(i + 1), String(r["team_name"]), "%d-%d-%d" % [int(r["w"]), int(r["l"]), int(r["d"])], "%.3f" % float(r["pct"]), "%.1f" % float(r["gb"])]
		for c: int in cells.size():
			row.set_text(c, cells[c])
			if mine:
				row.set_custom_color(c, UiThemeHelper.COL_GOLD)

	_news_list.clear()
	if not lg.gm_strategy.get("feed",[]).is_empty(): _news_list.add_item(lg.gm_strategy.feed[0])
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
	if lg.gm_strategy.has("injury") and not _live_dialog.visible: _recommend.call_deferred()

func _after_game() -> void:
	if not is_inside_tree(): return
	if GameSession.league.gm_strategy.has("injury"): _recommend()
	_postseason_panel.celebrate()

func _advance_days(days: int) -> void:
	if GameSession.league.gm_strategy.get("winter",false):
		_winter()
		return
	var now := Time.get_ticks_msec()
	if GameSession.live_match or now-_last_day_input < 400 or GameSession.season_sim.is_season_over(): return
	_last_day_input = now
	_advance_until(days)
	_last_day_input = Time.get_ticks_msec()
	_refresh_all()
	# 시뮬 진행 시 일정 확률로 GM 돌발 시나리오 팝업 (외국인 리스크 / 노사 파업 / 실책 등)
	if not GameSession.league.gm_strategy.has("injury") and not GameSession.season_sim.is_season_over() and _event_rng.randf() < clampf(float(days) * 0.08, 0.08, 0.55):
		var ev: Dictionary = GameSession.gm_event_engine.pick_random_event("GM")
		if not ev.is_empty():
			_event_dialog.present_event(ev, GameSession.league, GameSession.season_sim, null)


func _on_live_manage_pressed(key_only := true) -> void:
	var today_g: Dictionary = GameSession.get_today_user_game()
	if today_g.is_empty():
		return
	var mode:=int(GameSession.league.gm_strategy.get("interrupt",1))
	if key_only and mode==0:
		_advance_days(1)
		return
	_live_dialog.start_live_game(GameSession.league,GameSession.season_sim,today_g,key_only and mode!=3)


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

var _play: Button
var _next: Button
var _sheet: AcceptDialog
var _last_day_input := -1000

func _pick(title: String, entries: Array) -> void:
	if is_instance_valid(_sheet): _sheet.hide()
	var dlg := AcceptDialog.new()
	_sheet = dlg
	dlg.title = title
	dlg.ok_button_text = "닫기"
	dlg.get_ok_button().custom_minimum_size = Vector2(170,56)
	dlg.get_ok_button().add_theme_font_size_override("font_size",22)
	add_child(dlg)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",14)
	grid.add_theme_constant_override("v_separation",14)
	dlg.add_child(grid)
	for item: Array in entries:
		var b := UiThemeHelper.make_button(item[0],UiThemeHelper.COBALT if grid.get_child_count()%2==0 else UiThemeHelper.B_CARD,Vector2(290,80))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size",23)
		var fn: Callable = item[1]
		b.pressed.connect(func() -> void:
			dlg.hide()
			fn.call())
		grid.add_child(b)
	dlg.popup_centered_clamped(Vector2i(780,130+106*ceili(entries.size()/2.0)),0.94)

func _page(i: int) -> void:
	_tabs.current_tab = i
	if i==1: _lineup_panel.refresh()

func _game_menu() -> void:
	if GameSession.league.gm_strategy.get("winter",false):
		_winter()
		return
	if GameSession.get_today_user_game().is_empty(): return
	var lg := GameSession.league
	var game := GameSession.get_today_user_game()
	var other: String = game.home if game.away==lg.user_team_id else game.away
	var arm := LineupBuilder.pick_starting_pitcher(lg,other,RosterRules.get_active_roster(lg,other),false)
	var weather := GameSimulator.park_conditions(game.home,lg.current_day,lg.season_year)
	var heading := "오늘 경기"
	if arm:
		heading = "예상 선발  %s  ·  %s  ·  구위 %d  제구 %d" % [arm.display_name,"좌투" if arm.throws==PlayerData.Handedness.LEFT else "우투",arm.stuff,arm.control]
	_pick(heading+"   ·   "+weather.label, [["직접 플레이",_on_play_3d_pressed],["감독 경기",_on_live_manage_pressed.bind(false)],["개입 설정",_interrupt],["주요 장면",_on_live_manage_pressed.bind(true)],["빠른 경기",_advance_days.bind(1)],["감독 전략",_strategy],["선발 · 타순",_page.bind(1)],["상대 분석",_scout]])

func _season_menu() -> void:
	_pick("시즌 진행", [["7일 진행",_advance_days.bind(7)],["30일 진행",_advance_days.bind(30)],["감독 전략",_strategy],["조작 설정",_controls],["저장",_save_dialog.save_or_choose.bind("GM")],["로비",_lobby]])

func _lobby() -> void:
	GameSession.autosave_gm()
	get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn")

func _buttons() -> void:
	for entry in [["홈",_page.bind(0)],["선수단",func() -> void: _pick("선수단",[["라인업 · 투수",_page.bind(1)],["1·2군",_page.bind(2)],["선수 면담",_talk],["부상 · 재활",_medical],["코칭스태프",_staffing],["감독 전략",_strategy],["등판 · 휴식",_staff],["2군 육성",_prospects]])],["구단 운영",func() -> void: _pick("구단 운영",[["프런트",_page.bind(5)],["거래 시장",_market_board],["외국인 선수",_page.bind(3)],["시설 투자",_facilities],["관중 · 스폰서",_business],["감독 계약",_career]])],["리그 정보",func() -> void: _pick("리그 정보",[["순위 · 소식",_page.bind(0)],["기록실",_page.bind(4)],["포스트시즌",_page.bind(6)],["경기 일정",_schedule],["리그 역사",_history],["가을 기록",_autumn_stats],["감독 복기",_review_calls],["리그 뉴스",_headlines]])],["시즌 진행",_season_menu]]:
		var btn := UiThemeHelper.make_button(entry[0],UiThemeHelper.COBALT if entry[0]=="홈" else UiThemeHelper.B_CARD,Vector2(112,66))
		btn.pressed.connect(entry[1])
		_action_flow.add_child(btn)

func _schedule() -> void:
	var lg := GameSession.league
	var dlg := AcceptDialog.new()
	dlg.title = "우리 팀 경기 일정"
	dlg.ok_button_text = "닫기"
	dlg.get_ok_button().custom_minimum_size = Vector2(180,56)
	add_child(dlg)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	var list := ItemList.new()
	list.add_theme_font_size_override("font_size",22)
	list.add_theme_constant_override("v_separation",20)
	list.get_v_scroll_bar().custom_minimum_size.x = 34
	dlg.add_child(list)
	var selected := -1
	for game in lg.schedule:
		if lg.user_team_id not in [game.home,game.away]: continue
		var result := "%d : %d"%[game.away_runs,game.home_runs] if game.played else "예정"
		var i := list.add_item("%s     %s     %s     %s"%[KboCalendar.format_date(lg.season_year,game.day),lg.get_team(game.away).team_name,result,lg.get_team(game.home).team_name])
		list.set_item_metadata(i,game)
		if game.day>=lg.current_day and selected<0: selected=i
	list.item_selected.connect(func(i: int) -> void:
		var game: Dictionary = list.get_item_metadata(i)
		if game.has("detail"): _details(dlg,game))
	dlg.popup_centered_clamped(Vector2i(900,580),0.94)
	if selected>=0:
		list.select(selected)
		list.ensure_current_is_visible.call_deferred()

func _details(parent: Window, game: Dictionary) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "시범경기 · 정규 기록 미반영" if game.get("trial",false) else "이닝별 기록"
	dlg.ok_button_text="닫기"
	if parent==get_window(): add_child(dlg)
	else: parent.add_child(dlg)
	dlg.get_ok_button().custom_minimum_size=Vector2(180,60)
	dlg.get_ok_button().add_theme_font_size_override("font_size",22)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	var lg := GameSession.league
	var data := game.merged(game.detail)
	var scroll := ScrollContainer.new()
	scroll.get_v_scroll_bar().custom_minimum_size.x=32
	dlg.add_child(scroll)
	var col := VBoxContainer.new()
	scroll.add_child(col)
	col.add_child(MobileHudOverlay.build_box_score(data,lg.get_team(game.away).short_name,lg.get_team(game.home).short_name))
	if game.has("gate"): col.add_child(UiThemeHelper.make_b_label("관중 %d명   ·   좌석 %d석"%[game.gate.count,game.gate.capacity],21,Color.WHITE))
	for text in data.get("records",[]): col.add_child(UiThemeHelper.make_b_label("★ "+text,23,Color.GOLD))
	for line in data.get("calls",[]): col.add_child(UiThemeHelper.make_b_label(line,21,Color.WHITE))
	if not data.get("highlights",[]).is_empty():
		col.add_child(UiThemeHelper.make_section_title("경기 하이라이트"))
		for event in data.highlights:
			col.add_child(UiThemeHelper.make_b_label(event.text,21,Color.WHITE))
	for side in ["away","home"]:
		var team_id: String = game[side]
		var rows: Dictionary = data.get("chart",{}).get(team_id,{})
		if rows.is_empty(): continue
		col.add_child(UiThemeHelper.make_section_title(lg.get_team(team_id).team_name))
		var chart := MobileHudOverlay.build_batting_chart(rows,int(game.innings),data.get(side+"_apps",[]))
		chart.custom_minimum_size = Vector2(1020,350)
		col.add_child(chart)
	dlg.popup_centered_clamped(Vector2i(1110,560),0.94)

func _strategy() -> void:
	var lg := GameSession.league
	var dlg := AcceptDialog.new()
	dlg.title = "감독 전략  ·  자동 경기에도 적용"
	add_child(dlg)
	dlg.ok_button_text = "저장"
	dlg.get_ok_button().custom_minimum_size = Vector2(180,54)
	dlg.add_cancel_button("취소")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",16)
	grid.add_theme_constant_override("v_separation",9)
	var col := VBoxContainer.new()
	dlg.add_child(col)
	var preset := OptionButton.new()
	preset.custom_minimum_size.y = 54
	preset.add_theme_font_size_override("font_size",22)
	preset.get_popup().add_theme_font_size_override("font_size",22)
	preset.get_popup().add_theme_constant_override("v_separation",23)
	for label in ["전술 불러오기 · 저장 시 반영","균형","장타 중심","스몰볼","선발 중심","불펜 중심"]: preset.add_item(label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",16)
	col.add_child(row)
	preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(preset)
	var goal := OptionButton.new()
	goal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	goal.add_theme_font_size_override("font_size",22)
	goal.get_popup().add_theme_font_size_override("font_size",22)
	goal.get_popup().add_theme_constant_override("v_separation",23)
	for item in ["균형","우승 도전 · 즉시 전력","리빌딩 · 유망주 영입","육성 · 젊은 불펜"]:
		goal.add_item("운영  ·  "+item)
	goal.select(int(lg.gm_strategy.get("goal",0)))
	row.add_child(goal)
	col.add_child(grid)
	var options := {}
	for spec in [["bat","타격",["균형","강공","컨택"]],["run","주루",["균형","적극","안전"]],["steal","도루",["보통","자주","억제"]],["bunt","번트",["직접 지시","접전 시 자동"]],["hook","선발 교체",["기본","빠르게","길게"]],["limit","투구 수 기준",["체력 기준","70구","85구","100구"]],["pen","불펜",["보직 우선","피로 우선"]],["field","수비",["기본","홈 승부","장타 방어"]],["split","타순 자동 선택",["현재 편성","좌·우 상대 저장본"]],["traffic","3연속 출루",["기본 판단","투수 교체"]],["rest","연투",["허용","가급적 휴식"]],["pause","자동 진행 중단",["기간 완료","우리 팀 부상","순위 변동","접전 다음 날"]]]:
		var btn := OptionButton.new()
		btn.custom_minimum_size = Vector2(380,60)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size",21)
		btn.get_popup().add_theme_font_size_override("font_size",22)
		btn.get_popup().add_theme_constant_override("v_separation",24)
		for choice in spec[2]: btn.add_item(spec[1]+"   ·   "+choice)
		btn.select(int(lg.gm_strategy.get(spec[0],0)))
		grid.add_child(btn)
		options[spec[0]] = btn
	preset.item_selected.connect(func(i: int) -> void:
		if i==0: return
		var changes: Dictionary = [{},{},{"bat":1,"run":1,"steal":2},{"bat":2,"steal":1,"bunt":1,"field":1},{"hook":2,"limit":3,"rest":1},{"hook":1,"limit":2,"pen":1,"traffic":1}][i]
		for key in options:
			if key not in ["pause","split"]: options[key].select(int(changes.get(key,0)))
		preset.select(0))
	dlg.confirmed.connect(func() -> void:
		for k in options: lg.gm_strategy[k] = options[k].selected
		lg.gm_strategy.goal = goal.selected
		GameSession.autosave_gm()
		_refresh_all())
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(900,596),0.96)

func _controls() -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://touch.cfg")
	var distance := int(cfg.get_value("touch","flick",22))
	var buzz := int(cfg.get_value("touch","level",2)) if UiThemeHelper.haptics_on() else 0
	var hand := bool(cfg.get_value("touch","left",false))
	_pick("조작 설정  ·  누르면 변경",[
		["스윙 감도   "+("보통" if distance==22 else ("높음" if distance==14 else "낮음")),_option.bind("flick",{22:14,14:32,32:22}.get(distance,22))],
		["진동   "+str(["끔","약","보통","강"][buzz]),_option.bind("level",(buzz+1)%4)],
		["조작 배치   "+("왼손" if hand else "오른손"),MobileHudOverlay.layout_settings.bind(self)],
		["변화 방향  "+("표시" if cfg.get_value("touch","preview",true) else "숨김"),_option.bind("preview",not cfg.get_value("touch","preview",true))],["도움말",_tips]])

func _option(key: String,value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://touch.cfg")
	cfg.set_value("touch",key,value)
	if key=="level": cfg.set_value("touch","vibrate",value!=0)
	cfg.save("user://touch.cfg")
	UiThemeHelper.pulse()
	_controls.call_deferred()

func _tips() -> void:
	var dlg := AcceptDialog.new()
	add_child(dlg)
	dlg.title = "감독 플레이 안내"
	dlg.get_label().add_theme_font_size_override("font_size",22)
	dlg.dialog_text = "주요 장면은 오늘 경기 → 개입 설정에서 멈출 순간을 고르세요.\n몸풀기 피로 +1.5 · 두 타석을 기다리면 급한 등판 부담을 피해요.\n라인업은 줄 왼쪽을 끌어 바꾸고 오른쪽을 밀어 스크롤해요.\n구종을 두 번 누르거나 누른 채 끌었다 놓으면 투구해요.\n밀었다 바로 돌아오면 체크 스윙, 베이스 터치로 송구 예약·취소.\n투구 전 파워를 다시 눌러 구종 예측, 2스트라이크엔 컨택 재탭으로 커트.\n주자 얼굴을 누르면 그 주자만 방향을 바꿔요."
	dlg.get_ok_button().custom_minimum_size=Vector2(160,56)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(840,390),0.95)

func _rank() -> int:
	var rank := 0
	for row in GameSession.league.get_standings():
		rank += 1
		if row.team_id == GameSession.league.user_team_id: return rank
	return rank

func _advance_until(days: int) -> void:
	var lg := GameSession.league
	var mode := int(lg.gm_strategy.get("pause",0)) if days>1 else 0
	var rank := _rank() if mode==2 else 0
	for i in days:
		if GameSession.season_sim.is_season_over(): break
		var game := GameSession.get_today_user_game()
		var team := lg.get_team_players(lg.user_team_id,PlayerData.RosterStatus.FIRST_TEAM)
		var fit: Array = team.filter(func(p: PlayerData)->bool: return not p.is_injured()) if mode==1 else []
		GameSession.season_sim.simulate_day()
		var reason := ""
		if lg.gm_strategy.has("injury"):
			break
		if mode==1 and fit.any(func(p: PlayerData)->bool: return p.is_injured()): reason = "부상 발생"
		if mode==2 and rank!=_rank(): reason = "순위 변동"
		if mode==3 and game.get("played",false) and absi(game.away_runs-game.home_runs)<=1: reason = "접전 종료"
		if reason!="":
			GameSession.season_sim.news_log.append("%d일 진행 · %s"%[i+1,reason])
			break

var _quit_on_back := true

func _enter_tree() -> void:
	_quit_on_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false

func _exit_tree() -> void:
	get_tree().quit_on_go_back = _quit_on_back

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree(): _back()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()

func _back() -> void:
	if not _tabs or GameSession.live_match: return
	for child in get_children():
		if child is Window and child.visible:
			child.close_requested.emit()
			return
	if _tabs.current_tab != 0: _page(0)
	else: _season_menu()

func _talk() -> void:
	var lg := GameSession.league
	var dlg := AcceptDialog.new()
	add_child(dlg)
	dlg.title = "선수 면담 · 주 1회 · 역할 상담"
	dlg.get_ok_button().custom_minimum_size = Vector2(170,58)
	dlg.ok_button_text = "닫기"
	var box := VBoxContainer.new()
	dlg.add_child(box)
	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_font_size_override("font_size",21)
	list.add_theme_constant_override("v_separation",26)
	list.get_v_scroll_bar().custom_minimum_size.x = 32
	box.add_child(list)
	var path := Control.new()
	path.custom_minimum_size.y = 62
	box.add_child(path)
	var players := lg.get_team_players(lg.user_team_id,PlayerData.RosterStatus.FIRST_TEAM)
	players.sort_custom(func(x: PlayerData,y: PlayerData)->bool: return x.morale<y.morale)
	for p in players:
		var games := lg.get_pitching_line(p.player_id).g if p.is_pitcher() else lg.get_batting_line(p.player_id).g
		list.add_item("%s  %s   ·   %d경기   사기 %d    |    %s   잠재력 %d   전성기 %d세"%[p.role_label(),p.display_name,games,p.morale,PlayerTalent.curve_name(p),p.potential,p.peak_age])
	path.draw.connect(func() -> void:
		var sel := list.get_selected_items()
		if players.size(): preload("res://scripts/ui/player_report.gd").draw_path(path,players[0 if sel.is_empty() else sel[0]]))
	var week := "%d/%d"%[lg.season_year,lg.current_day/7]
	var done := str(lg.gm_strategy.get("meeting",""))==week
	var btn := UiThemeHelper.make_button("이번 주 면담 완료" if done else "선수 선택 후 면담",UiThemeHelper.COBALT,Vector2(0,65))
	btn.disabled = true
	list.item_selected.connect(func(i: int) -> void:
		path.queue_redraw()
		btn.disabled = done
		if not done: btn.text = players[i].display_name+"  ·  "+ClubOps.role(players[i])+" 희망  ·  면담하기")
	btn.pressed.connect(func() -> void:
		if str(lg.gm_strategy.get("meeting",""))==week: return
		var p := players[list.get_selected_items()[0]]
		p.morale+=clampi(2+int(p.work_ethic/30)+int(p.morale<45)*2-int(p.greed>75),1,7)
		lg.gm_strategy.meeting = week
		GameSession.season_sim.news_log.append("[면담] %s · 사기 %d"%[p.display_name,p.morale])
		dlg.hide()
		_refresh_all()
		_promise(p))
	box.add_child(btn)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(955,550),0.95)

func _rows(title: String, rows: Array) -> void:
	var dlg := AcceptDialog.new()
	add_child(dlg)
	dlg.title=title
	dlg.ok_button_text="닫기"
	dlg.get_ok_button().custom_minimum_size=Vector2(180,58)
	var list := ItemList.new()
	list.add_theme_font_size_override("font_size",22)
	list.add_theme_constant_override("v_separation",30)
	list.get_v_scroll_bar().custom_minimum_size.x=32
	dlg.add_child(list)
	if rows.is_empty(): rows.append(["아직 기록이 없습니다."])
	for row in rows:
		var i := list.add_item(("›   " if row.size()>1 else "")+str(row[0]))
		if row.size()>1: list.set_item_custom_fg_color(i,Color("ffe59e"))
	list.item_selected.connect(func(i: int) -> void:
		if rows[i].size()<2: return
		dlg.hide()
		rows[i][1].call())
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(1020,clampi(rows.size()*60+98,246,566)),0.94)

func _order(day: int,id: String,action: String) -> void:
	var lg := GameSession.league
	var key := "%d/%s/%d"%[lg.season_year,lg.user_team_id,day]
	var all: Dictionary=lg.gm_strategy.get("orders",{})
	var plan: Dictionary=all.get(key,{})
	if id=="starter": plan.erase(action)
	if action=="rest" and plan.get("starter","")==id: plan.erase("starter")
	if action=="" or plan.get(id,"")==action: plan.erase(id)
	else: plan[id]=action
	all[key]=plan
	lg.gm_strategy.orders=all
	_refresh_all()
	_staff()

func _staff_league() -> LeagueState:
	var season:=GameSession.season_sim
	if season.autumn and season.postseason_mgr.champion_team_id=="":
		season.autumn.gm_strategy.orders=GameSession.league.gm_strategy.get("orders",{})
		return season.autumn
	return GameSession.league

func _choose_arm(day: int) -> void:
	var lg := _staff_league()
	var rows := [["기본 로테이션",_order.bind(day,"starter","")]]
	for p in lg.get_team_players(lg.user_team_id,PlayerData.RosterStatus.FIRST_TEAM):
		if not p.is_pitcher() or p.is_injured(): continue
		rows.append(["%s %s  ·  종합 %d  ·  현재 피로 %d"%[p.role_label(),p.display_name,p.overall(),p.fatigue],_order.bind(day,"starter",p.player_id)])
	_rows("임시 선발 · 당일 피로 50 초과 또는 출전 불가 시 대체",rows)

func _staff() -> void:
	var lg := _staff_league()
	var tid:=lg.user_team_id
	var rows := [["향후 14일  ·  날짜를 눌러 임시 선발 지정"]]
	var arms := LineupBuilder.rotation_members(lg,tid,lg.get_team_players(tid,0))
	var idx := int(lg.rotation_index.get(tid,0))
	if lg==GameSession.season_sim.autumn:
		var chosen:=lg.get_player(lg.orders().get("starter",""))
		rows=[["오늘 가을야구 선발  ·  "+(chosen.display_name if chosen else "자동"),_choose_arm.bind(lg.current_day)]]
	var projected := {}
	for game in lg.schedule:
		if game.played or game.day<lg.current_day or game.day>=lg.current_day+14 or tid not in [game.home,game.away] or arms.is_empty(): continue
		var plan: Dictionary=lg.gm_strategy.get("orders",{}).get("%d/%s/%d"%[lg.season_year,tid,game.day],{})
		var arm := lg.get_player(plan.get("starter",""))
		var manual := arm!=null
		if not manual:
			arm=arms[idx%arms.size()]
			idx+=1
		var fatigue := maxf(0,arm.fatigue-21*(game.day-lg.current_day+1))
		if projected.has(arm): fatigue=maxf(0,80-21*(game.day-projected[arm]))
		projected[arm]=game.day
		rows.append(["%s    vs %s    %s %s   ·   예상 체력 %d%%"%[KboCalendar.format_date(lg.season_year,game.day),lg.get_team(game.home if game.away==tid else game.away).short_name,"지정" if manual else "예상",arm.display_name,100-fatigue],_choose_arm.bind(game.day)])
	rows.append(["오늘 휴식  ·  선수 선택으로 지정 / 해제  ·  투수는 최근 3회 등판 투구 수"])
	for p in lg.get_team_players(tid,0):
		var counts := PackedStringArray()
		for rec in lg.gm_strategy.get("recent",{}).get(p.player_id,[]): counts.append(str(rec[1]))
		rows.append(["%s %s   ·  피로 %d   %s    %s"%[p.role_label(),p.display_name,p.fatigue," / ".join(counts),"휴식" if lg.orders().has(p.player_id) else "출전 가능"],_order.bind(lg.current_day,p.player_id,"rest")])
	_rows("등판 · 휴식",rows)

func _prospects() -> void:
	var lg := GameSession.league
	var focus: Dictionary=lg.gm_strategy.get("focus",{})
	var rows := []
	var players:=lg.get_team_players(lg.user_team_id,1)
	players.sort_custom(func(a,b):return a.overall()>b.overall())
	for p in players:
		rows.append(["%s  %s   %d세  ·  종합 %d / 잠재력 %d   ·   %s   %s"%[p.role_label(),p.display_name,p.age,p.overall(),p.potential,_tracks(p).get(focus.get(p.player_id,""),"균형"),"콜업 추천" if p.overall()>=65 and not p.is_injured() else ""],_train.bind(p)])
	_rows("2군 집중 육성   %d / 3  ·  성장 경험치 +12%%"%focus.size(),rows)

func _tracks(p: PlayerData) -> Dictionary:
	if p.is_pitcher(): return {"velocity":"구속","control":"제구","movement":"변화","pitch":"새 구종","SP":"선발 전환","RP":"불펜 전환"}
	return {"power":"장타","contact":"컨택","speed":"주루","fielding":"수비","LF":"좌익수 전환","RF":"우익수 전환","1B":"1루 전환","2B":"2루 전환","3B":"3루 전환","SS":"유격수 전환"}

func _train(p: PlayerData) -> void:
	var lg:=GameSession.league
	var focus: Dictionary=lg.gm_strategy.get("focus",{})
	var options:=_tracks(p)
	options[""]="집중 해제"
	var rows := []
	if focus.size()<3 or focus.has(p.player_id):
		for key in options:
			rows.append([options[key],func() -> void:
				if key=="": focus.erase(p.player_id)
				else: focus[p.player_id]=key
				lg.gm_strategy.focus=focus
				_refresh_all()
				_prospects()])
	else: rows.append(["기존 집중 육성 선수를 먼저 해제하세요."])
	rows.append(["1·2군 편성",_page.bind(2)])
	_rows(p.display_name+" · 다음 성장 시 반영",rows)

func _scout() -> void:
	var lg:=GameSession.league
	var game:=GameSession.get_today_user_game()
	if game.is_empty(): return
	var id:=str(game.home if game.away==lg.user_team_id else game.away)
	var wins:=0
	var count:=0
	var vs:=0
	for result in lg.schedule:
		if not result.played or id not in [result.home,result.away]: continue
		var won: bool=(result.home_runs>result.away_runs if result.home==id else result.away_runs>result.home_runs)
		if lg.user_team_id in [result.home,result.away]:
			count+=1
			wins+=int(not won and result.home_runs!=result.away_runs)
	var active:=RosterRules.get_active_roster(lg,id)
	var starter:=LineupBuilder.pick_starting_pitcher(lg,id,active,false)
	var tired:=0
	var hitters: Array=[]
	for p in active:
		if p.is_pitcher(): tired+=int(p.fatigue>35 and p!=starter)
		else: hitters.append(p)
	hitters.sort_custom(func(a,b):return a.power>b.power)
	if not starter: return
	var wait:=tired>=2 or starter.control<65
	var rows: Array=[["시즌 맞대결 %d경기 중 우리 팀 %d승  ·  불펜 피로 35 초과 %d명"%[count,wins,tired]],["선발 %s  ·  구위 %d  제구 %d   ·   %s"%[starter.display_name,starter.stuff,starter.control,"투구 수 늘리기" if wait else "컨택 중심"]]]
	for key in [id+"@",starter.player_id+"/"]:
		var parts:=PackedStringArray()
		for side in 2:
			var stat: Array=lg.gm_strategy.get("splits",{}).get(key+str(side),[0,0])
			parts.append(("우" if side==0 else "좌")+(" %.3f (%d타수)"%[float(stat[1])/stat[0],stat[0]] if stat[0] else " 표본 없음"))
		rows.append([("상대 타선 vs 투수   " if key.ends_with("@") else "선발 피안타율 vs 타자   ")+"     ".join(parts)])
	var recent_games:=lg.schedule.filter(func(x): return x.played and id in [x.home,x.away]).slice(-10)
	for x in recent_games: vs+=int(x.home_runs>x.away_runs if x.home==id else x.away_runs>x.home_runs)
	rows.append(["상대 최근 %d경기 %d승"%[recent_games.size(),vs]])
	for p in hitters.slice(0,3+lg.facility("분석")): rows.append(["%s  %s  ·  파워 %d   약점 %s"%[p.position,p.display_name,p.power,p.vulnerable_pitch()]])
	rows.append(["오늘 1~3회 추천 작전 적용",func() -> void:
		lg.gm_strategy.report=[lg.season_year,lg.current_day,"WAIT" if wait else "CONTACT"]
		_refresh_all()
		_game_menu()])
	_rows(lg.get_team(id).team_name+"  ·  전력 분석",rows)

func _facilities() -> void:
	var lg:=GameSession.league
	var team:=lg.get_team(lg.user_team_id)
	var all: Dictionary=lg.gm_strategy.get("facilities",{})
	var levels: Dictionary=all.get(team.team_id,{})
	var rows := [["단계당 연 유지비 3천만원  ·  최대 5단계"]]
	var effects:={"재활":"부상 기간 -2%","훈련":"2군 성장 +2%","구장":"입장 수입 +2%","스카우트":"예상 범위 ±1 축소","분석":"약점 분석 +1명"}
	for key in effects:
		var n:=lg.facility(key)
		var price: int=(n+1)*100000000
		var label: String="%s  Lv.%d   ·   %s    %s"%[key,n,effects[key],"최대" if n==5 else "증설 %d억"%(n+1)]
		if n==5 or team.cash_krw<price: rows.append([label])
		else: rows.append([label,func() -> void:
			_pick(label,[["투자 확정",func() -> void:
				if team.cash_krw<price or lg.facility(key)!=n: return
				team.cash_krw-=price
				levels[key]=n+1
				all[team.team_id]=levels
				lg.gm_strategy.facilities=all
				_refresh_all()
				_facilities()],["취소",_facilities]])])
	_rows("시설 투자  ·  보유 %.1f억"%(team.cash_krw/1e8),rows)

func _career() -> void:
	var lg:=GameSession.league
	var s:=lg.gm_strategy
	var rows := [["목표 %d위 이내  ·  계약 %d년  ·  연봉 %.1f억  ·  직전 평가 %d점"%[s.get("target",5),s.get("contract",2),s.get("salary",200000000)/1e8,s.get("rating",0)]],["완료 시즌 %d승 %d패   ·   우승 %d회"%[s.get("wins",0),s.get("losses",0),s.get("titles",0)]],["평가 30점 미만 경질   ·  "+("켜짐" if s.get("firing",false) else "꺼짐"),func() -> void:
		s.firing=not s.get("firing",false)
		_refresh_all()
		_career()]]
	var decisions:=int(s.get("wins",0))+int(s.get("losses",0))
	rows.insert(2,["통산 승률 %s   ·   선수단 사기 %d   ·   여론 %d"%["%.3f"%(float(s.wins)/decisions) if decisions else "—",lg.club_morale(),lg.get_team(lg.user_team_id).public_opinion]])
	for tid in s.get("offers",[]):
		if tid==lg.user_team_id: continue
		rows.append(["다음 시즌 "+lg.get_team(tid).team_name+" 부임 예약",func() -> void:
			s.next=tid
			_refresh_all()
			_career()])
	if s.get("next","")!="":
		rows.append(["부임 예약 취소  ·  "+lg.get_team(s.next).team_name,func() -> void:
			s.next=""
			_refresh_all()
			_career()])
	_rows("감독 계약 · 구단 제안은 시즌 결산 후 갱신",rows)

func _history() -> void:
	var lg:=GameSession.league
	var rows := []
	for text in lg.gm_strategy.get("archive",{}).values(): rows.append(["★ "+text])
	for year in lg.gm_strategy.get("history",[]):
		for line in year.lines: rows.append([line])
	for kind in ["안타","홈런","승","세이브"]:
		var totals: Array=[]
		for id in lg.players:
			var p:=lg.get_player(id)
			var bat: BattingLine=lg.career_batting.get(id)
			var arm: PitchingLine=lg.career_pitching.get(id)
			var score:=0
			match kind:
				"안타": score=bat.h if bat else 0
				"홈런": score=bat.hr if bat else 0
				"승": score=arm.w if arm else 0
				"세이브": score=arm.sv if arm else 0
			if score>0: totals.append([score,p.display_name])
		totals.sort_custom(func(a,b):return a[0]>b[0])
		for i in mini(5,totals.size()):
			rows.append(["통산 %s %d위   %s   %d%s"%[kind,i+1,totals[i][1],totals[i][0],kind]])
	_rows("리그 역사  ·  완료 시즌 통산",rows)

func _autumn_stats() -> void:
	var lg:=GameSession.season_sim.autumn
	var rows := []
	if lg:
		for game in lg.schedule:
			if not game.played or not game.has("detail"): continue
			rows.append(["%s   %d : %d   %s    ·    박스 스코어"%[lg.get_team(game.away).short_name,game.away_runs,game.home_runs,lg.get_team(game.home).short_name],_details.bind(get_window(),game)])
		for team in lg.teams:
			for p in lg.get_team_players(team.team_id):
				var arm:=lg.get_pitching_line(p.player_id)
				var bat:=lg.get_batting_line(p.player_id)
				if arm.g+bat.g==0: continue
				rows.append([team.short_name+"   "+p.display_name+"    "+("%d승 %d패  %dK  %d자책"%[arm.w,arm.l,arm.so,arm.er] if p.is_pitcher() else "%d타수 %d안타  %d홈런  %d타점"%[bat.ab,bat.h,bat.hr,bat.rbi])])
	_rows("포스트시즌 개인 기록",rows)

func _recommend() -> void:
	var lg:=GameSession.league
	var p:=lg.get_player(lg.gm_strategy.get("injury",""))
	lg.gm_strategy.erase("injury")
	if not p or not p.is_injured(): return
	var q:=RosterRules._best_promotable(lg,lg.user_team_id,lg.current_day,p.is_pitcher())
	var options := [["직접 편성",_page.bind(2)],["재활 계획",_medical]]
	if q:
		options.append(["%s 콜업 · %d"%[q.display_name,q.overall()],func() -> void:
			var res:=RosterRules.promote(lg,q,lg.current_day)
			GameSession.season_sim.news_log.append(res.reason)
			_refresh_all()
			_page(2)])
	_pick("%s 부상 · %d일 결장"%[p.display_name,p.injury_days_remaining],options)

func _winter() -> void:
	var lg:=GameSession.league
	if not lg.gm_strategy.get("winter",false): return
	_pick("%d 스토브리그 · 홈에서 다시 열 수 있어요"%lg.season_year,[
		["연봉 · 방출",_negotiations],["FA · 보호 명단",_front.bind(1)],
		["자유계약",_front.bind(3)],["신인 드래프트",_front.bind(2)],
		["스프링캠프",_camp],["시범경기",_trial],
		["정규시즌 개막",_confirm_open]])

func _front(i: int) -> void:
	_page(5)
	_front_office_panel._sub_tabs.current_tab=i

func _confirm_open() -> void:
	_pick("미협상 연봉 · AI 계약 · 58명까지 자동 지명",[
		["개막 확정",func():
			ClubOps.opening(GameSession.season_sim)
			_refresh_all()],["돌아가기",_winter]])

func _negotiations() -> void:
	var lg:=GameSession.league
	var rows: Array=[]
	var wages: Dictionary=lg.gm_strategy.salaries
	for p in lg.get_team_players(lg.user_team_id):
		if not wages.has(p.player_id): continue
		rows.append(["%s %s  ·  %d세  종합 %d   ·   %.2f억 → %.2f억"%[p.role_label(),p.display_name,p.age,p.overall(),p.annual_salary_krw/1e8,wages[p.player_id]/1e8],_negotiate.bind(p)])
	_rows("국내 선수 · 미협상 시 제시 연봉으로 1년 갱신",rows)

func _negotiate(p: PlayerData) -> void:
	var lg:=GameSession.league
	var rows: Array=[]
	var salary: float=lg.gm_strategy.salaries[p.player_id]/1e8
	for years in [1,2,3]:
		if years>1 and (p.fa_years_accrued>=7 or p.fa_end_year>0 or p.age+years>39): continue
		rows.append(["%d년 · 연 %.2f억"%[years,salary*(1.0+0.04*(years-1))],func():
			ClubOps.renew(lg,p,years)
			_refresh_all()
			_negotiations()])
	if ClubOps.can_release(lg,p):
		rows.append(["방출 검토",func():
			_pick(p.display_name+" 선수를 자유계약으로 전환합니다",[["방출 확정",func():
				ClubOps.release(lg,p)
				_refresh_all()
				_negotiations()],["취소",_negotiations]])])
	_pick(p.display_name+"  ·  계약 기간 선택",rows)

func _camp() -> void:
	var lg:=GameSession.league
	var s:=lg.gm_strategy
	if s.has("camp"):
		_rows("캠프 완료",[[s.camp+" 훈련 완료"]])
		return
	var rows: Array=[]
	for key in ["제구","컨택","수비"]:
		rows.append([key+" 집중  ·  해당 선수 능력 +1",func():
			if s.has("camp"): return
			for p in lg.get_team_players(lg.user_team_id):
				if p.is_pitcher()!=(key=="제구"): continue
				var stat: String={"제구":"control","컨택":"contact","수비":"fielding"}[key]
				if p.overall()<p.potential: p.set(stat,mini(99,int(p.get(stat))+1))
			s.camp=key
			_refresh_all()
			_winter()])
	_rows("시즌 1회 · 잠재력에 여유가 있는 선수 대상",rows)

func _trial() -> void:
	var lg:=GameSession.league
	var s:=lg.gm_strategy
	if not s.has("exhibition"):
		var copy:=SaveManager._deserialize_league(SaveManager._serialize_league(lg).duplicate(true))
		var game: Dictionary=copy.schedule.filter(func(x):return lg.user_team_id in [x.home,x.away])[0]
		# 시범경기에만 2군 유망주를 포함한다. 정규 엔트리와 기록은 건드리지 않는다.
		var prospects:=copy.get_team_players(lg.user_team_id,1)
		prospects.sort_custom(func(a,b):return a.potential>b.potential)
		for youth in prospects:
			if youth.is_injured(): continue
			var regular:=RosterRules._find_weakest(copy,lg.user_team_id,youth.is_pitcher())
			if not regular: continue
			regular.roster_status=PlayerData.RosterStatus.SECOND_TEAM
			youth.roster_status=PlayerData.RosterStatus.FIRST_TEAM
			if youth.is_pitcher():
				copy.gm_strategy.orders={"%d/%s/%d"%[copy.season_year,copy.user_team_id,copy.current_day]:{"starter":youth.player_id}}
			else:
				var lineup:=LineupBuilder.build_lineup(RosterRules.get_active_roster(copy,lg.user_team_id),copy,lg.user_team_id)
				var ids: Array[String]=[]
				for bat in lineup.batters: ids.append(bat.player_id)
				if not youth.player_id in ids: ids[0]=youth.player_id
				copy.custom_lineup_ids[lg.user_team_id]=ids
				copy.custom_lineup_positions[lg.user_team_id]=lineup.positions
			break
		var engine:=GameSimulator.new(copy,lg.season_year+901)
		engine.simulate_game(game)
		game.trial=true
		s.exhibition=game
		_refresh_all()
	_details(get_window(),s.exhibition)

func _market_board() -> void:
	var lg:=GameSession.league
	var s:=lg.gm_strategy
	var rows: Array=[]
	var left:=KboCalendar.day_index_of(lg.season_year,7,31)-lg.current_day
	if left>=0:
		for key in ["block","wanted"]:
			var p:=lg.get_player(s.get(key,""))
			rows.append([("매물 등록" if key=="block" else "관심 선수")+"   ·   "+(p.display_name if p else "선택"),_choose_trade.bind(key)])
	rows.append(["트레이드 협상 · 받은 제안",_front.bind(0)])
	for t in lg.teams:
		if t.team_id!=lg.user_team_id:
			var profile:=FrontOfficeMarket._ai_team_profile(lg,t.team_id)
			rows.append(["%s   ·   %s   ·   %s 보강 희망"%[t.team_name,s.get("plans",{}).get(t.team_id,ClubOps.identity(lg,t)),"투수" if profile.needs_pitcher else "타선"]])
	for deal in s.get("deals",[]):
		var p:=lg.get_player(deal[0])
		var delta:=int(lg.get_pitching_line(p.player_id).so if p.is_pitcher() else lg.get_batting_line(p.player_id).h)-int(deal[1])
		rows.append(["%s  ·  %s 이적 이후 %d%s"%[p.display_name,deal[2],delta,"탈삼진" if p.is_pitcher() else "안타"]])
	_rows("7월 31일  ·  "+("거래 마감" if left<0 else "마감까지 %d일"%left),rows)

func _choose_trade(key: String) -> void:
	var lg:=GameSession.league
	var rows: Array=[["등록 해제",_mark_trade.bind(key,"")]]
	for t in lg.teams:
		if (t.team_id==lg.user_team_id)!=(key=="block"): continue
		for p in lg.get_team_players(t.team_id):
			if p.foreign_category!=0 or p.is_injured(): continue
			rows.append(["%s   %s %s   ·   %d세   종합 %d   %.2f억"%[t.short_name,p.role_label(),p.display_name,p.age,p.overall(),p.annual_salary_krw/1e8],_mark_trade.bind(key,p.player_id)])
	_rows("선수 선택 · 다음 제안 검토 시 우선 고려",rows)

func _mark_trade(key: String,id: String) -> void:
	GameSession.league.gm_strategy[key]=id
	_refresh_all()
	_market_board()


func _interrupt() -> void:
	var rows: Array=[]
	for i in 4:
		rows.append([["전체 자동 · 빠른 경기","결정적 순간","득점권 · 위기","매 타석"][i],func():
			GameSession.league.gm_strategy.interrupt=i
			_refresh_all()
			_game_menu()])
	_rows("주요 장면 · 개입 빈도 선택",rows)

func _review_calls() -> void:
	var lg:=GameSession.league
	var rows: Array=[["시즌 집계 · 개별 지시는 경기 일정에서 확인하세요."]]
	var stats: Dictionary=lg.gm_strategy.get("review",{})
	for key in stats:
		var item: Array=stats[key]
		rows.append(["%s    %d / %d    %.1f%%"%[key,item[0],item[1],100.0*item[0]/item[1]]])
	for game in lg.schedule:
		if game.played and lg.user_team_id in [game.home,game.away] and not game.get("detail",{}).get("calls",[]).is_empty():
			rows.append([KboCalendar.format_date(lg.season_year,game.day)+"   감독 지시 보기",_details.bind(get_window(),game)])
	_rows("감독 복기 · 승률은 점수와 주자 기반 추정치",rows)


func _promise(p: PlayerData) -> void:
	var lg:=GameSession.league
	var s:=lg.gm_strategy
	var job:=ClubOps.role(p)
	var need:=int({"주전":30,"플래툰":15,"육성":8,"백업":5,"불펜":2}.get(job,1))
	var unit:="타석" if not p.is_pitcher() else str({"선발":"선발","마무리":"세이브","필승조":"홀드·세이브","불펜":"구원 등판"}[job])
	var plans: Dictionary=s.get("promises",{})
	var rows: Array=[["면담만 마치기",_refresh_all]]
	var games:=lg.team_games_played(lg.user_team_id)
	if plans.has(p.player_id):
		var row: Dictionary=plans[p.player_id]
		rows.append(["진행 중 · %d / %d  ·  남은 %d경기"%[ClubOps.opportunities(lg,p,row.job)-int(row.start),row.need,maxi(0,int(row.end)-games)]])
	elif games<=134:
		rows.append(["10경기 내 %d%s 약속 · 미달 시 신뢰 하락"%[need,unit],func():
			plans[p.player_id]={"start":ClubOps.opportunities(lg,p,job),"job":job,"end":games+10,"need":need}
			s.promises=plans
			_refresh_all()])
	rows.append(["트레이드 매물 등록",_mark_trade.bind("block",p.player_id)])
	_rows("%s · 희망 %s · 신뢰 %d"%[p.display_name,job,s.get("trust",{}).get(p.player_id,50)],rows)

func _staffing() -> void:
	var lg:=GameSession.league
	var rows: Array=[]
	for job in ClubOps.JOBS:
		var level:=ClubOps.coach(lg,job)
		var current: Dictionary=lg.gm_strategy.get("coaches",{}).get(lg.user_team_id,{}).get(job,{})
		rows.append(["%s  ·  %s   %s   %s"%[job,ClubOps.JOBS[job],current.get("name","공석"),"Lv.%d  연 %.1f억"%[level,current.cost/1e8] if level else ""],_hire.bind(job)])
	_rows("코칭스태프 · 연간 %.1f억 · 2시즌마다 성장"%(ClubOps.staff_fees(lg,lg.user_team_id)/1e8),rows)

func _hire(job: String) -> void:
	var lg:=GameSession.league
	var s:=lg.gm_strategy
	var tid:=lg.user_team_id
	var all: Dictionary=s.get("coaches",{})
	var team: Dictionary=all.get(tid,{})
	var rows: Array=[]
	var retired: Array=[]
	for p: PlayerData in lg.players.values():
		if p.roster_status==PlayerData.RosterStatus.RETIRED and p.is_pitcher()==(job=="투수") and not team.values().any(func(r):return r.name==p.display_name): retired.append(p.display_name)
	var lock:=str(s.get("staff_used",{}).get(job,""))==str(lg.season_year)
	if lock:
		_rows(job,[["이번 시즌 계약 완료 · 다음 시즌에 변경 가능"]])
		return
	for level in [1,2,3]:
		var cost:=int([0,60000000,150000000,300000000][level])
		var label:=str(retired[0]) if level==2 and retired.size()>0 else str(["전문","베테랑","엘리트"][level-1])+" 코치"
		var budget:=ClubOps.staff_fees(lg,tid)-int(team.get(job,{}).get("cost",0))+cost
		var text:="%s  Lv.%d   ·   연 %.1f억"%[label,level,cost/1e8]
		if budget>mini(1000000000,lg.get_team(tid).cash_krw): rows.append([text+"  · 예산 초과"])
		else: rows.append([text,func():
			team[job]={"cost":cost,"level":level,"name":label}
			all[tid]=team
			s.coaches=all
			var used: Dictionary=s.get("staff_used",{})
			used[job]=lg.season_year
			s.staff_used=used
			_refresh_all()
			_staffing()])
	if team.has(job):
		rows.append(["재계약 종료",func():
			team.erase(job)
			_refresh_all()
			_staffing()])
	_rows(job+" · 연간 총 한도 10억 · 선택하면 시즌 계약",rows)

func _medical() -> void:
	var lg:=GameSession.league
	var cases: Dictionary=lg.gm_strategy.get("rehab",{})
	var rows: Array=[]
	for id in cases:
		var p:=lg.get_player(id)
		var data: Dictionary=cases[id]
		if p.team_id!=lg.user_team_id: continue
		var label:="%s · %s   "%[p.display_name,data.part]
		if data.get("early",false): rows.append([label+"조기 복귀 · 능력 저하 및 재발 위험"])
		elif data.get("trial",false): rows.append([label+"재활 경기 진행 중"])
		else:
			rows.append([label+"완전 회복까지 %d일"%p.injury_days_remaining])
			if p.injury_days_remaining<=5 and p.injury_days_remaining>0:
				rows.append(["조기 복귀 · 재발 위험 2.5배",_recover.bind(p,true)])
			rows.append(["2군 재활 2경기 · 복귀 2일 연기, 피로 -20",_recover.bind(p,false)])
	_rows("재활 · 선택하지 않으면 완전 회복 후 복귀",rows)

func _recover(p: PlayerData,early: bool) -> void:
	var lg:=GameSession.league
	var data: Dictionary=lg.gm_strategy.rehab[p.player_id]
	if early:
		data.early=true
		data.until=lg.current_day+p.injury_days_remaining
		p.injury_days_remaining=0
		p.roster_status=PlayerData.RosterStatus.SECOND_TEAM
		p.demoted_day_index=-999
		var result:=RosterRules.promote(lg,p,lg.current_day)
		GameSession.season_sim.news_log.append(result.reason)
	else:
		data.trial=true
		p.injury_days_remaining+=2
	_refresh_all()
	_page(2)


func _business() -> void:
	var lg:=GameSession.league
	var s:=lg.gm_strategy
	var tid:=lg.user_team_id
	var all: Dictionary=s.get("business",{})
	var plan: Dictionary=all.get(tid,{})
	var v: Array=s.get("visitors",{}).get(tid,[0,0])
	var rows: Array=[["홈 %d경기  ·  누적 %d명  ·  평균 %d명"%[v[1],v[0],v[0]/maxi(1,v[1])]]]
	for key in ["price","promo","sponsor"]:
		var names: Array={"price":["할인 8천원","일반 1만원","프리미엄 1만 2500원"],"promo":["지역 밀착","스타 선수","주말 가족"],"sponsor":["고정 수입","3위 이내 +5억 / 미달 -3억","130만 관중 +4억 / 미달 -2억"]}[key]
		var label: String={"price":"입장권","promo":"홍보","sponsor":"스폰서"}[key]
		var idx:=int(plan.get(key,1 if key=="price" else 0))
		if key=="sponsor" and lg.team_games_played(tid)>0:
			rows.append(["스폰서 계약 확정  ·  "+names[idx]])
		else:
			rows.append([label+"  ·  "+names[idx],func():
				plan[key]=(idx+1)%3
				all[tid]=plan
				s.business=all
				_refresh_all()
				_business()])
	_rows("흥행 관리 · 눌러 변경 · 스폰서는 개막 후 고정",rows)

func _headlines() -> void:
	var s:=GameSession.league.gm_strategy
	var rows: Array=[]
	for key in s.get("watch",{}): rows.append(["기록 임박  ·  "+s.watch[key]])
	for line in s.get("feed",[]): rows.append([line])
	_rows("리그 뉴스 · 최근 100건",rows)
