class_name Achievements
extends RefCounted
## 커리어 업적과 시즌 타이틀. 기준값은 이 게임의 한 시즌 리그 상위 기록(홈런 35~42, 탈삼진 246~305, 세이브 37~42)에 맞췄다.
## 저장: progress["achievements"] = {업적 이름: [달성 연도 글자, ...]}, progress["titles"] = ["2027 홈런왕", ...]

const TITLE_TICKETS := 3

## [이름, 종류, 기록, 목표, 성장 2배권]. 훈련권은 처음 달성할 때 한 번만 준다.
## season: 한 시즌, career: 통산, both: 홈런과 도루 둘 다, rate: 시즌이 끝난 뒤 규정을 채운 비율, game: 한 경기
const BATTER: Array[Array] = [
	["20홈런", "season", "hr", 20, 1], ["30홈런", "season", "hr", 30, 2], ["40홈런", "season", "hr", 40, 3], ["50홈런", "season", "hr", 50, 5],
	["150안타", "season", "h", 150, 1], ["200안타", "season", "h", 200, 4],
	["100타점", "season", "rbi", 100, 2], ["130타점", "season", "rbi", 130, 4],
	["20도루", "season", "sb", 20, 1], ["40도루", "season", "sb", 40, 3], ["60도루", "season", "sb", 60, 5],
	["20-20", "both", "", 20, 3], ["30-30", "both", "", 30, 4], ["40-40", "both", "", 40, 5],
	["3할 타자", "rate", "avg", 0.3, 2], ["3할 5푼", "rate", "avg", 0.35, 5],
	["사이클링 히트", "game", "", 1, 3], ["한 경기 3홈런", "game", "", 1, 3],
	["통산 100홈런", "career", "hr", 100, 2], ["통산 300홈런", "career", "hr", 300, 5],
	["통산 1000안타", "career", "h", 1000, 3], ["통산 2000안타", "career", "h", 2000, 5],
	["통산 100도루", "career", "sb", 100, 3],
]
const PITCHER: Array[Array] = [
	["10승", "season", "w", 10, 1], ["15승", "season", "w", 15, 3], ["20승", "season", "w", 20, 5],
	["150탈삼진", "season", "so", 150, 1], ["200탈삼진", "season", "so", 200, 3], ["250탈삼진", "season", "so", 250, 5],
	["20세이브", "season", "sv", 20, 1], ["30세이브", "season", "sv", 30, 3], ["40세이브", "season", "sv", 40, 5],
	["20홀드", "season", "hld", 20, 1], ["30홀드", "season", "hld", 30, 3], ["40홀드", "season", "hld", 40, 5],
	["평균자책 2점대", "rate", "era", 3.0, 2], ["평균자책 1점대", "rate", "era", 2.0, 5],
	["한 경기 10탈삼진", "game", "", 1, 1], ["한 경기 15탈삼진", "game", "", 1, 3],
	["완봉승", "game", "", 1, 2], ["노히트 노런", "game", "", 1, 5], ["퍼펙트게임", "game", "", 1, 5],
	["통산 100승", "career", "w", 100, 4], ["통산 1000탈삼진", "career", "so", 1000, 3], ["통산 2000탈삼진", "career", "so", 2000, 5],
	["통산 100세이브", "career", "sv", 100, 3],
]
## [타이틀, 기록, 단위]
const BATTER_TITLES: Array[Array] = [["홈런왕", "hr", "홈런"], ["타격왕", "avg", "타율"], ["타점왕", "rbi", "타점"], ["도루왕", "sb", "도루"], ["안타왕", "h", "안타"], ["득점왕", "r", "득점"]]
const PITCHER_TITLES: Array[Array] = [["다승왕", "w", "승"], ["탈삼진왕", "so", "탈삼진"], ["평균자책왕", "era", "평균자책"], ["세이브왕", "sv", "세이브"], ["홀드왕", "hld", "홀드"]]

const BULLPEN_ONLY := ["20세이브", "30세이브", "40세이브", "20홀드", "30홀드", "40홀드", "통산 100세이브"]
const STARTER_ONLY := ["10승", "15승", "20승", "150탈삼진", "200탈삼진", "250탈삼진", "평균자책 2점대", "평균자책 1점대", "한 경기 10탈삼진", "한 경기 15탈삼진", "완봉승", "노히트 노런", "퍼펙트게임", "통산 100승"]


static func table(p: PlayerData) -> Array[Array]:
	return PITCHER if p.is_pitcher() else BATTER


## 화면에 보일 업적: 내 보직으로 할 수 없는 것은 이미 이룬 것만 남긴다
static func visible_rows(st: CareerState) -> Array[Array]:
	if not st.player.is_pitcher():
		return BATTER
	var hidden: Array = BULLPEN_ONLY if st.player.pitcher_role == PlayerData.PitcherRole.STARTER else STARTER_ONLY
	return PITCHER.filter(func(row: Array) -> bool: return row[0] not in hidden or not years(st, row[0]).is_empty())


static func years(st: CareerState, key: String) -> Array:
	return (st.progress.get("achievements", {}) as Dictionary).get(key, [])


static func _line(st: CareerState, p: PlayerData) -> RefCounted:
	return st.league.get_pitching_line(p.player_id) if p.is_pitcher() else st.league.get_batting_line(p.player_id)


## 지금까지 쌓은 수. 통산은 끝난 시즌(progress)에 이번 시즌을 더한다. 오프시즌에는 이번 시즌이 이미 더해져 있다.
static func value(st: CareerState, row: Array) -> int:
	var line := _line(st, st.player)
	match row[1]:
		"season":
			return int(line.get(row[2]))
		"both":
			return mini(int(line.get("hr")), int(line.get("sb")))
		"career":
			return int(st.progress.get(row[2], 0)) + (int(line.get(row[2])) if st.stage == CareerState.Stage.PRO_SEASON else 0)
	return years(st, row[0]).size()


## 이번 시즌에 이미 받은 것(통산은 한 번이라도 받은 것)은 다시 주지 않는다
static func _open(st: CareerState, row: Array) -> bool:
	var got := years(st, row[0])
	return got.is_empty() if row[1] == "career" else str(st.league.season_year) not in got


static func reached(st: CareerState) -> Array[String]:
	var out: Array[String] = []
	for row: Array in table(st.player):
		if row[1] in ["season", "both", "career"] and value(st, row) >= int(row[3]) and _open(st, row):
			out.append(row[0])
	return out


## 한 경기 기록으로 이룬 것. 직접 하는 경기 중에는 today만, 경기가 끝나면 투수 등판 기록(app)도 본다.
static func game_feats(p: PlayerData, today: Dictionary, app: Dictionary = {}, complete := false) -> Array[String]:
	var out: Array[String] = []
	if not p.is_pitcher():
		var hr := int(today.get("hr", 0))
		var doubles := int(today.get("doubles", 0))
		var triples := int(today.get("triples", 0))
		if hr > 0 and doubles > 0 and triples > 0 and int(today.get("h", 0)) > hr + doubles + triples:
			out.append("사이클링 히트")
		if hr >= 3:
			out.append("한 경기 3홈런")
		return out
	var so := int(today.get("so", 0))
	if so >= 10: out.append("한 경기 10탈삼진")
	if so >= 15: out.append("한 경기 15탈삼진")
	if complete and int(app.get("outs", 0)) >= 27 and int(app.get("r", 1)) == 0:
		out.append("완봉승")
		if int(app.get("h", 1)) == 0:
			out.append("노히트 노런")
			if int(app.get("bf", 0)) == int(app.outs):
				out.append("퍼펙트게임")
	return out


static func unlock(st: CareerState, keys: Array[String]) -> void:
	var all: Dictionary = st.progress.get("achievements", {})
	for row: Array in table(st.player):
		if row[0] not in keys:
			continue
		var got: Array = all.get(row[0], [])
		var text: String = row[0]
		if got.is_empty():
			st.training_points += int(row[4])
			text += "  성장 2배권 +%d" % int(row[4])
			st.progress["achievement_unseen"] = true
		else:
			text += "  %d번째" % (got.size() + 1)
		got.append(str(st.league.season_year))
		all[row[0]] = got
		st.new_unlocks.append(text)
		st.add_log("[업적] " + text)
	st.progress["achievements"] = all


static func _rate_ok(st: CareerState, p: PlayerData) -> bool:
	var games := st.league.team_games_played(p.team_id)
	var line := _line(st, p)
	return games > 0 and (int(line.get("outs")) >= games * 3 if p.is_pitcher() else int(line.get("pa")) >= floori(games * 3.1))


static func _score(st: CareerState, p: PlayerData, key: String) -> float:
	var line := _line(st, p)
	if key in ["avg", "era"]:
		if not _rate_ok(st, p):
			return -INF
		return float(line.call(key)) if key == "avg" else -float(line.call(key))
	return float(line.get(key))


static func _text(key: String, score: float) -> String:
	if score == -INF:
		return "미달"
	return "%.3f" % score if key == "avg" else ("%.2f" % -score if key == "era" else str(int(score)))


## 타이틀별 내 순위. {title, unit, rank(0 = 순위 밖), mine, best, leader, gap}. 동률은 공동 순위.
static func race(st: CareerState) -> Array[Dictionary]:
	var me := st.player
	var out: Array[Dictionary] = []
	var peers: Array[PlayerData] = []
	for p: PlayerData in st.league.players.values():
		if p.is_pitcher() == me.is_pitcher() and p.team_id != "":
			peers.append(p)
	for t: Array in PITCHER_TITLES if me.is_pitcher() else BATTER_TITLES:
		var mine := _score(st, me, t[1])
		var counted: bool = mine > -INF and (mine > 0.0 or t[1] == "era")
		var rank := 1
		var best := -INF
		var leader: PlayerData = null
		for p in peers:
			var s := _score(st, p, t[1])
			if s > mine:
				rank += 1
			if s > best or (s == best and p == me):
				best = s
				leader = p
		var gap := ""
		if counted and leader != me:
			gap = ("%.3f" if t[1] == "avg" else "%.2f") % (best - mine) if t[1] in ["avg", "era"] else str(int(best - mine))
		out.append({"title": t[0], "unit": t[2], "rank": rank if counted else 0, "mine": _text(t[1], mine), "best": _text(t[1], best), "leader": leader, "gap": gap})
	return out


## 정규시즌이 끝났을 때 한 번: 비율 업적, 타이틀, 시상식 수상. 연차가 오르기 전에 불러야 신인왕이 맞는다.
static func close_season(st: CareerState) -> void:
	var me := st.player
	unlock(st, reached(st))
	if _rate_ok(st, me):
		var rates: Array[String] = []
		for row: Array in table(me):
			if row[1] == "rate" and _open(st, row):
				var v := float(_line(st, me).call(row[2]))
				if (v >= row[3] if row[2] == "avg" else v < row[3]):
					rates.append(row[0])
		unlock(st, rates)
	var won: Array[String] = []
	for r in race(st):
		if r.rank == 1:
			won.append(r.title)
	var awards := PostseasonManager.compute_season_awards(st.league)
	if awards.mvp.get("player_id", "") == me.player_id:
		won.append("MVP")
	if me.years_pro == 0 and awards.rookie.get("player_id", "") == me.player_id:
		won.append("신인왕")
	for glove: Dictionary in awards.golden_gloves.values():
		if glove.player_id == me.player_id and "골든글러브" not in won:
			won.append("골든글러브")
	var titles: Array = st.progress.get("titles", [])
	for name in won:
		var entry := "%d %s" % [st.league.season_year, name]
		if entry in titles:
			continue
		titles.append(entry)
		st.training_points += TITLE_TICKETS
		st.progress["achievement_unseen"] = true
		st.new_unlocks.append("%s  성장 2배권 +%d" % [name, TITLE_TICKETS])
		st.add_log("[수상] %s  성장 2배권 +%d" % [entry, TITLE_TICKETS])
	st.progress["titles"] = titles


## 홈에 보일 한 줄: 눈앞의 업적, 없으면 3위 안의 타이틀 경쟁. 시즌 초반에는 순위가 뜻이 없어 20경기부터 보여준다.
static func headline(st: CareerState) -> String:
	for row: Array in visible_rows(st):
		if row[1] in ["season", "both", "career"] and _open(st, row):
			var gap := int(row[3]) - value(st, row)
			if gap > 0 and gap <= maxi(2, int(row[3]) / 30):
				return "%s까지 %d" % [row[0], gap]
	if st.league.team_games_played(st.player.team_id) < 20:
		return ""
	var pick := {}
	for r in race(st):
		if r.rank > 0 and r.rank <= 3 and (pick.is_empty() or r.rank < pick.rank):
			pick = r
	if pick.is_empty():
		return ""
	return "%s %d위%s" % [pick.unit, pick.rank, "" if pick.rank == 1 else "  1위와 %s 차" % pick.gap]
