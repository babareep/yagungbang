extends Node
## Phase 2 단위 테스트 & 통합 검증:
## 1) 기본 기록 비율 공식 (AVG/OBP/SLG/OPS/BABIP, ERA/WHIP/K9/BB9/HR9/이닝 표기)
## 2) 세이버메트릭스 공식 (wOBA / wRC+ / FIP / ERA+) 수기 계산값 대조
## 3) 144경기 스케줄러 (팀당 144경기, 상대별 16경기, 홈/원정 8:8, 월요일 휴식, 중복 편성 없음)
## 4) 로스터 생성기 (1군 29명, 외국인 3+1, 동일 포지션 최대 2명, 샐러리캡/상한)
## 5) 1·2군 10일 재등록 제한 & 1:1 스왑
## 6) 정규시즌 720경기 풀 시뮬레이션 + 리그 지표 현실성 + 세이버 정합성(리그 wRC+ = 100, 리그 FIP = 리그 ERA)

var _failed: int = 0
var _passed: int = 0


func _ready() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + label)
		print("  [FAIL] ", label)


func _near(a: float, b: float, eps: float) -> bool:
	return absf(a - b) <= eps


func _run() -> void:
	_test_rate_formulas()
	_test_saber_formulas()
	_test_schedule()
	_test_roster_and_rules()
	_test_full_season()
	print("=== PHASE 2 TESTS: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _test_rate_formulas() -> void:
	var b: BattingLine = BattingLine.new()
	b.ab = 500
	b.h = 150
	b.doubles = 30
	b.triples = 5
	b.hr = 20
	b.bb = 60
	b.hbp = 5
	b.sf = 5
	b.so = 100
	_check(_near(b.avg(), 0.300, 0.0001), "AVG .300")
	_check(_near(b.obp(), 215.0 / 570.0, 0.0001), "OBP 215/570")
	_check(_near(b.slg(), 0.500, 0.0001), "SLG .500 (TB 250)")
	_check(_near(b.ops(), 215.0 / 570.0 + 0.5, 0.0001), "OPS")
	_check(_near(b.babip(), 130.0 / 385.0, 0.0001), "BABIP 130/385")

	var p: PitchingLine = PitchingLine.new()
	p.outs = 600
	p.er = 60
	p.h = 170
	p.bb = 50
	p.so = 200
	p.hr = 15
	_check(_near(p.era(), 2.70, 0.0001), "ERA 2.70")
	_check(_near(p.whip(), 1.10, 0.0001), "WHIP 1.10")
	_check(_near(p.k9(), 9.0, 0.0001), "K/9 9.0")
	_check(_near(p.bb9(), 2.25, 0.0001), "BB/9 2.25")
	_check(_near(p.hr9(), 0.675, 0.0001), "HR/9 0.675")
	p.outs = 20
	_check(p.ip_display() == "6 2/3", "IP 표기 6 2/3")
	print("[TEST 1] 기본 기록 공식 OK")


func _test_saber_formulas() -> void:
	# wRC+ (PF 1.00): ((20/600 + 0.12) / 0.12) * 100 = 127.78
	var wrc: float = SabermetricsEngine.calc_wrc_plus(20.0, 600, 0.12, 1.0)
	_check(_near(wrc, 127.7778, 0.01), "wRC+ 127.78 (got %.3f)" % wrc)
	_check(_near(SabermetricsEngine.calc_wrc_plus(0.0, 500, 0.12), 100.0, 0.0001), "평균 타자 wRC+ = 100")
	# FIP: (13*15 + 3*(40+5) - 2*200)/200 + 3.10 = 2.75
	var fip: float = SabermetricsEngine.calc_fip(15, 40, 5, 200, 200.0, 3.10)
	_check(_near(fip, 2.75, 0.0001), "FIP 2.75 (got %.3f)" % fip)
	# ERA+: 100 * 4.50 / 3.00 = 150
	_check(_near(SabermetricsEngine.calc_era_plus(3.00, 4.50), 150.0, 0.0001), "ERA+ 150")
	# wOBA: 가중치 대입 수기 계산
	var w: Dictionary = {"bb": 0.69, "hbp": 0.72, "1b": 0.89, "2b": 1.27, "3b": 1.62, "hr": 2.10}
	var b: BattingLine = BattingLine.new()
	b.ab = 500
	b.h = 150
	b.doubles = 30
	b.triples = 5
	b.hr = 20
	b.bb = 60
	b.hbp = 5
	b.sf = 5
	var expect: float = (0.69 * 60 + 0.72 * 5 + 0.89 * 95 + 1.27 * 30 + 1.62 * 5 + 2.10 * 20) / 570.0
	_check(_near(SabermetricsEngine.calc_woba(b, w), expect, 0.0001), "wOBA 수기 계산 일치 (%.4f)" % expect)
	# wRAA
	_check(_near(SabermetricsEngine.calc_wraa(0.370, 0.320, 1.25, 600), 24.0, 0.0001), "wRAA 24.0")
	print("[TEST 2] 세이버메트릭스 공식 OK (wRC+ %.2f / FIP %.2f / wOBA %.4f)" % [wrc, fip, expect])


func _test_schedule() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(777)
	_check(lg.schedule.size() == 720, "리그 총 720경기 (got %d)" % lg.schedule.size())
	var games_per_team: Dictionary = {}
	var home_per_team: Dictionary = {}
	var pair_count: Dictionary = {}
	var pair_home: Dictionary = {}
	var monday_games: int = 0
	var dup_day_team: int = 0
	var team_day_seen: Dictionary = {}
	for g: Dictionary in lg.schedule:
		var a: String = String(g["away"])
		var h: String = String(g["home"])
		games_per_team[a] = int(games_per_team.get(a, 0)) + 1
		games_per_team[h] = int(games_per_team.get(h, 0)) + 1
		home_per_team[h] = int(home_per_team.get(h, 0)) + 1
		var key: String = (a + "-" + h) if a < h else (h + "-" + a)
		pair_count[key] = int(pair_count.get(key, 0)) + 1
		pair_home[key + "@" + h] = int(pair_home.get(key + "@" + h, 0)) + 1
		var d: int = int(g["day"])
		if KboCalendar.is_monday(lg.season_year, d):
			monday_games += 1
		for tid: String in [a, h]:
			var k2: String = "%s_%d" % [tid, d]
			if team_day_seen.has(k2):
				dup_day_team += 1
			team_day_seen[k2] = true
	var all_144: bool = true
	var all_home_72: bool = true
	for t: TeamData in lg.teams:
		if int(games_per_team.get(t.team_id, 0)) != 144:
			all_144 = false
		if int(home_per_team.get(t.team_id, 0)) != 72:
			all_home_72 = false
	var all_16: bool = pair_count.size() == 45
	for k: Variant in pair_count.keys():
		if int(pair_count[k]) != 16:
			all_16 = false
	var all_8: bool = true
	for k: Variant in pair_home.keys():
		if int(pair_home[k]) != 8:
			all_8 = false
	_check(all_144, "팀당 144경기")
	_check(all_home_72, "팀당 홈 72경기")
	_check(all_16, "상대 구단별 16경기 (45개 매치업)")
	_check(all_8, "상대별 홈/원정 8:8")
	_check(monday_games == 0, "월요일 경기 없음")
	_check(dup_day_team == 0, "같은 날 한 팀 중복 편성 없음")
	var last_day: int = SeasonScheduler.last_game_day(lg)
	print("[TEST 3] 스케줄러 OK — 개막 %s ~ 최종 %s (%d일)" % [
		KboCalendar.format_date(lg.season_year, 0), KboCalendar.format_date(lg.season_year, last_day), last_day + 1,
	])


func _test_roster_and_rules() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(4242)
	_check(lg.teams.size() == 10, "10개 구단")
	for t: TeamData in lg.teams:
		var first: Array[PlayerData] = lg.get_team_players(t.team_id, PlayerData.RosterStatus.FIRST_TEAM)
		var second: Array[PlayerData] = lg.get_team_players(t.team_id, PlayerData.RosterStatus.SECOND_TEAM)
		var fr: int = 0
		var fr_p: int = 0
		var fr_b: int = 0
		var aq: int = 0
		var fr_usd: int = 0
		var max_new_ok: bool = true
		var aq_ok: bool = true
		for p: PlayerData in first:
			if p.is_foreign_regular():
				fr += 1
				fr_usd += p.foreign_contract_usd
				if p.is_pitcher():
					fr_p += 1
				else:
					fr_b += 1
				if p.foreign_renewal_year == 1 and p.foreign_contract_usd > GameConfig.FOREIGN_NEW_CAP_USD:
					max_new_ok = false
			elif p.is_asian_quota():
				aq += 1
				var cap: int = GameConfig.ASIAN_QUOTA_NEW_CAP_USD + (p.foreign_renewal_year - 1) * GameConfig.ASIAN_QUOTA_RENEW_STEP_USD
				if p.foreign_contract_usd > cap:
					aq_ok = false
		_check(first.size() == 29, "%s 1군 29명 (got %d)" % [t.team_id, first.size()])
		_check(second.size() >= 20, "%s 2군 유망주 20명 이상" % t.team_id)
		_check(fr == 3 and aq == 1, "%s 외국인 3 + 아시아쿼터 1" % t.team_id)
		_check(fr_p <= 2 and fr_b <= 2, "%s 외국인 동일 포지션 최대 2명" % t.team_id)
		_check(fr_usd <= GameConfig.FOREIGN_TEAM_SALARY_CAP_USD, "%s 외국인 합산 400만 달러 이하 (%d)" % [t.team_id, fr_usd])
		_check(max_new_ok, "%s 신규 외국인 100만 달러 상한" % t.team_id)
		_check(aq_ok, "%s 아시아쿼터 계약 상한" % t.team_id)

	# 10일 재등록 제한 & 스왑
	var tid: String = lg.teams[0].team_id
	var f_list: Array[PlayerData] = lg.get_team_players(tid, PlayerData.RosterStatus.FIRST_TEAM)
	var s_list: Array[PlayerData] = lg.get_team_players(tid, PlayerData.RosterStatus.SECOND_TEAM)
	var down: PlayerData = f_list[f_list.size() - 1]
	var up: PlayerData = s_list[0]
	var sw: Dictionary = RosterRules.swap(lg, down, up, 5)
	_check(bool(sw["ok"]), "1:1 스왑 성공")
	_check(RosterRules.first_team_count(lg, tid) == 29, "스왑 후 1군 29명 유지")
	_check(not RosterRules.can_promote(down, 10), "말소 5일차 -> 10일차 재등록 불가")
	_check(RosterRules.days_until_eligible(down, 10) == 5, "재등록까지 5일 남음")
	_check(RosterRules.can_promote(down, 15), "말소 후 10일 경과(15일차) 재등록 가능")
	var full: Dictionary = RosterRules.promote(lg, down, 15)
	_check(not bool(full["ok"]), "1군 29명 초과 등록 거부")
	print("[TEST 4/5] 로스터 생성 & 1·2군 규정 OK")


func _test_full_season() -> void:
	var lg: LeagueState = SeasonSimulator.create_new_league(20270328)
	var sim: SeasonSimulator = SeasonSimulator.new(lg, 99)
	var t0: int = Time.get_ticks_msec()
	sim.simulate_to_end()
	var elapsed: int = Time.get_ticks_msec() - t0

	_check(lg.games_played_count() == 720, "720경기 전부 진행")
	var tw: int = 0
	var tl: int = 0
	var td: int = 0
	var all_144: bool = true
	for t: TeamData in lg.teams:
		tw += t.wins
		tl += t.losses
		td += t.draws
		if t.wins + t.losses + t.draws != 144:
			all_144 = false
	_check(all_144, "팀별 승+패+무 = 144")
	_check(tw == tl, "리그 총 승 = 총 패")
	var max_inn: int = 0
	var draws: int = 0
	for log_e: Dictionary in lg.game_logs:
		max_inn = maxi(max_inn, int(log_e["innings"]))
		if bool(log_e["is_draw"]):
			draws += 1
	_check(max_inn <= GameConfig.MAX_EXTRA_INNINGS, "연장 최대 11회")

	var ctx: Dictionary = SabermetricsEngine.build_context(lg)
	var lg_avg: float = float(ctx["lg_avg"])
	var lg_obp: float = float(ctx["lg_obp"])
	var lg_slg: float = float(ctx["lg_slg"])
	var lg_era: float = float(ctx["lg_era"])
	_check(lg_avg > 0.240 and lg_avg < 0.300, "리그 타율 현실 범위 (%.3f)" % lg_avg)
	_check(lg_obp > 0.310 and lg_obp < 0.380, "리그 출루율 현실 범위 (%.3f)" % lg_obp)
	_check(lg_slg > 0.360 and lg_slg < 0.460, "리그 장타율 현실 범위 (%.3f)" % lg_slg)
	_check(lg_era > 3.40 and lg_era < 5.60, "리그 ERA 현실 범위 (%.2f)" % lg_era)

	# 리그 wRC+ PA 가중 평균 = 100, 리그 FIP IP 가중 평균 = 리그 ERA
	var bat_rows: Array[Dictionary] = SabermetricsEngine.batting_leaderboard(lg, ctx, false)
	var wsum: float = 0.0
	var pasum: int = 0
	var war_bat: float = 0.0
	for row: Dictionary in bat_rows:
		var line: BattingLine = row["line"] as BattingLine
		wsum += float(row["wrc_plus"]) * float(line.pa)
		pasum += line.pa
		war_bat += float(row["war"])
	var lg_wrc: float = wsum / float(maxi(pasum, 1))
	_check(_near(lg_wrc, 100.0, 0.5), "리그 평균 wRC+ = 100 (got %.2f)" % lg_wrc)
	var pit_rows: Array[Dictionary] = SabermetricsEngine.pitching_leaderboard(lg, ctx, false)
	var fsum: float = 0.0
	var ipsum: float = 0.0
	var war_pit: float = 0.0
	var sv_total: int = 0
	var hld_total: int = 0
	var w_total: int = 0
	for row: Dictionary in pit_rows:
		var pline: PitchingLine = row["line"] as PitchingLine
		fsum += float(row["fip"]) * pline.ip()
		ipsum += pline.ip()
		war_pit += float(row["war"])
		sv_total += pline.sv
		hld_total += pline.hld
		w_total += pline.w
	var lg_fip: float = fsum / maxf(ipsum, 1.0)
	_check(_near(lg_fip, lg_era, 0.01), "리그 평균 FIP = 리그 ERA (%.3f vs %.3f)" % [lg_fip, lg_era])
	_check(w_total == tw, "투수 승리 합계 = 팀 승리 합계")
	_check(war_bat > 80.0 and war_bat < 260.0, "타자 WAR 총합 현실 범위 (%.1f)" % war_bat)
	_check(war_pit > 50.0 and war_pit < 200.0, "투수 WAR 총합 현실 범위 (%.1f)" % war_pit)

	# --- 추가 정밀 감사: 야구 기록 회계 항등식(타자 합계 == 투수 합계 == 팀 합계) ---
	var sum_b: BattingLine = BattingLine.new()
	for pid: String in lg.season_batting.keys():
		sum_b.add(lg.season_batting[pid] as BattingLine)
	var sum_p: PitchingLine = PitchingLine.new()
	var er_exceeds_r: int = 0
	for pid2: String in lg.season_pitching.keys():
		var pl2: PitchingLine = lg.season_pitching[pid2] as PitchingLine
		if pl2.er > pl2.r:
			er_exceeds_r += 1
		sum_p.add(pl2)
	var total_rs: int = 0
	var total_ra: int = 0
	for t2: TeamData in lg.teams:
		total_rs += int(lg.team_runs_scored[t2.team_id])
		total_ra += int(lg.team_runs_allowed[t2.team_id])

	_check(sum_b.pa == sum_p.bf, "회계 항등식: 타자 총 PA(%d) == 투수 총 BF(%d)" % [sum_b.pa, sum_p.bf])
	_check(sum_b.h == sum_p.h, "회계 항등식: 타자 총 H(%d) == 투수 총 H(%d)" % [sum_b.h, sum_p.h])
	_check(sum_b.hr == sum_p.hr, "회계 항등식: 타자 총 HR(%d) == 투수 총 HR(%d)" % [sum_b.hr, sum_p.hr])
	_check(sum_b.bb == sum_p.bb, "회계 항등식: 타자 총 BB(%d) == 투수 총 BB(%d)" % [sum_b.bb, sum_p.bb])
	_check(sum_b.so == sum_p.so, "회계 항등식: 타자 총 SO(%d) == 투수 총 SO(%d)" % [sum_b.so, sum_p.so])
	_check(sum_b.r == sum_p.r and sum_b.r == total_rs and total_rs == total_ra, "회계 항등식: 타자 R(%d) == 투수 R(%d) == 팀 RS(%d) == 팀 RA(%d)" % [sum_b.r, sum_p.r, total_rs, total_ra])
	_check(er_exceeds_r == 0, "자책점 <= 실점 무결성 (위반 %d건)" % er_exceeds_r)
	_check(sum_b.pa == sum_b.ab + sum_b.bb + sum_b.hbp + sum_b.sf + sum_b.sh, "PA == AB+BB+HBP+SF+SH (%d vs %d)" % [sum_b.pa, sum_b.ab + sum_b.bb + sum_b.hbp + sum_b.sf + sum_b.sh])

	# 직렬화 & 통산 기록 누적 검증
	var b_roundtrip: BattingLine = BattingLine.from_dict(sum_b.to_dict())
	var p_roundtrip: PitchingLine = PitchingLine.from_dict(sum_p.to_dict())
	_check(b_roundtrip.h == sum_b.h and b_roundtrip.hr == sum_b.hr and p_roundtrip.outs == sum_p.outs, "기록 라인 직렬화 왕복 무손실")
	lg.roll_season_into_career()
	_check(lg.career_batting.size() == lg.season_batting.size() and lg.career_pitching.size() == lg.season_pitching.size(), "통산 기록 누적 완료")

	# 상위 리더 출력
	var q_bat: Array[Dictionary] = SabermetricsEngine.batting_leaderboard(lg, ctx, true)
	q_bat.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["war"]) > float(b["war"]))
	var q_pit: Array[Dictionary] = SabermetricsEngine.pitching_leaderboard(lg, ctx, true)
	q_pit.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["war"]) > float(b["war"]))

	print("[TEST 6] 144경기 시즌 시뮬 완료: %d ms (무승부 %d, 최장 %d회, 부상 뉴스 %d건)" % [elapsed, draws, max_inn, sim.news_log.size()])
	print("   리그: AVG %.3f / OBP %.3f / SLG %.3f / ERA %.2f / R/G %.2f" % [lg_avg, lg_obp, lg_slg, lg_era, float(ctx["lg_runs"]) / 1440.0])
	print("   상수: wOBA Scale %.3f / lgwOBA %.3f / FIP 상수 %.3f / RPW %.2f / lgR/PA %.4f" % [
		float(ctx["woba_scale"]), float(ctx["lg_woba"]), float(ctx["fip_constant"]), float(ctx["rpw"]), float(ctx["lg_r_per_pa"]),
	])
	print("   총합: 타자 WAR %.1f / 투수 WAR %.1f / SV %d / HLD %d / 규정타석 %d명 / 규정이닝 %d명" % [
		war_bat, war_pit, sv_total, hld_total, q_bat.size(), q_pit.size(),
	])
	for i: int in range(mini(3, q_bat.size())):
		var r: Dictionary = q_bat[i]
		var l: BattingLine = r["line"] as BattingLine
		print("   타자 WAR %d위 %s(%s,%s) %.3f/%.3f/%.3f HR %d wRC+ %.0f WAR %.2f" % [
			i + 1, r["name"], r["team_id"], r["pos"], float(r["avg"]), float(r["obp"]), float(r["slg"]), l.hr, float(r["wrc_plus"]), float(r["war"]),
		])
	for i: int in range(mini(3, q_pit.size())):
		var r: Dictionary = q_pit[i]
		var l: PitchingLine = r["line"] as PitchingLine
		print("   투수 WAR %d위 %s(%s) %d승 %d패 IP %s ERA %.2f FIP %.2f ERA+ %.0f WAR %.2f" % [
			i + 1, r["name"], r["team_id"], l.w, l.l, l.ip_display(), float(r["era"]), float(r["fip"]), float(r["era_plus"]), float(r["war"]),
		])
	var standings: Array[Dictionary] = lg.get_standings()
	var top: Dictionary = standings[0]
	var bottom: Dictionary = standings[standings.size() - 1]
	print("   순위: 1위 %s %d-%d-%d (%.3f) / 10위 %s %d-%d-%d (%.3f)" % [
		top["team_name"], top["w"], top["l"], top["d"], float(top["pct"]),
		bottom["team_name"], bottom["w"], bottom["l"], bottom["d"], float(bottom["pct"]),
	])
