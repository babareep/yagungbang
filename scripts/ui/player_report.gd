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
	else:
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
