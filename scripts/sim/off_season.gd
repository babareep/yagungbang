class_name OffSeason
extends RefCounted
## 비시즌: 시즌 결산(고과) → 연봉 협상·조정 또는 FA 시장 → 개인 훈련·캠프.
## 저장: progress["winter"] = {war, fair, titles, last, tries, final, week, grade, news, abroad}
## progress["fa_deal"] = {option, goal}: FA 계약의 성적 옵션

const MIN_SALARY := 30_000_000
const MAX_SALARY := 3_000_000_000
const TRIES := 2            # 연봉 협상에서 더 부를 수 있는 횟수
const ASKS: Array[float] = [1.1, 1.25, 1.45]
const ARBITRATION_YEARS := 3 # 연봉 조정은 3년차부터
const WEEKS := 4            # FA 시장이 열려 있는 기간
const FA_PREMIUM := 2.2     # FA는 한 해 몸값의 이만큼을 해마다 받는다
const ABROAD_PRICE := 30_000_000
const ABROAD_GAIN := 40.0


static func winter(st: CareerState) -> Dictionary:
	return st.progress.get("winter", {})


static func _round(v: float, unit: int = 1_000_000) -> int:
	return roundi(v / unit) * unit


# ---------------------------------------------------------------- 고과

## 올 시즌 WAR. 구원 투수는 세이브와 홀드도 값으로 친다
static func season_war(st: CareerState) -> float:
	var ctx := SabermetricsEngine.build_context(st.league)
	var p := st.player
	if p.is_pitcher():
		var line := st.league.get_pitching_line(p.player_id)
		return float(SabermetricsEngine.pitcher_metrics(line, ctx).war) + (line.sv + line.hld) / 25.0
	return float(SabermetricsEngine.batter_metrics(st.league.get_batting_line(p.player_id), p, ctx).war)


static func titles_this_year(st: CareerState) -> Array[String]:
	var out: Array[String] = []
	for row: String in st.progress.get("titles", []):
		if row.begins_with(str(st.league.season_year) + " "):
			out.append(row.get_slice(" ", 1))
	return out


## 성적으로 매긴 다음 시즌 몸값. WAR 1 약 7천만, 3 약 1.8억, 5 약 3.7억, 8 약 7.9억에 연차와 수상을 더한다
static func fair_salary(war: float, years_pro: int, titles: Array[String]) -> int:
	var w := maxf(0.0, war)
	var worth := 35e6 + 22e6 * w + 9e6 * w * w
	worth *= 1.0 + 0.12 * clampi(years_pro - 1, 0, 7)
	var prize := 0.0
	for title: String in titles:
		prize += {"MVP": 0.5, "골든글러브": 0.2, "신인왕": 0.2}.get(title, 0.1)
	return clampi(_round(worth * (1.0 + minf(prize, 1.0))), MIN_SALARY, MAX_SALARY)


## 구단 첫 제시액. 잘하면 몸값의 85%까지 한 번에 올리고, 못해도 한 해에 25%까지만 깎는다
static func first_offer(salary: int, fair: int, relation: int, value: float) -> int:
	var worth := fair * value * (1.0 + (relation - 50) * 0.001)
	var next := salary + (worth - salary) * (0.85 if worth > salary else 0.4)
	return clampi(_round(maxf(next, salary * 0.75)), MIN_SALARY, MAX_SALARY)


static func grade_text(war: float) -> String:
	for row: Array in [[6.0, "S"], [4.0, "A"], [2.0, "B"], [0.5, "C"]]:
		if war >= row[0]:
			return row[1]
	return "D"


## 시즌이 끝났을 때 한 번: 고과를 매기고 제시액을 정한다
static func open(st: CareerState) -> void:
	var p := st.player
	var war := season_war(st)
	var titles := titles_this_year(st)
	var fair := fair_salary(war, p.years_pro, titles)
	st.progress["winter"] = {"war": war, "fair": fair, "titles": titles, "last": p.annual_salary_krw, "tries": 0, "week": 1, "news": []}
	st.pending_salary_offer_krw = first_offer(p.annual_salary_krw, fair, st.club_relation, st.fa_value_mult * (Legends.STAR_PAY if Legends.is_star(st) else 1.0))
	var deal: Dictionary = st.progress.get("fa_deal", {})
	if not deal.is_empty() and p.fa_end_year >= st.league.season_year and war >= float(deal.goal):
		st.personal_cash_krw += int(deal.option)
		st.add_log("[FA 옵션] WAR %.1f 달성 · +%s" % [war, UiThemeHelper.format_krw_eok(int(deal.option))])


# ---------------------------------------------------------------- 연봉 협상과 조정

## 한 해 계약을 협상할 수 있는 때인가 (보장 계약 중이거나 이미 끝난 협상이면 아니다)
static func can_ask(st: CareerState) -> bool:
	var w := winter(st)
	return st.stage == CareerState.Stage.OFFSEASON and not st.retired and not w.is_empty() and st.player.fa_end_year <= st.league.season_year \
		and not w.get("final", false) and int(w.tries) < TRIES


static func ask_amount(st: CareerState, rate: float) -> int:
	return mini(MAX_SALARY, _round(st.pending_salary_offer_krw * rate))


## 구단이 받아들일 확률. 성적으로 매긴 몸값보다 많이 부를수록 낮다
static func ask_odds(st: CareerState, rate: float) -> int:
	var over := float(ask_amount(st, rate)) / maxf(1.0, float(winter(st).get("fair", 1)) * st.fa_value_mult)
	return clampi(roundi(70.0 - (over - 1.0) * 140.0 + (st.club_relation - 50) * 0.3), 3, 90)


static func ask(st: CareerState, rate: float, rng: RandomNumberGenerator) -> bool:
	if not can_ask(st):
		return false
	var w := winter(st)
	var amount := ask_amount(st, rate)
	var yes := rng.randi_range(1, 100) <= ask_odds(st, rate)
	w.tries = int(w.tries) + 1
	if yes:
		st.pending_salary_offer_krw = amount
		w.final = true
	else:
		st.club_relation = maxi(0, st.club_relation - 2)
	st.add_log("[연봉 협상] %s 요구 · %s" % [UiThemeHelper.format_krw_eok(amount), "구단 수락" if yes else "구단 거절"])
	return yes


## 협상이 결렬된 뒤 KBO에 조정을 신청할 수 있는가
static func can_arbitrate(st: CareerState) -> bool:
	var w := winter(st)
	return st.stage == CareerState.Stage.OFFSEASON and not st.retired and not w.is_empty() and st.player.fa_end_year <= st.league.season_year \
		and not w.get("final", false) and int(w.tries) >= TRIES and st.player.years_pro >= ARBITRATION_YEARS


static func arbitration_claim(st: CareerState) -> int:
	return maxi(_round(float(winter(st).fair) * st.fa_value_mult * 1.1), _round(st.pending_salary_offer_krw * 1.1))


## 조정위원회는 두 금액 중 성적 몸값에 가까운 쪽으로 기운다
static func arbitration_odds(st: CareerState) -> int:
	var fair := float(winter(st).fair) * st.fa_value_mult
	var club := absf(fair - st.pending_salary_offer_krw)
	var me := absf(arbitration_claim(st) - fair)
	return clampi(roundi(club / maxf(1.0, club + me) * 70.0), 10, 60)


static func arbitrate(st: CareerState, rng: RandomNumberGenerator) -> bool:
	if not can_arbitrate(st):
		return false
	var w := winter(st)
	var claim := arbitration_claim(st)
	var won := rng.randi_range(1, 100) <= arbitration_odds(st)
	if won:
		st.pending_salary_offer_krw = claim
	w.final = true
	st.club_relation = maxi(0, st.club_relation - 10)
	st.add_log("[연봉 조정] %s 신청 · %s" % [UiThemeHelper.format_krw_eok(claim), "선수 승리" if won else "구단 승리"])
	return won


# ---------------------------------------------------------------- FA 시장

## A·B·C 등급. 등급이 높으면 데려가는 팀이 보상 선수를 내줘야 해서 부르는 팀이 준다
static func fa_grade(st: CareerState) -> String:
	var p := st.player
	if p.age >= 35:
		return "C"
	var above := 0
	for mate: PlayerData in st.league.get_team_players(p.team_id):
		above += int(mate != p and not mate.is_foreign_regular() and mate.annual_salary_krw > p.annual_salary_krw)
	var grade := 0 if above < 3 else (1 if above < 10 else 2)
	if p.fa_end_year > 0: # 두 번째 FA부터는 한 단계 낮다
		grade = mini(2, grade + 1)
	return ["A", "B", "C"][grade]


static func _years(age: int, rng: RandomNumberGenerator) -> int:
	if age >= 36:
		return rng.randi_range(1, 2)
	if age >= 33:
		return rng.randi_range(2, 3)
	return 4 if rng.randf() < 0.75 else (3 if age >= 31 else 6)


## 이 팀에서 내 자리에 나와 비슷하거나 더 나은 1군 선수 수
static func depth(st: CareerState, team_id: String) -> int:
	var p := st.player
	var n := 0
	for peer: PlayerData in st.league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM):
		if peer == p or peer.position != p.position or (p.is_pitcher() and peer.pitcher_role != p.pitcher_role):
			continue
		n += int(peer.overall() >= p.overall())
	return n


static func _make_offer(st: CareerState, t: TeamData, rng: RandomNumberGenerator) -> Dictionary:
	var p := st.player
	var years := _years(p.age, rng)
	var worth := maxf(float(winter(st).fair), p.annual_salary_krw * 0.8) * FA_PREMIUM * st.fa_value_mult
	worth *= clampf(1.0 - (p.age - 31) * 0.06, 0.5, 1.0) # 나이가 많으면 덜 준다
	worth *= rng.randf_range(0.82, 1.18) * clampf(1.12 - depth(st, t.team_id) * 0.05, 0.9, 1.12)
	if t.team_id == p.team_id and Legends.is_star(st):
		worth *= Legends.STAR_PAY
	if years == 6:
		worth *= 0.92 # 길게 묶는 대신 한 해 몫은 조금 적다
	var total := maxi(600_000_000 if years >= 4 else 150_000_000 * years, _round(worth * years, 100_000_000))
	return {"team_id": t.team_id, "team_name": t.team_name, "is_origin": t.team_id == p.team_id, "years": years,
		"total_4yr_krw": total, "bonus": _round(total * rng.randf_range(0.2, 0.45), 100_000_000), "option": _round(total * rng.randf_range(0.02, 0.06) / 1.0, 10_000_000),
		"goal": snappedf(clampf(float(winter(st).war) * 0.8, 1.0, 5.0), 0.5)}


static func open_market(st: CareerState, rng: RandomNumberGenerator) -> void:
	st.pending_fa_offers.clear()
	var w := winter(st)
	w.grade = fa_grade(st)
	for t: TeamData in st.league.teams:
		if t.team_id == st.player.team_id or rng.randf() < _interest(st, t.team_id):
			st.pending_fa_offers.append(_make_offer(st, t, rng))
	st.add_log("[FA] %s등급 · %d개 구단 제안" % [w.grade, st.pending_fa_offers.size()])


static func _interest(st: CareerState, team_id: String) -> float:
	var w := winter(st)
	return clampf(0.32 + float(w.war) * 0.05 - depth(st, team_id) * 0.08 - {"A": 0.12, "B": 0.05}.get(w.get("grade", "C"), 0.0), 0.05, 0.75)


## FA 시장에서 한 주를 기다린다. 값이 오르기도 하고 떠나는 팀도 있다. 마지막 주에는 더 기다릴 수 없다
static func wait_week(st: CareerState, rng: RandomNumberGenerator) -> bool:
	var w := winter(st)
	if st.stage != CareerState.Stage.OFFSEASON or st.pending_fa_offers.is_empty() or int(w.get("week", WEEKS)) >= WEEKS:
		return false
	w.week = int(w.week) + 1
	var news: Array[String] = []
	var kept: Array[Dictionary] = []
	for offer: Dictionary in st.pending_fa_offers:
		var roll := rng.randf()
		if not offer.is_origin and roll < 0.18:
			news.append("%s 철수" % offer.team_name)
			continue
		if roll > 0.60 and not offer.has("negotiated"):
			var old := int(offer.total_4yr_krw)
			offer.total_4yr_krw = _round(old * rng.randf_range(1.04, 1.13), 100_000_000)
			if int(offer.total_4yr_krw) > old:
				news.append("%s 인상 +%s" % [offer.team_name, UiThemeHelper.format_krw_eok(int(offer.total_4yr_krw) - old)])
		elif roll > 0.45 and int(w.week) >= 3 and not offer.has("negotiated"): # 끌수록 급한 쪽은 나다
			offer.total_4yr_krw = maxi(150_000_000, _round(int(offer.total_4yr_krw) * 0.93, 100_000_000))
			news.append("%s 조건 낮춤" % offer.team_name)
		kept.append(offer)
	var here := kept.map(func(o: Dictionary) -> String: return o.team_id)
	for t: TeamData in st.league.teams:
		if t.team_id not in here and t.team_name + " 철수" not in news and rng.randf() < _interest(st, t.team_id) * 0.35:
			kept.append(_make_offer(st, t, rng))
			news.append("%s 새로 참가" % t.team_name)
	st.pending_fa_offers.assign(kept)
	w.news = news if not news.is_empty() else ["조용한 한 주였습니다"]
	return true


static func years_of(offer: Dictionary) -> int:
	return maxi(1, int(offer.get("years", 4))) # 예전 저장의 제안은 모두 4년이다


## 계약금을 뺀 해마다의 연봉
static func yearly(offer: Dictionary) -> int:
	return (int(offer.total_4yr_krw) - int(offer.get("bonus", 0))) / years_of(offer)


# ---------------------------------------------------------------- 스토브리그 소식과 겨울 훈련

## 다른 선수들의 FA 이적. 데려간 팀은 같은 자리의 선수를 보상으로 내준다 (두 팀의 인원이 그대로 맞는다)
static func stove_league(st: CareerState, rng: RandomNumberGenerator) -> Array[String]:
	var lg := st.league
	var news: Array[String] = []
	var loyal := {} # 프랜차이즈 스타는 팀을 떠나지 않는다
	for t: TeamData in lg.teams:
		for row: Dictionary in Legends.stars(st, t.team_id):
			loyal[row.id] = true
	var stars: Array[PlayerData] = []
	for p: PlayerData in lg.players.values():
		if p != st.player and not loyal.has(p.player_id) and p.team_id != "" and p.foreign_category == PlayerData.ForeignCategory.DOMESTIC and p.years_pro >= 8 and p.age <= 36 and p.fa_end_year <= lg.season_year \
				and p.roster_status == PlayerData.RosterStatus.FIRST_TEAM and p.overall() >= 65.0:
			stars.append(p)
	for i: int in mini(3, stars.size()):
		var star: PlayerData = stars.pop_at(rng.randi_range(0, stars.size() - 1))
		var from := lg.get_team(star.team_id)
		var to: TeamData = lg.teams[rng.randi_range(0, lg.teams.size() - 1)]
		if to == from:
			continue
		var swap: PlayerData = null
		for q: PlayerData in lg.get_team_players(to.team_id, PlayerData.RosterStatus.FIRST_TEAM):
			if q != st.player and not loyal.has(q.player_id) and q.foreign_category == PlayerData.ForeignCategory.DOMESTIC and q.position == star.position and q.pitcher_role == star.pitcher_role \
					and q.overall() < star.overall() and (swap == null or q.overall() > swap.overall()):
				swap = q
		if swap == null:
			continue
		stars.erase(swap)
		star.fa_end_year = lg.season_year + 4 # 다음 FA는 4년 뒤
		lg.transfer_player(star, to.team_id)
		lg.transfer_player(swap, from.team_id)
		news.append("%s  %s → %s  (보상 %s)" % [star.display_name, from.short_name, to.short_name, swap.display_name])
	for row: String in news:
		st.add_log("[FA 이적] " + row)
	return news


static func can_go_abroad(st: CareerState) -> bool:
	return st.stage == CareerState.Stage.OFFSEASON and not st.retired and not winter(st).is_empty() and not winter(st).get("abroad", false) and st.personal_cash_krw >= ABROAD_PRICE


static func offer_text(offer: Dictionary) -> String:
	var text := "%d년 총액 %s  ·  계약금 %s  ·  연봉 %s" % [years_of(offer), UiThemeHelper.format_krw_eok(int(offer.total_4yr_krw)), UiThemeHelper.format_krw_eok(int(offer.get("bonus", 0))), UiThemeHelper.format_krw_eok(yearly(offer))]
	if int(offer.get("option", 0)) > 0:
		text += "  ·  옵션 %s (WAR %.1f)" % [UiThemeHelper.format_krw_eok(int(offer.option)), float(offer.goal)]
	return text
