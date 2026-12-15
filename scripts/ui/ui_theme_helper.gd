class_name UiThemeHelper
extends RefCounted
## KBO Broadcast Dark Navy & Gold UI 디자인 시스템 (A안 · 중계 화면).
## 모든 2D 운영 UI, 팝업 다이얼로그, 리스트, 탭에 일관된 테마와 컴포넌트를 제공한다.
## 규칙: 버튼은 둥근 모서리 12 + 아래 3px 그림자 테두리, 강조 카드는 위쪽 4px 띠, 탭은 금색 밑줄, 제목은 도현체.

const COL_BG_TOP: Color = Color(0.04, 0.07, 0.13, 1.0)
const COL_BG_BOTTOM: Color = Color(0.07, 0.12, 0.22, 1.0)
const COL_CARD_BG: Color = Color(0.07, 0.12, 0.21, 0.96)
const COL_CARD_ELEVATED: Color = Color(0.11, 0.17, 0.29, 0.96)
const COL_BORDER_SOFT: Color = Color(0.32, 0.50, 0.78, 0.34)
const COL_BORDER_GOLD: Color = Color(0.98, 0.80, 0.24, 0.65)
const COL_GOLD: Color = Color(1.0, 0.87, 0.30, 1.0)
const COL_CYAN: Color = Color(0.42, 0.88, 1.0, 1.0)
const COL_EMERALD: Color = Color(0.38, 0.94, 0.64, 1.0)
const COL_TEXT_MAIN: Color = Color(0.94, 0.96, 0.99, 1.0)
const COL_TEXT_MUTED: Color = Color(0.68, 0.76, 0.88, 1.0)
const COL_INK: Color = Color(0.04, 0.07, 0.13, 1.0) # 금색처럼 밝은 바탕 위 글자
const COL_GM: Color = Color(0.106, 0.478, 0.329, 1.0) # 감독 모드 초록
const COL_CAREER: Color = Color(0.706, 0.337, 0.110, 1.0) # 커리어 모드 주황


const GRADE_COLORS := {"C": Color("ccd5df"), "B": Color("6ee7bd"), "A": Color("72c7ff"), "S": COL_GOLD, "SS": Color("ff9882")}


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


## 강조 카드: 위쪽 4px 색 띠 (A안)
static func accent_panel_box(accent_col: Color, bg: Color = COL_CARD_ELEVATED, radius: int = 12) -> StyleBoxFlat:
	var sb: StyleBoxFlat = panel_box(bg, accent_col, radius, 16, 12)
	sb.set_border_width_all(0)
	sb.border_width_top = 4
	return sb


static func make_button(text: String, bg: Color = Color(0.15, 0.37, 0.68, 0.96), min_size: Vector2 = Vector2(110.0, 40.0)) -> Button:
	var btn: Button = Button.new()
	UiIcons.set_text(btn, text)
	UiIcons.style(btn, 18)
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	# 평소: 아래 3px 짙은 테두리로 떠 있는 느낌, 누르면 1px로 내려앉는다
	var edge: Color = bg.darkened(0.5)
	var st_n: StyleBoxFlat = panel_box(bg, edge, 12, 14, 8)
	st_n.border_width_bottom = 3
	var st_h: StyleBoxFlat = panel_box(bg.lightened(0.10), edge, 12, 14, 8)
	st_h.border_width_bottom = 3
	var st_p: StyleBoxFlat = panel_box(bg.darkened(0.12), COL_GOLD, 12, 14, 8)
	st_p.shadow_size = 0
	var st_d: StyleBoxFlat = panel_box(Color(0.15, 0.18, 0.24, 0.68), Color(1.0, 1.0, 1.0, 0.08), 12, 14, 8)
	st_d.shadow_size = 0
	btn.add_theme_stylebox_override("normal", st_n)
	btn.add_theme_stylebox_override("hover", st_h)
	btn.add_theme_stylebox_override("pressed", st_p)
	btn.add_theme_stylebox_override("disabled", st_d)
	# 금색처럼 밝은 버튼은 글자와 아이콘을 남색으로
	var ink: Color = COL_INK if bg.get_luminance() > 0.6 else COL_TEXT_MAIN
	if bg.get_luminance() > 0.6:
		btn.set_meta("icon_color", COL_INK)
	btn.add_theme_color_override("font_color", ink)
	btn.add_theme_color_override("font_hover_color", ink if ink == COL_INK else Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", ink if ink == COL_INK else Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.58, 0.65, 0.7))
	btn.add_theme_font_size_override("font_size", 16)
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
	lbl.add_theme_font_override("font", GameConfig.display_font)
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", col)
	return lbl


static func make_badge_pill(text: String, bg_col: Color, text_col: Color = Color.WHITE) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = bg_col.lightened(0.32)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(99)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", sb)
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 15)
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
	rect.add_child(_make_stripe_overlay())
	return rect


## 중계 화면 느낌의 옅은 사선 무늬 (16px 칸마다 한 줄)
static func _make_stripe_overlay() -> TextureRect:
	var img: Image = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var line_col: Color = Color(1.0, 1.0, 1.0, 0.03)
	for i: int in range(16):
		img.set_pixel(i, 15 - i, line_col)
		img.set_pixel((i + 1) % 16, 15 - i, line_col)
	var stripes: TextureRect = TextureRect.new()
	stripes.texture = ImageTexture.create_from_image(img)
	stripes.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stripes.stretch_mode = TextureRect.STRETCH_TILE
	stripes.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stripes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return stripes


static func make_table_header(text: String) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.20, 0.34, 0.95)
	sb.border_color = Color(0.36, 0.62, 0.94, 0.45)
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	pc.add_theme_stylebox_override("panel", sb)
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", COL_CYAN)
	pc.add_child(lbl)
	return pc


## 전체 UI 컨트롤에 통일된 KBO Broadcast Dark 테마를 생성/반환한다.
static func build_broadcast_theme(font: Font) -> Theme:
	var th: Theme = Theme.new()
	if font != null:
		th.default_font = font
	th.default_font_size = 18

	# Label
	th.set_color("font_color", "Label", COL_TEXT_MAIN)

	# PanelContainer
	th.set_stylebox("panel", "PanelContainer", panel_box())

	# TabContainer
	var tc_panel: StyleBoxFlat = panel_box(Color(0.06, 0.10, 0.18, 0.92), Color(0.28, 0.46, 0.72, 0.42), 12, 12, 12)
	# 탭: 고른 탭만 밝은 남색 + 아래 4px 금색 밑줄 (A안)
	var tab_sel: StyleBoxFlat = StyleBoxFlat.new()
	tab_sel.bg_color = Color(0.15, 0.28, 0.48, 0.98)
	tab_sel.border_color = COL_GOLD
	tab_sel.border_width_bottom = 4
	tab_sel.corner_radius_top_left = 10
	tab_sel.corner_radius_top_right = 10
	tab_sel.content_margin_left = 20
	tab_sel.content_margin_right = 20
	tab_sel.content_margin_top = 12
	tab_sel.content_margin_bottom = 12

	var tab_unsel: StyleBoxFlat = StyleBoxFlat.new()
	tab_unsel.bg_color = Color(0.07, 0.12, 0.21, 0.85)
	tab_unsel.border_color = tab_unsel.bg_color
	tab_unsel.border_width_bottom = 4 # 고른 탭과 높이를 맞춘다
	tab_unsel.corner_radius_top_left = 10
	tab_unsel.corner_radius_top_right = 10
	tab_unsel.content_margin_left = 20
	tab_unsel.content_margin_right = 20
	tab_unsel.content_margin_top = 12
	tab_unsel.content_margin_bottom = 12

	var tab_hov: StyleBoxFlat = tab_unsel.duplicate()
	tab_hov.bg_color = Color(0.11, 0.19, 0.33, 0.92)
	tab_hov.border_color = tab_hov.bg_color

	th.set_stylebox("panel", "TabContainer", tc_panel)
	th.set_stylebox("tab_selected", "TabContainer", tab_sel)
	th.set_stylebox("tab_unselected", "TabContainer", tab_unsel)
	th.set_stylebox("tab_hovered", "TabContainer", tab_hov)
	th.set_stylebox("tab_focus", "TabContainer", tab_sel)
	th.set_color("font_selected_color", "TabContainer", COL_GOLD)
	th.set_color("font_unselected_color", "TabContainer", COL_TEXT_MUTED)
	th.set_color("font_hovered_color", "TabContainer", Color.WHITE)
	th.set_font_size("font_size", "TabContainer", 18)
	th.set_font("font", "TabContainer", GameConfig.display_font)

	# ItemList
	var il_bg: StyleBoxFlat = panel_box(Color(0.04, 0.08, 0.14, 0.88), Color(0.24, 0.38, 0.62, 0.32), 8, 6, 6)
	il_bg.shadow_size = 0
	# 고른 줄: 밝은 남색 + 하늘색 테두리 (A안 선수 줄)
	var il_sel: StyleBoxFlat = StyleBoxFlat.new()
	il_sel.bg_color = Color(0.15, 0.28, 0.48, 0.80)
	il_sel.border_color = COL_CYAN
	il_sel.set_border_width_all(1)
	il_sel.set_corner_radius_all(8)
	var il_hov: StyleBoxFlat = StyleBoxFlat.new()
	il_hov.bg_color = Color(0.12, 0.22, 0.38, 0.55)
	il_hov.set_corner_radius_all(8)

	th.set_stylebox("panel", "ItemList", il_bg)
	th.set_stylebox("focus", "ItemList", il_bg)
	th.set_stylebox("selected", "ItemList", il_sel)
	th.set_stylebox("selected_focus", "ItemList", il_sel)
	th.set_stylebox("hovered", "ItemList", il_hov)
	th.set_color("font_color", "ItemList", COL_TEXT_MAIN)
	th.set_color("font_selected_color", "ItemList", Color.WHITE)
	th.set_color("guide_color", "ItemList", Color(1.0, 1.0, 1.0, 0.06))
	th.set_constant("v_separation", "ItemList", 10)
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

	var btn_def: StyleBoxFlat = panel_box(Color(0.16, 0.34, 0.62, 0.94), Color(0.08, 0.17, 0.31, 1.0), 12, 14, 8)
	btn_def.border_width_bottom = 3
	var btn_hov: StyleBoxFlat = panel_box(Color(0.22, 0.44, 0.78, 0.96), Color(0.08, 0.17, 0.31, 1.0), 12, 14, 8)
	btn_hov.border_width_bottom = 3
	th.set_stylebox("normal", "Button", btn_def)
	th.set_stylebox("hover", "Button", btn_hov)
	th.set_stylebox("pressed", "Button", panel_box(Color(0.12, 0.26, 0.50, 0.98), COL_GOLD, 12, 14, 8))
	th.set_color("font_color", "Button", COL_TEXT_MAIN)

	# AcceptDialog / PopupMenu
	var dlg: StyleBoxFlat = panel_box(Color(0.07, 0.11, 0.20, 0.98), COL_GOLD, 16, 20, 16)
	dlg.set_border_width_all(0)
	dlg.border_width_top = 4
	th.set_stylebox("panel", "AcceptDialog", dlg)
	th.set_font_size("title_font_size", "Window", 22)
	th.set_stylebox("panel", "PopupMenu", panel_box(Color(0.08, 0.13, 0.23, 0.98), COL_BORDER_SOFT, 10, 10, 10))
	th.set_color("font_color", "PopupMenu", COL_TEXT_MAIN)
	th.set_font_size("font_size", "PopupMenu", 20)
	th.set_constant("v_separation", "PopupMenu", 14) # 손가락으로 고르기 쉽게

	# Scrollbar
	var sb_grab: StyleBoxFlat = StyleBoxFlat.new()
	sb_grab.bg_color = Color(0.32, 0.52, 0.80, 0.65)
	sb_grab.set_corner_radius_all(4)
	sb_grab.set_corner_radius_all(6)
	var sb_track: StyleBoxFlat = StyleBoxFlat.new()
	sb_track.bg_color = Color(1.0, 1.0, 1.0, 0.05)
	sb_track.set_corner_radius_all(6)
	sb_track.content_margin_left = 6 # 손가락으로 잡기 쉬운 굵기
	sb_track.content_margin_right = 6
	var sb_grab_hi: StyleBoxFlat = StyleBoxFlat.new()
	sb_grab_hi.bg_color = COL_CYAN
	sb_grab_hi.set_corner_radius_all(6)
	th.set_stylebox("scroll", "VScrollBar", sb_track)
	th.set_stylebox("grabber", "VScrollBar", sb_grab)
	th.set_stylebox("grabber_highlight", "VScrollBar", sb_grab_hi)
	th.set_stylebox("grabber_pressed", "VScrollBar", sb_grab_hi)
	return th


static func format_krw_eok(amount_krw: int) -> String:
	var eok: float = float(amount_krw) / 100_000_000.0
	if absf(eok) >= 1.0:
		return "%.1f억원" % eok
	return "%d만원" % int(amount_krw / 10000)


static func format_usd(amount_usd: int) -> String:
	var man: float = float(amount_usd) / 10_000.0
	return "$%.0f만" % man
