class_name MobileSafeAreaHelper
extends RefCounted
## 모바일(Android/iOS) 노치·펀치홀·다이나믹 아일랜드 안전 영역(Safe Area) 자동 여백 적용 유틸리티.


static func apply_safe_margins(container: Control, base_left: float = 10.0, base_right: float = 10.0, base_top: float = 8.0, base_bottom: float = 8.0) -> void:
	if container == null:
		return
	var win_size: Vector2i = DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		container.offset_left = base_left
		container.offset_right = -base_right
		container.offset_top = base_top
		container.offset_bottom = -base_bottom
		return

	var safe: Rect2i = DisplayServer.get_display_safe_area()
	var vp_size: Vector2 = container.get_viewport_rect().size
	if safe.size.x <= 0 or safe.size.y <= 0 or vp_size.x <= 0.0 or vp_size.y <= 0.0:
		container.offset_left = base_left
		container.offset_right = -base_right
		container.offset_top = base_top
		container.offset_bottom = -base_bottom
		return

	var scale_x: float = vp_size.x / float(win_size.x)
	var scale_y: float = vp_size.y / float(win_size.y)
	var inset_l: float = maxf(0.0, float(safe.position.x) * scale_x)
	var inset_t: float = maxf(0.0, float(safe.position.y) * scale_y)
	var inset_r: float = maxf(0.0, float(win_size.x - (safe.position.x + safe.size.x)) * scale_x)
	var inset_b: float = maxf(0.0, float(win_size.y - (safe.position.y + safe.size.y)) * scale_y)

	container.offset_left = base_left + inset_l
	container.offset_right = -(base_right + inset_r)
	container.offset_top = base_top + inset_t
	container.offset_bottom = -(base_bottom + inset_b)
