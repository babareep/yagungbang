class_name KboRadarChart
extends Control
## 선수 능력치(0~100)를 다각형 레이더 차트로 시각화하는 2D Control 노드 (다크 글로우 테마).

@export var labels: PackedStringArray = PackedStringArray(["컨택", "파워", "선구", "주루", "수비", "클러치"])
@export var values: PackedFloat32Array = PackedFloat32Array([75.0, 80.0, 70.0, 65.0, 72.0, 78.0])
@export var max_value: float = 100.0
@export var fill_color: Color = Color(0.20, 0.72, 1.0, 0.36)
@export var stroke_color: Color = Color(0.45, 0.90, 1.0, 0.98)
@export var grid_color: Color = Color(0.65, 0.80, 1.0, 0.18)


func set_stat_data(new_labels: PackedStringArray, new_values: PackedFloat32Array) -> void:
	labels = new_labels
	values = new_values
	queue_redraw()


func _draw() -> void:
	var count: int = mini(labels.size(), values.size())
	if count < 3:
		return
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.32

	# 원형 다크 백플레이트
	draw_circle(center, radius + 4.0, Color(0.04, 0.08, 0.15, 0.65))

	# 배경 동심 다각형 그리드 (4단계)
	for ring: int in range(1, 5):
		var r: float = radius * (float(ring) / 4.0)
		var ring_pts: PackedVector2Array = PackedVector2Array()
		for i: int in range(count):
			var angle: float = -PI * 0.5 + TAU * float(i) / float(count)
			ring_pts.append(center + Vector2(cos(angle), sin(angle)) * r)
		ring_pts.append(ring_pts[0])
		draw_polyline(ring_pts, grid_color, 1.2 if ring == 4 else 1.0, true)

	# 축선, 데이터 다각형, 꼭짓점 포인트 & 수치 라벨
	var poly: PackedVector2Array = PackedVector2Array()
	var font: Font = get_theme_default_font()
	for i: int in range(count):
		var angle: float = -PI * 0.5 + TAU * float(i) / float(count)
		var dir: Vector2 = Vector2(cos(angle), sin(angle))
		draw_line(center, center + dir * radius, grid_color, 1.0, true)
		var ratio: float = clampf(values[i] / maxf(max_value, 1.0), 0.0, 1.0)
		poly.append(center + dir * (radius * ratio))
		if font != null:
			var label_pos: Vector2 = center + dir * (radius + 17.0) - Vector2(46.0, -6.0)
			label_pos.x = clampf(label_pos.x,0,maxf(0,size.x-92))
			draw_string(font, label_pos, "%s %d" % [labels[i], int(round(values[i]))], HORIZONTAL_ALIGNMENT_CENTER, 92.0, 19 if size.x >= 320 else 16, Color(0.92, 0.96, 1.0, 0.94))

	draw_colored_polygon(poly, fill_color)
	var outline: PackedVector2Array = poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, stroke_color, 2.2, true)
	for pt: Vector2 in poly:
		draw_circle(pt, 3.6, Color(1.0, 0.88, 0.30, 0.98))
