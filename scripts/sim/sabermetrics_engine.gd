class_name SabermetricsEngine
extends RefCounted
## 세이버메트릭스 연산 엔진 (파크팩터 1.00 통일 구장 기준).
## 리그 전체 기록을 동적으로 집계해 리그 컨텍스트(가중치/상수)를 만든 뒤 개별 지표를 계산한다.
##
## 타자: OBP, SLG, OPS, BABIP, wOBA(리그 가중치), wRAA, wRC+, wSB, WAR
## 투수: WHIP, K/9, BB/9, HR/9, FIP(리그 상수), ERA+, WAR(FIP 기반)

## 아웃 대비 이벤트 득점가치(Linear Weights, relative to out).
## 실제 wOBA 가중치는 리그 OBP에 맞춰 wOBA Scale을 곱해 동적으로 산출한다.
const RUN_VALUES: Dictionary = {
	"bb": 0.58, "hbp": 0.60, "1b": 0.74, "2b": 1.05, "3b": 1.33, "hr": 1.75,
}

## FanGraphs 포지션 보정 (162경기 기준 득점)
const POSITION_ADJ_162: Dictionary = {
	"C": 12.5, "SS": 7.5, "2B": 2.5, "3B": 2.5, "CF": 2.5,
	"LF": -7.5, "RF": -7.5, "1B": -12.5, "DH": -17.5, "P": 0.0,
}

const RUN_SB: float = 0.2
const BATTER_WAR_SHARE: float = 0.57
const WAR_PER_MLB_SEASON: float = 1000.0
const MLB_SEASON_GAMES: float = 2430.0


# =====================================================================
# 리그 컨텍스트
# =====================================================================

static func build_context(league: LeagueState) -> Dictionary:
	var tb: BattingLine = BattingLine.new()
	var fld_weighted: float = 0.0
	var fld_games: int = 0
	for pid: String in league.season_batting.keys():
		var line: BattingLine = league.season_batting[pid] as BattingLine
		tb.add(line)
		var p: PlayerData = league.get_player(pid)
		if p != null and not p.is_pitcher() and line.g > 0:
			fld_weighted += float(p.fielding) * float(line.g)
			fld_games += line.g
	var tp: PitchingLine = PitchingLine.new()
	for pid: String in league.season_pitching.keys():
		tp.add(league.season_pitching[pid] as PitchingLine)
	var lg_fld: float = fld_weighted / float(fld_games) if fld_games > 0 else 60.0
	return build_context_from_totals(tb, tp, league.games_played_count(), lg_fld)


static func build_context_from_totals(tb: BattingLine, tp: PitchingLine, games_played: int, lg_fielding: float) -> Dictionary:
	var ctx: Dictionary = {}
	var woba_denom: int = tb.ab + tb.bb + tb.sf + tb.hbp
	var raw_num: float = RUN_VALUES["bb"] * tb.bb + RUN_VALUES["hbp"] * tb.hbp + RUN_VALUES["1b"] * tb.singles() \
		+ RUN_VALUES["2b"] * tb.doubles + RUN_VALUES["3b"] * tb.triples + RUN_VALUES["hr"] * tb.hr
	var raw_woba: float = raw_num / float(woba_denom) if woba_denom > 0 else 0.0
	var lg_obp: float = tb.obp()
	var scale: float = lg_obp / raw_woba if raw_woba > 0.0 else 1.20

	var weights: Dictionary = {}
	for k: String in RUN_VALUES.keys():
		weights[k] = float(RUN_VALUES[k]) * scale
	ctx["weights"] = weights
	ctx["woba_scale"] = scale
	ctx["lg_obp"] = lg_obp
	ctx["lg_avg"] = tb.avg()
	ctx["lg_slg"] = tb.slg()
	ctx["lg_babip"] = tb.babip()
	ctx["lg_woba"] = raw_woba * scale

	var lg_ip: float = tp.ip()
	var lg_runs: float = float(tb.r)
	ctx["lg_pa"] = tb.pa
	ctx["lg_runs"] = tb.r
	ctx["lg_r_per_pa"] = lg_runs / float(tb.pa) if tb.pa > 0 else 0.12
	ctx["lg_ip"] = lg_ip
	ctx["lg_era"] = float(tp.er) * 9.0 / lg_ip if lg_ip > 0.0 else 4.50
	ctx["lg_ra9"] = float(tp.r) * 9.0 / lg_ip if lg_ip > 0.0 else 4.90
	ctx["rpw"] = 9.0 * (lg_runs / lg_ip) * 1.5 + 3.0 if lg_ip > 0.0 else 10.0
	var fip_core: float = (13.0 * tp.hr + 3.0 * (tp.bb + tp.hbp) - 2.0 * tp.so) / lg_ip if lg_ip > 0.0 else 0.0
	ctx["fip_constant"] = float(ctx["lg_era"]) - fip_core

	var lg_outs: float = float(tp.outs)
	var run_cs: float = -(2.0 * (lg_runs / lg_outs) + 0.075) if lg_outs > 0.0 else -0.40
	ctx["run_cs"] = run_cs
	var sb_opps: int = tb.singles() + tb.bb + tb.hbp
	ctx["lg_wsb"] = (tb.sb * RUN_SB + tb.cs * run_cs) / float(sb_opps) if sb_opps > 0 else 0.0
	ctx["lg_e_per_g"] = float(tb.e) / float(tb.g) if tb.g > 0 else 0.0
	ctx["lg_fielding"] = lg_fielding
	ctx["games_played"] = games_played
	# 대체선수 수준: MLB 1000 WAR/2430경기 비율을 리그 경기 수에 맞춰 환산, 타자 57% 배분
	var batter_war_pool: float = BATTER_WAR_SHARE * WAR_PER_MLB_SEASON * float(games_played) / MLB_SEASON_GAMES
	ctx["rep_runs_per_pa"] = batter_war_pool * float(ctx["rpw"]) / float(tb.pa) if tb.pa > 0 else 0.0
	return ctx


# =====================================================================
# 공용 공식 (단위 테스트 대상)
# =====================================================================

static func calc_woba(line: BattingLine, weights: Dictionary) -> float:
	var denom: int = line.ab + line.bb + line.sf + line.hbp
	if denom <= 0:
		return 0.0
	var num: float = float(weights["bb"]) * line.bb + float(weights["hbp"]) * line.hbp + float(weights["1b"]) * line.singles() \
		+ float(weights["2b"]) * line.doubles + float(weights["3b"]) * line.triples + float(weights["hr"]) * line.hr
	return num / float(denom)


static func calc_wraa(woba: float, lg_woba: float, woba_scale: float, pa: int) -> float:
	return ((woba - lg_woba) / woba_scale) * float(pa) if woba_scale > 0.0 else 0.0


## wRC+ = (((wRAA/PA + lgR/PA) + (lgR/PA - PF*lgR/PA)) / lgR/PA) * 100. PF=1.00이면 ((wRAA/PA + lgR/PA) / lgR/PA) * 100
static func calc_wrc_plus(wraa: float, pa: int, lg_r_per_pa: float, park_factor: float = 1.0) -> float:
	if pa <= 0 or lg_r_per_pa <= 0.0:
		return 0.0
	return (((wraa / float(pa) + lg_r_per_pa) + (lg_r_per_pa - park_factor * lg_r_per_pa)) / lg_r_per_pa) * 100.0


## FIP = ((13*HR + 3*(BB+HBP) - 2*K) / IP) + FIP_Constant
static func calc_fip(hr: int, bb: int, hbp: int, so: int, ip: float, fip_constant: float) -> float:
	if ip <= 0.0:
		return 0.0
	return (13.0 * hr + 3.0 * (bb + hbp) - 2.0 * so) / ip + fip_constant


## ERA+ = 100 * (lgERA / ERA) * PF  (PF=1.00)
static func calc_era_plus(era: float, lg_era: float, park_factor: float = 1.0) -> float:
	if era <= 0.0:
		return 999.0
	return 100.0 * (lg_era / era) * park_factor


# =====================================================================
# 개인 지표
# =====================================================================

static func batter_metrics(line: BattingLine, p: PlayerData, ctx: Dictionary) -> Dictionary:
	var pa: int = line.pa
	var woba: float = calc_woba(line, ctx["weights"] as Dictionary)
	var wraa: float = calc_wraa(woba, float(ctx["lg_woba"]), float(ctx["woba_scale"]), pa)
	var wrc_plus: float = calc_wrc_plus(wraa, pa, float(ctx["lg_r_per_pa"]), GameConfig.PARK_FACTOR)
	# 주루: wSB (도루 득점가치 - 리그 평균 기대치)
	var wsb: float = line.sb * RUN_SB + line.cs * float(ctx["run_cs"]) - float(ctx["lg_wsb"]) * float(line.singles() + line.bb + line.hbp)
	# 수비: 수비 능력치(리그 평균 대비) + 실책 보정
	var fld: float = -(float(line.e) - float(ctx["lg_e_per_g"]) * float(line.g)) * 0.7
	var pos_adj: float = 0.0
	var pos: String = p.position if p != null else "DH"
	if p != null and pos != "DH":
		fld += ((float(p.fielding) - float(ctx["lg_fielding"])) / 20.0) * 6.0 * (float(line.g) / 144.0)
	pos_adj = float(POSITION_ADJ_162.get(pos, 0.0)) * float(line.g) / 162.0
	var rep: float = float(ctx["rep_runs_per_pa"]) * float(pa)
	var rpw: float = float(ctx["rpw"])
	var war: float = (wraa + wsb + fld + pos_adj + rep) / rpw if rpw > 0.0 else 0.0
	return {
		"avg": line.avg(), "obp": line.obp(), "slg": line.slg(), "ops": line.ops(), "babip": line.babip(),
		"woba": woba, "wraa": wraa, "wrc_plus": wrc_plus,
		"wsb": wsb, "fld": fld, "pos_adj": pos_adj, "rep": rep, "war": war,
	}


static func pitcher_metrics(line: PitchingLine, ctx: Dictionary) -> Dictionary:
	var ip: float = line.ip()
	var era: float = line.era()
	var fip: float = calc_fip(line.hr, line.bb, line.hbp, line.so, ip, float(ctx["fip_constant"]))
	var lg_era: float = float(ctx["lg_era"])
	var lg_ra9: float = float(ctx["lg_ra9"])
	var war: float = 0.0
	if ip > 0.0 and line.g > 0:
		# FanGraphs식 FIP WAR: FIP를 RA9 스케일로 보정 -> 투수 전용 RPW -> 대체수준 승률 가산
		var fipr9: float = fip + (lg_ra9 - lg_era)
		var ip_per_g: float = ip / float(line.g)
		var drpw: float = (((18.0 - ip_per_g) * lg_ra9 + ip_per_g * fipr9) / 18.0 + 2.0) * 1.5
		var wpgaa: float = (lg_ra9 - fipr9) / drpw
		var gs_ratio: float = float(line.gs) / float(line.g)
		var replacement: float = 0.03 * (1.0 - gs_ratio) + 0.12 * gs_ratio
		war = (wpgaa + replacement) * (ip / 9.0)
	return {
		"ip": ip, "era": era, "whip": line.whip(), "k9": line.k9(), "bb9": line.bb9(), "hr9": line.hr9(),
		"fip": fip, "era_plus": calc_era_plus(era, lg_era, GameConfig.PARK_FACTOR), "war": war,
	}


# =====================================================================
# 리더보드
# =====================================================================

## KBO 규정타석 = 팀 경기수 x 3.1
static func batting_leaderboard(league: LeagueState, ctx: Dictionary, qualified_only: bool) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for pid: String in league.season_batting.keys():
		var line: BattingLine = league.season_batting[pid] as BattingLine
		if line.pa <= 0:
			continue
		var p: PlayerData = league.get_player(pid)
		if p == null:
			continue
		if qualified_only and float(line.pa) < float(league.team_games_played(p.team_id)) * 3.1:
			continue
		var m: Dictionary = batter_metrics(line, p, ctx)
		m["player_id"] = pid
		m["name"] = p.foreign_tag() + p.display_name
		m["team_id"] = p.team_id
		m["pos"] = p.position
		m["line"] = line
		rows.append(m)
	return rows


## KBO 규정이닝 = 팀 경기수 x 1.0
static func pitching_leaderboard(league: LeagueState, ctx: Dictionary, qualified_only: bool) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for pid: String in league.season_pitching.keys():
		var line: PitchingLine = league.season_pitching[pid] as PitchingLine
		if line.outs <= 0:
			continue
		var p: PlayerData = league.get_player(pid)
		if p == null:
			continue
		if qualified_only and line.ip() < float(league.team_games_played(p.team_id)):
			continue
		var m: Dictionary = pitcher_metrics(line, ctx)
		m["player_id"] = pid
		m["name"] = p.foreign_tag() + p.display_name
		m["team_id"] = p.team_id
		m["role"] = p.role_label()
		m["line"] = line
		rows.append(m)
	return rows
