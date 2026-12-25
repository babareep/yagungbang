extends Node
## 2D 구단 운영 / 선수 커리어 / 3D 투타 인게임 씬 간 상태를 공유하는 세션 Autoload.

var league: LeagueState = null
var season_sim: SeasonSimulator = null
var career_mgr: CareerManager = null
var gm_event_engine: ScenarioEventEngine = null

var managed_game: GameSimulator
var active_game_dict: Dictionary = {} # GM 3D 직접 플레이 진입 시 연동할 오늘 경기
var is_career_3d_mode: bool = false # 커리어 모드 본인 타석/등판 3D 출전 여부
var career_watch_only: bool = false # 내가 못 나가는 우리 팀 경기를 처음부터 끝까지 관전
var live_match: bool = false # 3D 실제 경기 진행 중: 기록이 확정 전이라 시즌 자동 저장을 멈춘다
var autosave_enabled: bool = DisplayServer.get_name() != "headless" # 자동 테스트가 실제 저장을 덮어쓰지 않도록
var auto_slot: String = "auto"
var _save_mgr: SaveManager = SaveManager.new()
var return_scene_path: String = "res://scenes/ui/gm_dashboard_scene.tscn"


func _ready() -> void:
	gm_event_engine = ScenarioEventEngine.new()


# =====================================================================
# 자동 저장 · 이어하기
# =====================================================================

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		flush_match()
		autosave_career()
		autosave_gm()


func _exit_tree() -> void:
	flush_match()


func autosave_career() -> void:
	if not autosave_enabled or live_match or career_mgr == null or career_mgr.state.player == null:
		return
	var err: Error = _save_mgr.save_career_slot(auto_slot + "_career", career_mgr)
	if err != OK:
		push_warning("커리어 자동 저장 실패: %s" % error_string(err))


func autosave_gm(explicit := false) -> Error:
	if (not autosave_enabled and not explicit) or live_match or league == null:
		return ERR_UNAVAILABLE
	var err: Error = _save_mgr.save_gm_slot(auto_slot + "_gm", league, season_sim)
	if err != OK:
		push_warning("감독 모드 자동 저장 실패: %s" % error_string(err))
	return err


func has_autosave(mode: String) -> bool:
	return _save_mgr.has_slot(auto_slot + "_" + mode)


## mode: "career" | "gm". 자동 저장의 요약(팀·날짜·성적)을 돌려준다. 없으면 빈 Dictionary.
func get_autosave_meta(mode: String) -> Dictionary:
	return _save_mgr.get_slot_meta(auto_slot + "_" + mode)


## mode: "career" | "gm"
func load_autosave(mode: String) -> bool:
	var res: Dictionary = _save_mgr.load_slot_into_objects(auto_slot + "_" + mode)
	if not bool(res.get("ok", false)):
		return false
	live_match = false
	if mode == "career":
		career_mgr = res["career_mgr"] as CareerManager
	else:
		league = res["league"] as LeagueState
		season_sim = res["season_sim"] as SeasonSimulator
	return true


func keep_previous_autosave(mode: String) -> void:
	if autosave_enabled:
		_save_mgr.keep_previous(auto_slot + "_" + mode)


func save_match(snapshot: Dictionary) -> Error:
	if not autosave_enabled:
		return OK
	flush_match()
	# 공마다 저장하므로 파일 쓰기는 뒤에서 한다. 화면이 멈칫하지 않게
	_match_task = WorkerThreadPool.add_task(_write_match.bind(auto_slot + "_match", snapshot.duplicate(true)))
	return OK


var _match_task := -1
var _match_err: Error = OK


func _write_match(slot: String, snapshot: Dictionary) -> void:
	_match_err = _save_mgr.save_match(slot, snapshot)


## 뒤에서 쓰던 경기 저장이 끝나기를 기다리고 결과를 돌려준다
func flush_match() -> Error:
	if _match_task < 0:
		return OK
	WorkerThreadPool.wait_for_task_completion(_match_task)
	_match_task = -1
	if _match_err != OK:
		push_warning("경기 자동 저장 실패: %s" % error_string(_match_err))
	return _match_err


## 지금 커리어에서 이어할 수 있는 경기. 없으면 빈 Dictionary.
func load_match() -> Dictionary:
	flush_match()
	if career_mgr == null or career_mgr.state.match_token == 0:
		return {}
	var snap: Dictionary = _save_mgr.load_match(auto_slot + "_match")
	return snap if int(snap.get("token", 0)) == career_mgr.state.match_token else {}


func clear_match() -> void:
	flush_match()
	if autosave_enabled:
		_save_mgr.delete_slot(auto_slot + "_match")


func ensure_gm_session(seed_value: int = 20270328, user_team_id: String = "SEO") -> void:
	if league != null and season_sim != null:
		return
	start_new_gm_session(seed_value, user_team_id)


func start_new_gm_session(seed_value: int = 20270328, user_team_id: String = "SEO") -> void:
	league = SeasonSimulator.create_new_league(seed_value, 2027)
	league.user_team_id = user_team_id
	league.auto_manage_user_team = false
	season_sim = SeasonSimulator.new(league, seed_value + 77)
	active_game_dict = {}
	managed_game = null
	is_career_3d_mode = false


## 친구와 맞대결 연결. 화면이 바뀌어도 이어지도록 여기에 둔다
var duel: DuelLink = null


func open_duel() -> DuelLink:
	end_duel()
	duel = DuelLink.new()
	var career := career_mgr
	if career == null and has_autosave("career"): # 메인 화면에서 바로 왔으면 저장된 선수를 읽기만 한다
		career = _save_mgr.load_slot_into_objects(auto_slot + "_career").get("career_mgr")
	duel.mine = DuelLink.my_card(career)
	add_child(duel)
	return duel


func end_duel() -> void:
	if duel != null:
		duel.close()
		duel.queue_free()
		duel = null


func ensure_career_manager() -> CareerManager:
	if career_mgr == null:
		career_mgr = CareerManager.new()
	return career_mgr


## 오늘 날짜에 우리 팀 경기가 있다면 반환
func get_today_user_game() -> Dictionary:
	if league == null:
		return {}
	if not league.schedule_by_day.has(league.current_day):
		return {}
	var indices: Array = league.schedule_by_day[league.current_day] as Array
	for gi_var: Variant in indices:
		var g: Dictionary = league.schedule[int(gi_var)]
		if not bool(g["played"]) and (String(g["away"]) == league.user_team_id or String(g["home"]) == league.user_team_id):
			return g
	return {}
