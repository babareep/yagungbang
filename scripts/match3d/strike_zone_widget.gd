class_name StrikeZoneWidget
extends Control
## 스트라이크 존 + 타자 PCI 정밀 커서 + 투구 목표 코스 지정 + 착탄 피드백 캔버스.

signal pitch_target_changed(target_norm: Vector2)
signal swing_tapped(target_norm: Vector2)
signal swing_checked
signal swing_started

enum ZoneMode {
	BATTING,
	PITCHING,
}

var mode: ZoneMode = ZoneMode.BATTING
var pci_alpha: float = 1.0 # 타격 원 진하기. 공이 다가올수록 1로 간다
var pci_norm: Vector2 = Vector2.ZERO
var pci_radius_norm: float = 0.40
var pitch_target_norm: Vector2 = Vector2(0.45, -0.55)
var command_radius_norm: float = 0.35 # 공이 들어갈 제구 범위
var show_ball_marker: bool = false
var zone_heat: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]) # 존 9칸에 이 투수가 던진 정도 0~1 (heat_cell 순서: 높은 줄부터, x가 작은 쪽부터)
const HEAT_MAX_ALPHA: float = 0.45 # 가장 진해도 뒤가 비쳐 보인다
const READ_HEAT: float = 0.7 # 이만큼 진한 칸은 빨간 테두리: 타자가 노리고 있다
var show_command_range: bool = true # 던지기 전 조준할 때만 주황 제구 범위를 보인다
var ball_zone_norm: Vector2 = Vector2.ZERO
var ball_marker_progress: float = 0.0
var last_pitch_result_norm: Vector2 = Vector2.ZERO
var show_last_pitch_result: bool = false
var last_pitch_was_strike: bool = true

var aim_enabled: bool = true:
	set(value):
		aim_enabled = value
		if not value:
			_touch_id = -1
const FLICK_PX: float = 22.0
var flick_distance := FLICK_PX

var swing_direction: Vector2 = Vector2.ZERO
var mitt: Vector2 = Vector2.INF
var mitt_radius: float = 0.3
var preview_break := Vector2.ZERO
var preview_on := true
var _stroke := Vector2.ZERO

func _drag_swing(offset: Vector2) -> void:
	if _stroke.length()>=flick_distance and offset.length()<flick_distance*0.45:
		_touch_id = -1
		swing_checked.emit()
		return
	if offset.length()>_stroke.length():
		if _stroke.length()<flick_distance and offset.length()>=flick_distance: _tap_wait = 0.105
		_stroke = offset

var _tap_wait: float = 0.0
var _touch_id: int = -1
var _touch_start: Vector2
var _aim_start: Vector2
var _dragging_target: bool = false


func _ready() -> void:
	var prefs := ConfigFile.new()
	if prefs.load("user://touch.cfg")==OK:
		preview_on = bool(prefs.get_value("touch","preview",true))
		flick_distance = clampf(float(prefs.get_value("touch","flick",FLICK_PX)),14,32)
	custom_minimum_size = Vector2(210.0, 252.0)
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_mode(new_mode: ZoneMode) -> void:
	_touch_id = -1
	mode = new_mode
	show_ball_marker = false
	queue_redraw()


func set_pci(new_pci_norm: Vector2, new_radius_norm: float) -> void:
	pci_norm = Vector2(clampf(new_pci_norm.x, -1.35, 1.35), clampf(new_pci_norm.y, -1.35, 1.35))
	pci_radius_norm = clampf(new_radius_norm, 0.16, 0.65)
	queue_redraw()


func set_pitch_target(target_norm: Vector2) -> void:
	pitch_target_norm = Vector2(clampf(target_norm.x, -1.35, 1.35), clampf(target_norm.y, -1.35, 1.35))
	pitch_target_changed.emit(pitch_target_norm)
	queue_redraw()


## 존 안 공의 칸 번호(0~8), 존 밖이면 -1. 투수·타자 화면이 좌우로 뒤집혀도 같은 칸을 가리킨다
static func heat_cell(n: Vector2) -> int:
	if absf(n.x) > 1.0 or absf(n.y) > 1.0:
		return -1
	return mini(int((1.0 - n.y) * 1.5), 2) * 3 + mini(int((n.x + 1.0) * 1.5), 2)


## 칸 번호의 존 좌표 가운데
static func heat_cell_center(i: int) -> Vector2:
	return Vector2(-2.0 / 3.0 + (i % 3) * 2.0 / 3.0, 2.0 / 3.0 - (i / 3) * 2.0 / 3.0)


func set_command_radius(radius_norm: float) -> void:
	command_radius_norm = radius_norm
	queue_redraw()


func update_live_ball(zone_norm: Vector2, progress_01: float) -> void:
	show_ball_marker = true
	ball_zone_norm = zone_norm
	ball_marker_progress = clampf(progress_01, 0.0, 1.0)
	queue_redraw()


func show_pitch_result(zone_norm: Vector2, is_strike: bool) -> void:
	show_ball_marker = false
	show_last_pitch_result = true
	last_pitch_result_norm = zone_norm
	last_pitch_was_strike = is_strike
	queue_redraw()


func clear_markers() -> void:
	_touch_id = -1
	swing_direction = Vector2.ZERO
	show_ball_marker = false
	show_last_pitch_result = false
	queue_redraw()


func _get_zone_rect() -> Rect2:
	var pad_x: float = size.x * 0.17
	var pad_y: float = size.y * 0.17
	return Rect2(Vector2(pad_x, pad_y), Vector2(size.x - pad_x * 2.0, size.y - pad_y * 2.0))


## 투수 시점은 홈플레이트를 반대편에서 보므로 좌우가 뒤집힌다.
func _view_side() -> float:
	return -1.0 if mode == ZoneMode.PITCHING else 1.0


func norm_to_local(norm_pos: Vector2) -> Vector2:
	var r: Rect2 = _get_zone_rect()
	var center: Vector2 = r.get_center()
	# UI Y축은 아래가 +이므로, 정규화 Y(+1=높은 코스)를 위로 반전한다.
	return Vector2(
		center.x + norm_pos.x * _view_side() * (r.size.x * 0.5),
		center.y - norm_pos.y * (r.size.y * 0.5)
	)


func local_to_norm_unclamped(local_pos: Vector2) -> Vector2:
	var r: Rect2 = _get_zone_rect()
	var center: Vector2 = r.get_center()
	var nx: float = (local_pos.x - center.x) / maxf(r.size.x * 0.5, 1.0) * _view_side()
	var ny: float = -(local_pos.y - center.y) / maxf(r.size.y * 0.5, 1.0)
	return Vector2(nx, ny)


func _local_to_norm(local_pos: Vector2) -> Vector2:
	return local_to_norm_unclamped(local_pos).clampf(-1.35, 1.35)


# 타격 때는 화면 전체, 투구 때는 존 양옆 빈 공간도 터치 패드로 쓴다. 버튼은 가리지 않는다.
func _has_point(point: Vector2) -> bool:
	if mode == ZoneMode.BATTING:
		return true # 화면 아무 데나 눌러도 스윙
	var area: Rect2 = Rect2(Vector2.ZERO, size)
	if mode == ZoneMode.PITCHING and aim_enabled:
		area = area.grow_individual(215, 70, 190, 145)
	return area.has_point(point)


func swing_pending() -> bool:
	return mode == ZoneMode.BATTING and _touch_id >= 0


func _process(delta: float) -> void:
	if swing_pending():
		_tap_wait -= delta
		if _tap_wait <= 0:
			_finish_swing(_stroke)


## 존을 직접 눌렀으면 그 자리를, 빈 곳을 눌렀으면 타자가 알아서 공을 겨눈다
func _aimed() -> bool:
	return Rect2(Vector2.ZERO, size).has_point(_touch_start)


func _finish_swing(offset: Vector2) -> void:
	_touch_id = -1
	swing_direction = Vector2.ZERO
	if offset.length() >= flick_distance:
		var angle := snappedf(Vector2(offset.x, -offset.y).angle(), PI / 4.0)
		swing_direction = Vector2.from_angle(angle).round().normalized()
	swing_tapped.emit(pci_norm if _aimed() else Vector2.INF)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var is_touch_ev: bool = event is InputEventScreenTouch or event is InputEventScreenDrag
	var is_mouse_ev: bool = event is InputEventMouseButton or event is InputEventMouseMotion
	if not is_touch_ev and not is_mouse_ev:
		return

	if mode == ZoneMode.BATTING:
		if event is InputEventScreenTouch:
			var tap: InputEventScreenTouch = event
			if tap.pressed and _touch_id == -1:
				_touch_id = tap.index
				_touch_start = tap.position
				_stroke = Vector2.ZERO
				_tap_wait = 0.09
				swing_started.emit()
				if _aimed():
					set_pci(_local_to_norm(tap.position), pci_radius_norm)
			elif not tap.pressed and tap.index == _touch_id:
				if tap.canceled:
					_touch_id = -1
				else:
					_drag_swing(tap.position-_touch_start)
					if _touch_id>=0: _finish_swing(tap.position-_touch_start)
			accept_event()
		elif event is InputEventScreenDrag and event.index == _touch_id:
			var offset: Vector2 = event.position - _touch_start
			if _aimed() and offset.length() < flick_distance:
				set_pci(_local_to_norm(event.position), pci_radius_norm)
			_drag_swing(offset)
		elif event is InputEventMouseButton:
			var mb: InputEventMouseButton = event
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed and _touch_id == -1:
					_touch_id = 999
					_touch_start = mb.position
					_stroke = Vector2.ZERO
					_tap_wait = 0.09
					swing_started.emit()
					if _aimed():
						set_pci(_local_to_norm(mb.position), pci_radius_norm)
				elif not mb.pressed and _touch_id == 999:
					_drag_swing(mb.position-_touch_start)
					if _touch_id>=0: _finish_swing(mb.position-_touch_start)
				accept_event()
		elif event is InputEventMouseMotion:
			var mm: InputEventMouseMotion = event
			if _touch_id == 999:
				var offset_m: Vector2 = mm.position - _touch_start
				_drag_swing(offset_m)
			elif _touch_id == -1 and InputModeManager.is_kbm() and Rect2(Vector2.ZERO, size).has_point(mm.position):
				set_pci(_local_to_norm(mm.position), pci_radius_norm)
		return

	if not aim_enabled:
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.pressed and _touch_id == -1:
			_touch_id = touch.index
			_touch_start = touch.position
			_aim_start = pitch_target_norm
			_dragging_target = false
		elif not touch.pressed and touch.index == _touch_id:
			if not touch.canceled and not _dragging_target and Rect2(Vector2.ZERO, size).has_point(touch.position):
				set_pitch_target(_local_to_norm(touch.position))
			_touch_id = -1
	elif event is InputEventScreenDrag and event.index == _touch_id:
		var delta: Vector2 = event.position - _touch_start
		if delta.length() >= 5.0 or _dragging_target:
			_dragging_target = true
			set_pitch_target(_local_to_norm(norm_to_local(_aim_start) + delta))
	elif event is InputEventMouseButton:
		var pmb: InputEventMouseButton = event
		if pmb.button_index == MOUSE_BUTTON_LEFT:
			if pmb.pressed and _touch_id == -1:
				_touch_id = 999
				_touch_start = pmb.position
				_aim_start = pitch_target_norm
				_dragging_target = false
				if Rect2(Vector2.ZERO, size).has_point(pmb.position):
					set_pitch_target(_local_to_norm(pmb.position))
			elif not pmb.pressed and _touch_id == 999:
				if not _dragging_target and Rect2(Vector2.ZERO, size).has_point(pmb.position):
					set_pitch_target(_local_to_norm(pmb.position))
				_touch_id = -1
	elif event is InputEventMouseMotion and _touch_id == 999:
		var pmm: InputEventMouseMotion = event
		var delta_m: Vector2 = pmm.position - _touch_start
		if delta_m.length() >= 4.0 or _dragging_target:
			_dragging_target = true
			set_pitch_target(_local_to_norm(norm_to_local(_aim_start) + delta_m))


func _draw() -> void:
	var zone_rect: Rect2 = _get_zone_rect()
	# 레퍼런스 이미지 1 스타일: 은은한 반투명 존 + 네 모서리 L자 흰색 브래킷
	draw_rect(zone_rect, Color(0.05, 0.08, 0.14, 0.16), true)
	var b_len: float = 18.0
	var b_col: Color = Color(1.0, 1.0, 1.0, 0.92)
	draw_line(zone_rect.position, zone_rect.position + Vector2(b_len, 0.0), b_col, 2.5)
	draw_line(zone_rect.position, zone_rect.position + Vector2(0.0, b_len), b_col, 2.5)
	draw_line(Vector2(zone_rect.end.x, zone_rect.position.y), Vector2(zone_rect.end.x - b_len, zone_rect.position.y), b_col, 2.5)
	draw_line(Vector2(zone_rect.end.x, zone_rect.position.y), Vector2(zone_rect.end.x, zone_rect.position.y + b_len), b_col, 2.5)
	draw_line(Vector2(zone_rect.position.x, zone_rect.end.y), Vector2(zone_rect.position.x + b_len, zone_rect.end.y), b_col, 2.5)
	draw_line(Vector2(zone_rect.position.x, zone_rect.end.y), Vector2(zone_rect.position.x, zone_rect.end.y - b_len), b_col, 2.5)
	draw_line(zone_rect.end, zone_rect.end - Vector2(b_len, 0.0), b_col, 2.5)
	draw_line(zone_rect.end, zone_rect.end - Vector2(0.0, b_len), b_col, 2.5)

	for i: int in range(9):
		if zone_heat[i] > 0.02:
			var c: Vector2 = heat_cell_center(i)
			var cell := Rect2(norm_to_local(c - Vector2.ONE / 3.0), Vector2.ZERO).expand(norm_to_local(c + Vector2.ONE / 3.0))
			draw_rect(cell, Color(1.0, 0.42, 0.18, HEAT_MAX_ALPHA * zone_heat[i]), true)
			if zone_heat[i] >= READ_HEAT: # 상대 타자가 노리는 칸
				draw_rect(cell.grow(-2.0), Color(1.0, 0.2, 0.2, 0.9), false, 3.0)
	var grid_col: Color = Color(1.0, 1.0, 1.0, 0.14)
	for i: int in [1, 2]:
		var x: float = zone_rect.position.x + zone_rect.size.x * (float(i) / 3.0)
		var y: float = zone_rect.position.y + zone_rect.size.y * (float(i) / 3.0)
		draw_line(Vector2(x, zone_rect.position.y), Vector2(x, zone_rect.end.y), grid_col, 1.0)
		draw_line(Vector2(zone_rect.position.x, y), Vector2(zone_rect.end.x, y), grid_col, 1.0)

	# 직전 투구 착탄 마커
	if show_last_pitch_result:
		var rp: Vector2 = norm_to_local(last_pitch_result_norm)
		var col := Color(0.98, 0.32, 0.28, 0.48) if last_pitch_was_strike else Color(0.25, 0.72, 1.0, 0.88)
		draw_circle(rp, 5.5 if last_pitch_was_strike else 8.5, col)
		if last_pitch_was_strike:
			draw_arc(rp, 6.5, 0.0, TAU, 20, Color(1,1,1,0.55), 1.0, true)
		else:
			draw_arc(rp, 10.0, 0.0, TAU, 20, Color.WHITE, 1.5, true)

	if mode == ZoneMode.BATTING:
		# 정밀 타격 커서 (PCI) 그리기
		var pci_px: Vector2 = norm_to_local(pci_norm)
		var rx: float = pci_radius_norm * (zone_rect.size.x * 0.5)
		var ry: float = pci_radius_norm * (zone_rect.size.y * 0.5)
		# 타격 원은 배경에 묻히지 않게 불투명하게 그린다
		var a: float = pci_alpha
		_draw_ellipse_outline(pci_px, Vector2(rx, ry) * PitchAndBatPhysics.CONTACT_LIMIT, Color(1, 1, 1, a), 2.4)
		_draw_ellipse_outline(pci_px, Vector2(rx, ry), Color(1.0, 0.86, 0.22, a), 3.5)
		_draw_ellipse_outline(pci_px, Vector2(rx * 0.46, ry * 0.46), Color(1.0, 0.45, 0.15, a), 3.0)
		draw_circle(pci_px + Vector2(-rx * 0.25, 0.0), 3.5, Color(1.0, 0.92, 0.4, a))
		draw_circle(pci_px, 5.0, Color(1.0, 0.35, 0.2, a))
		draw_circle(pci_px + Vector2(rx * 0.25, 0.0), 3.5, Color(1.0, 0.92, 0.4, a))

		if swing_direction != Vector2.ZERO:
			var axis := Vector2(swing_direction.x, -swing_direction.y)
			var tip := pci_px + axis * 38
			draw_line(pci_px, tip, Color.GOLD, 4, true)
			draw_line(tip, tip - axis.rotated(0.55) * 13, Color.GOLD, 4, true)
			draw_line(tip, tip - axis.rotated(-0.55) * 13, Color.GOLD, 4, true)

		if show_ball_marker:
			var bp: Vector2 = norm_to_local(ball_zone_norm)
			var shrink_r: float = lerpf(28.0, 9.0, ball_marker_progress)
			var alpha: float = lerpf(0.25, 0.95, ball_marker_progress)
			draw_arc(bp, shrink_r, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, alpha), 2.2, true)
			if ball_marker_progress > 0.65:
				draw_circle(bp, 5.0, Color(1.0, 0.95, 0.4, alpha))
	else:
		if mitt.is_finite():
			var pocket := norm_to_local(mitt)
			var radii := zone_rect.size * 0.5 * mitt_radius
			_draw_ellipse_outline(pocket, radii, Color("062234"), 7)
			_draw_ellipse_outline(pocket, radii, Color("62ffdc"), 4)
			draw_circle(pocket, 4, Color("62ffdc"))
		# 레퍼런스 이미지 1 스타일: 투구 목표 코스 주황 원(제구 범위, 이 안 어딘가로 들어간다) + 중앙 십자(+)
		if not show_command_range:
			return
		var tp: Vector2 = norm_to_local(pitch_target_norm)
		if preview_on and preview_break.length()>0.005:
			var start := tp+Vector2(0, -88)
			var bend := Vector2(-preview_break.x*_view_side(),preview_break.y).limit_length(0.8)*56
			for i in range(1,10):
				var t := i/10.0
				draw_circle(start.lerp(tp,t)+bend*4*t*(1-t),2.6,Color("a1f4ffe0"))
		var range_px: Vector2 = zone_rect.size * 0.5 * command_radius_norm
		draw_set_transform(tp, 0.0, Vector2(1.0, range_px.y / range_px.x))
		draw_circle(Vector2.ZERO, range_px.x, Color(0.95, 0.52, 0.18, 0.22))
		draw_set_transform(Vector2.ZERO)
		_draw_ellipse_outline(tp, range_px, Color(1.0, 0.62, 0.22, 0.95), 2.6)
		draw_line(tp + Vector2(-7.0, 0.0), tp + Vector2(7.0, 0.0), Color.WHITE, 1.8)
		draw_line(tp + Vector2(0.0, -7.0), tp + Vector2(0.0, 7.0), Color.WHITE, 1.8)


func _draw_ellipse_outline(center: Vector2, radii: Vector2, col: Color, width: float) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	var steps: int = 32
	for i: int in range(steps + 1):
		var a: float = TAU * float(i) / float(steps)
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_polyline(pts, col, width, true)
