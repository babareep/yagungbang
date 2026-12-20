class_name FuturesAndFinanceManager
extends RefCounted

const ClubOps = preload("res://scripts/sim/gm_operations.gd")
## 2군(퓨처스리그) 유망주 자동 육성, 선수 웨이버 방출/자유계약 영입, 구단 재정 관리 엔진.

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


# =====================================================================
# 2군(퓨처스리그) 자동 육성 시뮬레이션
# =====================================================================

## 주간(7일마다) 2군 선수 자동 출장 기록 누적 및 잠재력/워크에식 기반 성장 처리
func simulate_futures_week(league: LeagueState, day: int) -> Array[String]:
	var growth_logs: Array[String] = []
	var plans: Dictionary=league.gm_strategy.get("focus",{})
	for id in plans.keys():
		var prospect:=league.get_player(id)
		if not prospect or prospect.team_id!=league.user_team_id or prospect.roster_status!=PlayerData.RosterStatus.SECOND_TEAM:
			plans.erase(id)
		elif day%28==0:
			growth_logs.append("2군 육성 · %s %d경기 종합 %d / 잠재력 %d"%[prospect.display_name,prospect.futures_games,prospect.overall(),prospect.potential])
	for pid: String in league.players.keys():
		var p: PlayerData = league.players[pid] as PlayerData
		if p.roster_status != PlayerData.RosterStatus.SECOND_TEAM or p.is_injured() or p.team_id.is_empty():
			continue

		var games_added: int = _rng.randi_range(3, 5)
		p.futures_games += games_added
		var ovr: float = p.overall()
		var room: float = maxf(0.0, float(p.potential) - ovr)
		if room <= 0.5:
			continue

		var age_factor: float = (1.25 if p.age <= 22 else (1.0 if p.age <= p.peak_age else 0.25)) * PlayerTalent.development(p)
		var work_factor: float = lerpf(0.65, 1.45, float(p.work_ethic) / 100.0)
		var exp_gain: float = float(games_added) * age_factor * work_factor * clampf(room / 18.0, 0.2, 1.5)
		var focus: Dictionary = league.gm_strategy.get("focus",{}) if p.team_id==league.user_team_id else {}
		if focus.has(pid): exp_gain *= 1.12
		if p.team_id==league.user_team_id: exp_gain *= 1+league.facility("훈련")*0.02
		if p.team_id==league.user_team_id:
			var job:="투수" if p.is_pitcher() else ("수비" if focus.get(pid,"") in ["fielding","LF","RF","1B","2B","3B","SS"] else "타격")
			exp_gain*=1+ClubOps.coach(league,job)*0.025
		p.futures_exp += exp_gain

		if p.futures_exp >= 18.0:
			p.futures_exp -= 18.0
			var key := str(focus.get(pid,""))
			var stat_name := ""
			if key=="pitch" and p.is_pitcher():
				for category in [PitchTypeData.PitchCategory.SLIDER,PitchTypeData.PitchCategory.CHANGEUP,PitchTypeData.PitchCategory.CURVEBALL,PitchTypeData.PitchCategory.SPLITTER]:
					if not p.pitch_repertoire.any(func(x: PitchTypeData)->bool:return x.category==category):
						var pitch := PitchTypeData.create_preset(category,40)
						p.pitch_repertoire.append(pitch)
						stat_name=pitch.display_name+" 습득"
						focus.erase(pid)
						break
			elif key in ["SP","RP"] and p.is_pitcher():
				p.pitcher_role = PlayerData.PitcherRole.STARTER if key=="SP" else PlayerData.PitcherRole.MIDDLE
				stat_name=key+" 전환"
				focus.erase(pid)
			elif key in ["LF","RF","1B","3B","2B","SS"] and not p.is_pitcher():
				p.position=key
				stat_name=key+" 전환"
				focus.erase(pid)
			elif key in ["power","contact","speed","fielding","velocity","control","movement"] and int(p.get(key))<99:
				p.set(key,int(p.get(key))+1)
				stat_name=CareerManager.TRAIN_LABELS.get(key,"수비")
			if stat_name=="": stat_name=_grow_one_stat(p)
			if p.team_id == league.user_team_id:
				growth_logs.append("[%s] 2군 성장: %s (%s +1, 종합 %.1f)" % [
					KboCalendar.format_date(league.season_year, day),
					p.display_name,
					stat_name,
					p.overall(),
				])
	return growth_logs


func _grow_one_stat(p: PlayerData) -> String:
	if p.is_pitcher():
		var roll: float = _rng.randf()
		if roll < 0.20 and p.stuff < 99:
			p.stuff += 1
			return "구위"
		elif roll < 0.32 and p.movement < 99:
			p.movement += 1
			return "변화"
		elif roll < 0.60 and p.control < 99:
			p.control += 1
			return "제구"
		elif roll < 0.85 and p.velocity < 99:
			p.velocity += 1
			return "구속"
		p.composure = mini(99, p.composure + 1)
		return "위기관리"
	var roll2: float = _rng.randf()
	if roll2 < 0.30 and p.contact < 99:
		p.contact += 1
		return "컨택"
	elif roll2 < 0.58 and p.power < 99:
		p.power += 1
		return "파워"
	elif roll2 < 0.78 and p.eye < 99:
		p.eye += 1
		return "선구안"
	elif roll2 < 0.90 and p.fielding < 99:
		p.fielding += 1
		return "수비"
	p.speed = mini(99, p.speed + 1)
	return "주루"


# =====================================================================
# 웨이버 공시(방출) & 자유계약 선수 영입
# =====================================================================

func release_on_waivers(league: LeagueState, p: PlayerData) -> Dictionary:
	if p == null or p.team_id.is_empty():
		return {"ok": false, "reason": "소속 선수가 아닙니다."}
	var old_team_id: String = p.team_id
	# AI 구단 웨이버 클레임 확률 체크 (능력치 58 이상 국내 선수)
	var claimed_team: TeamData = null
	if p.foreign_category == PlayerData.ForeignCategory.DOMESTIC and p.overall() >= 58.0:
		for t: TeamData in league.teams:
			if t.team_id == old_team_id:
				continue
			if _rng.randf() < clampf((p.overall() - 55.0) / 80.0, 0.04, 0.28):
				claimed_team = t
				break

	if claimed_team != null:
		league.transfer_player(p, claimed_team.team_id)
		p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
		return {"ok": true, "claimed": true, "reason": "%s 웨이버 공시 → %s 구단이 클레임 영입했습니다." % [p.display_name, claimed_team.team_name]}

	p.roster_status = PlayerData.RosterStatus.FREE_AGENT
	league.transfer_player(p, "")
	return {"ok": true, "claimed": false, "reason": "%s 방출 완료 (자유계약 선수 풀로 이동)" % p.display_name}


func sign_free_agent_domestic(league: LeagueState, team_id: String, p: PlayerData, salary_krw: int) -> Dictionary:
	var team: TeamData = league.get_team(team_id)
	if team == null or p == null:
		return {"ok": false, "reason": "유효하지 않은 구단 또는 선수입니다."}
	if p.roster_status != PlayerData.RosterStatus.FREE_AGENT:
		return {"ok": false, "reason": "자유계약(FA) 신분이 아닙니다."}
	if salary_krw > team.cash_krw:
		return {"ok": false, "reason": "구단 보유 현금이 부족합니다."}
	p.annual_salary_krw = maxi(salary_krw, 30_000_000)
	p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
	league.transfer_player(p, team_id)
	team.cash_krw -= int(salary_krw / 4) # 계약금 선지급
	recalculate_team_finances(league, team_id)
	return {"ok": true, "reason": "%s 자유계약 영입 완료 (연봉 %d만원, 2군 등록)" % [p.display_name, int(p.annual_salary_krw / 10000)]}


# =====================================================================
# 구단 재정 관리 (홈 티켓 수익, 스폰서, 선수단 총연봉, 외국인 지출, 구단주 예산)
# =====================================================================

static func record_home_game_ticket_revenue(league: LeagueState, home_team_id: String) -> void:
	var team: TeamData = league.get_team(home_team_id)
	if team == null:
		return
	var decided: int = team.wins + team.losses
	var win_pct: float = float(team.wins) / float(decided) if decided > 0 else 0.50
	# 홈 1경기당 약 1.2억 ~ 2.4억 원 티켓 수익 (승률 + v2 팬 여론 연동)
	var base_gate: float = lerpf(120_000_000.0, 240_000_000.0, clampf((win_pct - 0.30) / 0.40, 0.0, 1.0))
	var opinion_mult: float = lerpf(0.75, 1.32, float(team.public_opinion) / 100.0)
	var gate_krw: int = int(round(base_gate * opinion_mult * (1+league.facility("구장")*0.02 if home_team_id==league.user_team_id else 1.0)))
	if not league.auto_manage_user_team and not league.game_logs.is_empty():
		var gate: Dictionary=league.game_logs.back().get("gate",{})
		if not gate.is_empty():
			gate_krw=roundi(gate.count*gate.price*(1+league.facility("구장")*0.02 if home_team_id==league.user_team_id else 1.0))
			var visitors: Dictionary=league.gm_strategy.get("visitors",{})
			var row: Array=visitors.get(home_team_id,[0,0])
			visitors[home_team_id]=[row[0]+gate.count,row[1]+1]
			league.gm_strategy.visitors=visitors
	team.ticket_income_season_krw += gate_krw
	team.cash_krw += gate_krw


static func recalculate_team_finances(league: LeagueState, team_id: String) -> Dictionary:
	var team: TeamData = league.get_team(team_id)
	if team == null:
		return {}
	var domestic_payroll: int = 0
	var foreign_payroll: int = 0
	for p: PlayerData in league.get_team_players(team_id, -1):
		if p.roster_status == PlayerData.RosterStatus.FREE_AGENT or p.roster_status == PlayerData.RosterStatus.RETIRED:
			continue
		if p.foreign_category == PlayerData.ForeignCategory.DOMESTIC:
			domestic_payroll += p.annual_salary_krw
		else:
			foreign_payroll += p.annual_salary_krw
	team.payroll_krw = domestic_payroll + foreign_payroll
	team.foreign_spend_krw = foreign_payroll
	var projected_income: int = team.sponsor_income_krw + team.ticket_income_season_krw
	var budget_remaining: int = team.budget_krw - team.payroll_krw
	return {
		"budget_krw": team.budget_krw,
		"cash_krw": team.cash_krw,
		"sponsor_krw": team.sponsor_income_krw,
		"ticket_krw": team.ticket_income_season_krw,
		"domestic_payroll_krw": domestic_payroll,
		"foreign_payroll_krw": foreign_payroll,
		"total_payroll_krw": team.payroll_krw,
		"budget_remaining_krw": budget_remaining,
		"net_balance_krw": projected_income - team.payroll_krw,
	}
