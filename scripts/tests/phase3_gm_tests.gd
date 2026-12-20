extends Node
## Phase 3 통합 자동 테스트:
## 1) KBO 외국인 3인 규정 (동일포지션 최대2, 신규 $100만, 합산 $400만, 시즌교체 2회, 8/15 PS 마감)
## 2) 단기 부상 대체 외국인 (6주+ 장기부상 미차감 영입, 월 $10만, 복귀 종료 vs 정식전환 교체 1회 차감)
## 3) 아시아쿼터 (신규 $20만, 연 1회 교체, 3+1=4명 동시 출장)
## 4) 2군 자동 성장, 구단 재정, 웨이버/FA/트레이드/드래프트
## 5) MainLobbyScene & GmDashboardScene UI 인스턴스화 무결성 검증

var _passed: int = 0
var _failed: int = 0


func _ready() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + msg)
		print("  [FAIL] ", msg)


func _run() -> void:
	_test_foreign_rules()
	_test_injury_temp_foreign()
	_test_asian_quota_rules()
	_test_futures_finance_and_market()
	await _test_ui_scenes()
	print("=== PHASE 3 TESTS: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _find_pool_entry(pool: Array[Dictionary], want_pitcher: bool) -> Dictionary:
	for e: Dictionary in pool:
		var p: PlayerData = e["player"] as PlayerData
		if p != null and p.is_pitcher() == want_pitcher:
			return e
	return {}


func _test_foreign_rules() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(3001)
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 3002)
	var tid: String = lg.teams[0].team_id
	var mgr: ForeignPlayerManager = sim.foreign_mgr

	var sum: Dictionary = ForeignPlayerManager.get_team_foreign_summary(lg, tid)
	var regs: Array[PlayerData] = sum["regulars"] as Array[PlayerData]
	_check(regs.size() == 3, "초기 일반 외국인 3명 보유")

	# 신규 상한 100만 달러 초과 거부
	var cand_same: Dictionary = _find_pool_entry(mgr.regular_pool, regs[0].is_pitcher())
	var res_cap: Dictionary = mgr.sign_or_replace_regular_foreign(lg, tid, cand_same, regs[0], 1_200_000, true)
	_check(not bool(res_cap["ok"]), "신규 외국인 $100만 초과 거부")

	# 1차 교체 성공 (동일 포지션군)
	var res_r1: Dictionary = mgr.sign_or_replace_regular_foreign(lg, tid, cand_same, regs[0], int(cand_same["asking_usd"]), true)
	_check(bool(res_r1["ok"]), "1차 일반 외국인 교체 성공: " + String(res_r1["reason"]))
	_check(lg.get_team(tid).foreign_replacements_used == 1, "교체 횟수 1회 차감")

	# 8월 15일 이후 날짜로 이동 후 2차 교체 -> 포스트시즌 출전 불가 확인
	lg.current_day = KboCalendar.day_index_of(lg.season_year, 8, 20)
	var cand2: Dictionary = _find_pool_entry(mgr.regular_pool, regs[1].is_pitcher())
	var res_r2: Dictionary = mgr.sign_or_replace_regular_foreign(lg, tid, cand2, regs[1], int(cand2["asking_usd"]), true)
	_check(bool(res_r2["ok"]), "2차 일반 외국인 교체 성공")
	var signed_late: PlayerData = res_r2.get("player", null) as PlayerData
	_check(signed_late != null and not signed_late.is_postseason_eligible(), "8월 15일 이후 계약 선수 PS 출전 불가 판정")

	# 3차 교체 시도 -> 시즌 2회 제한 초과 거부
	var cand3: Dictionary = _find_pool_entry(mgr.regular_pool, regs[2].is_pitcher())
	var res_r3: Dictionary = mgr.sign_or_replace_regular_foreign(lg, tid, cand3, regs[2], int(cand3["asking_usd"]), true)
	_check(not bool(res_r3["ok"]), "시즌 외국인 교체 2회 초과 거부")
	print("[TEST 1] KBO 일반 외국인 규정 OK")


func _test_injury_temp_foreign() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(3010)
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 3011)
	var tid: String = lg.teams[0].team_id
	var mgr: ForeignPlayerManager = sim.foreign_mgr
	var regs: Array[PlayerData] = ForeignPlayerManager.get_team_foreign_summary(lg, tid)["regulars"] as Array[PlayerData]
	var target: PlayerData = regs[0]
	var cand: Dictionary = _find_pool_entry(mgr.regular_pool, target.is_pitcher())

	# 3주 부상 -> 단기 대체 거부
	RosterRules.place_on_injured_list(target, 21)
	var fail_short: Dictionary = mgr.sign_injury_temp_foreign(lg, tid, target, cand, 100_000)
	_check(not bool(fail_short["ok"]), "6주(42일) 미만 부상 시 단기 대체 거부")

	# 7주(49일) 장기 부상 -> 월 12만 달러 초과 거부 -> 월 10만 달러 성공(교체 횟수 미차감!)
	target.injury_days_remaining = 49
	var fail_cap: Dictionary = mgr.sign_injury_temp_foreign(lg, tid, target, cand, 120_000)
	_check(not bool(fail_cap["ok"]), "단기 부상 대체 월 $10만 상한 초과 거부")

	var ok_temp: Dictionary = mgr.sign_injury_temp_foreign(lg, tid, target, cand, 100_000)
	_check(bool(ok_temp["ok"]), "6주+ 장기 부상 단기 대체 영입 성공")
	_check(lg.get_team(tid).foreign_replacements_used == 0, "단기 부상 대체 시 정규 교체 횟수 미차감(0회 유지)")
	var temp_p: PlayerData = ok_temp["player"] as PlayerData

	# 원소속 복귀 시 단기 계약 종료 선택 -> 교체 횟수 여전히 0
	var end_res: Dictionary = mgr.resolve_injury_temp_return(lg, tid, temp_p, false)
	_check(bool(end_res["ok"]), "단기 대체 계약 종료 & 원소속 복귀 성공")
	_check(lg.get_team(tid).foreign_replacements_used == 0, "계약 종료 복귀 후 교체 횟수 0 유지")

	# 다시 장기 부상 -> 단기 영입 -> 정식 전환 선택 -> 교체 횟수 1회 차감 검증
	RosterRules.place_on_injured_list(target, 50)
	var cand2: Dictionary = _find_pool_entry(mgr.regular_pool, target.is_pitcher())
	var ok_temp2: Dictionary = mgr.sign_injury_temp_foreign(lg, tid, target, cand2, 90_000)
	var temp_p2: PlayerData = ok_temp2["player"] as PlayerData
	var conv_res: Dictionary = mgr.resolve_injury_temp_return(lg, tid, temp_p2, true)
	_check(bool(conv_res["ok"]), "단기 대체 정식 외국인 전환 성공")
	_check(lg.get_team(tid).foreign_replacements_used == 1, "정식 전환 시 정규 교체 1회 차감")
	print("[TEST 2] 단기 부상 대체 외국인 제도 OK")


func _test_asian_quota_rules() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(3020)
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 3021)
	var tid: String = lg.teams[0].team_id
	var mgr: ForeignPlayerManager = sim.foreign_mgr
	var asians: Array[PlayerData] = ForeignPlayerManager.get_team_foreign_summary(lg, tid)["asians"] as Array[PlayerData]
	_check(asians.size() == 1, "초기 아시아쿼터 1명 보유")

	# 20만 달러 초과 거부
	var a_cand1: Dictionary = mgr.asian_pool[0]
	var fail_a: Dictionary = mgr.sign_or_replace_asian_quota(lg, tid, a_cand1, asians[0], 250_000, true)
	_check(not bool(fail_a["ok"]), "아시아쿼터 신규 $20만 상한 초과 거부")

	# 1회 교체 성공
	var ok_a1: Dictionary = mgr.sign_or_replace_asian_quota(lg, tid, a_cand1, asians[0], int(a_cand1["asking_usd"]), true)
	_check(bool(ok_a1["ok"]), "아시아쿼터 1회 교체 성공")
	var new_asian: PlayerData = ok_a1["player"] as PlayerData

	# 2회 교체 거부 (연 1회 제한)
	var a_cand2: Dictionary = mgr.asian_pool[0]
	var fail_a2: Dictionary = mgr.sign_or_replace_asian_quota(lg, tid, a_cand2, new_asian, int(a_cand2["asking_usd"]), true)
	_check(not bool(fail_a2["ok"]), "아시아쿼터 연 1회 교체 초과 거부")

	# 1군 출장 27인 엔트리에 일반 외국인 3 + 아시아쿼터 1 = 4명 동시 포함 확인
	var active: Array[PlayerData] = RosterRules.get_active_roster(lg, tid)
	var f_in_active: int = 0
	for p: PlayerData in active:
		if p.is_foreign_regular() or p.is_asian_quota():
			f_in_active += 1
	_check(f_in_active == 4, "일반 외국인 3 + 아시아쿼터 1 = 4명 동시 출장 (got %d)" % f_in_active)
	print("[TEST 3] 아시아쿼터 3+1 규정 OK")


func _test_futures_finance_and_market() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(3030)
	lg.user_team_id = lg.teams[0].team_id
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 3031)
	var tid: String = lg.user_team_id

	# 30일 시뮬레이션 -> 2군 출장 및 홈 티켓 수익 증가 확인
	sim.simulate_days(30)
	var sec: Array[PlayerData] = lg.get_team_players(tid, PlayerData.RosterStatus.SECOND_TEAM)
	var any_futures_g: bool = false
	for sp: PlayerData in sec:
		if sp.futures_games > 0:
			any_futures_g = true
			break
	_check(any_futures_g, "2군 퓨처스리그 자동 출장/육성 동작 확인")
	var fin: Dictionary = FuturesAndFinanceManager.recalculate_team_finances(lg, tid)
	_check(int(fin["ticket_krw"]) > 0, "홈 경기 티켓 수익 정산 확인 (%d원)" % int(fin["ticket_krw"]))

	# 드래프트 지명 테스트
	var d_entry: Dictionary = sim.front_office_market.draft_class[0]
	var d_res: Dictionary = sim.front_office_market.draft_rookie_for_team(lg, tid, d_entry)
	_check(bool(d_res["ok"]), "신인 드래프트 지명 성공")

	# FA 입찰 테스트
	var fa_entry: Dictionary = sim.front_office_market.fa_market[0]
	var big_bid: int = maxi(int(fa_entry["ask_total_krw"]), int(fa_entry["top_bid_krw"])) + 300_000_000
	var cash_before:=lg.get_team(tid).cash_krw
	var invalid:=sim.front_office_market.place_fa_bid(lg,tid,fa_entry,big_bid,7)
	_check(not invalid.ok and lg.get_team(tid).cash_krw==cash_before and not fa_entry.signed,"계약 기간 오류 시 비용·명단 유지")
	var fa_res: Dictionary = sim.front_office_market.place_fa_bid(lg, tid, fa_entry, big_bid,3,10)
	_check(fa_entry.player.fa_end_year==lg.season_year+2 and fa_entry.player.annual_salary_krw==roundi(big_bid*0.225),"3년 보장 및 계약금 10% 정산")
	_check(bool(fa_res["ok"]), "FA 시장 비딩 및 등급 보상 처리 성공")

	# 트레이드 테스트: 저가치 제안 -> 거절, 고가치 제안 -> 수락 양방향 검증
	var partner_id: String = lg.teams[1].team_id
	var my_dom: Array[PlayerData] = []
	for p: PlayerData in lg.get_team_players(tid, -1):
		if p.foreign_category == PlayerData.ForeignCategory.DOMESTIC and not p.is_injured():
			my_dom.append(p)
	my_dom.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
		return FrontOfficeMarket.evaluate_player_trade_value(a, false, false) > FrontOfficeMarket.evaluate_player_trade_value(b, false, false)
	)
	var their_dom: Array[PlayerData] = []
	for p2: PlayerData in lg.get_team_players(partner_id, -1):
		if p2.foreign_category == PlayerData.ForeignCategory.DOMESTIC and not p2.is_injured():
			their_dom.append(p2)
	their_dom.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
		return FrontOfficeMarket.evaluate_player_trade_value(a, false, false) > FrontOfficeMarket.evaluate_player_trade_value(b, false, false)
	)
	var duplicate := sim.front_office_market.propose_trade(lg,tid,partner_id,[my_dom[0],my_dom[0]],[their_dom[0]])
	_check(not duplicate.accepted and my_dom[0].team_id==tid,"같은 선수 중복 제안 차단")
	var tr_reject: Dictionary = sim.front_office_market.propose_trade(lg, tid, partner_id, [my_dom[my_dom.size() - 1]], [their_dom[0]])
	_check(not bool(tr_reject.get("accepted", true)), "트레이드 저가치 제안 거절 검증")
	var tr_accept: Dictionary = sim.front_office_market.propose_trade(lg, tid, partner_id, [my_dom[0]], [their_dom[their_dom.size() - 1]])
	_check(bool(tr_accept.get("accepted", false)), "트레이드 고가치 제안 수락 검증")
	var snapshot:=SaveManager._operations(sim)
	var restored:=SeasonSimulator.new(lg,3032)
	SaveManager._restore_operations(restored,snapshot)
	_check(restored.front_office_market.draft_class[0].drafted_by==tid and restored.front_office_market.fa_market[0].signed,"드래프트 지명·FA 계약 유지")
	var wins:=lg.get_team(tid).wins
	restored.postseason_mgr.start_postseason(lg)
	restored.auto_fall()
	_check(restored.autumn!=lg and lg.get_team(tid).wins==wins and restored.autumn.game_logs.size()==1,"가을야구 기록 분리")
	lg.current_day=KboCalendar.day_index_of(lg.season_year,8,1)
	_check(FrontOfficeMarket.closed(lg) and FrontOfficeMarket.pending_offer(lg).is_empty(),"거래 마감 후 제안 차단")
	print("[TEST 4] 2군 육성·재정·드래프트·FA·트레이드 OK")


func _test_ui_scenes() -> void:
	var lobby_res: PackedScene = load("res://scenes/ui/main_lobby_scene.tscn") as PackedScene
	_check(lobby_res != null, "MainLobbyScene 로드 성공")
	if lobby_res != null:
		var lobby: Node = lobby_res.instantiate()
		add_child(lobby)
		await get_tree().process_frame
		lobby.queue_free()

	GameSession.start_new_gm_session(3040, "SEO")
	var gm_res: PackedScene = load("res://scenes/ui/gm_dashboard_scene.tscn") as PackedScene
	_check(gm_res != null, "GmDashboardScene 로드 성공")
	if gm_res != null:
		var gm: Node = gm_res.instantiate()
		add_child(gm)
		await get_tree().process_frame
		var ctrl: GmDashboardController = gm as GmDashboardController
		_check(ctrl != null, "GmDashboardController 인스턴스 정상")
		if ctrl != null:
			var league := GameSession.league
			var day := league.current_day
			var game := GameSession.get_today_user_game()
			league.gm_strategy = {"limit":1,"bat":2,"split":1}
			ctrl._on_live_manage_pressed(false)
			var dlg := ctrl._live_dialog
			var mine := dlg.sim._home if game.home==league.user_team_id else dlg.sim._away
			_check(mine.starter_limit<=70, "감독 선발 교체 기준")
			if not dlg._attack():
				dlg._warm()
				var tired := dlg.warming.fatigue
				dlg._warm()
				_check(dlg.warming.fatigue==tired,"같은 투수 몸풀기 중복 부과 방지")
				dlg._step_inning("IBB")
				_check(dlg.sim._bases[0]!=null and dlg.sim._outs==0 and dlg.sim._def.pitch_count==0,"자동 고의사구 무투구 출루")
			else:
				dlg._step_inning("CONTACT")
			dlg._on_sim_rest()
			dlg._on_sim_rest()
			_check(league.current_day==day+1 and game.played and game.detail.chart.size()==2,"감독 경기 중복 정산 방지 및 상세 기록")
			dlg.hide()
			ctrl._advance_days(7)
			_check(league.current_day==day+8,"감독 자동 7일 진행")
			await get_tree().process_frame
		gm.queue_free()
	print("[TEST 5] 로비 & GM 대시보드 UI 씬 무결성 OK")
