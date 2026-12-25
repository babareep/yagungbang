class_name ForeignPlayerManager
extends RefCounted
## KBO 리얼 외국인 선수 규정(3+1 아시아쿼터 + 단기 부상 대체 + 스카우팅 복권 + 적응 리스크) 전담 엔진.

const USD_TO_KRW: int = 1350

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _roster_gen: RosterGenerator = RosterGenerator.new()
var _names: KboNameGenerator = null

## 스카우팅 후보 풀: 각 원소는 { "player": PlayerData, "scouted_ovr": float, "scout_error": float, "asking_usd": int, "risk_hint": String }
var regular_pool: Array[Dictionary] = []
var asian_pool: Array[Dictionary] = []


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_names = KboNameGenerator.new(_rng)
	_roster_gen._rng.seed = _rng.randi() + 17
	_roster_gen._names = _names
	refresh_scouting_pools()


func refresh_scouting_pools() -> void:
	regular_pool.clear()
	asian_pool.clear()
	# 일반 외국인 후보 12명 (투수 7 + 타자 5)
	for i: int in range(12):
		var is_p: bool = (i < 7)
		var slot: String = "SP" if is_p else ["1B", "LF", "RF", "3B", "CF", "DH"][i % 6]
		var p: PlayerData = _roster_gen.create_foreign_player(is_p, PlayerData.ForeignCategory.FOREIGN_REGULAR, slot)
		p.player_id = "FPOOL_%04d_%d" % [_rng.randi_range(1000, 9999), i]
		p.foreign_renewal_year = 1
		p.foreign_contract_usd = clampi(p.foreign_contract_usd, 450_000, GameConfig.FOREIGN_NEW_CAP_USD)
		p.annual_salary_krw = p.foreign_contract_usd * USD_TO_KRW
		regular_pool.append(_wrap_scouting_entry(p, p.foreign_contract_usd))

	# 아시아쿼터 후보 8명 (투수 4 + 타자 4)
	for j: int in range(8):
		var is_p2: bool = (j < 4)
		var slot2: String = ("SP" if j < 2 else "SU") if is_p2 else ["2B", "SS", "CF", "RF"][j % 4]
		var ap: PlayerData = _roster_gen.create_foreign_player(is_p2, PlayerData.ForeignCategory.ASIAN_QUOTA, slot2)
		ap.player_id = "APOOL_%04d_%d" % [_rng.randi_range(1000, 9999), j]
		ap.foreign_renewal_year = 1
		ap.foreign_contract_usd = clampi(ap.foreign_contract_usd, 100_000, GameConfig.ASIAN_QUOTA_NEW_CAP_USD)
		ap.annual_salary_krw = ap.foreign_contract_usd * USD_TO_KRW
		asian_pool.append(_wrap_scouting_entry(ap, ap.foreign_contract_usd))


## 스카우팅 리포트 오차(복권 요소) 생성: 실제 능력치 대비 -9 ~ +11 범위의 추정 오차 부여
func _wrap_scouting_entry(p: PlayerData, asking_usd: int) -> Dictionary:
	var true_ovr: float = p.overall()
	var err: float = _rng.randfn(0.8, 5.2)
	err = clampf(err, -9.5, 11.5)
	var scouted_ovr: float = clampf(true_ovr + err, 45.0, 96.0)
	var risk_tags: PackedStringArray = PackedStringArray()
	if p.homesickness_risk >= 45:
		risk_tags.append("향수병 주의")
	if p.slacking_risk >= 35:
		risk_tags.append("워크에식 의문")
	if p.adaptation < 55:
		risk_tags.append("아시아리그 경험 부족")
	if risk_tags.is_empty():
		risk_tags.append("적응 무난 추정")
	return {
		"player": p,
		"scouted_ovr": scouted_ovr,
		"true_ovr": true_ovr,
		"scout_error": err,
		"asking_usd": asking_usd,
		"risk_hint": ", ".join(risk_tags),
	}


# =====================================================================
# 팀 외국인 현황 집계
# =====================================================================

static func get_team_foreign_summary(league: LeagueState, team_id: String) -> Dictionary:
	var team: TeamData = league.get_team(team_id)
	var regulars: Array[PlayerData] = []
	var temp_replacements: Array[PlayerData] = []
	var asian_list: Array[PlayerData] = []
	var regular_pitchers: int = 0
	var regular_batters: int = 0
	var regular_salary_usd: int = 0

	for p: PlayerData in league.get_team_players(team_id, -1):
		if p.roster_status == PlayerData.RosterStatus.FREE_AGENT or p.roster_status == PlayerData.RosterStatus.RETIRED:
			continue
		match p.foreign_category:
			PlayerData.ForeignCategory.FOREIGN_REGULAR:
				regulars.append(p)
				regular_salary_usd += p.foreign_contract_usd
				if p.is_pitcher():
					regular_pitchers += 1
				else:
					regular_batters += 1
			PlayerData.ForeignCategory.FOREIGN_INJURY_TEMP:
				temp_replacements.append(p)
			PlayerData.ForeignCategory.ASIAN_QUOTA:
				asian_list.append(p)

	return {
		"regulars": regulars,
		"temps": temp_replacements,
		"asians": asian_list,
		"regular_pitchers": regular_pitchers,
		"regular_batters": regular_batters,
		"regular_salary_usd": regular_salary_usd,
		"salary_cap_usd": GameConfig.FOREIGN_TEAM_SALARY_CAP_USD,
		"replacements_used": team.foreign_replacements_used if team != null else 0,
		"replacements_max": GameConfig.FOREIGN_SEASON_REPLACE_MAX,
		"asian_replacements_used": team.asian_quota_replacements_used if team != null else 0,
		"asian_replacements_max": GameConfig.ASIAN_QUOTA_SEASON_REPLACE_MAX,
	}


# =====================================================================
# 일반 외국인 교체 / 영입 (3명, 동일포지션 최대 2, 신규 100만, 합산 400만, 교체 2회, 8/15 마감)
# =====================================================================

func sign_or_replace_regular_foreign(
	league: LeagueState,
	team_id: String,
	candidate_entry: Dictionary,
	release_target: PlayerData,
	offer_usd: int,
	is_in_season: bool
) -> Dictionary:
	var team: TeamData = league.get_team(team_id)
	if team == null:
		return {"ok": false, "reason": "구단을 찾을 수 없습니다."}
	var cand: PlayerData = candidate_entry["player"] as PlayerData
	if cand == null:
		return {"ok": false, "reason": "유효하지 않은 후보 선수입니다."}

	if offer_usd > GameConfig.FOREIGN_NEW_CAP_USD:
		return {"ok": false, "reason": "신규 외국인 계약 상한($1,000,000)을 초과할 수 없습니다."}
	if offer_usd < int(float(int(candidate_entry["asking_usd"])) * 0.85):
		return {"ok": false, "reason": "제시액이 선수 요구 조건($%d 이상)에 미달하여 거절되었습니다." % int(float(int(candidate_entry["asking_usd"])) * 0.85)}

	var summary: Dictionary = get_team_foreign_summary(league, team_id)
	var regulars: Array[PlayerData] = summary["regulars"] as Array[PlayerData]
	var is_replacement: bool = (release_target != null)

	if is_replacement:
		if release_target.team_id != team_id or release_target.foreign_category != PlayerData.ForeignCategory.FOREIGN_REGULAR:
			return {"ok": false, "reason": "교체 대상이 해당 구단의 일반 외국인 선수가 아닙니다."}
		if is_in_season and team.foreign_replacements_used >= GameConfig.FOREIGN_SEASON_REPLACE_MAX:
			return {"ok": false, "reason": "정규시즌 외국인 교체 한도(%d회)를 모두 소진했습니다." % GameConfig.FOREIGN_SEASON_REPLACE_MAX}
	elif regulars.size() >= GameConfig.FOREIGN_MAX_TOTAL:
		return {"ok": false, "reason": "일반 외국인은 최대 %d명까지만 보유할 수 있습니다. 교체 대상을 선택하세요." % GameConfig.FOREIGN_MAX_TOTAL}

	# 동일 포지션(투수/타자) 최대 2명 규정 검증
	var next_p: int = int(summary["regular_pitchers"])
	var next_b: int = int(summary["regular_batters"])
	var next_sal: int = int(summary["regular_salary_usd"])
	if is_replacement:
		if release_target.is_pitcher():
			next_p -= 1
		else:
			next_b -= 1
		next_sal -= release_target.foreign_contract_usd
	if cand.is_pitcher():
		next_p += 1
	else:
		next_b += 1
	next_sal += offer_usd

	if next_p > GameConfig.FOREIGN_MAX_SAME_ROLE or next_b > GameConfig.FOREIGN_MAX_SAME_ROLE:
		return {"ok": false, "reason": "동일 포지션(투수 또는 타자)은 최대 %d명까지만 보유할 수 있습니다." % GameConfig.FOREIGN_MAX_SAME_ROLE}
	if next_sal > GameConfig.FOREIGN_TEAM_SALARY_CAP_USD:
		return {"ok": false, "reason": "외국인 3인 합산 샐러리캡($4,000,000)을 초과합니다. (예상 합산: $%d)" % next_sal}

	# 실행: 기존 선수 방출 + 신규 등록
	if is_replacement:
		release_target.roster_status = PlayerData.RosterStatus.FREE_AGENT
		league.transfer_player(release_target, "")
		if is_in_season:
			team.foreign_replacements_used += 1

	var d: Dictionary = KboCalendar.day_to_date(league.season_year, league.current_day)
	cand.foreign_category = PlayerData.ForeignCategory.FOREIGN_REGULAR
	cand.foreign_contract_usd = offer_usd
	cand.annual_salary_krw = offer_usd * USD_TO_KRW
	cand.foreign_signed_month = int(d["month"])
	cand.foreign_signed_day = int(d["day"])
	cand.foreign_renewal_year = 1
	cand.team_id = team_id
	cand.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	league.add_player(cand)
	regular_pool.erase(candidate_entry)

	# 1군 29명 초과 시 최약체 국내 1군 선수 2군 자동 조정
	_trim_first_team_to_limit(league, team_id)

	var ps_note: String = "포스트시즌 출전 가능" if cand.is_postseason_eligible() else "8월 15일 이후 계약 — 포스트시즌 출전 불가"
	return {
		"ok": true,
		"player": cand,
		"reason": "%s 영입 완료 ($%d, %s)" % [cand.display_name, offer_usd, ps_note],
	}


# =====================================================================
# 단기 부상 대체 외국인 제도 (6주+ 장기 부상 시 교체 횟수 미차감, 월 10만 달러 상한)
# =====================================================================

func sign_injury_temp_foreign(
	league: LeagueState,
	team_id: String,
	injured_foreign: PlayerData,
	candidate_entry: Dictionary,
	monthly_usd: int
) -> Dictionary:
	if injured_foreign == null or injured_foreign.team_id != team_id:
		return {"ok": false, "reason": "해당 구단의 외국인 선수가 아닙니다."}
	if injured_foreign.foreign_category != PlayerData.ForeignCategory.FOREIGN_REGULAR:
		return {"ok": false, "reason": "일반 외국인 선수의 장기 부상 시에만 단기 대체 제도를 사용할 수 있습니다."}
	var min_days: int = GameConfig.INJURY_TEMP_FOREIGN_MIN_WEEKS * 7
	if injured_foreign.injury_days_remaining < min_days:
		return {"ok": false, "reason": "6주(%d일) 이상 장기 부상 진단 시에만 영입 가능합니다. (현재 잔여 %d일)" % [min_days, injured_foreign.injury_days_remaining]}
	if monthly_usd > GameConfig.INJURY_TEMP_FOREIGN_MONTHLY_CAP_USD:
		return {"ok": false, "reason": "단기 부상 대체 외국인은 월 최대 $100,000 상한을 초과할 수 없습니다."}

	# 이미 해당 선수를 대체 중인 단기 외국인이 있는지 확인
	for p: PlayerData in league.get_team_players(team_id, -1):
		if p.foreign_category == PlayerData.ForeignCategory.FOREIGN_INJURY_TEMP and p.replaces_player_id == injured_foreign.player_id:
			return {"ok": false, "reason": "이미 %s 선수를 대체 중인 단기 외국인이 등록되어 있습니다." % injured_foreign.display_name}

	var cand: PlayerData = candidate_entry["player"] as PlayerData
	if cand == null:
		return {"ok": false, "reason": "유효하지 않은 후보입니다."}
	if cand.is_pitcher() != injured_foreign.is_pitcher():
		return {"ok": false, "reason": "단기 대체 외국인은 부상 선수와 동일한 포지션군(투수/타자)이어야 합니다."}

	var d: Dictionary = KboCalendar.day_to_date(league.season_year, league.current_day)
	cand.foreign_category = PlayerData.ForeignCategory.FOREIGN_INJURY_TEMP
	cand.replaces_player_id = injured_foreign.player_id
	cand.temp_monthly_usd = monthly_usd
	cand.foreign_contract_usd = monthly_usd * 2 # 약 2개월 계약 가정
	cand.annual_salary_krw = cand.foreign_contract_usd * USD_TO_KRW
	cand.foreign_signed_month = int(d["month"])
	cand.foreign_signed_day = int(d["day"])
	cand.team_id = team_id
	cand.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	league.add_player(cand)
	regular_pool.erase(candidate_entry)
	_trim_first_team_to_limit(league, team_id)

	return {
		"ok": true,
		"player": cand,
		"reason": "[단기 부상 대체] %s 영입 완료 (월 $%d / 정규 교체 횟수 미차감)" % [cand.display_name, monthly_usd],
	}


## 원소속 외국인 부상 복귀 시 처리: convert_temp_to_regular=false -> 단기 계약 종료 & 원소속 복귀 (교체 0 차감)
## convert_temp_to_regular=true -> 단기 대체 선수 정식 전환 & 원소속 방출 (정규 교체 1회 차감)
func resolve_injury_temp_return(
	league: LeagueState,
	team_id: String,
	temp_player: PlayerData,
	convert_temp_to_regular: bool
) -> Dictionary:
	var team: TeamData = league.get_team(team_id)
	if team == null or temp_player == null or temp_player.foreign_category != PlayerData.ForeignCategory.FOREIGN_INJURY_TEMP:
		return {"ok": false, "reason": "유효한 단기 부상 대체 선수가 아닙니다."}
	var original: PlayerData = league.get_player(temp_player.replaces_player_id)

	if not convert_temp_to_regular:
		temp_player.roster_status = PlayerData.RosterStatus.FREE_AGENT
		temp_player.replaces_player_id = ""
		league.transfer_player(temp_player, "")
		if original != null:
			original.injury_days_remaining = 0
			original.roster_status = PlayerData.RosterStatus.FIRST_TEAM
		_trim_first_team_to_limit(league, team_id)
		return {
			"ok": true,
			"reason": "단기 대체 %s 계약 종료, 원소속 %s 복귀 완료 (교체 횟수 미차감)" % [
				temp_player.display_name,
				original.display_name if original != null else "선수",
			],
		}

	# 정식 전환 시 정규 교체 횟수 1회 차감 필요
	if team.foreign_replacements_used >= GameConfig.FOREIGN_SEASON_REPLACE_MAX:
		return {"ok": false, "reason": "정규 교체 잔여 횟수가 없어 정식 전환할 수 없습니다. 계약 종료를 선택하세요."}
	team.foreign_replacements_used += 1
	if original != null:
		original.roster_status = PlayerData.RosterStatus.FREE_AGENT
		league.transfer_player(original, "")
	temp_player.foreign_category = PlayerData.ForeignCategory.FOREIGN_REGULAR
	temp_player.replaces_player_id = ""
	temp_player.foreign_contract_usd = clampi(temp_player.temp_monthly_usd * 6, 400_000, GameConfig.FOREIGN_NEW_CAP_USD)
	temp_player.annual_salary_krw = temp_player.foreign_contract_usd * USD_TO_KRW
	return {
		"ok": true,
		"reason": "%s 정식 외국인 전환 완료! (정규 교체 1회 차감, 현재 %d/%d회)" % [
			temp_player.display_name,
			team.foreign_replacements_used,
			GameConfig.FOREIGN_SEASON_REPLACE_MAX,
		],
	}


# =====================================================================
# 아시아쿼터 제도 (2026 KBO 규정: 추가 1명, 포지션 무관, 신규 20만, 재계약 +10만, 교체 1회)
# =====================================================================

func sign_or_replace_asian_quota(
	league: LeagueState,
	team_id: String,
	candidate_entry: Dictionary,
	release_target: PlayerData,
	offer_usd: int,
	is_in_season: bool
) -> Dictionary:
	var team: TeamData = league.get_team(team_id)
	if team == null:
		return {"ok": false, "reason": "구단을 찾을 수 없습니다."}
	var cand: PlayerData = candidate_entry["player"] as PlayerData
	if cand == null:
		return {"ok": false, "reason": "유효하지 않은 후보입니다."}
	if offer_usd > GameConfig.ASIAN_QUOTA_NEW_CAP_USD:
		return {"ok": false, "reason": "아시아쿼터 신규 영입 상한($200,000)을 초과했습니다."}

	var summary: Dictionary = get_team_foreign_summary(league, team_id)
	var asians: Array[PlayerData] = summary["asians"] as Array[PlayerData]

	if release_target != null:
		if release_target.foreign_category != PlayerData.ForeignCategory.ASIAN_QUOTA or release_target.team_id != team_id:
			return {"ok": false, "reason": "교체 대상이 아시아쿼터 선수가 아닙니다."}
		if is_in_season and team.asian_quota_replacements_used >= GameConfig.ASIAN_QUOTA_SEASON_REPLACE_MAX:
			return {"ok": false, "reason": "아시아쿼터 시즌 교체 한도(연 %d회)를 모두 사용했습니다." % GameConfig.ASIAN_QUOTA_SEASON_REPLACE_MAX}
		release_target.roster_status = PlayerData.RosterStatus.FREE_AGENT
		league.transfer_player(release_target, "")
		if is_in_season:
			team.asian_quota_replacements_used += 1
	elif asians.size() >= GameConfig.ASIAN_QUOTA_MAX:
		return {"ok": false, "reason": "아시아쿼터는 최대 %d명까지만 보유할 수 있습니다. 교체 대상을 선택하세요." % GameConfig.ASIAN_QUOTA_MAX}

	var d: Dictionary = KboCalendar.day_to_date(league.season_year, league.current_day)
	cand.foreign_category = PlayerData.ForeignCategory.ASIAN_QUOTA
	cand.foreign_contract_usd = offer_usd
	cand.annual_salary_krw = offer_usd * USD_TO_KRW
	cand.foreign_signed_month = int(d["month"])
	cand.foreign_signed_day = int(d["day"])
	cand.foreign_renewal_year = 1
	cand.team_id = team_id
	cand.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	league.add_player(cand)
	asian_pool.erase(candidate_entry)
	_trim_first_team_to_limit(league, team_id)

	return {
		"ok": true,
		"player": cand,
		"reason": "[아시아쿼터] %s (%s) 영입 완료 ($%d)" % [cand.display_name, cand.nationality, offer_usd],
	}


## 시즌 중 외국인 적응도 / 향수병 / 태업 리스크 주간 평가
func tick_weekly_foreign_adaptation(league: LeagueState, day: int) -> Array[String]:
	var alerts: Array[String] = []
	for pid: String in league.players.keys():
		var p: PlayerData = league.players[pid] as PlayerData
		if p.foreign_category == PlayerData.ForeignCategory.DOMESTIC or p.team_id.is_empty():
			continue
		if p.roster_status == PlayerData.RosterStatus.FREE_AGENT:
			continue

		# 적응 실패/향수병/태업 롤
		var risk_score: float = float(100 - p.adaptation) * 0.45 + float(p.homesickness_risk) * 0.35 + float(p.slacking_risk) * 0.35
		if _rng.randf() < clampf(risk_score / 900.0, 0.005, 0.14):
			var penalty_add: int = _rng.randi_range(3, 7)
			p.adaptation_penalty = mini(18, p.adaptation_penalty + penalty_add)
			p.adaptation = maxi(15, p.adaptation - _rng.randi_range(4, 10))
			var cause: String = "KBO 스트라이크존·음식 부적응"
			if p.slacking_risk >= p.homesickness_risk and p.slacking_risk >= 35:
				cause = "훈련 태만 및 태업 조짐"
			elif p.homesickness_risk >= 40:
				cause = "심각한 향수병 및 가족 문제"
			var t: TeamData = league.get_team(p.team_id)
			alerts.append("[%s] %s 외국인 %s — %s (기량 저하 -%d)" % [
				KboCalendar.format_date(league.season_year, day),
				t.short_name if t != null else "",
				p.display_name,
				cause,
				p.adaptation_penalty,
			])
		elif p.adaptation < 92 and _rng.randf() < 0.25:
			p.adaptation = mini(99, p.adaptation + _rng.randi_range(1, 3))
			p.adaptation_penalty = maxi(0, p.adaptation_penalty - 1)
	return alerts


static func _trim_first_team_to_limit(league: LeagueState, team_id: String, new_season := false) -> void:
	var limit := GameConfig.ROSTER_1ST_REGISTER_MAX if new_season else RosterRules.register_max(league, league.current_day)
	while RosterRules.first_team_count(league, team_id) > limit:
		var weakest: PlayerData = null
		for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM):
			if p.foreign_category != PlayerData.ForeignCategory.DOMESTIC or p.player_id == league.career_id:
				continue
			if weakest == null or p.overall() < weakest.overall():
				weakest = p
		if weakest == null:
			break
		weakest.roster_status = PlayerData.RosterStatus.SECOND_TEAM
		weakest.demoted_day_index = -999 if new_season else league.current_day
