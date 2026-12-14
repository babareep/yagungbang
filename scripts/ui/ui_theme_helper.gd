class_name UiThemeHelper
extends RefCounted
## KBO Broadcast Dark Navy & Gold UI 디자인 시스템.
## 모든 2D 운영 UI, 팝업 다이얼로그, 리스트, 탭에 일관된 테마와 컴포넌트를 제공한다.

const COL_BG_TOP: Color = Color(0.04, 0.07, 0.13, 1.0)
const COL_BG_BOTTOM: Color = Color(0.07, 0.12, 0.22, 1.0)
const COL_CARD_BG: Color = Color(0.08, 0.13, 0.22, 0.94)
const COL_CARD_ELEVATED: Color = Color(0.11, 0.17, 0.29, 0.96)
const COL_BORDER_SOFT: Color = Color(0.32, 0.50, 0.78, 0.34)
const COL_BORDER_GOLD: Color = Color(0.98, 0.80, 0.24, 0.65)
const COL_GOLD: Color = Color(1.0, 0.87, 0.30, 1.0)
const COL_CYAN: Color = Color(0.42, 0.88, 1.0, 1.0)
const COL_EMERALD: Color = Color(0.38, 0.94, 0.64, 1.0)
const COL_TEXT_MAIN: Color = Color(0.94, 0.96, 0.99, 1.0)
const COL_TEXT_MUTED: Color = Color(0.68, 0.76, 0.88, 1.0)


static func panel_box(
	bg: Color = COL_CARD_BG,
	border: Color = COL_BORDER_SOFT,
	radius: int = 12,
	pad_x: int = 12,
	pad_y: int = 9
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0.0, 2.0)
	return sb


static func accent_panel_box(accent_col: Color, bg: Color = COL_CARD_ELEVATED, radius: int = 12) -> StyleBoxFlat:
	var sb: StyleBoxFlat = panel_box(bg, accent_col.darkened(0.15), radius, 14, 10)
	sb.border_width_left = 4
	sb.border_color = accent_col
	return sb


static func make_button(text: String, bg: Color = Color(0.15, 0.37, 0.68, 0.96), min_size: Vector2 = Vector2(110.0, 40.0)) -> Button:
	var btn: Button = Button.new()
	UiIcons.set_text(btn, text)
	UiIcons.style(btn, 18)
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	var st_n: StyleBoxFlat = panel_box(bg, Color(1.0, 1.0, 1.0, 0.24), 9, 12, 7)
	st_n.border_width_bottom = 2
	st_n.border_color = bg.darkened(0.45)
	var st_h: StyleBoxFlat = panel_box(bg.lightened(0.11), Color(1.0, 1.0, 1.0, 0.45), 9, 12, 7)
	var st_p: StyleBoxFlat = panel_box(bg.darkened(0.14), COL_GOLD, 9, 12, 7)
	var st_d: StyleBoxFlat = panel_box(Color(0.15, 0.18, 0.24, 0.68), Color(1.0, 1.0, 1.0, 0.08), 9, 12, 7)
	st_d.shadow_size = 0
	btn.add_theme_stylebox_override("normal", st_n)
	btn.add_theme_stylebox_override("hover", st_h)
	btn.add_theme_stylebox_override("pressed", st_p)
	btn.add_theme_stylebox_override("disabled", st_d)
	btn.add_theme_color_override("font_color", COL_TEXT_MAIN)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.58, 0.65, 0.7))
	btn.add_theme_font_size_override("font_size", 14)
	btn.pressed.connect(func() -> void:
		if Engine.get_main_loop() != null:
			var tree: SceneTree = Engine.get_main_loop() as SceneTree
			if tree != null and tree.root.has_node("SoundManager"):
				var sm: Node = tree.root.get_node("SoundManager")
				sm.call("play", "ui_click", 1.0, -4.0)
	)
	return btn


## 손가락으로 누르기 쉬운 큰 버튼 (모바일 주요 동작용)
static func make_big_button(text: String, bg: Color, min_size: Vector2 = Vector2(160.0, 110.0), font_size: int = 34) -> Button:
	var btn: Button = make_button(text, bg, min_size)
	btn.add_theme_font_size_override("font_size", font_size)
	UiIcons.style(btn, roundi(font_size * 1.15))
	return btn


## 글자 위에 큰 아이콘이 있는 카드 버튼
static func make_card_button(text: String, bg: Color, min_size: Vector2 = Vector2(160.0, 110.0)) -> Button:
	var btn: Button = make_big_button(text, bg, min_size)
	UiIcons.style(btn, 0)
	return btn


static func make_section_title(text: String, col: Color = COL_GOLD) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", col)
	return lbl


static func make_badge_pill(text: String, bg_col: Color, text_col: Color = Color.WHITE) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = bg_col.lightened(0.32)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(99)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	pc.add_theme_stylebox_override("panel", sb)
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", text_col)
	pc.add_child(lbl)
	return pc


static func make_gradient_background() -> TextureRect:
	var grad: Gradient = Gradient.new()
	grad.set_color(0, COL_BG_TOP)
	grad.set_color(1, COL_BG_BOTTOM)
	grad.add_point(0.55, Color(0.06, 0.11, 0.20, 1.0))
	var tex: GradientTexture2D = GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0.5, 0.0)
	tex.fill_to = Vector2(0.5, 1.0)
	tex.width = 64
	tex.height = 256
	var rect: TextureRect = TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func make_table_header(text: String) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.20, 0.34, 0.95)
	sb.border_color = Color(0.36, 0.62, 0.94, 0.45)
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", sb)
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", COL_CYAN)
	pc.add_child(lbl)
	return pc


## 전체 UI 컨트롤에 통일된 KBO Broadcast Dark 테마를 생성/반환한다.
static func build_broadcast_theme(font: Font) -> Theme:
	var th: Theme = Theme.new()
	if font != null:
		th.default_font = font
	th.default_font_size = 15

	# Label
	th.set_color("font_color", "Label", COL_TEXT_MAIN)

	# PanelContainer
	th.set_stylebox("panel", "PanelContainer", panel_box())

	# TabContainer
	var tc_panel: StyleBoxFlat = panel_box(Color(0.06, 0.10, 0.18, 0.92), Color(0.28, 0.46, 0.72, 0.42), 10, 10, 10)
	var tab_sel: StyleBoxFlat = StyleBoxFlat.new()
	tab_sel.bg_color = Color(0.15, 0.28, 0.48, 0.98)
	tab_sel.border_color = COL_GOLD
	tab_sel.border_width_top = 3
	tab_sel.border_width_left = 1
	tab_sel.border_width_right = 1
	tab_sel.corner_radius_top_left = 8
	tab_sel.corner_radius_top_right = 8
	tab_sel.content_margin_left = 14
	tab_sel.content_margin_right = 14
	tab_sel.content_margin_top = 7
	tab_sel.content_margin_bottom = 7

	var tab_unsel: StyleBoxFlat = StyleBoxFlat.new()
	tab_unsel.bg_color = Color(0.09, 0.14, 0.24, 0.85)
	tab_unsel.border_color = Color(0.24, 0.36, 0.56, 0.35)
	tab_unsel.set_border_width_all(1)
	tab_unsel.corner_radius_top_left = 8
	tab_unsel.corner_radius_top_right = 8
	tab_unsel.content_margin_left = 14
	tab_unsel.content_margin_right = 14
	tab_unsel.content_margin_top = 6
	tab_unsel.content_margin_bottom = 6

	var tab_hov: StyleBoxFlat = tab_unsel.duplicate()
	tab_hov.bg_color = Color(0.13, 0.21, 0.36, 0.92)

	th.set_stylebox("panel", "TabContainer", tc_panel)
	th.set_stylebox("tab_selected", "TabContainer", tab_sel)
	th.set_stylebox("tab_unselected", "TabContainer", tab_unsel)
	th.set_stylebox("tab_hovered", "TabContainer", tab_hov)
	th.set_stylebox("tab_focus", "TabContainer", tab_sel)
	th.set_color("font_selected_color", "TabContainer", COL_GOLD)
	th.set_color("font_unselected_color", "TabContainer", COL_TEXT_MUTED)
	th.set_color("font_hovered_color", "TabContainer", Color.WHITE)
	th.set_font_size("font_size", "TabContainer", 14)

	# ItemList
	var il_bg: StyleBoxFlat = panel_box(Color(0.04, 0.08, 0.14, 0.88), Color(0.24, 0.38, 0.62, 0.32), 8, 6, 6)
	il_bg.shadow_size = 0
	var il_sel: StyleBoxFlat = StyleBoxFlat.new()
	il_sel.bg_color = Color(0.16, 0.42, 0.74, 0.88)
	il_sel.border_color = COL_CYAN
	il_sel.border_width_left = 3
	il_sel.set_corner_radius_all(5)
	var il_hov: StyleBoxFlat = StyleBoxFlat.new()
	il_hov.bg_color = Color(0.12, 0.22, 0.38, 0.55)
	il_hov.set_corner_radius_all(5)

	th.set_stylebox("panel", "ItemList", il_bg)
	th.set_stylebox("focus", "ItemList", il_bg)
	th.set_stylebox("selected", "ItemList", il_sel)
	th.set_stylebox("selected_focus", "ItemList", il_sel)
	th.set_stylebox("hovered", "ItemList", il_hov)
	th.set_color("font_color", "ItemList", COL_TEXT_MAIN)
	th.set_color("font_selected_color", "ItemList", Color.WHITE)
	th.set_color("guide_color", "ItemList", Color(1.0, 1.0, 1.0, 0.06))
	th.set_constant("v_separation", "ItemList", 6)
	th.set_constant("h_separation", "ItemList", 8)

	# LineEdit / SpinBox / OptionButton / Button defaults
	var input_bg: StyleBoxFlat = panel_box(Color(0.05, 0.09, 0.17, 0.95), Color(0.32, 0.52, 0.82, 0.55), 8, 10, 6)
	input_bg.shadow_size = 0
	th.set_stylebox("normal", "LineEdit", input_bg)
	th.set_stylebox("focus", "LineEdit", panel_box(Color(0.07, 0.12, 0.22, 0.98), COL_CYAN, 8, 10, 6))
	th.set_color("font_color", "LineEdit", COL_TEXT_MAIN)

	th.set_stylebox("normal", "OptionButton", input_bg)
	th.set_stylebox("hover", "OptionButton", panel_box(Color(0.10, 0.17, 0.30, 0.96), COL_CYAN, 8, 10, 6))
	th.set_stylebox("pressed", "OptionButton", input_bg)
	th.set_color("font_color", "OptionButton", COL_TEXT_MAIN)

	var btn_def: StyleBoxFlat = panel_box(Color(0.16, 0.34, 0.62, 0.94), Color(1.0, 1.0, 1.0, 0.24), 8, 12, 6)
	th.set_stylebox("normal", "Button", btn_def)
	th.set_stylebox("hover", "Button", panel_box(Color(0.22, 0.44, 0.78, 0.96), Color(1.0, 1.0, 1.0, 0.42), 8, 12, 6))
	th.set_stylebox("pressed", "Button", panel_box(Color(0.12, 0.26, 0.50, 0.98), COL_GOLD, 8, 12, 6))
	th.set_color("font_color", "Button", COL_TEXT_MAIN)

	# AcceptDialog / PopupMenu
	th.set_stylebox("panel", "AcceptDialog", panel_box(Color(0.07, 0.11, 0.20, 0.98), COL_BORDER_GOLD, 12, 14, 12))
	th.set_stylebox("panel", "PopupMenu", panel_box(Color(0.08, 0.13, 0.23, 0.98), COL_BORDER_SOFT, 8, 8, 8))
	th.set_color("font_color", "PopupMenu", COL_TEXT_MAIN)

	# Scrollbar
	var sb_grab: StyleBoxFlat = StyleBoxFlat.new()
	sb_grab.bg_color = Color(0.32, 0.52, 0.80, 0.65)
	sb_grab.set_corner_radius_all(4)
	th.set_stylebox("grabber", "VScrollBar", sb_grab)
	th.set_stylebox("grabber_highlight", "VScrollBar", panel_box(COL_CYAN, COL_CYAN, 4, 0, 0))
	return th


static func format_krw_eok(amount_krw: int) -> String:
	var eok: float = float(amount_krw) / 100_000_000.0
	if absf(eok) >= 1.0:
		return "%.1f억원" % eok
	return "%d만원" % int(amount_krw / 10000)


static func format_usd(amount_usd: int) -> String:
	var man: float = float(amount_usd) / 10_000.0
	return "$%.0f만" % man
