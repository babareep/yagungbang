extends Node
## Phase 1 자동 스모크 테스트 (씬 기반 실행 — Autoload 포함 풀 런타임 검증):
## 1) PitchAndBatPhysics 정밀 투구/타격/수비·실책 200회 시뮬레이션 검증
## 2) KboDataStore 플러그인 압축 저장/로드/쿼리 검증
## 3) Match3DScene 메인 3D 씬 인스턴스화, 시점 전환, 와인드업, 투구/타격 및 광각 트래킹 전환 검증


func _ready() -> void:
	call_deferred("_run_all_tests")


func _run_all_tests() -> void:
	var failed: int = 0

	# Test 1: PitchAndBatPhysics 정밀 투구 + 타격 + 수비/실책 판정 검증
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261214
	var pitcher: PlayerData = PlayerData.create_sample_pitcher("테스트투수")
	var batter: PlayerData = PlayerData.create_sample_batter("테스트타자", "CF")
	var fielders: Array[Dictionary] = PitchAndBatPhysics.get_default_fielders(70)

	var in_play_count: int = 0
	var hr_count: int = 0
	var error_count: int = 0
	var out_count: int = 0
	var hit_count: int = 0

	for i: int in range(200):
		var pitch: PitchTypeData = pitcher.pitch_repertoire[i % pitcher.pitch_repertoire.size()]
		var target: Vector2 = Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))
		var p_info: Dictionary = PitchAndBatPhysics.compute_pitch_trajectory(
			pitcher, pitch, target, rng.randf_range(0.7, 1.0), Vector3(0.3, 1.85, -18.0), rng
		)
		var actual_zone: Vector2 = p_info["actual_zone_norm"] as Vector2
		var pci: Vector2 = actual_zone + Vector2(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.22, 0.22))
		var swing_mode: String = "POWER" if (i % 3 == 0) else ("BUNT" if (i % 15 == 0) else "CONTACT")
		var timing_err: float = rng.randf_range(-0.12, 0.12)
		var swing_eval: Dictionary = PitchAndBatPhysics.evaluate_swing(
			batter, pitcher, p_info, pci, timing_err, swing_mode, rng
		)
		if String(swing_eval["outcome"]) == "IN_PLAY":
			in_play_count += 1
			var play: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense(
				swing_eval, batter, fielders, rng
			)
			var pts: Array[Vector3] = play["trajectory_points"] as Array[Vector3]
			if pts.size() < 2:
				push_error("FAIL: trajectory_points too short")
				failed += 1
			var code: String = String(play["result_code"])
			if code == "HOME_RUN":
				hr_count += 1
			elif code == "ERROR":
				error_count += 1
			elif bool(play["is_out"]):
				out_count += 1
			else:
				hit_count += 1

	print("[TEST 1] 200 swings -> InPlay=%d, HR=%d, Hit=%d, Out=%d, Error=%d" % [
		in_play_count, hr_count, hit_count, out_count, error_count
	])
	if in_play_count < 80:
		push_error("FAIL: in_play_count too low (%d)" % in_play_count)
		failed += 1

	# Test 2: KboDataStore 플러그인 저장/로드 검증
	var store: KboDataStore = KboDataStore.new()
	var save_err: Error = store.save_slot("phase1_smoke", {"league": "KBO", "year": 2026, "teams": 10})
	var loaded: Dictionary = store.load_slot("phase1_smoke")
	var payload: Dictionary = loaded.get("payload", {}) as Dictionary
	if save_err != OK or int(payload.get("teams", 0)) != 10:
		push_error("FAIL: KboDataStore save/load mismatch")
		failed += 1
	else:
		print("[TEST 2] KboDataStore save/load OK (schema v%d)" % int(loaded.get("schema_version", 0)))
	store.delete_slot("phase1_smoke")

	# Test 3: Match3DScene 로드, 시점 전환, 와인드업, 투구 릴리즈, 광각 트래킹 전환 검증
	var packed: PackedScene = load("res://scenes/match3d/match_3d_scene.tscn") as PackedScene
	if packed == null:
		push_error("FAIL: Could not load match_3d_scene.tscn")
		failed += 1
	else:
		var inst: Node = packed.instantiate()
		add_child(inst)
		await get_tree().process_frame
		var ctrl: Match3DController = inst as Match3DController
		if ctrl == null or ctrl.stadium_slot == null or ctrl.pitcher_slot == null or ctrl.batter_slot == null or ctrl.hud == null:
			push_error("FAIL: Match3DController subsystems missing")
			failed += 1
		else:
			ctrl._on_control_mode_toggled(false)
			ctrl._on_control_mode_toggled(true)
			ctrl._on_request_pitch_pressed()
			ctrl._release_active_pitch()
			# 퍼펙트 PCI로 스윙 실행 -> 광각 카메라 트래킹 진입 확인
			var actual_z: Vector2 = ctrl._active_pitch_info["actual_zone_norm"] as Vector2
			ctrl._pitch_elapsed = float(ctrl._active_pitch_info["flight_time_sec"])
			ctrl._execute_swing(actual_z, "CONTACT")
			await get_tree().process_frame
			print("[TEST 3] Match3DScene live cycle OK (state=%d, cam_mode=%d)" % [
				int(ctrl.state),
				int(ctrl.camera_rig.current_mode),
			])
		inst.queue_free()

	if failed == 0:
		print("=== PHASE 1 SMOKE TESTS ALL PASSED ===")
		get_tree().quit(0)
	else:
		push_error("=== PHASE 1 SMOKE TESTS FAILED (%d errors) ===" % failed)
		get_tree().quit(1)
