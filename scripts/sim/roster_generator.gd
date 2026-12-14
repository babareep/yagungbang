class_name RosterGenerator
extends RefCounted
## 10개 구단 가상 로스터 자동 생성기.
## 구단당: 1군 29명(투수 14 / 야수 15, 일반 외국인 3명 + 아시아쿼터 1명 포함) + 2군(퓨처스) 유망주 26명.

const FIRST_TEAM_PITCHER_SLOTS: Array[String] = [
	"SP", "SP", "SP", "SP", "SP", "CL", "SU", "SU", "RP", "RP", "RP", "RP", "RP", "LR",
]
const FIRST_TEAM_BATTER_SLOTS: Array[String] = [
	"C", "C", "1B", "1B", "2B", "2B", "3B", "SS", "SS", "LF", "LF", "CF", "CF", "RF", "DH",
]
const SECOND_TEAM_PITCHER_SLOTS: Array[String] = [
	"SP", "SP", "SP", "SP", "SP", "RP", "RP", "RP", "RP", "RP", "RP", "RP", "RP",
]
const SECOND_TEAM_BATTER_SLOTS: Array[String] = [
	"C", "C", "1B", "2B", "3B", "SS", "SS", "LF", "CF", "CF", "RF", "DH", "2B",
]

# 포지션별 능력치 성향 보정: [contact, power, eye, speed, fielding]
const POSITION_MODS: Dictionary = {
	"C": [-3, -2, 0, -12, 6],
	"1B": [0, 6, 1, -6, -6],
	"2B": [3, -5, 1, 5, 4],
	"3B": [0, 3, 0, -1, 2],
	"SS": [0, -5, 0, 6, 8],
	"LF": [0, 3, 0, 0, -3],
	"CF": [1, -2, 0, 10, 6],
	"RF": [0, 4, 0, 1, 0],
	"DH": [2, 7, 2, -8, -12],
}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _names: KboNameGenerator = null
var _next_id: int = 1


static func get_team_defs() -> Array[Dictionary]:
	return [
		{"id": "SEO", "name": "서울 썬더스", "short": "썬더스", "c1": Color(0.10, 0.22, 0.55), "c2": Color(0.95, 0.80, 0.20)},
		{"id": "SNK", "name": "서울 나이츠", "short": "나이츠", "c1": Color(0.12, 0.12, 0.14), "c2": Color(0.85, 0.85, 0.88)},
		{"id": "ICH", "name": "인천 씨호크스", "short": "씨호크스", "c1": Color(0.78, 0.10, 0.14), "c2": Color(0.95, 0.95, 0.95)},
		{"id": "SUW", "name": "수원 위저즈", "short": "위저즈", "c1": Color(0.10, 0.10, 0.12), "c2": Color(0.90, 0.20, 0.25)},
		{"id": "DJN", "name": "대전 팔콘스", "short": "팔콘스", "c1": Color(0.95, 0.45, 0.10), "c2": Color(0.12, 0.12, 0.14)},
		{"id": "GWJ", "name": "광주 피닉스", "short": "피닉스", "c1": Color(0.80, 0.08, 0.10), "c2": Color(0.10, 0.10, 0.12)},
		{"id": "DGU", "name": "대구 블레이즈", "short": "블레이즈", "c1": Color(0.10, 0.35, 0.75), "c2": Color(0.95, 0.95, 0.95)},
		{"id": "BSN", "name": "부산 마린즈", "short": "마린즈", "c1": Color(0.05, 0.18, 0.40), "c2": Color(0.90, 0.15, 0.20)},
		{"id": "CWN", "name": "창원 스톰즈", "short": "스톰즈", "c1": Color(0.10, 0.25, 0.45), "c2": Color(0.75, 0.60, 0.30)},
		{"id": "GOY", "name": "고양 레인저스", "short": "레인저스", "c1": Color(0.40, 0.08, 0.20), "c2": Color(0.90, 0.88, 0.80)},
	]


func generate_league(league: LeagueState, seed_value: int) -> void:
	_rng.seed = seed_value
	_names = KboNameGenerator.new(_rng)
	for def: Dictionary in get_team_defs():
		var team: TeamData = TeamData.new()
		team.team_id = String(def["id"])
		team.team_name = String(def["name"])
		team.short_name = String(def["short"])
		team.primary_color = def["c1"] as Color
		team.secondary_color = def["c2"] as Color
		team.budget_krw = 18_000_000_000 + _rng.randi_range(-2, 4) * 1_000_000_000
		team.cash_krw = 6_000_000_000 + _rng.randi_range(0, 4) * 1_000_000_000
		league.add_team(team)
		_generate_team_roster(league, team)
	if league.user_team_id.is_empty() and not league.teams.is_empty():
		league.user_team_id = league.teams[0].team_id


func _new_id() -> String:
	var id: String = "P%05d" % _next_id
	_next_id += 1
	return id


func _clamp_rating(v: float) -> int:
	return clampi(int(round(v)), 15, 99)


func _generate_team_roster(league: LeagueState, team: TeamData) -> void:
	var pitcher_slots: Array[String] = FIRST_TEAM_PITCHER_SLOTS.duplicate()
	var batter_slots: Array[String] = FIRST_TEAM_BATTER_SLOTS.duplicate()

	# 1) 일반 외국인 3명: 동일 포지션(투수/타자) 최대 2명 -> 투2+타1(70%) 또는 투1+타2(30%)
	var foreign_pitchers: int = 2 if _rng.randf() < 0.70 else 1
	var foreign_batters: int = GameConfig.FOREIGN_MAX_TOTAL - foreign_pitchers
	var foreign_list: Array[PlayerData] = []
	for i: int in range(foreign_pitchers):
		pitcher_slots.erase("SP")
		foreign_list.append(create_foreign_player(true, PlayerData.ForeignCategory.FOREIGN_REGULAR, "SP"))
	for i: int in range(foreign_batters):
		var open_pos: Array[String] = []
		for pos: String in ["1B", "LF", "RF", "DH", "3B", "CF"]:
			if batter_slots.has(pos):
				open_pos.append(pos)
		var pos_pick: String = open_pos[_rng.randi_range(0, open_pos.size() - 1)]
		batter_slots.erase(pos_pick)
		foreign_list.append(create_foreign_player(false, PlayerData.ForeignCategory.FOREIGN_REGULAR, pos_pick))
	_fit_foreign_salary_cap(foreign_list)

	# 2) 아시아쿼터 1명 (포지션 제한 없음)
	var asian: PlayerData = null
	if _rng.randf() < 0.6:
		var slot: String = "SU" if _rng.randf() < 0.6 else "SP"
		pitcher_slots.erase(slot)
		asian = create_foreign_player(true, PlayerData.ForeignCategory.ASIAN_QUOTA, slot)
	else:
		var a_pos: String = ["2B", "SS", "CF"][_rng.randi_range(0, 2)]
		batter_slots.erase(a_pos)
		asian = create_foreign_player(false, PlayerData.ForeignCategory.ASIAN_QUOTA, a_pos)

	var all_first: Array[PlayerData] = foreign_list.duplicate()
	all_first.append(asian)

	# 3) 국내 1군 선수
	for slot: String in pitcher_slots:
		all_first.append(create_pitcher(slot, 60.0, 8.0, _rng.randi_range(22, 36)))
	for pos: String in batter_slots:
		all_first.append(create_batter(pos, 60.0, 8.5, _rng.randi_range(21, 36)))

	for p: PlayerData in all_first:
		p.team_id = team.team_id
		p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
		league.add_player(p)

	# 4) 2군(퓨처스) 유망주
	for slot: String in SECOND_TEAM_PITCHER_SLOTS:
		var pp: PlayerData = create_pitcher(slot, 46.0, 7.0, _rng.randi_range(19, 25))
		_make_prospect(pp)
		pp.team_id = team.team_id
		pp.roster_status = PlayerData.RosterStatus.SECOND_TEAM
		league.add_player(pp)
	for pos: String in SECOND_TEAM_BATTER_SLOTS:
		var bp: PlayerData = create_batter(pos, 46.0, 7.0, _rng.randi_range(19, 25))
		_make_prospect(bp)
		bp.team_id = team.team_id
		bp.roster_status = PlayerData.RosterStatus.SECOND_TEAM
		league.add_player(bp)


func _make_prospect(p: PlayerData) -> void:
	var ovr: float = p.overall()
	p.potential = clampi(int(round(maxf(_rng.randfn(68.0, 11.0), ovr + 6.0))), 40, 99)
	p.annual_salary_krw = 30_000_000 + _rng.randi_range(0, 3) * 5_000_000
	p.years_pro = maxi(p.age - 19, 0)


func _apply_common_hidden(p: PlayerData) -> void:
	# 체격 생성은 리그 전체의 난수 순서에 영향을 주지 않는다.
	var body := RandomNumberGenerator.new()
	body.seed = p.player_id.hash()
	p.height_cm = clampi(roundi(body.randfn(182.0 if not p.is_pitcher() else 186.0, 5.5)), 165, 202)
	p.weight_kg = clampi(roundi(p.height_cm - 98 + (p.power - p.speed) * 0.22 + body.randfn(0, 5)), 62, 119)
	p.durability = _clamp_rating(_rng.randfn(70.0, 12.0))
	p.mental = _clamp_rating(_rng.randfn(62.0, 12.0))
	p.work_ethic = _clamp_rating(_rng.randfn(65.0, 13.0))
	p.loyalty = _clamp_rating(_rng.randfn(60.0, 15.0))
	p.greed = _clamp_rating(_rng.randfn(52.0, 15.0))
	p.peak_age = _rng.randi_range(27, 30)
	p.years_pro = maxi(p.age - 20, 0)
	p.fa_years_accrued = clampi(p.years_pro - 1, 0, 9)
	var ovr: float = p.overall()
	var growth_room: float = maxf(0.0, float(p.peak_age - p.age)) * 1.6
	p.potential = clampi(int(round(ovr + growth_room + _rng.randf_range(0.0, 6.0))), int(ovr), 99)
	p.annual_salary_krw = _domestic_salary(ovr, p.age)


func _domestic_salary(ovr: float, age: int) -> int:
	var raw: float = 30_000_000.0 * exp((ovr - 45.0) * 0.105)
	if age <= 23:
		raw = minf(raw, 150_000_000.0)
	return int(round(clampf(raw, 30_000_000.0, 2_500_000_000.0) / 1_000_000.0)) * 1_000_000


func create_batter(pos: String, mean: float, sd: float, age: int) -> PlayerData:
	var p: PlayerData = PlayerData.new()
	p.player_id = _new_id()
	p.display_name = _names.korean_name()
	p.role = PlayerData.RoleType.BATTER
	p.position = pos
	p.age = age
	var hand_roll: float = _rng.randf()
	p.bats = PlayerData.Handedness.LEFT if hand_roll < 0.34 else (PlayerData.Handedness.SWITCH if hand_roll < 0.37 else PlayerData.Handedness.RIGHT)
	p.throws = PlayerData.Handedness.RIGHT if (pos == "C" or pos == "SS" or pos == "2B" or pos == "3B") else (PlayerData.Handedness.LEFT if _rng.randf() < 0.25 else PlayerData.Handedness.RIGHT)
	var mods: Array = POSITION_MODS.get(pos, [0, 0, 0, 0, 0]) as Array
	var base: float = _rng.randfn(mean, sd)
	p.contact = _clamp_rating(base + _rng.randfn(0.0, 7.0) + float(mods[0]))
	p.power = _clamp_rating(base + _rng.randfn(0.0, 9.0) + float(mods[1]))
	p.eye = _clamp_rating(base + _rng.randfn(0.0, 8.0) + float(mods[2]))
	p.speed = _clamp_rating(base + _rng.randfn(0.0, 11.0) + float(mods[3]))
	p.fielding = _clamp_rating(base + _rng.randfn(0.0, 9.0) + float(mods[4]))
	p.clutch = _clamp_rating(_rng.randfn(60.0, 12.0))
	var bf_roll: float = _rng.randf()
	if bf_roll < 0.40:
		p.batting_form = PlayerData.BattingForm.STANDARD
	elif bf_roll < 0.58:
		p.batting_form = PlayerData.BattingForm.OPEN_STANCE
	elif bf_roll < 0.72:
		p.batting_form = PlayerData.BattingForm.CLOSED_STANCE
	elif bf_roll < 0.88:
		p.batting_form = PlayerData.BattingForm.HIGH_LEG_KICK
	else:
		p.batting_form = PlayerData.BattingForm.CROUCHED
	_apply_common_hidden(p)
	return p


func create_pitcher(slot: String, mean: float, sd: float, age: int) -> PlayerData:
	var p: PlayerData = PlayerData.new()
	p.player_id = _new_id()
	p.display_name = _names.korean_name()
	p.role = PlayerData.RoleType.PITCHER
	p.position = "P"
	p.age = age
	p.throws = PlayerData.Handedness.LEFT if _rng.randf() < 0.28 else PlayerData.Handedness.RIGHT
	p.bats = p.throws
	var boost: float = 0.0
	match slot:
		"SP":
			p.pitcher_role = PlayerData.PitcherRole.STARTER
			p.stamina = _clamp_rating(_rng.randfn(80.0, 7.0))
		"CL":
			p.pitcher_role = PlayerData.PitcherRole.CLOSER
			p.stamina = _clamp_rating(_rng.randfn(48.0, 8.0))
			boost = 5.0
		"SU":
			p.pitcher_role = PlayerData.PitcherRole.SETUP
			p.stamina = _clamp_rating(_rng.randfn(50.0, 8.0))
			boost = 2.5
		"LR":
			p.pitcher_role = PlayerData.PitcherRole.LONG
			p.stamina = _clamp_rating(_rng.randfn(66.0, 8.0))
		_:
			p.pitcher_role = PlayerData.PitcherRole.MIDDLE
			p.stamina = _clamp_rating(_rng.randfn(52.0, 9.0))
	var base: float = _rng.randfn(mean + boost, sd)
	p.velocity = _clamp_rating(base + _rng.randfn(0.0, 9.0))
	p.control = _clamp_rating(base + _rng.randfn(0.0, 8.0))
	p.stuff = _clamp_rating(base + _rng.randfn(0.0, 8.0))
	p.composure = _clamp_rating(base + _rng.randfn(0.0, 9.0))
	p.movement = _clamp_rating(base + _rng.randfn(0.0, 9.0))
	p.fielding = _clamp_rating(_rng.randfn(55.0, 10.0))
	p.contact = 20
	p.power = 15
	p.eye = 20
	p.speed = 40
	p.clutch = 50
	_build_repertoire(p)
	var pf_roll: float = _rng.randf()
	if pf_roll < 0.28:
		p.pitching_form = PlayerData.PitchingForm.OVERHAND
	elif pf_roll < 0.62:
		p.pitching_form = PlayerData.PitchingForm.THREE_QUARTER
	elif pf_roll < 0.78:
		p.pitching_form = PlayerData.PitchingForm.SIDEARM
	elif pf_roll < 0.86:
		p.pitching_form = PlayerData.PitchingForm.UNDERHAND
	else:
		p.pitching_form = PlayerData.PitchingForm.NO_WINDUP
	_apply_common_hidden(p)
	return p


func _build_repertoire(p: PlayerData) -> void:
	var extras: Array = PitchTypeData.TABLE.keys() # 흔한 구종일수록 자주, 같은 계열은 하나만
	var count: int = _rng.randi_range(3, 4) if p.pitcher_role == PlayerData.PitcherRole.STARTER else _rng.randi_range(1, 2)
	var ovr: float = p.pitching_overall() # 구종 가치는 선수 오버롤을 따라간다
	p.pitch_repertoire.clear()
	p.pitch_repertoire.append(PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, _clamp_rating(ovr + _rng.randfn(0.0, 6.0))))
	for i: int in range(count):
		var total: float = extras.reduce(func(sum: float, c: int) -> float: return sum + float(PitchTypeData.TABLE[c][6]), 0.0)
		var roll: float = _rng.randf() * total
		var cat: PitchTypeData.PitchCategory = PitchTypeData.PitchCategory.SLIDER
		for c: int in extras:
			roll -= float(PitchTypeData.TABLE[c][6])
			if roll < 0.0:
				cat = c as PitchTypeData.PitchCategory
				break
		extras = extras.filter(func(c: int) -> bool: return PitchTypeData.TABLE[c][7] != PitchTypeData.TABLE[cat][7])
		p.pitch_repertoire.append(PitchTypeData.create_preset(cat, _clamp_rating(ovr + _rng.randfn(0.0, 6.0))))


## 외국인/아시아쿼터 선수 생성 (스카우팅 오차·적응 리스크 파라미터 포함)
func create_foreign_player(is_pitcher: bool, category: PlayerData.ForeignCategory, slot_or_pos: String) -> PlayerData:
	var is_asian: bool = category == PlayerData.ForeignCategory.ASIAN_QUOTA
	var mean: float = 64.0 if is_asian else 70.0
	var age: int = _rng.randi_range(24, 31) if is_asian else _rng.randi_range(26, 33)
	var p: PlayerData = create_pitcher(slot_or_pos, mean, 6.0, age) if is_pitcher else create_batter(slot_or_pos, mean, 6.5, age)
	var nm: Dictionary = _names.asian_quota_name() if is_asian else _names.foreign_name()
	p.display_name = String(nm["name"])
	p.nationality = String(nm["nationality"])
	p.foreign_category = category
	p.adaptation = _clamp_rating(_rng.randfn(68.0, 15.0))
	p.homesickness_risk = clampi(int(round(_rng.randfn(25.0, 15.0))), 0, 95)
	p.slacking_risk = clampi(int(round(_rng.randfn(15.0, 12.0))), 0, 90)
	p.loyalty = _clamp_rating(_rng.randfn(45.0, 12.0))
	p.foreign_signed_month = 1
	p.foreign_signed_day = 15
	var ovr: float = p.overall()
	if is_asian:
		p.foreign_renewal_year = 1 if _rng.randf() < 0.7 else 2
		var base_usd: int = clampi(int(100_000 + (ovr - 55.0) * 8_000), 80_000, GameConfig.ASIAN_QUOTA_NEW_CAP_USD)
		p.foreign_contract_usd = base_usd + (p.foreign_renewal_year - 1) * GameConfig.ASIAN_QUOTA_RENEW_STEP_USD
	else:
		var roll: float = _rng.randf()
		p.foreign_renewal_year = 1 if roll < 0.6 else (2 if roll < 0.9 else 3)
		var new_usd: int = clampi(int(500_000 + (ovr - 60.0) * 30_000), 400_000, GameConfig.FOREIGN_NEW_CAP_USD)
		p.foreign_contract_usd = mini(int(new_usd * (1.0 + 0.30 * float(p.foreign_renewal_year - 1))), 1_800_000)
	p.foreign_contract_usd = int(round(float(p.foreign_contract_usd) / 10_000.0)) * 10_000
	p.annual_salary_krw = int(p.foreign_contract_usd) * 1350
	return p


## 외국인 3인 합산 샐러리캡(400만 달러) 준수: 초과 시 재계약 선수 금액부터 비례 축소
func _fit_foreign_salary_cap(foreigners: Array[PlayerData]) -> void:
	var total: int = 0
	for p: PlayerData in foreigners:
		total += p.foreign_contract_usd
	if total <= GameConfig.FOREIGN_TEAM_SALARY_CAP_USD:
		return
	var ratio: float = float(GameConfig.FOREIGN_TEAM_SALARY_CAP_USD) / float(total)
	for p: PlayerData in foreigners:
		p.foreign_contract_usd = int(floor(float(p.foreign_contract_usd) * ratio / 10_000.0)) * 10_000
		p.annual_salary_krw = p.foreign_contract_usd * 1350
