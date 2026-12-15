class_name ResponsiveLayout
extends RefCounted
## 다양한 화면 비율(16:9, 20:9 모바일 와이드, 4:3 태블릿, 세로 모드 등)과 해상도에 대응하는 유틸리티.

const BASE_SHORT_SIDE: float = 720.0
const MIN_LANDSCAPE_W: int = 900
const MAX_LANDSCAPE_W: int = 1280
const MIN_PORTRAIT_H: int = 900
const MAX_PORTRAIT_H: int = 1440


## 창 크기(win_size)에 맞는 최적의 content_scale_size를 계산한다.
static func calc_scale_target_size(win_size: Vector2i) -> Vector2i:
	if win_size.x <= 0 or win_size.y <= 0:
		return Vector2i(1280, 720)
	var aspect: float = float(win_size.x) / float(win_size.y)
	if aspect >= 1.0:
		# 가로(Landscape): 높이 720 고정. 16:9~21:9는 1280x720 + EXPAND로 가로 확장,
		# 4:3 등 좁은 가로는 기준 폭을 줄여 글자/버튼 축소를 막는다.
		if aspect >= (1280.0 / 720.0) - 0.02:
			return Vector2i(1280, 720)
		var target_w: int = clampi(roundi(BASE_SHORT_SIDE * aspect), MIN_LANDSCAPE_W, MAX_LANDSCAPE_W)
		return Vector2i(target_w, 720)
	# 세로(Portrait): 가로 720 고정. 세로 비율에 맞춰 높이를 늘려 물리적 버튼/글자 크기 유지
	var target_h: int = clampi(roundi(BASE_SHORT_SIDE / maxf(aspect, 0.42)), MIN_PORTRAIT_H, MAX_PORTRAIT_H)
	return Vector2i(720, target_h)


static func apply_viewport_scale(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	# 헤드리스/테스트 환경에서는 창 크기가 0이거나 변경 불필요하므로 스킵
	if DisplayServer.get_name() == "headless":
		return
	var win_size: Vector2i = DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		return
	var target: Vector2i = calc_scale_target_size(win_size)
	if tree.root.content_scale_size != target:
		tree.root.content_scale_size = target


static func viewport_size(ctrl: Control) -> Vector2:
	if ctrl == null or not ctrl.is_inside_tree():
		return Vector2(1280.0, 720.0)
	var vp: Viewport = ctrl.get_viewport()
	if vp == null:
		return Vector2(1280.0, 720.0)
	var sz: Vector2 = vp.get_visible_rect().size
	if sz.x <= 0.0 or sz.y <= 0.0:
		return Vector2(1280.0, 720.0)
	return sz


static func is_portrait(ctrl: Control) -> bool:
	var sz: Vector2 = viewport_size(ctrl)
	return sz.y > sz.x or sz.x < 860.0


static func is_compact(ctrl: Control) -> bool:
	var sz: Vector2 = viewport_size(ctrl)
	return sz.x < 1080.0


static func is_ultrawide(ctrl: Control) -> bool:
	var sz: Vector2 = viewport_size(ctrl)
	return (sz.x / maxf(sz.y, 1.0)) >= 2.0
