class_name MainLobbyController
extends Control
## 메인 화면 (A안 · 중계 화면).
## 왼쪽: 가장 최근 자동 저장을 바로 여는 "최근 플레이" 카드. 오른쪽: 감독 모드 · 커리어 모드 타일.
## 감독 모드 구단은 타일을 누른 뒤 뜨는 구단 선택 화면에서 고른다.

const COL_GM: Color = Color(0.106, 0.478, 0.329, 1.0) # #1B7A54
const COL_GM_LIGHT: Color = Color(0.38, 0.94, 0.64, 1.0)
const COL_CAREER: Color = Color(0.706, 0.337, 0.110, 1.0) # #B4561C
const COL_CAREER_LIGHT: Color = Color(0.96, 0.63, 0.31, 1.0)
const COL_INK: Color = Color(0.04, 0.07, 0.13, 1.0) # 금색 위 남색 글자
const COL_TILE_BG: Color = Color(0.07, 0.12, 0.21, 0.96)

var _team_defs: Array[Dictionary] = []
var _selected_team_id: String = "SEO"
var _save_dialog: SaveLoadDialog = null
var _resume_dialog: ConfirmationDialog = null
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
	add_child(UiThemeHelper.make_gradient_background())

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
		"contract", COL_GM, COL_GM_LIGHT, "새 시즌 시작", "play", _open_mode.bind("gm"))
	_career_tile = _build_mode_tile("MODE 02", "커리어 모드", "신인 한 명을 키워 리그 최고의 선수로 만들어요",
		"person", COL_CAREER, COL_CAREER_LIGHT, "선수 만들기", "person", _open_mode.bind("career"))
	_body_row_top.add_child(_continue_card)
	_body_row_top.add_child(_gm_tile)
	_body_row_top.add_child(_career_tile)

	_save_dialog = SaveLoadDialog.new()
	_save_dialog.slot_loaded.connect(_on_slot_loaded)
	add_child(_save_dialog)

	_resume_dialog = ConfirmationDialog.new()
	_resume_dialog.title = "이어할까요?"
	_resume_dialog.dialog_text = "자동 저장된 게임이 있어요."
	_resume_dialog.ok_button_text = "이어하기"
	_resume_dialog.cancel_button_text = "취소"
	_resume_dialog.min_size = Vector2i(560, 220)
	_resume_dialog.add_button("새로 시작", true, "new")
	for btn: Button in [_resume_dialog.get_ok_button(), _resume_dialog.get_cancel_button()]:
		btn.custom_minimum_size = Vector2(150.0, 64.0)
	_resume_dialog.confirmed.connect(_on_resume)
	_resume_dialog.custom_action.connect(func(_action: StringName) -> void:
		_resume_dialog.hide()
		GameSession.keep_previous_autosave(_resume_mode)
		_start_new(_resume_mode)
	)
	add_child(_resume_dialog)


## 위: 금색 사선 로고 판 + 영문 이름 + 저장 슬롯 버튼
func _build_header() -> Control:
	var header: HBoxContainer = HBoxContainer.new()
	header.custom_minimum_size = Vector2(0.0, 72.0)
	header.add_theme_constant_override("separation", 20)

	var logo_panel: PanelContainer = PanelContainer.new()
	logo_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var logo_sb: StyleBoxFlat = StyleBoxFlat.new()
	logo_sb.bg_color = UiThemeHelper.COL_GOLD
	logo_sb.skew = Vector2(0.3, 0.0)
	logo_sb.content_margin_left = 30
	logo_sb.content_margin_right = 34
	logo_sb.content_margin_top = 4
	logo_sb.content_margin_bottom = 4
	logo_panel.add_theme_stylebox_override("panel", logo_sb)
	logo_panel.add_child(_label("야궁빵", 52, COL_INK, true))
	header.add_child(logo_panel)

	_name_box = VBoxContainer.new()
	_name_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_name_box.add_theme_constant_override("separation", 4)
	_name_box.add_child(_label("YAGUNGBANG PRO BASEBALL", 18, UiThemeHelper.COL_TEXT_MAIN))
	_name_box.add_child(_label("2027 KBO EDITION", 16, UiThemeHelper.COL_TEXT_MUTED))
	header.add_child(_name_box)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var settings_btn: Button = UiThemeHelper.make_button("설정", Color(0.16, 0.22, 0.34, 0.96), Vector2(124.0, 64.0))
	settings_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	settings_btn.add_theme_font_size_override("font_size", 20)
	settings_btn.pressed.connect(_open_settings)
	header.add_child(settings_btn)

	var slot_btn: Button = UiThemeHelper.make_button("저장 슬롯", Color(0.16, 0.22, 0.34, 0.96), Vector2(164.0, 64.0))
	slot_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot_btn.add_theme_font_size_override("font_size", 20)
	slot_btn.pressed.connect(func() -> void: _save_dialog.open_for_context("LOBBY"))
	header.add_child(slot_btn)
	return header


## 왼쪽: 가장 최근에 하던 게임 (감독/커리어 자동 저장 중 나중 것)
func _build_continue_card() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(360.0, 0.0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb: StyleBoxFlat = UiThemeHelper.panel_box(COL_TILE_BG, UiThemeHelper.COL_GOLD, 16, 28, 24)
	sb.set_border_width_all(0)
	sb.border_width_top = 4
	sb.shadow_size = 12
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	card.add_theme_stylebox_override("panel", sb)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 20)
	card.add_child(v)

	var pill_row: HBoxContainer = HBoxContainer.new()
	pill_row.add_child(_pill("최근 플레이", Color(1.0, 0.87, 0.30, 0.14), UiThemeHelper.COL_GOLD, 18))
	v.add_child(pill_row)

	var meta: Dictionary = _latest_autosave_meta()
	var has_save: bool = not _latest_mode.is_empty()

	var head_row: HBoxContainer = HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 20)
	v.add_child(head_row)

	var team_def: Dictionary = _team_def(String(meta.get("team_id", "")))
	var c1: Color = team_def.get("c1", Color(0.16, 0.22, 0.34)) as Color
	var c2: Color = team_def.get("c2", UiThemeHelper.COL_TEXT_MUTED) as Color
	var emblem_text: String = String(team_def.get("id", "—" if not has_save else "?"))
	head_row.add_child(_emblem(emblem_text, c1, c2, 88.0))

	var name_box: VBoxContainer = VBoxContainer.new()
	name_box.alignment = BoxContainer.ALIGNMENT_CENTER
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_box.add_theme_constant_override("separation", 8)
	head_row.add_child(name_box)

	var info: VBoxContainer = VBoxContainer.new()
	info.add_theme_constant_override("separation", 8)
	v.add_child(info)

	if has_save:
		var headline: Label = _label(String(meta.get("headline", meta.get("title", ""))), 40, Color.WHITE, true)
		headline.clip_text = true
		name_box.add_child(headline)
		var is_gm: bool = _latest_mode == "gm"
		var mode_row: HBoxContainer = HBoxContainer.new()
		mode_row.add_child(_pill("감독 모드" if is_gm else "커리어 모드", COL_GM if is_gm else COL_CAREER, Color.WHITE, 16))
		name_box.add_child(mode_row)
		# 예전 저장 파일은 line1/line2가 없어서 기존 요약 글을 대신 보여준다
		var line1: String = String(meta.get("line1", meta.get("subtitle", "")))
		var line2: String = String(meta.get("line2", ""))
		info.add_child(_wrap_label(line1, 22, UiThemeHelper.COL_TEXT_MAIN))
		if not line2.is_empty():
			info.add_child(_wrap_label(line2, 22, UiThemeHelper.COL_TEXT_MUTED))
	else:
		name_box.add_child(_label("저장된 게임 없음", 32, Color.WHITE, true))
		info.add_child(_wrap_label("오른쪽에서 모드를 골라 새로 시작해 보세요", 22, UiThemeHelper.COL_TEXT_MUTED))

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)

	var go_btn: Button = UiThemeHelper.make_button("이어하기", UiThemeHelper.COL_GOLD, Vector2(0.0, 96.0))
	go_btn.add_theme_font_size_override("font_size", 34)
	UiIcons.style(go_btn, 28)
	go_btn.set_meta("icon_color", COL_INK)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		go_btn.add_theme_color_override(key, COL_INK)
	go_btn.disabled = not has_save
	go_btn.pressed.connect(func() -> void:
		_resume_mode = _latest_mode
		_on_resume()
	)
	v.add_child(go_btn)
	return card


## 오른쪽 모드 타일: 사선 MODE 탭, 동그란 아이콘, 큰 제목, 한 줄 설명, 아래 큰 버튼
func _build_mode_tile(tag: String, title: String, desc: String, icon_kind: String, accent: Color, accent_light: Color,
		btn_text: String, btn_icon: String, on_press: Callable) -> Control:
	var tile: PanelContainer = PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.clip_contents = true
	var sb: StyleBoxFlat = UiThemeHelper.panel_box(COL_TILE_BG, UiThemeHelper.COL_BORDER_SOFT, 16, 0, 0)
	tile.add_theme_stylebox_override("panel", sb)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	tile.add_child(v)

	var tab: PanelContainer = PanelContainer.new()
	tab.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var tab_sb: StyleBoxFlat = StyleBoxFlat.new()
	tab_sb.bg_color = accent
	tab_sb.skew = Vector2(0.35, 0.0)
	tab_sb.content_margin_left = 30
	tab_sb.content_margin_right = 34
	tab_sb.content_margin_top = 6
	tab_sb.content_margin_bottom = 6
	tab.add_theme_stylebox_override("panel", tab_sb)
	tab.add_child(_label(tag, 18, Color.WHITE))
	v.add_child(tab)

	var pad: MarginContainer = MarginContainer.new()
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_bottom"]:
		pad.add_theme_constant_override(side, 28)
	pad.add_theme_constant_override("margin_top", 24)
	v.add_child(pad)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 16)
	pad.add_child(inner)

	var icon_row: HBoxContainer = HBoxContainer.new()
	icon_row.add_child(_icon_circle(icon_kind, accent_light, 96.0))
	inner.add_child(icon_row)
	inner.add_child(_label(title, 44, Color.WHITE, true))
	inner.add_child(_wrap_label(desc, 20, UiThemeHelper.COL_TEXT_MUTED))

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(spacer)

	var btn: Button = UiThemeHelper.make_button(btn_text, accent, Vector2(0.0, 80.0))
	UiIcons.set_text(btn, btn_text, btn_icon)
	UiIcons.style(btn, 22)
	btn.add_theme_font_size_override("font_size", 28)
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
	dim.color = Color(0.02, 0.04, 0.08, 0.96)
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
	var back_btn: Button = UiThemeHelper.make_button("뒤로", Color(0.16, 0.22, 0.34, 0.96), Vector2(150.0, 72.0))
	back_btn.add_theme_font_size_override("font_size", 22)
	back_btn.pressed.connect(func() -> void: _team_picker.visible = false)
	head.add_child(back_btn)
	var title: Label = _label("맡을 구단을 고르세요", 36, UiThemeHelper.COL_GOLD, true)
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
		var btn: Button = UiThemeHelper.make_button(name_text, c1, Vector2(0.0, 128.0))
		UiIcons.reserve(btn, 0) # 구단 버튼은 아이콘 없이 이름만
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 28)
		var ink: Color = COL_INK if c1.get_luminance() > 0.45 else Color.WHITE
		for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			btn.add_theme_color_override(key, ink)
		btn.pressed.connect(_select_team.bind(tid))
		_team_grid.add_child(btn)
		_team_buttons[tid] = btn

	var foot: HBoxContainer = HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(foot)
	var start_btn: Button = UiThemeHelper.make_button("이 구단으로 시작", COL_GM, Vector2(420.0, 88.0))
	UiIcons.style(start_btn, 24)
	start_btn.add_theme_font_size_override("font_size", 30)
	start_btn.pressed.connect(_on_start_gm_mode)
	foot.add_child(start_btn)

	_select_team(_selected_team_id)


func _select_team(team_id: String) -> void:
	_selected_team_id = team_id
	for tid: Variant in _team_buttons.keys():
		var btn: Button = _team_buttons[tid] as Button
		var def: Dictionary = _team_def(String(tid))
		var c1: Color = def.get("c1", Color(0.16, 0.22, 0.34)) as Color
		var picked: bool = String(tid) == team_id
		var border: Color = UiThemeHelper.COL_GOLD if picked else Color(1.0, 1.0, 1.0, 0.18)
		var st_n: StyleBoxFlat = UiThemeHelper.panel_box(c1, border, 14, 12, 7)
		st_n.set_border_width_all(6 if picked else 1)
		var st_h: StyleBoxFlat = st_n.duplicate() as StyleBoxFlat
		st_h.bg_color = c1.lightened(0.10)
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


func _pill(text: String, bg: Color, fg: Color, font_px: int) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(99)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	pc.add_theme_stylebox_override("panel", sb)
	pc.add_child(_label(text, font_px, fg))
	return pc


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
	var lbl: Label = _label(text, 28, Color.WHITE, true)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pc.add_child(lbl)
	return pc


## 모드 타일 위 동그란 아이콘
func _icon_circle(kind: String, col: Color, px: float) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	pc.custom_minimum_size = Vector2(px, px)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(col.r, col.g, col.b, 0.12)
	sb.border_color = Color(col.r, col.g, col.b, 0.55)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(int(px / 2.0))
	pc.add_theme_stylebox_override("panel", sb)
	var center: CenterContainer = CenterContainer.new()
	pc.add_child(center)
	var icon_name: String = kind if UiIcons.PATHS.has(kind) else "contract"
	center.add_child(UiIcons.make_rect(icon_name, int(px / 2.0), col))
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
		_resume_dialog.popup_centered()
	else:
		_start_new(mode)


func _on_resume() -> void:
	if _resume_mode.is_empty():
		return
	if not GameSession.load_autosave(_resume_mode):
		_resume_dialog.dialog_text = "저장 파일을 읽지 못했어요. 새로 시작하거나 다른 저장을 불러오세요."
		_resume_dialog.popup_centered()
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


func _build_settings_overlay() -> void:
	_settings_overlay = Control.new()
	_settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.visible = false
	add_child(_settings_overlay)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.84)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.add_child(center)

	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(560.0, 0.0)
	card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(UiThemeHelper.COL_GOLD, COL_TILE_BG, 16))
	center.add_child(card)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	card.add_child(v)

	var head: HBoxContainer = HBoxContainer.new()
	v.add_child(head)
	var title: Label = _label("게임 설정", 32, UiThemeHelper.COL_GOLD, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_x: Button = UiThemeHelper.make_button("닫기", Color(0.24, 0.30, 0.42, 0.96), Vector2(108.0, 68.0))
	close_x.add_theme_font_size_override("font_size", 20)
	close_x.add_theme_font_size_override("font_size", 20)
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
		row_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.10, 0.16, 0.27, 0.95), UiThemeHelper.COL_BORDER_SOFT, 12, 16, 12))
		v.add_child(row_panel)
		var h: HBoxContainer = HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row_panel.add_child(h)
		var txt_v: VBoxContainer = VBoxContainer.new()
		txt_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt_v.add_theme_constant_override("separation", 3)
		h.add_child(txt_v)
		txt_v.add_child(_label(String(item[1]), 22, Color.WHITE))
		txt_v.add_child(_wrap_label(String(item[2]), 20, UiThemeHelper.COL_TEXT_MUTED))

		var btn_w: float = 148.0 if key == "pitch_cam" else 112.0
		var toggle_btn: Button = UiThemeHelper.make_button("ON", COL_GM, Vector2(btn_w, 68.0))
		UiIcons.reserve(toggle_btn, 0)
		toggle_btn.add_theme_font_size_override("font_size", 22)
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
		var bg: Color = COL_GM if on else Color(0.24, 0.28, 0.36, 0.96)
		if key == "pitch_cam":
			btn.text = GameConfig.PITCH_CAMERA_NAMES[clampi(GameConfig.pitch_camera_style, 0, GameConfig.PITCH_CAMERA_NAMES.size() - 1)]
			bg = COL_GM
		else:
			btn.text = "ON" if on else "OFF"
		var edge: Color = bg.darkened(0.45)
		var st_n: StyleBoxFlat = UiThemeHelper.panel_box(bg, edge, 12, 12, 8)
		st_n.border_width_bottom = 3
		var st_h: StyleBoxFlat = UiThemeHelper.panel_box(bg.lightened(0.10), edge, 12, 12, 8)
		st_h.border_width_bottom = 3
		btn.add_theme_stylebox_override("normal", st_n)
		btn.add_theme_stylebox_override("hover", st_h)
		btn.add_theme_stylebox_override("pressed", st_n)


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
