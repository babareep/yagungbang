class_name Match3DController
extends Node3D
## 3D 투수 vs 타자 대결 인게임 메인 컨트롤러.
## 모바일 정밀 타격(PCI + 3종 스윙) / 정밀 투구(구종 + 코스 + 릴리즈) +
## 타격 후 광각 카메라 전환 + 공 마커 트래킹 + 9인 야수 수비/실책 판정을 통합 제어한다.

enum MatchState {
	READY,
	WINDUP,
	PITCH_IN_FLIGHT,
	BALL_IN_PLAY_TRACKING,
	PLAY_RESULT_HOLD,
}

const STADIUM_SLOT_SCENE: PackedScene = preload("res://scenes/visual_slots/stadium_visual_slot.tscn")
const CHARACTER_SLOT_SCENE: PackedScene = preload("res://scenes/visual_slots/character_visual_slot.tscn")

# 커리어 3D 출전 1회당 한도 (도달 시 출전 자동 종료)
const CAREER_BATTER_PA_LIMIT: int = 4
const CAREER_STARTER_OUTS_LIMIT: int = 15
const CAREER_RELIEVER_OUTS_LIMIT: int = 3

var stadium_slot: StadiumVisualSlot = null
var pitcher_slot: CharacterVisualSlot = null
var batter_slot: CharacterVisualSlot = null
var catcher_slot: CharacterVisualSlot = null
var umpire_slot: CharacterVisualSlot = null
var camera_rig: MatchCameraRig = null
var field_tracker: FieldTracker3D = null
var hud: MobileHudOverlay = null

var current_pitcher: PlayerData = null
var current_batter: PlayerData = null
var fielders_data: Array[Dictionary] = []

var state: MatchState = MatchState.READY
var is_user_batting: bool = true
var selected_pitch_index: int = 0
var user_pitch_target_norm: Vector2 = Vector2(0.45, -0.55)

# 경기 상황
var away_runs: int = 0
var home_runs: int = 0
var inning: int = 1
var is_top_inning: bool = true
var balls: int = 0
var strikes: int = 0
var outs: int = 0
var bases: Array[bool] = [false, false, false]
var _runners: Array = [null, null, null] # GM 풀 매치의 루별 주자 (GameSimulator 주자 Dictionary 또는 null)

# 진행 중인 투구 / 타구 런타임 상태
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _active_pitch_info: Dictionary = {}
var _active_batted_info: Dictionary = {}
var _active_play_result: Dictionary = {}
var _state_timer: float = 0.0
var _pitch_elapsed: float = 0.0
var _swing_already_attempted: bool = false
var _ai_batter_decided: bool = false
var _ai_batter_will_swing: bool = false
var _ai_batter_swing_time: float = 0.0
var _track_elapsed: float = 0.0
var _track_total_time: float = 1.0
var _pending_pitch_release_acc: float = 0.85
var _career_session_stats: Dictionary = {"pa": 0, "h": 0, "hr": 0, "bb": 0, "so": 0, "rbi": 0, "r": 0, "outs": 0, "er": 0}

# GM 9이닝(연장 11회) 풀 매치 및 정규시즌 확정 연동 상태
var _is_gm_full_match: bool = false
var _match_finished: bool = false
var _away_team_id: String = ""
var _home_team_id: String = ""
var _away_short: String = "원정"
var _home_short: String = "홈"
var _user_is_home: bool = true
var _match_sim: GameSimulator = null # 라인업·투수·기록의 단일 원본 (고속 시뮬레이션과 동일 로직)
var _user_bench: Array[PlayerData] = []
var _infield_in_active: bool = false
var _bullpen_dialog: AcceptDialog = null
var _bullpen_list: ItemList = null
var _bullpen_choices: Array[PlayerData] = []
var _sub_dialog: AcceptDialog = null
var _sub_list: ItemList = null
var _sub_choices: Array[PlayerData] = []
var _sub_mode: String = "PH"
var _exit_dialog: ConfirmationDialog = null


func _ready() -> void:
	_rng.randomize()
	_setup_environment()
	_setup_visual_slots()
	_setup_subsystems()
	_setup_sample_matchup()
	_sync_all_hud()


func _setup_environment() -> void:
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.name = "WorldEnvironment"
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.11, 0.25, 0.52, 1.0)
	sky_mat.sky_horizon_color = Color(0.58, 0.74, 0.90, 1.0)
	sky_mat.ground_bottom_color = Color(0.10, 0.16, 0.12, 1.0)
	sky_mat.ground_horizon_color = Color(0.28, 0.40, 0.30, 1.0)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.72
	env_node.environment = env
	add_child(env_node)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "StadiumSunLight"
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	add_child(sun)


func _setup_visual_slots() -> void:
	stadium_slot = STADIUM_SLOT_SCENE.instantiate() as StadiumVisualSlot
	stadium_slot.name = "StadiumVisualSlot"
	add_child(stadium_slot)

	pitcher_slot = CHARACTER_SLOT_SCENE.instantiate() as CharacterVisualSlot
	pitcher_slot.name = "PitcherVisualSlot"
	pitcher_slot.position = Vector3(0.0, 0.25, -GameConfig.MOUND_DISTANCE_M)
	pitcher_slot.rotation_degrees = Vector3(0.0, 0.0, 0.0) # +Z(홈플레이트) 방향
	add_child(pitcher_slot)

	batter_slot = CHARACTER_SLOT_SCENE.instantiate() as CharacterVisualSlot
	batter_slot.name = "BatterVisualSlot"
	batter_slot.position = Vector3(-0.76, 0.0, 0.15)
	batter_slot.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	add_child(batter_slot)

	catcher_slot = CHARACTER_SLOT_SCENE.instantiate() as CharacterVisualSlot
	catcher_slot.name = "CatcherVisualSlot"
	catcher_slot.position = Vector3(0.0, 0.0, 1.48)
	catcher_slot.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	add_child(catcher_slot)

	umpire_slot = CHARACTER_SLOT_SCENE.instantiate() as CharacterVisualSlot
	umpire_slot.name = "UmpireVisualSlot"
	umpire_slot.position = Vector3(-0.18, 0.0, 2.32)
	umpire_slot.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	add_child(umpire_slot)


func _setup_subsystems() -> void:
	camera_rig = MatchCameraRig.new()
	camera_rig.name = "MatchCameraRig"
	add_child(camera_rig)

	field_tracker = FieldTracker3D.new()
	field_tracker.name = "FieldTracker3D"
	add_child(field_tracker)

	hud = MobileHudOverlay.new()
	hud.name = "MobileHudOverlay"
	add_child(hud)

	hud.control_mode_toggled.connect(_on_control_mode_toggled)
	hud.request_pitch_pressed.connect(_on_request_pitch_pressed)
	hud.swing_triggered.connect(_on_user_swing_triggered)
	hud.pitch_type_selected.connect(_on_pitch_type_selected)
	hud.pitch_target_updated.connect(_on_pitch_target_updated)
	hud.pitch_release_submitted.connect(_on_user_pitch_release_submitted)
	hud.exit_match_pressed.connect(_on_exit_match_pressed)
	hud.bullpen_change_requested.connect(_on_bullpen_change_requested)
	hud.skip_rest_requested.connect(_on_skip_rest_requested)
	hud.mission_button_pressed.connect(_on_mission_button_pressed)
	hud.steal_requested.connect(_on_steal_requested)
	hud.pinch_hit_requested.connect(_on_pinch_hit_requested)
	hud.pinch_run_requested.connect(_on_pinch_run_requested)
	hud.ibb_requested.connect(_on_ibb_requested)
	hud.infield_in_toggled.connect(_on_infield_in_toggled)

	_bullpen_dialog = AcceptDialog.new()
	_bullpen_dialog.title = "불펜 투수 교체 선택"
	_bullpen_dialog.min_size = Vector2i(420, 300)
	var bv: VBoxContainer = VBoxContainer.new()
	_bullpen_dialog.add_child(bv)
	_bullpen_list = ItemList.new()
	_bullpen_list.custom_minimum_size = Vector2(380.0, 200.0)
	bv.add_child(_bullpen_list)
	_bullpen_dialog.confirmed.connect(_on_confirm_bullpen_change)
	add_child(_bullpen_dialog)

	_sub_dialog = AcceptDialog.new()
	_sub_dialog.title = "벤치 교체 선수 선택"
	_sub_dialog.min_size = Vector2i(440, 300)
	var sv: VBoxContainer = VBoxContainer.new()
	_sub_dialog.add_child(sv)
	_sub_list = ItemList.new()
	_sub_list.custom_minimum_size = Vector2(400.0, 200.0)
	sv.add_child(_sub_list)
	_sub_dialog.confirmed.connect(_on_confirm_sub_choice)
	add_child(_sub_dialog)

	_exit_dialog = ConfirmationDialog.new()
	_exit_dialog.title = "경기 나가기"
	_exit_dialog.dialog_text = "지금 나가면 남은 이닝은 자동으로 진행되고 경기 결과가 확정됩니다."
	_exit_dialog.ok_button_text = "나가기"
	_exit_dialog.cancel_button_text = "계속 플레이"
	_exit_dialog.confirmed.connect(_on_confirm_exit)
	add_child(_exit_dialog)


func _setup_sample_matchup() -> void:
	var p_color: Color = Color(0.50, 0.08, 0.18, 1.0)
	var p_accent: Color = Color(0.95, 0.95, 0.97, 1.0)
	var b_color: Color = Color(0.84, 0.12, 0.16, 1.0)
	var b_accent: Color = Color(0.96, 0.96, 0.96, 1.0)

	# 커리어 모드 3D 타석/등판 진입 시 내 선수를 직접 배치
	if GameSession != null and GameSession.is_career_3d_mode and GameSession.career_mgr != null and GameSession.career_mgr.state.player != null:
		var me: PlayerData = GameSession.career_mgr.state.player
		if me.is_pitcher():
			current_pitcher = me
			current_batter = PlayerData.create_sample_batter("상대 중심타자", "4B")
			is_user_batting = false
			hud.set_batting_mode(false)
			camera_rig.set_camera_mode(MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
		else:
			current_batter = me
			current_pitcher = PlayerData.create_sample_pitcher("상대 에이스")
			is_user_batting = true
			hud.set_batting_mode(true)
			camera_rig.set_camera_mode(MatchCameraRig.CameraMode.BATTER_VIEW, 0.0)
		_apply_active_matchup_visuals(p_color, p_accent, b_color, b_accent)
	# GM 모드에서 진입한 경우 양 팀 9인 라인업 + 선발 + 불펜 풀 매치 구성
	elif GameSession != null and GameSession.league != null and not GameSession.active_game_dict.is_empty():
		_setup_gm_full_match()
	else:
		current_pitcher = PlayerData.create_sample_pitcher("안우진")
		current_batter = PlayerData.create_sample_batter("김도영", "3B")
		_apply_active_matchup_visuals(p_color, p_accent, b_color, b_accent)

	fielders_data = _build_labeled_fielders(74)
	field_tracker.setup_fielders(fielders_data)
	hud.populate_pitch_repertoire(current_pitcher.pitch_repertoire, current_pitcher.get_max_velocity_kmh())
	hud.strike_zone_widget.set_pci(Vector2.ZERO, PitchAndBatPhysics.get_pci_radius_norm(current_batter, "CONTACT"))


func _build_labeled_fielders(base_rating: int) -> Array[Dictionary]:
	var arr: Array[Dictionary] = PitchAndBatPhysics.get_default_fielders(base_rating)
	var sample_names: Dictionary = {
		"P": current_pitcher.display_name if current_pitcher != null else "투수",
		"C": "포수", "1B": "1루수", "2B": "2루수", "3B": "3루수",
		"SS": "유격수", "LF": "좌익수", "CF": "중견수", "RF": "우익수",
	}
	for f: Dictionary in arr:
		var code: String = String(f["pos"])
		var num: int = (absi(code.hash()) % 89) + 1
		var pname: String = String(sample_names.get(code, code))
		if code == "P" and current_pitcher != null:
			pname = current_pitcher.display_name
			num = (absi(current_pitcher.player_id.hash()) % 89) + 1
		elif _is_gm_full_match and _match_sim._def.defense.has(code):
			var rp: PlayerData = _match_sim._def.defense[code] as PlayerData
			pname = rp.display_name
			num = (absi(rp.player_id.hash()) % 89) + 1
			f["fielding"] = rp.fielding
		f["label"] = "%s #%d" % [pname, num]
	return arr


func _on_mission_button_pressed() -> void:
	var m_txt: String = "경기 미션: 안타 1개 이상 기록 또는 무실점 이닝 달성!"
	if GameSession != null and GameSession.is_career_3d_mode and GameSession.career_mgr != null:
		m_txt = "스피리츠 경기 미션: %s" % GameSession.career_mgr.get_active_mission_text()
	hud.show_banner(m_txt, UiThemeHelper.COL_GOLD, 2.5)


func _setup_gm_full_match() -> void:
	_is_gm_full_match = true
	var lg: LeagueState = GameSession.league
	var g: Dictionary = GameSession.active_game_dict
	_away_team_id = String(g["away"])
	_home_team_id = String(g["home"])
	var away_t: TeamData = lg.get_team(_away_team_id)
	var home_t: TeamData = lg.get_team(_home_team_id)
	_away_short = away_t.short_name if away_t != null else _away_team_id
	_home_short = home_t.short_name if home_t != null else _home_team_id
	_user_is_home = (_home_team_id == lg.user_team_id)

	_match_sim = GameSimulator.new(lg)
	_match_sim.begin_game(g)
	_user_bench.clear()
	for p: PlayerData in RosterRules.get_active_roster(lg, lg.user_team_id):
		if not p.is_pitcher() and not p.is_injured() and not _user_team().lineup.has(p):
			_user_bench.append(p)

	hud.set_gm_match_mode(true, _away_short, _home_short)
	_sync_gm_half_inning_matchup(true)


func _user_team() -> GameSimulator.TeamGameState:
	return _match_sim._home if _user_is_home else _match_sim._away


func _sync_gm_half_inning_matchup(snap_camera: bool = false) -> void:
	if not _is_gm_full_match:
		return
	var lg: LeagueState = GameSession.league
	var away_t: TeamData = lg.get_team(_away_team_id)
	var home_t: TeamData = lg.get_team(_home_team_id)
	# 초(top)=원정 공격/홈 수비, 말(bottom)=홈 공격/원정 수비
	is_user_batting = (is_top_inning != _user_is_home)
	_match_sim.set_situation(inning, is_top_inning, outs)
	current_batter = _match_sim._off.lineup[_match_sim._off.batting_idx]
	current_pitcher = _match_sim._def.pitcher

	var p_team: TeamData = home_t if is_top_inning else away_t
	var b_team: TeamData = away_t if is_top_inning else home_t
	_apply_active_matchup_visuals(
		p_team.primary_color if p_team != null else Color(0.5, 0.1, 0.2),
		p_team.secondary_color if p_team != null else Color.WHITE,
		b_team.primary_color if b_team != null else Color(0.1, 0.3, 0.7),
		b_team.secondary_color if b_team != null else Color.WHITE
	)
	hud.set_batting_mode(is_user_batting)
	hud.populate_pitch_repertoire(current_pitcher.pitch_repertoire, current_pitcher.get_max_velocity_kmh())
	fielders_data = _build_labeled_fielders(74)
	field_tracker.setup_fielders(fielders_data)
	field_tracker.set_defense_team_color(p_team.primary_color if p_team != null else Color(0.58, 0.18, 0.16))
	hud.strike_zone_widget.set_pci(Vector2.ZERO, PitchAndBatPhysics.get_pci_radius_norm(current_batter, "CONTACT"))
	camera_rig.set_camera_mode(
		MatchCameraRig.CameraMode.BATTER_VIEW if is_user_batting else MatchCameraRig.CameraMode.PITCHER_VIEW,
		0.0 if snap_camera else 0.45
	)


func _apply_active_matchup_visuals(p_col: Color, p_acc: Color, b_col: Color, b_acc: Color) -> void:
	var p_num: int = (absi(current_pitcher.player_id.hash()) % 69) + 1
	var b_num: int = (absi(current_batter.player_id.hash()) % 69) + 1
	pitcher_slot.configure(
		CharacterVisualSlot.CharacterRole.PITCHER, p_col, p_acc,
		current_pitcher.throws == PlayerData.Handedness.LEFT, p_num,
		current_pitcher.pitching_form, current_pitcher.batting_form
	)
	batter_slot.configure(
		CharacterVisualSlot.CharacterRole.BATTER, b_col, b_acc,
		current_batter.bats == PlayerData.Handedness.LEFT, b_num,
		current_batter.pitching_form, current_batter.batting_form
	)
	catcher_slot.configure(CharacterVisualSlot.CharacterRole.CATCHER, p_col, p_acc, false, 22)
	if umpire_slot != null:
		umpire_slot.configure(CharacterVisualSlot.CharacterRole.UMPIRE, Color(0.10, 0.12, 0.15), Color(0.85, 0.88, 0.92), false, 0)
	var is_left_bat: bool = (current_batter.bats == PlayerData.Handedness.LEFT)
	batter_slot.position = Vector3(0.76 if is_left_bat else -0.76, 0.0, 0.15)
	batter_slot.rotation_degrees = Vector3(0.0, -90.0 if is_left_bat else 90.0, 0.0)


func _sync_all_hud() -> void:
	hud.update_scoreboard(away_runs, home_runs, inning, is_top_inning, balls, strikes, outs, bases)
	hud.update_matchup(current_pitcher, current_batter)
	stadium_slot.update_scoreboard_display(_away_short, away_runs, _home_short, home_runs, inning, is_top_inning, outs)
	field_tracker.update_base_runners(bases, state == MatchState.BALL_IN_PLAY_TRACKING or state == MatchState.PLAY_RESULT_HOLD)
	_sync_context_actions()
	EventBus.count_updated.emit(balls, strikes, outs)
	EventBus.scoreboard_updated.emit(away_runs, home_runs, inning, is_top_inning)


func _get_available_bench_batters() -> Array[PlayerData]:
	return _user_bench.duplicate()


func _get_available_bullpen_pitchers() -> Array[PlayerData]:
	var avail: Array[PlayerData] = []
	if not _is_gm_full_match:
		return avail
	for p: PlayerData in _user_team().bullpen:
		if not p.is_injured() and not _user_team().used_pitcher_ids.has(p.player_id):
			avail.append(p)
	return avail


func _sync_context_actions() -> void:
	if hud == null:
		return
	# 3루 주자가 없거나 2아웃이거나 타격 모드일 때는 전진수비 자동 해제
	if _infield_in_active and (is_user_batting or not bases[2] or outs >= 2):
		_infield_in_active = false
		_apply_infield_in_positions(false)
	var is_ready_now: bool = (state == MatchState.READY) and (not _match_finished)
	hud.update_context_actions({
		"is_ready": is_ready_now,
		"is_batting": is_user_batting,
		"is_gm_match": _is_gm_full_match,
		"base1": bases[0],
		"base2": bases[1],
		"base3": bases[2],
		"outs": outs,
		"bench_batters": _get_available_bench_batters().size(),
		"bullpen_pitchers": _get_available_bullpen_pitchers().size(),
		"infield_in": _infield_in_active,
	})


func _apply_infield_in_positions(enabled: bool) -> void:
	fielders_data = _build_labeled_fielders(74)
	if enabled:
		for f: Dictionary in fielders_data:
			var code: String = String(f["pos"])
			if code == "1B" or code == "2B" or code == "3B" or code == "SS":
				var w: Vector3 = f["world"] as Vector3
				f["world"] = w + Vector3(0.0, 0.0, 6.5)
	if field_tracker != null:
		field_tracker.set_infield_in(enabled)


func _on_infield_in_toggled(enabled: bool) -> void:
	if state != MatchState.READY or is_user_batting or not bases[2] or outs >= 2:
		_infield_in_active = false
		_apply_infield_in_positions(false)
		_sync_context_actions()
		return
	_infield_in_active = enabled
	_apply_infield_in_positions(enabled)
	hud.show_banner("전진수비 시프트 ON!" if enabled else "정상 수비 복귀", UiThemeHelper.COL_CYAN, 1.2)
	hud.set_broadcast(
		"[수비 작전] %s" % ("내야 전진수비 가동! 홈 송구를 노립니다." if enabled else "내야 수비진이 정상 위치로 복귀합니다."),
		""
	)
	_sync_context_actions()


func _on_steal_requested() -> void:
	execute_steal_attempt()


## 도루 실행 (가능한 상황에서만 실행). 반환: { "executed": bool, "safe": bool, "from_base": int, "to_base": int }
func execute_steal_attempt() -> Dictionary:
	if state != MatchState.READY or not is_user_batting or _match_finished:
		return {"executed": false, "safe": false, "from_base": 0, "to_base": 0}
	var from_base: int = _get_steal_base()
	if from_base == 0:
		return {"executed": false, "safe": false, "from_base": 0, "to_base": 0}
	var to_base: int = from_base + 1

	var runner_p: PlayerData = _get_runner_player(from_base)
	var runner_spd: float = clampf(float(runner_p.speed) / 100.0, 0.3, 1.0)
	var base_prob: float = lerpf(0.54, 0.84, runner_spd)
	if from_base == 2:
		base_prob -= 0.08 # 3루 도루는 더 까다로움
	var safe: bool = _rng.randf() < base_prob

	field_tracker.animate_steal_runner(from_base, to_base)
	if safe:
		bases[from_base - 1] = false
		bases[to_base - 1] = true
		_runners[to_base - 1] = _runners[from_base - 1]
		_runners[from_base - 1] = null
		if _is_gm_full_match and GameSession != null and GameSession.league != null:
			GameSession.league.get_batting_line(runner_p.player_id).sb += 1
		if SoundManager != null:
			SoundManager.play("crowd_cheer")
		hud.show_banner("%d루 도루 성공!" % to_base, Color(0.28, 0.96, 0.56, 1.0), 1.4)
		hud.set_broadcast("[도루 성공!] 주자가 %d루 베이스에 세이프!" % to_base, "빠른 발로 %d루를 훔쳐냅니다!" % to_base)
	else:
		bases[from_base - 1] = false
		_runners[from_base - 1] = null
		if _is_gm_full_match and GameSession != null and GameSession.league != null:
			GameSession.league.get_batting_line(runner_p.player_id).cs += 1
		if SoundManager != null:
			SoundManager.play("umpire_call")
		hud.show_banner("도루 실패! 아웃!", Color(1.0, 0.34, 0.28, 1.0), 1.5)
		hud.set_broadcast("[도루자] 포수의 정확한 %d루 송구!" % to_base, "주자가 %d루에서 태그 아웃됩니다." % to_base)
		_record_out()
	_sync_all_hud()
	return {"executed": true, "safe": safe, "from_base": from_base, "to_base": to_base}


## 도루 가능한 주자의 루 (선행 주자 우선). 없으면 0.
func _get_steal_base() -> int:
	if bases[1] and not bases[2]:
		return 2
	if bases[0] and not bases[1]:
		return 1
	return 0


## 해당 루의 주자. 주자를 추적하지 않는 커리어·연습 경기는 현재 타자로 대신한다.
func _get_runner_player(base: int) -> PlayerData:
	var runner: Variant = _runners[base - 1]
	if runner == null:
		return current_batter
	return GameSession.league.get_player(String((runner as Dictionary)["pid"]))


func _on_ibb_requested() -> void:
	execute_intentional_walk()


## 고의사구 즉시 처리 (수비 READY 상태에서 1루 비었거나 득점권 주자 시).
func execute_intentional_walk() -> bool:
	if state != MatchState.READY or is_user_batting or _match_finished:
		return false
	if bases[0] and not bases[1] and not bases[2]:
		return false
	var old_bases: Array[bool] = bases.duplicate()
	_advance_runners_walk()
	field_tracker.animate_runners_advance(old_bases, 1, true)
	_record_gm_plate_appearance("BB")
	_reset_count()
	hud.show_banner("고의사구!", Color(0.45, 0.84, 1.0, 1.0), 1.4)
	hud.set_broadcast("[고의사구] %s 타자를 1루로 거릅니다." % current_batter.display_name, "벤치 사인으로 고의사구를 선언했습니다.")
	if _is_gm_full_match and not is_top_inning and inning >= 9 and home_runs > away_runs:
		_finalize_gm_match()
	else:
		_advance_batter_order()
	_sync_all_hud()
	return true


func _on_pinch_hit_requested() -> void:
	_open_sub_dialog("PH")


func _on_pinch_run_requested() -> void:
	_open_sub_dialog("PR")


func _open_sub_dialog(mode: String) -> void:
	if state != MatchState.READY or not is_user_batting or not _is_gm_full_match or _match_finished:
		return
	if mode == "PR" and not (bases[0] or bases[1] or bases[2]):
		return
	var avail: Array[PlayerData] = _get_available_bench_batters()
	if avail.is_empty():
		return
	_sub_mode = mode
	_sub_choices = avail
	_sub_dialog.title = "대타 선수 선택" if mode == "PH" else "대주자 선수 선택"
	_sub_list.clear()
	for p: PlayerData in avail:
		_sub_list.add_item("[%s] %s | OVR %.0f | 컨%d 파%d 주%d | 폼:%s" % [
			p.position, p.display_name, p.batting_overall(), p.contact, p.power, p.speed, p.batting_form_name(),
		])
	_sub_list.select(0)
	_sub_dialog.popup_centered()


func _on_confirm_sub_choice() -> void:
	var sel: PackedInt32Array = _sub_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _sub_choices.size():
		return
	var chosen: PlayerData = _sub_choices[sel[0]]
	if _sub_mode == "PH":
		apply_pinch_hit(chosen)
	else:
		apply_pinch_run(chosen)


func apply_pinch_hit(sub: PlayerData) -> bool:
	if sub == null or not _is_gm_full_match or state != MatchState.READY or not is_user_batting:
		return false
	var prev_batter: PlayerData = current_batter
	_replace_in_lineup(prev_batter, sub)
	if GameSession != null and GameSession.league != null:
		GameSession.league.get_batting_line(sub.player_id).g += 1
	_sync_gm_half_inning_matchup(false)
	_sync_all_hud()
	hud.show_banner("대타 투입: %s!" % sub.display_name, UiThemeHelper.COL_GOLD, 1.5)
	hud.set_broadcast("[대타 작전] %s 대신 %s 선수가 타석에 들어섭니다!" % [prev_batter.display_name if prev_batter != null else "", sub.display_name], "")
	return true


## 교체 선수가 타순과 수비 위치를 그대로 이어받는다.
func _replace_in_lineup(old_p: PlayerData, sub: PlayerData) -> void:
	var team: GameSimulator.TeamGameState = _user_team()
	_user_bench.erase(sub)
	var idx: int = team.lineup.find(old_p)
	if idx < 0:
		return
	team.lineup[idx] = sub
	if team.positions[idx] != "DH":
		team.defense[team.positions[idx]] = sub


func apply_pinch_run(sub: PlayerData) -> bool:
	if sub == null or not _is_gm_full_match or state != MatchState.READY or not is_user_batting:
		return false
	if not (bases[0] or bases[1] or bases[2]):
		return false
	# 도루 가능한 주자를 우선 교체하고, 없으면 3루 주자를 교체
	var base: int = _get_steal_base()
	if base == 0:
		base = 3
	if _runners[base - 1] != null:
		_replace_in_lineup(_get_runner_player(base), sub)
		_runners[base - 1]["pid"] = sub.player_id
	else:
		_user_bench.erase(sub)
	if GameSession != null and GameSession.league != null:
		GameSession.league.get_batting_line(sub.player_id).g += 1
	_sync_all_hud()
	hud.show_banner("대주자 투입: %s (주루 %d)!" % [sub.display_name, sub.speed], UiThemeHelper.COL_CYAN, 1.5)
	hud.set_broadcast("[대주자 작전] 빠른 발의 %s 선수가 루상에 투입됩니다!" % sub.display_name, "도루 성공률이 크게 상승합니다.")
	return true


func _on_bullpen_change_requested() -> void:
	if not _is_gm_full_match or _match_finished or state != MatchState.READY or is_user_batting:
		return
	var lg: LeagueState = GameSession.league
	var my_bp: Array[PlayerData] = _get_available_bullpen_pitchers()
	_bullpen_choices.clear()
	_bullpen_list.clear()
	for rp: PlayerData in my_bp:
		_bullpen_choices.append(rp)
		var pl: PitchingLine = lg.get_pitching_line(rp.player_id)
		_bullpen_list.add_item("%s (%s) 구속%d/제구%d/구위%d | 피로 %.0f%% | ERA %.2f" % [
			rp.display_name, rp.role_label(), rp.velocity, rp.control, rp.stuff, rp.fatigue, pl.era(),
		])
	if _bullpen_choices.is_empty():
		hud.show_banner("교체 가능한 불펜 투수가 없습니다", Color(1.0, 0.6, 0.3), 1.4)
		return
	_bullpen_list.select(0)
	_bullpen_dialog.popup_centered()


func _on_confirm_bullpen_change() -> void:
	var sel: PackedInt32Array = _bullpen_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _bullpen_choices.size():
		return
	var new_p: PlayerData = _bullpen_choices[sel[0]]
	_match_sim.change_pitcher(_user_team(), new_p)
	_sync_gm_half_inning_matchup(false)
	_sync_all_hud()
	hud.show_banner("투수 교체: %s 등판!" % new_p.display_name, Color(0.45, 0.92, 1.0), 1.6)
	hud.set_broadcast("[투수 교체] %s (%s) 마운드에 오릅니다." % [new_p.display_name, new_p.role_label()], "새 투수 %s 선수가 몸을 풉니다." % new_p.display_name)


func _on_skip_rest_requested() -> void:
	if not _is_gm_full_match or _match_finished:
		return
	if state == MatchState.BALL_IN_PLAY_TRACKING:
		_resolve_in_play_result() # 이미 친 타구의 결과는 버리지 않는다
	if not _match_finished:
		_match_sim.play_to_end(inning, is_top_inning, outs, _runners)
		inning = _match_sim._inning
		is_top_inning = _match_sim._is_top
		_sync_runs_from_sim()
		_reset_count()
		outs = 0
		_clear_bases()
		_finalize_gm_match()
	_return_to_ready()


func _on_exit_match_pressed() -> void:
	if _is_gm_full_match and not _match_finished:
		_exit_dialog.popup_centered()
		return
	_leave_match()


func _on_confirm_exit() -> void:
	_on_skip_rest_requested()
	_leave_match()


func _leave_match() -> void:
	if GameSession != null and GameSession.is_career_3d_mode:
		GameSession.pending_career_3d_result = _career_session_stats.duplicate()
		GameSession.is_career_3d_mode = false
	var dst: String = GameSession.return_scene_path if (GameSession != null and not GameSession.return_scene_path.is_empty()) else "res://scenes/ui/main_lobby_scene.tscn"
	get_tree().change_scene_to_file(dst)


func _on_control_mode_toggled(is_batting_mode: bool) -> void:
	is_user_batting = is_batting_mode
	if state == MatchState.READY:
		camera_rig.set_camera_mode(
			MatchCameraRig.CameraMode.BATTER_VIEW if is_user_batting else MatchCameraRig.CameraMode.PITCHER_VIEW,
			0.45
		)
	if is_user_batting:
		hud.set_broadcast(
			"[타격 모드] 좌측 드래그로 PCI 정밀 조준 → '투구 시작' → 우측 스윙 버튼 입력!",
			"타석에 %s 선수가 들어섰습니다." % current_batter.display_name
		)
	else:
		hud.set_broadcast(
			"[투구 모드] 좌측 구종 선택 → 중앙 존 터치로 코스 지정 → 우측 버튼 홀드 & 초록 링에서 릴리즈!",
			"마운드의 %s 투수가 사인을 교환합니다." % current_pitcher.display_name
		)
	_sync_context_actions()


func _on_pitch_type_selected(idx: int) -> void:
	selected_pitch_index = clampi(idx, 0, maxi(current_pitcher.pitch_repertoire.size() - 1, 0))


func _on_pitch_target_updated(target_norm: Vector2) -> void:
	user_pitch_target_norm = target_norm


func _on_request_pitch_pressed() -> void:
	if state != MatchState.READY or not is_user_batting or _match_finished:
		return
	_start_ai_pitch_windup()


func _on_user_pitch_release_submitted(accuracy: float, grade_label: String) -> void:
	if state != MatchState.READY or is_user_batting or _match_finished:
		return
	_pending_pitch_release_acc = accuracy
	hud.set_broadcast(
		"[릴리즈 %s | 정확도 %d%%] 구종: %s" % [
			grade_label,
			int(round(accuracy * 100.0)),
			_get_selected_pitch().display_name,
		],
		"%s 투수, 와인드업에 들어갑니다!" % current_pitcher.display_name
	)
	_enter_windup()


func _start_ai_pitch_windup() -> void:
	selected_pitch_index = _rng.randi_range(0, current_pitcher.pitch_repertoire.size() - 1)
	# AI 투수 코스: 68% 스트라이크 존, 32% 유인구
	if _rng.randf() < 0.68:
		user_pitch_target_norm = Vector2(_rng.randf_range(-0.85, 0.85), _rng.randf_range(-0.85, 0.85))
	else:
		user_pitch_target_norm = Vector2(_rng.randf_range(-1.30, 1.30), _rng.randf_range(-1.30, 1.30))
	_pending_pitch_release_acc = _rng.randf_range(0.62, 0.96)
	hud.set_broadcast(
		"[투구 준비] 좌측 드래그로 PCI 조준 유지, 공의 궤적을 보고 스윙하세요!",
		"%s 투수가 셋 포지션에서 와인드업합니다." % current_pitcher.display_name
	)
	_enter_windup()


func _get_selected_pitch() -> PitchTypeData:
	if current_pitcher.pitch_repertoire.is_empty():
		return PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, 75)
	return current_pitcher.pitch_repertoire[clampi(selected_pitch_index, 0, current_pitcher.pitch_repertoire.size() - 1)]


func _enter_windup() -> void:
	state = MatchState.WINDUP
	var windup_dur: float = pitcher_slot.get_recommended_windup_sec()
	_state_timer = windup_dur
	_swing_already_attempted = false
	hud.strike_zone_widget.clear_markers()
	pitcher_slot.play_pitch_windup(windup_dur)
	batter_slot.play_idle()
	_sync_context_actions()


func _release_active_pitch() -> void:
	pitcher_slot.play_pitch_release()
	if SoundManager != null:
		SoundManager.play("pitch_whoosh", _rng.randf_range(0.94, 1.06))
	if _is_gm_full_match:
		_match_sim._add_pitches(1)
	var pitch: PitchTypeData = _get_selected_pitch()
	var release_pos: Vector3 = pitcher_slot.get_release_world_position()
	_active_pitch_info = PitchAndBatPhysics.compute_pitch_trajectory(
		current_pitcher,
		pitch,
		user_pitch_target_norm,
		_pending_pitch_release_acc,
		release_pos,
		_rng
	)
	_pitch_elapsed = 0.0
	state = MatchState.PITCH_IN_FLIGHT

	# 투구 모드일 경우 AI 타자의 스윙 여부 사전 결정
	_ai_batter_decided = false
	_ai_batter_will_swing = false
	if not is_user_batting:
		_prepare_ai_batter_decision()

	EventBus.pitch_released.emit(_active_pitch_info)


func _prepare_ai_batter_decision() -> void:
	_ai_batter_decided = true
	var actual_zone: Vector2 = _active_pitch_info["actual_zone_norm"] as Vector2
	var is_strike: bool = bool(_active_pitch_info["is_strike"])
	var eye_ratio: float = clampf(float(current_batter.eye) / 100.0, 0.0, 1.0)
	var swing_prob: float = 0.72 if is_strike else lerpf(0.45, 0.14, eye_ratio)
	if strikes == 2 and is_strike:
		swing_prob = 0.90
	if actual_zone.length() > 1.45:
		swing_prob *= 0.25
	_ai_batter_will_swing = _rng.randf() < swing_prob
	var flight_time: float = float(_active_pitch_info["flight_time_sec"])
	var timing_jitter: float = _rng.randf_range(-0.14, 0.14) * lerpf(1.25, 0.65, float(current_batter.contact) / 100.0)
	_ai_batter_swing_time = maxf(flight_time + timing_jitter, flight_time * 0.68)


func _on_user_swing_triggered(swing_mode: String) -> void:
	if not is_user_batting:
		return
	# 대기 중 스윙 버튼 클릭 시 PCI 크기만 반영
	hud.strike_zone_widget.set_pci(
		hud.strike_zone_widget.pci_norm,
		PitchAndBatPhysics.get_pci_radius_norm(current_batter, swing_mode)
	)
	if state != MatchState.PITCH_IN_FLIGHT or _swing_already_attempted:
		return
	_execute_swing(hud.strike_zone_widget.pci_norm, swing_mode)


func _execute_swing(pci_norm: Vector2, swing_mode: String) -> void:
	_swing_already_attempted = true
	batter_slot.play_bat_swing(swing_mode)

	var flight_time: float = float(_active_pitch_info["flight_time_sec"])
	var timing_error: float = _pitch_elapsed - flight_time
	var eval: Dictionary = PitchAndBatPhysics.evaluate_swing(
		current_batter,
		current_pitcher,
		_active_pitch_info,
		pci_norm,
		timing_error,
		swing_mode,
		_rng
	)
	var outcome: String = String(eval["outcome"])
	var speed_kmh: float = float(_active_pitch_info["speed_kmh"])
	var pitch_name: String = String(_active_pitch_info["pitch_name"])

	if outcome == "SWINGING_STRIKE":
		if SoundManager != null:
			SoundManager.play("mitt_pop")
		hud.strike_zone_widget.show_pitch_result(_active_pitch_info["actual_zone_norm"] as Vector2, true)
		hud.show_contact_feedback(pitch_name, speed_kmh, _active_pitch_info["actual_zone_norm"] as Vector2, bool(_active_pitch_info["is_strike"]), pci_norm, timing_error, eval)
		_add_strike(true, "%s %.1f km/h에 헛스윙! (타이밍 오차 %+.2f초)" % [pitch_name, speed_kmh, timing_error])
		return

	if outcome == "FOUL":
		if SoundManager != null:
			SoundManager.play("bat_foul")
		hud.strike_zone_widget.show_pitch_result(_active_pitch_info["actual_zone_norm"] as Vector2, true)
		hud.show_contact_feedback(pitch_name, speed_kmh, _active_pitch_info["actual_zone_norm"] as Vector2, bool(_active_pitch_info["is_strike"]), pci_norm, timing_error, eval)
		if strikes < 2:
			strikes += 1
		hud.show_banner("파울!", Color(1.0, 0.82, 0.30, 1.0), 1.1)
		hud.set_broadcast(
			"[FOUL] %s %.1f km/h | 타구속도 %.1f km/h" % [pitch_name, speed_kmh, float(eval["exit_velocity_kmh"])],
			"배트 끝에 스치며 파울이 됩니다. (볼카운트 %dB-%dS)" % [balls, strikes]
		)
		_sync_all_hud()
		_enter_hold(1.35)
		return

	# IN_PLAY: 타격 임팩트 사운드 + 카메라 셰이크 + 접점 피드백 카드 + 광각 트래킹
	hud.show_contact_feedback(pitch_name, speed_kmh, _active_pitch_info["actual_zone_norm"] as Vector2, bool(_active_pitch_info["is_strike"]), pci_norm, timing_error, eval)
	var hit_q: String = String(eval["hit_quality"])
	if SoundManager != null:
		if swing_mode == "BUNT":
			SoundManager.play("bat_bunt")
		elif hit_q == "PERFECT" or hit_q == "BARREL":
			SoundManager.play("bat_perfect")
		else:
			SoundManager.play("bat_hit")
	if hit_q == "PERFECT" or hit_q == "BARREL":
		camera_rig.trigger_shake(0.11 if hit_q == "PERFECT" else 0.065, 0.24)
	_active_batted_info = eval
	EventBus.bat_contact_made.emit(eval)
	_start_wide_field_tracking()


func _start_wide_field_tracking() -> void:
	_active_play_result = PitchAndBatPhysics.simulate_batted_ball_and_defense(
		_active_batted_info,
		current_batter,
		fielders_data,
		_rng
	)
	var times: Array[float] = _active_play_result["trajectory_times"] as Array[float]
	_track_elapsed = 0.0
	_track_total_time = maxf(times[times.size() - 1] if not times.is_empty() else 1.5, 0.7)

	# 1. 카메라를 구장 전체가 한눈에 크게 보이는 하이앵글 광각 뷰로 부드럽게 전환
	camera_rig.set_camera_mode(MatchCameraRig.CameraMode.WIDE_FIELD_TRACKING, 0.42)
	hud.set_controls_for_tracking(true)

	# 2. 공 마커 & 9인 야수 마커 활성화 + 담당 야수 포구 지점으로 이동
	field_tracker.reset_fielders_to_home()
	field_tracker.set_tracking_visible(true)
	field_tracker.move_active_fielder(
		String(_active_play_result["fielder_pos"]),
		_active_play_result["fielder_target"] as Vector3,
		_track_total_time
	)

	var quality: String = String(_active_batted_info["hit_quality"])
	var ev_kmh: float = float(_active_batted_info["exit_velocity_kmh"])
	var la_deg: float = float(_active_batted_info["launch_angle_deg"])
	hud.set_broadcast(
		"[%s] 타구속도 %.1f km/h | 발사각 %.1f° | 좌우각 %+.1f°" % [quality, ev_kmh, la_deg, float(_active_batted_info["spray_angle_deg"])],
		"타구가 뻗어 나갑니다! 외야와 내야 수비수들이 일제히 움직입니다!"
	)
	state = MatchState.BALL_IN_PLAY_TRACKING
	_sync_context_actions()


func _process(delta: float) -> void:
	match state:
		MatchState.WINDUP:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_release_active_pitch()
		MatchState.PITCH_IN_FLIGHT:
			_process_pitch_in_flight(delta)
		MatchState.BALL_IN_PLAY_TRACKING:
			_process_ball_tracking(delta)
		MatchState.PLAY_RESULT_HOLD:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_return_to_ready()


func _process_pitch_in_flight(delta: float) -> void:
	_pitch_elapsed += delta
	var flight_time: float = float(_active_pitch_info["flight_time_sec"])
	var t_norm: float = _pitch_elapsed / maxf(flight_time, 0.1)
	var ball_pos: Vector3 = PitchAndBatPhysics.sample_pitch_position(_active_pitch_info, t_norm)
	field_tracker.set_ball_world_position(ball_pos, false, delta)

	if is_user_batting:
		hud.strike_zone_widget.update_live_ball(_active_pitch_info["actual_zone_norm"] as Vector2, t_norm)
	elif _ai_batter_decided and _ai_batter_will_swing and not _swing_already_attempted and _pitch_elapsed >= _ai_batter_swing_time:
		var target_ball: Vector2 = _active_pitch_info["actual_zone_norm"] as Vector2
		var ai_err: float = lerpf(0.36, 0.12, float(current_batter.contact) / 100.0)
		var ai_pci: Vector2 = target_ball + Vector2(_rng.randf_range(-ai_err, ai_err), _rng.randf_range(-ai_err, ai_err))
		var ai_mode: String = "POWER" if (_rng.randf() < 0.35 and current_batter.power >= 75) else "CONTACT"
		_execute_swing(ai_pci, ai_mode)
		return

	# 홈플레이트 완전히 통과(지켜봄 판정)
	if _pitch_elapsed >= flight_time + 0.16:
		if SoundManager != null:
			SoundManager.play("mitt_pop")
		EventBus.pitch_reached_plate.emit(_active_pitch_info)
		var is_strike: bool = bool(_active_pitch_info["is_strike"])
		var speed_kmh: float = float(_active_pitch_info["speed_kmh"])
		var pitch_name: String = String(_active_pitch_info["pitch_name"])
		hud.strike_zone_widget.show_pitch_result(_active_pitch_info["actual_zone_norm"] as Vector2, is_strike)
		hud.show_contact_feedback(pitch_name, speed_kmh, _active_pitch_info["actual_zone_norm"] as Vector2, is_strike, Vector2.ZERO, 0.0, {})
		if is_strike:
			_add_strike(false, "%s %.1f km/h 스트라이크 존 꽂힙니다!" % [pitch_name, speed_kmh])
		else:
			_add_ball("%s %.1f km/h 존을 벗어나는 볼!" % [pitch_name, speed_kmh])


func _process_ball_tracking(delta: float) -> void:
	_track_elapsed += delta
	var points: Array[Vector3] = _active_play_result["trajectory_points"] as Array[Vector3]
	var times: Array[float] = _active_play_result["trajectory_times"] as Array[float]
	var sampled: Vector3 = _sample_trajectory(points, times, _track_elapsed)
	field_tracker.set_ball_world_position(sampled, true, delta)
	camera_rig.gently_pan_toward_ball(sampled, delta)

	if _track_elapsed >= _track_total_time:
		_resolve_in_play_result()


func _sample_trajectory(points: Array[Vector3], times: Array[float], t: float) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	if t <= times[0]:
		return points[0]
	var last_idx: int = points.size() - 1
	if t >= times[last_idx]:
		return points[last_idx]
	for i: int in range(last_idx):
		if t >= times[i] and t <= times[i + 1]:
			var seg_dt: float = maxf(times[i + 1] - times[i], 0.0001)
			var frac: float = (t - times[i]) / seg_dt
			return points[i].lerp(points[i + 1], frac)
	return points[last_idx]


func _resolve_in_play_result() -> void:
	field_tracker.trigger_play_fx(_active_play_result)
	var code: String = String(_active_play_result["result_code"])
	var label: String = String(_active_play_result["result_label"])
	var dist_m: float = float(_active_play_result["distance_m"])
	var ev_kmh: float = float(_active_batted_info["exit_velocity_kmh"])
	var la_deg: float = float(_active_batted_info["launch_angle_deg"])
	var pbp: String = String(_active_play_result["play_by_play"])

	var banner_col: Color = Color(0.35, 0.85, 1.0, 1.0)
	if code == "HOME_RUN":
		banner_col = Color(1.0, 0.88, 0.15, 1.0)
		if SoundManager != null:
			SoundManager.play("homerun_fanfare")
			SoundManager.play("crowd_cheer")
	elif code == "ERROR":
		banner_col = Color(1.0, 0.25, 0.28, 1.0)
		if SoundManager != null:
			SoundManager.play("crowd_sigh")
	elif not bool(_active_play_result["is_out"]):
		banner_col = Color(0.28, 0.98, 0.56, 1.0)
		if SoundManager != null:
			SoundManager.play("crowd_cheer")

	hud.show_banner(label, banner_col, 2.0)
	hud.set_broadcast(
		"[%s] 타구속도 %.1f km/h | 발사각 %.1f° | 비거리 %.1f m | 수비: %s" % [
			label,
			ev_kmh,
			la_deg,
			dist_m,
			String(_active_play_result["fielder_name"]),
		],
		pbp
	)

	if bool(_active_play_result["is_out"]):
		_career_session_stats["pa"] = int(_career_session_stats["pa"]) + 1
		_career_session_stats["outs"] = int(_career_session_stats["outs"]) + 1
		_record_gm_plate_appearance("OUT")
		_advance_batter_order() # 3아웃이면 공수가 바뀌므로 타순을 먼저 넘긴다
		_record_out()
	else:
		var bg: int = int(_active_play_result["bases_gained"])
		_career_session_stats["pa"] = int(_career_session_stats["pa"]) + 1
		if code != "ERROR":
			_career_session_stats["h"] = int(_career_session_stats["h"]) + 1
		if code == "HOME_RUN":
			_career_session_stats["hr"] = int(_career_session_stats["hr"]) + 1
			_career_session_stats["rbi"] = int(_career_session_stats["rbi"]) + 1
			_career_session_stats["r"] = int(_career_session_stats["r"]) + 1
			_career_session_stats["er"] = int(_career_session_stats["er"]) + 1
		var old_bases: Array[bool] = bases.duplicate()
		_advance_runners(bg, code == "ERROR")
		field_tracker.animate_runners_advance(old_bases, bg, false)
		_record_gm_plate_appearance(code)
		_reset_count()
		if _is_gm_full_match and not is_top_inning and inning >= 9 and home_runs > away_runs:
			_finalize_gm_match()
		else:
			_advance_batter_order()

	EventBus.play_resolved.emit(_active_play_result)
	_sync_all_hud()
	_enter_hold(2.4)


func _add_strike(was_swing: bool, msg: String) -> void:
	strikes += 1
	if strikes >= 3:
		if SoundManager != null:
			SoundManager.play("umpire_call")
			SoundManager.play("crowd_sigh")
		_career_session_stats["pa"] = int(_career_session_stats["pa"]) + 1
		_career_session_stats["so"] = int(_career_session_stats["so"]) + 1
		_career_session_stats["outs"] = int(_career_session_stats["outs"]) + 1
		var lbl: String = "헛스윙 삼진!" if was_swing else "루킹 삼진!"
		hud.show_banner(lbl, Color(1.0, 0.35, 0.32, 1.0), 1.6)
		hud.set_broadcast("[STRIKEOUT] %s" % lbl, "%s — 타자 삼진 아웃!" % msg)
		_record_gm_plate_appearance("SO")
		_advance_batter_order() # 3아웃이면 공수가 바뀌므로 타순을 먼저 넘긴다
		_record_out()
	else:
		hud.show_banner("스트라이크!", Color(1.0, 0.72, 0.22, 1.0), 1.0)
		hud.set_broadcast("[STRIKE %d] %s" % [strikes, msg], msg)
	_sync_all_hud()
	_enter_hold(1.45)


func _add_ball(msg: String) -> void:
	balls += 1
	if balls >= 4:
		_career_session_stats["pa"] = int(_career_session_stats["pa"]) + 1
		_career_session_stats["bb"] = int(_career_session_stats["bb"]) + 1
		hud.show_banner("볼넷 출루!", Color(0.32, 0.85, 1.0, 1.0), 1.5)
		hud.set_broadcast("[WALK] 볼넷 출루", "%s — 타자가 1루로 걸어나갑니다." % msg)
		var old_bases_w: Array[bool] = bases.duplicate()
		_advance_runners_walk()
		field_tracker.animate_runners_advance(old_bases_w, 1, true)
		_record_gm_plate_appearance("BB")
		_reset_count()
		if _is_gm_full_match and not is_top_inning and inning >= 9 and home_runs > away_runs:
			_finalize_gm_match()
		else:
			_advance_batter_order()
	else:
		hud.show_banner("볼!", Color(0.45, 0.80, 1.0, 1.0), 0.9)
		hud.set_broadcast("[BALL %d] %s" % [balls, msg], msg)
	_sync_all_hud()
	_enter_hold(1.30)


func _advance_runners(bases_gained: int, is_error: bool) -> void:
	var rbi_batter: PlayerData = null if is_error else current_batter
	var is_hr: bool = bases_gained >= 4
	for _step: int in range(bases_gained):
		if bases[2]:
			_score_run(_runners[2], rbi_batter, is_hr)
		bases[2] = bases[1]
		bases[1] = bases[0]
		bases[0] = false
		_runners = [null, _runners[0], _runners[1]]
	var batter_runner: Variant = _make_batter_runner(not is_error)
	if is_hr:
		_score_run(batter_runner, rbi_batter, true)
	elif bases_gained >= 1:
		bases[bases_gained - 1] = true
		_runners[bases_gained - 1] = batter_runner


func _advance_runners_walk() -> void:
	if bases[0]:
		if bases[1]:
			if bases[2]:
				_score_run(_runners[2], current_batter, false)
			bases[2] = true
			_runners[2] = _runners[1]
		bases[1] = true
		_runners[1] = _runners[0]
	bases[0] = true
	_runners[0] = _make_batter_runner(true)


func _make_batter_runner(earned: bool) -> Variant:
	return _match_sim._make_runner(current_batter, earned) if _is_gm_full_match else null


func _score_run(runner: Variant, rbi_batter: PlayerData, is_home_run: bool) -> void:
	if _is_gm_full_match:
		if runner != null:
			_match_sim.score_live_run(runner as Dictionary, rbi_batter, is_home_run)
		_sync_runs_from_sim()
	elif is_top_inning:
		away_runs += 1
	else:
		home_runs += 1


func _sync_runs_from_sim() -> void:
	away_runs = _match_sim._away.runs
	home_runs = _match_sim._home.runs


func _clear_bases() -> void:
	bases = [false, false, false]
	_runners = [null, null, null]


func _record_out() -> void:
	_reset_count()
	if _is_gm_full_match:
		_match_sim.set_situation(inning, is_top_inning, outs)
		_match_sim._record_outs(1)
	outs += 1
	if outs >= 3:
		outs = 0
		_clear_bases()
		_advance_half_or_finish()


func _advance_half_or_finish() -> void:
	if _is_gm_full_match:
		_match_sim._off.close_inning()
		# 9회초 종료 시 홈팀이 이미 앞서면 9회말 생략 승리
		if is_top_inning and inning >= 9 and home_runs > away_runs:
			_finalize_gm_match()
			return
		# 9회말 이후 종료 시 동점이 아니거나 최대 연장(11회말) 종료 시 경기 종료
		if not is_top_inning and ((inning >= 9 and home_runs != away_runs) or inning >= GameConfig.MAX_EXTRA_INNINGS):
			_finalize_gm_match()
			return

	if is_top_inning:
		is_top_inning = false
	else:
		is_top_inning = true
		inning += 1
		if not _is_gm_full_match and inning > GameConfig.MAX_EXTRA_INNINGS:
			inning = 1

	if _is_gm_full_match and not _match_finished:
		_sync_gm_half_inning_matchup(false)


func _advance_batter_order() -> void:
	if not _is_gm_full_match or _match_finished:
		return
	_match_sim._off.batting_idx = (_match_sim._off.batting_idx + 1) % _match_sim._off.lineup.size()
	_sync_gm_half_inning_matchup(true)


## 타석 결과 기록. 득점·타점·자책은 _score_run, 아웃카운트는 _record_out에서 반영한다.
func _record_gm_plate_appearance(code: String) -> void:
	if not _is_gm_full_match or GameSession == null or GameSession.league == null:
		return
	var lg: LeagueState = GameSession.league
	var bl: BattingLine = lg.get_batting_line(current_batter.player_id)
	var pl: PitchingLine = lg.get_pitching_line(current_pitcher.player_id)
	bl.pa += 1
	pl.bf += 1
	match code:
		"BB":
			bl.bb += 1
			pl.bb += 1
		"SO":
			bl.ab += 1
			bl.so += 1
			pl.so += 1
		"OUT":
			bl.ab += 1
		"ERROR":
			bl.ab += 1
		"SINGLE":
			bl.ab += 1
			bl.h += 1
			pl.h += 1
		"DOUBLE":
			bl.ab += 1
			bl.h += 1
			bl.doubles += 1
			pl.h += 1
		"TRIPLE":
			bl.ab += 1
			bl.h += 1
			bl.triples += 1
			pl.h += 1
		"HOME_RUN":
			bl.ab += 1
			bl.h += 1
			bl.hr += 1
			pl.h += 1
			pl.hr += 1
	if code == "ERROR":
		_match_sim._def.errors += 1
	elif code in ["SINGLE", "DOUBLE", "TRIPLE", "HOME_RUN"]:
		_match_sim._off.hits += 1


func _finalize_gm_match() -> void:
	if _match_finished:
		return
	_match_finished = true
	if GameSession == null or GameSession.league == null or GameSession.active_game_dict.is_empty():
		return
	_match_sim.finish_game(GameSession.active_game_dict)
	FuturesAndFinanceManager.record_home_game_ticket_revenue(GameSession.league, _home_team_id)

	# 같은 날짜 나머지 경기 자동 시뮬 & 날짜 1일 전진
	if GameSession.season_sim != null:
		GameSession.season_sim.news_log.append("[3D 직접 경기] %s %d : %d %s (%d회) — 날짜 진행 완료" % [
			_away_short, away_runs, home_runs, _home_short, inning,
		])
		GameSession.season_sim.simulate_day()
	GameSession.active_game_dict = {}

	if SoundManager != null:
		SoundManager.play("homerun_fanfare")
	var result_txt: String = "경기 종료! %s %d : %d %s" % [_away_short, away_runs, home_runs, _home_short]
	hud.show_banner(result_txt, Color(1.0, 0.90, 0.25, 1.0), 4.0)
	hud.set_broadcast("[경기 종료 — 정규시즌 기록 및 날짜 반영 완료]", "상단 [나가기]를 누르면 다음 날짜 대시보드로 복귀합니다.")


func _reset_count() -> void:
	balls = 0
	strikes = 0


func _enter_hold(duration_sec: float) -> void:
	state = MatchState.PLAY_RESULT_HOLD
	_state_timer = duration_sec
	_sync_context_actions()


## 커리어 3D 출전에서 오늘 몫의 타석/아웃카운트를 모두 소화했는지 여부.
func _is_career_appearance_done() -> bool:
	if GameSession == null or not GameSession.is_career_3d_mode or GameSession.career_mgr == null:
		return false
	var me: PlayerData = GameSession.career_mgr.state.player
	if me == null:
		return false
	if not me.is_pitcher():
		return int(_career_session_stats["pa"]) >= CAREER_BATTER_PA_LIMIT
	var limit: int = CAREER_STARTER_OUTS_LIMIT if me.pitcher_role == PlayerData.PitcherRole.STARTER else CAREER_RELIEVER_OUTS_LIMIT
	return int(_career_session_stats["outs"]) >= limit


func _return_to_ready() -> void:
	if not _match_finished and _is_career_appearance_done():
		_match_finished = true
		hud.show_banner("오늘 출전 종료!", UiThemeHelper.COL_GOLD, 4.0)
		hud.set_broadcast("[출전 종료] 오늘 맡은 몫을 모두 소화했습니다.", "상단 [종료]를 누르면 기록이 커리어에 반영됩니다.")
	if _match_finished:
		state = MatchState.READY
		field_tracker.hide_ball()
		field_tracker.set_tracking_visible(false)
		hud.set_controls_for_tracking(false)
		_sync_all_hud()
		return
	state = MatchState.READY
	field_tracker.hide_ball()
	field_tracker.reset_fielders_to_home()
	field_tracker.set_tracking_visible(false)
	hud.set_controls_for_tracking(false)
	pitcher_slot.play_idle()
	batter_slot.play_idle()
	camera_rig.set_camera_mode(
		MatchCameraRig.CameraMode.BATTER_VIEW if is_user_batting else MatchCameraRig.CameraMode.PITCHER_VIEW,
		0.45
	)
	_sync_all_hud()
