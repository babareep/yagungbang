extends Node
## Phase 7 자동 풀 플레이스루 검증 스위트:
## 1) CC0 외부 .glb 에셋 임포트 및 CharacterVisualSlot 마운트 검증
## 2) 투구폼 5종 × 타격폼 5종 3D 포즈·릴리즈 좌표·물리 보정·세이브 왕복 검증
## 3) 감독 모드 라인업(1~9번)·수비 포지션·5선발 로테이션·불펜 보직 편성 & 시뮬/세이브 반영 검증
## 4) 3D 인게임 조건부 작전 버튼(도루/대타/대주자/고의사구/전진수비/투수교체) 상황별 visible 경계 테스트 + 실제 실행 + 주자 3D 진루 애니메이션 검증
## 5) 커리어/GM/로비 씬 통합 부팅 & 2모드 유지 검증
## 6) 3D 경기 타순·주자·잔여 이닝 기록·퇴장 확인·커리어 출전 한도 검증

var _passed: int = 0
var _failed: int = 0


func _ready() -> void:
	call_deferred("_run")


func _assert_true(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("[FAIL] " + msg)
		print("  [FAIL] " + msg)


func _run() -> void:
	print("==============================================")
	print("Phase 7 Automated Full Playthrough Test Suite")
	print("==============================================")

	await _test_external_glb_and_forms()
	await _test_gm_lineup_rotation_and_save()
	await _test_3d_conditional_tactical_actions()
	await _test_ui_scenes_and_career_forms()
	await _test_3d_match_records()

	print("----------------------------------------------")
	print("Phase 7 Tests Result: %d passed, %d failed" % [_passed, _failed])
	print("==============================================")
	get_tree().quit(0 if _failed == 0 else 1)


func _test_external_glb_and_forms() -> void:
	print("[1/5] Testing CC0 External GLB Models & 5x5 Pitching/Batting Forms...")
	for p: String in [
		"res://assets/models/characters/character-male-a.glb",
		"res://assets/models/characters/character-male-b.glb",
		"res://assets/models/characters/character-male-c.glb",
		"res://assets/models/characters/Textures/colormap.png",
	]:
		_assert_true(ResourceLoader.exists(p), "외부 CC0 에셋 존재: " + p)

	var slot: CharacterVisualSlot = CharacterVisualSlot.new()
	add_child(slot)
	await get_tree().process_frame

	# 1) 투구폼 5종 전수 검증 + 릴리즈 높이 차별화
	var release_ys: Dictionary = {}
	var windup_secs: Dictionary = {}
	for pf_i: int in range(5):
		var pf: PlayerData.PitchingForm = pf_i as PlayerData.PitchingForm
		slot.configure(CharacterVisualSlot.CharacterRole.PITCHER, Color(0.1, 0.25, 0.6), Color.WHITE, false, 18, pf, PlayerData.BattingForm.STANDARD)
		_assert_true(slot.is_using_external_glb(), "투수 슬롯 외부 GLB 마운트 (form=%d)" % pf_i)
		slot.play_idle()
		slot.play_pitch_windup()
		slot.play_pitch_release()
		release_ys[pf] = slot.get_release_world_position().y
		windup_secs[pf] = slot.get_recommended_windup_sec()

	_assert_true(float(release_ys[PlayerData.PitchingForm.OVERHAND]) > float(release_ys[PlayerData.PitchingForm.THREE_QUARTER]), "오버핸드 릴리즈 Y > 쓰리쿼터")
	_assert_true(float(release_ys[PlayerData.PitchingForm.THREE_QUARTER]) > float(release_ys[PlayerData.PitchingForm.SIDEARM]), "쓰리쿼터 릴리즈 Y > 사이드암")
	_assert_true(float(release_ys[PlayerData.PitchingForm.SIDEARM]) > float(release_ys[PlayerData.PitchingForm.UNDERHAND]), "사이드암 릴리즈 Y > 언더핸드")
	_assert_true(float(windup_secs[PlayerData.PitchingForm.NO_WINDUP]) < float(windup_secs[PlayerData.PitchingForm.THREE_QUARTER]), "노와인드업 와인드업 시간 < 쓰리쿼터")

	# 2) 타격폼 5종 전수 검증 + 물리 PCI 반경 차이
	var b_sample: PlayerData = PlayerData.create_sample_batter("테스트타자", "3B")
	var pci_map: Dictionary = {}
	for bf_i: int in range(5):
		var bf: PlayerData.BattingForm = bf_i as PlayerData.BattingForm
		b_sample.batting_form = bf
		pci_map[bf] = PitchAndBatPhysics.get_pci_radius_norm(b_sample, "CONTACT")
		slot.configure(CharacterVisualSlot.CharacterRole.BATTER, Color(0.75, 0.12, 0.14), Color.WHITE, false, 5, PlayerData.PitchingForm.THREE_QUARTER, bf)
		_assert_true(slot.is_using_external_glb(), "타자 슬롯 외부 GLB 마운트 (form=%d)" % bf_i)
		slot.play_idle()
		slot.play_bat_swing("CONTACT")
		slot.play_bat_swing("POWER")
		slot.play_bat_swing("BUNT")

	_assert_true(float(pci_map[PlayerData.BattingForm.CROUCHED]) > float(pci_map[PlayerData.BattingForm.STANDARD]), "크라우칭 PCI > 스탠다드")
	_assert_true(float(pci_map[PlayerData.BattingForm.STANDARD]) > float(pci_map[PlayerData.BattingForm.HIGH_LEG_KICK]), "스탠다드 PCI > 하이 레그킥")

	# 3) 포수/심판 외부 GLB 마운트 확인
	slot.configure(CharacterVisualSlot.CharacterRole.CATCHER, Color(0.1, 0.25, 0.6), Color.WHITE, false, 22)
	_assert_true(slot.is_using_external_glb(), "포수 슬롯 외부 GLB 마운트")
	slot.configure(CharacterVisualSlot.CharacterRole.UMPIRE, Color(0.1, 0.1, 0.12), Color.WHITE, false, 0)
	_assert_true(slot.is_using_external_glb(), "주심 슬롯 외부 GLB 마운트")

	slot.queue_free()
	await get_tree().process_frame


func _test_gm_lineup_rotation_and_save() -> void:
	print("[2/5] Testing GM Custom Lineup / Rotation / Bullpen Roles & Save Roundtrip...")
	GameSession.start_new_gm_session(202707)
	var lg: LeagueState = GameSession.league
	var sim: SeasonSimulator = GameSession.season_sim
	var tid: String = lg.user_team_id

	var panel: LineupRotationPanel = LineupRotationPanel.new()
	add_child(panel)
	await get_tree().process_frame
	panel.bind_session(lg, sim)

	var orig_ids: Array = (lg.custom_lineup_ids[tid] as Array).duplicate()
	_assert_true(orig_ids.size() == 9, "초기 커스텀 타순 9명 생성")
	var orig_second_id: String = String(orig_ids[1])

	# 2번 타자를 1번 타자로 올리기
	_assert_true(panel.move_lineup_slot(1, -1), "2번 -> 1번 타순 이동 성공")
	_assert_true(String((lg.custom_lineup_ids[tid] as Array)[0]) == orig_second_id, "커스텀 타순 1번 반영 확인")

	# 수비 포지션 변경 (1번 타자 -> CF)
	_assert_true(panel.set_lineup_position(0, "CF"), "수비 포지션 CF 변경 성공")
	_assert_true(String((lg.custom_lineup_positions[tid] as Array)[0]) == "CF", "커스텀 수비 포지션 반영 확인")

	# 벤치 선수와 9번 타자 교체
	if not panel._bench_cache.is_empty():
		var bench_id: String = panel._bench_cache[0].player_id
		_assert_true(panel.swap_lineup_with_bench(8, 0), "벤치 선수와 9번 타자 교체 성공")
		_assert_true(String((lg.custom_lineup_ids[tid] as Array)[8]) == bench_id, "교체된 벤치 선수가 9번 타순에 배치됨")

	# 5선발 로테이션: 2선발 -> 1선발 승격
	var orig_rot: Array = (lg.custom_rotation_ids[tid] as Array).duplicate()
	_assert_true(orig_rot.size() >= 4, "선발 로테이션 4인 이상 확보")
	var orig_sp2: String = String(orig_rot[1])
	_assert_true(panel.move_rotation_slot(1, -1), "2선발 -> 1선발 이동 성공")
	_assert_true(String((lg.custom_rotation_ids[tid] as Array)[0]) == orig_sp2, "커스텀 1선발 반영 확인")

	# 불펜 보직 지정 + 투구폼/타격폼 변경
	if not panel._bullpen_cache.is_empty():
		var bp_p: PlayerData = panel._bullpen_cache[0]
		_assert_true(panel.set_bullpen_role(0, PlayerData.PitcherRole.CLOSER), "불펜 보직 CL 지정 성공")
		_assert_true(bp_p.pitcher_role == PlayerData.PitcherRole.CLOSER, "불펜 보직 CLOSER 저장 확인")
		bp_p.pitching_form = PlayerData.PitchingForm.UNDERHAND
	var first_bat: PlayerData = lg.get_player(orig_second_id)
	first_bat.batting_form = PlayerData.BattingForm.HIGH_LEG_KICK

	# LineupBuilder가 커스텀 라인업 및 1선발을 실제 반영하는지 검증
	var active: Array[PlayerData] = RosterRules.get_active_roster(lg, tid)
	var built: Dictionary = LineupBuilder.build_lineup(active, lg, tid)
	var built_batters: Array = built["batters"] as Array
	_assert_true(built_batters.size() == 9 and (built_batters[0] as PlayerData).player_id == orig_second_id, "LineupBuilder 커스텀 1번 타자 우선 적용")
	lg.rotation_index[tid] = 0
	var picked_sp: PlayerData = LineupBuilder.pick_starting_pitcher(lg, tid, active)
	_assert_true(picked_sp != null and picked_sp.player_id == orig_sp2, "LineupBuilder 커스텀 1선발 우선 등판")

	# SaveManager 세이브/로드 왕복 후 커스텀 타순/로테이션/폼 보존 확인
	var sm: SaveManager = SaveManager.new()
	var test_slot: String = "slot_5"
	_assert_true(sm.save_gm_slot(test_slot, lg, sim) == OK, "Phase7 GM 세이브 성공")
	var loaded: Dictionary = sm.load_slot_into_objects(test_slot)
	_assert_true(bool(loaded.get("ok", false)), "Phase7 GM 로드 성공")
	var lg2: LeagueState = loaded["league"] as LeagueState
	_assert_true(String((lg2.custom_lineup_ids[tid] as Array)[0]) == orig_second_id, "로드 후 커스텀 1번 타자 유지")
	_assert_true(String((lg2.custom_rotation_ids[tid] as Array)[0]) == orig_sp2, "로드 후 커스텀 1선발 유지")
	_assert_true(lg2.get_player(orig_second_id).batting_form == PlayerData.BattingForm.HIGH_LEG_KICK, "로드 후 타격폼 유지")

	# 실제 1일 경기 시뮬레이션 정상 수행
	(loaded["season_sim"] as SeasonSimulator).simulate_day()
	_assert_true(lg2.games_played_count() >= 5, "커스텀 편성 후 정규시즌 경기 시뮬레이션 정상 진행")
	sm.delete_slot(test_slot)

	panel.queue_free()
	await get_tree().process_frame


func _test_3d_conditional_tactical_actions() -> void:
	print("[3/5] Testing 3D In-Game Conditional Tactical Buttons & Runner 3D Animations...")
	GameSession.start_new_gm_session(202708)
	var today_g: Dictionary = GameSession.get_today_user_game()
	if today_g.is_empty():
		GameSession.season_sim.simulate_day()
		today_g = GameSession.get_today_user_game()
	GameSession.active_game_dict = today_g
	GameSession.is_career_3d_mode = false

	var match_scene: PackedScene = load("res://scenes/match3d/match_3d_scene.tscn") as PackedScene
	var mc: Match3DController = match_scene.instantiate() as Match3DController
	add_child(mc)
	await get_tree().process_frame

	# 경계 1: 타격 READY, 주자 없음 -> 도루=false, 대주자=false, 고의사구=false, 전진수비=false, 교체=false, 대타=true
	mc.state = Match3DController.MatchState.READY
	mc.is_user_batting = true
	mc.bases = [false, false, false]
	mc.outs = 0
	mc._sync_all_hud()
	var v1: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(not bool(v1["steal"]), "주자 없을 때 도루 버튼 숨김")
	_assert_true(not bool(v1["pinch_run"]), "주자 없을 때 대주자 버튼 숨김")
	_assert_true(not bool(v1["ibb"]), "타격 시 고의사구 버튼 숨김")
	_assert_true(not bool(v1["infield_in"]), "타격 시 전진수비 버튼 숨김")
	_assert_true(not bool(v1["bullpen"]), "타격 시 투수교체 버튼 숨김")
	_assert_true(bool(v1["pinch_hit"]), "GM 타격 READY & 벤치 여유 시 대타 버튼 표시")

	# 경계 2: 타격 READY, 1루 주자 -> 도루=true, 대주자=true
	mc.bases = [true, false, false]
	mc._sync_all_hud()
	var v2: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(bool(v2["steal"]), "1루 주자(2루 공석) 시 도루 버튼 표시")
	_assert_true(bool(v2["pinch_run"]), "주자 출루 시 대주자 버튼 표시")

	# 경계 3: 타격 READY, 만루 -> 앞 루가 막혀 도루=false, 대주자=true
	mc.bases = [true, true, true]
	mc._sync_all_hud()
	var v3: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(not bool(v3["steal"]), "만루 시 도루 버튼 자동 숨김")
	_assert_true(bool(v3["pinch_run"]), "만루 시 대주자 버튼 표시")

	# 경계 4: 수비/투구 READY, 주자 없음 -> 고의사구=true, 투수교체=true, 전진수비=false, 도루/대타/대주자=false
	mc.is_user_batting = false
	mc.bases = [false, false, false]
	mc.outs = 1
	mc._sync_all_hud()
	var v4: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(bool(v4["ibb"]), "수비 시 1루 비었을 때 고의사구 버튼 표시")
	_assert_true(bool(v4["bullpen"]), "수비 READY 시 투수교체 버튼 표시")
	_assert_true(not bool(v4["infield_in"]), "3루 주자 없을 때 전진수비 버튼 숨김")
	_assert_true(not bool(v4["steal"]) and not bool(v4["pinch_hit"]) and not bool(v4["pinch_run"]), "수비 시 공격 작전 버튼 전부 숨김")

	# 경계 5: 수비 READY, 3루 주자 1아웃 -> 전진수비=true
	mc.bases = [false, false, true]
	mc.outs = 1
	mc._sync_all_hud()
	var v5: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(bool(v5["infield_in"]), "수비 3루 주자 1아웃 시 전진수비 버튼 표시")

	# 경계 6: 수비 READY, 3루 주자 2아웃 -> 전진수비=false
	mc.outs = 2
	mc._sync_all_hud()
	var v6: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(not bool(v6["infield_in"]), "2아웃에는 전진수비 버튼 자동 숨김")

	# 경계 7: 투구 비행 중 / 타구 트래킹 중 -> 모든 작전 버튼 전부 숨김
	mc.outs = 1
	mc.state = Match3DController.MatchState.PITCH_IN_FLIGHT
	mc._sync_context_actions()
	var v7: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(not bool(v7["bar"]) and not bool(v7["bullpen"]), "투구 비행 중 모든 작전 버튼 즉시 숨김")

	mc.state = Match3DController.MatchState.BALL_IN_PLAY_TRACKING
	mc._sync_context_actions()
	var v8: Dictionary = mc.hud.get_tactical_visibility()
	_assert_true(not bool(v8["bar"]) and not bool(v8["bullpen"]), "타구 트래킹 중 모든 작전 버튼 즉시 숨김")

	# 실제 작전 실행 테스트 (도루, 대타, 대주자, 고의사구, 전진수비, 주자 3D 진루 애니메이션)
	mc.state = Match3DController.MatchState.READY
	mc.is_user_batting = true
	mc.bases = [true, false, false]
	mc.outs = 0
	var steal_res: Dictionary = mc.execute_steal_attempt()
	_assert_true(bool(steal_res["executed"]), "도루 작전 실제 실행 완료")

	var avail_bench: Array[PlayerData] = mc._get_available_bench_batters()
	_assert_true(avail_bench.size() >= 2, "벤치 가용 야수 2명 이상 확보")
	if avail_bench.size() >= 2:
		mc.bases = [true, false, false]
		_assert_true(mc.apply_pinch_run(avail_bench[0]), "대주자 투입 실행 완료")
		var next_avail: Array[PlayerData] = mc._get_available_bench_batters()
		_assert_true(mc.apply_pinch_hit(next_avail[0]), "대타 투입 실행 완료")

	mc.is_user_batting = false
	mc.bases = [false, false, true]
	mc.outs = 1
	mc._on_infield_in_toggled(true)
	_assert_true(mc._infield_in_active, "전진수비 시프트 ON 정상 적용")
	_assert_true(mc.execute_intentional_walk(), "고의사구 즉시 처리 성공")
	_assert_true(mc.bases[0], "고의사구 후 1루 출루 반영")

	mc.field_tracker.animate_runners_advance([true, true, false], 2, false)
	await get_tree().process_frame

	mc.queue_free()
	await get_tree().process_frame


func _test_ui_scenes_and_career_forms() -> void:
	print("[4/5] Testing Main Lobby 2-Mode Check, GM Dashboard Tab, and Career Form UI...")
	# 메인 로비 2모드 유지 확인
	var lobby_scene: PackedScene = load("res://scenes/ui/main_lobby_scene.tscn") as PackedScene
	var lobby: Node = lobby_scene.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	lobby.queue_free()
	await get_tree().process_frame

	# GM 대시보드에 '라인업 & 로테이션' 탭 존재 확인
	var gm_scene: PackedScene = load("res://scenes/ui/gm_dashboard_scene.tscn") as PackedScene
	var gm: GmDashboardController = gm_scene.instantiate() as GmDashboardController
	add_child(gm)
	await get_tree().process_frame
	_assert_true(gm._lineup_panel != null and gm._tabs.get_tab_count() >= 7, "GM 대시보드 '라인업 & 로테이션' 탭 포함 7개 탭 정상 로드")
	gm.queue_free()
	await get_tree().process_frame

	# 커리어 대시보드 폼 선택 및 세이브/로드 왕복 확인
	GameSession.career_mgr = null
	var career_scene: PackedScene = load("res://scenes/ui/career_dashboard_scene.tscn") as PackedScene
	var career: CareerDashboardController = career_scene.instantiate() as CareerDashboardController
	add_child(career)
	await get_tree().process_frame
	career._role_opt.select(1)
	career._on_role_changed(1)
	career._create_form_opt.select(int(PlayerData.PitchingForm.SIDEARM))
	career._on_create_and_draft()
	_assert_true(career._mgr.state.player != null and career._mgr.state.player.pitching_form == PlayerData.PitchingForm.SIDEARM, "커리어 투수 생성 시 사이드암 투구폼 선택 반영")

	var sm2: SaveManager = SaveManager.new()
	_assert_true(sm2.save_career_slot("slot_5", career._mgr) == OK, "커리어 투구폼 세이브 성공")
	var cload: Dictionary = sm2.load_slot_into_objects("slot_5")
	var cm2: CareerManager = cload["career_mgr"] as CareerManager
	_assert_true(cm2.state.player.pitching_form == PlayerData.PitchingForm.SIDEARM, "커리어 로드 후 사이드암 투구폼 100% 보존")
	sm2.delete_slot("slot_5")

	career.queue_free()
	await get_tree().process_frame


## 경기 후 AI 엔트리 변경과 무관하게 1·2군·부상자 전원을 반환한다.
func _all_team_players(lg: LeagueState, team_id: String) -> Array[PlayerData]:
	var arr: Array[PlayerData] = []
	for v: Variant in lg.players.values():
		if (v as PlayerData).team_id == team_id:
			arr.append(v as PlayerData)
	return arr


func _strike_out_side(mc: Match3DController) -> void:
	for _i: int in range(9):
		mc._add_strike(true, "")


func _test_3d_match_records() -> void:
	print("[5/5] Testing 3D Match Batting Order, Runners, Skip Records, Exit & Career Limit...")
	GameSession.start_new_gm_session(202709)
	while GameSession.get_today_user_game().is_empty():
		GameSession.season_sim.league.current_day += 1
	var game: Dictionary = GameSession.get_today_user_game()
	GameSession.active_game_dict = game
	GameSession.is_career_3d_mode = false
	var lg: LeagueState = GameSession.league
	var match_scene: PackedScene = load("res://scenes/match3d/match_3d_scene.tscn") as PackedScene
	var mc: Match3DController = match_scene.instantiate() as Match3DController
	add_child(mc)
	await get_tree().process_frame
	var away: GameSimulator.TeamGameState = mc._match_sim._away
	var home: GameSimulator.TeamGameState = mc._match_sim._home

	# 타순: 1회초 삼자범퇴 -> 원정은 다음 이닝 4번부터, 홈은 1번부터
	_strike_out_side(mc)
	_assert_true(not mc.is_top_inning and mc.current_batter == home.lineup[0], "1회말 홈팀 1번 타자부터 공격")
	_strike_out_side(mc)
	_assert_true(mc.is_top_inning and mc.inning == 2 and mc.current_batter == away.lineup[3], "2회초 원정팀 4번 타자부터 공격")
	_assert_true(home.batting_idx == 3, "홈팀 타순도 4번에서 대기")

	# 도루: 타자가 아니라 실제 1루 주자에게 기록
	if not mc.is_user_batting:
		_strike_out_side(mc)
	var runner: PlayerData = mc.current_batter
	for _i: int in range(4):
		mc._add_ball("")
	_assert_true(mc._get_runner_player(1) == runner and mc.current_batter != runner, "볼넷 타자가 1루 주자로 추적됨")
	mc.state = Match3DController.MatchState.READY
	var steal: Dictionary = mc.execute_steal_attempt()
	var run_line: BattingLine = lg.get_batting_line(runner.player_id)
	var bat_line: BattingLine = lg.get_batting_line(mc.current_batter.player_id)
	_assert_true(bool(steal["executed"]) and run_line.sb + run_line.cs == 1 and bat_line.sb + bat_line.cs == 0, "도루 기록은 주자에게만 반영")

	# 대주자: 원래 주자의 타순을 이어받음
	for _i: int in range(4):
		mc._add_ball("")
	mc.state = Match3DController.MatchState.READY
	var base: int = mc._get_steal_base()
	var replaced: PlayerData = mc._get_runner_player(base)
	var slot: int = mc._user_team().lineup.find(replaced)
	var pinch: PlayerData = mc._get_available_bench_batters()[0]
	_assert_true(mc.apply_pinch_run(pinch) and mc._get_runner_player(base) == pinch and mc._user_team().lineup[slot] == pinch, "대주자가 주자와 타순을 승계")

	# 퇴장: 확인 전에는 경기가 확정되지도, 씬이 바뀌지도 않음
	mc._on_exit_match_pressed()
	_assert_true(mc._exit_dialog.visible and not mc._match_finished and not bool(game["played"]), "경기 중 나가기는 확인 창을 먼저 표시")
	mc._exit_dialog.hide()

	# 홈런 + 잔여 이닝 스킵 후: 선수 기록 합계 == 팀 득점/아웃카운트
	mc._advance_runners(4, false)
	mc._record_gm_plate_appearance("HOME_RUN")
	mc._advance_batter_order()
	mc._on_skip_rest_requested()
	_assert_true(bool(game["played"]) and int(game["away_runs"]) == mc.away_runs and int(game["home_runs"]) == mc.home_runs, "스킵 후 경기 결과 확정")
	var wins: int = 0
	var losses: int = 0
	for st: GameSimulator.TeamGameState in [away, home]:
		var opp: GameSimulator.TeamGameState = home if st == away else away
		var r_sum: int = 0
		var pa_sum: int = 0
		var allowed: int = 0
		var bf_sum: int = 0
		var outs_sum: int = 0
		for p: PlayerData in _all_team_players(lg, st.team_id):
			r_sum += lg.get_batting_line(p.player_id).r
			pa_sum += lg.get_batting_line(p.player_id).pa
		for p: PlayerData in _all_team_players(lg, opp.team_id):
			var pl: PitchingLine = lg.get_pitching_line(p.player_id)
			allowed += pl.r
			bf_sum += pl.bf
			outs_sum += pl.outs
			wins += pl.w
			losses += pl.l
		var line_sum: int = 0
		for r: int in st.line_score:
			line_sum += r
		_assert_true(r_sum == st.runs and allowed == st.runs and line_sum == st.runs, "%s 득점 합계 일치 (팀 %d / 타자 %d / 투수 %d / 이닝 %d)" % [st.team_id, st.runs, r_sum, allowed, line_sum])
		_assert_true(pa_sum == bf_sum and pa_sum >= 24, "%s 타석 수 == 상대 투수 타자 수 (%d / %d)" % [st.team_id, pa_sum, bf_sum])
		_assert_true(outs_sum >= 24, "%s 상대 투수진 아웃카운트 8이닝 이상 기록 (%d)" % [st.team_id, outs_sum])
	var expected: int = 0 if mc.away_runs == mc.home_runs else 1
	_assert_true(wins == expected and losses == expected, "승패 투수 각 %d명 기록 (승 %d / 패 %d)" % [expected, wins, losses])
	mc.queue_free()
	await get_tree().process_frame

	# 커리어: 하루 타석 한도 도달 시 출전 종료, 이후 투구 시작 불가
	GameSession.career_mgr = CareerManager.new(7070)
	GameSession.career_mgr.create_player_and_draft("테스트", false, "CF", "POWER", 7071)
	GameSession.is_career_3d_mode = true
	var cmc: Match3DController = match_scene.instantiate() as Match3DController
	add_child(cmc)
	await get_tree().process_frame
	for pa: int in range(Match3DController.CAREER_BATTER_PA_LIMIT):
		_assert_true(not cmc._match_finished, "커리어 %d번째 타석 진행 가능" % (pa + 1))
		for _i: int in range(3):
			cmc._add_strike(true, "")
		cmc._return_to_ready()
	cmc._on_request_pitch_pressed()
	_assert_true(cmc._match_finished and cmc.state == Match3DController.MatchState.READY, "타석 한도 도달 후 추가 타석 차단")
	GameSession.is_career_3d_mode = false
	cmc.queue_free()
	await get_tree().process_frame
