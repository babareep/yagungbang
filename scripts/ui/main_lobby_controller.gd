class_name MainLobbyController
extends Control
## 메인 화면 (B안 · 빵! 터지는 야구).
## 왼쪽: 가장 최근 자동 저장을 바로 여는 "최근 플레이" 카드. 오른쪽: 감독 모드 · 커리어 모드 타일.
## 감독 모드 구단은 타일을 누른 뒤 뜨는 구단 선택 화면에서 고른다.

const COL_GM: Color = UiThemeHelper.ICE
const COL_CAREER: Color = UiThemeHelper.PAPER
const COL_INK: Color = UiThemeHelper.B_INK

var _team_defs: Array[Dictionary] = []
var _selected_team_id: String = "SEO"
var _save_dialog: SaveLoadDialog = null
var _resume_mode: String = ""
var _latest_mode: String = "" # 가장 최근 자동 저장: "gm" | "career" | ""
var _team_picker: Control = null
var _settings_overlay: Control = null
var _setting_toggles: Dictionary = {} # key -> Button
var _team_buttons: Dictionary = {} # team_id -> Button
var _root_margin: MarginContainer = null
var _body_scroll: ScrollContainer = null
var _body_root: VBoxContainer = null
var _body_row_top: HBoxContainer = null
var _body_row_bottom: HBoxContainer = null
var _continue_card: Control = null
var _gm_tile: Control = null
var _career_tile: Control = null
var _team_grid: GridContainer = null
var _team_margin: MarginContainer = null
var _name_box: VBoxContainer = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(self)
	_team_defs = RosterGenerator.get_team_defs()
	_build_ui()
	_build_team_picker()
	_build_settings_overlay()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			if _settings_overlay != null and _settings_overlay.visible:
				_settings_overlay.visible = false
				get_viewport().set_input_as_handled()
			elif _team_picker != null and _team_picker.visible:
				_team_picker.visible = false
				get_viewport().set_input_as_handled()


# =====================================================================
# 화면 만들기
# =====================================================================

func _build_ui() -> void:
	add_child(UiThemeHelper.make_b_background())

	_root_margin = MarginContainer.new()
	_root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_margin.add_theme_constant_override("margin_left", 40)
	_root_margin.add_theme_constant_override("margin_right", 40)
	_root_margin.add_theme_constant_override("margin_top", 36)
	_root_margin.add_theme_constant_override("margin_bottom", 40)
	add_child(_root_margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 24)
	_root_margin.add_child(vbox)

	vbox.add_child(_build_header())

	_body_scroll = ScrollContainer.new()
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_body_scroll)

	_body_root = VBoxContainer.new()
	_body_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_root.add_theme_constant_override("separation", 20)
	_body_scroll.add_child(_body_root)

	_body_row_top = HBoxContainer.new()
	_body_row_top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_row_top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_row_top.add_theme_constant_override("separation", 24)
	_body_root.add_child(_body_row_top)

	_body_row_bottom = HBoxContainer.new()
	_body_row_bottom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_row_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_row_bottom.add_theme_constant_override("separation", 20)
	_body_row_bottom.visible = false
	_body_root.add_child(_body_row_bottom)

	_continue_card = _build_continue_card()
	_gm_tile = _build_mode_tile("MODE 01", "감독 모드", "구단을 맡아 144경기와 가을야구까지 지휘해요",
		"contract", COL_GM, "새 시즌 시작", _open_mode.bind("gm"))
	_career_tile = _build_mode_tile("MODE 02", "커리어 모드", "신인 한 명을 키워 리그 최고의 선수로 만들어요",
		"person", COL_CAREER, "선수 만들기", _open_mode.bind("career"))
	_body_row_top.add_child(_continue_card)
	_body_row_top.add_child(_gm_tile)
	_body_row_top.add_child(_career_tile)

	_save_dialog = SaveLoadDialog.new()
	_save_dialog.slot_loaded.connect(_on_slot_loaded)
	add_child(_save_dialog)


## 위: 야구공 로고 + 영문 이름 + 메뉴 마름모 하나(불러오기, 설정, 버튼 크기)
func _build_header() -> Control:
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 18)

	var logo: YagungbangLogo = YagungbangLogo.new()
	logo.custom_minimum_size = Vector2(150.0, 150.0)
	header.add_child(logo)

	_name_box = VBoxContainer.new()
	_name_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_name_box.add_theme_color_override("font_outline_color",COL_INK)
	_name_box.add_theme_constant_override("separation", 4)
	_name_box.add_child(_label("YAGUNGBANG", UiThemeHelper.FS_TITLE, UiThemeHelper.B_CREAM, true))
	_name_box.add_child(_label("한 방에 빵! 터지는 프로야구", UiThemeHelper.FS_BODY, UiThemeHelper.B_MUTED))
	for line: Label in _name_box.get_children():
		line.add_theme_color_override("font_outline_color",COL_INK)
		line.add_theme_constant_override("outline_size",5)
	header.add_child(_name_box)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var duel_btn: Button = UiThemeHelper.make_b_button("친구 대결", UiThemeHelper.B_YELLOW, 26)
	duel_btn.custom_minimum_size = Vector2(190.0, 76.0)
	duel_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	duel_btn.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/ui/duel_lobby_scene.tscn"))
	header.add_child(duel_btn)
	var menu_btn: Button = UiThemeHelper.make_diamond("menu", 80.0, UiThemeHelper.ICE, "메뉴")
	menu_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	menu_btn.pressed.connect(_open_menu)
	header.add_child(menu_btn)
	return header


## 왼쪽: 가장 최근에 하던 게임 (감독/커리어 자동 저장 중 나중 것). 노란 카드.
func _build_continue_card() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(360.0, 0.0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb: StyleBoxFlat = UiThemeHelper.b_box(UiThemeHelper.PAPER, 10, 5)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 28
	card.add_theme_stylebox_override("panel", sb)
	UiThemeHelper.montage(card,3,0.24,8)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	card.add_child(v)

	v.add_child(UiThemeHelper.make_b_pill("최근 플레이", COL_INK, UiThemeHelper.B_YELLOW))

	var meta: Dictionary = _latest_autosave_meta()
	var has_save: bool = not _latest_mode.is_empty()

	var head_row: HBoxContainer = HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 16)
	v.add_child(head_row)

	var team_def: Dictionary = _team_def(String(meta.get("team_id", "")))
	var c1: Color = team_def.get("c1", UiThemeHelper.B_CARD) as Color
	var emblem_text: String = String(team_def.get("id", "—" if not has_save else "?"))
	head_row.add_child(_emblem(emblem_text, c1, COL_INK, 80.0))

	var name_box: VBoxContainer = VBoxContainer.new()
	name_box.alignment = BoxContainer.ALIGNMENT_CENTER
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_box.add_theme_constant_override("separation", 6)
	head_row.add_child(name_box)

	var info: VBoxContainer = VBoxContainer.new()
	info.add_theme_constant_override("separation", 6)
	v.add_child(info)

	if has_save:
		var headline: Label = _label(String(meta.get("headline", meta.get("title", ""))), UiThemeHelper.FS_HEAD, COL_INK, true)
		headline.clip_text = true
		name_box.add_child(headline)
		var is_gm: bool = _latest_mode == "gm"
		name_box.add_child(UiThemeHelper.make_b_pill("감독 모드" if is_gm else "커리어 모드", COL_GM if is_gm else COL_CAREER, COL_INK))
		# 예전 저장 파일은 line1/line2가 없어서 기존 요약 글을 대신 보여준다
		var line1: String = String(meta.get("line1", meta.get("subtitle", "")))
		var line2: String = String(meta.get("line2", ""))
		info.add_child(_wrap_label(line1, UiThemeHelper.FS_BODY, COL_INK))
		if not line2.is_empty():
			info.add_child(_wrap_label(line2, UiThemeHelper.FS_BODY, Color(COL_INK, 0.7)))
	else:
		name_box.add_child(_label("저장된 게임 없음", UiThemeHelper.FS_BIG, COL_INK, true))
		info.add_child(_wrap_label("오른쪽에서 모드를 골라 새로 시작해 보세요", UiThemeHelper.FS_BODY, Color(COL_INK, 0.7)))

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)

	var go_btn: Button = UiThemeHelper.make_b_button("▶ 이어하기", UiThemeHelper.COBALT, UiThemeHelper.FS_HEAD)
	go_btn.custom_minimum_size.y = 88.0 * UiThemeHelper.button_scale()
	go_btn.disabled = not has_save
	go_btn.pressed.connect(func() -> void:
		_resume_mode = _latest_mode
		_on_resume()
	)
	v.add_child(go_btn)
	return card


## 오른쪽 모드 타일: MODE 꼬리표, 아이콘, 큰 제목, 한 줄 설명, 아래 큰 버튼
func _build_mode_tile(tag: String, title: String, desc: String, icon_kind: String, accent: Color,
		btn_text: String, on_press: Callable) -> Control:
	var tile: PanelContainer = PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb: StyleBoxFlat = UiThemeHelper.b_box(UiThemeHelper.B_CARD, 24, 8)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 28
	tile.add_theme_stylebox_override("panel", sb)
	UiThemeHelper.montage(tile,1 if tag == "MODE 01" else 0,0.86,9)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 14)
	tile.add_child(inner)

	inner.add_child(UiThemeHelper.make_b_pill(tag, accent, COL_INK))
	var icon_name: String = icon_kind if UiIcons.PATHS.has(icon_kind) else "contract"
	inner.add_child(UiIcons.make_rect(icon_name, 64, accent))
	inner.get_child(-1).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var copy := PanelContainer.new()
	copy.add_theme_stylebox_override("panel",UiThemeHelper.panel_box(Color("102d53ea")))
	var words := VBoxContainer.new()
	copy.add_child(words)
	words.add_child(_label(title, UiThemeHelper.FS_HEAD, UiThemeHelper.B_CREAM, true))
	words.add_child(_wrap_label(desc, UiThemeHelper.FS_BODY, UiThemeHelper.B_MUTED))

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(spacer)
	inner.add_child(copy)

	var btn: Button = UiThemeHelper.make_b_button(btn_text, UiThemeHelper.ICE)
	btn.custom_minimum_size.y = 80.0 * UiThemeHelper.button_scale()
	btn.pressed.connect(on_press)
	inner.add_child(btn)
	return tile


## 감독 모드 새로 시작 전에 뜨는 구단 선택 화면 (로비 위에 덮는다)
func _build_team_picker() -> void:
	_team_picker = Control.new()
	_team_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_team_picker.visible = false
	add_child(_team_picker)

	var dim: ColorRect = ColorRect.new()
	dim.color = UiThemeHelper.B_NAVY
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_team_picker.add_child(dim)

	_team_margin = MarginContainer.new()
	_team_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		_team_margin.add_theme_constant_override(side, 40)
	_team_picker.add_child(_team_margin)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 24)
	_team_margin.add_child(v)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	v.add_child(head)
	var back_btn: Button = UiThemeHelper.make_diamond("back", 80.0, UiThemeHelper.B_CREAM, "뒤로")
	back_btn.pressed.connect(func() -> void: _team_picker.visible = false)
	head.add_child(back_btn)
	var title: Label = _label("맡을 구단을 고르세요", UiThemeHelper.FS_HEAD, UiThemeHelper.B_YELLOW, true)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(title)

	var grid_scroll: ScrollContainer = ScrollContainer.new()
	grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(grid_scroll)

	_team_grid = GridContainer.new()
	_team_grid.columns = 5
	_team_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_team_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_team_grid.add_theme_constant_override("h_separation", 16)
	_team_grid.add_theme_constant_override("v_separation", 16)
	grid_scroll.add_child(_team_grid)

	_team_buttons.clear()
	for def: Dictionary in _team_defs:
		var tid: String = String(def["id"])
		var c1: Color = def["c1"] as Color
		var name_text: String = String(def["name"]).replace(" ", "\n")
		var btn: Button = UiThemeHelper.make_b_button(name_text, c1)
		btn.custom_minimum_size.y = 128.0
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_select_team.bind(tid))
		_team_grid.add_child(btn)
		_team_buttons[tid] = btn

	var foot: HBoxContainer = HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(foot)
	var start_btn: Button = UiThemeHelper.make_b_button("이 구단으로 시작", COL_GM, UiThemeHelper.FS_HEAD)
	start_btn.custom_minimum_size = Vector2(420.0, 88.0)
	start_btn.pressed.connect(_on_start_gm_mode)
	foot.add_child(start_btn)

	_select_team(_selected_team_id)


func _select_team(team_id: String) -> void:
	_selected_team_id = team_id
	for tid: Variant in _team_buttons.keys():
		var btn: Button = _team_buttons[tid] as Button
		var def: Dictionary = _team_def(String(tid))
		var c1: Color = def.get("c1", UiThemeHelper.B_CARD) as Color
		var st_n: StyleBoxFlat = UiThemeHelper.b_box(c1)
		if String(tid) == team_id: # 고른 구단은 노란 굵은 테두리
			st_n.border_color = UiThemeHelper.B_YELLOW
			st_n.set_border_width_all(8)
			st_n.border_width_bottom = 14
		var st_h: StyleBoxFlat = st_n.duplicate() as StyleBoxFlat
		st_h.bg_color = c1.lightened(0.08)
		btn.add_theme_stylebox_override("normal", st_n)
		btn.add_theme_stylebox_override("hover", st_h)
		btn.add_theme_stylebox_override("pressed", st_n)


# =====================================================================
# 작은 화면 조각
# =====================================================================

func _label(text: String, font_px: int, col: Color, display: bool = false) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_px)
	lbl.add_theme_color_override("font_color", col)
	if display:
		lbl.add_theme_font_override("font", GameConfig.display_font)
	return lbl


func _wrap_label(text: String, font_px: int, col: Color) -> Label:
	var lbl: Label = _label(text, font_px, col)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl


## 구단 색 동그라미 (안쪽 1차색, 테두리 2차색)
func _emblem(text: String, c1: Color, c2: Color, px: float) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	pc.custom_minimum_size = Vector2(px, px)
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = c1
	sb.border_color = c2
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(int(px / 2.0))
	pc.add_theme_stylebox_override("panel", sb)
	var lbl: Label = _label(text, UiThemeHelper.FS_BIG, UiThemeHelper.B_CREAM, true)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pc.add_child(lbl)
	return pc


func _team_def(team_id: String) -> Dictionary:
	for def: Dictionary in _team_defs:
		if String(def["id"]) == team_id:
			return def
	return {}


## 감독/커리어 자동 저장 중 더 나중에 저장된 쪽의 요약. _latest_mode도 같이 정한다.
func _latest_autosave_meta() -> Dictionary:
	var gm_meta: Dictionary = GameSession.get_autosave_meta("gm")
	var career_meta: Dictionary = GameSession.get_autosave_meta("career")
	if gm_meta.is_empty() and career_meta.is_empty():
		_latest_mode = ""
		return {}
	if career_meta.is_empty():
		_latest_mode = "gm"
		return gm_meta
	if gm_meta.is_empty():
		_latest_mode = "career"
		return career_meta
	# 저장 시각은 "YYYY-MM-DD HH:MM:SS" 글자라 그대로 비교하면 된다
	if String(career_meta.get("saved_at_str", "")) > String(gm_meta.get("saved_at_str", "")):
		_latest_mode = "career"
		return career_meta
	_latest_mode = "gm"
	return gm_meta


# =====================================================================
# 동작
# =====================================================================

func _on_slot_loaded(mode: String) -> void:
	if mode == "CAREER":
		get_tree().change_scene_to_file("res://scenes/ui/career_dashboard_scene.tscn")
	else:
		get_tree().change_scene_to_file("res://scenes/ui/gm_dashboard_scene.tscn")


func _open_mode(mode: String) -> void:
	_resume_mode = mode
	if GameSession.has_autosave(mode):
		_ask_resume("자동 저장된 게임이 있어요.")
	else:
		_start_new(mode)


func _ask_resume(msg: String) -> void:
	add_child(UiThemeHelper.make_confirm("이어할까요?", msg, "이어하기", _on_resume, false, "새로 시작", func() -> void:
		GameSession.keep_previous_autosave(_resume_mode)
		_start_new(_resume_mode)
	))


func _on_resume() -> void:
	if _resume_mode.is_empty():
		return
	if not GameSession.load_autosave(_resume_mode):
		_ask_resume("저장 파일을 읽지 못했어요. 새로 시작하거나 다른 저장을 불러오세요.")
		return
	_on_slot_loaded("CAREER" if _resume_mode == "career" else "GM")


func _start_new(mode: String) -> void:
	if mode == "gm":
		_select_team(_selected_team_id)
		_team_picker.visible = true # 구단을 고른 뒤 "이 구단으로 시작"에서 시작한다
	else:
		_on_start_career_mode()


func _on_start_career_mode() -> void:
	GameSession.career_mgr = null
	GameSession.ensure_career_manager()
	get_tree().change_scene_to_file("res://scenes/ui/career_dashboard_scene.tscn")


func _on_start_gm_mode() -> void:
	var seed_val: int = int(Time.get_unix_time_from_system()) % 100000 + 2027
	GameSession.start_new_gm_session(seed_val, _selected_team_id)
	get_tree().change_scene_to_file("res://scenes/ui/gm_dashboard_scene.tscn")


## 메뉴 마름모: 불러오기와 설정을 한 창에. 버튼 크기를 바꾸면 화면을 다시 만든다.
func _open_menu() -> void:
	var size_before: int = GameConfig.button_size
	var sheet: Control = UiThemeHelper.make_menu_sheet([
		{"text": "불러오기", "icon": "save", "on": func() -> void: _save_dialog.open_for_context("LOBBY")},
		{"text": "설정", "icon": "settings", "color": UiThemeHelper.B_GREEN, "on": _open_settings},
	])
	sheet.tree_exited.connect(func() -> void:
		if GameConfig.button_size != size_before and is_inside_tree():
			get_tree().call_deferred("reload_current_scene")
	)
	add_child(sheet)


func _build_settings_overlay() -> void:
	_settings_overlay = Control.new()
	_settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.visible = false
	add_child(_settings_overlay)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(COL_INK, 0.65)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.add_child(center)

	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(560.0, 0.0)
	var card_sb: StyleBoxFlat = UiThemeHelper.b_box(UiThemeHelper.B_CARD, 24, 8)
	card_sb.content_margin_left = 28
	card_sb.content_margin_right = 28
	card_sb.content_margin_top = 20
	card_sb.content_margin_bottom = 28
	card.add_theme_stylebox_override("panel", card_sb)
	center.add_child(card)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	card.add_child(v)

	var head: HBoxContainer = HBoxContainer.new()
	v.add_child(head)
	var title: Label = _label("설정", UiThemeHelper.FS_TITLE, UiThemeHelper.B_YELLOW, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_x: Button = UiThemeHelper.make_diamond("close", 64.0, UiThemeHelper.B_CREAM, "닫기")
	close_x.pressed.connect(func() -> void: _settings_overlay.visible = false)
	head.add_child(close_x)

	var rows: Array = [
		["pitch_cam", "투구 카메라", "TV 중계(좌우 대칭) · MLB 일직선"],
		["sfx", "효과음 (SFX)", "경기·버튼 효과음을 켜거나 끕니다"],
		["shake", "화면 흔들림 연출", "타격·투구 임팩트 시 카메라 흔들림"],
		["hotkeys", "키보드 단축키 힌트", "키마 사용 시 버튼에 [1][2][3] 힌트 표시"],
		["touch_debug", "터치 디버그 표시", "화면 터치 위치와 드래그 선을 표시"],
	]
	_setting_toggles.clear()
	for item: Array in rows:
		var key: String = String(item[0])
		var row_panel: PanelContainer = PanelContainer.new()
		var row_sb: StyleBoxFlat = UiThemeHelper.b_box(UiThemeHelper.B_NAVY, 16, 0)
		row_sb.set_border_width_all(3)
		row_panel.add_theme_stylebox_override("panel", row_sb)
		v.add_child(row_panel)
		var h: HBoxContainer = HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row_panel.add_child(h)
		var txt_v: VBoxContainer = VBoxContainer.new()
		txt_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt_v.add_theme_constant_override("separation", 3)
		h.add_child(txt_v)
		txt_v.add_child(_label(String(item[1]), UiThemeHelper.FS_BODY, UiThemeHelper.B_CREAM, true))
		txt_v.add_child(_wrap_label(String(item[2]), 20, UiThemeHelper.B_MUTED))

		var toggle_btn: Button = UiThemeHelper.make_b_button("ON", COL_GM, UiThemeHelper.FS_BODY)
		toggle_btn.custom_minimum_size.x = 160.0 if key == "pitch_cam" else 120.0
		toggle_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		toggle_btn.pressed.connect(_on_setting_toggled.bind(key))
		h.add_child(toggle_btn)
		_setting_toggles[key] = toggle_btn

	_refresh_settings_ui()


func _open_settings() -> void:
	_refresh_settings_ui()
	_settings_overlay.visible = true


func _on_setting_toggled(key: String) -> void:
	match key:
		"pitch_cam":
			GameConfig.pitch_camera_style = (GameConfig.pitch_camera_style + 1) % GameConfig.PITCH_CAMERA_NAMES.size()
		"sfx":
			GameConfig.sfx_enabled = not GameConfig.sfx_enabled
		"shake":
			GameConfig.camera_shake_enabled = not GameConfig.camera_shake_enabled
		"hotkeys":
			GameConfig.show_hotkey_hints = not GameConfig.show_hotkey_hints
		"touch_debug":
			GameConfig.touch_debug_enabled = not GameConfig.touch_debug_enabled
	GameConfig.apply_user_settings()
	GameConfig.save_user_settings()
	_refresh_settings_ui()


func _refresh_settings_ui() -> void:
	var values: Dictionary = {
		"sfx": GameConfig.sfx_enabled,
		"shake": GameConfig.camera_shake_enabled,
		"hotkeys": GameConfig.show_hotkey_hints,
		"touch_debug": GameConfig.touch_debug_enabled,
	}
	for key: String in _setting_toggles.keys():
		var btn: Button = _setting_toggles[key] as Button
		var on: bool = bool(values.get(key, false))
		var bg: Color = COL_GM if on else UiThemeHelper.B_CARD
		if key == "pitch_cam":
			btn.text = GameConfig.PITCH_CAMERA_NAMES[clampi(GameConfig.pitch_camera_style, 0, GameConfig.PITCH_CAMERA_NAMES.size() - 1)]
			bg = COL_GM
		else:
			btn.text = "ON" if on else "OFF"
		for color_key in ["font_color","font_hover_color","font_pressed_color"]:
			btn.add_theme_color_override(color_key,COL_INK if bg == COL_GM else UiThemeHelper.PAPER)
		btn.add_theme_stylebox_override("normal", UiThemeHelper.b_box(bg))
		btn.add_theme_stylebox_override("hover", UiThemeHelper.b_box(bg.lightened(0.08)))
		btn.add_theme_stylebox_override("pressed", UiThemeHelper.b_box(bg, 18, 2))


func _apply_responsive_layout() -> void:
	if _root_margin == null or not is_inside_tree():
		return
	var vp: Vector2 = ResponsiveLayout.viewport_size(self)
	var portrait_or_narrow: bool = vp.x < 1020.0
	var pad_x: int = 20 if portrait_or_narrow else 40
	if vp.x > 1480.0:
		pad_x = int((vp.x - 1400.0) * 0.5)
	var pad_y: int = 20 if portrait_or_narrow else 36
	_root_margin.add_theme_constant_override("margin_left", pad_x)
	_root_margin.add_theme_constant_override("margin_right", pad_x)
	_root_margin.add_theme_constant_override("margin_top", pad_y)
	_root_margin.add_theme_constant_override("margin_bottom", pad_y)
	MobileSafeAreaHelper.apply_safe_margins(_root_margin, 0.0, 0.0, 0.0, 0.0)

	if _name_box != null:
		_name_box.visible = vp.x >= 780.0

	if _continue_card != null and _gm_tile != null and _career_tile != null:
		if portrait_or_narrow:
			if _continue_card.get_parent() != _body_row_top:
				_continue_card.reparent(_body_row_top)
			if _gm_tile.get_parent() != _body_row_bottom:
				_gm_tile.reparent(_body_row_bottom)
			if _career_tile.get_parent() != _body_row_bottom:
				_career_tile.reparent(_body_row_bottom)
			_body_row_bottom.visible = true
			_continue_card.custom_minimum_size = Vector2(0.0, 310.0)
			_gm_tile.custom_minimum_size = Vector2(0.0, 380.0)
			_career_tile.custom_minimum_size = Vector2(0.0, 380.0)
			_body_row_top.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			_body_row_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
		else:
			if _continue_card.get_parent() != _body_row_top:
				_continue_card.reparent(_body_row_top)
			if _gm_tile.get_parent() != _body_row_top:
				_gm_tile.reparent(_body_row_top)
			if _career_tile.get_parent() != _body_row_top:
				_career_tile.reparent(_body_row_top)
			_body_row_bottom.visible = false
			_continue_card.custom_minimum_size = Vector2(360.0, 0.0)
			_gm_tile.custom_minimum_size = Vector2.ZERO
			_career_tile.custom_minimum_size = Vector2.ZERO
			_body_row_top.size_flags_vertical = Control.SIZE_EXPAND_FILL

	if _team_grid != null:
		_team_grid.columns = 2 if portrait_or_narrow else 5
	if _team_margin != null:
		var tm: int = 20 if portrait_or_narrow else 40
		for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
			_team_margin.add_theme_constant_override(side, tm)
		MobileSafeAreaHelper.apply_safe_margins(_team_margin, 0.0, 0.0, 0.0, 0.0)
