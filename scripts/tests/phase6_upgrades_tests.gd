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
	_test_sound_and_v2_morale_opinion()
	await _test_3d_full_match_and_date_advance()
	await _test_postseason_awards_and_rollover()
	_test_spirits_career_mode()
	print("=== PHASE 6 UPGRADE TESTS: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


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
	_check(bool(today_game["played"]), "정규시즌 해당 경기 played=true 반영")
	_check(GameSession.league.current_day == day_before + 1, "3D 경기 종료 후 시즌 날짜 1일 자동 전진 (%d -> %d)" % [day_before, GameSession.league.current_day])
	_check(GameSession.league.games_played_count() == 5, "해당 날짜 5경기 모두 완료 반영 (got %d)" % GameSession.league.games_played_count())
	inst.queue_free()
	await get_tree().process_frame
	print("[TEST 2] 3D 풀 매치 -> 정규시즌 경기 결과 & 날짜 전진 연동 OK")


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


func _test_spirits_career_mode() -> void:
	var cm: CareerManager = CareerManager.new(6050)
	cm.create_player_and_draft("스피리츠킹", false, "SS", "CONTACT", 6051)
	if cm.state.draft_round == 0:
		cm.state.draft_round = 2
		cm.state.draft_team_id = cm.state.league.teams[0].team_id
	cm.accept_draft_offer()

	var p_before: int = int(cm.state.spirits_pts["power"])
	var pr_res: Dictionary = cm.train_rep("power", 1.0, "GYM")
	_check(bool(pr_res["ok"]) and int(cm.state.spirits_pts["power"]) > p_before, "헬스 훈련 실행 & 특수능력 경험치 증가 확인")

	# 경험치 충족 후 특수능력 습득 테스트
	cm.state.spirits_pts = {"power": 60, "agility": 60, "tech": 60, "mental": 60}
	var tr_res: Dictionary = cm.buy_spirits_trait("POWER_HITTER")
	_check(bool(tr_res["ok"]) and cm.state.acquired_traits.has("POWER_HITTER"), "스피리츠 특수능력(파워히터) 습득 확인")

	# 경기 미션 달성 테스트
	cm.state.active_mission = {"code": "HIT_1", "desc": "안타 1개 이상", "reward_pts": 30}
	cm.apply_3d_appearance_result({"pa": 4, "h": 2, "hr": 0, "bb": 0, "so": 1, "rbi": 1, "r": 1})
	_check(cm.state.missions_completed >= 1, "스피리츠 경기 미션 달성 및 보상 지급 확인")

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
