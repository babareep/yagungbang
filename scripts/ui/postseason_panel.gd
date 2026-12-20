class_name PostseasonPanel
extends VBoxContainer

const ClubOps = preload("res://scripts/sim/gm_operations.gd")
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
	UiThemeHelper.montage(header_card,2,0.26,6)

	var hv: VBoxContainer = VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	header_card.add_child(hv)

	_status_lbl = UiThemeHelper.make_section_title("KBO 포스트시즌 & 정규시즌 시상식")
	hv.add_child(_status_lbl)

	_series_score_lbl = Label.new()
	_series_score_lbl.add_theme_font_size_override("font_size", 21)
	_series_score_lbl.add_theme_color_override("font_color", UiThemeHelper.PAPER)
	hv.add_child(_series_score_lbl)

	var btn_bar: HBoxContainer = HBoxContainer.new()
	btn_bar.add_theme_constant_override("separation", 10)
	add_child(btn_bar)

	_start_ps_btn = UiThemeHelper.make_button("가을야구 개막", UiThemeHelper.COBALT, Vector2(230.0, 62.0))
	_start_ps_btn.pressed.connect(_on_start_ps)
	btn_bar.add_child(_start_ps_btn)

	_next_game_btn = UiThemeHelper.make_button("다음 경기", UiThemeHelper.B_CARD, Vector2(160.0, 62.0))
	_next_game_btn.pressed.connect(_on_play_next_game)
	btn_bar.add_child(_next_game_btn)

	_sim_all_btn = UiThemeHelper.make_button("전체 자동 진행", Color(0.70, 0.40, 0.14, 0.96), Vector2(200.0, 62.0))
	_sim_all_btn.pressed.connect(_on_sim_all)
	btn_bar.add_child(_sim_all_btn)

	_next_season_btn = UiThemeHelper.make_button("다음 시즌", Color(0.58, 0.22, 0.54, 0.96), Vector2(260.0, 62.0))
	_next_season_btn.pressed.connect(_on_next_season)
	btn_bar.add_child(_next_season_btn)

	for btn in [_start_ps_btn,_next_game_btn,_sim_all_btn,_next_season_btn]:
		btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size",22)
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
	lv.add_child(UiThemeHelper.make_section_title("포스트시즌 대진 · 결과"))
	_series_log_list = ItemList.new()
	_series_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_series_log_list.add_theme_font_size_override("font_size", 20)
	lv.add_child(_series_log_list)

	var rp: PanelContainer = PanelContainer.new()
	rp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rp.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(rp)
	var rv: VBoxContainer = VBoxContainer.new()
	rp.add_child(rv)
	rv.add_child(UiThemeHelper.make_section_title("시상식"))
	_awards_list = ItemList.new()
	_awards_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_awards_list.add_theme_font_size_override("font_size", 20)
	rv.add_child(_awards_list)
	for list in [_series_log_list,_awards_list]:
		list.get_v_scroll_bar().custom_minimum_size.x=32
		list.add_theme_constant_override("v_separation",18)


func refresh() -> void:
	if _league == null or _season_sim == null:
		return
	var pm: PostseasonManager = _season_sim.postseason_mgr
	var reg_over: bool = _season_sim.is_season_over()

	_start_ps_btn.disabled = (not reg_over) or (pm.stage != PostseasonManager.RoundStage.NONE)
	_next_game_btn.disabled = (pm.stage == PostseasonManager.RoundStage.NONE) or (pm.stage == PostseasonManager.RoundStage.FINISHED)
	_next_game_btn.text="감독 경기" if _league.user_team_id in [pm.higher_seed_id,pm.lower_seed_id] and not _next_game_btn.disabled else "다음 경기"
	_sim_all_btn.disabled = _next_game_btn.disabled
	_next_season_btn.disabled = (pm.stage != PostseasonManager.RoundStage.FINISHED)

	if not reg_over:
		_status_lbl.text = "%d 정규시즌 진행 중 (%d/144경기) — 정규시즌 종료 후 포스트시즌이 열립니다." % [
			_league.season_year, _league.team_games_played(_league.user_team_id),
		]
		_series_score_lbl.text = "상위 5개 구단이 KBO 계단식 포스트시즌(와일드카드 → 준PO → PO → 한국시리즈)에 진출합니다. (8/15 이후 계약 외국인 제외)"
	elif pm.stage == PostseasonManager.RoundStage.NONE:
		_status_lbl.text = "%d 정규시즌 종료! '가을야구 개막'를 눌러 가을야구를 시작하세요." % _league.season_year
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
		var line:=s.replace(" (시리즈 ","  (").replace("★★★ ","").replace(" ★★★","")
		while line.length()>30:
			var split_at:=line.rfind(" ",30)
			if split_at<=0: split_at=30
			_series_log_list.add_item(line.left(split_at))
			line=line.substr(split_at).strip_edges()
		_series_log_list.add_item(line)
	if _series_log_list.item_count>0:
		_series_log_list.select(_series_log_list.item_count-1)
		_series_log_list.ensure_current_is_visible()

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


func celebrate() -> void:
	var pm:=_season_sim.postseason_mgr
	if pm.champion_team_id=="" or _league.gm_strategy.get("celebrated",0)==_league.season_year: return
	_league.gm_strategy.celebrated=_league.season_year
	var dlg:=AcceptDialog.new()
	add_child(dlg)
	dlg.ok_button_text="확인"
	dlg.title="%d 한국시리즈"%_league.season_year
	dlg.dialog_text="★  "+pm.champion_team_name+" 우승!\n"+str(pm.series_logs.back())
	dlg.get_label().horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	dlg.get_label().add_theme_font_size_override("font_size",30)
	dlg.get_ok_button().custom_minimum_size=Vector2(200,60)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(620,280),0.95)

func _on_start_ps() -> void:
	_season_sim.postseason_mgr.start_postseason(_league)
	GameSession.autosave_gm()
	refresh()


signal manage_fall(game: Dictionary)
func _on_play_next_game() -> void:
	var game := _season_sim.playoff_game()
	if _league.user_team_id in [game.home,game.away]:
		manage_fall.emit(game)
		return
	_season_sim.auto_fall()
	celebrate()
	GameSession.autosave_gm()
	refresh()


func _on_sim_all() -> void:
	for i in 32:
		if _season_sim.postseason_mgr.stage==PostseasonManager.RoundStage.FINISHED: break
		_season_sim.auto_fall()
	celebrate()
	GameSession.autosave_gm()
	refresh()


func _on_next_season() -> void:
	if _season_sim.postseason_mgr.stage!=PostseasonManager.RoundStage.FINISHED: return
	_season_sim.close_year()
	var res: Dictionary = _season_sim.postseason_mgr.advance_to_next_season(_league)
	_season_sim.autumn=null
	_season_sim.refresh_season_bounds()
	_season_sim.front_office_market.generate_draft_class(40)
	ClubOps.winter(_season_sim)
	_season_sim.news_log.append("[%d 시즌 개막!] 선수 %d명 연령+1, %d명 은퇴 처리 완료." % [
		int(res["next_year"]), int(res["aged"]), int(res["retired"]),
	])
	refresh()
	season_rolled_over.emit(int(res["next_year"]))
	GameSession.autosave_gm()
