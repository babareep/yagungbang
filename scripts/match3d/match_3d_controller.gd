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

const BATTER_BOX_X: float = 0.88 # 타자가 서는 자리 = 타석 박스 가운데 (stadium_visual_slot의 박스 라인)
signal bullpen_closed
var bullpen_team: TeamData
## 훈련: 공 하나가 끝날 때마다 알린다. pitch(공 정보), swing(휘둘렀는지), 투수면 target·acc·selected, 타자면 aim·aimed·timing·outcome
signal practice_pitch(info: Dictionary)
var pitch_heat_owner: PlayerData = null # 존 9칸 색이 누구의 투구인지
var batter_memory := BatterMemory.new() # 상대 타자들이 함께 기억하는 지금 투수의 공. 존 9칸 색이 곧 이 기억이다
var _fooled: int = 0 # 오늘 내 투수가 속여서 헛스윙을 잡은 횟수
var practice_batting: bool = false # 불펜·훈련에서 내가 타석에 선다
var practice_take: bool = false # 상대 타자가 치지 않는다 (미트 훈련)
var challenge_mode := ""
var research_pitch: PitchTypeData
var challenge_done := false
var pitch_drill := false # 기술·구종 훈련은 미션만 채점하고 다음 공으로 넘어간다.
var _practice_info: Dictionary = {}

const STADIUM_SLOT_SCENE: PackedScene = preload("res://scenes/visual_slots/stadium_visual_slot.tscn")
const CHARACTER_SLOT_SCENE: PackedScene = preload("res://scenes/visual_slots/character_visual_slot.tscn")

const SPEEDS: Array[int] = [1, 2, 4]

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
const MITT_DELAY := 0.16
const CONTACT_LEAD := 0.04 # 정타 순간은 공이 홈플레이트에 닿기 0.04초 전(앞쪽 타격 지점). 사람은 공이 오는 걸 보고 조금 일찍 누른다
const LATE_SWING_SEC := 0.20
const CONTACT_VIEW_SEC := 0.2 # 맞는 순간을 타석 화면에서 보여준 뒤 카메라가 공을 따라 빠져나간다
var _in_mitt := false
var _pending_miss := {}
var _swing_already_attempted: bool = false
var _pickoff_count: int = 0
var _base_race: Dictionary = {} # 진행 중인 도루 또는 견제
var _ai_batter_decided: bool = false
var _ai_batter_will_swing: bool = false
var _ai_batter_swing_time: float = 0.0
var _swing_input_time: float = -1.0
var _early_swing: bool = false # 투구 동작 중에 휘둘렀다: 그 공은 헛스윙이다
var _throw_target: int = 0
var _throws: Array[Dictionary] = [] # 이번 타구에서 던진 송구들 {base, start, end}
var _run_speeds: Array[int] = [] # 시작할 때 타자·1·2·3루 주자의 주력
var _clips := {}
var _replay := preload("res://scripts/match3d/catch_replay.gd").new()
var _skip_slow := false
var _lead_before := 0
var _ceremony: HomeRunCeremony = null
var _caught_shown: bool = false
var _drop_shown: bool = false
var _miss_dive_shown: bool = false
var _super_zoomed: bool = false # 슈퍼 플레이 포구 순간 당기기를 한 번만 한다
var _wall_started: bool = false # 펜스 점프 동작을 시작했다 (성공 확정이 아니다)
var _wall_touched: bool = false # 글러브 접촉 순간을 처리했다
var _hit_power: float = -1.0 # 맞은 공의 빠르기 0~1. 음수면 꼬리를 그리지 않는다
var _board: Array[Array] = [] # 결과가 나온 뒤에도 달리는 주자 [지금 위치, 주력, 도착 루, 한 루 시간]
var _judged: int = 0 # 그중 아웃·세이프를 이미 알린 개수
var _live_paths: Array[Array] = []
var _defending: bool = false # 이번 타구를 사용자가 직접 수비하는지
var _running: bool = false # 우리 팀 안타: 주자에게 진루·귀루를 시킬 수 있다
var _held_runners: Dictionary = {} # 출발 루로 구분해 귀루를 지시한 주자만 자동 진루를 막는다.
var _cutoff: String = "" # 중계하러 나간 내야수
var _leg_secs: Array[float] = [] # 타자와 1~3루 주자가 한 루를 가는 시간
var _winning_start: int = -1 # 끝내기 득점을 한 주자가 있던 루
var _track_elapsed: float = 0.0
var _track_total_time: float = 1.0
var _pending_pitch_release_acc: float = 0.85

# GM 9이닝(연장 11회) 풀 매치 및 정규시즌 확정 연동 상태
var _is_gm_full_match: bool = false
var _match_finished: bool = false
var _matchup_dirty: bool = false
var _ball_down: bool = false
var _auto_ground_throw := false # 포구 뒤 자동 송구가 끝나야 기록과 판정을 확정한다.
var _out_calls := 0
var _last_out_at := -1.0
const OUT_INTERVAL := 0.55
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

# 커리어 실제 경기: 내 차례만 직접 하고 나머지는 관전(배속) 또는 자동
var _me: PlayerData = null # null이면 커리어 경기가 아님
var _watch_only: bool = false # 내가 안 나가는 우리 팀 경기를 관전 (모든 타석을 AI끼리, 보상 없음)
var _asked_tired: bool = false # 체력 25%에서 계속 던질지 한 번 물었다
const TIRED_ASK_ENERGY: float = 0.25
var _game: Dictionary = {}
var _match_token: int = 0
var _feats_shown: Array[String] = [] # 이번 경기에서 이미 알린 업적
var _my_line_start: Dictionary = {} # 경기 시작 전 내 시즌 기록 (오늘 기록 = 현재 - 시작)
var _pitch_stats: Dictionary = {}
var _locations: Dictionary = {}
var _pitch_use: Dictionary = {} # 오늘 내가 던진 구종별 횟수 (헛스윙은 한 번 더, 자동 이닝은 0.7) → 구종 가치 성장
var _last_use_pitch: PitchTypeData = null
var _spectating: bool = false # 우리 팀 공격을 AI끼리 진행
var _reward_rate := 1.0
var _auto_half: int = -1 # 자동으로 넘기는 중인 공격 번호
var _crisis_only: bool = false # 위기에서만 내가 던지기
var _spectate_wait: float = 0.0
var _shown_half: int = -1 # 이닝 교대 화면을 이미 보여준 공격 번호
var _half_wait: float = 0.0
var _introduced: PlayerData = null
const AUTO_PITCH_SEC: float = 1.8 # 내 타석에서 다음 공까지 쉬는 시간
var _steal_from: int = 0 # 다음 공에 뛰는 주자의 루. 투구 동작이 시작되면 출발한다
var _steal_clock: float = 0.0 # 도루 주자가 출발한 뒤 지난 시간
var _ai_pickoff_wait: float = -1.0 # 상대 투수가 견제하기까지 남은 시간
var _auto_pitch_wait: float = AUTO_PITCH_SEC

# 친구와 맞대결: 상대 투수의 공과 상대 타자의 스윙이 duel로 들어온다. null이면 혼자 하는 경기
var duel: DuelLink = null
var _duel_players: Array[Array] = [] # [[원정 투수, 타자], [홈 투수, 타자]]
var _duel_effort: Array[float] = [0.0, 0.0] # 원정·홈 투수가 쓴 힘
var _duel_pitch: Dictionary = {} # 상대가 던진 공 (내가 타자일 때)
var _duel_answer: Dictionary = {} # 상대 타자의 스윙 또는 지켜본 공 (내가 투수일 때)
var _duel_seed: int = 0
const DUEL_LAG := 0.15 # 투수 화면의 공은 이만큼 늦게 들어온다. 그동안 상대의 스윙이 도착한다


func _ready() -> void:
	_rng.randomize()
	duel = GameSession.duel if bullpen_team == null else null
	# 훈련은 표준 구장, 경기는 홈 팀 구장. 담장을 세우기 전에 정한다
	Ballparks.use("" if bullpen_team != null or duel != null else String(GameSession.active_game_dict.get("home", "")))
	build_environment(self)
	_setup_visual_slots()
	_setup_subsystems()
	field_tracker.relay_started.connect(func(target: Vector3) -> void:
		if _active_play_result.get("double_play",false):
			camera_rig.gently_pan_toward_ball(field_tracker.ball_position().lerp(target,0.45),0.06,true)
			camera_rig.punch_zoom(2.4,0.09,0.32))
	_setup_sample_matchup()
	_sync_all_hud()
	if _is_gm_full_match:
		var weekday: int = KboCalendar.day_to_date(_match_sim.league.season_year, _match_sim.league.current_day)["weekday"]
		var dusk := weekday == 6
		var night := weekday not in [0,6]
		stadium_slot.dress_park(_match_sim.league.get_team(_home_team_id),night,dusk)
		if GameSession.active_game_dict.has("gate"):
			var gate: Dictionary=GameSession.active_game_dict.gate
			var ratio:=float(gate.count)/float(gate.capacity)
			stadium_slot.set_occupancy(ratio)
			SoundManager.crowd_db=lerpf(-10,0,ratio)
		if night: light_night(self)
		else:
			if dusk:
				var sky := ($WorldEnvironment.environment.sky.sky_material as ProceduralSkyMaterial)
				sky.sky_horizon_color = Color("ffd4a0")
				sky.sky_top_color = Color("535999")
				$StadiumSunLight.light_color = Color("ffdfbd")
				$StadiumSunLight.rotation_degrees.x = -26
			StadiumVisualSlot.cloud_layer(self,dusk)
	else: StadiumVisualSlot.cloud_layer(self,false)
	_shown_half = inning * 2 + int(not is_top_inning)
	# 타격 효과는 처음 만들 때만 70ms쯤 걸리므로 경기를 여는 동안 땅 밑에서 미리 만든다
	camera_rig.fx.impact(Vector3.DOWN * 50.0, 1.0)
	_warm_looks()
	StadiumVisualSlot.dust(batter_slot)
	_introduce_batter()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_on_viewport_resized)


## 두 팀 선수의 얼굴과 장신구, 왼손 몸을 경기를 여는 동안 한 번씩 입혀 둔다. 처음 나올 때 멈칫하지 않게
func _warm_looks() -> void:
	StadiumVisualSlot.scuff()
	batter_slot.warm_other_hand()
	_replay.warm(self)
	if _match_sim != null:
		for team: GameSimulator.TeamGameState in [_match_sim._off, _match_sim._def]: # 지금 수비 팀을 나중에
			for p: PlayerData in team.lineup:
				batter_slot.fit_body(p)
			field_tracker.dress_roster(team.defense, team.pitcher)
	batter_slot.fit_body(current_batter)


func _on_viewport_resized() -> void:
	if camera_rig != null:
		camera_rig.refresh_viewport_aspect()
	if state != MatchState.BALL_IN_PLAY_TRACKING:
		call_deferred("_fit_batting_zone")


func _input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		_skip_slow = true


func _unhandled_input(event: InputEvent) -> void:
	if _match_finished or not (event is InputEventKey):
		return
	var kev: InputEventKey = event as InputEventKey
	if not kev.pressed or kev.echo:
		return
	if kev.keycode == KEY_ESCAPE:
		if hud != null and hud.menu_open():
			get_tree().paused = false
			hud.close_menu()
		elif _me != null:
			_on_menu_pressed()
		else:
			_on_exit_match_pressed()
		get_viewport().set_input_as_handled()
		return
	if kev.keycode == KEY_F and _me != null and not _me.is_pitcher():
		_on_speed_pressed()
		get_viewport().set_input_as_handled()
		return
	if _running:
		if kev.keycode == KEY_Q:
			_on_run_ordered(true)
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_E:
			_on_run_ordered(false)
			get_viewport().set_input_as_handled()
		return
	if _spectating or hud == null or hud.menu_open():
		return
	if is_user_batting:
		if kev.keycode == KEY_1:
			hud.select_swing_mode("BUNT")
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_2:
			if hud.swing_mode=="CONTACT": _repeat_mode("CONTACT")
			hud.select_swing_mode("CONTACT")
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_3:
			if hud.swing_mode=="POWER": _repeat_mode("POWER")
			hud.select_swing_mode("POWER")
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_SPACE or kev.keycode == KEY_ENTER:
			if state == MatchState.READY or state == MatchState.WINDUP or state == MatchState.PITCH_IN_FLIGHT:
				_swing_input_time = _pitch_elapsed if state == MatchState.PITCH_IN_FLIGHT else -1.0
				_on_user_swing_triggered(hud.swing_mode, hud.strike_zone_widget.pci_norm)
				get_viewport().set_input_as_handled()
		else:
			var aim_step: Vector2 = _wasd_dir(kev.keycode) * 0.22
			if aim_step != Vector2.ZERO:
				hud.strike_zone_widget.set_pci(hud.strike_zone_widget.pci_norm + aim_step, hud.strike_zone_widget.pci_radius_norm)
				get_viewport().set_input_as_handled()
	else:
		if kev.keycode >= KEY_1 and kev.keycode <= KEY_9:
			hud.trigger_pitch_hotkey(int(kev.keycode) - int(KEY_1))
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_SPACE or kev.keycode == KEY_ENTER:
			hud.trigger_selected_pitch()
			get_viewport().set_input_as_handled()
		else:
			var p_step: Vector2 = _wasd_dir(kev.keycode) * 0.20
			if p_step != Vector2.ZERO:
				hud.strike_zone_widget.set_pitch_target(hud.strike_zone_widget.pitch_target_norm + p_step)
				get_viewport().set_input_as_handled()


static func _wasd_dir(keycode: Key) -> Vector2:
	match keycode:
		KEY_A, KEY_LEFT:
			return Vector2(-1.0, 0.0)
		KEY_D, KEY_RIGHT:
			return Vector2(1.0, 0.0)
		KEY_W, KEY_UP:
			return Vector2(0.0, 1.0)
		KEY_S, KEY_DOWN:
			return Vector2(0.0, -1.0)
	return Vector2.ZERO


static func build_environment(parent: Node) -> void:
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
	env.ambient_light_energy = 0.62
	# 밝은 곳이 하얗게 날아가지 않게 눌러 주고 명암을 살린다
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.7
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 0.98
	if parent.is_inside_tree():
		parent.get_viewport().msaa_3d = Viewport.MSAA_2X if StadiumVisualSlot.detail else Viewport.MSAA_DISABLED
		StadiumVisualSlot.fit_resolution(parent.get_viewport())
	env_node.environment = env
	parent.add_child(env_node)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "StadiumSunLight"
	sun.light_color = Color("fff4e3")
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.14
	sun.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	parent.add_child(sun)
	if AthleteRig.enabled:
		var fill := DirectionalLight3D.new()
		fill.rotation_degrees = Vector3(-30, -148, 0)
		fill.light_energy = 0.45
		fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY # 하늘에 해가 하나 더 뜨지 않게
		parent.add_child(fill)


## 밤 경기: 하늘은 어둡고 운동장은 조명탑 불빛으로 밝다
static func light_night(parent: Node) -> void:
	var env: Environment = (parent.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sky: ProceduralSkyMaterial = env.sky.sky_material as ProceduralSkyMaterial
	sky.sky_top_color = Color("050a1c")
	sky.sky_horizon_color = Color("2b3856")
	sky.ground_horizon_color = Color("101a2c")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cbd6ea")
	env.ambient_light_energy = 0.5
	var light: DirectionalLight3D = parent.get_node("StadiumSunLight") as DirectionalLight3D
	light.light_color = Color("f2f6ff")
	light.light_energy = 1.15
	light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY # 밤하늘에 해가 비치지 않게
	light.rotation_degrees.x = -66.0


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
	batter_slot.position = Vector3(-BATTER_BOX_X, 0.0, 0.15)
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
	field_tracker.pivot_out.connect(_call_out)

	hud = MobileHudOverlay.new()
	hud.name = "MobileHudOverlay"
	add_child(hud)

	hud.control_mode_toggled.connect(_on_control_mode_toggled)
	hud.request_pitch_pressed.connect(_on_request_pitch_pressed)
	hud.swing_triggered.connect(_on_user_swing_triggered)
	hud.strike_zone_widget.swing_started.connect(func() -> void:
		_swing_input_time = _pitch_elapsed if state == MatchState.PITCH_IN_FLIGHT else -1.0
	)
	hud.strike_zone_widget.swing_checked.connect(func() -> void:
		if state==MatchState.PITCH_IN_FLIGHT and is_user_batting and not _swing_already_attempted:
			_swing_input_time = -1
			_checked = true
			hud.set_broadcast("체크 스윙","배트를 멈췄습니다"))
	hud.repeat_mode.connect(_repeat_mode)
	hud.swing_mode_selected.connect(_on_swing_mode_selected)
	hud.sign_requested.connect(_take_sign)
	hud.pitch_type_selected.connect(_on_pitch_type_selected)
	hud.pitch_target_updated.connect(_on_pitch_target_updated)
	hud.pitch_release_submitted.connect(_on_user_pitch_release_submitted)
	hud.exit_match_pressed.connect(_on_exit_match_pressed)
	hud.bullpen_change_requested.connect(_on_bullpen_change_requested)
	hud.skip_rest_requested.connect(_on_skip_rest_requested)
	hud.skip_attack_requested.connect(_skip_current_half)
	hud.mission_button_pressed.connect(_on_mission_button_pressed)
	hud.steal_requested.connect(_on_steal_requested)
	hud.pinch_hit_requested.connect(_on_pinch_hit_requested)
	hud.pinch_run_requested.connect(_on_pinch_run_requested)
	hud.ibb_requested.connect(_on_ibb_requested)
	hud.base_diamond_widget.base_tapped.connect(_on_pickoff_requested)
	hud.run_ordered.connect(_on_run_ordered)
	hud.base_diamond_widget.runner_ordered.connect(_on_run_ordered)
	hud.infield_in_toggled.connect(_on_infield_in_toggled)
	hud.speed_pressed.connect(_on_speed_pressed)
	hud.menu_pressed.connect(_on_menu_pressed)
	hud.leave_mound_pressed.connect(_confirm_leave_mound)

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

	if bullpen_team != null:
		is_user_batting = practice_batting
		_away_short = "타자"
		_home_short = "불펜"
		_apply_active_matchup_visuals(bullpen_team.primary_color, bullpen_team.secondary_color, bullpen_team.primary_color, bullpen_team.secondary_color)
		camera_rig.set_camera_mode(MatchCameraRig.CameraMode.BATTER_VIEW if practice_batting else MatchCameraRig.CameraMode.PITCHER_VIEW, 0.0)
		hud.set_bullpen_mode(_away_short, _home_short, current_batter)
		if practice_batting:
			hud.set_batting_mode(true)
			if not batting_lab.is_empty(): hud.set_free_batting()
	elif duel != null:
		_setup_duel()
	elif GameSession != null and GameSession.is_career_3d_mode and GameSession.career_mgr != null and not GameSession.active_game_dict.is_empty():
		_setup_career_match()
	# GM 모드에서 진입한 경우 양 팀 9인 라인업 + 선발 + 불펜 풀 매치 구성
	elif GameSession != null and GameSession.league != null and not GameSession.active_game_dict.is_empty():
		_setup_gm_full_match()
	else:
		current_pitcher = PlayerData.create_sample_pitcher("안우진")
		current_batter = PlayerData.create_sample_batter("김도영", "3B")
		_apply_active_matchup_visuals(p_color, p_accent, b_color, b_accent)

	fielders_data = _build_labeled_fielders(74)
	field_tracker.setup_fielders(fielders_data)
	if not _is_gm_full_match:
		field_tracker.set_team_colors(pitcher_slot.jersey_primary_color, pitcher_slot.jersey_accent_color, batter_slot.jersey_primary_color, batter_slot.jersey_accent_color)
		field_tracker.dress_roster({},current_pitcher)
	hud.populate_pitch_repertoire(_pitch_tiles(), current_pitcher.get_max_velocity_kmh() + PitchAndBatPhysics.form_velocity_bonus(current_pitcher.pitching_form))
	hud.strike_zone_widget.set_pci(Vector2.ZERO, PitchAndBatPhysics.get_pci_radius_norm(_in_moment(current_batter), hud.swing_mode))


func _build_labeled_fielders(base_rating: int) -> Array[Dictionary]:
	var arr: Array[Dictionary] = PitchAndBatPhysics.get_default_fielders(base_rating)
	for f: Dictionary in arr:
		var code: String = f.pos
		var player: PlayerData = current_pitcher if code == "P" else null
		if code != "P" and _is_gm_full_match:
			player = _match_sim._def.defense.get(code)
		if player == null:
			f.label = f.name
			continue
		# 로스터의 선수별 고유 편차를 유지하고 수비 훈련 효과도 함께 반영한다.
		var detail := RandomNumberGenerator.new()
		detail.seed = player.player_id.hash()
		f.label = player.display_name
		f.player_id = player.player_id
		f.team_id = player.team_id
		var mitt := _match_sim.gear_for(player, "fielding") if _match_sim else 0
		f.fielding = mini(99, player.fielding + mitt)
		f.stamina = player.stamina
		f.speed = player.speed
		f.height_cm = player.height_cm
		f.reaction = clampi(player.fielding + mitt + detail.randi_range(-9, 9), 1, 99)
		f.catching = clampi(player.fielding + mitt + detail.randi_range(-8, 8), 1, 99)
		f.arm = clampi(roundi(player.fielding * 0.7 + player.power * 0.3) + detail.randi_range(-12, 12), 1, 99)
	return arr


func _on_mission_button_pressed() -> void:
	hud.show_banner("미션: 안타 1개 또는 무실점 이닝", UiThemeHelper.COL_GOLD, 2.5)


func _setup_gm_full_match() -> void:
	_is_gm_full_match = true
	GameSession.live_match = true
	var lg: LeagueState = GameSession.league
	var g: Dictionary = GameSession.active_game_dict
	if g.get("fall",false): lg = GameSession.season_sim.autumn
	_set_match_teams(lg, g, lg.user_team_id)
	if GameSession.managed_game != null:
		_match_sim = GameSession.managed_game
		GameSession.managed_game = null
		_match_sim.order_call = ""
		_match_sim.defense_call = ""
		_match_sim.manager_team = ""
		_match_sim._resume_pa = false
		_pull_from_sim()
	else:
		GameSession.season_sim._daily_maintenance(lg.current_day)
		_match_sim = GameSimulator.new(lg)
		_match_sim.begin_game(g, true)
	_user_bench.clear()
	for p: PlayerData in RosterRules.get_active_roster(lg, lg.user_team_id, _match_sim.is_postseason_mode):
		if not p.is_pitcher() and not p.is_injured() and not _match_sim._participants.has(p) and lg.orders().get(p.player_id,"")!="rest":
			_user_bench.append(p)

	hud.set_gm_match_mode(true, _away_short, _home_short)
	hud.set_broadcast(_match_sim.conditions.label,Ballparks.current.get("note",""))
	_sync_gm_half_inning_matchup(true)


func _set_match_teams(lg: LeagueState, g: Dictionary, my_team_id: String) -> void:
	_game = g
	_away_team_id = String(g["away"])
	_home_team_id = String(g["home"])
	var away_t: TeamData = lg.get_team(_away_team_id)
	var home_t: TeamData = lg.get_team(_home_team_id)
	_away_short = away_t.short_name if away_t != null else _away_team_id
	_home_short = home_t.short_name if home_t != null else _home_team_id
	_user_is_home = (_home_team_id == my_team_id)


# =====================================================================
# 커리어 실제 경기
# =====================================================================

func _setup_career_match() -> void:
	_is_gm_full_match = true
	var st: CareerState = GameSession.career_mgr.state
	var saved: Dictionary = GameSession.load_match() # 자동 저장을 불러오기 전에 읽는다
	_me = st.player
	_watch_only = bool(saved.get("watch", false)) if not saved.is_empty() else GameSession.career_watch_only
	_set_match_teams(st.league, GameSession.active_game_dict, _me.team_id)

	var lg: LeagueState = st.league
	var futures: bool = not _watch_only and _me.roster_status != PlayerData.RosterStatus.FIRST_TEAM # 관전은 늘 1군 경기
	if futures:
		# 2군 경기 기록이 1군 시즌 기록에 섞이지 않도록 선수만 공유하는 임시 리그를 쓴다
		lg = LeagueState.new()
		lg.season_year = st.league.season_year
		lg.current_day = st.league.current_day
		lg.teams = st.league.teams
		lg.players = st.league.players
		lg.team_player_ids = st.league.team_player_ids
	_match_sim = GameSimulator.new(lg)
	_match_sim.is_futures = futures
	_match_sim.featured = null if _watch_only else _me # 관전 때는 나를 억지로 넣지 않는다
	_match_sim.set_career_condition(st)

	if saved.is_empty():
		_match_token = randi_range(1, 2_000_000_000)
		st.match_token = _match_token
		GameSession.autosave_career() # 이어하기의 바탕: 경기 시작 직전 상태
		_my_line_start = _my_line()
		_match_sim.begin_game(_game, true)
	else:
		_match_token = st.match_token
		_my_line_start = saved["line_start"] as Dictionary
		_match_sim.restore_snapshot(saved["sim"] as Dictionary)
		balls = int(saved["balls"])
		strikes = int(saved["strikes"])
		_crisis_only = bool(saved["crisis_only"])
		_pitch_stats = saved.get("pitch_stats", {})
		_locations = saved.get("locations",{})
		_pitch_use = saved.get("pitch_use", {}) as Dictionary
		_reward_rate = float(saved.get("reward_rate", 1.0))
	_feats_shown = _live_feats() # 이어하기 전에 이룬 것은 다시 알리지 않는다
	GameSession.live_match = true
	hud.set_gm_match_mode(true, _away_short, _home_short)
	hud.set_career_mode(not _me.is_pitcher())
	hud.set_speed_label(st.match_speed)
	_pull_from_sim()
	_sync_gm_half_inning_matchup(true)
	if balls == 0 and strikes == 0:
		_advance_to_user_moment()
	else:
		_refresh_career_matchup()
	if _match_finished:
		return
	if saved.is_empty() and not _watch_only:
		var big := BigGames.today(GameSession.career_mgr)
		if not big.is_empty():
			hud.show_feat("%s   목표  %s" % [big.title, big.goal])
	_save_match()


## 지금이 내가 직접 하거나 지켜볼 순간인지 (엔진이 타석마다 확인)
func _is_user_moment() -> bool:
	if _watch_only:
		return _auto_half != _half_id() # 관전: "이번 이닝 자동"을 고른 이닝만 빼고 모든 타석을 화면으로 보여 준다
	var mine: GameSimulator.TeamGameState = _user_team()
	var on_offense: bool = _match_sim._off == mine
	if not _me.is_pitcher():
		return on_offense and (mine.lineup[mine.batting_idx] == _me or (_me_can_steal() and _auto_half != _half_id()))
	if mine.pitcher != _me or _auto_half == _half_id():
		return false
	if on_offense:
		return mine.starter == _me and not _crisis_only
	if not _crisis_only:
		return true
	var close_late: bool = _match_sim._inning >= 7 and absi(_match_sim._home.runs - _match_sim._away.runs) <= 1
	return close_late or _match_sim._bases[1] != null or _match_sim._bases[2] != null


## 내가 루에 있고 앞 루가 비었으면 동료 타석을 보면서 도루를 지시할 수 있다
func _me_can_steal() -> bool:
	var b: Array = _match_sim._bases
	for i: int in [0, 1]:
		if b[i] != null and String(b[i]["pid"]) == _me.player_id and b[i + 1] == null and _match_sim._outs < 3:
			return true
	return false


func _half_id() -> int:
	return _match_sim._inning * 2 + (0 if _match_sim._is_top else 1)


func _advance_to_user_moment() -> void:
	_match_sim.set_situation(inning, is_top_inning, outs)
	_match_sim._bases = _runners.duplicate()
	var before: Array[int] = [_match_sim._away.runs, _match_sim._home.runs, _half_id()]
	var was_mine: bool = _me.is_pitcher() and _user_team().pitcher == _me
	var stopped: bool = _match_sim.play_until(_is_user_moment)
	_pull_from_sim()
	if not stopped:
		_finalize_career_match()
		return
	_auto_half = -1
	_refresh_career_matchup()
	if before[0] != away_runs or before[1] != home_runs:
		hud.show_banner("%s %d : %d %s" % [_away_short, away_runs, home_runs, _home_short], UiThemeHelper.COL_GOLD, 1.6)
	elif _me.is_pitcher() and not was_mine:
		hud.show_banner("등판!", UiThemeHelper.COL_GOLD, 1.6)


func _pull_from_sim() -> void:
	inning = _match_sim._inning
	is_top_inning = _match_sim._is_top
	outs = _match_sim._outs
	_runners = _match_sim._bases.duplicate()
	for i: int in range(3):
		bases[i] = _runners[i] != null
	_sync_runs_from_sim()


func _refresh_career_matchup() -> void:
	_sync_gm_half_inning_matchup(false)
	# 주루 판단이 필요하면 조금 더 기다려 준다
	_spectate_wait = 2.0 if _get_steal_base() > 0 and balls == 0 and strikes == 0 else 0.5


func _my_line() -> Dictionary:
	var lg: LeagueState = _match_sim.league
	return lg.get_pitching_line(_me.player_id).to_dict() if _me.is_pitcher() else lg.get_batting_line(_me.player_id).to_dict()


func _today_summary() -> Dictionary:
	var now: Dictionary = _my_line()
	for k: String in now.keys():
		now[k] = int(now[k]) - int(_my_line_start.get(k, 0))
	return now


## 지금 이 경기 안에서 이룬 업적. 상을 주고 저장하는 것은 경기가 끝난 뒤다(check_records, award_game).
func _live_feats() -> Array[String]:
	if _me == null or _watch_only or _match_sim.is_futures:
		return []
	return Achievements.reached(GameSession.career_mgr.state) + Achievements.game_feats(_me, _today_summary())


func _announce_feats() -> void:
	if _match_finished:
		return
	var fresh := _live_feats().filter(func(key: String) -> bool: return key not in _feats_shown)
	if fresh.is_empty():
		return
	_feats_shown.append_array(fresh)
	hud.show_feat("업적 달성   " + "  ·  ".join(fresh))
	SoundManager.play("homerun_fanfare")
	UiThemeHelper.pulse()


func _save_match() -> Error:
	if _me == null or _match_finished:
		return OK
	return GameSession.save_match({
		"token": _match_token, "balls": balls, "strikes": strikes, "crisis_only": _crisis_only,
		"reward_rate": _reward_rate, "pitch_use": _pitch_use, "pitch_stats": _pitch_stats, "locations": _locations, "line_start": _my_line_start, "sim": _snapshot_now(), "watch": _watch_only,
	})


func _snapshot_now() -> Dictionary:
	_match_sim.set_situation(inning, is_top_inning, outs)
	_match_sim._bases = _runners.duplicate()
	return _match_sim.to_snapshot()


var _result_stats := {}

func _finalize_career_match() -> void:
	if _match_finished:
		return
	_match_finished = true
	_spectating = false
	var mgr: CareerManager = GameSession.career_mgr
	# 퓨처스 출전 시 실제 1군 경기는 그대로 남겨 둔다.
	var old_firsts: Dictionary = mgr.state.progress.get("firsts",{}).duplicate()
	mgr.state.new_unlocks.clear()
	var big: Dictionary = {} if _watch_only else BigGames.today(mgr) # 순위와 연속 기록이 바뀌기 전에 정한다
	var result: Dictionary = _match_sim.finish_game(_game.duplicate() if _match_sim.is_futures else _game)
	if not _match_sim.is_futures:
		FuturesAndFinanceManager.record_home_game_ticket_revenue(mgr.state.league, _home_team_id)
	var line: Dictionary = _today_summary()
	var final_line := _my_line()
	var pitching := _me.is_pitcher()
	line.rate_change = ("ERA " if pitching else "타율 ") + _rate(_my_line_start,pitching) + " → " + _rate(final_line,pitching)
	line.reward_rate = _reward_rate
	line.big = big
	line.team_won = (home_runs > away_runs) == (_me.team_id == _home_team_id) and home_runs != away_runs
	line.pitch_use = _pitch_use
	var locations: Dictionary = mgr.state.progress.get("locations",{})
	for cell in _locations:
		locations[cell] = int(locations.get(cell,0))+int(_locations[cell])
	mgr.state.progress.locations = locations
	for key: String in _pitch_stats:
		var record := PitchLessons.research_record(mgr.state, int(key) as PitchTypeData.PitchCategory)
		for metric: String in _pitch_stats[key]:
			record[metric] = int(record.get(metric, 0)) + int(_pitch_stats[key][metric])
	var was_paid := bool(mgr.state.season_goal().paid)
	var msg: String = "우리 팀 경기 관전 · 성장 보상 없음" if _watch_only else mgr.apply_3d_appearance_result(line)
	_result_stats = line
	_result_stats.feats = mgr.state.new_unlocks.duplicate()
	if not was_paid and mgr.state.season_goal().paid:
		_result_stats.goal = mgr.state.progress["won_"+str(mgr.state.league.season_year)]
		UiThemeHelper.pulse()
	for milestone in mgr.state.progress.get("firsts",{}):
		if not old_firsts.has(milestone):
			_result_stats.first = milestone
			UiThemeHelper.pulse()
	_result_stats.bonus = result.log.get("bonus","")
	if not String(result.log.get("bonus","")).is_empty():
		msg += "\n" + String(result.log.bonus)
	GameSession.career_watch_only = false
	if int(line.get("w", 0)) > 0:
		msg = "승리 투수! " + msg
	elif int(line.get("sv", 0)) > 0:
		msg = "세이브! " + msg
	if _fooled > 0:
		msg += "\n타자 농락 %d번" % _fooled
	mgr.state.match_token = 0
	if not _watch_only:
		mgr.mark_played_today() # 하루는 "다음 날"을 눌러야 넘어간다
	GameSession.active_game_dict = {}
	GameSession.live_match = false
	GameSession.autosave_career()
	GameSession.clear_match()
	hud.set_spectating(true)
	hud.set_watch_mode(false)
	if _ceremony != null: # 끝내기 홈런은 세리머니를 다 보고 결과를 띄운다
		await _ceremony.finished
	_show_box_score(result["log"], msg)


func _show_box_score(record: Dictionary, msg: String) -> void:
	if state == MatchState.BALL_IN_PLAY_TRACKING and _active_play_result.get("result_label") in ["DOUBLE PLAY", "TRIPLE PLAY"]:
		await get_tree().create_timer(2.3).timeout
	var title: String = "%s  %d : %d  %s" % [_away_short, record.away_runs, record.home_runs, _home_short]
	var box := MobileHudOverlay.build_box_score(record, _away_short, _home_short)
	var items: Array = [["확인", _leave_match]]
	if not _match_sim.highlights.is_empty():
		items.push_front(["하이라이트",_highlights.bind(record,msg)])
	if not _match_sim.batting_chart.is_empty():
		items.push_front(["상세 기록", _show_batting_chart.bind(record, msg, true)])
	if _me == null:
		hud.show_menu(title, msg, items, box)
		return
	_result_stats.record = record
	var diff := int(record.home_runs)-int(record.away_runs)
	var winning := _match_sim._home if diff > 0 else _match_sim._away
	if diff != 0:
		_result_stats.star = _game_star(_match_sim.batting_chart.get(winning.team_id,{}),winning.appearances)
	_result_stats.margin = diff if _me.team_id == _match_sim._home.team_id else -diff
	_show_career_result(title,msg,items,box,_me,_match_sim.league.get_team(_me.team_id))


func _highlights(record: Dictionary,msg: String) -> void:
	_replay.reset()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",16)
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(666,360)
	list.add_theme_font_size_override("font_size",21)
	list.add_theme_constant_override("v_separation",32)
	list.get_v_scroll_bar().custom_minimum_size.x = 32
	row.add_child(list)
	var screen := Control.new()
	screen.custom_minimum_size = Vector2(412,360)
	row.add_child(screen)
	var label := UiThemeHelper.make_b_label("▶ 표시를 누르면 다시 봅니다",20,Color.WHITE)
	label.position = Vector2(16,20)
	screen.add_child(label)
	var map := LiveManageDialog.FieldMap.new()
	map.position = Vector2(10,70)
	map.size = Vector2(390,270)
	screen.add_child(map)
	var first := -1
	for event in _match_sim.highlights:
		var available := _clips.has(event.id)
		var idx := list.add_item(("▶  " if available else "    ")+event.text)
		if available and first<0: first=idx
	if first<0: first=0
	list.allow_reselect = true
	list.item_selected.connect(func(i: int) -> void:
		_replay.reset()
		var event: Dictionary = _match_sim.highlights[i]
		map.visible = not _clips.has(event.id)
		if map.visible:
			label.text = "주자 이동 다시보기" if event.has("after") else "경기 기록"
			map.replay(event)
			return
		label.text = "다시 보려면 같은 항목을 누르세요"
		var clip: Dictionary = _clips[event.id]
		if clip.has("frames"):
			_replay.frames = clip.frames.duplicate()
			_replay.play(screen,clip.wall,clip.kit)
		elif clip.has("drive"):
			_replay.drive(screen,clip)
		else:
			_replay.homer(screen,clip))
	hud.show_menu("경기 하이라이트","",[[ "박스 스코어",_show_box_score.bind(record,msg)]],row)
	if first>=0:
		list.select(first)
		list.ensure_current_is_visible()
		list.item_selected.emit(first)


func _coach_report(msg: String) -> void:
	var st := GameSession.career_mgr.state
	var cell := -1
	var weakness := 0
	for i in 9:
		var ab := int(_locations.get("ab"+str(i),0))
		var hits := int(_locations.get("h"+str(i),0))
		var cost := hits if _me.is_pitcher() else ab-hits
		if cost>weakness:
			cell = i
			weakness = cost
	var today := cell>=0
	if not today: cell = st.coach_cell()
	var zone := "기본" if cell<0 else str(["왼쪽 위","가운데 위","오른쪽 위","왼쪽 중간","정중앙","오른쪽 중간","왼쪽 아래","가운데 아래","오른쪽 아래"][cell])
	var note := "오늘 %d이닝 %d아웃 · 피안타 %d · 볼넷 %d"%[int(_result_stats.get("outs",0))/3,int(_result_stats.get("outs",0))%3,_result_stats.get("h",0),_result_stats.get("bb",0)] if _me.is_pitcher() else "오늘 %d타석 · %d안타 · %d삼진"%[_result_stats.get("pa",0),_result_stats.get("h",0),_result_stats.get("so",0)]
	if today:
		note += "\n%s 코스에서 %s %d회"%[zone,"피안타" if _me.is_pitcher() else "무안타 타석",weakness]
	else:
		note += "\n오늘은 뚜렷한 약점이 없어 시즌 기록을 참고했어요."
	note += "\n추천 훈련    "+zone+(" 제구" if _me.is_pitcher() else " 컨택")+"   ·   기력 3/회"
	var choices: Array = []
	if st.stamina_energy>=3 and st.stage==CareerState.Stage.PRO_SEASON and GameSession.load_match().is_empty():
		choices.append(["추천 훈련 시작",func() -> void:
			GameSession.is_career_3d_mode = false
			GameSession.live_match = false
			GameSession.set_meta("coach_cell",cell)
			get_tree().change_scene_to_file("res://scenes/ui/training_scene.tscn")])
	else: note += "\n정규 시즌 중 기력 3 이상일 때 훈련할 수 있어요."
	choices.append(["결과로 돌아가기",_show_box_score.bind(_result_stats.record,msg)])
	hud.show_menu("경기 후 코치 분석",note,choices)

func _show_career_result(title: String, msg: String, items: Array, box: GridContainer, player: PlayerData, team: TeamData) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation",16)
	var portrait := preload("res://scripts/ui/player_portrait.gd").new()
	portrait.custom_minimum_size = Vector2(148,185)
	row.add_child(portrait)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(box)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation",10)
	content.set_meta("postgame",true)
	content.add_child(row)
	if not _watch_only and not _result_stats.is_empty():
		_add_performance(content,player)
		if _result_stats.has("record") and not _match_sim.is_futures:
			items.insert(1,["코치 분석",_coach_report.bind(msg)])
		msg = ""
	var margin := int(_result_stats.get("margin",0))
	var tint := UiThemeHelper.ICE if margin == 0 else (Color("91F2CF") if margin>0 else Color("FFAE9D"))
	title = ("무승부" if margin == 0 else ("승리" if margin>0 else "패배")) + "    " + title
	if _result_stats.get("star","") != "":
		content.add_child(_result_label("오늘의 MVP    "+str(_result_stats.star),22,UiThemeHelper.COL_GOLD))
	hud.show_menu(title,msg,items,content,tint)
	if not AthleteRig.enabled or row.get_combined_minimum_size().x > hud.root_control.size.x - 24.0:
		portrait.hide()
	else:
		portrait.display(player,team)


func _add_performance(content: VBoxContainer, player: PlayerData) -> void:
	var stats := _result_stats
	var metrics := {"타석":stats.get("pa",0),"안타":stats.get("h",0),"홈런":stats.get("hr",0),"타점":stats.get("rbi",0),"볼넷":stats.get("bb",0),"삼진":stats.get("so",0)}
	if player.is_pitcher():
		var recorded := int(stats.get("outs",0))
		metrics = {"이닝":"%d.%d" % [recorded/3,recorded%3],"탈삼진":stats.get("so",0),"자책":stats.get("er",0),"피안타":stats.get("h",0),"볼넷":stats.get("bb",0),"투구 수":stats.get("pitches",0)}
	var headline := player.display_name + "   ·   " + str(stats.get("rate_change","오늘의 기록"))
	if int(stats.get("w",0)) > 0: headline += "    승리 투수"
	if int(stats.get("sv",0)) > 0: headline += "    세이브"
	if _fooled > 0: headline += "    타자 농락 %d회" % _fooled
	var feats: Array = stats.get("feats",[])
	if feats:
		_reward_tile(content,"★   업적   ·   "+"   ·   ".join(feats.slice(0,2))+("   외 %d개" % (feats.size()-2) if feats.size()>2 else ""),Color("795116"))
	elif stats.has("goal"):
		_reward_tile(content,"★   "+str(stats.goal)+("   ·   "+str(stats.first) if stats.has("first") else ""),Color("795116"))
	elif stats.has("first"):
		_reward_tile(content,"★   프로 "+str(stats.first)+"   ·   "+player.display_name,Color("795116"))
	else: content.add_child(_result_label(headline,21,Color.WHITE))
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation",8)
	content.add_child(strip)
	for key: String in metrics:
		var tile := PanelContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.add_theme_stylebox_override("panel",UiThemeHelper.b_box(UiThemeHelper.B_CARD,8,0))
		strip.add_child(tile)
		var cell := VBoxContainer.new()
		tile.add_child(cell)
		cell.add_child(_result_label(key,18,Color("b7cce6")))
		cell.add_child(_result_label(str(metrics[key]),30,UiThemeHelper.COL_GOLD if key in ["안타","홈런","탈삼진","타점"] else Color.WHITE))
	var rewards := HBoxContainer.new()
	rewards.add_theme_constant_override("separation",8)
	content.add_child(rewards)
	var tickets := int(stats.get("training_reward",0)) + int(stats.get("mission_clear",false))
	_reward_tile(rewards,"성장 2배권  +%d장   ·   %d%% 적용" % [tickets,roundi(float(stats.get("reward_rate",1.0))*100)],UiThemeHelper.COBALT)
	var big: Dictionary = stats.get("big",{})
	if not big.is_empty(): _reward_tile(rewards,"%s  +%d장" % [big.title,BigGames.TICKETS] if stats.get("big_clear",false) else "%s  목표 실패" % big.title,Color("795116") if stats.get("big_clear",false) else UiThemeHelper.B_CARD)
	if stats.get("mission_clear",false): _reward_tile(rewards,"미션 성공  +1장 포함",UiThemeHelper.B_CARD)
	if not String(stats.get("bonus","")).is_empty():
		_reward_tile(content,"성과급    "+String(stats.bonus),Color("795116"))
	var pitches: Array = stats.get("pitch_growth",[])
	if not pitches.is_empty():
		content.add_child(_result_label("구종 성장    "+"   ·   ".join(pitches),19,UiThemeHelper.COL_EMERALD))


func _result_label(value: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",tint)
	return label


func _reward_tile(parent: Container, value: String, tint: Color) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 42
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel",UiThemeHelper.b_box(tint,12,0))
	parent.add_child(panel)
	UiThemeHelper.montage(panel,3,0.18,4)
	panel.add_child(_result_label(value,22,Color.WHITE))
	panel.tree_entered.connect(UiThemeHelper.reveal.bind(panel),CONNECT_ONE_SHOT)


func _show_batting_chart(record: Dictionary, msg: String, away: bool) -> void:
	var team := _match_sim._away if away else _match_sim._home
	var title := "%s · 타석별 결과" % (_away_short if away else _home_short)
	var chart := MobileHudOverlay.build_batting_chart(_match_sim.batting_chart[team.team_id], maxi(9, record.away_line.size()), team.appearances)
	hud.show_menu(title, "", [
		[("%s 기록 보기" % (_home_short if away else _away_short)), _show_batting_chart.bind(record, msg, not away)],
		["박스 스코어", _show_box_score.bind(record, msg)]
	], chart)


func _on_speed_pressed() -> void:
	if _me == null:
		return
	var st: CareerState = GameSession.career_mgr.state
	st.match_speed = SPEEDS[(SPEEDS.find(st.match_speed) + 1) % SPEEDS.size()]
	hud.set_speed_label(st.match_speed)


func _on_menu_pressed() -> void:
	if duel != null:
		_show_duel_exit()
		return
	if _me == null or _match_finished:
		return
	var items: Array = [["계속하기", func() -> void: pass]]
	if _watch_only:
		items.append(["이번 이닝 자동", _skip_current_half])
	elif _me.is_pitcher():
		items.append(["이번 이닝 자동", _skip_current_half])
		items.append(["전부 직접 던지기" if _crisis_only else "위기에만 던지기", _toggle_crisis_only])
	items.append(["끝까지 자동", _on_skip_rest_requested])
	items.append(["저장하고 나가기", _leave_and_resume_later])
	get_tree().paused = true
	hud.show_menu("일시정지", "미션 · " + GameSession.career_mgr.get_active_mission_text(), items)


func _toggle_crisis_only() -> void:
	_crisis_only = not _crisis_only
	if _crisis_only:
		_reward_rate = minf(_reward_rate, 0.7)
	if state == MatchState.READY and balls == 0 and strikes == 0:
		_return_to_ready()


func _skip_current_half() -> void:
	if _match_finished:
		return
	var half_before := _half_id()
	await _settle_live_ball()
	if _match_finished or _half_id() != half_before:
		return
	if not is_user_batting:
		_reward_rate = minf(_reward_rate, 0.7)
	_auto_half = inning * 2 + (0 if is_top_inning else 1)
	_reset_count()
	_return_to_ready()


## 이미 맞은 타구의 결과는 버리지 않고 먼저 반영한다.
func _settle_live_ball() -> void:
	while not _base_race.is_empty() or _auto_ground_throw:
		await get_tree().process_frame
	if state == MatchState.BALL_IN_PLAY_TRACKING:
		_resolve_in_play_result()


## 경기 시작 전 자동 저장을 되불러 두고 나간다. 진행 상황은 경기 저장에 남아 있다.
func _leave_and_resume_later() -> void:
	await _settle_live_ball()
	if not _match_finished and (_save_match() != OK or GameSession.flush_match() != OK or not GameSession.load_autosave("career")):
		hud.show_banner("저장하지 못했어요. 저장 공간을 확인해 주세요", Color(1.0, 0.5, 0.4), 3.0)
		return
	_leave_match()


func _exit_tree() -> void:
	Ballparks.use("") # 다음에 여는 훈련장에 이 구장이 남지 않게
	SoundManager.crowd_db=0
	Engine.time_scale = 1.0
	get_tree().paused = false


## 관전 중에는 고른 배속으로, 직접 던질 때는 결과 화면만 조금 빠르게 흐른다.
## 타구가 살아 있거나 주자가 달리는 동안은 언제나 1배속: 주자는 자기 주력대로 보여야 한다.
func _update_time_scale() -> void:
	var spd: float = maxf(float(GameSession.career_mgr.state.match_speed), 1.0)
	var waiting_coach: bool = state == MatchState.READY and _spectate_wait > 0.5
	if _match_finished or (_spectating and waiting_coach) or state == MatchState.BALL_IN_PLAY_TRACKING or field_tracker.is_running() or _ceremony != null:
		spd = 1.0
	elif not _spectating:
		spd = minf(spd, 2.0) if state == MatchState.PLAY_RESULT_HOLD else 1.0
	Engine.time_scale = spd


func _user_team() -> GameSimulator.TeamGameState:
	return _match_sim._home if _user_is_home else _match_sim._away


func _sync_gm_half_inning_matchup(snap_camera: bool = false) -> void:
	if not _is_gm_full_match:
		return
	var lg: LeagueState = _match_sim.league
	var away_t: TeamData = lg.get_team(_away_team_id)
	var home_t: TeamData = lg.get_team(_home_team_id)
	# 초(top)=원정 공격/홈 수비, 말(bottom)=홈 공격/원정 수비
	is_user_batting = (is_top_inning != _user_is_home)
	_match_sim.set_situation(inning, is_top_inning, outs)
	current_batter = _match_sim._off.lineup[_match_sim._off.batting_idx]
	current_pitcher = _match_sim._def.pitcher
	# 스윙·타구 장면이 끝나기 전에 다음 타자로 바꾸면 동작이 끊기므로 화면 교체는 _return_to_ready로 미룬다
	_matchup_dirty = state == MatchState.PITCH_IN_FLIGHT or state == MatchState.BALL_IN_PLAY_TRACKING
	if _matchup_dirty:
		return

	var p_team: TeamData = home_t if is_top_inning else away_t
	var b_team: TeamData = away_t if is_top_inning else home_t
	_apply_active_matchup_visuals(
		p_team.primary_color if p_team != null else Color(0.5, 0.1, 0.2),
		p_team.secondary_color if p_team != null else Color.WHITE,
		b_team.primary_color if b_team != null else Color(0.1, 0.3, 0.7),
		b_team.secondary_color if b_team != null else Color.WHITE
	)
	hud.set_batting_mode(is_user_batting)
	if _me != null:
		_spectating = _watch_only or (_me.is_pitcher() and (is_user_batting or current_pitcher != _me)) or (not _me.is_pitcher() and current_batter != _me) # 강판 뒤 남은 볼카운트는 불펜 투수가 이어 던지는 걸 본다
		hud.set_spectating(_spectating)
	hud.populate_pitch_repertoire(_pitch_tiles(), _in_moment(current_pitcher).get_max_velocity_kmh() + PitchAndBatPhysics.form_velocity_bonus(current_pitcher.pitching_form))
	fielders_data = _build_labeled_fielders(74)
	field_tracker.setup_fielders(fielders_data)
	field_tracker.set_team_colors(pitcher_slot.jersey_primary_color, pitcher_slot.jersey_accent_color, batter_slot.jersey_primary_color, batter_slot.jersey_accent_color)
	if _is_gm_full_match:
		field_tracker.dress_roster(_match_sim._def.defense, current_pitcher)
		for base in range(1,4):
			if bases[base-1]:
				field_tracker.dress_runner(base,_get_runner_player(base))
	hud.strike_zone_widget.set_pci(Vector2.ZERO, PitchAndBatPhysics.get_pci_radius_norm(_in_moment(current_batter), hud.swing_mode))
	camera_rig.set_camera_mode(
		MatchCameraRig.CameraMode.BATTER_VIEW if is_user_batting else MatchCameraRig.CameraMode.PITCHER_VIEW,
		0.0 if snap_camera else 0.45
	)


func _apply_active_matchup_visuals(p_col: Color, p_acc: Color, b_col: Color, b_acc: Color) -> void:
	var p_num: int = current_pitcher.jersey_number()
	var b_num: int = current_batter.jersey_number()
	camera_rig.left_pitcher = current_pitcher.throws == PlayerData.Handedness.LEFT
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
	pitcher_slot.fit_body(current_pitcher)
	batter_slot.fit_body(current_batter)
	_wear_gear()
	batter_slot.play_idle()
	var receiver: PlayerData = _match_sim._def.defense.get("C") if _is_gm_full_match else null
	catcher_slot.configure(CharacterVisualSlot.CharacterRole.CATCHER, p_col, p_acc, false, receiver.jersey_number() if receiver else 22)
	if receiver != null:
		catcher_slot.fit_body(receiver)
	if umpire_slot != null:
		umpire_slot.configure(CharacterVisualSlot.CharacterRole.UMPIRE, Color(0.10, 0.12, 0.15), Color(0.85, 0.88, 0.92), false, 0)
	var is_left_bat: bool = (current_batter.bats == PlayerData.Handedness.LEFT)
	batter_slot.position = Vector3(BATTER_BOX_X if is_left_bat else -BATTER_BOX_X, 0.0, 0.15)
	batter_slot.rotation_degrees = Vector3(0.0, -90.0 if is_left_bat else 90.0, 0.0)


var _practice_pitches: int = 0
var _practice_effort: float = 0.0


func _energy_ratio() -> float:
	if bullpen_team != null:
		return 1.0
	var used: float = _practice_effort
	var limit: float = 66.0 + current_pitcher.stamina * 0.4
	if _is_gm_full_match:
		var team: GameSimulator.TeamGameState = _match_sim._def
		limit = float(team.starter_limit) if team.pitcher == team.starter else 18.0 + team.pitcher.stamina * 0.32
		used = team.workload
	return clampf(1.0 - used / limit, 0.0, 1.0)


func _update_energy() -> void:
	var energy: float = _energy_ratio()
	pitcher_slot.exhaustion = clampf(1.0 - energy * 2.0, 0, 1)
	hud.set_pitcher_energy(energy, _match_sim._def.pitch_count if _is_gm_full_match else _practice_pitches)
	hud.strike_zone_widget.set_command_radius(PitchAndBatPhysics.get_command_radius_norm(_in_moment(current_pitcher), energy, _get_selected_pitch()))


func _sync_all_hud() -> void:
	hud.update_scoreboard(away_runs, home_runs, inning, is_top_inning, balls, strikes, outs, bases)
	if not _matchup_dirty: # 플레이가 끝나기 전에 다음 타자 카드로 바꾸지 않는다
		var history := ""
		if _me != null and GameSession.career_mgr != null and not _watch_only and _me in [current_pitcher, current_batter]:
			var opponent := current_pitcher if _me == current_batter else current_batter
			history = GameSession.career_mgr.state.versus_line(opponent)
		hud.update_matchup(current_pitcher, current_batter, history)
		hud.set_pitcher_scouting(current_pitcher, _faced(current_pitcher))
	_update_energy()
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
		"windup": state == MatchState.WINDUP and not _match_finished,
		"is_batting": is_user_batting,
		"is_gm_match": _is_gm_full_match and _me == null,
		"base1": bases[0],
		"base2": bases[1],
		"base3": bases[2] and duel == null, # 맞대결의 수비 위치는 두 화면이 같아야 한다
		"outs": outs,
		"bench_batters": _get_available_bench_batters().size(),
		"bullpen_pitchers": _get_available_bullpen_pitchers().size(),
		"infield_in": _infield_in_active,
		"steal_base": _my_steal_base() if is_user_batting and _steal_from == 0 and duel == null else 0,
	})
	if duel != null:
		hud._request_pitch_btn.hide() # 공은 친구가 던진다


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


## 도루 지시. 주자는 다음 투구 동작에 맞춰 뛰고, 공이 포수에게 가면 송구와 경주한다.
## 타자가 치면 먼저 출발한 만큼 앞서 달린다(히트 앤 런). ai면 상대 주자가 뛴다.
func execute_steal_attempt(ai: bool = false) -> Dictionary:
	if state != MatchState.READY or is_user_batting == ai or _match_finished or _steal_from > 0:
		return {"executed": false, "safe": false, "from_base": 0, "to_base": 0}
	var from_base: int = _get_steal_base() if ai else _my_steal_base()
	if from_base == 0:
		return {"executed": false, "safe": false, "from_base": 0, "to_base": 0}
	_steal_from = from_base
	_steal_clock = 0.0
	if not ai:
		hud.set_broadcast("[도루] 다음 공에 %s 주자가 뜁니다 · 성공 예상 %d%%" % [_get_runner_player(from_base).display_name, roundi(_steal_odds(from_base) * 100.0)], "타자가 치면 먼저 출발한 만큼 앞서 갑니다.")
		_sync_context_actions()
	return {"executed": true, "from_base": from_base, "to_base": from_base + 1}


## 내가 지시할 수 있는 도루 주자. 커리어 타자는 나 자신만 뛰게 한다.
func _my_steal_base() -> int:
	if _me == null or _me.is_pitcher():
		return _get_steal_base()
	for base: int in [2, 1]:
		var r: Variant = _runners[base - 1]
		if bases[base - 1] and not bases[base] and r != null and String((r as Dictionary)["pid"]) == _me.player_id:
			return base
	return 0


func _steal_odds(base: int) -> float:
	var catcher := _fielder_data("C")
	var defense := 0.45 * float(catcher.get("arm", 60)) + 0.35 * float(catcher.get("fielding", 60)) + 0.20 * _catcher_glove()
	var odds: float = clampf(0.62 + (float(_get_runner_player(base).speed) - 70.0) * 0.009 - (defense - 60.0) * 0.004, 0.45, 0.92)
	if _match_sim: odds += _match_sim.gear_for(_get_runner_player(base), "steal") * 0.01
	return odds - (0.08 if base == 2 else 0.0) # 3루 도루는 더 까다롭다


## 공이 포수에게 간 뒤(볼·스트라이크) 뛰던 주자와 포수 송구가 경주한다. 성공률은 자동 경기와 같은 식이다.
func _steal_throw() -> void:
	var base := _steal_from
	_steal_from = 0
	if base == 0:
		return
	if _match_finished or outs >= 3 or not bases[base - 1] or bases[base]:
		field_tracker.clear_live_runners()
		return
	var success := _steal_odds(base)
	var run := _runner_sec(base)
	var head := minf(_steal_clock, run - 0.4)
	# 포수는 공을 빼서 던지는 데 1초는 걸린다. 그보다 빨리 닿는 주자는 산다
	var throw_sec := maxf(1.0, run - head + (0.08 if _rng.randf() < success else -0.45))
	_start_base_race(base, base + 1, run, throw_sec, false, head)


## 다음 공 전에 상대 주자가 뛸지, 상대 투수가 견제할지 정한다. 자동 경기의 _try_steal과 같은 기준이다.
func _plan_ai_baserunning() -> void:
	_ai_pickoff_wait = -1.0
	if _spectating or _match_finished or bullpen_team != null or duel != null:
		return
	if not is_user_batting:
		var base := _get_steal_base()
		if base == 0 or outs >= 2:
			return
		var speed: float = _get_runner_player(base).speed
		# 자동 경기는 타석마다 굴리므로 공마다로 나누면 약 1/4이다
		if _rng.randf() < GameSimulator.steal_urge(speed) / 4.0 * (0.5 if base == 2 else 1.0):
			_steal_from = base
	elif _get_steal_base() > 0:
		var runner: PlayerData = _get_runner_player(_get_steal_base())
		# 빠른 주자일수록 자주 견제하고, 같은 타석에서 견제할수록 덜 한다
		if _rng.randf() < 0.12 * lerpf(0.5, 1.5, float(runner.speed) / 100.0) / float(1 + _pickoff_count):
			_ai_pickoff_wait = 0.9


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
	return _match_sim.league.get_player(String((runner as Dictionary)["pid"]))


func _on_pickoff_requested(base: int) -> void:
	if duel != null:
		return
	if state == MatchState.BALL_IN_PLAY_TRACKING and hud.base_diamond_widget.throw_enabled:
		_throw_target = 0 if _throw_target == base else base
		hud.base_diamond_widget.selected = _throw_target
		hud.base_diamond_widget.queue_redraw()
		UiThemeHelper.pulse(14)
	elif state == MatchState.WINDUP and not is_user_batting and bases[base - 1]:
		_balk() # 투구 동작 중에 견제하면 보크
	else:
		execute_pickoff(base)


## 주자 반응이 늦어도 실제 태그가 닿기 전에는 아웃이 아니다.
func execute_pickoff(base: int, ai: bool = false) -> String:
	if state != MatchState.READY or is_user_batting != ai or _match_finished or not bases[base - 1]:
		return ""
	var timing := _pickoff_timing(base)
	_start_base_race(base, base, 1.23 if timing == "LATE" else 0.68, 0.75, timing == "WILD")
	if ai:
		hud.set_broadcast("[견제] 상대 투수가 %d루에 견제구를 던집니다." % base, "")
	return "PENDING"


func _pickoff_timing(base: int) -> String:
	var runner: PlayerData = _get_runner_player(base)
	var out_prob: float = 0.06 * lerpf(0.6, 1.4, float(current_pitcher.control) / 100.0) * lerpf(1.4, 0.6, float(runner.speed) / 100.0)
	out_prob /= float(1 + _pickoff_count) * (1.0 if base == 1 else 2.0)
	_pickoff_count += 1
	var roll: float = _rng.randf()
	return "LATE" if roll < out_prob else ("WILD" if roll > 0.985 else "EARLY")


## 다시보기에 그릴 타자의 유니폼·자세
func _batter_kit() -> Dictionary:
	return {"main": batter_slot.jersey_primary_color, "accent": batter_slot.jersey_accent_color, "number": batter_slot.jersey_number,
		"left": batter_slot.is_left_handed, "form": batter_slot.batting_form, "who": current_batter,
		"pos": batter_slot.position, "rot": batter_slot.rotation}


func _advance_steal_runner(delta: float) -> void:
	if _steal_from == 0:
		return
	_steal_clock += delta
	var runner := _get_runner_player(_steal_from)
	field_tracker.show_live_runner(_steal_from, _steal_from + minf(0.9, _steal_clock / _runner_sec(_steal_from)), runner.display_name, runner)


func _start_base_race(start: int, dest: int, run_sec: float, throw_sec: float, wild: bool, head: float = 0.0) -> void:
	var pickoff := start == dest
	var cover: String = ["1B", "SS", "3B"][dest - 1]
	_base_race = {"start": start, "dest": dest, "run": run_sec, "elapsed": head, "wild": wild, "cover": cover, "throw_sec": throw_sec}
	field_tracker.reset_fielders_to_home()
	_defending = false
	_running = false
	_board.clear()
	_show_wide_field()
	hud.set_controls_for_tracking(true)
	field_tracker.start_base_throw(cover, dest, throw_sec, pickoff)
	field_tracker.show_live_runner(start, start + (0.18 if pickoff else head / run_sec), _get_runner_player(start).display_name, _get_runner_player(start))
	camera_rig.gently_pan_toward_ball(field_tracker._get_base_world_pos(dest), 9.0)
	_enter_hold(maxf(run_sec - head, throw_sec) + 1.2)


func _advance_base_race(delta: float) -> void:
	var race := _base_race
	race.elapsed += delta
	var progress: float = minf(1.0, race.elapsed / race.run)
	var at: float = race.start + (0.18 * (1.0 - progress) if race.start == race.dest else progress)
	field_tracker.show_live_runner(race.start, at, "")
	if not race.wild and race.run - race.elapsed <= FieldPlayer.SLIDE_LEAD and absf(race.run - race.throw_sec) <= 0.65:
		field_tracker.slide_live_runner(race.start,race.start == race.dest)
	var board: Array[Array] = [[at, _get_runner_player(race.start).speed, progress < 1.0]]
	for base in [1, 2, 3]:
		if base != race.start and bases[base - 1]:
			board.append([float(base), 0, false])
	hud.base_diamond_widget.set_runners(board)
	if field_tracker.throw_in_progress():
		return
	field_tracker.in_hand = true
	field_tracker.set_ball_world_position(field_tracker.hand_position(race.cover, true))
	if race.wild or progress >= 1.0:
		_finish_base_race(false)
	elif field_tracker.try_tag(race.cover, race.start):
		_finish_base_race(true)


func _finish_base_race(tagged: bool) -> void:
	var start: int = _base_race.start
	var dest: int = _base_race.dest
	var wild: bool = _base_race.wild
	var runner := _get_runner_player(start)
	_base_race = {}
	var text := "SAFE"
	var message := "주자가 먼저 베이스에 닿았습니다."
	if tagged:
		text = "OUT"
		message = "%d루에서 주자를 태그했습니다." % dest
		bases[start - 1] = false
		_runners[start - 1] = null
		if _is_gm_full_match:
			_match_sim.league.get_batting_line(runner.player_id).cs += 1
		_record_runner_out()
		field_tracker.show_tag_contact(start)
	elif wild:
		text = "ERROR"
		message = "견제구가 빠졌습니다."
		if bases[2]:
			_score_run(_runners[2], null, false)
		bases = [false, bases[0], bases[1]]
		_runners = [null, _runners[0], _runners[1]]
		if _is_gm_full_match:
			_match_sim._def.errors += 1
			if _walked_off():
				_finalize_gm_match()
	elif dest != start:
		bases[start - 1] = false
		bases[dest - 1] = true
		_runners[dest - 1] = _runners[start - 1]
		_runners[start - 1] = null
		if _is_gm_full_match:
			_match_sim.league.get_batting_line(runner.player_id).sb += 1
	field_tracker.clear_live_runners()
	_sync_all_hud()
	if not wild:
		field_tracker.umpire_call(dest, tagged)
	SoundManager.play("umpire_call" if tagged else "mitt_pop")
	if not _match_finished:
		hud.show_banner(text, Color.GOLD, 1.2)
		hud.set_broadcast("", message)
		for base in [1, 2, 3]:
			if bases[base - 1]:
				_board.append([float(base), 0, base, 1.0])
		_enter_hold(1.4)


func _on_ibb_requested() -> void:
	execute_intentional_walk()


## 고의사구 즉시 처리 (수비 READY 상태에서 1루 비었거나 득점권 주자 시).
func execute_intentional_walk() -> bool:
	if state != MatchState.READY or is_user_batting or _match_finished:
		return false
	if bases[0] and not bases[1] and not bases[2]:
		return false
	_advance_runners_walk()
	_record_gm_plate_appearance("BB")
	_reset_count()
	hud.show_banner("INTENTIONAL WALK", Color(0.45, 0.84, 1.0, 1.0), 1.4)
	hud.set_broadcast("[고의사구] %s 타자를 1루로 거릅니다." % current_batter.display_name, "벤치 사인으로 고의사구를 선언했습니다.")
	if _is_gm_full_match and not is_top_inning and inning >= 9 and home_runs > away_runs:
		_finalize_gm_match()
	else:
		_advance_batter_order()
	_sync_all_hud()
	if _me != null and not _match_finished:
		_enter_hold(1.0)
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
	if _is_gm_full_match:
		_match_sim.league.get_batting_line(sub.player_id).g += 1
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
	_match_sim.add_chart_player(team, idx)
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
	if _is_gm_full_match:
		_match_sim.league.get_batting_line(sub.player_id).g += 1
	_sync_all_hud()
	hud.show_banner("대주자 투입: %s (주루 %d)!" % [sub.display_name, sub.speed], UiThemeHelper.COL_CYAN, 1.5)
	hud.set_broadcast("[대주자 작전] 빠른 발의 %s 선수가 루상에 투입됩니다!" % sub.display_name, "도루 성공률이 크게 상승합니다.")
	return true


func _on_bullpen_change_requested() -> void:
	if not _is_gm_full_match or _match_finished or state != MatchState.READY or is_user_batting:
		return
	var lg: LeagueState = _match_sim.league
	var my_bp: Array[PlayerData] = _get_available_bullpen_pitchers()
	_bullpen_choices.clear()
	_bullpen_list.clear()
	for rp: PlayerData in my_bp:
		_bullpen_choices.append(rp)
		var pl: PitchingLine = lg.get_pitching_line(rp.player_id)
		_bullpen_list.add_item("%s (%s) 구속%d/제구%d/구위%d/변화%d | 피로 %.0f%% | ERA %.2f" % [
			rp.display_name, rp.role_label(), rp.velocity, rp.control, rp.stuff, rp.movement, rp.fatigue, pl.era(),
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
	await _settle_live_ball()
	if not _match_finished:
		_auto_half = -1
		_reward_rate = 0.4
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
	if bullpen_team != null:
		bullpen_closed.emit()
		return
	if duel != null:
		_show_duel_exit()
		return
	if _is_gm_full_match and not _match_finished:
		_exit_dialog.popup_centered()
		return
	_leave_match()


func _on_confirm_exit() -> void:
	await _on_skip_rest_requested()
	_leave_match()


func _leave_match() -> void:
	if duel != null:
		GameSession.end_duel()
		get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn")
		return
	GameSession.is_career_3d_mode = false
	GameSession.live_match = false
	var dst: String = GameSession.return_scene_path if (GameSession != null and not GameSession.return_scene_path.is_empty()) else "res://scenes/ui/main_lobby_scene.tscn"
	get_tree().change_scene_to_file(dst)


func _on_control_mode_toggled(is_batting_mode: bool) -> void:
	is_user_batting = is_batting_mode
	if state == MatchState.READY:
		_set_batting_stance()
		camera_rig.set_camera_mode(
			MatchCameraRig.CameraMode.BATTER_VIEW if is_user_batting else MatchCameraRig.CameraMode.PITCHER_VIEW,
			0.45
		)
	if is_user_batting:
		hud.set_broadcast(
			"화면을 누르면 투구 · 공이 오면 아무 데나 눌러 스윙",
			"타석에 %s 선수가 들어섰습니다." % current_batter.display_name
		)
	else:
		hud.set_broadcast(
			"드래그로 조준 · 구종을 누르고 빨간 구간에서 한 번 더!",
			"마운드의 %s 투수가 사인을 교환합니다." % current_pitcher.display_name
		)
	_sync_context_actions()


func _on_pitch_type_selected(idx: int) -> void:
	selected_pitch_index = clampi(idx, 0, maxi(current_pitcher.pitch_repertoire.size() - 1, 0))
	_update_energy() # 구종마다 제구 범위가 다르다
	var motion := PitchAndBatPhysics.get_movement_m(current_pitcher,_get_selected_pitch())
	if current_pitcher.throws==PlayerData.Handedness.LEFT: motion.x *= -1
	hud.strike_zone_widget.preview_break = motion
	hud.strike_zone_widget.queue_redraw()


func _on_pitch_target_updated(target_norm: Vector2) -> void:
	user_pitch_target_norm = target_norm


func _on_request_pitch_pressed() -> void:
	if state != MatchState.READY or not is_user_batting or _match_finished or _spectating:
		return
	_start_ai_pitch_windup()


func _on_user_pitch_release_submitted(accuracy: float, grade_label: String) -> void:
	if state != MatchState.READY or is_user_batting or _match_finished:
		return
	user_pitch_target_norm = hud.strike_zone_widget.pitch_target_norm
	_pending_pitch_release_acc = accuracy
	if grade_label == "완벽": UiThemeHelper.pulse(18)
	hud.set_broadcast(
		"[릴리스 %s · 정확도 %d%%] %s" % [
			hud.pitch_release_gauge.release_hint(),
			int(round(accuracy * 100.0)),
			_get_selected_pitch().display_name,
		],
		"%s 투수, 와인드업에 들어갑니다!" % current_pitcher.display_name
	)
	_enter_windup()


## 상대 투수는 자기 성향대로 던진다: 좋아하는 칸, 볼카운트별 구종과 유인구 (PitchTendency)
var batting_lab: Dictionary = {}

var coach_target := Vector2.INF

func _choose_ai_pitch() -> void:
	if coach_target.is_finite():
		selected_pitch_index = PitchTendency.choose_pitch(current_pitcher, balls, strikes, _rng)
		user_pitch_target_norm = coach_target
		_pending_pitch_release_acc = 0.96
		return
	if not batting_lab.is_empty():
		selected_pitch_index = PitchTendency.choose_pitch(current_pitcher, balls, strikes, _rng) if batting_lab.real else _rng.randi_range(0,current_pitcher.pitch_repertoire.size()-1)
		match int(batting_lab.zone):
			0: user_pitch_target_norm = Vector2.ZERO
			1: user_pitch_target_norm = Vector2(-0.72,0.65)
			2: user_pitch_target_norm = Vector2(0.72,-0.65)
			3: user_pitch_target_norm = Vector2(_rng.randf_range(-0.9,0.9),_rng.randf_range(-0.9,0.9))
			_: user_pitch_target_norm = PitchTendency.choose_target(current_pitcher, balls, strikes, _rng, current_batter)
		_pending_pitch_release_acc = _rng.randf_range(0.66,0.95)
		return
	if challenge_mode == "derby":
		selected_pitch_index = 0
		var width := minf(0.70, 0.18 + _practice_pitches * 0.06)
		user_pitch_target_norm = Vector2(_rng.randf_range(-width, width), _rng.randf_range(-width, width))
		_pending_pitch_release_acc = 0.96
		return
	selected_pitch_index = PitchTendency.choose_pitch(current_pitcher, balls, strikes, _rng)
	user_pitch_target_norm = PitchTendency.choose_target(current_pitcher, balls, strikes, _rng, current_batter)
	# 상대 투수도 기억을 안다: 읽힌(진한) 칸과 세 번째 같은 구종은 한 번 다시 고른다
	var cell: int = StrikeZoneWidget.heat_cell(user_pitch_target_norm)
	if pitch_heat_owner == current_pitcher and cell >= 0 and _rng.randf() < batter_memory.heat[cell] * 0.6:
		user_pitch_target_norm = PitchTendency.choose_target(current_pitcher, balls, strikes, _rng, current_batter)
	if pitch_heat_owner == current_pitcher and batter_memory.streak >= 2 and int(_get_selected_pitch().category) == batter_memory.last_category and _rng.randf() < 0.5:
		selected_pitch_index = PitchTendency.choose_pitch(current_pitcher, balls, strikes, _rng)
	_pending_pitch_release_acc = _rng.randf_range(0.62, 0.96)


const BALK_CHANCE: float = 0.003 # 주자가 있을 때 위기관리·제구 50인 상대 투수가 보크를 범할 확률 (투구당)


## 위기관리와 제구가 낮을수록 주자를 신경 쓰다 보크를 잘 범한다 (스탯 0이면 1.6배, 100이면 0.4배)
static func balk_chance(p: PlayerData) -> float:
	return BALK_CHANCE * lerpf(1.6, 0.4, float(p.composure + p.control) / 200.0)


func _start_ai_pitch_windup() -> void:
	if duel != null:
		return
	if bases.has(true) and _rng.randf() < balk_chance(current_pitcher):
		_balk()
		return
	_choose_ai_pitch()
	hud.set_broadcast(
		"우리 팀 공격 관전 중 · 안타가 나오면 주루 지시" if _spectating else "탭으로 스윙 · 밀어서 방향 타격",
		"%s 투수가 셋 포지션에서 와인드업합니다." % current_pitcher.display_name
	)
	_enter_windup()


func _pitch_tiles() -> Array[PitchTypeData]:
	var shown: Array[PitchTypeData] = []
	var career := GameSession.career_mgr
	var records: Dictionary = career.state.progress.get("research", {}) if career != null and current_pitcher == career.state.player else {}
	if duel != null: records = _duel_research()
	for pitch: PitchTypeData in current_pitcher.pitch_repertoire:
		var rec: Dictionary = records.get(str(int(pitch.category)), {})
		if pitch.grade >= 85 and rec.has("type") or pitch.grade >= 99 and rec.has("signature"):
			var tile := PitchTypeData.create_preset(pitch.category, pitch.grade)
			if pitch.grade >= 99 and rec.has("signature"):
				tile.display_name = "★" + String(rec.signature).left(4)
			var offset := 4.0 if rec.get("type") == "fast" else (-3.0 if rec.get("type") == "break" else 0.0)
			tile.velocity_ratio += offset / current_pitcher.get_max_velocity_kmh()
			shown.append(tile)
		else:
			shown.append(pitch)
	return shown


func _get_selected_pitch() -> PitchTypeData:
	if research_pitch != null:
		return research_pitch
	if current_pitcher.pitch_repertoire.is_empty():
		return PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, 75)
	return current_pitcher.pitch_repertoire[clampi(selected_pitch_index, 0, current_pitcher.pitch_repertoire.size() - 1)]


func _enter_windup() -> void:
	if duel != null and not is_user_batting:
		duel.send({"k": "windup"})
	hud.focus_pitch(true)
	if _is_gm_full_match and balls==0 and strikes==0 and inning>=7 and absi(home_runs-away_runs)<=2 and (bases[1] or bases[2]):
		SoundManager.play("crowd_cheer",0.79,-8 if inning>=9 else -12)
	state = MatchState.WINDUP
	hud.strike_zone_widget.show_command_range = false
	hud.strike_zone_widget.queue_redraw()
	field_tracker.set_pitch_size(true)
	_ai_pickoff_wait = -1.0
	_steal_clock = 0.0
	if _steal_from > 0 and not is_user_batting:
		hud.set_broadcast("[도루] %d루 주자 스타트!" % _steal_from, "")
	var windup_dur: float = pitcher_slot.get_recommended_windup_sec()
	_state_timer = windup_dur
	hud.batter_intro.close()
	_swing_already_attempted = false
	_checked = false
	_early_swing = false
	hud.strike_zone_widget.clear_markers()
	hud.contact_feedback_card.hide()
	_foul_ball = {}
	pitcher_slot.play_pitch_windup(windup_dur)
	camera_rig.punch_zoom(1.6, windup_dur, 0.18)
	_set_batting_stance()
	_sync_context_actions()


func _release_active_pitch() -> void:
	pitcher_slot.play_pitch_release()
	if SoundManager != null:
		SoundManager.play("pitch_whoosh", _rng.randf_range(0.94, 1.06))
	var energy: float = _energy_ratio()
	var power: float = -1.0 if is_user_batting else hud.pitch_release_gauge.power
	var extra: float = 0.0 if is_user_batting else PitchAndBatPhysics.pitch_effort(power) - 1.0
	if _is_gm_full_match:
		_match_sim._add_pitches(1)
		_match_sim._def.extra_effort += extra * _match_sim.effort_factor(current_pitcher)
	else:
		_practice_pitches += 1
		if batting_lab.is_empty(): _practice_effort += (1.0 + extra) * (0.9 if current_pitcher.match_style == "이닝이터" else 1.0)
	if not _duel_pitch.is_empty():
		_practice_effort = _duel_pitch.effort
		selected_pitch_index = _duel_pitch.index
	_update_energy()
	var pitch: PitchTypeData = _get_selected_pitch()
	if _is_gm_full_match:
		_use_pitch(pitch)
		_count_pitch_stat("pitches")
	var release_pos: Vector3 = pitcher_slot.get_release_world_position()
	field_tracker.in_hand = false # 손을 떠나면 잘 보이는 크기로
	PitchAndBatPhysics.set_batter_zone(current_batter)
	var research: Dictionary = {}
	var career := GameSession.career_mgr
	if career != null and current_pitcher == career.state.player and (_me == current_pitcher or bullpen_team != null):
		research = career.state.progress.get("research", {}).get(str(int(pitch.category)), {})
	if duel != null:
		research = _duel_research().get(str(int(pitch.category)), {})
	_active_pitch_info = _duel_pitch.info if not _duel_pitch.is_empty() else PitchAndBatPhysics.compute_pitch_trajectory(
		_in_moment(current_pitcher),
		pitch,
		user_pitch_target_norm,
		_pending_pitch_release_acc,
		release_pos,
		_rng,
		power,
		energy,
		String(research.get("type", "")) if pitch.grade >= 85 else "",
		int(batting_lab.get("speed",0)), int(batting_lab.get("zone",4)) < 4
	)
	if pitch.grade >= 99 and research.has("signature") and _duel_pitch.is_empty():
		_active_pitch_info.pitch_name = "★ " + String(research.signature)
	field_tracker.set_ball_world_position(release_pos)
	# 회전축: 공이 휘는 방향 m을 만들려면 축은 (진행 방향 × m). 거의 안 휘는 구종은 진행 방향(자이로) 쪽으로 돈다
	var fly_dir: Vector3 = ((_active_pitch_info["plate_world"] as Vector3) - release_pos).normalized()
	var bm: Vector2 = _active_pitch_info["break_m"]
	var gyro: float = 1.0 - clampf(bm.length() / 0.35, 0.0, 1.0)
	var spin_axis: Vector3 = fly_dir.cross(Vector3(bm.x, bm.y, 0.0)).normalized() * (1.0 - gyro) + fly_dir * gyro
	if pitch.category == PitchTypeData.PitchCategory.KNUCKLEBALL:
		spin_axis = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
	field_tracker.set_spin(spin_axis, PitchTypeData.spin_rpm(pitch.category))
	catcher_slot.play_idle()
	if pitch_heat_owner != current_pitcher: # 투수가 바뀌면 기억과 칸 색은 처음부터
		pitch_heat_owner = current_pitcher
		batter_memory = BatterMemory.new()
	if duel != null:
		_send_duel_pitch()
	_active_pitch_info["deceive"] = batter_memory.deceive(_in_moment(current_batter), _active_pitch_info, pitch)
	batter_memory.note(current_batter.player_id, _active_pitch_info, pitch)
	hud.strike_zone_widget.zone_heat = batter_memory.heat
	hud.strike_zone_widget.queue_redraw()
	_practice_info = {"pitch": _active_pitch_info, "target": user_pitch_target_norm, "acc": _pending_pitch_release_acc, "selected": pitch}
	_pitch_elapsed = 0.0
	_in_mitt = false
	_pending_miss = {}
	camera_rig.play_release_fx(float(_active_pitch_info["speed_kmh"]))
	state = MatchState.PITCH_IN_FLIGHT

	# 투구 모드일 경우 AI 타자의 스윙 여부 사전 결정
	_ai_batter_decided = false
	_ai_batter_will_swing = false
	if (not is_user_batting or _spectating) and duel == null:
		_prepare_ai_batter_decision()

	if not _bunt_selected():
		var commit_at := _ai_batter_swing_time if _ai_batter_will_swing else -1.0
		batter_slot.play_bat_load(float(_active_pitch_info["flight_time_sec"])*0.7, commit_at)
	EventBus.pitch_released.emit(_active_pitch_info)


func _prepare_ai_batter_decision() -> void:
	_ai_batter_decided = true
	var dec: Dictionary = _active_pitch_info.get("deceive", {})
	var actual_zone: Vector2 = _active_pitch_info.actual_zone_norm + dec.get("aim_shift", Vector2.ZERO)
	var is_strike := absf(actual_zone.x) <= 1.0 and absf(actual_zone.y) <= 1.0
	var eye_ratio: float = clampf(float(current_batter.eye) / 100.0, 0.0, 1.0)
	var swing_prob: float = 0.72 if is_strike else lerpf(0.45, 0.14, eye_ratio)
	var profile := current_batter.play_profile()
	var edge := current_batter.matchup_edge(current_pitcher)
	var close := maxf(absf(actual_zone.x), absf(actual_zone.y)) < 1.16
	if strikes == 2:
		swing_prob += (0.12 if balls == 3 else 0.07) if close else -0.04
	elif balls == 3 and strikes == 0:
		swing_prob *= 0.22
	elif balls > strikes:
		swing_prob *= 1.10 if actual_zone.length() < 0.65 else 0.76
	elif balls == 0 and strikes == 0 and profile == "초구형":
		swing_prob += 0.14
	if not is_strike:
		swing_prob -= (0.07 if profile == "선구형" else 0.0) + edge * 0.04
	if strikes == 2 and close and profile in ["끈질김", "교타형"]:
		dec["aim_mult"] = float(dec.get("aim_mult", 1.0)) * 0.9
	if actual_zone.length() > 1.45:
		swing_prob *= 0.25
	swing_prob *= 1.0 + HotColdZones.SWING_EFFECT * HotColdZones.value_at(current_batter, actual_zone) # 강한 칸은 더 휘두른다
	if not is_strike:
		swing_prob += float(dec.get("chase", 0.0)) # 크게 속은 볼은 따라 나온다
	if _steal_from > 0 and is_user_batting and close:
		swing_prob = maxf(swing_prob, 0.9) # 뛰는 주자를 위해 공을 맞히러 간다 (히트 앤 런)
	_ai_batter_will_swing = _rng.randf() < clampf(swing_prob, 0.02, 0.97) and not practice_take
	var flight_time: float = float(_active_pitch_info["flight_time_sec"])
	var timing_jitter: float = _rng.randf_range(-0.20, 0.20) * lerpf(1.25, 0.65, float(current_batter.contact) / 100.0)
	if float(_active_pitch_info["power"]) >= 0.0:
		timing_jitter *= 1.0 + (float(_active_pitch_info["power"]) - 0.8) * 0.5 # 세게 던진 공일수록 타자가 타이밍을 놓친다
	timing_jitter *= 1.0 + maxf(0.0, float(_active_pitch_info["speed_kmh"]) - 145.0) / 30.0 # 빠른 공일수록 상대 타자도 늦는다
	timing_jitter += float(dec.get("timing_shift", 0.0)) # 예상 구속과 다르면 일찍·늦게 휘두른다
	var whiff := _match_sim.whiff_bonus(current_pitcher) if _match_sim else 0.0
	_active_pitch_info["miss_read"] = _ai_batter_will_swing and whiff > 0 and _rng.randf() < whiff
	_ai_batter_swing_time = maxf(flight_time - CONTACT_LEAD + timing_jitter, flight_time * 0.68)


## 스윙 종류에 따른 타격 커서 크기를 미리 보여준다.
func _bunt_selected() -> bool:
	return is_user_batting and not _spectating and hud.swing_mode == "BUNT"


func _set_batting_stance() -> void:
	if _bunt_selected():
		batter_slot.prepare_bunt()
	else:
		batter_slot.play_idle()


var _checked := false
var _cut := false
var _guess := -1

func _repeat_mode(id: String) -> void:
	if not is_user_batting or state!=MatchState.READY or _spectating or pitch_drill: return
	if (id=="CONTACT" and strikes==2) or id=="POWER": _auto_pitch_wait = maxf(_auto_pitch_wait,1.2)
	if id=="CONTACT" and strikes==2:
		_cut = not _cut
		hud.set_broadcast("커트 · 타격 범위 증가, 타구 속도 감소" if _cut else "컨택","")
	elif id=="POWER" and not current_pitcher.pitch_repertoire.is_empty():
		_guess += 1
		if _guess>=current_pitcher.pitch_repertoire.size(): _guess = -1
		hud.set_broadcast("노림수 해제" if _guess<0 else "노림수  "+current_pitcher.pitch_repertoire[_guess].display_name+"  ·  파워를 다시 눌러 변경","")

func _on_swing_mode_selected(swing_mode: String) -> void:
	if swing_mode!="CONTACT": _cut=false
	if swing_mode!="POWER": _guess=-1
	if current_batter == null:
		return
	if is_user_batting and state in [MatchState.READY, MatchState.WINDUP]:
		_set_batting_stance()
	hud.strike_zone_widget.set_pci(
		hud.strike_zone_widget.pci_norm,
		PitchAndBatPhysics.get_pci_radius_norm(_in_moment(current_batter), swing_mode)
	)
	if is_user_batting and state == MatchState.PITCH_IN_FLIGHT: # 공이 올 때 컨택·파워·번트 버튼을 눌러도 스윙
		_swing_input_time = _pitch_elapsed
		_on_user_swing_triggered(swing_mode, Vector2.INF)


func _on_user_swing_triggered(swing_mode: String, aim: Vector2) -> void:
	if not is_user_batting or _spectating or _match_finished:
		return
	if state == MatchState.READY or state == MatchState.WINDUP: # 공이 오기 전에 누르면 빈 스윙만 한다
		var spot: Vector2 = aim if aim.is_finite() else Vector2.ZERO
		batter_slot.play_bat_swing(swing_mode, Vector3.INF, hud.strike_zone_widget.swing_direction, spot)
		if state == MatchState.WINDUP and not _early_swing: # 투수가 던지기 시작한 뒤에 휘둘렀으면 그 공은 헛스윙
			_early_swing = true
			_swing_already_attempted = true
		return
	if state != MatchState.PITCH_IN_FLIGHT or _swing_already_attempted or _checked:
		return
	if _swing_input_time >= 0.0:
		_practice_info["aimed"] = aim.is_finite()
		if not aim.is_finite():
			aim = _ai_aim()
		_execute_swing(aim, swing_mode, hud.strike_zone_widget.swing_direction, _swing_input_time)


## 득점권 여부에 따른 특성(승부사)까지 반영한 선수
## 내 선수의 배트와 장갑은 산 등급의 색으로 보인다
func _wear_gear() -> void:
	var st := GameSession.career_mgr.state if GameSession.career_mgr != null else null
	var mine := st != null and st.player != null and current_batter == _me and _me != null and not _me.is_pitcher()
	batter_slot.show_gear(Gear.grade(st, "bat") if mine else 0, Gear.grade(st, "gloves") if mine else 0)


func _in_moment(p: PlayerData) -> PlayerData:
	var scoring: bool = bases[1] or bases[2]
	var q := PlayerTalent.in_moment(p, scoring, not scoring and not bases[0], _match_sim.bonus_for(p) if _match_sim else 0)
	if duel != null and p.match_style != "":
		if q == p: q = p.duplicate() as PlayerData
		q.match_style = p.match_style
		if p.match_style == "해결사" and scoring:
			q.contact = mini(100, q.contact + 2)
			q.power = mini(100, q.power + 2)
	if _match_sim and _me==null and not p.is_pitcher() and p.fatigue>45:
		if q==p: q=p.duplicate() as PlayerData
		q.speed=maxi(1,q.speed-int((p.fatigue-45)*0.2))
		q.contact=maxi(1,q.contact-int(maxf(0,p.fatigue-60)*0.14))
	if _match_sim and p==current_batter and current_pitcher:
		var seen := _match_sim.familiarity(p,current_pitcher)
		if seen>0:
			if q==p: q=p.duplicate() as PlayerData
			q.contact = mini(100,q.contact+seen*2)
	if p == _me and _match_sim and _match_sim.career_style != "":
		if q == p:
			q = p.duplicate() as PlayerData
		q.match_style = _match_sim.career_style
		var bat: Array = CareerState.BATTER_STYLES.get(q.match_style, []) as Array
		if not bat.is_empty() and (bat[4] != "clutch" or scoring):
			for key: String in (["contact", "power"] if bat[4] == "clutch" else [bat[4]]):
				q.set(key, mini(100, int(q.get(key)) + 2))
	if p == _me and _match_sim and not p.is_pitcher():
		for pair in [["안타 제조기","contact"],["장타 본능","power"],["찬스 메이커","eye"]]:
			if pair[0] in _match_sim.career_records and (scoring or pair[1] != "eye"):
				if q == p: q = p.duplicate() as PlayerData
				q.set(pair[1], mini(100, int(q.get(pair[1])) + 1))
	if p == _me and _match_sim:
		for key: String in _match_sim.gear:
			if key in ["power", "contact", "eye", "stuff", "movement", "control", "composure"]:
				if q == p: q = p.duplicate() as PlayerData
				q.set(key, mini(100, int(q.get(key)) + int(_match_sim.gear[key])))
	return q


func _execute_swing(pci_norm: Vector2, swing_mode: String, direction: Vector2 = Vector2.ZERO, input_time: float = -1.0) -> void:
	_swing_already_attempted = true
	hud.strike_zone_widget.set_pci(pci_norm, PitchAndBatPhysics.get_pci_radius_norm(_in_moment(current_batter), swing_mode))
	var zone: StrikeZoneWidget = hud.strike_zone_widget
	var plate: Vector3 = camera_rig.get_pitch_view_position(_active_pitch_info, 1.0, zone)
	var cam: Camera3D = camera_rig.camera
	var depth: float = (plate - cam.global_position).dot(-cam.global_basis.z)
	var aim: Vector3 = cam.project_position(zone.get_global_transform_with_canvas() * zone.norm_to_local(pci_norm), depth)
	batter_slot.play_bat_swing(swing_mode, aim, direction, pci_norm)
	if pitch_drill and challenge_mode.is_empty():
		return # 대결 훈련에서도 스윙만 보여 주고 미트 도착 시 한 번 채점한다.

	var flight_time: float = float(_active_pitch_info["flight_time_sec"])
	var timing_error: float = (input_time if input_time >= 0 else _pitch_elapsed) - (flight_time - CONTACT_LEAD)
	var plan := ""
	if is_user_batting and not _spectating and not pitch_drill:
		if swing_mode=="CONTACT" and _cut and strikes==2: plan="CUT"
		if swing_mode=="POWER" and _guess>=0 and _guess<current_pitcher.pitch_repertoire.size():
			plan = "READ" if current_pitcher.pitch_repertoire[_guess].category==_get_selected_pitch().category else "FOOLED"
	_active_pitch_info["approach"] = plan
	var eval: Dictionary = _duel_answer.eval if not _duel_answer.is_empty() else PitchAndBatPhysics.evaluate_swing(
		_in_moment(current_batter),
		_in_moment(current_pitcher),
		_active_pitch_info,
		pci_norm,
		timing_error,
		swing_mode,
		_rng,
		direction,
		timing_error >= MITT_DELAY + CONTACT_LEAD
	)
	if direction != Vector2.ZERO and swing_mode != "BUNT":
		eval["swing_label"] = PitchAndBatPhysics.direction_label(current_batter, direction)
	if plan!="": eval["swing_label"] = {"READ":"예측 성공","FOOLED":"예측 실패","CUT":"커트"}[plan]
	eval["contact_radius"] = hud.strike_zone_widget.pci_radius_norm * PitchAndBatPhysics.CONTACT_LIMIT
	var outcome: String = String(eval["outcome"])
	if duel != null and _duel_answer.is_empty(): # 타구까지 여기서 정해 두 화면이 같은 장면을 보게 한다
		_duel_answer = {"k": "swing", "t": timing_error + flight_time - CONTACT_LEAD, "aim": pci_norm, "dir": direction, "mode": swing_mode, "eval": eval, "play": _duel_play(eval, swing_mode)}
		duel.send(_duel_answer)
	_count_pitch_stat("swings")
	if outcome == "SWINGING_STRIKE":
		_count_pitch_stat("misses")
	var feedback := {"swing": true, "aim": pci_norm, "timing": timing_error, "outcome": outcome, "radius": eval["contact_radius"], "hit": eval}
	if pitch_drill:
		_practice_info.merge(feedback, true)
		return
	if outcome == "SWINGING_STRIKE":
		_pending_miss = feedback
		if _in_mitt:
			_finish_miss()
		return
	if not challenge_mode.is_empty() and outcome == "IN_PLAY":
		_practice_info.merge(feedback, true)
	else:
		_practice_done(feedback)
	var speed_kmh: float = float(_active_pitch_info["speed_kmh"])
	var pitch_name: String = String(_active_pitch_info["pitch_name"])

	if outcome == "FOUL" and swing_mode != "BUNT":
		var caught: Dictionary = _foul_fly(eval) if duel == null else _duel_answer.play
		if not caught.is_empty():
			_play_contact_fx(0.3)
			_active_batted_info = eval
			_start_wide_field_tracking(caught)
			return
	if outcome == "FOUL":
		if SoundManager != null:
			SoundManager.play("bat_foul")
		_play_contact_fx(0.1)
		_start_foul_ball(eval)
		hud.strike_zone_widget.show_pitch_result(_active_pitch_info["actual_zone_norm"] as Vector2, true)
		if strikes == 2 and swing_mode == "BUNT":
			_add_strike(true, "투스트라이크에서 번트 파울")
			return
		if strikes < 2:
			strikes += 1
		# 판정은 공이 파울 지역에 들어간 뒤에 보여 준다 (_process_foul_ball)
		var foul_zone: Vector2 = _active_pitch_info["actual_zone_norm"] as Vector2
		var is_strike: bool = bool(_active_pitch_info["is_strike"])
		_foul_ball["call"] = func() -> void:
			hud.show_contact_feedback(pitch_name, speed_kmh, foul_zone, is_strike, pci_norm, timing_error, eval)
			hud.show_banner("FOUL", Color(1.0, 0.82, 0.30, 1.0), 1.1)
			hud.set_broadcast(
				"[FOUL] %s %.1f km/h | 타구속도 %.1f km/h" % [pitch_name, speed_kmh, float(eval["exit_velocity_kmh"])],
				"배트 끝에 스치며 파울이 됩니다. (볼카운트 %dB-%dS)" % [balls, strikes]
			)
			_sync_all_hud()
		_enter_hold(FOUL_SHOW_SEC + 0.6)
		return

	# IN_PLAY: 타격 임팩트 사운드 + 카메라 셰이크 + 접점 피드백 카드 + 광각 트래킹
	hud.show_contact_feedback(pitch_name, speed_kmh, _active_pitch_info["actual_zone_norm"] as Vector2, bool(_active_pitch_info["is_strike"]), pci_norm, timing_error, eval)
	var hit_q: String = String(eval["hit_quality"])
	if SoundManager != null:
		if swing_mode == "BUNT":
			SoundManager.play("bat_bunt")
		elif eval.get("barrel","중심")!="중심":
			var jammed: bool = eval.barrel=="손잡이"
			SoundManager.play("bat_hit",0.78 if jammed else 1.21,-4.0)
			if is_user_batting: UiThemeHelper.pulse(22 if jammed else 12)
		elif hit_q == "PERFECT" or hit_q == "BARREL":
			SoundManager.play("bat_perfect", 1.04 if hit_q == "PERFECT" else 0.96)
			if is_user_batting:
				UiThemeHelper.pulse(42 if hit_q == "PERFECT" else 30)
		else:
			var impact := clampf((float(eval["exit_velocity_kmh"]) - 65.0) / 95.0, 0.0, 1.0)
			SoundManager.play("bat_hit", 0.86 + impact * 0.2, -5.0 + impact * 5.0)
	_play_contact_fx(0.15 if swing_mode == "BUNT" else (0.27 if eval.get("barrel","중심")!="중심" else 1.0 if hit_q == "PERFECT" else (0.75 if hit_q == "BARREL" else 0.4)))
	_active_batted_info = eval
	EventBus.bat_contact_made.emit(eval)
	_start_wide_field_tracking()


func _play_contact_fx(power: float) -> void:
	StadiumVisualSlot.dust(batter_slot)
	camera_rig.play_contact_fx(camera_rig.get_pitch_view_position(_active_pitch_info, 1.0, hud.strike_zone_widget), power)


func _show_wide_field(glide: bool = false) -> void:
	camera_rig.set_camera_mode(MatchCameraRig.CameraMode.WIDE_FIELD_TRACKING, -1.0 if glide else 0.0)
	field_tracker.set_tracking_visible(true)
	field_tracker.update_base_runners(bases)
	hud.base_diamond_widget.set_live(true, not is_user_batting)
	hud.set_run_buttons(_running and not _live_paths.is_empty())
	if _running: _show_runner_board()
	if _defending and not _live_paths.is_empty():
		_show_throw_options([])
		hud.set_broadcast("송구할 베이스를 누르세요", "노랑은 추천 · 같은 루를 다시 누르면 취소")


## 파울은 카메라를 움직이지 않고, 지금 화면에서 공만 날아가 사라진다.
const FOUL_SHOW_SEC: float = 1.2
var _foul_ball: Dictionary = {}


func _start_foul_ball(eval: Dictionary) -> void:
	var ev: float = maxf(float(eval["exit_velocity_kmh"]), 60.0) / 3.6
	var la: float = deg_to_rad(float(eval["launch_angle_deg"]))
	var spray: float = deg_to_rad(float(eval["spray_angle_deg"]))
	var flat: float = ev * cos(la)
	_foul_ball = {
		"pos": _active_pitch_info["plate_world"] as Vector3,
		"vel": Vector3(sin(spray) * flat, ev * sin(la), -cos(spray) * flat),
		"t": 0.0,
	}
	field_tracker.set_pitch_size(false)


func _process_foul_ball(delta: float) -> void:
	_foul_ball["t"] = float(_foul_ball["t"]) + delta
	var vel: Vector3 = _foul_ball["vel"]
	vel.y -= PitchAndBatPhysics.GRAVITY_MPS2 * delta
	var pos: Vector3 = (_foul_ball["pos"] as Vector3) + vel * delta
	if pos.y < 0.04: # 땅에 맞으면 약하게 튄다
		pos.y = 0.04
		vel.y = absf(vel.y) * 0.35
		vel *= Vector3(0.7, 1.0, 0.7)
	_foul_ball["pos"] = pos
	_foul_ball["vel"] = vel
	field_tracker.set_ball_world_position(pos)
	camera_rig.fx.trail_hit(pos, camera_rig.camera, field_tracker.ball_radius())
	if _foul_ball.has("call") and (is_foul_settled(pos) or float(_foul_ball["t"]) >= FOUL_SHOW_SEC):
		(_foul_ball["call"] as Callable).call()
		_foul_ball.erase("call")
	if float(_foul_ball["t"]) >= FOUL_SHOW_SEC:
		if _foul_ball.has("call"):
			(_foul_ball["call"] as Callable).call()
		_foul_ball = {}
		field_tracker.hide_ball()
		camera_rig.fx.clear_trail()


## 파울이 확정되는 순간: 포수 뒤(홈에서 4m)로 넘어갔거나, 파울 라인 밖에서 땅에 떨어지거나 15m 넘게 갔을 때
static func is_foul_settled(pos: Vector3) -> bool:
	if pos.z > 4.0: # 포수 뒤로 넘어간 공
		return true
	var outside: bool = absf(pos.x) > -pos.z + 0.3
	return outside and (pos.y < 0.3 or Vector2(pos.x, pos.z).length() > 15.0)


## 높이 뜬 파울을 야수가 잡을 수 있으면 그 결과를, 아니면 빈 값을 돌려준다.
func _foul_fly(eval: Dictionary) -> Dictionary:
	var spray: float = absf(float(eval["spray_angle_deg"]))
	if float(eval["launch_angle_deg"]) < 38.0 or spray <= 45.0 or spray > 100.0: # 뒤쪽 그물로 가는 공은 잡을 수 없다
		return {}
	_tire_fielders()
	var play: Dictionary = PitchAndBatPhysics.simulate_batted_ball_and_defense(eval, current_batter, fielders_data, _rng)
	var at: Vector3 = play["fielder_target"]
	# 파울 지역은 선에서 18m 정도까지만 있고 그 뒤는 관중석이다
	if play["result_code"] != "FLY_OUT" or absf(at.x) <= -at.z or (absf(at.x) + at.z) * 0.70710678 > 18.0:
		return {}
	play["result_label"] = "FOUL OUT"
	return play


## 이번 경기에 뛴 거리만큼 야수가 지친다: 화면에서 뛴 거리(field_tracker) + 자동으로 넘긴 타석에서 뛴 거리(경기 엔진)
func _tire_fielders() -> void:
	for f: Dictionary in fielders_data:
		var pid: String = f.get("player_id", "")
		f.run_m = float(field_tracker.run_m.get(pid, 0.0))
		if _match_sim != null and _match_sim._away != null:
			f.run_m += float(_match_sim._away.run_m.get(pid, 0.0)) + float(_match_sim._home.run_m.get(pid, 0.0))
	field_tracker.refresh_ranges(fielders_data)


func _start_wide_field_tracking(known_play: Dictionary = {}) -> void:
	_replay.reset()
	if _match_sim: _match_sim.start_play(_runners)
	_skip_slow = false
	_lead_before = (away_runs-home_runs) if is_top_inning else (home_runs-away_runs)
	field_tracker.set_pitch_size(false)
	if known_play.is_empty():
		if _match_sim: _active_batted_info["carry"] = _match_sim.conditions.carry
		_tire_fielders()
	if duel != null:
		_rng.seed = _duel_seed # 주자의 판단도 두 화면에서 같게
	_active_play_result = known_play if not known_play.is_empty() else _duel_answer.play if duel != null else PitchAndBatPhysics.simulate_batted_ball_and_defense(
		_active_batted_info,
		_in_moment(current_batter),
		fielders_data,
		_rng
	)
	var times: Array[float] = _active_play_result["trajectory_times"] as Array[float]
	_throw_target = 0
	_throws.clear()
	_judged = 0
	_out_calls = 0
	_last_out_at = -1.0
	_live_paths.clear()
	_track_elapsed = 0.0
	_track_total_time = maxf(times[times.size() - 1] if not times.is_empty() else 1.5, 0.7)
	if _active_play_result.has("home_run_time"):
		_track_total_time = _active_play_result.home_run_time

	_leg_secs = _runner_secs()
	_run_speeds.assign(range(4).map(func(b: int) -> int: return current_batter.speed if b == 0 else _get_runner_player(b).speed))
	_board.clear()
	var dead: bool = _active_play_result.get("ground_rule", false) # 인정 2루타는 주자가 정해진 만큼만 간다
	_defending = not dead and duel == null and not is_user_batting and not _spectating and _active_play_result.result_code in ["GROUND_OUT", "SINGLE", "DOUBLE", "TRIPLE", "FLY_OUT", "ERROR"]
	_running = not dead and duel == null and is_user_batting and (HIT_CODES.has(_active_play_result.result_code) or _active_play_result.result_code == "ERROR")
	_held_runners.clear()
	_plan_defense()

	_auto_ground_throw = false
	_caught_shown = false
	_drop_shown = false
	_miss_dive_shown = false
	_super_zoomed = false
	_wall_started = false
	_wall_touched = false
	_ball_down = false
	hud.set_controls_for_tracking(true)

	# 2. 담당 야수를 포구 지점으로 이동 (펜스 점프를 시도하는 야수는 발디딤 전까지 펜스로 달린다)
	field_tracker.reset_fielders_to_home()
	if _active_play_result.has("wall_attempt"):
		_run_to_wall(_active_play_result["wall_attempt"] as Dictionary)
	else:
		field_tracker.move_active_fielder(
			String(_active_play_result["fielder_pos"]),
			_active_play_result["fielder_target"] as Vector3,
			_track_total_time
		)
	var miss: Dictionary = _active_play_result.get("missed_dive", {})
	if not miss.is_empty(): # 놓칠 야수도 공 쪽으로 달려가 몸을 날린다
		field_tracker.move_active_fielder(String(miss["pos"]), miss["point"] as Vector3, float(miss["time"]))

	if _active_play_result.result_code in ["GROUND_OUT", "SINGLE", "DOUBLE", "TRIPLE", "FLY_OUT", "ERROR"]:
		for base: int in [1, 2, 3, 4]:
			var cover: Dictionary = _cover_player(base)
			if not cover.is_empty():
				field_tracker.cover_base(cover.pos, base, _cover_time(cover, base))
		_move_support()

	var quality: String = String(_active_batted_info["hit_quality"])
	var ev_kmh: float = float(_active_batted_info["exit_velocity_kmh"])
	var la_deg: float = float(_active_batted_info["launch_angle_deg"])
	hud.set_broadcast(
		"[%s] 타구속도 %.1f km/h | 발사각 %.1f° | 좌우각 %+.1f°" % [String(_active_batted_info.get("batted_type", "정타" if quality in ["PERFECT", "BARREL"] else "타격")), ev_kmh, la_deg, float(_active_batted_info["spray_angle_deg"])],
		"타구가 뻗어 나갑니다! 외야와 내야 수비수들이 일제히 움직입니다!"
	)
	state = MatchState.BALL_IN_PLAY_TRACKING
	# 타구 속도감: 빠를수록 굵은 꼬리와 집중선, 홈런은 화면이 번쩍이고 크게 흔들린다
	_hit_power = clampf((float(_active_batted_info.get("exit_velocity_kmh", 120.0)) - 110.0) / 60.0, 0.0, 1.0)
	var homer: bool = _active_play_result.result_code == "HOME_RUN"
	if homer and known_play.is_empty():
		camera_rig.fx.screen_flash(Color(1.0, 0.93, 0.6), 0.55)
		camera_rig.fx.speed_lines(1.0, Color(1.0, 0.82, 0.25))
		camera_rig.trigger_shake(0.18, 0.45)
	# 타석·투구 화면에서 공이 배트에 맞아 튀어 나가는 걸 잠깐 보여준 뒤 넓은 화면으로 간다
	if known_play.is_empty() and camera_rig.current_mode in [MatchCameraRig.CameraMode.BATTER_VIEW, MatchCameraRig.CameraMode.PITCHER_VIEW]:
		var play := _active_play_result
		get_tree().create_timer(CONTACT_VIEW_SEC).timeout.connect(func() -> void:
			if is_same(play, _active_play_result) and state == MatchState.BALL_IN_PLAY_TRACKING:
				if batter_slot.athlete != null:
					batter_slot.play_run_out()
				_show_wide_field(true)
				if _hit_power >= 0.4: # 카메라가 빠져나가는 동안 집중선으로 속도감을 준다
					camera_rig.fx.speed_lines(_hit_power * 0.8, Color(1.0, 0.82, 0.25) if homer else Color.WHITE)
		)
	else:
		_show_wide_field()
	var contact: Vector3 = _active_play_result.trajectory_points[0]
	field_tracker.in_hand = false
	# 친 공: 뜬공은 백스핀, 땅볼은 탑스핀으로 날아가는 방향의 옆축으로 돈다
	var hit_dir: Vector3 = Vector3(contact.x, 0.0, contact.z).direction_to(Vector3((_active_play_result.trajectory_points as Array).back().x, 0.0, (_active_play_result.trajectory_points as Array).back().z))
	field_tracker.set_spin(hit_dir.cross(Vector3.UP), 2000.0 * float(_active_batted_info.get("spin_y", 0.5)))
	field_tracker.set_ball_world_position(contact)
	camera_rig.gently_pan_toward_ball(contact, 9.0)
	pitcher_slot.hide()
	batter_slot.hide()
	catcher_slot.hide()
	umpire_slot.hide()
	_sync_context_actions()


func _process(delta: float) -> void:
	# 타격 시점 카메라는 포수·주심 바로 뒤에 있어 시야를 가리므로 숨긴다
	var is_batter_view: bool = camera_rig.current_mode == MatchCameraRig.CameraMode.BATTER_VIEW
	var wide: bool = camera_rig.current_mode == MatchCameraRig.CameraMode.WIDE_FIELD_TRACKING
	catcher_slot.visible = not is_batter_view and not wide
	umpire_slot.visible = not is_batter_view and not wide
	if current_batter != null:
		PitchAndBatPhysics.set_batter_zone(current_batter) # 존 높이는 타자 키에 따라 다르다
	if not wide and state != MatchState.BALL_IN_PLAY_TRACKING: # 존은 어느 카메라에서든 홈플레이트 위 실제 ABS 자리에
		_fit_batting_zone()
	batter_slot.visible = not wide
	# 타격 원은 평소 20%로 옅고, 공이 다가올수록 진해진다
	var opacity := 1.0
	if state in [MatchState.READY, MatchState.WINDUP]:
		opacity = 0.2
	elif state == MatchState.PITCH_IN_FLIGHT:
		opacity = lerpf(0.2, 1.0, smoothstep(0.0, _active_pitch_info.flight_time_sec, _pitch_elapsed))
	if hud.strike_zone_widget.pci_alpha != opacity:
		hud.strike_zone_widget.pci_alpha = opacity
		hud.strike_zone_widget.queue_redraw()
	pitcher_slot.visible = not wide
	if not _foul_ball.is_empty():
		_process_foul_ball(delta)
	if _me != null:
		_update_time_scale()
	if duel != null:
		_read_duel()
	match state:
		MatchState.READY:
			if duel != null:
				return
			if hud.menu_open() and not _match_finished: # 경기 결과는 확인을 누를 때까지 유지한다
				_half_wait -= delta
				if _half_wait <= 0.0:
					hud.close_menu()
					_introduce_batter()
			elif _spectating and not _match_finished:
				_spectate_wait -= delta
				if _spectate_wait <= 0.0:
					_start_ai_pitch_windup()
			elif is_user_batting and not _match_finished and not (_sub_dialog.visible or _exit_dialog.visible):
				_auto_pitch_wait -= delta
				if _ai_pickoff_wait > 0.0:
					_ai_pickoff_wait -= delta
					if _ai_pickoff_wait <= 0.0 and _get_steal_base() > 0:
						execute_pickoff(_get_steal_base(), true)
						return
				if _auto_pitch_wait <= 0.0: # 타자가 가만히 있어도 투수가 알아서 던진다
					_start_ai_pitch_windup()
		MatchState.WINDUP:
			if not field_tracker.in_hand:
				field_tracker.in_hand = true # 던지기 전에는 손에 쥘 수 있는 실제 크기
			field_tracker.hide_ball() # 손·글러브 안에 쥔 공은 보이지 않는다. 손을 떠나는 순간부터 보인다
			_advance_steal_runner(delta)
			_state_timer -= delta
			if _state_timer <= 0.0 and (duel == null or not is_user_batting or not _duel_pitch.is_empty()):
				_release_active_pitch()
		MatchState.PITCH_IN_FLIGHT:
			_advance_steal_runner(delta)
			_process_pitch_in_flight(delta)
		MatchState.BALL_IN_PLAY_TRACKING:
			_process_ball_tracking(delta)
		MatchState.PLAY_RESULT_HOLD:
			if not _base_race.is_empty():
				_advance_base_race(delta)
				return
			_advance_board(delta)
			if camera_rig.current_mode == MatchCameraRig.CameraMode.WIDE_FIELD_TRACKING and _ceremony == null:
				camera_rig.gently_pan_toward_ball(field_tracker.ball_position(), delta, field_tracker.in_hand)
			_state_timer -= delta
			if _state_timer <= 0.0:
				if duel != null and not _settle_duel():
					return
				_return_to_ready()


# 헛스윙 시점의 조준과 타이밍을 보존하고 포구가 끝난 뒤 한 번만 판정한다.
func _finish_miss() -> void:
	if duel != null:
		_rng.seed = _duel_seed
	var feedback := _pending_miss
	_pending_miss = {}
	_practice_done(feedback)
	var zone: Vector2 = _active_pitch_info.actual_zone_norm
	var pitch_name: String = _active_pitch_info.pitch_name
	var speed: float = _active_pitch_info.speed_kmh
	hud.strike_zone_widget.show_pitch_result(zone, true)
	hud.show_contact_feedback(pitch_name, speed, zone, _active_pitch_info.is_strike, feedback.aim, feedback.timing, feedback.hit)
	if not batting_lab.is_empty():
		_enter_hold(0.55)
		return
	_use_pitch(_last_use_pitch)
	var fool: String = String((_active_pitch_info.get("deceive", {}) as Dictionary).get("label", "")) if not is_user_batting else ""
	if not fool.is_empty():
		hud.show_banner(fool, Color(1.0, 0.82, 0.3), 1.0)
		if _me != null and current_pitcher.player_id == _me.player_id:
			_fooled += 1
	_add_strike(true, "%s %.1f km/h에 헛스윙! (타이밍 오차 %+.2f초)" % [pitch_name, speed, feedback.timing], _dropped_third())


func _process_pitch_in_flight(delta: float) -> void:
	var flight_time: float = float(_active_pitch_info["flight_time_sec"])
	_pitch_elapsed += delta * (flight_time / (flight_time + DUEL_LAG) if duel != null and not is_user_batting else 1.0)
	var t_norm: float = minf(_pitch_elapsed / maxf(flight_time, 0.1), 1.0)
	var ball_pos: Vector3 = camera_rig.get_pitch_view_position(_active_pitch_info, t_norm, hud.strike_zone_widget)
	var mitt_ok: bool = catcher_slot.visible and catcher_slot.athlete != null
	if not _in_mitt:
		if mitt_ok:
			# 미트는 화면에 보이는 공이 도착하는 자리로 간다 (타석 화면은 공 위치를 보기 좋게 옮겨 그린다)
			catcher_slot.receive_pitch(camera_rig.get_pitch_view_position(_active_pitch_info, 1.0, hud.strike_zone_widget), t_norm)
			if _pitch_elapsed > flight_time:
				var into := clampf((_pitch_elapsed-flight_time)/MITT_DELAY,0,1)
				ball_pos = ball_pos.lerp(catcher_slot.athlete.hand_world(true),into)
		field_tracker.set_ball_world_position(ball_pos, false, delta)
		camera_rig.fx.trail_ball(ball_pos, camera_rig.camera)
	elif mitt_ok:
		catcher_slot.athlete.glove_open = 0.3 # 공이 들어오면 미트를 오므린다 (공은 주머니에 보인다)
		field_tracker.set_ball_world_position(catcher_slot.athlete.hand_world(true), false, delta) # 공은 미트 속에 남는다

	if is_user_batting and not _in_mitt:
		var zone: StrikeZoneWidget = hud.strike_zone_widget
		var local: Vector2 = zone.get_global_transform_with_canvas().affine_inverse() * camera_rig.camera.unproject_position(ball_pos)
		zone.update_live_ball(zone.local_to_norm_unclamped(local), t_norm)
	if (not is_user_batting or _spectating) and _ai_batter_decided and _ai_batter_will_swing and not _swing_already_attempted and _pitch_elapsed >= _ai_batter_swing_time:
		var ai_pci: Vector2 = _ai_aim()
		var profile := current_batter.play_profile()
		var power_chance := 0.5 if profile == "장타형" else 0.30
		if balls > strikes:
			power_chance += 0.14
		var strong := current_batter.power >= 75 and strikes < 2 and _rng.randf() < power_chance
		var intent := Vector2.ZERO
		if profile in ["당겨치기", "밀어치기"] and strikes < 2 and _rng.randf() < 0.34:
			intent.x = 1.0 if (profile == "당겨치기") == (current_batter.bats == PlayerData.Handedness.LEFT) else -1.0
		_execute_swing(ai_pci, "POWER" if strong else "CONTACT", intent)
		return

	if not is_user_batting and not _swing_already_attempted and _duel_answer.get("k") == "swing" and _pitch_elapsed >= _duel_answer.t:
		_execute_swing(_duel_answer.aim, _duel_answer.mode, _duel_answer.dir, _duel_answer.t)
		return

	if not _in_mitt and _pitch_elapsed >= flight_time + MITT_DELAY:
		_in_mitt = true
		hud.strike_zone_widget.show_ball_marker = false
		hud.strike_zone_widget.queue_redraw()
		if pitch_drill:
			field_tracker.hide_ball()
			state = MatchState.PLAY_RESULT_HOLD
			_practice_done({"swing": _swing_already_attempted})
			return
		if not mitt_ok:
			field_tracker.hide_ball()
		if SoundManager != null:
			var pace := clampf((float(_active_pitch_info["speed_kmh"]) - 105.0) / 55.0, 0.0, 1.0)
			SoundManager.play("mitt_pop", 0.85 + 0.3 * pace, -6.0 + 7.0 * pace)
			if not is_user_batting and pace >= 0.8 and mitt_ok:
				UiThemeHelper.pulse(16)
		if camera_rig.current_mode in [MatchCameraRig.CameraMode.BATTER_VIEW, MatchCameraRig.CameraMode.PITCHER_VIEW]:
			hud.show_pitch_speed(float(_active_pitch_info["speed_kmh"]))
		EventBus.pitch_reached_plate.emit(_active_pitch_info)
	if _in_mitt and not _pending_miss.is_empty():
		_finish_miss()
		return
	# 포구 이후에는 직접 조작하는 타자에게만 헛스윙 입력을 허용한다.
	var grace := LATE_SWING_SEC if is_user_batting and not _spectating and not _early_swing else 0.0
	if _in_mitt and _pitch_elapsed >= flight_time + MITT_DELAY + grace and not hud.strike_zone_widget.swing_pending():
		if duel != null:
			if is_user_batting:
				duel.send({"k": "take", "early": _early_swing})
			elif _duel_answer.get("k") == "take":
				_early_swing = _duel_answer.early
			else:
				return # 상대의 스윙을 기다린다
			_rng.seed = _duel_seed
		var is_strike: bool = bool(_active_pitch_info["is_strike"])
		var speed_kmh: float = float(_active_pitch_info["speed_kmh"])
		var pitch_name: String = String(_active_pitch_info["pitch_name"])
		hud.strike_zone_widget.show_pitch_result(_active_pitch_info["actual_zone_norm"] as Vector2, is_strike)
		hud.show_contact_feedback(pitch_name, speed_kmh, _active_pitch_info["actual_zone_norm"] as Vector2, is_strike, Vector2.ZERO, 0.0, {})
		_practice_done({"swing": _early_swing})
		if not batting_lab.is_empty():
			_enter_hold(0.55)
			return
		if _early_swing:
			_add_strike(true, "%s %.1f km/h — 너무 일찍 휘둘렀습니다!" % [pitch_name, speed_kmh])
		elif PitchAndBatPhysics.hits_batter(current_batter, _active_pitch_info["actual_zone_norm"] as Vector2):
			_hit_by_pitch()
		elif is_strike:
			_add_strike(false, "%s %.1f km/h 스트라이크 존 꽂힙니다!" % [pitch_name, speed_kmh])
		else:
			_add_ball("%s %.1f km/h 존을 벗어나는 볼!" % [pitch_name, speed_kmh])


## 내 투수가 실제 경기에서 던진 구종을 센다. 직접 던지면 1, 자동 이닝이나 승부처만 하기의 자동 투구는 0.7.
func _count_pitch_stat(metric: String) -> void:
	if not _is_gm_full_match or _watch_only or _me == null or current_pitcher != _me or _last_use_pitch == null:
		return
	var key := str(int(_last_use_pitch.category))
	var stats: Dictionary = _pitch_stats.get(key, {})
	stats[metric] = int(stats.get(metric, 0)) + 1
	_pitch_stats[key] = stats


func _use_pitch(pitch: PitchTypeData) -> void:
	_last_use_pitch = pitch
	if pitch == null or _me == null or _watch_only or not _me.is_pitcher() or current_pitcher == null or current_pitcher.player_id != _me.player_id:
		return
	var auto: bool = _crisis_only or _auto_half == inning * 2 + (0 if is_top_inning else 1)
	var key := str(int(pitch.category))
	_pitch_use[key] = float(_pitch_use.get(key, 0.0)) + (0.7 if auto else 1.0)


## 타격 화면의 존을 홈플레이트 위 실제 스트라이크존 자리와 크기에 맞춘다. 그래야 타자 몸과 존이 맞는다.
func _fit_batting_zone() -> void:
	var zone: StrikeZoneWidget = hud.strike_zone_widget
	var to_local: Transform2D = (zone.get_parent() as CanvasItem).get_global_transform_with_canvas().affine_inverse()
	var a: Vector2 = to_local * camera_rig.camera.unproject_position(PitchAndBatPhysics.zone_norm_to_world(Vector2(-1.0, 1.0)))
	var b: Vector2 = to_local * camera_rig.camera.unproject_position(PitchAndBatPhysics.zone_norm_to_world(Vector2(1.0, -1.0)))
	var r: Rect2 = Rect2(a, Vector2.ZERO).expand(b)
	r = r.grow_individual(r.size.x * 0.17 / 0.66, r.size.y * 0.17 / 0.66, r.size.x * 0.17 / 0.66, r.size.y * 0.17 / 0.66) # 칸 안쪽 여백(17%) 만큼 키워야 그려지는 존이 실제 존과 같다
	zone.custom_minimum_size = Vector2.ZERO # 최소 크기가 있으면 오른쪽 아래로 커져 홈플레이트와 어긋난다
	zone.position = r.position
	zone.size = r.size


## 훈련 화면에 공 하나의 결과를 알린다
func _practice_done(extra: Dictionary) -> void:
	if bullpen_team == null or _practice_info.is_empty():
		return
	var info: Dictionary = _practice_info.merged(extra)
	_practice_info = {}
	practice_pitch.emit(info)


## 타자가 능력치대로 공을 겨눈 자리
func _ai_aim() -> Vector2:
	if _active_pitch_info.get("miss_read", false):
		var target: Vector2 = _active_pitch_info.actual_zone_norm
		return target + Vector2(0, 1.1 if target.y < 0 else -1.1)
	var dec: Dictionary = _active_pitch_info.get("deceive", {})
	var err: float = PitchAndBatPhysics.get_ai_aim_error(_in_moment(current_batter), _in_moment(current_pitcher), _active_pitch_info) * float(dec.get("aim_mult", 1.0))
	return (_active_pitch_info["actual_zone_norm"] as Vector2) + (dec.get("aim_shift", Vector2.ZERO) as Vector2) + Vector2(_rng.randf_range(-err, err), _rng.randf_range(-err, err))


## 펜스 점프를 하는 야수: 발디딤 전에 펜스에 도착하고, 점프 뒤 공을 주우러 가야 하면 같은 이동에 이어 붙인다.
func _run_to_wall(wall: Dictionary) -> void:
	var code: String = String(wall["pos"])
	var run_sec: float = clampf(minf(float(wall["arrive"]) - 0.1, float(wall["contact"]) - FieldPlayer.WALL_PRE - 0.05), 0.25, 9.0)
	var retriever: String = String(_active_play_result["fielder_pos"])
	if String(wall["result"]) == "DEFLECT":
		if retriever == code:
			field_tracker.run_fielder_via(code, wall["foot"] as Vector3, run_sec, float(wall["land"]) + 0.5, _active_play_result["fielder_target"] as Vector3, _track_total_time)
		else:
			field_tracker.move_active_fielder(code, wall["foot"] as Vector3, run_sec)
			field_tracker.move_active_fielder(retriever, _active_play_result["fielder_target"] as Vector3, _track_total_time)
	else:
		field_tracker.move_active_fielder(code, wall["foot"] as Vector3, run_sec)


## 펜스 점프의 시작(접촉 0.5초 전)과 글러브 접촉 순간을 한 번씩, 순서대로 처리한다. 프레임이 둘을 한꺼번에 건너가도 시작이 먼저다.
func _process_wall(wall: Dictionary) -> void:
	var contact: float = float(wall["contact"])
	var result: String = String(wall["result"])
	if not _wall_started and _track_elapsed >= contact - FieldPlayer.WALL_PRE:
		_wall_started = true
		field_tracker.act_wall(String(wall["pos"]), wall)
		if result == "SUCCESS":
			_caught_shown = true # 동작이 시작됐다는 뜻일 뿐, 아웃 호출은 접촉 이후에 한다
	if _wall_started and not _wall_touched and _track_elapsed >= contact:
		_wall_touched = true
		if result == "SUCCESS" or result == "DEFLECT":
			camera_rig.wall_zoom(3.0)
			if SoundManager != null:
				SoundManager.play("mitt_pop")
			hud.show_banner("HOME RUN ROBBED!" if result == "SUCCESS" else "OFF THE GLOVE", Color.GOLD, 1.3)


## 홈런을 잡은 야수가 착지해서 던질 준비가 될 때까지의 시간
func _land_delay() -> float:
	return PitchAndBatPhysics.WALL_LAND_SEC if bool(_active_play_result.get("robbed", false)) else 0.0


## 펜스 점프 직전부터 착지까지는 카메라가 가까이 붙어 야수와 펜스 위쪽을 함께 담는다
func _wall_close() -> bool:
	var wall: Dictionary = _active_play_result.get("wall_attempt", {})
	return not wall.is_empty() and _track_elapsed >= float(wall["contact"]) - 0.9 and _track_elapsed <= float(wall["land"]) + 0.4


## 슈퍼 플레이(몸을 날리거나 뛰어올라 잡는 공): 몸을 날리기 조금 전부터 잡고 난 뒤까지 야수를 가까이 비춘다
func _super_close() -> bool:
	var play := _active_play_result
	if play.get("field_action", "") not in ["dive", "jump","wall_jump"] or play.result_code in ["ERROR", "HOME_RUN"]:
		return false
	return _track_elapsed >= _track_total_time - FieldPlayer.DIVE_LEAD - 0.8 and _track_elapsed <= _track_total_time + 0.8


func _wall_cam(ball: Vector3) -> Vector3:
	if _super_close():
		if not _super_zoomed and _track_elapsed >= _track_total_time:
			_super_zoomed = true
			camera_rig.wall_zoom(5.0)
		var at: Vector3 = (_active_play_result.trajectory_points as Array[Vector3]).back()
		return at.lerp(ball, 0.3)
	if not _wall_close():
		return ball
	var wall: Dictionary = _active_play_result["wall_attempt"]
	return (wall["foot"] as Vector3).lerp(ball, 0.3)


func _process_ball_tracking(delta: float) -> void:
	if not _skip_slow and _track_elapsed < 0.12 and _active_play_result.result_code == "HOME_RUN" and not _active_play_result.has("wall_attempt") and not _spectating:
		delta *= 0.55
	_track_elapsed += delta
	if _auto_ground_throw:
		_show_runner_board()
		_update_live_paths()
		camera_rig.gently_pan_toward_ball(field_tracker.ball_position(), delta, field_tracker.in_hand)
		if not field_tracker.throw_in_progress():
			_resolve_in_play_result()
		return
	var points: Array[Vector3] = _active_play_result["trajectory_points"] as Array[Vector3]
	var times: Array[float] = _active_play_result["trajectory_times"] as Array[float]
	var sampled: Vector3 = _sample_trajectory(points, times, _track_elapsed)
	if _super_close() and (StadiumVisualSlot.detail or _is_gm_full_match) and _track_elapsed >= _track_total_time-0.72 and _track_elapsed <= _track_total_time+0.035:
		var defender: Dictionary = field_tracker._fielder_nodes.get(_active_play_result.fielder_pos,{})
		_replay.sample(defender.get("player"),sampled,_track_elapsed)
	# 공중에서 내려와 땅에 닿은 순간 그 자리에 자국을 남긴다 (바운드를 알 수 있게)
	for i: int in range(1, mini(points.size(), times.size())):
		if times[i] > _track_elapsed - delta and times[i] <= _track_elapsed and points[i].y <= 0.15 and points[i - 1].y > points[i].y + 0.1:
			field_tracker.mark_bounce(points[i])
	var fence_time: float = _active_play_result.get("fence_time", -1.0)
	if fence_time > 0 and _track_elapsed >= fence_time and _track_elapsed - delta < fence_time:
		hud.show_banner("OFF THE WALL", Color.GOLD, 0.9)
		field_tracker._show_fx_ring(sampled, Color.GOLD)
	if _active_play_result.result_code in ["FLY_OUT", "LINE_OUT"] and _track_elapsed < _track_total_time:
		var step: float = _track_elapsed / PitchAndBatPhysics.running_time(current_batter.speed)
		field_tracker.show_live_runner(0, minf(step, 1.0), current_batter.display_name, current_batter)
	# 공이 떨어지거나 잡히면 날아온 궤적 점을 지운다
	if not _ball_down and (_track_elapsed >= _track_total_time or (_track_elapsed > 0.2 and sampled.y < 0.5)):
		_ball_down = true
		field_tracker.clear_trail()
	if _track_elapsed >= _track_total_time and _caught_shown and _active_play_result.result_code != "HOME_RUN":
		sampled = field_tracker.hand_position(_active_play_result.fielder_pos, true)
		field_tracker.in_hand = true
		if _throws.is_empty():
			field_tracker.holder = _active_play_result.fielder_pos # 경기 정리 뒤에도 공은 글러브를 따라간다
		if _throws.is_empty() and _track_elapsed >= _track_total_time + 0.3 + _land_delay():
			field_tracker.act(_active_play_result.fielder_pos, "hold", field_tracker._get_base_world_pos(2))
	_show_runner_board()
	if _out_calls == 0 and _track_elapsed >= _track_total_time and _active_play_result.result_code == "FLY_OUT" and not _live_paths.is_empty() and _defending and not bool(_active_play_result.get("robbed", false)):
		_call_out()
	var lead: float = {"jump": 0.30, "dive": FieldPlayer.DIVE_LEAD, "catch": clampf(_track_total_time * 0.35, FieldPlayer.CATCH_LEAD, 1.8)}.get(_active_play_result.get("field_action"), 0.18)
	if _active_play_result.has("wall_attempt"):
		_process_wall(_active_play_result["wall_attempt"] as Dictionary)
	# 다이빙 캐치 실패: 다른 야수가 몸을 날렸다가 놓친다
	var miss: Dictionary = _active_play_result.get("missed_dive", {})
	if not miss.is_empty() and not _miss_dive_shown and _track_elapsed >= float(miss["time"]) - FieldPlayer.DIVE_LEAD:
		_miss_dive_shown = true
		field_tracker.act(String(miss["pos"]), "dive_miss" if AthleteRig.enabled else "dive", miss["point"] as Vector3)
	# 실책: 먼저 잡으려다 놓치고, 굴러간 공을 다시 줍는다
	if _active_play_result.has("drop_time") and not _drop_shown and _track_elapsed >= float(_active_play_result.drop_time) - lead:
		_drop_shown = true
		field_tracker.act(_active_play_result.fielder_pos, _active_play_result.get("field_action", "scoop"))
	if not _caught_shown and _track_elapsed >= _track_total_time - lead:
		_caught_shown = true
		_show_catch(lead)
	if not _live_paths.is_empty():
		_decide_runners()
		_update_live_paths()
		if (_defending or _running) and _track_elapsed >= _track_total_time:
			_throw_if_ready(delta)
			if _throws.is_empty():
				if _track_elapsed < maxf(1.8, _track_total_time + 0.8) or (_running and _is_play_alive()):
					field_tracker.set_ball_world_position(sampled)
					camera_rig.gently_pan_toward_ball(sampled, delta, field_tracker.in_hand)
					return
			else:
				sampled = _thrown_ball_pos()
				_judge_throws()
				if _track_elapsed < float(_throws.back().end) or _is_play_alive() or (_throws.back().base==CUTOFF and _throw_target>0):
					field_tracker.set_ball_world_position(sampled)
					camera_rig.gently_pan_toward_ball(sampled, delta, field_tracker.in_hand)
					return
	field_tracker.set_ball_world_position(sampled, false, delta) # 점 대신 투구처럼 꼬리 줄로 보여준다
	if not _ball_down and _hit_power >= 0.0:
		camera_rig.fx.trail_hit(sampled, camera_rig.camera, field_tracker.ball_radius())
	camera_rig.gently_pan_toward_ball(_wall_cam(sampled), delta, field_tracker.in_hand or _wall_close() or _super_close())
	if _track_elapsed < _track_total_time:
		return
	if _active_play_result.result_code == "GROUND_OUT" and _throws.is_empty():
		_auto_ground_throw = true
		_plan_ground_throw()
		_active_play_result.get_up = PitchAndBatPhysics.DIVE_GET_UP_SEC if bool(_active_play_result.get("long_dive", false)) else 0.0
		_active_play_result.throw_start = _track_elapsed + float(_active_play_result.get_up)
		hud.base_diamond_widget.set_throw_mode([])
		_play_field_result()
		return
	_resolve_in_play_result()


func _play_field_result() -> void:
	_active_play_result.cover_first = _cover_player(1).get("pos", "1B")
	_active_play_result.cover_second = _cover_player(2).get("pos", "2B")
	field_tracker.defer_rings = true
	field_tracker.trigger_play_fx(_active_play_result)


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
	var hitter: PlayerData = current_batter # 기록하는 동안 다음 타자로 넘어간다
	var ours: bool = is_user_batting
	var home_attack := not is_top_inning
	var moves: Array[Array] = []
	hud.base_diamond_widget.set_throw_mode([])
	hud.set_run_buttons(false)
	if _active_play_result.result_code=="HOME_RUN" and StadiumVisualSlot.detail:
		hud.contact_feedback_card.hide()
		_active_play_result.batter = _batter_kit()
		_replay.homer(hud.root_control,_active_play_result)
	if (ours or duel != null) and _active_play_result.result_code == "HOME_RUN":
		_start_ceremony(hitter)
	if _throw_target > 0 and _throws.is_empty() and not _live_paths.is_empty():
		_begin_throw(_track_total_time)
	if not _throws.is_empty():
		_resolve_throw(moves)
	else:
		_resolve_runners(moves)
	field_tracker.clear_live_runners()
	if not _auto_ground_throw:
		_play_field_result()
	_auto_ground_throw = false
	# 자동 송구 시간도 주자가 이미 달린 시간에 포함된다.
	for path: Array in _live_paths:
		for move: Array in moves:
			if path[0] == move[0]:
				move.append(minf(float(move[1]), _path_progress(path)))
	_live_paths.clear()
	for move: Array in moves:
		_board.append([float(move[2]) if move.size() > 2 else float(move[0]), _run_speeds[move[0]], move[1], _leg_secs[move[0]]])
	for base: int in [1, 2, 3]:
		if bases[base - 1] and not moves.any(func(m: Array) -> bool: return m[1] == base):
			_board.append([float(base), 0, base, 1.0])
	var run_sec: float = field_tracker.animate_runners_advance(moves, _leg_secs)
	if not challenge_mode.is_empty():
		_practice_done({"play": _active_play_result, "escaped": not is_top_inning and home_runs + away_runs == 0})
	var code: String = String(_active_play_result["result_code"])
	var label: String = String(_active_play_result["result_label"])
	var dist_m: float = float(_active_play_result["distance_m"])
	var ev_kmh: float = float(_active_batted_info["exit_velocity_kmh"])
	var la_deg: float = float(_active_batted_info["launch_angle_deg"])
	var pbp: String = String(_active_play_result["play_by_play"])

	var banner_col: Color = Color(0.35, 0.85, 1.0, 1.0)
	var detail := ""
	if code == "HOME_RUN":
		if _is_gm_full_match:
			var hr := _match_sim.league.get_batting_line(hitter.player_id).hr
			var period := "오늘" if _match_sim.is_futures else "시즌"
			detail = "%s · %s %d호 홈런" % [hitter.display_name, period, hr]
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

	field_tracker.release_ring(0.0 if code == "HOME_RUN" else run_sec)
	if label in ["DOUBLE PLAY", "TRIPLE PLAY"]:
		_finish_multiple_outs(label)
	elif bool(_active_play_result.get("robbed", false)):
		# "HOME RUN ROBBED!"가 먼저 보이고 이어서 OUT
		var robbed_play: Dictionary = _active_play_result
		get_tree().create_timer(1.3).timeout.connect(func() -> void:
			if is_same(robbed_play, _active_play_result):
				hud.show_banner("OUT", Color.RED, 1.1))
	elif label != "OUT" or _out_calls == 0:
		hud.show_banner(label, banner_col, 4.5 if _ceremony != null else 2.0, detail)
	if code == "HOME_RUN" and _is_gm_full_match and not _match_sim.is_futures:
		hud.show_hr_leaders(_match_sim.league, _me if _me != null and not _me.is_pitcher() else hitter)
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

	var walkoff := _is_gm_full_match and home_attack and inning>=9 and home_runs>away_runs
	var new_lead := (home_runs-away_runs) if home_attack else (away_runs-home_runs)
	if walkoff or (new_lead>0 and _lead_before<0):
		if _ceremony == null and walkoff: _start_ceremony(hitter,true)
		stadium_slot.cheer()
		SoundManager.play("crowd_cheer")
		hud.set_broadcast("끝내기!" if walkoff else "역전!", "%s   ·   %d – %d" % [hitter.display_name,away_runs,home_runs])
		UiThemeHelper.pulse()
	if walkoff and not _match_finished: _finalize_gm_match()
	if StadiumVisualSlot.detail and _ceremony == null and not _match_finished and _active_play_result.is_out and _active_play_result.get("field_action","") in ["dive","jump","wall_jump"]:
		hud.contact_feedback_card.hide()
		_replay.play(hud.root_control,_active_play_result.get("robbed",false))

	EventBus.play_resolved.emit(_active_play_result)
	_sync_all_hud()
	# 주자가 다 뛸 때까지 보여준다. 홈런은 한 바퀴를 다 기다리지 않는다
	if _ceremony != null:
		field_tracker.finish_runners()
		field_tracker.hide_ball()
		field_tracker.set_tracking_visible(false)
		field_tracker.update_base_runners(bases, false)
		_enter_hold(HomeRunCeremony.TOTAL_SEC + 1.0)
	else:
		_enter_hold(2.4 if code == "HOME_RUN" else clampf(run_sec + 0.6, 2.4, 7.0))


func _call_out() -> void:
	_out_calls += 1
	_last_out_at = _track_elapsed
	hud.show_banner("OUT", Color.RED, 0.65)
	if state == MatchState.BALL_IN_PLAY_TRACKING and outs + _out_calls < 3:
		hud.update_scoreboard(away_runs, home_runs, inning, is_top_inning, balls, strikes, outs + _out_calls, bases)


func _finish_multiple_outs(label: String) -> void:
	var total := 2 if label == "DOUBLE PLAY" else 3
	var delay := maxf(0.0, OUT_INTERVAL - (_track_elapsed - _last_out_at))
	var sequence := create_tween()
	for i in range(_out_calls, total):
		sequence.tween_callback(_call_out).set_delay(delay)
		delay = OUT_INTERVAL
	sequence.tween_callback(hud.show_banner.bind(label, Color.RED, 1.1)).set_delay(delay)


func _start_ceremony(hitter: PlayerData, walkoff := false) -> void:
	hud.base_diamond_widget.hide()
	stadium_slot.cheer()
	hud.set_ceremony(true)
	_ceremony = HomeRunCeremony.new()
	add_child(_ceremony)
	_ceremony.finished.connect(_end_ceremony)
	_ceremony.start(camera_rig, hitter, batter_slot,walkoff)


func _end_ceremony() -> void:
	_ceremony = null
	hud.set_ceremony(false)
	hud.base_diamond_widget.show()
	camera_rig.set_camera_mode(MatchCameraRig.CameraMode.WIDE_FIELD_TRACKING, 0.0)
	_state_timer = 0.0


func _add_strike(was_swing: bool, msg: String, dropped: bool = false) -> void:
	if was_swing and pitch_heat_owner==current_pitcher: batter_memory.remember_miss(current_batter.player_id)
	strikes += 1
	if strikes >= 3:
		_count_pitch_stat("ks")
		if SoundManager != null:
			SoundManager.play("umpire_call")
			var clutch := inning>=7 and absi(home_runs-away_runs)<=2 and (bases[1] or bases[2] or outs==2)
			if is_top_inning and not dropped and _is_gm_full_match:
				SoundManager.play("crowd_cheer",1.07 if clutch else 0.96,0 if clutch else -6)
				if clutch:
					stadium_slot.cheer()
					camera_rig.punch_zoom(1.8,0.16,0.36)
			else: SoundManager.play("crowd_sigh")
		if dropped:
			hud.show_banner("SAFE", Color(0.28, 0.96, 0.56, 1.0), 1.6)
			hud.set_broadcast("[낫아웃] 포수가 공을 놓쳤습니다", "삼진이지만 타자가 1루까지 살아 나갑니다!")
			_award_first("SO")
			_sync_all_hud()
			_enter_hold(1.6)
			return
		var lbl: String = "헛스윙 삼진" if was_swing else "루킹 삼진"
		var title := String(_active_pitch_info.get("pitch_name", ""))
		if title.begins_with("★ "):
			hud.show_banner(title + "  삼진!", UiThemeHelper.COL_GOLD, 1.6)
		else:
			hud.show_banner("STRIKE OUT", Color(1.0, 0.35, 0.32, 1.0), 1.6)
		hud.set_broadcast("[STRIKEOUT] %s" % lbl, "%s — 타자 삼진 아웃!" % msg)
		if pitcher_slot.visible: pitcher_slot.strikeout_pose()
		if catcher_slot.visible: catcher_slot.close_mitt()
		_record_gm_plate_appearance("SO")
		_advance_batter_order() # 3아웃이면 공수가 바뀌므로 타순을 먼저 넘긴다
		_record_out()
	else:
		hud.show_banner("STRIKE", Color(1.0, 0.72, 0.22, 1.0), 1.0)
		hud.set_broadcast("[STRIKE %d] %s" % [strikes, msg], msg)
	_sync_all_hud()
	_enter_hold(1.45 if strikes == 0 else 0.90)
	_steal_throw()


func _hit_by_pitch() -> void:
	hud.show_banner("HIT BY PITCH", Color(1.0, 0.62, 0.28, 1.0), 1.5)
	hud.set_broadcast("[HBP] 몸에 맞는 공", "타자가 1루로 걸어나갑니다.")
	_award_first("HBP")
	_sync_all_hud()
	_enter_hold(1.5)


func _award_first(code: String) -> void:
	_steal_from = 0
	field_tracker.clear_live_runners()
	if _match_sim: _match_sim.start_play(_runners)
	_advance_runners_walk()
	_winning_start = -1
	_record_gm_plate_appearance(code)
	_reset_count()
	if _walked_off():
		_finalize_gm_match()
	else:
		_advance_batter_order()


func _add_ball(msg: String) -> void:
	balls += 1
	if balls >= 4:
		hud.show_banner("WALK", Color(0.32, 0.85, 1.0, 1.0), 1.5)
		hud.set_broadcast("[WALK] 볼넷 출루", "%s — 타자가 1루로 걸어나갑니다." % msg)
		_award_first("BB")
	elif _wild_pitch() != "":
		_free_advance(_wild_pitch_call, "포수가 공을 놓쳤습니다. 주자가 한 베이스씩 갑니다. (%dB-%dS)" % [balls, strikes])
	else:
		hud.show_banner("BALL", Color(0.45, 0.80, 1.0, 1.0), 0.9)
		hud.set_broadcast("[BALL %d] %s" % [balls, msg], msg)
	_sync_all_hud()
	_enter_hold(1.30 if balls == 0 else 0.85)
	if balls >= 4 or _wild_pitch_call != "":
		_steal_from = 0 # 볼넷·폭투로 이미 다음 루에 갔다
	_steal_throw()


var _wild_pitch_call: String = ""


## 낫아웃: 원바운드 헛스윙 삼진을 포수가 빠뜨리면, 1루가 비었거나 2아웃일 때 타자가 1루까지 산다
func _dropped_third() -> bool:
	var zone: Vector2 = _active_pitch_info.get("actual_zone_norm", Vector2.ZERO)
	if strikes < 2 or zone.y > -1.3 or (bases[0] and outs < 2):
		return false
	return _rng.randf() < 0.2 * lerpf(1.4, 0.6, _catcher_glove() / 100.0) * lerpf(0.6, 1.4, current_batter.speed / 100.0)


## 폭투·포일: 원바운드나 크게 빠진 공은 포수가 놓칠 수 있다. 많이 빠질수록, 포수 수비가 낮을수록 잘 놓친다.
func _wild_pitch() -> String:
	_wild_pitch_call = ""
	if not bases.has(true):
		return ""
	var zone: Vector2 = _active_pitch_info.get("actual_zone_norm", Vector2.ZERO)
	var off: float = maxf(-zone.y - 1.3, absf(zone.x) - 1.6)
	if zone.y < -1.3 and _active_pitch_info.get("pitch_id", "") in ["forkball", "splitter", "splinker"]:
		off *= lerpf(1.45, 1.0, _catcher_glove() / 100.0)
	if off > 0.0 and _rng.randf() < off * 0.08 * lerpf(1.4, 0.6, _catcher_glove() / 100.0):
		_wild_pitch_call = "WILD PITCH" if off > 0.35 else "PASSED BALL" # 잡기 힘든 공은 투수 탓, 잡을 만한 공은 포수 탓
	return _wild_pitch_call


func _catcher_glove() -> float:
	for f: Dictionary in fielders_data:
		if f.pos == "C":
			return float(f.get("catching", 60))
	return 60.0


## 폭투·포일·보크: 주자가 모두 한 루씩 간다. 타점은 없다.
func _free_advance(call: String, line: String) -> void:
	var moves: Array[Array] = []
	for base: int in [3, 2, 1]:
		if bases[base - 1]:
			_move_runner(base, base + 1, moves, false)
	hud.show_banner(call, Color(1.0, 0.62, 0.28, 1.0), 1.5)
	hud.set_broadcast("[%s]" % call, line)
	if _walked_off():
		_finalize_gm_match()


## 보크: 주자가 있을 때 투구 동작을 멈추면 모든 주자가 한 루씩 간다. 볼카운트는 그대로다.
func _balk() -> void:
	_free_advance("BALK", "투수가 투구 동작을 멈췄습니다. 보크로 주자가 한 베이스씩 갑니다.")
	_sync_all_hud()
	_enter_hold(1.5)


# 실시간 경로는 [출발 루, 도착 루, 한 구간 시간, 출발 시각] 순서다.
func _plan_defense() -> void:
	var play: Dictionary = _active_play_result
	var start_time: float = 0.0
	match play.result_code:
		"GROUND_OUT":
			_live_paths.append([0, 1])
			for base: int in [1, 2, 3]:
				if not bases[base - 1]:
					break
				_live_paths.push_front([base, base + 1])
		"SINGLE", "DOUBLE", "TRIPLE":
			_live_paths = _first_paths() if _defending or _running else _hit_paths(play.bases_gained, play.get("ground_rule", false))
		"ERROR":
			_live_paths = _first_paths() if _defending or _running else _hit_paths(play.bases_gained, true)
		"HOME_RUN":
			_live_paths = _hit_paths(play.bases_gained, true)
		"FLY_OUT":
			if outs < 2:
				start_time = _track_total_time
				play.tag_planned = true
				_live_paths = _tag_paths()
	for path: Array in _live_paths:
		var head: float = _steal_clock if path[0] == _steal_from and play.result_code != "FLY_OUT" else 0.0
		_fill_path(path, start_time - (LEAD_SEC if path[0] > 0 and _running else 0.0) - head)


func _fill_path(path: Array, start_time: float) -> void:
	var player: PlayerData = current_batter if path[0] == 0 else _get_runner_player(path[0])
	path.append(_runner_sec(path[0]))
	path.append(start_time)
	path.append(player.display_name if _is_gm_full_match or path[0] == 0 else "%d루 주자" % path[0])
	path.append(0.0) # 지금 목적지를 정한 시각
	path.append(_rng.randf_range(0.0, 0.9) - (0.3 if outs == 2 else 0.0)) # 이만큼 여유가 있어야 더 뛴다 (음수 = 과감함)
	path.append(-1.0) # 되돌아가기 시작한 위치 (0 이상이면 귀루 중, path[3]이 그 시각)


const HIT_CODES: Array[String] = ["SINGLE", "DOUBLE", "TRIPLE"]
const OUTFIELD: Array[String] = ["LF", "CF", "RF"]


## 직접 수비할 때 안타의 첫 목적지는 모두 한 루 앞. 그다음은 _decide_runners가 공을 보고 정한다.
func _first_paths() -> Array[Array]:
	var paths: Array[Array] = []
	var play: Dictionary = _active_play_result
	if play.result_code != "ERROR": # 실책은 안타로 바꾸지 않는다
		play.result_code = "SINGLE"
		play.result_label = "SINGLE"
	play.bases_gained = 1
	for base: int in [3, 2, 1]:
		# 왼쪽·투수 앞 내야 안타에 2루 주자는 밀리지 않으면 멈춘다
		var holds: bool = base == 2 and not bases[0] and ["SS", "3B", "P", "C"].has(play.fielder_pos)
		if bases[base - 1] and not holds:
			paths.append([base, base + 1])
	paths.append([0, 1])
	return paths


## 다음 루에 다다른 주자가 공이 오는 시간을 보고 더 뛸지 멈출지 정한다. 선행 주자부터 본다.
func _decide_runners() -> void:
	var play: Dictionary = _active_play_result
	if not (_defending or _running) or not (HIT_CODES.has(play.result_code) or play.result_code == "GROUND_OUT"):
		return
	var outs_made: Array[Array] = _throw_outs(_track_elapsed)
	if outs + outs_made.size() >= 3:
		return
	var gone: Array = outs_made.map(func(o: Array) -> int: return o[0])
	for path: Array in _live_paths:
		if _held_runners.has(path[0]):
			continue
		var next: int = path[1] + 1
		var at: float = _path_progress(path)
		if next > 4 or gone.has(path[0]) or path[7] >= 0.0 or at < path[1] - 0.15 or _base_taken(next, path[0], gone):
			continue
		if (next - at) * path[2] + path[6] > _ball_eta(next):
			continue
		_send_runner(path, next)
		_show_throw_options(gone)


## 달리던 자리에서 다음 루로 계속 보낸다
func _send_runner(path: Array, next: int) -> void:
	path[3] = _track_elapsed - path[2] * (_path_progress(path) - path[0])
	path[1] = next
	path[5] = _track_elapsed
	path[7] = -1.0
	# 다른 루로 던지는 틈에 더 간 것은 안타로 치지 않는다
	if path[0] == 0 and next < 4 and HIT_CODES.has(_active_play_result.result_code) and (_throws.is_empty() or _throws.back().base == next):
		_credit_hit(next)


func _credit_hit(base: int) -> void:
	_active_play_result.bases_gained = base
	_active_play_result.result_code = HIT_CODES[base - 1]
	_active_play_result.result_label = HIT_CODES[base - 1]


## 주루 코치: 진루는 모든 주자를 한 루 더 보내고, 귀루는 방금 지난 루로 돌려보낸다
func _on_run_ordered(go: bool, runner_id: int = -1) -> void:
	if state != MatchState.BALL_IN_PLAY_TRACKING or not _running or _live_paths.is_empty():
		return
	if runner_id == -1:
		hud.base_diamond_widget.selected_runner = -1
		_held_runners.clear()
	var gone: Array = _throw_outs(_track_elapsed).map(func(o: Array) -> int: return o[0])
	if go:
		for base in [3, 2, 1]:
			if runner_id not in [-1, base] or not bases[base - 1]: continue
			if _live_paths.any(func(p: Array) -> bool: return p[0] == base): continue
			var idle := [base, base]
			_fill_path(idle, _track_elapsed)
			_live_paths.append(idle)
			_live_paths.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		for path: Array in _live_paths:
			if runner_id != -1 and path[0] != runner_id:
				continue
			_held_runners.erase(path[0])
			if not gone.has(path[0]) and path[1] < 4 and path[1] - _path_progress(path) <= 1.0 and not _base_taken(path[1] + 1, path[0], gone):
				_send_runner(path, path[1] + 1)
		if _run_speeds.size() >= 4: _show_runner_board()
		return
	for i: int in range(_live_paths.size() - 1, -1, -1): # 뒤 주자부터 비켜야 앞 주자가 돌아올 수 있다
		var path: Array = _live_paths[i]
		if runner_id != -1 and path[0] != runner_id:
			continue
		_held_runners[path[0]] = true
		var at: float = _path_progress(path)
		var back: int = floori(at)
		if gone.has(path[0]) or path[7] >= 0.0 or at >= path[1]:
			continue
		var pushed: bool = range(path[0]).all(func(b: int) -> bool: return b == 0 or bases[b - 1])
		if back < path[0] + int(pushed) or _live_paths.any(func(p: Array) -> bool: return p != path and p[1] == back and not gone.has(p[0])):
			path[1] = back + 1
		else:
			path[1] = back
			path[3] = _track_elapsed
			path[5] = _track_elapsed
			path[7] = at
		if path[0] == 0:
			_credit_hit(path[1])
	if _run_speeds.size() >= 4: _show_runner_board()


## 앞 주자가 그 루에 있거나 그 루로 가고 있으면 더 갈 수 없다
func _base_taken(base: int, start: int, gone: Array) -> bool:
	if base == 4:
		return false
	var moved: bool = _live_paths.any(func(p: Array) -> bool: return p[0] == base)
	return (bases[base - 1] and not moved) or _live_paths.any(func(p: Array) -> bool: return p[0] > start and p[1] <= base and not gone.has(p[0]))


## 지금부터 공이 그 루에 닿을 때까지 걸리는 시간(초). 야수가 던질 곳을 고르는 0.5초를 더한다.
func _ball_eta(base: int) -> float:
	if _throws.is_empty():
		var play: Dictionary = _active_play_result
		return maxf(0.0, _track_total_time + _land_delay() - _track_elapsed) + 0.5 + _first_throw_sec(base)
	var last: Dictionary = _throws.back()
	var landed: float = maxf(0.0, last.end - _track_elapsed)
	return landed if last.base == base else landed + _relay_sec(last.base, base)


## 공을 잡지도 베이스를 맡지도 않은 야수: 외야수는 공 뒤를 받치고, 남은 내야수는 중계하러 나가고, 투수는 홈 뒤로 간다
func _move_support() -> void:
	var play: Dictionary = _active_play_result
	var at: Vector3 = play.fielder_target
	var deep: bool = OUTFIELD.has(play.fielder_pos)
	var covers: Array = [1, 2, 3, 4].map(func(b: int) -> String: return _cover_player(b).get("pos", ""))
	_cutoff = ""
	for f: Dictionary in fielders_data:
		if f.pos == play.fielder_pos or covers.has(f.pos):
			continue
		var to: Vector3 = f.world
		if OUTFIELD.has(f.pos):
			if deep:
				to = (at + Vector3(signf(f.world.x - at.x) * 7.0, 0.0, 0.0)).normalized() * minf(at.length() + 5.0, 96.0)
			elif f.pos == "RF":
				to = field_tracker._get_base_world_pos(1) + Vector3(9.0, 0.0, -5.0) # 1루 송구가 빠질 때를 대비
			else:
				to = to.lerp(at, 0.35)
		elif not deep:
			continue
		elif f.pos == "P":
			to = Vector3(3.5, 0.0, 5.0)
		else:
			# 2·3루에 주자가 있으면 홈 송구 선상, 1루 주자는 3루 선상으로 이동.
			var destination := 4 if bases[2] or bases[1] else (3 if bases[0] else 2)
			var bag := field_tracker._get_base_world_pos(destination)
			var reach := 23.0+float(f.get("arm",60))*0.16
			to = bag.lerp(at,clampf(reach/maxf(1,at.distance_to(bag)),0.27,0.55))
			_cutoff = f.pos
			field_tracker.cutoff_pos = Vector3(to.x, 0.4, to.z)
		field_tracker.run_fielder(f.pos, to, PitchAndBatPhysics._ground_dist(f.world, to) / lerpf(4.6, 8.2, f.get("speed", 60) / 100.0))


## 오른쪽 아래 베이스 판에 지금 주자들의 위치를 보낸다
func _show_runner_board() -> void:
	var list: Array[Array] = []
	var caught: Array = _throw_outs(_track_elapsed).map(func(o: Array) -> int: return o[0])
	for path: Array in _live_paths:
		var at: float = _path_progress(path)
		if at < 4.0 and not caught.has(path[0]):
			list.append([at, _run_speeds[path[0]], not is_equal_approx(at, path[1]), path[0], path[4], at > path[1], _held_runners.has(path[0]),path[1]])
	for base: int in [1, 2, 3]:
		if bases[base - 1] and not _live_paths.any(func(p: Array) -> bool: return p[0] == base):
			list.append([float(base), _run_speeds[base], false, base, _get_runner_player(base).display_name, false])
	if _active_play_result.result_code in ["FLY_OUT", "LINE_OUT"] and _track_elapsed < _track_total_time:
		list.append([minf(_track_elapsed / _leg_secs[0], 1.0), _run_speeds[0], true])
	if _running:
		hud.show_run_action(not list.any(func(r: Array) -> bool: return r.size() >= 7 and r[2] and not r[5] and not r[6]))
	hud.base_diamond_widget.set_runners(list)


func _advance_board(delta: float) -> void:
	if not hud.base_diamond_widget.live:
		return
	var list: Array[Array] = []
	for r: Array in _board:
		r[0] = minf(r[0] + delta / r[3], r[2])
		if r[0] < 4.0:
			list.append([r[0], r[1], r[0] < r[2]])
	hud.base_diamond_widget.set_runners(list)


## 한 루를 가는 시간(초). 주자는 미리 리드하고 있어서 타자보다 짧다.
func _runner_sec(start: int) -> float:
	return PitchAndBatPhysics.running_time(current_batter.speed) if start == 0 else PitchAndBatPhysics.running_time(_get_runner_player(start).speed) * 0.86


func _runner_secs() -> Array[float]:
	return [_runner_sec(0), _runner_sec(1), _runner_sec(2), _runner_sec(3)]


func _path_progress(path: Array) -> float:
	if path.size() > 7 and path[7] >= 0.0:
		return clampf(path[7] - (_track_elapsed - path[3]) / path[2], path[1], path[7])
	return clampf(path[0] + (_track_elapsed - path[3]) / path[2], path[0], path[1])


func _update_live_paths() -> void:
	var caught: Array = _throw_outs(_track_elapsed).map(func(o: Array) -> int: return o[0])
	for path: Array in _live_paths:
		if caught.has(path[0]):
			field_tracker.drop_live_runner(path[0])
		else:
			field_tracker.show_live_runner(path[0], _path_progress(path), path[4], current_batter if path[0] == 0 else _get_runner_player(path[0]))
			if _close_play(path):
				field_tracker.slide_live_runner(path[0],path.size() > 7 and path[7] >= 0.0)


func _close_play(path: Array) -> bool:
	var arrival := _arrival(path)
	if arrival <= _track_elapsed or arrival - _track_elapsed > FieldPlayer.SLIDE_LEAD:
		return false
	for t: Dictionary in _throws:
		if t.base == path[1] and absf(t.end - arrival) <= 0.65:
			return true
	if not _auto_ground_throw:
		return false
	var play := _active_play_result
	var end: float = play.throw_start + play.throw_sec
	if play.get("force_second", false):
		if path[1] == 2:
			return absf(end - arrival) <= 0.65
		if not play.double_play:
			return false
		end += play.relay_sec
	return path[1] == 1 and absf(end - arrival) <= 0.65


func _cover_player(base: int) -> Dictionary:
	var active: String = _active_play_result.fielder_pos
	var position: String = _cutoff if base == CUTOFF else ["P" if active == "1B" else "1B", "SS" if active == "2B" or (OUTFIELD.has(active) and _active_play_result.fielder_target.x > 0.0) else "2B", "SS" if active == "3B" else "3B", "P" if active == "C" else "C"][base - 1]
	for f: Dictionary in fielders_data:
		if f.pos == position:
			return f
	return {}


func _cover_time(player: Dictionary, base: int) -> float:
	if player.is_empty():
		return 0.0
	var distance: float = PitchAndBatPhysics._ground_dist(player.world, field_tracker._get_base_world_pos(base))
	return maxf(0.0, distance - 1.0) / lerpf(4.6, 8.2, player.get("speed", 60) / 100.0)


## 타구를 잡은 야수가 그 루(또는 중계 야수)까지 보내는 시간
func _first_throw_sec(base: int) -> float:
	var play: Dictionary = _active_play_result
	if base == CUTOFF:
		return 0.8 * PitchAndBatPhysics.transfer_scale(play.get("fielding", 60)) + PitchAndBatPhysics._ground_dist(play.fielder_target, field_tracker.cutoff_pos) / (23.0 + play.get("arm", 60) * 0.15)
	return PitchAndBatPhysics._throw_sec(play.fielder_target, base, play.fielder_pos, play.get("arm", 60), play.get("fielding", 60))


func _relay_time() -> float:
	return _relay_sec(2, 1)


## 루에서 공을 받아 다른 루로 다시 보내는 시간
func _relay_sec(from: int, base: int) -> float:
	var dist: float = PitchAndBatPhysics._ground_dist(field_tracker._get_base_world_pos(from), field_tracker._get_base_world_pos(base))
	var f: Dictionary = _cover_player(from)
	var receive := clampf((65.0 - float(f.get("catching", 65))) * 0.002, -0.06, 0.11)
	return 0.42 * PitchAndBatPhysics.transfer_scale(f.get("fielding", 60)) + receive + dist / PitchAndBatPhysics.throw_speed_mps(f.get("arm", 60), f.get("fielding", 60))


## 공을 잡고 있는 야수가 _throw_target 루로 던진다. 첫 송구는 포구한 자리에서, 다음부터는 공을 받은 루에서 나간다.
func _begin_throw(at: float) -> void:
	var play: Dictionary = _active_play_result
	var base: int = _throw_target
	_throw_target = 0
	var end: float = 0.0
	var by: String = _ball_holder()
	var carry: bool = false
	if _throws.is_empty():
		var sec: float = _first_throw_sec(base)
		end = at + sec
		carry = base == 1 and by == "1B" and sec < PitchAndBatPhysics._throw_sec(play.fielder_target, 1, "P", play.get("arm", 60)) # 던지는 것보다 뛰는 게 빠르다
	else:
		end = at + _relay_sec(_throws.back().base, base)
	if not (_throws.is_empty() and base == 1 and play.fielder_pos == "1B"):
		end = maxf(end, _cover_time(_cover_player(base), base))
	var fd: Dictionary = _fielder_data(by)
	var dist: float = PitchAndBatPhysics._ground_dist(field_tracker.hand_position(by, false), field_tracker._get_base_world_pos(base))
	var wind: float = FieldTracker3D.wind_sec(end - at, dist, fd.get("arm", 60), fd.get("fielding", 60))
	if not _throws.is_empty() and _out_calls>0:
		camera_rig.punch_zoom(3.0,0.12,0.32)
	# 송구 한 번에 한 번만 판정한다. 포구가 끝나야 포스/태그가 가능하다.
	var hop := false
	var wide := 0.0
	var clean_end := end
	if not carry and base!=CUTOFF and dist>14.0:
		var fielding := float(fd.get("fielding",60))
		var chance := clampf((dist-14)*0.0018+(85-fielding)*0.001,0.01,0.21)
		hop = _rng.randf()<chance
		if hop:
			var receive := float(_cover_player(base).get("catching",65))
			if _rng.randf()>clampf(0.56+receive*0.0046,0.60,0.985):
				wide = -0.98 if _rng.randf()<0.5 else 0.98
			end += 0.45 if wide!=0 else clampf((92-receive)*0.002,0.0,0.11)
	_throws.append({"hop":hop,"wide":wide,"clean_end":clean_end,"base": base, "start": at, "end": end, "by": by, "wind": wind, "carry": carry, "from": Vector3.INF})
	field_tracker.holder = "" # 이제 이 송구가 공을 움직인다
	if carry: # 1루수가 공을 쥐고 직접 베이스를 밟는다
		field_tracker.run_fielder(by, field_tracker._get_base_world_pos(1), end - at)
	else:
		field_tracker.act(by, "throw", field_tracker._get_base_world_pos(base), wind)


## 지금 공을 쥐고 있는 야수
func _fielder_data(pos: String) -> Dictionary:
	for f: Dictionary in fielders_data:
		if f.pos == pos:
			return f
	return {}


func _ball_holder() -> String:
	if _throws.is_empty():
		return _active_play_result.get("fielder_pos", "")
	var last: Dictionary = _throws.back()
	return last.by if last.carry else _cover_player(last.base).get("pos", "")


## 공이 손에 있고 누른 루가 있으면 던진다. 공이 날아가는 동안 미리 누른 루는 받자마자 던진다.
func _throw_if_ready(delta: float) -> void:
	if _running and _throw_target == 0:
		_ai_throw()
		if _throws.is_empty() and _throw_target in [2,3,4] and _cutoff!="" and OUTFIELD.has(_active_play_result.fielder_pos):
			var target := _throw_target
			var direct := _first_throw_sec(target)
			var relay := maxf(_first_throw_sec(CUTOFF),_cover_time(_cover_player(CUTOFF),CUTOFF)-_track_elapsed)+_relay_sec(CUTOFF,target)
			var length := PitchAndBatPhysics._ground_dist(_active_play_result.fielder_target,field_tracker._get_base_world_pos(target))
			var close := _live_paths.any(func(path: Array) -> bool: return path[1]==target and _arrival(path)>_track_elapsed and _arrival(path)<_track_elapsed+relay+TAG_SEC+0.15)
			if relay<direct or (not close and length>64+0.30*float(_active_play_result.get("arm",60)) and relay<direct+0.85):
				_throw_target = CUTOFF
				_begin_throw(_track_elapsed)
				_throw_target = target
				return
	# 누르지 않으면 외야수가 알아서 타자 앞 루로 공을 돌려보낸다
	if _throw_target == 0 and _throws.is_empty() and OUTFIELD.has(_active_play_result.fielder_pos) and _track_elapsed >= maxf(1.8, _track_total_time + 0.8):
		var batter: Array = _live_paths.filter(func(p: Array) -> bool: return p[0] == 0)
		_throw_target = 2 if batter.is_empty() else mini(batter[0][1] + 1, 4)
	if _throw_target == 0:
		return
	var ready_at: float = _track_total_time + _land_delay()
	if _throws.is_empty() and _track_elapsed < ready_at: return
	if not _throws.is_empty():
		ready_at = _throws.back().end
		if _track_elapsed < ready_at:
			return
		if _throw_target == _throws.back().base or (not _is_play_alive() and _throws.back().base!=CUTOFF):
			_throw_target = 0
			return
	_begin_throw(maxf(ready_at, _track_elapsed - delta))


## 상대 야수: 잡을 수 있는 앞 주자에게 던지고, 없으면 외야에서 타자 앞 루로 돌려보낸다
func _ai_throw() -> void:
	var ready_at: float = (_track_total_time + _land_delay() if _throws.is_empty() else float(_throws.back().end)) + 0.4
	if _track_elapsed < ready_at:
		return
	var gone: Array = _throw_outs(_track_elapsed).map(func(o: Array) -> int: return o[0])
	var best := -INF
	for path: Array in _live_paths:
		if gone.has(path[0]) or path[1] < 1 or (not _throws.is_empty() and _throws.back().base == path[1]):
			continue
		var eta: float = _ball_eta(path[1]) - (0.5 if _throws.is_empty() else 0.0)
		var force: bool = _active_play_result.result_code != "FLY_OUT" and _is_forced(path) and not gone.any(func(start: int) -> bool: return start < path[0])
		var margin := _arrival(path) - _track_elapsed - eta - (0.0 if force else TAG_SEC)
		if margin <= 0.0:
			continue
		# 2사엔 확실한 아웃, 그 외엔 홈 실점 방지와 후속 병살 기회를 우선한다.
		var score := minf(margin, 1.5) - eta * 0.12
		if outs + gone.size() < 2:
			score += 2.0 if path[1] == 4 else (0.45 if force and path[1] > 1 else 0.0)
		if score > best:
			best = score
			_throw_target = path[1]
	if best > -INF:
		return
	if _throws.is_empty() and OUTFIELD.has(_active_play_result.fielder_pos):
		var batter: Array = _live_paths.filter(func(p: Array) -> bool: return p[0] == 0)
		_throw_target = 2 if batter.is_empty() else mini(batter[0][1] + 1, 4)


## 던지는 손 → 받는 글러브
func _thrown_ball_pos() -> Vector3:
	var last: Dictionary = _throws.back()
	var release: float = last.start + last.wind
	field_tracker.in_hand = last.carry or _track_elapsed < release
	if last.carry or _track_elapsed < release:
		return field_tracker.hand_position(last.by, last.carry)
	var catcher: String = _cover_player(last.base).get("pos", "")
	if last.from == Vector3.INF:
		last.from = field_tracker.hand_position(last.by, false)
	if _track_elapsed >= last.end:
		field_tracker.in_hand = true
		field_tracker.holder = catcher # 받은 공은 플레이가 끝난 뒤에도 그 글러브를 따라간다 (공중에 남던 문제)
		if _judged < _throws.size():
			field_tracker.act(catcher, "hold", field_tracker._get_base_world_pos(2 if last.base != 2 else 4))
		return field_tracker.hand_position(catcher, true)
	if last.end - _track_elapsed < 0.3:
		field_tracker.act(catcher, "receive", last.from)
	var flight: float = maxf(0.01, last.end - release)
	var pos: Vector3 = FieldTracker3D.throw_arc(last.from, field_tracker.hand_position(catcher, true), (_track_elapsed - release) / flight, flight)
	if last.get("hop",false):
		pos = FieldTracker3D.bounced_throw(last.from,field_tracker.hand_position(catcher,true),clampf((_track_elapsed-release)/flight,0,1),flight,last.wide)
	camera_rig.fx.trail_ball(pos, camera_rig.camera)
	return pos


func _arrival(path: Array) -> float:
	if path.size() > 7 and path[7] >= 0.0:
		return path[3] + path[2] * (path[7] - path[1])
	return path[3] + path[2] * (path[1] - path[0])


## until초까지 도착한 송구에 잡힌 주자들: [출발 루, 잡힌 루, 시각, 포스아웃인지]. 세 번째 아웃 뒤의 송구는 세지 않는다.
func _throw_outs(until: float = INF) -> Array[Array]:
	var fly: bool = _active_play_result.result_code == "FLY_OUT"
	var caught: Array[Array] = []
	var gone: Array[int] = []
	for t: Dictionary in _throws:
		if t.end > until or outs + int(fly) + caught.size() >= 3:
			break
		if t.has("tag_time"):
			if t.tag_time <= until and not gone.has(t.tagged):
				caught.append([t.tagged, t.base, t.tag_time, false])
				gone.append(t.tagged)
			continue
		for path: Array in _live_paths:
			if gone.has(path[0]) or path[1] != t.base or (path.size() > 5 and path[5] > t.end): # 공이 온 뒤에 떠난 주자는 이 송구와 상관없다
				continue
			# 뒤 주자가 먼저 잡히면 더는 밀리지 않으니 태그해야 한다
			var force: bool = not fly and _is_forced(path) and not gone.any(func(start: int) -> bool: return start < path[0])
			if force and t.end < _arrival(path):
				caught.append([path[0], t.base, t.end, force])
				gone.append(path[0])
				break
	return caught


## 3아웃이 아니고 아직 달리는 주자가 있으면 계속 던질 수 있다
func _is_play_alive() -> bool:
	var caught: Array[Array] = _throw_outs(_track_elapsed)
	if outs + int(_active_play_result.result_code == "FLY_OUT") + caught.size() >= 3:
		return false
	var gone: Array = caught.map(func(o: Array) -> int: return o[0])
	return _live_paths.any(func(path: Array) -> bool: return not gone.has(path[0]) and _arrival(path) > _track_elapsed)


## 송구가 도착할 때마다 아웃·세이프를 알리고, 남은 주자가 향하는 루를 다시 표시한다
func _judge_throws() -> void:
	while _judged < _throws.size() and _track_elapsed >= float(_throws[_judged].end):
		var t: Dictionary = _throws[_judged]
		_judged += 1
		_start_rundown(t)
		var caught: Array[Array] = _throw_outs(_track_elapsed)
		var hit: bool = caught.any(func(o: Array) -> bool: return is_equal_approx(o[2], t.end))
		SoundManager.play("mitt_pop")
		var waiting := _live_paths.any(func(path: Array) -> bool: return path[1] == t.base and _arrival(path) > _track_elapsed)
		if hit or (_is_contested(t) and not waiting):
			field_tracker._show_fx_ring(field_tracker._get_base_world_pos(t.base), Color.ORANGE if hit else Color.CYAN)
			field_tracker.umpire_call(t.base, hit)
			if hit:
				_call_out()
			else:
				hud.show_banner("SAFE", Color(0.5, 0.9, 1.0), 0.9)
		if not _is_play_alive():
			return
		_show_throw_options(caught.map(func(o: Array) -> int: return o[0]))
		if _defending:
			hud.set_broadcast("계속 던질 수 있어요", "주자가 멈출 때까지 다른 베이스로 던지세요")
	_check_live_tag()


func _check_live_tag() -> void:
	if _throws.is_empty():
		return
	var last: Dictionary = _throws.back()
	if last.end > _track_elapsed or last.has("tag_time") or last.base == CUTOFF:
		return
	var gone := _throw_outs(_track_elapsed).map(func(o: Array) -> int: return o[0])
	for path: Array in _live_paths:
		if gone.has(path[0]) or path[1] != last.base or _arrival(path) <= _track_elapsed:
			continue
		if not field_tracker.try_tag(_ball_holder(), path[0]):
			continue
		last.tagged = path[0]
		last.tag_time = _track_elapsed
		field_tracker.show_tag_contact(path[0])
		field_tracker.umpire_call(last.base, true)
		field_tracker._show_fx_ring(field_tracker.hand_position(_ball_holder(), true), Color.ORANGE)
		_call_out()
		gone.append(path[0])
		_show_throw_options(gone)
		return


## 런다운: 공이 먼저 온 루까지 한참 남은 주자는 멈춰서 지나온 루로 돌아가고, 공을 받은 야수가 그 루로 쫓아 던진다
func _start_rundown(t: Dictionary) -> void:
	if outs + _throw_outs(t.end).size() + int(_active_play_result.result_code == "FLY_OUT") >= 3:
		return
	for path: Array in _live_paths:
		var at: float = _path_progress(path)
		var back: int = floori(at)
		var caught := _throw_outs(t.end)
		var forced: bool = _active_play_result.result_code != "FLY_OUT" and _is_forced(path) and not caught.any(func(o: Array) -> bool: return o[0] < path[0])
		if path[1] != t.base or path[7] >= 0.0 or path[5] > t.end or forced or caught.any(func(o: Array) -> bool: return o[0] == path[0]) or t.base - at < 0.35 or back < maxi(path[0], 1) or t.end + TAG_SEC >= _arrival(path):
			continue
		var stays: bool = bases[back - 1] and back != path[0] and not _live_paths.any(func(p: Array) -> bool: return p[0] == back)
		if stays or _live_paths.any(func(p: Array) -> bool: return p != path and p[1] == back):
			continue
		path[1] = back
		path[3] = _track_elapsed
		path[5] = _track_elapsed
		path[7] = at
		_throw_target = back
		hud.show_banner("RUNDOWN", Color(1.0, 0.72, 0.22, 1.0), 1.0)
		hud.set_broadcast("[RUNDOWN] 런다운", "주자가 베이스 사이에 갇혔습니다!")
		return


func _show_throw_options(gone: Array) -> void:
	if not _defending:
		return
	var options: Array[int] = []
	for path: Array in _live_paths:
		if not gone.has(path[0]) and _arrival(path) > _track_elapsed:
			options.append(path[1])
	hud.base_diamond_widget.relay_enabled = _cutoff != "" and _throws.is_empty()
	hud.base_diamond_widget.set_throw_mode(options)
	var suggested := 0
	var best_margin := 0.0
	for path: Array in _live_paths:
		if path[1] < 1 or path[1] > 4 or gone.has(path[0]) or path[1] not in options: continue
		var margin := _arrival(path) - _track_elapsed - _ball_eta(path[1])
		if not _is_forced(path) or _active_play_result.result_code == "FLY_OUT": margin -= TAG_SEC
		if margin > best_margin:
			best_margin = margin
			suggested = path[1]
	hud.base_diamond_widget.suggested = suggested
	hud.base_diamond_widget.selected = _throw_target


## 공을 잡는 동작: 온 힘으로 달려가 겨우 닿는 공은 몸을 던진다
func _show_catch(lead: float = 0.18) -> void:
	var play: Dictionary = _active_play_result
	if play.result_code == "HOME_RUN" or play.get("ground_rule", false) or bool(play.get("robbed", false)):
		return
	if play.result_code == "ERROR":
		field_tracker.act(play.fielder_pos, "scoop")
		return
	var fallback := ("catch" if play.is_out else "receive") if (play.trajectory_points as Array[Vector3]).back().y > 1.2 else "scoop"
	var point: Vector3 = play.trajectory_points.back()
	field_tracker.field_ball(play.fielder_pos,play.get("field_action",fallback),point.y,lead)


## 던지는 동안 그 루로 달리던 주자가 있었는지
func _is_contested(t: Dictionary) -> bool:
	return _live_paths.any(func(p: Array) -> bool:
		if p.size() > 7 and p[7] >= 0.0:
			return p[1] == t.base and _arrival(p) > t.start
		return p[1] >= t.base and p[0] < t.base and p[3] + p[2] * (t.base - p[0]) > t.start)


const LEAD_SEC: float = 0.6 # 안타 때 주자는 미리 몇 걸음 나와 있던 만큼 빨리 닿는다
const CUTOFF: int = 5 # 루 번호 자리에 쓰는 중계 야수
const TAG_SEC: float = 0.2 # 밀려 가는 주자가 아니면 몸에 글러브를 대야 한다


## 뒤 주자에게 밀려 꼭 가야 하는 루로 뛰는지 (베이스만 밟아도 아웃)
func _is_forced(path: Array) -> bool:
	return (path.size() < 8 or path[7] < 0.0) and path[1] == path[0] + 1 and range(path[0]).all(func(i: int) -> bool: return i == 0 or bases[i - 1])


func _resolve_throw(moves: Array[Array]) -> void:
	var play: Dictionary = _active_play_result
	var fly: bool = play.result_code == "FLY_OUT"
	var ground: bool = play.result_code == "GROUND_OUT"
	var caught: Array[Array] = _throw_outs()
	var last: Dictionary = _throws.back()
	var made: int = int(fly) + caught.size()
	var dp: bool = ground and caught.size() >= 2
	var force: bool = caught.any(func(o: Array) -> bool: return o[3])
	var inning_over: bool = outs + made >= 3
	var record: String = "OUT" if fly or ground else play.result_code
	var batter_out: bool = false
	for o: Array in caught:
		if o[0] == 0:
			batter_out = true
			var back: bool = _live_paths.any(func(p: Array) -> bool: return p[0] == 0 and p.size() > 7 and p[7] >= 0.0)
			record = HIT_CODES[o[1] - 1] if back else ("OUT" if o[1] == 1 else HIT_CODES[o[1] - 2])
		else:
			bases[o[0] - 1] = false
			_runners[o[0] - 1] = null
	if ground and caught.is_empty() and _throws.any(func(t: Dictionary) -> bool: return t.base == 1):
		record = "SINGLE"
		for throw_info in _throws:
			if throw_info.base!=1 or throw_info.get("wide",0)==0: continue
			for path in _live_paths:
				if path[0]==0 and path[1]==1 and throw_info.clean_end<_arrival(path) and _arrival(path)<=throw_info.end:
					record = "ERROR"
	for path: Array in _live_paths:
		if caught.any(func(o: Array) -> bool: return o[0] == path[0]):
			continue
		# 세 번째 아웃이 포스아웃이면 득점 없음, 태그아웃이면 그 전에 홈을 밟은 주자만 득점
		if inning_over and (path[1] != 4 or caught.is_empty() or caught.back()[3] or _arrival(path) >= float(caught.back()[2])):
			continue
		_move_runner(path[0], path[1], moves, not dp and record!="ERROR")
		if fly and path[1] == 4:
			record = "SF"
	if force:
		record = "OUT"
	if dp:
		record = "DP"
	play.throw_base = last.base
	play.throw_out = last.has("tag_time") or caught.any(func(o: Array) -> bool: return is_equal_approx(o[2], last.end))
	play.is_out = made > 0
	if not caught.is_empty():
		play.result_label = "OUT"
		play.play_by_play = "주자를 직접 태그했습니다." if last.has("tag_time") else "송구로 주자를 잡았습니다."
	elif _is_contested(last):
		play.result_label = "SAFE"
		play.play_by_play = "주자가 공보다 먼저 들어갔습니다."
	elif fly:
		play.result_label = "SAC FLY" if record == "SF" else "OUT"
	else:
		play.result_label = "SINGLE" if ground else record
		play.play_by_play = "타자가 %d루에 멈췄습니다." % maxi(1, int(play.bases_gained))
	if made >= 2:
		if is_top_inning: stadium_slot.cheer()
		SoundManager.play("crowd_cheer" if is_top_inning else "crowd_sigh",1.06)
		play.result_label = "TRIPLE PLAY" if made >= 3 else "DOUBLE PLAY"
		play.play_by_play = "한 타구에 %d명 아웃!" % made
	if batter_out and caught.size() == 1:
		record = _sac_bunt(record, moves)
	if record=="ERROR" and ground:
		play.result_label = "ERROR"
		play.play_by_play = "송구가 빗나가 타자가 1루에 살았습니다."
		if _runners[0]!=null: _runners[0].earned = false
	elif last.get("hop",false) and last.get("wide",0)==0 and play.throw_out:
		play.play_by_play = "숏바운드를 걷어 올려 아웃을 잡았습니다."
	play.contact_type = play.result_code
	play.result_code = record
	play.bases_gained = 0 if batter_out or dp or fly else maxi(1, int(play.bases_gained))
	_finish_plate(record, made)


func _resolve_runners(moves: Array[Array]) -> void:
	var play: Dictionary = _active_play_result
	var code: String = play.result_code
	var recorded: String = code
	var outs_made: int = 0
	if play.is_out:
		outs_made = 1
		recorded = "OUT"
		if outs < 2:
			if code == "GROUND_OUT":
				recorded = _ground_advance(moves)
				if recorded == "DP":
					outs_made = 2
				elif not play.get("force_second", false):
					recorded = _sac_bunt(recorded, moves)
			elif code == "FLY_OUT":
				recorded = "OUT" if _infield_fly() else _tag_up(moves)
			elif code == "LINE_OUT" and _double_off():
				outs_made = 2
	else:
		moves.assign(_advance_runners(play.bases_gained, code == "ERROR"))
	_finish_plate(recorded, outs_made)


## 번트로 주자를 보내고 타자만 아웃되면 희생번트. 타수에 넣지 않는다.
func _sac_bunt(recorded: String, moves: Array[Array]) -> String:
	if recorded != "OUT" or _active_batted_info.get("swing_mode", "") != "BUNT" or not moves.any(func(m: Array) -> bool: return m[0] > 0):
		return recorded
	_active_play_result.result_label = "SAC BUNT"
	_active_play_result.play_by_play = "희생번트 성공! 주자가 한 베이스 나아갑니다."
	return "SH"


## 인필드 플라이: 0·1아웃에 1·2루 주자가 있을 때 내야 뜬공은 타자 아웃, 주자는 그대로
func _infield_fly() -> bool:
	var play: Dictionary = _active_play_result
	if OUTFIELD.has(play.get("fielder_pos", "CF")) or not (bases[0] and bases[1]):
		return false
	play.result_label = "INFIELD FLY"
	play.play_by_play = "인필드 플라이! 타자는 아웃, 주자는 그대로 있습니다."
	return true


## 직선타에 뛰쳐나간 주자가 돌아오지 못하면 아웃. 타구가 빠를수록, 주자가 느릴수록 잘 잡힌다.
func _double_off() -> bool:
	for base: int in [1, 2, 3]:
		if not bases[base - 1]:
			continue
		var chance: float = 0.10 + (float(_active_batted_info.get("exit_velocity_kmh", 130.0)) - 130.0) / 500.0 - (_get_runner_player(base).speed - 60) * 0.001
		if base == _steal_from:
			chance += 0.5 # 뛰던 주자는 직선타에 돌아오지 못한다
		if _rng.randf() < chance:
			bases[base - 1] = false
			_runners[base - 1] = null
			_active_play_result.result_label = "DOUBLE PLAY"
			_active_play_result.play_by_play = "직선타를 잡아 %d루로! 주자가 돌아오지 못했습니다." % base
			return true
	return false


func _finish_plate(recorded: String, outs_made: int) -> void:
	# 끝내기 안타는 결승 주자가 홈까지 간 만큼만 기록한다 (홈런은 그대로)
	if _winning_start > 0 and recorded in ["DOUBLE", "TRIPLE"]:
		recorded = ["SINGLE", "DOUBLE", "TRIPLE"][mini(4 - _winning_start, 2 if recorded == "DOUBLE" else 3) - 1]
	_winning_start = -1
	_record_gm_plate_appearance(recorded)
	_advance_batter_order()
	if outs_made > 0:
		_record_out(outs_made)
	else:
		_reset_count()


# 루 번호 0은 타자, 4는 홈. 선행 주자부터 처리해 도착지 중복을 막는다.
func _move_runner(start: int, dest: int, moves: Array[Array], rbi: bool = true, homer: bool = false) -> void:
	var runner: Variant = _make_batter_runner(rbi) if start == 0 else _runners[start - 1]
	if start > 0:
		bases[start - 1] = false
		_runners[start - 1] = null
	moves.append([start, dest])
	if dest == 4:
		var won: bool = _walked_off()
		_score_run(runner, current_batter if rbi else null, homer)
		if not won and _walked_off():
			_winning_start = start
	else:
		bases[dest - 1] = true
		_runners[dest - 1] = runner


func _walked_off() -> bool:
	return _is_gm_full_match and not is_top_inning and inning >= 9 and home_runs > away_runs


func _plan_ground_throw() -> void:
	var play: Dictionary = _active_play_result
	if outs < 2 and bases[0]:
		var times: Array = play.trajectory_times
		var second: float = float(times.back()) + PitchAndBatPhysics._throw_sec(play.fielder_target, 2, play.fielder_pos, play.get("arm", 60), play.get("fielding", 60))
		second = maxf(second, _cover_time(_cover_player(2), 2))
		var first: float = PitchAndBatPhysics.running_time(current_batter.speed)
		var runner_time: float = PitchAndBatPhysics.running_time(_get_runner_player(1).speed) * 0.86
		var relay: float = _relay_time()
		var pace: float = (float(_active_batted_info.exit_velocity_kmh) - 120.0) / 200.0
		var chance: float = clampf(0.40 + (first - second - relay) * 0.45 + pace, 0.0, 0.95)
		var dp: bool = _rng.randf() < chance and second < runner_time and maxf(second + relay, _cover_time(_cover_player(1), 1)) < first
		if dp or (second < runner_time and _rng.randf() < 0.5):
			play.force_second = true
			play.double_play = dp
			play.throw_sec = second - float(times.back())
			play.relay_sec = relay
			return
	play.throw_sec = PitchAndBatPhysics._throw_sec(play.fielder_target, 1, play.fielder_pos, play.get("arm", 60), play.get("fielding", 60))


func _ground_advance(moves: Array[Array]) -> String:
	var play := _active_play_result
	if not _auto_ground_throw:
		_plan_ground_throw()
	if play.get("force_second", false):
		var dp: bool = play.double_play
		bases[0] = false
		_runners[0] = null
		if not dp or outs == 0:
			if bases[2] and (dp or bases[1]):
				_move_runner(3, 4, moves, not dp)
			if bases[1]:
				_move_runner(2, 3, moves)
		if not dp:
			_move_runner(0, 1, moves)
		play.result_label = "DOUBLE PLAY" if dp else "OUT"
		play.play_by_play = "2루에서 1루로 연결해 두 명 아웃!" if dp else "1루 주자 아웃, 타자는 1루 세이프!"
		return "DP" if dp else "OUT"
	for base: int in [3, 2, 1]:
		var forced: bool = range(base).all(func(i: int) -> bool: return bases[i]) # 뒤가 꽉 찬 주자는 무조건 뛴다
		if bases[base - 1] and (base == 3 or not bases[base]) and (forced or _rng.randf() < (0.50 if base == 3 else 0.65)):
			_move_runner(base, base + 1, moves)
	if not moves.is_empty():
		play.result_label = "OUT"
	return "OUT"


func _tag_paths() -> Array[Array]:
	var paths: Array[Array] = []
	var play: Dictionary = _active_play_result
	var depth: float = (play.fielder_target as Vector3).length()
	for base: int in [3, 2]:
		if not bases[base - 1] or (base == 2 and bases[2] and paths.is_empty()):
			continue
		var speed: int = _get_runner_player(base).speed
		var threshold: float = 72.0 if base == 3 else 87.0
		if _rng.randf() < clampf(0.5 + (depth - threshold) / 45.0 + (speed - 60) * 0.008, 0.0, 1.0):
			paths.append([base, base + 1])
	return paths


func _tag_up(moves: Array[Array]) -> String:
	var play: Dictionary = _active_play_result
	var scored: bool = false
	var paths: Array[Array] = _live_paths if play.has("tag_planned") else _tag_paths()
	for path: Array in paths:
		_move_runner(path[0], path[1], moves)
		scored = scored or path[0] == 3
	if not moves.is_empty():
		play.result_label = "SAC FLY" if scored else "OUT"
		play.play_by_play = "3루 주자 홈인!" if scored else "2루 주자가 3루까지 진루합니다."
	return "SF" if scored else "OUT"


func _hit_paths(bases_gained: int, is_error: bool) -> Array[Array]:
	var moves: Array[Array] = []
	var limit: int = 4
	var depth: float = (_active_play_result.get("fielder_target", Vector3.ZERO) as Vector3).length()
	for base: int in [3, 2, 1]:
		if not bases[base - 1]:
			continue
		var dest: int = mini(4, base + bases_gained)
		if not is_error and dest < 4 and (dest == 3 or dest + 1 < limit):
			var chance: float = 0.55 if base == 2 else (0.38 if bases_gained == 2 else 0.22)
			if outs == 2:
				chance += 0.25 if dest == 3 else 0.10
			chance += (_get_runner_player(base).speed - 60) * 0.006 + (depth - 70.0) * 0.008
			if _rng.randf() < clampf(chance, 0.0, 1.0):
				dest += 1
		moves.append([base, dest])
		limit = dest
	moves.append([0, bases_gained])
	return moves


func _advance_runners(bases_gained: int, is_error: bool) -> Array[Array]:
	var moves: Array[Array] = []
	var paths: Array[Array] = _live_paths if not _live_paths.is_empty() else _hit_paths(bases_gained, is_error)
	for path: Array in paths:
		_move_runner(path[0], path[1], moves, not is_error, bases_gained == 4)
	return moves


func _advance_runners_walk() -> Array[Array]:
	var moves: Array[Array] = []
	var forced: int = 0
	while forced < 3 and bases[forced]:
		forced += 1
	for base: int in range(forced, -1, -1):
		_move_runner(base, base + 1, moves)
	return moves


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


## 타석 중에 주자가 잡힌 아웃. 이닝이 이어지면 볼카운트를 그대로 둔다.
func _record_runner_out() -> void:
	var count: Array[int] = [balls, strikes]
	var same_inning: bool = outs < 2
	_record_out()
	if same_inning:
		balls = count[0]
		strikes = count[1]


func _record_out(count: int = 1) -> void:
	_reset_count()
	if _is_gm_full_match:
		_match_sim.set_situation(inning, is_top_inning, outs)
		_match_sim._record_outs(count)
	outs += count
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
	_match_sim._half_started = true
	_match_sim._off.batting_idx = (_match_sim._off.batting_idx + 1) % _match_sim._off.lineup.size()
	_sync_gm_half_inning_matchup(true)


## 타석 결과 기록. 득점·타점·자책은 _score_run, 아웃카운트는 _record_out에서 반영한다.
func _record_gm_plate_appearance(code: String) -> void:
	if pitch_heat_owner==current_pitcher and code!="BB": batter_memory.remember_result(current_batter.player_id,code)
	if not _is_gm_full_match:
		return
	if _me != null and current_batter == _me:
		var faced: Dictionary = GameSession.career_mgr.state.faced_pitchers
		faced[current_pitcher.player_id] = int(faced.get(current_pitcher.player_id, 0)) + 1
	var contact: String = _active_play_result.get("contact_type", _active_play_result.get("result_code", "OUT"))
	_note_location(code)
	var play := _active_play_result
	var defense := ""
	if code in ["OUT","FLY_OUT","LINE_OUT","GROUND_OUT","SF","DP"] and play.get("is_out",false):
		defense = str({"dive":"다이빙 캐치","jump":"점프 캐치","wall_jump":"펜스 캐치"}.get(play.get("field_action",""),""))
	_match_sim.log_pa(current_batter, contact if code == "OUT" and contact in ["GROUND_OUT", "FLY_OUT", "LINE_OUT"] else code,defense,_runners)
	var id := _match_sim.highlight_id
	if code=="HOME_RUN" and float(play.get("home_run_time",0))>0 and play.has("trajectory_points"):
		_clips[id] = {"trajectory_points":play.trajectory_points,"trajectory_times":play.trajectory_times,"distance_m":play.distance_m,"home_run_time":play.home_run_time,"batter":_batter_kit()}
	elif defense!="" and _replay.frames.size()>=4:
		_clips[id] = {"frames":_replay.frames.duplicate(),"kit":_replay.uniform(),"wall":play.get("robbed",false)}
	elif code in ["SINGLE","DOUBLE","TRIPLE"] and play.has("trajectory_points") and play.has("trajectory_times"):
		_clips[id] = {"drive":true,"trajectory_points":play.trajectory_points,"trajectory_times":play.trajectory_times,"batter":_batter_kit()}
	for old in _clips.keys():
		if not _match_sim.highlights.any(func(event: Dictionary) -> bool: return event.id==old): _clips.erase(old)
	var lg: LeagueState = _match_sim.league
	var bl: BattingLine = lg.get_batting_line(current_batter.player_id)
	var pl: PitchingLine = lg.get_pitching_line(current_pitcher.player_id)
	bl.pa += 1
	pl.bf += 1
	match code:
		"BB":
			bl.bb += 1
			pl.bb += 1
		"HBP":
			bl.hbp += 1
			pl.hbp += 1
		"SO":
			bl.ab += 1
			bl.so += 1
			pl.so += 1
		"SF":
			bl.sf += 1
		"SH":
			bl.sh += 1
		"DP":
			bl.ab += 1
			bl.gidp += 1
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
	if _me != null:
		_finalize_career_match()
		return
	_match_finished = true
	if GameSession == null or GameSession.league == null or GameSession.active_game_dict.is_empty():
		return
	var result: Dictionary = _match_sim.finish_game(GameSession.active_game_dict)
	if _match_sim.is_postseason_mode:
		GameSession.season_sim.finish_fall(GameSession.active_game_dict)
	else:
		FuturesAndFinanceManager.record_home_game_ticket_revenue(GameSession.league, _home_team_id)

	# 같은 날짜 나머지 경기 자동 시뮬 & 날짜 1일 전진
	if GameSession.season_sim != null and not _match_sim.is_postseason_mode:
		GameSession.season_sim.news_log.append("[3D 직접 경기] %s %d : %d %s (%d회) — 날짜 진행 완료" % [
			_away_short, away_runs, home_runs, _home_short, inning,
		])
		GameSession.season_sim._roll_injuries(result.participants,GameSession.league.current_day)
		GameSession.season_sim.simulate_day(true)
	GameSession.active_game_dict = {}
	GameSession.live_match = false
	GameSession.autosave_gm()

	if SoundManager != null:
		SoundManager.play("homerun_fanfare")
	if _ceremony != null:
		await _ceremony.finished
	_show_box_score(result["log"], "가을야구 종료" if _match_sim.is_postseason_mode else "경기 종료 · 정규시즌 기록 반영 완료")


func _reset_count() -> void:
	_cut=false
	_guess=-1
	_pickoff_count = 0
	balls = 0
	strikes = 0


func _enter_hold(duration_sec: float) -> void:
	hud.focus_pitch(false)
	state = MatchState.PLAY_RESULT_HOLD
	_state_timer = duration_sec
	_sync_context_actions()


func reset_challenge() -> void:
	_clear_bases()
	_reset_count()
	outs = 0
	inning = 1
	is_top_inning = true
	home_runs = 0
	away_runs = 0
	if challenge_mode == "escape":
		bases.fill(true)
		outs = 2
		strikes = 2
	elif challenge_mode == "situation":
		bases[1] = true
	_sync_all_hud()


func _return_to_ready() -> void:
	hud.focus_pitch(false)
	_replay.reset()
	if challenge_done:
		return
	if not _base_race.is_empty():
		return
	_announce_feats()
	_spectate_wait = 0.4
	if _steal_from > 0: # 파울 등으로 돌아온 주자
		field_tracker.clear_live_runners()
	_steal_from = 0
	_steal_clock = 0.0
	if _spectating and is_user_batting and _me != null and not _me.is_pitcher() and _my_steal_base() > 0:
		_spectate_wait = 2.0 # 동료 타석에서 내가 도루를 지시할 틈
	_auto_pitch_wait = float(batting_lab.get("wait",AUTO_PITCH_SEC))
	hud.strike_zone_widget.show_command_range = true
	field_tracker.set_pitch_size(false)
	# 한 번 던지거나 휘두르면 다음 공은 제구 범위·타격 원이 다시 가운데에서 시작한다
	hud.strike_zone_widget.set_pitch_target(Vector2.ZERO)
	user_pitch_target_norm = Vector2.ZERO
	hud.strike_zone_widget.set_pci(Vector2.ZERO, hud.strike_zone_widget.pci_radius_norm)
	if not batting_lab.is_empty():
		_reset_count()
		home_runs = 0
		away_runs = 0
	if practice_batting: # 타격 훈련은 매번 빈 베이스, 0아웃에서 다시 친다
		_clear_bases()
		outs = 0
	if not challenge_mode.is_empty():
		reset_challenge()
	else:
		_plan_ai_baserunning()
	hud.base_diamond_widget.set_live(false)
	state = MatchState.READY # 먼저 풀어야 미뤄둔 타자·투수 교체가 화면에 반영된다
	if _me != null and not _match_finished and balls == 0 and strikes == 0:
		_advance_to_user_moment()
	if duel != null and _start_duel_pitch():
		return
	if _matchup_dirty and not _match_finished:
		_sync_gm_half_inning_matchup(true)
	if _match_finished:
		state = MatchState.READY
		field_tracker.hide_ball()
		field_tracker.set_tracking_visible(false)
		hud.set_controls_for_tracking(false)
		_sync_all_hud()
		return
	state = MatchState.READY
	field_tracker.hide_ball()
	field_tracker.finish_runners()
	field_tracker.reset_fielders_to_home()
	field_tracker.set_tracking_visible(false)
	hud.set_controls_for_tracking(false)
	pitcher_slot.play_idle()
	catcher_slot.play_idle()
	_set_batting_stance()
	camera_rig.set_camera_mode(
		MatchCameraRig.CameraMode.BATTER_VIEW if is_user_batting else MatchCameraRig.CameraMode.PITCHER_VIEW,
		0.45
	)
	_sync_all_hud()
	_save_match()
	var half: int = inning * 2 + int(not is_top_inning)
	var changed: bool = half != _shown_half
	_shown_half = half
	if _ask_if_tired():
		return
	if changed and _is_gm_full_match and (_me == null or _me.is_pitcher()) and outs == 0 and balls == 0 and strikes == 0 and not bases.has(true):
		_show_half_menu()
	else:
		_introduce_batter()


## 내 타자가 이 투수를 몇 타석 상대했나. 커리어가 아니면 모두 보여준다
func _faced(p: PlayerData) -> int:
	if _me == null:
		return PitchTendency.REVEAL_COUNT
	return int(GameSession.career_mgr.state.faced_pitchers.get(p.player_id, 0))


## 내 투수가 지금 마운드에서 직접 던지는 중인가
func _on_my_mound() -> bool:
	return _me != null and _me.is_pitcher() and not _match_finished and not _spectating and not is_user_batting and _user_team().pitcher == _me


## 체력이 25%까지 떨어지면 한 번 묻는다. 계속 던지면 0%에서 감독이 바꾼다.
func _ask_if_tired() -> bool:
	if _asked_tired or not _on_my_mound() or _energy_ratio() > TIRED_ASK_ENERGY:
		return false
	_asked_tired = true
	get_tree().paused = true
	hud.show_menu("투구 체력 %d%%" % roundi(_energy_ratio() * 100.0), "구속과 제구가 떨어지고 있어요. 더 던질까요?", [
		["더 던지기", _introduce_batter],
		["마운드에서 내려가기", _leave_mound],
	])
	return true


func _confirm_leave_mound() -> void:
	if not _on_my_mound() or state != MatchState.READY:
		hud.show_banner("내가 던질 때만 내려갈 수 있어요", Color(1.0, 0.6, 0.3), 1.4)
		return
	get_tree().paused = true
	hud.show_menu("마운드에서 내려갈까요?", "불펜 투수가 지금 볼카운트를 이어 던지고\n남은 경기는 자동으로 진행됩니다.", [
		["내려가기", _leave_mound],
		["계속 던지기", func() -> void: pass],
	])


## 강판: 불펜 투수가 지금 볼카운트를 이어 던지고, 이 타석이 끝나면 남은 경기는 자동으로 진행한다
func _leave_mound() -> void:
	if not _on_my_mound() or state != MatchState.READY:
		hud.show_banner("내가 던질 때만 내려갈 수 있어요", Color(1.0, 0.6, 0.3), 1.4)
		return
	var mine: GameSimulator.TeamGameState = _user_team()
	_match_sim.set_situation(inning, is_top_inning, outs)
	_match_sim._bases = _runners.duplicate()
	var rp: PlayerData = _match_sim._choose_reliever(_match_sim._lead_for(mine))
	if rp == null:
		hud.show_banner("나올 불펜 투수가 없어요", Color(1.0, 0.6, 0.3), 1.4)
		return
	_match_sim.change_pitcher(mine, rp)
	_sync_gm_half_inning_matchup(false)
	hud.show_banner("강판 · %s 등판" % rp.display_name, Color(0.45, 0.92, 1.0), 1.6)
	_return_to_ready()


## 이닝 교대: 다음 타자 세 명을 보여주고 직접 할지 자동으로 넘길지 고른다
func _show_half_menu() -> void:
	var off: GameSimulator.TeamGameState = _match_sim._off
	var lines: Array[String] = []
	for i: int in range(3):
		var idx: int = (off.batting_idx + i) % off.lineup.size()
		var p: PlayerData = off.lineup[idx]
		var line: BattingLine = _match_sim.league.get_batting_line(p.player_id)
		lines.append("%d번  %s   타율 %.3f  홈런 %d" % [idx + 1, p.display_name, line.avg(), line.hr])
	_half_wait = 6.0
	hud.batter_intro.hide()
	hud.show_menu(
		"%d회%s   %s %d : %d %s" % [inning, "초" if is_top_inning else "말", _away_short, away_runs, home_runs, _home_short],
		("우리 팀 공격" if is_user_batting else "우리 팀 수비") + "\n\n" + "\n".join(lines),
		[["경기 진행", _introduce_batter], ["이닝 자동 진행", _auto_this_half]]
	)


func _auto_this_half() -> void:
	if _me != null:
		_skip_current_half()
		return
	var half: int = _half_id()
	_match_sim.set_situation(inning, is_top_inning, outs)
	_match_sim._bases = _runners.duplicate()
	if _match_sim.play_until(func() -> bool: return _half_id() != half):
		_pull_from_sim()
		_sync_gm_half_inning_matchup(true)
	else:
		_pull_from_sim()
		_finalize_gm_match()
	_return_to_ready()


## 새 타자의 얼굴과 시즌 기록. 빠르게 넘기는 관전 중에는 보여주지 않는다.
var _sign := {}

func _take_sign() -> void:
	if _sign.is_empty() or state!=MatchState.READY or is_user_batting or _spectating or _match_finished: return
	hud._select_pitch_button(_sign.index)
	user_pitch_target_norm = _sign.spot
	hud.strike_zone_widget.set_pitch_target(_sign.spot)
	hud._pitch_hint.text = "사인 적용 · 구종을 눌러 시작"
	UiThemeHelper.pulse(15)

func _introduce_batter() -> void:
	_sign = {}
	if _is_gm_full_match and not is_user_batting and not _spectating and not _match_finished:
		var memory := batter_memory if pitch_heat_owner==current_pitcher else BatterMemory.new()
		_sign = memory.sign_for(current_pitcher,current_batter,balls,strikes,pitcher_slot.get_release_world_position())
		if not _sign.is_empty():
			var tile: PitchTypeData = _pitch_tiles()[_sign.index]
			_sign.label = tile.display_name+" · "+String(_sign.label).get_slice(" · ",1)
			hud._pitch_hint.text = ("터널" if _sign.tunnel>=0.70 else "포수")+" · "+_sign.label+"  적용"

	if not _is_gm_full_match or _match_finished or current_batter == _introduced or balls > 0 or strikes > 0:
		return
	_introduced = current_batter
	if _spectating and GameSession.career_mgr.state.match_speed > 1:
		return
	if _spectating:
		_spectate_wait = maxf(_spectate_wait, BatterIntroCard.SHOW_SEC)
	hud.batter_intro.show_batter(current_batter, _match_sim._off.lineup.find(current_batter) + 1, _match_sim.league.get_batting_line(current_batter.player_id), batter_slot)

static func _rate(line: Dictionary, pitching: bool) -> String:
	var n := int(line.get("outs" if pitching else "ab",0))
	if n <= 0: return "–"
	return "%.2f" % (27.0*int(line.get("er",0))/n) if pitching else "%.3f" % (float(line.get("h",0))/n)


# Display-only player of the game. Never changes awards, season records or payouts.
static func _game_star(chart: Dictionary, pitchers: Array) -> String:
	var best := 0.0
	var star := ""
	for batter: Dictionary in chart.values():
		var bases_hit := 0
		var hits := 0
		var rbi := 0
		for inning_rows: Array in batter.results.values():
			for pa: Dictionary in inning_rows:
				var bases_on_hit := int({"HOME_RUN":4,"TRIPLE":3,"DOUBLE":2,"SINGLE":1}.get(pa.code,0))
				hits += int(bases_on_hit>0)
				bases_hit += bases_on_hit
				rbi += int(pa.get("rbi",0))
		if bases_hit+rbi > best:
			best = bases_hit+rbi
			star = "%s   %d안타 %d타점" % [batter.name,hits,rbi]
	for app: Dictionary in pitchers:
		var score := int(app.outs)/4.0+int(app.get("so",0))*0.4-int(app.get("er",0))*1.5
		if score > best and app.get("p") != null:
			best = score
			star = "%s   %d.%d이닝 %d탈삼진" % [app.p.display_name,int(app.outs)/3,int(app.outs)%3,int(app.get("so",0))]
	return star

func _note_location(code: String) -> void:
	if _watch_only or _me == null or _me not in [current_pitcher,current_batter] or _match_sim.is_futures: return
	if code in ["BB","HBP","SF","SH","SAC"] or not _active_pitch_info.has("actual_zone_norm"): return
	var hit := code in ["SINGLE","DOUBLE","TRIPLE","HOME_RUN"]
	if _me == current_pitcher:
		_count_pitch_stat("at_bats")
		if hit: _count_pitch_stat("hits")
	var pt: Vector2 = _active_pitch_info.actual_zone_norm
	if absf(pt.x)<=1 and absf(pt.y)<=1:
		var index := clampi(floori((1-pt.y)*1.5),0,2)*3+clampi(floori((pt.x+1)*1.5),0,2)
		_count_location("ab"+str(index))
		if hit: _count_location("h"+str(index))
	if code != "SO" and _active_batted_info.has("spray_angle_deg"):
		var angle := float(_active_batted_info.spray_angle_deg)
		if absf(angle)<=45: _count_location("dir"+str(clampi(floori((angle+45)/18),0,4)))


func _count_location(key: String) -> void:
	_locations[key] = int(_locations.get(key,0))+1


# =====================================================================
# 친구와 맞대결. 투수 쪽이 공을, 타자 쪽이 스윙·타구·볼카운트를 정한다
# =====================================================================

func _setup_duel() -> void:
	for side: int in 2:
		var card := duel.card(side)
		_duel_players.append([DuelLink.unpack(card, true, duel.even), DuelLink.unpack(card, false, duel.even)])
	_user_is_home = duel.is_host
	_away_short = String(duel.card(0).get("name", "")).left(6)
	_home_short = String(duel.card(1).get("name", "")).left(6)
	hud.set_gm_match_mode(false, _away_short, _home_short)
	hud.set_career_mode(true)
	hud._ibb_btn.disabled = true
	duel.lost.connect(_on_duel_lost)
	_sync_duel_sides(0.0)


## 초에는 홈(방장)이 던지고 말에는 원정이 던진다
func _sync_duel_sides(pan: float) -> void:
	var fielding := int(is_top_inning)
	is_user_batting = is_top_inning != _user_is_home
	current_pitcher = _duel_players[fielding][0]
	current_batter = _duel_players[1 - fielding][1]
	_practice_effort = _duel_effort[fielding]
	_practice_pitches = 0
	selected_pitch_index = 0
	var colors: Array[Color] = []
	for side: int in [fielding, 1 - fielding]:
		var card := duel.card(side)
		var main: Color = card.c1 if card.get("c1") is Color else Color("205ca8")
		var accent: Color = card.c2 if card.get("c2") is Color else Color.WHITE
		if side == 0 and main.is_equal_approx(duel.card(1).get("c1", Color.BLACK)): # 같은 구단이면 원정은 색을 뒤집어 입는다
			var keep := main
			main = accent
			accent = keep
		colors.append_array([main, accent])
	_apply_active_matchup_visuals(colors[0], colors[1], colors[2], colors[3])
	hud.set_batting_mode(is_user_batting)
	hud.populate_pitch_repertoire(_pitch_tiles(), _in_moment(current_pitcher).get_max_velocity_kmh() + PitchAndBatPhysics.form_velocity_bonus(current_pitcher.pitching_form))
	fielders_data = _build_labeled_fielders(74)
	field_tracker.setup_fielders(fielders_data)
	field_tracker.set_team_colors(colors[0], colors[1], colors[2], colors[3])
	field_tracker.dress_roster({}, current_pitcher)
	hud.strike_zone_widget.set_pci(Vector2.ZERO, PitchAndBatPhysics.get_pci_radius_norm(_in_moment(current_batter), hud.swing_mode))
	camera_rig.set_camera_mode(MatchCameraRig.CameraMode.BATTER_VIEW if is_user_batting else MatchCameraRig.CameraMode.PITCHER_VIEW, pan)
	_duel_hint()


func _duel_hint() -> void:
	if is_user_batting:
		hud.set_broadcast("친구가 던지기를 기다리는 중", "공이 오면 탭으로 스윙 · 밀어서 방향 타격")
	else:
		hud.set_broadcast("내가 던질 차례", "드래그로 조준 · 구종을 누르고 한 번 더 누르면 투구")


## 이름 붙이거나 특화한 내 구종
func _duel_research() -> Dictionary:
	var data: Variant = (duel.card(int(is_top_inning)).pitcher as Dictionary).get("research", {})
	return data if data is Dictionary else {}


func _send_duel_pitch() -> void:
	if is_user_batting:
		_duel_seed = _duel_pitch.seed
		return
	_duel_effort[int(is_top_inning)] = _practice_effort
	_duel_seed = int(_rng.randi())
	duel.send({"k": "pitch", "info": _active_pitch_info, "index": selected_pitch_index, "effort": _practice_effort, "seed": _duel_seed})


## 맞은 공이 어떻게 됐는지. 잡히지 않는 파울과 헛스윙은 빈 값
func _duel_play(eval: Dictionary, swing_mode: String) -> Dictionary:
	if eval.outcome == "FOUL" and swing_mode != "BUNT":
		return _foul_fly(eval)
	if eval.outcome != "IN_PLAY":
		return {}
	_tire_fielders()
	return PitchAndBatPhysics.simulate_batted_ball_and_defense(eval, _in_moment(current_batter), fielders_data, _rng)


## 친구에게서 온 내용을 순서대로, 지금 쓸 수 있는 것만 꺼낸다
func _read_duel() -> void:
	while not duel.inbox.is_empty() and not _match_finished:
		var msg: Dictionary = duel.inbox[0]
		match msg.k:
			"windup":
				if state != MatchState.READY or not is_user_batting:
					return
				_enter_windup()
			"pitch":
				if state != MatchState.WINDUP or not is_user_batting:
					return
				_duel_pitch = msg
			"swing", "take":
				if state != MatchState.PITCH_IN_FLIGHT or is_user_batting:
					return
				_duel_answer = msg
			_:
				return # state는 _settle_duel이 꺼낸다
		duel.inbox.pop_front()


## 한 공의 장면이 끝났을 때. 타자 쪽은 점수판을 보내고, 투수 쪽은 받은 점수판에 맞춘다. 아직 안 왔으면 false
func _settle_duel() -> bool:
	if is_user_batting:
		duel.send({"k": "state", "away": away_runs, "home": home_runs, "inning": inning, "top": is_top_inning, "balls": balls, "strikes": strikes, "outs": outs, "bases": bases})
		return true
	if duel.inbox.is_empty() or duel.inbox[0].k != "state":
		return false
	var now: Dictionary = duel.inbox.pop_front()
	away_runs = now.away
	home_runs = now.home
	inning = now.inning
	is_top_inning = now.top
	balls = now.balls
	strikes = now.strikes
	outs = now.outs
	bases.assign(now.bases)
	return true


## 다음 공 준비. 경기가 끝났으면 true
func _start_duel_pitch() -> bool:
	_duel_pitch = {}
	_duel_answer = {}
	var fresh := inning * 2 + int(not is_top_inning) != _shown_half
	if DuelLink.is_over(duel.innings, inning, is_top_inning, away_runs, home_runs, fresh):
		_finish_duel()
		return true
	if fresh:
		_sync_duel_sides(0.45)
		hud.show_banner("공수 교대  ·  %s" % ("내가 칠 차례" if is_user_batting else "내가 던질 차례"), UiThemeHelper.COL_GOLD, 1.8)
	else:
		_duel_hint()
	return false


func _finish_duel() -> void:
	_match_finished = true
	field_tracker.hide_ball()
	field_tracker.set_tracking_visible(false)
	hud.set_controls_for_tracking(false)
	_sync_all_hud()
	var gap := (home_runs - away_runs) * (1 if _user_is_home else -1)
	SoundManager.play("homerun_fanfare" if gap > 0 else "crowd_cheer")
	# 연결은 나갈 때 끊는다. 지금 끊으면 마지막 점수가 친구에게 닿지 못할 수 있다
	hud.show_menu("이겼어요!" if gap > 0 else ("졌어요" if gap < 0 else "무승부"), "%s  %d : %d  %s" % [_away_short, away_runs, home_runs, _home_short], [["나가기", _leave_match]])


func _show_duel_exit() -> void:
	if _match_finished:
		return
	if hud.menu_open():
		hud.close_menu()
		return
	hud.show_menu("경기를 그만둘까요?", "나가면 친구의 경기도 끝납니다.", [["계속하기", func() -> void: pass], ["나가기", _leave_match]])


func _on_duel_lost() -> void:
	if _match_finished:
		return
	for msg: Dictionary in duel.inbox: # 마지막 점수가 이미 와 있으면 끝난 경기다. 장면을 마저 보고 결과를 띄운다
		if msg.k == "state" and DuelLink.is_over(duel.innings, msg.inning, msg.top, msg.away, msg.home, msg.inning * 2 + int(not msg.top) != _shown_half):
			return
	_match_finished = true
	hud.show_menu("연결이 끊겼어요", "친구가 나갔거나 와이파이가 끊겼습니다.\n%s  %d : %d  %s" % [_away_short, away_runs, home_runs, _home_short], [["나가기", _leave_match]])
