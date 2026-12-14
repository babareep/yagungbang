class_name ScorebugStatusWidget
extends Control
## 3D 인게임 상단 스코어버그용 B/S/O LED 신호등 & 1·2·3루 미니 다이아몬드 위젯.

var balls: int = 0
var strikes: int = 0
var outs: int = 0
var bases: Array[bool] = [false, false, false]


func _ready() -> void:
	custom_minimum_size = Vector2(144.0, 38.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_status(b: int, s: int, o: int, base_arr: Array[bool]) -> void:
	balls = b
	strikes = s
	outs = o
	bases = base_arr.duplicate()
	queue_redraw()


func _draw() -> void:
	var font: Font = get_theme_default_font()
	# 좌측: B / S / O 도트
	var rows: Array[Dictionary] = [
		{"lbl": "B", "val": balls, "max": 3, "col": Color(0.24, 0.92, 0.45, 1.0), "y": 9.0},
		{"lbl": "S", "val": strikes, "max": 2, "col": Color(1.0, 0.82, 0.18, 1.0), "y": 20.0},
		{"lbl": "O", "val": outs, "max": 2, "col": Color(1.0, 0.28, 0.28, 1.0), "y": 31.0},
	]
	for r: Dictionary in rows:
		var y: float = size.y * 0.5 + (float(r["y"]) - 20.0) * 1.6
		if font != null:
			draw_string(font, Vector2(2.0, y + 4.0), String(r["lbl"]), HORIZONTAL_ALIGNMENT_LEFT, 14.0, 15, Color(0.85, 0.90, 0.98, 0.9))
		var max_n: int = int(r["max"])
		var cur_n: int = int(r["val"])
		var active_col: Color = r["col"] as Color
		for i: int in range(max_n):
			var cx: float = 20.0 + float(i) * 16.0
			var on: bool = (i < cur_n)
			draw_circle(Vector2(cx, y), 5.5, active_col if on else Color(0.22, 0.28, 0.38, 0.65))
			if on:
				draw_arc(Vector2(cx, y), 4.4, 0.0, TAU, 12, Color.WHITE, 1.0, true)

	# 우측: 미니 다이아몬드 (1·2·3루)
	var center: Vector2 = Vector2(109.0, size.y * 0.5 + 6)
	var d: float = 16.0
	var base_pts: Array[Vector2] = [
		center + Vector2(d, 0.0),  # 1루
		center + Vector2(0.0, -d), # 2루
		center + Vector2(-d, 0.0), # 3루
	]
	for idx: int in range(3):
		var occ: bool = (idx < bases.size()) and bases[idx]
		_draw_diamond(base_pts[idx], 8.0, Color(1.0, 0.86, 0.20, 1.0) if occ else Color(0.20, 0.26, 0.36, 0.78))


func _draw_diamond(c: Vector2, r: float, col: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array([
		c + Vector2(0.0, -r),
		c + Vector2(r, 0.0),
		c + Vector2(0.0, r),
		c + Vector2(-r, 0.0),
	])
	draw_colored_polygon(pts, col)
	var outline: PackedVector2Array = pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, Color(1.0, 1.0, 1.0, 0.7), 1.1, true)
