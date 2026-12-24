class_name SaveManager
extends RefCounted
## KboDataStore 플러그인 기반 다중 슬롯 세이브/로드 엔진 (GM 모드 & 선수 커리어 모드 풀 직렬화).

const SLOT_IDS: Array[String] = ["slot_1", "slot_2", "slot_3", "slot_4", "slot_5"]

const PREV_SUFFIX: String = "_prev"

var _store: KboDataStore = KboDataStore.new()


# =====================================================================
# 공개 API: GM / 커리어 저장 · 로드 · 슬롯 요약 조회 · 삭제
# =====================================================================

func save_gm_slot(slot_id: String, league: LeagueState, season_sim: SeasonSimulator) -> Error:
	if league == null:
		return ERR_INVALID_PARAMETER
	var team: TeamData = league.get_team(league.user_team_id)
	var meta: Dictionary = {
		"mode": "GM",
		"title": "%s (%d년)" % [team.team_name if team != null else league.user_team_id, league.season_year],
		"subtitle": "%s | %d승 %d패 %d무 | %d/144G" % [
			league.current_date_string(),
			team.wins if team != null else 0,
			team.losses if team != null else 0,
			team.draws if team != null else 0,
			league.team_games_played(league.user_team_id),
		],
		"saved_at_str": Time.get_datetime_string_from_system(false, true),
		# 메인 화면 "최근 플레이" 카드용 (예전 저장 파일에는 없으므로 읽을 때 기본값을 쓴다)
		"team_id": league.user_team_id,
		"headline": team.team_name if team != null else league.user_team_id,
		"line1": "%d 시즌 · %s" % [league.season_year, league.current_date_string()],
		"line2": "%d승 %d패 · %d/144경기" % [
			team.wins if team != null else 0,
			team.losses if team != null else 0,
			league.team_games_played(league.user_team_id),
		],
	}
	var payload: Dictionary = {
		"meta": meta,
		"league": _serialize_league(league),
		"operations": _operations(season_sim) if season_sim else {},
		"news_log": season_sim.news_log.duplicate() if season_sim != null else [],
	}
	return _store.save_slot(slot_id, payload, true)


func save_career_slot(slot_id: String, career_mgr: CareerManager) -> Error:
	if career_mgr == null or career_mgr.state == null or career_mgr.state.player == null:
		return ERR_INVALID_PARAMETER
	var st: CareerState = career_mgr.state
	var t: TeamData = st.league.get_team(st.player.team_id) if st.league != null else null
	var meta: Dictionary = {
		"mode": "CAREER",
		"title": "[커리어] %s (%s, %d세)" % [st.player.display_name, st.player.role_label(), st.player.age],
		"subtitle": "%s | OVR %.0f | 시즌 %d년차 | 우승 %d회" % [
			t.team_name if t != null else ("대학 %d학년" % st.college_year if st.went_to_college else "드래프트"),
			st.player.overall(),
			st.career_season_no,
			st.championships_won,
		],
		"saved_at_str": Time.get_datetime_string_from_system(false, true),
		"team_id": st.player.team_id,
		"headline": st.player.display_name,
		"line1": t.team_name if t != null else ("대학 %d학년" % st.college_year if st.went_to_college else "드래프트 대기"),
		"line2": "OVR %.0f · %d년차" % [st.player.overall(), st.career_season_no],
	}
	var payload: Dictionary = {
		"meta": meta,
		"career": _serialize_career(st),
	}
	return _store.save_slot(slot_id, payload, true)


func get_slot_summaries() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var ids: Array[String] = SLOT_IDS.duplicate()
	var files: Array[String] = _store.list_slots()
	for prev: String in files:
		if prev.begins_with("auto_") and prev.ends_with(PREV_SUFFIX):
			ids.append(prev) # 새 게임을 시작하며 밀려난 자동 저장
	for sid: String in ids:
		var raw: Dictionary = _store.load_slot(sid, true)
		if raw.is_empty() and files.has(sid): # 파일은 있는데 읽지 못함: 비어 있다고 하면 덮어써 버린다
			list.append({"slot_id": sid, "empty": false, "broken": true, "mode": "", "title": "[읽을 수 없음]", "subtitle": "저장하면 이 파일은 옆에 따로 남겨 둡니다", "saved_at_str": ""})
		elif raw.is_empty():
			list.append({"slot_id": sid, "empty": true, "mode": "", "title": "[비어 있음]", "subtitle": "저장된 데이터 없음", "saved_at_str": ""})
		else:
			var payload: Dictionary = raw.get("payload", {}) as Dictionary
			var meta: Dictionary = payload.get("meta", {}) as Dictionary
			list.append({
				"slot_id": sid,
				"empty": false,
				"mode": String(meta.get("mode", "GM")),
				"title": String(meta.get("title", sid)),
				"subtitle": String(meta.get("subtitle", "")),
				"saved_at_str": String(meta.get("saved_at_str", "")),
			})
	return list


## 슬롯의 요약 정보(meta)만 돌려준다. 슬롯이 없으면 빈 Dictionary.
func get_slot_meta(slot_id: String) -> Dictionary:
	if not has_slot(slot_id):
		return {}
	var raw: Dictionary = _store.load_slot(slot_id, true)
	if raw.is_empty():
		return {}
	var payload: Dictionary = raw.get("payload", {}) as Dictionary
	return payload.get("meta", {}) as Dictionary


## 반환: { "ok": bool, "mode": "GM"|"CAREER", "league": LeagueState, "season_sim": SeasonSimulator, "career_mgr": CareerManager, "reason": String }
func load_slot_into_objects(slot_id: String) -> Dictionary:
	var raw: Dictionary = _store.load_slot(slot_id, true)
	if raw.is_empty():
		return {"ok": false, "reason": "해당 슬롯에 저장된 데이터가 없습니다."}
	var payload: Dictionary = raw.get("payload", {}) as Dictionary
	var meta: Dictionary = payload.get("meta", {}) as Dictionary
	var mode: String = String(meta.get("mode", ""))

	if mode == "GM":
		var lg: LeagueState = _deserialize_league(payload.get("league", {}) as Dictionary)
		var sim: SeasonSimulator = SeasonSimulator.new(lg)
		_restore_operations(sim,payload.get("operations",{}))
		var saved_news: Array = payload.get("news_log", []) as Array
		sim.news_log.clear()
		for item: Variant in saved_news:
			sim.news_log.append(String(item))
		return {"ok": true, "mode": "GM", "league": lg, "season_sim": sim, "reason": "GM 슬롯(%s) 불러오기 완료!" % slot_id}

	if mode == "CAREER":
		var cm: CareerManager = CareerManager.new()
		cm.state = _deserialize_career(payload.get("career", {}) as Dictionary)
		return {"ok": true, "mode": "CAREER", "career_mgr": cm, "reason": "커리어 슬롯(%s) 불러오기 완료!" % slot_id}

	return {"ok": false, "reason": "지원하지 않는 세이브 형식입니다."}


func delete_slot(slot_id: String) -> Error:
	return _store.delete_slot(slot_id)


func has_slot(slot_id: String) -> bool:
	return slot_id.is_valid_filename() and FileAccess.file_exists("%s/%s.kbosave" % [KboDataStore.SAVE_ROOT_DIR, slot_id])


## 읽을 수 없는 저장 파일 위에 새로 저장하기 전에 "<슬롯>_broken"으로 옮겨 남긴다 (나중에 살릴 수 있게).
func set_aside_if_broken(slot_id: String) -> void:
	var path: String = "%s/%s.kbosave" % [KboDataStore.SAVE_ROOT_DIR, slot_id]
	if FileAccess.file_exists(path) and _store.load_slot(slot_id, true).is_empty():
		DirAccess.rename_absolute(path, path.replace(".kbosave", "_broken.kbosave"))


## 다른 게임으로 넘어가기 전에 기존 자동 저장을 하나 남겨 둔다.
func keep_previous(slot_id: String) -> void:
	var path: String = "%s/%s.kbosave" % [KboDataStore.SAVE_ROOT_DIR, slot_id]
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(path, path.replace(".kbosave", PREV_SUFFIX + ".kbosave"))


func save_match(slot_id: String, snapshot: Dictionary) -> Error:
	return _store.save_slot(slot_id, snapshot)


func load_match(slot_id: String) -> Dictionary:
	return _store.load_slot(slot_id).get("payload", {}) as Dictionary


# =====================================================================
# 직렬화 / 역직렬화 내부 구현
# =====================================================================

static func _serialize_pitch_type(pt: PitchTypeData) -> Dictionary:
	return {
		"pitch_id": pt.pitch_id,
		"display_name": pt.display_name,
		"category": int(pt.category),
		"grade": pt.grade,
		"velocity_ratio": pt.velocity_ratio,
		"horizontal_break_m": pt.horizontal_break_m,
		"vertical_break_m": pt.vertical_break_m,
	}


static func _deserialize_pitch_type(d: Dictionary) -> PitchTypeData:
	# 꺾임은 종류와 가치로 정해지므로 다시 만든다 (예전 저장 파일도 새 궤적을 쓴다)
	return PitchTypeData.create_preset(int(d.get("category", 0)) as PitchTypeData.PitchCategory, int(d.get("grade", 70)))


static func _serialize_player(p: PlayerData) -> Dictionary:
	var rep: Array[Dictionary] = []
	for pt: PitchTypeData in p.pitch_repertoire:
		rep.append(_serialize_pitch_type(pt))
	return {
		"player_id": p.player_id, "display_name": p.display_name, "team_id": p.team_id,
		"age": p.age, "role": int(p.role), "position": p.position,
		"bats": int(p.bats), "throws": int(p.throws), "nationality": p.nationality,
		"pitcher_role": int(p.pitcher_role), "pitching_form": int(p.pitching_form),
		"batting_form": int(p.batting_form), "years_pro": p.years_pro,
		"height_cm": p.height_cm, "weight_kg": p.weight_kg, "talents": p.talents, "innate_trait": p.innate_trait,
		"roster_status": int(p.roster_status), "demoted_day_index": p.demoted_day_index,
		"injury_days_remaining": p.injury_days_remaining,
		"foreign_category": int(p.foreign_category), "foreign_contract_usd": p.foreign_contract_usd,
		"foreign_signed_month": p.foreign_signed_month, "foreign_signed_day": p.foreign_signed_day,
		"foreign_renewal_year": p.foreign_renewal_year, "replaces_player_id": p.replaces_player_id,
		"temp_monthly_usd": p.temp_monthly_usd, "futures_games": p.futures_games,
		"futures_exp": p.futures_exp, "adaptation_penalty": p.adaptation_penalty,
		"annual_salary_krw": p.annual_salary_krw, "fa_years_accrued": p.fa_years_accrued, "fa_end_year": p.fa_end_year,
		"contact": p.contact, "power": p.power, "eye": p.eye,
		"speed": p.speed, "fielding": p.fielding, "clutch": p.clutch,
		"velocity": p.velocity, "control": p.control, "stuff": p.stuff, "movement": p.movement,
		"stamina": p.stamina, "composure": p.composure, "pitch_repertoire": rep,
		"potential": p.potential, "peak_age": p.peak_age,
		"work_ethic": p.work_ethic,
		"greed": p.greed, "adaptation": p.adaptation,
		"homesickness_risk": p.homesickness_risk, "slacking_risk": p.slacking_risk,
		"morale": p.morale,
		"last_bat_day":p.last_bat_day,"assigned_number":p.assigned_number,"fatigue": p.fatigue, "last_pitched_day": p.last_pitched_day,
		"last_pitch_total": p.last_pitch_total, "consecutive_pitch_days": p.consecutive_pitch_days, "last_start_day": p.last_start_day,
	}


static func _deserialize_player(d: Dictionary) -> PlayerData:
	var p: PlayerData = PlayerData.new()
	p.player_id = String(d.get("player_id", ""))
	p.display_name = String(d.get("display_name", ""))
	p.team_id = String(d.get("team_id", ""))
	p.age = int(d.get("age", 25))
	p.role = int(d.get("role", 0)) as PlayerData.RoleType
	p.position = String(d.get("position", "CF"))
	p.bats = int(d.get("bats", 0)) as PlayerData.Handedness
	p.throws = int(d.get("throws", 0)) as PlayerData.Handedness
	p.nationality = String(d.get("nationality", "KOR"))
	p.pitcher_role = int(d.get("pitcher_role", 0)) as PlayerData.PitcherRole
	p.pitching_form = int(d.get("pitching_form", int(PlayerData.PitchingForm.THREE_QUARTER))) as PlayerData.PitchingForm
	p.batting_form = int(d.get("batting_form", int(PlayerData.BattingForm.STANDARD))) as PlayerData.BattingForm
	p.years_pro = int(d.get("years_pro", 1))
	p.height_cm = int(d.get("height_cm", 183))
	p.weight_kg = int(d.get("weight_kg", 85))
	for tk: String in p.talents.keys():
		p.talents[tk] = clampi(int((d.get("talents", {}) as Dictionary).get(tk, 2)), 1, 3)
	p.innate_trait = String(d.get("innate_trait", ""))
	p.roster_status = int(d.get("roster_status", 0)) as PlayerData.RosterStatus
	p.demoted_day_index = int(d.get("demoted_day_index", -999))
	p.injury_days_remaining = int(d.get("injury_days_remaining", 0))
	p.foreign_category = int(d.get("foreign_category", 0)) as PlayerData.ForeignCategory
	p.foreign_contract_usd = int(d.get("foreign_contract_usd", 0))
	p.foreign_signed_month = int(d.get("foreign_signed_month", 1))
	p.foreign_signed_day = int(d.get("foreign_signed_day", 1))
	p.foreign_renewal_year = int(d.get("foreign_renewal_year", 1))
	p.replaces_player_id = String(d.get("replaces_player_id", ""))
	p.temp_monthly_usd = int(d.get("temp_monthly_usd", 0))
	p.futures_games = int(d.get("futures_games", 0))
	p.futures_exp = float(d.get("futures_exp", 0.0))
	p.adaptation_penalty = int(d.get("adaptation_penalty", 0))
	p.annual_salary_krw = int(d.get("annual_salary_krw", 100_000_000))
	p.fa_end_year = int(d.get("fa_end_year",0))
	p.fa_years_accrued = int(d.get("fa_years_accrued", 0))
	p.contact = int(d.get("contact", 60))
	p.power = int(d.get("power", 60))
	p.eye = int(d.get("eye", 60))
	p.speed = int(d.get("speed", 60))
	p.fielding = int(d.get("fielding", 60))
	p.clutch = int(d.get("clutch", 60))
	p.velocity = int(d.get("velocity", 65))
	p.control = int(d.get("control", 65))
	p.stuff = int(d.get("stuff", 65))
	p.movement = int(d.get("movement", p.stuff)) # 변화 추가 이전 저장 파일은 구위 값을 사용
	p.stamina = int(d.get("stamina", 70))
	p.composure = int(d.get("composure", 65))
	p.potential = int(d.get("potential", 75))
	p.peak_age = int(d.get("peak_age", 28))
	p.work_ethic = int(d.get("work_ethic", 70))
	p.greed = int(d.get("greed", 50))
	p.adaptation = int(d.get("adaptation", 100))
	p.homesickness_risk = int(d.get("homesickness_risk", 0))
	p.slacking_risk = int(d.get("slacking_risk", 0))
	p.morale = int(d.get("morale", 55))
	p.last_bat_day=int(d.get("last_bat_day",-99))
	p.assigned_number=int(d.get("assigned_number",0))
	p.fatigue = float(d.get("fatigue", 0.0))
	p.last_pitched_day = int(d.get("last_pitched_day", -99))
	p.last_pitch_total = int(d.get("last_pitch_total",0))
	p.consecutive_pitch_days = int(d.get("consecutive_pitch_days", 0))
	p.last_start_day = int(d.get("last_start_day", -99))
	p.pitch_repertoire.clear()
	var rep: Array = d.get("pitch_repertoire", []) as Array
	for item: Variant in rep:
		if item is Dictionary:
			p.pitch_repertoire.append(_deserialize_pitch_type(item as Dictionary))
	return p


static func _serialize_team(t: TeamData) -> Dictionary:
	return {
		"team_id": t.team_id, "team_name": t.team_name, "short_name": t.short_name,
		"c1": [t.primary_color.r, t.primary_color.g, t.primary_color.b, t.primary_color.a],
		"c2": [t.secondary_color.r, t.secondary_color.g, t.secondary_color.b, t.secondary_color.a],
		"budget_krw": t.budget_krw, "cash_krw": t.cash_krw, "sponsor_income_krw": t.sponsor_income_krw,
		"ticket_income_season_krw": t.ticket_income_season_krw,
		"foreign_spend_krw": t.foreign_spend_krw, "payroll_krw": t.payroll_krw,
		"foreign_replacements_used": t.foreign_replacements_used,
		"asian_quota_replacements_used": t.asian_quota_replacements_used,
		"wins": t.wins, "losses": t.losses, "draws": t.draws,
		"streak": t.streak, "public_opinion": t.public_opinion,
	}


static func _deserialize_team(d: Dictionary) -> TeamData:
	var t: TeamData = TeamData.new()
	t.team_id = String(d.get("team_id", ""))
	t.team_name = String(d.get("team_name", ""))
	t.short_name = String(d.get("short_name", ""))
	var c1: Array = d.get("c1", [0.2, 0.3, 0.6, 1.0]) as Array
	var c2: Array = d.get("c2", [0.9, 0.9, 0.9, 1.0]) as Array
	if c1.size() >= 4:
		t.primary_color = Color(float(c1[0]), float(c1[1]), float(c1[2]), float(c1[3]))
	if c2.size() >= 4:
		t.secondary_color = Color(float(c2[0]), float(c2[1]), float(c2[2]), float(c2[3]))
	for def: Dictionary in RosterGenerator.get_team_defs(): # 예전 저장 파일도 지금 구단 색을 쓴다
		if def["id"] == t.team_id:
			t.primary_color = def["c1"]
			t.secondary_color = def["c2"]
	t.budget_krw = int(d.get("budget_krw", 18_000_000_000))
	t.cash_krw = int(d.get("cash_krw", 6_000_000_000))
	t.sponsor_income_krw = int(d.get("sponsor_income_krw", 6_000_000_000))
	t.ticket_income_season_krw = int(d.get("ticket_income_season_krw", 0))
	t.foreign_spend_krw = int(d.get("foreign_spend_krw", 0))
	t.payroll_krw = int(d.get("payroll_krw", 0))
	t.foreign_replacements_used = int(d.get("foreign_replacements_used", 0))
	t.asian_quota_replacements_used = int(d.get("asian_quota_replacements_used", 0))
	t.wins = int(d.get("wins", 0))
	t.losses = int(d.get("losses", 0))
	t.draws = int(d.get("draws", 0))
	t.streak = int(d.get("streak", 0))
	t.public_opinion = int(d.get("public_opinion", 55))
	return t


static func _serialize_league(lg: LeagueState) -> Dictionary:
	var t_arr: Array[Dictionary] = []
	for t: TeamData in lg.teams:
		t_arr.append(_serialize_team(t))
	var p_arr: Array[Dictionary] = []
	for pid: String in lg.players.keys():
		p_arr.append(_serialize_player(lg.players[pid] as PlayerData))

	var sb: Dictionary = {}
	for pid: String in lg.season_batting.keys():
		sb[pid] = (lg.season_batting[pid] as BattingLine).to_dict()
	var sp: Dictionary = {}
	for pid: String in lg.season_pitching.keys():
		sp[pid] = (lg.season_pitching[pid] as PitchingLine).to_dict()
	var cb: Dictionary = {}
	for pid: String in lg.career_batting.keys():
		cb[pid] = (lg.career_batting[pid] as BattingLine).to_dict()
	var cp: Dictionary = {}
	for pid: String in lg.career_pitching.keys():
		cp[pid] = (lg.career_pitching[pid] as PitchingLine).to_dict()

	return {
		"season_year": lg.season_year,
		"current_day": lg.current_day,
		"user_team_id": lg.user_team_id,
		"auto_manage_user_team": lg.auto_manage_user_team,
		"teams": t_arr,
		"players": p_arr,
		"schedule": lg.schedule,
		"season_batting": sb,
		"season_pitching": sp,
		"career_batting": cb,
		"career_pitching": cp,
		"rotation_index": lg.rotation_index,
		"team_runs_scored": lg.team_runs_scored,
		"team_runs_allowed": lg.team_runs_allowed,
		"gm_plans": lg.gm_plans, "gm_strategy": lg.gm_strategy,
		"custom_lineup_ids": lg.custom_lineup_ids,
		"custom_lineup_positions": lg.custom_lineup_positions,
		"custom_rotation_ids": lg.custom_rotation_ids,
	}


static func _deserialize_league(d: Dictionary) -> LeagueState:
	var lg: LeagueState = LeagueState.new()
	lg.season_year = int(d.get("season_year", 2027))
	lg.current_day = int(d.get("current_day", 0))
	lg.user_team_id = String(d.get("user_team_id", ""))
	lg.auto_manage_user_team = bool(d.get("auto_manage_user_team", false))

	for td: Variant in d.get("teams", []) as Array:
		if td is Dictionary:
			lg.add_team(_deserialize_team(td as Dictionary))
	for pd: Variant in d.get("players", []) as Array:
		if pd is Dictionary:
			lg.add_player(_deserialize_player(pd as Dictionary))

	# 일정 & 일자별 인덱스 복원
	lg.schedule.clear()
	lg.schedule_by_day.clear()
	for idx: int in range((d.get("schedule", []) as Array).size()):
		var g: Dictionary = (d["schedule"] as Array)[idx] as Dictionary
		# JSON 파싱 시 숫자가 float가 될 수 있으므로 정수 정규화
		g["game_id"] = int(g.get("game_id", idx))
		g["day"] = int(g.get("day", 0))
		g["game_day_no"] = int(g.get("game_day_no", 0))
		g["away_runs"] = int(g.get("away_runs", 0))
		g["home_runs"] = int(g.get("home_runs", 0))
		g["innings"] = int(g.get("innings", 0))
		lg.schedule.append(g)
		var day_k: int = int(g["day"])
		if not lg.schedule_by_day.has(day_k):
			lg.schedule_by_day[day_k] = [] as Array[int]
		(lg.schedule_by_day[day_k] as Array[int]).append(idx)

	var sb: Dictionary = d.get("season_batting", {}) as Dictionary
	for pid: String in sb.keys():
		lg.season_batting[pid] = BattingLine.from_dict(sb[pid] as Dictionary)
	var sp: Dictionary = d.get("season_pitching", {}) as Dictionary
	for pid: String in sp.keys():
		lg.season_pitching[pid] = PitchingLine.from_dict(sp[pid] as Dictionary)
	var cb: Dictionary = d.get("career_batting", {}) as Dictionary
	for pid: String in cb.keys():
		lg.career_batting[pid] = BattingLine.from_dict(cb[pid] as Dictionary)
	var cp: Dictionary = d.get("career_pitching", {}) as Dictionary
	for pid: String in cp.keys():
		lg.career_pitching[pid] = PitchingLine.from_dict(cp[pid] as Dictionary)

	var rot: Dictionary = d.get("rotation_index", {}) as Dictionary
	for k: String in rot.keys():
		lg.rotation_index[k] = int(rot[k])
	var rs: Dictionary = d.get("team_runs_scored", {}) as Dictionary
	for k2: String in rs.keys():
		lg.team_runs_scored[k2] = int(rs[k2])
	var ra: Dictionary = d.get("team_runs_allowed", {}) as Dictionary
	for k3: String in ra.keys():
		lg.team_runs_allowed[k3] = int(ra[k3])
	lg.gm_plans = d.get("gm_plans",{})
	lg.gm_strategy = d.get("gm_strategy",{})
	var cl_ids: Dictionary = d.get("custom_lineup_ids", {}) as Dictionary
	for k4: String in cl_ids.keys():
		var arr_id: Array[String] = []
		for item: Variant in (cl_ids[k4] as Array):
			arr_id.append(String(item))
		lg.custom_lineup_ids[k4] = arr_id
	var cl_pos: Dictionary = d.get("custom_lineup_positions", {}) as Dictionary
	for k5: String in cl_pos.keys():
		var arr_pos: Array[String] = []
		for item2: Variant in (cl_pos[k5] as Array):
			arr_pos.append(String(item2))
		lg.custom_lineup_positions[k5] = arr_pos
	var cr_ids: Dictionary = d.get("custom_rotation_ids", {}) as Dictionary
	for k6: String in cr_ids.keys():
		var arr_rot: Array[String] = []
		for item3: Variant in (cr_ids[k6] as Array):
			arr_rot.append(String(item3))
		lg.custom_rotation_ids[k6] = arr_rot
	return lg


static func _serialize_career(st: CareerState) -> Dictionary:
	return {
		"stage": int(st.stage),
		"progress": st.progress, "trust": st.manager_trust, "form_days": st.form_days,
		"selected_style": st.selected_style, "retired": st.retired,
		"player": _serialize_player(st.player) if st.player != null else {},
		"league": _serialize_league(st.league) if st.league != null else {},
		"draft_team_id": st.draft_team_id,
		"draft_round": st.draft_round,
		"went_to_college": st.went_to_college,
		"college_year": st.college_year,
		"college_semester": st.college_semester,
		"college_mvps": st.college_mvps,
		"career_season_no": st.career_season_no,
		"club_relation": st.club_relation,
		"personal_cash_krw": st.personal_cash_krw,
		"suspension_games": st.suspension_games,
		"fa_value_mult": st.fa_value_mult,
		"training_points": st.training_points,
		"training_xp": st.training_xp,
		"pitch_lessons": st.pitch_lessons,
		"faced_pitchers": st.faced_pitchers,
		"hidden_talent": st.hidden_talent,
		"hidden_reps": st.hidden_reps,
		"championships_won": st.championships_won,
		"is_starter_lineup": st.is_starter_lineup,
		"stamina_energy": st.stamina_energy,
		"acquired_traits": st.acquired_traits,
		"active_mission": st.active_mission,
		"missions_completed": st.missions_completed,
		"match_token": st.match_token,
		"match_speed": st.match_speed,
		"pending_fa_offers": st.pending_fa_offers,
		"pending_salary_offer_krw": st.pending_salary_offer_krw,
		"history_log": st.history_log,
	}


static func _deserialize_career(d: Dictionary) -> CareerState:
	var st: CareerState = CareerState.new()
	st.stage = int(d.get("stage", 0)) as CareerState.Stage
	st.progress = d.get("progress", {})
	st.manager_trust = int(d.get("trust", 50))
	st.form_days = int(d.get("form_days", 0))
	st.selected_style = String(d.get("selected_style", ""))
	st.retired = bool(d.get("retired", false))
	var lg_dict: Dictionary = d.get("league", {}) as Dictionary
	if not lg_dict.is_empty():
		st.league = _deserialize_league(lg_dict)
		st.season_sim = SeasonSimulator.new(st.league)
	var p_dict: Dictionary = d.get("player", {}) as Dictionary
	if not p_dict.is_empty():
		var p_id: String = String(p_dict.get("player_id", ""))
		if st.league != null and st.league.players.has(p_id):
			st.player = st.league.get_player(p_id)
		else:
			st.player = _deserialize_player(p_dict)
	st.draft_team_id = String(d.get("draft_team_id", ""))
	st.draft_round = int(d.get("draft_round", 0))
	st.went_to_college = bool(d.get("went_to_college", false))
	st.college_year = int(d.get("college_year", 1))
	st.college_semester = int(d.get("college_semester", 1))
	st.college_mvps = int(d.get("college_mvps", 0))
	st.career_season_no = int(d.get("career_season_no", 1))
	st.club_relation = int(d.get("club_relation", 65))
	st.personal_cash_krw = int(d.get("personal_cash_krw", 30_000_000))
	st.suspension_games = int(d.get("suspension_games", 0))
	st.fa_value_mult = float(d.get("fa_value_mult", 1.0))
	st.training_points = int(d.get("training_points", 0))
	for xk: String in (d.get("training_xp", {}) as Dictionary).keys():
		st.training_xp[xk] = float((d["training_xp"] as Dictionary)[xk])
	st.pitch_lessons = d.get("pitch_lessons", {}) as Dictionary
	st.faced_pitchers = d.get("faced_pitchers", {}) as Dictionary
	st.hidden_talent = String(d.get("hidden_talent", ""))
	st.hidden_reps = int(d.get("hidden_reps", 0))
	st.championships_won = int(d.get("championships_won", 0))
	st.is_starter_lineup = bool(d.get("is_starter_lineup", false))
	st.stamina_energy = int(d.get("stamina_energy", 88))
	st.acquired_traits.clear()
	for tr: Variant in d.get("acquired_traits", []) as Array:
		st.acquired_traits.append(String(tr))
	var am: Dictionary = d.get("active_mission", {}) as Dictionary
	if not am.is_empty():
		st.active_mission = am
	st.missions_completed = int(d.get("missions_completed", 0))
	st.match_token = int(d.get("match_token", 0))
	st.match_speed = maxi(1, int(d.get("match_speed", 4)))
	st.pending_salary_offer_krw = int(d.get("pending_salary_offer_krw", 0))
	st.pending_fa_offers.clear()
	for o: Variant in d.get("pending_fa_offers", []) as Array:
		if o is Dictionary:
			st.pending_fa_offers.append(o as Dictionary)
	st.history_log.clear()
	for s: Variant in d.get("history_log", []) as Array:
		st.history_log.append(String(s))
	return st

static func _operations(sim: SeasonSimulator) -> Dictionary:
	var data := {"paused":sim.paused_game,"series":{},"rng":str(sim._rng.state)}
	var pm := sim.postseason_mgr
	for key in ["stage","higher_seed_id","lower_seed_id","higher_wins","lower_wins","wins_needed","max_games","games_played_in_series","_seeds","series_logs","series_history","awards_summary","champion_team_id","champion_team_name"]:
		data.series[key]=pm.get(key)
	if sim.autumn: data.fall=_serialize_league(sim.autumn)
	for key in ["draft_class","fa_market"]:
		data[key]=[]
		for entry in sim.front_office_market.get(key):
			var row: Dictionary=entry.duplicate()
			row.player=_serialize_player(entry.player)
			data[key].append(row)
	return data

static func _restore_operations(sim: SeasonSimulator,data: Dictionary) -> void:
	if data.is_empty(): return
	sim.paused_game=data.paused
	sim._rng.state=int(data.rng)
	if data.has("fall"): sim.autumn=_deserialize_league(data.fall)
	for key in data.series:
		var value: Variant=data.series[key]
		if value is Array: sim.postseason_mgr.get(key).assign(value)
		else: sim.postseason_mgr.set(key,value)
	for key in ["draft_class","fa_market"]:
		var entries: Array=sim.front_office_market.get(key)
		entries.clear()
		for item in data[key]:
			var row: Dictionary=item.duplicate()
			var player := _deserialize_player(row.player)
			row.player=sim.league.get_player(player.player_id) if sim.league.players.has(player.player_id) else player
			entries.append(row)
