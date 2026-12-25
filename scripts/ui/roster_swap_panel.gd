class_name RosterSwapPanel
extends VBoxContainer
## 1·2군 로스터 관리 및 1군 말소 ↔ 2군 콜업 동시 스왑(1:1) UI.
## 10일 재등록 제한 카운트다운, 2군 자동 육성 경기수/잠재력, 웨이버 방출, 레이더 차트 연동.

signal roster_changed(message: String)

var _league: LeagueState = null
var _season_sim: SeasonSimulator = null

var _first_list: ItemList = null
var _second_list: ItemList = null
var _first_players: Array[PlayerData] = []
var _second_players: Array[PlayerData] = []

var _header_label: Label = null
var _status_label: Label = null
var _detail_label: Label = null
var _radar_chart: KboRadarChart = null
var _sort_mode: int = 0 # 0=종합OVR, 1=사기Morale, 2=잠재력POT
var _sort_btn: Button = null
var _swap_btn: Button = null
var _demote_btn: Button = null
var _promote_btn: Button = null
var _waive_btn: Button = null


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
	var top_bar: HBoxContainer = HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 12)
	add_child(top_bar)

	_header_label = UiThemeHelper.make_section_title("1·2군 로스터 관리 및 1:1 동시 스왑 (말소 후 10일 재등록 제한)")
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(_header_label)

	_status_label = Label.new()
	_status_label.text = "좌측(1군)과 우측(2군)에서 각각 1명을 선택해 동시 스왑하세요."
	_status_label.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0, 1.0))
	top_bar.add_child(_status_label)

	_sort_btn = UiThemeHelper.make_button("정렬: 종합OVR", Color(0.24, 0.36, 0.56, 0.95), Vector2(126.0, 34.0))
	_sort_btn.pressed.connect(func() -> void:
		_sort_mode = (_sort_mode + 1) % 3
		var names: Array[String] = ["정렬: 종합OVR", "정렬: 사기(Morale)", "정렬: 잠재력POT"]
		_sort_btn.text = names[_sort_mode]
		refresh()
	)
	top_bar.add_child(_sort_btn)

	# 메인 3열 (1군 리스트 | 2군 리스트 | 선택 선수 상세 & 레이더 차트)
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)

	# 1군 패널
	var left_panel: PanelContainer = PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 1.25
	left_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(left_panel)

	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_vbox)
	left_vbox.add_child(UiThemeHelper.make_section_title("1군 (등록 29 / 출장 27)", UiThemeHelper.COL_CYAN))
	left_vbox.add_child(UiThemeHelper.make_table_header("구분  포지션  이름(나이)  OVR | 사기 | 시즌 성적"))
	_first_list = ItemList.new()
	_first_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_first_list.add_theme_font_size_override("font_size", 13)
	_first_list.item_selected.connect(func(idx: int) -> void: _on_select_player(_first_players, idx))
	left_vbox.add_child(_first_list)

	# 2군(퓨처스) 패널
	var mid_panel: PanelContainer = PanelContainer.new()
	mid_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_panel.size_flags_stretch_ratio = 1.30
	mid_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(mid_panel)

	var mid_vbox: VBoxContainer = VBoxContainer.new()
	mid_vbox.add_theme_constant_override("separation", 6)
	mid_panel.add_child(mid_vbox)
	mid_vbox.add_child(UiThemeHelper.make_section_title("2군 · 부상자", UiThemeHelper.COL_EMERALD))
	mid_vbox.add_child(UiThemeHelper.make_table_header("구분  포지션  이름(나이)  OVR/POT | 2군경기 | 재등록 제한"))
	_second_list = ItemList.new()
	_second_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_second_list.add_theme_font_size_override("font_size", 13)
	_second_list.item_selected.connect(func(idx: int) -> void: _on_select_player(_second_players, idx))
	mid_vbox.add_child(_second_list)

	# 우측 상세 & 레이더 차트
	var right_panel: PanelContainer = PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(250.0, 0.0)
	right_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.06, 0.10, 0.16, 0.96)))
	body.add_child(right_panel)

	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_vbox)
	right_vbox.add_child(UiThemeHelper.make_section_title("선수 능력치"))

	_radar_chart = KboRadarChart.new()
	_radar_chart.custom_minimum_size = Vector2(220.0, 195.0)
	right_vbox.add_child(_radar_chart)

	_detail_label = Label.new()
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.add_theme_font_size_override("font_size", 13)
	_detail_label.text = "선수를 선택하면 상세 능력치와 10일 재등록 상태를 표시합니다."
	right_vbox.add_child(_detail_label)

	# 하단 액션 바
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	add_child(actions)

	_swap_btn = UiThemeHelper.make_button("1군 말소 ↔ 2군 콜업 (1:1 동시 스왑)", Color(0.14, 0.56, 0.40, 0.96), Vector2(280.0, 44.0))
	_swap_btn.pressed.connect(_on_swap_pressed)
	actions.add_child(_swap_btn)

	_demote_btn = UiThemeHelper.make_button("1군 말소 (10일 제한)", Color(0.62, 0.38, 0.14, 0.94), Vector2(160.0, 44.0))
	_demote_btn.pressed.connect(_on_demote_pressed)
	actions.add_child(_demote_btn)

	_promote_btn = UiThemeHelper.make_button("2군 콜업", Color(0.18, 0.44, 0.74, 0.94), Vector2(120.0, 44.0))
	_promote_btn.pressed.connect(_on_promote_pressed)
	actions.add_child(_promote_btn)

	_waive_btn = UiThemeHelper.make_button("웨이버 방출", Color(0.66, 0.16, 0.20, 0.94), Vector2(130.0, 44.0))
	_waive_btn.pressed.connect(_on_waive_pressed)
	actions.add_child(_waive_btn)


func refresh() -> void:
	if _league == null:
		return
	var tid: String = _league.user_team_id
	_first_players = _league.get_team_players(tid, PlayerData.RosterStatus.FIRST_TEAM)
	_first_players.sort_custom(_sort_roster)

	_second_players = _league.get_team_players(tid, PlayerData.RosterStatus.SECOND_TEAM)
	for il_p: PlayerData in _league.get_team_players(tid, PlayerData.RosterStatus.INJURED_LIST):
		_second_players.append(il_p)
	_second_players.sort_custom(_sort_roster)

	_header_label.text = "1·2군 로스터 관리 — 1군 %d/%d명 | 2군/부상 %d명" % [
		_first_players.size(),
		RosterRules.register_max(_league, _league.current_day),
		_second_players.size(),
	]

	_first_list.clear()
	for p: PlayerData in _first_players:
		var stat_str: String = _brief_season_stat(p)
		var pen_str: String = (" [적응-%d]" % p.adaptation_penalty) if p.adaptation_penalty > 0 else ""
		_first_list.add_item("%s%-3s %s (%d세) OVR %.0f | 사기%d | %s%s" % [
			p.foreign_tag(), p.role_label(), p.display_name, p.age, p.overall(), p.morale, stat_str, pen_str,
		])

	_second_list.clear()
	for p2: PlayerData in _second_players:
		var cd_str: String = ""
		if p2.is_injured():
			cd_str = "[부상 %d일]" % p2.injury_days_remaining
		else:
			var wait: int = RosterRules.days_until_eligible(p2, _league.current_day)
			cd_str = ("[재등록 D-%d]" % wait) if wait > 0 else "[등록 가능]"
		_second_list.add_item("%s%-3s %s (%d세) OVR %.0f/POT %d | 2군%dG %s" % [
			p2.foreign_tag(), p2.role_label(), p2.display_name, p2.age, p2.overall(), p2.potential, p2.futures_games, cd_str,
		])


func _sort_roster(a: PlayerData, b: PlayerData) -> bool:
	if _sort_mode == 1:
		return a.morale > b.morale
	if _sort_mode == 2:
		return a.potential > b.potential
	if a.is_pitcher() != b.is_pitcher():
		return a.is_pitcher()
	return a.overall() > b.overall()


func _brief_season_stat(p: PlayerData) -> String:
	if p.is_pitcher():
		var pl: PitchingLine = _league.get_pitching_line(p.player_id)
		if pl.outs > 0:
			return "ERA %.2f (%sIP)" % [pl.era(), pl.ip_display()]
		return "피로 %.0f%%" % p.fatigue
	var bl: BattingLine = _league.get_batting_line(p.player_id)
	if bl.pa > 0:
		return "AVG %.3f HR %d" % [bl.avg(), bl.hr]
	return "대기"


func _on_select_player(arr: Array[PlayerData], idx: int) -> void:
	if idx < 0 or idx >= arr.size():
		return
	var p: PlayerData = arr[idx]
	if p.is_pitcher():
		_radar_chart.set_stat_data(
			PackedStringArray(["구속", "제구", "구위", "변화", "체력", "위기"]),
			PackedFloat32Array([p.velocity, p.control, p.stuff, p.movement, p.stamina, p.composure])
		)
	else:
		_radar_chart.set_stat_data(
			PackedStringArray(["컨택", "파워", "선구", "주루", "수비", "클러치"]),
			PackedFloat32Array([p.contact, p.power, p.eye, p.speed, p.fielding, p.clutch])
		)
	var wait: int = RosterRules.days_until_eligible(p, _league.current_day)
	var status_txt: String = "1군 등록" if p.roster_status == PlayerData.RosterStatus.FIRST_TEAM else (
		"부상자 명단 (%d일 남음)" % p.injury_days_remaining if p.is_injured() else (
			"2군 (재등록까지 %d일)" % wait if wait > 0 else "2군 (즉시 콜업 가능)"
		)
	)
	_detail_label.text = "%s%s (%s, %d세)\n상태: %s\n종합 %.1f / 잠재력 %d | 사기 %d/100\n연봉: %s | 워크에식 %d\n2군 출장: %d경기" % [
		p.foreign_tag(), p.display_name, p.role_label(), p.age,
		status_txt, p.overall(), p.potential, p.morale,
		UiThemeHelper.format_krw_eok(p.annual_salary_krw), p.work_ethic, p.futures_games,
	]


func _selected_first() -> PlayerData:
	var sel: PackedInt32Array = _first_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _first_players.size():
		return null
	return _first_players[sel[0]]


func _selected_second() -> PlayerData:
	var sel: PackedInt32Array = _second_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _second_players.size():
		return null
	return _second_players[sel[0]]


func _on_swap_pressed() -> void:
	var down: PlayerData = _selected_first()
	var up: PlayerData = _selected_second()
	if down == null or up == null:
		_status_label.text = "1군 말소 대상과 2군 콜업 대상을 각각 선택해주세요."
		return
	var res: Dictionary = RosterRules.swap(_league, down, up, _league.current_day)
	_status_label.text = String(res["reason"])
	if bool(res["ok"]):
		refresh()
		roster_changed.emit(String(res["reason"]))


func _on_demote_pressed() -> void:
	var down: PlayerData = _selected_first()
	if down == null:
		_status_label.text = "말소할 1군 선수를 선택하세요."
		return
	var res: Dictionary = RosterRules.demote(down, _league.current_day)
	_status_label.text = String(res["reason"])
	if bool(res["ok"]):
		refresh()
		roster_changed.emit(String(res["reason"]))


func _on_promote_pressed() -> void:
	var up: PlayerData = _selected_second()
	if up == null:
		_status_label.text = "콜업할 2군 선수를 선택하세요."
		return
	# 부상 회복 완료된 IL 선수는 예외 복귀 허용
	if up.roster_status == PlayerData.RosterStatus.INJURED_LIST and not up.is_injured():
		if RosterRules.first_team_count(_league, _league.user_team_id) >= RosterRules.register_max(_league, _league.current_day):
			_status_label.text = "1군 29명이 가득 찼습니다. 먼저 1명을 말소하세요."
			return
		up.roster_status = PlayerData.RosterStatus.FIRST_TEAM
		var msg: String = "%s 부상 복귀 1군 등록 완료!" % up.display_name
		_status_label.text = msg
		refresh()
		roster_changed.emit(msg)
		return
	var res: Dictionary = RosterRules.promote(_league, up, _league.current_day)
	_status_label.text = String(res["reason"])
	if bool(res["ok"]):
		refresh()
		roster_changed.emit(String(res["reason"]))


func _on_waive_pressed() -> void:
	var target: PlayerData = _selected_first()
	if target == null:
		target = _selected_second()
	if target == null or _season_sim == null:
		_status_label.text = "웨이버 방출할 선수를 선택하세요."
		return
	var res: Dictionary = _season_sim.futures_finance_mgr.release_on_waivers(_league, target)
	_status_label.text = String(res["reason"])
	if bool(res["ok"]):
		FuturesAndFinanceManager.recalculate_team_finances(_league, _league.user_team_id)
		refresh()
		roster_changed.emit(String(res["reason"]))
