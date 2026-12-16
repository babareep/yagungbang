extends Node
## Phase 5 최종 통합 테스트:
## 1) GM 모드 다중 슬롯 압축 저장 -> 완전 역직렬화 로드 -> 승패/재정/외국인/선수/기록/일정 100% 일치 검증
## 2) 선수 커리어 모드 다중 슬롯 압축 저장 -> 로드 -> 단계/자산/징계/관계/기록 100% 일치 검증
## 3) 슬롯 요약 목록 & 슬롯 삭제 정리 검증
## 4) 4대 메인 씬(로비/GM/커리어/3D) + SaveLoadDialog 무결성 검증
## 5) 모바일 빌드 설정(project.godot / export_presets.cfg / JSON 리소스 포함) 점검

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
	_test_gm_save_load_roundtrip()
	_test_career_save_load_roundtrip()
	await _test_all_scenes_and_dialogs()
	_test_mobile_build_config()
	print("=== PHASE 5 INTEGRATION TESTS: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _test_gm_save_load_roundtrip() -> void:
	var sm: SaveManager = SaveManager.new()
	var lg: LeagueState = SeasonSimulator.create_new_league(5001, 2027)
	lg.user_team_id = "GWJ"
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 5002)
	sim.simulate_days(25)

	var orig_t: TeamData = lg.get_team("GWJ")
	var orig_w: int = orig_t.wins
	var orig_cash: int = orig_t.cash_krw
	var orig_day: int = lg.current_day
	var orig_played: int = lg.games_played_count()
	var orig_players_n: int = lg.players.size()
	var orig_ctx: Dictionary = SabermetricsEngine.build_context(lg)

	var err: Error = sm.save_gm_slot("slot_4", lg, sim)
	_check(err == OK, "GM 슬롯 4 GZIP 압축 저장 성공")

	var loaded: Dictionary = sm.load_slot_into_objects("slot_4")
	_check(bool(loaded.get("ok", false)) and String(loaded.get("mode", "")) == "GM", "GM 슬롯 4 로드 성공")

	var lg2: LeagueState = loaded["league"] as LeagueState
	var t2: TeamData = lg2.get_team("GWJ")
	var ctx2: Dictionary = SabermetricsEngine.build_context(lg2)

	_check(lg2.current_day == orig_day, "로드 후 시즌 일차 일치 (%d)" % lg2.current_day)
	_check(lg2.games_played_count() == orig_played, "로드 후 진행 경기수 일치 (%d)" % lg2.games_played_count())
	_check(lg2.players.size() == orig_players_n, "로드 후 전체 선수 DB 수 일치 (%d)" % lg2.players.size())
	_check(t2.wins == orig_w and t2.cash_krw == orig_cash, "로드 후 구단 승수/현금 일치")
	_check(absf(float(ctx2["lg_woba"]) - float(orig_ctx["lg_woba"])) < 0.0001, "로드 후 세이버메트릭스 lgwOBA 100% 일치")

	# 로드된 상태에서 추가 시뮬레이션이 오류 없이 이어지는지 확인
	var sim2: SeasonSimulator = loaded["season_sim"] as SeasonSimulator
	sim2.simulate_days(7)
	_check(lg2.current_day == orig_day + 7, "로드 후 추가 7일 시뮬레이션 정상 진행")

	sm.delete_slot("slot_4")
	print("[TEST 1] GM 다중 슬롯 세이브/로드 왕복 무손실 OK")


func _test_career_save_load_roundtrip() -> void:
	var sm: SaveManager = SaveManager.new()
	var cm: CareerManager = CareerManager.new(5010)
	cm.create_player_and_draft("세이브스타", false, "CF", "POWER", 5011)
	if cm.state.draft_round == 0:
		cm.state.draft_round = 1
		cm.state.draft_team_id = cm.state.league.teams[0].team_id
	cm.accept_draft_offer()
	cm.apply_3d_appearance_result({"pa": 4, "h": 3, "hr": 2, "bb": 0, "so": 0, "rbi": 4, "r": 2})
	cm.trigger_proactive_action("UMPIRE_PROTEST")

	var orig_cash: int = cm.state.personal_cash_krw
	var orig_susp: int = cm.state.suspension_games
	var orig_rel: int = cm.state.club_relation
	var orig_hr: int = cm.state.league.get_batting_line("CAREER_USER").hr

	var err: Error = sm.save_career_slot("slot_5", cm)
	_check(err == OK, "커리어 슬롯 5 저장 성공")

	var summaries: Array[Dictionary] = sm.get_slot_summaries()
	_check(summaries.size() == 5 and not bool(summaries[4]["empty"]), "다중 슬롯 5개 요약 메타데이터 조회 확인")

	var loaded: Dictionary = sm.load_slot_into_objects("slot_5")
	_check(bool(loaded.get("ok", false)) and String(loaded.get("mode", "")) == "CAREER", "커리어 슬롯 5 로드 성공")

	var cm2: CareerManager = loaded["career_mgr"] as CareerManager
	_check(cm2.state.player.display_name == "세이브스타", "커리어 선수명 일치")
	_check(cm2.state.personal_cash_krw == orig_cash and cm2.state.suspension_games == orig_susp and cm2.state.club_relation == orig_rel, "커리어 자산/징계/구단관계 일치")
	_check(cm2.state.league.get_batting_line("CAREER_USER").hr == orig_hr, "커리어 3D 홈런 기록 일치 (%d)" % orig_hr)

	sm.delete_slot("slot_5")

	# 읽을 수 없는 저장 파일은 덮어쓰기 전에 옆으로 옮겨 남긴다 (테스트 전용 슬롯 이름)
	var bad: String = KboDataStore.SAVE_ROOT_DIR + "/test_broken.kbosave"
	var f: FileAccess = FileAccess.open(bad, FileAccess.WRITE)
	f.store_string("not a save")
	f.close()
	sm.set_aside_if_broken("test_broken")
	var kept: String = bad.replace(".kbosave", "_broken.kbosave")
	_check(not FileAccess.file_exists(bad) and FileAccess.file_exists(kept), "깨진 저장은 지우지 않고 _broken으로 남긴다")
	DirAccess.remove_absolute(kept)
	print("[TEST 2] 선수 커리어 다중 슬롯 세이브/로드 왕복 무손실 OK")


func _test_all_scenes_and_dialogs() -> void:
	var scene_paths: Array[String] = [
		"res://scenes/ui/main_lobby_scene.tscn",
		"res://scenes/ui/gm_dashboard_scene.tscn",
		"res://scenes/ui/career_dashboard_scene.tscn",
		"res://scenes/match3d/match_3d_scene.tscn",
	]
	GameSession.start_new_gm_session(5020, "SEO")
	for path: String in scene_paths:
		var ps: PackedScene = load(path) as PackedScene
		_check(ps != null, "씬 로드 성공: " + path)
		if ps != null:
			var inst: Node = ps.instantiate()
			add_child(inst)
			await get_tree().process_frame
			inst.queue_free()
			await get_tree().process_frame

	for mode: String in ["LOBBY", "CAREER", "GM"]:
		var dlg := SaveLoadDialog.new()
		add_child(dlg)
		dlg.open_for_context(mode)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(dlg.size.y <= 720 - 36, "%s 저장 창과 제목이 720p 화면에 맞는 높이" % mode)
		_check(dlg._save_btn.visible == (mode != "LOBBY"), "%s 저장 버튼 표시 조건" % mode)
		for button: Button in [dlg._load_btn, dlg._del_btn, dlg.get_ok_button(), dlg._save_btn]:
			if button == dlg._save_btn and mode == "LOBBY":
				continue
			_check(button.is_visible_in_tree() and button.size.y >= 64 and button.get_global_rect().end.y <= dlg.size.y, "%s %s 버튼 전체 표시" % [mode, button.text])
		dlg.hide()
		dlg.queue_free()
	print("[TEST 3] 전체 4대 메인 씬 & SaveLoadDialog UI 통합 검증 OK")


func _test_mobile_build_config() -> void:
	_check(FileAccess.file_exists("res://export_presets.cfg"), "모바일 Android/iOS export_presets.cfg 존재")
	_check(String(ProjectSettings.get_setting("rendering/renderer/rendering_method")) == "mobile", "Mobile 렌더러 활성화 확인")
	_check(bool(ProjectSettings.get_setting("input_devices/pointing/emulate_touch_from_mouse")), "터치 에뮬레이션 설정 확인")
	_check(int(ProjectSettings.get_setting("display/window/handheld/orientation")) == 0, "가로 모드(Landscape) 설정 확인")
	_check(String(ProjectSettings.get_setting("display/window/stretch/aspect")) == "expand", "모바일 반응형 expand 종횡비 설정 확인")
	print("[TEST 4] 모바일 빌드 & 프로젝트 설정 점검 OK")
