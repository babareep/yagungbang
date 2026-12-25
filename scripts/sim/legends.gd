class_name Legends
extends RefCounted
## 통산 순위, 프랜차이즈 스타, 영구결번. 리그 선수 전원의 통산을 구단별로 나눠 적는다.
## progress["book"] = {"year": 마지막으로 적은 시즌, "rows": {선수 ID: {"n": 이름, "p": 투수인지, "t": {구단 ID: [시즌, WAR, 기록 4개]}}}}
## 구단 ID가 ""이면 다른 팀에서 쌓은 몫. progress["numbers"] = [{team, no, name, line, year, mine}] 영구결번
## progress["mine"] = 은퇴한 내 선수들의 [row, number]. 다음 선수의 리그에도 이어진다

const BAT := [["h", "안타"], ["hr", "홈런"], ["rbi", "타점"], ["sb", "도루"], ["war", "WAR"]]
const ARM := [["w", "승리"], ["so", "탈삼진"], ["sv", "세이브"], ["hld", "홀드"], ["war", "WAR"]]
const STAR_YEARS := 7
const STAR_WAR := 30.0
const HONOR_YEARS := 10      # 한 팀에서만 뛴 선수의 영구결번
const HONOR_WAR := 45.0
const MOVED_YEARS := 7       # 팀을 옮긴 적이 있으면 그 구단에서 더 압도적이어야 한다
const MOVED_WAR := 60.0
const STAR_PAY := 1.15       # 원소속 구단이 프랜차이즈 스타에게 더 주는 몫
const ME := "CAREER_USER"
const FIRST_YEAR := 2027


static func keys(pitcher: bool) -> Array:
	return ARM if pitcher else BAT


## 예전 저장은 여기서 처음 만든다
static func book(st: CareerState) -> Dictionary:
	if not st.progress.has("book"):
		_start(st)
	return st.progress.book


# ---------------------------------------------------------------- 리그의 과거 만들기

static func _start(st: CareerState) -> void:
	var rows := {}
	var closed := st.league.season_year - (0 if st.stage == CareerState.Stage.OFFSEASON else 1)
	st.progress["book"] = {"year": closed, "rows": rows}
	if not st.progress.has("numbers"):
		st.progress["numbers"] = []
		_founders(st, rows)
		for old: Array in st.progress.get("mine", []):
			rows["OLD_%d" % rows.size()] = old[0]
			if not (old[1] as Dictionary).is_empty():
				st.progress.numbers.append(old[1])
	for p: PlayerData in st.league.players.values():
		if p == st.player or p.team_id.is_empty() or p.foreign_category != PlayerData.ForeignCategory.DOMESTIC or p.years_pro <= 0:
			continue
		rows[p.player_id] = _past(p)
	if st.player != null and closed >= FIRST_YEAR:
		rows[ME] = _my_past(st)
	_block_numbers(st)


## 지금 능력으로 짐작한 지난 기록. 선수 ID로 정하므로 언제 만들어도 같다
static func _past(p: PlayerData) -> Dictionary:
	var years := p.years_pro
	var full := years * 0.75 # 어릴 때는 덜 뛰었다
	var ovr := p.overall()
	var line: Array
	if p.is_pitcher():
		var starter := p.pitcher_role == PlayerData.PitcherRole.STARTER
		var ip := clampf((ovr - 48.0) * (8.0 if starter else 3.5), 0.0, 160.0 if starter else 65.0)
		var closer := p.pitcher_role == PlayerData.PitcherRole.CLOSER
		var war := (ovr - 58.0) * 0.25 * ip / (160.0 if starter else 90.0)
		line = [years, maxf(0.0, war) * full, ip / (15.0 if starter else 22.0) * full, ip * (0.55 + (p.stuff - 50) * 0.012) * full, (ip * 0.4 if closer else 0.0) * full, (0.0 if starter or closer else ip * 0.2) * full]
	else:
		var pa := clampf((ovr - 48.0) * 34.0, 0.0, 540.0)
		var h := pa * 0.89 * (0.2 + p.contact * 0.001)
		var hr := pa * maxf(0.0, p.power - 42.0) * 0.001
		line = [years, maxf(0.0, ovr - 59.0) * 0.27 * pa / 540.0 * full, h * full, hr * full, (h * 0.28 + hr * 1.4) * full, pa * maxf(0.0, p.speed - 56.0) * 0.0011 * full]
	var here := 1.0 if years < 9 or absi(p.player_id.hash()) % 10 < 5 else 0.4 # FA 자격을 얻은 선수의 절반은 팀을 옮긴 적이 있다
	var teams := {p.team_id: _share(line, here)}
	if here < 1.0:
		teams[""] = _share(line, 1.0 - here)
	return {"n": p.display_name, "p": p.is_pitcher(), "t": teams}


static func _share(line: Array, rate: float) -> Array:
	var out: Array = line.map(func(v: float) -> int: return roundi(v * rate))
	out[1] = snappedf(float(line[1]) * rate, 0.1)
	return out


## 예전 저장의 내 선수: 시즌마다 적어 둔 구단 이름으로 통산을 나눈다
static func _my_past(st: CareerState) -> Dictionary:
	var spent := {}
	var archive: Dictionary = st.progress.get("career_archive", {})
	for text: String in archive.values():
		for t: TeamData in st.league.teams:
			if text.begins_with(t.team_name):
				spent[t.team_id] = int(spent.get(t.team_id, 0)) + 1
	if spent.is_empty():
		return {"n": st.player.display_name, "p": st.player.is_pitcher(), "t": {}}
	var line: Array = [archive.size(), 0.0]
	for key: Array in keys(st.player.is_pitcher()).slice(0, 4):
		line.append(int(st.progress.get(key[0], 0)))
	# 지난 시즌의 WAR는 남아 있지 않아 통산 기록으로 짐작한다
	line[1] = line[2] * 0.12 + line[3] * 0.012 + (line[4] + line[5]) * 0.05 if st.player.is_pitcher() else line[2] * 0.012 + line[3] * 0.07 + line[5] * 0.02
	var teams := {}
	for id: String in spent:
		teams[id] = _share(line, float(spent[id]) / archive.size())
	return {"n": st.player.display_name, "p": st.player.is_pitcher(), "t": teams}


## 리그가 시작하기 전에 은퇴한 구단마다 두 명의 전설 (지어낸 이름)
static func _founders(st: CareerState, rows: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1982
	var names := KboNameGenerator.new(rng)
	for t: TeamData in st.league.teams:
		for pitcher: bool in [false, true]:
			var line: Array
			if not pitcher:
				var slugger := rng.randf() < 0.5
				line = [rng.randi_range(14, 19), 0.0, rng.randi_range(1650, 2450), rng.randi_range(240, 440) if slugger else rng.randi_range(60, 180), 0, rng.randi_range(20, 90) if slugger else rng.randi_range(150, 420)]
				line[4] = roundi(line[2] * 0.32 + line[3] * 1.4)
				line[1] = snappedf(line[2] * 0.014 + line[3] * 0.06 + line[5] * 0.02, 0.1)
			elif rng.randf() < 0.3:
				line = [rng.randi_range(12, 17), rng.randi_range(28, 40), rng.randi_range(40, 70), rng.randi_range(650, 950), rng.randi_range(240, 380), rng.randi_range(40, 130)]
			else:
				line = [rng.randi_range(13, 18), 0.0, rng.randi_range(115, 190), rng.randi_range(1150, 2050), rng.randi_range(0, 12), rng.randi_range(0, 10)]
				line[1] = snappedf(line[2] * 0.22 + line[3] * 0.012, 0.1)
			var row := {"n": names.korean_name(), "p": pitcher, "t": {t.team_id: line}}
			rows["OLD_%d" % rows.size()] = row
			if honor_team(row) != "":
				st.progress.numbers.append({"team": t.team_id, "no": rng.randi_range(1, 60), "name": row.n, "line": summary(row), "year": FIRST_YEAR - rng.randi_range(2, 20)})


## 영구결번은 아무도 달지 못한다. 달고 있던 동료는 새 번호를 받는다
static func _block_numbers(st: CareerState) -> void:
	var taken: Dictionary = st.league.gm_strategy.get_or_add("numbers", {})
	for row: Dictionary in st.progress.get("numbers", []):
		var list: Array = taken.get_or_add(row.team, [])
		if list.all(func(n: Variant) -> bool: return int(n) != int(row.no)):
			list.append(int(row.no))
	for id: String in taken:
		taken[id] = (taken[id] as Array).map(func(n: Variant) -> int: return int(n)) # 저장을 불러오면 소수가 된다
		for p: PlayerData in st.league.get_team_players(id):
			if p != st.player: # 뛰고 있는 내 번호는 바꾸지 않는다
				st.league.check_number(p)


# ---------------------------------------------------------------- 시즌을 마칠 때

static func close_year(st: CareerState) -> void:
	var data := book(st)
	var lg := st.league
	if int(data.year) >= lg.season_year:
		return
	var was_star := is_star(st)
	var ctx := SabermetricsEngine.build_context(lg)
	for p: PlayerData in lg.players.values():
		var line: RefCounted = (lg.season_pitching if p.is_pitcher() else lg.season_batting).get(p.player_id)
		if p.team_id.is_empty() or (p != st.player and (line == null or int(line.get("g")) == 0)):
			continue
		var row: Dictionary = data.rows.get_or_add(p.player_id, {"n": p.display_name, "p": p.is_pitcher(), "t": {}})
		var mine: Array = (row.t as Dictionary).get_or_add(p.team_id, [0, 0.0, 0, 0, 0, 0])
		mine[0] = int(mine[0]) + 1
		if line == null:
			continue
		var war := float(SabermetricsEngine.pitcher_metrics(line, ctx).war) + (int(line.get("sv")) + int(line.get("hld"))) / 25.0 if p.is_pitcher() else float(SabermetricsEngine.batter_metrics(line, p, ctx).war)
		mine[1] = snappedf(float(mine[1]) + war, 0.1)
		for i in 4:
			mine[i + 2] = int(mine[i + 2]) + int(line.get(keys(p.is_pitcher())[i][0]))
	data.year = lg.season_year
	if is_star(st) and not was_star:
		_tell(st, "%s의 프랜차이즈 스타가 됐습니다" % lg.get_team(st.player.team_id).team_name)


static func _tell(st: CareerState, text: String) -> void:
	st.new_unlocks.append(text)
	st.add_log("[기록] " + text)


## 다른 선수들이 은퇴한 뒤: 영구결번을 정하고, 순위에 오를 일이 없는 선수는 지운다
static func close_retired(st: CareerState) -> void:
	var rows: Dictionary = book(st).rows
	for id: String in rows.keys():
		var p := st.league.get_player(id)
		if p == null or p == st.player or p.roster_status != PlayerData.RosterStatus.RETIRED or rows[id].has("done"):
			continue
		if war_of(rows[id]) < 15.0:
			rows.erase(id)
			continue
		rows[id]["done"] = true
		var honor := _honor(st, p, rows[id])
		if not honor.is_empty():
			st.add_log("[영구결번] %s #%d %s · %s" % [st.league.get_team(honor.team).team_name, honor.no, honor.name, honor.line])
	_block_numbers(st)


static func _honor(st: CareerState, p: PlayerData, row: Dictionary) -> Dictionary:
	var id := honor_team(row)
	if id.is_empty():
		return {}
	var out := {"team": id, "no": p.jersey_number(), "name": row.n, "line": summary(row), "year": st.league.season_year}
	st.progress.numbers.append(out)
	return out


## 내 선수의 은퇴. 영구결번이면 그 내용을 돌려준다
static func retire_me(st: CareerState) -> Dictionary:
	var row: Dictionary = book(st).rows.get(ME, {})
	if row.is_empty() or row.has("done"):
		return {}
	row["done"] = true
	var honor := _honor(st, st.player, row)
	if not honor.is_empty():
		honor["mine"] = true
		st.add_log("[영구결번] %s #%d %s" % [st.league.get_team(honor.team).team_name, honor.no, honor.name])
	(st.progress.get_or_add("mine", []) as Array).append([row.duplicate(true), honor])
	return honor


## 이 선수의 번호를 영원히 비워 둘 구단. 없으면 ""
static func honor_team(row: Dictionary) -> String:
	var alone: bool = (row.t as Dictionary).size() == 1
	for id: String in row.t:
		var t: Array = row.t[id]
		if id != "" and (alone and int(t[0]) >= HONOR_YEARS and float(t[1]) >= HONOR_WAR or int(t[0]) >= MOVED_YEARS and float(t[1]) >= MOVED_WAR):
			return id
	return ""


# ---------------------------------------------------------------- 읽기

static func war_of(row: Dictionary) -> float:
	var sum := 0.0
	for t: Array in row.t.values():
		sum += float(t[1])
	return sum


static func summary(row: Dictionary) -> String:
	var parts := PackedStringArray()
	for i in 4:
		var sum := 0
		for t: Array in row.t.values():
			sum += int(t[i + 2])
		if sum >= [100, 50, 100, 50][i]:
			parts.append("%d%s" % [sum, "승" if row.p and i == 0 else keys(row.p)[i][1]])
	return " · ".join(parts)


## 통산 순위 한 줄씩 {id, name, v, on}. team_id를 주면 그 구단에서 쌓은 것만. 진행 중인 시즌도 더한다 (WAR는 시즌이 끝나야 더한다)
static func table(st: CareerState, pitcher: bool, key: int, team_id := "") -> Array[Dictionary]:
	var data := book(st)
	var lg := st.league
	var live := int(data.year) < lg.season_year
	var lines: Dictionary = lg.season_pitching if pitcher else lg.season_batting
	var slot := 1 if key == 4 else key + 2
	var field: String = keys(pitcher)[key][0]
	var out: Array[Dictionary] = []
	var ids: Array = data.rows.keys().filter(func(id: String) -> bool: return data.rows[id].p == pitcher)
	if live:
		ids.append_array(lines.keys().filter(func(id: String) -> bool: return not data.rows.has(id) and lg.get_player(id) != null and lg.get_player(id).is_pitcher() == pitcher))
	for id: String in ids:
		var row: Dictionary = data.rows.get(id, {})
		var p := lg.get_player(id)
		var v := 0.0
		for t: String in row.get("t", {}):
			if team_id.is_empty() or t == team_id:
				v += float(row.t[t][slot])
		if live and slot != 1 and p != null and lines.has(id) and (team_id.is_empty() or p.team_id == team_id):
			v += int(lines[id].get(field))
		if v > 0.0:
			out.append({"id": id, "name": row.n if not row.is_empty() else p.display_name, "v": v, "on": p != null and p.team_id != ""})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.v > b.v or a.v == b.v and a.id < b.id)
	return out


## 내 순위(0이면 기록 없음)와 바로 위 선수 {rank, v, above, gap, next: 따라잡으면 오르는 순위}
static func standing(rows: Array[Dictionary]) -> Dictionary:
	for i in rows.size():
		if rows[i].id == ME:
			var tie := i
			while tie > 0 and rows[tie - 1].v == rows[i].v:
				tie -= 1
			if tie == 0:
				return {"rank": 1, "v": rows[i].v, "above": "", "gap": 0.0, "next": 1}
			var up := tie - 1
			while up > 0 and rows[up - 1].v == rows[tie - 1].v:
				up -= 1
			return {"rank": tie + 1, "v": rows[i].v, "above": rows[tie - 1].name, "gap": rows[tie - 1].v - rows[i].v, "next": up + 1}
	return {"rank": 0, "v": 0.0, "above": "", "gap": 0.0, "next": 0}


## 경기를 마칠 때: 리그 10위 안이나 구단 3위 안에서 순위가 오르면 알린다. 1위에 처음 오르면 성장 2배권 3장
static func note_game(st: CareerState, line: Dictionary) -> void:
	var p := st.player
	if p.roster_status != PlayerData.RosterStatus.FIRST_TEAM:
		return
	var seen: Dictionary = st.progress.get_or_add("rank_seen", {})
	for key in 4:
		if int(line.get(keys(p.is_pitcher())[key][0], 0)) <= 0:
			continue
		for club: String in ["", p.team_id]:
			var rows := table(st, p.is_pitcher(), key, club)
			var now := standing(rows)
			var limit := 10 if club.is_empty() else 3
			var tag := "%s%d" % [club, key]
			if now.rank == 0 or now.rank > limit or now.rank >= int(seen.get(tag, limit + 1)):
				continue
			seen[tag] = now.rank
			var where := "리그" if club.is_empty() else st.league.get_team(club).short_name
			var text := "%s 통산 %s %d위  (%d)" % [where, keys(p.is_pitcher())[key][1], now.rank, now.v]
			if now.rank == 1:
				st.training_points += 3
				text += "  ·  성장 2배권 +3"
			_tell(st, text)


static var _line := ["", ""] # 홈 화면은 자주 다시 그려서 하루에 한 번만 계산한다


## 홈 화면 한 줄: 몇 개만 더 하면 순위가 오를 때
static func headline(st: CareerState) -> String:
	var stamp := "%d %s %s" % [st.get_instance_id(), st.service_day(), st.season_line(st.player)]
	if _line[0] != stamp:
		_line = [stamp, _headline(st)]
	return _line[1]


static func _headline(st: CareerState) -> String:
	var p := st.player
	for club: String in ["", p.team_id]:
		for key in 4:
			var now := standing(table(st, p.is_pitcher(), key, club))
			if now.rank > 1 and now.rank <= (21 if club.is_empty() else 6) and now.gap <= [5, 2, 4, 2][key]:
				return "%s 통산 %s %d위까지 %d" % ["리그" if club.is_empty() else "구단", keys(p.is_pitcher())[key][1], now.next, now.gap]
	return ""


# ---------------------------------------------------------------- 프랜차이즈 스타

## 지금 그 구단에서 뛰는 프랜차이즈 스타 전부. 맨 앞이 간판이다
static func stars(st: CareerState, team_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: Dictionary = book(st).rows
	for p: PlayerData in st.league.get_team_players(team_id):
		var t: Array = (rows.get(p.player_id, {}) as Dictionary).get("t", {}).get(team_id, [])
		if not t.is_empty() and int(t[0]) >= STAR_YEARS and float(t[1]) >= STAR_WAR:
			out.append({"id": p.player_id, "name": p.display_name, "years": int(t[0]), "war": float(t[1])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.war > b.war)
	return out


static func is_star(st: CareerState) -> bool:
	var here := my_club(st)
	return here[0] >= STAR_YEARS and here[1] >= STAR_WAR


## 지금 구단에서 보낸 [시즌, WAR]
static func my_club(st: CareerState) -> Array:
	var t: Array = (book(st).rows.get(ME, {}) as Dictionary).get("t", {}).get(st.player.team_id, [0, 0.0])
	return [int(t[0]), float(t[1])]
