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


func pick_random_event(mode_tag: String, category_filter: String = "") -> Dictionary:
	var pool: Array[Dictionary] = []
	for ev: Dictionary in all_events:
		var modes: Array = ev.get("modes", []) as Array
		if not modes.is_empty() and not modes.has(mode_tag):
			continue
		if not category_filter.is_empty() and String(ev.get("category", "")) != category_filter:
			continue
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
	var fx: Dictionary = choice.get("effects", {}) as Dictionary
	var summaries: PackedStringArray = PackedStringArray()
	var base_log: String = String(fx.get("log", "결정이 반영되었습니다."))

	# 1) GM 구단 효과
	if league != null and not league.user_team_id.is_empty():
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
		if fx.has("cancel_league_days"):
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
		if me != null:
			if fx.has("contact"):
				me.contact = clampi(me.contact + int(fx["contact"]), 15, 99)
			if fx.has("power"):
				me.power = clampi(me.power + int(fx["power"]), 15, 99)
			if fx.has("eye"):
				me.eye = clampi(me.eye + int(fx["eye"]), 15, 99)
			if fx.has("fielding"):
				me.fielding = clampi(me.fielding + int(fx["fielding"]), 15, 99)
			if fx.has("clutch"):
				me.clutch = clampi(me.clutch + int(fx["clutch"]), 15, 99)
			if fx.has("control"):
				me.control = clampi(me.control + int(fx["control"]), 15, 99)
			if fx.has("mental"):
				me.mental = clampi(me.mental + int(fx["mental"]), 15, 99)
			if fx.has("durability"):
				me.durability = clampi(me.durability + int(fx["durability"]), 15, 99)
			if fx.has("work_ethic"):
				me.work_ethic = clampi(me.work_ethic + int(fx["work_ethic"]), 15, 99)
			if bool(fx.get("clear_injury", false)):
				me.injury_days_remaining = 0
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
		if fx.has("fine_krw"):
			var fine: int = int(fx["fine_krw"])
			cs.personal_cash_krw -= fine
			summaries.append("벌금 %d만원" % int(fine / 10000))
		if fx.has("suspension_days"):
			cs.suspension_games += int(fx["suspension_days"])
			summaries.append("출장정지 +%d경기" % int(fx["suspension_days"]))
		if fx.has("fa_value_mult_delta"):
			cs.fa_value_mult = clampf(cs.fa_value_mult + float(fx["fa_value_mult_delta"]), 0.65, 1.55)
		if fx.has("training_points"):
			cs.training_points += int(fx["training_points"])
			summaries.append("성장 2배 훈련 +%d회" % int(fx["training_points"]))

	if summaries.is_empty():
		return base_log
	return "%s (%s)" % [base_log, ", ".join(summaries)]
