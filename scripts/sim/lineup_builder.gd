class_name LineupBuilder
extends RefCounted
## AI 선발 라인업(수비 포지션 + 타순) 및 선발 로테이션 결정기.

const DEFENSE_PRIORITY: Array[String] = ["C", "SS", "2B", "CF", "3B", "RF", "LF", "1B"]


## 반환: { "batters": Array[PlayerData](9, 타순), "positions": Array[String](9) }
static func build_lineup(active: Array[PlayerData], league: LeagueState = null, team_id: String = "", preset: Dictionary = {}) -> Dictionary:
	var pool: Array[PlayerData] = []
	var active_map: Dictionary = {}
	for p: PlayerData in active:
		if not p.is_pitcher() and not p.is_injured():
			pool.append(p)
			active_map[p.player_id] = p

	# 감독 커스텀 타순이 등록되어 있으면 우선 적용 (부상·말소로 빠진 자리는 자동 보충)
	if league != null and not team_id.is_empty() and league.custom_lineup_ids.has(team_id):
		var c_ids: Array = preset.get("ids",league.custom_lineup_ids[team_id])
		var c_pos: Array = preset.get("positions",league.custom_lineup_positions.get(team_id, []))
		var c_batters: Array[PlayerData] = []
		var c_positions: Array[String] = []
		var c_used: Dictionary = {}
		for i: int in range(mini(c_ids.size(), 9)):
			var pid: String = String(c_ids[i])
			if active_map.has(pid) and not c_used.has(pid):
				var bp: PlayerData = active_map[pid] as PlayerData
				var pos_str: String = String(c_pos[i]) if i < c_pos.size() else bp.position
				c_batters.append(bp)
				c_positions.append(pos_str)
				c_used[pid] = true
		if c_batters.size() == 9:
			return {"batters": c_batters, "positions": c_positions}
		# 결원 보충
		if not c_batters.is_empty():
			var auto_fill: Dictionary = build_lineup(active, null, "")
			var auto_b: Array = auto_fill["batters"] as Array
			var auto_p: Array = auto_fill["positions"] as Array
			for j: int in range(auto_b.size()):
				if c_batters.size() >= 9:
					break
				var cand: PlayerData = auto_b[j] as PlayerData
				if not c_used.has(cand.player_id):
					c_batters.append(cand)
					c_positions.append(String(auto_p[j]) if j < auto_p.size() else cand.position)
					c_used[cand.player_id] = true
			if c_batters.size() == 9:
				return {"batters": c_batters, "positions": c_positions}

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


static func rotation_members(league: LeagueState, team_id: String, active: Array[PlayerData]) -> Array[PlayerData]:
	var active_p_map: Dictionary = {}
	var default_sps: Array[PlayerData] = []
	for p: PlayerData in active:
		if p.is_pitcher() and not p.is_injured():
			active_p_map[p.player_id] = p
			if p.pitcher_role == PlayerData.PitcherRole.STARTER:
				default_sps.append(p)
	default_sps.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.player_id < b.player_id)

	var sps: Array[PlayerData] = []
	if league != null and league.custom_rotation_ids.has(team_id):
		var rot_ids: Array = league.custom_rotation_ids[team_id] as Array
		for rid: Variant in rot_ids:
			var sid: String = String(rid)
			if active_p_map.has(sid):
				sps.append(active_p_map[sid] as PlayerData)
	return default_sps if sps.is_empty() else sps


static func pick_starting_pitcher(league: LeagueState, team_id: String, active: Array[PlayerData], advance: bool = true) -> PlayerData:
	var sps := rotation_members(league, team_id, active)

	if not sps.is_empty():
		var idx: int = int(league.rotation_index.get(team_id, 0))
		for k: int in range(sps.size()):
			var cand: PlayerData = sps[(idx + k) % sps.size()]
			if cand.fatigue <= 30.0:
				if advance:
					league.rotation_index[team_id] = (idx + k + 1) % sps.size()
				return cand
	# 로테이션 전원 피로: 롱릴리프 또는 가장 덜 지친 투수 대체 선발(불펜 데이)
	return replacement_starter(active)


static func career_starter(active: Array[PlayerData], scheduled: PlayerData, me: PlayerData, rotation: Array) -> PlayerData:
	if active.has(scheduled) and (scheduled == me or scheduled.fatigue <= 30.0):
		return scheduled
	var sub := replacement_starter(active, rotation)
	return sub if sub != null else replacement_starter(active)


static func replacement_starter(active: Array[PlayerData], reserved: Array = []) -> PlayerData:
	var fallback: PlayerData = null
	for p: PlayerData in active:
		if not p.is_pitcher() or p.is_injured() or reserved.has(p.player_id):
			continue
		if fallback == null or p.fatigue < fallback.fatigue or (is_equal_approx(p.fatigue, fallback.fatigue) and p.stamina > fallback.stamina):
			fallback = p
	return fallback


## 커스텀 타순/5선발 로테이션이 비어 있거나 결원이 있으면 현재 1군 엔트리 기준으로 초기화·동기화한다.
static func ensure_custom_setup(league: LeagueState, team_id: String, force_auto: bool = false) -> void:
	if league == null or team_id.is_empty():
		return
	var first_team: Array[PlayerData] = league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM)
	if force_auto or not league.custom_lineup_ids.has(team_id) or (league.custom_lineup_ids[team_id] as Array).size() < 9:
		var lu: Dictionary = build_lineup(first_team, null, "")
		var ids: Array[String] = []
		var poses: Array[String] = []
		for b: Variant in (lu["batters"] as Array):
			ids.append((b as PlayerData).player_id)
		for po: Variant in (lu["positions"] as Array):
			poses.append(String(po))
		league.custom_lineup_ids[team_id] = ids
		league.custom_lineup_positions[team_id] = poses

	if force_auto or not league.custom_rotation_ids.has(team_id) or (league.custom_rotation_ids[team_id] as Array).is_empty():
		var sps: Array[PlayerData] = []
		for p: PlayerData in first_team:
			if p.is_pitcher() and p.pitcher_role == PlayerData.PitcherRole.STARTER:
				sps.append(p)
		sps.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.pitching_overall() > b.pitching_overall())
		var r_ids: Array[String] = []
		for sp: PlayerData in sps:
			if r_ids.size() >= 5:
				break
			r_ids.append(sp.player_id)
		league.custom_rotation_ids[team_id] = r_ids
