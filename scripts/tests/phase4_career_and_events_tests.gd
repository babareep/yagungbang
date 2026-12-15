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
	_test_player_origin()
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
	_check(not bool(mgr.decline_draft_and_enter_college()["ok"]) and mgr.state.stage == CareerState.Stage.DRAFT_OFFER, "대학은 한 번만 갈 수 있다")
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
	mgr.state.training_xp["power"] = 90.0
	var reps: int = 0
	while bool(mgr.train_rep("power", 1.0, "GYM")["ok"]):
		reps += 1
	_check(reps == 16 and mgr.state.player.power == old_pwr + 1 and mgr.state.player.contact == old_con, "반복 훈련으로 고른 능력치만 상승 (%d회, %d -> %d)" % [reps, old_pwr, mgr.state.player.power])
	mgr.state.training_xp.clear()
	mgr.state.training_points = 0
	mgr.state.stamina_energy = CareerManager.TRAIN_REP_COST * 2
	mgr.train_rep("eye", 0.1, "FIELD")
	var low_xp: float = float(mgr.state.training_xp["eye"])
	mgr.state.training_xp.clear()
	mgr.train_rep("eye", 1.0, "FIELD")
	_check(float(mgr.state.training_xp["eye"]) > low_xp * 2.0, "정확할수록 훈련 진행도가 더 많이 참")
	var before_bonus: float = float(mgr.state.training_xp["eye"])
	_check(mgr.training_mission_bonus("eye", 2)["gain"] == 0.0 and float(mgr.state.training_xp["eye"]) == before_bonus, "미션 실패는 보너스 없음")
	var three: float = mgr.training_mission_bonus("eye", 3)["gain"]
	_check(three > 0.0 and mgr.training_mission_bonus("eye", 5)["gain"] > three * 2.0, "미션을 다 맞히면 보너스가 더 크다")
	_check(mgr.training_mission_bonus("eye", 3, 1.3)["gain"] > three * 1.2, "어려운 훈련은 보너스도 크다")
	mgr.advance_pro_days(1)
	_check(mgr.state.stamina_energy >= 30, "하루가 지나면 훈련 체력 회복")

	# "다음 날"은 우리 팀 경기를 정확히 하나 지나가게 한다 (쉬는 날은 건너뜀)
	var tid: String = mgr.state.player.team_id
	var team_played := func() -> int:
		var n: int = 0
		for g: Dictionary in mgr.state.league.schedule:
			if bool(g["played"]) and (String(g["home"]) == tid or String(g["away"]) == tid):
				n += 1
		return n
	var one_ok: bool = true
	for _k: int in range(4):
		var before_games: int = team_played.call()
		var r1: Dictionary = mgr.advance_one_game()
		if (r1["triggered_event"] as Dictionary).is_empty() and not bool(r1.get("season_ended", false)):
			one_ok = one_ok and team_played.call() == before_games + 1
	_check(one_ok, "다음 날을 누르면 우리 팀 경기가 하나씩 지나간다")
	var stat_text: String = CareerDashboardController.home_stat_text(mgr.state.player, mgr.state.league)
	_check("WAR" in stat_text and stat_text.count("\n") == 2, "홈 아바타 아래 시즌 성적 한 줄과 주요 능력치 두 줄: %s" % stat_text.replace("\n", " / "))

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


func _test_player_origin() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4100
	var geniuses: int = 0
	var bad: int = 0
	var strength: Array[float] = [0.0, 0.0] # [가벼운 선수, 무거운 선수] 근력 별 합
	var count: Array[int] = [0, 0]
	for _i: int in range(4000):
		var o: Dictionary = PlayerTalent.roll_body(rng)
		var total: int = 0
		for n: int in (o["stars"] as Dictionary).values():
			total += n
			if n < 1 or n > 3:
				bad += 1
		geniuses += 1 if bool(o["genius"]) else 0
		if (total != 11) if bool(o["genius"]) else (total < 7 or total > 9):
			bad += 1
		var heavy: int = 1 if int(o["weight"]) >= 92 else 0
		strength[heavy] += float((o["stars"] as Dictionary)["strength"])
		count[heavy] += 1
	_check(bad == 0, "재능은 1~3개, 합계는 7~9개(천재 11개)")
	_check(geniuses > 40 and geniuses < 130, "천재는 약 2%% (%d/4000)" % geniuses)
	_check(strength[1] / count[1] > strength[0] / count[0] + 0.1, "무거울수록 근력 재능이 잘 나온다")

	var origin: Dictionary = {"height": 175, "weight": 80, "stars": {"strength": 3, "flexibility": 1, "quickness": 2, "durability": 3}, "genius": false, "hidden": "strength", "trait": "EARLY_BLOOMER"}
	var plain: CareerManager = CareerManager.new(4101)
	plain.create_player_and_draft("평범", true, "SP", "POWER", 4102)
	var mgr: CareerManager = CareerManager.new(4101)
	mgr.create_player_and_draft("재능", true, "SP", "POWER", 4102, origin)
	var p: PlayerData = mgr.state.player
	_check(p.control == plain.state.player.control + 5, "조기 완성은 시작 스탯 +5")
	_check(PlayerTalent.growth_mult(p, "stuff") > 1.25 and PlayerTalent.growth_mult(p, "control") < 0.85 and is_equal_approx(PlayerTalent.growth_mult(p, "composure"), 1.0), "재능에 따라 성장 속도가 다르고 위기는 그대로")
	_check(PlayerTalent.daily_recovery(p) > PlayerTalent.daily_recovery(plain.state.player), "내구성이 좋으면 기력 회복이 빠르다")
	p.age = 25
	_check(is_equal_approx(PlayerTalent.growth_mult(p, "composure"), 0.92), "조기 완성은 25세부터 느려진다")
	p.innate_trait = "LATE_BLOOMER"
	_check(is_equal_approx(PlayerTalent.growth_mult(p, "composure"), 1.25), "대기만성은 25세부터 빨라진다")
	p.innate_trait = "ONE_TOOL"
	p.composure = 99
	_check(is_equal_approx(PlayerTalent.growth_mult(p, "composure"), 1.3), "원툴은 가장 높은 스탯이 빨리 큰다")
	p.composure = 50
	_check(is_equal_approx(PlayerTalent.growth_mult(p, "composure"), 0.95), "원툴의 나머지 스탯은 조금 느리다")
	p.innate_trait = "COLLECTOR"
	_check(is_equal_approx(PlayerTalent.pitch_growth_mult(p, PitchTypeData.PitchCategory.SLIDER, 2), 0.75), "구종 수집가는 두 구종을 배워도 75%")
	p.innate_trait = "CLUTCH"
	_check(PlayerTalent.in_moment(p, true, false).control == p.control + 6 and PlayerTalent.in_moment(p, false, true).control == p.control - 1 and PlayerTalent.in_moment(p, false, false) == p, "승부사는 득점권에서 강하고 주자가 없으면 조금 약하다")

	# 훈련으로 숨은 재능 발견 + 저장 왕복
	mgr.state.draft_round = 5
	mgr.state.draft_team_id = mgr.state.league.teams[0].team_id
	mgr.accept_draft_offer()
	var found: String = ""
	for i: int in range(PlayerTalent.REVEAL_REPS):
		mgr.state.stamina_energy = 100
		if i == PlayerTalent.REVEAL_REPS - 1:
			_check(found.is_empty(), "숨은 재능은 %d번째 훈련 전까지 비밀" % PlayerTalent.REVEAL_REPS)
		found = String(mgr.train_rep("stuff", 0.8, "FIELD")["revealed"])
	_check(found.begins_with("근력") and mgr.state.hidden_talent.is_empty(), "관련 훈련을 쌓으면 숨은 재능 발견 (%s)" % found)
	mgr.state.hidden_talent = "quickness"
	var sm: SaveManager = SaveManager.new()
	sm.save_career_slot("test_origin", mgr)
	var loaded: CareerState = (sm.load_slot_into_objects("test_origin")["career_mgr"] as CareerManager).state
	sm.delete_slot("test_origin")
	_check(loaded.player.talents == p.talents and loaded.player.innate_trait == "CLUTCH" and loaded.player.height_cm == 175 and loaded.hidden_talent == "quickness", "몸·재능·특성 저장 왕복")

	# 연습벌레: 기력이 바닥일 때만 다치고, 다 나으면 1군으로 돌아온다
	p.innate_trait = "GRINDER"
	p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	for _j: int in range(300):
		mgr.state.stamina_energy = 60
		mgr.train_rep("composure", 0.5, "FIELD")
	_check(not p.is_injured(), "연습벌레도 기력이 넉넉하면 다치지 않는다")
	for _k: int in range(600):
		mgr.state.stamina_energy = 10
		p.composure = 50
		mgr.train_rep("composure", 0.5, "FIELD")
		if p.is_injured():
			break
	_check(p.is_injured(), "연습벌레가 무리하면 다칠 수 있다")
	mgr.advance_pro_days(12)
	while p.is_injured():
		mgr.advance_pro_days(3)
	mgr.advance_pro_days(2)
	_check(p.roster_status == PlayerData.RosterStatus.FIRST_TEAM, "부상에서 회복하면 1군 복귀")
	print("[TEST 5] 타고난 몸·재능·특성 OK")


func _test_career_ui_and_3d_bridge() -> void:
	for pair: Array in UiIcons.WORDS:
		_check(UiIcons.PATHS.has(pair[1]) and UiIcons.get_icon(pair[1]).get_width() == 96, "아이콘 %s" % pair[1])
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
			# 네 화면을 차례로 지나 선수를 만든다
			ctrl._on_create_next()
			ctrl._on_reroll()
			ctrl._on_reroll()
			ctrl._on_reroll()
			var kept: Dictionary = ctrl._new_origin
			ctrl._on_reroll()
			_check(ctrl._new_origin == kept and ctrl._rerolls_left == 0, "몸·재능은 3번까지만 다시 뽑는다")
			ctrl._on_create_next()
			_check(ctrl._create_next_btn.disabled, "특성을 골라야 다음으로 간다")
			ctrl._new_origin["trait"] = "COLLECTOR"
			ctrl._on_create_next()
			ctrl._on_create_next()
			var made: PlayerData = ctrl._mgr.state.player
			_check(made != null and made.is_pitcher() and made.innate_trait == "COLLECTOR" and made.height_cm == int(kept["height"]) and made.talents == kept["stars"], "고른 몸·재능·특성이 선수에게 반영")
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
		_check(mctrl != null and (mctrl.current_batter.player_id == "CAREER_USER" or mctrl.current_pitcher.player_id == "CAREER_USER"), "3D 투타 씬에 커리어 내 선수 직접 배치 확인")
		m3d.queue_free()
	GameSession.is_career_3d_mode = false
	GameSession.active_game_dict = {}
	GameSession.live_match = false
	print("[TEST 5] 커리어 UI & 3D 타석/등판 연동 무결성 OK")
