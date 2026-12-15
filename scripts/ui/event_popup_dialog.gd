class_name EventPopupDialog
extends AcceptDialog
## JSON 시나리오 선택지형 팝업 UI (FM / 로그라이크 스타일).
## GM 모드와 선수 커리어 모드 양쪽에서 공용으로 사용한다.

signal choice_resolved(event_id: String, result_summary: String)

var _event_data: Dictionary = {}
var _league: LeagueState = null
var _season_sim: SeasonSimulator = null
var _career_state: Variant = null

var _cat_label: Label = null
var _title_label: Label = null
var _desc_label: Label = null
var _choices_box: VBoxContainer = null
var _result_label: Label = null


func _ready() -> void:
	title = "돌발 상황"
	min_size = Vector2i(860, 520)
	get_ok_button().text = "확인"
	get_ok_button().custom_minimum_size = Vector2(160.0, 64.0)
	get_ok_button().visible = false
	_build_ui()


func _build_ui() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	add_child(vbox)

	_cat_label = Label.new()
	_cat_label.add_theme_color_override("font_color", Color(0.45, 0.90, 1.0, 1.0))
	_cat_label.add_theme_font_size_override("font_size", 16)
	vbox.add_child(_cat_label)

	_title_label = UiThemeHelper.make_section_title("시나리오 제목", Color(1.0, 0.88, 0.28, 1.0))
	_title_label.add_theme_font_size_override("font_size", 30)
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_title_label)

	_desc_label = Label.new()
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.custom_minimum_size = Vector2(800.0, 68.0)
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

	_cat_label.text = String(ev.get("category", "EVENT"))
	_title_label.text = String(ev.get("title", "돌발 사건"))
	_desc_label.text = String(ev.get("description", ""))
	_result_label.visible = false
	get_ok_button().visible = false

	for child: Node in _choices_box.get_children():
		child.queue_free()

	var choices: Array = ev.get("choices", []) as Array
	for item: Variant in choices:
		if not (item is Dictionary):
			continue
		var ch: Dictionary = item as Dictionary
		var btn_txt: String = "%s\n  └ %s" % [String(ch.get("label", "선택")), String(ch.get("hint", ""))]
		var btn: Button = UiThemeHelper.make_button(btn_txt, Color(0.16, 0.34, 0.58, 0.96), Vector2(800.0, 80.0))
		btn.add_theme_font_size_override("font_size", 19)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(func() -> void: _on_choice_picked(ch))
		_choices_box.add_child(btn)

	popup_centered()


func _on_choice_picked(ch: Dictionary) -> void:
	var summary: String = ScenarioEventEngine.apply_choice_effects(ch, _league, _season_sim, _career_state)
	for child: Node in _choices_box.get_children():
		if child is Button:
			(child as Button).disabled = true
	_result_label.text = "결과 · " + summary
	_result_label.visible = true
	get_ok_button().visible = true
	choice_resolved.emit(String(_event_data.get("id", "")), summary)
