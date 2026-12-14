extends Node
## Phase 4 통합 자동 테스트:
## 1) JSON 시나리오 엔진 4개 카테고리 로드 및 GM/Career 선택지 효과 적용
## 2) 커리어 생성 -> 드래프트 포기 대학 진학 -> 학기 육성 -> 얼리 드래프트 -> 입단(2군)
## 3) 훈련 성장 -> 1군 콜업 -> 3D 출전 기록 반영 -> 유저 능동적 사건 유발 5종
## 4) 오프시즌(한국시리즈/연봉/FA) -> 다음 시즌 전환
## 5) CareerDashboardScene & Match3DScene 커리어 연동 UI 무결성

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
	_test_json_event_engine()
	_test_career_college_and_early_draft()
	_test_career_pro_actions_and_3d_stats()
	_test_career_offseason_and_fa()
	await _test_career_ui_and_3d_bridge()
	print("=== PHASE 4 TESTS: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _test_json_event_engine() -> void:
	var eng: ScenarioEventEngine = ScenarioEventEngine.new(4001)
	_check(eng.all_events.size() >= 10, "JSON 시나리오 10개 이상 로드 (got %d)" % eng.all_events.size())
	for cat: String in ["IN_GAME", "FOREIGN_RISK", "LABOR_LEAGUE", "CAREER_BRANCH"]:
		var arr: Array = eng.events_by_category.get(cat, []) as Array
		_check(not arr.is_empty(), "카테고리 %s 로드 확인 (%d건)" % [cat, arr.size()])

	# GM 효과 검증: 파업 일정 단축 & 외국인 49일 장기 부상
	var lg: LeagueState = SeasonSimulator.create_new_league(4002)
	lg.user_team_id = lg.teams[0].team_id
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 4003)

	var strike_ev: Dictionary = eng.get_event("ll_union_strike")
	var hardline: Dictionary = (strike_ev["choices"] as Array)[1] as Dictionary
	var day_before: int = lg.current_day
	ScenarioEventEngine.apply_choice_effects(hardline, lg, sim, null)
	_check(lg.current_day == day_before + 3, "파업 강경 대응 -> 리그 3일 일정 취소 반영")

	var inj_ev: Dictionary = eng.get_event("fr_long_term_injury")
	var trigger_inj: Dictionary = (inj_ev["choices"] as Array)[0] as Dictionary
	ScenarioEventEngine.apply_choice_effects(trigger_inj, lg, sim, null)
	var regs: Array[PlayerData] = ForeignPlayerManager.get_team_foreign_summary(lg, lg.user_team_id)["regulars"] as Array[PlayerData]
	_check(regs[0].injury_days_remaining >= 42, "외국인 장기 부상 시나리오 -> 49일 IL 등재 확인")
	print("[TEST 1] JSON 시나리오 엔진 4개 카테고리 & 효과 적용 OK")


func _test_career_college_and_early_draft() -> void:
	var mgr: CareerManager = CareerManager.new(4010)
	mgr.create_player_and_draft("박유망", false, "SS", "CONTACT", 4011)
	_check(mgr.state.stage == CareerState.Stage.DRAFT_OFFER, "신인 드래프트 지명 분기 진입")

	var ovr_before: float = mgr.state.player.overall()
	mgr.decline_draft_and_enter_college()
	_check(mgr.state.stage == CareerState.Stage.COLLEGE, "지명 포기 및 대학 진학 성공")
	_check(not mgr.can_declare_early_draft(), "1학년 때는 얼리 드래프트 불가")

	# 4학기(1~2학년) 수료 -> 3학년 진입 시 얼리 드래프트 가능
	for _s: int in range(4):
		mgr.train_college_semester("PRIMARY")
	_check(mgr.state.player.overall() > ovr_before, "대학 육성 시뮬레이션 능력치 성장 확인")
	_check(mgr.can_declare_early_draft(), "2학년 수료 후 얼리 드래프트 신청 가능")

	var redraft: Dictionary = mgr.declare_early_draft()
	_check(int(redraft["round"]) >= 1 and int(redraft["round"]) <= 6, "얼리 드래프트 상위 지명 확인 (R%d)" % int(redraft["round"]))
	var acc: Dictionary = mgr.accept_draft_offer()
	_check(bool(acc["ok"]) and mgr.state.stage == CareerState.Stage.PRO_SEASON, "드래프트 입단 수락 -> 프로 2군 출발")
	print("[TEST 2] 드래프트 -> 지명 포기 대학 육성 -> 얼리 드래프트 -> 입단 OK")


func _test_career_pro_actions_and_3d_stats() -> void:
	var mgr: CareerManager = CareerManager.new(4020)
	mgr.create_player_and_draft("최강타", false, "3B", "POWER", 4021)
	if mgr.state.draft_round == 0:
		mgr.state.draft_round = 3
		mgr.state.draft_team_id = mgr.state.league.teams[0].team_id
	mgr.accept_draft_offer()

	# 반복 훈련: 고른 능력치만 오르고, 체력이 바닥나면 멈추고, 하루 지나면 회복
	var old_pwr: int = mgr.state.player.power
	var old_con: int = mgr.state.player.contact
	mgr.state.stamina_energy = 100
	var reps: int = 0
	while bool(mgr.train_rep("power", 1.0, "GYM")["ok"]):
		reps += 1
	_check(reps == 33 and mgr.state.player.power > old_pwr and mgr.state.player.contact == old_con, "반복 훈련으로 고른 능력치만 상승 (%d회, %d -> %d)" % [reps, old_pwr, mgr.state.player.power])
	mgr.state.training_xp.clear()
	mgr.state.training_points = 0
	mgr.state.stamina_energy = 6
	mgr.train_rep("eye", 0.1, "FIELD")
	var low_xp: float = float(mgr.state.training_xp["eye"])
	mgr.state.training_xp.clear()
	mgr.train_rep("eye", 1.0, "FIELD")
	_check(float(mgr.state.training_xp["eye"]) > low_xp * 2.0, "정확할수록 훈련 진행도가 더 많이 참")
	mgr.advance_pro_days(1)
	_check(mgr.state.stamina_energy >= 30, "하루가 지나면 훈련 체력 회복")

	mgr.apply_3d_appearance_result({"pa": 4, "h": 2, "hr": 1, "bb": 1, "so": 1, "rbi": 2, "r": 1})
	var bl: BattingLine = mgr.state.league.get_batting_line(mgr.state.player.player_id)
	_check(bl.pa == 0, "경기 보상 정산은 기록을 중복으로 더하지 않음")

	# 유저 능동적 사건 유발 5종 전수 검증
	var actions: Array[String] = [
		"UMPIRE_PROTEST",
		"INTENTIONAL_BRAWL",
		"BOYCOTT_HOLD_OUT",
		"PUBLIC_TRADE_DEMAND",
		"LEAD_UNION_STRIKE",
	]
	for aid: String in actions:
		var r: Dictionary = mgr.trigger_proactive_action(aid)
		_check(bool(r["ok"]), "능동 커리어 액션 %s 실행 OK" % aid)
	_check(mgr.state.suspension_games > 0, "능동 사건 유발 후 출장정지 징계 누적 확인 (%d경기)" % mgr.state.suspension_games)
	_check(mgr.state.fa_value_mult > 1.0, "노조 파업/이슈로 FA 몸값 배율 변동 확인 (%.2f)" % mgr.state.fa_value_mult)
	print("[TEST 3] 프로 커리어 3D 기록 반영 & 능동적 사건 유발 5종 OK")


func _test_career_offseason_and_fa() -> void:
	var mgr: CareerManager = CareerManager.new(4030)
	mgr.create_player_and_draft("강에이스", true, "SP", "POWER", 4031)
	if mgr.state.draft_round == 0:
		mgr.state.draft_round = 2
		mgr.state.draft_team_id = mgr.state.league.teams[0].team_id
	mgr.accept_draft_offer()
	mgr.state.player.fa_years_accrued = 7 # 오프시즌 진입 시 8년차 FA 자격 충족
	var off: Dictionary = mgr.process_offseason()
	_check(mgr.state.stage == CareerState.Stage.OFFSEASON, "오프시즌 전환 확인")
	_check(int(off["fa_count"]) >= 1, "FA 자격 취득 및 오퍼 생성 확인 (%d건)" % int(off["fa_count"]))
	var sign_res: Dictionary = mgr.accept_offseason_contract(0)
	_check(bool(sign_res["ok"]) and mgr.state.stage == CareerState.Stage.PRO_SEASON and mgr.state.career_season_no == 2, "FA 계약 & 다음 시즌 개막 확인")
	print("[TEST 4] 오프시즌 한국시리즈/연봉/FA 계약 -> 차기 시즌 개막 OK")


func _test_career_ui_and_3d_bridge() -> void:
	GameSession.career_mgr = CareerManager.new(4040)
	var ui_res: PackedScene = load("res://scenes/ui/career_dashboard_scene.tscn") as PackedScene
	_check(ui_res != null, "CareerDashboardScene 로드 성공")
	if ui_res != null:
		var ui_inst: Node = ui_res.instantiate()
		add_child(ui_inst)
		await get_tree().process_frame
		var ctrl: CareerDashboardController = ui_inst as CareerDashboardController
		_check(ctrl != null, "CareerDashboardController 정상 구동")
		if ctrl != null:
			ctrl._on_create_and_draft()
			await get_tree().process_frame
		ui_inst.queue_free()

	# 3D 씬 커리어 모드 연동 확인
	GameSession.career_mgr.state.draft_round = 1
	GameSession.career_mgr.state.draft_team_id = GameSession.career_mgr.state.league.teams[0].team_id
	GameSession.career_mgr.accept_draft_offer()
	while not bool(GameSession.career_mgr.get_today_match()["ok"]):
		GameSession.career_mgr.state.league.current_day += 1
	GameSession.active_game_dict = GameSession.career_mgr.get_today_match()["game"]
	GameSession.is_career_3d_mode = true
	var m3d_res: PackedScene = load("res://scenes/match3d/match_3d_scene.tscn") as PackedScene
	if m3d_res != null:
		var m3d: Node = m3d_res.instantiate()
		add_child(m3d)
		await get_tree().process_frame
		var mctrl: Match3DController = m3d as Match3DController
		_check(mctrl != null and mctrl.current_batter.player_id == "CAREER_USER", "3D 투타 씬에 커리어 내 선수 직접 배치 확인")
		m3d.queue_free()
	GameSession.is_career_3d_mode = false
	GameSession.active_game_dict = {}
	GameSession.live_match = false
	print("[TEST 5] 커리어 UI & 3D 타석/등판 연동 무결성 OK")
