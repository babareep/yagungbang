class_name ForeignManagerPanel
extends VBoxContainer
## KBO 리얼 외국인 선수 관리 UI (일반 3인 + 아시아쿼터 1인 + 단기 부상 대체 + 스카우팅 복권).

signal foreign_roster_changed(message: String)

var _league: LeagueState = null
var _season_sim: SeasonSimulator = null

var _rules_summary_label: Label = null
var _feedback_label: Label = null
var _current_list: ItemList = null
var _pool_list: ItemList = null

var _current_foreigners: Array[PlayerData] = []
var _showing_asian_pool: bool = false
var _pool_regular_btn: Button = null
var _pool_asian_btn: Button = null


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
	var summary_card: PanelContainer = PanelContainer.new()
	summary_card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.09, 0.14, 0.24, 0.96), Color(1.0, 0.82, 0.28, 0.55)))
	add_child(summary_card)

	var sum_vbox: VBoxContainer = VBoxContainer.new()
	summary_card.add_child(sum_vbox)
	_rules_summary_label = Label.new()
	_rules_summary_label.add_theme_font_size_override("font_size", 14)
	_rules_summary_label.text = "외국인 규정 요약 로딩 중..."
	sum_vbox.add_child(_rules_summary_label)

	_feedback_label = Label.new()
	_feedback_label.add_theme_color_override("font_color", Color(0.48, 0.95, 0.72, 1.0))
	_feedback_label.add_theme_font_size_override("font_size", 13)
	_feedback_label.text = "기존 외국인 선택 후 우측 스카우팅 후보를 선택하여 교체 또는 단기 부상 대체 영입을 실행하세요."
	sum_vbox.add_child(_feedback_label)

	# 좌우 2단 분할: 보유 외국인(3+1) vs 스카우팅 후보 풀
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)

	# 좌측: 보유 외국인
	var left_panel: PanelContainer = PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(left_panel)

	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_vbox)
	left_vbox.add_child(UiThemeHelper.make_section_title("보유 외국인(3) + 아시아쿼터(1) + 단기 대체 현황"))

	_current_list = ItemList.new()
	_current_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_current_list.add_theme_font_size_override("font_size", 13)
	left_vbox.add_child(_current_list)

	var left_btns: HBoxContainer = HBoxContainer.new()
	left_btns.add_theme_constant_override("separation", 8)
	left_vbox.add_child(left_btns)

	var end_temp_btn: Button = UiThemeHelper.make_button("단기대체 종료/복귀(교체0)", Color(0.20, 0.50, 0.74, 0.95), Vector2(180.0, 40.0))
	end_temp_btn.pressed.connect(func() -> void: _on_resolve_temp(false))
	left_btns.add_child(end_temp_btn)

	var convert_btn: Button = UiThemeHelper.make_button("단기대체 정식전환(교체1)", Color(0.72, 0.44, 0.14, 0.95), Vector2(180.0, 40.0))
	convert_btn.pressed.connect(func() -> void: _on_resolve_temp(true))
	left_btns.add_child(convert_btn)

	# 우측: 스카우팅 후보 풀
	var right_panel: PanelContainer = PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	body.add_child(right_panel)

	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_vbox)

	var pool_tabs: HBoxContainer = HBoxContainer.new()
	pool_tabs.add_theme_constant_override("separation", 8)
	right_vbox.add_child(pool_tabs)

	_pool_regular_btn = UiThemeHelper.make_button("일반 외국인 후보(신규 $100만)", Color(0.18, 0.48, 0.78, 0.95), Vector2(205.0, 36.0))
	_pool_regular_btn.pressed.connect(func() -> void:
		_showing_asian_pool = false
		refresh()
	)
	pool_tabs.add_child(_pool_regular_btn)

	_pool_asian_btn = UiThemeHelper.make_button("아시아쿼터 후보(신규 $20만)", Color(0.24, 0.36, 0.52, 0.95), Vector2(205.0, 36.0))
	_pool_asian_btn.pressed.connect(func() -> void:
		_showing_asian_pool = true
		refresh()
	)
	pool_tabs.add_child(_pool_asian_btn)

	var refresh_pool_btn: Button = UiThemeHelper.make_button("스카우팅 갱신", Color(0.30, 0.34, 0.44, 0.95), Vector2(110.0, 36.0))
	refresh_pool_btn.pressed.connect(func() -> void:
		if _season_sim != null:
			_season_sim.foreign_mgr.refresh_scouting_pools()
			_feedback_label.text = "해외 스카우팅 리포트 후보 풀을 새로고침했습니다."
			refresh()
	)
	pool_tabs.add_child(refresh_pool_btn)

	_pool_list = ItemList.new()
	_pool_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pool_list.add_theme_font_size_override("font_size", 13)
	right_vbox.add_child(_pool_list)

	var right_btns: HBoxContainer = HBoxContainer.new()
	right_btns.add_theme_constant_override("separation", 8)
	right_vbox.add_child(right_btns)

	var sign_btn: Button = UiThemeHelper.make_button("선택 후보 교체/영입 실행", Color(0.16, 0.58, 0.38, 0.96), Vector2(200.0, 42.0))
	sign_btn.pressed.connect(_on_sign_or_replace_pressed)
	right_btns.add_child(sign_btn)

	var temp_btn: Button = UiThemeHelper.make_button("6주+ 장기부상 단기대체 영입(월$10만)", Color(0.68, 0.28, 0.22, 0.96), Vector2(250.0, 42.0))
	temp_btn.pressed.connect(_on_sign_injury_temp_pressed)
	right_btns.add_child(temp_btn)


func refresh() -> void:
	if _league == null or _season_sim == null:
		return
	var tid: String = _league.user_team_id
	var sum: Dictionary = ForeignPlayerManager.get_team_foreign_summary(_league, tid)
	var regulars: Array[PlayerData] = sum["regulars"] as Array[PlayerData]
	var temps: Array[PlayerData] = sum["temps"] as Array[PlayerData]
	var asians: Array[PlayerData] = sum["asians"] as Array[PlayerData]

	var ps_open: bool = KboCalendar.is_on_or_before(
		_league.season_year,
		_league.current_day,
		GameConfig.FOREIGN_POSTSEASON_DEADLINE_MONTH,
		GameConfig.FOREIGN_POSTSEASON_DEADLINE_DAY
	)
	_rules_summary_label.text = "일반 외국인: %d/3 (투수 %d / 타자 %d, 동일포지션 최대 2) | 합산 샐러리캡: %s / $400만 | 교체 사용: %d/2 | 아시아쿼터: %d/1 (교체 %d/1) | PS마감(8/15): %s" % [
		regulars.size(),
		int(sum["regular_pitchers"]),
		int(sum["regular_batters"]),
		UiThemeHelper.format_usd(int(sum["regular_salary_usd"])),
		int(sum["replacements_used"]),
		asians.size(),
		int(sum["asian_replacements_used"]),
		"출전 가능" if ps_open else "마감 경과",
	]

	_current_foreigners.clear()
	_current_list.clear()
	for p: PlayerData in regulars:
		_current_foreigners.append(p)
		_add_current_item(p)
	for tp: PlayerData in temps:
		_current_foreigners.append(tp)
		_add_current_item(tp)
	for ap: PlayerData in asians:
		_current_foreigners.append(ap)
		_add_current_item(ap)

	_pool_list.clear()
	var pool: Array[Dictionary] = _season_sim.foreign_mgr.asian_pool if _showing_asian_pool else _season_sim.foreign_mgr.regular_pool
	for entry: Dictionary in pool:
		var cp: PlayerData = entry["player"] as PlayerData
		_pool_list.add_item("%-3s %s (%s, %d세) 추정 OVR %.0f | 요구 %s | 리포트: %s" % [
			cp.role_label(),
			cp.display_name,
			cp.nationality,
			cp.age,
			float(entry["scouted_ovr"]),
			UiThemeHelper.format_usd(int(entry["asking_usd"])),
			String(entry["risk_hint"]),
		])


func _add_current_item(p: PlayerData) -> void:
	var inj_txt: String = (" [부상 %d일]" % p.injury_days_remaining) if p.is_injured() else ""
	var ps_txt: String = "" if p.is_postseason_eligible() else " [PS불가]"
	var pen_txt: String = (" [적응실패 -%d]" % p.adaptation_penalty) if p.adaptation_penalty > 0 else ""
	_current_list.add_item("%s%-3s %s (%s) OVR %.0f | %s | 적응 %d%s%s%s" % [
		p.foreign_tag(),
		p.role_label(),
		p.display_name,
		p.nationality,
		p.overall(),
		UiThemeHelper.format_usd(p.foreign_contract_usd),
		p.adaptation,
		pen_txt,
		inj_txt,
		ps_txt,
	])


func _selected_current() -> PlayerData:
	var sel: PackedInt32Array = _current_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _current_foreigners.size():
		return null
	return _current_foreigners[sel[0]]


func _selected_pool_entry() -> Dictionary:
	var sel: PackedInt32Array = _pool_list.get_selected_items()
	var pool: Array[Dictionary] = _season_sim.foreign_mgr.asian_pool if _showing_asian_pool else _season_sim.foreign_mgr.regular_pool
	if sel.is_empty() or sel[0] >= pool.size():
		return {}
	return pool[sel[0]]


func _on_sign_or_replace_pressed() -> void:
	var entry: Dictionary = _selected_pool_entry()
	if entry.is_empty():
		_feedback_label.text = "우측 스카우팅 후보 풀에서 영입할 선수를 선택하세요."
		return
	var release_target: PlayerData = _selected_current()
	var offer: int = int(entry["asking_usd"])
	var res: Dictionary = {}
	if _showing_asian_pool:
		res = _season_sim.foreign_mgr.sign_or_replace_asian_quota(_league, _league.user_team_id, entry, release_target, offer, true)
	else:
		res = _season_sim.foreign_mgr.sign_or_replace_regular_foreign(_league, _league.user_team_id, entry, release_target, offer, true)
	_feedback_label.text = String(res["reason"])
	if bool(res["ok"]):
		FuturesAndFinanceManager.recalculate_team_finances(_league, _league.user_team_id)
		refresh()
		foreign_roster_changed.emit(String(res["reason"]))


func _on_sign_injury_temp_pressed() -> void:
	if _showing_asian_pool:
		_feedback_label.text = "단기 부상 대체 제도는 일반 외국인 후보 풀에서 영입합니다."
		return
	var injured: PlayerData = _selected_current()
	var entry: Dictionary = _selected_pool_entry()
	if injured == null or entry.is_empty():
		_feedback_label.text = "좌측에서 6주+ 장기 부상 외국인, 우측에서 동일 포지션군 대체 후보를 선택하세요."
		return
	var res: Dictionary = _season_sim.foreign_mgr.sign_injury_temp_foreign(_league, _league.user_team_id, injured, entry, GameConfig.INJURY_TEMP_FOREIGN_MONTHLY_CAP_USD)
	_feedback_label.text = String(res["reason"])
	if bool(res["ok"]):
		FuturesAndFinanceManager.recalculate_team_finances(_league, _league.user_team_id)
		refresh()
		foreign_roster_changed.emit(String(res["reason"]))


func _on_resolve_temp(convert_to_regular: bool) -> void:
	var temp_p: PlayerData = _selected_current()
	if temp_p == null or temp_p.foreign_category != PlayerData.ForeignCategory.FOREIGN_INJURY_TEMP:
		_feedback_label.text = "좌측 목록에서 [대체외] 단기 부상 대체 선수를 선택하세요."
		return
	var res: Dictionary = _season_sim.foreign_mgr.resolve_injury_temp_return(_league, _league.user_team_id, temp_p, convert_to_regular)
	_feedback_label.text = String(res["reason"])
	if bool(res["ok"]):
		FuturesAndFinanceManager.recalculate_team_finances(_league, _league.user_team_id)
		refresh()
		foreign_roster_changed.emit(String(res["reason"]))
