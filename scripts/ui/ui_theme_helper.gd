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
	btn.add_theme_font_size_override("font_size", 18)
	_press_feedback(btn)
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


static func make_gradient_background() -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = poster(2)
	rect.self_modulate = Color("647fa6")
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
	var frame := panel_box(Color("152E50"),Color("365374"),12,0,1)
	frame.expand_margin_top = 38
	for key in ["embedded_border","embedded_unfocused_border"]:
		th.set_stylebox(key,"Window",frame)
	th.set_constant("title_height","Window",38)
	th.set_color("title_color","Window",Color("F4F7FF"))
	th.set_constant("buttons_min_height","AcceptDialog",56)
	th.set_constant("buttons_min_width","AcceptDialog",150)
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


# ───── B안 "빵! 터지는 야구" 공통 부품 ─────
# 규칙: 진한 남색(B_INK) 4px 테두리 + 아래로 떨어지는 그림자, 누르는 작은 것은 마름모, 한 화면에 메뉴 마름모는 하나.

const B_NAVY: Color = Color("203F70")
const B_CARD: Color = Color("284F84")
const B_INK: Color = Color("102D53")
const B_YELLOW: Color = Color("FFD23F")
const B_ORANGE: Color = Color("FF7A1A")
const B_GREEN: Color = Color("41D6AD")
const B_RED: Color = Color("FF7268")
const B_CREAM: Color = Color("FFFCF3")
const B_MUTED: Color = Color("D9EAFE")
## 글씨 5단계. 24보다 작게 쓰지 않는다.
const FS_HERO: int = 72
const FS_TITLE: int = 48
const FS_HEAD: int = 36
const FS_BIG: int = 28
const FS_BODY: int = 24
## 설정의 버튼 크기: 작게, 보통, 크게
const BUTTON_SCALES: Array[float] = [0.85, 1.0, 1.2]
const B_MIN_H: float = 64.0


static func button_scale() -> float:
	return BUTTON_SCALES[clampi(GameConfig.button_size, 0, BUTTON_SCALES.size() - 1)]


## 진한 테두리 + 아래 그림자 상자. depth는 그림자 두께.
static func b_box(bg: Color, radius: int = 18, depth: int = 6) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = B_INK
	sb.set_border_width_all(4)
	sb.border_width_bottom = 4 + depth
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10 + depth
	return sb


## 큰 버튼 4종: B_YELLOW 주·완료, B_CREAM 보조·취소, B_RED 위험, 그 밖의 색은 화면 타일.
## 밝은 바탕은 진한 글자, 어두운 바탕은 흰 글자에 진한 테두리.
static func make_b_button(text: String, bg: Color = B_YELLOW, font_size: int = FS_BIG) -> Button:
	var btn: Button = Button.new()
	_press_feedback(btn)
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0.0, B_MIN_H * button_scale())
	btn.add_theme_font_override("font", GameConfig.display_font)
	btn.add_theme_font_size_override("font_size", roundi(font_size * button_scale()))
	btn.add_theme_stylebox_override("normal", b_box(bg))
	btn.add_theme_stylebox_override("hover", b_box(bg.lightened(0.08)))
	var pressed: StyleBoxFlat = b_box(bg.darkened(0.08), 18, 2) # 눌리면 그림자가 얇아져 내려앉는다
	pressed.content_margin_top += 4
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", b_box(bg.lerp(B_CARD, 0.6)))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var bright: bool = _b_bright(bg)
	var ink: Color = B_INK if bright else B_CREAM
	for key: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		btn.add_theme_color_override(key, ink)
	btn.add_theme_color_override("font_disabled_color", ink.lerp(B_CARD, 0.5))
	if not bright:
		btn.add_theme_color_override("font_outline_color", B_INK)
		btn.add_theme_constant_override("outline_size", 3)
	return btn


## 마름모 버튼: 메뉴, 닫기, 구종, 작전, 베이스, 메뉴 타일. px는 바깥 네모 한 변.
static func make_diamond(icon_kind: String, px: float = 64.0, bg: Color = B_YELLOW, tip: String = "") -> Button:
	var btn: Button = Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = tip
	btn.set_meta("diamond_icon", icon_kind) # 바꾸면 queue_redraw로 다시 그린다
	btn.custom_minimum_size = Vector2(px, px) * button_scale()
	for st: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		btn.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	btn.draw.connect(func() -> void:
		var c: Vector2 = btn.size / 2.0
		var r: float = minf(btn.size.x, btn.size.y) / 2.0 - 4.0
		var down: float = 3.0 if btn.button_pressed else 0.0
		var pts: PackedVector2Array = PackedVector2Array([Vector2(0, -r), Vector2(r, 0), Vector2(0, r), Vector2(-r, 0)])
		btn.draw_colored_polygon(_shift(pts, c + Vector2(0, 5)), B_INK) # 그림자
		var body: PackedVector2Array = _shift(pts, c + Vector2(0, down))
		btn.draw_colored_polygon(body, bg.darkened(0.1) if btn.is_hovered() else bg)
		body.append(body[0])
		btn.draw_polyline(body, B_INK, 4.0, true)
		var kind: String = btn.get_meta("diamond_icon", "")
		if UiIcons.PATHS.has(kind):
			var s: float = r * 0.8
			var tint: Color = B_INK if _b_bright(bg) else B_CREAM
			btn.draw_texture_rect(UiIcons.get_icon(kind), Rect2(c + Vector2(-s / 2.0, -s / 2.0 + down), Vector2(s, s)), false, tint)
	)
	return btn


## 노랑·크림·흰색만 진한 글자. 초록·주황·빨강·파랑은 흰 글자.
static func _b_bright(bg: Color) -> bool:
	return bg.get_luminance() > 0.7


## 밤 남색 바탕 + 옅은 점 무늬
static func make_b_background() -> ColorRect:
	var bg: ColorRect = ColorRect.new()
	bg.color = B_INK
	montage(bg,2,0.55)
	bg.draw.connect(func() -> void:
		var w := bg.size.x
		bg.draw_colored_polygon(PackedVector2Array([Vector2.ZERO,Vector2(w,0),Vector2(w,106),Vector2(0,128)]),Color("112e56cf"))
		bg.draw_line(Vector2(0,128),Vector2(w,106),Color("c7dff7bc"),3,true)
	)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var img: Image = Image.create_empty(18, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for xy: Vector2i in [Vector2i(8, 8), Vector2i(9, 8), Vector2i(8, 9), Vector2i(9, 9)]:
		img.set_pixelv(xy, Color(1, 1, 1, 0.06))
	var dots: TextureRect = TextureRect.new()
	dots.texture = ImageTexture.create_from_image(img)
	dots.stretch_mode = TextureRect.STRETCH_TILE
	dots.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(dots)
	return bg


## 둥근 알약 꼬리표 (MODE 01, 최근 플레이 등)
static func make_b_pill(text: String, bg: Color, fg: Color, font_size: int = FS_BODY) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var sb: StyleBoxFlat = b_box(bg, 7, 0)
	sb.set_border_width_all(3)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", sb)
	pc.add_child(make_b_label(text, font_size, fg, true))
	return pc


static func _shift(pts: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in pts:
		out.append(p + by)
	return out


static func make_b_label(text: String, font_size: int = FS_BODY, col: Color = B_CREAM, display: bool = false) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	if display:
		lbl.add_theme_font_override("font", GameConfig.display_font)
	return lbl


## 화면 전체를 덮는 어두운 막 + 가운데 카드. 막을 누르면 닫힌다(close_on_dim).
static func _b_overlay(card_bg: Color, close_on_dim: bool) -> Array:
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(B_INK, 0.65)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if close_on_dim:
		dim.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
				root.queue_free()
		)
	root.add_child(dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var card: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = b_box(card_bg, 24, 8)
	sb.content_margin_left = 32
	sb.content_margin_right = 32
	sb.content_margin_top = 24
	sb.content_margin_bottom = 32
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	card.add_child(box)
	return [root, box]


## 메뉴 창 하나에 저장·불러오기·설정 같은 것을 모은다.
## items: [{"text": "저장", "icon": "save", "color": B_YELLOW, "on": Callable}]. 버튼 크기 고르기가 아래에 붙는다.
static func make_menu_sheet(items: Array, title: String = "메뉴") -> Control:
	var parts: Array = _b_overlay(B_CARD, true)
	var root: Control = parts[0]
	var box: VBoxContainer = parts[1]
	var head: HBoxContainer = HBoxContainer.new()
	head.add_child(make_b_label(title, FS_TITLE, B_YELLOW, true))
	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	var close: Button = make_diamond("close", 64.0, B_CREAM, "닫기")
	close.pressed.connect(root.queue_free)
	head.add_child(close)
	box.add_child(head)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	for it: Dictionary in items:
		var tile: VBoxContainer = VBoxContainer.new()
		tile.add_theme_constant_override("separation", 6)
		var d: Button = make_diamond(String(it.get("icon", "")), 96.0, it.get("color", B_YELLOW), String(it["text"]))
		d.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var on: Callable = it.get("on", Callable())
		d.pressed.connect(func() -> void:
			root.queue_free()
			if on.is_valid():
				on.call()
		)
		tile.add_child(d)
		var lbl: Label = make_b_label(String(it["text"]), FS_BODY, B_CREAM, true)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.add_child(lbl)
		row.add_child(tile)
	box.add_child(row)
	box.add_child(_button_size_row(root))
	return root


## 버튼 크기 작게·보통·크게. 고르면 저장하고, 다음에 만드는 버튼부터 바뀐다.
static func _button_size_row(root: Control) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var lbl: Label = make_b_label("버튼 크기", FS_BIG, B_CREAM, true)
	lbl.custom_minimum_size.x = 150.0
	row.add_child(lbl)
	var names: Array[String] = ["작게", "보통", "크게"]
	for i: int in range(names.size()):
		var on: bool = i == GameConfig.button_size
		var b: Button = make_b_button(names[i] + (" ✓" if on else ""), B_YELLOW if on else B_NAVY, FS_BODY)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			GameConfig.button_size = i
			GameConfig.save_user_settings()
			root.queue_free()
		)
		row.add_child(b)
	return row


## 묻는 창: 크림색 카드, 왼쪽 "취소", 오른쪽이 하는 쪽. danger면 하는 쪽이 빨강.
## extra_text를 주면 취소와 하는 쪽 사이에 고르는 길이 하나 더 생긴다(예: 새로 시작).
static func make_confirm(title: String, body: String, yes_text: String, on_yes: Callable, danger: bool = false,
		extra_text: String = "", on_extra: Callable = Callable()) -> Control:
	var parts: Array = _b_overlay(B_CREAM, false)
	var root: Control = parts[0]
	var box: VBoxContainer = parts[1]
	box.custom_minimum_size.x = 480.0
	box.add_child(make_b_label(title, FS_HEAD, B_INK, true))
	var msg: Label = make_b_label(body, FS_BODY, B_INK)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(msg)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var no: Button = make_b_button("취소", Color.WHITE)
	var yes: Button = make_b_button(yes_text, B_RED if danger else B_YELLOW)
	var btns: Array[Button] = [no, yes]
	if not extra_text.is_empty():
		var extra: Button = make_b_button(extra_text, B_ORANGE)
		extra.pressed.connect(func() -> void:
			root.queue_free()
			on_extra.call()
		)
		btns.insert(1, extra)
	for b: Button in btns:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	no.pressed.connect(root.queue_free)
	yes.pressed.connect(func() -> void:
		root.queue_free()
		on_yes.call()
	)
	box.add_child(row)
	return root


static func format_krw_eok(amount_krw: int) -> String:
	var eok: float = float(amount_krw) / 100_000_000.0
	if absf(eok) >= 1.0:
		return "%.1f억원" % eok
	return "%d만원" % int(amount_krw / 10000)


static func format_usd(amount_usd: int) -> String:
	var man: float = float(amount_usd) / 10_000.0
	return "$%.0f만" % man

static func reveal(c: Control) -> void:
	if not c.is_inside_tree(): return
	c.modulate.a = 0.35
	c.create_tween().tween_property(c,"modulate:a",1.0,0.17)

# The same ink and paper stock are used across the player print and action tickets.
const PAPER := Color("FCFAF1")
const ICE := Color("CDE5FA")
const COBALT := Color("235DA4")
static var _stock: ImageTexture

static func paper(canvas: Control, area: Vector2, number: String) -> void:
	if area.x < 1 or area.y < 1: return
	if not _stock:
		var rng := RandomNumberGenerator.new()
		rng.seed = 32
		var im := Image.create_empty(128,128,false,Image.FORMAT_RGBA8)
		for i in 128:
			for j in 128:
				im.set_pixel(i,j, Color(B_INK, rng.randf_range(0,0.08)))
		_stock = ImageTexture.create_from_image(im)
	canvas.draw_rect(Rect2(Vector2.ZERO,area),PAPER)
	print_photo(canvas,2,Rect2(Vector2.ZERO,area),0.80)
	var w := area.x
	var h := area.y
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(0,h*0.78),Vector2(w,h*0.44),area,Vector2(0,h) ]),Color(ICE,0.38))
	var font := GameConfig.display_font
	var span := font.get_string_size(number,HORIZONTAL_ALIGNMENT_LEFT,-1,128).x
	canvas.draw_set_transform(Vector2(w*0.035,h*0.69),0,Vector2(w*0.93/maxf(span,1),h*0.006))
	canvas.draw_string(font,Vector2.ZERO,number,HORIZONTAL_ALIGNMENT_LEFT,-1,128,Color("fffaf0bd"))
	canvas.draw_set_transform(Vector2.ZERO)
	canvas.draw_rect(Rect2(0,0,142,47),PAPER)
	canvas.draw_rect(Rect2(0,h-40,w,40),Color(PAPER,0.94))
	canvas.draw_texture_rect(_stock,Rect2(Vector2.ZERO,area),true)
	for i in 3:
		canvas.draw_line(Vector2(w*0.56+i*9,h),Vector2(w*0.70+i*9,h*0.89),COBALT,3,true)


static func ticket(btn: Button, idx: int, featured := false, art := -1) -> void:
	var stock: Color = COBALT if featured else (PAPER if art >= 0 or idx % 2 == 0 else ICE)
	var ink: Color = PAPER if featured else B_INK
	for key: String in ["normal","hover","pressed","disabled"]:
		var box := b_box(stock if key == "normal" else stock.darkened(0.09 if key == "hover" else 0.18),6,2)
		box.content_margin_bottom = 8
		btn.add_theme_stylebox_override(key,box)
	for key: String in ["font_color","font_hover_color","font_pressed_color","font_disabled_color"]:
		btn.add_theme_color_override(key,ink)
	btn.add_theme_constant_override("outline_size",0)
	btn.set_meta("icon_color",ink)
	btn.draw.connect(func() -> void:
		var w := btn.size.x
		var h := btn.size.y
		if art >= 0:
			var photo_h := maxf(0,h-120)
			if photo_h>20:
				print_photo(btn,art,Rect2(3,3,w-6,photo_h),0.42 if btn.disabled else 1.0)
				var tear := PackedVector2Array([Vector2(3,photo_h+4)])
				for j in 41:
					tear.append(Vector2(3+(w-6)*j/40.0,photo_h-4-j*0.33-absf(sin(j*13.3))*6))
				tear.append(Vector2(w-3,photo_h+4))
				btn.draw_colored_polygon(tear,box_color(btn))
		var tint := Color(PAPER if art>=0 else ink,0.8 if art>=0 else 0.44)
		for i in 3:
			btn.draw_line(Vector2(w-42+i*10,24),Vector2(w-30+i*10,6),tint,5,true)
		if h >= 100:
			btn.draw_rect(Rect2(4,4,40,32),stock)
			btn.draw_string(GameConfig.display_font,Vector2(12,30),"%02d" % (idx+1),HORIZONTAL_ALIGNMENT_LEFT,-1,22,Color(ink,0.72))
		btn.draw_line(Vector2(8,h-6),Vector2(w-8,h-6),Color(ink,0.36),2)
	)

const PRINT_SHEET := preload("res://assets/poster.png")
static var _prints: Dictionary = {}

static func box_color(btn: Button) -> Color:
	var key := "disabled" if btn.disabled else ("pressed" if btn.button_pressed else ("hover" if btn.is_hovered() else "normal"))
	return (btn.get_theme_stylebox(key) as StyleBoxFlat).bg_color


static func poster(which: int) -> AtlasTexture:
	if not _prints.has(which):
		var tex := AtlasTexture.new()
		tex.atlas = PRINT_SHEET
		var half := PRINT_SHEET.get_size()*0.5
		tex.region = Rect2(Vector2(which%2,which/2)*half+Vector2(2,2),half-Vector2(4,4))
		tex.filter_clip = true
		_prints[which] = tex
	return _prints[which]


static func print_photo(c: Control, which: int, rect: Rect2, alpha := 1.0, focus := 0.5) -> void:
	if rect.size.x<=0 or rect.size.y<=0: return
	var src := poster(which).region
	var crop := rect.size*minf(src.size.x/rect.size.x,src.size.y/rect.size.y)
	src.position += (src.size-crop)*Vector2(focus,0.39)
	src.size = crop
	c.draw_texture_rect_region(PRINT_SHEET,rect,src,Color(1,1,1,alpha))


static func montage(c: Control, which: int, opacity: float, inset := 0.0) -> void:
	c.draw.connect(func() -> void:
		print_photo(c,which,Rect2(Vector2.ZERO,c.size).grow(-inset),opacity)
	)

static func _press_feedback(button: Button) -> void:
	button.button_down.connect(func() -> void: button.self_modulate = Color("d6e6f6"))
	button.button_up.connect(func() -> void: button.self_modulate = Color.WHITE)
	button.visibility_changed.connect(func() -> void: button.self_modulate = Color.WHITE)


static func pulse(duration_ms: int = 32) -> void:
	if not OS.has_feature("mobile"): return
	var cfg := ConfigFile.new()
	cfg.load("user://touch.cfg")
	if not cfg.get_value("touch","vibrate",true): return
	var level := clampi(int(cfg.get_value("touch","level",2)),0,3)
	if level > 0: Input.vibrate_handheld(roundi(duration_ms * float([0,0.55,1,1.5][level])))


static func transition(owner: Control, path: String, tip: String) -> void:
	if owner.has_meta("transition"): return
	owner.set_meta("transition",true)
	var cover := ColorRect.new()
	cover.color = B_INK
	owner.add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var lbl := make_b_label(tip,25,PAPER,true)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cover.add_child(lbl)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.modulate.a = 0
	await cover.create_tween().tween_property(cover,"modulate:a",1.0,0.15).finished
	if owner.get_tree().change_scene_to_file(path) != OK:
		cover.queue_free()
		owner.remove_meta("transition")

static func haptics_on() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load("user://touch.cfg") != OK or bool(cfg.get_value("touch","vibrate",true))


static func switch_haptics() -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://touch.cfg")
	var enabled := not haptics_on()
	cfg.set_value("touch","vibrate",enabled)
	if enabled and cfg.get_value("touch","level",2)==0: cfg.set_value("touch","level",2)
	cfg.save("user://touch.cfg")
	pulse()
