class_name BaseDiamondWidget
extends Control
## 레퍼런스 이미지 1 & 2 우측 중하단 스타일: 4-마름모 베이스 다이아몬드(1B / 2B / 3B / 홈) 주자 현황 위젯.

signal base_tapped(base: int) # 투구 중 주자가 있는 루를 누르면 견제

var throw_enabled: bool = false
var selected: int = 0
var suggested := 0
var targets: Array[int] = []


func set_throw_mode(options: Array[int]) -> void:
	targets = options
	throw_enabled = not options.is_empty()
	selected = 0
	_sync_input()
	queue_redraw()


const LIVE_CELL := Vector2(132, 110)
signal runner_ordered(go: bool, runner_id: int)
var selected_runner := -1
var _coach := false


func set_runner_control(on: bool) -> void:
	_coach = on
	selected_runner = -1
	_sync_input()
	queue_redraw()


func _sync_input() -> void:
	mouse_filter = MOUSE_FILTER_STOP if _coach or pickoff_enabled or throw_enabled else MOUSE_FILTER_IGNORE
var live: bool = false
var relay_enabled: bool = false # 외야로 나간 공은 중계 야수에게도 던질 수 있다
const RELAY: int = 5
var runners: Array[Array] = [] # [위치(0=홈, 1.5=1·2루 사이), 주력, 달리는 중인지]


## 타구가 살아 있는 동안은 오른쪽 아래로 옮겨 크게 보여준다
## 공격 때는 오른쪽 아래에 진루·귀루 버튼이 있어서 왼쪽 아래에 둔다
var left_controls := false
func set_live(on: bool, right_side: bool = true) -> void:
	live = on
	if left_controls: right_side = not right_side
	runners.clear()
	anchor_left = 1.0 if (right_side if on else left_controls) else 0.0
	anchor_right = anchor_left
	offset_left = (-404.0 if right_side else 24.0) if on else (-228.0 if left_controls else 14.0)
	offset_right = (-14.0 if right_side else 414.0) if on else (-14.0 if left_controls else 228.0)
	offset_top = -335.0 if on else -175.0
	if not on:
		set_runner_control(false)
		relay_enabled = false
		set_throw_mode([])
	queue_redraw()


func set_runners(list: Array[Array]) -> void:
	runners = list
	if selected_runner != -1 and not runners.any(func(r: Array) -> bool: return r.size() > 3 and r[3] == selected_runner):
		selected_runner = -1
	queue_redraw()


func _relay_spot() -> Vector2:
	return size * 0.5 + Vector2(-145, 97)


## 큰 판에서 루 한 칸의 가운데
func live_cell(base: int) -> Vector2:
	return size * 0.5 + [Vector2(LIVE_CELL.x, 0.0), Vector2(0.0, -LIVE_CELL.y), Vector2(-LIVE_CELL.x, 0.0), Vector2(0.0, LIVE_CELL.y)][base - 1]


var bases: Array[bool] = [false, false, false]
var pickoff_enabled: bool = false:
	set(v):
		pickoff_enabled = v
		_sync_input()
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
			if throw_enabled and pos.distance_to(live_cell(base)) <= 76.0:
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
	if not (pickoff_enabled or throw_enabled or _coach):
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
	if _coach:
		for button: Dictionary in _faces():
			if button.pos.distance_to(event.position) <= 41:
				selected_runner = button.id
				runner_ordered.emit(button.go, selected_runner)
				queue_redraw()
				break
		return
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


func _runner_pos(at: float) -> Vector2:
	var leg := floori(at)
	return live_cell(4 if leg == 0 else leg).lerp(live_cell(leg % 4 + 1), at - leg)


# 주자의 출발 루는 끝까지 유지된다. 같은 구간에 둘이 들어와도 단추는 겹치지 않는다.
func _faces() -> Array[Dictionary]:
	var faces: Array[Dictionary] = []
	var used := {}
	for r in runners:
		if r.size() < 6:
			continue
		var leg := clampi(ceili(r[0]) - 1, 0, 3)
		if not r[2]:
			leg = clampi(floori(r[0]), 0, 3)
		while used.has(leg) and used.size() < 4:
			leg = posmod(leg - 1, 4)
		used[leg] = true
		var offset := _runner_pos(leg + 0.5) - size * 0.5
		faces.append({"go": not r[2] or r[5] or (r.size() > 6 and r[6]), "id": r[3], "name": r[4], "pos": size * 0.5 + offset * Vector2(1.77, 1.78), "at": _runner_pos(r[0])})
	return faces


func _text(font: Font, pos: Vector2, value: String, px: int, ink: Color = Color.WHITE) -> void:
	var origin := pos + Vector2(-75, px * 0.35)
	draw_string_outline(font, origin, value, HORIZONTAL_ALIGNMENT_CENTER, 150, px, 5, Color("09172a"))
	draw_string(font, origin, value, HORIZONTAL_ALIGNMENT_CENTER, 150, px, ink)


func _draw_live(font: Font) -> void:
	var mid := size * 0.5
	var corners := PackedVector2Array([live_cell(4), live_cell(1), live_cell(2), live_cell(3), live_cell(4)])
	draw_polyline(corners, Color("071526bb"), 10, true)
	draw_polyline(corners, Color.WHITE, 4, true)
	for base in [1, 2, 3, 4]:
		var c := live_cell(base)
		var color := Color("ffce41") if selected == base else (Color("55edff") if targets.has(base) else Color.WHITE)
		if throw_enabled:
			if selected == 0 and suggested == base:
				draw_arc(c, 41, 0, TAU, 32, Color("ffda76"), 3, true)
			draw_circle(c, 36, Color("102134cc"))
			draw_arc(c, 36, 0, TAU, 32, color, 3, true)
			_text(font, c, ["1B", "2B", "3B", "홈"][base - 1], 23, color)
		else:
			var bag := PackedVector2Array([c + Vector2.UP * 16, c + Vector2.RIGHT * 16, c + Vector2.DOWN * 16, c + Vector2.LEFT * 16])
			draw_colored_polygon(bag, color)
			bag.append(bag[0])
			draw_polyline(bag, Color("283648"), 2, true)
	if relay_enabled:
		draw_circle(_relay_spot(), 39, Color("102134ef"))
		_text(font, _relay_spot(), "중계", 22, Color.GOLD if selected == RELAY else Color.CYAN)
	for r in runners:
		var pos := _runner_pos(r[0])
		var back: bool = r.size() >= 6 and r[5]
		var tint := Color("ffc04a") if back else Color("32e9e0")
		if _coach and r.size()>=8 and r[2]:
			var target := int(r[7])
			var dest := corners[target]
			var anchor := corners[clampi(ceili(r[0]) if not back else floori(r[0]),0,4)]
			draw_dashed_line(pos,anchor,tint,4.0,8.0)
			if anchor!=dest: draw_dashed_line(anchor,dest,tint,4.0,8.0)
			draw_arc(dest,21,0,TAU,32,tint,4,true)
		draw_circle(pos, 13, Color("0a1b33"))
		draw_circle(pos, 9, tint)
		if r[2]:
			var leg := clampi(floori(r[0]), 0, 3)
			var dir := corners[leg].direction_to(corners[leg + 1]) * (-1.0 if back else 1.0)
			var tip := pos + dir * 30
			var arrow := PackedVector2Array([tip - dir.rotated(0.75) * 14, tip, tip - dir.rotated(-0.75) * 14])
			draw_polyline(arrow, Color("081932"), 10, true)
			draw_polyline(arrow, tint, 5, true)
	if not _coach:
		return
	var who := ""
	for face in _faces():
		var p: Vector2 = face.pos
		var active: bool = face.id == selected_runner
		var edge := Color("ffdc43") if active else Color.WHITE
		draw_line(p, face.at, Color(edge, 0.75), 2, true)
		draw_circle(p, 34, Color("101c32f5"))
		draw_arc(p, 33, 0, TAU, 40, edge, 4 if active else 2, true)
		draw_circle(p + Vector2(0, -4), 16, Color("efb583"))
		draw_arc(p + Vector2(0, -8), 13, PI, TAU, 20, Color("428aea"), 12, true)
		draw_line(p + Vector2(-17, -9), p + Vector2(22, -9), Color("71adff"), 6, true)
		for x in [-5, 6]:
			draw_circle(p + Vector2(x, -2), 2, Color("121b2c"))
		_text(font, p + Vector2(0, 18), "타자" if face.id == 0 else "%d루" % face.id, 17, edge)
		if active:
			who = "대기" if face.go else "진루 중"
			for r in runners:
				if r.size() >= 6 and r[3] == face.id and r[2]:
					who = "귀루 중" if r[5] else ("강제 진루" if face.go else "진루 중")
	_text(font, mid, who if who else "눌러 전환", 20, Color.GOLD if who else Color.WHITE)
