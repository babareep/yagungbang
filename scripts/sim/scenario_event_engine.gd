class_name ScenarioEventEngine
extends RefCounted
## JSON 데이터 기반(res://data/events/*.json) FM/로그라이크 스타일 선택지형 시나리오 엔진.

const EVENTS_DIR: String = "res://data/events"

var events_by_id: Dictionary = {} # id -> Dictionary
var events_by_category: Dictionary = {} # category -> Array[Dictionary]
var all_events: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	reload_all_events()


func reload_all_events() -> void:
	events_by_id.clear()
	events_by_category.clear()
	all_events.clear()

	var dir: DirAccess = DirAccess.open(EVENTS_DIR)
	if dir == null:
		push_warning("ScenarioEventEngine: Could not open " + EVENTS_DIR)
		return
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json"):
			_load_event_file(EVENTS_DIR + "/" + fname)
		fname = dir.get_next()
	dir.list_dir_end()


func _load_event_file(path: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var root: Dictionary = parsed as Dictionary
	var arr: Variant = root.get("events", [])
	if not (arr is Array):
		return
	for item: Variant in arr as Array:
		if not (item is Dictionary):
			continue
		var ev: Dictionary = item as Dictionary
		var eid: String = String(ev.get("id", ""))
		if eid.is_empty():
			continue
		var cat: String = String(ev.get("category", root.get("category", "MISC")))
		ev["category"] = cat
		events_by_id[eid] = ev
		all_events.append(ev)
		if not events_by_category.has(cat):
			events_by_category[cat] = [] as Array[Dictionary]
		(events_by_category[cat] as Array[Dictionary]).append(ev)


func get_event(event_id: String) -> Dictionary:
	return events_by_id.get(event_id, {}) as Dictionary


func pick_random_event(mode_tag: String, category_filter: String = "", cs: CareerState = null) -> Dictionary:
	var pool: Array[Dictionary] = []
	for ev: Dictionary in all_events:
		var modes: Array = ev.get("modes", []) as Array
		if not modes.is_empty() and not modes.has(mode_tag):
			continue
		if not category_filter.is_empty() and String(ev.get("category", "")) != category_filter:
			continue
		if cs != null:
			if ev.category == "LABOR_LEAGUE" and cs.progress.get("last_"+str(ev.id),0) == cs.league.season_year: continue
			match String(ev.id):
				"ig_critical_error": continue
				"cb_injury_return_choice":
					if cs.player.injury_days_remaining <= 0: continue
				"cb_slump_training":
					if cs.recent_form() >= 0: continue
				"ig_bench_clearing", "ig_umpire_protest":
					if cs.player.roster_status != PlayerData.RosterStatus.FIRST_TEAM or cs.suspension_games > 0 or cs.player.injury_days_remaining > 0: continue
					if ev.id == "ig_bench_clearing" and cs.player.is_pitcher(): continue
				"cb_extra_work":
					if cs.player.is_injured() or cs.stamina_energy < 12: continue
				"ll_fa_media_play":
					if cs.career_season_no < 5: continue
		pool.append(ev)
	if pool.is_empty():
		return {}
	return pool[_rng.randi_range(0, pool.size() - 1)]


## 선택된 선택지의 effects를 GM(LeagueState + SeasonSimulator) 또는 Career(CareerState)에 일괄 적용한다.
static func apply_choice_effects(
	choice: Dictionary,
	league: LeagueState,
	season_sim: SeasonSimulator,
	career_state: Variant = null
) -> String:
	if career_state is CareerState:
		choice = career_choice(choice, career_state)
	var fx: Dictionary = choice.get("effects", {}) as Dictionary
	var summaries: PackedStringArray = PackedStringArray()
	var base_log: String = String(fx.get("log", "결정이 반영되었습니다."))

	# 1) GM 구단 효과
	if career_state == null and league != null and not league.user_team_id.is_empty():
		var team: TeamData = league.get_team(league.user_team_id)
		if team != null and fx.has("team_cash_krw"):
			var delta_cash: int = int(fx["team_cash_krw"])
			team.cash_krw += delta_cash
			summaries.append("구단 현금 %+d만원" % int(delta_cash / 10000))
		if team != null:
			if fx.has("club_relation"):
				var op_delta: int = clampi(int(fx["club_relation"]), -12, 12)
				team.public_opinion += op_delta
			if fx.has("cancel_league_days"):
				team.public_opinion -= 10

		if bool(fx.get("refresh_foreign_pool", false)) and season_sim != null:
			season_sim.foreign_mgr.refresh_scouting_pools()
			summaries.append("해외 스카우팅 후보 풀 갱신")

		if fx.has("foreign_adapt_delta") or fx.has("foreign_penalty_delta") or fx.has("injure_foreign_days"):
			var regs: Array[PlayerData] = ForeignPlayerManager.get_team_foreign_summary(league, league.user_team_id)["regulars"] as Array[PlayerData]
			if not regs.is_empty():
				var fp: PlayerData = regs[0]
				if fx.has("foreign_adapt_delta"):
					fp.adaptation = clampi(fp.adaptation + int(fx["foreign_adapt_delta"]), 10, 99)
				if fx.has("foreign_penalty_delta"):
					fp.adaptation_penalty = clampi(fp.adaptation_penalty + int(fx["foreign_penalty_delta"]), 0, 18)
				if fx.has("injure_foreign_days"):
					RosterRules.place_on_injured_list(fp, int(fx["injure_foreign_days"]))
					summaries.append("%s %d일 부상자 명단 등재" % [fp.display_name, int(fx["injure_foreign_days"])])

	# 파업으로 인한 정규시즌 일정 단축
	if league != null and fx.has("cancel_league_days"):
		var c_days: int = int(fx["cancel_league_days"])
		var cancelled_games: int = 0
		for d_off: int in range(c_days):
			var target_day: int = league.current_day + d_off
			if league.schedule_by_day.has(target_day):
				for gi_var: Variant in league.schedule_by_day[target_day] as Array:
					var g: Dictionary = league.schedule[int(gi_var)]
					if not bool(g["played"]):
						g["played"] = true
						g["cancelled_by_strike"] = true
						cancelled_games += 1
		if career_state == null:
			league.current_day += c_days
		summaries.append("파업으로 %d일(%d경기) 취소" % [c_days, cancelled_games])

	# 2) 선수 커리어 효과
	if career_state != null and career_state is CareerState:
		var cs: CareerState = career_state as CareerState
		var me: PlayerData = cs.player
		if cs.league != null:
			match String(choice.get("id","")):
				"compromise_deal","hardline_lockout": cs.progress["last_ll_union_strike"] = cs.league.season_year
				"meet_demand","hold_firm": cs.progress["last_ll_fa_media_play"] = cs.league.season_year
		if me != null:
			for key: String in STAT_NAMES:
				if fx.has(key):
					var before := int(me.get(key))
					me.set(key, before + int(fx[key]))
					summaries.append("%s %+d" % [STAT_NAMES[key], int(me.get(key))-before])
			if fx.has("energy"):
				cs.stamina_energy = mini(100, cs.stamina_energy + int(fx.energy))
				summaries.append("기력 %+d" % fx.energy)
			if bool(fx.get("clear_injury", false)):
				me.injury_days_remaining = 0
				if me.roster_status == PlayerData.RosterStatus.INJURED_LIST:
					me.roster_status = PlayerData.RosterStatus.SECOND_TEAM
				summaries.append("부상 강행 복귀")
			if fx.has("injury_days_add"):
				me.injury_days_remaining += int(fx["injury_days_add"])
				summaries.append("재활 +%d일" % int(fx["injury_days_add"]))
			if fx.has("salary_bonus_pct"):
				me.annual_salary_krw = int(float(me.annual_salary_krw) * (1.0 + float(fx["salary_bonus_pct"])))
				summaries.append("연봉 인상")
		if fx.has("club_relation"):
			cs.club_relation = clampi(cs.club_relation + int(fx["club_relation"]), 0, 100)
			summaries.append("구단 관계 %+d" % int(fx["club_relation"]))
		if fx.has("fa_value_mult_delta"):
			summaries.append("FA 평가 배율 +%.2f" % fx.fa_value_mult_delta)
		if fx.has("fine_krw"):
			var fine: int = int(fx["fine_krw"])
			cs.personal_cash_krw -= fine
			summaries.append("벌금 %d만원" % int(fine / 10000))
		if fx.has("suspension_days"):
			cs.suspension_games += int(fx["suspension_days"])
			summaries.append("출장정지 +%d경기" % int(fx["suspension_days"]))
		if fx.has("fa_value_mult_delta"):
			cs.fa_value_mult = clampf(cs.fa_value_mult + float(fx["fa_value_mult_delta"]), 0.65, 1.60)
		if fx.has("training_points"):
			cs.training_points += int(fx["training_points"])
			summaries.append("성장 2배 훈련 +%d회" % int(fx["training_points"]))

	if summaries.is_empty():
		return base_log
	return "%s (%s)" % [base_log, ", ".join(summaries)]

const STAT_NAMES := {"contact":"컨택","power":"파워","eye":"선구","fielding":"수비","clutch":"클러치","control":"제구","stuff":"구위","stamina":"체력","composure":"위기","work_ethic":"훈련 태도"}
static func career_choice(original: Dictionary, cs: CareerState) -> Dictionary:
	var ch := original.duplicate(true)
	var fx: Dictionary = ch.effects
	var me := cs.player
	var hint := PackedStringArray()
	if me.is_pitcher():
		for old: String in ["contact","eye","clutch","fielding","power"]:
			if fx.has(old):
				var target := "composure" if old == "clutch" else ("stuff" if old == "power" else "control")
				fx[target] = fx.get(target, fx[old])
				fx.erase(old)
	else:
		fx.erase("control")
	for k: String in STAT_NAMES:
		if fx.has(k):
			fx[k] = mini(int(fx[k]), maxi(0,99-int(me.get(k))))
			hint.append("%s +%d" % [STAT_NAMES[k],fx[k]] if fx[k] else "%s 최대" % STAT_NAMES[k])
	if fx.has("energy"):
		fx.energy = mini(int(fx.energy),100-cs.stamina_energy)
		hint.append("기력 %+d" % fx.energy)
	if fx.has("club_relation"):
		fx.club_relation = clampi(int(fx.club_relation),-cs.club_relation,100-cs.club_relation)
		hint.append("구단 관계 %+d" % fx.club_relation)
	if fx.has("fa_value_mult_delta"):
		fx.fa_value_mult_delta = minf(float(fx.fa_value_mult_delta),maxf(0.0,1.60-cs.fa_value_mult))
		hint.append("FA 평가 배율 +%.2f" % fx.fa_value_mult_delta)
	if fx.has("cancel_league_days"): hint.append("%d일 일정 취소" % fx.cancel_league_days)
	if ch.get("id","") == "compromise_deal": ch.label = "노사 타협 지지 · 정상 진행"
	if ch.get("id","") == "meet_demand": ch.label = "에이전트와 연봉 인상 합의"
	if fx.has("salary_bonus_pct"): hint.append("연봉 +%d%%" % roundi(fx.salary_bonus_pct*100))
	if fx.has("fine_krw"): hint.append("벌금 %d만원" % (fx.fine_krw/10000))
	if fx.has("suspension_days"): hint.append("출장정지 %d경기" % fx.suspension_days)
	if fx.has("training_points"): hint.append("성장 2배권 %d장" % fx.training_points)
	if fx.has("clear_injury"): hint.append("부상 해제")
	if fx.has("injury_days_add"): hint.append("재활 +%d일" % fx.injury_days_add)
	ch.hint = " · ".join(hint)
	return ch
