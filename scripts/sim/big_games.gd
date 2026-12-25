class_name BigGames
extends RefCounted
## 특별한 경기: 내가 나가는 날 가운데 이야기가 있는 경기. 직접 뛰어 목표를 이루면 성장 2배권을 더 준다.

const TICKETS := 3


## 오늘이 특별한 경기면 {kind, title, goal(글), check(판정 이름)}, 아니면 빈 사전
static func today(mgr: CareerManager) -> Dictionary:
	var st := mgr.state
	var me := st.player
	if st.stage != CareerState.Stage.PRO_SEASON or me.roster_status != PlayerData.RosterStatus.FIRST_TEAM:
		return {}
	var match_day := mgr.get_today_match()
	if not match_day.ok:
		return {}
	var game: Dictionary = match_day.game
	var opp: String = game.away if game.home == me.team_id else game.home
	var starter := me.is_pitcher() and me.pitcher_role == PlayerData.PitcherRole.STARTER

	var streak := int(st.progress.get("streak", 0)) + 1
	if streak % (3 if starter else 5) == 0:
		if me.is_pitcher():
			return {"kind": "streak", "title": "%d경기 연속 무자책 도전" % streak, "goal": "무자책", "check": "no_er"}
		return {"kind": "streak", "title": "%d경기 연속 안타 도전" % streak, "goal": "안타 1개", "check": "hit"}

	var fight := _rank_fight(st, opp)
	if fight != "":
		return {"kind": "rank", "title": fight, "goal": "팀 승리", "check": "win"}

	var other := st.rival()
	# 라이벌 팀과는 연전의 첫 경기만. 선발은 닷새에 한 번이라 어느 경기든 센다
	if other != null and other.team_id == opp and (starter or not _met_yesterday(st, opp)):
		var title := "라이벌 %s 맞대결" % other.display_name
		if starter:
			return {"kind": "rival", "title": title, "goal": "6이닝 3자책 이하", "check": "qs"}
		if me.is_pitcher():
			return {"kind": "rival", "title": title, "goal": "무자책", "check": "no_er"}
		return {"kind": "rival", "title": title, "goal": "안타 2개나 홈런", "check": "two_hits"}
	return {}


static func _met_yesterday(st: CareerState, opp: String) -> bool:
	for index: int in st.league.schedule_by_day.get(st.league.current_day - 1, []):
		var g: Dictionary = st.league.schedule[index]
		if st.player.team_id in [g.home, g.away] and opp in [g.home, g.away]:
			return true
	return false


## 40경기 뒤의 1·2위 맞대결, 막판 30경기에 2경기 차 안에서 붙은 이웃 순위(6위까지) 맞대결
static func _rank_fight(st: CareerState, opp: String) -> String:
	var played := st.league.team_games_played(st.player.team_id)
	if played < 40 or _met_yesterday(st, opp):
		return ""
	var rows := st.league.get_standings()
	var mine := rows.find_custom(func(r: Dictionary) -> bool: return r.team_id == st.player.team_id)
	var theirs := rows.find_custom(func(r: Dictionary) -> bool: return r.team_id == opp)
	if absi(mine - theirs) != 1:
		return ""
	if mini(mine, theirs) == 0:
		return "1·2위 맞대결"
	if played >= 114 and maxi(mine, theirs) < 6 and absf(float(rows[mine].gb) - float(rows[theirs].gb)) <= 2.0:
		return "%d·%d위 맞대결" % [mini(mine, theirs) + 1, maxi(mine, theirs) + 1]
	return ""


static func cleared(big: Dictionary, line: Dictionary, won: bool) -> bool:
	match big.get("check", ""):
		"hit": return int(line.get("h", 0)) >= 1
		"two_hits": return int(line.get("h", 0)) >= 2 or int(line.get("hr", 0)) >= 1
		"no_er": return int(line.get("outs", 0)) > 0 and int(line.get("er", 0)) == 0
		"qs": return int(line.get("outs", 0)) >= 18 and int(line.get("er", 0)) <= 3
		"win": return won
	return false


## 연속 안타(타자)·연속 무자책 등판(투수). 직접 뛴 경기와 자동 경기 모두 센다. 타수 없이 볼넷만 얻은 날은 그대로 둔다.
static func note(st: CareerState, line: Dictionary) -> void:
	var good := int(line.get("h", 0)) > 0
	if st.player.is_pitcher():
		if int(line.get("outs", 0)) + int(line.get("bf", 0)) == 0:
			return
		good = int(line.get("er", 0)) == 0
	elif not good and int(line.get("ab", 0)) == 0:
		return
	st.progress["streak"] = int(st.progress.get("streak", 0)) + 1 if good else 0
