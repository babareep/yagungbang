class_name DiamondPitchButton
extends Button
## 마름모(다이아몬드) 타일 형태의 구종 선택 버튼.
## 인접한 마름모가 빈틈없이 맞물려 배치되어도 _has_point()로 정확한 마름모 내부만 터치/클릭 판정한다.

const TILE_PALETTE: Array[Color] = [
	Color("0f7c75"), # 청록
	Color("164b78"), # 딥블루
	Color("0f6852"), # 딥그린
	Color("1b2b3d"), # 차콜네이비
	Color("47362b"), # 브론즈
	Color("176c7d"), # 오션틸
]

var pitch_name: String = ""
var grade_letter: String = "B"
var grade_color: Color = Color("6df07f")
var tile_color: Color = Color("0f7c75")
var icon_kind: String = ""
var hotkey_text: String = ""
var hotkey_index: int = 1
var is_selected: bool = false


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	var empty: StyleBoxEmpty = StyleBoxEmpty.new()
	for st: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(st, empty)
	# Button.text 호환을 유지하면서 기본 라벨 렌더링은 숨기고 _draw()에서 직접 그린다
	for col_key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color", "font_focus_color"]:
		add_theme_color_override(col_key, Color(0.0, 0.0, 0.0, 0.0))


func setup(p_name: String, letter: String, g_col: Color, idx: int) -> void:
	pitch_name = p_name
	text = p_name
	grade_letter = letter
	grade_color = g_col
	icon_kind = ""
	hotkey_index = idx + 1
	hotkey_text = str(hotkey_index) if hotkey_index <= 9 else ""
	tile_color = TILE_PALETTE[idx % TILE_PALETTE.size()]
	queue_redraw()


func setup_action(label: String, icon_name: String, hk: String, col: Color) -> void:
	pitch_name = label
	text = label
	icon_kind = icon_name
	hotkey_text = hk
	tile_color = col
	queue_redraw()


func set_selected(sel: bool) -> void:
	is_selected = sel
	queue_redraw()


func _has_point(point: Vector2) -> bool:
	var c: Vector2 = size * 0.5
	if c.x <= 1.0 or c.y <= 1.0:
		return false
	return absf(point.x - c.x) / c.x + absf(point.y - c.y) / c.y <= 1.0


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	var cx: float = w * 0.5
	var cy: float = h * 0.5
	var inset: float = 2.0
	var pts: PackedVector2Array = PackedVector2Array([
		Vector2(cx, inset),
		Vector2(w - inset, cy),
		Vector2(cx, h - inset),
		Vector2(inset, cy),
	])

	var fill: Color = tile_color
	var border: Color = Color("e3ddd0")
	var border_w: float = 2.6
	if disabled:
		fill = Color(0.10, 0.14, 0.20, 0.72)
		border = Color(0.45, 0.52, 0.62, 0.55)
	elif is_selected:
		fill = tile_color.lightened(0.24)
		border = Color("ffd64f")
		border_w = 4.2
	elif is_hovered():
		fill = tile_color.lightened(0.12)
		border = Color.WHITE
		border_w = 3.0

	draw_colored_polygon(pts, fill)

	# 상단 반사 광택(타일 질감)
	var shine: PackedVector2Array = PackedVector2Array([
		Vector2(cx, inset + 3.0),
		Vector2(w - inset - 4.0, cy),
		Vector2(cx, cy + 4.0),
		Vector2(inset + 4.0, cy),
	])
	draw_colored_polygon(shine, Color(1.0, 1.0, 1.0, 0.12 if not disabled else 0.04))

	# 마름모 외곽 테두리
	var outline: PackedVector2Array = PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]])
	draw_polyline(outline, border, border_w, true)

	# 텍스트 (단축키 / 아이콘 또는 구종명 / 등급)
	var text_col: Color = Color.WHITE if not disabled else Color(0.65, 0.70, 0.78, 0.75)
	if InputModeManager.is_kbm() and GameConfig.show_hotkey_hints and not hotkey_text.is_empty():
		var hk_y: float = cy - h * 0.24 if not icon_kind.is_empty() else cy - h * 0.21
		draw_string(GameConfig.ui_font, Vector2(0.0, hk_y), hotkey_text, HORIZONTAL_ALIGNMENT_CENTER, w, 13, Color(1.0, 0.92, 0.62, 0.92))

	if not icon_kind.is_empty():
		var tex: Texture2D = UiIcons.get_icon(icon_kind)
		if tex != null:
			var isz: float = clampf(h * 0.26, 26.0, 34.0)
			draw_texture_rect(tex, Rect2(cx - isz * 0.5, cy - isz * 0.68, isz, isz), false, text_col)
		var lbl_size: int = 18 if pitch_name.length() <= 3 else 15
		draw_string(GameConfig.display_font, Vector2(6.0, cy + h * 0.23), pitch_name, HORIZONTAL_ALIGNMENT_CENTER, w - 12.0, lbl_size, text_col)
	else:
		var name_font_size: int = 16 if pitch_name.length() <= 3 else (14 if pitch_name.length() <= 5 else 12)
		draw_string(GameConfig.ui_font, Vector2(4.0, cy + 2.0), pitch_name, HORIZONTAL_ALIGNMENT_CENTER, w - 8.0, name_font_size, text_col)
		var g_col: Color = grade_color if not disabled else Color(0.6, 0.65, 0.72, 0.65)
		draw_string(GameConfig.display_font, Vector2(0.0, cy + minf(29.0, h * 0.25)), grade_letter, HORIZONTAL_ALIGNMENT_CENTER, w, 24, g_col)
