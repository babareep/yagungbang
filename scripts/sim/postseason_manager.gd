class_name PostseasonManager
extends RefCounted
## KBO 포스트시즌 토너먼트(WC → 준PO → PO → 한국시리즈) + 시상식(MVP/신인왕/골든글러브) + 다년차 시즌 이월 엔진.

enum RoundStage {
	NONE,
	WILD_CARD,
	SEMI_PO,
	PLAYOFF,
	KOREAN_SERIES,
	FINISHED,
}

var stage: RoundStage = RoundStage.NONE
var champion_team_id: String = ""
var champion_team_name: String = ""
var series_logs: Array[String] = []
var series_history: Array[Dictionary] = []
var awards_summary: Dictionary = {}

# 현재 진행 중인 시리즈 상태
var higher_seed_id: String = ""
var lower_seed_id: String = ""
var higher_wins: int = 0
var lower_wins: int = 0
var wins_needed: int = 2
var max_games: int = 2
var games_played_in_series: int = 0
var _seeds: Array[String] = [] # 1위 ~ 5위 team_id
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


## 정규시즌 종료 후 포스트시즌 브래킷 초기화 및 개인 타이틀/골든글러브 산출
func start_postseason(league: LeagueState) -> Dictionary:
	awards_summary = compute_season_awards(league)
	var standings: Array[Dictionary] = league.get_standings()
	_seeds.clear()
	for i: int in range(mini(5, standings.size())):
		_seeds.append(String(standings[i]["team_id"]))

	series_logs.clear()
	series_history.clear()
	champion_team_id = ""
	champion_team_name = ""

	if _seeds.size() < 5:
		stage = RoundStage.FINISHED
		return {"ok": false, "reason": "포스트시즌 진출 5개 팀이 부족합니다."}

	_setup_series(RoundStage.WILD_CARD, _seeds[3], _seeds[4], 1, 0, 2, 2)
	series_logs.append("=== %d KBO 포스트시즌 개막 ===" % league.season_year)
	series_logs.append("진출 구단: 1위 %s, 2위 %s, 3위 %s, 4위 %s, 5위 %s" % [
		_tname(league, _seeds[0]), _tname(league, _seeds[1]), _tname(league, _seeds[2]),
		_tname(league, _seeds[3]), _tname(league, _seeds[4]),
	])
	series_logs.append("[와일드카드 결정전] 4위 %s (1승 어드밴티지) vs 5위 %s" % [
		_tname(league, higher_seed_id), _tname(league, lower_seed_id),
	])
	return {"ok": true, "awards": awards_summary}


func _tname(league: LeagueState, tid: String) -> String:
	var t: TeamData = league.get_team(tid)
	return t.short_name if t != null else tid


func _setup_series(next_stage: RoundStage, high_id: String, low_id: String, init_high_w: int, init_low_w: int, need_w: int, max_g: int) -> void:
	stage = next_stage
	higher_seed_id = high_id
	lower_seed_id = low_id
	higher_wins = init_high_w
	lower_wins = init_low_w
	wins_needed = need_w
	max_games = max_g
	games_played_in_series = 0


func stage_title() -> String:
	match stage:
		RoundStage.WILD_CARD:
			return "와일드카드 결정전 (2선승, 4위 1승 어드밴티지)"
		RoundStage.SEMI_PO:
			return "준플레이오프 (5전 3선승제)"
		RoundStage.PLAYOFF:
			return "플레이오프 (5전 3선승제)"
		RoundStage.KOREAN_SERIES:
			return "한국시리즈 (7전 4선승제)"
		RoundStage.FINISHED:
			return "한국시리즈 종료 — 우승: %s" % champion_team_name
		_:
			return "정규시즌 진행 중"


## 포스트시즌 1경기 진행 (8/15 이후 계약 외국인 자동 제외 엔트리 적용)
func play_next_game(league: LeagueState, result := {}) -> Dictionary:
	if stage == RoundStage.NONE or stage == RoundStage.FINISHED:
		return {"ok": false, "reason": "진행 중인 포스트시즌 시리즈가 없습니다."}

	# 정규시즌 성적/기록 오염을 방지하기 위해 전력 기반 + 포스트시즌 적격 로스터(8/15 마감)로 경기 산출
	var h_roster: Array[PlayerData] = RosterRules.get_active_roster(league, higher_seed_id, true)
	var l_roster: Array[PlayerData] = RosterRules.get_active_roster(league, lower_seed_id, true)

	var h_ovr: float = _team_postseason_strength(h_roster)
	var l_ovr: float = _team_postseason_strength(l_roster)

	# 홈 어드밴티지: WC/준PO/PO/KS 홈팀 결정
	var home_is_high: bool = (games_played_in_series in [0, 1, 4, 6])
	var h_bonus: float = 1.2 if home_is_high else -1.2
	var h_score_mean: float = clampf(4.3 + (h_ovr - l_ovr + h_bonus) * 0.14, 2.0, 7.5)
	var l_score_mean: float = clampf(4.3 + (l_ovr - h_ovr - h_bonus) * 0.14, 2.0, 7.5)

	var hr_runs: int = _poisson_runs(h_score_mean)
	var lr_runs: int = _poisson_runs(l_score_mean)
	if not result.is_empty():
		hr_runs = result.home_runs if result.home==higher_seed_id else result.away_runs
		lr_runs = result.away_runs if result.home==higher_seed_id else result.home_runs
		if hr_runs==lr_runs and stage!=RoundStage.WILD_CARD:
			series_logs.append("무승부 · 재경기")
			return {"ok":true,"finished":false,"line":"무승부 · 재경기"}
	# 와일드카드 무승부는 4위(higher) 진출 처리; 기타 시리즈는 연장 끝내기 결정
	if stage != RoundStage.WILD_CARD and hr_runs == lr_runs:
		if _rng.randf() < (0.54 if home_is_high else 0.46):
			hr_runs += 1
		else:
			lr_runs += 1

	games_played_in_series += 1
	var winner_id: String = ""
	if stage == RoundStage.WILD_CARD and hr_runs == lr_runs:
		higher_wins += 1
		winner_id = higher_seed_id
	elif hr_runs > lr_runs:
		higher_wins += 1
		winner_id = higher_seed_id
	else:
		lower_wins += 1
		winner_id = lower_seed_id

	var game_line: String = "[%s %d차전] %s %d : %d %s (시리즈 %d-%d)" % [
		stage_title().split(" ")[0],
		games_played_in_series,
		_tname(league, higher_seed_id), hr_runs, lr_runs, _tname(league, lower_seed_id),
		higher_wins, lower_wins,
	]
	series_logs.append(game_line)

	# 시리즈 종료 및 다음 라운드 진출 판정
	var series_winner: String = ""
	if higher_wins >= wins_needed:
		series_winner = higher_seed_id
	elif lower_wins >= wins_needed:
		series_winner = lower_seed_id
	elif stage == RoundStage.WILD_CARD and games_played_in_series >= max_games:
		series_winner = higher_seed_id

	if not series_winner.is_empty():
		var win_name: String = _tname(league, series_winner)
		series_history.append({
			"stage": stage_title(),
			"higher": higher_seed_id,
			"lower": lower_seed_id,
			"score": "%d-%d" % [higher_wins, lower_wins],
			"winner": series_winner,
		})
		series_logs.append("▶ %s 승리 및 다음 라운드 진출!" % win_name)

		match stage:
			RoundStage.WILD_CARD:
				_setup_series(RoundStage.SEMI_PO, _seeds[2], series_winner, 0, 0, 3, 5)
				series_logs.append("[준플레이오프] 3위 %s vs %s" % [_tname(league, _seeds[2]), win_name])
			RoundStage.SEMI_PO:
				_setup_series(RoundStage.PLAYOFF, _seeds[1], series_winner, 0, 0, 3, 5)
				series_logs.append("[플레이오프] 2위 %s vs %s" % [_tname(league, _seeds[1]), win_name])
			RoundStage.PLAYOFF:
				_setup_series(RoundStage.KOREAN_SERIES, _seeds[0], series_winner, 0, 0, 4, 7)
				series_logs.append("[한국시리즈] 1위 %s vs %s" % [_tname(league, _seeds[0]), win_name])
			RoundStage.KOREAN_SERIES:
				stage = RoundStage.FINISHED
				champion_team_id = series_winner
				var ct: TeamData = league.get_team(series_winner)
				champion_team_name = ct.team_name if ct != null else series_winner
				if ct != null:
					ct.public_opinion += 15
					ct.cash_krw += 1_500_000_000
				series_logs.append("★★★ %d KBO 한국시리즈 우승: %s!! (우승 상금 15억원) ★★★" % [league.season_year, champion_team_name])

	return {"ok": true, "line": game_line, "finished": stage == RoundStage.FINISHED, "champion_id": champion_team_id}


func simulate_all_remaining(league: LeagueState) -> Dictionary:
	var guard: int = 0
	while stage != RoundStage.NONE and stage != RoundStage.FINISHED and guard < 35:
		guard += 1
		play_next_game(league)
	return {"champion_id": champion_team_id, "champion_name": champion_team_name}


func _team_postseason_strength(roster: Array[PlayerData]) -> float:
	if roster.is_empty():
		return 55.0
	var sum: float = 0.0
	for p: PlayerData in roster:
		sum += p.overall() + (float(p.clutch) - 60.0) * 0.12 + (float(p.morale) - 50.0) * 0.08
	return sum / float(roster.size())


func _poisson_runs(mean_val: float) -> int:
	var l: float = exp(-mean_val)
	var k: int = 0
	var p: float = 1.0
	while p > l and k < 18:
		k += 1
		p *= maxf(_rng.randf(), 0.0001)
	return maxi(0, k - 1)


# =====================================================================
# 정규시즌 시상식 (MVP / 신인왕 / 골든글러브 10개 부문)
# =====================================================================

static func compute_season_awards(league: LeagueState) -> Dictionary:
	var ctx: Dictionary = SabermetricsEngine.build_context(league)
	var bats: Array[Dictionary] = SabermetricsEngine.batting_leaderboard(league, ctx, false)
	var pits: Array[Dictionary] = SabermetricsEngine.pitching_leaderboard(league, ctx, false)

	var combined: Array[Dictionary] = []
	for b: Dictionary in bats:
		combined.append(b)
	for p: Dictionary in pits:
		combined.append(p)
	combined.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["war"]) > float(b["war"]))

	var mvp: Dictionary = combined[0] if not combined.is_empty() else {}
	var rookie: Dictionary = {}
	for row: Dictionary in combined:
		var pl: PlayerData = league.get_player(String(row["player_id"]))
		if pl != null and pl.years_pro <= 2 and pl.foreign_category == PlayerData.ForeignCategory.DOMESTIC:
			rookie = row
			break

	var gg: Dictionary = {}
	pits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["war"]) > float(b["war"]))
	if not pits.is_empty():
		gg["P"] = pits[0]
	for pos: String in ["C", "1B", "2B", "3B", "SS", "LF", "CF", "RF", "DH"]:
		var best: Dictionary = {}
		var best_war: float = -999.0
		for br: Dictionary in bats:
			if String(br.get("pos", "")) == pos and float(br["war"]) > best_war:
				best_war = float(br["war"])
				best = br
		if not best.is_empty():
			gg[pos] = best

	return {
		"mvp": mvp,
		"rookie": rookie,
		"golden_gloves": gg,
	}


# =====================================================================
# 다년차 시즌 이월 (통산 기록 누적 + 에이징 커브 + 은퇴 + 외국인 재계약 + 새 시즌 개막)
# =====================================================================

## keep_id: 커리어의 내 선수. 나이·노화·은퇴는 CareerState가 따로 정하므로 여기서는 피로·부상만 푼다.
func advance_to_next_season(league: LeagueState, rng_seed: int = 0, keep_id: String = "") -> Dictionary:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	if rng_seed != 0:
		r.seed = rng_seed
	else:
		r.randomize()

	league.roll_season_into_career()
	var retired_count: int = 0
	var aged_up_count: int = 0
	var gen: RosterGenerator = RosterGenerator.new()
	gen._rng.seed = r.randi() + 11
	gen._names = KboNameGenerator.new(gen._rng)

	for pid: String in league.players.keys():
		var p: PlayerData = league.players[pid] as PlayerData
		if p.roster_status == PlayerData.RosterStatus.RETIRED:
			continue
		if p.player_id == keep_id:
			p.fatigue = 0.0
			p.injury_days_remaining = 0
			p.consecutive_pitch_days = 0
			p.demoted_day_index = -999
			continue
		p.age += 1
		p.years_pro += 1
		p.fa_years_accrued += 1
		p.fatigue = 0.0
		p.injury_days_remaining = 0
		p.demoted_day_index = -999
		p.consecutive_pitch_days = 0
		p.morale = 55
		aged_up_count += 1

		# 에이징 커브
		if p.age <= p.peak_age:
			var room: int = maxi(0, p.potential - int(round(p.overall())))
			if room > 0:
				var gain := clampi(int(room / 5.0 * PlayerTalent.development(p)), 1, mini(3, room))
				if p.is_pitcher():
					p.stuff = mini(99, p.stuff + gain)
					p.movement = mini(99, p.movement + gain)
					p.control = mini(99, p.control + (1 if r.randf() < 0.7 else 0))
				else:
					p.contact = mini(99, p.contact + gain)
					p.power = mini(99, p.power + (1 if r.randf() < 0.7 else 0))
		elif p.age >= 32:
			var drop: int = 1 if p.age < 35 else 2
			if p.is_pitcher():
				p.velocity = maxi(25, p.velocity - drop)
				p.stamina = maxi(30, p.stamina - drop)
			else:
				p.speed = maxi(20, p.speed - drop)
				p.contact = maxi(30, p.contact - (1 if r.randf() < 0.6 else 0))

		# 은퇴 판정
		if p.age >= 39 or (p.age >= 36 and p.overall() < 52.0):
			if league.gm_strategy.get("closed",0)==league.season_year and p.team_id!="":
				var bat: BattingLine=league.career_batting.get(pid)
				var arm: PitchingLine=league.career_pitching.get(pid)
				if (bat and (bat.h>=2000 or bat.hr>=350)) or (arm and (arm.w>=150 or arm.sv>=250)):
					var numbers: Dictionary=league.gm_strategy.get("numbers",{})
					var reserved: Array=numbers.get(p.team_id,[])
					reserved.append(p.jersey_number())
					numbers[p.team_id]=reserved
					league.gm_strategy.numbers=numbers
					league.gm_strategy.history[0].lines.append("★ 명예의 전당 · 영구결번   %s #%d %s"%[league.get_team(p.team_id).team_name,p.jersey_number(),p.display_name])
					for mate in league.get_team_players(p.team_id):
						if mate!=p: league.check_number(mate)
			p.roster_status = PlayerData.RosterStatus.RETIRED
			league.transfer_player(p, "")
			retired_count += 1
			continue

		# 외국인/아시아쿼터 재계약 연차 및 계약금 갱신
		if p.foreign_category == PlayerData.ForeignCategory.FOREIGN_INJURY_TEMP:
			p.roster_status = PlayerData.RosterStatus.FREE_AGENT
			league.transfer_player(p, "")
		elif p.foreign_category == PlayerData.ForeignCategory.ASIAN_QUOTA:
			p.foreign_renewal_year += 1
			var cap_aq: int = GameConfig.ASIAN_QUOTA_NEW_CAP_USD + (p.foreign_renewal_year - 1) * GameConfig.ASIAN_QUOTA_RENEW_STEP_USD
			p.foreign_contract_usd = mini(cap_aq, p.foreign_contract_usd + GameConfig.ASIAN_QUOTA_RENEW_STEP_USD)
			p.annual_salary_krw = p.foreign_contract_usd * 1350
			p.foreign_signed_month = 1
			p.foreign_signed_day = 15
		elif p.foreign_category == PlayerData.ForeignCategory.FOREIGN_REGULAR:
			p.foreign_renewal_year += 1
			p.foreign_signed_month = 1
			p.foreign_signed_day = 15

	# 구단별 시즌 초기화 + 은퇴 공백 2군 신인 보충
	for t: TeamData in league.teams:
		t.wins = 0
		t.losses = 0
		t.draws = 0
		t.streak = 0
		t.foreign_replacements_used = 0
		t.asian_quota_replacements_used = 0
		t.ticket_income_season_krw = 0
		t.cash_krw += t.sponsor_income_krw
		league.team_runs_scored[t.team_id] = 0
		league.team_runs_allowed[t.team_id] = 0
		league.rotation_index[t.team_id] = 0
		ForeignPlayerManager._trim_first_team_to_limit(league, t.team_id, true) # 9월에 늘린 자리를 되돌린다
		RosterRules.ai_maintain_roster(league, t.team_id, 0)
		var depth: Dictionary={}
		var roster:=league.get_team_players(t.team_id)
		for player in roster:
			depth[player.position]=int(depth.get(player.position,0))+1
		var size_now:=roster.size()
		while size_now<49 or int(depth.get("P",0))<23 or size_now-int(depth.get("P",0))<23 or int(depth.get("C",0))<3:
			var position:="C"
			var arms:=int(depth.get("P",0))
			if int(depth.get("C",0))>=3:
				if arms<23 or (size_now<49 and arms*2<size_now):
					position="P"
				else:
					for pos in ["SS","2B","CF","3B","1B","LF","RF"]:
						if depth.get(pos,0)<depth.get(position,0): position=pos
			var rp:=gen.create_pitcher("SP" if arms%3==0 else "RP",48,7,19) if position=="P" else gen.create_batter(position,47,6,19)
			rp.player_id="Y%d_%s_%d"%[league.season_year+1,t.team_id,size_now]
			rp.team_id=t.team_id
			rp.roster_status=PlayerData.RosterStatus.SECOND_TEAM
			league.add_player(rp)
			depth[position]=int(depth.get(position,0))+1
			size_now+=1

	league.season_year += 1
	league.current_day = 0
	league.season_batting.clear()
	league.season_pitching.clear()
	league.game_logs.clear()
	SeasonScheduler.build_schedule(league)

	stage = RoundStage.NONE
	champion_team_id = ""
	champion_team_name = ""
	series_logs.clear()
	series_history.clear()
	awards_summary.clear()

	return {
		"ok": true,
		"next_year": league.season_year,
		"aged": aged_up_count,
		"retired": retired_count,
	}
