class_name LiveManageDialog
extends AcceptDialog

const ClubOps = preload("res://scripts/sim/gm_operations.gd")

signal match_finished(summary_text: String)
var sim: GameSimulator
var season: SeasonSimulator
var game: Dictionary
var highlights := true
var active := false
var score := Label.new()
var coach := Label.new()
var takeover := Button.new()
var report := Label.new()
var log_box := RichTextLabel.new()
class FieldMap extends Control:
	var old := {}
	var current := {}
	var half := ""
	var motion: Tween
	var progress := 1.0

	func sync(sim: GameSimulator) -> void:
		var key := str(sim._inning)+sim._off.team_id
		old = current if half == key else {}
		half = key
		current = {}
		for i in 3:
			if sim._bases[i]!=null: current[sim._bases[i].pid] = i+1
		_animate(0.38)

	func replay(event: Dictionary) -> void:
		half = ""
		old = event.get("before",{})
		current = event.get("after",{})
		_animate(1.65)

	func _animate(duration: float) -> void:
		if motion: motion.kill()
		motion = create_tween()
		motion.tween_method(func(t: float) -> void:
			progress = t
			queue_redraw(),0.0,1.0,duration)

	func _draw() -> void:
		var home := Vector2(size.x*0.5,size.y-18)
		var r := minf(size.y-26,size.x*0.62)
		var park := PackedVector2Array([home])
		for i in 41: park.append(home+Vector2.UP.rotated((i-20)*PI/80)*r)
		draw_colored_polygon(park,Color("347867"))
		park.append(home)
		draw_polyline(park,Color("afdfc6"),2,true)
		var bags := PackedVector2Array([home,home+Vector2(0.37,-0.37)*r,home+Vector2(0,-0.74)*r,home+Vector2(-0.37,-0.37)*r,home])
		draw_colored_polygon(bags,Color("ad8059"))
		draw_polyline(bags,Color.WHITE,3,true)
		draw_circle((bags[0]+bags[2])/2,9,Color("efd3a1"))
		for i in 4:
			draw_colored_polygon(PackedVector2Array([bags[i]+Vector2.UP*10,bags[i]+Vector2.RIGHT*10,bags[i]+Vector2.DOWN*10,bags[i]+Vector2.LEFT*10]),Color.WHITE)
		for pid in current:
			var at := lerpf(float(old.get(pid,0)),float(current[pid]),progress)
			var point := bags[4] if at>=4 else bags[int(at)].lerp(bags[int(at)+1],fmod(at,1.0))
			draw_circle(point,14,Color("102645"))
			draw_circle(point,10,Color("ffdb58"))

var field := FieldMap.new()
var moments := ItemList.new()
var actions := HBoxContainer.new()
var menu := OptionButton.new()
var pool: Array[PlayerData] = []
var summary := ""
var warming: PlayerData
var warm_count := 0
var last_prompt := ""
var last_input := -1000

func _ready() -> void:
	title = "감독 경기"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",12)
	add_child(col)
	for line in [score,coach]:
		line.add_theme_font_size_override("font_size",27 if line == score else 22)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_theme_color_override("font_color",Color("ffe595") if line == score else UiThemeHelper.ICE)
		col.add_child(line)
	report.add_theme_font_size_override("font_size",21)
	report.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	report.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(row)
	field.custom_minimum_size = Vector2(308,184)
	row.add_child(field)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation",10)
	row.add_child(side)
	side.add_child(report)
	takeover.text = "이 타석부터 직접 플레이"
	takeover.custom_minimum_size.y = 56
	takeover.add_theme_font_size_override("font_size",21)
	takeover.pressed.connect(_take_over)
	side.add_child(takeover)
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.add_theme_font_size_override("normal_font_size",22)
	log_box.scroll_following = true
	side.add_child(log_box)
	moments.size_flags_vertical = Control.SIZE_EXPAND_FILL
	moments.add_theme_font_size_override("font_size",21)
	moments.add_theme_constant_override("v_separation",32)
	moments.get_v_scroll_bar().custom_minimum_size.x = 32
	moments.allow_reselect = true
	moments.item_selected.connect(func(i: int) -> void: field.replay(sim.highlights[i]))
	side.add_child(moments)
	moments.hide()
	menu.custom_minimum_size.y = 58
	menu.fit_to_longest_item = false
	menu.add_theme_font_size_override("font_size",21)
	menu.get_popup().add_theme_font_size_override("font_size",21)
	menu.get_popup().add_theme_constant_override("v_separation",22)
	col.add_child(menu)
	col.add_child(actions)
	get_ok_button().custom_minimum_size = Vector2(230,56)
	get_ok_button().add_theme_font_size_override("font_size",21)
	confirmed.connect(_close)
	canceled.connect(func() -> void:
		if active: popup_centered.call_deferred())

func _close() -> void:
	if active: _on_sim_rest()

func start_live_game(league: LeagueState, season_sim: SeasonSimulator, game_dict: Dictionary, key_only := true) -> void:
	if active or game_dict.is_empty() or game_dict.played: return
	season = season_sim
	game = game_dict
	highlights = key_only
	var saved := season.paused_game
	if saved.is_empty(): GameSession.autosave_gm()
	GameSession.live_match = true
	if saved.is_empty() and not game.get("fall",false): season._daily_maintenance(league.current_day)
	sim = GameSimulator.new(league)
	sim.is_postseason_mode = game.get("fall",false)
	sim.manager_team = league.user_team_id
	if saved.is_empty(): sim.begin_game(game,true)
	title = ("주요 장면" if highlights else "감독 경기")+"   ·   "+sim.conditions.label
	takeover.show()
	actions.show()
	active = true
	warming = null
	last_prompt = ""
	log_box.clear()
	log_box.show()
	moments.hide()
	ok_button_text = "남은 경기 자동 종료"
	if saved.is_empty(): _next()
	else:
		sim.restore_snapshot(saved.state)
		sim._rng.state=int(saved.rng)
		title = ("주요 장면" if highlights else "감독 경기")+"   ·   "+sim.conditions.label
		sim._resume_pa=true
		warming=league.get_player(saved.warm)
		warm_count=saved.count
		season.paused_game={}
		_refresh()
	popup_centered_clamped(Vector2i(1080,592),0.95)

func _take_over() -> void:
	if not active: return
	active = false
	GameSession.managed_game = sim
	GameSession.active_game_dict = game
	GameSession.return_scene_path = "res://scenes/ui/gm_dashboard_scene.tscn"
	if get_tree().change_scene_to_file("res://scenes/match3d/match_3d_scene.tscn") != OK:
		GameSession.managed_game = null
		active = true

func _attack() -> bool:
	return sim._off.team_id == sim.manager_team

func _stop() -> bool:
	if warming:
		warm_count += 1
		if warm_count==2: log_box.append_text(warming.display_name+" 몸풀기 완료\n")
	var arm := sim._def
	var traffic := int(arm.appearances.back().get("traffic",0))
	if not _attack() and traffic==3 and sim._policy(arm.team_id,"traffic")==1: return true
	var danger := not _attack() and (arm.workload >= (arm.starter_limit-10 if arm.pitcher == arm.starter else 22))
	var limit := arm.starter_limit if arm.pitcher == arm.starter else int(18+arm.pitcher.stamina*0.32)
	var key := "%s/%d/%d" % [arm.pitcher.player_id,sim._inning,int(arm.workload>=limit)]
	if danger and last_prompt != key:
		last_prompt = key
		return true
	if not highlights: return true
	var close:=absi(sim._home.runs-sim._away.runs)<=2
	var risp:=sim._bases[1]!=null or sim._bases[2]!=null
	var heart:=sim._off.batting_idx in [2,3,4]
	if not sim._bases.has(null) or (sim._inning>=7 and close and (risp or heart or sim._inning>=9)): return true
	if sim._inning>=7 and arm.pitcher==arm.starter and (arm.appearances[0].h==0 or (sim._inning>=9 and arm.runs==0)): return true
	return int(sim.league.gm_strategy.get("interrupt",1))==2 and risp

func _next() -> void:
	if sim.play_until(_stop):
		_refresh()
	else:
		_finish_game()

func _button(label: String, fn: Callable, primary := false) -> void:
	var btn := UiThemeHelper.make_button(label,UiThemeHelper.COBALT if primary else UiThemeHelper.B_CARD,Vector2(0,74))
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size",22)
	btn.pressed.connect(func() -> void:
		var now := Time.get_ticks_msec()
		if not active or now-last_input < 220: return
		last_input = now
		fn.call())
	actions.add_child(btn)

func _refresh() -> void:
	field.sync(sim)
	for old in actions.get_children():
		actions.remove_child(old)
		old.queue_free()
	var bases := ""
	for i in 3:
		if sim._bases[i] != null: bases += str(i+1)+"루 "
	var arm := sim._def
	var batter := sim._off.lineup[sim._off.batting_idx]
	var lg := sim.league
	score.text = "%d회%s   %s %d : %d %s    ·    %d아웃   %s" % [sim._inning,"초" if sim._is_top else "말",lg.get_team(game.away).short_name,sim._away.runs,sim._home.runs,lg.get_team(game.home).short_name,sim._outs,bases if bases else "주자 없음"]
	if sim.cpu_note!="":
		log_box.append_text(sim.cpu_note+"\n")
		sim.cpu_note=""
	if sim.last_result != "":
		log_box.append_text("직전  "+sim.last_result+"\n")
		sim.last_result = ""
	coach.text = "추정 승률 %d%%  ·  "%sim.chance()+"%s %d구  vs  %d번 %s   ·   %s" % [arm.pitcher.display_name,arm.pitch_count,sim._off.batting_idx+1,batter.display_name,_hint(batter)]
	if ClubOps.coach(lg,"수석")>0 and not _attack() and (arm.workload>=arm.starter_limit-5-ClubOps.coach(lg,"수석")*3 or arm.pitcher.fatigue>=50):
		coach.text="추정 승률 %d%%   ·   수석코치  |  투수 피로 주의 · 불펜 준비 추천"%sim.chance()
	var due := PackedStringArray()
	for i in range(1,4):
		var next := sim._off.lineup[(sim._off.batting_idx+i)%sim._off.lineup.size()]
		due.append(next.display_name)
	report.text = "구위 %d  제구 %d    |    컨택 %d  파워 %d  선구 %d\n다음 타순    %s" % [arm.pitcher.stuff,arm.pitcher.control,batter.contact,batter.power,batter.eye,"  →  ".join(due)]
	menu.clear()
	pool.clear()
	if _attack():
		for p in RosterRules.get_active_roster(lg,sim.manager_team,sim.is_postseason_mode):
			if not p.is_pitcher() and not p.is_injured() and not sim._participants.has(p) and lg.orders().get(p.player_id,"")!="rest":
				pool.append(p)
	else:
		for p in arm.bullpen:
			if not arm.used_pitcher_ids.has(p.player_id) and not p.is_injured(): pool.append(p)
		pool.sort_custom(func(x: PlayerData,y: PlayerData) -> bool:
			return x.pitching_overall()-x.fatigue*0.4 > y.pitching_overall()-y.fatigue*0.4)
	for p in pool:
		menu.add_item(("%s  ·  %s  ·  컨택 %d   파워 %d   주력 %d" % [p.display_name,p.position,p.contact,p.power,p.speed]) if _attack() else ("%s  ·  %s  ·  구위 %d   제구 %d   피로 %d%%  %s%s" % [p.display_name,p.role_label(),p.stuff,p.control,p.fatigue,("%d일 연투 · 어제 %d구  "%[p.consecutive_pitch_days,p.last_pitch_total]) if sim.relief_load(p)>0 else "","준비 완료" if p==warming and warm_count>=2 else ""]))
	menu.visible = not pool.is_empty()
	if menu.visible:
		var choice := 0
		if not _attack():
			var best := warming if warming else sim._choose_reliever(sim._lead_for(arm))
			choice = maxi(0,pool.find(best))
		menu.select(choice)
	_button("다음 장면" if highlights else "다음 타석",_step_inning.bind(""),true)
	if _attack():
		_button("공격 작전",_tactics)
		if menu.visible:
			_button("대타",_pinch)
			if sim._bases.any(func(x):return x!=null):
				_button("대주자",func() -> void:
					var choices := {}
					for i in 3:
						if sim._bases[i]!=null: choices[str(i+1)+"루 교체"]=_pinch.bind(i)
					_select("대주자 투입",choices))
	else:
		_button("수비 작전",_tactics)
		if menu.visible:
			_button("몸풀기",_warm)
			_button("교체",_on_call_bullpen)

func _tactics() -> void:
	coach.text = "히트앤런은 병살 위험을 줄여요 · 스퀴즈 실패 시 3루 주자 아웃" if _attack() else "전진 수비는 홈 실점 억제 · 시프트는 장타형 타자에게 유리"
	var choices := {"강공":"POWER","컨택":"CONTACT"} if _attack() else {"유인구":"CHASE","정면 승부":"ZONE","수비 시프트":"SHIFT"}
	if _attack():
		if sim._outs<2:
			if sim._bases[2]!=null: choices["스퀴즈"]="SQUEEZE"
			elif sim._bases[0]!=null or sim._bases[1]!=null: choices["희생번트"]="BUNT"
			if sim._bases[0]!=null and sim._bases[1]==null:
				choices["도루"]="STEAL"
				choices["히트앤런"]="HITRUN"
	else:
		if sim._bases[0]==null: choices["고의사구"]="IBB"
		if sim._bases[2]!=null and sim._outs<2: choices["전진 수비"]="IN"
	if _attack():
		choices["초구 공략"]="FIRST"
		choices["투구 수 늘리기"]="WAIT"
		if sim._outs<2 and sim._bases[0]!=null:
			choices["진루타"]="ADVANCE"
			if sim._bases[1]!=null and sim._bases[2]==null: choices["더블 스틸"]="DOUBLE_STEAL"
	else:
		choices["외야 전진"]="SHALLOW"
		choices["외야 후퇴"]="DEEP"
		if sim._bases[0]!=null:
			choices["견제 집중"]="HOLD"
			if sim._outs<2: choices["병살 수비"]="DP"
	var commands := {}
	for label in choices: commands[label]=_step_inning.bind(choices[label])
	if not _attack(): commands["대수비 · 수비 위치 교환"]=_defense
	commands["저장 후 나가기"]=_pause_game
	_select("이번 타석 작전",commands)

func _select(title_text: String, options: Dictionary) -> void:
	var dlg := AcceptDialog.new()
	add_child(dlg)
	dlg.title=title_text
	dlg.ok_button_text="취소"
	dlg.get_ok_button().custom_minimum_size=Vector2(180,58)
	var list := ItemList.new()
	dlg.add_child(list)
	list.add_theme_font_size_override("font_size",23)
	list.add_theme_constant_override("v_separation",32)
	list.get_v_scroll_bar().custom_minimum_size.x=32
	for label in options: list.add_item(label)
	list.item_selected.connect(func(i: int) -> void:
		dlg.hide()
		options.values()[i].call())
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered_clamped(Vector2i(720,540),0.92)

func _defense() -> void:
	var choices := {}
	for i in sim._def.lineup.size():
		if sim._def.positions[i]!="DH": choices["%d번 %s %s"%[i+1,sim._def.positions[i],sim._def.lineup[i].display_name]]=_replace.bind(i)
	_select("교체할 야수",choices)

func _replace(i: int) -> void:
	var team := sim._def
	var options := {}
	for p in RosterRules.get_active_roster(sim.league,team.team_id,sim.is_postseason_mode):
		if p.is_pitcher() or p in sim._participants or sim.league.orders().get(p.player_id,"")=="rest": continue
		options["대수비  %s %s · 수비 %d"%[p.position,p.display_name,p.fielding]]=func() -> void:
			var offense := sim._off
			sim._off=team
			sim.substitute(i,p)
			sim._off=offense
			_refresh()
	for j in team.lineup.size():
		if j==i or team.positions[j]=="DH": continue
		options["위치 교환  %s %s"%[team.positions[j],team.lineup[j].display_name]]=func() -> void:
			var pos := team.positions[i]
			team.positions[i]=team.positions[j]
			team.positions[j]=pos
			team.defense[pos]=team.lineup[j]
			team.defense[team.positions[i]]=team.lineup[i]
			_refresh()
	_select("대수비 또는 위치 교환",options)

func _pause_game() -> void:
	season.paused_game={"state":sim.to_snapshot(),"game":game,"key":highlights,"warm":warming.player_id if warming else "","count":warm_count,"rng":str(sim._rng.state)}
	active=false
	GameSession.live_match=false
	if GameSession.autosave_gm(true)!=OK:
		GameSession.live_match=true
		active=true
		season.paused_game={}
		coach.text="저장 실패 · 저장 공간을 확인하고 다시 시도하세요"
		return
	hide()
	get_tree().change_scene_to_file("res://scenes/ui/main_lobby_scene.tscn")


func _hint(b: PlayerData) -> String:
	if _attack():
		if sim.familiarity(b,sim._def.pitcher)>0: return "세 번째 이상 상대 · 공략 기회"
		if sim._bases[2]!=null and sim._outs<2: return "3루 주자 · 컨택 추천"
		return "장타를 노려보세요" if b.power>=75 else "컨택으로 출루를 노려보세요"
	if int(sim._def.appearances.back().get("traffic",0))>=3: return "3연속 출루 · 교체 검토"
	if sim.familiarity(b,sim._def.pitcher)>0: return "타자가 공에 익숙해요 · 교체 검토"
	if sim._def.workload >= (sim._def.starter_limit-10 if sim._def.starter == sim._def.pitcher else 22): return "투수 교체 검토"
	return "선구가 좋아요 · 정면 승부" if b.eye>=70 else "유인구로 삼진 유도"

func _pinch(base := -1) -> void:
	var team := sim._off
	var slot := team.batting_idx
	if base>=0:
		slot = team.lineup.find(sim.league.get_player(sim._bases[base].pid))
		if slot<0: return
	var p := pool[menu.selected]
	var pos := team.positions[slot]
	var old := team.lineup[slot]
	sim.remember("대주자" if base>=0 else "대타")
	sim.substitute(slot,p)
	log_box.append_text("%s   %s → %s  (%s)\n" % ["대주자" if base>=0 else "대타",old.display_name,p.display_name,pos])
	_refresh()

func _warm() -> void:
	if warming == pool[menu.selected]: return
	warming = pool[menu.selected]
	warming.fatigue = minf(100,warming.fatigue+1.5)
	warm_count = 0
	log_box.append_text(warming.display_name+" 몸풀기 · 피로 +1.5 · 두 타석 뒤 준비 완료\n")

func _on_call_bullpen() -> void:
	if pool.is_empty(): return
	var p := pool[menu.selected]
	sim.remember("투수 교체")
	sim.change_pitcher(sim._def,p)
	var rushed := p != warming or warm_count < 2
	if rushed: sim._def.extra_effort += 3.0
	log_box.append_text("등판   "+p.display_name+("  ·  급한 등판, 체력 3구 추가 소모" if rushed else "")+"\n")
	if warming == p: warming = null
	_refresh()

func _step_inning(tactic: String) -> void:
	if not active: return
	if tactic!="":
		sim.remember(str({"BUNT":"번트","SQUEEZE":"스퀴즈","HITRUN":"히트앤런","IBB":"고의사구","ZONE":"정면 승부","SHIFT":"시프트","CHASE":"유인구","IN":"전진 수비","POWER":"강공","CONTACT":"컨택","FIRST":"초구","WAIT":"기다림","DP":"병살 수비","ADVANCE":"진루타","HOLD":"견제","DEEP":"외야 후퇴","SHALLOW":"외야 전진","DOUBLE_STEAL":"더블 스틸","STEAL":"도루"}.get(tactic,tactic)))
		if _attack(): sim.order_call = tactic
		else: sim.defense_call = tactic
	_next()

func _on_sim_rest() -> void:
	if not active: return
	sim.manager_team = ""
	sim.play_until()
	_finish_game()

func _finish_game() -> void:
	if not active: return
	active = false
	field.sync(sim)
	var result := sim.finish_game(game)
	if sim.is_postseason_mode:
		season.finish_fall(game)
	else:
		FuturesAndFinanceManager.record_home_game_ticket_revenue(sim.league,game.home)
		season._roll_injuries(result.participants,sim.league.current_day)
		season.simulate_day(true)
	GameSession.live_match = false
	summary = "%s %d : %d %s   ·   %d회 종료" % [sim.league.get_team(game.away).short_name,game.away_runs,game.home_runs,sim.league.get_team(game.home).short_name,game.innings]
	score.text = summary
	coach.text = "일정에서 박스스코어와 상세 기록을 확인하세요"
	report.text = "\n".join(sim.calls.slice(-2)) if not sim.calls.is_empty() else ""
	if not game.detail.get("records",[]).is_empty():
		report.text="★ "+str(game.detail.records[0])
		SoundManager.play("crowd_cheer")
	takeover.hide()
	actions.hide()
	menu.hide()
	ok_button_text = "닫기"
	log_box.append_text("\n"+summary+"\n")
	if not sim.highlights.is_empty():
		coach.text = "주요 장면 선택  ·  왼쪽 구장에서 주자 이동 다시보기"
		log_box.hide()
		moments.clear()
		moments.show()
		for event in sim.highlights: moments.add_item(event.text)
		moments.select(0)
		field.replay(sim.highlights[0])
	match_finished.emit(summary)
