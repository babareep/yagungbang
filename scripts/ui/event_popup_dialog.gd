class_name EventPopupDialog
extends AcceptDialog
## JSON 시나리오 선택지형 팝업 UI (FM / 로그라이크 스타일).
## GM 모드와 선수 커리어 모드 양쪽에서 공용으로 사용한다.

signal choice_resolved(event_id: String, result_summary: String)

var _event_data: Dictionary = {}
var _league: LeagueState = null
var _season_sim: SeasonSimulator = null
var _career_state: Variant = null

var _body := VBoxContainer.new()
var _title_label: Label = null
var _desc_label: Label = null
var _choices_box: VBoxContainer = null
var _result_label: Label = null


func _ready() -> void:
	title = "돌발 상황"
	get_ok_button().hide()
	exclusive = true
	_build_ui()


func _build_ui() -> void:
	var vbox := _body
	vbox.minimum_size_changed.connect(_fit_content, CONNECT_DEFERRED)
	get_parent().get_viewport().size_changed.connect(_fit_content, CONNECT_DEFERRED)
	vbox.add_theme_constant_override("separation", 14)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var layout := VBoxContainer.new()
	add_child(layout)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(scroll)
	var close := UiThemeHelper.make_big_button("닫기", Color("275187"), Vector2(240, 72), 24)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(hide)
	layout.add_child(close)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	_title_label = UiThemeHelper.make_section_title("시나리오 제목", UiThemeHelper.ICE)
	_title_label.add_theme_font_size_override("font_size", 30)
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var heading := HBoxContainer.new()
	vbox.add_child(heading)
	UiThemeHelper.montage(vbox,2,0.20)
	heading.add_child(UiIcons.make_rect("megaphone",36,UiThemeHelper.ICE))
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_title_label)

	_desc_label = Label.new()
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.custom_minimum_size = Vector2.ZERO
	_desc_label.add_theme_font_size_override("font_size", 20)
	vbox.add_child(_desc_label)

	_choices_box = VBoxContainer.new()
	_choices_box.add_theme_constant_override("separation", 12)
	vbox.add_child(_choices_box)

	_result_label = Label.new()
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_label.add_theme_color_override("font_color", Color(0.45, 0.98, 0.65, 1.0))
	_result_label.add_theme_font_size_override("font_size", 20)
	_result_label.visible = false
	vbox.add_child(_result_label)


func present_event(ev: Dictionary, league: LeagueState, season_sim: SeasonSimulator, career_state: Variant = null) -> void:
	if ev.is_empty():
		return
	_event_data = ev
	_league = league
	_season_sim = season_sim
	_career_state = career_state

	_title_label.text = String(ev.get("title", "돌발 사건"))
	_desc_label.text = String(ev.get("description", ""))
	_result_label.visible = false
	title = "돌발 상황"
	_choices_box.show()
	_desc_label.show()

	for child: Node in _choices_box.get_children():
		child.queue_free()

	var choices: Array = ev.get("choices", []) as Array
	for item: Variant in choices:
		if not (item is Dictionary):
			continue
		var ch: Dictionary = item as Dictionary
		if _career_state is CareerState:
			ch = ScenarioEventEngine.career_choice(ch, _career_state)
		var hint := String(ch.get("hint",""))
		var btn_txt := String(ch.get("label","선택")) + ("\n" + hint if hint else "")
		var btn := Button.new()
		btn.text = btn_txt
		btn.custom_minimum_size.y = 84
		for style: String in ["normal", "hover", "pressed", "focus"]:
			btn.add_theme_stylebox_override(style, UiThemeHelper.panel_box(UiThemeHelper.PAPER if style == "normal" else UiThemeHelper.ICE))
		var tint := UiThemeHelper.B_INK
		if "+" in hint and not "-" in hint: tint = Color("075E56")
		if "-" in hint and not "+" in hint: tint = Color("903443")
		for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
			btn.add_theme_color_override(key,tint)
		btn.add_theme_font_size_override("font_size", 22)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(func() -> void: _on_choice_picked(ch))
		_choices_box.add_child(btn)

	var bounds := Vector2i(get_parent().get_viewport().get_visible_rect().size)
	popup_centered(Vector2i(890, 380).min(bounds - Vector2i(48, 96)))
	_fit_content.call_deferred()


func _fit_content() -> void:
	if not visible:
		return
	var bounds := Vector2i(get_parent().get_viewport().get_visible_rect().size)
	size = Vector2i(890, ceili(_body.get_combined_minimum_size().y) + 134).min(bounds - Vector2i(48, 96))
	position = (bounds - size) / 2


func _on_choice_picked(ch: Dictionary) -> void:
	var summary: String = ScenarioEventEngine.apply_choice_effects(ch, _league, _season_sim, _career_state)
	for child: Node in _choices_box.get_children():
		if child is Button:
			(child as Button).disabled = true
	_result_label.text = "결과 · " + summary
	_result_label.visible = true
	UiThemeHelper.reveal(_result_label)
	_choices_box.hide()
	_desc_label.hide()
	_fit_content.call_deferred()
	choice_resolved.emit(String(_event_data.get("id", "")), summary)
