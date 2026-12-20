extends RefCounted

# 연도별 지표와 장기 기록을 분리해 기존 감독 세이브에서도 기본값으로 시작한다.
static func news(lg: LeagueState,msg: String) -> void:
	var feed: Array=lg.gm_strategy.get("feed",[])
	feed.push_front("%s   %s"%[lg.current_date_string(),msg])
	if feed.size()>100: feed.pop_back()
	lg.gm_strategy.feed=feed

static func identity(lg: LeagueState,t: TeamData) -> String:
	var roster:=lg.get_team_players(t.team_id,0)
	var age:=0
	for p in roster: age+=p.age
	if t.cash_krw<3000000000: return "절약"
	if t.wins-t.losses>=8: return "우승 도전"
	if t.losses-t.wins>=8 or age>30*roster.size(): return "리빌딩"
	if age<26*roster.size(): return "육성"
	return "투수 중심" if lg.team_runs_allowed.get(t.team_id,0)>lg.team_runs_scored.get(t.team_id,0) else "공격 중심"

static func review(lg: LeagueState) -> void:
	var s:=lg.gm_strategy
	var plans: Dictionary={}
	var salaries: Dictionary={}
	var staff: Dictionary=s.get("coaches",{}).get(lg.user_team_id,{})
	for job in staff:
		var contract: Dictionary=staff[job]
		contract.years=int(contract.get("years",0))+1
		if contract.years%2==0 and contract.level<3:
			contract.level+=1
			news(lg,"%s 코치 성장 · Lv.%d"%[job,contract.level])
	for t in lg.teams:
		plans[t.team_id]=identity(lg,t)
		for p in lg.get_team_players(t.team_id):
			if p.foreign_category!=PlayerData.ForeignCategory.DOMESTIC or guaranteed(lg,p)>=lg.season_year+1: continue
			var a:=lg.get_pitching_line(p.player_id)
			var b:=lg.get_batting_line(p.player_id)
			var production:=a.outs/400.0+a.sv/35.0+a.hld/40.0 if p.is_pitcher() else b.pa/600.0+b.hr/50.0
			var pay:=maxi(30000000,roundi(p.annual_salary_krw*clampf(0.88+production*0.19,0.88,1.3)/1e6)*1000000)
			salaries[p.player_id]=pay
	s.salaries=salaries
	s.plans=plans
	s.erase("offer")
	for key in ["watch","promises","block","wanted","rehab","staff_used","review","season_marks","visitors","camp","exhibition","deals"]:
		s.erase(key)

static func guaranteed(lg: LeagueState,p: PlayerData) -> int:
	return maxi(p.fa_end_year,int(lg.gm_strategy.get("guarantees",{}).get(p.player_id,0)))

static func renew(lg: LeagueState,p: PlayerData,years: int) -> void:
	var wages: Dictionary=lg.gm_strategy.get("salaries",{})
	if not wages.has(p.player_id): return
	p.annual_salary_krw=roundi(float(wages[p.player_id])*(1.0+0.04*(years-1)))
	if years>1:
		var domestic: Dictionary=lg.gm_strategy.get("guarantees",{})
		domestic[p.player_id]=lg.season_year+years-1
		lg.gm_strategy.guarantees=domestic
	wages.erase(p.player_id)

static func winter(sim: SeasonSimulator) -> void:
	var lg:=sim.league
	lg.gm_strategy.winter=true
	for id in lg.gm_strategy.get("salaries",{}).keys():
		var p:=lg.get_player(id)
		if p and p.team_id!=lg.user_team_id and p.team_id!="": renew(lg,p,1)
	for t in lg.teams:
		var style:=str(lg.gm_strategy.plans[t.team_id])
		if t.team_id==lg.user_team_id: continue
		var reserve:=lg.get_team_players(t.team_id,1)
		reserve.sort_custom(func(a,b):return a.overall()<b.overall())
		for p in reserve:
			if lg.get_team_players(t.team_id).size()<=52: break
			if p.age<27 or p.potential>=80 or p.overall()>57 or p.fa_end_year>=lg.season_year or p.foreign_category!=0: continue
			if can_release(lg,p): release(lg,p)
		if style in ["리빌딩","육성"]:
			for p in reserve:
				if p.team_id!=t.team_id or p.age>24: continue
				var down:=RosterRules._find_weakest(lg,t.team_id,p.is_pitcher())
				if down and down.age>28 and down.overall()<=p.overall()+3:
					RosterRules.swap(lg,down,p,lg.current_day)
					break
	sim.front_office_market.open_fa_market(lg)

static func can_release(lg: LeagueState,p: PlayerData) -> bool:
	if p.foreign_category!=0 or guaranteed(lg,p)>=lg.season_year or p.roster_status!=1: return false
	var group:=lg.get_team_players(p.team_id).filter(func(q):return q.is_pitcher()==p.is_pitcher())
	return group.size()>23 and group.filter(func(q):return q.position==p.position).size()>2

static func release(lg: LeagueState,p: PlayerData) -> void:
	if not can_release(lg,p): return
	p.roster_status=PlayerData.RosterStatus.FREE_AGENT
	lg.transfer_player(p,"")
	news(lg,p.display_name+" 방출 · 자유계약 가능")

static func opening(sim: SeasonSimulator) -> void:
	var lg:=sim.league
	var s:=lg.gm_strategy
	if not s.get("winter",false): return
	for id in s.salaries.keys():
		var p:=lg.get_player(id)
		if p and p.team_id!="": renew(lg,p,1)
	var market:=sim.front_office_market
	for row in market.fa_market:
		var p: PlayerData=row.player
		if row.signed or p.fa_end_year>=lg.season_year or p.team_id=="": continue
		var best: TeamData
		var score:=-INF
		for t in lg.teams:
			if t.team_id==lg.user_team_id or t.cash_krw<3000000000 or (t.team_id!=p.team_id and lg.get_team_players(t.team_id).size()>=58): continue
			var style:=str(s.plans[t.team_id])
			var value:=float(t.cash_krw-t.payroll_krw)/1e10
			if style=="절약" or (style in ["육성","리빌딩"] and p.age>29): continue
			if style=="우승 도전": value+=2
			if (style=="투수 중심")==p.is_pitcher(): value+=1
			if t.team_id==p.team_id: value+=0.8
			if value>score:
				score=value
				best=t
		if best and score>0:
			var bid:=maxi(row.ask_total_krw,int(row.top_bid_krw)+100000000)
			if best.payroll_krw+bid/4>best.budget_krw: continue
			var res:=market.place_fa_bid(lg,best.team_id,row,bid,2 if p.age>=32 else 4)
			if res.ok: news(lg,best.short_name+" "+res.reason)
	for i in 4:
		var remaining:=market.draft_class.filter(func(row):return row.drafted_by=="")
		if remaining.is_empty(): break
		market.draft_rookie_for_team(lg,lg.user_team_id,remaining[0],true)
		if i>0 and remaining.size()==market.draft_class.filter(func(row):return row.drafted_by=="").size(): break
	for entry in market.draft_class:
		if entry.drafted_by=="": entry.drafted_by="미지명"
	for t in lg.teams:
		RosterRules.ai_maintain_roster(lg,t.team_id,0)
		FuturesAndFinanceManager.recalculate_team_finances(lg,t.team_id)
	s.winter=false
	s.salaries={}

static func ai_trade(sim: SeasonSimulator) -> void:
	var lg:=sim.league
	for buyer in lg.teams:
		if buyer.team_id==lg.user_team_id or buyer.wins<buyer.losses: continue
		for seller in lg.teams:
			if seller==buyer or seller.team_id==lg.user_team_id or seller.wins>=seller.losses: continue
			for veteran in lg.get_team_players(seller.team_id,0):
				if veteran.age<28 or veteran.foreign_category!=0 or veteran.is_injured(): continue
				for young in lg.get_team_players(buyer.team_id,1):
					if young.age>25 or young.foreign_category!=0 or young.is_injured() or young.position!=veteran.position: continue
					if veteran.overall()-young.overall()<4 or veteran.overall()-young.overall()>15: continue
					var a: Array[PlayerData]=[young]
					var b: Array[PlayerData]=[veteran]
					if sim.front_office_market.propose_trade(lg,buyer.team_id,seller.team_id,a,b).accepted:
						RosterRules.promote(lg,veteran,lg.current_day)
						RosterRules.promote(lg,young,lg.current_day)
						news(lg,"%s 영입 %s  ↔  %s 영입 %s"%[buyer.short_name,veteran.display_name,seller.short_name,young.display_name])
						return

const JOBS={"수석":"승부처 조언","타격":"타자 육성","투수":"투수 육성","수비":"수비 집중 훈련","주루":"도루 성공률","트레이너":"회복 속도","스카우트":"잠재력 오차"}
static func coach(lg: LeagueState,job: String) -> int:
	return int(lg.gm_strategy.get("coaches",{}).get(lg.user_team_id,{}).get(job,{}).get("level",0))

static func staff_fees(lg: LeagueState,tid: String) -> int:
	var fee:=0
	for row in lg.gm_strategy.get("coaches",{}).get(tid,{}).values():
		fee+=int(row.cost)
	return fee

static func role(p: PlayerData) -> String:
	if p.is_pitcher():
		if p.role_label()=="SP": return "선발"
		if p.role_label()=="CL": return "마무리"
		return "필승조" if p.overall()>=66 else "불펜"
	if p.overall()>=65: return "주전"
	if p.age<=23: return "육성"
	return "플래툰" if p.overall()>=58 else "백업"

static func opportunities(lg: LeagueState,p: PlayerData,job: String) -> int:
	var arm:=lg.get_pitching_line(p.player_id)
	if job=="선발": return arm.gs
	if job=="마무리": return arm.sv
	if job=="필승조": return arm.hld+arm.sv
	if p.is_pitcher(): return arm.g-arm.gs
	return lg.get_batting_line(p.player_id).pa

static func monitor(lg: LeagueState) -> void:
	var s:=lg.gm_strategy
	var promises: Dictionary=s.get("promises",{})
	var trust: Dictionary=s.get("trust",{})
	var played:=lg.team_games_played(lg.user_team_id)
	for id in promises.keys():
		var p:=lg.get_player(id)
		var row: Dictionary=promises[id]
		if not p or p.team_id!=lg.user_team_id or p.is_injured():
			promises.erase(id)
			continue
		var met:=opportunities(lg,p,row.job)-int(row.start)>=int(row.need)
		if not met and played<row.end: continue
		p.morale+=6 if met else -10
		trust[id]=clampi(int(trust.get(id,50))+(10 if met else -18),0,100)
		if trust[id]<25: s.block=id
		news(lg,p.display_name+(" · 약속 이행" if met else " · 약속 불이행")+(" · 트레이드 요청" if trust[id]<25 else ""))
		promises.erase(id)
	s.trust=trust
	var cases: Dictionary=s.get("rehab",{})
	for id in cases.keys():
		var p:=lg.get_player(id)
		var row: Dictionary=cases[id]
		if not p or p.team_id!=lg.user_team_id:
			cases.erase(id)
			continue
		if row.get("early",false):
			if lg.current_day>=row.until: cases.erase(id)
		elif p.injury_days_remaining==0:
			if p.roster_status==PlayerData.RosterStatus.INJURED_LIST:
				p.roster_status=PlayerData.RosterStatus.SECOND_TEAM
				p.demoted_day_index=-999
				if row.get("trial",false):
					p.futures_games+=2
					p.fatigue=maxf(0,p.fatigue-20)
				var res:=RosterRules.promote(lg,p,lg.current_day)
				news(lg,p.display_name+" 회복 · "+("1군 복귀" if res.ok else "2군 대기"))
			cases.erase(id)

static func penalty(lg: LeagueState,p: PlayerData) -> String:
	var row: Dictionary=lg.gm_strategy.get("rehab",{}).get(p.player_id,{})
	return str(row.part) if row.get("early",false) and lg.current_day<row.until else ""


static func attendance(lg: LeagueState,game: Dictionary,lineup: Array) -> Dictionary:
	var t:=lg.get_team(game.home)
	var plan: Dictionary=lg.gm_strategy.get("business",{}).get(t.team_id,{})
	var weekend: bool=KboCalendar.day_to_date(lg.season_year,lg.current_day).weekday in [0,6]
	var price:=int(plan.get("price",1))
	var promo:=int(plan.get("promo",0))
	var star:=lineup.any(func(p):return p.overall()>=77)
	var debut:=lineup.any(func(p):return p.years_pro==0 and lg.get_batting_line(p.player_id).g==1)
	var rival: bool=lg.gm_strategy.get("rivals",{}).get(t.team_id,"")==game.away
	var seats:=22000+int(t.team_id.hash()%5)*1000
	var fill:=0.39+t.public_opinion*0.005+clampf(t.streak*0.022,-0.10,0.10)
	fill+=0.12*int(weekend)+0.08*int(rival)+0.04*int(star)+0.04*int(debut)
	fill+=0.06*int(lg.gm_strategy.get("watch",{}).has(t.team_id))
	fill+=[0.04,0.09*int(star),0.12*int(weekend)][promo]
	fill+=[0.135,0.0,-0.17][price]
	var count:=roundi(seats*clampf(fill,0.25,1.0))
	return {"count":count,"capacity":seats,"price":[8000,10000,12500][price]}

static func mark(lg: LeagueState,game: Dictionary,key: String,text: String) -> void:
	var s:=lg.gm_strategy
	var archive: Dictionary=s.get("archive",{})
	if archive.has(key): return
	archive[key]=lg.current_date_string()+"  "+text
	s.archive=archive
	news(lg,"★ "+text)
	var events: Array=game.detail.get("records",[])
	events.append(text)
	game.detail.records=events

static func records(lg: LeagueState,game: Dictionary,players: Array) -> void:
	var s:=lg.gm_strategy
	var watch: Dictionary=s.get("watch",{})
	var stamp:="%d/%d/"%[lg.season_year,game.game_id]
	for tid in [game.home,game.away]:
		var t:=lg.get_team(tid)
		if t.streak>int(s.get("best_run",9)):
			s.best_run=t.streak
			mark(lg,game,stamp+tid+"streak","%s · 최장 %d연승"%[t.team_name,t.streak])
		watch.erase(tid)
	for p: PlayerData in players:
		var id:=p.player_id
		var totals: Dictionary={}
		if p.is_pitcher():
			var a:=lg.get_pitching_line(id)
			var old: PitchingLine=lg.career_pitching.get(id)
			totals={"승":[a.w+(old.w if old else 0),200],"세이브":[a.sv+(old.sv if old else 0),300]}
		else:
			var b:=lg.get_batting_line(id)
			var old: BattingLine=lg.career_batting.get(id)
			totals={"안타":[b.h+(old.h if old else 0),2000],"홈런":[b.hr+(old.hr if old else 0),500]}
			if b.hr>int(s.get("best_hr",29)):
				s.best_hr=b.hr
				mark(lg,game,stamp+"hr"+id,"%s · 한 시즌 최다 %d홈런"%[p.display_name,b.hr])
		for stat in totals:
			var item: Array=totals[stat]
			var delta:=int(item[1])-int(item[0])
			if delta<=0: mark(lg,game,id+stat,"%s · 통산 %d%s"%[p.display_name,item[1],stat])
			elif delta<=3: watch[p.team_id]="%s · %d%s까지 %d개"%[p.display_name,item[1],stat,delta]
	s.watch=watch
	for side in ["home","away"]:
		var apps: Array=game.detail[side+"_apps"]
		var opp: String="away" if side=="home" else "home"
		if apps.size()==1 and apps[0].outs>=27 and game.innings>=9 and game.detail[opp+"_hits"]==0 and game[side+"_runs"]>game[opp+"_runs"]:
			var perfect: bool=apps[0].get("bf",-1)==game.innings*3 and game.detail[side+"_errors"]==0
			mark(lg,game,stamp+side,"%s %s · "%[lg.get_team(game[side]).short_name,apps[0].get("name","")]+("퍼펙트게임" if perfect else "노히트노런"))

static func titles(lg: LeagueState,lines: Array) -> void:
	for pitching in [false,true]:
		var best: Array=[-1.0,-1.0,-1.0]
		var qualified: Array=[]
		for p: PlayerData in lg.players.values():
			if p.is_pitcher()!=pitching or p.team_id=="": continue
			var a:=lg.get_pitching_line(p.player_id)
			var b:=lg.get_batting_line(p.player_id)
			var scores: Array=[a.w,a.so,100-a.era() if a.outs>=432 else -1] if pitching else [b.hr,b.rbi,b.avg() if b.pa>=446 else -1]
			qualified.append([p,scores])
			for i in 3: best[i]=maxf(best[i],scores[i])
		for item in qualified:
			if item[1][0]==best[0] and item[1][1]==best[1] and item[1][2]==best[2] and best[2]>0:
				lines.append("★ "+item[0].display_name+(" 투수 삼관왕" if pitching else " 타격 삼관왕"))
				news(lg,lines.back())
