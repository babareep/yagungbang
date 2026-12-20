class_name FrontOfficePanel
extends VBoxContainer
## 프런트 오피스 통합 패널: 트레이드 협상 / FA 시장(A·B·C 보상 + 비딩) / 신인 드래프트 / 구단 재정 & 웨이버 영입.

signal market_action_completed(message: String)

var _league: LeagueState = null
var _season_sim: SeasonSimulator = null

const ClubOps=preload("res://scripts/sim/gm_operations.gd")
var _years:=OptionButton.new()
var _bonus:=OptionButton.new()
var _draft_heading: Label
var _sub_tabs: TabContainer = null
var _inbox: Button
var _feedback_label: Label = null

# 트레이드 UI
var _partner_option: OptionButton = null
var _user_trade_list: ItemList = null
var _partner_trade_list: ItemList = null
var _user_trade_pool: Array[PlayerData] = []
var _partner_trade_pool: Array[PlayerData] = []
var _partner_team_ids: Array[String] = []

# FA UI
var _fa_list: ItemList = null
var _fa_bid_spin: SpinBox = null

# 드래프트 UI
var _draft_list: ItemList = null

# 재정 & 자유계약 UI
var _finance_label: Label = null
var _waiver_pool_list: ItemList = null
var _waiver_players: Array[PlayerData] = []


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_build_ui()


func bind_session(league: LeagueState, season_sim: SeasonSimulator) -> void:
	_league = league
	_season_sim = season_sim
	_populate_partner_options()
	refresh()


func _build_ui() -> void:
	_feedback_label = Label.new()
	_feedback_label.text = "프런트 오피스: 트레이드, FA 비딩, 신인 드래프트, 구단 재정 및 자유계약 영입을 수행합니다."
	_feedback_label.add_theme_color_override("font_color", Color(0.55, 0.94, 0.76, 1.0))
	add_child(_feedback_label)

	_sub_tabs = TabContainer.new()
	_sub_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_sub_tabs)

	_build_trade_tab()
	_build_fa_tab()
	_build_draft_tab()
	_build_finance_tab()


func _build_trade_tab() -> void:
	var tab: VBoxContainer = VBoxContainer.new()
	tab.name = "구단 간 트레이드"
	tab.add_theme_constant_override("separation", 8)
	_sub_tabs.add_child(tab)

	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	tab.add_child(top)
	top.add_child(UiThemeHelper.make_section_title("협상 상대 구단:"))
	_partner_option = OptionButton.new()
	_partner_option.custom_minimum_size = Vector2(210.0, 36.0)
	_partner_option.item_selected.connect(func(_i: int) -> void: _refresh_trade_lists())
	top.add_child(_partner_option)

	var propose_btn: Button = UiThemeHelper.make_button("교환 제안 · 각 2명까지", Color(0.16, 0.56, 0.40, 0.95), Vector2(224, 58))
	propose_btn.pressed.connect(_on_propose_trade)
	top.add_child(propose_btn)
	_inbox = UiThemeHelper.make_button("받은 제안",UiThemeHelper.COBALT,Vector2(260,58))
	_inbox.pressed.connect(_incoming)
	top.add_child(_inbox)
	_partner_option.custom_minimum_size.y = 58
	propose_btn.custom_minimum_size.y = 58

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 10)
	tab.add_child(split)

	var lp: PanelContainer = PanelContainer.new()
	lp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lp.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	split.add_child(lp)
	var lv: VBoxContainer = VBoxContainer.new()
	lp.add_child(lv)
	lv.add_child(UiThemeHelper.make_section_title("우리가 내줄 선수"))
	_user_trade_list = ItemList.new()
	_user_trade_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_user_trade_list.add_theme_font_size_override("font_size", 13)
	lv.add_child(_user_trade_list)

	var rp: PanelContainer = PanelContainer.new()
	rp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rp.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	split.add_child(rp)
	var rv: VBoxContainer = VBoxContainer.new()
	rp.add_child(rv)
	rv.add_child(UiThemeHelper.make_section_title("상대가 내줄 선수"))
	_partner_trade_list = ItemList.new()
	_partner_trade_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_partner_trade_list.add_theme_font_size_override("font_size", 13)
	rv.add_child(_partner_trade_list)
	for list in [_user_trade_list,_partner_trade_list]:
		list.select_mode = ItemList.SELECT_TOGGLE
		list.add_theme_font_size_override("font_size",18)
		list.add_theme_constant_override("v_separation",21)
		list.get_v_scroll_bar().custom_minimum_size.x = 28


func _build_fa_tab() -> void:
	var tab: VBoxContainer = VBoxContainer.new()
	tab.name = "FA 시장 (비딩·보상)"
	tab.add_theme_constant_override("separation", 8)
	_sub_tabs.add_child(tab)

	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	tab.add_child(top)
	top.add_child(UiThemeHelper.make_section_title("4년 환산액(억)"))
	_fa_bid_spin = SpinBox.new()
	_fa_bid_spin.min_value = 5.0
	_fa_bid_spin.max_value = 180.0
	_fa_bid_spin.step = 1.0
	_fa_bid_spin.value = 40.0
	_fa_bid_spin.custom_minimum_size = Vector2(120.0, 36.0)
	top.add_child(_fa_bid_spin)

	var bid_btn: Button = UiThemeHelper.make_button("조건 확인", Color(0.18, 0.50, 0.80, 0.95), Vector2(180.0, 60.0))
	bid_btn.pressed.connect(_on_fa_bid)
	top.add_child(bid_btn)

	for selector in [_years,_bonus]:
		selector.custom_minimum_size=Vector2(172,60)
		selector.add_theme_font_size_override("font_size",21)
		top.add_child(selector)
	for year in range(1,7): _years.add_item("%d년 계약"%year)
	_years.select(3)
	for rate in [0,10,20]: _bonus.add_item("계약금 %d%%"%rate)

	_fa_list = ItemList.new()
	_fa_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fa_list.add_theme_font_size_override("font_size", 20)
	_fa_list.add_theme_constant_override("v_separation",26)
	_fa_list.get_v_scroll_bar().custom_minimum_size.x=32
	_fa_list.item_selected.connect(_on_fa_selected)
	tab.add_child(_fa_list)


func _build_draft_tab() -> void:
	var tab: VBoxContainer = VBoxContainer.new()
	tab.name = "신인 드래프트"
	tab.add_theme_constant_override("separation", 8)
	_sub_tabs.add_child(tab)

	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	tab.add_child(top)
	_draft_heading=UiThemeHelper.make_section_title("신인 드래프트")
	top.add_child(_draft_heading)

	var pick_btn: Button = UiThemeHelper.make_big_button("지명 · 계약금 5천만원", Color(0.18, 0.56, 0.38, 0.95), Vector2(270,60),21)
	pick_btn.pressed.connect(_on_draft_pick)
	top.add_child(pick_btn)

	var scout := UiThemeHelper.make_big_button("조사 · 500만원",UiThemeHelper.COBALT,Vector2(230,60),21)
	top.add_child(scout)
	scout.pressed.connect(func() -> void:
		var sel := _draft_list.get_selected_items()
		if sel.is_empty(): return
		var row: Dictionary = _season_sim.front_office_market.draft_class[sel[0]]
		var team := _league.get_team(_league.user_team_id)
		if row.drafted_by!="" or row.get("seen",false) or team.cash_krw<5000000:
			_feedback_label.text="이미 지명된 선수입니다." if row.drafted_by!="" else ("이미 조사한 선수입니다." if row.get("seen",false) else "조사 비용 500만원이 부족합니다.")
			return
		team.cash_krw-=5000000
		row.seen=true
		market_action_completed.emit(row.player.display_name+" 조사 완료")
		_refresh_draft_list()
		_draft_list.select(sel[0])
		_draft_list.ensure_current_is_visible())
	_draft_list = ItemList.new()
	_draft_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_draft_list.add_theme_font_size_override("font_size",21)
	_draft_list.add_theme_constant_override("v_separation",28)
	tab.add_child(_draft_list)


func _build_finance_tab() -> void:
	var tab: VBoxContainer = VBoxContainer.new()
	tab.name = "구단 재정 & 자유계약"
	tab.add_theme_constant_override("separation", 8)
	_sub_tabs.add_child(tab)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.08, 0.14, 0.22, 0.95)))
	tab.add_child(card)

	_finance_label = Label.new()
	_finance_label.add_theme_font_size_override("font_size", 14)
	_finance_label.text = "구단 재정 요약 로딩 중..."
	card.add_child(_finance_label)

	var fa_bar: HBoxContainer = HBoxContainer.new()
	fa_bar.add_theme_constant_override("separation", 10)
	tab.add_child(fa_bar)
	fa_bar.add_child(UiThemeHelper.make_section_title("자유계약 선수 (바로 영입)"))
	var sign_waiver_btn: Button = UiThemeHelper.make_button("선택 자유계약 선수 영입(연봉 5,000만)", Color(0.18, 0.52, 0.78, 0.95), Vector2(260.0, 36.0))
	sign_waiver_btn.pressed.connect(_on_sign_waiver_player)
	fa_bar.add_child(sign_waiver_btn)

	_waiver_pool_list = ItemList.new()
	_waiver_pool_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_waiver_pool_list.add_theme_font_size_override("font_size", 13)
	tab.add_child(_waiver_pool_list)


func _populate_partner_options() -> void:
	_partner_option.clear()
	_partner_team_ids.clear()
	if _league == null:
		return
	for t: TeamData in _league.teams:
		if t.team_id == _league.user_team_id:
			continue
		_partner_option.add_item("%s (%d승 %d패)" % [t.team_name, t.wins, t.losses])
		_partner_team_ids.append(t.team_id)


func refresh() -> void:
	if _league == null or _season_sim == null:
		return
	var offer := FrontOfficeMarket.pending_offer(_league)
	_inbox.visible = not offer.is_empty()
	if _inbox.visible: UiIcons.set_text(_inbox,_league.get_team(offer.team).short_name+" 제안 보기")
	_refresh_trade_lists()
	_refresh_fa_list()
	_refresh_draft_list()
	_refresh_finance_and_waivers()


func _refresh_trade_lists() -> void:
	_user_trade_pool.clear()
	_partner_trade_pool.clear()
	_user_trade_list.clear()
	_partner_trade_list.clear()
	if _league == null:
		return

	for p: PlayerData in _league.get_team_players(_league.user_team_id, -1):
		if p.foreign_category == PlayerData.ForeignCategory.DOMESTIC and p.roster_status in [PlayerData.RosterStatus.FIRST_TEAM,PlayerData.RosterStatus.SECOND_TEAM]:
			_user_trade_pool.append(p)
	_user_trade_pool.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.overall() > b.overall())
	for p: PlayerData in _user_trade_pool:
		_user_trade_list.add_item("%-3s %s (%d세) OVR %.0f / POT %d | 가치 %.0f" % [
			p.role_label(), p.display_name, p.age, p.overall(), p.potential,
			FrontOfficeMarket.evaluate_player_trade_value(p, false, false),
		] + (" · 보장 %d년" % (ClubOps.guaranteed(_league,p)-_league.season_year+1) if ClubOps.guaranteed(_league,p)>=_league.season_year else ""))

	var sel_idx: int = _partner_option.selected
	if sel_idx < 0 or sel_idx >= _partner_team_ids.size():
		return
	var partner_id: String = _partner_team_ids[sel_idx]
	for p2: PlayerData in _league.get_team_players(partner_id, -1):
		if p2.foreign_category == PlayerData.ForeignCategory.DOMESTIC and p2.roster_status in [PlayerData.RosterStatus.FIRST_TEAM,PlayerData.RosterStatus.SECOND_TEAM]:
			_partner_trade_pool.append(p2)
	_partner_trade_pool.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.overall() > b.overall())
	for p2: PlayerData in _partner_trade_pool:
		_partner_trade_list.add_item("%-3s %s (%d세) OVR %.0f / POT %d | 가치 %.0f" % [
			p2.role_label(), p2.display_name, p2.age, p2.overall(), p2.potential,
			FrontOfficeMarket.evaluate_player_trade_value(p2, false, false),
		] + (" · 보장 %d년" % (ClubOps.guaranteed(_league,p2)-_league.season_year+1) if ClubOps.guaranteed(_league,p2)>=_league.season_year else ""))


func _refresh_fa_list() -> void:
	_fa_list.clear()
	for entry: Dictionary in _season_sim.front_office_market.fa_market:
		var p: PlayerData = entry["player"] as PlayerData
		var top_id: String = String(entry["top_bidder_id"])
		var status: String = "[계약완료: %s]" % top_id if bool(entry["signed"]) else (
			"최고입찰 %s (%d억)" % [top_id, int(int(entry["top_bid_krw"]) / 100_000_000)] if not top_id.is_empty() else "입찰 대기"
		)
		_fa_list.add_item("[%s등급] %-3s %s (%d세, 원소속:%s) OVR %.0f | 요구 %d억 | %s" % [
			String(entry["grade"]), p.role_label(), p.display_name, p.age, String(entry["origin_team_id"]),
			p.overall(), int(int(entry["ask_total_krw"]) / 100_000_000), status,
		])


func _refresh_draft_list() -> void:
	_draft_list.clear()
	var error_band:=10-_league.facility("스카우트")-ClubOps.coach(_league,"스카우트")
	var order: Array=_league.gm_strategy.get("draft_order",_league.teams.map(func(t):return t.team_id))
	var picks:=_season_sim.front_office_market.draft_class.filter(func(r): return r.drafted_by==_league.user_team_id).size()
	_draft_heading.text="%d라운드 · %d순위"%[picks+1,order.find(_league.user_team_id)+1] if picks<4 and _season_sim.front_office_market.draft_class.any(func(x):return x.drafted_by=="") else "지명 종료"
	for entry: Dictionary in _season_sim.front_office_market.draft_class:
		var p: PlayerData = entry["player"] as PlayerData
		var by: String = String(entry["drafted_by"])
		var tag: String = "[미지명]" if by=="미지명" else ("[지명완료: %s]" % by if not by.is_empty() else "[지명 가능]")
		_draft_list.add_item("%s %-3s %s (%s, %d세) 예상 종합 %.0f  ·  잠재력 %s" % [
			tag, p.role_label(), p.display_name, String(entry["school"]), p.age,
			float(entry["scouted_ovr"]), ("%d · %s"%[p.potential,PlayerTalent.curve_name(p)]) if entry.get("seen",false) else ("%d~%d"%[maxi(1,int(entry.scouted_pot)-error_band),mini(99,int(entry.scouted_pot)+error_band)]),
		])


func _refresh_finance_and_waivers() -> void:
	var fin: Dictionary = FuturesAndFinanceManager.recalculate_team_finances(_league, _league.user_team_id)
	_finance_label.text = "구단주 예산 한도: %s  |  보유 현금: %s  |  예산 잔여: %s\n수입 — 스폰서: %s  +  시즌 티켓 수익: %s\n지출 — 국내 연봉: %s  +  외국인/아시아쿼터: %s  =  총연봉 %s" % [
		UiThemeHelper.format_krw_eok(int(fin.get("budget_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("cash_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("budget_remaining_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("sponsor_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("ticket_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("domestic_payroll_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("foreign_payroll_krw", 0))),
		UiThemeHelper.format_krw_eok(int(fin.get("total_payroll_krw", 0))),
	]

	_waiver_players.clear()
	_waiver_pool_list.clear()
	for pid: String in _league.players.keys():
		var p: PlayerData = _league.players[pid] as PlayerData
		if p.roster_status == PlayerData.RosterStatus.FREE_AGENT and p.foreign_category == PlayerData.ForeignCategory.DOMESTIC:
			_waiver_players.append(p)
	_waiver_players.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.overall() > b.overall())
	for wp: PlayerData in _waiver_players:
		_waiver_pool_list.add_item("%-3s %s (%d세) OVR %.0f / POT %d" % [wp.role_label(), wp.display_name, wp.age, wp.overall(), wp.potential])


func _on_propose_trade() -> void:
	var u_sel: PackedInt32Array = _user_trade_list.get_selected_items()
	var p_sel: PackedInt32Array = _partner_trade_list.get_selected_items()
	var part_idx: int = _partner_option.selected
	if u_sel.is_empty() or p_sel.is_empty() or part_idx < 0 or u_sel.size()>2 or p_sel.size()>2:
		_feedback_label.text = "우리 선수와 상대 구단 선수를 각각 1~2명 선택하세요."
		return
	var u_offers: Array[PlayerData] = []
	for i in u_sel: u_offers.append(_user_trade_pool[i])
	var p_targets: Array[PlayerData] = []
	for i in p_sel: p_targets.append(_partner_trade_pool[i])
	var res: Dictionary = _season_sim.front_office_market.propose_trade(
		_league, _league.user_team_id, _partner_team_ids[part_idx], u_offers, p_targets
	)
	_feedback_label.text = String(res["reason"])
	if bool(res.get("accepted", false)):
		refresh()
		market_action_completed.emit(String(res["reason"]))


func _on_fa_selected(idx: int) -> void:
	if idx < 0 or idx >= _season_sim.front_office_market.fa_market.size():
		return
	var entry: Dictionary = _season_sim.front_office_market.fa_market[idx]
	var min_eok: int = maxi(int(int(entry["ask_total_krw"]) / 100_000_000), int(int(entry["top_bid_krw"]) / 100_000_000) + 1)
	_fa_bid_spin.value = float(min_eok)


func _on_fa_bid() -> void:
	var sel: PackedInt32Array = _fa_list.get_selected_items()
	if sel.is_empty():
		_feedback_label.text = "입찰할 FA 선수를 선택하세요."
		return
	var entry: Dictionary = _season_sim.front_office_market.fa_market[sel[0]]
	var offer_krw: int = int(_fa_bid_spin.value) * 100_000_000
	if entry.signed: return
	var years:=_years.selected+1
	var rate:=_bonus.selected*10
	var total:=offer_krw*years/4.0
	var upfront:=total*rate/100.0
	var tid:=_league.user_team_id
	var pool:=FrontOfficeMarket.protection_pool(_league,tid)
	var comp:=FrontOfficeMarket.get_fa_compensation_summary(entry.grade,entry.player.annual_salary_krw)
	var count:=mini(pool.size(),comp.protected_count) if entry.origin_team_id!=tid and comp.needs_comp_player else 0
	var keep:=pool.slice(0,count).map(func(p):return p.player_id)
	var dlg:=ConfirmationDialog.new()
	add_child(dlg)
	dlg.ok_button_text="계약 제시"
	dlg.cancel_button_text="취소"
	for btn in [dlg.get_ok_button(),dlg.get_cancel_button()]: btn.custom_minimum_size=Vector2(180,58)
	var box:=VBoxContainer.new()
	dlg.add_child(box)
	box.add_child(UiThemeHelper.make_b_label("%s  %d년 %.2f억  ·  계약금 %.2f억  ·  연봉 %.2f억"%[entry.player.display_name,years,total/1e8,upfront/1e8,(total-upfront)/years/1e8],23,Color.WHITE))
	box.add_child(UiThemeHelper.make_b_label("잔류 · 보상 없음" if entry.origin_team_id==tid else "보상금 %.2f억   ·   보호 %d명   ·   선택으로 보호 변경"%[comp.cash_krw/1e8,count],21,Color.GOLD))
	var list:=ItemList.new()
	if count:
		box.add_child(list)
		list.size_flags_vertical=Control.SIZE_EXPAND_FILL
		list.add_theme_font_size_override("font_size",22)
		list.add_theme_constant_override("v_separation",27)
		list.get_v_scroll_bar().custom_minimum_size.x=32
		list.item_selected.connect(func(i: int):
			var id:=pool[i].player_id
			if id in keep: keep.erase(id)
			else: keep.append(id)
			list.set_item_text(i,_protected_text(pool[i],keep))
			list.deselect_all()
			dlg.title="보호 명단   %d / %d   ·   인원을 맞춰 주세요"%[keep.size(),count]
			dlg.get_ok_button().disabled=keep.size()!=count)
		for p in pool: list.add_item(_protected_text(p,keep))
	else: list.free()
	dlg.title="계약 확인 · 보호 대상은 종합 순으로 자동 추천"
	dlg.confirmed.connect(func():
		var res:=_season_sim.front_office_market.place_fa_bid(_league,tid,entry,offer_krw,years,rate,keep)
		if res.ok: market_action_completed.emit(res.reason)
		_feedback_label.text=res.reason)
	dlg.visibility_changed.connect(func():
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(940,570 if count else 250),0.94)

func _protected_text(p: PlayerData,keep: Array) -> String:
	return "%s    %s %s  ·  %d세   종합 %d   잠재력 %d"%["[보호]" if p.player_id in keep else "[제외]",p.role_label(),p.display_name,p.age,p.overall(),p.potential]

func _on_draft_pick() -> void:
	var sel: PackedInt32Array = _draft_list.get_selected_items()
	if sel.is_empty():
		_feedback_label.text = "지명할 신인 유망주를 선택하세요."
		return
	var entry: Dictionary = _season_sim.front_office_market.draft_class[sel[0]]
	var res: Dictionary = _season_sim.front_office_market.draft_rookie_for_team(_league, _league.user_team_id, entry)
	market_action_completed.emit(String(res["reason"]))
	_feedback_label.text = String(res["reason"])


func _on_sign_waiver_player() -> void:
	var sel: PackedInt32Array = _waiver_pool_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _waiver_players.size():
		_feedback_label.text = "영입할 자유계약 선수를 선택하세요."
		return
	var res: Dictionary = _season_sim.futures_finance_mgr.sign_free_agent_domestic(_league, _league.user_team_id, _waiver_players[sel[0]], 50_000_000)
	_feedback_label.text = String(res["reason"])
	if bool(res["ok"]):
		refresh()
		market_action_completed.emit(String(res["reason"]))

func _incoming() -> void:
	var offer := FrontOfficeMarket.pending_offer(_league)
	if offer.is_empty(): return
	var give := _league.get_player(offer.give)
	var take := _league.get_player(offer.take)
	var dlg := ConfirmationDialog.new()
	add_child(dlg)
	dlg.title = _league.get_team(offer.team).team_name+" · "+offer.reason
	var rows := PackedStringArray()
	var outgoing: Array[PlayerData] = [give]
	var incoming: Array[PlayerData] = [take]
	if offer.has("extra"):
		outgoing.append(_league.get_player(offer.extra[0]))
		incoming.append(_league.get_player(offer.extra[1]))
	for p: PlayerData in outgoing+incoming:
		rows.append("%s   %s %s   %d세   OVR %d   잠재력 %d"%["보낼 선수" if p in outgoing else "받을 선수",p.role_label(),p.display_name,p.age,p.overall(),p.potential])
	rows.append("보류 시 남은 기간 %d일 · 등록 변경 시 취소"%int(offer.until-_league.current_day))
	dlg.dialog_text = "\n\n".join(rows)
	dlg.get_label().add_theme_font_size_override("font_size",22)
	dlg.ok_button_text = "수락"
	dlg.cancel_button_text = "보류"
	var reject := dlg.add_button("거절",true,"decline")
	for btn in [reject,dlg.get_ok_button(),dlg.get_cancel_button()]: btn.custom_minimum_size = Vector2(170,62)
	dlg.custom_action.connect(func(_key: String) -> void:
		_league.gm_strategy.erase("offer")
		dlg.hide()
		refresh()
		GameSession.autosave_gm())
	dlg.confirmed.connect(func() -> void:
		if FrontOfficeMarket.pending_offer(_league)!=offer: return
		var result := _season_sim.front_office_market.propose_trade(_league,_league.user_team_id,offer.team,outgoing,incoming)
		_league.gm_strategy.erase("offer")
		_feedback_label.text = result.reason
		refresh()
		market_action_completed.emit(result.reason))
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(850,420 if offer.has("extra") else 330),0.95)
