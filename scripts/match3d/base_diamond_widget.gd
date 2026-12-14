class_name BaseDiamondWidget
extends Control
## 레퍼런스 이미지 1 & 2 우측 중하단 스타일: 4-마름모 베이스 다이아몬드(1B / 2B / 3B / 홈) 주자 현황 위젯.

signal base_tapped(base: int) # 투구 중 주자가 있는 루를 누르면 견제

var bases: Array[bool] = [false, false, false]
var pickoff_enabled: bool = false:
	set(v):
		pickoff_enabled = v
		mouse_filter = Control.MOUSE_FILTER_STOP if v else Control.MOUSE_FILTER_IGNORE
		queue_redraw()


func _ready() -> void:
	custom_minimum_size = Vector2(210.0, 118.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_bases(new_bases: Array[bool]) -> void:
	bases = new_bases.duplicate()
	queue_redraw()


## 누른 곳에서 가장 가까운, 주자가 있는 루 (너무 멀면 0)
func base_at(pos: Vector2) -> int:
	var c: Vector2 = size * 0.5
	var spots: Array[Vector2] = [c + Vector2(48.0, 0.0), c + Vector2(0.0, -25.0), c + Vector2(-48.0, 0.0)]
	var best: int = 0
	for i: int in range(3):
		if bases[i] and pos.distance_to(spots[i]) < 60.0 and (best == 0 or pos.distance_to(spots[i]) < pos.distance_to(spots[best - 1])):
			best = i + 1
	return best


func _gui_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if not pickoff_enabled or mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var base: int = base_at(mb.position)
	if base > 0:
		base_tapped.emit(base)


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
			draw_string(font, c + Vector2(-20.0, 5.0), "견제" if occ and pickoff_enabled else String(item["lbl"]), HORIZONTAL_ALIGNMENT_CENTER, 40.0, 12, Color.WHITE)
