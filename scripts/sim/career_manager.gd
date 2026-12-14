class_name CareerManager
extends RefCounted
## 선수 커리어 모드 엔진:
## - 신인 드래프트 + 지명 포기 대학 진학(4년제 / 2학년 종료 얼리 드래프트) 분기
## - 2군 출발 -> 1군 콜업 -> 주전 -> 연봉 협상 -> FA 이적/잔류 -> 한국시리즈 우승 도전
## - 유저 능동적 사건 유발 시스템 5종 (즉각 리스크 & 리턴 반영)
## - 본인 타석/등판 3D 정밀 조작 결과 반영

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
	seed_value: int = 0
) -> Dictionary:
	var s: int = seed_value if seed_value != 0 else _rng.randi_range(1000, 999999)
	state = CareerState.new()
	state.league = SeasonSimulator.create_new_league(s, 2027)
	state.season_sim = SeasonSimulator.new(state.league, s + 55)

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
	p.durability = 75
	p.mental = 65
	p.work_ethic = 75
	p.loyalty = 60
	p.greed = 55
	p.peak_age = 29

	if is_pitcher:
		p.role = PlayerData.RoleType.PITCHER
		p.position = "P"
		p.pitcher_role = PlayerData.PitcherRole.STARTER if pos_or_slot == "SP" else PlayerData.PitcherRole.MIDDLE
		p.velocity = 56
		p.control = 54
		p.stuff = 55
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
				p.stuff += 8
				p.control += 5
		p.pitch_repertoire = [
			PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, p.velocity + 6),
			PitchTypeData.create_preset(PitchTypeData.PitchCategory.SLIDER, p.stuff + 4),
			PitchTypeData.create_preset(PitchTypeData.PitchCategory.CURVEBALL, p.stuff),
			PitchTypeData.create_preset(PitchTypeData.PitchCategory.CHANGEUP, p.control + 2),
		]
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
				if _rng.randf() < 0.48:
					state.college_mvps += 1
					gained.append("전국대학야구대회 MVP 수상!")
				else:
					gained.append("전국대회 실전 경험 축적")
			_:
				p.stamina = mini(99, p.stamina + 3)
				p.durability = mini(99, p.durability + 3)
				gained.append("체력/내구성 강화")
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
				p.durability = mini(99, p.durability + 3)
				gained.append("주루/내구성 강화")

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
# 2. 프로스피 스피리츠 스타일 육성(연습 카드·4종 경험치·특수능력·미션) 및 시즌 진행
# =====================================================================

static func get_trait_catalog(is_pitcher: bool) -> Array[Dictionary]:
	if is_pitcher:
		return [
			{"id": "K_DOCTOR", "name": "탈삼진", "desc": "구위 +6 (삼진 결정력 강화)", "cost": {"power": 25, "tech": 30, "mental": 15}, "stat": "stuff", "bonus": 6},
			{"id": "PINPOINT", "name": "핀포인트 제구", "desc": "제구 +6 (코너워크 정밀화)", "cost": {"tech": 35, "mental": 20}, "stat": "control", "bonus": 6},
			{"id": "FIREBALL", "name": "강속구", "desc": "구속 +5 (최고 구속 상승)", "cost": {"power": 40, "agility": 20}, "stat": "velocity", "bonus": 5},
			{"id": "CRISIS_A", "name": "위기관리◎", "desc": "위기관리 +6 (득점권 피안타 억제)", "cost": {"mental": 35, "tech": 20}, "stat": "composure", "bonus": 6},
			{"id": "IRON_ARM", "name": "철완", "desc": "체력 +6 (이닝 소화력 증가)", "cost": {"power": 25, "mental": 25}, "stat": "stamina", "bonus": 6},
		]
	return [
		{"id": "CHANCE_A", "name": "찬스◎", "desc": "클러치 +6 (득점권 해결사)", "cost": {"tech": 25, "mental": 30}, "stat": "clutch", "bonus": 6},
		{"id": "POWER_HITTER", "name": "파워히터", "desc": "파워 +5 (홈런 비거리 대폭 상승)", "cost": {"power": 40, "tech": 15}, "stat": "power", "bonus": 5},
		{"id": "SPRAY_HITTER", "name": "광각타법", "desc": "컨택 +5 (밀어치기/당겨치기 정교화)", "cost": {"tech": 35, "agility": 20}, "stat": "contact", "bonus": 5},
		{"id": "EAGLE_EYE", "name": "선구안◎", "desc": "선구안 +6 (볼넷 출루율 강화)", "cost": {"mental": 30, "tech": 25}, "stat": "eye", "bonus": 6},
		{"id": "STEAL_A", "name": "도루◎", "desc": "주루 +6 (빠른 발·도루 성공률)", "cost": {"agility": 40, "mental": 15}, "stat": "speed", "bonus": 6},
	]


func roll_next_mission() -> Dictionary:
	var is_p: bool = state.player != null and state.player.is_pitcher()
	var pool: Array[Dictionary] = []
	if is_p:
		pool = [
			{"code": "SO_2", "desc": "3D 등판에서 탈삼진 2개 이상 기록", "reward_pts": 30},
			{"code": "SCORELESS", "desc": "3D 등판에서 무실점(0자책) 투구 달성", "reward_pts": 28},
			{"code": "OUTS_3", "desc": "3D 등판에서 1이닝(3아웃) 이상 책임지기", "reward_pts": 25},
		]
	else:
		pool = [
			{"code": "HIT_1", "desc": "3D 출전 경기에서 안타 1개 이상 기록", "reward_pts": 25},
			{"code": "HR_1", "desc": "3D 출전 경기에서 홈런 1방 터뜨리기", "reward_pts": 40},
			{"code": "ON_BASE_2", "desc": "3D 출전 경기에서 2출루(안타+볼넷) 이상 달성", "reward_pts": 32},
		]
	state.active_mission = pool[_rng.randi_range(0, pool.size() - 1)]
	return state.active_mission


func get_active_mission_text() -> String:
	return String(state.active_mission.get("desc", "경기 활약 미션"))


## 프로스피 스피리츠 스타일 주간 연습 카드 실행 (체력 소모 + 대성공 판정 + 4종 경험치 획득)
func run_spirits_practice(practice_id: String) -> Dictionary:
	if state.stage != CareerState.Stage.PRO_SEASON:
		return {"ok": false, "reason": "프로 시즌 중에만 스피리츠 연습을 실행할 수 있습니다."}

	if practice_id == "REST":
		var rec: int = _rng.randi_range(32, 46)
		state.stamina_energy = clampi(state.stamina_energy + rec, 0, 100)
		state.condition_level = clampi(state.condition_level + 1, 1, 5)
		var r_msg: String = "[스피리츠 휴식] 충분한 회복으로 체력 +%d (현재 %d%%), 컨디션 %s!" % [rec, state.stamina_energy, state.condition_label()]
		state.add_log(r_msg)
		return {"ok": true, "reason": r_msg}

	var cost_stam: int = 24
	if state.stamina_energy < 18:
		# 체력 바닥 상태에서 무리 시 연습 실패 & 컨디션 하락
		state.condition_level = clampi(state.condition_level - 1, 1, 5)
		state.stamina_energy = maxi(0, state.stamina_energy - 10)
		var fail_msg: String = "[연습 실패!] 체력이 부족한 상태에서 무리하여 컨디션이 떨어졌습니다(%s). 먼저 휴식하세요!" % state.condition_label()
		state.add_log(fail_msg)
		return {"ok": false, "reason": fail_msg}

	state.stamina_energy = maxi(0, state.stamina_energy - cost_stam)
	var cond_mult: float = 0.85 + float(state.condition_level - 1) * 0.12 # 0.85 ~ 1.33
	var great_success: bool = _rng.randf() < (0.18 + float(state.condition_level) * 0.04)
	var mult: float = cond_mult * (1.55 if great_success else 1.0)

	var gains: Dictionary = {"power": 6, "agility": 6, "tech": 6, "mental": 6}
	var label_kr: String = "종합 연습"
	match practice_id:
		"POWER_DRILL":
			label_kr = "웨이트·장타/구속 특훈"
			gains = {"power": 22, "agility": 8, "tech": 6, "mental": 5}
		"TECH_DRILL":
			label_kr = "배팅·제구/변화구 정밀 연습"
			gains = {"power": 6, "agility": 8, "tech": 24, "mental": 8}
		"AGILITY_DRILL":
			label_kr = "수비·주루 민첩성 훈련"
			gains = {"power": 6, "agility": 24, "tech": 10, "mental": 6}
		"MENTAL_DRILL":
			label_kr = "이미지 트레이닝·멘탈 강화"
			gains = {"power": 4, "agility": 6, "tech": 10, "mental": 24}

	var parts: PackedStringArray = PackedStringArray()
	var k_kr: Dictionary = {"power": "근력", "agility": "민첩", "tech": "기술", "mental": "정신"}
	for k: String in gains.keys():
		var add_v: int = int(round(float(int(gains[k])) * mult))
		state.spirits_pts[k] = int(state.spirits_pts.get(k, 0)) + add_v
		parts.append("%s +%d" % [String(k_kr[k]), add_v])

	state.training_points += 2 if great_success else 1
	var tag: String = "★대성공! " if great_success else ""
	var msg: String = "[스피리츠 연습: %s] %s%s (남은 체력 %d%%)" % [label_kr, tag, ", ".join(parts), state.stamina_energy]
	state.add_log(msg)
	return {"ok": true, "great": great_success, "reason": msg}


func buy_spirits_trait(trait_id: String) -> Dictionary:
	if state.player == null:
		return {"ok": false, "reason": "선수가 존재하지 않습니다."}
	if state.acquired_traits.has(trait_id):
		return {"ok": false, "reason": "이미 습득한 특수능력입니다."}
	var catalog: Array[Dictionary] = get_trait_catalog(state.player.is_pitcher())
	var target: Dictionary = {}
	for item: Dictionary in catalog:
		if String(item["id"]) == trait_id:
			target = item
			break
	if target.is_empty():
		return {"ok": false, "reason": "해당 포지션의 특수능력이 아닙니다."}

	var cost: Dictionary = target["cost"] as Dictionary
	for ck: String in cost.keys():
		if int(state.spirits_pts.get(ck, 0)) < int(cost[ck]):
			return {"ok": false, "reason": "스피리츠 경험치 포인트(%s)가 부족합니다!" % ck}
	for ck2: String in cost.keys():
		state.spirits_pts[ck2] = int(state.spirits_pts[ck2]) - int(cost[ck2])

	var stat_k: String = String(target["stat"])
	var bonus: int = int(target["bonus"])
	state.player.set(stat_k, mini(99, int(state.player.get(stat_k)) + bonus))
	state.acquired_traits.append(trait_id)
	var msg: String = "★ [특수능력 습득] '%s' 획득! (%s)" % [String(target["name"]), String(target["desc"])]
	state.add_log(msg)
	return {"ok": true, "reason": msg}


func spend_training_point(stat_key: String) -> Dictionary:
	if state.training_points <= 0:
		return {"ok": false, "reason": "보유한 훈련 포인트가 없습니다."}
	var p: PlayerData = state.player
	var cur: int = int(p.get(stat_key))
	if cur >= 99:
		return {"ok": false, "reason": "이미 최대 능력치(99)입니다."}
	p.set(stat_key, mini(99, cur + 2))
	state.training_points -= 1
	var msg: String = "[개인 훈련] %s 능력치 +2 (%d -> %d)" % [stat_key, cur, mini(99, cur + 2)]
	state.add_log(msg)
	return {"ok": true, "reason": msg}


func advance_pro_days(days: int) -> Dictionary:
	if state.stage != CareerState.Stage.PRO_SEASON:
		return {"ok": false, "triggered_event": {}, "reason": "프로 시즌 진행 중이 아닙니다."}
	var p: PlayerData = state.player
	var triggered_ev: Dictionary = {}

	for _i: int in range(days):
		if state.season_sim.is_season_over():
			process_offseason()
			return {"ok": true, "season_ended": true, "triggered_event": {}, "reason": "정규시즌이 종료되어 오프시즌(연봉/FA/한국시리즈)으로 진입합니다!"}

		if state.suspension_games > 0:
			state.suspension_games -= 1
		else:
			# 2군이면 퓨처스 출장 & 성장, 1군 승격 조건 체크
			if p.roster_status == PlayerData.RosterStatus.SECOND_TEAM:
				p.futures_games += 1
				state.training_points += 1 if (state.league.current_day % 4 == 0) else 0
				if p.overall() >= 60.0 and state.club_relation >= 35 and not p.is_injured():
					if RosterRules.first_team_count(state.league, p.team_id) >= GameConfig.ROSTER_1ST_REGISTER_MAX:
						ForeignPlayerManager._trim_first_team_to_limit(state.league, p.team_id)
					p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
					state.is_starter_lineup = true
					state.add_log("[1군 콜업!] 뛰어난 2군 활약으로 드디어 1군 엔트리에 승격되었습니다!")
			else:
				if state.league.current_day % 5 == 0:
					state.training_points += 1

		state.season_sim.simulate_day()

		# 랜덤 커리어 시나리오 이벤트 발생 체크 (약 6%/일)
		if triggered_ev.is_empty() and _rng.randf() < 0.06:
			triggered_ev = event_engine.pick_random_event("CAREER")
			if not triggered_ev.is_empty():
				break

	return {"ok": true, "season_ended": false, "triggered_event": triggered_ev, "reason": "%s 진행 완료" % state.league.current_date_string()}


## 3D 정밀 조작(본인 타석 / 등판) 결과를 내 선수 기록에 직접 누적 후 당일 나머지 경기 스킵
func apply_3d_appearance_result(summary: Dictionary) -> String:
	var p: PlayerData = state.player
	if p == null or state.league == null:
		return ""
	var msg: String = ""
	if not p.is_pitcher():
		var bl: BattingLine = state.league.get_batting_line(p.player_id)
		var pa_add: int = maxi(int(summary.get("pa", 1)), 1)
		var h_add: int = int(summary.get("h", 0))
		var hr_add: int = int(summary.get("hr", 0))
		var bb_add: int = int(summary.get("bb", 0))
		var so_add: int = int(summary.get("so", 0))
		var rbi_add: int = int(summary.get("rbi", hr_add))
		bl.g += 1
		bl.pa += pa_add
		bl.ab += maxi(0, pa_add - bb_add)
		bl.h += h_add
		bl.hr += hr_add
		bl.bb += bb_add
		bl.so += so_add
		bl.rbi += rbi_add
		bl.r += int(summary.get("r", hr_add))
		state.training_points += 2 + h_add + hr_add * 2
		msg = "[3D 직접 출전 완료] %d타석 %d안타 %d홈런 %d볼넷 %d삼진 (훈련 포인트 +%d)" % [pa_add, h_add, hr_add, bb_add, so_add, 2 + h_add + hr_add * 2]
	else:
		var pl: PitchingLine = state.league.get_pitching_line(p.player_id)
		var outs_add: int = maxi(int(summary.get("outs", 3)), 1)
		var so_add: int = int(summary.get("so", 0))
		var h_add: int = int(summary.get("h", 0))
		var er_add: int = int(summary.get("er", 0))
		pl.g += 1
		pl.outs += outs_add
		pl.so += so_add
		pl.h += h_add
		pl.r += er_add
		pl.er += er_add
		state.training_points += 2 + so_add
		msg = "[3D 직접 등판 완료] %d아웃 %d탈삼진 %d피안타 %d자책 (훈련 포인트 +%d)" % [outs_add, so_add, h_add, er_add, 2 + so_add]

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
			cleared = int(summary.get("er", 0)) == 0
		"OUTS_3":
			cleared = int(summary.get("outs", 0)) >= 3
	if cleared:
		var rew: int = int(state.active_mission.get("reward_pts", 25))
		for k: String in ["power", "agility", "tech", "mental"]:
			state.spirits_pts[k] = int(state.spirits_pts.get(k, 0)) + rew
		state.missions_completed += 1
		msg += "\n★ [스피리츠 미션 달성!] 전 경험치 +%dpt 획득!" % rew
		roll_next_mission()

	state.add_log(msg)
	# 당일 나머지 경기는 고속 시뮬레이션으로 스킵
	if not state.season_sim.is_season_over():
		state.season_sim.simulate_day()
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
			p.clutch = mini(99, p.clutch + 4)
			p.mental = mini(99, p.mental + 2)
			var msg6: String = "[고의 빈볼·마운드 돌진!] 초대형 벤치클리어링 촉발! KBO 상벌위 %d경기 출장정지 + 벌금 800만원, 대신 클러치 +4 / 멘탈 +2!" % susp
			state.add_log(msg6)
			return {"ok": true, "title": "벤치클리어링 및 상벌위 징계", "reason": msg6}

		"UMPIRE_PROTEST":
			state.suspension_games += 2
			state.personal_cash_krw -= 3_000_000
			p.clutch = mini(99, p.clutch + 2)
			p.eye = mini(99, p.eye + 2)
			var msg7: String = "[심판 판정 격렬 항의·퇴장!] 배트/글러브를 집어던지며 항의해 퇴장당했습니다. (벌금 300만원, 2경기 징계, 선구안 +2 / 클러치 +2)"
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
			state.league.current_day += c_days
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
	state.stage = CareerState.Stage.OFFSEASON
	var p: PlayerData = state.player
	p.years_pro += 1
	p.fa_years_accrued += 1
	p.age += 1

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

	# 연봉 협상 제시액 산정
	var base_sal: float = float(p.annual_salary_krw) * lerpf(0.95, 1.55, clampf((p.overall() - 55.0) / 35.0, 0.0, 1.0)) * state.fa_value_mult
	state.pending_salary_offer_krw = int(round(clampf(base_sal, 35_000_000.0, 2_500_000_000.0) / 5_000_000.0)) * 5_000_000

	# FA 자격 취득 (KBO 기준 8시즌; 대학 졸업 선수는 7시즌)
	state.pending_fa_offers.clear()
	var fa_req: int = 7 if state.went_to_college else 8
	if p.fa_years_accrued >= fa_req:
		for t: TeamData in state.league.teams:
			if t.team_id == p.team_id or _rng.randf() < 0.35:
				var mult: float = _rng.randf_range(3.6, 5.2) * state.fa_value_mult
				var total_4yr: int = int(round(float(state.pending_salary_offer_krw) * mult / 100_000_000.0)) * 100_000_000
				state.pending_fa_offers.append({
					"team_id": t.team_id,
					"team_name": t.team_name,
					"is_origin": t.team_id == p.team_id,
					"total_4yr_krw": maxi(total_4yr, 600_000_000),
				})
		state.add_log("[FA 자격 취득!] %d개 구단에서 FA 영입 제안서가 도착했습니다!" % state.pending_fa_offers.size())

	return {"rank": my_rank, "ks_msg": ks_msg, "salary_offer": state.pending_salary_offer_krw, "fa_count": state.pending_fa_offers.size()}


func accept_offseason_contract(fa_offer_index: int = -1) -> Dictionary:
	var p: PlayerData = state.player
	if fa_offer_index >= 0 and fa_offer_index < state.pending_fa_offers.size():
		var offer: Dictionary = state.pending_fa_offers[fa_offer_index]
		var total_4yr: int = int(offer["total_4yr_krw"])
		p.annual_salary_krw = int(total_4yr / 4)
		p.fa_years_accrued = 0
		state.personal_cash_krw += int(total_4yr / 4)
		state.league.transfer_player(p, String(offer["team_id"]))
		state.league.user_team_id = String(offer["team_id"])
		state.club_relation = 80
		state.add_log("[FA 계약 완료] %s 구단과 4년 총액 %s 초대형 계약!" % [String(offer["team_name"]), UiThemeHelper.format_krw_eok(total_4yr)])
	else:
		p.annual_salary_krw = state.pending_salary_offer_krw
		state.personal_cash_krw += int(p.annual_salary_krw / 2)
		state.add_log("[연봉 계약] 새 시즌 연봉 %s에 사인했습니다." % UiThemeHelper.format_krw_eok(p.annual_salary_krw))

	# 다음 시즌 시작 준비
	state.league.roll_season_into_career()
	state.career_season_no += 1
	var next_year: int = state.league.season_year + 1
	var saved_p: PlayerData = p
	var my_tid: String = p.team_id
	state.league = SeasonSimulator.create_new_league(_rng.randi_range(1000, 999999), next_year)
	state.league.user_team_id = my_tid
	state.league.auto_manage_user_team = true
	saved_p.team_id = my_tid
	saved_p.roster_status = PlayerData.RosterStatus.FIRST_TEAM if saved_p.overall() >= 60.0 else PlayerData.RosterStatus.SECOND_TEAM
	state.league.add_player(saved_p)
	state.season_sim = SeasonSimulator.new(state.league, _rng.randi() + 1)
	state.stage = CareerState.Stage.PRO_SEASON
	return {"ok": true, "reason": "%d 시즌 개막!" % next_year}
