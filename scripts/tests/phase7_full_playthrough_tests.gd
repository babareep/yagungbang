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
	await _test_buttons_fit_screen()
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

	# 릴리즈 순간 던지는 손 높이도 폼 순서대로 낮아진다
	var hand_y: Callable = func(pf: PlayerData.PitchingForm) -> float:
		slot.configure(CharacterVisualSlot.CharacterRole.PITCHER, Color.BLUE, Color.WHITE, false, 18, pf)
		slot._apply_pose(slot._pitching_motion()[2])
		if slot.athlete != null:
			return slot.athlete.palms[-1].y
		return (slot._skeleton.get_bone_global_pose(slot._bone_idx["arm-right"]) * Vector3(-CharacterVisualSlot.HAND_REACH, 0.0, 0.0)).y
	var heights: Array = range(4).map(hand_y) # 오버핸드, 쓰리쿼터, 사이드암, 언더핸드
	_assert_true(heights[0] > heights[1] and heights[1] > heights[2] and heights[2] > heights[3], "릴리즈 손 높이 오버 > 쓰리쿼터 > 사이드 > 언더 %s" % [heights])

	# 정면에서 본 릴리즈 팔 각도: 오버 70~90, 쓰리쿼터 40~60, 사이드 -5~12, 언더 -40~-15. 손은 땅 위에 있다
	var ranges: Array[Vector2] = [Vector2(70, 90), Vector2(40, 60), Vector2(-5, 12), Vector2(-40, -15)]
	for lefty: bool in [false, true]:
		for f: int in range(4):
			slot.configure(CharacterVisualSlot.CharacterRole.PITCHER, Color.RED, Color.WHITE, lefty, 5, f as PlayerData.PitchingForm)
			var pose: Dictionary = slot._pitching_motion()[2]
			slot._apply_pose(CharacterVisualSlot._mirror_pose(pose) if lefty else pose)
			var key := "arm-left" if lefty else "arm-right"
			if slot.athlete != null:
				key = "UpperArmL" if lefty else "UpperArmR"
			var arm: Transform3D = slot._skeleton.get_bone_global_pose(slot._bone_idx[key])
			var shoulder: Vector3 = slot.to_local(slot._skeleton.to_global(arm.origin))
			var palm: Vector3 = slot.to_local(slot.get_release_world_position())
			var deg: float = rad_to_deg(atan2(palm.y - shoulder.y, absf(palm.x - shoulder.x)))
			_assert_true(deg > ranges[f].x and deg < ranges[f].y and palm.y > 0.02, "투구폼 %d 팔 각도 %.0f도, 손 높이 %.2f (좌투=%s)" % [f, deg, palm.y, lefty])

	# 사람 팔처럼: 디딜 때 팔꿈치는 굽고 팔뚝은 서며, 놓을 때 위팔은 어깨선 근처에 있다 (막대처럼 곧게 들지 않는다)
	if slot.athlete != null:
		for lefty: bool in [false, true]:
			for f: int in range(3):
				slot.configure(CharacterVisualSlot.CharacterRole.PITCHER, Color.RED, Color.WHITE, lefty, 5, f as PlayerData.PitchingForm)
				var m: Array[Dictionary] = slot._pitching_motion()
				var arm: Array = []
				for i: int in [1, 2]:
					slot._apply_pose(CharacterVisualSlot._mirror_pose(m[i]) if lefty else m[i])
					var a: AthleteRig = slot.athlete
					var k: String = a._suffix(a.throwing)
					var sh: Vector3 = a.joints["UpperArm"+k]
					var el: Vector3 = a.joints["Forearm"+k]
					var wr: Vector3 = a.joints["Hand"+k]
					var cb: Basis = (a.rotations["Chest"] as Basis).transposed()
					arm.append([rad_to_deg((sh-el).angle_to(wr-el)), (cb*(el-sh)).normalized().y, (cb*(wr-el)).normalized().y])
				_assert_true(arm[0][0] > 70.0 and arm[0][0] < 120.0 and arm[0][2] > 0.8, "투구폼 %d 디딜 때 팔꿈치 %.0f도, 팔뚝 세움 %.2f (좌투=%s)" % [f, arm[0][0], arm[0][2], lefty])
				_assert_true(arm[1][1] < 0.62 and arm[1][0] > 140.0, "투구폼 %d 놓을 때 위팔 높이 %.2f, 팔꿈치 %.0f도 (좌투=%s)" % [f, arm[1][1], arm[1][0], lefty])

	# 2) 타격폼 5종 전수 검증 + 물리 PCI 반경 차이
	var b_sample: PlayerData = PlayerData.create_sample_batter("테스트타자", "3B")
	var pci_map: Dictionary = {}
	for bf_i: int in range(5):
		var bf: PlayerData.BattingForm = bf_i as PlayerData.BattingForm
		b_sample.batting_form = bf
		pci_map[bf] = PitchAndBatPhysics.get_pci_radius_norm(b_sample, "CONTACT")
		slot.configure(CharacterVisualSlot.CharacterRole.BATTER, Color(0.75, 0.12, 0.14), Color.WHITE, false, 5, PlayerData.PitchingForm.THREE_QUARTER, bf)
		_assert_true(slot.is_using_external_glb(), "타자 슬롯 외부 GLB 마운트 (form=%d)" % bf_i)
		for lefty: bool in [false, true]:
			slot.configure(CharacterVisualSlot.CharacterRole.BATTER, Color.RED, Color.WHITE, lefty, 5, PlayerData.PitchingForm.THREE_QUARTER, bf)
			var start_dir: Vector3 = slot._bat_pivot.transform.basis.y
			slot.play_bat_swing("CONTACT")
			slot._active_tween.custom_step(0.05)
			_assert_true(slot._bat_pivot.transform.basis.y.angle_to(start_dir) > 0.8, "스윙하면 배트가 돈다 (form=%d, 좌타=%s)" % [bf_i, lefty])
			for side: Array in [["arm-left", 1.0], ["arm-right", -1.0]]:
				var hand: Vector3 = slot.athlete.palms[int(side[1])] if slot.athlete != null else slot._skeleton.get_bone_global_pose(slot._bone_idx[side[0]]) * Vector3(CharacterVisualSlot.HAND_REACH * float(side[1]), 0.0, 0.0)
				_assert_true(hand.distance_to(slot._bat_pivot.position) < 0.07, "%s 손이 배트 손잡이에 있다 (form=%d)" % [side[0], bf_i])
		# 높은 곳을 누르면 높게, 낮은 곳을 누르면 낮게 휘두른다
		var bat_y: Array[float] = []
		for spot_y: float in [1.0, 0.0, -1.0]:
			slot.play_bat_swing("CONTACT", slot.to_global(Vector3(0.0, 0.95 + spot_y * 0.30, 0.9)), Vector2.ZERO, Vector2(0.0, spot_y))
			slot._active_tween.pause()
			bat_y.append(slot._bat_pivot.to_global(Vector3(0.0, 0.30, 0.0)).y)
		_assert_true(bat_y[0] > bat_y[1] + 0.1 and bat_y[1] > bat_y[2] + 0.1, "누른 높이로 배트가 지나간다 (form=%d) %s" % [bf_i, bat_y])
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

	_test_athlete(slot)
	slot.queue_free()
	await get_tree().process_frame


func _test_athlete(slot: CharacterVisualSlot) -> void:
	_assert_true(slot.athlete != null, "선수 GLB 기본 선택")
	if slot.athlete == null:
		return
	var max_miss := 0.0
	var grip_error := 0.0
	for left: bool in [false,true]:
		slot.configure(CharacterVisualSlot.CharacterRole.BATTER,Color.BLUE,Color.WHITE,left,32)
		for kind: String in ["CONTACT","BUNT"]:
			# 타자는 홈플레이트 가운데에서 BATTER_BOX_X 떨어져 선다: 몸쪽 공부터 바깥쪽으로 크게 빠진 공까지
			for z: float in [Match3DController.BATTER_BOX_X - 0.33, Match3DController.BATTER_BOX_X, Match3DController.BATTER_BOX_X + 0.45]:
				for y: float in [0.6,0.94,1.32]:
					var goal := Vector3(0.04,y,z)
					slot.play_bat_swing(kind,goal)
					max_miss = maxf(max_miss,goal.distance_to(slot.get_bat_contact_world_position()))
					var tip := slot._bat_pivot.to_local(goal)
					max_miss = maxf(max_miss,tip.distance_to(Vector3(0,clampf(tip.y,0,0.71),0)))
					for palm: Vector3 in slot.athlete.palms.values():
						var hand := slot._bat_pivot.transform.affine_inverse()*palm
						grip_error = maxf(grip_error,Vector2(hand.x,hand.z).length())
	_assert_true(max_miss < 0.001 and grip_error < 0.001,"좌우 스윙·번트 36개 지점의 배럴과 양손")
	# 타자의 두 발은 준비 자세부터 스윙 끝까지 타석 박스(가로 0.95 m, 세로 1.85 m, 슬롯이 가운데) 안에 있다
	var outside := 0.0
	for left: bool in [false,true]:
		slot.configure(CharacterVisualSlot.CharacterRole.BATTER,Color.BLUE,Color.WHITE,left,32)
		for step: float in [-1.0, 0.0, 0.13, 0.32]:
			if step < 0.0:
				slot.play_idle()
			else:
				slot.play_bat_swing("POWER",Vector3(0.04,0.9,Match3DController.BATTER_BOX_X + 0.2))
				if step > 0.0 and slot._active_tween != null:
					slot._active_tween.custom_step(step)
			for foot: String in ["FootL","FootR"]:
				var at := slot.to_local(slot.athlete.sk.to_global(slot.athlete.joints[foot]))
				outside = maxf(outside, maxf(absf(at.z) - 0.475, absf(at.x - 0.15) - 0.925))
	_assert_true(outside <= 0.0,"스윙 내내 타자 두 발이 타석 박스 안 (%.2f m)" % outside)
	for size: Vector2i in [Vector2i(165,62),Vector2i(183,85),Vector2i(202,112)]:
		var p := PlayerData.create_sample_pitcher("회전")
		p.height_cm = size.x
		p.weight_kg = size.y
		slot.configure(CharacterVisualSlot.CharacterRole.PITCHER,Color.BLUE,Color.WHITE,false,32)
		slot.fit_body(p)
		var valid := slot.athlete.uniforms.size() == 3 and slot.athlete.uniforms[0].get_blend_shape_count() == 2
		for frame: Dictionary in slot._pitching_motion():
			slot._apply_pose(frame)
			for bone: String in ["ForearmL","ForearmR","HandL","HandR","FootL","FootR"]:
				var i: int = slot._bone_idx[bone]
				var transform_now := slot._skeleton.get_bone_global_pose(i)
				valid = valid and transform_now.is_finite() and transform_now.origin.distance_to(slot.athlete.joints[bone]) < 0.001
				valid = valid and slot._skeleton.get_bone_pose_scale(i).is_equal_approx(Vector3.ONE)
		_assert_true(valid,"체형 %s 본 길이와 메시 바인드" % size)
	var player := FieldPlayer.create(CharacterVisualSlot.CharacterRole.PITCHER,Color.BLUE,Color.WHITE,32)
	add_child(player)
	player.set_process(false)
	for h: float in [2.71,3.0,3.42]:
		var mark := Vector3(0,h,0.38)
		player.begin_wall({"glove":mark})
		player._process(FieldPlayer.WALL_PRE)
		_assert_true(player.hand_position(true).distance_to(mark)<0.01,"펜스 점프 %.2fm 미트 접촉" % h)
	# 담장 정보가 있으면 몸은 담장 앞면 앞에 남고 글러브만 담장 위로 간다
	var fence := Vector3(0,2.75,PitchAndBatPhysics.WALL_FOOT_M)
	player.global_position = Vector3.ZERO
	player.begin_wall({"glove":fence,"normal":Vector3(0,0,1),"foot":Vector3.ZERO})
	player._process(FieldPlayer.WALL_PRE)
	var body_in := true
	for bone: String in ["Chest","Pelvis","Head","FootL","FootR"]:
		body_in = body_in and player.athlete.sk.to_global(player.athlete.joints[bone]).z < PitchAndBatPhysics.WALL_FOOT_M-PitchAndBatPhysics.WALL_FACE_M+0.01
	_assert_true(body_in,"펜스 점프 때 몸이 담장 속으로 들어가지 않음")
	_assert_true(player.hand_position(true).distance_to(fence-Vector3(0,0,PitchAndBatPhysics.WALL_FACE_M))<0.15,"펜스 점프 글러브는 담장 앞면 위")
	player.global_position = Vector3.ZERO
	for kind: String in FieldPlayer.ACT_SEC:
		if kind == "wall":
			continue
		player.act(kind)
		for t: float in [0.04,0.46,0.49]:
			player._process(t*FieldPlayer.ACT_SEC[kind])
		_assert_true(player.hand_position(true).is_finite(),kind+" 동작")
	var times := {"scoop":0.18,"catch":FieldPlayer.CATCH_LEAD,"jump":0.30,"dive":FieldPlayer.DIVE_LEAD}
	var heights := {"scoop":[0.06,0.4,1.1],"catch":[1.23,1.8,2.4],"jump":[1.3,2.2,2.77],"dive":[0.06,0.45,1.17]}
	for left: bool in [false,true]:
		player.configure(CharacterVisualSlot.CharacterRole.PITCHER,Color.BLUE,Color.WHITE,left)
		player.rotation.y = 1.1
		for action: String in times:
			for h: float in heights[action]:
				player.cancel_act()
				player.field_ball(action,h,times[action])
				player._process(times[action])
				var err := player.hand_position(true).distance_to(Vector3.UP*h)
				_assert_true(err < 0.01,"%s 포구 높이 %.2f 좌투 %s 오차 %.4f" % [action,h,left,err])
	player.queue_free()
	AthleteRig.enabled = false
	slot.configure(CharacterVisualSlot.CharacterRole.PITCHER,Color.BLUE,Color.WHITE)
	_assert_true(slot.athlete == null and slot._bone_idx.has("arm-right"),"기존 캐릭터 전환")
	AthleteRig.enabled = true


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
	_assert_true(mc.state == Match3DController.MatchState.READY and mc._steal_from == 1 and not mc.execute_steal_attempt().executed, "도루는 다음 공에 뛴다")
	mc._steal_from = 0
	mc._return_to_ready()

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

	mc.field_tracker.animate_runners_advance([[2, 4], [1, 3], [0, 2]])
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
	career._pick_role(0)
	career._new_form = int(PlayerData.PitchingForm.SIDEARM)
	career._on_create_and_draft()
	_assert_true(career._mgr.state.player != null and career._mgr.state.player.pitching_form == PlayerData.PitchingForm.SIDEARM, "커리어 투수 생성 시 사이드암 투구폼 선택 반영")

	var sm2: SaveManager = SaveManager.new()
	_assert_true(sm2.save_career_slot("slot_5", career._mgr) == OK, "커리어 투구폼 세이브 성공")
	var cload: Dictionary = sm2.load_slot_into_objects("slot_5")
	var cm2: CareerManager = cload["career_mgr"] as CareerManager
	_assert_true(cm2.state.player.pitching_form == PlayerData.PitchingForm.SIDEARM, "커리어 로드 후 사이드암 투구폼 100% 보존")
	sm2.delete_slot("slot_5")

	if career._mgr.state.draft_round == 0:
		career._mgr.state.draft_round = 3
		career._mgr.state.draft_team_id = career._mgr.state.league.teams[0].team_id
	career._mgr.accept_draft_offer()
	career._refresh_view()
	_assert_true(not career._pro_stats_lbl.text.is_empty() and career._spirits_traits_list.item_count == 5, "프로 입단 직후 커리어 화면 전체 갱신")
	for page: int in range(CareerDashboardController.PAGE_HOME, CareerDashboardController.PAGE_HELP + 1):
		career._show_pro_page(page)
		await get_tree().process_frame
		var r: Rect2 = career._pro_panel.get_global_rect()
		_assert_true(r.end.x <= career.size.x and r.end.y <= career.size.y, "커리어 화면 %d이(가) 화면 밖으로 넘치지 않음" % page)
	# 한 번 저장한 슬롯에는 묻지 않고 바로 저장한다. 새 커리어는 다시 고른다.
	career._save_dialog.remember_slot("CAREER", "slot_5")
	career._save_dialog.save_or_choose("CAREER")
	_assert_true(SaveLoadDialog.known_slot("CAREER") == "slot_5" and sm2.has_slot("slot_5") and not career._save_dialog.visible, "저장했던 슬롯에 바로 저장")
	career._save_dialog._saved_note.hide()
	sm2.delete_slot("slot_5")
	_assert_true(SaveLoadDialog.known_slot("GM") == "", "다른 게임은 저장 슬롯을 따로 고른다")
	# 우리 팀 선수를 누르면 상세 정보
	career._show_pro_page(CareerDashboardController.PAGE_TEAM)
	var table := career._standings_tree
	var mine := table.get_selected()
	_assert_true(mine.get_metadata(0) == career._mgr.state.player.team_id, "구단 순위 기본 선택은 소속 팀")
	var other := table.get_root().get_child(1 if mine.get_index() == 0 else 0)
	table.set_selected(other, 0)
	for btn: Button in career._roster_btns:
		btn.pressed.emit()
		var first: PlayerData = career._roster_tree.get_root().get_child(0).get_metadata(0)
		_assert_true(first.team_id == other.get_metadata(0) and first.is_pitcher() == career._roster_pitchers and career._team_lbl.text.contains(other.get_text(1)), "구단 선택과 투수·타자 명단 동기화")
	career._roster_tree.set_selected(career._roster_tree.get_root().get_child(0), 0)
	_assert_true(career._player_dialog.visible and career._player_lbl.text.contains("종합"), "선수를 누르면 상세 정보")
	career._player_dialog.hide()
	await _test_training_scene(career._mgr)

	career.queue_free()
	await get_tree().process_frame


## 훈련 화면: 투수·타자 × 장소 × 능력치 전부 한 번씩 훈련해 진행도가 쌓이는지 확인한다.
func _test_training_scene(mgr: CareerManager) -> void:
	var prev: CareerManager = GameSession.career_mgr
	GameSession.career_mgr = mgr
	var orig_role: PlayerData.RoleType = mgr.state.player.role
	mgr.state.training_points = 0
	for role: PlayerData.RoleType in [PlayerData.RoleType.PITCHER, PlayerData.RoleType.BATTER]:
		mgr.state.player.role = role
		var tc: TrainingController = (load("res://scenes/ui/training_scene.tscn") as PackedScene).instantiate() as TrainingController
		add_child(tc)
		await get_tree().process_frame
		for place: String in ["FIELD", "GYM"]:
			for pair: Array in CareerManager.get_training_stats(mgr.state.player.is_pitcher(), place):
				var key: String = String(pair[1])
				mgr.state.stamina_energy = 100
				mgr.state.training_xp.clear()
				tc.show_stats(place)
				tc.start_training(key, String(pair[0]))
				if place == "GYM":
					tc._on_action_down()
					tc._on_action_down() # 두 번째 누름
				else:
					_assert_true(tc._bullpen != null and tc._bullpen.is_user_batting == not mgr.state.player.is_pitcher(), "%s 훈련은 경기 화면 그대로" % pair[0])
					_practice_throw(tc._bullpen)
				for _i: int in range(400):
					if tc.phase == TrainingController.Phase.IDLE:
						break
					tc._process(0.02)
				_assert_true(tc.phase == TrainingController.Phase.IDLE and mgr.state.training_xp.keys() == [key] and mgr.state.stamina_energy == 100 - CareerManager.TRAIN_REP_COST, "%s 훈련 1회 → 해당 능력치만 진행" % pair[0])
		if mgr.state.player.is_pitcher():
			tc.show_stats("FIELD")
			tc._show_drills("control", "제구")
			_assert_true(tc._cards.get_child_count() == 5, "불펜 5종 선택")
			for drill: int in range(5):
				mgr.state.stamina_energy = 100
				tc._start_drill(drill, "control", "제구")
				for pitch: int in range(5):
					if tc._zone.mitt.is_finite():
						tc._zone.set_pitch_target(tc._zone.mitt)
					_practice_throw(tc._bullpen, 0.8)
					_assert_true(tc.phase == TrainingController.Phase.SHOW_RESULT, "공이 미트에 닿으면 바로 채점")
					_assert_true(tc._bullpen.balls == 0 and tc._bullpen.strikes == 0 and tc._bullpen.outs == 0, "투구 훈련은 미션만 채점")
					if pitch < 4:
						tc._process(2.0)
				_assert_true(tc._attempts == 5 and mgr.state.stamina_energy == 100 - 5 * CareerManager.TRAIN_REP_COST, "불펜 %d는 5구만 소모" % drill)
				if drill < 2:
					_assert_true(tc._successes == 5 and tc._mission.text.contains("통과"), "미트와 코너에 정확히 던지면 성공")
					_assert_true(tc._mission.text.contains("보너스") and tc._result_lbl.text.contains("+"), "미션 보너스와 수치 표시")
				tc._process(2.0)
			_test_pitch_lessons(mgr, tc)
			tc.show_stats("GYM")
			tc.start_training("stamina", "체력")
		if tc._bullpen != null:
			tc._close_bullpen()
		_test_daily_training(mgr, tc)
		tc.show_stats("GYM")
		tc.start_training("stamina" if mgr.state.player.is_pitcher() else "power", "헬스")
		mgr.state.stamina_energy = 0
		tc._refresh_status()
		_assert_true(tc._action_btn.text == "마치기", "기력이 바닥나면 훈련장에서 쉬지 않고 마친다")
		tc._on_action_down()
		_assert_true(tc._tired_popup != null, "기력을 다 쓰면 쉬어야 한다는 창이 뜬다")
		mgr.state.stamina_energy = CareerManager.TRAIN_REP_COST
		tc._tired_popup.queue_free()
		tc._tired_popup = null
		_assert_true(not tc._is_exhausted(), "한 번 할 기력만 있으면 계속 훈련한다")
		tc.queue_free()
		await get_tree().process_frame
	mgr.state.player.role = orig_role
	GameSession.career_mgr = prev


## 오늘의 훈련: 몰아서 해도 나눠서 한 것과 똑같이 오르고, 보너스 도전은 걸어 둔 보너스만 바꾼다
func _test_daily_training(mgr: CareerManager, tc: TrainingController) -> void:
	var st := mgr.state
	var key := "control" if st.player.is_pitcher() else "contact"
	var card := {"stat": key, "label": "시험", "place": "FIELD", "drill": 1}
	var start: int = int(st.player.get(key))
	var results: Array[float] = []
	for plan: String in ["stop", "win", "miss", "leave"]:
		st.progress.erase("daily_training")
		st.player.set(key, 60)
		st.training_xp.clear()
		st.stamina_energy = 100
		var bundle := DailyTraining.bundle(mgr)
		tc._start_daily(card)
		for i: int in range(5):
			tc._finish_rep(0.8, true)
			if i < 4:
				tc._process(5.0)
		_assert_true(st.stamina_energy == 100 - bundle * 15 and DailyTraining.done(mgr), "오늘의 훈련 기력은 카드에 적힌 만큼")
		if plan == "leave":
			tc._close_bullpen()
		else:
			tc._process(5.0)
			_assert_true(tc._popup_layer != null, "5번이 끝나면 받을지 더 할지 묻는다")
			if plan != "stop":
				tc._close_daily_popup(false)
				tc._finish_rep(0.75 if plan == "win" else 0.5)
				tc._process(5.0)
			if plan != "miss":
				tc._stop_push()
			tc._close_daily_popup(true)
		_assert_true(tc._daily.is_empty() and tc._bullpen == null and tc.place == "" and tc._daily_btn.visible and tc._daily_btn.disabled, "오늘의 훈련이 끝나면 훈련 첫 화면으로")
		results.append((int(st.player.get(key)) - 60) * 100.0 + float(st.training_xp.get(key, 0.0)))
	# 같은 점수로 나눠서 한 훈련과 비교
	st.player.set(key, 60)
	st.training_xp.clear()
	st.stamina_energy = 100
	var growth := TrainingController.TECH_GROWTH * TrainingController.DRILL_GROWTH[1] if st.player.is_pitcher() else TrainingController.CAGE_GROWTH * TrainingController.BAT_DRILL_GROWTH[1]
	var sets := DailyTraining.bundle(mgr)
	for _i: int in range(sets * 5):
		mgr.train_rep(key, 0.8, "FIELD", growth)
	for _i: int in range(sets):
		mgr.training_mission_bonus(key, 5, growth)
	var plain := (int(st.player.get(key)) - 60) * 100.0 + float(st.training_xp.get(key, 0.0))
	_assert_true(absf(results[0] - plain) < 0.01, "몰아서 해도 오르는 양은 같다 (%.2f / %.2f)" % [results[0], plain])
	_assert_true(results[1] > results[0] and results[2] < results[0] and absf(results[3] - results[0]) < 0.01, "도전 성공은 더, 실패는 덜, 도중에 나가면 그대로 받는다")
	st.player.set(key, start)
	st.progress.erase("daily_training")


## 구종 배우기: 동료 일정 → 미션 → 낮은 가치로 습득 → 동료 가치까지 성장, 동시 학습 시 성장 분산
func _test_pitch_lessons(mgr: CareerManager, tc: TrainingController) -> void:
	var st: CareerState = mgr.state
	var cat: PitchTypeData.PitchCategory = PitchTypeData.PitchCategory.SLIDER
	st.player.pitch_repertoire = [
		PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, 60),
		PitchTypeData.create_preset(PitchTypeData.PitchCategory.CURVEBALL, 55),
	]
	st.pitch_lessons.clear()
	var star: PlayerData = PlayerData.create_sample_pitcher("에이스 동료") # 슬라이더 86
	star.player_id = "MENTOR_STAR"
	star.team_id = st.player.team_id
	st.league.players[star.player_id] = star
	var free_days: int = 0
	for d: int in range(PitchLessons.MENTOR_CYCLE_DAYS):
		st.league.current_day += 1
		free_days += 1 if PitchLessons.days_until_free(st, star) == 0 else 0
	_assert_true(free_days == 1, "동료는 정해진 주기에만 시간이 난다")
	while PitchLessons.days_until_free(st, star) != 0:
		st.league.current_day += 1

	tc.show_mentors(cat)
	for i in tc._candidates.size():
		if tc._candidates[tc._index] == star:
			break
		tc._browse_player(1)
	_assert_true(tc._name_label.text.contains("에이스 동료") and tc._details.text.contains("S 86") and not tc._choose.disabled, "가르쳐 줄 동료와 구종 가치 표시")
	tc._choose_player()
	_assert_true(tc._xp_lbl.text.ends_with("미션 성공하면 습득") and tc._xp_bar.visible, "막대에 글로 진행 상황 표시")
	var other: PlayerData = PlayerData.create_sample_pitcher("다른 동료")
	other.player_id = "MENTOR_OTHER"
	other.team_id = st.player.team_id
	st.league.players[other.player_id] = other
	tc.start_lesson(other)
	_assert_true(tc._mentor == star, "한 번 정한 동료를 바꿀 수 없다")
	tc.show_mentors(cat)
	_assert_true(tc._candidates == [star] and tc._name_label.text.contains("에이스 동료"), "배우는 동안은 그 동료만 나온다")
	star.team_id = "OUT"
	PitchLessons.drop_ended_lessons(st)
	_assert_true(not PitchLessons.is_learning(st, cat), "동료가 팀을 떠나면 다른 동료를 고를 수 있다")
	star.team_id = st.player.team_id
	st.league.players.erase(other.player_id)
	tc.start_lesson(star)
	tc._zone.mitt = Vector2(0.3, 0.2)
	tc._release_acc = 0.95
	_assert_true(tc._score_pitch(Vector2(0.35, 0.2), true)[1] and not tc._score_pitch(Vector2(0.9, 0.9), true)[1], "미트에 정확히 던지면 언제나 성공")
	_assert_true(roundi(tc._rival.overall()) == 86 and tc._bullpen.current_batter == tc._rival and tc._bullpen.current_pitcher.pitch_repertoire.size() == 1, "슬라이더 86 습득 훈련의 상대 타자 종합 86, 배우는 구종만 던진다")
	for _i: int in range(5):
		tc._finish_rep(0.5)
	_assert_true(PitchLessons.own_grade(st, cat) == 0, "S등급 동료의 미션에 실패하면 습득하지 못함")
	st.stamina_energy = 100
	for _i2: int in range(4):
		tc._finish_rep(1.0)
	_assert_true(PitchLessons.own_grade(st, cat) == PitchLessons.START_GRADE and st.stamina_energy == 100 - CareerManager.TRAIN_REP_COST * 4, "미션 성공 시 매우 낮은 가치로 구종 습득")

	var solo: float = PitchLessons.gain_per_success(st, 86)
	_assert_true(PitchLessons.gain_per_success(st, 55) > solo, "높은 등급일수록 성장이 느림")
	PitchLessons.start_lesson(st, PitchTypeData.PitchCategory.CHANGEUP, star)
	_assert_true(is_equal_approx(PitchLessons.gain_per_success(st, 86), solo * 0.5), "두 구종을 함께 배우면 성장량이 절반")
	PitchLessons.stop_lesson(st, PitchTypeData.PitchCategory.CHANGEUP)

	st.faced_pitchers["SCOUTED"] = 7
	var saved: CareerState = SaveManager._deserialize_career(JSON.parse_string(JSON.stringify(SaveManager._serialize_career(st))) as Dictionary)
	_assert_true(PitchLessons.own_grade(saved, cat) == PitchLessons.START_GRADE and PitchLessons.is_learning(saved, cat), "배우는 중인 구종 저장 보존")
	_assert_true(int(saved.faced_pitchers.get("SCOUTED", 0)) == 7, "상대한 투수 타석 수 저장 보존")

	st.pitch_lessons[str(int(cat))]["xp"] = 0.0
	PitchLessons.finish_session(st, cat, star, false, 0.6)
	var part: float = st.pitch_lessons[str(int(cat))]["xp"]
	PitchLessons.finish_session(st, cat, star, true, 0.9)
	_assert_true(part > 0.0 and part < 0.3 * solo and PitchLessons.own_grade(st, cat) + float(st.pitch_lessons[str(int(cat))]["xp"]) - PitchLessons.START_GRADE > solo, "잘 던지면 더 오르고 실패해도 조금은 오른다")
	var sessions: int = 0
	while PitchLessons.is_learning(st, cat) and sessions < 500:
		PitchLessons.finish_session(st, cat, star, true)
		sessions += 1
	_assert_true(PitchLessons.own_grade(st, cat) == 86 and sessions > 40, "많은 훈련 끝에 동료의 구종 가치까지만 성장 (%d회)" % sessions)
	var learned := PitchLessons.find_pitch(st.player, cat)
	var energy_before := st.stamina_energy
	st.stamina_energy = 100
	var prior := learned.grade
	for i in 12:
		PitchLessons.research_pitch(st, learned, 1.0)
	_assert_true(learned.grade > prior and st.stamina_energy == 64 and PitchLessons.research_record(st, cat).get("surpassed", false), "전수 후 개인 연구로 한계 돌파, 투구당 기력 3")
	st.stamina_energy = energy_before
	st.league.players.erase(star.player_id)
	tc.phase = TrainingController.Phase.IDLE


## 훈련 경기 화면에서 공 하나: 투수면 내가 던지고, 타자면 상대가 던진 공을 지켜본다
func _practice_throw(game: Match3DController, progress: float = 0.7) -> void:
	if game.is_user_batting:
		game._choose_ai_pitch()
		game._enter_windup()
	else:
		game.hud._pitch_buttons[0].button_down.emit()
		game.hud.pitch_release_gauge._progress = progress
		game.hud._pitch_buttons[0].button_down.emit()
	game._release_active_pitch()
	game._ai_batter_will_swing = false
	game._process_pitch_in_flight(3.0)
	game._return_to_ready()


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


## 아이콘을 글자 위에 얹은 뒤에도 버튼이 화면 밖으로 나가지 않는다
func _test_buttons_fit_screen() -> void:
	var gm: Control = load("res://scenes/ui/gm_dashboard_scene.tscn").instantiate()
	add_child(gm)
	for tab: int in range(gm._tabs.get_tab_count()):
		gm._tabs.current_tab = tab
		for i: int in range(3):
			await get_tree().process_frame
		var screen: Rect2 = gm.get_viewport_rect().grow(1.0)
		for b: Button in gm.find_children("*", "Button", true, false):
			if b.is_visible_in_tree():
				_assert_true(screen.encloses(b.get_global_rect()), "버튼이 화면 안에 있다: %s (탭 %d)" % [b.text, tab])
	gm.queue_free()
	await get_tree().process_frame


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
	_assert_true(not (mc.field_tracker._fielder_nodes["C"]["root"] as Node3D).visible, "대결 시점에서는 수비 토큰·이름표 숨김")
	mc.camera_rig.set_camera_mode(MatchCameraRig.CameraMode.BATTER_VIEW, 0.0)
	mc._process(0.0)
	_assert_true(not mc.umpire_slot.visible and not mc.catcher_slot.visible, "타격 시점에서 주심·포수가 시야를 가리지 않음")
	var away: GameSimulator.TeamGameState = mc._match_sim._away
	var home: GameSimulator.TeamGameState = mc._match_sim._home

	# 타격: 존을 누르면 그 위치로 조준해 즉시 스윙
	mc.is_user_batting = true
	mc.hud.set_batting_mode(true)
	mc.hud.select_swing_mode("POWER")
	await get_tree().process_frame
	mc._release_active_pitch()
	var aim: Vector2 = Vector2(0.5, -0.4)
	var zone: StrikeZoneWidget = mc.hud.strike_zone_widget
	var tap: InputEventScreenTouch = InputEventScreenTouch.new()
	tap.pressed = true
	tap.position = zone.get_global_transform_with_canvas() * zone.norm_to_local(aim)
	get_viewport().push_input(tap, true)
	tap.pressed = false
	get_viewport().push_input(tap, true)
	_assert_true(mc._swing_already_attempted and zone.pci_norm.distance_to(aim) < 0.02, "누른 위치로 스윙 (조준 %s)" % zone.pci_norm)
	# 존 밖 빈 화면을 눌러도 스윙하고, 공이 오기 전에 누르면 빈 스윙을 한다
	for corner: Vector2 in [Vector2(330, 420), Vector2(930, 330)]:
		mc.strikes = 0
		mc.state = Match3DController.MatchState.READY
		mc._swing_already_attempted = false
		tap.position = corner
		tap.pressed = true
		get_viewport().push_input(tap, true)
		tap.pressed = false
		get_viewport().push_input(tap, true)
		_assert_true(mc.state == Match3DController.MatchState.READY and mc.batter_slot._swinging, "공이 오기 전 빈 화면 %s 눌러도 스윙 동작" % corner)
		mc._process(Match3DController.AUTO_PITCH_SEC + 0.1)
		_assert_true(mc.state == Match3DController.MatchState.WINDUP, "가만히 있어도 투수가 던진다")
		mc._release_active_pitch()
		tap.pressed = true
		get_viewport().push_input(tap, true)
		tap.pressed = false
		get_viewport().push_input(tap, true)
		_assert_true(mc._swing_already_attempted, "빈 화면 %s 눌러도 스윙" % corner)
	mc.state = Match3DController.MatchState.READY
	mc._enter_windup()
	mc._release_active_pitch()
	mc.hud.select_swing_mode("CONTACT")
	_assert_true(mc._swing_already_attempted, "공이 올 때 컨택 버튼을 눌러도 스윙")
	mc.strikes = 0
	mc._enter_windup()
	mc._release_active_pitch()
	mc._active_pitch_info.is_strike = false
	mc._process_pitch_in_flight(mc._active_pitch_info.flight_time_sec + 0.19)
	_assert_true(mc._in_mitt and mc.state == Match3DController.MatchState.PITCH_IN_FLIGHT, "포구 뒤에도 스윙 입력 대기")
	mc.hud.select_swing_mode("CONTACT")
	_assert_true(mc.strikes == 1 and mc._swing_already_attempted, "포구 후 볼에 휘두르면 헛스윙 스트라이크")
	# 주자는 자기 주력대로 뛴다
	var run_sec: float = mc.field_tracker.animate_runners_advance([[1, 3], [0, 1]], [4.5, 3.6, 3.6, 3.6])
	_assert_true(mc.field_tracker.is_running(), "달리는 동안에는 배속을 걸지 않는다")
	_assert_true(is_equal_approx(run_sec, 7.2), "두 루를 가는 시간은 주력에서 나온다 (%.1f초)" % run_sec)
	mc.field_tracker.finish_runners()
	# 홈런 세리머니는 화면을 누르면 바로 넘어간다
	var view: MatchCameraRig.CameraMode = mc.camera_rig.current_mode
	var held: Match3DController.MatchState = mc.state
	mc._start_ceremony(mc.current_batter)
	_assert_true(mc._ceremony != null and mc._ceremony._mates.size() == 3, "홈런 세리머니 시작")
	mc._ceremony._time = 1.0
	var skip := InputEventScreenTouch.new()
	skip.pressed = true
	mc._ceremony._input(skip)
	_assert_true(mc._ceremony == null and mc.hud.base_diamond_widget.visible, "터치하면 세리머니를 건너뛴다")
	mc.camera_rig.set_camera_mode(view, 0.0)
	mc.state = held
	mc._live_paths.clear()
	mc.strikes = 0
	mc.state = Match3DController.MatchState.READY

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
	# 주자는 다음 공에 뛰고, 공이 포수에게 간 뒤 송구와 경주한다
	for _w: int in range(60):
		await get_tree().create_timer(0.25).timeout
		if mc.state == Match3DController.MatchState.READY and mc._steal_from == 0 and mc._base_race.is_empty():
			break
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
		var rbi_sum := 0
		var allowed: int = 0
		var bf_sum: int = 0
		var outs_sum: int = 0
		for p: PlayerData in _all_team_players(lg, st.team_id):
			r_sum += lg.get_batting_line(p.player_id).r
			pa_sum += lg.get_batting_line(p.player_id).pa
			rbi_sum += lg.get_batting_line(p.player_id).rbi
		for p: PlayerData in _all_team_players(lg, opp.team_id):
			var pl: PitchingLine = lg.get_pitching_line(p.player_id)
			allowed += pl.r
			bf_sum += pl.bf
			outs_sum += pl.outs
			wins += pl.w
			losses += pl.l
		var line_sum: int = 0
		var chart_pa := 0
		var chart_rbi := 0
		for player: Dictionary in mc._match_sim.batting_chart[st.team_id].values():
			for results: Array in player.results.values():
				chart_pa += results.size()
				for pa: Dictionary in results:
					chart_rbi += int(pa.rbi)
		_assert_true(chart_rbi == rbi_sum, "%s 상세 기록 타점 합계 %d / %d" % [st.team_id, chart_rbi, rbi_sum])
		var total_bf := 0
		var total_r := 0
		var total_h := 0
		for app: Dictionary in opp.appearances:
			total_bf += int(app.bf)
			total_r += int(app.r)
			total_h += int(app.h)
		_assert_true(total_bf == pa_sum and total_r == st.runs and total_h == st.hits, "%s 투수별 상대 타자·실점·피안타 합계" % opp.team_id)
		_assert_true(chart_pa == pa_sum, "%s 상세 기록 타석 합계 %d / %d" % [st.team_id, chart_pa, pa_sum])
		for r: int in st.line_score:
			line_sum += r
		_assert_true(r_sum == st.runs and allowed == st.runs and line_sum == st.runs, "%s 득점 합계 일치 (팀 %d / 타자 %d / 투수 %d / 이닝 %d)" % [st.team_id, st.runs, r_sum, allowed, line_sum])
		_assert_true(pa_sum == bf_sum and pa_sum >= 24, "%s 타석 수 == 상대 투수 타자 수 (%d / %d)" % [st.team_id, pa_sum, bf_sum])
		_assert_true(outs_sum >= 24, "%s 상대 투수진 아웃카운트 8이닝 이상 기록 (%d)" % [st.team_id, outs_sum])
	var expected: int = 0 if mc.away_runs == mc.home_runs else 1
	_assert_true(wins == expected and losses == expected, "승패 투수 각 %d명 기록 (승 %d / 패 %d)" % [expected, wins, losses])
	mc.queue_free()
	await get_tree().process_frame

	await _test_career_real_match(match_scene)



## 커리어 실제 경기: 로테이션 등판 → 이어하기 → 자동 진행 → 기록이 한 번만 반영되는지
func _test_career_real_match(match_scene: PackedScene) -> void:
	GameSession.autosave_enabled = true
	GameSession.auto_slot = "test_auto"
	for kind: Array in [["SP", true, true], ["SP", true, false], ["RP", true, true], ["CF", false, true], ["CF", false, false]]:
		var label: String = "%s %s" % [kind[0], "1군" if bool(kind[2]) else "2군"]
		var mgr: CareerManager = CareerManager.new(7070)
		GameSession.career_mgr = mgr
		mgr.create_player_and_draft("테스트", bool(kind[1]), String(kind[0]), "POWER", 7071)
		mgr.state.draft_round = 3
		mgr.state.draft_team_id = mgr.state.league.teams[2].team_id
		mgr.accept_draft_offer()
		mgr.state.match_speed = 1
		var me: PlayerData = mgr.state.player
		if bool(kind[2]):
			me.roster_status = PlayerData.RosterStatus.FIRST_TEAM
		var tries: int = 0
		while not bool(mgr.get_today_match()["ok"]) and tries < 30:
			mgr.advance_pro_days(1)
			tries += 1
		_assert_true(bool(mgr.get_today_match()["ok"]), "%s 출전할 경기 확보 (%d일 뒤)" % [label, tries])
		var day: int = mgr.state.league.current_day
		var total_before: int = mgr.state.league.get_pitching_line(me.player_id).g + mgr.state.league.get_batting_line(me.player_id).g

		GameSession.active_game_dict = mgr.get_today_match()["game"]
		GameSession.is_career_3d_mode = true
		var mc: Match3DController = match_scene.instantiate() as Match3DController
		add_child(mc)
		await get_tree().process_frame
		_assert_true((mc.current_pitcher if me.is_pitcher() else mc.current_batter) == me and not mc._spectating, "%s 내 차례에서 시작 (%d회)" % [label, mc.inning])
		if not me.is_pitcher():
			# 타구 장면이 끝난 뒤 다음 타석의 선수 모습이 화면에 반영된다
			mc.state = Match3DController.MatchState.BALL_IN_PLAY_TRACKING
			mc.batter_slot.jersey_number = -1
			mc._sync_gm_half_inning_matchup()
			_assert_true(mc.batter_slot.jersey_number == -1, "%s 타구 장면 중에는 타자를 바꾸지 않음" % label)
			mc._return_to_ready()
			_assert_true(mc.batter_slot.jersey_number != -1, "%s 타구 장면 뒤 타자 교체 반영" % label)
		mc._add_ball("")
		mc._return_to_ready()
		var expect: String = JSON.stringify(mc._snapshot_now())
		mc.queue_free()
		await get_tree().process_frame

		# 앱이 꺼진 상황: 메모리를 버리고 파일에서 이어하기
		GameSession.live_match = false
		GameSession.career_mgr = null
		_assert_true(GameSession.load_autosave("career") and not GameSession.load_match().is_empty(), "%s 꺼진 뒤 이어할 경기 확인" % label)
		mgr = GameSession.career_mgr
		me = mgr.state.player
		GameSession.active_game_dict = mgr.get_today_match()["game"]
		mc = match_scene.instantiate() as Match3DController
		add_child(mc)
		await get_tree().process_frame
		_assert_true(mc.balls == 1 and JSON.parse_string(JSON.stringify(mc._snapshot_now())) == JSON.parse_string(expect), "%s 볼카운트·점수·투수·기록 그대로 이어하기" % label)

		if kind[0] == "SP" and bool(kind[2]):
			_test_pitcher_controls(mc, mgr)
		var game: Dictionary = mc._game
		mc._on_skip_rest_requested()
		var st: CareerState = mgr.state
		_assert_true(mc._match_finished and st.league.current_day == day and st.match_token == 0 and GameSession.load_match().is_empty(), "%s 경기가 끝나도 그날에 머물고, 경기 저장 정리" % label)
		_assert_true(not bool(mgr.get_today_match()["ok"]), "%s 같은 날 다시 출전할 수 없음" % label)
		if not bool(kind[2]):
			_assert_true(not bool(game["played"]), "%s 1군 경기는 다음 날을 누를 때까지 남아 있음" % label)
			mgr.advance_pro_days(1)
			_assert_true(st.league.current_day == day + 1, "%s 다음 날을 누르면 하루 진행" % label)
		var g_now: int = st.league.get_pitching_line(me.player_id).g + st.league.get_batting_line(me.player_id).g
		_assert_true(bool(game["played"]) and g_now == total_before + (1 if bool(kind[2]) else 0), "%s 출전 기록은 정확히 %d경기만 반영" % [label, g_now - total_before])
		if bool(kind[2]):
			_assert_true(int(game["home_runs"]) == mc.home_runs and int(game["away_runs"]) == mc.away_runs, "%s 내 경기 결과가 실제 시즌 결과" % label)
		mc.queue_free()
		await get_tree().process_frame
	var sm: SaveManager = SaveManager.new()
	sm.delete_slot("test_auto_career")
	sm.delete_slot("test_auto_gm")
	GameSession.auto_slot = "auto"
	GameSession.autosave_enabled = false
	GameSession.is_career_3d_mode = false
	GameSession.active_game_dict = {}


func _test_pitcher_controls(mc: Match3DController, mgr: CareerManager) -> void:
	# 관전: 우리 공격은 AI끼리 진행되고 배속이 걸린다
	mgr.state.match_speed = 4
	mc._on_speed_pressed()
	_assert_true(mgr.state.match_speed == 1, "4배속 다음은 1배속")
	mgr.state.match_speed = 4
	var was: Array = [mc.state, mc._spectating]
	mc._spectating = true
	mc.state = Match3DController.MatchState.PITCH_IN_FLIGHT
	mc._update_time_scale()
	_assert_true(Engine.time_scale == 4.0, "관전 중 투구는 4배속")
	mc.state = Match3DController.MatchState.BALL_IN_PLAY_TRACKING
	mc._update_time_scale()
	_assert_true(Engine.time_scale == 1.0, "주자가 뛰는 동안은 배속 없이 주력대로")
	mc.state = was[0]
	mc._spectating = was[1]
	var half: bool = mc.is_top_inning
	_strike_out_side(mc)
	mc._return_to_ready()
	_assert_true(mc._spectating and mc.is_top_inning != half, "내 이닝이 끝나면 우리 팀 공격 관전")
	_assert_true(mc.hud.menu_open(), "이닝이 바뀌면 교대 화면")
	mc._process(7.0)
	_assert_true(not mc.hud.menu_open(), "교대 화면은 그냥 두면 알아서 이어간다")
	var first: PlayerData = mc.current_batter
	var elapsed: int = 0
	while mc._spectating and mc.current_batter == first and elapsed < 4000:
		# 프레임을 직접 진행할 때는 엔진이 처리하는 송구도 함께 진행한다.
		if mc.field_tracker.throw_in_progress():
			mc.field_tracker._throw_tween.custom_step(0.05)
		mc._process(0.05)
		elapsed += 1
	_assert_true(mc.current_batter != first, "관전 중 AI 타자가 스스로 타석을 끝냄")
	if mc._spectating:
		_assert_true(mc.hud._watch.visible and mc.hud._skip_attack.visible, "공격 관전 배지와 스킵 버튼")
		mc.hud._skip_attack.pressed.emit()
	_assert_true(not mc._spectating and mc.current_pitcher == mgr.state.player and Engine.time_scale >= 1.0, "이번 이닝만 자동 후 다시 내 투구")
	# 존을 끌어 고른 쪽과 공이 실제로 가는 쪽이 화면에서 같아야 한다
	mc.camera_rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
	var zone: StrikeZoneWidget = mc.hud.strike_zone_widget
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = Vector2(-90, 120)
	zone._gui_input(touch)
	var drag: InputEventScreenDrag = InputEventScreenDrag.new()
	var expected: Vector2 = zone._get_zone_rect().get_center() + Vector2(40.0, 30.0)
	drag.position = touch.position + expected - zone.norm_to_local(zone.pitch_target_norm)
	zone._gui_input(drag)
	touch.pressed = false
	zone._gui_input(touch)
	var aimed: Vector3 = mc.camera_rig.camera.global_transform.affine_inverse() * PitchAndBatPhysics.zone_norm_to_world(mc.user_pitch_target_norm, 0.0)
	var middle: Vector3 = mc.camera_rig.camera.global_transform.affine_inverse() * PitchAndBatPhysics.zone_norm_to_world(Vector2.ZERO, 0.0)
	_assert_true(aimed.x > middle.x and aimed.y < middle.y, "오른쪽 아래로 끌면 공도 오른쪽 아래로 간다")
	_assert_true(zone.norm_to_local(zone.pitch_target_norm).distance_to(expected) < 0.5, "존 밖에서 끈 거리만큼 조준 표시가 움직인다")
	# 한 번 누르면 게이지가 돌고, 다시 누르면 그 자리에 뜬 구속 그대로 던진다
	var speeds: Array[float] = []
	for stop_at: float in [0.2, 0.8, 1.0]:
		mc.state = Match3DController.MatchState.READY
		mc._sync_context_actions()
		mc.hud._pitch_buttons[0].button_down.emit()
		_assert_true(mc.hud.pitch_release_gauge.is_charging() and mc.state == Match3DController.MatchState.READY, "첫 번째 누름은 게이지만 움직인다")
		mc.hud.pitch_release_gauge._progress = stop_at
		mc.hud._pitch_buttons[0].button_down.emit()
		_assert_true(mc.state == Match3DController.MatchState.WINDUP and mc.hud._pitch_buttons[0].disabled, "두 번째 누름에 투구 시작, 버튼 잠금")
		mc._release_active_pitch()
		var shown: float = mc.hud.pitch_release_gauge._display_speed_kmh + PitchAndBatPhysics.power_velocity_offset(stop_at)
		speeds.append(float(mc._active_pitch_info["speed_kmh"]))
		_assert_true(absf(speeds[-1] - shown) < 1.5, "게이지 구속 %.0f = 실제 구속 %.0f" % [shown, speeds[-1]])
	_assert_true(speeds[0] < speeds[1] and speeds[1] < speeds[2], "세게 멈출수록 빠르다 %s" % [speeds])
	mc.state = Match3DController.MatchState.READY
	mc._reset_count()
	mc._return_to_ready()
	_assert_true(zone.pitch_target_norm == Vector2.ZERO and zone.pci_norm == Vector2.ZERO, "던지고 나면 조준과 타격 원이 가운데로 돌아온다")
	var inning: int = mc.inning
	mc._toggle_crisis_only()
	_assert_true(mc._match_finished or mc.bases[1] or mc.bases[2] or mc.inning >= 7, "위기에만 던지기: %d회 → %d회 득점권에서 멈춤" % [inning, mc.inning])
	mc._crisis_only = false
	if not mc._match_finished and mc._on_my_mound():
		# 체력 25%에서 한 번만 계속 던질지 묻는다
		var used: int = mc._match_sim._def.pitch_count
		mc._match_sim._def.pitch_count = ceili(mc._match_sim._def.starter_limit * 0.8 - mc._match_sim._def.extra_effort)
		mc._reset_count()
		mc._return_to_ready()
		_assert_true(mc._asked_tired and mc.hud._menu_layer != null and get_tree().paused, "체력 25%에서 더 던질지 묻는다")
		get_tree().paused = false
		mc.hud._menu_layer.queue_free()
		mc.hud._menu_layer = null
		mc._return_to_ready()
		_assert_true(mc.hud._menu_layer == null, "한 번만 묻는다")
		mc._match_sim._def.pitch_count = used
	if not mc._match_finished and mc._on_my_mound():
		# 강판은 한 번 더 묻고, 내려가면 불펜 투수가 볼카운트를 이어 던진다
		mc._reset_count()
		mc.balls = 2
		mc.strikes = 1
		mc._confirm_leave_mound()
		_assert_true(mc.hud._menu_layer != null and mc._on_my_mound(), "강판 버튼은 한 번 더 묻는다")
		get_tree().paused = false
		mc.hud.close_menu()
		mc._leave_mound()
		_assert_true(mc.current_pitcher != mgr.state.player and mc.balls == 2 and mc.strikes == 1 and mc._spectating and not mc._match_finished, "볼카운트 2-1을 불펜 투수가 이어 던진다")
		mc._reset_count()
		mc._return_to_ready()
		_assert_true(mc._match_finished, "그 타석이 끝나면 남은 경기는 자동")
	if not mc._match_finished:
		# 체력이 다하면 감독이 교체하고 경기는 끝까지 자동 진행
		mc._match_sim._def.pitch_count = mc._match_sim._def.starter_limit
		mc._reset_count()
		mc._return_to_ready()
		_assert_true(mc._match_finished and mc._user_team().pitcher != mgr.state.player, "한계 투구수에서 교체 후 경기 마무리")
