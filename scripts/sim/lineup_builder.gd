class_name LineupBuilder
extends RefCounted
## AI 선발 라인업(수비 포지션 + 타순) 및 선발 로테이션 결정기.

const DEFENSE_PRIORITY: Array[String] = ["C", "SS", "2B", "CF", "3B", "RF", "LF", "1B"]


## 반환: { "batters": Array[PlayerData](9, 타순), "positions": Array[String](9) }
static func build_lineup(active: Array[PlayerData]) -> Dictionary:
	var pool: Array[PlayerData] = []
	for p: PlayerData in active:
		if not p.is_pitcher() and not p.is_injured():
			pool.append(p)

	var assigned: Dictionary = {} # pos -> PlayerData
	var used: Dictionary = {} # player_id -> true
	for pos: String in DEFENSE_PRIORITY:
		var best: PlayerData = null
		var best_score: float = -INF
		for p: PlayerData in pool:
			if used.has(p.player_id) or p.position != pos:
				continue
			var s: float = p.batting_overall() * 0.7 + float(p.fielding) * 0.3
			if s > best_score:
				best_score = s
				best = p
		if best != null:
			assigned[pos] = best
			used[best.player_id] = true
	# 해당 포지션 전문 선수가 없으면 남은 야수 중 수비력 우선 배치
	for pos: String in DEFENSE_PRIORITY:
		if assigned.has(pos):
			continue
		var fill: PlayerData = null
		for p: PlayerData in pool:
			if used.has(p.player_id):
				continue
			if fill == null or p.fielding > fill.fielding:
				fill = p
		if fill != null:
			assigned[pos] = fill
			used[fill.player_id] = true
	# 지명타자: 남은 선수 중 최고 타격
	var dh: PlayerData = null
	for p: PlayerData in pool:
		if used.has(p.player_id):
			continue
		if dh == null or p.batting_overall() > dh.batting_overall():
			dh = p
	if dh != null:
		assigned["DH"] = dh

	# 타순: 출루형 1·2번, 클린업 3·4·5번
	var entries: Array[Dictionary] = []
	for pos: Variant in assigned.keys():
		var bp: PlayerData = assigned[pos] as PlayerData
		var score: float = bp.contact * 0.38 + bp.power * 0.40 + bp.eye * 0.22
		entries.append({"p": bp, "pos": String(pos), "score": score})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	var order_idx: Array[int] = [3, 1, 0, 2, 4, 5, 6, 7, 8]
	var batters: Array[PlayerData] = []
	var positions: Array[String] = []
	for oi: int in order_idx:
		if oi < entries.size():
			batters.append(entries[oi]["p"] as PlayerData)
			positions.append(String(entries[oi]["pos"]))
	# 극단적 엔트리 부족 시(9명 미만) 투수까지 타석 투입
	if batters.size() < 9:
		for p: PlayerData in active:
			if batters.size() >= 9:
				break
			if not batters.has(p):
				batters.append(p)
				positions.append("DH")
	return {"batters": batters, "positions": positions}


static func pick_starting_pitcher(league: LeagueState, team_id: String, active: Array[PlayerData]) -> PlayerData:
	var sps: Array[PlayerData] = []
	for p: PlayerData in active:
		if p.is_pitcher() and p.pitcher_role == PlayerData.PitcherRole.STARTER and not p.is_injured():
			sps.append(p)
	sps.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.player_id < b.player_id)
	if not sps.is_empty():
		var idx: int = int(league.rotation_index.get(team_id, 0))
		for k: int in range(sps.size()):
			var cand: PlayerData = sps[(idx + k) % sps.size()]
			if cand.fatigue <= 30.0:
				league.rotation_index[team_id] = (idx + k + 1) % sps.size()
				return cand
	# 로테이션 전원 피로: 롱릴리프 또는 가장 덜 지친 투수 대체 선발(불펜 데이)
	var fallback: PlayerData = null
	for p: PlayerData in active:
		if not p.is_pitcher() or p.is_injured():
			continue
		if fallback == null or p.fatigue < fallback.fatigue or (is_equal_approx(p.fatigue, fallback.fatigue) and p.stamina > fallback.stamina):
			fallback = p
	return fallback
