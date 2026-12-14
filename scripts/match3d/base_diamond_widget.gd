class_name BaseDiamondWidget
extends Control
## 레퍼런스 이미지 1 & 2 우측 중하단 스타일: 4-마름모 베이스 다이아몬드(1B / 2B / 3B / 홈) 주자 현황 위젯.

var bases: Array[bool] = [false, false, false]


func _ready() -> void:
	custom_minimum_size = Vector2(210.0, 118.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_bases(new_bases: Array[bool]) -> void:
	bases = new_bases.duplicate()
	queue_redraw()


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var cx: float = size.x * 0.5
	var cy: float = size.y * 0.5
	var dx: float = 48.0
	var dy: float = 25.0

	var cells: Array[Dictionary] = [
		{"c": Vector2(cx, cy - dy), "lbl": "2B", "occ": bases.size() > 1 and bases[1]},
		{"c": Vector2(cx + dx, cy), "lbl": "1B", "occ": bases.size() > 0 and bases[0]},
		{"c": Vector2(cx - dx, cy), "lbl": "3B", "occ": bases.size() > 2 and bases[2]},
		{"c": Vector2(cx, cy + dy), "lbl": "홈", "occ": false},
	]
	for item: Dictionary in cells:
		var c: Vector2 = item["c"] as Vector2
		var occ: bool = bool(item["occ"])
		var pts: PackedVector2Array = PackedVector2Array([
			c + Vector2(0.0, -23.0),
			c + Vector2(44.0, 0.0),
			c + Vector2(0.0, 23.0),
			c + Vector2(-44.0, 0.0),
		])
		var fill: Color = Color(0.95, 0.66, 0.16, 0.85) if occ else Color(0.10, 0.16, 0.18, 0.64)
		draw_colored_polygon(pts, fill)
		var out: PackedVector2Array = pts.duplicate()
		out.append(pts[0])
		draw_polyline(out, Color(1.0, 0.94, 0.65, 0.95) if occ else Color(0.92, 0.95, 0.98, 0.72), 1.6, true)
		if font != null:
			draw_string(font, c + Vector2(-20.0, 5.0), String(item["lbl"]), HORIZONTAL_ALIGNMENT_CENTER, 40.0, 12, Color.WHITE)
