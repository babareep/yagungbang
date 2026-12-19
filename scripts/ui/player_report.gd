extends HBoxContainer

func display(st: CareerState) -> void:
	for old in get_children():
		remove_child(old)
		old.queue_free()
	add_theme_constant_override("separation",20)
	var pitching := st.player.is_pitcher()
	var left := _column()
	var right := _column()
	_text(left,"최근 10경기    ·    정규시즌",26)
	var recent := _list(left)
	for game in st.progress.get("form_games",[]): recent.add_item(game)
	if not recent.item_count: recent.add_item("첫 출전 후 기록됩니다.")
	var cell := st.coach_cell()
	var zone := "기본" if cell < 0 else String(["왼쪽 위","가운데 위","오른쪽 위","왼쪽 중간","정중앙","오른쪽 중간","왼쪽 아래","가운데 아래","오른쪽 아래"][cell])
	var coach := UiThemeHelper.make_button("코치 추천   ·   %s %s   ·   기력 3/회" % [zone, "제구" if pitching else "컨택"], UiThemeHelper.COBALT, Vector2(0,60))
	coach.add_theme_font_size_override("font_size",21)
	coach.disabled = st.stamina_energy < 3 or not GameSession.load_match().is_empty() or st.stage != CareerState.Stage.PRO_SEASON
	coach.pressed.connect(func() -> void:
		GameSession.set_meta("coach_cell", cell)
		UiThemeHelper.transition(self,"res://scenes/ui/training_scene.tscn","코치 추천 훈련  ·  "+zone))
	left.add_child(coach)
	_text(left,"월별 ERA" if pitching else "월별 타율",24)
	var months: Dictionary = st.progress.get("form_months",{})
	var chart := Control.new()
	chart.custom_minimum_size.y = 138
	left.add_child(chart)
	chart.draw.connect(func() -> void:
		var keys := months.keys()
		keys.sort()
		keys = keys.slice(-6)
		var width := chart.size.x/maxi(1,keys.size())
		for i in keys.size():
			var pair: Array = months[keys[i]]
			var rate := float(pair[1])*(27 if pitching else 1)/maxf(1,pair[0])
			var h := clampf(rate*(7 if pitching else 150),2,74)
			var x := width*i
			chart.draw_rect(Rect2(x+width*0.25,100-h,width*0.5,h),UiThemeHelper.ICE)
			var value := ("%.2f" if pitching else "%.3f") % rate if pair[0] else "–"
			chart.draw_string(GameConfig.display_font,Vector2(x,94-h),value,HORIZONTAL_ALIGNMENT_CENTER,width,20)
			chart.draw_string(GameConfig.display_font,Vector2(x,126),str(keys[i]).right(5),HORIZONTAL_ALIGNMENT_CENTER,width,20)
		if keys.is_empty(): chart.draw_string(GameConfig.display_font,Vector2(0,65),"기록 없음",HORIZONTAL_ALIGNMENT_CENTER,chart.size.x,22))
	_text(right,("존별 피안타율" if pitching else "존별 타율")+"    ·    3D 경기 안타 / 타수",23)
	var data: Dictionary = st.progress.get("locations",{})
	var grid := GridContainer.new()
	grid.columns = 3
	right.add_child(grid)
	for i in 9:
		var n := int(data.get("ab"+str(i),0))
		var h := int(data.get("h"+str(i),0))
		var l := _text(grid,"%d / %d" % [h,n] if n else "–",23)
		l.custom_minimum_size.y = 46
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var bg := Color("275492").lerp(Color("ae443f"),minf(1,2.0*h/maxi(n,1))) if n else Color("203451")
		l.add_theme_stylebox_override("normal",UiThemeHelper.panel_box(bg,Color.TRANSPARENT,4,6,4))
	var dirs := PackedStringArray()
	for i in 5: dirs.append(str(data.get("dir"+str(i),"–")))
	_text(right,"타구 분포    좌측   " + "   /   ".join(dirs) + "   우측",21)
	var bars := HBoxContainer.new()
	bars.custom_minimum_size.y = 30
	right.add_child(bars)
	var peak := 1
	for i in 5: peak = maxi(peak,int(data.get("dir"+str(i),0)))
	for i in 5:
		var bar := ColorRect.new()
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_END
		var n := int(data.get("dir"+str(i),0))
		bar.custom_minimum_size.y = maxf(2,30.0*n/peak)
		bar.color = UiThemeHelper.ICE if n else UiThemeHelper.B_CARD
		bars.add_child(bar)
	_text(right,"구종별    피안타율  ·  헛스윙률" if pitching else "커리어 기록",23)
	var records := _list(right)
	if pitching:
		var pitches: Dictionary = st.progress.get("research",{})
		for key in pitches:
			var p: Dictionary = pitches[key]
			if not p.get("pitches",0): continue
			var avg := "%.3f" % (float(p.get("hits",0))/int(p.at_bats)) if p.get("at_bats",0) else "–"
			var miss := "%.1f%%" % (100.0*int(p.get("misses",0))/int(p.swings)) if p.get("swings",0) else "–"
			records.add_item("%s    %s    %s" % [PitchTypeData.name_of(int(key) as PitchTypeData.PitchCategory),avg,miss])

	var duels: Array[String] = []
	for id in st.progress.get("versus",{}):
		var opp := st.league.get_player(id)
		if opp == null or opp.team_id == st.player.team_id: continue
		var line := st.versus_line(opp)
		if line.begins_with("천적"):
			duels.push_front(opp.display_name+"  ·  "+line)
		elif line.begins_with("우세"):
			duels.append(opp.display_name+"  ·  "+line)
	if not duels.is_empty():
		records.add_item("맞대결   ·   8타수 이상")
		for line in duels: records.add_item(line)
	if not pitching:
		for line in st.history_log: records.add_item(line)
	if not records.item_count: records.add_item("기록 없음")


func _column() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation",10)
	add_child(col)
	return col


func _text(parent: Control, value: String, px: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size",px)
	parent.add_child(label)
	return label


func _list(parent: Control) -> ItemList:
	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_font_size_override("font_size",21)
	list.add_theme_constant_override("v_separation",10)
	parent.add_child(list)
	return list


# 왼쪽은 현재 OVR과 잠재력, 오른쪽은 연령별 성장 단계다. 미래 OVR을 확정치처럼 그리지 않는다.
static func draw_path(canvas: Control, p: PlayerData, career := false) -> void:
	var font := GameConfig.display_font
	var peak := p.peak_age
	var decline := 34 if career and p.innate_trait=="LATE_BLOOMER" else maxi(32,peak+1)
	var split := canvas.size.x*0.43
	var ovr := roundi(p.overall())
	var gold := UiThemeHelper.B_YELLOW
	var mint := UiThemeHelper.B_GREEN
	canvas.draw_string(font,Vector2(10,23),"OVR %d   ·   잠재력 %d"%[ovr,p.potential],HORIZONTAL_ALIGNMENT_LEFT,-1,19,Color.WHITE)
	canvas.draw_line(Vector2(12,45),Vector2(split-30,45),Color("405170"),10)
	canvas.draw_line(Vector2(12,45),Vector2(12+(split-42)*ovr/100.0,45),mint,10)
	var x := 12+(split-42)*p.potential/100.0
	canvas.draw_line(Vector2(x,35),Vector2(x,55),gold,4)
	canvas.draw_string(font,Vector2(split,23),"%s  ·  현재 %d세  ·  전성기 %d세  ·  하락 예상 %d세"%[PlayerTalent.curve_name(p),p.age,peak,decline],HORIZONTAL_ALIGNMENT_LEFT,-1,19,Color.WHITE)
	var start := mini(18,p.age)
	var w := (canvas.size.x-split-14)/float(maxi(40,p.age)-start)
	var a := split+(peak-start)*w
	var b := split+(decline-start)*w
	canvas.draw_line(Vector2(split,45),Vector2(a,45),mint,8)
	canvas.draw_line(Vector2(a,45),Vector2(b,45),gold,8)
	canvas.draw_line(Vector2(b,45),Vector2(canvas.size.x-14,45),Color("ed918a"),8)
	canvas.draw_circle(Vector2(split+(p.age-start)*w,45),8,Color.WHITE)
