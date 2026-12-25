class_name CareerManager
extends RefCounted
## 선수 커리어 모드 엔진:
## - 신인 드래프트 + 지명 포기 대학 진학(4년제 / 2학년 종료 얼리 드래프트) 분기
## - 2군 출발 -> 1군 콜업 -> 주전 -> 연봉 협상 -> FA 이적/잔류 -> 한국시리즈 우승 도전
## - 유저 능동적 사건 유발 시스템 5종 (즉각 리스크 & 리턴 반영)
## - 본인 타석/등판 3D 정밀 조작 결과 반영

const TRAIN_REP_COST: int = 3 # 훈련 1회당 기력
const PITCH_USE_GAIN: float = 0.05 # 경기에서 한 번 던질 때마다 그 구종 가치에 쌓이는 양 (60 넘으면 능력치처럼 느려진다)
const COLLEGE_GROWTH: float = 0.5 # 대학 한 학기 성장 배율
const DAILY_RECOVERY: int = 30 # 하루가 지날 때 회복하는 체력

var state: CareerState = CareerState.new()
var event_engine: ScenarioEventEngine = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	event_engine = ScenarioEventEngine.new(_rng.randi() + 13)


# =====================================================================
# 1. 캐릭터 생성 및 신인 드래프트 (지명 포기 -> 대학 진학 분기 지원)
# =====================================================================

func create_player_and_draft(
	p_name: String,
	is_pitcher: bool,
	pos_or_slot: String,
	archetype: String,
	seed_value: int = 0,
	origin: Dictionary = {} # PlayerTalent.roll_body() + "trait". 비우면 평균적인 몸
) -> Dictionary:
	var s: int = seed_value if seed_value != 0 else _rng.randi_range(1000, 999999)
	var hall: Array = state.progress.get("hall", [])
	var inherited := state.retired
	var legacy: Dictionary = state.progress.get("research", {})
	var mine: Array = state.progress.get("mine", [])
	state = CareerState.new()
	state.progress.hall = hall
	state.progress["mine"] = mine
	if inherited:
		state.training_points += 3
		state.add_log("계승 · 성장 2배 훈련권 3장")
	state.league = SeasonSimulator.create_new_league(s, 2027)
	state.season_sim = SeasonSimulator.new(state.league, s + 55)
	Legends.book(state)

	var p: PlayerData = PlayerData.new()
	p.player_id = "CAREER_USER"
	p.display_name = p_name if not p_name.strip_edges().is_empty() else "이정후보"
	p.age = 19
	p.nationality = "KOR"
	p.foreign_category = PlayerData.ForeignCategory.DOMESTIC
	p.years_pro = 0
	p.fa_years_accrued = 0
	p.annual_salary_krw = 30_000_000
	p.potential = _rng.randi_range(84, 96)
	p.work_ethic = 75
	p.greed = 55
	p.peak_age = 29

	if is_pitcher:
		p.role = PlayerData.RoleType.PITCHER
		p.position = "P"
		p.pitcher_role = PlayerData.PitcherRole.STARTER if pos_or_slot == "SP" else PlayerData.PitcherRole.MIDDLE
		p.velocity = 56
		p.control = 54
		p.stuff = 55
		p.movement = 55
		p.stamina = 76 if pos_or_slot == "SP" else 56
		p.composure = 56
		p.fielding = 55
		match archetype:
			"POWER":
				p.velocity += 10
				p.stuff += 6
			"CONTROL":
				p.control += 10
				p.composure += 6
			_:
				p.stuff += 4
				p.movement += 8
				p.control += 4
		p.pitch_repertoire = [
			PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, int(round(p.pitching_overall()))),
			PitchTypeData.create_preset(PitchTypeData.PitchCategory.CURVEBALL, int(round(p.pitching_overall())) - 6),
		]
		if inherited:
			for key: String in legacy:
				if not legacy[key].has("signature"):
					continue
				var cat := int(key) as PitchTypeData.PitchCategory
				if PitchLessons.find_pitch(p, cat) == null:
					p.pitch_repertoire.append(PitchTypeData.create_preset(cat, PitchLessons.START_GRADE))
				var record := PitchLessons.research_record(state, cat)
				record["trained"] = true
				state.add_log("계승 · %s의 비법을 전수받았습니다. 연구 효율 +10%%" % legacy[key].signature)
	else:
		p.role = PlayerData.RoleType.BATTER
		p.position = pos_or_slot
		p.contact = 55
		p.power = 52
		p.eye = 52
		p.speed = 58
		p.fielding = 56
		p.clutch = 55
		match archetype:
			"POWER":
				p.power += 11
				p.contact += 3
			"CONTACT":
				p.contact += 10
				p.eye += 6
			_:
				p.speed += 9
				p.fielding += 8
				p.contact += 5

	state.player = p
	if not origin.is_empty():
		PlayerTalent.apply_origin(state, origin)
	return run_rookie_draft(false)


## 신인 드래프트 실행 (고졸 첫 드래프트는 중하위 라운드 또는 미지명 확률 포함, 대학 육성 후 재도전 시 상위 라운드 대폭 상승)
func run_rookie_draft(is_college_redraft: bool) -> Dictionary:
	var p: PlayerData = state.player
	var ovr: float = p.overall()
	var teams: Array[TeamData] = state.league.teams
	var picked_team: TeamData = teams[_rng.randi_range(0, teams.size() - 1)]

	var draft_round: int = 0
	if not is_college_redraft:
		# 고졸: 능력치에 따라 3~10라운드 지명 또는 미지명(15%) -> 대학 진학 분기 유도
		if _rng.randf() < 0.15 and ovr < 62.0:
			draft_round = 0
		else:
			draft_round = clampi(int(round(11.0 - (ovr - 48.0) * 0.45)) + _rng.randi_range(-1, 2), 2, 10)
	else:
		# 대학 육성(얼리/4년제) 후 재도전: OVR 상승과 전국대회 수상 반영 -> 1~4라운드 상위 지명
		var bonus: float = float(state.college_mvps) * 2.5 + float(state.college_year) * 0.8
		draft_round = clampi(int(round(6.0 - (ovr + bonus - 56.0) * 0.28)), 1, 6)

	state.draft_round = draft_round
	state.draft_team_id = picked_team.team_id if draft_round > 0 else ""
	state.stage = CareerState.Stage.DRAFT_OFFER

	var msg: String = ""
	if draft_round == 0:
		msg = "[신인 드래프트] 아쉽게도 프로 구단의 지명을 받지 못했습니다(미지명). 대학 진학으로 재도전할 수 있습니다!"
	else:
		var bonus_krw: int = maxi(30_000_000, (11 - draft_round) * 35_000_000)
		msg = "[신인 드래프트] %s 구단 %d라운드 지명! (예상 계약금 %s) — 입단 수락 또는 지명 포기 후 대학 진학을 선택하세요." % [
			picked_team.team_name, draft_round, UiThemeHelper.format_krw_eok(bonus_krw),
		]
	state.add_log(msg)
	return {"round": draft_round, "team_id": state.draft_team_id, "message": msg}


func accept_draft_offer() -> Dictionary:
	if state.draft_round <= 0 or state.draft_team_id.is_empty():
		return {"ok": false, "reason": "미지명 상태에서는 입단할 수 없습니다. 대학 진학을 선택하세요!"}
	var p: PlayerData = state.player
	var signing_bonus: int = maxi(30_000_000, (11 - state.draft_round) * 35_000_000)
	state.personal_cash_krw += signing_bonus
	p.team_id = state.draft_team_id
	p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
	p.annual_salary_krw = 30_000_000
	state.league.add_player(p)
	state.league.user_team_id = state.draft_team_id
	state.league.auto_manage_user_team = true
	state.stage = CareerState.Stage.PRO_SEASON
	state.club_relation = 68
	state.rival()
	roll_next_mission()

	var t: TeamData = state.league.get_team(state.draft_team_id)
	var msg: String = "%s 구단 %d라운드 입단 계약 완료! (계약금 %s) 2군 퓨처스리그에서 프로 커리어를 시작합니다." % [
		t.team_name if t != null else state.draft_team_id,
		state.draft_round,
		UiThemeHelper.format_krw_eok(signing_bonus),
	]
	state.add_log(msg)
	return {"ok": true, "reason": msg}


## 지명 포기(또는 미지명) 후 대학 진학 (4년제 대졸 재도전 / 2학년 종료 후 얼리 드래프트 가능)
func decline_draft_and_enter_college() -> Dictionary:
	if state.went_to_college:
		return {"ok": false, "reason": "대학은 한 번만 갈 수 있습니다."}
	state.went_to_college = true
	state.college_year = 1
	state.college_semester = 1
	state.college_mvps = 0
	state.draft_round = 0
	state.draft_team_id = ""
	state.stage = CareerState.Stage.COLLEGE
	var msg: String = "프로 지명을 포기하고 야구 명문 대학에 진학했습니다! 대학 리그 육성 후 얼리 드래프트(2학년 종료) 또는 대졸 드래프트(4학년 완료)에 도전하세요."
	state.add_log(msg)
	return {"ok": true, "reason": msg}


func train_college_semester(focus: String) -> Dictionary:
	if state.stage != CareerState.Stage.COLLEGE:
		return {"ok": false, "reason": "대학 진학 단계가 아닙니다."}
	var p: PlayerData = state.player
	var gained: PackedStringArray = PackedStringArray()
	var before: Dictionary = {}
	for key: String in PlayerTalent.role_stats(p):
		before[key] = int(p.get(key))

	if p.is_pitcher():
		match focus:
			"PRIMARY":
				p.velocity = mini(99, p.velocity + _rng.randi_range(2, 4))
				p.stuff = mini(99, p.stuff + _rng.randi_range(2, 3))
				gained.append("구속/구위 대폭 상승")
			"CONTROL":
				p.control = mini(99, p.control + _rng.randi_range(3, 4))
				p.composure = mini(99, p.composure + 2)
				gained.append("제구/위기관리 상승")
			"TOURNAMENT":
				p.composure = mini(99, p.composure + 3)
				p.stuff = mini(99, p.stuff + 2)
				p.movement = mini(99, p.movement + 2)
				if _rng.randf() < 0.48:
					state.college_mvps += 1
					gained.append("전국대학야구대회 MVP 수상!")
				else:
					gained.append("전국대회 실전 경험 축적")
			_:
				p.stamina = mini(99, p.stamina + 3)
				gained.append("체력 강화")
	else:
		match focus:
			"PRIMARY":
				p.contact = mini(99, p.contact + _rng.randi_range(2, 4))
				p.power = mini(99, p.power + _rng.randi_range(2, 4))
				gained.append("컨택/파워 대폭 상승")
			"CONTROL":
				p.eye = mini(99, p.eye + _rng.randi_range(3, 4))
				p.fielding = mini(99, p.fielding + _rng.randi_range(2, 3))
				gained.append("선구안/수비력 상승")
			"TOURNAMENT":
				p.clutch = mini(99, p.clutch + 3)
				p.contact = mini(99, p.contact + 2)
				if _rng.randf() < 0.48:
					state.college_mvps += 1
					gained.append("전국대학야구대회 타격상/MVP 수상!")
				else:
					gained.append("전국대회 맹활약")
			_:
				p.speed = mini(99, p.speed + 3)
				gained.append("주루 강화")

	for key: String in before.keys(): # 대학에서도 재능과 특성에 따라 크는 속도가 다르다
		var up: float = float(int(p.get(key)) - int(before[key])) * PlayerTalent.growth_mult(p, key) * COLLEGE_GROWTH
		p.set(key, mini(99, int(before[key]) + int(up) + (1 if _rng.randf() < fmod(up, 1.0) else 0)))
	state.training_points += 2
	var cur_yr: int = state.college_year
	var cur_sem: int = state.college_semester
	if state.college_semester == 1:
		state.college_semester = 2
	else:
		state.college_semester = 1
		state.college_year += 1
		p.age += 1

	var log_txt: String = "[대학 %d학년 %d학기] %s (현재 OVR %.1f)" % [cur_yr, cur_sem, ", ".join(gained), p.overall()]
	state.add_log(log_txt)

	# 4학년 2학기 완료 시 자동 대졸 드래프트 진입
	var auto_graduated: bool = false
	if state.college_year > 4:
		auto_graduated = true
		run_rookie_draft(true)
	return {"ok": true, "graduated": auto_graduated, "reason": log_txt}


func can_declare_early_draft() -> bool:
	return state.stage == CareerState.Stage.COLLEGE and state.college_year >= 3


func declare_early_draft() -> Dictionary:
	if not can_declare_early_draft():
		return {"ok": false, "reason": "얼리 드래프트는 대학 2학년 수료(3학년 진입) 이후 신청할 수 있습니다."}
	state.add_log("얼리 드래프트를 전격 선언했습니다!")
	return run_rookie_draft(true)


# =====================================================================
# 2. 육성(훈련·미션) 및 시즌 진행
# =====================================================================

func roll_next_mission() -> Dictionary:
	var is_p: bool = state.player != null and state.player.is_pitcher()
	var pool: Array[Dictionary] = []
	if is_p:
		pool = [
			{"code": "SO_2", "desc": "탈삼진 2개"},
			{"code": "SCORELESS", "desc": "무실점 투구"},
			{"code": "OUTS_3", "desc": "1이닝 이상 던지기"},
		]
	else:
		pool = [
			{"code": "HIT_1", "desc": "안타 1개"},
			{"code": "HR_1", "desc": "홈런 1개"},
			{"code": "ON_BASE_2", "desc": "2번 출루"},
		]
	state.active_mission = pool[_rng.randi_range(0, pool.size() - 1)]
	return state.active_mission


func get_active_mission_text() -> String:
	return String(state.active_mission.get("desc", "경기 활약 미션"))


## 장소별로 훈련할 수 있는 [표시 이름, 능력치] 목록. FIELD = 불펜(투수) / 배팅 케이지(타자), GYM = 헬스장
static func get_training_stats(is_pitcher: bool, place: String) -> Array[Array]:
	if place == "GYM":
		if is_pitcher:
			return [["체력", "stamina"], ["구속", "velocity"], ["구위", "stuff"]]
		return [["파워", "power"], ["주루", "speed"], ["수비", "fielding"]]
	if is_pitcher:
		return [["구속", "velocity"], ["제구", "control"], ["구위", "stuff"], ["변화", "movement"], ["위기", "composure"]]
	return [["컨택", "contact"], ["파워", "power"], ["선구", "eye"]]


## 훈련 1회(투구·스윙·들기). quality(0~1)가 높을수록 진행도가 많이 차고, 100이 되면 능력치가 1 오른다.
func train_rep(stat_key: String, quality: float, place: String, difficulty: float = 1.0, automatic: bool = false) -> Dictionary:
	if state.stage != CareerState.Stage.PRO_SEASON:
		return {"ok": false, "reason": "시즌 중에만 훈련할 수 있습니다."}
	if state.stamina_energy < TRAIN_REP_COST:
		return {"ok": false, "reason": "기력이 부족합니다."}
	var p: PlayerData = state.player
	var cur: int = int(p.get(stat_key))
	if cur >= 99:
		return {"ok": false, "reason": "이미 최고 능력치입니다."}

	if not automatic:
		TeamPower.note_drill(state, quality)
	state.stamina_energy -= TRAIN_REP_COST
	var gain: float = lerpf(0.2, 2.1, clampf(quality, 0.0, 1.0)) * difficulty # 매일 꾸준히 해야 한 스탯 60→99에 5~7시즌. 어려운 훈련일수록 더 오른다
	if not automatic and state.training_points > 0:
		state.training_points -= 1
		gain *= 2.0
	var auto_gain := _training_gain(stat_key, lerpf(0.2, 2.1, 0.5) * 0.7) if not automatic else 0.0
	var grown: Dictionary = _gain_training_xp(stat_key, gain)

	var injured: bool = p.innate_trait == "GRINDER" and state.stamina_energy < 20 and _rng.randf() < 0.02
	if injured:
		RosterRules.place_on_injured_list(p, 5)
		state.add_log("[부상] 무리한 훈련으로 5일간 쉬어야 합니다.")
	return {"ok": true, "leveled": grown.leveled, "xp": grown.xp, "gain": grown.gain, "auto_gain": auto_gain, "injured": injured, "revealed": PlayerTalent.note_training(state, stat_key, place)}


## 5회 미션은 2회 성공부터 기력 소모 없이 보너스를 준다.
func training_mission_bonus(stat_key: String, successes: int, difficulty: float = 1.0) -> Dictionary:
	var base: float = [0.0, 0.0, 0.75, 1.0, 2.0, 4.0][clampi(successes, 0, 5)] * difficulty
	if base == 0.0 or int(state.player.get(stat_key)) >= 99:
		return {"leveled": false, "gain": 0.0}
	return _gain_training_xp(stat_key, base)


## 컨디션·현재 능력치·재능을 반영해 진행도를 올린다. 100이 되면 능력치가 1 오른다.
func preview_training(key: String, difficulty: float) -> float:
	var energy := state.stamina_energy-TRAIN_REP_COST
	if energy < 0: return 0
	var condition := 1+int(energy>=20)+int(energy>=40)+int(energy>=70)
	return _training_gain(key,lerpf(0.2,2.1,0.8)*difficulty*(2 if state.training_points>0 else 1),condition)


func _training_gain(stat_key: String, base: float, condition := -1) -> float:
	if condition < 0: condition = state.match_condition()
	var p: PlayerData = state.player
	var cur: int = int(p.get(stat_key))
	var gain: float = base * (1.09 + float(condition - 4) * 0.12) # 기력이 차 있으면(호조) 예전 평균 컨디션과 같은 1.09배
	gain /= 1.0 + maxf(0.0, float(cur - 60)) * 0.10 # 능력치가 높을수록 천천히 오른다
	return gain * PlayerTalent.growth_mult(p, stat_key) * (CallUp.FARM_GROWTH if CallUp.in_farm(state) else 1.0)


func _gain_training_xp(stat_key: String, base: float) -> Dictionary:
	var p := state.player
	var cur := int(p.get(stat_key))
	var gain := _training_gain(stat_key,base)
	var xp: float = float(state.training_xp.get(stat_key, 0.0)) + gain
	var leveled: bool = xp >= 100.0
	if leveled:
		xp -= 100.0
		p.set(stat_key, cur + 1)
		state.add_log("[훈련] %s 상승! (%d → %d)" % [ScenarioEventEngine.STAT_NAMES.get(stat_key, "능력치"), cur, cur + 1])
	state.training_xp[stat_key] = xp
	return {"leveled": leveled, "xp": xp, "gain": gain}


## 오늘 내가 뛸 수 있는 경기. 반환: { "ok": bool, "label": String(버튼에 쓸 짧은 말), "game": Dictionary }
## 동료와 합동 훈련. 같은 능력치를 쓰는 동료(투수끼리, 타자끼리)면 나도 훈련 2번어치만큼 오르고, 친할수록 더 오른다.
func joint_training(mate: PlayerData, key: String) -> Dictionary:
	var result := Teammates.train(state, mate, key)
	if result.ok and key in PlayerTalent.role_stats(state.player) and int(state.player.get(key)) < 99:
		result.mine = _gain_training_xp(key, 2.3 * [1.0, 1.25, 1.5][Teammates.level(state, mate)])
	return result


func get_today_match() -> Dictionary:
	var p: PlayerData = state.player
	var lg: LeagueState = state.league
	var game: Dictionary = today_team_game()
	if p.is_injured():
		return {"ok": false, "label": "부상 %d일" % p.injury_days_remaining, "game": {}}
	if state.suspension_games > 0:
		return {"ok": false, "label": "출장정지 %d경기" % state.suspension_games, "game": {}}
	if played_today() or (game.is_empty() and not today_result().is_empty()):
		return {"ok": false, "label": "오늘 경기 끝", "game": {}}
	var is_starter: bool = p.is_pitcher() and p.pitcher_role == PlayerData.PitcherRole.STARTER
	if is_starter:
		var wait: int = _games_until_start()
		if wait > 0:
			return {"ok": false, "label": "%d경기 뒤 선발" % wait, "game": {}}
	elif p.is_pitcher() and (p.fatigue >= 55.0 or p.consecutive_pitch_days >= 3):
		return {"ok": false, "label": "오늘은 휴식", "game": {}}
	if game.is_empty():
		return {"ok": false, "label": "경기 없는 날", "game": {}}
	var opp: TeamData = lg.get_team(String(game["home"] if String(game["away"]) == p.team_id else game["away"]))
	return {"ok": true, "label": "vs %s" % opp.short_name, "game": game}


## 내 선발 차례까지 남은 팀 경기 수 (0 = 다음 경기가 내 등판)
func _games_until_start() -> int:
	var p: PlayerData = state.player
	var lg: LeagueState = state.league
	if p.roster_status != PlayerData.RosterStatus.FIRST_TEAM:
		var rest := 6 if state.manager_trust < 30 else 5
		return clampi(rest - (lg.current_day - p.last_start_day), 0, rest) # 2군은 5일 간격
	_sync_career_rotation()
	var ids: Array = lg.custom_rotation_ids[p.team_id] as Array
	return posmod(ids.find(p.player_id) - int(lg.rotation_index.get(p.team_id, 0)), ids.size())


## 신뢰가 낮으면 여섯 번째 선발 후보까지 경쟁한다.
func _sync_career_rotation() -> void:
	var p: PlayerData = state.player
	var lg := state.league
	if not p.is_pitcher() or p.pitcher_role != PlayerData.PitcherRole.STARTER or p.roster_status != PlayerData.RosterStatus.FIRST_TEAM:
		lg.custom_rotation_ids.erase(p.team_id)
		return
	var sps: Array[PlayerData] = []
	for sp: PlayerData in state.league.get_team_players(p.team_id, PlayerData.RosterStatus.FIRST_TEAM):
		if sp != p and sp.is_pitcher() and sp.pitcher_role == PlayerData.PitcherRole.STARTER and not sp.is_injured():
			sps.append(sp)
	sps.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.pitching_overall() > b.pitching_overall())
	var ids: Array[String] = []
	for sp: PlayerData in sps.slice(0, 5 if state.manager_trust < 30 else 4):
		ids.append(sp.player_id)
	ids.append(p.player_id)
	ids.sort() # 능력치가 바뀌어도 순서가 흔들리지 않게 고정
	# 동료 교체·부상으로 명단이 바뀌어도 내 차례까지 남은 경기 수를 유지한다.
	var old: Array = lg.custom_rotation_ids.get(p.team_id, [])
	if old != ids and old.has(p.player_id):
		var wait := posmod(old.find(p.player_id) - int(lg.rotation_index.get(p.team_id, 0)), old.size())
		lg.rotation_index[p.team_id] = posmod(ids.find(p.player_id) - mini(wait, ids.size() - 1), ids.size())
	lg.custom_rotation_ids[p.team_id] = ids


## "다음 날": 우리 팀 경기가 정확히 한 경기 지나갈 때까지 진행한다. 경기 없는 날은 건너뛰고, 이벤트가 생기면 그날 멈춘다.
func advance_one_game() -> Dictionary:
	var res: Dictionary = {}
	var days := 0
	for _i: int in range(14):
		var had_game := team_game_today()
		res = advance_pro_days(1)
		days += int(res.get("days", 0))
		# 오늘 경기를 넘겼거나, 다음 경기 날에 닿으면 멈춘다 (직접 뛴 경기 다음 날 경기까지 넘기지 않게)
		if not res.ok or res.season_ended or had_game or team_game_today() or not (res.triggered_event as Dictionary).is_empty():
			break
	res.days = days
	return res


## 오늘 우리 팀이 치를(아직 안 끝난) 경기가 있는지
func team_game_today() -> bool:
	return not today_team_game().is_empty()


func _day_key() -> int:
	return state.league.season_year * 1000 + state.league.current_day


## 직접 뛴 날을 적어 둔다. 2군 경기는 1군 일정에 남지 않아 이것이 없으면 하루에 여러 번 뛸 수 있다.
func mark_played_today() -> void:
	state.progress["played_day"] = _day_key()


func played_today() -> bool:
	return int(state.progress.get("played_day", -1)) == _day_key()


## 오늘 끝난 우리 팀 경기 결과 (예: "4 : 2 승"). 없으면 빈 글자
func today_result() -> String:
	for index: int in state.league.schedule_by_day.get(state.league.current_day, []):
		var g: Dictionary = state.league.schedule[index]
		if g.played and not g.get("cancelled_by_strike", false) and state.player.team_id in [g.home, g.away]:
			var home: bool = g.home == state.player.team_id
			var mine := int(g.home_runs if home else g.away_runs)
			var theirs := int(g.away_runs if home else g.home_runs)
			return "%d : %d %s" % [mine, theirs, "승" if mine > theirs else ("패" if mine < theirs else "무")]
	return ""


## 오늘 우리 팀의 아직 안 끝난 경기 (없으면 빈 사전). 내가 못 나가도 관전할 수 있다
func today_team_game() -> Dictionary:
	for index: int in state.league.schedule_by_day.get(state.league.current_day, []):
		var game: Dictionary = state.league.schedule[index]
		if not game.played and state.player.team_id in [game.home, game.away]:
			return game
	return {}


const TRAIN_LABELS := {"velocity":"구속", "stuff":"구위", "movement":"변화", "control":"제구", "contact":"컨택", "power":"파워", "eye":"선구", "speed":"주루"}


const MAX_FOCUS: int = 3


## 자동 훈련에 쓸 수 있는 능력치
func auto_train_keys() -> Array[String]:
	var keys: Array[String] = []
	keys.assign(["velocity", "stuff", "movement", "control"] if state.player.is_pitcher() else ["contact", "power", "eye", "speed"])
	return keys


## 내가 고른 집중 능력치 (저장됨). 안 골랐으면 비어 있다
func focus_stats() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in state.progress.get("focus", []):
		if String(key) in auto_train_keys():
			out.append(String(key))
	return out


## 집중 능력치를 넣거나 뺀다. 이미 3개면 더 넣지 않고 false
func toggle_focus(key: String) -> bool:
	var now := focus_stats()
	if key in now:
		now.erase(key)
	elif now.size() >= MAX_FOCUS:
		return false
	else:
		now.append(key)
	state.progress.focus = now
	return true


const AUTO_MODES := {"growth":"성장 집중", "balanced":"균형형", "game":"경기 집중", "rest":"휴식"}
const AUTO_RESERVE := {"growth":0, "balanced":40, "game":70, "rest":100}

func auto_mode() -> String:
	var mode := String(state.progress.get("auto_mode", "balanced"))
	return mode if AUTO_MODES.has(mode) else "balanced"


# simulate_day 이후 current_day는 다음 경기 전이다. 휴식일은 회복일로만 센다.
func days_to_start() -> int:
	var p := state.player
	if not p.is_pitcher() or p.pitcher_role != PlayerData.PitcherRole.STARTER or p.is_injured():
		return -1
	var lg := state.league
	var wait := _games_until_start()
	var first_team := p.roster_status == PlayerData.RosterStatus.FIRST_TEAM
	for day in range(lg.current_day, SeasonScheduler.last_game_day(lg)+1):
		var remaining := day-lg.current_day
		if not first_team and remaining < wait:
			continue
		for index: int in lg.schedule_by_day.get(day, []):
			var game: Dictionary = lg.schedule[index]
			if game.played or p.team_id not in [game.home,game.away]:
				continue
			if not first_team or wait == 0:
				return remaining
			wait -= 1
	return -1


func daily_recovery() -> int:
	return PlayerTalent.daily_recovery(state.player) + SupportTeam.RECOVERY[SupportTeam.grade(state, "trainer")]


func training_reserve() -> int:
	var floor_energy := int(AUTO_RESERVE[auto_mode()])
	if floor_energy >= 70:
		return floor_energy
	var days := days_to_start()
	if days < 0:
		return floor_energy
	if days <= 1:
		return 70
	# 회복이 느린 선수는 전날 70을 확보할 수 있게 더 일찍 강도를 낮춘다.
	var needed := 70 - daily_recovery() * (days-1)
	return maxi(55 if days == 2 else floor_energy, needed)


## 자동 훈련 한 회. 하루 동안은 동일한 목표 기력을 사용한다.
func auto_train(reserve: int = -1) -> String:
	var p := state.player
	if reserve < 0:
		reserve = training_reserve()
	if p.is_injured() or state.stamina_energy - TRAIN_REP_COST < reserve:
		return ""
	var keys := focus_stats()
	if keys.is_empty():
		keys = auto_train_keys()
	var lowest: String = keys[0]
	for key: String in keys:
		if int(p.get(key)) < int(p.get(lowest)):
			lowest = key
	return lowest if train_rep(lowest, 0.5, "FIELD", 0.7, true).ok else ""


func advance_pro_days(days: int, batch: bool = false) -> Dictionary:
	if state.stage != CareerState.Stage.PRO_SEASON:
		return {"ok": false, "triggered_event": {}, "reason": "프로 시즌 진행 중이 아닙니다."}
	var p: PlayerData = state.player
	var events: Array[Dictionary] = []
	var trained := 0
	var done := 0

	for _i: int in range(days):
		if state.season_sim.is_season_over():
			process_offseason()
			break

		var date := KboCalendar.day_to_date(state.league.season_year,state.league.current_day)
		var ranking := 0
		for team_row: Dictionary in state.league.get_standings():
			ranking += 1
			if team_row.team_id == p.team_id:
				state.progress.previous_rank = [p.team_id,state.league.season_year,state.league.current_day,ranking]
				break
		var month := "%02d.%02d" % [int(date.year)%100,int(date.month)]
		var history: Array = state.progress.get("ovr_months",[])
		if history.is_empty() or history.back()[0] != month:
			history.append([month,int(p.overall())])
			state.progress.ovr_months = history
		var team_game := team_game_today() or not today_result().is_empty() # 이미 보거나 뛴 경기도 오늘 경기로 센다 (출장정지 차감, 2군 출전)
		var promote := false
		state.league.career_id = p.player_id
		if batch or days > 1:
			TeamPower.train_auto(state)
		if state.suspension_games > 0:
			if team_game:
				state.suspension_games -= 1
		else:
			# 2군이면 퓨처스 출장 & 성장, 1군 승격 조건 체크
			if team_game and p.roster_status == PlayerData.RosterStatus.SECOND_TEAM:
				p.futures_games += 1
				state.training_points += 1 if (state.league.current_day % 4 == 0) else 0
				var turn := not p.is_injured() and team_game_today() and not played_today()
				if p.is_pitcher():
					turn = turn and (_games_until_start() == 0 if p.pitcher_role == PlayerData.PitcherRole.STARTER else p.fatigue < 55.0)
				if turn: # 직접 안 뛴 날의 2군 경기
					CallUp.play_farm(state, today_team_game(), _rng.randi() + 1)
				promote = CallUp.ready(state)
				if p.is_pitcher() and state.manager_trust < 30:
					state.manager_trust += 1

		_sync_career_rotation()
		state.season_sim.game_sim.set_career_condition(state)
		var before := _season_stats()
		CallUp.close_farm_day(state)
		var news_from := state.season_sim.news_log.size()
		state.season_sim.simulate_day()
		var club := state.league.get_team(p.team_id).short_name + ": "
		for row: String in state.season_sim.news_log.slice(news_from):
			if club in row and ("부진" in row or "확대" in row):
				state.add_log("[엔트리] " + row.get_slice(club, 1))
		_reward_auto(before)
		if team_game:
			TeamPower.close_game(state)
			if CallUp.review(state):
				_sync_career_rotation()
		# 퓨처스 출전 당일 1군 경기에도 중복 출전하지 않도록 경기 종료 후 등록한다.
		if promote and not p.is_injured() and p.roster_status == PlayerData.RosterStatus.SECOND_TEAM:
			p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
			ForeignPlayerManager._trim_first_team_to_limit(state.league, p.team_id) # 넘치면 다른 선수가 내려간다
			state.is_starter_lineup = true
			CallUp.promoted(state)
		state.form_days = maxi(0, state.form_days - 1)
		state.stamina_energy = mini(100, state.stamina_energy + daily_recovery())
		if p.injury_days_remaining > 0 and SupportTeam.grade(state, "trainer") > 0:
			p.injury_days_remaining -= 1 # 트레이너가 있으면 두 배로 빨리 낫는다
		SupportTeam.expire(state)
		Gear.expire(state)

		# 랜덤 커리어 시나리오 이벤트 발생 체크 (약 6%/일)
		done += 1
		if batch or days > 1:
			var reserve := training_reserve()
			while auto_train(reserve) != "":
				trained += 1
		if _rng.randf() < 0.06:
			var ev := event_engine.pick_random_event("CAREER", "", state)
			if not ev.is_empty() and not state.season_sim.is_season_over():
				events.append(ev)

	if state.stage == CareerState.Stage.PRO_SEASON and state.season_sim.is_season_over():
		process_offseason()
	var ended := state.stage == CareerState.Stage.OFFSEASON
	return {"ok": true, "days": done, "trained": trained, "season_ended": ended,
		"events": events, "triggered_event": events.front() if events else {},
		"reason": "오프시즌에 진입합니다." if ended else "%s 진행 완료" % state.league.current_date_string()}


func _season_stats() -> Dictionary:
	var p := state.player
	return state.league.get_pitching_line(p.player_id).to_dict() if p.is_pitcher() else state.league.get_batting_line(p.player_id).to_dict()


func _reward(summary: Dictionary, rate: float) -> int:
	var pitching := state.player.is_pitcher()
	var base := 2 + (int(summary.get("so", 0)) if pitching else int(summary.get("h", 0)) + 2 * int(summary.get("hr", 0)))
	var total := base * rate + float(state.progress.get("carry", 0.0))
	var count := floori(total + 0.00001)
	state.progress.carry = maxf(0, total - count)
	state.training_points += count
	if pitching:
		var er := int(summary.get("er", 0))
		var outs := int(summary.get("outs", 0))
		var change := 2 if er == 0 and outs > 0 else (1 if outs >= 6 * er and outs > 0 else -2)
		state.manager_trust = clampi(state.manager_trust + change, 0, 100)
	else:
		var ab := int(summary.get("ab",0))
		var reach := int(summary.get("h",0)) + int(summary.get("bb",0))
		var change := 2 if reach >= 3 else (1 if reach >= 2 else (-mini(2,ab-2) if ab >= 3 and reach == 0 else 0))
		state.manager_trust = clampi(state.manager_trust + change,0,100)
	if state.player.roster_status == PlayerData.RosterStatus.FIRST_TEAM: # 2군 기록은 연속 기록에 넣지 않는다
		BigGames.note(state, summary)
		Legends.note_game(state, summary)
	TeamPower.note_game(state, summary)
	CallUp.note(state, summary)
	state.check_records()
	return count


func _reward_auto(before: Dictionary) -> void:
	var line := _season_stats()
	for key: String in line:
		line[key] -= int(before.get(key, 0))
	if line.g > 0:
		_reward(line, 0.4)
	if state.player.is_pitcher() and int(line.get("pitches", 0)) > 0:
		# 자동 경기는 구종별 투구가 없어 투구 수를 구종마다 똑같이 나눈다 (40%)
		var uses: Dictionary = {}
		for pt: PitchTypeData in state.player.pitch_repertoire:
			uses[str(int(pt.category))] = float(line.pitches) * 0.4 / state.player.pitch_repertoire.size()
		gain_pitch_use(uses)


## 경기에서 던진 횟수만큼 구종 가치를 올린다. 오른 구종 이름 목록을 돌려준다.
func gain_pitch_use(uses: Dictionary) -> Array[String]:
	var up: Array[String] = []
	var xp_all: Dictionary = state.progress.get("pitch_xp", {})
	for key: String in uses:
		var pt: PitchTypeData = PitchLessons.find_pitch(state.player, int(key) as PitchTypeData.PitchCategory)
		if pt == null or pt.grade >= 99:
			continue
		var xp: float = float(xp_all.get(key, 0.0)) + float(uses[key]) * PITCH_USE_GAIN / (1.0 + maxf(0.0, float(pt.grade - 60)) * 0.10)
		var before: int = pt.grade
		while xp >= 1.0 and pt.grade < 99:
			pt.grade += 1
			xp -= 1.0
		xp_all[key] = xp
		if pt.grade > before:
			PitchLessons.check_mentor(state, pt)
			up.append("%s %d→%d" % [pt.display_name, before, pt.grade])
	state.progress.pitch_xp = xp_all
	return up


## 직접 뛴 경기의 보상과 미션을 정산한다. 선수 기록은 경기 엔진이 이미 리그에 남겼다.
func apply_3d_appearance_result(summary: Dictionary) -> String:
	var p: PlayerData = state.player
	if p == null or state.league == null:
		return ""
	var msg: String = ""
	var rate := float(summary.get("reward_rate", 1.0))
	var count := _reward(summary, rate)
	summary.training_reward = count
	if not p.is_pitcher():
		var pa_add: int = int(summary.get("pa", 0))
		var h_add: int = int(summary.get("h", 0))
		var hr_add: int = int(summary.get("hr", 0))
		var bb_add: int = int(summary.get("bb", 0))
		var so_add: int = int(summary.get("so", 0))
		msg = "%d타석 %d안타 %d홈런 %d볼넷 %d삼진\n성장 2배 훈련 +%d회" % [pa_add, h_add, hr_add, bb_add, so_add, count]
	else:
		var outs_add: int = int(summary.get("outs", 0))
		var so_add: int = int(summary.get("so", 0))
		var h_add: int = int(summary.get("h", 0))
		var er_add: int = int(summary.get("er", 0))
		msg = "%d.%d이닝 %d자책 %d탈삼진 %d피안타\n성장 2배 훈련 +%d회" % [outs_add / 3, outs_add % 3, er_add, so_add, h_add, count]
	msg += " (%d%%)" % roundi(rate * 100)
	var grown: Array[String] = gain_pitch_use(summary.get("pitch_use", {}) as Dictionary)
	summary.pitch_growth = grown
	if not grown.is_empty():
		msg += "\n구종 가치 " + ", ".join(grown)

	# 스피리츠 경기 미션 달성 판정
	var m_code: String = String(state.active_mission.get("code", ""))
	var cleared: bool = false
	match m_code:
		"HIT_1":
			cleared = int(summary.get("h", 0)) >= 1
		"HR_1":
			cleared = int(summary.get("hr", 0)) >= 1
		"ON_BASE_2":
			cleared = (int(summary.get("h", 0)) + int(summary.get("bb", 0))) >= 2
		"SO_2":
			cleared = int(summary.get("so", 0)) >= 2
		"SCORELESS":
			cleared = int(summary.get("er", 0)) == 0 and int(summary.get("outs", 0)) > 0
		"OUTS_3":
			cleared = int(summary.get("outs", 0)) >= 3
	summary.mission_clear = cleared
	if cleared:
		if p.is_pitcher():
			state.manager_trust = mini(100, state.manager_trust + 2)
		state.training_points += 1
		state.missions_completed += 1
		msg += "\n★ 미션 달성! 성장 2배 +1회"
		roll_next_mission()
	var big: Dictionary = summary.get("big", {})
	if not big.is_empty() and BigGames.cleared(big, summary, bool(summary.get("team_won", false))):
		summary.big_clear = true
		state.training_points += BigGames.TICKETS
		msg += "\n★ %s 성공! 성장 2배 +%d회" % [big.title, BigGames.TICKETS]

	state.add_log("[경기] " + msg.replace("\n", " · "))
	return msg


# =====================================================================
# 3. 유저 능동적 사건 유발 시스템 (4.1절 핵심 기능 — 5대 이슈 유발 액션)
# =====================================================================

func trigger_proactive_action(action_id: String) -> Dictionary:
	var p: PlayerData = state.player
	if p == null or state.stage != CareerState.Stage.PRO_SEASON:
		return {"ok": false, "title": "실행 불가", "reason": "프로 시즌 진행 중에만 커리어 이슈를 유발할 수 있습니다."}

	match action_id:
		"PUBLIC_TRADE_DEMAND":
			state.club_relation = clampi(state.club_relation - 28, 0, 100)
			if _rng.randf() < 0.62:
				var others: Array[TeamData] = []
				for t: TeamData in state.league.teams:
					if t.team_id != p.team_id:
						others.append(t)
				var dst: TeamData = others[_rng.randi_range(0, others.size() - 1)]
				state.league.transfer_player(p, dst.team_id)
				state.league.user_team_id = dst.team_id
				state.club_relation = 60
				var msg: String = "[공개 트레이드 요구 성공!] 언론 파장 끝에 %s 구단으로 전격 트레이드되었습니다!" % dst.team_name
				state.add_log(msg)
				return {"ok": true, "title": "전격 트레이드 성사!", "reason": msg}
			else:
				p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
				p.demoted_day_index = state.league.current_day
				var msg2: String = "[공개 트레이드 요구 역풍!] 구단이 격노하며 보복성 2군 말소(10일 제한)를 단행했습니다. (구단 관계 -28)"
				state.add_log(msg2)
				return {"ok": true, "title": "구단 보복성 2군 강등", "reason": msg2}

		"BOYCOTT_HOLD_OUT":
			if p.fa_end_year >= state.league.season_year:
				return {"ok":false,"title":"FA 보장 계약","reason":"계약 만료 후 연봉 협상이 가능합니다."}
			state.club_relation = clampi(state.club_relation - 22, 0, 100)
			var roll: float = _rng.randf()
			if roll < 0.45:
				var raise: int = maxi(30_000_000, int(float(p.annual_salary_krw) * 0.25))
				p.annual_salary_krw += raise
				state.fa_value_mult = clampf(state.fa_value_mult + 0.12, 0.65, 1.60)
				var msg3: String = "[훈련 보이콧 압박 성공!] 구단이 백기를 들고 연봉 +%d만원 인상 및 조건 개선에 합의했습니다!" % int(raise / 10000)
				state.add_log(msg3)
				return {"ok": true, "title": "연봉 압박 대성공", "reason": msg3}
			elif roll < 0.85:
				var fine: int = 10_000_000
				state.personal_cash_krw -= fine
				state.suspension_games += 5
				var msg4: String = "[훈련 보이콧 징계!] 구단이 벌금 1,000만원과 5경기 자체 출장정지 징계를 내렸습니다."
				state.add_log(msg4)
				return {"ok": true, "title": "벌금 및 출장정지 징계", "reason": msg4}
			else:
				# 방출 후 타 구단 최저연봉 재취업
				var others2: Array[TeamData] = []
				for t2: TeamData in state.league.teams:
					if t2.team_id != p.team_id:
						others2.append(t2)
				var dst2: TeamData = others2[_rng.randi_range(0, others2.size() - 1)]
				state.league.transfer_player(p, dst2.team_id)
				state.league.user_team_id = dst2.team_id
				p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
				p.annual_salary_krw = 30_000_000
				state.club_relation = 45
				var msg5: String = "[태업 방출!] 원소속 구단에서 웨이버 방출되었습니다! 다행히 %s 구단이 2군 육성 선수로 영입했습니다." % dst2.team_name
				state.add_log(msg5)
				return {"ok": true, "title": "웨이버 방출 및 타 구단 합류", "reason": msg5}

		"INTENTIONAL_BRAWL":
			var susp: int = _rng.randi_range(4, 10)
			var fine_b: int = 8_000_000
			state.suspension_games += susp
			state.personal_cash_krw -= fine_b
			state.club_relation = clampi(state.club_relation - 10, 0, 100)
			var msg6 := ScenarioEventEngine.apply_choice_effects({"effects":{"log":"벤치클리어링 · %d경기 출장정지 · 벌금 800만원" % susp,"clutch":4}},state.league,state.season_sim,state)
			state.add_log(msg6)
			return {"ok": true, "title": "벤치클리어링 및 상벌위 징계", "reason": msg6}

		"UMPIRE_PROTEST":
			state.suspension_games += 2
			state.personal_cash_krw -= 3_000_000
			var msg7 := ScenarioEventEngine.apply_choice_effects({"effects":{"log":"심판 항의 · 2경기 출장정지 · 벌금 300만원","clutch":2,"eye":2}},state.league,state.season_sim,state)
			state.add_log(msg7)
			return {"ok": true, "title": "퇴장 및 징계", "reason": msg7}

		"LEAD_UNION_STRIKE":
			var c_days: int = 5
			var cancelled: int = 0
			for off: int in range(c_days):
				var td: int = state.league.current_day + off
				if state.league.schedule_by_day.has(td):
					for gi_v: Variant in state.league.schedule_by_day[td] as Array:
						var g: Dictionary = state.league.schedule[int(gi_v)]
						if not bool(g["played"]):
							g["played"] = true
							g["cancelled_by_strike"] = true
							cancelled += 1
			state.club_relation = clampi(state.club_relation - 20, 0, 100)
			state.fa_value_mult = clampf(state.fa_value_mult + 0.18, 0.65, 1.65)
			var msg8: String = "[선수노조 파업 주도!] 리그 %d일(%d경기)이 전격 취소되었습니다! FA 시장 대우가 대폭 개선(FA 몸값 +18%%)되었으나 구단주와의 관계가 악화(-20)되었습니다." % [c_days, cancelled]
			state.add_log(msg8)
			return {"ok": true, "title": "KBO 선수노조 파업 강행!", "reason": msg8}

	return {"ok": false, "title": "알 수 없는 액션", "reason": "지원하지 않는 커리어 액션입니다."}


# =====================================================================
# 4. 오프시즌: 한국시리즈 우승 도전, 연봉 협상, FA 자격 취득
# =====================================================================

func process_offseason() -> Dictionary:
	Achievements.close_season(state)
	state.stage = CareerState.Stage.OFFSEASON
	var p: PlayerData = state.player
	state.progress.erase("streak")
	p.years_pro += 1
	p.fa_years_accrued += 1
	p.age += 1
	Legends.close_year(state)
	state.close_career_year()
	if state.retired:
		Legends.retire_me(state)
		state.pending_fa_offers.clear()
		return {"retired": true, "reason": state.progress.retirement}

	# 한국시리즈 우승 도전 판정 (정규시즌 5위 이내 -> 포스트시즌 우승 확률 산출)
	var standings: Array[Dictionary] = state.league.get_standings()
	var my_rank: int = 10
	for i: int in range(standings.size()):
		if String(standings[i]["team_id"]) == p.team_id:
			my_rank = i + 1
			break
	var ks_msg: String = "정규시즌 %d위로 가을야구 진출에 실패했습니다." % my_rank
	if my_rank <= 5:
		var win_prob: float = lerpf(0.45, 0.14, float(my_rank - 1) / 4.0)
		if _rng.randf() < win_prob:
			state.championships_won += 1
			state.personal_cash_krw += 150_000_000
			ks_msg = "★ 한국시리즈 우승 달성!! (통산 %d회 우승, 우승 배당금 1.5억원 지급)" % state.championships_won
		else:
			ks_msg = "정규시즌 %d위로 포스트시즌에 진출했으나 아쉽게 우승 문턱에서 좌절했습니다." % my_rank
	state.add_log(ks_msg)

	OffSeason.open(state)
	# FA 자격 취득 (KBO 기준 8시즌; 대학 졸업 선수는 7시즌)
	state.pending_fa_offers.clear()
	var fa_req: int = 7 if state.went_to_college else 8
	if p.fa_end_year > state.league.season_year:
		state.pending_salary_offer_krw = p.annual_salary_krw
	elif p.fa_years_accrued >= fa_req or p.fa_end_year > 0:
		OffSeason.open_market(state, _rng)
	state.progress.winter.moves = OffSeason.stove_league(state, _rng)

	return {"rank": my_rank, "ks_msg": ks_msg, "salary_offer": state.pending_salary_offer_krw, "fa_count": state.pending_fa_offers.size()}


func camp_options() -> Dictionary:
	if state.retired or state.stage != CareerState.Stage.OFFSEASON or int(state.progress.get("camp_season",-1)) == state.career_season_no:
		return {}
	return train_options(50.0)


func train_options(xp: float) -> Dictionary:
	var options := {}
	for key in (["control","stuff","stamina"] if state.player.is_pitcher() else ["contact","power","speed"]):
		if int(state.player.get(key)) < 99:
			options[key] = _training_gain(key,xp)
	return options


func camp(key: String) -> Dictionary:
	if not camp_options().has(key): return {}
	state.progress.camp_season = state.career_season_no
	var result := _gain_training_xp(key,50.0)
	state.add_log("[캠프] %s 진행도 +%.1f%%" % [TRAIN_LABELS.get(key,"체력"),result.gain])
	return result


## 겨울 해외 개인 훈련: 내 돈으로 한 번 더 성장한다
func train_abroad(key: String) -> Dictionary:
	if not OffSeason.can_go_abroad(state) or int(state.player.get(key)) >= 99: return {}
	OffSeason.winter(state).abroad = true
	state.spend("해외 개인 훈련", OffSeason.ABROAD_PRICE)
	var result := _gain_training_xp(key,OffSeason.ABROAD_GAIN)
	state.add_log("[해외 훈련] %s 진행도 +%.1f%%" % [TRAIN_LABELS.get(key,"체력"),result.gain])
	return result


func fa_terms(idx: int) -> Dictionary:
	if state.retired or state.stage != CareerState.Stage.OFFSEASON or idx < 0 or idx >= state.pending_fa_offers.size(): return {}
	var offer: Dictionary = state.pending_fa_offers[idx]
	var depth := OffSeason.depth(state,offer.team_id)
	var loyalty := roundi((state.club_relation-50)*0.3) + (10 if Legends.is_star(state) else 0) if offer.is_origin else 0
	var odds := clampi(60-depth*12+loyalty,20,75)
	var total := int(offer.total_4yr_krw)
	return {"depth":depth,"odds":odds,"up":roundi(total*1.08),"down":maxi(mini(600000000,total),roundi(total*0.97))}


func counter_fa(idx: int) -> bool:
	var terms := fa_terms(idx)
	if terms.is_empty(): return false
	var offer: Dictionary = state.pending_fa_offers[idx]
	if offer.has("negotiated"): return false
	offer.negotiated = _rng.randi_range(1,100) <= terms.odds
	offer.total_4yr_krw = terms.up if offer.negotiated else terms.down
	state.add_log("[FA] %s 역제안 %s" % [offer.team_name,"수락" if offer.negotiated else "거절"])
	return true


func accept_offseason_contract(fa_offer_index: int = -1) -> Dictionary:
	if state.stage != CareerState.Stage.OFFSEASON or fa_offer_index >= state.pending_fa_offers.size():
		return {"ok":false,"reason":"계약 기간과 제안을 확인하세요."}
	if state.retired:
		return {"ok": false, "reason": state.progress.retirement}
	var p: PlayerData = state.player
	if p.fa_end_year > state.league.season_year:
		state.personal_cash_krw += p.annual_salary_krw
		state.add_log("[FA] 보장 연봉 지급 · 잔여 %d시즌" % (p.fa_end_year-state.league.season_year))
	elif fa_offer_index >= 0:
		var offer: Dictionary = state.pending_fa_offers[fa_offer_index]
		var total_4yr: int = int(offer["total_4yr_krw"])
		p.fa_end_year = state.league.season_year + OffSeason.years_of(offer)
		p.annual_salary_krw = OffSeason.yearly(offer)
		state.progress["fa_deal"] = {"option": int(offer.get("option", 0)), "goal": float(offer.get("goal", 99.0))}
		p.fa_years_accrued = 0
		state.personal_cash_krw += p.annual_salary_krw + int(offer.get("bonus", 0))
		state.league.transfer_player(p, String(offer["team_id"]))
		state.league.user_team_id = String(offer["team_id"])
		state.club_relation = 80
		state.add_log("[FA 계약 완료] %s 구단과 %d년 총액 %s 계약!" % [String(offer["team_name"]), OffSeason.years_of(offer), UiThemeHelper.format_krw_eok(total_4yr)])
	else:
		p.annual_salary_krw = state.pending_salary_offer_krw
		state.personal_cash_krw += p.annual_salary_krw
		state.add_log("[연봉 계약] 새 시즌 연봉 %s에 사인했습니다." % UiThemeHelper.format_krw_eok(p.annual_salary_krw))

	# 다음 시즌 시작 준비: 같은 리그를 이어 쓴다 (동료·라이벌·통산 기록이 남고, 다른 선수들은 나이 들고 은퇴한다)
	state.pending_fa_offers.clear()
	for key: String in ["winter", "farm", "form", "warned", "farm_task"]:
		state.progress.erase(key)
	state.career_season_no += 1
	var lg: LeagueState = state.league
	state.season_sim.postseason_mgr.advance_to_next_season(lg, _rng.randi() + 1, p.player_id)
	Legends.close_retired(state)
	lg.user_team_id = p.team_id
	lg.auto_manage_user_team = true
	lg.career_id = p.player_id
	p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
	if p.overall() >= 60.0: # 1군 자리를 하나 비워 내가 들어간다 (FA로 옮긴 팀도 한도를 넘지 않게)
		while RosterRules.first_team_count(lg, p.team_id) >= GameConfig.ROSTER_1ST_REGISTER_MAX:
			var weakest: PlayerData = RosterRules._find_weakest(lg, p.team_id, p.is_pitcher())
			if weakest == null:
				break
			RosterRules.demote(weakest, 0)
		p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	state.rival()
	state.season_sim = SeasonSimulator.new(lg, _rng.randi() + 1)
	state.stage = CareerState.Stage.PRO_SEASON
	return {"ok": true, "reason": "%d 시즌 개막!" % lg.season_year}
