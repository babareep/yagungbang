class_name GameSimulator
extends RefCounted

const ClubOps = preload("res://scripts/sim/gm_operations.gd")
## KBO 고속 경기 시뮬레이션 엔진 (타석 단위 확률 모델).
## - 타자(컨택/파워/선구/주루/클러치) vs 투수(구속/구위/제구/위기관리) + 플래툰 + 피로도 반영
## - 볼넷/사구/삼진/홈런/인플레이(안타·장타·땅볼·뜬공·직선타·병살·희생플라이·실책) 판정
## - 도루, 주자 진루, 자책/비자책 구분, 선발 투구수 관리, 상황별 불펜 운용(마무리/셋업/추격조)
## - 연장 최대 11회(무승부), 끝내기, 승/패/세이브/홀드 자동 판정

class TeamGameState:
	extends RefCounted
	var team_id: String = ""
	var lineup: Array[PlayerData] = []
	var positions: Array[String] = []
	var defense: Dictionary = {} # pos -> PlayerData
	var batting_idx: int = 0
	var pitcher: PlayerData = null
	var starter: PlayerData = null
	var bullpen: Array[PlayerData] = []
	var used_pitcher_ids: Dictionary = {}
	var appearances: Array[Dictionary] = []
	var pitch_count: int = 0
	var extra_effort: float = 0.0
	var workload: float:
		get:
			return pitch_count + extra_effort
	var starter_limit: int = 100
	var runs: int = 0
	var hits: int = 0
	var errors: int = 0
	var line_score: Array[int] = []
	var team_fielding: float = 60.0
	var run_m: Dictionary = {} # player_id -> 이번 경기에 수비하며 뛴 거리(m). 많이 뛰면 지친다

	func runs_this_inning() -> int:
		var closed: int = 0
		for r: int in line_score:
			closed += r
		return runs - closed

	func close_inning() -> void:
		line_score.append(runs_this_inning())

const GB_FIELDERS: Array[String] = ["P", "C", "1B", "2B", "3B", "SS"]
const GB_WEIGHTS: Array[float] = [0.08, 0.02, 0.14, 0.25, 0.21, 0.30]
const FB_FIELDERS: Array[String] = ["LF", "CF", "RF", "2B", "SS", "3B", "1B", "C"]
const FB_WEIGHTS: Array[float] = [0.26, 0.32, 0.26, 0.04, 0.04, 0.03, 0.03, 0.02]
const LD_FIELDERS: Array[String] = ["LF", "CF", "RF", "SS", "2B", "3B", "1B"]
const LD_WEIGHTS: Array[float] = [0.20, 0.20, 0.20, 0.14, 0.12, 0.08, 0.06]

var league: LeagueState = null
var career_progress: Dictionary = {}
var duel_rows: Dictionary = {}
var condition_player: PlayerData
var condition_delta := 0
var mate_boost := {} # 리더 효과: 동료마다 이번 경기에 받는 힘
var gear := {} # 내 선수가 낀 장비가 보태는 값
var career_style := ""
var trust := 50
var career_records: Array[String] = []


var career_ref: WeakRef

func set_career_condition(st: CareerState) -> void:
	career_ref = weakref(st)
	condition_player = st.player
	gear = Gear.totals(st)
	mate_boost = TeamPower.boosts(st)
	career_progress = st.progress
	condition_delta = maxi(int(st.progress.get("scouted",false)), SupportTeam.grade(st, "analyst")) + st.condition_bonus() + st.recent_form() - (1 if st.form_days > 0 else 0)
	career_style = st.active_style()
	trust = st.manager_trust
	career_records = st.acquired_traits.duplicate()
	if "불패의 에이스" in career_records:
		condition_delta += 1


func effort_factor(p: PlayerData) -> float:
	if p != condition_player:
		return 1.0
	return (1.0 - gear.get("effort", 0) * 0.01) * (0.90 if career_style == "이닝이터" else 1.0) * (0.95 if "철완" in career_records else (0.97 if "필승조" in career_records else 1.0))


func whiff_bonus(p: PlayerData) -> float:
	if p != condition_player:
		return 0.0
	return (0.05 if career_style == "닥터K" else 0.0) + (0.02 if "탈삼진 머신" in career_records else (0.01 if "수호신" in career_records else 0.0))


func bonus_for(p: PlayerData) -> int:
	return condition_delta if p == condition_player else int(mate_boost.get(p.player_id, 0))


func gear_for(p: PlayerData, key: String) -> int:
	return int(gear.get(key, 0)) if p == condition_player else 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _away: TeamGameState = null
var _home: TeamGameState = null
var _off: TeamGameState = null
var _def: TeamGameState = null
var _matchup_preset: Dictionary = {}

func _policy(team_id: String,key: String) -> int:
	if condition_player != null or is_futures or team_id != league.user_team_id: return 0
	return int(league.gm_strategy.get(key,0))

var manager_team := ""
var order_call := ""
var last_result := ""
var _resume_pa := false
var _bases: Array = [null, null, null]
var _outs: int = 0
var _inning: int = 1
var _is_top: bool = true
var _game_over: bool = false
var _hr_in_progress: bool = false
var _lead_state: int = 0
var _go_ahead: Dictionary = {}
var starters_cost := {}
var _participants: Array[PlayerData] = []
var _half_started: bool = false # 이번 공격에서 첫 타석을 이미 시작했는지
var featured: PlayerData = null # 커리어 모드의 내 선수: 반드시 출전하고 직접 조작 대상이 된다
var is_futures: bool = false # 2군 경기: 2군 선수로 편성하고 순위에 반영하지 않는다
var is_postseason_mode: bool = false # true면 포스트시즌 경기(기록 별도/8월15일 이후 외국인 제외)


func _init(p_league: LeagueState, seed_value: int = 0) -> void:
	league = p_league
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


# =====================================================================
# 경기 진행
# =====================================================================

func simulate_game(game: Dictionary) -> Dictionary:
	# 우리 팀 경기는 자동이어도 타석별 기록을 남긴다 (달력에서 경기 뒤 상세 기록과 같은 창으로 본다)
	begin_game(game, not league.user_team_id.is_empty() and league.user_team_id in [String(game["away"]), String(game["home"])])
	play_to_end()
	return finish_game(game)


## 라인업·선발을 확정하고 출장 기록을 연다. 3D 직접 플레이도 이 함수로 경기를 시작한다.
func begin_game(game: Dictionary, track_box: bool = false) -> void:
	_resume_pa = false
	order_call = ""
	defense_call = ""
	cpu_note = ""
	last_result = ""
	_bases = [null,null,null]
	conditions = park_conditions(game.home,int(game.get("day",league.current_day)),league.season_year)
	meetings.clear()
	duel_rows.clear()
	_participants.clear()
	starters_cost.clear()
	calls.clear()
	review.clear()
	pending_calls.clear()
	_matchup_preset = {}
	if league.user_team_id in [game.away,game.home] and _policy(league.user_team_id,"split")==1:
		var other: String = game.away if game.home==league.user_team_id else game.home
		var starter := LineupBuilder.pick_starting_pitcher(league,other,RosterRules.get_active_roster(league,other),false)
		if starter: _matchup_preset = league.gm_plans.get("좌투 상대" if starter.throws==PlayerData.Handedness.LEFT else "우투 상대",{})
	_away = _prepare_team(String(game["away"]))
	_home = _prepare_team(String(game["home"]))
	if not league.auto_manage_user_team and not is_futures:
		game.gate=ClubOps.attendance(league,game,_home.lineup)
	_lead_state = 0
	_go_ahead = {}
	_game_over = false
	set_situation(1, true, 0)
	_half_started = false
	batting_chart.clear()
	highlights.clear()
	highlight_id = 0
	_last_score = 0
	if track_box:
		start_chart()


# 직접 경기만 타석별 기록을 남긴다. 시즌 전체 경기 로그에는 복사하지 않는다.
var batting_chart: Dictionary = {}
var highlights: Array = []
var highlight_id := 0
var _last_score := 0
var _before_bases := {}
var _scorers := {}

func snapshot_bases(bags: Array) -> Dictionary:
	var positions := {}
	for i in 3:
		if bags[i]!=null: positions[bags[i].pid] = i+1
	return positions

func start_play(bags: Array) -> void:
	if batting_chart.is_empty(): return
	_before_bases = snapshot_bases(bags)
	_scorers.clear()

var _pa_rbi := 0


func start_chart() -> void:
	_pa_rbi = 0
	for team: TeamGameState in [_away, _home]:
		batting_chart[team.team_id] = {}
		for i in team.lineup.size():
			add_chart_player(team, i)


func add_chart_player(team: TeamGameState, slot: int) -> void:
	var p: PlayerData = team.lineup[slot]
	batting_chart[team.team_id][p.player_id] = {"name": p.display_name, "slot": slot + 1, "results": {}}


# 구장과 날짜가 같으면 감독 경기, 직접 플레이, 이어하기에 같은 바람이 분다.
static func park_conditions(home: String, day: int, year: int) -> Dictionary:
	var park := Ballparks.of(home)
	var seed_day := absi(hash("%s/%d/%d"%[home,year,day]))
	var wind := int(seed_day%9)-4
	var wet := seed_day%7==0
	var sky := "이슬비" if wet else ("흐림" if seed_day%3==0 else "맑음")
	var direction := "무풍" if wind==0 else ("순풍" if wind>0 else "역풍")+" %dm/s"%absi(wind)
	return {"carry":float(park.get("carry",0.0))+wind*0.023*float(park.get("wind",1.0))-(0.025 if wet else 0.0),"label":str(park.get("name","구장"))+" · "+sky+" · "+direction}

var conditions := {"carry":0.0,"label":""}

var meetings := {}

func familiarity(bat: PlayerData, arm: PlayerData) -> int:
	return clampi(int(meetings.get(arm.player_id+"/"+bat.player_id,0))-1,0,2)

func log_pa(batter: PlayerData, code: String, defense := "", live_bases: Array = []) -> void:
	if not pending_calls.is_empty(): _review_pa(code)
	if not batting_chart.is_empty():
		highlight_id += 1
		var scored := _away.runs+_home.runs-_last_score
		_last_score = _away.runs+_home.runs
		var lead := _off.runs-_def.runs
		var moment := ""
		if scored>0:
			if not _is_top and _inning>=9 and lead>0: moment = "끝내기 "
			elif lead>0 and lead<scored: moment = "역전 "
			elif lead==0: moment = "동점 "
			elif lead==scored: moment = "리드 "
		if scored>0 or code in ["DP","HOME_RUN","TRIPLE"] or defense!="":
			var kind := str({"HOME_RUN":"홈런","SINGLE":"안타","DOUBLE":"2루타","TRIPLE":"3루타","DP":"병살","SF":"희생플라이","BB":"볼넷","ERROR":"실책","HBP":"사구"}.get(code,"득점"))
			var text := "%d회%s   %s   %s%s     %d : %d" % [_inning,"초" if _is_top else "말",batter.display_name,moment,defense if defense!="" else kind,_away.runs,_home.runs]
			var end := snapshot_bases(_bases if live_bases.is_empty() else live_bases)
			end.merge(_scorers,true)
			highlights.append({"batter_id":batter.player_id,"id":highlight_id,"text":text,"before":_before_bases,"after":end,"rank":4 if moment in ["끝내기 ","역전 "] else (3 if defense!="" or code=="HOME_RUN" else (2 if moment!="" else 1))})
			if highlights.size()>8:
				var low := 0
				for i in highlights.size():
					if highlights[i].rank<highlights[low].rank: low=i
				highlights.remove_at(low)
		_scorers.clear()
		_before_bases = {}
	var pair := _def.pitcher.player_id+"/"+batter.player_id
	if not is_futures and condition_player==null and code not in ["BB","HBP","SF","SH","SAC","IBB"]:
		var splits: Dictionary=league.gm_strategy.get("splits",{})
		var side:=batter.bats
		if side==PlayerData.Handedness.SWITCH:
			side=PlayerData.Handedness.LEFT if _def.pitcher.throws==PlayerData.Handedness.RIGHT else PlayerData.Handedness.RIGHT
		for k in [_off.team_id+"@"+str(_def.pitcher.throws),_def.pitcher.player_id+"/"+str(side)]:
			var line: Array=splits.get(k,[0,0])
			line[0]+=1
			line[1]+=int(code in ["SINGLE","DOUBLE","TRIPLE","HOME_RUN"])
			splits[k]=line
		league.gm_strategy.splits=splits
	meetings[pair] = int(meetings.get(pair,0))+1
	if manager_team != "":
		last_result = batter.display_name+"  "+str({"SO":"삼진","BB":"볼넷","HBP":"몸에 맞는 공","SINGLE":"안타","DOUBLE":"2루타","TRIPLE":"3루타","HOME_RUN":"홈런","GROUND_OUT":"땅볼","FLY_OUT":"뜬공","LINE_OUT":"직선타","DP":"병살","SF":"희생플라이","SH":"희생번트","ERROR":"실책"}.get(code,code))
	if condition_player != null and not is_futures and (condition_player == batter or condition_player == _def.pitcher):
		var other: PlayerData = batter if condition_player == _def.pitcher else _def.pitcher
		var row: Dictionary = duel_rows.get(other.player_id, {"ab":0,"h":0,"hr":0,"k":0,"bb":0})
		row.ab += int(code not in ["BB", "HBP", "SF", "SH", "SAC"])
		row.h += int(code in ["SINGLE", "DOUBLE", "TRIPLE", "HOME_RUN"])
		if code in ["SINGLE", "DOUBLE", "TRIPLE"]:
			row[code] = int(row.get(code, 0)) + 1
		row.hr += int(code == "HOME_RUN")
		row.k += int(code == "SO")
		row.bb += int(code in ["BB", "HBP"])
		duel_rows[other.player_id] = row
	if not batting_chart.is_empty():
		var results: Dictionary = batting_chart[_off.team_id][batter.player_id].results
		var key := str(_inning)
		if not results.has(key):
			results[key] = []
		results[key].append({"code": code, "rbi": _pa_rbi})
	_pa_rbi = 0
	# 투수 등판별 기록은 자동 경기에서도 센다 (달력의 경기 상세에 쓴다)
	var app: Dictionary = _def.appearances.back()
	app.bf += 1
	app.traffic = int(app.get("traffic",0))+1 if code in ["SINGLE","DOUBLE","TRIPLE","HOME_RUN","BB","HBP","ERROR"] else 0
	if code in ["SINGLE", "DOUBLE", "TRIPLE", "HOME_RUN"]:
		app.h += 1
		if code == "HOME_RUN":
			app.hr += 1
	elif code in ["BB", "HBP"]:
		app.walks += 1
	elif code == "SO":
		app.so += 1


func set_situation(inning: int, top: bool, outs: int) -> void:
	if inning != _inning or top != _is_top:
		_half_started = outs > 0
	_inning = inning
	_is_top = top
	_outs = outs
	_off = _away if top else _home
	_def = _home if top else _away


## 지정한 상황부터 경기 종료까지 진행한다. (기본값: 1회초부터)
func play_to_end(inning: int = 1, top: bool = true, outs: int = 0, runners: Array = [null, null, null]) -> void:
	set_situation(inning, top, outs)
	_bases = runners.duplicate()
	play_until()


var cpu_note := ""
var defense_call := ""

func substitute(slot: int, sub: PlayerData) -> void:
	var old := _off.lineup[slot]
	var pos := _off.positions[slot]
	if pos != "DH":
		_off.defense[pos] = sub
		_off.team_fielding += (sub.fielding-old.fielding)/8.0
	_off.lineup[slot] = sub
	_participants.append(sub)
	league.get_batting_line(sub.player_id).g += 1
	if not batting_chart.is_empty(): add_chart_player(_off,slot)
	for runner in _bases:
		if runner!=null and runner.pid==old.player_id:
			runner.pid = sub.player_id

func _cpu_decide() -> void:
	cpu_note = ""
	defense_call = ""
	if condition_player or is_futures or league.user_team_id.is_empty() or league.user_team_id not in [_off.team_id,_def.team_id]: return
	if _inning<7 or absi(_lead_for(_off))>2: return
	var slot := _off.batting_idx
	var bat := _off.lineup[slot]
	if _def.team_id!=league.user_team_id:
		if _bases[2]!=null and _outs<2: defense_call = "IN"
		elif _bases[0]==null and _bases[1]!=null and bat.power>=82 and _off.lineup[(slot+1)%_off.lineup.size()].power<bat.power-14: defense_call = "IBB"
		elif bat.power>=78: defense_call = "SHIFT"
		return
	if _bases[0]==null and _bases[1]==null and _bases[2]==null: return
	var running := _bases[1]!=null and _bases[2]==null and _inning>=8
	var target := bat
	if running:
		target = league.get_player(_bases[1].pid)
		slot = _off.lineup.find(target)
		if slot<0: return
	var best := target
	for p in RosterRules.get_active_roster(league,_off.team_id):
		if p.is_pitcher() or p.is_injured() or _participants.has(p): continue
		if _off.positions[slot]=="C" and p.position!="C": continue
		if running:
			if p.speed>best.speed and p.speed>=target.speed+16: best = p
		elif p.batting_overall()>best.batting_overall() and p.batting_overall()>=target.batting_overall()+7: best = p
	if best!=target:
		substitute(slot,best)
		cpu_note = ("상대 대주자 " if running else "상대 대타 ")+best.display_name
	if _outs==1 and _bases[2]!=null and bat.contact>=70 and bat.power<55:
		order_call = "SQUEEZE"
	elif _outs==0 and _bases[0]!=null and _bases[2]==null and _off.lineup[_off.batting_idx].power<60:
		order_call = "BUNT"
	elif _outs==1 and _bases[0]!=null and _bases[1]==null and bat.contact>=76:
		order_call = "HITRUN"

## 현재 상황부터 진행하다가 stop()이 참인 타석 앞에서 멈추면 true, 경기가 끝나면 false.
func play_until(stop: Callable = Callable()) -> bool:
	while true:
		while _outs < 3 and not _game_over:
			if not _resume_pa:
				if manager_team != _def.team_id:
					_maybe_change_pitcher(not _half_started)
				_half_started = true
				_cpu_decide()
				if stop.is_valid() and bool(stop.call()):
					_resume_pa = manager_team != ""
					return true
			_resume_pa = false
			if order_call=="" and _policy(_off.team_id,"bunt")==1 and _inning>=7 and _outs==0 and _bases[0]!=null and _bases[2]==null and absi(_lead_for(_off))<=1:
				order_call = "BUNT"
			if order_call in ["IBB","IN","SHIFT","CHASE","ZONE"]:
				defense_call = order_call
				order_call = ""
			if order_call not in ["BUNT","SQUEEZE","HITRUN"] and defense_call!="IBB":
				_try_steal()
			if _outs >= 3:
				if not pending_calls.is_empty(): _review_pa("도루 실패")
				order_call = ""
				break
			var batter: PlayerData = _off.lineup[_off.batting_idx]
			_resolve_pa(batter)
			order_call = ""
			_off.batting_idx = (_off.batting_idx + 1) % _off.lineup.size()
		_off.close_inning()
		# 9회 이후 홈팀 리드 시 말 공격 생략 / 말 종료 시 승부가 났으면 종료
		if _inning >= 9 and (_home.runs > _away.runs if _is_top else _home.runs != _away.runs):
			break
		if not _is_top and _inning >= GameConfig.MAX_EXTRA_INNINGS:
			break # 연장 11회 종료 -> 무승부
		set_situation(_inning if _is_top else _inning + 1, not _is_top, 0)
		_bases = [null, null, null]
	return false


func _save_duels() -> void:
	if duel_rows.is_empty() or condition_player == null:
		return
	var versus: Dictionary = career_progress.get("versus", {})
	var plate := 0
	var reach := 0
	for id: String in duel_rows:
		var line: Dictionary = duel_rows[id]
		var total: Dictionary = versus.get(id, {})
		for key: String in line:
			total[key] = int(total.get(key, 0)) + int(line[key])
		versus[id] = total
		plate += int(line.ab + line.bb)
		reach += int(line.h + line.bb)
	career_progress["versus"] = versus
	if plate >= 2:
		var recent: Array = career_progress.get("recent_games", [])
		var score := (float(reach) / plate - 0.33) * ( -8.0 if condition_player.is_pitcher() else 6.0)
		recent.append(clampi(roundi(score), -2, 2))
		if recent.size() > 5:
			recent.pop_front()
		career_progress["recent_games"] = recent
	duel_rows.clear()


func finish_game(game: Dictionary) -> Dictionary:
	var awards := ""
	if career_ref != null and career_ref.get_ref() != null and not duel_rows.is_empty() and not is_futures and not is_postseason_mode:
		career_progress.erase("scouted")
		_log_form(game)
		awards = career_ref.get_ref().award_game(game, duel_rows, _home.appearances if condition_player.team_id == _home.team_id else _away.appearances)
	_save_duels()
	if _off.runs_this_inning() > 0:
		_off.close_inning() # 3D 경기 끝내기: 이닝이 닫히기 전에 종료됨
	_close_appearance(_away)
	_close_appearance(_home)
	var previous_wins := int(league.get_pitching_line(condition_player.player_id).w) if condition_player != null and condition_player.is_pitcher() else 0
	var decisions: Dictionary = _assign_decisions()
	if condition_player != null and not is_futures and not is_postseason_mode and not duel_rows.is_empty():
		var pitching := condition_player.is_pitcher()
		var stat := "w" if pitching else "h"
		var count := int(league.get_pitching_line(condition_player.player_id).w) if pitching else int(league.get_batting_line(condition_player.player_id).h)
		var contribution := 0
		if pitching: contribution = count-previous_wins
		else:
			for pa: Dictionary in duel_rows.values(): contribution += int(pa.h)
		if count>0 and count==contribution and int(career_progress.get(stat,0))==0:
			var title := "첫 승" if pitching else "첫 안타"
			var firsts: Dictionary = career_progress.get("firsts",{})
			if not firsts.has(title):
				firsts[title] = KboCalendar.format_date(league.season_year,game.day)
				career_progress.firsts = firsts
				if career_ref and career_ref.get_ref(): career_ref.get_ref().add_log(firsts[title]+"  ·  프로 "+title)
	_apply_post_game_fatigue(int(game["day"]))
	if not is_futures:
		_update_team_records()

	game["played"] = true
	game["away_runs"] = _away.runs
	game["home_runs"] = _home.runs
	game["innings"] = _inning

	var log_entry: Dictionary = {
		"bonus": awards,
		"game_id": int(game["game_id"]),
		"day": int(game["day"]),
		"away": _away.team_id,
		"home": _home.team_id,
		"away_runs": _away.runs,
		"home_runs": _home.runs,
		"away_hits": _away.hits,
		"home_hits": _home.hits,
		"away_errors": _away.errors,
		"home_errors": _home.errors,
		"innings": _inning,
		"away_line": _away.line_score.duplicate(),
		"home_line": _home.line_score.duplicate(),
		"w": decisions.get("W", ""),
		"l": decisions.get("L", ""),
		"sv": decisions.get("SV", ""),
		"is_draw": _away.runs == _home.runs,
	}
	league.game_logs.append(log_entry)
	# 달력에서 다시 볼 상세 기록. 일정과 함께 저장된다 (예전 저장 파일에는 없다)
	game["detail"] = {
		"away_line": log_entry["away_line"], "home_line": log_entry["home_line"],
		"away_hits": _away.hits, "home_hits": _home.hits, "away_errors": _away.errors, "home_errors": _home.errors,
		"w": log_entry["w"], "l": log_entry["l"], "sv": log_entry["sv"],
		"away_apps": _pitcher_rows(_away), "home_apps": _pitcher_rows(_home),
	}
	if not batting_chart.is_empty():
		game["detail"]["chart"] = batting_chart.duplicate(true)
		game["detail"]["highlights"] = highlights.duplicate(true)
	if not league.auto_manage_user_team and not is_futures and not is_postseason_mode:
		ClubOps.records(league,game,_participants)
		log_entry.gate=game.get("gate",{})
	_close_review(game)
	return {"log": log_entry, "participants": _participants.duplicate()}


## 등판한 투수 기록. 경기 뒤 상세 기록 창(build_batting_chart)이 읽는 모양 그대로, 선수 대신 이름을 담는다
func _pitcher_rows(st: TeamGameState) -> Array:
	var rows: Array = []
	for app: Dictionary in st.appearances:
		var row: Dictionary = {"name": (app["p"] as PlayerData).display_name}
		for k: String in ["outs", "pitches", "bf", "h", "hr", "walks", "so", "r", "er"]:
			row[k] = int(app[k])
		rows.append(row)
	return rows


func _prepare_team(team_id: String) -> TeamGameState:
	var st: TeamGameState = TeamGameState.new()
	st.team_id = team_id
	# 커리어 선발 순번은 당일 출장 명단에서 선수가 빠져도 한 경기당 한 칸만 전진한다.
	var rotation: Array = league.custom_rotation_ids.get(team_id, [])
	var scheduled: PlayerData = null
	if not is_futures and not is_postseason_mode and condition_player != null and condition_player.team_id == team_id and rotation.has(condition_player.player_id):
		var idx := int(league.rotation_index.get(team_id, 0)) % rotation.size()
		scheduled = league.get_player(rotation[idx])
		league.rotation_index[team_id] = (idx + 1) % rotation.size()
	var selected := scheduled
	if condition_player==null and team_id==league.user_team_id:
		selected=league.get_player(league.orders().get("starter",""))
	var active: Array[PlayerData] = RosterRules.get_active_roster(league, team_id, is_postseason_mode, selected)
	if is_futures:
		active.assign(league.get_team_players(team_id, PlayerData.RosterStatus.SECOND_TEAM).filter(func(p: PlayerData) -> bool: return not p.is_injured()))
	var orders := league.orders() if team_id==league.user_team_id and condition_player==null else {}
	if condition_player==null and not is_futures:
		var hitters := active.filter(func(p: PlayerData)->bool: return not p.is_pitcher())
		hitters.sort_custom(func(a: PlayerData,b: PlayerData)->bool: return a.fatigue>b.fatigue)
		for p: PlayerData in hitters:
			if hitters.size()<=9: break
			if orders.get(p.player_id,"")=="rest" or p.fatigue>=70:
				if p.position=="C" and not active.any(func(q: PlayerData)->bool: return q!=p and q.position=="C"): continue
				active.erase(p)
				if active.filter(func(q: PlayerData)->bool:return not q.is_pitcher()).size()<=9: break
	var preset := _matchup_preset if team_id==league.user_team_id else {}
	var lu: Dictionary = LineupBuilder.build_lineup(active, league, team_id,preset)
	st.lineup.assign(lu["batters"] as Array)
	st.positions.assign(lu["positions"] as Array)
	var is_mine: bool = featured != null and featured.team_id == team_id
	if is_mine and not featured.is_pitcher() and not st.lineup.has(featured):
		var slot: int = st.positions.find(featured.position)
		st.lineup[slot if slot >= 0 else st.lineup.size() - 1] = featured
	if not is_futures and not is_postseason_mode and condition_player != null and condition_player.team_id == team_id and not condition_player.is_pitcher() and career_ref and career_ref.get_ref():
		var order := st.lineup.find(condition_player)
		var rank := int(career_ref.get_ref().competition().rank)
		if order >= 0 and rank != 0:
			var dest := clampi(order - rank * 2, 0, st.lineup.size()-1)
			# 수비 위치는 선수와 함께 옮긴다.
			st.lineup.insert(dest,st.lineup.pop_at(order))
			st.positions.insert(dest,st.positions.pop_at(order))
	var fld_sum: float = 0.0
	var fld_n: int = 0
	for i: int in range(st.lineup.size()):
		var bp: PlayerData = st.lineup[i]
		league.get_batting_line(bp.player_id).g += 1
		_participants.append(bp)
		starters_cost[bp.player_id]=12 if st.positions[i]=="C" else (4 if st.positions[i]=="DH" else 8)
		if st.positions[i] != "DH":
			st.defense[st.positions[i]] = bp
			fld_sum += float(bp.fielding)-(8 if ClubOps.penalty(league,bp)=="햄스트링" else 0)-maxf(0,bp.fatigue-45)*0.15
			fld_n += 1
	st.team_fielding = fld_sum / float(maxi(fld_n, 1))

	var spot := league.get_player(str(orders.get("starter","")))
	if spot and spot in active and spot.is_pitcher() and spot.fatigue<=50:
		st.starter=spot
	elif scheduled == null:
		var allowed := active.filter(func(p: PlayerData)->bool: return not p.is_pitcher() or orders.get(p.player_id,"")!="rest")
		st.starter = LineupBuilder.pick_starting_pitcher(league, team_id, allowed if allowed.any(func(p: PlayerData):return p.is_pitcher()) else active)
	else:
		st.starter = LineupBuilder.career_starter(active, scheduled, condition_player, rotation)
	if is_mine and featured.pitcher_role == PlayerData.PitcherRole.STARTER and featured.is_pitcher():
		st.starter = featured
	for p: PlayerData in active:
		if p.is_pitcher() and p != st.starter and orders.get(p.player_id,"")!="rest":
			st.bullpen.append(p)
	if is_mine and featured.is_pitcher() and st.starter != featured and not st.bullpen.has(featured):
		st.bullpen.append(featured)
	var fatigue_cut: int = int(st.starter.fatigue * 0.35)
	if st.starter.pitcher_role == PlayerData.PitcherRole.STARTER:
		st.starter_limit = int(lerpf(66.0, 106.0, float(st.starter.stamina) / 100.0)) - fatigue_cut
	else:
		st.starter_limit = int(lerpf(30.0, 70.0, float(st.starter.stamina) / 100.0)) - fatigue_cut
	st.starter_limit += int([0,-10,8][_policy(team_id,"hook")])
	var cap := int([0,70,85,100][_policy(team_id,"limit")])
	if cap>0: st.starter_limit = mini(st.starter_limit,cap)
	st.starter_limit = maxi(st.starter_limit, 25)
	if st.starter == featured:
		# 직접 던지는 등판: 체력 50 = 60구, 체력 95 = 115구(완투 가능)
		st.starter_limit = maxi(60 + int(float(featured.stamina - 50) * 1.22), 40)
	_open_appearance(st, st.starter, 0)
	league.get_pitching_line(st.starter.player_id).gs += 1
	return st


func _lead_for(st: TeamGameState) -> int:
	var other: TeamGameState = _home if st == _away else _away
	return st.runs - other.runs


func _open_appearance(st: TeamGameState, p: PlayerData, entry_lead: int) -> void:
	st.appearances.append({"p": p, "entry_lead": entry_lead, "exit_lead": entry_lead, "outs": 0, "runs": 0, "pitches": 0,
		"bf": 0, "h": 0, "hr": 0, "walks": 0, "so": 0, "r": 0, "er": 0, "traffic": 0})
	st.used_pitcher_ids[p.player_id] = true
	st.pitcher = p
	st.pitch_count = 0
	st.extra_effort = relief_load(p) if st.appearances.size()>1 else 0.0
	league.get_pitching_line(p.player_id).g += 1
	_participants.append(p)


func _close_appearance(st: TeamGameState) -> void:
	if st.appearances.is_empty():
		return
	st.appearances.back()["exit_lead"] = _lead_for(st)


# =====================================================================
# 불펜 운용
# =====================================================================

func _maybe_change_pitcher(start_of_inning: bool) -> void:
	var app: Dictionary = _def.appearances.back()
	var p: PlayerData = _def.pitcher
	var lead: int = _lead_for(_def)
	var need: bool = false
	var save_sit: bool = lead >= 1 and lead <= 3

	if p == _def.starter and p == featured:
		need = _def.workload >= _def.starter_limit or int(app["runs"]) >= (5 if trust < 30 else (8 if trust >= 80 else 7)) # 지치거나 무너지기 전까지는 완투도 맡긴다
	elif _waiting_featured_reliever():
		need = (start_of_inning and _inning >= (7 if lead < 0 or lead > 3 else 8)) or _def.workload >= _def.starter_limit
	elif p == _def.starter:
		if _def.workload >= _def.starter_limit:
			need = true
		elif int(app["runs"]) >= 7 or (int(app["runs"]) >= 5 and _inning <= 5 and start_of_inning):
			need = true
		elif start_of_inning and _inning >= 7 and _def.workload >= _def.starter_limit - 18:
			need = true
		elif start_of_inning and _inning >= 9 and save_sit and _def.workload >= 90:
			need = true
	else:
		var rel_limit: int = int(18.0 + float(p.stamina) * 0.32)
		if _def.workload >= rel_limit:
			need = true
		elif start_of_inning and int(app["outs"]) >= 3:
			if p.pitcher_role == PlayerData.PitcherRole.LONG or p.pitcher_role == PlayerData.PitcherRole.STARTER:
				need = int(app["outs"]) >= 9
			else:
				need = true
		elif start_of_inning and _inning >= 9 and save_sit and p.pitcher_role != PlayerData.PitcherRole.CLOSER:
			need = _has_available_role(PlayerData.PitcherRole.CLOSER)

	if not need and p!=featured and _inning>=7 and absi(lead)<=2 and not _bases.has(null) and _next_three(p)<-1.5:
		var alternative := _choose_reliever(lead)
		if alternative and _next_three(alternative)>0 and alternative.fatigue<30 and alternative.pitching_overall()>=p.pitching_overall()-6:
			need = true
	if _policy(_def.team_id,"traffic")==1 and int(app.get("traffic",0))>=3: need = true
	if not need:
		return
	var next_p: PlayerData = _choose_reliever(lead)
	if next_p == null:
		return
	change_pitcher(_def, next_p)


## 아직 나오지 않은 내 구원투수가 수비 팀에 있는지 여부 (등판 이닝을 확보해 준다)
func _waiting_featured_reliever() -> bool:
	return featured != null and _def.bullpen.has(featured) and not _def.used_pitcher_ids.has(featured.player_id) and _inning >= 7


func change_pitcher(st: TeamGameState, next_p: PlayerData) -> void:
	_close_appearance(st)
	_open_appearance(st, next_p, _lead_for(st))


func relief_load(p: PlayerData) -> float:
	if p.last_pitched_day!=league.current_day-1: return 0
	return minf(12.0,p.last_pitch_total*0.20+p.consecutive_pitch_days*1.5)

func _reliever_pool() -> Array[PlayerData]:
	var all_c: Array[PlayerData] = []
	var rested: Array[PlayerData] = []
	for rp: PlayerData in _def.bullpen:
		if _def.used_pitcher_ids.has(rp.player_id) or rp.is_injured():
			continue
		all_c.append(rp)
		if _policy(_def.team_id,"rest")==1 and relief_load(rp)>0: continue
		if rp.fatigue+relief_load(rp)<55 and (rp.last_pitched_day!=league.current_day-1 or rp.consecutive_pitch_days<3):
			rested.append(rp)
	return rested if not rested.is_empty() else all_c


func _has_available_role(role: PlayerData.PitcherRole) -> bool:
	for rp: PlayerData in _reliever_pool():
		if rp.pitcher_role == role and rp.fatigue < 55.0:
			return true
	return false


func _next_three(arm: PlayerData) -> float:
	var score := 0.0
	for i in 3:
		var bat: PlayerData = _off.lineup[(_off.batting_idx+i)%_off.lineup.size()]
		var same := bat.bats==arm.throws and bat.bats!=PlayerData.Handedness.SWITCH
		score += ((1.0 if same else -0.6)-bat.matchup_edge(arm))*(1.0-i*0.25)
	return score


func _relief_score(arm: PlayerData, lead: int, tomorrow: bool) -> float:
	var close := absi(lead)<=3
	var fatigue := arm.fatigue+relief_load(arm)
	var penalty := 0.42 if _policy(_def.team_id,"pen")==1 else 0.20
	if tomorrow and not close: penalty += 0.15
	var score := arm.pitching_overall()-fatigue*penalty+_next_three(arm)*(1.3 if close else 0.55)
	match _policy(_def.team_id,"goal"):
		1:
			if close: score += _next_three(arm)*0.6-fatigue*0.05
		2,3:
			if not close and arm.age<=25: score += minf(5,maxf(0,arm.potential-arm.overall())*0.4)
	if tomorrow and not close and arm.pitcher_role in [PlayerData.PitcherRole.SETUP,PlayerData.PitcherRole.CLOSER]: score -= 7
	return score


func _choose_reliever(lead: int) -> PlayerData:
	if _waiting_featured_reliever():
		return featured
	var pool: Array[PlayerData] = _reliever_pool()
	if pool.is_empty():
		return null
	var tomorrow := false
	for idx in league.schedule_by_day.get(league.current_day+1,[]):
		var game: Dictionary = league.schedule[idx]
		if _def.team_id in [game.away,game.home]:
			tomorrow = true
			break
	if _policy(_def.team_id,"pen")==1:
		var relief := pool.filter(func(p: PlayerData)->bool: return p.pitcher_role != PlayerData.PitcherRole.STARTER)
		if not relief.is_empty(): pool = relief
		pool.sort_custom(func(x: PlayerData,y: PlayerData)->bool: return _relief_score(x,lead,tomorrow)-x.fatigue > _relief_score(y,lead,tomorrow)-y.fatigue)
		return pool[0]
	var desired: Array[PlayerData.PitcherRole] = []
	if _inning >= 9 and lead >= 1 and lead <= 3:
		desired = [PlayerData.PitcherRole.CLOSER, PlayerData.PitcherRole.SETUP, PlayerData.PitcherRole.MIDDLE, PlayerData.PitcherRole.LONG]
	elif _inning >= 7 and lead >= 0 and lead <= 3:
		desired = [PlayerData.PitcherRole.SETUP, PlayerData.PitcherRole.MIDDLE, PlayerData.PitcherRole.LONG]
	elif lead <= -4 or lead >= 5:
		desired = [PlayerData.PitcherRole.LONG, PlayerData.PitcherRole.MIDDLE, PlayerData.PitcherRole.SETUP]
	else:
		desired = [PlayerData.PitcherRole.MIDDLE, PlayerData.PitcherRole.LONG, PlayerData.PitcherRole.SETUP]
	for role: PlayerData.PitcherRole in desired:
		var best: PlayerData = null
		for rp: PlayerData in pool:
			if rp.pitcher_role != role:
				continue
			if best == null or _relief_score(rp,lead,tomorrow) > _relief_score(best,lead,tomorrow):
				best = rp
		if best != null:
			return best
	# 비상: 마무리/선발 포함 가장 덜 지친 투수
	var fallback: PlayerData = null
	for rp: PlayerData in pool:
		if rp.pitcher_role == PlayerData.PitcherRole.CLOSER and _inning < 9:
			continue
		if fallback == null or rp.fatigue < fallback.fatigue:
			fallback = rp
	if fallback == null:
		fallback = pool[0]
	return fallback


# =====================================================================
# 타석 판정
# =====================================================================

func _make_runner(batter: PlayerData, earned: bool) -> Dictionary:
	return {"pid": batter.player_id, "resp": _def.pitcher.player_id, "earned": earned}


func _runner_speed(runner: Dictionary) -> float:
	var rp: PlayerData = league.get_player(String(runner["pid"]))
	return (float(rp.speed)-maxf(0,rp.fatigue-45)*0.20) / 100.0 if rp != null else 0.5


func _add_pitches(n: int) -> void:
	_def.pitch_count += n
	_def.extra_effort += n * (effort_factor(_def.pitcher) - 1.0)
	_def.appearances.back()["pitches"] = int(_def.appearances.back()["pitches"]) + n
	league.get_pitching_line(_def.pitcher.player_id).pitches += n


func _record_outs(n: int) -> void:
	var real_n: int = mini(n, 3 - _outs)
	if real_n <= 0:
		return
	_outs += real_n
	_def.appearances.back()["outs"] = int(_def.appearances.back()["outs"]) + real_n
	league.get_pitching_line(_def.pitcher.player_id).outs += real_n


func _score(runner: Dictionary, rbi_batter: PlayerData) -> void:
	# 끝내기 성립 후에는 홈런을 제외하고 추가 득점을 인정하지 않는다 (야구 규칙)
	if _game_over and not _hr_in_progress:
		return
	_off.runs += 1
	if not batting_chart.is_empty(): _scorers[runner.pid]=4
	league.get_batting_line(String(runner["pid"])).r += 1
	if rbi_batter != null:
		league.get_batting_line(rbi_batter.player_id).rbi += 1
		if not batting_chart.is_empty():
			_pa_rbi += 1
	var rpl: PitchingLine = league.get_pitching_line(String(runner["resp"]))
	rpl.r += 1
	if bool(runner["earned"]):
		rpl.er += 1
	for app: Dictionary in _def.appearances: # 책임 투수의 실점 (자동 경기에서도 센다)
		if app.p.player_id == runner.resp:
			app.r += 1
			app.er += int(runner.earned)
			break
	_def.appearances.back()["runs"] = int(_def.appearances.back()["runs"]) + 1
	_check_lead_change(runner)
	if not _is_top and _inning >= 9 and _home.runs > _away.runs:
		_game_over = true # 끝내기


## 3D 직접 플레이의 득점 1점을 반영한다. 홈런은 끝내기 이후 주자 득점도 모두 인정된다.
func score_live_run(runner: Dictionary, rbi_batter: PlayerData, is_home_run: bool) -> void:
	_hr_in_progress = is_home_run
	_score(runner, rbi_batter)
	_hr_in_progress = false


func _check_lead_change(runner: Dictionary) -> void:
	var new_state: int = signi(_home.runs - _away.runs)
	if new_state == _lead_state:
		return
	if new_state != 0:
		var leader: TeamGameState = _home if new_state > 0 else _away
		_go_ahead = {
			"leader": leader.team_id,
			"w_cand": leader.pitcher,
			"l_cand": league.get_player(String(runner["resp"])),
		}
	_lead_state = new_state


## 1루 주자가 한 타석 동안 도루를 시도할 확률. 발이 빠를수록 가파르게 는다 (6시즌 측정: 리그 도루왕 33~38개).
static func steal_urge(speed: float) -> float:
	return 0.45 * pow(clampf((speed - 62.0) / 38.0, 0.0, 1.0), 1.5)


func _try_steal() -> void:
	if order_call=="DOUBLE_STEAL" and _bases[0]!=null and _bases[1]!=null and _bases[2]==null:
		_add_pitches(1)
		var lead := league.get_player(_bases[1].pid)
		var trail := league.get_player(_bases[0].pid)
		if _rng.randf()<clampf(0.55+(mini(lead.speed,trail.speed)-70)*0.01,0.28,0.87):
			_count_call("더블 스틸 성공",true)
			_bases[2]=_bases[1]
			league.get_batting_line(lead.player_id).sb+=1
		else:
			_count_call("더블 스틸 성공",false)
			league.get_batting_line(lead.player_id).cs+=1
			_record_outs(1)
		_bases[1]=_bases[0]
		_bases[0]=null
		league.get_batting_line(trail.player_id).sb+=1
		return
	if _bases[0] == null or _bases[1] != null or _outs >= 2:
		return
	var runner: Dictionary = _bases[0]
	var rp: PlayerData = league.get_player(String(runner["pid"]))
	if rp == null or (rp.speed < 62 and order_call != "STEAL"):
		return
	var attempt: float = maxf(0.02, steal_urge(rp.speed)) # 발이 보통이어도 한 해 몇 번은 뛴다
	attempt *= float([1.0,1.6,0.25][_policy(_off.team_id,"steal")])
	if _policy(_off.team_id,"run")==2 and rp.speed<80: attempt *= 0.5
	if defense_call=="HOLD": attempt*=0.35
	if order_call != "STEAL" and _rng.randf() >= attempt:
		return
	var catcher: PlayerData = _def.defense.get("C", null) as PlayerData
	var arm: float = float(catcher.fielding) if catcher != null else 60.0
	var success: float = clampf(0.62 + (float(rp.speed) - 70.0) * 0.009 - (arm - 60.0) * 0.004, 0.45, 0.92)
	if rp.team_id==league.user_team_id: success=minf(0.94,success+ClubOps.coach(league,"주루")*0.008)
	success += gear_for(rp, "steal") * 0.01
	var bl: BattingLine = league.get_batting_line(rp.player_id)
	_add_pitches(1)
	if _rng.randf() < success:
		if _off.team_id==league.user_team_id: _count_call("도루 성공",true)
		bl.sb += 1
		_bases[1] = runner
		_bases[0] = null
	else:
		if _off.team_id==league.user_team_id: _count_call("도루 성공",false)
		bl.cs += 1
		_bases[0] = null
		_record_outs(1)


## 자동 경기에서 구종 가치가 투수 위력에 더하는 몫 (가치 20점당)
## 타구 하나마다 야수가 뛰는 거리(m): 직접 하는 경기에서 한 경기를 재어 타구 수로 나눈 값
const RUN_PER_BIP: Dictionary = {"LF": 24.0, "CF": 24.0, "RF": 24.0, "1B": 8.0, "2B": 10.0, "3B": 8.0, "SS": 10.0, "C": 1.3, "P": 2.5}
## 야수 평균이 1% 느려질 때 인플레이 타구의 안타 확률이 오르는 양 (직접 하는 경기 물리로 잰 값: 5.35% 느려지면 +3.15%p)
const TIRE_HIT_K: float = 0.59
const ARSENAL_WEIGHT: float = 0.2
const HOT_COLD_SIM: float = 0.15 # 자동 경기에서 핫 존 공은 컨택·파워 +3만큼, 콜드 존은 -3만큼


## 구종 가치가 높은 3개의 평균. 구종이 없으면 기준값 60.
static func arsenal_grade(p: PlayerData) -> float:
	var grades: Array[int] = []
	for pt: PitchTypeData in p.pitch_repertoire:
		grades.append(pt.grade)
	if grades.is_empty():
		return 60.0
	grades.sort()
	grades.reverse()
	var n: int = mini(3, grades.size())
	var sum: float = 0.0
	for i: int in range(n):
		sum += float(grades[i])
	return sum / float(n)


func _resolve_pa(batter: PlayerData) -> void:
	start_play(_bases)
	var report: Array=league.gm_strategy.get("report",[])
	if order_call=="" and _off.team_id==league.user_team_id and report.size()==3 and report[0]==league.season_year and report[1]==league.current_day and _inning<=3: order_call=report[2]
	var pitcher: PlayerData = _def.pitcher
	var bl: BattingLine = league.get_batting_line(batter.player_id)
	var pl: PitchingLine = league.get_pitching_line(pitcher.player_id)
	bl.pa += 1
	pl.bf += 1

	if defense_call=="IBB" and _bases[0]==null:
		bl.bb += 1
		pl.bb += 1
		_force_advance(_make_runner(batter,true),batter)
		log_pa(batter,"BB")
		if manager_team!="": last_result = batter.display_name+" 고의사구"
		return
	if order_call=="SQUEEZE" and _outs<2 and _bases[2]!=null:
		_add_pitches(_rng.randi_range(1,3))
		_record_outs(1)
		if _rng.randf()<clampf(0.58+(batter.contact-pitcher.stuff)*0.005-(0.14 if defense_call=="IN" else 0.0),0.32,0.8):
			bl.sh += 1
			_score(_bases[2],batter)
			_bases = [null,_bases[0],_bases[1]]
			log_pa(batter,"SH")
		else:
			bl.ab += 1
			_bases = [_make_runner(batter,true),_bases[0],_bases[1]]
			log_pa(batter,"GROUND_OUT")
		return
	if order_call == "BUNT" and _outs < 2 and _bases[2] == null and (_bases[0] != null or _bases[1] != null):
		_add_pitches(_rng.randi_range(1,4))
		_record_outs(1)
		if _rng.randf() < clampf(0.72+(batter.contact-pitcher.stuff)*0.004,0.52,0.90):
			bl.sh += 1
			_bases = [null,_bases[0],_bases[1]]
			log_pa(batter,"SH")
		else:
			bl.ab += 1
			log_pa(batter,"FLY_OUT")
		return
	var b_pen: float = float(batter.adaptation_penalty - bonus_for(batter))+maxf(0,batter.fatigue-60)*0.14
	var p_pen: float = float(pitcher.adaptation_penalty - bonus_for(pitcher))
	var bat_injury:=ClubOps.penalty(league,batter)
	if bat_injury in ["손목","허리"]: b_pen+=6
	if ClubOps.penalty(league,pitcher)!="": p_pen+=6
	var c: float = (float(batter.contact) - b_pen - 60.0) / 20.0
	var pw: float = (float(batter.power) - b_pen - 60.0) / 20.0
	var e: float = (float(batter.eye) - b_pen * 0.5 - 60.0) / 20.0
	var spd: float = (batter.speed-(12 if bat_injury=="햄스트링" else 0)-maxf(0,batter.fatigue-45)*0.2) / 100.0
	var pv: float = ((float(pitcher.velocity) + float(pitcher.stuff) * 0.7 + float(pitcher.movement) * 0.3) * 0.5 - p_pen - 60.0) / 20.0
	var pc: float = (float(pitcher.control) - p_pen - 60.0) / 20.0
	pv += (arsenal_grade(pitcher) - 60.0) / 20.0 * ARSENAL_WEIGHT
	c += gear_for(batter, "contact") / 20.0
	pw += gear_for(batter, "power") / 20.0
	e += gear_for(batter, "eye") / 20.0
	pv += (gear_for(pitcher, "stuff") * 0.35 + gear_for(pitcher, "movement") * 0.15) / 20.0
	pc += gear_for(pitcher, "control") / 20.0

	# 투구수 초과 및 누적 피로 페널티
	var limit: int = _def.starter_limit if pitcher == _def.starter else int(18.0 + float(pitcher.stamina) * 0.32)
	var over: float = maxf(0.0, _def.workload - limit)
	var tired: float = over / 25.0 + pitcher.fatigue / 200.0
	pv -= tired * 0.6
	pc -= tired * 0.6
	var wear := smoothstep(0.55, 1.0, float(_def.workload) / maxf(limit, 1.0))
	pv -= wear * 0.10
	var edge := batter.matchup_edge(pitcher)
	c += edge * 0.09
	e += clampf((batter.eye - pitcher.control) / 40.0, -1.0, 1.0) * 0.06
	if pitcher.play_profile() == "속구형":
		# 직접 경기의 강속구 압박을 평균 타석에 맞춰 축소한다.
		var pressure := clampf((pitcher.velocity-batter.power)/40.0,0,1)
		pw -= pressure*0.12
		c -= maxf(0.0,pressure-0.5)*0.04
	match batter.play_profile():
		"장타형", "당겨치기":
			pw += 0.06
			c -= 0.04
		"교타형", "밀어치기":
			c += 0.05
			pw -= 0.04
		"선구형", "끈질김":
			e += 0.07
		"초구형":
			pw += 0.04
			e -= 0.06

	# 핫·콜드 존: 투수가 고른 칸이 타자의 핫 존이면 잘 치고 콜드 존이면 못 친다 (직접 하는 경기와 같은 규칙)
	var heat: float = float(HotColdZones.zones(batter)[PitchTendency.target_cell(pitcher, batter, _rng)])
	c += heat * HOT_COLD_SIM
	pw += heat * HOT_COLD_SIM

	# 득점권 클러치 vs 위기관리
	if _bases[1] != null or _bases[2] != null:
		c += (float(batter.clutch) - 60.0) / 20.0 * 0.15
		pv += (float(pitcher.composure) + gear_for(pitcher, "composure") - 60.0) / 20.0 * 0.15

	# 승부사 특성
	var scoring: bool = _bases[1] != null or _bases[2] != null
	var empty: bool = not scoring and _bases[0] == null
	var b_clutch: float = float(PlayerTalent.clutch_delta(batter, scoring, empty)) / 20.0
	var p_clutch: float = float(PlayerTalent.clutch_delta(pitcher, scoring, empty)) / 20.0
	c += b_clutch
	pw += b_clutch
	e += b_clutch
	pv += p_clutch
	if batter == condition_player: # 타자 유형: 능력치 +2만큼(0.1)
		if "안타 제조기" in career_records: c += 0.05
		if "장타 본능" in career_records: pw += 0.05
		if scoring and "찬스 메이커" in career_records: e += 0.05
		match career_style:
			"파워히터":
				pw += 0.1
			"교타자":
				c += 0.1
			"선구왕":
				e += 0.1
			"해결사":
				if scoring:
					c += 0.1
					pw += 0.1
	if pitcher == condition_player:
		if career_style in ["파이어볼러", "마술사"]:
			pv += 0.1
		elif career_style == "컨트롤 아티스트":
			pc += 0.1
	pc += p_clutch
	c += 0.10*familiarity(batter,pitcher)

	# 플래툰 (동일 손 투수 유리)
	if batter.bats != PlayerData.Handedness.SWITCH and ((batter.bats == PlayerData.Handedness.LEFT) == (pitcher.throws == PlayerData.Handedness.LEFT)):
		pv += 0.10
	else:
		c += 0.06

	# v2 사기(Morale) 보정 (0~100, 기준 50)
	c += (float(batter.morale) - 50.0) / 50.0 * 0.06
	pv += (float(pitcher.morale) - 50.0) / 50.0 * 0.06

	match order_call:
		"FIRST":
			pw+=0.14
			e-=0.22
		"WAIT":
			_add_pitches(1)
			e+=0.10
			c-=0.12
		"ADVANCE":
			c+=0.20
			pw-=0.35
	if defense_call=="HOLD": pc-=0.08
	var swing := order_call
	if swing not in ["POWER","CONTACT","BUNT"]:
		swing = ["","POWER","CONTACT"][_policy(_off.team_id,"bat")]
	match swing:
		"POWER":
			pw += 0.32
			c -= 0.20
		"CONTACT":
			c += 0.14
			pw -= 0.28
	match defense_call:
		"CHASE":
			pv += 0.16
			pc -= 0.29
		"ZONE":
			pc += 0.24
			pv -= 0.14
	if order_call=="HITRUN":
		c -= 0.12
		pw -= 0.23
	var p_bb: float = clampf(0.090 * exp(0.30 * e - 0.30 * pc), 0.03, 0.20)
	var p_hbp: float = 0.011
	var p_so: float = clampf(0.185 * exp(-0.32 * c + 0.34 * pv - 0.06 * e), 0.06, 0.40) * (1.0 + whiff_bonus(pitcher))
	var lefty := batter.bats == PlayerData.Handedness.LEFT or (batter.bats == PlayerData.Handedness.SWITCH and pitcher.throws == PlayerData.Handedness.RIGHT)
	var p_hr: float = clampf(0.021 * (1.0+float(conditions.carry)) * Ballparks.auto_rate(_home.team_id, 1 if lefty else 0) * exp(0.52 * pw - 0.30 * pv), 0.004, 0.075)

	var r: float = _rng.randf()
	if r < p_bb:
		bl.bb += 1
		pl.bb += 1
		_add_pitches(_rng.randi_range(4, 7))
		_force_advance(_make_runner(batter, true), batter)
		log_pa(batter, "BB")
	elif r < p_bb + p_hbp:
		bl.hbp += 1
		pl.hbp += 1
		_add_pitches(_rng.randi_range(1, 4))
		_force_advance(_make_runner(batter, true), batter)
		log_pa(batter, "HBP")
	elif r < p_bb + p_hbp + p_so:
		log_pa(batter, "SO")
		bl.ab += 1
		bl.so += 1
		pl.so += 1
		_add_pitches(_rng.randi_range(3, 7))
		_record_outs(1)
		if order_call=="HITRUN" and _outs<3 and _bases[0]!=null and _bases[1]==null:
			var runner := league.get_player(_bases[0].pid)
			if _rng.randf() < 0.45+runner.speed*0.003:
				league.get_batting_line(runner.player_id).sb += 1
				_bases[1] = _bases[0]
			else:
				league.get_batting_line(runner.player_id).cs += 1
				_record_outs(1)
			_bases[0] = null
	elif r < p_bb + p_hbp + p_so + p_hr:
		bl.ab += 1
		bl.h += 1
		bl.hr += 1
		pl.h += 1
		pl.hr += 1
		_off.hits += 1
		_add_pitches(_rng.randi_range(1, 5))
		_hr_in_progress = true
		for i: int in [2, 1, 0]:
			if _bases[i] != null:
				_score(_bases[i] as Dictionary, batter)
		_bases = [null, null, null]
		_score(_make_runner(batter, true), batter)
		_hr_in_progress = false
		log_pa(batter, "HOME_RUN")
	else:
		_add_pitches(_rng.randi_range(2, 6))
		_ball_in_play(batter, bl, pl, c, pw, spd, pv)


func _force_advance(new_runner: Dictionary, batter: PlayerData) -> void:
	if _bases[0] != null:
		if _bases[1] != null:
			if _bases[2] != null:
				_score(_bases[2] as Dictionary, batter)
			_bases[2] = _bases[1]
		_bases[1] = _bases[0]
	_bases[0] = new_runner


func _pick_weighted(names: Array[String], weights: Array[float]) -> String:
	var roll: float = _rng.randf()
	var acc: float = 0.0
	for i: int in range(names.size()):
		acc += weights[i]
		if roll <= acc:
			return names[i]
	return names[names.size() - 1]


## 지금 수비하는 9명이 평균 몇 % 느려졌는지 돌려주고, 이번 타구에 뛴 거리를 더한다
func _tire_defense() -> float:
	var loss: float = 0.0
	for pos: String in RUN_PER_BIP:
		var p: PlayerData = _def.pitcher if pos == "P" else _def.defense.get(pos, null) as PlayerData
		if p == null:
			continue
		var ran: float = float(_def.run_m.get(p.player_id, 0.0))
		loss += 1.0 - PitchAndBatPhysics.fielder_legs({"run_m": ran, "stamina": p.stamina})
		_def.run_m[p.player_id] = ran + float(RUN_PER_BIP[pos])
	return loss / 9.0


func _ball_in_play(batter: PlayerData, bl: BattingLine, pl: PitchingLine, c: float, pw: float, spd: float, pv: float) -> void:
	var def_mod: float = (_def.team_fielding - 60.0) / 20.0 * 0.012 - TIRE_HIT_K * _tire_defense()
	var field := _policy(_def.team_id,"field")
	if defense_call=="DEEP":
		field=2
		def_mod-=0.012
	if defense_call=="SHALLOW": def_mod+=0.012
	if defense_call=="IN": field=1
	if defense_call=="SHIFT": def_mod += 0.017 if batter.power>=75 else -0.014
	var guard := field==1 and _bases[2]!=null and _outs<2
	if guard: def_mod -= 0.018
	elif field==2: def_mod -= 0.009
	var hit_p: float = clampf(0.296 + 0.024 * c + 0.03 * (spd - 0.6) - 0.018 * pv - def_mod, 0.20, 0.42)
	if _rng.randf() < hit_p:
		bl.ab += 1
		bl.h += 1
		pl.h += 1
		_off.hits += 1
		var t_p: float = clampf(0.015 + 0.03 * (spd - 0.6), 0.004, 0.04)
		var d_p: float = clampf(0.19 + 0.04 * pw, 0.10, 0.32)
		d_p *= (1.0+float(conditions.carry)*0.33) * Ballparks.auto_rate(_home.team_id, 2)
		t_p *= Ballparks.auto_rate(_home.team_id, 3)
		if defense_call=="SHALLOW": d_p*=1.24
		if defense_call=="SHIFT": d_p += 0.04
		if field==2: d_p *= 0.78
		var rr: float = _rng.randf()
		if rr < t_p:
			bl.triples += 1
			_hit_triple(batter)
			log_pa(batter, "TRIPLE")
		elif rr < t_p + d_p:
			bl.doubles += 1
			_hit_double(batter)
			log_pa(batter, "DOUBLE")
		else:
			_hit_single(batter)
			log_pa(batter, "SINGLE")
		return

	var bt: float = _rng.randf()
	var btype: String = "GB" if bt < 0.45 else ("FB" if bt < 0.82 else "LD")
	var fpos: String = ""
	match btype:
		"GB":
			fpos = _pick_weighted(GB_FIELDERS, GB_WEIGHTS)
		"FB":
			fpos = _pick_weighted(FB_FIELDERS, FB_WEIGHTS)
		_:
			fpos = _pick_weighted(LD_FIELDERS, LD_WEIGHTS)
	var fielder: PlayerData = _def.pitcher if fpos == "P" else _def.defense.get(fpos, null) as PlayerData
	var f_rating: float = float(fielder.fielding + gear_for(fielder, "fielding")) if fielder != null else 55.0
	var err_p: float = lerpf(0.040, 0.006, f_rating / 100.0) * (1.0 if btype == "GB" else 0.45)
	if _rng.randf() < err_p:
		_reached_on_error(batter, bl, fielder)
		log_pa(batter, "ERROR")
		return
	match btype:
		"GB":
			var dp := bl.gidp
			_ground_out(batter, bl, spd)
			log_pa(batter, "DP" if bl.gidp > dp else "GROUND_OUT")
		"FB":
			var sac := bl.sf
			_fly_out(batter, bl)
			log_pa(batter, "SF" if bl.sf > sac else "FLY_OUT")
		_:
			log_pa(batter, "LINE_OUT")
			bl.ab += 1
			_record_outs(1)


func _hit_single(batter: PlayerData) -> void:
	var nb: Array = [null, null, null]
	if _bases[2] != null:
		_score(_bases[2] as Dictionary, batter)
	if _bases[1] != null:
		var r2: Dictionary = _bases[1]
		var p_score: float = 0.55 + (_runner_speed(r2) - 0.6) * 0.6 + (0.25 if _outs == 2 else 0.0)
		var roll := _rng.randf()
		var aggressive := _policy(_off.team_id,"run")==1
		if roll < p_score + (0.06 if aggressive else 0.0):
			_score(r2, batter)
		elif aggressive and roll < p_score+0.09 and not _game_over:
			_record_outs(1)
			if _outs>=3: return
		else:
			nb[2] = r2
	if _bases[0] != null:
		var r1: Dictionary = _bases[0]
		var p_third: float = 0.22 + (_runner_speed(r1) - 0.6) * 0.5 + (0.10 if _outs == 2 else 0.0)
		if order_call=="HITRUN": p_third += 0.38
		var policy := _policy(_off.team_id,"run")
		var roll := _rng.randf() if nb[2] == null else 2.0
		if roll < p_third + float([0.0,0.08,-0.08][policy]):
			nb[2] = r1
		elif policy==1 and roll < p_third+0.10 and not _game_over:
			_record_outs(1)
		else:
			nb[1] = r1
	nb[0] = _make_runner(batter, true)
	_bases = nb


func _hit_double(batter: PlayerData) -> void:
	var nb: Array = [null, null, null]
	if _bases[2] != null:
		_score(_bases[2] as Dictionary, batter)
	if _bases[1] != null:
		_score(_bases[1] as Dictionary, batter)
	if _bases[0] != null:
		var r1: Dictionary = _bases[0]
		var p_score: float = 0.38 + (_runner_speed(r1) - 0.6) * 0.6 + (0.20 if _outs == 2 else 0.0)
		if _rng.randf() < p_score:
			_score(r1, batter)
		else:
			nb[2] = r1
	nb[1] = _make_runner(batter, true)
	_bases = nb


func _hit_triple(batter: PlayerData) -> void:
	for i: int in [2, 1, 0]:
		if _bases[i] != null:
			_score(_bases[i] as Dictionary, batter)
	_bases = [null, null, _make_runner(batter, true)]


func _reached_on_error(batter: PlayerData, bl: BattingLine, fielder: PlayerData) -> void:
	bl.ab += 1
	_def.errors += 1
	if fielder != null:
		league.get_batting_line(fielder.player_id).e += 1
	if _bases[2] != null:
		_score(_bases[2] as Dictionary, null)
	_bases[2] = _bases[1]
	_bases[1] = _bases[0]
	_bases[0] = _make_runner(batter, false) # 실책 출루 주자 득점은 비자책


func _ground_out(batter: PlayerData, bl: BattingLine, spd: float) -> void:
	bl.ab += 1
	# 병살타
	if _bases[0] != null and _outs < 2 and _rng.randf() < clampf((0.16 if order_call=="HITRUN" else 0.45) + (0.1 if defense_call=="DP" else 0.0) - (spd - 0.5) * 0.5, 0.12, 0.60):
		bl.gidp += 1
		_bases[0] = null
		_record_outs(2)
		if _outs < 3:
			if _bases[2] != null:
				_score(_bases[2] as Dictionary, null)
			_bases[2] = _bases[1]
			_bases[1] = null
		return
	# 야수선택 (선행주자 포스아웃, 타자 1루 세이프)
	if _bases[0] != null and _rng.randf() < (0.24 if order_call=="ADVANCE" else 0.5):
		_record_outs(1)
		if _outs >= 3:
			return
		if _bases[1] != null:
			if _bases[2] != null:
				_score(_bases[2] as Dictionary, batter)
			_bases[2] = _bases[1]
		_bases[1] = null
		_bases[0] = _make_runner(batter, true)
		return
	# 진루타 (타자 아웃, 주자 진루)
	_record_outs(1)
	if _outs >= 3:
		return
	var nb: Array = [null, null, null]
	if _bases[2] != null:
		if (_bases[0] != null and _bases[1] != null) or _rng.randf() < (0.24 if defense_call=="IN" or _policy(_def.team_id,"field")==1 else 0.50): # 뒤가 꽉 찬 주자는 무조건 뛴다
			_score(_bases[2] as Dictionary, batter)
		else:
			nb[2] = _bases[2]
	if _bases[1] != null:
		if nb[2] == null and (_bases[0] != null or _rng.randf() < 0.65):
			nb[2] = _bases[1]
		else:
			nb[1] = _bases[1]
	if _bases[0] != null:
		if nb[1] == null:
			nb[1] = _bases[0]
		else:
			nb[0] = _bases[0]
	_bases = nb


func _fly_out(batter: PlayerData, bl: BattingLine) -> void:
	_record_outs(1)
	if _outs < 3 and _bases[2] != null and _rng.randf() < 0.55 + (_runner_speed(_bases[2] as Dictionary) - 0.6) * 0.4:
		bl.sf += 1 # 희생플라이: 타수 미포함
		_score(_bases[2] as Dictionary, batter)
		_bases[2] = null
		if _bases[1] != null and _rng.randf() < 0.30:
			_bases[2] = _bases[1]
			_bases[1] = null
		return
	bl.ab += 1
	if _outs < 3 and _bases[1] != null and _bases[2] == null and _rng.randf() < 0.25:
		_bases[2] = _bases[1]
		_bases[1] = null


# =====================================================================
# 경기 후 처리: 승/패/세이브/홀드, 피로도, 팀 전적
# =====================================================================

func _assign_decisions() -> Dictionary:
	var result: Dictionary = {"W": "", "L": "", "SV": ""}
	var w_p: PlayerData = null
	var l_p: PlayerData = null
	var sv_p: PlayerData = null

	if _home.runs != _away.runs and not _go_ahead.is_empty():
		var winner: TeamGameState = _home if _home.runs > _away.runs else _away
		w_p = _go_ahead["w_cand"] as PlayerData
		l_p = _go_ahead["l_cand"] as PlayerData
		# 선발 5이닝(15아웃) 미만 시 승리는 가장 많은 이닝을 던진 구원투수에게
		if w_p == winner.starter and int(winner.appearances[0]["outs"]) < 15 and winner.appearances.size() > 1:
			var best_app: Dictionary = winner.appearances[1]
			for i: int in range(1, winner.appearances.size()):
				if int(winner.appearances[i]["outs"]) > int(best_app["outs"]):
					best_app = winner.appearances[i]
			w_p = best_app["p"] as PlayerData
		league.get_pitching_line(w_p.player_id).w += 1
		if l_p != null:
			league.get_pitching_line(l_p.player_id).l += 1
		# 세이브: 마지막 투수, 승리투수 아님, 3점 이하 리드에서 1이닝 이상 또는 3이닝 이상 투구
		var last_app: Dictionary = winner.appearances.back()
		var fin: PlayerData = last_app["p"] as PlayerData
		var el: int = int(last_app["entry_lead"])
		var o: int = int(last_app["outs"])
		if fin != w_p and fin != winner.starter and el >= 1 and ((el <= 3 and o >= 3) or o >= 9):
			sv_p = fin
			league.get_pitching_line(fin.player_id).sv += 1
		result["W"] = w_p.player_id
		result["L"] = l_p.player_id if l_p != null else ""
		result["SV"] = sv_p.player_id if sv_p != null else ""

	# 홀드: 세이브 상황(1~3점 리드) 등판, 1아웃 이상, 리드 유지한 채 강판한 중간계투
	for st: TeamGameState in [_away, _home]:
		for i: int in range(1, st.appearances.size() - 1):
			var app: Dictionary = st.appearances[i]
			var hp: PlayerData = app["p"] as PlayerData
			if hp == w_p or hp == l_p or hp == sv_p:
				continue
			var e_lead: int = int(app["entry_lead"])
			if e_lead >= 1 and e_lead <= 3 and int(app["exit_lead"]) >= 1 and int(app["outs"]) >= 1:
				league.get_pitching_line(hp.player_id).hld += 1
	return result


func _apply_post_game_fatigue(day: int) -> void:
	if condition_player==null and not is_futures:
		for p: PlayerData in _participants:
			if p.is_pitcher(): continue
			p.last_bat_day=day
			p.fatigue=minf(100,p.fatigue+float(starters_cost.get(p.player_id,2)))
		for team in [_home,_away]:
			for app in team.appearances:
				var arm: PlayerData = app.p
				if arm.team_id==league.user_team_id:
					var recent: Dictionary = league.gm_strategy.get("recent",{})
					var history: Array = recent.get(arm.player_id,[])
					history.append([day,app.pitches])
					recent[arm.player_id]=history.slice(-3)
					league.gm_strategy.recent=recent
	for st: TeamGameState in [_away, _home]:
		for i: int in range(st.appearances.size()):
			var app: Dictionary = st.appearances[i]
			var p: PlayerData = app["p"] as PlayerData
			var pitches: int = int(app["pitches"])
			if i == 0:
				p.fatigue = minf(100.0, p.fatigue + float(pitches) * 0.85)
				p.last_start_day = day
			else:
				p.fatigue = minf(100.0, p.fatigue + float(pitches) * 1.1 + 8.0)
			p.consecutive_pitch_days = p.consecutive_pitch_days + 1 if p.last_pitched_day == day - 1 else 1
			p.last_pitch_total = pitches
			p.last_pitched_day = day


func _update_team_records() -> void:
	var away_t: TeamData = league.get_team(_away.team_id)
	var home_t: TeamData = league.get_team(_home.team_id)
	league.team_runs_scored[_away.team_id] = int(league.team_runs_scored[_away.team_id]) + _away.runs
	league.team_runs_allowed[_away.team_id] = int(league.team_runs_allowed[_away.team_id]) + _home.runs
	league.team_runs_scored[_home.team_id] = int(league.team_runs_scored[_home.team_id]) + _home.runs
	league.team_runs_allowed[_home.team_id] = int(league.team_runs_allowed[_home.team_id]) + _away.runs
	if _away.runs > _home.runs:
		away_t.wins += 1
		home_t.losses += 1
		away_t.streak = maxi(1, away_t.streak + 1)
		home_t.streak = mini(-1, home_t.streak - 1)
		away_t.public_opinion += 2
		home_t.public_opinion -= 2
	elif _home.runs > _away.runs:
		home_t.wins += 1
		away_t.losses += 1
		home_t.streak = maxi(1, home_t.streak + 1)
		away_t.streak = mini(-1, away_t.streak - 1)
		home_t.public_opinion += 2
		away_t.public_opinion -= 2
	else:
		away_t.draws += 1
		home_t.draws += 1
		away_t.streak = 0
		home_t.streak = 0


# =====================================================================
# 경기 중 저장 · 이어하기
# =====================================================================

static func _ids(list: Array) -> Array:
	return list.map(func(p: PlayerData) -> String: return p.player_id if p != null else "")


func _players(ids: Array) -> Array[PlayerData]:
	var out: Array[PlayerData] = []
	for id: Variant in ids:
		out.append(league.get_player(String(id)))
	return out


func to_snapshot() -> Dictionary:
	var teams: Array = []
	for st: TeamGameState in [_away, _home]:
		var apps: Array = []
		for app: Dictionary in st.appearances:
			var row: Dictionary = app.duplicate()
			row["p"] = (app["p"] as PlayerData).player_id
			apps.append(row)
		teams.append({
			"team_id": st.team_id, "lineup": _ids(st.lineup), "positions": st.positions, "batting_idx": st.batting_idx,
			"pitcher": st.pitcher.player_id, "starter": st.starter.player_id, "bullpen": _ids(st.bullpen),
			"used": st.used_pitcher_ids.keys(), "appearances": apps, "pitch_count": st.pitch_count, "extra_effort": st.extra_effort, "starter_limit": st.starter_limit,
			"runs": st.runs, "hits": st.hits, "errors": st.errors, "line_score": st.line_score, "team_fielding": st.team_fielding,
			"run_m": st.run_m,
		})
	# 경기 중 바뀌는 기록은 출전 선수 것뿐이라 리그 전체 대신 이 줄만 저장한다
	var bat: Dictionary = {}
	var pit: Dictionary = {}
	for p: PlayerData in _participants:
		bat[p.player_id] = league.get_batting_line(p.player_id).to_dict()
		pit[p.player_id] = league.get_pitching_line(p.player_id).to_dict()
	var ga: Dictionary = {}
	if not _go_ahead.is_empty():
		ga = {"leader": _go_ahead["leader"], "ids": _ids([_go_ahead["w_cand"], _go_ahead["l_cand"]])}
	return {
		"teams": teams, "bat": bat, "pit": pit, "participants": _ids(_participants), "go_ahead": ga, "lead_state": _lead_state,
		"conditions": conditions, "meetings": meetings.duplicate(), "duels": duel_rows.duplicate(true),
		"calls":calls,"pending_calls":pending_calls,"review":review,
		"attack_order":order_call,"defense_order":defense_call,
		"starters_cost":starters_cost.duplicate(),"batting_chart": batting_chart.duplicate(true), "highlights":highlights.duplicate(true), "highlight_id":highlight_id,
		"inning": _inning, "top": _is_top, "outs": _outs, "bases": _bases, "half_started": _half_started,
		"rotation": {_away.team_id: league.rotation_index.get(_away.team_id, 0), _home.team_id: league.rotation_index.get(_home.team_id, 0)},
	}


## JSON을 거치면 정수가 실수로 바뀌므로 하나씩 되돌린다.
func restore_snapshot(d: Dictionary) -> void:
	conditions = d.get("conditions",park_conditions(d.teams[1].team_id,league.current_day,league.season_year))
	meetings = d.get("meetings",{}).duplicate()
	duel_rows = d.get("duels", {}).duplicate(true)
	var sts: Array[TeamGameState] = []
	for td: Dictionary in d["teams"] as Array:
		var st: TeamGameState = TeamGameState.new()
		st.team_id = String(td["team_id"])
		st.lineup = _players(td["lineup"] as Array)
		st.positions.assign(td["positions"] as Array)
		for i: int in range(st.lineup.size()):
			if st.positions[i] != "DH":
				st.defense[st.positions[i]] = st.lineup[i]
		st.batting_idx = int(td["batting_idx"])
		st.pitcher = league.get_player(String(td["pitcher"]))
		st.starter = league.get_player(String(td["starter"]))
		st.bullpen = _players(td["bullpen"] as Array)
		for id: Variant in td["used"] as Array:
			st.used_pitcher_ids[String(id)] = true
		for app: Dictionary in td["appearances"] as Array:
			var row: Dictionary = {"p": league.get_player(String(app["p"]))}
			for k: String in ["entry_lead", "exit_lead", "outs", "runs", "pitches", "bf", "h", "hr", "walks", "so", "r", "er", "traffic"]:
				row[k] = int(app.get(k, 0))
			st.appearances.append(row)
		st.pitch_count = int(td["pitch_count"])
		st.extra_effort = float(td.get("extra_effort", 0.0))
		st.starter_limit = int(td["starter_limit"])
		st.runs = int(td["runs"])
		st.hits = int(td["hits"])
		st.errors = int(td["errors"])
		for r: Variant in td["line_score"] as Array:
			st.line_score.append(int(r))
		st.team_fielding = float(td["team_fielding"])
		st.run_m = (td.get("run_m", {}) as Dictionary).duplicate() # 예전 저장에는 없다
		sts.append(st)
	_away = sts[0]
	_home = sts[1]
	calls=d.get("calls",[])
	pending_calls=d.get("pending_calls",[])
	review=d.get("review",{})
	order_call=d.get("attack_order","")
	defense_call=d.get("defense_order","")
	starters_cost = d.get("starters_cost",{})
	batting_chart = d.get("batting_chart", {}).duplicate(true)
	highlights = d.get("highlights",[]).duplicate(true)
	highlight_id = int(d.get("highlight_id",0))
	_last_score = _away.runs+_home.runs
	if batting_chart.is_empty():
		start_chart()
	for pid: String in (d["bat"] as Dictionary).keys():
		league.season_batting[pid] = BattingLine.from_dict(d["bat"][pid] as Dictionary)
		league.season_pitching[pid] = PitchingLine.from_dict(d["pit"][pid] as Dictionary)
	for tid: String in (d["rotation"] as Dictionary).keys():
		league.rotation_index[tid] = int(d["rotation"][tid])
	_participants = _players(d["participants"] as Array)
	_lead_state = int(d["lead_state"])
	_go_ahead = {}
	var ga: Dictionary = d["go_ahead"] as Dictionary
	if not ga.is_empty():
		_go_ahead = {"leader": ga["leader"], "w_cand": league.get_player(String(ga["ids"][0])), "l_cand": league.get_player(String(ga["ids"][1]))}
	_game_over = false
	set_situation(int(d["inning"]), bool(d["top"]), int(d["outs"]))
	_bases = (d["bases"] as Array).duplicate()
	_half_started = bool(d["half_started"])

# Bounded per-player history, including simulated regular-season games.
func _log_form(game: Dictionary) -> void:
	var home := condition_player.team_id == _home.team_id
	var date := KboCalendar.day_to_date(league.season_year,int(game.day))
	var key := "%d.%02d" % [league.season_year,date.month]
	var pitching := condition_player.is_pitcher()
	var n := 0
	var value := 0
	var k := 0
	if pitching:
		for app: Dictionary in (_home if home else _away).appearances:
			if app.p == condition_player:
				n += int(app.outs)
				value += int(app.er)
				k += int(app.so)
	else:
		for row: Dictionary in duel_rows.values():
			n += int(row.ab)
			value += int(row.h)
			k += int(row.hr)
	var months: Dictionary = career_progress.get("form_months",{})
	var total: Array = months.get(key,[0,0])
	months[key] = [int(total[0])+n,int(total[1])+value]
	career_progress.form_months = months
	var games: Array = career_progress.get("form_games",[])
	var opponent := league.get_team(_away.team_id if home else _home.team_id)
	var result := "%d.%d이닝  %d자책  %dK" % [n/3,n%3,value,k] if pitching else "%d타수  %d안타  %d홈런" % [n,value,k]
	games.push_front("%02d/%02d   %s   ·   %s" % [date.month,date.day,opponent.short_name,result])
	career_progress.form_games = games.slice(0,10)

# 수동 지시 직후의 타석 결과만 모은다. 승률은 점수·주자·남은 이닝으로 계산한 참고치다.
var calls: Array=[]
var pending_calls: Array=[]
var review: Dictionary={}

func chance() -> int:
	var traffic:=0.0
	for i in 3:
		if _bases[i]!=null: traffic+=[0.26,0.43,0.64][i]*(3-_outs)/3.0
	var edge:=_off.runs-_def.runs+traffic+0.15
	if _off.team_id!=league.user_team_id: edge=-edge
	return clampi(roundi(100.0/(1+exp(-edge*1.28/sqrt(maxi(1,10-_inning))))),1,99)

func remember(label: String) -> void:
	pending_calls.append([label,chance(),_inning,_outs,_off.runs,_off.team_id==league.user_team_id,_bases.duplicate()])

func _count_call(key: String,success: bool) -> void:
	var row: Array=review.get(key,[0,0])
	row[0]+=int(success)
	row[1]+=1
	review[key]=row

func _review_pa(code: String) -> void:
	for item in pending_calls:
		var action: String=item[0]
		var scored:=_off.runs-int(item[4])
		var outcome: String={"SINGLE":"안타","DOUBLE":"2루타","TRIPLE":"3루타","HOME_RUN":"홈런","BB":"볼넷","SO":"삼진","SH":"희생번트","SF":"희생플라이","DP":"병살","HBP":"사구","ERROR":"실책","GROUND_OUT":"땅볼","FLY_OUT":"뜬공","LINE_OUT":"직선타"}.get(code,code)
		if action=="대타" and code not in ["BB","HBP","SH","SF"]: _count_call("대타 안타",code in ["SINGLE","DOUBLE","TRIPLE","HOME_RUN"])
		if action=="투수 교체": _count_call("교체 직후 실점",scored>0)
		if action in ["번트","스퀴즈"]: _count_call("번트 성공",code=="SH" or scored>0)
		calls.append("%d회 %d사  ·  승률 추정 %d%%  ·  %s → %s%s"%[item[2],item[3],item[1],action,outcome,("  %d%s"%[scored,"득점" if item[5] else "실점"] if scored else "")])
	pending_calls.clear()

func _close_review(game: Dictionary) -> void:
	if condition_player or is_futures or league.user_team_id not in [game.away,game.home]: return
	var mine:=_home if _home.team_id==league.user_team_id else _away
	var margin:=_lead_for(mine)
	if absi(margin)==1: _count_call("1점 차 승리",margin>0)
	var a:=0
	var b:=0
	var other:=_away if mine==_home else _home
	var behind:=false
	var ahead:=false
	for i in maxi(mine.line_score.size(),other.line_score.size()):
		if i<mine.line_score.size(): a+=mine.line_score[i]
		if i<other.line_score.size(): b+=other.line_score[i]
		behind=behind or a<b
		ahead=ahead or a>b
	if behind: _count_call("이닝 종료 열세 후 역전승",margin>0)
	if ahead: _count_call("이닝 종료 우세 후 역전패",margin<0)
	for app in mine.appearances.slice(1):
		if app.entry_lead in [1,2,3]: _count_call("불펜 리드 유지",app.exit_lead>0)
	var totals: Dictionary=league.gm_strategy.get("review",{})
	for k in review:
		var row: Array=totals.get(k,[0,0])
		totals[k]=[row[0]+review[k][0],row[1]+review[k][1]]
	league.gm_strategy.review=totals
	game.detail.calls=calls.duplicate()
