class_name BaseDiamondWidget
extends Control
## 레퍼런스 이미지 1 & 2 우측 중하단 스타일: 4-마름모 베이스 다이아몬드(1B / 2B / 3B / 홈) 주자 현황 위젯.

signal base_tapped(base: int) # 투구 중 주자가 있는 루를 누르면 견제

var throw_enabled: bool = false
var selected: int = 0
var targets: Array[int] = []


func set_throw_mode(options: Array[int]) -> void:
	targets = options
	throw_enabled = not options.is_empty()
	selected = 0
	mouse_filter = MOUSE_FILTER_STOP if throw_enabled or pickoff_enabled else MOUSE_FILTER_IGNORE
	offset_top = -111 if throw_enabled else -54
	offset_bottom = 111 if throw_enabled else 66
	queue_redraw()


var bases: Array[bool] = [false, false, false]
var pickoff_enabled: bool = false:
	set(v):
		pickoff_enabled = v
		mouse_filter = Control.MOUSE_FILTER_STOP if v or throw_enabled else Control.MOUSE_FILTER_IGNORE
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
	if throw_enabled:
		spots = [c + Vector2(68, 0), c - Vector2(0, 62), c - Vector2(68, 0), c + Vector2(0, 62)]
	var best: int = 0
	for i: int in range(spots.size()):
		if (throw_enabled or bases[i]) and pos.distance_to(spots[i]) < (47.0 if throw_enabled else 60.0) and (best == 0 or pos.distance_to(spots[i]) < pos.distance_to(spots[best - 1])):
			best = i + 1
	return best


func _gui_input(event: InputEvent) -> void:
	if not (pickoff_enabled or throw_enabled):
		return
	if event is InputEventScreenTouch:
		if not event.pressed:
			return
	elif event is InputEventMouseButton:
		if event.device == InputEvent.DEVICE_ID_EMULATION or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
			return
	else:
		return
	accept_event()
	var base: int = base_at(event.position)
	if base > 0:
		if throw_enabled:
			selected = base
			queue_redraw()
		base_tapped.emit(base)


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var cx: float = size.x * 0.5
	var cy: float = size.y * 0.5
	var dx: float = 48.0
	var dy: float = 25.0

	if throw_enabled:
		draw_string(font, Vector2(0, 12), "송구할 베이스", HORIZONTAL_ALIGNMENT_CENTER, size.x, 19, Color.WHITE)
		var offsets: Array[Vector2] = [Vector2(68, 0), Vector2(0, -62), Vector2(-68, 0), Vector2(0, 62)]
		for i: int in range(4):
			var pos: Vector2 = size * 0.5 + offsets[i]
			var active: bool = selected == i + 1
			draw_circle(pos, 35, Color("ffd061") if active else Color("102035ed"))
			draw_arc(pos, 34, 0, TAU, 40, Color("53ecff") if targets.has(i + 1) else Color("8899aa"), 3, true)
			draw_string(font, pos + Vector2(-32, 8), ["1루", "2루", "3루", "홈"][i], HORIZONTAL_ALIGNMENT_CENTER, 64, 22, Color.BLACK if active else Color.WHITE)
		return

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
