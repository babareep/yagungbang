class_name CallUp
extends RefCounted
## 내 선수의 1군과 2군 이동. 최근 성적으로 올라가고, 경고를 받은 뒤에도 부진하면 내려간다.
## 저장: progress["farm"] 2군 최근 경기, progress["form"] 1군 최근 경기. 한 줄은 타자 [타석, 타수, 안타, 볼넷, 루타], 투수 [아웃, 자책]
## progress["farm_task"] 조정 과제를 채운 날 수 (강등된 뒤에만 있다), progress["warned"] 경고 뒤 지난 경기 수

const MIN_OVR := 58.0
const SURE_OVR := 67.0     # 이만큼이면 2군 성적을 보지 않는다
const SAFE_OVR := 76.0     # 팀의 중심 선수는 부진해도 내려가지 않는다
const KEEP := 10           # 기억하는 최근 경기 수
const OPS_UP := 0.720
const ERA_UP := 4.80
const TASK_DAYS := 5       # 조정 과제: 훈련 점수 70점 이상인 날
const TASK_SCORE := 0.7
const FARM_GROWTH := 1.15  # 2군에서는 훈련이 더 잘 된다


static func in_farm(st: CareerState) -> bool:
	return st.player.roster_status == PlayerData.RosterStatus.SECOND_TEAM


static func note(st: CareerState, line: Dictionary) -> void:
	var row: Array
	if st.player.is_pitcher():
		if int(line.get("outs", 0)) + int(line.get("er", 0)) + int(line.get("bf", 0)) == 0:
			return
		row = [int(line.get("outs", 0)), int(line.get("er", 0))]
	else:
		var h := int(line.get("h", 0))
		var ab := int(line.get("ab", 0))
		var bb := int(line.get("bb", 0)) + int(line.get("hbp", 0))
		if ab + bb == 0:
			return
		row = [ab + bb, ab, h, bb, h + int(line.get("doubles", 0)) + 2 * int(line.get("triples", 0)) + 3 * int(line.get("hr", 0))]
	var key := "farm" if in_farm(st) else "form"
	var log: Array = st.progress.get(key, [])
	log.append(row)
	st.progress[key] = log.slice(-KEEP)
	if st.progress.has("warned") and key == "form":
		st.progress["warned"] = int(st.progress.warned) + 1


static func _sum(rows: Array, column: int) -> int:
	return rows.reduce(func(total: int, row: Array) -> int: return total + int(row[column]), 0)


## 타자는 OPS, 투수는 평균자책
static func rate(st: CareerState, rows: Array) -> float:
	if st.player.is_pitcher():
		return _sum(rows, 1) * 27.0 / maxi(1, _sum(rows, 0))
	var pa := maxi(1, _sum(rows, 0))
	return float(_sum(rows, 2) + _sum(rows, 3)) / pa + float(_sum(rows, 4)) / maxi(1, _sum(rows, 1))


static func rate_text(st: CareerState, rows: Array) -> String:
	if rows.is_empty():
		return "기록 없음"
	return "평균자책 %.2f" % rate(st, rows) if st.player.is_pitcher() else ("OPS %.3f" % rate(st, rows)).replace(" 0.", " .")


static func _starter(st: CareerState) -> bool:
	return st.player.pitcher_role == PlayerData.PitcherRole.STARTER


## 콜업까지 필요한 것: [이름, 지금 상태, 됐는지]
static func needs(st: CareerState) -> Array[Array]:
	var p := st.player
	var rows: Array = st.progress.get("farm", [])
	var games := 3 if p.is_pitcher() and _starter(st) else (6 if p.is_pitcher() else 8)
	var good := rows.size() >= games and (rate(st, rows) <= ERA_UP if p.is_pitcher() else rate(st, rows) >= OPS_UP)
	var task := int(st.progress.get("farm_task", -1))
	var out: Array[Array] = [["종합 %d" % int(MIN_OVR), "종합 %d" % int(p.overall()), p.overall() >= MIN_OVR]]
	if p.overall() < SURE_OVR:
		var goal := "%d경기 평균자책 %.2f 이하" % [games, ERA_UP] if p.is_pitcher() else ("%d경기 OPS %.3f" % [games, OPS_UP]).replace(" 0.", " .")
		out.append([goal, "%d/%d경기 · %s" % [mini(rows.size(), games), games, rate_text(st, rows)], good or task >= TASK_DAYS])
	if st.club_relation < 35:
		out.append(["구단 관계 35", "구단 관계 %d" % st.club_relation, false])
	if p.is_pitcher() and st.manager_trust < 30:
		out.append(["감독 신뢰 30", "감독 신뢰 %d" % st.manager_trust, false])
	var wait := RosterRules.days_until_eligible(p, st.league.current_day)
	if wait > 0:
		out.append(["재등록 대기", "재등록 %d일 남음" % wait, false])
	return out


static func ready(st: CareerState) -> bool:
	return in_farm(st) and not st.player.is_injured() and needs(st).all(func(row: Array) -> bool: return row[2])


static func promoted(st: CareerState) -> void:
	for key: String in ["farm", "farm_task", "form", "warned"]:
		st.progress.erase(key)
	st.manager_trust = maxi(50, st.manager_trust) # 새로 기회를 준다
	st.add_log("[1군 콜업!] 2군에서 준비를 마치고 1군 엔트리에 올랐습니다!")


## 하루를 마칠 때 (2군): 조정 과제를 센다
static func close_farm_day(st: CareerState) -> void:
	var row: Dictionary = st.progress.get("drill", {})
	if not st.progress.has("farm_task") or int(st.progress.farm_task) >= TASK_DAYS or row.get("day", "") != st.service_day() or int(row.n) < 3 or TeamPower.my_score(st) < TASK_SCORE:
		return
	st.progress["farm_task"] = int(st.progress.farm_task) + 1
	if int(st.progress.farm_task) >= TASK_DAYS:
		st.manager_trust = mini(100, st.manager_trust + 15)
		st.add_log("[조정 과제] 완료! 감독 신뢰 +15")


## 1군 경기를 마친 날: 부진하면 먼저 경고하고, 그 뒤에도 나아지지 않으면 2군으로 보낸다. 보냈으면 true
static func review(st: CareerState) -> bool:
	var p := st.player
	if p.roster_status != PlayerData.RosterStatus.FIRST_TEAM or p.overall() >= SAFE_OVR:
		return false
	var rows: Array = st.progress.get("form", [])
	var pitcher := p.is_pitcher()
	if not st.progress.has("warned"):
		var enough: bool = _sum(rows, 0) >= 45 if pitcher and _starter(st) else (rows.size() >= 7 if pitcher else rows.size() >= KEEP and _sum(rows, 0) >= 30)
		if enough and st.manager_trust < 45 and (rate(st, rows) >= 7.5 if pitcher else rate(st, rows) <= 0.480):
			st.progress["warned"] = 0
			st.add_log("[2군 경고] 최근 %s. 계속 부진하면 2군으로 내려갑니다" % rate_text(st, rows))
		return false
	var span := 2 if pitcher and _starter(st) else (4 if pitcher else 6)
	if int(st.progress.warned) < span:
		return false
	var since := rows.slice(-span)
	st.progress.erase("warned")
	st.progress.erase("form")
	if rate(st, since) < 6.0 if pitcher else rate(st, since) > 0.600:
		st.add_log("[경고 해제] 최근 %s. 감독이 다시 믿기 시작했습니다" % rate_text(st, since))
		return false
	RosterRules.demote(p, st.league.current_day)
	st.progress["farm_task"] = 0
	st.progress.erase("farm")
	st.add_log("[2군행] 부진이 이어져 1군에서 말소됐습니다. 10일 뒤부터 다시 올라갈 수 있습니다")
	return true


## 자동으로 넘기는 날의 2군 경기. 1군 기록과 섞이지 않게 선수만 같이 쓰는 임시 리그에서 치른다
static func play_farm(st: CareerState, game: Dictionary, rng_seed: int) -> void:
	var lg := LeagueState.new()
	lg.season_year = st.league.season_year
	lg.current_day = st.league.current_day
	lg.teams = st.league.teams
	lg.players = st.league.players
	lg.team_player_ids = st.league.team_player_ids
	var sim := GameSimulator.new(lg, rng_seed)
	sim.is_futures = true
	sim.featured = st.player
	sim.set_career_condition(st)
	sim.simulate_game(game.duplicate())
	var p := st.player
	note(st, lg.get_pitching_line(p.player_id).to_dict() if p.is_pitcher() else lg.get_batting_line(p.player_id).to_dict())


## 홈 화면 한 줄: 남은 것 하나만
static func headline(st: CareerState) -> String:
	if st.player.is_injured():
		return ""
	if in_farm(st):
		for row: Array in needs(st):
			if not row[2]:
				return "콜업까지  " + row[1]
		return "콜업 준비 완료"
	if st.progress.has("warned"):
		return "2군 경고  " + rate_text(st, st.progress.get("form", []))
	return ""


## 선수 정보: 콜업 조건 전부
static func detail(st: CareerState) -> String:
	if not in_farm(st):
		return ""
	var parts := PackedStringArray()
	for row: Array in needs(st):
		parts.append("%s %s (%s)" % ["✓" if row[2] else "✗", row[0], row[1]])
	if st.progress.has("farm_task"):
		parts.append("조정 과제 %d/%d일" % [int(st.progress.farm_task), TASK_DAYS])
	return "\n콜업 조건   " + "   ".join(parts)
