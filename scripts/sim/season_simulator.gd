class_name SeasonSimulator
extends RefCounted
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
		if FrontOfficeMarket.pending_offer(league).is_empty():
			var offer := FrontOfficeMarket.scout_offer(league)
			league.gm_strategy.offer = offer
			if not offer.is_empty(): news_log.append("[트레이드] "+league.get_team(offer.team).team_name+"의 제안 · 구단 운영 → 프런트")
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
	for pid: String in league.players.keys():
		var p: PlayerData = league.players[pid] as PlayerData
		if p.injury_days_remaining > 0:
			p.injury_days_remaining -= 1
		if p.is_pitcher():
			p.fatigue = maxf(0.0, p.fatigue - (17.0 + float(p.stamina) * 0.06))
			if p.last_pitched_day < day - 1:
				p.consecutive_pitch_days = 0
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
		RosterRules.place_on_injured_list(p, days)
		var team: TeamData = league.get_team(p.team_id)
		news_log.append("[%s] %s %s 부상 (%d일 이탈%s)" % [
			KboCalendar.format_date(league.season_year, day),
			team.short_name if team != null else "",
			p.display_name,
			days,
			" - 장기 부상" if days >= GameConfig.INJURY_TEMP_FOREIGN_MIN_WEEKS * 7 else "",
		])
