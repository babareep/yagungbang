class_name TeamPower
extends RefCounted
## 내가 팀을 강하게 만드는 두 가지.
## 팀 훈련: 하루 한 번 한 조를 통째로 키운다. 저장: progress["team"] = {"day", "year", "up": {조: {선수 ID: 올린 수}}, "xp": {선수 ID: {능력치: 0~100}}}
## 리더 효과: 내가 활약하면 다음 팀 경기에서 동료들이 힘을 낸다. 저장: progress["lead"] 이번 경기, progress["lead_next"] 다음 경기 (0~2)

const GROUPS := {
	"bats": ["타격조", "컨택 · 파워 · 선구", ["contact", "power", "eye"], "contact"],
	"arms": ["투수조", "구위 · 제구 · 변화", ["stuff", "control", "movement"], "ball"],
	"gloves": ["수비조", "수비 · 주루", ["fielding", "speed"], "glove"],
}
const SIZE := 13       # 한 번에 함께 훈련하는 1군 선수 수
const CAP := 10        # 한 시즌에 한 선수가 한 조에서 오를 수 있는 능력치
const CEILING := 73    # 팀 훈련으로는 여기까지만. 85로 두면 4년 뒤 승률이 7할을 넘는다
const GAIN := 30.0
const AUTO_SCORE := 0.5


## 오늘 내가 직접 한 훈련의 평균 점수 (0~1). 아직 안 했으면 0.25로 친다
static func my_score(st: CareerState) -> float:
	var row: Dictionary = st.progress.get("drill", {})
	return float(row.sum) / float(row.n) if row.get("day", "") == st.service_day() else 0.25


static func note_drill(st: CareerState, quality: float) -> void:
	var row: Dictionary = st.progress.get("drill", {})
	if row.get("day", "") != st.service_day():
		row = {"day": st.service_day(), "n": 0, "sum": 0.0}
	row.n = int(row.n) + 1
	row.sum = float(row.sum) + clampf(quality, 0.0, 1.0)
	st.progress["drill"] = row


static func blocked(st: CareerState) -> String:
	if st.stage != CareerState.Stage.PRO_SEASON:
		return "시즌 중에만 할 수 있어요"
	if st.player.is_injured():
		return "부상 중에는 쉬어야 해요"
	if (st.progress.get("team", {}) as Dictionary).get("day", "") == st.service_day():
		return "오늘 팀 훈련을 마쳤어요"
	return ""


static func members(lg: LeagueState, team_id: String, group: String, me: PlayerData = null) -> Array[PlayerData]:
	var out := lg.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM)
	out.assign(out.filter(func(p: PlayerData) -> bool: return p != me and p.is_pitcher() == (group == "arms") and not p.is_injured()))
	out.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.overall() > b.overall())
	return out.slice(0, SIZE)


## 이번 시즌 이 조가 오른 만큼 (0~1)
static func filled(book: Dictionary, year: int, group: String, mates: Array[PlayerData]) -> float:
	if mates.is_empty():
		return 1.0
	if int(book.get("year", 0)) != year:
		return 0.0
	var up: Dictionary = (book.get("up", {}) as Dictionary).get(group, {})
	var sum := 0
	for p: PlayerData in mates:
		sum += int(up.get(p.player_id, 0))
	return float(sum) / (CAP * mates.size())


## 한 조를 훈련시키고 능력치가 오른 선수 이름을 돌려준다. 각자 그 조의 가장 낮은 능력치가 오른다
static func drill(lg: LeagueState, mates: Array[PlayerData], group: String, score: float, book: Dictionary) -> Array[String]:
	if int(book.get("year", 0)) != lg.season_year:
		book["year"] = lg.season_year
		book["up"] = {}
	var up: Dictionary = (book.get_or_add("up", {}) as Dictionary).get_or_add(group, {})
	var all_xp: Dictionary = book.get_or_add("xp", {})
	var names: Array[String] = []
	for p: PlayerData in mates:
		if int(up.get(p.player_id, 0)) >= CAP:
			continue
		var key: String = GROUPS[group][2][0]
		for other: String in GROUPS[group][2]:
			if int(p.get(other)) < int(p.get(key)):
				key = other
		if int(p.get(key)) >= CEILING:
			continue
		var row: Dictionary = all_xp.get_or_add(p.player_id, {})
		var xp := float(row.get(key, 0.0)) + GAIN * (0.6 + 0.8 * score) / (1.0 + maxf(0.0, float(p.get(key)) - 65.0) * 0.08)
		if xp >= 100.0:
			xp -= 100.0
			p.set(key, int(p.get(key)) + 1)
			up[p.player_id] = int(up.get(p.player_id, 0)) + 1
			names.append(p.display_name)
		row[key] = xp
	return names


static func train(st: CareerState, group: String, score: float) -> Dictionary:
	if blocked(st) != "" or not GROUPS.has(group):
		return {"ok": false}
	var book: Dictionary = st.progress.get_or_add("team", {})
	var mates := members(st.league, st.player.team_id, group, st.player)
	book["day"] = st.service_day()
	return {"ok": true, "count": mates.size(), "names": drill(st.league, mates, group, score, book)}


## 여러 날을 넘길 때: 이번 시즌 가장 덜 키운 조를 보통 점수로 훈련한다
static func train_auto(st: CareerState) -> void:
	if blocked(st) != "":
		return
	var pick := ""
	var low := 1.0
	for group: String in GROUPS:
		var now := filled(st.progress.get("team", {}), st.league.season_year, group, members(st.league, st.player.team_id, group, st.player))
		if now < low:
			low = now
			pick = group
	train(st, pick, AUTO_SCORE)


# ---------------------------------------------------------------- 리더 효과

## 0 평범, 1 활약, 2 대활약
static func shine(pitcher: bool, line: Dictionary) -> int:
	if pitcher:
		var outs := int(line.get("outs", 0))
		var er := int(line.get("er", 0))
		if outs >= 18 and er <= 1 or outs >= 3 and er == 0 and int(line.get("sv", 0)) > 0:
			return 2
		return int(outs >= 15 and er <= 3 or outs >= 3 and er == 0)
	var h := int(line.get("h", 0))
	var hr := int(line.get("hr", 0))
	return 2 if h >= 3 or hr >= 2 else int(h >= 2 or hr >= 1)


static func note_game(st: CareerState, line: Dictionary) -> void:
	if st.player.roster_status == PlayerData.RosterStatus.FIRST_TEAM:
		st.progress["lead_next"] = shine(st.player.is_pitcher(), line)


## 우리 팀 경기가 끝난 날 저녁. 내가 안 뛴 경기 뒤에는 효과가 사라진다
static func close_game(st: CareerState) -> void:
	var now := int(st.progress.get("lead_next", 0))
	st.progress["lead"] = maxi(now, int(Legends.is_star(st))) # 프랜차이즈 스타는 못한 날에도 동료를 이끈다. 더하지 않고 큰 쪽만 쓴다
	st.progress.erase("lead_next")
	if now > 0:
		st.add_log("[리더] 내 활약에 동료들이 힘을 냅니다 · 다음 경기 동료 +%d" % int(st.progress.lead))


## 동료마다 이번 경기에서 받는 힘 {선수 ID: 1~3}. 친한 동료는 1을 더 받는다
static func boosts(st: CareerState) -> Dictionary:
	var out := {}
	var lead := int(st.progress.get("lead", 0))
	if lead > 0 and st.player.roster_status == PlayerData.RosterStatus.FIRST_TEAM:
		for p: PlayerData in st.league.get_team_players(st.player.team_id, PlayerData.RosterStatus.FIRST_TEAM):
			if p != st.player:
				out[p.player_id] = lead + int(Teammates.level(st, p) > 0)
	return out
