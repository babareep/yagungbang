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
	queue_redraw()


const LIVE_CELL: Vector2 = Vector2(92.0, 62.0) # 인플레이 때 마름모 한 칸의 반폭·반높이
var live: bool = false
var relay_enabled: bool = false # 외야로 나간 공은 중계 야수에게도 던질 수 있다
const RELAY: int = 5
var runners: Array[Array] = [] # [위치(0=홈, 1.5=1·2루 사이), 주력, 달리는 중인지]


## 타구가 살아 있는 동안은 오른쪽 아래로 옮겨 크게 보여준다
## 공격 때는 오른쪽 아래에 진루·귀루 버튼이 있어서 왼쪽 아래에 둔다
func set_live(on: bool, right_side: bool = true) -> void:
	live = on
	runners.clear()
	anchor_left = 1.0 if on and right_side else 0.0
	anchor_right = anchor_left
	offset_left = (-404.0 if right_side else 24.0) if on else 14.0
	offset_right = (-14.0 if right_side else 414.0) if on else 228.0
	offset_top = -335.0 if on else -175.0
	if not on:
		relay_enabled = false
		set_throw_mode([])
	queue_redraw()


func set_runners(list: Array[Array]) -> void:
	runners = list
	queue_redraw()


func _relay_spot() -> Vector2:
	return size * 0.5 + Vector2(-LIVE_CELL.x * 1.62, LIVE_CELL.y * 1.5)


## 큰 판에서 루 한 칸의 가운데
func live_cell(base: int) -> Vector2:
	return size * 0.5 + [Vector2(LIVE_CELL.x, 0.0), Vector2(0.0, -LIVE_CELL.y), Vector2(-LIVE_CELL.x, 0.0), Vector2(0.0, LIVE_CELL.y)][base - 1]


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
	if live:
		if throw_enabled and relay_enabled and pos.distance_to(_relay_spot()) < 46.0:
			return RELAY
		for base: int in [1, 2, 3, 4]:
			var d: Vector2 = (pos - live_cell(base)).abs() / LIVE_CELL
			if throw_enabled and d.x + d.y <= 1.08:
				return base
		return 0
	var c: Vector2 = size * 0.5
	var spots: Array[Vector2] = [c + Vector2(48.0, 0.0), c + Vector2(0.0, -25.0), c + Vector2(-48.0, 0.0)]
	var best: int = 0
	for i: int in range(spots.size()):
		if bases[i] and pos.distance_to(spots[i]) < 60.0 and (best == 0 or pos.distance_to(spots[i]) < pos.distance_to(spots[best - 1])):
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

	if live:
		_draw_live(font)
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


func _draw_live(font: Font) -> void:
	for base: int in [1, 2, 3, 4]:
		var c: Vector2 = live_cell(base)
		var half: Vector2 = LIVE_CELL - Vector2(4.0, 3.0)
		var pts: PackedVector2Array = [c - Vector2(0.0, half.y), c + Vector2(half.x, 0.0), c + Vector2(0.0, half.y), c - Vector2(half.x, 0.0)]
		var picked: bool = selected == base
		draw_colored_polygon(pts, Color(0.95, 0.72, 0.20, 0.92) if picked else Color(0.05, 0.12, 0.14, 0.42)) # 판 뒤의 선수가 비쳐 보이게
		pts.append(pts[0])
		var target: bool = targets.has(base)
		draw_polyline(pts, Color("53ecff") if target else Color(0.92, 0.95, 0.98, 0.75), 5.0 if target else 2.0, true)
		draw_string(font, c + Vector2(-40.0, 10.0), ["1B", "2B", "3B", "홈"][base - 1], HORIZONTAL_ALIGNMENT_CENTER, 80.0, 28, Color.BLACK if picked else Color("ffe08a"))
	if relay_enabled:
		var picked: bool = selected == RELAY
		draw_circle(_relay_spot(), 40.0, Color(0.95, 0.72, 0.20, 0.92) if picked else Color(0.05, 0.12, 0.14, 0.82))
		draw_arc(_relay_spot(), 40.0, 0.0, TAU, 40, Color("53ecff"), 3.0, true)
		draw_string(font, _relay_spot() + Vector2(-40.0, 9.0), "중계", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 24, Color.BLACK if picked else Color("ffe08a"))
	# 주자: 달리는 동안은 판의 바깥 변을 따라가고, 멈추면 그 루 칸 안에 선다
	var mid: Vector2 = size * 0.5
	var corners: Array[Vector2] = [mid + Vector2(0.0, LIVE_CELL.y * 2.0), mid + Vector2(LIVE_CELL.x * 2.0, 0.0), mid - Vector2(0.0, LIVE_CELL.y * 2.0), mid - Vector2(LIVE_CELL.x * 2.0, 0.0)]
	for r: Array in runners:
		var from: int = floori(r[0])
		var pos: Vector2 = corners[from % 4].lerp(corners[(from + 1) % 4], r[0] - from) if r[2] else live_cell(from)
		draw_circle(pos, 19.0, Color("1f6fd6") if r[2] else Color("e8f4ff"))
		draw_arc(pos, 19.0, 0.0, TAU, 32, Color.WHITE, 2.5, true)
		var ink: Color = Color.WHITE if r[2] else Color("12324f")
		draw_circle(pos - Vector2(0.0, 5.0), 5.0, ink)
		draw_circle(pos + Vector2(0.0, 8.0), 7.5, ink)
		if r[2]:
			draw_string_outline(font, pos + Vector2(-24.0, 38.0), str(r[1]), HORIZONTAL_ALIGNMENT_CENTER, 48.0, 20, 6, Color("07182e"))
			draw_string(font, pos + Vector2(-24.0, 38.0), str(r[1]), HORIZONTAL_ALIGNMENT_CENTER, 48.0, 20, Color.WHITE)
