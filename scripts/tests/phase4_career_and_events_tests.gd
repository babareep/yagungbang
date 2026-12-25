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


## 달력의 경기 상세: 자동 경기도 이닝 점수와 투수별 실점이 남고, 투수 실점 합이 팀 득점과 같다
func _test_game_detail() -> void:
	var mgr := CareerManager.new(11)
	mgr.create_player_and_draft("달력", true, "SP", "POWER", 77)
	var mine: String = mgr.state.league.teams[0].team_id
	mgr.state.league.user_team_id = mine
	mgr.state.season_sim.simulate_day()
	var ok: bool = true
	var n: int = 0
	for g: Dictionary in mgr.state.league.schedule:
		if not bool(g["played"]):
			continue
		n += 1
		var d: Dictionary = g["detail"]
		var away_allowed: int = 0
		for p: Dictionary in d["away_apps"]:
			away_allowed += int(p["r"])
		var line_sum: int = 0
		for r: int in d["away_line"]:
			line_sum += r
		ok = ok and away_allowed == int(g["home_runs"]) and line_sum == int(g["away_runs"])
		if mine in [String(g["away"]), String(g["home"])]:
			ok = ok and d.has("chart") # 우리 팀 경기는 자동이어도 타석별 기록이 남는다
	_check(n > 0 and ok, "경기 상세: 투수 실점 합 = 상대 득점, 이닝 점수 합 = 득점")


## B안 공통 부품: 버튼 최소 높이, 버튼 크기 설정, 메뉴 타일과 묻는 창의 동작
func _test_b_parts() -> void:
	var keep: int = GameConfig.button_size
	GameConfig.button_size = 1
	var b: Button = UiThemeHelper.make_b_button("완료")
	_check(b.custom_minimum_size.y >= 64.0, "B 버튼 최소 높이 64")
	GameConfig.button_size = 2
	var big: Button = UiThemeHelper.make_b_button("완료")
	_check(big.custom_minimum_size.y > b.custom_minimum_size.y, "버튼 크기 '크게'면 더 큰 버튼")
	GameConfig.button_size = keep
	b.free()
	big.free()
	var hits: Array[int] = [0]
	var sheet: Control = UiThemeHelper.make_menu_sheet([{"text": "저장", "icon": "save", "on": func() -> void: hits[0] += 1}])
	add_child(sheet)
	var tile: Button = sheet.find_children("*", "Button", true, false)[1] # 0번은 닫기 마름모
	tile.pressed.emit()
	_check(hits[0] == 1 and sheet.is_queued_for_deletion(), "메뉴 타일을 누르면 그 일을 하고 창이 닫힌다")
	var ask: Control = UiThemeHelper.make_confirm("강판할까요?", "", "강판", func() -> void: hits[0] += 10, true)
	add_child(ask)
	var btns: Array[Node] = ask.find_children("*", "Button", true, false)
	(btns[0] as Button).pressed.emit() # 취소
	_check(hits[0] == 1 and ask.is_queued_for_deletion(), "묻는 창 취소는 아무 일 없이 닫힌다")
	var logo: YagungbangLogo = YagungbangLogo.new()
	_check(logo.show_word, "야구공 로고는 글자를 보여주는 게 기본")
	logo.free()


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
	_test_batter_competition()
	_test_career_offseason_and_fa()
	_test_player_origin()
	_test_career_growth()
	_test_game_detail()
	_test_b_parts()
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
	var batch := CareerManager.new(6050)
	batch.create_player_and_draft("자동훈련", true, "SP", "VELOCITY", 6051)
	batch.state.draft_round = 2
	batch.state.draft_team_id = batch.state.league.teams[0].team_id
	batch.accept_draft_offer()
	var record := batch.state.league.get_pitching_line(batch.state.player.player_id)
	record.so = 120
	var tickets := batch.state.training_points
	batch.state.check_records()
	batch.state.check_records()
	_check(batch.state.training_points == tickets + 3, "시즌 목표 중복 지급 방지")
	record.so = 0
	batch.state.progress.erase("won_"+str(batch.state.league.season_year))
	batch.state.progress.locations = {"ab0":7,"h0":7,"ab8":10,"h8":6}
	_check(batch.state.coach_cell() == 8, "코치는 8타수 이상만 추천")
	batch.state.training_points = 10
	for energy: int in [19, 20, 39, 40, 69, 70]:
		batch.state.stamina_energy = energy
		var sim := batch.state.season_sim.game_sim
		sim.set_career_condition(batch.state)
		batch.state.stamina_energy = 100
		_check(sim.bonus_for(batch.state.player) == {19: -3, 20: -1, 39: -1, 40: 0, 69: 0, 70: 1}[energy], "경기 시작 컨디션 고정 (기력 %d)" % energy)
	for n in [7, 30]:
		var start := batch.state.league.current_day
		var result := batch.advance_pro_days(n)
		_check(batch.state.league.current_day == start + n and result.trained > 0, "자동 진행 %d일" % n)
		_check(batch.state.stamina_energy < 100 and batch.state.training_points >= 10 and not batch.state.training_xp.is_empty(), "기력만 사용해 자동 성장")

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
	_check(reps == 100 / CareerManager.TRAIN_REP_COST and mgr.state.player.power == old_pwr + 1 and mgr.state.player.contact == old_con, "반복 훈련으로 고른 능력치만 상승 (%d회, %d -> %d)" % [reps, old_pwr, mgr.state.player.power])
	mgr.state.training_xp.clear()
	mgr.state.training_points = 0
	mgr.state.stamina_energy = CareerManager.TRAIN_REP_COST * 2
	mgr.train_rep("eye", 0.1, "FIELD")
	var low_xp: float = float(mgr.state.training_xp["eye"])
	mgr.state.training_xp.clear()
	mgr.train_rep("eye", 1.0, "FIELD")
	_check(float(mgr.state.training_xp["eye"]) > low_xp * 2.0, "정확할수록 훈련 진행도가 더 많이 참")
	var before_bonus: float = float(mgr.state.training_xp["eye"])
	_check(mgr.training_mission_bonus("eye", 1)["gain"] == 0.0 and float(mgr.state.training_xp["eye"]) == before_bonus, "미션 실패는 보너스 없음")
	var two: float = mgr.training_mission_bonus("eye", 2)["gain"]
	var three: float = mgr.training_mission_bonus("eye", 3)["gain"]
	_check(two > 0.0 and two < three, "2회부터 미션 보너스를 받고 3회면 더 받는다")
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
	for _k: int in range(8):
		var before_games: int = team_played.call()
		var had: bool = mgr.team_game_today()
		var res: Dictionary = mgr.advance_one_game()
		var stopped: bool = res.season_ended or not (res.triggered_event as Dictionary).is_empty()
		var passed: int = team_played.call() - before_games
		one_ok = one_ok and (passed == (1 if had else 0) or (stopped and passed == 0))
	_check(one_ok, "다음 날은 오늘 우리 경기만 넘기고, 경기 없는 날은 다음 경기 날까지만 간다")
	# 경기를 직접 뛰고(오늘 경기 끝남) 다음 날을 누르면 다음 경기를 넘기지 않고 하루만 간다
	var direct_ok: bool = true
	for _k: int in range(5):
		while not mgr.team_game_today():
			mgr.advance_one_game()
		mgr.today_team_game().played = true # 직접 뛴 경기처럼 오늘 경기를 끝낸다
		var before_direct: int = team_played.call()
		var res2: Dictionary = mgr.advance_one_game()
		direct_ok = direct_ok and team_played.call() == before_direct and (int(res2.days) >= 1)
	_check(direct_ok, "직접 뛴 다음 날은 다음 경기를 건너뛰지 않는다")
	# 출장정지 중에 팀 경기를 관전해도 정지 경기 수가 준다
	while not mgr.team_game_today():
		mgr.advance_one_game()
	mgr.state.suspension_games = 2
	mgr.today_team_game().played = true
	mgr.advance_pro_days(1)
	_check(mgr.state.suspension_games == 1, "관전한 경기도 출장정지에서 차감")
	mgr.state.suspension_games = 0
	var rows := CareerDashboardController.home_stat_rows(mgr.state.player, mgr.state.league)
	_check(rows[0].has("WAR") and rows[0].size() == 5 and rows[1].size() == 5, "홈 시즌 성적과 능력치 분리")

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
	var lg_before: LeagueState = mgr.state.league
	var other: PlayerData = null # 다른 팀의 젊은 선수 한 명 (은퇴하지 않을 나이)
	for p: PlayerData in lg_before.players.values():
		if p.team_id == lg_before.teams[2].team_id and other == null and p.age < 30:
			other = p
	var other_age: int = other.age
	var my_age: int = mgr.state.player.age
	var off: Dictionary = mgr.process_offseason()
	_check(mgr.state.stage == CareerState.Stage.OFFSEASON, "오프시즌 전환 확인")
	_check(int(off["fa_count"]) >= 1, "FA 자격 취득 및 오퍼 생성 확인 (%d건)" % int(off["fa_count"]))
	var deal: Dictionary = mgr.state.pending_fa_offers[0].duplicate()
	var fa_years := OffSeason.years_of(deal)
	var cash_before := mgr.state.personal_cash_krw
	var sign_res: Dictionary = mgr.accept_offseason_contract(0)
	_check(mgr.state.personal_cash_krw == cash_before + int(deal.bonus) + OffSeason.yearly(deal) and mgr.state.player.annual_salary_krw == OffSeason.yearly(deal), "FA는 계약금과 첫해 연봉을 바로 받는다")
	_check(bool(sign_res["ok"]) and mgr.state.stage == CareerState.Stage.PRO_SEASON and mgr.state.career_season_no == 2, "FA 계약 & 다음 시즌 개막 확인")
	var lg: LeagueState = mgr.state.league
	_check(mgr.state.player.fa_end_year == lg.season_year+fa_years-1 and not mgr.accept_offseason_contract(0).ok, "%d년 보장과 중복 계약 차단" % fa_years)
	_check(lg == lg_before and lg.get_player(other.player_id) == other, "새 시즌에도 같은 리그와 선수들이 이어진다")
	_check(other.age == other_age + 1 and mgr.state.player.age == my_age + 1, "다른 선수는 리그가, 내 선수는 커리어가 나이를 한 살씩만 올린다 (%d→%d, 나 %d→%d)" % [other_age, other.age, my_age, mgr.state.player.age])
	for t: TeamData in lg.teams:
		_check(RosterRules.first_team_count(lg, t.team_id) <= GameConfig.ROSTER_1ST_REGISTER_MAX, "%s 1군 %d명 이하" % [t.team_id, GameConfig.ROSTER_1ST_REGISTER_MAX])
	_check(lg.current_day == 0 and not lg.schedule.is_empty() and not mgr.state.season_sim.is_season_over(), "새 시즌 일정이 처음부터 시작")
	var day0: int = lg.current_day
	mgr.advance_pro_days(3)
	_check(lg.current_day == day0 + 3, "새 시즌 경기가 진행된다")
	print("[TEST 4] 오프시즌 한국시리즈/연봉/FA 계약 -> 차기 시즌 개막 OK")


func _test_career_growth() -> void:
	var mgr := CareerManager.new(907)
	mgr.create_player_and_draft("장기 테스트", true, "SP", "POWER", 908)
	var st := mgr.state
	st.draft_round = 1
	st.draft_team_id = st.league.teams[0].team_id
	mgr.accept_draft_offer()
	var p := st.player
	_check(st.rival() != null and st.rival().team_id != p.team_id, "다른 팀 라이벌")
	p.velocity = 70; p.stuff = 65; p.movement = 60; p.control = 50
	_check(mgr.auto_mode() == "balanced", "설정이 없으면 균형형")
	st.stamina_energy = 72
	_check(mgr.auto_train(70) == "" and st.stamina_energy == 72, "등판 전 기력 70 보존")
	st.progress.auto_mode = "rest"
	st.stamina_energy = 100
	_check(mgr.auto_train() == "" and st.stamina_energy == 100, "휴식 중 자동 훈련 중지")
	st.progress.erase("auto_mode")
	_check(mgr.auto_train() == "control", "집중 능력치를 안 고르면 네 개 중 가장 낮은 것")
	mgr.toggle_focus("velocity"); mgr.toggle_focus("stuff"); mgr.toggle_focus("movement")
	_check(not mgr.toggle_focus("control") and mgr.focus_stats().size() == 3, "집중 능력치는 3개까지")
	_check(mgr.auto_train() == "movement", "자동 훈련은 고른 것 중 가장 낮은 능력치만 (제구 50은 건너뜀)")
	mgr.toggle_focus("movement")
	_check(mgr.auto_train() == "stuff" and mgr.focus_stats() == ["velocity", "stuff"], "빼면 남은 것 중에서 고른다")
	st.progress.erase("focus")
	var fb: PitchTypeData = PitchLessons.find_pitch(p, PitchTypeData.PitchCategory.FOUR_SEAM)
	fb.grade = 60
	var up: Array[String] = mgr.gain_pitch_use({str(int(fb.category)): 40.0})
	_check(fb.grade == 62 and up.size() == 1, "경기에서 40번 던진 직구 가치 60→62 (%d)" % fb.grade)
	fb.grade = 80
	mgr.gain_pitch_use({str(int(fb.category)): 40.0})
	_check(fb.grade == 80, "가치 80에서는 같은 40구로 아직 안 오른다 (3배 느림)")
	var before_season: Dictionary = st.league.get_pitching_line(p.player_id).to_dict()
	mgr._reward_auto(before_season) # 자동 경기 0구면 그대로
	_check(fb.grade == 80, "던지지 않은 자동 경기는 구종 가치 그대로")
	for key in PlayerTalent.role_stats(p):
		p.set(key, 80)
	_check(st.active_style() == "", "80에서는 유형 잠김")
	for key in PlayerTalent.role_stats(p):
		p.set(key, 81)
	for key: String in CareerState.STYLES:
		st.selected_style = key
		_check(st.active_style() == key, "유형 선택 " + key)
	p.height_cm = 175
	st.change_form()
	var short_days := st.form_days
	p.height_cm = 195
	st.change_form()
	_check(st.form_days > short_days, "장신 폼 적응")
	for rate: float in [1.0, 0.7, 0.4]:
		_check(mgr._reward({"so":8, "outs":18}, rate) == roundi(10 * rate), "경기 보상 %s" % rate)
	var line := st.league.get_pitching_line(p.player_id)
	line.so = 200
	line.outs = 600
	line.w = 20
	st.check_records()
	st.check_records()
	_check(st.acquired_traits.size() == 3, "시즌 특성 중복 방지")
	var loaded := SaveManager._deserialize_career(JSON.parse_string(JSON.stringify(SaveManager._serialize_career(st))))
	_check(loaded.form_days == st.form_days and loaded.manager_trust == st.manager_trust and loaded.active_style() == st.active_style(), "육성 정보 저장")
	# 단순화 전 저장 파일(멘탈·충성도·내구성·특수능력 포인트·컨디션 단계)도 열린다
	var old_save: Dictionary = JSON.parse_string(JSON.stringify(SaveManager._serialize_career(st)))
	old_save["condition_level"] = 1
	old_save["spirits_pts"] = {"power": 80, "agility": 10, "tech": 5, "mental": 40}
	(old_save["player"] as Dictionary).merge({"mental": 70, "loyalty": 60, "durability": 30}, true)
	var old_loaded := SaveManager._deserialize_career(old_save)
	_check(old_loaded.player.velocity == p.velocity and old_loaded.match_condition() == st.match_condition(), "예전 저장 파일 열기")
	p.age = 41
	p.innate_trait = "LATE_BLOOMER"
	st.close_career_year()
	_check(not st.retired and p.velocity == 79, "40대 현역 유지")
	for key in PlayerTalent.role_stats(p):
		p.set(key, 55)
	st.progress.so = 1800
	mgr.process_offseason()
	_check(st.retired and st.progress.hall.size() == 1, "실력 기반 은퇴와 명예의 전당")
	mgr.create_player_and_draft("다음 세대", false, "CF", "POWER", 909)
	_check(mgr.state.training_points == 8 and mgr.state.progress.hall.size() == 1, "새 선수에게 훈련권 3장 계승")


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
	var early := PlayerData.new()
	early.peak_age = 27
	early.age = 21
	var late := PlayerData.new()
	late.peak_age = 30
	late.age = 21
	_check(PlayerTalent.curve_name(early) == "조기 성장" and PlayerTalent.development(early) > PlayerTalent.development(late), "조기 성장형은 어릴 때 빨리 큰다")
	early.age = 26
	late.age = 26
	_check(PlayerTalent.development(late) > PlayerTalent.development(early), "대기만성형은 24세부터 빨리 큰다")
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
		if mctrl != null and not mctrl._me.is_pitcher():
			# 내가 1루에 있고 2루가 비면 동료 타석도 화면으로 보여 주고 도루를 지시하게 한다
			var keep: Array = mctrl._match_sim._bases.duplicate()
			mctrl._match_sim._bases = [{"pid": mctrl._me.player_id}, null, null]
			var on_first := mctrl._me_can_steal()
			mctrl._match_sim._bases = [{"pid": mctrl._me.player_id}, {"pid": "X"}, null]
			_check(on_first and not mctrl._me_can_steal(), "내가 1루에 있으면 동료 타석에서 도루를 지시할 수 있다 (2루가 차 있으면 못 함)")
			mctrl._match_sim._bases = keep
		m3d.queue_free()
	GameSession.clear_match()
	# 내가 못 나가는 날(부상)에도 우리 팀 경기를 관전: 모든 타석을 AI끼리, 보상 없음, 경기는 한 번만 기록
	var cm: CareerManager = GameSession.career_mgr
	cm.state.player.injury_days_remaining = 5
	_check(not bool(cm.get_today_match()["ok"]) and cm.team_game_today(), "부상이어도 오늘 우리 팀 경기는 관전 대상")
	var watch_game: Dictionary = cm.today_team_game()
	GameSession.active_game_dict = watch_game
	GameSession.career_watch_only = true
	var pts_before: int = cm.state.training_points
	if m3d_res != null:
		var w3d: Match3DController = m3d_res.instantiate() as Match3DController
		add_child(w3d)
		await get_tree().process_frame
		_check(w3d._watch_only and w3d._spectating and w3d._match_sim.featured == null and not w3d._match_finished, "관전 모드: AI끼리 진행, 내 선수 강제 출전 없음")
		await w3d._on_skip_rest_requested()
		_check(bool(watch_game["played"]) and cm.state.training_points == pts_before and not GameSession.career_watch_only, "관전 경기는 한 번 기록되고 성장 보상이 없음")
		w3d.queue_free()
	cm.state.player.injury_days_remaining = 0
	GameSession.career_watch_only = false
	GameSession.clear_match()
	GameSession.is_career_3d_mode = false
	GameSession.active_game_dict = {}
	GameSession.live_match = false
	print("[TEST 5] 커리어 UI & 3D 타석/등판 연동 무결성 OK")

func _test_batter_competition() -> void:
	var mgr := CareerManager.new(6050)
	mgr.create_player_and_draft("기록테스트",false,"SS","CONTACT",6051)
	var st := mgr.state
	st.draft_round = 2
	st.draft_team_id = st.league.teams[0].team_id
	mgr.accept_draft_offer()
	var p := st.player
	p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	var line := st.league.get_batting_line(p.player_id)
	line.h = 180
	line.hr = 40
	line.rbi = 100
	st.check_records()
	_check("안타 제조기" in st.acquired_traits and "장타 본능" in st.acquired_traits and "찬스 메이커" in st.acquired_traits,"타자 기록 특성 획득")
	# 동료 합동 훈련
	st.stamina_energy = 100
	var mate: PlayerData = st.league.get_team_players(p.team_id).filter(func(x: PlayerData) -> bool: return x != p and not x.is_pitcher() and not x.is_injured())[0]
	mate.contact = 60
	var my_xp := float(st.training_xp.get("contact",0.0))
	_check(mgr.joint_training(mate,"contact").ok and st.stamina_energy==100-Teammates.COST and float(st.training_xp.contact)>my_xp and Teammates.bond(st,mate)==Teammates.BOND_PER_DAY,"합동 훈련은 기력을 쓰고 나와 동료, 친밀도가 함께 오른다")
	_check(not mgr.joint_training(mate,"contact").ok,"합동 훈련은 하루 한 번")
	for i in 60:
		st.league.current_day += 1
		st.stamina_energy = 100
		mgr.joint_training(mate,"contact")
	st.league.current_day -= 60
	_check(mate.contact==60+Teammates.SEASON_CAP and Teammates.level(st,mate)>=1 and Teammates.lesson_mult(st,mate)>1.0,"시즌 한도까지만 오르고, 친해지면 구종을 더 빨리 배운다")
	st.league.season_year += 1
	_check(Teammates.blocked(st,mate)=="","새 시즌에는 다시 올릴 수 있다")
	st.league.season_year -= 1
	_check(not mgr.joint_training(st.league.get_team_players(st.league.teams[1].team_id)[0],"contact").ok,"다른 팀 선수와는 훈련하지 못한다")
	# 동료에게 쓰기
	var pal: PlayerData = st.league.get_team_players(p.team_id).filter(func(x: PlayerData) -> bool: return x != p and x != mate)[0]
	st.personal_cash_krw = 10_000_000
	_check(Teammates.treat(st,pal,true).ok and Teammates.treat(st,pal,false).ok and Teammates.bond(st,pal)==13 and st.personal_cash_krw==4_700_000,"밥과 선물은 정해진 값만큼 돈을 쓰고 친밀도를 올린다")
	_check(not Teammates.treat(st,mate,false).ok and not Teammates.treat(st,pal,true).ok,"밥은 하루 한 번, 선물은 동료마다 한 시즌에 한 번")
	# 전담 팀
	st.personal_cash_krw = 130_000_000
	var plain_recovery := mgr.daily_recovery()
	_check(SupportTeam.hire(st,"coach",1) and SupportTeam.hire(st,"trainer",2) and st.personal_cash_krw==10_000_000,"전담 팀은 정해진 값으로 계약한다")
	st.personal_cash_krw = 900_000_000
	_check(not SupportTeam.hire(st,"analyst",1) and not SupportTeam.hire(st,"trainer",1) and st.personal_cash_krw==900_000_000,"자리는 둘뿐이고, 낮은 등급으로 다시 계약하지 않는다")
	_check(DailyTraining.menu(mgr).size()==4 and mgr.daily_recovery()==plain_recovery+4,"개인 코치는 카드 한 장, 트레이너는 기력 회복을 더한다")
	st.league.season_year += 1
	SupportTeam.expire(st)
	_check(SupportTeam.hired(st)==0 and st.progress.staff.is_empty() and mgr.daily_recovery()==plain_recovery,"1년이 지나면 계약이 끝난다")
	var scout_sim := GameSimulator.new(st.league,7)
	scout_sim.set_career_condition(st)
	var usual := scout_sim.condition_delta
	_check(SupportTeam.hire(st,"analyst",1) and not st.service_available(2),"분석원이 있으면 하루짜리 전력 분석은 팔지 않는다")
	scout_sim.set_career_condition(st)
	_check(scout_sim.condition_delta==usual+1,"전력 분석원은 출전 능력치를 올린다")
	st.progress.erase("staff")
	st.league.season_year -= 1
	# 오늘의 훈련: 하루 한 번, 서로 다른 카드 3장, 남기는 기력은 자동 훈련과 같다
	var cards := DailyTraining.menu(mgr)
	_check(cards.size()==3 and cards==DailyTraining.menu(mgr) and cards[0].stat!=cards[1].stat and cards[1].stat!=cards[2].stat and cards[0].stat!=cards[2].stat,"오늘의 훈련은 서로 다른 능력치 3장이고 하루 동안 같다")
	_check(cards.filter(func(c: Dictionary) -> bool: return c.place=="GYM").size()<=1,"헬스장 카드는 한 장까지만")
	var old_energy := st.stamina_energy
	st.stamina_energy = 100
	_check(DailyTraining.energy_cost(mgr)<=100-mgr.training_reserve() or DailyTraining.bundle(mgr)==1,"오늘의 훈련도 자동 훈련만큼 기력을 남긴다")
	st.stamina_energy = 14
	_check(DailyTraining.bundle(mgr)==0,"기력 15가 없으면 오늘의 훈련을 못 한다")
	st.stamina_energy = old_energy
	DailyTraining.mark(mgr)
	st.league.current_day += 1
	_check(not DailyTraining.done(mgr),"다음 날에는 다시 할 수 있다")
	st.league.current_day -= 1
	_check(DailyTraining.done(mgr),"오늘의 훈련은 하루 한 번")
	# 특별한 경기: 연속 기록과 목표 판정
	while not mgr.get_today_match().ok:
		st.league.current_day += 1
	st.progress["streak"] = 4
	var big := BigGames.today(mgr)
	_check(big.get("kind","")=="streak" and BigGames.cleared(big,{"h":1},false) and not BigGames.cleared(big,{"h":0},true),"4경기 연속 안타 뒤에는 5경기 도전")
	BigGames.note(st,{"ab":0,"bb":2})
	_check(st.progress.streak==4,"볼넷만 얻은 날은 연속 안타가 끊기지 않는다")
	BigGames.note(st,{"ab":4,"h":0})
	_check(st.progress.streak==0,"무안타면 연속 안타가 끝난다")
	var points := st.training_points
	mgr.apply_3d_appearance_result({"ab":4,"h":1,"big":big})
	var gained := st.training_points-points
	st.active_mission = {}
	points = st.training_points
	mgr.apply_3d_appearance_result({"ab":4,"h":1})
	_check(gained>=st.training_points-points+BigGames.TICKETS,"특별한 경기 목표를 이루면 훈련권을 더 준다")
	st.league.current_day = 0
	# 팀 훈련과 리더 효과
	var crew := TeamPower.members(st.league,st.player.team_id,"arms",st.player)
	var weakest: PlayerData = crew[0]
	weakest.stuff = 60; weakest.control = 70; weakest.movement = 70
	var team_up := func() -> int: return crew.reduce(func(sum: int, p: PlayerData) -> int: return sum + p.stuff + p.control + p.movement,0)
	var team_before: int = team_up.call()
	var today_no := st.league.current_day
	var days_used := 0
	for i in 6:
		st.league.current_day = today_no + i
		days_used += int(TeamPower.train(st,"arms",0.9).ok)
	_check(days_used == 6 and not TeamPower.train(st,"bats",0.9).ok and weakest.stuff == 62 and team_up.call() > team_before + 5,"팀 훈련은 하루 한 번 한 조를 통째로 키우고, 각자 낮은 능력치부터 오른다 (구위 %d, 조 합계 +%d)" % [weakest.stuff,team_up.call()-team_before])
	for i in 200:
		TeamPower.drill(st.league,[weakest] as Array[PlayerData],"arms",1.0,st.progress.team)
	_check(int(st.progress.team.up.arms[weakest.player_id]) == TeamPower.CAP,"팀 훈련은 한 시즌 한도까지만")
	st.league.current_day = today_no
	var was_status := st.player.roster_status
	st.player.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	TeamPower.note_game(st,{"h":3,"outs":21,"er":0})
	TeamPower.close_game(st)
	scout_sim.set_career_condition(st)
	_check(scout_sim.bonus_for(weakest) == 2 + int(Teammates.level(st,weakest) > 0) and scout_sim.bonus_for(st.league.get_team_players(st.league.teams[1 if st.league.teams[0].team_id == st.player.team_id else 0].team_id)[0]) == 0,"내가 크게 활약하면 다음 경기에 우리 팀 동료만 힘을 낸다")
	TeamPower.close_game(st)
	scout_sim.set_career_condition(st)
	_check(scout_sim.bonus_for(weakest) == 0,"내가 안 뛴 경기 뒤에는 리더 효과가 사라진다")
	st.player.roster_status = was_status
	# 장비: 경기에서만 힘을 보태고 1년이 지나면 사라진다
	var cash := st.personal_cash_krw
	st.personal_cash_krw = 40_000_000
	var slot := "rosin" if st.player.is_pitcher() else "bat"
	_check(Gear.buy(st,slot,2) and st.personal_cash_krw == 10_000_000 and not Gear.buy(st,slot,1) and not Gear.buy(st,slot,3),"장비는 정해진 값으로 사고, 낮은 등급이나 돈이 모자란 등급은 못 산다")
	scout_sim.set_career_condition(st)
	var stat_key: String = Gear.slots(st)[slot][3]
	_check(scout_sim.gear_for(st.player,stat_key) == 2 and scout_sim.gear_for(st.league.players.values()[0] if st.league.players.values()[0] != st.player else st.league.players.values()[1],stat_key) == 0,"장비는 내 선수에게만 적용된다")
	st.league.season_year += 1
	Gear.expire(st)
	_check(Gear.totals(st).is_empty() and st.progress.gear.is_empty(),"장비는 1년 뒤 수명이 다한다")
	st.league.season_year -= 1
	st.personal_cash_krw = cash
	_check_winter()
	_check_call_up()
	_check_legends()
	# 업적: 처음 한 번만 훈련권, 같은 해에는 한 번만 기록
	_check(Achievements.years(st,"40홈런").size()==1 and Achievements.years(st,"50홈런").is_empty(),"40홈런 업적 달성, 50홈런은 아직")
	var tickets := st.training_points
	st.check_records()
	_check(st.training_points==tickets and Achievements.years(st,"40홈런").size()==1,"업적은 같은 해에 두 번 주지 않는다")
	st.league.season_year += 1
	Achievements.unlock(st,["40홈런"] as Array[String])
	_check(st.training_points==tickets and Achievements.years(st,"40홈런").size()==2,"다음 해에 또 이루면 횟수만 늘어난다")
	st.league.season_year -= 1
	_check(Achievements.game_feats(p,{"h":4,"hr":1,"doubles":1,"triples":1})==(["사이클링 히트"] as Array[String]) and Achievements.game_feats(p,{"h":3,"hr":1,"doubles":1,"triples":1}).is_empty(),"단타까지 있어야 사이클링 히트")
	var ace: PlayerData = st.league.get_team_players(p.team_id).filter(func(x: PlayerData) -> bool: return x.is_pitcher())[0]
	_check("퍼펙트게임" in Achievements.game_feats(ace,{"so":9},{"outs":27,"r":0,"h":0,"bf":27},true) and "퍼펙트게임" not in Achievements.game_feats(ace,{},{"outs":27,"r":0,"h":0,"bf":28},true) and Achievements.game_feats(ace,{},{"outs":27,"r":0,"h":0,"bf":27},false).is_empty(),"볼넷이 있으면 노히트, 나눠 던지면 아무것도 아님")
	var hr_race: Dictionary = Achievements.race(st)[0]
	_check(hr_race.rank==1 and hr_race.leader==p,"홈런 1위")
	Achievements.close_season(st)
	var year := str(st.league.season_year)
	_check((year+" 홈런왕") in st.progress.titles and (year+" 도루왕") not in st.progress.titles,"1위만 타이틀, 기록이 없으면 타이틀 없음")
	var won := st.training_points
	Achievements.close_season(st)
	_check(st.training_points==won,"시즌 시상은 한 번만")
	var slots: Array[int] = []
	for trust in [0,50,100]:
		st.manager_trust = trust
		var sim := GameSimulator.new(st.league,101)
		sim.featured = p
		sim.set_career_condition(st)
		var club := sim._prepare_team(p.team_id)
		slots.append(club.lineup.find(p))
		_check(club.lineup.size()==9 and club.positions.size()==9 and slots.back()>=0,"신뢰 변동에도 타순과 수비 위치 유지")
	_check(slots[0]>=slots[1] and slots[1]>=slots[2] and slots[0]>slots[2],"감독 신뢰에 따라 타순 조절")


## 비시즌: 성적만큼 오르는 연봉, 협상과 조정, FA 시장
func _check_winter() -> void:
	var none: Array[String] = []
	var mvp: Array[String] = ["MVP"]
	var good := OffSeason.first_offer(60_000_000, OffSeason.fair_salary(6.0, 3, none), 50, 1.0)
	var bad := OffSeason.first_offer(60_000_000, OffSeason.fair_salary(-0.5, 3, none), 50, 1.0)
	_check(good > 300_000_000 and bad < 60_000_000 and bad >= 45_000_000, "잘하면 연봉이 몇 배로, 못하면 25%% 안에서 깎인다 (%d만 / %d만)" % [good / 10000, bad / 10000])
	_check(OffSeason.fair_salary(6.0, 3, mvp) > OffSeason.fair_salary(6.0, 3, none), "MVP는 몸값을 더 올린다")
	var mgr := CareerManager.new(77)
	mgr.create_player_and_draft("겨울", false, "CF", "POWER", 7)
	var st := mgr.state
	st.draft_round = 1
	st.draft_team_id = st.league.teams[0].team_id
	mgr.accept_draft_offer()
	st.stage = CareerState.Stage.OFFSEASON
	st.player.years_pro = 4
	OffSeason.open(st)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var first := st.pending_salary_offer_krw
	_check(not OffSeason.can_arbitrate(st), "협상도 하기 전에 조정을 신청할 수 없다")
	_check(OffSeason.ask_odds(st, 1.1) >= OffSeason.ask_odds(st, 1.45), "많이 부를수록 거절당하기 쉽다")
	for i in 40:
		if not OffSeason.can_ask(st): break
		OffSeason.ask(st, 1.45, rng)
	_check((st.pending_salary_offer_krw > first) == bool(OffSeason.winter(st).get("final", false)) and not OffSeason.ask(st, 1.1, rng), "두 번 거절당하거나 한 번 통하면 협상이 끝난다")
	if OffSeason.can_arbitrate(st):
		OffSeason.arbitrate(st, rng)
	_check(not OffSeason.can_arbitrate(st) and OffSeason.winter(st).final, "연봉 조정은 한 번으로 끝난다")
	OffSeason.open_market(st, rng)
	_check(st.pending_fa_offers.any(func(o: Dictionary) -> bool: return o.is_origin), "원소속 구단은 늘 제안한다")
	for offer: Dictionary in st.pending_fa_offers:
		_check(int(offer.total_4yr_krw) > int(offer.bonus) and OffSeason.yearly(offer) > 0, "계약금은 총액보다 적다")
	var weeks := 0
	while OffSeason.wait_week(st, rng):
		weeks += 1
	_check(weeks == OffSeason.WEEKS - 1 and not st.pending_fa_offers.is_empty(), "FA 시장은 4주 뒤 닫히고 제안은 남아 있다")
	var sizes := st.league.teams.map(func(t: TeamData) -> int: return st.league.get_team_players(t.team_id).size())
	st.player.years_pro = 9
	OffSeason.stove_league(st, rng)
	_check(sizes == st.league.teams.map(func(t: TeamData) -> int: return st.league.get_team_players(t.team_id).size()), "FA 이적 뒤에도 구단 인원이 맞는다")
	st.personal_cash_krw = 50_000_000
	_check(not mgr.train_abroad("power").is_empty() and st.personal_cash_krw == 20_000_000 and mgr.train_abroad("power").is_empty(), "해외 훈련은 겨울에 한 번")
	_check(mgr.accept_offseason_contract(-1).ok and not st.progress.has("winter"), "계약하면 비시즌이 끝난다")


## 1군과 2군: 성적으로 올라가고, 경고 뒤에도 부진하면 내려간다
func _check_call_up() -> void:
	var mgr := CareerManager.new(78)
	mgr.create_player_and_draft("이군", false, "CF", "POWER", 7)
	var st := mgr.state
	st.draft_round = 1
	st.draft_team_id = st.league.teams[0].team_id
	mgr.accept_draft_offer()
	var p := st.player
	for key: String in PlayerTalent.role_stats(p):
		p.set(key, 62)
	var good := {"ab": 4, "h": 2, "bb": 0, "doubles": 1}
	var bad := {"ab": 4, "h": 0, "bb": 0}
	for i in 8:
		CallUp.note(st, bad)
	_check(CallUp.in_farm(st) and not CallUp.ready(st), "2군 성적이 나쁘면 종합이 충분해도 못 올라간다")
	for i in 10:
		CallUp.note(st, good)
	_check(CallUp.ready(st), "2군에서 잘 치면 콜업 조건을 채운다")
	mgr.advance_pro_days(1)
	_check(p.roster_status == PlayerData.RosterStatus.FIRST_TEAM and RosterRules.first_team_count(st.league, p.team_id) <= GameConfig.ROSTER_1ST_REGISTER_MAX, "콜업되면 1군 인원을 넘지 않게 다른 선수가 내려간다")
	st.progress.erase("form")
	st.manager_trust = 30
	for i in 10:
		CallUp.note(st, bad)
	_check(not CallUp.review(st) and st.progress.has("warned") and p.roster_status == PlayerData.RosterStatus.FIRST_TEAM, "부진하면 경고부터 한다")
	for i in 6:
		CallUp.note(st, good)
	_check(not CallUp.review(st) and not st.progress.has("warned"), "경고 뒤 살아나면 1군에 남는다")
	for i in 10:
		CallUp.note(st, bad)
	CallUp.review(st)
	for i in 6:
		CallUp.note(st, bad)
	_check(CallUp.review(st) and CallUp.in_farm(st) and RosterRules.days_until_eligible(p, st.league.current_day) == 10, "계속 부진하면 2군으로 가고 10일을 기다린다")
	var trust := st.manager_trust
	var day := st.league.current_day
	for i in 6:
		st.league.current_day = day + i
		for rep in 3:
			TeamPower.note_drill(st, 0.8)
		CallUp.close_farm_day(st)
	_check(int(st.progress.farm_task) == CallUp.TASK_DAYS and st.manager_trust == trust + 15 and not CallUp.ready(st), "조정 과제를 채워도 10일은 기다린다")
	st.league.current_day = day + 10
	_check(CallUp.ready(st), "조정 과제를 마치면 2군 성적 없이도 돌아온다")
	var before := (st.progress.get("farm", []) as Array).size()
	while not mgr.team_game_today():
		st.league.current_day += 1
	p.set("contact", 40); p.set("power", 40); p.set("eye", 40); p.set("fielding", 40)
	mgr.advance_pro_days(1)
	_check((st.progress.get("farm", []) as Array).size() == before + 1 and st.league.get_batting_line(p.player_id).pa == 0 or p.roster_status == PlayerData.RosterStatus.FIRST_TEAM, "자동으로 넘긴 2군 경기도 기록되고 1군 기록에는 섞이지 않는다")
	var september := KboCalendar.day_index_of(st.league.season_year, 9, 1)
	_check(RosterRules.register_max(st.league, september - 1) == 29 and RosterRules.register_max(st.league, september) == 33, "9월에는 1군 자리가 늘어난다")
	for i in 7:
		RosterRules.ai_maintain_roster(st.league, p.team_id, september + i)
	_check(RosterRules.first_team_count(st.league, p.team_id) == 33 and CallUp.in_farm(st), "자동 엔트리 정리는 내 선수를 건드리지 않는다")


## 통산 순위, 프랜차이즈 스타, 영구결번
func _check_legends() -> void:
	var mgr := CareerManager.new(79)
	mgr.create_player_and_draft("전설", false, "CF", "POWER", 7)
	var st := mgr.state
	st.draft_round = 1
	st.draft_team_id = st.league.teams[0].team_id
	mgr.accept_draft_offer()
	var p := st.player
	var id := p.team_id
	p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	var rows: Dictionary = Legends.book(st).rows
	_check(Legends.table(st, false, 0).size() > 50 and Legends.standing(Legends.table(st, false, 0)).rank == 0, "시작할 때 지난 기록이 있고 나는 순위에 없다")
	rows[Legends.ME] = {"n": "전설", "p": false, "t": {id: [6, 29.0, 9000, 10, 10, 10]}}
	var line := st.league.get_batting_line(p.player_id)
	line.g = 100
	line.pa = 400
	line.ab = 350
	line.h = 150
	line.hr = 40
	var top := Legends.standing(Legends.table(st, false, 0, id))
	_check(top.rank == 1 and int(top.v) == 9150, "통산에 진행 중인 시즌을 더한다")
	var tickets := st.training_points
	Legends.note_game(st, {"h": 1})
	Legends.note_game(st, {"h": 1})
	_check(st.training_points == tickets + 6, "리그와 구단 1위 보상은 한 번씩만 준다")
	_check(not Legends.is_star(st), "7시즌이 안 되면 프랜차이즈 스타가 아니다")
	Legends.close_year(st)
	Legends.close_year(st)
	_check(int(rows[Legends.ME].t[id][0]) == 7 and int(rows[Legends.ME].t[id][2]) == 9150 and int(Legends.standing(Legends.table(st, false, 0)).v) == 9150, "시즌 기록은 한 번만 더한다")
	rows[Legends.ME].t[id][1] = 31.0 # 상대가 없는 시험용 리그의 WAR는 믿을 수 없다
	_check(Legends.is_star(st) and Legends.stars(st, id).any(func(r: Dictionary) -> bool: return r.id == Legends.ME), "7시즌과 WAR를 채우면 프랜차이즈 스타가 된다")
	st.progress["lead_next"] = 0
	TeamPower.close_game(st)
	_check(int(st.progress.lead) == 1, "프랜차이즈 스타는 못한 날에도 동료를 이끈다")
	st.progress["lead_next"] = 2
	TeamPower.close_game(st)
	_check(int(st.progress.lead) == 2, "리더 효과는 겹치지 않고 큰 쪽만 쓴다")
	p.team_id = st.league.teams[1].team_id
	_check(not Legends.is_star(st), "팀을 옮기면 사라진다")
	p.team_id = id
	_check(Legends.honor_team({"t": {id: [10, 45.0]}}) == id and Legends.honor_team({"t": {id: [10, 45.0], "X": [1, 0.0]}}) == "" and Legends.honor_team({"t": {id: [7, 60.0], "X": [5, 9.0]}}) == id, "영구결번은 원클럽맨이거나 한 구단에서 압도적이어야 한다")
	rows[Legends.ME].t[id][0] = 12
	rows[Legends.ME].t[id][1] = 70.0
	var number := p.jersey_number()
	_check(int(Legends.retire_me(st).get("no", 0)) == number and Legends.retire_me(st).is_empty(), "은퇴하면 한 번만 영구결번이 된다")
	st.progress = JSON.parse_string(JSON.stringify(st.progress)) # 저장을 거쳐도 이어진다
	st.retired = true
	mgr.create_player_and_draft("후계", false, "CF", "POWER", 8)
	st = mgr.state
	st.draft_round = 1
	st.draft_team_id = id
	mgr.accept_draft_offer()
	_check(st.progress.numbers.any(func(r: Dictionary) -> bool: return r.get("mine", false) and r.name == "전설") and Legends.table(st, false, 0)[0].name == "전설", "다음 선수의 리그에 선배의 번호와 기록이 남는다")
	_check(st.league.get_team_players(id).all(func(q: PlayerData) -> bool: return q.jersey_number() != number), "영구결번은 나도 동료도 달지 못한다")
	st.progress.erase("book")
	st.progress.erase("numbers")
	st.progress["career_archive"] = {"2027": st.league.get_team(id).team_name + "  ·  기록"}
	st.progress["h"] = 120
	st.league.season_year = 2028
	_check(int(Legends.book(st).rows[Legends.ME].t[id][2]) == 120, "예전 저장의 통산 기록도 이어진다")
