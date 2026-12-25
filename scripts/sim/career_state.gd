class_name CareerState
extends RefCounted
## 선수 커리어 모드 전체 런타임 상태 (드래프트/대학/프로 1·2군/징계/재산/구단관계/우승 이력).

enum Stage {
	CREATE,
	DRAFT_OFFER,
	COLLEGE,
	PRO_SEASON,
	OFFSEASON,
}

var stage: Stage = Stage.CREATE
## 세대를 넘어 보존할 내역과 이번 선수의 성장 이력. 예전 세이브는 빈 이력으로 시작한다.
var progress: Dictionary = {}
var manager_trust := 50
var form_days := 0
var selected_style := ""
var retired := false
var new_unlocks: Array[String] = [] # 방금 이룬 업적·타이틀. 화면이 보여준 뒤 비운다 (저장하지 않는다)

const STYLES := {
	"파이어볼러": ["velocity", "stuff", "구속·구위", "최고 구속 +2 km/h"],
	"닥터K": ["velocity", "movement", "구속·변화", "헛스윙 기회 +5%"],
	"마술사": ["movement", "control", "변화·제구", "변화량 +5%"],
	"컨트롤 아티스트": ["control", "composure", "제구·위기", "제구 반경 -8%"],
	"이닝이터": ["stamina", "control", "체력·제구", "투구 소모 -10%"],
}
## 타자 유형: [스탯1, 스탯2, 조건 글, 효과 글, 경기 중 +2 되는 스탯]
const BATTER_STYLES := {
	"파워히터": ["power", "contact", "파워·컨택", "경기 중 파워 +2", "power"],
	"교타자": ["contact", "eye", "컨택·선구", "경기 중 컨택 +2", "contact"],
	"선구왕": ["eye", "speed", "선구·주루", "경기 중 선구 +2", "eye"],
	"해결사": ["clutch", "power", "클러치·파워", "득점권 컨택·파워 +2", "clutch"],
}


func styles() -> Dictionary:
	return STYLES if player.is_pitcher() else BATTER_STYLES


func unlocked(key: String) -> bool:
	var all := styles()
	return all.has(key) and int(player.get(all[key][0])) > 80 and int(player.get(all[key][1])) > 80


func active_style() -> String:
	if unlocked(selected_style):
		return selected_style
	for key: String in styles():
		if unlocked(key):
			return key
	return ""


func change_form() -> void:
	form_days = 3 + maxi(0, ceili((player.height_cm - 175) / 5.0))
	add_log("새 폼 적응 %d일 · 경기 능력치 -1" % form_days)


func rival() -> PlayerData:
	var other := league.get_player(String(progress.get("rival", "")))
	if other != null and other.team_id != player.team_id and not other.team_id.is_empty():
		return other
	other = null
	var best := INF
	for candidate: PlayerData in league.players.values():
		if candidate.team_id == player.team_id or candidate.team_id.is_empty() or candidate.position != player.position or candidate.role != player.role:
			continue
		var diff := absf(candidate.overall() - player.overall())
		if player.is_pitcher() and candidate.pitcher_role != player.pitcher_role:
			diff += 100.0
		if diff < best:
			other = candidate
			best = diff
	if other:
		progress.rival = other.player_id
	return other


func season_line(p: PlayerData) -> String:
	if p.is_pitcher():
		var pl := league.get_pitching_line(p.player_id)
		return "%s   %d승   %dK   ERA %s" % [p.display_name, pl.w, pl.so, "%.2f" % pl.era() if pl.outs else "—"]
	var bl := league.get_batting_line(p.player_id)
	return "%s   타율 %.3f   %d홈런   %d타점" % [p.display_name, bl.avg(), bl.hr, bl.rbi]


func competition() -> Dictionary:
	var best: PlayerData
	for peer in league.get_team_players(player.team_id, PlayerData.RosterStatus.FIRST_TEAM):
		if peer == player or peer.is_pitcher() != player.is_pitcher() or peer.is_injured(): continue
		if player.is_pitcher():
			if peer.pitcher_role != player.pitcher_role: continue
		elif peer.position != player.position: continue
		if best == null or peer.overall() > best.overall(): best = peer
	var edge := (manager_trust - 50) * 0.2
	if best: edge += clampf(player.overall() - best.overall(), -4.0, 4.0)
	var rank := 1 if edge >= 5 else (-1 if edge <= -5 else 0)
	return {"rank":rank,"peer":best,"label":["경쟁 중","우위","추격 중"][posmod(rank,3)]}


func coach_cell() -> int:
	var data: Dictionary = progress.get("locations", {})
	var chosen := -1
	var worst := 0.0
	for i in 9:
		var n := int(data.get("ab"+str(i), 0))
		if n < 8: continue
		var rate := (float(data.get("h"+str(i),0)) + 2.0) / (n + 8.0)
		var gap := rate - 0.25 if player.is_pitcher() else 0.25 - rate
		if gap > worst:
			worst = gap
			chosen = i
	return chosen


const RECORD_EFFECTS := {
	"탈삼진 머신":"200K · 헛스윙 +2%p", "철완":"200이닝 · 소모 -5%", "불패의 에이스":"20승 · 컨디션 +1",
	"수호신":"30세이브 · 헛스윙 +1%p", "필승조":"25홀드 · 소모 -3%",
	"안타 제조기":"180안타 · 컨택 +1", "장타 본능":"40홈런 · 파워 +1", "찬스 메이커":"100타점 · 득점권 선구 +1"
}

func goal_options() -> Array:
	if not player.is_pitcher(): return [["h","안타",100],["hr","홈런",25],["rbi","타점",80]]
	if player.pitcher_role == PlayerData.PitcherRole.STARTER: return [["so","탈삼진",120],["w","승리",12],["outs","이닝",450]]
	return [["so","탈삼진",55],["hld","홀드",15],["sv","세이브",20]]


func season_goal() -> Dictionary:
	var year := str(league.season_year)
	var options := goal_options()
	var opt: Array = progress.get("goal_"+year,options[0])
	var line := league.get_pitching_line(player.player_id).to_dict() if player.is_pitcher() else league.get_batting_line(player.player_id).to_dict()
	var value := int(line.get(opt[0],0))
	var unit := 3 if opt[0] == "outs" else 1
	return {"opt":opt,"value":value,"paid":progress.has("won_"+year),"text":"%s %d/%d" % [opt[1],value/unit,int(opt[2])/unit]}


func check_records() -> void:
	var goal := season_goal()
	if not goal.paid and goal.value >= int(goal.opt[2]):
		var title := "시즌 목표  "+str(goal.text)+"  ·  훈련 2배권 +3"
		progress["won_"+str(league.season_year)] = title
		progress["goal_"+str(league.season_year)] = goal.opt
		training_points += 3
		add_log(title)
	Achievements.unlock(self, Achievements.reached(self))
	var records: Dictionary
	if player.is_pitcher():
		var line := league.get_pitching_line(player.player_id)
		records = {"탈삼진 머신": line.so >= 200, "철완": line.outs >= 600, "불패의 에이스": line.w >= 20, "수호신": line.sv >= 30, "필승조": line.hld >= 25}
	else:
		var line := league.get_batting_line(player.player_id)
		records = {"안타 제조기": line.h >= 180, "장타 본능": line.hr >= 40, "찬스 메이커": line.rbi >= 100}
	for key: String in records:
		if records[key] and not acquired_traits.has(key):
			acquired_traits.append(key)
			add_log("시즌 기록 달성 · %s 획득" % key)


func close_career_year() -> void:
	var archive: Dictionary = progress.get("career_archive", {})
	archive[str(league.season_year)] = "%s  ·  %s  ·  보너스 %d만원" % [league.get_team(player.team_id).team_name, season_line(player), int(progress.get("bonus_"+str(league.season_year),0))/10000]
	progress["career_archive"] = archive
	check_records()
	var line := league.get_pitching_line(player.player_id).to_dict() if player.is_pitcher() else league.get_batting_line(player.player_id).to_dict()
	for key: String in line:
		progress[key] = int(progress.get(key, 0)) + int(line[key])
	var other := rival()
	if other:
		var comparison := rival_score(other)
		var results: Dictionary = progress.get("rival_years",{})
		results[str(league.season_year)] = comparison
		progress.rival_years = results
		add_log("%d 시즌 · %s / %s" % [league.season_year, season_line(player), season_line(other)])
	var age := player.age - (2 if player.innate_trait == "LATE_BLOOMER" else 0)
	if age < 32:
		return
	var loss := 2 if age >= 35 else 1
	for key: String in PlayerTalent.role_stats(player):
		player.set(key, maxi(1, int(player.get(key)) - loss))
	add_log("%d세 · 주요 능력치 -%d" % [player.age, loss])
	if player.overall() < 55.0:
		retired = true
		var honors := (int(progress.w) >= 150 or int(progress.so) >= 2000 or int(progress.sv) >= 250) if player.is_pitcher() else (int(progress.h) >= 2000 or int(progress.hr) >= 300)
		var stats := "%d승 · %dK · %d세이브" % [progress.w, progress.so, progress.sv] if player.is_pitcher() else "%d안타 · %d홈런" % [progress.h, progress.hr]
		progress.retirement = "%s 은퇴 · 통산 %s" % [player.display_name, stats]
		if honors:
			var hall: Array = progress.get("hall", [])
			hall.append(progress.retirement)
			progress.hall = hall
			progress.retirement += " · 명예의 전당 헌액"
		add_log(progress.retirement)

var player: PlayerData = null
var league: LeagueState = null
var season_sim: SeasonSimulator = null

# 드래프트 / 대학 진학 분기
var draft_team_id: String = ""
var draft_round: int = 0 # 0 = 미지명, 1~10 = 지명 라운드
var went_to_college: bool = false
var college_year: int = 1 # 1~4학년
var college_semester: int = 1 # 1=봄, 2=가을
var college_mvps: int = 0

# 커리어 운영 지표 (프로스피 스피리츠 스타일 육성 파라미터 포함)
var career_season_no: int = 1
var club_relation: int = 65 # 0~100
var personal_cash_krw: int = 30_000_000
var suspension_games: int = 0
var fa_value_mult: float = 1.00
var training_points: int = 5 # 보유한 만큼 훈련 1회당 성장량 2배
var training_xp: Dictionary = {} # 능력치 이름 -> 다음 +1까지의 진행도(0~100)
var faced_pitchers: Dictionary = {} # 내 타자가 상대한 투수: 선수 ID -> 타석 수 (많이 상대할수록 투구 성향이 보인다)
var pitch_lessons: Dictionary = {} # 배우는 중인 구종: 구종 번호 -> {"mentor": 선수 ID, "xp": 0~1}
var hidden_talent: String = "" # 아직 밝혀지지 않은 재능 (비어 있으면 모두 공개)
var hidden_reps: int = 0 # 숨은 재능과 관련된 훈련을 한 횟수
var championships_won: int = 0
var is_starter_lineup: bool = false

# 프로스피 스피리츠 스타일 육성 상태
var stamina_energy: int = 88 # 0~100 (연습 시 소모, 휴식 시 회복)
var acquired_traits: Array[String] = []
var active_mission: Dictionary = {"code": "HIT_1", "desc": "안타 1개 이상 기록", "reward_pts": 25}
var missions_completed: int = 0

# 직접 플레이 경기
var match_token: int = 0 # 진행 중인 경기의 번호 (0 = 없음). 같은 번호의 경기 저장만 이어할 수 있다
var match_speed: int = 4 # 마지막에 고른 우리 팀 공격 배속

var pending_fa_offers: Array[Dictionary] = []
var pending_salary_offer_krw: int = 0
var history_log: Array[String] = []


func match_condition() -> int:
	# 컨디션은 기력으로만 정한다: 20 미만 절부진, 40 미만 부진, 70 미만 보통, 그 위는 호조. 절호조(5)는 쓰지 않는다
	return 1 + int(stamina_energy >= 20) + int(stamina_energy >= 40) + int(stamina_energy >= 70)


func condition_bonus() -> int:
	return [-3, -1, 0, 1, 3][match_condition() - 1]


func condition_label() -> String:
	match match_condition():
		5:
			return "★ 절호조"
		4:
			return "▲ 호조"
		3:
			return "● 보통"
		2:
			return "▼ 부진"
		_:
			return "✕ 절부진"


func add_log(msg: String) -> void:
	history_log.append(msg)
	if history_log.size() > 120:
		history_log = history_log.slice(history_log.size() - 120)


func recent_form() -> int:
	var recent: Array = progress.get("recent_games", [])
	if recent.size() < 3:
		return 0
	var total := 0
	for value: Variant in recent:
		total += int(value)
	return clampi(roundi(float(total) / recent.size()), -2, 2)


func rival_score(opponent: PlayerData) -> String:
	var stats: Array
	var label: String
	if player.is_pitcher():
		var mine := league.get_pitching_line(player.player_id)
		var rival_line := league.get_pitching_line(opponent.player_id)
		if player.pitcher_role == PlayerData.PitcherRole.STARTER:
			stats = [mine.so,rival_line.so]
			label = "탈삼진"
		else:
			stats = [mine.hld+mine.sv,rival_line.hld+rival_line.sv]
			label = "홀드+세이브"
	else:
		stats = [league.get_batting_line(player.player_id).h,league.get_batting_line(opponent.player_id).h]
		label = "안타"
	return "라이벌 %s   ·   %s   나 %d : %d   %s" % [opponent.display_name,label,stats[0],stats[1],"우세" if stats[0]>stats[1] else ("동률" if stats[0]==stats[1] else "열세")]


func versus_line(opponent: PlayerData) -> String:
	var row: Dictionary = progress.get("versus", {}).get(opponent.player_id, {})
	if row.is_empty():
		return ""
	var ab := int(row.ab)
	var hits := int(row.h)
	var badge := "상대 전적"
	if ab >= 8:
		var avg := float(hits) / ab
		if (avg >= 0.375 if player.is_pitcher() else avg <= 0.125):
			badge = "천적"
		elif (avg <= 0.125 if player.is_pitcher() else avg >= 0.375):
			badge = "우세"
	return "%s  %d타수 %d안타 · %d홈런 · %dK" % [badge, ab, hits, int(row.hr), int(row.k)]

# 연봉의 0.1% 단위. 안타·삼진 구간은 최고 단계만 지급한다.
func award_game(game: Dictionary, rows: Dictionary, apps: Array) -> String:
	var year := str(league.season_year)
	var key := year + "/" + str(game.game_id)
	if game.get("played", false) or progress.get("paid_game", "") == key:
		return ""
	var totals := {"h":0,"hr":0,"k":0,"SINGLE":0,"DOUBLE":0,"TRIPLE":0}
	for row: Dictionary in rows.values():
		for metric: String in totals:
			totals[metric] += int(row.get(metric, 0))
	var today := {"so":totals.k,"hr":totals.hr,"doubles":totals.DOUBLE,"triples":totals.TRIPLE,"h":totals.h}
	var mine: Array = apps.filter(func(app: Dictionary) -> bool: return app.p == player)
	Achievements.unlock(self, Achievements.game_feats(player, today, mine[0] if mine else {}, apps.size() == 1))
	var awards := {}
	if player.is_pitcher():
		if totals.k >= 10:
			awards["두 자릿수 탈삼진"] = 10
		elif totals.k >= 5:
			awards["5K"] = 4
		for app: Dictionary in apps:
			if app.p != player:
				continue
			if app.outs >= 27 and app.r == 0:
				awards["완봉"] = 20
			elif app.outs >= 18 and app.er <= 3:
				awards["QS"] = 6
			elif app.outs >= 3 and app.r == 0 and player.pitcher_role != PlayerData.PitcherRole.STARTER:
				awards["무실점 구원"] = 2
	else:
		if totals.h >= 3:
			awards["%d안타" % totals.h] = 4
		elif totals.h == 2:
			awards["멀티히트"] = 2
		if totals.hr > 0:
			awards["홈런 %d개" % totals.hr] = 3 * totals.hr
			if totals.SINGLE and totals.DOUBLE and totals.TRIPLE:
				awards["사이클링 히트"] = 30
	if awards.is_empty():
		return ""
	var records: Dictionary = progress.get("milestones",{})
	for title: String in awards:
		var group := "홈런" if title.begins_with("홈런 ") else title
		records[group] = int(records.get(group,0)) + (int(totals.hr) if group == "홈런" else 1)
	progress["milestones"] = records
	var units := 0
	for amount: int in awards.values():
		units += amount
	var cash := maxi(1, roundi(player.annual_salary_krw * units / 10000000.0)) * 10000
	personal_cash_krw += cash
	progress["paid_game"] = key
	progress["bonus_"+year] = int(progress.get("bonus_"+year,0)) + cash
	var msg := "%s  +%d만원" % [" · ".join(awards.keys()), cash/10000]
	add_log("[성과급] " + msg)
	var ledger: Array = progress.get("ledger", [])
	ledger.push_front(KboCalendar.format_date(league.season_year,int(game.day)) + "  " + msg)
	ledger.resize(mini(ledger.size(), 60))
	progress["ledger"] = ledger
	return msg


const SERVICES := ["회복 관리  기력 +25", "개인 코치  성장 2배권 3장", "전력 분석  다음 정규시즌 출전 능력치 +1"]
func service_price(index: int) -> int:
	return maxi(3000, player.annual_salary_krw / 10000) * [50, 100, 40][index]

func service_day() -> String:
	return "%d/%d" % [league.season_year, league.current_day]

func service_available(index: int) -> bool:
	if index == 2 and (progress.get("scouted",false) or SupportTeam.grade(self,"analyst") > 0):
		return false
	return personal_cash_krw >= service_price(index) and progress.get("service"+str(index),"") != service_day() and (index != 0 or stamina_energy < 100)

func purchase(index: int) -> void:
	if not service_available(index):
		return
	spend(SERVICES[index],service_price(index))
	progress["service"+str(index)] = service_day()
	if index == 0:
		stamina_energy = mini(100, stamina_energy+25)
	elif index == 1:
		training_points += 3
	else:
		progress["scouted"] = true


func spend(what: String, amount: int) -> void:
	personal_cash_krw -= amount
	var entry := "[지출] %s  -%d만원" % [what,amount/10000]
	add_log(entry)
	var ledger: Array = progress.get("ledger",[])
	ledger.push_front(KboCalendar.format_date(league.season_year,league.current_day)+"  "+entry)
	ledger.resize(mini(ledger.size(),60))
	progress.ledger = ledger
