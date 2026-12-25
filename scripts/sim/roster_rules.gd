class_name RosterRules
extends RefCounted
## KBO 1·2군 엔트리 규정 엔진.
## - 1군 등록 최대 29명 / 경기 출장 27명
## - 1군 말소 선수는 말소일로부터 10일 경과 후 재등록 가능 (부상자 명단 복귀는 예외)
## - 경기 출장 외국인: 일반 외국인 최대 3명 + 아시아쿼터 1명

const TARGET_FIRST_TEAM_PITCHERS: int = 14


## 그날 1군에 등록할 수 있는 인원. 9월에는 늘어난다
static func register_max(league: LeagueState, day: int) -> int:
	return GameConfig.ROSTER_1ST_REGISTER_MAX + (GameConfig.ROSTER_SEPTEMBER_EXTRA if day >= KboCalendar.day_index_of(league.season_year, 9, 1) else 0)


static func first_team_count(league: LeagueState, team_id: String) -> int:
	return league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM).size()


## 말소 후 재등록까지 남은 일수 (0이면 즉시 등록 가능)
static func days_until_eligible(p: PlayerData, day: int) -> int:
	return maxi(0, GameConfig.DEMOTION_COOLDOWN_DAYS - (day - p.demoted_day_index))


static func can_promote(p: PlayerData, day: int) -> bool:
	return p.roster_status == PlayerData.RosterStatus.SECOND_TEAM and not p.is_injured() and days_until_eligible(p, day) == 0


static func demote(p: PlayerData, day: int) -> Dictionary:
	if p.roster_status != PlayerData.RosterStatus.FIRST_TEAM:
		return {"ok": false, "reason": "1군 등록 선수가 아닙니다."}
	p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
	p.demoted_day_index = day
	p.morale -= 10
	return {"ok": true, "reason": "%s 1군 말소 (재등록 가능: %d일 후)" % [p.display_name, GameConfig.DEMOTION_COOLDOWN_DAYS]}


static func promote(league: LeagueState, p: PlayerData, day: int) -> Dictionary:
	if p.roster_status != PlayerData.RosterStatus.SECOND_TEAM:
		return {"ok": false, "reason": "2군 소속 선수가 아닙니다."}
	if p.is_injured():
		return {"ok": false, "reason": "부상 중인 선수는 등록할 수 없습니다."}
	var wait: int = days_until_eligible(p, day)
	if wait > 0:
		return {"ok": false, "reason": "말소 후 10일 미경과 (재등록까지 %d일)" % wait}
	if first_team_count(league, p.team_id) >= register_max(league, day):
		return {"ok": false, "reason": "1군 엔트리 %d명 초과" % register_max(league, day)}
	p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	p.morale += 8
	return {"ok": true, "reason": "%s 1군 콜업" % p.display_name}


## 1:1 동시 스왑 (1군 말소 + 2군 콜업을 원자적으로 처리)
static func swap(league: LeagueState, down: PlayerData, up: PlayerData, day: int) -> Dictionary:
	if down.team_id != up.team_id:
		return {"ok": false, "reason": "같은 구단 선수끼리만 스왑할 수 있습니다."}
	if down.roster_status != PlayerData.RosterStatus.FIRST_TEAM:
		return {"ok": false, "reason": "말소 대상이 1군 선수가 아닙니다."}
	if not can_promote(up, day):
		var wait: int = days_until_eligible(up, day)
		if up.is_injured():
			return {"ok": false, "reason": "콜업 대상이 부상 중입니다."}
		return {"ok": false, "reason": "콜업 대상 재등록 제한 (%d일 남음)" % wait}
	down.roster_status = PlayerData.RosterStatus.SECOND_TEAM
	down.demoted_day_index = day
	down.morale -= 10
	up.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	up.morale += 8
	return {"ok": true, "reason": "스왑 완료: %s ↓ / %s ↑" % [down.display_name, up.display_name]}


## 부상자 명단 등재 (1군 엔트리 29명 계산에서 제외, 복귀 시 10일 제한 없음)
static func place_on_injured_list(p: PlayerData, days: int) -> void:
	p.injury_days_remaining = maxi(p.injury_days_remaining, days)
	if p.roster_status == PlayerData.RosterStatus.FIRST_TEAM:
		p.roster_status = PlayerData.RosterStatus.INJURED_LIST


## 경기 출장 가능 27인 엔트리 산출 (외국인 출장 제한 + 포스트시즌 8/15 마감 적용)
static func get_active_roster(league: LeagueState, team_id: String, is_postseason: bool = false, starter: PlayerData = null) -> Array[PlayerData]:
	var first: Array[PlayerData] = []
	var regular_foreign: int = 0
	var asian: int = 0
	for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM):
		if p.is_injured():
			continue
		if is_postseason and not p.is_postseason_eligible():
			continue
		if p.is_foreign_regular():
			if regular_foreign >= GameConfig.FOREIGN_MAX_TOTAL:
				continue
			regular_foreign += 1
		elif p.is_asian_quota():
			if asian >= GameConfig.ASIAN_QUOTA_MAX:
				continue
			asian += 1
		first.append(p)
	var excess: int = first.size() - GameConfig.ROSTER_1ST_ACTIVE_MAX
	if excess <= 0:
		return first
	# 직전 등판으로 피로한 선발투수(피로도 > 15)를 우선 출장 제외 (KBO 통상 운용)
	var tired_sp: Array[PlayerData] = []
	for p: PlayerData in first:
		if p != starter and p.pitcher_role == PlayerData.PitcherRole.STARTER and p.fatigue > 15.0:
			tired_sp.append(p)
	tired_sp.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.fatigue > b.fatigue)
	for p: PlayerData in tired_sp:
		if excess <= 0:
			break
		first.erase(p)
		excess -= 1
	if excess > 0:
		# 피로한 선발이 부족할 경우 국내 하위 종합 선수부터 출장 제외 (외국인 3+1 출장 보장)
		first.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
			if a == starter or b == starter:
				return a == starter and b != starter
			var a_for: bool = a.is_foreign_regular() or a.is_asian_quota()
			var b_for: bool = b.is_foreign_regular() or b.is_asian_quota()
			if a_for != b_for:
				return a_for
			return a.overall() > b.overall()
		)
		first.resize(GameConfig.ROSTER_1ST_ACTIVE_MAX)
	return first


## AI 구단 엔트리 자동 관리: 부상 복귀 처리 + 빈 자리 2군 콜업 (10일 제한 준수)
static func ai_maintain_roster(league: LeagueState, team_id: String, day: int) -> Array[String]:
	var logs: Array[String] = []
	# 1) 부상 회복 선수 1군 복귀 (엔트리 초과 시 동일 역할 최약체 국내 선수 말소)
	for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.INJURED_LIST):
		if p.is_injured():
			continue
		if first_team_count(league, team_id) >= register_max(league, day):
			var weakest: PlayerData = _find_weakest(league, team_id, p.is_pitcher())
			if weakest != null:
				demote(weakest, day)
				logs.append("%s 말소 (부상 복귀 자리 확보)" % weakest.display_name)
		p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
		logs.append("%s 부상 복귀 1군 등록" % p.display_name)

	# 2) 빈 엔트리 충원
	var guard: int = 0
	while first_team_count(league, team_id) < register_max(league, day) and guard < 10:
		guard += 1
		var pitchers: int = 0
		for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM):
			if p.is_pitcher():
				pitchers += 1
		var need_pitcher: bool = pitchers < TARGET_FIRST_TEAM_PITCHERS
		var cand: PlayerData = _best_promotable(league, team_id, day, need_pitcher)
		if cand == null:
			cand = _best_promotable(league, team_id, day, not need_pitcher)
		if cand == null:
			break
		var res: Dictionary = promote(league, cand, day)
		if bool(res["ok"]):
			logs.append(String(res["reason"]) + (" (9월 확대 엔트리)" if first_team_count(league, team_id) > GameConfig.ROSTER_1ST_REGISTER_MAX else ""))
		else:
			break
	# 3) 일주일에 한 번, 크게 부진한 선수를 2군의 비슷한 선수와 바꾼다
	if day > 0 and day % 7 == absi(team_id.hash()) % 7:
		var down := _slumping(league, team_id)
		var up: PlayerData = null
		if down != null:
			for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.SECOND_TEAM):
				if p.player_id != league.career_id and p.position == down.position and p.pitcher_role == down.pitcher_role and can_promote(p, day) \
						and p.overall() >= down.overall() - 4.0 and (up == null or p.overall() > up.overall()):
					up = p
		if up != null and bool(swap(league, down, up, day)["ok"]):
			logs.append("%s 부진으로 2군행, %s 콜업" % [down.display_name, up.display_name])
	return logs


## 1군에서 가장 부진한 국내 선수. 팀의 중심(종합 70 이상)과 내 선수는 빼고 본다
static func _slumping(league: LeagueState, team_id: String) -> PlayerData:
	var worst: PlayerData = null
	var worst_by := 0.0
	for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM):
		if p.player_id == league.career_id or p.foreign_category != PlayerData.ForeignCategory.DOMESTIC or p.overall() >= 70.0:
			continue
		var by := 0.0
		if p.is_pitcher():
			var arm := league.get_pitching_line(p.player_id)
			by = arm.era() / 7.0 if arm.outs >= 45 else 0.0
		else:
			var bat := league.get_batting_line(p.player_id)
			by = 0.560 / maxf(0.1, bat.ops()) if bat.pa >= 60 else 0.0
		if by > maxf(1.0, worst_by):
			worst = p
			worst_by = by
	return worst


static func _best_promotable(league: LeagueState, team_id: String, day: int, pitcher: bool) -> PlayerData:
	var best: PlayerData = null
	for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.SECOND_TEAM):
		if p.is_pitcher() != pitcher or p.player_id == league.career_id or not can_promote(p, day):
			continue
		if best == null or p.overall() > best.overall():
			best = p
	return best


static func _find_weakest(league: LeagueState, team_id: String, pitcher: bool) -> PlayerData:
	var worst: PlayerData = null
	for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM):
		if p.is_pitcher() != pitcher or p.player_id == league.career_id or p.is_foreign_regular() or p.is_asian_quota():
			continue
		if worst == null or p.overall() < worst.overall():
			worst = p
	return worst
