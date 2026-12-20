class_name SeasonSimulator
extends RefCounted

const ClubOps = preload("res://scripts/sim/gm_operations.gd")
## 시즌 진행 오케스트레이터: 일 단위 진행(휴식일 포함), 피로 회복, 부상 발생/회복, AI 엔트리 관리, 경기 시뮬레이션.

signal day_simulated(day_index: int, results: Array)

var league: LeagueState = null
var game_sim: GameSimulator = null
var foreign_mgr: ForeignPlayerManager = null
var futures_finance_mgr: FuturesAndFinanceManager = null
var front_office_market: FrontOfficeMarket = null
var postseason_mgr: PostseasonManager = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_day: int = 0
var news_log: Array[String] = []


func _init(p_league: LeagueState, seed_value: int = 0) -> void:
	league = p_league
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	game_sim = GameSimulator.new(league, _rng.randi() + 1)
	foreign_mgr = ForeignPlayerManager.new(_rng.randi() + 2)
	futures_finance_mgr = FuturesAndFinanceManager.new(_rng.randi() + 3)
	front_office_market = FrontOfficeMarket.new(_rng.randi() + 4)
	postseason_mgr = PostseasonManager.new(_rng.randi() + 5)
	front_office_market.generate_draft_class(40)
	front_office_market.open_fa_market(league)
	for t: TeamData in league.teams:
		FuturesAndFinanceManager.recalculate_team_finances(league, t.team_id)
	_last_day = SeasonScheduler.last_game_day(league)


## 새 리그(10구단 로스터 + 144경기 일정) 생성 헬퍼
static func create_new_league(seed_value: int, season_year: int = 2027) -> LeagueState:
	var lg: LeagueState = LeagueState.new()
	lg.season_year = season_year
	var gen: RosterGenerator = RosterGenerator.new()
	gen.generate_league(lg, seed_value)
	# 별도 난수열로 구단 셋씩만 보정한다. 선수 생성과 경기 난수는 그대로 둔다.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 7351
	var teams := lg.teams.duplicate()
	for i in 6:
		var team: TeamData = teams.pop_at(rng.randi_range(0, teams.size() - 1))
		for p: PlayerData in lg.players.values():
			if p.team_id == team.team_id:
				for key: String in PlayerTalent.role_stats(p):
					p.set(key, clampi(int(p.get(key)) + (2 if i < 3 else -2), 1, 99))
	SeasonScheduler.build_schedule(lg)
	return lg


func is_season_over() -> bool:
	return league.current_day > _last_day


func refresh_season_bounds() -> void:
	_last_day = SeasonScheduler.last_game_day(league)


func simulate_day(maintained := false) -> Array:
	var results: Array = []
	if is_season_over():
		return results
	var day: int = league.current_day
	if not maintained: _daily_maintenance(day)
	var todays: Array[int] = []
	if league.schedule_by_day.has(day):
		todays.assign(league.schedule_by_day[day] as Array)
	for gi: int in todays:
		var game: Dictionary = league.schedule[gi]
		if bool(game["played"]):
			continue
		var res: Dictionary = game_sim.simulate_game(game)
		FuturesAndFinanceManager.record_home_game_ticket_revenue(league, String(game["home"]))
		_roll_injuries(res["participants"] as Array, day)
		results.append(res["log"])
	# 매 7일마다 2군(퓨처스리그) 자동 육성 + 외국인 적응 리스크 체크
	if day > 0 and day % 7 == 0:
		for g_log: String in futures_finance_mgr.simulate_futures_week(league, day):
			news_log.append(g_log)
		for f_alert: String in foreign_mgr.tick_weekly_foreign_adaptation(league, day):
			news_log.append(f_alert)
	if not league.auto_manage_user_team and not league.user_team_id.is_empty() and day%7==0:
		var history: Dictionary = league.gm_strategy.get("usage",{})
		var played := league.team_games_played(league.user_team_id)
		for p in league.get_team_players(league.user_team_id,PlayerData.RosterStatus.FIRST_TEAM):
			var games := league.get_pitching_line(p.player_id).g if p.is_pitcher() else league.get_batting_line(p.player_id).g
			var prev: Dictionary = history.get(p.player_id,{})
			if not p.is_injured() and prev.get("year",0)==league.season_year and played-int(prev.games)>=4 and day-int(prev.day)==7:
				if games==int(prev.used) and p.morale>35: p.morale -= 2
				elif games>int(prev.used) and p.morale<60: p.morale += 1
			history[p.player_id] = {"year":league.season_year,"day":day,"games":played,"used":games}
		league.gm_strategy.usage = history
		if day in [42,84,119]: ClubOps.ai_trade(self)
		if FrontOfficeMarket.pending_offer(league).is_empty():
			var offer := FrontOfficeMarket.scout_offer(league)
			league.gm_strategy.offer = offer
			if not offer.is_empty(): news_log.append("[트레이드] "+league.get_team(offer.team).team_name+"의 제안 · 구단 운영 → 프런트")
	if not league.auto_manage_user_team and KboCalendar.day_index_of(league.season_year,7,31)-day in [1,3,5] and FrontOfficeMarket.pending_offer(league).is_empty():
		league.gm_strategy.offer=FrontOfficeMarket.scout_offer(league)
	league.current_day += 1
	day_simulated.emit(day, results)
	return results


func simulate_days(n: int) -> void:
	for i: int in range(n):
		if is_season_over():
			return
		simulate_day()


func simulate_to_end() -> void:
	while not is_season_over():
		simulate_day()


func _daily_maintenance(day: int) -> void:
	var trainer:=ClubOps.coach(league,"트레이너")
	for pid: String in league.players.keys():
		var p: PlayerData = league.players[pid] as PlayerData
		if trainer and p.team_id==league.user_team_id: p.fatigue=maxf(0,p.fatigue-trainer*0.4)
		if p.injury_days_remaining > 0:
			p.injury_days_remaining -= 1
		if not p.is_pitcher():
			p.fatigue=maxf(0,p.fatigue-(3 if p.last_bat_day==day-1 else 24))
		if p.is_pitcher():
			p.fatigue = maxf(0.0, p.fatigue - (17.0 + float(p.stamina) * 0.06))
			if p.last_pitched_day < day - 1:
				p.consecutive_pitch_days = 0
	if not league.auto_manage_user_team: ClubOps.monitor(league)
	for t: TeamData in league.teams:
		if t.team_id == league.user_team_id and not league.auto_manage_user_team:
			continue
		var logs: Array[String] = RosterRules.ai_maintain_roster(league, t.team_id, day)
		for s: String in logs:
			news_log.append("[%s] %s: %s" % [KboCalendar.format_date(league.season_year, day), t.short_name, s])


## 출장 선수 부상 판정 (재능 내구성 별 1~3개 반영). 6주(42일) 이상 장기 부상은 외국인 단기 대체 제도 트리거 대상.
func _roll_injuries(participants: Array, day: int) -> void:
	for v: Variant in participants:
		var p: PlayerData = v as PlayerData
		if p == null or p.is_injured():
			continue
		var prob: float = 0.0016 * (1.6 - [0.0, 0.55, 0.70, 0.85][int(p.talents.get("durability", 2))])
		if not p.is_pitcher() and p.fatigue>72: prob*=1.25
		if ClubOps.penalty(league,p)!="": prob*=2.5
		if _rng.randf() >= prob:
			continue
		var roll: float = _rng.randf()
		var days: int = 0
		if roll < 0.60:
			days = _rng.randi_range(5, 15)
		elif roll < 0.90:
			days = _rng.randi_range(16, 40)
		else:
			days = _rng.randi_range(42, 90)
		if p.team_id==league.user_team_id: days=maxi(1,roundi(days*(1-league.facility("재활")*0.02)))
		RosterRules.place_on_injured_list(p, days)
		if p.team_id==league.user_team_id and not league.auto_manage_user_team:
			league.gm_strategy.injury=p.player_id
			var cases: Dictionary=league.gm_strategy.get("rehab",{})
			var parts:=["어깨","팔꿈치","허리"] if p.is_pitcher() else ["손목","햄스트링","허리"]
			cases[p.player_id]={"part":parts[(day+p.player_id.hash())%3],"until":day+days}
			league.gm_strategy.rehab=cases
		var team: TeamData = league.get_team(p.team_id)
		news_log.append("[%s] %s %s 부상 (%d일 이탈%s)" % [
			KboCalendar.format_date(league.season_year, day),
			team.short_name if team != null else "",
			p.display_name,
			days,
			" - 장기 부상" if days >= GameConfig.INJURY_TEMP_FOREIGN_MIN_WEEKS * 7 else "",
		])

var autumn: LeagueState
var paused_game := {}

func playoff_game() -> Dictionary:
	var pm := postseason_mgr
	if autumn==null:
		autumn = SaveManager._deserialize_league(SaveManager._serialize_league(league).duplicate(true))
		autumn.season_batting.clear()
		autumn.season_pitching.clear()
		autumn.game_logs.clear()
		autumn.schedule.clear()
		autumn.schedule_by_day.clear()
	autumn.gm_plans=league.gm_plans.duplicate(true)
	autumn.custom_rotation_ids = league.custom_rotation_ids.duplicate(true)
	autumn.custom_lineup_ids = league.custom_lineup_ids.duplicate(true)
	autumn.custom_lineup_positions = league.custom_lineup_positions.duplicate(true)
	autumn.gm_strategy = league.gm_strategy.duplicate(true)
	var high := pm.games_played_in_series in [0,1,4,6]
	return {"game_id":-1-autumn.schedule.size(),"day":autumn.current_day,"home":pm.higher_seed_id if high else pm.lower_seed_id,"away":pm.lower_seed_id if high else pm.higher_seed_id,"played":false,"fall":true}

func finish_fall(game: Dictionary) -> void:
	autumn.schedule.append(game)
	postseason_mgr.play_next_game(league,game)
	league.gm_strategy.recent=autumn.gm_strategy.get("recent",{})
	autumn.current_day += 1
	for p: PlayerData in autumn.players.values():
		p.fatigue=maxf(0,p.fatigue-(20 if p.is_pitcher() else (3 if p.last_bat_day==autumn.current_day-1 else 24)))
		if p.injury_days_remaining>0: p.injury_days_remaining-=1
	if postseason_mgr.champion_team_id!="":
		var best := -INF
		var star := ""
		for p in autumn.get_team_players(postseason_mgr.champion_team_id):
			var bat := autumn.get_batting_line(p.player_id)
			var arm := autumn.get_pitching_line(p.player_id)
			if bat.g+arm.g==0: continue
			var score:=maxf(bat.h+bat.hr*2+bat.rbi*1.25+bat.bb*0.5+bat.r-bat.ab*0.15,arm.outs*0.46+arm.so*0.45+arm.w*2+arm.sv*2+arm.hld-arm.er*1.7-arm.bb*0.3)
			for match_data in autumn.schedule:
				for event in match_data.get("detail",{}).get("highlights",[]):
					if event.get("batter_id","")==p.player_id and event.rank==4: score+=2
			if score>best:
				best = score
				star = p.display_name
		postseason_mgr.series_logs.append("★ 가을야구 MVP  "+star)

func auto_fall() -> void:
	var game := playoff_game()
	var engine := GameSimulator.new(autumn,_rng.randi()+1)
	engine.is_postseason_mode = true
	engine.simulate_game(game)
	finish_fall(game)

func close_year() -> void:
	var s := league.gm_strategy
	if s.get("closed",0)==league.season_year: return
	s.closed=league.season_year
	var visitors: Dictionary=s.get("visitors",{})
	ClubOps.monitor(league)
	ClubOps.review(league)
	var standings := league.get_standings()
	var team := league.get_team(league.user_team_id)
	var rank := 1
	for row in standings:
		if row.team_id==team.team_id: break
		rank+=1
	var rivals: Dictionary={}
	for i in standings.size():
		rivals[standings[i].team_id]=standings[i+1 if i%2==0 else i-1].team_id
	s.rivals=rivals
	var plan: Dictionary=s.get("business",{}).get(team.team_id,{})
	var sponsor:=int(plan.get("sponsor",0))
	var adjustment:=0
	if sponsor==1: adjustment=500000000 if rank<=3 else -300000000
	elif sponsor==2: adjustment=400000000 if visitors.get(team.team_id,[0])[0]>=1300000 else -200000000
	team.cash_krw+=adjustment
	var goal := int(s.get("target",5))
	var value := clampi(60+(goal-rank)*7+int(team.public_opinion-50)/3+(league.club_morale()-55)/5,0,100)
	if postseason_mgr.champion_team_id==team.team_id: value=100
	s.wins=int(s.get("wins",0))+team.wins
	s.losses=int(s.get("losses",0))+team.losses
	s.titles=int(s.get("titles",0))+int(value==100 and postseason_mgr.champion_team_id==team.team_id)
	s.rating=value
	s.contract=int(s.get("contract",2))-1
	s.salary=100000000+value*3000000
	s.offers=[]
	for item in standings:
		if item.team_id!=team.team_id and (value>=75 or standings.find(item)>=6):
			s.offers.append(item.team_id)
		if s.offers.size()==2: break
	s.target=clampi(rank+1,2,8)
	s.draft_order=standings.map(func(r):return r.team_id)
	s.draft_order.reverse()
	s.draft_cursor=0
	var fees := ClubOps.staff_fees(league,league.user_team_id)
	for key in ["재활","훈련","스카우트","분석","구장"]: fees+=league.facility(key)*30000000
	for club in league.teams:
		FuturesAndFinanceManager.recalculate_team_finances(league,club.team_id)
		club.cash_krw-=club.payroll_krw
		if club!=team: club.cash_krw-=ClubOps.staff_fees(league,club.team_id)
	team.cash_krw-=fees
	var title := postseason_mgr.champion_team_id
	var roster := PackedStringArray()
	var awards := postseason_mgr.awards_summary
	for p in league.get_team_players(title,PlayerData.RosterStatus.FIRST_TEAM): roster.append(p.display_name)
	var history: Array=s.get("history",[])
	var streak := 1
	if not history.is_empty() and history[0].team==title: streak+=int(history[0].streak)
	var last: Dictionary=postseason_mgr.series_history.back()
	var runner := str(last.lower if last.higher==title else last.higher)
	var labels := PackedStringArray()
	for key in ["mvp","rookie"]:
		var pl := league.get_player(str(awards.get(key,{}).get("player_id","")))
		labels.append(pl.display_name if pl else "없음")
	var lines := ["%d년  %s 우승%s  /  준우승 %s"%[league.season_year,postseason_mgr.champion_team_name,(" · %d연패"%streak if streak>1 else ""),league.get_team(runner).team_name],"MVP %s  ·  신인왕 %s"%[labels[0],labels[1]],"%s %d위  ·  감독 평가 %d점  ·  연봉 지출 %.1f억  ·  유지비 %.1f억"%[team.team_name,rank,value,team.payroll_krw/1e8,fees/1e8]]
	for i in range(0,roster.size(),6): lines.append("우승 명단   "+", ".join(roster.slice(i,i+6)))
	lines.append("홈 관중 %d명  ·  스폰서 정산 %+.1f억"%[visitors.get(team.team_id,[0])[0],adjustment/1e8])
	ClubOps.titles(league,lines)
	for pos in awards.get("golden_gloves",{}):
		lines.append("베스트   "+pos+"   "+str(awards.golden_gloves[pos].name))
	history.push_front({"team":title,"streak":streak,"lines":lines})
	s.history=history
	s.orders={}
	s.recent={}
	s.splits={}
	var next := str(s.get("next",""))
	if next=="" and s.get("firing",false) and value<30 and not s.offers.is_empty():
		next=s.offers[0]
		news_log.append("감독 경질 · "+league.get_team(next).team_name+" 취임")
	if next!="":
		league.user_team_id=next
		s.contract=2
		s.focus={}
		s.trust={}
		s.offers=[]
		s.target=5
		league.gm_plans.clear()
		s.next=""
	elif s.contract<=0: s.contract=2
