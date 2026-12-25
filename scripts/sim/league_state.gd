class_name LeagueState
extends RefCounted
## KBO 리그 전체 런타임 상태 (구단, 선수 DB, 일정, 시즌 기록, 경기 로그).
## 시뮬레이터·UI·세이브 시스템이 공유하는 단일 진실 공급원(Single Source of Truth).

var season_year: int = 2027
var current_day: int = 0 # 개막일 기준 달력 일차
var user_team_id: String = ""
var auto_manage_user_team: bool = true

var teams: Array[TeamData] = []
var players: Dictionary = {} # player_id(String) -> PlayerData
var team_player_ids: Dictionary = {} # team_id(String) -> Array[String]

var career_id := "" # 커리어의 내 선수. 엔트리 자동 정리가 건드리지 않는다 (저장하지 않고 하루를 넘길 때마다 다시 적는다)
var schedule: Array[Dictionary] = []
var schedule_by_day: Dictionary = {} # day_index(int) -> Array[int] (schedule 인덱스)

var season_batting: Dictionary = {} # player_id -> BattingLine
var season_pitching: Dictionary = {} # player_id -> PitchingLine
var career_batting: Dictionary = {}
var career_pitching: Dictionary = {}

var game_logs: Array[Dictionary] = []
var rotation_index: Dictionary = {} # team_id -> int
var team_runs_scored: Dictionary = {} # team_id -> int
var team_runs_allowed: Dictionary = {}
var gm_plans: Dictionary = {}
var gm_strategy: Dictionary = {}
var custom_lineup_ids: Dictionary = {} # team_id -> Array[String] (9명 타순)
var custom_lineup_positions: Dictionary = {} # team_id -> Array[String] (9개 포지션)
var custom_rotation_ids: Dictionary = {} # team_id -> Array[String] (최대 5선발 순서)


func add_team(team: TeamData) -> void:
	teams.append(team)
	team_player_ids[team.team_id] = [] as Array[String]
	team_runs_scored[team.team_id] = 0
	team_runs_allowed[team.team_id] = 0
	rotation_index[team.team_id] = 0


func get_team(team_id: String) -> TeamData:
	for t: TeamData in teams:
		if t.team_id == team_id:
			return t
	return null


func add_player(p: PlayerData) -> void:
	players[p.player_id] = p
	if not p.team_id.is_empty():
		_ensure_team_list(p.team_id).append(p.player_id)
		check_number(p)


func get_player(player_id: String) -> PlayerData:
	return players.get(player_id, null) as PlayerData


func _ensure_team_list(team_id: String) -> Array[String]:
	if not team_player_ids.has(team_id):
		team_player_ids[team_id] = [] as Array[String]
	return team_player_ids[team_id] as Array[String]


## 선수 소속 변경 (트레이드/FA/방출 공용). new_team_id가 빈 문자열이면 무소속(FA).
func transfer_player(p: PlayerData, new_team_id: String) -> void:
	if not p.team_id.is_empty() and team_player_ids.has(p.team_id):
		var lst: Array[String] = team_player_ids[p.team_id] as Array[String]
		lst.erase(p.player_id)
	p.team_id = new_team_id
	if not new_team_id.is_empty():
		_ensure_team_list(new_team_id).append(p.player_id)
		check_number(p)


## status < 0 이면 소속 전원, 아니면 해당 RosterStatus만 필터링
func get_team_players(team_id: String, status: int = -1) -> Array[PlayerData]:
	var result: Array[PlayerData] = []
	if not team_player_ids.has(team_id):
		return result
	for pid: String in team_player_ids[team_id] as Array[String]:
		var p: PlayerData = players.get(pid, null) as PlayerData
		if p == null:
			continue
		if status < 0 or int(p.roster_status) == status:
			result.append(p)
	return result


func get_batting_line(player_id: String) -> BattingLine:
	if not season_batting.has(player_id):
		season_batting[player_id] = BattingLine.new()
	return season_batting[player_id] as BattingLine


func get_pitching_line(player_id: String) -> PitchingLine:
	if not season_pitching.has(player_id):
		season_pitching[player_id] = PitchingLine.new()
	return season_pitching[player_id] as PitchingLine


func games_played_count() -> int:
	var n: int = 0
	for g: Dictionary in schedule:
		if bool(g.get("played", false)):
			n += 1
	return n


func team_games_played(team_id: String) -> int:
	var t: TeamData = get_team(team_id)
	return t.wins + t.losses + t.draws if t != null else 0


func current_date_string() -> String:
	return KboCalendar.format_date(season_year, current_day)


## KBO 순위: 승률 = 승 / (승 + 패), 무승부는 승률 계산에서 제외. 게임차 = ((1위승-팀승) + (팀패-1위패)) / 2
func get_standings() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for t: TeamData in teams:
		var decided: int = t.wins + t.losses
		var pct: float = float(t.wins) / float(decided) if decided > 0 else 0.0
		rows.append({
			"team_id": t.team_id,
			"team_name": t.team_name,
			"g": t.wins + t.losses + t.draws,
			"w": t.wins,
			"l": t.losses,
			"d": t.draws,
			"pct": pct,
			"rs": int(team_runs_scored.get(t.team_id, 0)),
			"ra": int(team_runs_allowed.get(t.team_id, 0)),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["pct"]), float(b["pct"])):
			return float(a["pct"]) > float(b["pct"])
		return int(a["w"]) > int(b["w"])
	)
	if not rows.is_empty():
		var top: Dictionary = rows[0]
		for row: Dictionary in rows:
			row["gb"] = (float(int(top["w"]) - int(row["w"])) + float(int(row["l"]) - int(top["l"]))) * 0.5
	return rows


## 시즌 종료 시 시즌 기록을 통산 기록으로 누적
func roll_season_into_career() -> void:
	for pid: String in season_batting.keys():
		if not career_batting.has(pid):
			career_batting[pid] = BattingLine.new()
		(career_batting[pid] as BattingLine).add(season_batting[pid] as BattingLine)
	for pid: String in season_pitching.keys():
		if not career_pitching.has(pid):
			career_pitching[pid] = PitchingLine.new()
		(career_pitching[pid] as PitchingLine).add(season_pitching[pid] as PitchingLine)

func facility(key: String) -> int:
	return int(gm_strategy.get("facilities",{}).get(user_team_id,{}).get(key,0))

func orders() -> Dictionary:
	return gm_strategy.get("orders",{}).get("%d/%s/%d"%[season_year,user_team_id,current_day],{})

func club_morale() -> int:
	var roster:=get_team_players(user_team_id,PlayerData.RosterStatus.FIRST_TEAM)
	var total:=0
	for p in roster: total+=p.morale
	return roundi(float(total)/roster.size()) if roster.size() else 55

func check_number(p: PlayerData) -> void:
	var taken: Array=gm_strategy.get("numbers",{}).get(p.team_id,[])
	if not taken.has(p.jersey_number()): return
	var used:=get_team_players(p.team_id).map(func(q):return q.jersey_number())
	for n in range(1,100):
		if n not in taken and n not in used:
			p.assigned_number=n
			break
