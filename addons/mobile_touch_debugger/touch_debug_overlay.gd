class_name MobileTouchDebugOverlay
extends Control
## 모바일 터치 입력 디버거 오버레이 (터치 포인트, 드래그 궤적, 해상도/FPS 실시간 표시).

var debug_enabled: bool = false:
	set(value):
		debug_enabled = value
		visible = value
		queue_redraw()

var _active_touches: Dictionary = {}
var _touch_trails: Dictionary = {}
var _status_label: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = debug_enabled

	_status_label = Label.new()
	_status_label.position = Vector2(12.0, 68.0)
	_status_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.65, 0.95))
	_status_label.add_theme_font_size_override("font_size", 13)
	add_child(_status_label)


func _input(event: InputEvent) -> void:
	if not debug_enabled:
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed:
			_active_touches[touch.index] = touch.position
			_touch_trails[touch.index] = PackedVector2Array([touch.position])
		else:
			_active_touches.erase(touch.index)
			_touch_trails.erase(touch.index)
		queue_redraw()
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		_active_touches[drag.index] = drag.position
		var trail: PackedVector2Array = _touch_trails.get(drag.index, PackedVector2Array()) as PackedVector2Array
		trail.append(drag.position)
		if trail.size() > 28:
			trail = trail.slice(trail.size() - 28)
		_touch_trails[drag.index] = trail
		queue_redraw()


func _process(_delta: float) -> void:
	if not debug_enabled or _status_label == null:
		return
	var vp_size: Vector2 = get_viewport_rect().size
	_status_label.text = "[TOUCH DEBUG] FPS: %d | VP: %dx%d | Active Touches: %d" % [
		Engine.get_frames_per_second(),
		int(vp_size.x),
		int(vp_size.y),
		_active_touches.size(),
	]


func _draw() -> void:
	if not debug_enabled:
		return
	for idx_variant: Variant in _touch_trails.keys():
		var trail: PackedVector2Array = _touch_trails[idx_variant] as PackedVector2Array
		if trail.size() >= 2:
			draw_polyline(trail, Color(0.25, 0.95, 0.65, 0.75), 2.5, true)
	for idx_variant: Variant in _active_touches.keys():
		var pos: Vector2 = _active_touches[idx_variant] as Vector2
		draw_arc(pos, 26.0, 0.0, TAU, 24, Color(1.0, 0.85, 0.2, 0.9), 2.5, true)
		draw_circle(pos, 5.0, Color(1.0, 0.3, 0.3, 0.95))
