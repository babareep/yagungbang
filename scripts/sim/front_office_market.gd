class_name FrontOfficeMarket
extends RefCounted

const ClubOps = preload("res://scripts/sim/gm_operations.gd")
## 구단 간 트레이드, 신인 드래프트(고졸/대졸), FA 시장(A/B/C 등급 보상 + 비딩 경쟁) 엔진.

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _roster_gen: RosterGenerator = RosterGenerator.new()

var draft_class: Array[Dictionary] = [] # { "player": PlayerData, "school": String, "scouted_ovr": float, "scouted_pot": float, "drafted_by": String }
var fa_market: Array[Dictionary] = [] # { "player": PlayerData, "grade": String, "origin_team_id": String, "ask_total_krw": int, "top_bid_krw": int, "top_bidder_id": String, "signed": bool }


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_roster_gen._rng.seed = _rng.randi() + 91
	_roster_gen._names = KboNameGenerator.new(_roster_gen._rng)


# =====================================================================
# 1. 구단 간 트레이드 (AI 구단 니즈 + 유망주 가치 평가 알고리즘)
# =====================================================================

static func evaluate_player_trade_value(p: PlayerData, team_needs_pitcher: bool, rebuilding: bool) -> float:
	if p == null:
		return 0.0
	var ovr: float = p.overall()
	var pot_bonus: float = maxf(0.0, float(p.potential) - ovr) * (1.55 if rebuilding else 0.85)
	var age_mult: float = 1.22 if p.age <= 24 else (1.05 if p.age <= 29 else (0.78 if p.age <= 33 else 0.50))
	var role_mult: float = 1.15 if (p.is_pitcher() == team_needs_pitcher) else 0.96
	var foreign_penalty: float = 0.65 if p.foreign_category != PlayerData.ForeignCategory.DOMESTIC else 1.0
	var injury_penalty: float = 0.55 if p.is_injured() else 1.0
	var raw: float = (pow(maxf(ovr - 30.0, 5.0), 1.45) + pot_bonus * 4.2) * age_mult * role_mult * foreign_penalty * injury_penalty
	return raw/(1.0+minf(0.25,p.annual_salary_krw/6e9))


static func _ai_team_profile(league: LeagueState, team_id: String) -> Dictionary:
	var team: TeamData = league.get_team(team_id)
	var decided: int = (team.wins + team.losses) if team != null else 0
	var pct: float = float(team.wins) / float(decided) if decided > 10 else 0.5
	var p_sum: float = 0.0
	var p_cnt: int = 0
	var b_sum: float = 0.0
	var b_cnt: int = 0
	for p: PlayerData in league.get_team_players(team_id, PlayerData.RosterStatus.FIRST_TEAM):
		if p.is_pitcher():
			p_sum += p.overall()
			p_cnt += 1
		else:
			b_sum += p.overall()
			b_cnt += 1
	var avg_p: float = p_sum / float(maxi(p_cnt, 1))
	var avg_b: float = b_sum / float(maxi(b_cnt, 1))
	var style:=str(league.gm_strategy.get("plans",{}).get(team_id,""))
	if style=="투수 중심": avg_p-=3
	if style=="공격 중심": avg_b-=3
	return {
		"needs_pitcher": avg_p < avg_b,
		"rebuilding": pct < 0.44 or style in ["리빌딩","육성"],
	}


func propose_trade(
	league: LeagueState,
	user_team_id: String,
	partner_team_id: String,
	user_offers: Array[PlayerData],
	partner_targets: Array[PlayerData]
) -> Dictionary:
	if closed(league): return {"ok":false,"accepted":false,"reason":"7월 31일 트레이드 마감 이후입니다."}
	for tid in [user_team_id,partner_team_id]:
		var outgoing := user_offers if tid==user_team_id else partner_targets
		var incoming := partner_targets if tid==user_team_id else user_offers
		var roster := league.get_team_players(tid)
		for group in ["투수","타자","포수"]:
			var belongs := func(p: PlayerData)->bool:
				return p.is_pitcher() if group=="투수" else (not p.is_pitcher() if group=="타자" else p.position=="C")
			var count := roster.filter(belongs).size()
			var floor_count := 12 if group=="투수" else (11 if group=="타자" else 2)
			if count-outgoing.filter(belongs).size()+incoming.filter(belongs).size()<mini(count,floor_count):
				return {"ok":false,"accepted":false,"reason":group+" 인원이 부족해집니다."}
	var seen := {}
	for index in 2:
		var side := user_offers if index==0 else partner_targets
		var owner := user_team_id if index==0 else partner_team_id
		for player: PlayerData in side:
			if player == null or player.team_id != owner or seen.has(player.player_id) or player.roster_status not in [PlayerData.RosterStatus.FIRST_TEAM,PlayerData.RosterStatus.SECOND_TEAM] or user_team_id == partner_team_id:
				return {"ok":false,"accepted":false,"reason":"선수 등록 상태가 바뀌었습니다. 다시 선택하세요."}
			seen[player.player_id] = true
	if user_offers.is_empty() or partner_targets.is_empty():
		return {"ok": false, "accepted": false, "reason": "주고받을 선수를 각각 1명 이상 선택하세요."}
	for p: PlayerData in user_offers:
		if p.foreign_category != PlayerData.ForeignCategory.DOMESTIC:
			return {"ok": false, "accepted": false, "reason": "KBO 규정상 외국인 선수는 트레이드 대상에서 제외됩니다."}
	for p2: PlayerData in partner_targets:
		if p2.foreign_category != PlayerData.ForeignCategory.DOMESTIC:
			return {"ok": false, "accepted": false, "reason": "상대 구단 외국인 선수는 트레이드할 수 없습니다."}

	var prof: Dictionary = _ai_team_profile(league, partner_team_id)
	var needs_p: bool = bool(prof["needs_pitcher"])
	var rebuilding: bool = bool(prof["rebuilding"])

	var incoming_val: float = 0.0
	for p: PlayerData in user_offers:
		incoming_val += evaluate_player_trade_value(p, needs_p, rebuilding)
	var outgoing_val: float = 0.0
	for p2: PlayerData in partner_targets:
		outgoing_val += evaluate_player_trade_value(p2, needs_p, rebuilding)

	var ratio: float = incoming_val / maxf(outgoing_val, 1.0)
	# 여러 저가 선수로 핵심 선수 한 명을 데려가는 거래에는 추가 비용.
	if ratio < (1.12 if user_offers.size()>partner_targets.size() else 0.96):
		var partner: TeamData = league.get_team(partner_team_id)
		var hint: String = "투수력 보강" if needs_p else "타선 보강"
		if rebuilding:
			hint += " 및 젊은 유망주"
		return {
			"ok": true,
			"accepted": false,
			"ratio": ratio,
			"reason": "%s 구단이 제안을 거절했습니다. (평가 비율 %.0f%% — %s를 원합니다)" % [
				partner.team_name if partner != null else partner_team_id,
				ratio * 100.0,
				hint,
			],
		}

	# 트레이드 성사!
	var swaps := {}
	for a in user_offers:
		for b in partner_targets:
			if a.roster_status != PlayerData.RosterStatus.FIRST_TEAM or b.roster_status != a.roster_status or a.role_label()!=b.role_label() or swaps.has(b.player_id) or a.is_injured() or b.is_injured(): continue
			swaps[a.player_id]=b.player_id
			swaps[b.player_id]=a.player_id
			break
	for p: PlayerData in user_offers:
		_transfer_slot(league,p,swaps)
		league.transfer_player(p, partner_team_id)
	for p2: PlayerData in partner_targets:
		_transfer_slot(league,p2,swaps)
		league.transfer_player(p2, user_team_id)

	for id in [user_team_id,partner_team_id]:
		FuturesAndFinanceManager.recalculate_team_finances(league,id)
	if user_team_id==league.user_team_id:
		var deals: Array=league.gm_strategy.get("deals",[])
		for p in user_offers+partner_targets:
			var line:=league.get_pitching_line(p.player_id)
			var bat:=league.get_batting_line(p.player_id)
			deals.append([p.player_id,line.so if p.is_pitcher() else bat.h,p.team_id])
		league.gm_strategy.deals=deals
		league.gm_strategy.erase("block")
	var partner_ok: TeamData = league.get_team(partner_team_id)
	return {
		"ok": true,
		"accepted": true,
		"ratio": ratio,
		"reason": "%s 구단과 트레이드 성사! 동일 보직 1군 맞교환 외에는 2군 합류." % (partner_ok.team_name if partner_ok != null else partner_team_id),
	}


# =====================================================================
# 2. 신인 드래프트 (고졸/대졸 유망주 생성 + 라운드별 지명)
# =====================================================================

func generate_draft_class(count: int = 40) -> Array[Dictionary]:
	draft_class.clear()
	var positions: Array[String] = ["SP", "RP", "C", "1B", "2B", "3B", "SS", "LF", "CF", "RF"]
	for i: int in range(count):
		var is_college: bool = (_rng.randf() < 0.35)
		var age: int = _rng.randi_range(22, 23) if is_college else 19
		var slot: String = positions[_rng.randi_range(0, positions.size() - 1)]
		var mean: float = 52.0 if is_college else 45.0
		var p: PlayerData = _roster_gen.create_pitcher(slot, mean, 6.5, age) if (slot == "SP" or slot == "RP") else _roster_gen.create_batter(slot, mean, 6.5, age)
		p.player_id = "ROOKIE_%04d_%d" % [_rng.randi_range(1000, 9999), i]
		p.potential = clampi(int(round(_rng.randfn(76.0 if not is_college else 71.0, 10.5))), int(p.overall()) + 4, 98)
		p.annual_salary_krw = 30_000_000
		p.years_pro = 0
		p.roster_status = PlayerData.RosterStatus.FREE_AGENT
		var scout_ovr: float = clampf(p.overall() + _rng.randfn(0.0, 4.5), 32.0, 82.0)
		var scout_pot: float = clampf(float(p.potential) + _rng.randfn(0.0, 6.0), 48.0, 99.0)
		draft_class.append({
			"player": p,
			"school": "대졸" if is_college else "고졸",
			"scouted_ovr": scout_ovr,
			"scouted_pot": scout_pot,
			"drafted_by": "",
		})
	draft_class.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["scouted_pot"]) * 0.65 + float(a["scouted_ovr"]) * 0.35 > float(b["scouted_pot"]) * 0.65 + float(b["scouted_ovr"]) * 0.35
	)
	return draft_class


func draft_rookie_for_team(league: LeagueState, team_id: String, entry: Dictionary, automatic:=false) -> Dictionary:
	if not String(entry.get("drafted_by", "")).is_empty():
		return {"ok": false, "reason": "이미 타 구단에 지명된 유망주입니다."}
	var p: PlayerData = entry["player"] as PlayerData
	if p == null:
		return {"ok": false, "reason": "유효하지 않은 드래프트 후보입니다."}
	var club := league.get_team(team_id)
	if not automatic and club.cash_krw<50000000: return {"ok":false,"reason":"계약금 5천만원이 부족합니다."}
	var order: Array = league.gm_strategy.get("draft_order",league.teams.map(func(t: TeamData):return t.team_id))
	var cursor := int(league.gm_strategy.get("draft_cursor",0))
	for tid in order.slice(cursor):
		league.gm_strategy.draft_cursor=order.find(tid)
		var pick := {}
		if automatic or tid!=team_id:
			if league.get_team_players(tid).size()>=58 or league.get_team(tid).cash_krw<50000000:
				league.gm_strategy.draft_cursor=(order.find(tid)+1)%order.size()
				continue
		if tid==team_id and not automatic:
			if entry.drafted_by!="":
				return {"ok":false,"reason":"앞 순번에서 지명됐습니다."}
			pick=entry
		else:
			var profile := _ai_team_profile(league,tid)
			var top := -INF
			for cand in draft_class:
				if cand.drafted_by!="": continue
				var score := float(cand.scouted_pot)*0.55+float(cand.scouted_ovr)*0.45
				if cand.player.is_pitcher()==profile.needs_pitcher: score+=5
				if score>top:
					top=score
					pick=cand
		if pick.is_empty(): break
		league.gm_strategy.draft_cursor=(order.find(tid)+1)%order.size()
		pick.drafted_by=tid
		var rookie: PlayerData=pick.player
		if league.players.has(rookie.player_id): rookie.player_id+="Y%d"%league.season_year
		rookie.team_id=tid
		rookie.roster_status=PlayerData.RosterStatus.SECOND_TEAM
		league.add_player(rookie)
		league.get_team(tid).cash_krw-=50000000
	if automatic: return {"ok":true}
	return {"ok": true, "reason": "%s (%s, %s) 지명 완료! 2군 육성 명단에 합류했습니다." % [p.display_name, String(entry["school"]), p.role_label()]}


# =====================================================================
# 3. FA 시장 (A/B/C 등급 보상 규정 + AI 구단 비딩 경쟁)
# =====================================================================

func open_fa_market(league: LeagueState) -> Array[Dictionary]:
	fa_market.clear()
	var eligible: Array[PlayerData] = []
	for pid: String in league.players.keys():
		var p: PlayerData = league.players[pid] as PlayerData
		if p.foreign_category != PlayerData.ForeignCategory.DOMESTIC:
			continue
		if p.roster_status==PlayerData.RosterStatus.RETIRED or p.team_id=="": continue
		if ClubOps.guaranteed(league,p)>=league.season_year: continue
		if (p.fa_end_year < league.season_year if p.fa_end_year>0 else p.fa_years_accrued >= 7) and p.overall() >= 58.0:
			eligible.append(p)
	eligible.sort_custom(func(a: PlayerData, b: PlayerData) -> bool: return a.overall() > b.overall())
	if eligible.size() > 15:
		eligible.resize(15)

	for i: int in range(eligible.size()):
		var p: PlayerData = eligible[i]
		var grade: String = "A" if i < 4 else ("B" if i < 10 else "C")
		var greed_mult: float = lerpf(0.85, 1.35, float(p.greed) / 100.0)
		var ask_4yr: int = int(round(clampf(float(p.annual_salary_krw) * 4.5 * greed_mult, 800_000_000.0, 14_000_000_000.0) / 100_000_000.0)) * 100_000_000
		# AI 경쟁 입찰 초기 생성
		var rival_id: String = ""
		var rival_bid: int = 0
		if _rng.randf() < 0.72:
			var r_team: TeamData = league.teams[_rng.randi_range(0, league.teams.size() - 1)]
			rival_id = r_team.team_id
			rival_bid = int(round(float(ask_4yr) * _rng.randf_range(0.88, 1.06) / 100_000_000.0)) * 100_000_000
		fa_market.append({
			"player": p,
			"grade": grade,
			"origin_team_id": p.team_id,
			"ask_total_krw": ask_4yr,
			"top_bid_krw": rival_bid,
			"top_bidder_id": rival_id,
			"signed": false,
		})
	return fa_market


static func get_fa_compensation_summary(grade: String, annual_salary_krw: int) -> Dictionary:
	match grade:
		"A":
			return {"protected_count": 20, "cash_pct": 2.0, "cash_krw": int(annual_salary_krw * 2), "needs_comp_player": true, "desc": "A등급: 보호 20인 외 1명 + 전년도 연봉 200%"}
		"B":
			return {"protected_count": 25, "cash_pct": 1.0, "cash_krw": int(annual_salary_krw), "needs_comp_player": true, "desc": "B등급: 보호 25인 외 1명 + 전년도 연봉 100%"}
		_:
			return {"protected_count": 99, "cash_pct": 1.5, "cash_krw": int(annual_salary_krw * 1.5), "needs_comp_player": false, "desc": "C등급: 보상선수 없음 + 전년도 연봉 150%"}


func place_fa_bid(league: LeagueState, team_id: String, entry: Dictionary, total_4yr_krw: int, years:=4, upfront:=0, protected: Array=[]) -> Dictionary:
	if bool(entry.get("signed", false)):
		return {"ok": false, "reason": "이미 계약이 종료된 FA 선수입니다."}
	var team: TeamData = league.get_team(team_id)
	var p: PlayerData = entry["player"] as PlayerData
	if team == null or p == null or ClubOps.guaranteed(league,p)>=league.season_year or p.team_id!=entry.origin_team_id:
		return {"ok": false, "reason": "유효하지 않은 FA 입찰입니다."}

	var min_needed: int = maxi(int(entry["ask_total_krw"]), int(entry["top_bid_krw"]) + 100_000_000)
	if total_4yr_krw < int(float(min_needed) * 0.95):
		return {"ok": false, "reason": "타 구단/선수 요구액(%d억)보다 낮아 협상이 결렬되었습니다." % int(min_needed / 100_000_000)}

	if years<1 or years>6 or upfront not in [0,10,20]: return {"ok":false,"reason":"계약 조건을 확인하세요."}
	var trust:=int(league.gm_strategy.get("trust",{}).get(p.player_id,50))
	if team_id==league.user_team_id and p.team_id==team_id and trust<30 and total_4yr_krw<min_needed*1.1:
		return {"ok":false,"reason":"신뢰가 낮아 잔류하려면 최소 제안보다 10% 더 필요합니다."}
	var total:=roundi(total_4yr_krw*years/4.0)
	var bonus:=roundi(total*upfront/100.0)
	if team.cash_krw<bonus: return {"ok":false,"reason":"계약금이 부족합니다."}
	if p.roster_status==PlayerData.RosterStatus.RETIRED or p.is_injured(): return {"ok":false,"reason":"현재 계약할 수 없는 선수입니다."}
	var origin_id: String = String(entry["origin_team_id"])
	var grade: String = String(entry["grade"])
	var comp_msg: String = "원소속팀 잔류 (보상 없음)"
	if origin_id != team_id and not origin_id.is_empty():
		var comp: Dictionary = get_fa_compensation_summary(grade, p.annual_salary_krw)
		var comp_cash: int = int(comp["cash_krw"])
		if team.cash_krw<comp_cash+bonus: return {"ok":false,"reason":"FA 보상금이 부족합니다."}
		var pool:=protection_pool(league,team_id)
		if not protected.is_empty():
			var valid:=pool.map(func(q):return q.player_id)
			if protected.size()!=mini(pool.size(),int(comp.protected_count)) or protected.any(func(id):return not valid.has(id) or protected.count(id)!=1):
				return {"ok":false,"reason":"보호 명단을 다시 확인하세요."}
		team.cash_krw -= comp_cash
		var origin_team: TeamData = league.get_team(origin_id)
		if origin_team != null:
			origin_team.cash_krw += comp_cash
		comp_msg = "보상금 %d만원 지급" % int(comp_cash / 10000)
		if bool(comp["needs_comp_player"]):
			var prot:=int(comp.protected_count)
			if pool.size()>prot:
				var comp_p:=pool[prot]
				if not protected.is_empty():
					for candidate in pool:
						if candidate.player_id not in protected:
							comp_p=candidate
							break
				_transfer_slot(league,comp_p,{})
				comp_p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
				league.transfer_player(comp_p, origin_id)
				comp_msg += " + 보상선수 %s 이적" % comp_p.display_name

	entry["signed"] = true
	entry["top_bid_krw"] = total_4yr_krw
	entry["top_bidder_id"] = team_id
	team.cash_krw-=bonus
	p.annual_salary_krw=roundi(float(total-bonus)/years)
	p.fa_end_year = league.season_year+years-1 # 감독 모드 영입은 당해 시즌부터 출전
	league.gm_strategy.get("salaries",{}).erase(p.player_id)
	p.fa_years_accrued = 0
	p.roster_status = PlayerData.RosterStatus.FIRST_TEAM
	if origin_id!=team_id:
		_transfer_slot(league,p,{})
		p.roster_status=PlayerData.RosterStatus.FIRST_TEAM
	league.transfer_player(p, team_id)
	ForeignPlayerManager._trim_first_team_to_limit(league, team_id)
	FuturesAndFinanceManager.recalculate_team_finances(league, team_id)

	return {
		"ok": true,
		"reason": "[FA 영입 성사] %s (%d년 %.1f억 / %s등급) — %s" % [p.display_name,years,total/1e8, grade, comp_msg],
	}

# 동일 보직의 1군 맞교환은 현재 편성과 상대별 저장본에 함께 반영한다.
static func _transfer_slot(lg: LeagueState,p: PlayerData,swaps: Dictionary) -> void:
	var incoming := String(swaps.get(p.player_id,""))
	if incoming.is_empty(): p.roster_status = PlayerData.RosterStatus.SECOND_TEAM
	var tid := p.team_id
	var line: Array = lg.custom_lineup_ids.get(tid,[])
	var rotation: Array = lg.custom_rotation_ids.get(tid,[])
	for ids: Array in [line,rotation]:
		var idx := ids.find(p.player_id)
		if idx<0: continue
		if not incoming.is_empty():
			ids[idx]=incoming
		else:
			ids.remove_at(idx)
			var positions: Array = lg.custom_lineup_positions.get(tid,[])
			if not p.is_pitcher() and idx<positions.size(): positions.remove_at(idx)
	if tid!=lg.user_team_id or incoming.is_empty(): return
	for plan in lg.gm_plans.values():
		if not plan is Dictionary: continue
		for key in ["ids","rotation"]:
			var saved: Array = plan.get(key,[])
			var slot := saved.find(p.player_id)
			if slot>=0: saved[slot]=incoming
		if plan.get("roles",{}).has(p.player_id):
			plan.roles[incoming] = plan.roles[p.player_id]
			plan.roles.erase(p.player_id)


static func scout_offer(lg: LeagueState) -> Dictionary:
	if closed(lg): return {}
	var mine := lg.get_team_players(lg.user_team_id,PlayerData.RosterStatus.SECOND_TEAM)
	var goal := int(lg.gm_strategy.get("goal",0))
	var seek_starter: bool = lg.gm_strategy.get("wanted","")!="" or lg.gm_strategy.get("block","")!="" or goal in [1,2] or (lg.current_day / 14)%2==0
	if seek_starter: mine.append_array(lg.get_team_players(lg.user_team_id,PlayerData.RosterStatus.FIRST_TEAM))
	var best := {}
	var high := -INF
	for club in lg.teams:
		if club.team_id==lg.user_team_id: continue
		var profile := _ai_team_profile(lg,club.team_id)
		var theirs := lg.get_team_players(club.team_id,PlayerData.RosterStatus.SECOND_TEAM)
		if seek_starter: theirs.append_array(lg.get_team_players(club.team_id,PlayerData.RosterStatus.FIRST_TEAM))
		var depth := {}
		for p in lg.get_team_players(club.team_id,PlayerData.RosterStatus.FIRST_TEAM):
			depth[p.role_label()] = int(depth.get(p.role_label(),0))+1
		for give in mine:
			if give.is_injured() or give.foreign_category!=PlayerData.ForeignCategory.DOMESTIC or give.is_pitcher()!=profile.needs_pitcher: continue
			var value := evaluate_player_trade_value(give,profile.needs_pitcher,profile.rebuilding)
			for take in theirs:
				if take.is_injured() or take.foreign_category!=PlayerData.ForeignCategory.DOMESTIC or take.roster_status!=give.roster_status: continue
				var starter := give.roster_status==PlayerData.RosterStatus.FIRST_TEAM
				if starter and take.role_label()!=give.role_label(): continue
				if not starter and take.is_pitcher()==give.is_pitcher(): continue
				var cost := evaluate_player_trade_value(take,profile.needs_pitcher,profile.rebuilding)
				var ratio := value/maxf(1,cost)
				if ratio<1 or ratio>1.16 or absf(take.overall()-give.overall())>6: continue
				var priority := 1.0-absf(ratio-1.05)-0.04*int(depth.get(give.role_label(),0))+0.03*(take.overall()-give.overall())
				if give.player_id==lg.gm_strategy.get("block",""): priority+=5
				if take.player_id==lg.gm_strategy.get("wanted",""): priority+=4
				if starter: priority += 0.35
				match goal:
					1: priority += (take.overall()-give.overall())*0.06
					2: priority += clampf((give.age-take.age)*0.035+(take.potential-give.potential)*0.018,-0.6,0.6)
					3: priority += clampf((take.potential-take.overall())*0.018+(25-take.age)*0.03,-0.4,0.4)
				if priority>high:
					high = priority
					best = {"team":club.team_id,"give":give.player_id,"take":take.player_id,"reason":"유망주 확보" if profile.rebuilding else ("투수 보강" if profile.needs_pitcher else "타선 보강"),"year":lg.season_year,"until":lg.current_day+10,"starter":starter}
					if starter: best.reason = "1군 동일 보직 교환"
	if not best.is_empty() and lg.current_day/7%3==0:
		var profile := _ai_team_profile(lg,best.team)
		for a in mine:
			if a.player_id==best.give or a.roster_status!=PlayerData.RosterStatus.SECOND_TEAM or a.is_injured() or a.foreign_category!=PlayerData.ForeignCategory.DOMESTIC: continue
			for b in lg.get_team_players(best.team,PlayerData.RosterStatus.SECOND_TEAM):
				if b.player_id==best.take or b.is_injured() or b.foreign_category!=PlayerData.ForeignCategory.DOMESTIC: continue
				var ratio := evaluate_player_trade_value(a,profile.needs_pitcher,profile.rebuilding)/maxf(1,evaluate_player_trade_value(b,profile.needs_pitcher,profile.rebuilding))
				if ratio>=1 and ratio<=1.10:
					best.extra = [a.player_id,b.player_id]
					return best
	return best

static func pending_offer(lg: LeagueState) -> Dictionary:
	if closed(lg): return {}
	var deal: Dictionary = lg.gm_strategy.get("offer",{})
	if deal.is_empty() or deal.year!=lg.season_year or lg.current_day>deal.until: return {}
	var ids := [deal.give,deal.take]+Array(deal.get("extra",[]))
	for i in ids.size():
		var p := lg.get_player(ids[i])
		var status := PlayerData.RosterStatus.FIRST_TEAM if i<2 and deal.get("starter",false) else PlayerData.RosterStatus.SECOND_TEAM
		if not p or p.team_id!=(lg.user_team_id if i%2==0 else deal.team) or p.is_injured() or p.roster_status!=status: return {}
	return deal

static func protection_pool(lg: LeagueState,tid: String) -> Array[PlayerData]:
	var pool:=lg.get_team_players(tid).filter(func(p):return p.foreign_category==PlayerData.ForeignCategory.DOMESTIC and not p.is_injured())
	pool.sort_custom(func(a,b):return a.overall()>b.overall())
	return pool

static func closed(lg: LeagueState) -> bool:
	return not KboCalendar.is_on_or_before(lg.season_year,lg.current_day,7,31)
