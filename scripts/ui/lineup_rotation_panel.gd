class_name LineupRotationPanel
extends VBoxContainer
## 감독 모드 전용 타순(1~9번)·수비 포지션·5선발 로테이션·불펜 보직·투구/타격폼 직접 편성 패널.

signal lineup_changed(summary: String)

const FIELD_POSITIONS: Array[String] = ["C", "1B", "2B", "3B", "SS", "LF", "CF", "RF", "DH"]

var _league: LeagueState = null
var _season_sim: SeasonSimulator = null

var _lineup_list: ItemList = null
var _bench_list: ItemList = null
var _pos_opt: OptionButton = null
var _bat_form_opt: OptionButton = null

var _rotation_list: ItemList = null
var _bullpen_list: ItemList = null
var _pitch_form_opt: OptionButton = null
var _feedback_lbl: Label = null

var _lineup_cache: Array[PlayerData] = []
var _bench_cache: Array[PlayerData] = []
var _rotation_cache: Array[PlayerData] = []
var _bullpen_cache: Array[PlayerData] = []


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


func _ready() -> void:
	_build_ui()


func bind_session(league: LeagueState, season_sim: SeasonSimulator) -> void:
	_previous.clear()
	_league = league
	_season_sim = season_sim
	if _league != null:
		LineupBuilder.ensure_custom_setup(_league, _league.user_team_id)
	refresh()


func _build_ui() -> void:
	var top_bar: HBoxContainer = HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 10)
	add_child(top_bar)

	_feedback_lbl = Label.new()
	_feedback_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feedback_lbl.text = "줄 왼쪽을 끌어 교체 · 오른쪽은 스크롤"
	_feedback_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_feedback_lbl.add_theme_font_size_override("font_size", 19)
	_feedback_lbl.add_theme_color_override("font_color", UiThemeHelper.COL_CYAN)
	top_bar.add_child(_feedback_lbl)

	var auto_btn: Button = UiThemeHelper.make_button("AI 최적 자동 편성", Color(0.20, 0.44, 0.72, 0.96), Vector2(150.0, 34.0))
	auto_btn.pressed.connect(auto_optimize_all)
	top_bar.add_child(auto_btn)
	for key in ["기본","좌투 상대","우투 상대","장타","수비","육성","휴식"]: _slots.add_item(key)
	_slots.custom_minimum_size = Vector2(134,54)
	_slots.add_theme_font_size_override("font_size",19)
	top_bar.add_child(_slots)
	for item in [["저장",_preset.bind(true)],["적용",_preset.bind(false)],["되돌리기",func() -> void: _use_plan(_previous,true)],["선발 일정",_rotation_menu]]:
		var button := UiThemeHelper.make_button(item[0],UiThemeHelper.COBALT,Vector2(100,54))
		button.pressed.connect(item[1])
		top_bar.add_child(button)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 10)
	add_child(split)

	# --- 좌측: 선발 타순 1~9번 + 벤치 야수 ---
	var left_card: PanelContainer = PanelContainer.new()
	left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	split.add_child(left_card)
	var lv: VBoxContainer = VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left_card.add_child(lv)

	lv.add_child(UiThemeHelper.make_section_title("타순 · 수비 위치"))
	_lineup_list = ItemList.new()
	_lineup_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lineup_list.add_theme_font_size_override("font_size", 13)
	_lineup_list.item_selected.connect(_on_lineup_item_selected)
	lv.add_child(_lineup_list)

	var lu_ctrl1: HBoxContainer = HBoxContainer.new()
	lu_ctrl1.add_theme_constant_override("separation", 6)
	lv.add_child(lu_ctrl1)

	var up_b: Button = UiThemeHelper.make_button("타순 위로", Color(0.22, 0.36, 0.56, 0.96), Vector2(96.0, 32.0))
	up_b.pressed.connect(func() -> void: _on_move_lineup(-1))
	lu_ctrl1.add_child(up_b)

	var dn_b: Button = UiThemeHelper.make_button("타순 아래", Color(0.22, 0.36, 0.56, 0.96), Vector2(96.0, 32.0))
	dn_b.pressed.connect(func() -> void: _on_move_lineup(1))
	lu_ctrl1.add_child(dn_b)

	_pos_opt = OptionButton.new()
	for pos_s: String in FIELD_POSITIONS:
		_pos_opt.add_item(pos_s)
	_pos_opt.custom_minimum_size = Vector2(68.0, 32.0)
	lu_ctrl1.add_child(_pos_opt)

	var set_pos_b: Button = UiThemeHelper.make_button("포지션 적용", Color(0.18, 0.50, 0.38, 0.96), Vector2(90.0, 32.0))
	set_pos_b.pressed.connect(_on_apply_position)
	lu_ctrl1.add_child(set_pos_b)

	var swap_b: Button = UiThemeHelper.make_button("벤치와 교체", Color(0.68, 0.40, 0.14, 0.96), Vector2(96.0, 32.0))
	swap_b.pressed.connect(_on_swap_bench_pressed)
	lu_ctrl1.add_child(swap_b)

	var lu_ctrl2: HBoxContainer = HBoxContainer.new()
	lu_ctrl2.add_theme_constant_override("separation", 6)
	lv.add_child(lu_ctrl2)
	var bfl: Label = Label.new()
	bfl.text = "선택 타자 타격폼:"
	bfl.add_theme_font_size_override("font_size", 18)
	lu_ctrl2.add_child(bfl)
	_bat_form_opt = OptionButton.new()
	for bf_name: String in PlayerData.get_batting_form_labels():
		_bat_form_opt.add_item(bf_name)
	_bat_form_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lu_ctrl2.add_child(_bat_form_opt)
	var apply_bf_btn: Button = UiThemeHelper.make_button("타격폼 저장", Color(0.32, 0.44, 0.64, 0.96), Vector2(96.0, 30.0))
	apply_bf_btn.pressed.connect(_on_apply_batter_form)
	lu_ctrl2.add_child(apply_bf_btn)

	lv.add_child(UiThemeHelper.make_table_header("1군 벤치 야수 (선택 후 '벤치와 교체' 클릭)"))
	_bench_list = ItemList.new()
	_bench_list.custom_minimum_size = Vector2(0.0, 96.0)
	_bench_list.add_theme_font_size_override("font_size", 12)
	lv.add_child(_bench_list)

	# --- 우측: 5선발 로테이션 + 불펜 보직 ---
	var right_card: PanelContainer = PanelContainer.new()
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.add_theme_stylebox_override("panel", UiThemeHelper.panel_box())
	split.add_child(right_card)
	var rv: VBoxContainer = VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right_card.add_child(rv)

	rv.add_child(UiThemeHelper.make_section_title("선발 로테이션 · 불펜"))
	_rotation_list = ItemList.new()
	_rotation_list.custom_minimum_size = Vector2(0.0, 116.0)
	_rotation_list.add_theme_font_size_override("font_size", 13)
	_rotation_list.item_selected.connect(_on_rotation_item_selected)
	rv.add_child(_rotation_list)

	var rot_ctrl: HBoxContainer = HBoxContainer.new()
	rot_ctrl.add_theme_constant_override("separation", 6)
	rv.add_child(rot_ctrl)

	var r_up: Button = UiThemeHelper.make_button("선발 위로", Color(0.22, 0.36, 0.56, 0.96), Vector2(96.0, 32.0))
	r_up.pressed.connect(func() -> void: _on_move_rotation(-1))
	rot_ctrl.add_child(r_up)

	var r_dn: Button = UiThemeHelper.make_button("선발 아래", Color(0.22, 0.36, 0.56, 0.96), Vector2(96.0, 32.0))
	r_dn.pressed.connect(func() -> void: _on_move_rotation(1))
	rot_ctrl.add_child(r_dn)

	var r_swap: Button = UiThemeHelper.make_button("선발↔불펜 교체", Color(0.68, 0.40, 0.14, 0.96), Vector2(126.0, 32.0))
	r_swap.pressed.connect(_on_swap_starter_bullpen)
	rot_ctrl.add_child(r_swap)

	var pf_row: HBoxContainer = HBoxContainer.new()
	pf_row.add_theme_constant_override("separation", 6)
	rv.add_child(pf_row)
	var pfl: Label = Label.new()
	pfl.text = "선택 투수 투구폼:"
	pfl.add_theme_font_size_override("font_size", 18)
	pf_row.add_child(pfl)
	_pitch_form_opt = OptionButton.new()
	for pf_name: String in PlayerData.get_pitching_form_labels():
		_pitch_form_opt.add_item(pf_name)
	_pitch_form_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pf_row.add_child(_pitch_form_opt)
	var apply_pf_btn: Button = UiThemeHelper.make_button("투구폼 저장", Color(0.32, 0.44, 0.64, 0.96), Vector2(96.0, 30.0))
	apply_pf_btn.pressed.connect(_on_apply_pitcher_form)
	pf_row.add_child(apply_pf_btn)

	rv.add_child(UiThemeHelper.make_table_header("1군 불펜 투수진 (선택 후 보직 버튼 클릭)"))
	_bullpen_list = ItemList.new()
	_bullpen_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bullpen_list.add_theme_font_size_override("font_size", 12)
	_bullpen_list.item_selected.connect(_on_bullpen_item_selected)
	rv.add_child(_bullpen_list)

	var bp_ctrl: HBoxContainer = HBoxContainer.new()
	bp_ctrl.add_theme_constant_override("separation", 6)
	rv.add_child(bp_ctrl)
	var roles_def: Array[Dictionary] = [
		{"lbl": "마무리(CL)", "role": PlayerData.PitcherRole.CLOSER, "col": Color(0.74, 0.22, 0.22, 0.96)},
		{"lbl": "셋업(SU)", "role": PlayerData.PitcherRole.SETUP, "col": Color(0.72, 0.44, 0.14, 0.96)},
		{"lbl": "중간(RP)", "role": PlayerData.PitcherRole.MIDDLE, "col": Color(0.18, 0.46, 0.76, 0.96)},
		{"lbl": "롱릴리프(LR)", "role": PlayerData.PitcherRole.LONG, "col": Color(0.18, 0.54, 0.40, 0.96)},
	]
	for rd: Dictionary in roles_def:
		var target_r: PlayerData.PitcherRole = rd["role"] as PlayerData.PitcherRole
		var b: Button = UiThemeHelper.make_button(String(rd["lbl"]), rd["col"] as Color, Vector2(92.0, 32.0))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _on_assign_bullpen_role(target_r))
		bp_ctrl.add_child(b)
	for list: ItemList in [_lineup_list,_bench_list,_rotation_list,_bullpen_list]:
		list.add_theme_font_size_override("font_size",19)
		list.add_theme_constant_override("v_separation",15)
		list.get_v_scroll_bar().custom_minimum_size.x = 28
		list.set_drag_forwarding(_drag.bind(list),_can_drop.bind(list),_drop.bind(list))
	for row in [top_bar,lu_ctrl1,lu_ctrl2,rot_ctrl,pf_row,bp_ctrl]:
		for btn in row.get_children():
			if btn is Button:
				btn.custom_minimum_size.y = 50
				btn.add_theme_font_size_override("font_size",18)


func refresh() -> void:
	if _league == null or _lineup_list == null:
		return
	var tid: String = _league.user_team_id
	LineupBuilder.ensure_custom_setup(_league, tid)
	var first_team: Array[PlayerData] = _league.get_team_players(tid, PlayerData.RosterStatus.FIRST_TEAM)

	var lu: Dictionary = LineupBuilder.build_lineup(first_team, _league, tid)
	_lineup_cache.clear()
	var batters: Array = lu["batters"] as Array
	var positions: Array = lu["positions"] as Array
	var starter_ids: Dictionary = {}
	_lineup_list.clear()
	for i: int in range(batters.size()):
		var bp: PlayerData = batters[i] as PlayerData
		var pos_s: String = String(positions[i]) if i < positions.size() else bp.position
		_lineup_cache.append(bp)
		starter_ids[bp.player_id] = true
		_lineup_list.add_item("≡ %d번 [%s] %s%s | OVR %.0f | 컨%d 파%d 주%d" % [
			i + 1, pos_s, bp.foreign_tag(), bp.display_name, bp.batting_overall(),
			bp.contact, bp.power, bp.speed,
		])

	_bench_cache.clear()
	_bench_list.clear()
	for p: PlayerData in first_team:
		if not p.is_pitcher() and not starter_ids.has(p.player_id):
			_bench_cache.append(p)
			_bench_list.add_item("[%s] %s%s | OVR %.0f | 컨%d 파%d 수%d" % [
				p.position, p.foreign_tag(), p.display_name, p.batting_overall(),
				p.contact, p.power, p.fielding,
			])

	# 5선발 로테이션
	var rot_ids: Array = _league.custom_rotation_ids.get(tid, []) as Array
	var rot_set: Dictionary = {}
	_rotation_cache.clear()
	_rotation_list.clear()
	for ri: int in range(rot_ids.size()):
		var sp: PlayerData = _league.get_player(String(rot_ids[ri]))
		if sp == null or sp.team_id != tid or sp.roster_status != PlayerData.RosterStatus.FIRST_TEAM:
			continue
		_rotation_cache.append(sp)
		rot_set[sp.player_id] = true
		_rotation_list.add_item("≡ %d선발 %s%s | OVR %.0f | 구%d 제%d 체%d | 피로 %.0f%%" % [
			_rotation_cache.size(), sp.foreign_tag(), sp.display_name, sp.pitching_overall(),
			sp.velocity, sp.control, sp.stamina, sp.fatigue,
		])

	_bullpen_cache.clear()
	_bullpen_list.clear()
	for p2: PlayerData in first_team:
		if p2.is_pitcher() and not rot_set.has(p2.player_id):
			_bullpen_cache.append(p2)
			_bullpen_list.add_item("[%s] %s%s | OVR %.0f | 구%d 제%d 위%d | 피로 %.0f%%" % [
				p2.role_label(), p2.foreign_tag(), p2.display_name, p2.pitching_overall(),
				p2.velocity, p2.control, p2.stuff, p2.fatigue,
			])


func _on_lineup_item_selected(idx: int) -> void:
	if idx < 0 or idx >= _lineup_cache.size():
		return
	var tid: String = _league.user_team_id
	var poses: Array = _league.custom_lineup_positions.get(tid, []) as Array
	if idx < poses.size():
		var pi: int = FIELD_POSITIONS.find(String(poses[idx]))
		if pi >= 0:
			_pos_opt.select(pi)
	_bat_form_opt.select(clampi(int(_lineup_cache[idx].batting_form), 0, 4))


func _on_rotation_item_selected(idx: int) -> void:
	if idx < 0 or idx >= _rotation_cache.size():
		return
	_bullpen_list.deselect_all()
	_pitch_form_opt.select(clampi(int(_rotation_cache[idx].pitching_form), 0, 4))


func _on_bullpen_item_selected(idx: int) -> void:
	if idx < 0 or idx >= _bullpen_cache.size():
		return
	_rotation_list.deselect_all()
	_pitch_form_opt.select(clampi(int(_bullpen_cache[idx].pitching_form), 0, 4))


func auto_optimize_all() -> void:
	if _league == null:
		return
	_previous = _snapshot()
	LineupBuilder.ensure_custom_setup(_league, _league.user_team_id, true)
	refresh()
	var msg: String = "[라인업 편성] AI 최적 타순(1~9번) 및 5선발 로테이션으로 자동 정렬했습니다."
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)


func move_lineup_slot(slot_idx: int, delta: int) -> bool:
	if _league == null:
		return false
	var tid: String = _league.user_team_id
	LineupBuilder.ensure_custom_setup(_league, tid)
	var ids: Array = _league.custom_lineup_ids[tid] as Array
	var poses: Array = _league.custom_lineup_positions[tid] as Array
	var target: int = slot_idx + delta
	if slot_idx < 0 or slot_idx >= ids.size() or target < 0 or target >= ids.size():
		return false
	_previous = _snapshot()
	var tmp_id: Variant = ids[slot_idx]
	ids[slot_idx] = ids[target]
	ids[target] = tmp_id
	if slot_idx < poses.size() and target < poses.size():
		var tmp_p: Variant = poses[slot_idx]
		poses[slot_idx] = poses[target]
		poses[target] = tmp_p
	refresh()
	if target < _lineup_list.item_count:
		_lineup_list.select(target)
	var msg: String = "[타순 변경] %d번 ↔ %d번 타순 교체 완료." % [slot_idx + 1, target + 1]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)
	return true


func set_lineup_position(slot_idx: int, new_pos: String) -> bool:
	if _league == null:
		return false
	var tid: String = _league.user_team_id
	LineupBuilder.ensure_custom_setup(_league, tid)
	var poses: Array = _league.custom_lineup_positions[tid] as Array
	if slot_idx < 0 or slot_idx >= poses.size():
		return false
	_previous = _snapshot()
	var old_pos: String = String(poses[slot_idx])
	# 기존에 해당 포지션을 맡던 다른 타순이 있으면 서로 스왑
	for i: int in range(poses.size()):
		if i != slot_idx and String(poses[i]) == new_pos:
			poses[i] = old_pos
			break
	poses[slot_idx] = new_pos
	refresh()
	if slot_idx < _lineup_list.item_count:
		_lineup_list.select(slot_idx)
	var msg: String = "[수비 포지션] %d번 타자 수비 포지션을 %s(으)로 변경했습니다." % [slot_idx + 1, new_pos]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)
	return true


func swap_lineup_with_bench(lineup_idx: int, bench_idx: int) -> bool:
	if _league == null or lineup_idx < 0 or lineup_idx >= _lineup_cache.size() or bench_idx < 0 or bench_idx >= _bench_cache.size():
		return false
	var tid: String = _league.user_team_id
	var ids: Array = _league.custom_lineup_ids[tid] as Array
	var out_p: PlayerData = _lineup_cache[lineup_idx]
	var in_p: PlayerData = _bench_cache[bench_idx]
	_previous = _snapshot()
	ids[lineup_idx] = in_p.player_id
	refresh()
	var msg: String = "[선발 교체] %d번 타순: %s → %s 투입!" % [lineup_idx + 1, out_p.display_name, in_p.display_name]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)
	return true


func move_rotation_slot(rot_idx: int, delta: int) -> bool:
	if _league == null:
		return false
	var tid: String = _league.user_team_id
	LineupBuilder.ensure_custom_setup(_league, tid)
	var rids: Array = _league.custom_rotation_ids[tid] as Array
	var target: int = rot_idx + delta
	if rot_idx < 0 or rot_idx >= _rotation_cache.size() or target < 0 or target >= _rotation_cache.size():
		return false
	_previous = _snapshot()
	var src := rids.find(_rotation_cache[rot_idx].player_id)
	var dst := rids.find(_rotation_cache[target].player_id)
	if src<0 or dst<0: return false
	var tmp: Variant = rids[src]
	rids[src] = rids[dst]
	rids[dst] = tmp
	refresh()
	if target < _rotation_list.item_count:
		_rotation_list.select(target)
	var msg: String = "[선발 로테이션] %d선발 ↔ %d선발 순서 변경 완료." % [rot_idx + 1, target + 1]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)
	return true


func swap_starter_with_bullpen(rot_idx: int, bp_idx: int) -> bool:
	if _league == null or rot_idx < 0 or rot_idx >= _rotation_cache.size() or bp_idx < 0 or bp_idx >= _bullpen_cache.size():
		return false
	var tid: String = _league.user_team_id
	var rids: Array = _league.custom_rotation_ids[tid] as Array
	var old_sp: PlayerData = _rotation_cache[rot_idx]
	var new_sp: PlayerData = _bullpen_cache[bp_idx]
	var src := rids.find(old_sp.player_id)
	if src<0 or new_sp.is_injured(): return false
	_previous = _snapshot()
	old_sp.pitcher_role = PlayerData.PitcherRole.LONG
	new_sp.pitcher_role = PlayerData.PitcherRole.STARTER
	rids[src] = new_sp.player_id
	refresh()
	var msg: String = "[로테이션 교체] %d선발: %s(불펜 전환) → %s(선발 승격)" % [rot_idx + 1, old_sp.display_name, new_sp.display_name]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)
	return true


func set_bullpen_role(bp_idx: int, new_role: PlayerData.PitcherRole) -> bool:
	if bp_idx < 0 or bp_idx >= _bullpen_cache.size():
		return false
	var p: PlayerData = _bullpen_cache[bp_idx]
	_previous = _snapshot()
	p.pitcher_role = new_role
	refresh()
	var msg: String = "[불펜 보직] %s 투수의 보직을 %s(으)로 지정했습니다." % [p.display_name, p.role_label()]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)
	return true


func _on_move_lineup(delta: int) -> void:
	var sel: PackedInt32Array = _lineup_list.get_selected_items()
	if not sel.is_empty():
		move_lineup_slot(sel[0], delta)


func _on_apply_position() -> void:
	var sel: PackedInt32Array = _lineup_list.get_selected_items()
	if sel.is_empty():
		return
	set_lineup_position(sel[0], _pos_opt.get_item_text(_pos_opt.selected))


func _on_swap_bench_pressed() -> void:
	var lu_sel: PackedInt32Array = _lineup_list.get_selected_items()
	var bn_sel: PackedInt32Array = _bench_list.get_selected_items()
	if lu_sel.is_empty() or bn_sel.is_empty():
		_feedback_lbl.text = "선발 타순에서 1명, 하단 1군 벤치에서 1명을 각각 선택한 뒤 교체 버튼을 누르세요."
		return
	swap_lineup_with_bench(lu_sel[0], bn_sel[0])


func _on_apply_batter_form() -> void:
	var sel: PackedInt32Array = _lineup_list.get_selected_items()
	var target_p: PlayerData = null
	if not sel.is_empty() and sel[0] < _lineup_cache.size():
		target_p = _lineup_cache[sel[0]]
	else:
		var bn_sel: PackedInt32Array = _bench_list.get_selected_items()
		if not bn_sel.is_empty() and bn_sel[0] < _bench_cache.size():
			target_p = _bench_cache[bn_sel[0]]
	if target_p == null:
		return
	target_p.batting_form = clampi(_bat_form_opt.selected, 0, 4) as PlayerData.BattingForm
	refresh()
	var msg: String = "[타격폼 변경] %s 선수의 타격폼을 '%s'(으)로 설정했습니다." % [target_p.display_name, target_p.batting_form_name()]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)


func _on_move_rotation(delta: int) -> void:
	var sel: PackedInt32Array = _rotation_list.get_selected_items()
	if not sel.is_empty():
		move_rotation_slot(sel[0], delta)


func _on_swap_starter_bullpen() -> void:
	var r_sel: PackedInt32Array = _rotation_list.get_selected_items()
	var b_sel: PackedInt32Array = _bullpen_list.get_selected_items()
	if r_sel.is_empty() or b_sel.is_empty():
		_feedback_lbl.text = "선발 로테이션에서 1명, 하단 불펜 투수에서 1명을 각각 선택한 뒤 교체를 누르세요."
		return
	swap_starter_with_bullpen(r_sel[0], b_sel[0])


func _on_apply_pitcher_form() -> void:
	var target_p: PlayerData = null
	var r_sel: PackedInt32Array = _rotation_list.get_selected_items()
	var b_sel: PackedInt32Array = _bullpen_list.get_selected_items()
	if not r_sel.is_empty() and r_sel[0] < _rotation_cache.size():
		target_p = _rotation_cache[r_sel[0]]
	elif not b_sel.is_empty() and b_sel[0] < _bullpen_cache.size():
		target_p = _bullpen_cache[b_sel[0]]
	if target_p == null:
		return
	target_p.pitching_form = clampi(_pitch_form_opt.selected, 0, 4) as PlayerData.PitchingForm
	refresh()
	var msg: String = "[투구폼 변경] %s 투수의 투구폼을 '%s'(으)로 설정했습니다." % [target_p.display_name, target_p.pitching_form_name()]
	_feedback_lbl.text = msg
	lineup_changed.emit(msg)


func _on_assign_bullpen_role(new_role: PlayerData.PitcherRole) -> void:
	var b_sel: PackedInt32Array = _bullpen_list.get_selected_items()
	if b_sel.is_empty():
		_feedback_lbl.text = "하단 불펜 투수 목록에서 보직을 변경할 투수를 먼저 선택하세요."
		return
	set_bullpen_role(b_sel[0], new_role)

var _previous: Dictionary = {}
var _slots := OptionButton.new()

func _snapshot() -> Dictionary:
	var tid := _league.user_team_id
	var roles := {}
	for p in _league.get_team_players(tid,PlayerData.RosterStatus.FIRST_TEAM):
		if p.is_pitcher(): roles[p.player_id] = int(p.pitcher_role)
	return {"ids":_league.custom_lineup_ids[tid].duplicate(),"positions":_league.custom_lineup_positions[tid].duplicate(),"rotation":_league.custom_rotation_ids[tid].duplicate(),"roles":roles,"index":int(_league.rotation_index.get(tid,0)),"day":_league.current_day,"year":_league.season_year}

func _use_plan(plan: Dictionary, undo := false) -> void:
	var tid := _league.user_team_id
	if plan.is_empty() or (undo and (plan.day != _league.current_day or plan.year != _league.season_year)):
		_feedback_lbl.text = "복원할 편성이 없어요."
		return
	var available := _league.get_team_players(tid,PlayerData.RosterStatus.FIRST_TEAM)
	for id in plan.ids + plan.rotation:
		var p := _league.get_player(id)
		if p == null or p not in available or p.is_injured():
			_feedback_lbl.text = "부상 또는 1군 제외 선수가 있어 적용할 수 없어요."
			return
	_previous = {} if undo else _snapshot()
	_league.custom_lineup_ids[tid] = plan.ids.duplicate()
	_league.custom_lineup_positions[tid] = plan.positions.duplicate()
	_league.custom_rotation_ids[tid] = plan.rotation.duplicate()
	if undo: _league.rotation_index[tid] = plan.index
	for p in available:
		if plan.roles.has(p.player_id): p.pitcher_role = int(plan.roles[p.player_id]) as PlayerData.PitcherRole
	_changed("편성을 복원했습니다." if undo else "저장한 편성을 적용했습니다.")

func _changed(msg: String) -> void:
	_feedback_lbl.text = msg
	refresh()
	lineup_changed.emit(msg)

func _preset(save: bool) -> void:
	var key := _slots.get_item_text(_slots.selected)
	if save:
		_league.gm_plans[key] = _snapshot()
		_changed(key+" 편성 저장 완료")
	else:
		_use_plan(_league.gm_plans.get(key,{}))

func _drag(pos: Vector2, list: ItemList) -> Variant:
	var i := list.get_item_at_position(pos,true)
	if i<0 or pos.x>72: return null
	var card := Label.new()
	card.text = list.get_item_text(i).left(21)
	card.add_theme_font_size_override("font_size",23)
	card.add_theme_stylebox_override("normal",UiThemeHelper.panel_box())
	list.set_drag_preview(card)
	return [list,i]

func _can_drop(pos: Vector2, data: Variant, dest: ItemList) -> bool:
	if not data is Array or data.size()!=2 or dest.get_item_at_position(pos,true)<0: return false
	return (dest==_lineup_list and data[0] in [_bench_list,_lineup_list]) or (dest==_rotation_list and data[0] in [_bullpen_list,_rotation_list])

func _drop(pos: Vector2, data: Variant, dest: ItemList) -> void:
	if not _can_drop(pos,data,dest): return
	var i := dest.get_item_at_position(pos,true)
	var from := int(data[1])
	if data[0]==_bench_list: swap_lineup_with_bench(i,from)
	elif data[0]==_bullpen_list: swap_starter_with_bullpen(i,from)
	elif dest==_lineup_list: move_lineup_slot(from,i-from)
	else: move_rotation_slot(from,i-from)
	UiThemeHelper.pulse()

func _rotation_menu() -> void:
	var tid := _league.user_team_id
	var ids: Array = _league.custom_rotation_ids[tid]
	if ids.is_empty(): return
	var dlg := AcceptDialog.new()
	dlg.title = "선발 일정  ·  피로와 부상에 따라 변경 가능"
	dlg.ok_button_text = "닫기"
	add_child(dlg)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible: dlg.queue_free())
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",8)
	dlg.add_child(col)
	var idx := int(_league.rotation_index.get(tid,0)) % ids.size()
	var count := 0
	for game in _league.schedule:
		if game.played or game.day<_league.current_day or tid not in [game.home,game.away] or game.get("cancelled_by_strike",false): continue
		var p := _league.get_player(ids[(idx+count)%ids.size()])
		if not p: break
		var line := Label.new()
		line.add_theme_font_size_override("font_size",22)
		line.text = "%s    %s    피로 %d%%   %s" % [KboCalendar.format_date(_league.season_year,game.day),p.display_name,p.fatigue,"대체 검토" if p.fatigue>30 or p.is_injured() else ""]
		col.add_child(line)
		count += 1
		if count>=ids.size(): break
	var row := HBoxContainer.new()
	col.add_child(row)
	var fit := _bullpen_cache.filter(func(p: PlayerData)->bool: return not p.is_injured())
	for n in [4,5,6]:
		var btn := UiThemeHelper.make_button("%d인"%n,UiThemeHelper.COBALT,Vector2(110,60))
		btn.disabled = n==ids.size() or n>ids.size()+fit.size()
		btn.pressed.connect(func() -> void:
			_previous = _snapshot()
			var candidates := fit.duplicate()
			candidates.sort_custom(func(x:PlayerData,y:PlayerData)->bool: return x.stamina>y.stamina)
			while ids.size()>n:
				var old := _league.get_player(ids.pop_back())
				if old: old.pitcher_role = PlayerData.PitcherRole.LONG
			while ids.size()<n:
				var add: PlayerData = candidates.pop_front()
				add.pitcher_role = PlayerData.PitcherRole.STARTER
				ids.append(add.player_id)
			_league.rotation_index[tid] = idx % n
			dlg.hide()
			_changed("%d인 로테이션 적용"%n))
		row.add_child(btn)
	var skip := UiThemeHelper.make_button("한 차례 건너뛰기",UiThemeHelper.B_CARD,Vector2(210,60))
	skip.pressed.connect(func() -> void:
		_previous = _snapshot()
		_league.rotation_index[tid] = (idx+1)%ids.size()
		dlg.hide()
		_changed("다음 선발 순번 변경"))
	row.add_child(skip)
	dlg.popup_centered_clamped(Vector2i(680,470),0.94)
