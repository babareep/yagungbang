class_name SabermetricsPanel
extends VBoxContainer
## 리그/팀 세이버메트릭스 기록실 (타자 wOBA/wRC+/WAR, 투수 WHIP/FIP/ERA+/WAR + 레이더 차트).

var _league: LeagueState = null
var _showing_pitchers: bool = false
var _team_only: bool = true
var _sort_metric_idx: int = 0 # 0=WAR, 1=AVG/ERA, 2=OPS/FIP
var _sort_btn: Button = null

var _summary_label: Label = null
var _table_list: ItemList = null
var _radar_chart: KboRadarChart = null
var _detail_label: Label = null
var _current_rows: Array[Dictionary] = []


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_build_ui()


func bind_session(league: LeagueState) -> void:
	_league = league
	refresh()


func _build_ui() -> void:
	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	add_child(bar)

	var bat_btn: Button = UiThemeHelper.make_button("타자 세이버메트릭스", Color(0.18, 0.46, 0.78, 0.95), Vector2(165.0, 38.0))
	bat_btn.pressed.connect(func() -> void:
		_showing_pitchers = false
		refresh()
	)
	bar.add_child(bat_btn)

	var pit_btn: Button = UiThemeHelper.make_button("투수 세이버메트릭스", Color(0.24, 0.36, 0.56, 0.95), Vector2(165.0, 38.0))
	pit_btn.pressed.connect(func() -> void:
		_showing_pitchers = true
		refresh()
	)
	bar.add_child(pit_btn)

	var scope_btn: Button = UiThemeHelper.make_button("범위: 우리 구단 ↔ 전체 리그", Color(0.22, 0.50, 0.40, 0.95), Vector2(205.0, 38.0))
	scope_btn.pressed.connect(func() -> void:
		_team_only = not _team_only
		refresh()
	)
	bar.add_child(scope_btn)

	_sort_btn = UiThemeHelper.make_button("정렬: WAR", Color(0.32, 0.36, 0.54, 0.95), Vector2(135.0, 38.0))
	_sort_btn.pressed.connect(func() -> void:
		_sort_metric_idx = (_sort_metric_idx + 1) % 3
		refresh()
	)
	bar.add_child(_sort_btn)

	_summary_label = Label.new()
	_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART # 길면 화면 밖으로 밀지 않고 줄을 바꾼다
	_summary_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36, 1.0))
	_summary_label.text = "파크팩터 1.00 통일 구장 기준"
	bar.add_child(_summary_label)

	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)

	var left_panel: PanelContainer = PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(left_panel)

	var left_v: VBoxContainer = VBoxContainer.new()
	left_v.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_v)
	left_v.add_child(UiThemeHelper.make_table_header("선수 (팀/포지션) | 경기/타석(이닝) | 주요 비율 스탯 | 세이버메트릭스(wOBA·wRC+ / FIP·ERA+) | WAR"))

	_table_list = ItemList.new()
	_table_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table_list.add_theme_font_size_override("font_size", 13)
	_table_list.item_selected.connect(_on_row_selected)
	left_v.add_child(_table_list)

	var right_panel: PanelContainer = PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(255.0, 0.0)
	right_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.06, 0.10, 0.16, 0.96)))
	body.add_child(right_panel)

	var r_vbox: VBoxContainer = VBoxContainer.new()
	r_vbox.add_theme_constant_override("separation", 6)
	right_panel.add_child(r_vbox)
	r_vbox.add_child(UiThemeHelper.make_section_title("선택 선수 능력치 & 세부지표"))

	_radar_chart = KboRadarChart.new()
	_radar_chart.custom_minimum_size = Vector2(225.0, 195.0)
	r_vbox.add_child(_radar_chart)

	_detail_label = Label.new()
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.add_theme_font_size_override("font_size", 13)
	_detail_label.text = "선수를 선택하면 세부 기록을 표시합니다."
	r_vbox.add_child(_detail_label)


func refresh() -> void:
	if _league == null:
		return
	var ctx: Dictionary = SabermetricsEngine.build_context(_league)
	_summary_label.text = "[%s] 리그 AVG %.3f | OPS %.3f | ERA %.2f | lgwOBA %.3f | FIP상수 %.2f" % [
		"우리 구단" if _team_only else "전체 리그 TOP",
		float(ctx["lg_avg"]),
		float(ctx["lg_obp"]) + float(ctx["lg_slg"]),
		float(ctx["lg_era"]),
		float(ctx["lg_woba"]),
		float(ctx["fip_constant"]),
	]

	_table_list.clear()
	_current_rows.clear()

	if not _showing_pitchers:
		var sort_names_b: Array[String] = ["정렬: WAR", "정렬: AVG", "정렬: wRC+"]
		_sort_btn.text = sort_names_b[_sort_metric_idx]
		var rows: Array[Dictionary] = SabermetricsEngine.batting_leaderboard(_league, ctx, false)
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if _sort_metric_idx == 1:
				return float(a["avg"]) > float(b["avg"])
			if _sort_metric_idx == 2:
				return float(a["wrc_plus"]) > float(b["wrc_plus"])
			return float(a["war"]) > float(b["war"])
		)
		for r: Dictionary in rows:
			if _team_only and String(r["team_id"]) != _league.user_team_id:
				continue
			_current_rows.append(r)
			var l: BattingLine = r["line"] as BattingLine
			_table_list.add_item("%s (%s/%s) G%d PA%d | %.3f/%.3f/%.3f | HR%d RBI%d SB%d | wOBA %.3f | wRC+ %.0f | WAR %.2f" % [
				String(r["name"]), String(r["team_id"]), String(r["pos"]),
				l.g, l.pa,
				float(r["avg"]), float(r["obp"]), float(r["slg"]),
				l.hr, l.rbi, l.sb,
				float(r["woba"]), float(r["wrc_plus"]), float(r["war"]),
			])
			if _current_rows.size() >= 45:
				break
	else:
		var sort_names_p: Array[String] = ["정렬: WAR", "정렬: ERA(낮은순)", "정렬: FIP(낮은순)"]
		_sort_btn.text = sort_names_p[_sort_metric_idx]
		var rows_p: Array[Dictionary] = SabermetricsEngine.pitching_leaderboard(_league, ctx, false)
		rows_p.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if _sort_metric_idx == 1:
				return float(a["era"]) < float(b["era"])
			if _sort_metric_idx == 2:
				return float(a["fip"]) < float(b["fip"])
			return float(a["war"]) > float(b["war"])
		)
		for rp: Dictionary in rows_p:
			if _team_only and String(rp["team_id"]) != _league.user_team_id:
				continue
			_current_rows.append(rp)
			var lp: PitchingLine = rp["line"] as PitchingLine
			_table_list.add_item("%s (%s/%s) G%d IP %s | %d승%d패 %dSV %dHLD | ERA %.2f WHIP %.2f K/9 %.1f | FIP %.2f ERA+ %.0f | WAR %.2f" % [
				String(rp["name"]), String(rp["team_id"]), String(rp["role"]),
				lp.g, lp.ip_display(),
				lp.w, lp.l, lp.sv, lp.hld,
				float(rp["era"]), float(rp["whip"]), float(rp["k9"]),
				float(rp["fip"]), float(rp["era_plus"]), float(rp["war"]),
			])
			if _current_rows.size() >= 45:
				break


func _on_row_selected(idx: int) -> void:
	if idx < 0 or idx >= _current_rows.size():
		return
	var r: Dictionary = _current_rows[idx]
	var p: PlayerData = _league.get_player(String(r["player_id"]))
	if p == null:
		return
	if p.is_pitcher():
		_radar_chart.set_stat_data(
			PackedStringArray(["구속", "제구", "구위", "변화", "체력", "위기"]),
			PackedFloat32Array([p.velocity, p.control, p.stuff, p.movement, p.stamina, p.composure])
		)
		var lp: PitchingLine = r["line"] as PitchingLine
		_detail_label.text = "%s (%s)\nIP: %s | K/9: %.2f | BB/9: %.2f | HR/9: %.2f\nERA: %.2f | FIP: %.2f | ERA+: %.0f\nWAR: %.2f" % [
			p.display_name, p.role_label(), lp.ip_display(),
			float(r["k9"]), float(r["bb9"]), float(r["hr9"]),
			float(r["era"]), float(r["fip"]), float(r["era_plus"]), float(r["war"]),
		]
	else:
		_radar_chart.set_stat_data(
			PackedStringArray(["컨택", "파워", "선구", "주루", "수비", "클러치"]),
			PackedFloat32Array([p.contact, p.power, p.eye, p.speed, p.fielding, p.clutch])
		)
		var lb: BattingLine = r["line"] as BattingLine
		_detail_label.text = "%s (%s)\nAVG %.3f | OBP %.3f | SLG %.3f | OPS %.3f\nBABIP %.3f | wOBA %.3f | wRC+ %.0f\n2B %d | 3B %d | HR %d | E %d | WAR %.2f" % [
			p.display_name, p.position,
			float(r["avg"]), float(r["obp"]), float(r["slg"]), float(r["ops"]),
			float(r["babip"]), float(r["woba"]), float(r["wrc_plus"]),
			lb.doubles, lb.triples, lb.hr, lb.e, float(r["war"]),
		]
