extends Node
## 2D 구단 운영 / 선수 커리어 / 3D 투타 인게임 씬 간 상태를 공유하는 세션 Autoload.

var league: LeagueState = null
var season_sim: SeasonSimulator = null
var career_mgr: CareerManager = null
var gm_event_engine: ScenarioEventEngine = null

var active_game_dict: Dictionary = {} # GM 3D 직접 플레이 진입 시 연동할 오늘 경기
var is_career_3d_mode: bool = false # 커리어 모드 본인 타석/등판 3D 출전 여부
var pending_career_3d_result: Dictionary = {} # 3D에서 플레이 완료 후 커리어 대시보드로 반환할 기록
var return_scene_path: String = "res://scenes/ui/gm_dashboard_scene.tscn"


func _ready() -> void:
	gm_event_engine = ScenarioEventEngine.new()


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
	is_career_3d_mode = false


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
