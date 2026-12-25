extends Control
## 친구와 맞대결: 방 만들기 / 번호로 참가. 두 사람이 모이면 방장이 시작한다.

const MATCH_SCENE := "res://scenes/match3d/match_3d_scene.tscn"
const LOBBY_SCENE := "res://scenes/ui/main_lobby_scene.tscn"

var _title: Label
var _body: VBoxContainer
var _typed := ""
var _notice := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(self)
	add_child(UiThemeHelper.make_b_background())
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(margin)
	MobileSafeAreaHelper.apply_safe_margins(margin, 40.0, 40.0, 30.0, 30.0)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 22)
	margin.add_child(page)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	page.add_child(head)
	var back := UiThemeHelper.make_diamond("back", 76.0, UiThemeHelper.B_CREAM, "뒤로")
	back.pressed.connect(_back)
	head.add_child(back)
	_title = UiThemeHelper.make_b_label("", UiThemeHelper.FS_HEAD, UiThemeHelper.B_YELLOW, true)
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_title)
	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 18)
	page.add_child(_body)
	GameSession.end_duel()
	_show_home()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()


func _back() -> void:
	if GameSession.duel != null or _title.text == "번호로 참가":
		GameSession.end_duel()
		_show_home()
	else:
		get_tree().change_scene_to_file(LOBBY_SCENE)


func _clear(title: String) -> void:
	_title.text = title
	for c: Node in _body.get_children():
		_body.remove_child(c)
		c.queue_free()


func _line(text: String, size: int = 26, col: Color = UiThemeHelper.B_CREAM) -> Label:
	var l := UiThemeHelper.make_b_label(text, size, col, size >= 40)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(l)
	return l


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	_body.add_child(row)
	return row


func _button(parent: Node, text: String, col: Color, height: float, on_press: Callable) -> Button:
	var b := UiThemeHelper.make_b_button(text, col, UiThemeHelper.FS_HEAD if height > 120 else 28)
	b.custom_minimum_size.y = height
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


func _show_home() -> void:
	_clear("친구와 맞대결")
	_line("같은 와이파이에 있는 친구와 1:1로 붙어요.\n내 커리어 선수가 능력치와 모습 그대로 나옵니다.")
	var row := _row()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for item: Array in [["방 만들기", UiThemeHelper.B_YELLOW, _host], ["번호로 참가", UiThemeHelper.ICE, _show_keypad]]:
		_button(row, item[0], item[1], 220.0, item[2]).size_flags_vertical = Control.SIZE_EXPAND_FILL
	_line(_notice if _notice != "" else "내 휴대폰 핫스팟에 친구가 들어와도 됩니다", 24, UiThemeHelper.B_YELLOW if _notice != "" else UiThemeHelper.B_MUTED)
	_notice = ""


func _show_keypad() -> void:
	_clear("번호로 참가")
	_typed = ""
	var shown := _line("___", 60, UiThemeHelper.B_YELLOW)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	_body.add_child(grid)
	for key: String in ["1", "2", "3", "4", "5", "지우기", "6", "7", "8", "9", "0", "참가"]:
		_button(grid, key, UiThemeHelper.B_YELLOW if key == "참가" else (UiThemeHelper.ICE if key == "지우기" else UiThemeHelper.B_CARD), 110.0, func() -> void:
			if key == "참가":
				if int(_typed) in range(1, 255): _join(int(_typed))
				return
			_typed = "" if key == "지우기" else (_typed + key).left(3)
			shown.text = _typed if _typed != "" else "___").size_flags_vertical = Control.SIZE_EXPAND_FILL
	_line("방을 만든 친구의 화면에 나온 번호를 누르세요", 24, UiThemeHelper.B_MUTED)


func _open_link() -> DuelLink:
	var link := GameSession.open_duel()
	link.status_changed.connect(_refresh)
	link.started.connect(func() -> void: get_tree().change_scene_to_file(MATCH_SCENE))
	return link


func _host() -> void:
	var room := DuelLink.room_number()
	if room == 0:
		_notice = "와이파이나 핫스팟을 먼저 켜 주세요"
		_show_home()
	elif _open_link().host():
		_refresh()


func _join(room: int) -> void:
	var link := _open_link()
	link.join(room)
	if not link.closed:
		_refresh()


func _refresh() -> void:
	var link: DuelLink = GameSession.duel
	if link == null:
		return
	if link.closed:
		_notice = link.error_text
		GameSession.end_duel()
		_show_home()
		return
	if link.theirs.is_empty():
		_clear("친구를 기다리는 중" if link.is_host else "방을 찾는 중")
		if link.is_host:
			_line("방 번호", 28)
			_line(str(DuelLink.room_number()), 120, UiThemeHelper.B_YELLOW)
			_line("친구에게 이 번호를 알려 주세요.\n친구는 메인 화면 → 친구 대결 → 번호로 참가를 누르면 됩니다.")
		else:
			_line("잠시만 기다려 주세요…", 40)
		return
	_clear("맞대결 준비")
	var row := _row()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: Array in [["나", link.mine], ["친구", link.theirs]]:
		row.add_child(_player_card(side[0], side[1], link.even))
	if not link.is_host:
		_line("방장이 시작하기를 기다리는 중" , 28, UiThemeHelper.B_YELLOW)
		return
	var options := _row()
	for n: int in [1, 3, 5]:
		_button(options, "%d이닝" % n, UiThemeHelper.ICE if link.innings == n else UiThemeHelper.B_CARD, 76.0, func() -> void:
			link.innings = n
			_refresh.call_deferred())
	_button(options, "능력치 똑같이  %s" % ("켜짐" if link.even else "꺼짐"), UiThemeHelper.ICE if link.even else UiThemeHelper.B_CARD, 76.0, func() -> void:
		link.even = not link.even
		_refresh.call_deferred())
	_button(_body, "경기 시작", UiThemeHelper.B_YELLOW, 92.0, link.start)


func _player_card(who: String, card: Dictionary, even: bool) -> Control:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_stylebox_override("panel", UiThemeHelper.b_box(UiThemeHelper.B_CARD, 18, 4))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	box.add_child(v)
	v.add_child(UiThemeHelper.make_b_label(who, 26, UiThemeHelper.B_YELLOW, true))
	for pitcher: bool in [true, false]:
		var p := DuelLink.unpack(card, pitcher, even)
		v.add_child(UiThemeHelper.make_b_label("%s   #%d %s   OVR %d%s" % ["투수" if pitcher else "타자", p.jersey_number(), p.display_name, roundi(p.overall()), "   " + p.match_style if p.match_style != "" else ""], 28))
	return box
