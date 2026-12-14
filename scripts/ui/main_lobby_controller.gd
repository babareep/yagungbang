class_name MainLobbyController
extends Control
## 실제 야구 게임 스타일 타이틀 & 모드 선택 화면.
## 게임 모드는 오직 [감독 모드]와 [커리어 모드] 2가지만 존재한다.

var _team_list: ItemList = null
var _team_defs: Array[Dictionary] = []
var _selected_team_id: String = "SEO"
var _selected_swatch: ColorRect = null
var _selected_team_lbl: Label = null
var _gm_card: PanelContainer = null
var _save_dialog: SaveLoadDialog = null
var _resume_dialog: ConfirmationDialog = null
var _resume_mode: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameConfig.apply_korean_theme(self)
	_team_defs = RosterGenerator.get_team_defs()
	_build_ui()
	_update_selected_team_card(0)


func _build_ui() -> void:
	add_child(UiThemeHelper.make_gradient_background())

	var root_margin: MarginContainer = MarginContainer.new()
	root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_margin.add_theme_constant_override("margin_left", 32)
	root_margin.add_theme_constant_override("margin_right", 32)
	root_margin.add_theme_constant_override("margin_top", 22)
	root_margin.add_theme_constant_override("margin_bottom", 20)
	add_child(root_margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	root_margin.add_child(vbox)

	# --- 상단 실제 게임 타이틀 헤더 ---
	var header_panel: PanelContainer = PanelContainer.new()
	header_panel.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.05, 0.09, 0.17, 0.92), UiThemeHelper.COL_BORDER_GOLD, 16, 20, 14))
	vbox.add_child(header_panel)

	var hv: VBoxContainer = VBoxContainer.new()
	hv.add_theme_constant_override("separation", 6)
	header_panel.add_child(hv)

	var badge_row: HBoxContainer = HBoxContainer.new()
	badge_row.alignment = BoxContainer.ALIGNMENT_CENTER
	badge_row.add_theme_constant_override("separation", 10)
	hv.add_child(badge_row)
	badge_row.add_child(UiThemeHelper.make_badge_pill("2027 KBO EDITION", Color(0.14, 0.42, 0.74, 0.96), Color.WHITE))
	badge_row.add_child(UiThemeHelper.make_badge_pill("3D/2D HYBRID ENGINE", Color(0.15, 0.50, 0.36, 0.96), Color.WHITE))
	badge_row.add_child(UiThemeHelper.make_badge_pill("외국인 3+1 & 아시아쿼터", Color(0.68, 0.38, 0.14, 0.96), Color.WHITE))

	var title: Label = Label.new()
	title.text = "야구방  |  YAGUNGBANG PRO BASEBALL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
	hv.add_child(title)

	var sub: Label = Label.new()
	sub.text = "감독 모드(구단 운영 · 144경기 · 포스트시즌)  또는  커리어 모드(프로스피 스피리츠 스타일 선수 육성)를 선택하세요"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", UiThemeHelper.COL_TEXT_MUTED)
	hv.add_child(sub)

	# --- 중앙: 2대 게임 모드 선택 카드 (감독 모드 | 커리어 모드) ---
	var modes_hbox: HBoxContainer = HBoxContainer.new()
	modes_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modes_hbox.add_theme_constant_override("separation", 18)
	vbox.add_child(modes_hbox)

	# [모드 1] 감독 모드 카드
	_gm_card = PanelContainer.new()
	_gm_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gm_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(UiThemeHelper.COL_EMERALD, Color(0.07, 0.12, 0.21, 0.96), 16))
	modes_hbox.add_child(_gm_card)

	var gm_v: VBoxContainer = VBoxContainer.new()
	gm_v.add_theme_constant_override("separation", 10)
	_gm_card.add_child(gm_v)

	var gm_head: HBoxContainer = HBoxContainer.new()
	gm_head.add_theme_constant_override("separation", 8)
	gm_v.add_child(gm_head)
	gm_head.add_child(UiThemeHelper.make_badge_pill("MODE 01", Color(0.14, 0.52, 0.36, 1.0), Color.WHITE))
	var gm_title: Label = Label.new()
	gm_title.text = "감독 모드 (GM + 매니저)"
	gm_title.add_theme_font_size_override("font_size", 20)
	gm_title.add_theme_color_override("font_color", Color.WHITE)
	gm_head.add_child(gm_title)

	var gm_desc: Label = Label.new()
	gm_desc.text = "KBO 10개 구단 중 하나를 지휘합니다. 외국인 3+1(아시아쿼터)·단기 부상 대체·1·2군 10일 스왑·트레이드·FA·드래프트·3D 풀 매치와 포스트시즌까지 직접 운영하세요."
	gm_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gm_desc.add_theme_font_size_override("font_size", 13)
	gm_desc.add_theme_color_override("font_color", UiThemeHelper.COL_TEXT_MUTED)
	gm_v.add_child(gm_desc)

	var sel_row: HBoxContainer = HBoxContainer.new()
	sel_row.add_theme_constant_override("separation", 10)
	gm_v.add_child(sel_row)
	_selected_swatch = ColorRect.new()
	_selected_swatch.custom_minimum_size = Vector2(22.0, 22.0)
	sel_row.add_child(_selected_swatch)
	_selected_team_lbl = Label.new()
	_selected_team_lbl.add_theme_font_size_override("font_size", 14)
	_selected_team_lbl.add_theme_color_override("font_color", UiThemeHelper.COL_GOLD)
	sel_row.add_child(_selected_team_lbl)

	_team_list = ItemList.new()
	_team_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_team_list.add_theme_font_size_override("font_size", 14)
	for def: Dictionary in _team_defs:
		_team_list.add_item("  %s  [%s]" % [String(def["name"]), String(def["id"])])
	_team_list.select(0)
	_team_list.item_selected.connect(_update_selected_team_card)
	gm_v.add_child(_team_list)

	var gm_btn: Button = UiThemeHelper.make_button("▶  감독 모드로 새 시즌 시작", Color(0.12, 0.52, 0.36, 0.98), Vector2(0.0, 52.0))
	gm_btn.add_theme_font_size_override("font_size", 16)
	gm_btn.pressed.connect(_open_mode.bind("gm"))
	gm_v.add_child(gm_btn)

	# [모드 2] 커리어 모드 카드 (프로스피 스피리츠 스타일)
	var career_card: PanelContainer = PanelContainer.new()
	career_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	career_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(Color(0.95, 0.56, 0.18, 1.0), Color(0.07, 0.12, 0.21, 0.96), 16))
	modes_hbox.add_child(career_card)

	var cr_v: VBoxContainer = VBoxContainer.new()
	cr_v.add_theme_constant_override("separation", 12)
	career_card.add_child(cr_v)

	var cr_head: HBoxContainer = HBoxContainer.new()
	cr_head.add_theme_constant_override("separation", 8)
	cr_v.add_child(cr_head)
	cr_head.add_child(UiThemeHelper.make_badge_pill("MODE 02", Color(0.76, 0.38, 0.12, 1.0), Color.WHITE))
	var cr_title: Label = Label.new()
	cr_title.text = "커리어 모드 (스피리츠 육성)"
	cr_title.add_theme_font_size_override("font_size", 20)
	cr_title.add_theme_color_override("font_color", Color.WHITE)
	cr_head.add_child(cr_title)

	var cr_desc: Label = Label.new()
	cr_desc.text = "프로야구 스피리츠 '스피리츠' 모드 감성의 선수 육성 커리어입니다. 컨디션·체력을 관리하며 연습 카드로 4종 스피리츠 포인트를 모으고, 특수능력 습득과 경기 미션 달성으로 최고의 선수로 성장하세요."
	cr_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cr_desc.add_theme_font_size_override("font_size", 13)
	cr_desc.add_theme_color_override("font_color", UiThemeHelper.COL_TEXT_MUTED)
	cr_v.add_child(cr_desc)

	var features_box: PanelContainer = PanelContainer.new()
	features_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	features_box.add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.05, 0.09, 0.16, 0.90), Color(0.95, 0.60, 0.20, 0.32), 10, 14, 12))
	cr_v.add_child(features_box)

	var feat_lbl: Label = Label.new()
	feat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feat_lbl.add_theme_font_size_override("font_size", 14)
	feat_lbl.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0, 0.95))
	feat_lbl.text = "• 입단 분기: 신인 드래프트 수락 vs 지명 포기 대학 진학(얼리/대졸 재도전)\n\n• 스피리츠 육성 루프: 컨디션(절호조~절부진) & 체력 관리 + 4종 경험치(근력·민첩·기술·정신) + 특수능력 습득\n\n• 3D 본인 타석/등판 & 실시간 경기 미션: 미션 달성 시 대량 경험치 보너스\n\n• 능동적 이슈 유발: 공개 트레이드 요구, 태업, 벤치클리어링, 오심 항의, 노조 파업"
	features_box.add_child(feat_lbl)

	var career_btn: Button = UiThemeHelper.make_button("▶  커리어 모드(스피리츠) 시작", Color(0.74, 0.36, 0.12, 0.98), Vector2(0.0, 52.0))
	career_btn.add_theme_font_size_override("font_size", 16)
	career_btn.pressed.connect(_open_mode.bind("career"))
	cr_v.add_child(career_btn)

	# --- 하단 바: 멀티 슬롯 이어하기 ---
	var bottom_bar: HBoxContainer = HBoxContainer.new()
	bottom_bar.add_theme_constant_override("separation", 12)
	vbox.add_child(bottom_bar)

	var load_btn: Button = UiThemeHelper.make_button("💾  저장된 게임 이어하기 (5개 멀티 슬롯 — 감독 / 커리어)", Color(0.18, 0.32, 0.56, 0.96), Vector2(400.0, 44.0))
	load_btn.pressed.connect(func() -> void: _save_dialog.open_for_context("LOBBY"))
	bottom_bar.add_child(load_btn)

	var ver_lbl: Label = Label.new()
	ver_lbl.text = "Godot 4.7 · GDScript · KBO 144G & Spirits Career Engine"
	ver_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ver_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ver_lbl.add_theme_font_size_override("font_size", 12)
	ver_lbl.add_theme_color_override("font_color", UiThemeHelper.COL_TEXT_MUTED)
	bottom_bar.add_child(ver_lbl)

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


func _update_selected_team_card(idx: int) -> void:
	if idx < 0 or idx >= _team_defs.size():
		return
	var def: Dictionary = _team_defs[idx]
	_selected_team_id = String(def["id"])
	var c1: Color = def["c1"] as Color
	_selected_swatch.color = c1
	_selected_team_lbl.text = "선택 구단: %s (%s)" % [String(def["name"]), _selected_team_id]
	_gm_card.add_theme_stylebox_override("panel", UiThemeHelper.accent_panel_box(c1.lightened(0.22), Color(0.07, 0.12, 0.21, 0.96), 16))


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
	if not GameSession.load_autosave(_resume_mode):
		_resume_dialog.dialog_text = "저장 파일을 읽지 못했어요. 새로 시작하거나 다른 저장을 불러오세요."
		_resume_dialog.popup_centered()
		return
	_on_slot_loaded("CAREER" if _resume_mode == "career" else "GM")


func _start_new(mode: String) -> void:
	if mode == "gm":
		_on_start_gm_mode()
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
