extends Node
## Phase 6 고도화(1~4번) 통합 검증 테스트:
## 1) SoundManager 프로시저럴 SFX 생성 + 3D 업그레이드 슬롯 + 주자 마커 + 카메라 셰이크
## 2) 3D 풀 매치 공수교대·스킵 -> 정규시즌 경기 결과 & 날짜 1일 확정 연동
## 3) KBO 포스트시즌(WC~한국시리즈) + 8/15 이후 외국인 제외 + 시상식 + 다년차 시즌 이월
## 4) v2 사기(Morale) & 팬 여론(Public Opinion) 활성화 + SaveManager 왕복 보존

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
	_check(Match3DController.SPEEDS == [1, 2, 4], "관전 속도와 공격 스킵 분리")
	for value: float in [59.9, 60.0, 70.0, 80.0, 90.0]:
		_check(PlayerData.ovr_grade(value) == ["C", "B", "A", "S", "SS"][floori(value / 10) - 5], "OVR 등급 경계 %s" % value)
	_test_sound_and_v2_morale_opinion()
	await _test_3d_full_match_and_date_advance()
	await _test_postseason_awards_and_rollover()
	_test_spirits_career_mode()
	_test_pitch_command_and_fielding()
	_test_auto_game_arsenal()
	_test_screen_flight_by_speed()
	_test_batted_ball_physics()
	_test_pitch_contact_shift()
	_test_foul_direction()
	_test_fielder_fatigue()
	await _test_pickoff()
	await _test_free_bullpen()
	_test_responsive_and_input_mode()
	_test_pitch_camera_styles()
	await _test_duel()
	_test_body_reuse()
	print("=== PHASE 6 UPGRADE TESTS: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


## 친구와 맞대결: 내 커리어 선수가 능력치와 모습 그대로 상대에게 가고, 경기는 규칙대로 끝난다
func _test_duel() -> void:
	var mgr := CareerManager.new(31)
	mgr.create_player_and_draft("김민준", true, "SP", "POWER", 77)
	var me: PlayerData = mgr.state.player
	me.height_cm = 197
	var ends: Array[DuelLink] = [DuelLink.new(), DuelLink.new()]
	for link: DuelLink in ends:
		link.mine = DuelLink.my_card(mgr)
		add_child(link)
	_check(ends[0].host(), "맞대결 방 만들기")
	ends[1].join_address("127.0.0.1")
	for i: int in 300:
		if not ends[0].theirs.is_empty() and not ends[1].theirs.is_empty():
			break
		await get_tree().create_timer(0.01).timeout
	_check(not ends[1].theirs.is_empty(), "같은 와이파이 연결과 선수 교환")
	if not ends[1].theirs.is_empty():
		var got := DuelLink.unpack(ends[1].theirs, true, false)
		_check(got.player_id == me.player_id and got.display_name == me.display_name and got.height_cm == 197 and got.jersey_number() == me.jersey_number() \
			and got.velocity == me.velocity and got.control == me.control and got.pitch_repertoire.size() == me.pitch_repertoire.size() and PlayerLook.of(got) == PlayerLook.of(me),
			"상대 화면에서도 내 선수의 능력치·구종·키·번호·얼굴이 그대로")
		var same := DuelLink.unpack(ends[1].theirs, true, true)
		_check(same.velocity == DuelLink.EVEN_STAT and same.composure == DuelLink.EVEN_STAT and same.height_cm == 197, "능력치 똑같이: 모습은 그대로")
	_check(DuelLink.unpack({"batter": {"contact": 9999, "style": "교타자"}}, false, false).contact == 100, "받은 능력치는 100을 넘지 못한다")
	ends[1].close()
	for i: int in 300:
		if ends[0].closed:
			break
		await get_tree().create_timer(0.01).timeout
	_check(ends[0].closed and ends[0].error_text != "", "상대가 나가면 끊긴 것을 안다")
	for link: DuelLink in ends:
		link.queue_free()
	for bad: Dictionary in [{}, {"k": "boom"}, {"k": "take"}, {"k": "take", "early": 1}, {"k": "pitch", "info": {}, "index": 0, "effort": 1.0, "seed": 1},
			{"k": "state", "away": 0, "home": 0, "inning": 1, "top": true, "balls": 0, "strikes": 0, "outs": 0, "bases": [1]}]:
		_check(not DuelLink.valid(bad), "잘못된 내용은 버린다 %s" % str(bad).left(30))
	_check(DuelLink.valid({"k": "take", "early": true}), "바른 내용은 받는다")
	for row: Array in [ # 이닝, 초, 원정, 홈, 방금 교대, 끝났나 (3이닝 경기)
			[3, true, 0, 2, false, false], [3, false, 0, 2, true, true], [3, false, 2, 2, false, false], [3, false, 2, 3, false, true],
			[4, true, 3, 2, true, true], [4, true, 2, 2, true, false], [4, true, 3, 2, false, false], [5, true, 2, 2, true, false], [6, true, 2, 2, true, true]]:
		_check(DuelLink.is_over(3, row[0], row[1], row[2], row[3], row[4]) == row[5], "맞대결 끝 판정 %s" % [row])


## 선수 모델은 다시 만들지 않고 색·번호·손만 바꾼다 (타자가 바뀔 때마다 멈칫하던 원인)
func _test_body_reuse() -> void:
	var slot := (load("res://scenes/visual_slots/character_visual_slot.tscn") as PackedScene).instantiate() as CharacterVisualSlot
	add_child(slot)
	var batter := CharacterVisualSlot.CharacterRole.BATTER
	slot.configure(batter, Color.RED, Color.WHITE, false, 7)
	var right := slot.athlete
	slot.configure(batter, Color.BLUE, Color.WHITE, false, 8)
	_check(slot.athlete == right and right.shirt_no.text == "8" and right._club == Color.BLUE, "같은 손이면 몸을 그대로 쓰고 번호와 색만 바꾼다")
	slot.configure(batter, Color.BLUE, Color.WHITE, true, 9)
	_check(slot.athlete != right and slot._skeleton == slot.athlete.sk and slot.athlete.throwing == AthleteRig.LEFT, "반대 손은 다른 몸")
	slot.configure(batter, Color.RED, Color.WHITE, false, 10)
	_check(slot.athlete == right and right.shirt_no.text == "10" and right._club == Color.RED and slot._visual_root.visible, "돌아온 우타자는 쉬던 몸을 다시 쓴다")
	slot.queue_free()


## 화면 비행 시간: 100km/h대는 아주 느리고, 140대는 넉넉하고, 155를 넘으면 1/3초 안에 온다
func _test_screen_flight_by_speed() -> void:
	var f := PitchAndBatPhysics.screen_flight_sec
	var proportional := true
	for speed in range(60, 171):
		proportional = proportional and is_equal_approx(speed * float(f.call(float(speed))), 60.9)
	_check(proportional, "60~170 km/h 화면 이동 속도 정비례")
	var e := PitchAndBatPhysics.pitch_effort
	_check(e.call(0.3) < 0.75 and absf(e.call(0.8) - 1.32) < 0.05 and e.call(1.0) > 1.7, "살살 던지면 체력을 덜, 세게 던지면 더 쓴다 (0.3: %.2f, 0.8: %.2f, 1.0: %.2f)" % [e.call(0.3), e.call(0.8), e.call(1.0)])
	_check(is_equal_approx(float(f.call(145.0)), 0.42), "145 km/h 기준 유지")


## 파울은 카메라를 그대로 두고 공만 날아가다 사라진다
func _test_foul_ball_flight(c: Match3DController) -> void:
	var mode: int = c.camera_rig.current_mode
	c._active_pitch_info = {"plate_world": Vector3(0.0, 0.8, 0.0)}
	c._start_foul_ball({"exit_velocity_kmh": 120.0, "launch_angle_deg": 30.0, "spray_angle_deg": 70.0})
	c._process_foul_ball(0.3)
	var moved: Vector3 = c._foul_ball["pos"]
	_check(moved.distance_to(Vector3(0.0, 0.8, 0.0)) > 5.0 and c.camera_rig.current_mode == mode, "파울 공이 날아가고 카메라는 그대로")
	c._process_foul_ball(Match3DController.FOUL_SHOW_SEC)
	_check(c._foul_ball.is_empty(), "파울 공은 잠깐 보이고 사라진다")


## 자동 경기에서는 구종 가치가 높은 3개의 평균을 투수 위력에 쓴다
func _test_auto_game_arsenal() -> void:
	var p := PlayerData.new()
	_check(is_equal_approx(GameSimulator.arsenal_grade(p), 60.0), "구종 없으면 기준값 60")
	for g: int in [90, 15, 70, 80]:
		p.pitch_repertoire.append(PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, g))
	_check(is_equal_approx(GameSimulator.arsenal_grade(p), 80.0), "자동 경기 구종 가치: 높은 3개 평균 (got %.1f)" % GameSimulator.arsenal_grade(p))


func _test_free_bullpen() -> void:
	var previous := GameSession.career_mgr
	var cm := CareerManager.new(6050)
	GameSession.career_mgr = cm
	cm.create_player_and_draft("연습투수", true, "SP", "VELOCITY", 6051)
	cm.state.draft_round = 2
	cm.state.draft_team_id = cm.state.league.teams[0].team_id
	cm.accept_draft_offer()
	cm.state.stamina_energy = 0
	cm.state.training_points = 3
	var xp := cm.state.training_xp.duplicate(true)
	var training := TrainingController.new()
	add_child(training)
	training._show_teammates()
	training._browse_player(-1)
	_check(training._index == training._candidates.size() - 1, "첫 타자에서 마지막으로 이동")
	for i in 2:
		training._browse_player(1)
		var hitter := training._candidates[training._index]
		training._choose_player()
		_check(training._rival == hitter and hitter.team_id == cm.state.player.team_id and not hitter.is_pitcher() and not training._is_exhausted(), "기력 없이 팀 타자 선택")
		var game := training._bullpen
		_check(not game.is_user_batting and not game._is_gm_full_match and game.current_pitcher == cm.state.player and game.current_batter == hitter, "실전 투구 UI에서 내 선수와 팀 타자 대결")
		_check(game.hud._pitch_buttons.size() == cm.state.player.pitch_repertoire.size() and not game.hud._mode_toggle_btn.visible, "내 구종만 표시")
		game.hud._pitch_buttons[0].button_down.emit()
		game.hud._pitch_buttons[0].button_down.emit()
		_check(game.state == Match3DController.MatchState.WINDUP, "실전 구종 버튼으로 투구 시작")
		game._release_active_pitch()
		game._ai_batter_will_swing = false
		game._process_pitch_in_flight(2.0)
		game._return_to_ready()
		_check(game._practice_pitches == 1 and game.state == Match3DController.MatchState.READY and game._energy_ratio() == 1.0, "자유 투구 후 다시 준비")
		game.hud._exit_btn.pressed.emit()
		await get_tree().process_frame
		_check(training._bullpen == null and training._root.visible, "타자 선택으로 복귀")
	_check(cm.state.stamina_energy == 0 and cm.state.training_points == 3 and cm.state.training_xp == xp, "자유 불펜은 기력과 성장에 영향 없음")
	training.queue_free()
	GameSession.career_mgr = previous


func _test_sound_and_v2_morale_opinion() -> void:
	# 사운드 엔진 합성 함수 검증 (헤드리스에서도 WAV 버퍼 생성 정상 동작 확인)
	var sm_node: Node = SoundManager
	_check(sm_node != null, "SoundManager Autoload 로드 확인")
	var wav: AudioStreamWAV = sm_node._synth_bat_crack(0.18, 880.0, 200.0, 0.9)
	_check(wav != null and wav.data.size() > 1000, "프로시저럴 배트 타격음 WAV 합성 확인 (%d bytes)" % wav.data.size())
	var fanfare: AudioStreamWAV = sm_node._synth_fanfare()
	_check(fanfare != null and fanfare.data.size() > 1000, "홈런 팡파르 WAV 합성 확인")

	# v2 사기 & 팬 여론 연동 + SaveManager 직렬화 검증
	var lg: LeagueState = SeasonSimulator.create_new_league(6001, 2027)
	lg.user_team_id = "SEO"
	var p1: PlayerData = lg.get_team_players("SEO", PlayerData.RosterStatus.FIRST_TEAM)[0]
	var m0: int = p1.morale
	RosterRules.demote(p1, 5)
	_check(p1.morale < m0, "말소 시 v2 사기(Morale) 하락 반영 (%d -> %d)" % [m0, p1.morale])

	var t_hi: TeamData = lg.get_team("SEO")
	var t_lo: TeamData = lg.get_team("SNK")
	t_hi.public_opinion = 95
	t_lo.public_opinion = 15
	FuturesAndFinanceManager.record_home_game_ticket_revenue(lg, "SEO")
	FuturesAndFinanceManager.record_home_game_ticket_revenue(lg, "SNK")
	_check(t_hi.ticket_income_season_krw > t_lo.ticket_income_season_krw, "v2 팬 여론 높을수록 홈 티켓 수익 증가 확인")

	var save_m: SaveManager = SaveManager.new()
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 6002)
	save_m.save_gm_slot("slot_3", lg, sim)
	var loaded: Dictionary = save_m.load_slot_into_objects("slot_3")
	var lg2: LeagueState = loaded["league"] as LeagueState
	_check(lg2.get_team("SEO").public_opinion == 95 and lg2.get_player(p1.player_id).morale == p1.morale, "SaveManager v2 사기/팬여론 왕복 무손실")
	save_m.delete_slot("slot_3")
	print("[TEST 1] 사운드 WAV 합성 & v2 사기/팬 여론 OK")


func _test_3d_full_match_and_date_advance() -> void:
	GameSession.start_new_gm_session(6010, "SEO")
	var today_game: Dictionary = GameSession.get_today_user_game()
	_check(not today_game.is_empty(), "개막일 우리 팀 경기 존재 확인")
	var day_before: int = GameSession.league.current_day
	GameSession.active_game_dict = today_game

	var packed: PackedScene = load("res://scenes/match3d/match_3d_scene.tscn") as PackedScene
	var inst: Node = packed.instantiate()
	add_child(inst)
	await get_tree().process_frame
	var ctrl: Match3DController = inst as Match3DController
	_check(ctrl != null and ctrl._is_gm_full_match, "3D 풀 매치 컨텍스트 진입 확인")

	_check_match_additions(ctrl)
	var sim := ctrl._match_sim
	var batter := sim._off.lineup[sim._off.batting_idx]
	var arm := sim._def.pitcher
	var pair := arm.player_id+"/"+batter.player_id
	sim.meetings[pair] = 1
	_check(sim.familiarity(batter,arm)==0,"두 번째 상대까지 기본 적응")
	sim.meetings[pair] = 2
	_check(sim.familiarity(batter,arm)==1,"세 번째 상대부터 적응")
	sim.meetings.erase(pair)
	_check(sim.conditions==GameSimulator.park_conditions(today_game.home,day_before,GameSession.league.season_year),"같은 구장과 날짜에 같은 날씨")
	_test_live_runners(ctrl)
	_test_robbed_runners(ctrl)
	_test_more_rules(ctrl)
	_test_foul_ball_flight(ctrl)
	_test_field_player_turn()

	# 주자 마커 & 주심 & 접점 카드 & 카메라 셰이크 호출 검증
	_check(ctrl.umpire_slot != null, "3D 주심(UmpireVisualSlot) 배치 확인")
	ctrl.bases = [true, false, true]
	ctrl.field_tracker.update_base_runners(ctrl.bases, true)
	ctrl.field_tracker.trigger_play_fx({"result_code": "GROUND_OUT", "fielder_pos": "SS", "fielder_target": Vector3(-12.0, 0.0, -35.0), "is_out": true})
	ctrl.hud.show_contact_feedback("포심", 148.5, Vector2(0.2, 0.1), true, Vector2(0.18, 0.08), -0.02, {"hit_quality": "PERFECT", "exit_velocity_kmh": 158.0, "launch_angle_deg": 24.0})
	ctrl.camera_rig.trigger_shake(0.1, 0.2)
	ctrl.stadium_slot.update_scoreboard_display("원정", 2, "홈", 1, 5, true, 1)

	# 잔여 이닝 스킵 -> 경기 결과 확정 & 같은 날짜 타 구장 시뮬레이션 & 날짜 1일 전진 검증
	ctrl._on_skip_rest_requested()
	await get_tree().process_frame

	_check(ctrl._match_finished, "3D 풀 매치 종료 상태 확정")
	_check(today_game.detail.highlights == sim.highlights and sim.highlights.size()<=8,"주요 장면과 일정 기록 동기화")
	_check(ctrl.hud.find_child("BoxScore", true, false) != null, "경기 종료 시 박스 스코어 표시")
	var box := MobileHudOverlay.build_box_score({
		"away_line": [0,0,0,0,0,0,0,0,0,0,0], "home_line": [0,0,0,0,0,0,0,0,0,1],
		"away_runs": 0, "home_runs": 1, "away_hits": 3, "home_hits": 7, "away_errors": 1, "home_errors": 0,
	}, "원정", "홈")
	_check(box.columns == 15 and box.get_child(41).text == "X" and box.get_child(42).text == "1", "연장 11회 및 생략된 공격과 득점 표시")
	box.free()
	_check(bool(today_game["played"]), "정규시즌 해당 경기 played=true 반영")
	_check(GameSession.league.current_day == day_before + 1, "3D 경기 종료 후 시즌 날짜 1일 자동 전진 (%d -> %d)" % [day_before, GameSession.league.current_day])
	_check(GameSession.league.games_played_count() == 5, "해당 날짜 5경기 모두 완료 반영 (got %d)" % GameSession.league.games_played_count())
	inst.queue_free()
	await get_tree().process_frame
	print("[TEST 2] 3D 풀 매치 -> 정규시즌 경기 결과 & 날짜 전진 연동 OK")


## 홈런 강탈은 일반 뜬공 아웃 경로를 한 번만 탄다: 3루 주자 태그업 득점, 2사면 무득점, 홈런 기록 없음
func _test_robbed_runners(c: Match3DController) -> void:
	var rr := RandomNumberGenerator.new()
	rr.seed = 1
	var park: Dictionary = Ballparks.current
	Ballparks.use("") # 이 타구는 표준 담장을 살짝 넘게 맞춰 두었다
	var robbed: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": 140.0, "launch_angle_deg": 26.0, "spray_angle_deg": -8.0, "spin_y": 0.5, "spin_side": 0.0}, c.current_batter, PitchAndBatPhysics.get_default_fielders(70), rr)
	Ballparks.current = park
	_check(robbed.get("robbed", false), "강탈 재현 타구")
	var sim: GameSimulator = c._match_sim
	var keep_state: int = c.state
	var keep_outs: int = c.outs
	for start_outs: int in [0, 2]:
		var batter: BattingLine = sim.league.get_batting_line(c.current_batter.player_id)
		var hr0: int = batter.hr
		var runs0: int = c.away_runs
		var outs0: int = c.outs
		c.outs = start_outs
		c.state = Match3DController.MatchState.BALL_IN_PLAY_TRACKING
		c.bases = [false, false, true]
		c._runners[2] = sim._make_runner(sim._off.lineup[8], true)
		c._active_play_result = robbed.duplicate()
		var moves: Array[Array] = []
		c._resolve_runners(moves)
		var scored: int = c.away_runs - runs0
		_check(batter.hr == hr0 and c.outs == (start_outs + 1) % 3 and scored == (1 if start_outs == 0 else 0), "강탈 %d사 3루: 아웃 1, 득점 %d, 홈런 없음 (득점 %d)" % [start_outs, 1 if start_outs == 0 else 0, scored])
		c.away_runs = runs0
		c.outs = outs0
		c.bases = [false, false, false]
		c._runners = [null, null, null]
	c.state = keep_state
	c.outs = keep_outs


func _test_live_runners(c: Match3DController) -> void:
	var r100: float = PitchAndBatPhysics.get_command_radius_norm(c.current_pitcher, 1.0)
	var r50: float = PitchAndBatPhysics.get_command_radius_norm(c.current_pitcher, 0.5)
	var r0: float = PitchAndBatPhysics.get_command_radius_norm(c.current_pitcher, 0.0)
	_check(r50 > r100 * 1.4 and r0 - r50 > r50 - r100, "지칠수록 제구 범위가 점점 더 빨리 넓어짐 (%.2f→%.2f→%.2f)" % [r100, r50, r0])
	var keep_state: int = c.state
	var keep_s: int = c.strikes
	var keep_user: bool = c.is_user_batting
	c.is_user_batting = true
	c.state = Match3DController.MatchState.WINDUP
	c._early_swing = false
	c._swing_already_attempted = false
	c._on_user_swing_triggered("CONTACT", Vector2.INF)
	_check(c._early_swing and c._swing_already_attempted, "투구 동작 중 스윙은 그 공의 헛스윙으로 남음")
	c._early_swing = false
	c._swing_already_attempted = false
	var ft: FieldTracker3D = c.field_tracker
	ft.defer_rings = true
	ft._show_fx_ring(Vector3.ZERO, Color.RED)
	var waited: bool = not ft._result_fx_ring.visible and not ft._pending_ring.is_empty()
	ft.release_ring(5.0)
	_check(waited and not ft.defer_rings and ft._pending_ring.is_empty(), "아웃·세이프 원은 판정이 끝날 때까지 미뤘다가 띄운다")
	c.state = keep_state
	c.strikes = keep_s
	c.is_user_batting = keep_user
	var sim: GameSimulator = c._match_sim
	var pitcher: PitchingLine = sim.league.get_pitching_line(c.current_pitcher.player_id)
	var batter: BattingLine = sim.league.get_batting_line(c.current_batter.player_id)
	var moves: Array[Array] = []
	c.state = Match3DController.MatchState.BALL_IN_PLAY_TRACKING
	c.bases = [false, false, true]
	c._runners[2] = sim._make_runner(sim._off.lineup[8], true)
	c._active_play_result = {"result_code":"FLY_OUT", "is_out":true, "fielder_target":Vector3(0, 0, -120)}
	c._resolve_runners(moves)
	_check(c.outs == 1 and pitcher.outs == 1 and batter.pa == 1 and batter.ab == 0 and batter.sf == 1 and batter.rbi == 1, "희생플라이 1타점, 타수 제외")
	_check(moves == [[3, 4]] and not c.bases.has(true) and c.away_runs == 1, "태그업 경로와 실제 득점 일치")
	batter = sim.league.get_batting_line(c.current_batter.player_id)
	c.bases = [true, false, true]
	c._runners[0] = sim._make_runner(sim._off.lineup[7], true)
	c._runners[2] = sim._make_runner(sim._off.lineup[6], true)
	c._active_play_result = {"result_code":"GROUND_OUT", "is_out":true, "fielder_target":Vector3(1, 0, -37), "fielder_pos":"SS"}
	c._plan_defense()
	c._throw_target = 2
	c._begin_throw(0.8)
	c._throw_target = 1
	c._begin_throw(c._throws.back().end) # 2루에서 받아 바로 1루로
	moves.clear()
	c._resolve_throw(moves)
	_check(c.away_runs == 1 and c.outs == 0 and not c.is_top_inning and not c.bases.has(true), "1사 병살로 이닝 종료, 3루 주자 득점 없음")
	_check(batter.gidp == 1 and batter.pa == 1 and batter.ab == 1 and batter.rbi == 0 and pitcher.outs == 3, "병살은 타석 하나와 투수 아웃 두 개")
	# 송구 판정: 빈 2루에 던진 뒤에도 달리는 타자를 1루에서 잡을 수 있고, 다 멈추면 끝난다
	c.bases = [false, false, false]
	c._live_paths = [[0, 1, 4.4, 0.0, "타자"]] as Array[Array]
	c._active_play_result = {"result_code":"GROUND_OUT", "is_out":true, "fielder_target":Vector3(1, 0, -37), "fielder_pos":"SS"}
	c._throws = [{"base": 2, "start": 0.8, "end": 2.2, "by": "SS", "carry": false}] as Array[Dictionary]
	c._track_elapsed = 2.3
	_check(c._is_play_alive() and c._throw_outs().is_empty(), "주자가 달리는 동안은 계속 던질 수 있다")
	c._throw_target = 1
	c._throw_if_ready(0.016)
	_check(c._throws.size() == 2 and c._throw_outs().size() == 1 and c._throw_outs()[0][3], "두 번째 송구로 타자 포스아웃")
	c._track_elapsed = 4.5
	_check(not c._is_play_alive(), "주자가 없으면 상황 종료")
	# 1루에서 타자를 먼저 잡으면 2루 주자는 태그해야 한다
	c.bases = [true, false, false]
	c._live_paths = [[1, 2, 3.7, 0.0, "주자"], [0, 1, 4.4, 0.0, "타자"]] as Array[Array]
	c._throws = [{"base": 1, "start": 0.8, "end": 2.2}, {"base": 2, "start": 2.2, "end": 3.6}] as Array[Dictionary]
	_check(c._throw_outs().size() == 1, "앞에서 타자가 잡히면 포스가 풀린다")
	c._throws[1].end = 2.8
	_check(c._throw_outs().size() == 1, "비포스 송구는 먼저 도착해도 태그 없이는 아웃이 아니다")
	c._throws[1].tag_time = 3.4
	c._throws[1].tagged = 1
	_check(c._throw_outs(3.39).size() == 1 and c._throw_outs(3.4).size() == 2, "글러브가 닿는 순간에 태그 아웃")
	# 주자는 공을 보고 더 뛸지 정한다: 공이 멀면 2루까지, 공이 2루로 먼저 오면 1루에서 멈춘다
	c._defending = true
	c.outs = 0
	c.bases = [false, false, false]
	for ball_wins: bool in [false, true]:
		c._active_play_result = {"result_code":"SINGLE", "result_label":"SINGLE", "bases_gained":1, "is_out":false, "fielder_target":Vector3(0, 0, -60 if ball_wins else -110), "fielder_pos":"CF"}
		c._live_paths = [[0, 1, 4.2, 0.0, "타자", 0.0, 0.1, -1.0]] as Array[Array]
		c._throws.clear()
		c._track_elapsed = 4.1
		c._track_total_time = 1.5 if ball_wins else 6.0
		c._decide_runners()
		_check(c._live_paths[0][1] == (1 if ball_wins else 2) and c._active_play_result.result_code == ("SINGLE" if ball_wins else "DOUBLE"), "타자 주자의 2루 도전 판단 (공이 먼저: %s)" % ball_wins)
	# 아무 루도 누르지 않으면 외야수가 타자 앞 루로 던진다
	c._track_elapsed = 9.0
	c._throw_target = 0
	c._throws.clear()
	c._throw_if_ready(0.016)
	_check(c._throws.size() == 1 and c._throws[0].base == 2, "송구를 안 누르면 자동으로 내야에 던진다")
	c._defending = false
	# 우리 공격: 진루를 누르면 한 루 더 가고, 귀루를 누르면 방금 지난 루로 돌아와 멈춘다
	c._running = true
	c._held_runners.clear()
	c._throws.clear()
	c._active_play_result = {"result_code":"SINGLE", "result_label":"SINGLE", "bases_gained":1, "is_out":false, "fielder_target":Vector3(0, 0, -110), "fielder_pos":"CF"}
	c._live_paths = [[0, 1, 4.0, 0.0, "타자", 0.0, 9.0, -1.0]] as Array[Array]
	c._track_elapsed = 4.0
	c._on_run_ordered(true)
	_check(c._live_paths[0][1] == 2 and c._active_play_result.result_code == "DOUBLE", "진루: 타자가 2루로")
	c._track_elapsed = 6.0
	c._on_run_ordered(false)
	var back: Array = c._live_paths[0]
	_check(back[1] == 1 and not c._is_forced(back) and c._active_play_result.result_code == "SINGLE" and is_equal_approx(c._arrival(back), 8.0), "귀루: 1루로 돌아오고 안타는 1루타")
	c._track_elapsed = 8.1
	c._decide_runners()
	_check(is_equal_approx(c._path_progress(back), 1.0) and back[1] == 1, "귀루 뒤에는 시키기 전까지 멈춘다")
	c._held_runners.clear()
	c._live_paths = [[2, 3, 4.0, 0.0, "앞 주자", 0.0, 0.0, -1.0], [0, 1, 4.0, 0.0, "타자", 0.0, 0.0, -1.0]] as Array[Array]
	c._track_elapsed = 3.0
	var board := c.hud.base_diamond_widget
	c._run_speeds.assign([60, 60, 60, 60])
	board.set_live(true, false)
	c.hud.set_run_buttons(true)
	c._show_runner_board()
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = board._faces()[0].pos
	board._gui_input(touch)
	_check(c._live_paths[0][1] == 2 and c._live_paths[1][1] == 1 and c._held_runners.has(2), "달리는 앞 주자 얼굴 한 번으로 귀루")
	c._track_elapsed += 0.2
	c._show_runner_board()
	touch.position = board._faces()[0].pos
	board._gui_input(touch)
	_check(c._live_paths[0][1] == 3 and not c._held_runners.has(2), "귀루 중 다시 터치하면 진루")
	c._track_elapsed = 5.0
	c._show_runner_board()
	_check(c.hud._run_buttons.get_child_count() == 1 and c.hud._next_go, "주루 버튼은 한 개이며 정지 후 진루로 전환")
	c.hud._run_buttons.get_child(0).button_down.emit()
	_check(not c.hud._next_go, "진루 직후 같은 버튼이 귀루로 전환")
	_check(c._live_paths[0][1] == 4 and c._live_paths[1][1] == 2 and c._held_runners.is_empty(), "전체 진루로 다시 함께 출발")
	var path: Array = c._live_paths[1]
	c._track_elapsed = c._arrival(path) - 0.35
	c._throws.append({"base": 2, "end": c._track_elapsed + 0.30})
	_check(c._close_play(path), "송구와 0.05초 차이이면 슬라이딩")
	c._throws.back().end += 1.0
	_check(not c._close_play(path), "여유 있는 진루는 슬라이딩하지 않음")
	c._throws.clear()
	c.hud.set_run_buttons(false)
	board.set_live(false)
	# 상대 야수는 잡을 수 있는 주자에게 알아서 던진다
	c._live_paths = [[0, 2, 4.0, 0.0, "타자", 0.0, 9.0, -1.0]] as Array[Array]
	c._track_total_time = 2.0
	c._track_elapsed = 2.5
	c._throw_target = 0
	c._throw_if_ready(0.016)
	_check(c._throws.size() == 1 and c._throws[0].base == 2 and c._throws[0].by == "CF", "상대 중견수가 2루로 송구")
	# 공은 손을 떠날 때까지 던지는 야수에게 있다
	c._track_elapsed = c._throws[0].start + c._throws[0].wind * 0.5
	_check(c._thrown_ball_pos().distance_to(c.field_tracker.hand_position("CF", false)) < 0.01 and c.field_tracker.in_hand, "던지기 전에는 공이 손에 있다")
	# 중계 야수를 거쳐 홈으로
	c._cutoff = "SS"
	c.field_tracker.cutoff_pos = Vector3(0, 0.4, -70)
	c._throws.clear()
	c._throw_target = Match3DController.CUTOFF
	c._begin_throw(2.0)
	c._throw_target = 4
	c._begin_throw(c._throws[0].end)
	_check(c._throws[1].by == "SS" and c._throws[1].end > c._throws[0].end, "중계 야수가 받아서 홈으로 던진다")
	# 1루수가 베이스 가까이서 잡으면 던지지 않고 직접 밟는다
	c._active_play_result = {"result_code":"GROUND_OUT", "is_out":true, "fielder_target":Vector3(18, 0, -20), "fielder_pos":"1B"}
	c._throws.clear()
	c._throw_target = 1
	c._begin_throw(1.0)
	_check(c._throws[0].carry and c._ball_holder() == "1B", "1루수가 직접 1루를 밟는다")
	# 공이 잡히면 날아온 궤적 점이 사라진다
	c.field_tracker._spawn_trail_dot(Vector3.ZERO, null)
	c.field_tracker.clear_trail()
	_check(c.field_tracker._trail_dots_root.get_children().all(func(n: Node) -> bool: return n.is_queued_for_deletion()), "궤적 점 지우기")
	c._running = false
	c._cutoff = ""
	c._live_paths.clear()
	c._throws.clear()
	c._throw_target = 0
	c.outs = 2
	c.bases = [false, false, true]
	c._runners[2] = sim._make_runner(sim._off.lineup[8], true)
	c._active_play_result = {"result_code":"FLY_OUT", "is_out":true, "fielder_target":Vector3(0, 0, -120)}
	moves.clear()
	c._resolve_runners(moves)
	_check(c.home_runs == 0 and moves.is_empty() and c.inning == 2, "2사 뜬공은 태그업 불가")
	# 만루 땅볼에 타자만 아웃되면 주자 셋은 모두 밀려서 진루한다
	var always: bool = true
	for _i: int in range(30):
		c.outs = 0
		c.bases = [true, true, true]
		for b: int in range(3):
			c._runners[b] = sim._make_runner(sim._off.lineup[6 + b], true)
		c._active_play_result = {"result_code":"GROUND_OUT", "is_out":true, "fielder_target":Vector3(20, 0, -30), "fielder_pos":"1B", "trajectory_times":[0.0, 9.0]}
		c._active_batted_info = {"exit_velocity_kmh":90.0}
		moves.clear()
		c._ground_advance(moves)
		always = always and moves == [[3, 4], [2, 3], [1, 2]]
	_check(always, "밀려 가는 주자는 반드시 진루")
	# 9회말 동점 3루 주자: 2루타를 쳐도 끝내기 안타(단타) 1점만
	c.is_top_inning = false
	c.inning = 9
	sim._inning = 9
	sim._is_top = false
	sim._off = sim._home # 홈 공격
	sim._def = sim._away
	c.current_batter = sim._off.lineup[sim._off.batting_idx]
	sim._home.runs = sim._away.runs
	c._sync_runs_from_sim()
	c.outs = 0
	c.bases = [true, false, true]
	for b: int in [0, 2]:
		c._runners[b] = sim._make_runner(sim._off.lineup[6 + b], true)
	batter = sim.league.get_batting_line(c.current_batter.player_id)
	var doubles: int = batter.doubles
	var hits: int = batter.h
	c._live_paths.clear()
	c._active_play_result = {"result_code":"DOUBLE", "is_out":false, "bases_gained":2, "fielder_target":Vector3(0, 0, -100)}
	moves.clear()
	c._resolve_runners(moves)
	_check(c.home_runs == c.away_runs + 1 and batter.h == hits + 1 and batter.doubles == doubles, "끝내기는 결승점까지만, 안타도 필요한 만큼만")
	_check(sim._game_over, "끝내기 성립")
	sim._game_over = false
	sim._home.runs = 0
	sim._off = sim._away
	sim._def = sim._home
	c.current_batter = sim._off.lineup[sim._off.batting_idx]
	sim._is_top = true
	sim._inning = 2
	c.is_top_inning = true
	c.inning = 2
	c._sync_runs_from_sim()
	c._clear_bases()
	c.state = Match3DController.MatchState.READY
	c._return_to_ready()


func _test_postseason_awards_and_rollover() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(6020, 2027)
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 6021)
	sim.simulate_to_end()

	# 8월 15일 이후 계약 외국인 포스트시즌 제외 규정 검증
	var top_tid: String = String(lg.get_standings()[0]["team_id"])
	var regs: Array[PlayerData] = ForeignPlayerManager.get_team_foreign_summary(lg, top_tid)["regulars"] as Array[PlayerData]
	var late_foreign: PlayerData = regs[0]
	late_foreign.foreign_signed_month = 8
	late_foreign.foreign_signed_day = 20
	var ps_active: Array[PlayerData] = RosterRules.get_active_roster(lg, top_tid, true)
	_check(not ps_active.has(late_foreign), "8월 15일 이후 계약 외국인 포스트시즌 엔트리 자동 제외 검증")

	# 포스트시즌 개막 + 시상식 + 한국시리즈 우승까지 완주
	var ps_start: Dictionary = sim.postseason_mgr.start_postseason(lg)
	_check(bool(ps_start["ok"]), "포스트시즌 개막 성공")
	var aw: Dictionary = sim.postseason_mgr.awards_summary
	_check(not (aw.get("mvp", {}) as Dictionary).is_empty(), "정규시즌 MVP 시상 산출")
	_check((aw.get("golden_gloves", {}) as Dictionary).size() >= 8, "골든글러브 부문 산출 (%d개 포지션)" % (aw.get("golden_gloves", {}) as Dictionary).size())

	var ps_end: Dictionary = sim.postseason_mgr.simulate_all_remaining(lg)
	_check(not String(ps_end["champion_id"]).is_empty(), "한국시리즈 최종 우승 구단 결정: %s" % String(ps_end["champion_name"]))
	_check(sim.postseason_mgr.series_history.size() == 4, "WC·준PO·PO·한국시리즈 4단계 완주 (got %d)" % sim.postseason_mgr.series_history.size())

	# 다년차 차기 시즌 이월 검증
	var sample_p: PlayerData = lg.get_team_players(top_tid, PlayerData.RosterStatus.FIRST_TEAM)[0]
	var age_before: int = sample_p.age
	var roll: Dictionary = sim.postseason_mgr.advance_to_next_season(lg, 6022)
	sim.refresh_season_bounds()
	_check(bool(roll["ok"]) and lg.season_year == 2028, "2028 차기 시즌 이월 확인")
	_check(lg.current_day == 0 and lg.schedule.size() == 720, "새 시즌 일정 720경기 재편성 확인")
	_check(sample_p.age == age_before + 1, "선수 에이징(나이+1) 반영 확인")
	_check(not lg.career_batting.is_empty(), "통산 기록 누적 확인")

	# GM 대시보드 UI에 포스트시즌 탭 포함 6개 탭 정상 로드 확인
	GameSession.league = lg
	GameSession.season_sim = sim
	var gm_res: PackedScene = load("res://scenes/ui/gm_dashboard_scene.tscn") as PackedScene
	var gm_inst: Node = gm_res.instantiate()
	add_child(gm_inst)
	await get_tree().process_frame
	var gm_ctrl: GmDashboardController = gm_inst as GmDashboardController
	_check(gm_ctrl != null and gm_ctrl._postseason_panel != null, "GM 대시보드 포스트시즌 탭 통합 확인")
	gm_inst.queue_free()
	await get_tree().process_frame
	print("[TEST 3] KBO 포스트시즌·8/15제외·시상식·다년차 이월 OK")


## 20구종 모두: 정한 코스에 도착하고, 좌투수는 좌우만 반대이며, 구종마다 휘는 방향이 맞다.
func _test_every_pitch(p: PlayerData, rng: RandomNumberGenerator) -> void:
	var form: PlayerData.PitchingForm = p.pitching_form
	p.pitching_form = PlayerData.PitchingForm.THREE_QUARTER
	var cat := PitchTypeData.PitchCategory
	var moves: Dictionary = {}
	for c: PitchTypeData.PitchCategory in cat.values():
		var pitch: PitchTypeData = PitchTypeData.create_preset(c, 70)
		_check(SaveManager._deserialize_pitch_type(SaveManager._serialize_pitch_type(pitch)).pitch_id == pitch.pitch_id, "%s 저장 보존" % pitch.display_name)
		var brk: Array[Vector2] = []
		for side: PlayerData.Handedness in [PlayerData.Handedness.RIGHT, PlayerData.Handedness.LEFT]:
			p.throws = side
			rng.seed = 5
			var info: Dictionary = PitchAndBatPhysics.compute_pitch_trajectory(p, pitch, Vector2(0.3, -0.4), 1.0, Vector3(0.0, 1.8, -17.0), rng)
			brk.append(info["break_norm"])
			_check(PitchAndBatPhysics.sample_pitch_position(info, 1.0).is_equal_approx(info["plate_world"]) and PitchAndBatPhysics.sample_pitch_position(info, 0.0).is_equal_approx(info["release_world"]), "%s 출발점과 도착점" % pitch.display_name)
			_check(absf(float(info["speed_kmh"]) / (p.get_max_velocity_kmh() * pitch.velocity_ratio) - 1.0) < 0.08, "%s 구속 %.0f" % [pitch.display_name, info["speed_kmh"]])
		_check(is_equal_approx(brk[0].x, -brk[1].x) and is_equal_approx(brk[0].y, brk[1].y), "%s 좌투는 좌우만 반대" % pitch.display_name)
		p.throws = PlayerData.Handedness.RIGHT
		moves[c] = PitchAndBatPhysics.get_movement_m(p, pitch)
	_check(moves[cat.SINKER].x < moves[cat.TWO_SEAM].x and moves[cat.TWO_SEAM].x < moves[cat.FOUR_SEAM].x, "우투 싱커·투심은 포수가 볼 때 왼쪽으로")
	_check(moves[cat.SWEEPER].x > moves[cat.SLIDER].x and moves[cat.SLIDER].x > moves[cat.CUTTER].x and moves[cat.CUTTER].x > 0.0, "스위퍼 > 슬라이더 > 커터 순서로 오른쪽")
	_check(moves[cat.TWELVE_SIX].y < moves[cat.CURVEBALL].y and moves[cat.CURVEBALL].y < moves[cat.FORKBALL].y and moves[cat.FORKBALL].y < moves[cat.SPLITTER].y, "12-6 커브가 가장 많이 떨어진다")
	var fb := func(g: int) -> Vector2: return PitchAndBatPhysics.get_movement_m(p, PitchTypeData.create_preset(cat.FOUR_SEAM, g))
	_check(fb.call(90).y > fb.call(60).y and fb.call(60).y > fb.call(30).y and is_equal_approx(fb.call(60).y, PitchTypeData.FASTBALL_IVB_CM / 100.0), "직구 가치가 높을수록 더 떠오르고, 60이 보통 직구")
	var cv := func(g: int) -> float: return (PitchAndBatPhysics.get_movement_m(p, PitchTypeData.create_preset(cat.CURVEBALL, g)) - fb.call(60)).length()
	_check(absf(cv.call(100) / cv.call(1) - 1.8 / PitchAndBatPhysics.grade_break_mult(1)) < 0.01, "구종 가치 1→100에 휘는 폭 약 0.76배→1.8배")
	p.pitching_form = form


func _test_pitch_command_and_fielding() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 6100
	var p: PlayerData = PlayerData.create_sample_pitcher()
	p.control = 50
	var radius: float = PitchAndBatPhysics.get_command_radius_norm(p)
	_check(PitchAndBatPhysics.get_command_radius_norm(p, 0.2) > radius, "체력이 줄면 제구 범위가 커진다")
	_check(PitchAndBatPhysics.roll_command_error(p, 1.0, rng).length() <= radius * 0.2, "완벽 투구는 중심에 모인다")
	_check(PitchAndBatPhysics.running_time(95) < PitchAndBatPhysics.running_time(40), "주력에 따라 도착 시간 차이")
	_check(PitchAndBatPhysics._throw_sec(Vector3(0,0,-80), 4, "CF", 90) < PitchAndBatPhysics._throw_sec(Vector3(0,0,-80), 4, "CF", 40), "강한 어깨가 먼저 홈에 송구")
	_check(PitchAndBatPhysics._throw_sec(Vector3(-10,0,-25), 1, "SS", 60, 90) < PitchAndBatPhysics._throw_sec(Vector3(-10,0,-25), 1, "SS", 60, 40), "수비가 높으면 공을 빨리 빼서 던진다")
	var err_rng := RandomNumberGenerator.new()
	var err_play: Dictionary = {}
	for i in 3000:
		err_rng.seed = i
		var r: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": 150.0, "launch_angle_deg": -2.0, "spray_angle_deg": 10.0}, PlayerData.create_sample_batter(), PitchAndBatPhysics.get_default_fielders(20), err_rng)
		if r.result_code == "ERROR":
			err_play = r
			break
	_check(not err_play.is_empty() and err_play.trajectory_times.back() > err_play.drop_time and err_play.fielder_target == Vector3(err_play.trajectory_points.back().x, 0.0, err_play.trajectory_points.back().z), "실책은 공을 놓치고 굴러간 자리에서 다시 줍는다")
	var inside: bool = true
	var outside: bool = true
	for _i: int in range(500):
		inside = inside and PitchAndBatPhysics.roll_command_error(p, rng.randf_range(PitchAndBatPhysics.GOOD_RELEASE, 1.0), rng).length() <= radius
		var miss: float = PitchAndBatPhysics.roll_command_error(p, rng.randf_range(0.05, 0.6), rng).length()
		outside = outside and miss >= radius * 0.75 - 0.0001 and miss <= radius + 0.0001
	_check(inside, "게이지를 맞추면 항상 제구 범위 안으로 간다")
	_check(outside, "게이지를 놓쳐도 제구 범위 안, 가장자리 쪽으로 간다")
	var kp := PitchTypeData.create_preset(PitchTypeData.PitchCategory.KNUCKLEBALL, 70)
	var k_in: bool = true
	for _i: int in range(200):
		var ki: Dictionary = PitchAndBatPhysics.compute_pitch_trajectory(p, kp, Vector2.ZERO, rng.randf_range(0.05, 1.0), Vector3(0.0, 1.8, -17.0), rng)
		k_in = k_in and (ki["actual_zone_norm"] as Vector2).length() <= PitchAndBatPhysics.get_command_radius_norm(p, 1.0, kp) + 0.0001
	_check(k_in, "너클볼도 제구 범위 밖으로 안 나간다")
	var info: Dictionary = PitchAndBatPhysics.compute_pitch_trajectory(p, PitchTypeData.create_preset(PitchTypeData.PitchCategory.CURVEBALL, 70), Vector2(0.0, -2.0), 1.0, Vector3(0.0, 1.8, -17.0), rng)
	_check(not bool(info["is_strike"]), "스트라이크존 밖으로 던지면 볼")
	# 구단 색: 어느 두 팀도 헷갈리지 않고, 예전 저장 파일도 새 색으로 열린다
	var defs := RosterGenerator.get_team_defs()
	var nearest := 9.0
	for a: int in defs.size():
		for b: int in range(a + 1, defs.size()):
			var c: Color = defs[a]["c1"] - defs[b]["c1"]
			nearest = minf(nearest, Vector3(c.r, c.g, c.b).length())
	_check(nearest > 0.25, "구단 색이 서로 다르다 (가장 가까운 거리 %.2f)" % nearest)
	_check(SaveManager._deserialize_team({"team_id": "BSN", "c1": [0.05, 0.18, 0.4, 1.0]}).primary_color.is_equal_approx(Color(0.0, 0.5, 0.52)), "예전 저장 파일도 지금 구단 색")
	# 겉모습: 같은 선수는 늘 같고, 선수끼리는 다르다
	var looks := {}
	var faces := {}
	for i: int in 60:
		var who := PlayerData.new(); who.player_id = "LOOK_%d" % i; who.display_name = "선수%d" % i
		var look := PlayerLook.of(who)
		if i == 0:
			_check(look == PlayerLook.of(who), "같은 선수는 늘 같은 모습")
		faces[[look["jaw"], look["nose"], look["eye"], look["mouth"]]] = true
		looks[[look["eyes"], look["beard"], look["hair"], look["long_hair"], look["sleeve_l"], look["sleeve_r"], look["high_socks"], look["necklace"], look["tone"]]] = true
	_check(faces.size() == 60, "선수 60명의 이목구비가 모두 다르다 (%d)" % faces.size())
	_check(looks.size() >= 45, "선수 60명의 모습이 45가지 이상 (%d)" % looks.size())
	var tall := PlayerData.new(); tall.height_cm = 195
	var short := PlayerData.new(); short.height_cm = 170
	PitchAndBatPhysics.set_batter_zone(tall)
	var tall_top: float = PitchAndBatPhysics.zone_norm_to_world(Vector2(0, 1)).y
	PitchAndBatPhysics.set_batter_zone(short)
	_check(absf(PitchAndBatPhysics.zone_norm_to_world(Vector2(0, -1)).y - 0.47) < 0.005 and tall_top > PitchAndBatPhysics.zone_norm_to_world(Vector2(0, 1)).y + 0.1, "ABS 존 높이는 키의 27.64%~56.35%")
	PitchAndBatPhysics.set_batter_zone(null)
	_check(absf(GameConfig.STRIKE_ZONE_HALF_WIDTH_M * 2.0 - 0.4718) < 0.001, "ABS 존 폭은 홈플레이트 + 좌우 2cm")
	var low: Dictionary = info.duplicate()
	for y: float in [-1.12, -0.85]:
		low["actual_zone_norm"] = Vector2(0.0, y)
		low["plate_world"] = PitchAndBatPhysics.zone_norm_to_world(Vector2(0.0, y))
		_check(PitchAndBatPhysics.is_strike_pitch(low) == (y > -1.0), "낮게 떨어지는 커브: 중간면만 스치면 볼, 끝면도 스치면 스트라이크 (%.2f)" % y)
	_check(PitchAndBatPhysics.sample_pitch_position(info, 1.0).is_equal_approx(info["plate_world"] as Vector3), "휜 공도 정해진 코스에 도착")
	_check(PitchAndBatPhysics.sample_pitch_position(info, 0.5).y > ((info["release_world"] as Vector3).y + (info["plate_world"] as Vector3).y) * 0.5 + 0.2, "커브는 떠올랐다가 떨어진다")
	_test_every_pitch(p, rng)

	# 보통 속도 땅볼을 좌우로 고르게 보내면 내야가 절반 이상 막되, 빈틈도 있어야 한다
	var batter := PlayerData.create_sample_batter()
	var swings: Array[Dictionary] = []
	for direction: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		rng.seed = 77
		swings.append(PitchAndBatPhysics.evaluate_swing(batter, p, info, info.actual_zone_norm, 0, "CONTACT", rng, direction))
	_check(swings[0].spray_angle_deg < 0 and swings[1].spray_angle_deg > 0, "좌우 슬라이드 방향으로 타구를 보낸다")
	_check(swings[2].launch_angle_deg < swings[3].launch_angle_deg, "위로 밀면 발사각이 커진다")
	rng.seed = 77
	var heat := {"actual_zone_norm": Vector2.ZERO, "pitch_id": "four_seam", "speed_kmh": 160.0}
	var weak_bat := PlayerData.create_sample_batter()
	weak_bat.power = 50
	var edge := Vector2(0, PitchAndBatPhysics.get_pci_radius_norm(weak_bat, "CONTACT") * 0.5)
	for aim: Vector2 in [edge, -edge, Vector2.ZERO]:
		var timing := 0.0 if aim == Vector2.ZERO else 0.11
		var pair: Array[Dictionary] = []
		for speed in [140, 160]:
			rng.seed = 77
			heat.speed_kmh = speed
			pair.append(PitchAndBatPhysics.evaluate_swing(weak_bat, p, heat, aim, timing, "CONTACT", rng))
		if aim == Vector2.ZERO:
			_check(pair[1].fastball_pressure == 0 and pair[1].exit_velocity_kmh >= pair[0].exit_velocity_kmh, "직구 정타는 반발 유지")
		else:
			_check(pair[1].exit_velocity_kmh < pair[0].exit_velocity_kmh and (pair[1].launch_angle_deg - pair[0].launch_angle_deg) * aim.y < 0, "빠른 직구에 밀리면 접촉점에 따라 약한 땅볼·뜬공")
	rng.seed = 77
	var diagonal := PitchAndBatPhysics.evaluate_swing(batter, p, info, info.actual_zone_norm, 0, "CONTACT", rng, Vector2(1, 1))
	_check(diagonal.spray_angle_deg < swings[1].spray_angle_deg and diagonal.spray_angle_deg > 0 and diagonal.launch_angle_deg < swings[3].launch_angle_deg and diagonal.launch_angle_deg > swings[2].launch_angle_deg, "대각선 스윙은 두 축의 효과를 나눠 받는다")
	_check(PitchAndBatPhysics.tunnel_score(info, info) == 0.0, "같은 구종 반복은 터널 점수 없음")
	batter.bats = PlayerData.Handedness.LEFT
	_check(PitchAndBatPhysics.direction_label(batter, Vector2(1, 1)) == "당겨 올리기", "좌타 대각선 방향")
	_check(PitchAndBatPhysics.direction_label(batter, Vector2.RIGHT) == "당겨치기", "좌타자는 오른쪽이 당겨치기")
	var field: Array[Dictionary] = PitchAndBatPhysics.get_default_fielders(60)
	var homer := PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": 180.0, "launch_angle_deg": 28.0, "spray_angle_deg": 20.0}, p, field, rng)
	_check(homer.result_code == "HOME_RUN" and homer.home_run_time < homer.trajectory_times.back(), "홈런은 관중석 도착 전 담장을 넘는 순간 판정")
	# 구장: 담장은 볼록하고, 높은 벽은 같은 타구를 막는다
	var convex := true
	var rate := [0.0, 0.0]
	for id: String in Ballparks.TABLE:
		var park: Dictionary = Ballparks.TABLE[id]
		var corners: Array[Vector2] = []
		for i in 7:
			corners.append(Vector2.from_angle(deg_to_rad(i * 15.0)) * float(park.walls[i]))
		for i in range(1, 6):
			convex = convex and (corners[i] - corners[i - 1]).cross(corners[i + 1] - corners[i]) > 0.0
		for hand in 2:
			rate[hand] += float(park.auto[hand]) * (1.0 + float(park.carry)) / 10.0
	_check(convex and Ballparks.TABLE.size() == 10, "열 구장의 담장이 모두 볼록하다")
	_check(absf(rate[0] - 1.0) < 0.03 and absf(rate[1] - 1.0) < 0.03, "구장이 달라도 리그 전체 홈런 수는 그대로")
	var before: Dictionary = Ballparks.current
	Ballparks.use("CWN")
	var over: Dictionary = PitchAndBatPhysics._trace_ball(Vector3(0, 0.92, 0), Vector3(-25.9, 14.5, -33.1), 0.0, {"old_lift": 1.0})
	Ballparks.use("GOY")
	var held: Dictionary = PitchAndBatPhysics._trace_ball(Vector3(0, 0.92, 0), Vector3(-25.9, 14.5, -33.1), 0.0, {"old_lift": 1.0})
	_check(is_equal_approx(GameConfig.get_fence_distance_m(-45.0), 96.0) and over.is_home_run and not held.is_home_run and held.fence_time > 0.0, "창원에서 넘어간 타구가 고양 초록 벽에는 막힌다")
	Ballparks.current = before
	var bounced: bool = false
	for velocity: int in range(125, 177):
		var wall: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh":float(velocity), "launch_angle_deg":17.0, "spray_angle_deg":21.0}, p, field, rng)
		if wall.get("fence_time", -1.0) > 0:
			var limit: float = GameConfig.get_fence_distance_m(21.0)
			var farthest: float = 0.0
			for pos: Vector3 in wall.trajectory_points:
				farthest = maxf(farthest, Vector2(pos.x, pos.z).length())
			bounced = farthest <= limit and wall.fielder_target.length() < farthest
			if bounced:
				break
	_check(bounced, "펜스를 넘지 못한 타구는 안쪽으로 튕겨 수비한다")
	var stopped: int = 0
	for spray: int in range(-45, 46):
		var gb: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": 135.0, "launch_angle_deg": -6.0, "spray_angle_deg": float(spray)}, PlayerData.create_sample_batter(), field, rng)
		stopped += 1 if bool(gb["is_out"]) or bool(gb["is_error"]) else 0
	_check(stopped >= 46 and stopped <= 73, "내야 수비 범위가 실제 야구 수준 (%d/91)" % stopped)

	# 같은 타구들을 능력치가 다른 야수에게 보낸다
	var ss := {"pos": "SS", "world": Vector3.ZERO, "fielding": 95, "speed": 65}
	var reach: float = PitchAndBatPhysics.field_range(ss).radius
	var sample: Array[Vector3] = [Vector3.ZERO, Vector3(reach - 0.1, 0.15, 0), Vector3(12, 0, 0)]
	var seconds: Array[float] = [0.0, 1.5, 3.0]
	var defenders: Array[Dictionary] = [ss]
	_check(PitchAndBatPhysics._find_fielder(defenders, sample, seconds, 0).action == "dive", "범위 끝 땅볼 다이빙")
	# 빠른 땅볼이 다이빙 캐치 범위(원) 안을 지나가면 멀리 몸을 날린다
	var dive_r: float = PitchAndBatPhysics.field_range(ss).dive
	_check(absf(dive_r - PitchAndBatPhysics.field_range(ss).radius * 0.65) < 0.01, "다이빙 캐치 범위는 예전 수비 범위의 0.65배")
	var off: float = dive_r * 0.8
	var fast: Dictionary = PitchAndBatPhysics._find_fielder(defenders, [Vector3(-12, 0.1, off), Vector3(12, 0.1, off)] as Array[Vector3], [0.2, 0.9] as Array[float], 0)
	_check(fast.action == "dive" and bool(fast.long_dive) and absf((fast.point as Vector3).x) < 0.5, "원 안을 지나는 빠른 땅볼에 다이빙")
	_check(PitchAndBatPhysics.dive_miss_chance(95, 0.9) < PitchAndBatPhysics.dive_miss_chance(30, 0.9) and PitchAndBatPhysics.dive_miss_chance(70, 1.0) > PitchAndBatPhysics.dive_miss_chance(70, 0.2), "수비가 낮고 원 가장자리일수록 다이빙을 놓친다")
	sample[1] = Vector3(3, 2.95, 0)
	_check(PitchAndBatPhysics._find_fielder(defenders, sample, seconds, 2).action == "jump", "높은 타구 점프 포구")
	ss.fielding = 30
	_check(PitchAndBatPhysics.field_range(ss).radius < reach and not PitchAndBatPhysics._find_fielder(defenders, sample, seconds, 2).is_air, "수비력이 낮으면 같은 타구가 글러브 위로 넘어감")
	var outs: Dictionary = {}
	for kind: Array in [["보통", 60, 60], ["빠름", 60, 95], ["잘 잡음", 95, 60]]:
		var fielders: Array[Dictionary] = PitchAndBatPhysics.get_default_fielders(70)
		for f: Dictionary in fielders:
			f["fielding"] = kind[1]
			f["speed"] = kind[2]
		var r: RandomNumberGenerator = RandomNumberGenerator.new()
		r.seed = 6101
		var n: int = 0
		for ev: int in range(90, 171, 8):
			for la: int in range(-10, 41, 5):
				for sp: int in range(-40, 41, 8):
					var d: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": float(ev), "launch_angle_deg": float(la), "spray_angle_deg": float(sp)}, PlayerData.create_sample_batter(), fielders, r)
					n += 1 if bool(d["is_out"]) else 0
					if d["fielder_pos"] == "P" and (d["fielder_target"] as Vector3).distance_to(Vector3(0.0, 0.0, -18.44)) > 8.0 and bool(d["is_out"]):
						_check(false, "투수가 너무 멀리까지 잡으러 감")
		outs[kind[0]] = n
	_check(int(outs["빠름"]) > int(outs["보통"]) and int(outs["잘 잡음"]) > int(outs["보통"]), "발이 빠르거나 수비가 좋으면 아웃이 늘어난다 %s" % outs)


func _test_field_player_turn() -> void:
	var p: FieldPlayer = FieldPlayer.create(CharacterVisualSlot.CharacterRole.PITCHER, Color.NAVY_BLUE, Color.WHITE, 7)
	add_child(p)
	p.rotation.y = 0.0
	p._turn(Vector3(1, 0, 0), 300.0, 0.1)
	_check(is_equal_approx(rad_to_deg(p.rotation.y), 30.0), "몸은 한 번에 돌지 않고 조금씩 돈다")
	p.rotation.y = 0.0
	FieldPlayer.focus = p.global_position + Vector3(5, 6.6, 10)
	var look: Vector2 = p._ball_look(85.0, Vector2.ZERO)
	_check(look.x > 20.0 and look.x < 35.0 and look.y < -15.0, "고개가 공 쪽(오른쪽 위)을 본다 %s" % look)
	FieldPlayer.focus = p.global_position + Vector3(0, 1.6, -10)
	_check(p._ball_look(70.0, Vector2(1, 2)) == Vector2(1, 2), "등 뒤의 공은 억지로 보지 않는다")
	FieldPlayer.focus = Vector3.ZERO
	p.queue_free()


func _test_more_rules(c: Match3DController) -> void:
	var sim: GameSimulator = c._match_sim
	var moves: Array[Array] = []
	c.state = Match3DController.MatchState.BALL_IN_PLAY_TRACKING
	c.outs = 0
	# 인필드 플라이: 1·2루에 주자가 있고 내야 뜬공이면 타자만 아웃, 주자는 그대로
	c.bases = [true, true, false]
	for b: int in range(2):
		c._runners[b] = sim._make_runner(sim._off.lineup[6 + b], true)
	c._active_play_result = {"result_code":"FLY_OUT", "is_out":true, "fielder_target":Vector3(-8, 0, -30), "fielder_pos":"SS", "result_label":"OUT", "play_by_play":""}
	c._resolve_runners(moves)
	_check(c.outs == 1 and c.bases == [true, true, false] and moves.is_empty() and c._active_play_result.result_label == "INFIELD FLY", "인필드 플라이: 타자 아웃, 주자 그대로")
	# 희생번트는 타수에 넣지 않는다
	var bl: BattingLine = sim.league.get_batting_line(c.current_batter.player_id)
	var ab: int = bl.ab
	var sh: int = bl.sh
	c._active_batted_info = {"swing_mode":"BUNT"}
	var rec: String = c._sac_bunt("OUT", [[1, 2]] as Array[Array])
	c._record_gm_plate_appearance(rec)
	_check(rec == "SH" and bl.sh == sh + 1 and bl.ab == ab, "희생번트: 타수 제외")
	c._active_batted_info = {"swing_mode":"CONTACT"}
	_check(c._sac_bunt("OUT", [[1, 2]] as Array[Array]) == "OUT", "강공 진루타는 희생번트가 아니다")
	# 인정 2루타: 모든 주자가 정확히 두 베이스
	c.bases = [true, false, false]
	c._runners[0] = sim._make_runner(sim._off.lineup[8], true)
	c._defending = false
	c._running = false
	c._live_paths.clear()
	c._active_play_result = {"result_code":"DOUBLE", "ground_rule":true, "bases_gained":2, "is_out":false, "fielder_target":Vector3(0, 0, -115), "fielder_pos":"CF", "result_label":"GROUND RULE DOUBLE"}
	c._plan_defense()
	moves.clear()
	c._resolve_runners(moves)
	_check(c.bases == [false, true, true] and moves == [[1, 3], [0, 2]], "인정 2루타: 1루 주자는 3루까지만 %s" % [moves])
	# 런다운: 공이 먼저 온 루까지 한참 남은 주자는 지나온 루로 돌아가고, 야수가 그 루로 쫓아 던진다
	c._clear_bases()
	c.outs = 0
	c._defending = true
	c._active_play_result = {"result_code":"SINGLE", "result_label":"SINGLE", "bases_gained":1, "is_out":false, "fielder_target":Vector3(0, 0, -90), "fielder_pos":"CF"}
	c._live_paths = [[0, 2, 4.0, 0.0, "타자", 0.0, 0.1, -1.0]] as Array[Array]
	c._throws = [{"base": 2, "start": 4.4, "end": 5.6, "by": "CF", "wind": 0.3, "carry": false, "from": Vector3.INF}] as Array[Dictionary]
	c._judged = 0
	c._throw_target = 0
	c._track_elapsed = 5.6
	c._judge_throws()
	_check(c._live_paths[0][1] == 1 and c._throw_target == 1 and c._throw_outs().is_empty(), "런다운: 지나온 1루로 돌아간다")
	c._throw_if_ready(0.016)
	_check(c._throws.size() == 2 and c._throws[1].base == 1, "공을 받은 야수가 1루로 쫓아 던진다")
	c._defending = false
	c._live_paths.clear()
	c._throws.clear()
	c._throw_target = 0
	c._clear_bases()
	c.outs = 0
	c.state = Match3DController.MatchState.READY
	c._return_to_ready()


func _test_pickoff() -> void:
	var ctrl: Match3DController = (load("res://scenes/match3d/match_3d_scene.tscn") as PackedScene).instantiate() as Match3DController
	add_child(ctrl)
	await get_tree().process_frame
	ctrl._on_control_mode_toggled(false)
	_check(ctrl.execute_pickoff(1) == "", "주자가 없으면 견제 불가")
	ctrl.bases = [true, false, false]
	ctrl._sync_all_hud()
	var w: BaseDiamondWidget = ctrl.hud.base_diamond_widget
	_check(w.pickoff_enabled and w.base_at(w.size * 0.5 + Vector2(48.0, 0.0)) == 1, "주자가 있는 1루를 누르면 견제")
	var seen: Dictionary = {}
	for _i in 600:
		ctrl._pickoff_count = 0
		var timing := ctrl._pickoff_timing(1)
		seen[timing] = int(seen.get(timing, 0)) + 1
	_check(int(seen.get("EARLY", 0)) > 500 and seen.has("LATE") and seen.has("WILD"), "견제 귀루 반응 분포 %s" % seen)
	for timing in ["EARLY", "LATE", "WILD"]:
		ctrl.bases = [true, false, false]
		ctrl.outs = 0
		ctrl.balls = 2
		ctrl._start_base_race(1, 1, 1.23 if timing == "LATE" else 0.68, 0.75, timing == "WILD")
		_check(ctrl.outs == 0 and ctrl.bases[0], "견제 송구 전에 미리 아웃되지 않는다")
		await get_tree().create_timer(1.45).timeout
		_check(ctrl._base_race.is_empty() and ctrl.balls == 2 and ctrl.outs == int(timing == "LATE") and ctrl.bases[0] == (timing == "EARLY") and ctrl.bases[1] == (timing == "WILD"), "견제 후 태그·귀루·실책 판정 %s" % timing)
		ctrl._return_to_ready()
	# 보크: 투구 동작 중에 주자 있는 루를 누르면 주자가 한 루씩 간다
	ctrl.state = Match3DController.MatchState.WINDUP
	ctrl.bases = [true, false, false]
	ctrl.balls = 1
	ctrl._sync_context_actions()
	_check(w.pickoff_enabled, "투구 동작 중에도 루를 누를 수 있다")
	ctrl._on_pickoff_requested(1)
	_check(ctrl.bases == [false, true, false] and ctrl.balls == 1 and ctrl.state != Match3DController.MatchState.WINDUP, "보크: 주자 한 루 진루, 볼카운트 그대로")
	var calm: PlayerData = PlayerData.new()
	calm.composure = 90
	calm.control = 90
	var shaky: PlayerData = PlayerData.new()
	shaky.composure = 30
	shaky.control = 30
	_check(Match3DController.balk_chance(shaky) > Match3DController.balk_chance(calm) * 2.0, "위기관리·제구가 낮은 투수가 보크를 더 범한다")
	var ace := PlayerData.create_sample_pitcher("성향 투수")
	ace.player_id = "TENDENCY_ACE"
	var trng := RandomNumberGenerator.new()
	var outs_used: int = 0
	for _i in 200:
		outs_used += int(PitchTendency.choose_pitch(ace, 0, 2, trng) == PitchTendency.out_pitch(ace))
	_check(PitchTendency.zone_weights(ace) == PitchTendency.zone_weights(ace) and PitchTendency.favorite_cells(ace).size() == 3 and outs_used > 100, "투수마다 늘 같은 성향, 2스트라이크면 결정구를 자주 던진다")
	var slugger := PlayerData.create_sample_batter("핫존 타자", "1B")
	slugger.player_id = "HOT_COLD"
	slugger.power = 85
	slugger.contact = 50
	var hz: PackedInt32Array = HotColdZones.zones(slugger)
	_check(hz == HotColdZones.zones(slugger) and hz.count(1) == 3 and hz.count(-1) == 3, "타자마다 늘 같은 핫 3칸·콜드 3칸 (파워형, 컨택 낮음)")
	var hot_cell: int = hz.find(1)
	_check(HotColdZones.value_at(slugger, StrikeZoneWidget.heat_cell_center(hot_cell)) == 1 and HotColdZones.value_at(slugger, Vector2(2, 2)) == 0, "존 밖 공은 핫·콜드가 없다")
	# 상대 타자 기억 = 존 9칸 색
	var C := PitchTypeData.PitchCategory
	var info := func(at: Vector2, kmh: float) -> Dictionary:
		return {"actual_zone_norm": at, "speed_kmh": kmh, "flight_time_sec": PitchAndBatPhysics.screen_flight_sec(kmh), "break_norm": Vector2.ZERO}
	var fb := PitchTypeData.create_preset(C.FOUR_SEAM, 70)
	var sl := PitchTypeData.create_preset(C.SLIDER, 70)
	var mem := BatterMemory.new()
	for _i in 3:
		mem.note("a", info.call(Vector2.ZERO, 150.0), fb)
	var center: float = mem.heat[4]
	mem.note("a", info.call(Vector2(0.9, 0.9), 150.0), fb)
	_check(center > 0.6 and mem.heat[4] < center and mem.heat.count(0.0) == 7, "같은 칸에 던질수록 진해지고 다른 칸에 던지면 옅어진다")
	var hitter := PlayerData.create_sample_batter()
	var low := BatterMemory.new()
	for _i in 3:
		low.note(hitter.player_id, info.call(Vector2(0, -0.7), 137.0), sl)
	var high: Dictionary = low.deceive(hitter, info.call(Vector2(0, 0.75), 150.0), fb)
	_check((high.aim_shift as Vector2).y < -0.2 and high.label == "높은 공에 헛스윙!", "낮게 낮게 던진 뒤 하이 패스트볼은 배트가 공 아래로 간다")
	_check(float(low.deceive(hitter, info.call(Vector2(0, -0.7), 137.0), sl).aim_mult) < 0.8, "진한 칸에 또 던지면 타자가 노려 친다")
	var known := low.deceive(hitter, info.call(Vector2(0, -0.7), 137.0), sl)
	var stranger := PlayerData.create_sample_batter()
	stranger.player_id = "other_hitter"
	_check(known.aim_mult < low.deceive(stranger, info.call(Vector2(0, -0.7), 137.0), sl).aim_mult, "같은 타자만 반복 코스를 추가 학습")
	var fast := BatterMemory.new()
	fast.note(hitter.player_id, info.call(Vector2(0, 0.3), 152.0), fb)
	var slow_d: Dictionary = fast.deceive(hitter, info.call(Vector2(0, -0.5), 127.0), PitchTypeData.create_preset(C.CURVEBALL, 70))
	_check(float(slow_d.timing_shift) < -0.03, "빠른 공 다음 느린 공에는 일찍 휘두른다 (%.3f초)" % float(slow_d.timing_shift))
	for other in ["b", "c", hitter.player_id, "d", hitter.player_id]:
		low.note(other, info.call(Vector2(0, -0.7), 137.0), sl)
	var third: Dictionary = low.deceive(hitter, info.call(Vector2(0, 0.75), 150.0), fb)
	_check(low.pa_number(hitter.player_id) == 3 and absf((third.aim_shift as Vector2).y) < absf((high.aim_shift as Vector2).y), "타석이 바뀌어도 기억하고, 같은 투수를 세 번째 만나면 덜 속는다")
	_check(PitchAndBatPhysics.fatigue_velocity_factor(1.0) == 1.0 and is_equal_approx(160.0 * PitchAndBatPhysics.fatigue_velocity_factor(0.0), 140.0), "지칠수록 구속이 떨어진다 (160 → 140)")
	_check(GameSimulator.steal_urge(60) == 0.0 and GameSimulator.steal_urge(97) > GameSimulator.steal_urge(80) * 2.0, "발이 느리면 안 뛰고, 아주 빠르면 훨씬 자주 뛴다")
	# 상대 주자 도루와 상대 투수 견제
	ctrl.state = Match3DController.MatchState.READY
	ctrl.bases = [true, false, false]
	ctrl.outs = 0
	_check(not ctrl.execute_steal_attempt().executed and ctrl.execute_steal_attempt(true).executed, "수비할 때는 상대 주자가 도루한다")
	# 뛰던 주자는 땅볼 때 먼저 출발한 만큼 앞서 있다 (히트 앤 런)
	ctrl._steal_clock = 1.5
	ctrl._live_paths.clear()
	ctrl._track_elapsed = 0.0
	ctrl._active_play_result = {"result_code": "GROUND_OUT"}
	ctrl._plan_defense()
	var lead_paths: Array = ctrl._live_paths.filter(func(pa: Array) -> bool: return pa[0] == 1)
	_check(lead_paths.size() == 1 and ctrl._path_progress(lead_paths[0]) > 1.3, "도루 주자는 친 순간 이미 2루 쪽으로 가 있다 (%s)" % str(ctrl.bases))
	ctrl._live_paths.clear()
	ctrl._return_to_ready()
	ctrl._on_control_mode_toggled(true)
	ctrl.state = Match3DController.MatchState.READY
	ctrl.bases = [true, false, false]
	_check(ctrl.execute_pickoff(1) == "" and ctrl.execute_pickoff(1, true) == "PENDING", "공격할 때는 상대 투수가 견제한다")
	await get_tree().create_timer(1.6).timeout
	ctrl._return_to_ready()
	ctrl._on_control_mode_toggled(false)
	# 폭투·포일: 원바운드 공은 가끔 빠지고, 존 근처 볼은 빠지지 않는다
	var wild: int = 0
	var wrong: bool = false
	for _i: int in range(400):
		ctrl.state = Match3DController.MatchState.READY
		ctrl.bases = [true, false, false]
		ctrl.balls = 0
		ctrl._active_pitch_info = {"actual_zone_norm": Vector2(0.0, -2.5)}
		ctrl._add_ball("볼")
		if ctrl.bases == [false, true, false]:
			wild += 1
		elif ctrl.bases != [true, false, false]:
			wrong = true
	var never: bool = true
	ctrl._active_pitch_info = {"actual_zone_norm": Vector2(1.2, -1.1)}
	for _i: int in range(200):
		ctrl.bases = [true, false, false]
		ctrl.balls = 0
		ctrl._add_ball("볼")
		never = never and ctrl.bases == [true, false, false]
	_check(wild > 5 and wild < 120 and not wrong and never, "폭투·포일은 원바운드 공에서 가끔 (%d/400)" % wild)
	# 낫아웃: 원바운드 헛스윙 삼진을 놓치면 타자가 1루로, 1루 주자가 있으면 2아웃 전에는 없다
	var dropped: int = 0
	for _i: int in range(300):
		ctrl.state = Match3DController.MatchState.READY
		ctrl.bases = [false, false, false]
		ctrl.outs = 0
		ctrl.balls = 0
		ctrl.strikes = 2
		ctrl._active_pitch_info = {"actual_zone_norm": Vector2(0.0, -2.0)}
		var d: bool = ctrl._dropped_third()
		ctrl._add_strike(true, "헛스윙", d)
		dropped += int(d)
		wrong = wrong or ctrl.bases[0] != d or ctrl.outs != (0 if d else 1)
	ctrl.bases = [true, false, false]
	ctrl.outs = 0
	ctrl.strikes = 2
	var blocked: bool = range(50).all(func(_i: int) -> bool: return not ctrl._dropped_third())
	_check(dropped > 30 and dropped < 200 and not wrong and blocked, "낫아웃 (%d/300)" % dropped)
	ctrl._return_to_ready()
	ctrl._on_control_mode_toggled(true)
	ctrl._clear_bases()
	ctrl.outs = 2
	var target := Vector3(-11, 0.2, -32)
	var points: Array[Vector3] = [Vector3(0, 0.92, 0), target]
	var times: Array[float] = [0.0, 1.2]
	ctrl._active_batted_info = {"exit_velocity_kmh": 115, "hit_quality": "SOLID", "launch_angle_deg": -4, "spray_angle_deg": -20}
	ctrl._start_wide_field_tracking({"result_code": "GROUND_OUT", "result_label": "OUT", "fielder_target": target,
		"trajectory_times": times, "trajectory_points": points, "fielder_pos": "SS", "fielder_name": "유격수",
		"distance_m": 34.0, "is_out": true, "play_by_play": "땅볼", "bases_gained": 0})
	_check(ctrl.camera_rig.current_mode == MatchCameraRig.CameraMode.WIDE_FIELD_TRACKING, "타격 직후 카메라 전환")
	ctrl._process_ball_tracking(1.21)
	_check(ctrl.outs == 2 and ctrl.field_tracker.throw_in_progress(), "유격수 포구 후 송구 중 2아웃 유지")
	await get_tree().create_timer(2.2).timeout
	_check(ctrl.outs == 0 and not ctrl._auto_ground_throw, "1루 송구 완료 후 공수 교대")
	ctrl.queue_free()


func _test_spirits_career_mode() -> void:
	var cm: CareerManager = CareerManager.new(6050)
	cm.create_player_and_draft("스피리츠킹", false, "SS", "CONTACT", 6051)
	if cm.state.draft_round == 0:
		cm.state.draft_round = 2
		cm.state.draft_team_id = cm.state.league.teams[0].team_id
	cm.accept_draft_offer()

	_check(bool(cm.train_rep("power", 1.0, "GYM")["ok"]), "헬스 훈련 실행")

	# 타자 유형: 두 능력치가 모두 81 이상일 때만 열린다
	var me: PlayerData = cm.state.player
	me.power = 81
	me.contact = 80
	_check(not cm.state.unlocked("파워히터"), "파워히터는 컨택 80에서 잠김")
	me.contact = 81
	cm.state.selected_style = "파워히터"
	_check(cm.state.active_style() == "파워히터" and not cm.state.unlocked("파이어볼러"), "타자는 타자 유형만 열림")

	# 컨디션은 기력으로만 정한다
	var conds: Array[int] = []
	for energy: int in [10, 30, 50, 80, 95]:
		cm.state.stamina_energy = energy
		conds.append(cm.state.match_condition())
	_check(conds == [1, 2, 3, 4, 4], "기력 10/30/50/80/95 → 컨디션 1~4")

	# 경기 미션 달성: 성장 2배 1회
	var points: int = cm.state.training_points
	cm.state.active_mission = {"code": "HIT_1", "desc": "안타 1개 이상"}
	cm.apply_3d_appearance_result({"pa": 4, "h": 2, "hr": 0, "bb": 0, "so": 1, "rbi": 1, "r": 1})
	_check(cm.state.missions_completed >= 1 and cm.state.training_points >= points + 1, "경기 미션 달성 → 성장 2배 +1")

	# 변화 능력치: 변화구만 더 크게 꺾이고 직구는 그대로
	var lo: PlayerData = PlayerData.create_sample_pitcher()
	var hi: PlayerData = PlayerData.create_sample_pitcher()
	lo.movement = 30
	hi.movement = 90
	var bends: Array[float] = []
	for cat: PitchTypeData.PitchCategory in [PitchTypeData.PitchCategory.CURVEBALL, PitchTypeData.PitchCategory.FOUR_SEAM]:
		for pp: PlayerData in [lo, hi]:
			var r: RandomNumberGenerator = RandomNumberGenerator.new()
			r.seed = 7
			var info: Dictionary = PitchAndBatPhysics.compute_pitch_trajectory(pp, PitchTypeData.create_preset(cat, 70), Vector2.ZERO, 1.0, Vector3(0.0, 1.8, -17.0), r)
			bends.append((info["break_norm"] as Vector2).length())
			_check(PitchAndBatPhysics.apparent_zone_norm(info, 1.0).is_equal_approx(info["actual_zone_norm"] as Vector2), "꺾인 뒤에는 실제 코스에 도착")
	_check(bends[1] > bends[0] * 1.8 and is_equal_approx(bends[2], bends[3]), "변화 능력치가 높을수록 변화구만 더 크게 휨 (%.2f -> %.2f)" % [bends[0], bends[1]])

	# 저장·불러오기
	var mv_store: Dictionary = SaveManager._serialize_player(hi)
	_check(SaveManager._deserialize_player(mv_store).movement == 90, "변화 능력치 저장 보존")
	mv_store.erase("movement")
	_check(SaveManager._deserialize_player(mv_store).movement == hi.stuff, "변화 추가 이전 저장 파일 호환")
	print("[TEST 4] 프로스피 스피리츠 모드(연습카드·특수능력·미션·휴식) OK")


func _test_responsive_and_input_mode() -> void:
	_check(ResponsiveLayout.calc_scale_target_size(Vector2i(1920, 1080)) == Vector2i(1280, 720), "16:9 가로 스케일 타겟")
	_check(ResponsiveLayout.calc_scale_target_size(Vector2i(2400, 1080)) == Vector2i(1280, 720), "20:9 모바일 와이드 타겟")
	_check(ResponsiveLayout.calc_scale_target_size(Vector2i(1024, 768)) == Vector2i(960, 720), "4:3 태블릿 가로 타겟")
	_check(ResponsiveLayout.calc_scale_target_size(Vector2i(768, 1024)) == Vector2i(720, 960), "3:4 태블릿 세로 타겟")
	_check(ResponsiveLayout.calc_scale_target_size(Vector2i(1080, 2400)) == Vector2i(720, 1440), "세로 모바일 타겟")

	var mgr: InputModeManager = InputModeManager.new()
	mgr.current_mode = InputModeManager.Mode.KBM
	var emu_touch: InputEventScreenTouch = InputEventScreenTouch.new()
	emu_touch.device = InputEvent.DEVICE_ID_EMULATION
	emu_touch.pressed = true
	mgr.process_input(emu_touch)
	_check(mgr.current_mode == InputModeManager.Mode.KBM, "에뮬레이션 터치는 모드 전환 무시")

	var real_touch: InputEventScreenTouch = InputEventScreenTouch.new()
	real_touch.device = 0
	real_touch.pressed = true
	mgr.process_input(real_touch)
	_check(mgr.current_mode == InputModeManager.Mode.TOUCH, "실제 터치 입력 시 TOUCH 모드로 전환")

	var emu_move: InputEventMouseMotion = InputEventMouseMotion.new()
	emu_move.device = InputEvent.DEVICE_ID_EMULATION
	emu_move.relative = Vector2(20.0, 0.0)
	mgr.process_input(emu_move)
	_check(mgr.current_mode == InputModeManager.Mode.TOUCH, "에뮬레이션 마우스 이동은 무시")

	var real_move: InputEventMouseMotion = InputEventMouseMotion.new()
	real_move.device = 0
	real_move.relative = Vector2(8.0, 0.0)
	mgr.process_input(real_move)
	_check(mgr.current_mode == InputModeManager.Mode.KBM, "실제 마우스 이동 시 KBM 모드로 전환")

	mgr.process_input(real_touch)
	_check(mgr.current_mode == InputModeManager.Mode.TOUCH, "다시 TOUCH 모드로 전환")

	var key_ev: InputEventKey = InputEventKey.new()
	key_ev.device = 0
	key_ev.keycode = KEY_SPACE
	key_ev.pressed = true
	mgr.process_input(key_ev)
	_check(mgr.current_mode == InputModeManager.Mode.KBM, "키보드 입력 시 KBM 모드로 전환")
	mgr.free()

	var db: DiamondPitchButton = DiamondPitchButton.new()
	db.size = Vector2(100.0, 120.0)
	_check(db._has_point(Vector2(50.0, 60.0)), "마름모 구종 버튼 중심 클릭 판정 OK")
	_check(not db._has_point(Vector2(4.0, 4.0)), "마름모 바깥 모서리 클릭 제외 판정 OK")
	db.free()
	print("[TEST 5] 반응형 비율 계산 & 키마/터치 자동 전환 & 마름모 구종 버튼 OK")


## 타구 물리: 맞은 위치·회전·바운드·펜스 강탈 (BATTED_BALL_PLAN.md)
func _test_fielder_fatigue() -> void:
	# 많이 뛴 야수는 느려지고 다이빙 범위(화면의 원)도 줄어든다. 체력이 좋으면 덜 지친다
	var fresh := {"pos": "CF", "fielding": 70, "speed": 70, "stamina": 75, "run_m": 0.0}
	var tired := fresh.duplicate()
	tired.run_m = 700.0
	var tough := tired.duplicate()
	tough.stamina = 95
	var r0: Dictionary = PitchAndBatPhysics.field_range(fresh)
	var r1: Dictionary = PitchAndBatPhysics.field_range(tired)
	_check(r1.speed < r0.speed and r1.dive < r0.dive, "많이 뛴 야수는 느리고 다이빙 범위가 좁다")
	_check(PitchAndBatPhysics.fielder_legs(tough) > PitchAndBatPhysics.fielder_legs(tired), "체력이 좋으면 덜 지친다")
	tired.run_m = 99999.0
	_check(is_equal_approx(PitchAndBatPhysics.fielder_legs(tired), 1.0 + PitchAndBatPhysics.FIELD_FRESH_BONUS - PitchAndBatPhysics.FIELD_TIRE_MAX), "아무리 뛰어도 최대 25%까지만 느려진다")
	# 자동 경기에서도 야수가 뛴 거리가 쌓이고, 외야수가 더 많이 뛴다. 이어하기 저장에도 남는다
	var lg: LeagueState = SeasonSimulator.create_new_league(5150, 2027)
	var gs := GameSimulator.new(lg, 5150)
	gs.begin_game(lg.schedule[0])
	gs.play_to_end()
	var home: GameSimulator.TeamGameState = gs._home
	var cf: float = float(home.run_m.get((home.defense["CF"] as PlayerData).player_id, 0.0))
	var b1: float = float(home.run_m.get((home.defense["1B"] as PlayerData).player_id, 0.0))
	_check(cf > b1 and b1 > 0.0, "자동 경기도 야수가 뛴 거리를 센다 (CF %.0fm, 1B %.0fm)" % [cf, b1])
	_check(((gs.to_snapshot()["teams"] as Array)[1] as Dictionary)["run_m"] == home.run_m, "뛴 거리는 이어하기 저장에 남는다")
	# 송구는 투구처럼 송구 속도대로 날아가고, 남는 시간이 던지는 동작이다
	var strong: float = PitchAndBatPhysics.throw_speed_mps(90, 80)
	_check(strong > PitchAndBatPhysics.throw_speed_mps(50, 80) and strong > PitchAndBatPhysics.throw_speed_mps(90, 40), "어깨와 수비가 높을수록 송구가 빠르다")
	var sec: float = 1.4
	var wind: float = FieldTracker3D.wind_sec(sec, 30.0, 90, 80)
	_check(is_equal_approx(sec - wind, 30.0 / strong), "송구 비행시간 = 거리 / 송구 속도")


func _test_foul_direction() -> void:
	# 파울은 언제나 파울 지역으로 날아간다: 배트 끝에 스친 공도 뒤쪽 그물이나 라인 밖으로
	var b: PlayerData = PlayerData.create_sample_batter()
	var p: PlayerData = PlayerData.create_sample_pitcher()
	var info := {"actual_zone_norm": Vector2.ZERO, "pitch_grade": 70, "speed_kmh": 145.0}
	var radius: float = PitchAndBatPhysics.get_pci_radius_norm(b, "CONTACT")
	var fouls := 0
	var fair_fouls := 0
	var back := 0
	for i: int in range(400):
		var ev: Dictionary = PitchAndBatPhysics.evaluate_swing(b, p, info, Vector2(radius * 1.12, 0.0), 0.0, "CONTACT", _seeded(i), Vector2.ZERO)
		if ev.outcome != "FOUL":
			continue
		fouls += 1
		var spray: float = absf(float(ev.spray_angle_deg))
		if spray <= 45.0:
			fair_fouls += 1
		if spray >= 110.0:
			back += 1
	# 내야를 빠져나가는 땅볼: 닿지 않아도 가까이 지나가면 내야수가 몸을 날린다 (글러브는 공에 못 미친다)
	var gb := {"exit_velocity_kmh": 150.0, "launch_angle_deg": -2.0, "spray_angle_deg": 22.0, "spin_y": -0.5, "spin_side": 0.0}
	var tried := 0
	for sd: int in range(1, 30):
		var r: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense(gb, PlayerData.create_sample_batter(), PitchAndBatPhysics.get_default_fielders(70), _seeded(sd))
		var m: Dictionary = r.get("missed_dive", {})
		if bool(m.get("near", false)) and r.result_code in ["SINGLE", "DOUBLE"]:
			tried += 1
	_check(tried > 0, "빠져나가는 땅볼에 내야수가 몸을 날린다 (%d/29)" % tried)
	# 파울 판정은 공이 파울 지역에 자리 잡은 뒤에 뜬다
	var settled := func(v: Vector3) -> bool: return Match3DController.is_foul_settled(v)
	_check(not settled.call(Vector3(0.1, 1.0, -0.2)) and not settled.call(Vector3(3.0, 2.0, -10.0)) and settled.call(Vector3(0.0, 1.5, 5.0)) and not settled.call(Vector3(0.0, 1.5, 2.0)) and settled.call(Vector3(8.0, 0.1, -5.0)) and settled.call(Vector3(14.0, 6.0, -8.0)), "파울은 뒤로 넘어가거나 라인 밖에 떨어지거나 멀리 가야 판정")
	_check(fouls > 50 and fair_fouls == 0 and back > 0 and back < fouls, "스친 파울도 파울 지역으로 (파울 %d, 페어 쪽 %d, 뒤쪽 %d)" % [fouls, fair_fouls, back])


func _check_match_additions(ctrl: Match3DController) -> void:
	var arm := ctrl._match_sim._def.pitcher
	var hitter := ctrl._match_sim._off.lineup[0]
	var sign := BatterMemory.new().sign_for(arm,hitter,3,1,Vector3(0,1.8,-16))
	_check(not sign.is_empty() and absf(sign.spot.y)<0.6,"3볼 포수 사인은 존 안쪽")
	var glove := Vector3(15,1,8)
	_check(FieldTracker3D.bounced_throw(Vector3.UP,glove,0.82,1,1).y<0.05 and FieldTracker3D.bounced_throw(Vector3.UP,glove,1,1,1).is_equal_approx(glove),"숏바운드 후 포구")
	var mgr := CareerManager.new(91)
	var st := mgr.state
	st.player = arm.duplicate() as PlayerData
	st.league = GameSession.league
	st.stage = CareerState.Stage.OFFSEASON
	st.pending_fa_offers.append({"team_id":arm.team_id,"is_origin":true,"team_name":"테스트","total_4yr_krw":800000000})
	_check(mgr.counter_fa(0) and not mgr.counter_fa(0) and st.pending_fa_offers[0].total_4yr_krw in [864000000,776000000],"구단별 FA 협상 1회")
	st.player.control = 98
	st.training_xp.control = 99.0
	_check(not mgr.camp("control").is_empty() and st.player.control==99 and mgr.camp("stuff").is_empty(),"캠프 성장 합산 및 중복 방지")


func _test_pitch_contact_shift() -> void:
	# 구종마다 맞는 자리가 다르다: 떨어지는 공은 윗부분(땅볼), 떠오르는 직구는 아랫부분(뜬공), 늦게 꺾이는 공은 옆으로 빗맞는다
	var p: PlayerData = PlayerData.create_sample_pitcher()
	var shift := func(cat: int) -> Vector2:
		var pt: PitchTypeData = PitchTypeData.create_preset(cat, 70)
		return PitchAndBatPhysics.pitch_contact_shift({"vertical_break_m": pt.vertical_break_m, "horizontal_break_m": pt.horizontal_break_m, "late_break": pt.late_break}, p, 0.0)
	var four: Vector2 = shift.call(PitchTypeData.PitchCategory.FOUR_SEAM)
	var sinker: Vector2 = shift.call(PitchTypeData.PitchCategory.SINKER)
	var curve: Vector2 = shift.call(PitchTypeData.PitchCategory.CURVEBALL)
	_check(four.y > sinker.y and sinker.y > curve.y, "구종별 접촉 높이: 직구 > 싱커 > 커브")
	_check(four.x == 0.0 and shift.call(PitchTypeData.PitchCategory.CUTTER).x != 0.0, "늦게 꺾이는 커터만 좌우로 빗맞음")
	_check(PitchAndBatPhysics.pitch_contact_shift({}, p, 0.0) == Vector2.ZERO, "구종 정보가 없으면 어긋남 없음")


func _test_batted_ball_physics() -> void:
	var lv: Array[float] = []
	for v: float in [-1.0, -0.45, 0.0, 0.25, 0.52, 1.0]:
		lv.append(PitchAndBatPhysics.contact_launch_deg(v))
	_check(lv == [-37.0, -8.0, 7.0, 15.0, 27.0, 62.0], "맞은 위치별 기본 발사각 표 %s" % [lv])
	_check(absf(PitchAndBatPhysics.contact_launch_deg(0.001) - PitchAndBatPhysics.contact_launch_deg(-0.001)) < 0.1, "발사각이 경계에서 끊기지 않음")
	# 같은 공·같은 타이밍: 공 위를 치면 낮게, 아래를 치면 높게, 가운데가 가장 빠르다
	var b := PlayerData.create_sample_batter()
	var p := PlayerData.create_sample_pitcher()
	var info := {"actual_zone_norm": Vector2.ZERO, "pitch_grade": 70, "speed_kmh": 145.0}
	var r: float = PitchAndBatPhysics.get_pci_radius_norm(b, "CONTACT")
	var sums := {}
	for dy: float in [0.45, 0.0, -0.45]:
		var la := 0.0
		var ev := 0.0
		var n := 0
		for s in 40:
			var rng := RandomNumberGenerator.new()
			rng.seed = 7000 + s
			var e: Dictionary = PitchAndBatPhysics.evaluate_swing(b, p, info, Vector2(0.0, dy * r), 0.0, "CONTACT", rng)
			if e.get("is_in_play", false) or e.has("launch_angle_deg") and e.outcome != "FOUL" and e.outcome != "SWINGING_STRIKE":
				la += float(e.launch_angle_deg)
				ev += float(e.exit_velocity_kmh)
				n += 1
		sums[dy] = [la / maxi(n, 1), ev / maxi(n, 1), n]
	_check(sums[0.45][0] < sums[0.0][0] and sums[0.0][0] < sums[-0.45][0], "공 위를 치면 낮게, 아래를 치면 높게 뜸")
	_check(sums[0.0][1] >= sums[0.45][1] and sums[0.0][1] >= sums[-0.45][1], "가운데 컨택이 가장 빠름")
	# 사이드스핀은 좌우 대칭으로 휜다
	var v0 := Vector3(0.0, 12.0, -30.0)
	var tl: Dictionary = PitchAndBatPhysics._trace_ball(Vector3(0, 0.92, 0), v0, 0.0, {"spin_y": 0.3, "spin_side": 0.6})
	var tr: Dictionary = PitchAndBatPhysics._trace_ball(Vector3(0, 0.92, 0), v0, 0.0, {"spin_y": 0.3, "spin_side": -0.6})
	var xl: float = (tl.first_pos as Vector3).x
	var xr: float = (tr.first_pos as Vector3).x
	_check(absf(xl) > 0.5 and absf(xl + xr) < 0.05, "사이드스핀 좌우 대칭 (%.2f / %.2f)" % [xl, xr])
	# 흙은 잔디보다 높게 튀고, 시간은 항상 앞으로만 간다
	_check(PitchAndBatPhysics.is_dirt_at(20.0, -30.0) and not PitchAndBatPhysics.is_dirt_at(5.0, -19.4) and not PitchAndBatPhysics.is_dirt_at(0.0, -70.0), "흙·잔디 구역")
	var peaks: Array[float] = []
	for at: Vector3 in [Vector3(20.0, 3.0, -30.0), Vector3(0.0, 3.0, -70.0)]:
		var d: Dictionary = PitchAndBatPhysics._trace_ball(at, Vector3(0.0, -8.0, -6.0), 0.0, {})
		var pts: Array[Vector3] = d.points
		var tms: Array[float] = d.times
		var peak := 0.0
		var after := false
		var mono := true
		for i in range(1, pts.size()):
			mono = mono and tms[i] >= tms[i - 1]
			if pts[i].y < 0.2:
				after = true
			elif after:
				peak = maxf(peak, pts[i].y)
		_check(mono, "타구 시간 배열이 앞으로만 감")
		peaks.append(peak)
	_check(peaks[0] > peaks[1] * 1.2, "흙에서 더 높게 튐 (%.2f / %.2f)" % [peaks[0], peaks[1]])
	# 찍어 친 땅볼은 홈 앞에 맞고 높이 튄다
	var chop: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": 135.0, "launch_angle_deg": -38.0, "spray_angle_deg": 5.0, "spin_y": -1.0, "spin_side": 0.0}, b, PitchAndBatPhysics.get_default_fielders(70), RandomNumberGenerator.new())
	_check(float(chop.get("high_bounce_m", 0.0)) >= PitchAndBatPhysics.HIGH_BOUNCE_M, "찍어 친 타구가 높게 튐 (%.2f)" % float(chop.get("high_bounce_m", 0.0)))
	# 같은 높은 바운드: 느린 타자는 아웃, 빠른 타자는 내야안타
	var slow := PlayerData.create_sample_batter()
	slow.speed = 30
	var fast := PlayerData.create_sample_batter()
	fast.speed = 95
	var hb_in := {"exit_velocity_kmh": 80.0, "launch_angle_deg": -45.0, "spray_angle_deg": -12.0, "spin_y": -1.0, "spin_side": 0.0}
	var hb_slow: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense(hb_in, slow, PitchAndBatPhysics.get_default_fielders(70), _seeded(3))
	var hb_fast: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense(hb_in, fast, PitchAndBatPhysics.get_default_fielders(70), _seeded(3))
	_check(hb_slow.result_code == "GROUND_OUT" and hb_fast.result_code == "SINGLE", "높은 바운드는 주력에 따라 아웃·내야안타가 갈림 (%s / %s)" % [hb_slow.result_code, hb_fast.result_code])
	# 점프 도달 높이: 수비와 키
	var jh := func(f: float) -> float: return PitchAndBatPhysics.jump_max_height(f, 183)
	var low_step: float = jh.call(30.0) - jh.call(0.0)
	var high_step: float = jh.call(99.0) - jh.call(69.0)
	_check(is_equal_approx(jh.call(0.0), 2.95) and is_equal_approx(jh.call(99.0), 4.05) and high_step > low_step * 2.0 and is_equal_approx(PitchAndBatPhysics.jump_max_height(70, 193), jh.call(70.0) + 0.1) and is_equal_approx(PitchAndBatPhysics.jump_max_height(99, 240), PitchAndBatPhysics.JUMP_H_CAP), "점프 도달 높이는 수비에 대한 지수함수, 키 보정, 상한 4.3m")
	# 홈런 강탈 재현: 같은 타구가 시드에 따라 성공·굴절·넘어감
	var field: Array[Dictionary] = PitchAndBatPhysics.get_default_fielders(70)
	var cases := [[138.0, 28.0, 1, "SUCCESS"], [138.0, 28.0, 2, "DEFLECT"], [138.0, 28.0, 4, "MISS_OVER"]]
	for c: Array in cases:
		var rr := RandomNumberGenerator.new()
		rr.seed = int(c[2])
		var d: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": c[0], "launch_angle_deg": c[1], "spray_angle_deg": -8.0, "spin_y": 0.5, "spin_side": 0.0}, b, field, rr)
		var wa: Dictionary = d.get("wall_attempt", {})
		var code: String = String(d.result_code)
		var want_code: bool = {"SUCCESS": code == "FLY_OUT" and d.get("robbed", false), "DEFLECT": code != "HOME_RUN" and not d.get("robbed", false), "MISS_OVER": code == "HOME_RUN"}[c[3]]
		_check(String(wa.get("result", "")) == c[3] and want_code, "홈런 강탈 %s 재현 (%s)" % [c[3], code])
	# 수비가 낮으면 같은 타구도 못 닿는다
	var rr2 := RandomNumberGenerator.new()
	rr2.seed = 1
	var weak: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense({"exit_velocity_kmh": 138.0, "launch_angle_deg": 28.0, "spray_angle_deg": -8.0, "spin_y": 0.5, "spin_side": 0.0}, b, PitchAndBatPhysics.get_default_fielders(20), rr2)
	_check(String(weak.result_code) == "HOME_RUN", "수비가 낮으면 펜스에 못 닿음")


func _seeded(seed: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	return r


func _test_pitch_camera_styles() -> void:
	var prev_style: int = GameConfig.pitch_camera_style
	var rig: MatchCameraRig = MatchCameraRig.new()
	add_child(rig)
	rig.left_pitcher = false
	GameConfig.pitch_camera_style = 0
	rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
	var tv_r_x: float = rig.camera.global_position.x
	rig.left_pitcher = true
	rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
	_check(tv_r_x < -3.0 and rig.camera.global_position.x > 2.5, "TV 중계 우투(-X) / 좌투(+X) 대칭")
	GameConfig.pitch_camera_style = 1
	rig.left_pitcher = false
	rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
	var mlb_r_x: float = rig.camera.global_position.x
	rig.left_pitcher = true
	rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
	_check(is_equal_approx(mlb_r_x, 0.0) and is_equal_approx(rig.camera.global_position.x, 0.0), "MLB 일직선 좌우투 정중앙 고정")
	rig.queue_free()
	GameConfig.pitch_camera_style = prev_style
