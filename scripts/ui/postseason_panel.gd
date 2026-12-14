class_name PostseasonPanel
extends VBoxContainer
## KBO 포스트시즌 브래킷 (와일드카드 → 준PO → PO → 한국시리즈), 시상식(MVP/신인왕/골든글러브), 다년차 차기 시즌 개막 UI.

signal season_rolled_over(next_year: int)

var _league: LeagueState = null
var _season_sim: SeasonSimulator = null

var _status_lbl: Label = null
var _series_score_lbl: Label = null
var _series_log_list: ItemList = null
var _awards_list: ItemList = null

var _start_ps_btn: Button = null
var _next_game_btn: Button = null
var _sim_all_btn: Button = null
var _next_season_btn: Button = null


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_build_ui()


func bind_session(league: LeagueState, season_sim: SeasonSimulator) -> void:
	_league = league
	_season_sim = season_sim
	refresh()


func _build_ui() -> void:
	var header_card: PanelContainer = PanelContainer.new()
	header_card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.10, 0.14, 0.24, 0.96), Color(1.0, 0.86, 0.28, 0.55)))
	add_child(header_card)

	var hv: VBoxContainer = VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	header_card.add_child(hv)

	_status_lbl = UiThemeHelper.make_section_title("KBO 포스트시즌 & 정규시즌 시상식")
	hv.add_child(_status_lbl)

	_series_score_lbl = Label.new()
	_series_score_lbl.add_theme_font_size_override("font_size", 15)
	_series_score_lbl.add_theme_color_override("font_color", Color(0.55, 0.94, 1.0, 1.0))
	hv.add_child(_series_score_lbl)

	var btn_bar: HBoxContainer = HBoxContainer.new()
	btn_bar.add_theme_constant_override("separation", 10)
	add_child(btn_bar)

	_start_ps_btn = UiThemeHelper.make_button("포스트시즌 개막 & 시상식 발표", Color(0.18, 0.52, 0.78, 0.96), Vector2(230.0, 42.0))
	_start_ps_btn.pressed.connect(_on_start_ps)
	btn_bar.add_child(_start_ps_btn)

	_next_game_btn = UiThemeHelper.make_button("시리즈 1경기 진행", Color(0.16, 0.56, 0.40, 0.96), Vector2(160.0, 42.0))
	_next_game_btn.pressed.connect(_on_play_next_game)
	btn_bar.add_child(_next_game_btn)

	_sim_all_btn = UiThemeHelper.make_button("한국시리즈까지 전체 스킵", Color(0.70, 0.40, 0.14, 0.96), Vector2(200.0, 42.0))
	_sim_all_btn.pressed.connect(_on_sim_all)
	btn_bar.add_child(_sim_all_btn)

	_next_season_btn = UiThemeHelper.make_button("차기 시즌 개막 (에이징/은퇴/새 일정)", Color(0.58, 0.22, 0.54, 0.96), Vector2(260.0, 42.0))
	_next_season_btn.pressed.connect(_on_next_season)
	btn_bar.add_child(_next_season_btn)

	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)

	var lp: PanelContainer = PanelContainer.new()
	lp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lp.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(lp)
	var lv: VBoxContainer = VBoxContainer.new()
	lp.add_child(lv)
	lv.add_child(UiThemeHelper.make_section_title("포스트시즌 대진 · 경기 결과 로그"))
	_series_log_list = ItemList.new()
	_series_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_series_log_list.add_theme_font_size_override("font_size", 13)
	lv.add_child(_series_log_list)

	var rp: PanelContainer = PanelContainer.new()
	rp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rp.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(rp)
	var rv: VBoxContainer = VBoxContainer.new()
	rp.add_child(rv)
	rv.add_child(UiThemeHelper.make_section_title("정규시즌 MVP · 신인왕 · 골든글러브"))
	_awards_list = ItemList.new()
	_awards_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_awards_list.add_theme_font_size_override("font_size", 13)
	rv.add_child(_awards_list)


func refresh() -> void:
	if _league == null or _season_sim == null:
		return
	var pm: PostseasonManager = _season_sim.postseason_mgr
	var reg_over: bool = _season_sim.is_season_over()

	_start_ps_btn.disabled = (not reg_over) or (pm.stage != PostseasonManager.RoundStage.NONE)
	_next_game_btn.disabled = (pm.stage == PostseasonManager.RoundStage.NONE) or (pm.stage == PostseasonManager.RoundStage.FINISHED)
	_sim_all_btn.disabled = _next_game_btn.disabled
	_next_season_btn.disabled = (pm.stage != PostseasonManager.RoundStage.FINISHED)

	if not reg_over:
		_status_lbl.text = "%d 정규시즌 진행 중 (%d/144경기) — 정규시즌 종료 후 포스트시즌이 열립니다." % [
			_league.season_year, _league.team_games_played(_league.user_team_id),
		]
		_series_score_lbl.text = "상위 5개 구단이 KBO 계단식 포스트시즌(와일드카드 → 준PO → PO → 한국시리즈)에 진출합니다. (8/15 이후 계약 외국인 제외)"
	elif pm.stage == PostseasonManager.RoundStage.NONE:
		_status_lbl.text = "%d 정규시즌 종료! '포스트시즌 개막 & 시상식 발표'를 눌러 가을야구를 시작하세요." % _league.season_year
		_series_score_lbl.text = "대기 중"
	else:
		_status_lbl.text = "%d KBO 포스트시즌 — %s" % [_league.season_year, pm.stage_title()]
		if pm.stage == PostseasonManager.RoundStage.FINISHED:
			_series_score_lbl.text = "최종 우승 구단: %s | '차기 시즌 개막' 버튼으로 %d 시즌으로 이월하세요." % [pm.champion_team_name, _league.season_year + 1]
		else:
			var ht: TeamData = _league.get_team(pm.higher_seed_id)
			var lt: TeamData = _league.get_team(pm.lower_seed_id)
			_series_score_lbl.text = "현재 매치업: %s (%d승) vs %s (%d승) | %d선승제" % [
				ht.team_name if ht != null else pm.higher_seed_id, pm.higher_wins,
				lt.team_name if lt != null else pm.lower_seed_id, pm.lower_wins,
				pm.wins_needed,
			]

	_series_log_list.clear()
	for s: String in pm.series_logs:
		_series_log_list.add_item(s)

	_awards_list.clear()
	if not pm.awards_summary.is_empty():
		var mvp: Dictionary = pm.awards_summary.get("mvp", {}) as Dictionary
		var rk: Dictionary = pm.awards_summary.get("rookie", {}) as Dictionary
		if not mvp.is_empty():
			_awards_list.add_item("★ 정규시즌 MVP: %s (%s) — WAR %.2f" % [String(mvp["name"]), String(mvp["team_id"]), float(mvp["war"])])
		if not rk.is_empty():
			_awards_list.add_item("★ 신인왕: %s (%s) — WAR %.2f" % [String(rk["name"]), String(rk["team_id"]), float(rk["war"])])
		var gg: Dictionary = pm.awards_summary.get("golden_gloves", {}) as Dictionary
		for pos: String in ["P", "C", "1B", "2B", "3B", "SS", "LF", "CF", "RF", "DH"]:
			if gg.has(pos):
				var gr: Dictionary = gg[pos] as Dictionary
				_awards_list.add_item("[GG %-2s] %s (%s) — WAR %.2f" % [pos, String(gr["name"]), String(gr["team_id"]), float(gr["war"])])


func _on_start_ps() -> void:
	_season_sim.postseason_mgr.start_postseason(_league)
	refresh()


func _on_play_next_game() -> void:
	_season_sim.postseason_mgr.play_next_game(_league)
	refresh()


func _on_sim_all() -> void:
	_season_sim.postseason_mgr.simulate_all_remaining(_league)
	refresh()


func _on_next_season() -> void:
	var res: Dictionary = _season_sim.postseason_mgr.advance_to_next_season(_league)
	_season_sim.refresh_season_bounds()
	_season_sim.front_office_market.generate_draft_class(40)
	_season_sim.front_office_market.open_fa_market(_league)
	_season_sim.news_log.append("[%d 시즌 개막!] 선수 %d명 연령+1, %d명 은퇴 처리 완료." % [
		int(res["next_year"]), int(res["aged"]), int(res["retired"]),
	])
	refresh()
	season_rolled_over.emit(int(res["next_year"]))
