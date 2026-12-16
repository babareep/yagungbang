class_name YagungbangLogo
extends Control
## 야구공 로고: 크림 공 + 빨간 실밥 + 비스듬한 남색 띠 위 노란 "야궁빵". 작게 쓸 땐 show_word = false.

@export var show_word: bool = true


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var k: float = minf(size.x, size.y) / 200.0
	var o: Vector2 = (size - Vector2(200, 200) * k) / 2.0
	var ink: Color = UiThemeHelper.B_INK
	draw_circle(o + Vector2(100, 106) * k, 90 * k, ink) # 그림자
	draw_circle(o + Vector2(100, 100) * k, 90 * k, UiThemeHelper.B_CREAM)
	draw_arc(o + Vector2(100, 100) * k, 90 * k, 0.0, TAU, 64, ink, maxf(2.0, 8 * k), true)
	for side: float in [1.0, -1.0]:
		_seam(o, k, side)
	if not show_word:
		return
	draw_set_transform(o + Vector2(100, 100) * k, deg_to_rad(-8.0))
	var band: Rect2 = Rect2(Vector2(-114, -30) * k, Vector2(228, 60) * k)
	var sb: StyleBoxFlat = UiThemeHelper.b_box(UiThemeHelper.B_CARD, roundi(12 * k), maxi(2, roundi(6 * k)))
	sb.set_border_width_all(maxi(2, roundi(5 * k)))
	sb.border_width_bottom = sb.border_width_top + maxi(2, roundi(6 * k))
	draw_style_box(sb, band)
	var font: Font = GameConfig.display_font
	var fs: int = maxi(8, roundi(46 * k))
	var w: float = font.get_string_size("야궁빵", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var base: Vector2 = Vector2(-w / 2.0, font.get_ascent(fs) / 2.0 - 4 * k)
	draw_string_outline(font, base, "야궁빵", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, roundi(6 * k)), ink)
	draw_string(font, base, "야궁빵", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiThemeHelper.B_YELLOW)
	draw_set_transform(Vector2.ZERO)


## 실밥 한 줄: 공 안쪽으로 휜 곡선과 그 위의 짧은 바늘땀
func _seam(o: Vector2, k: float, side: float) -> void:
	var x0: float = 100.0 - 52.0 * side
	var x1: float = 100.0 - 18.0 * side
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(25):
		var t: float = i / 24.0
		var p: Vector2 = Vector2(x0, 26).bezier_interpolate(Vector2(x1, 64), Vector2(x1, 136), Vector2(x0, 174), t)
		pts.append(o + p * k)
	var red: Color = UiThemeHelper.B_RED
	draw_polyline(pts, red, maxf(1.0, 3 * k), true)
	for i: int in range(2, 23, 2):
		var dir: Vector2 = (pts[i + 1] - pts[i - 1]).normalized().orthogonal()
		draw_line(pts[i] - dir * 6 * k, pts[i] + dir * 6 * k, red, maxf(1.0, 3 * k), true)
