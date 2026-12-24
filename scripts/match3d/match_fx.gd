class_name MatchFx
extends Node3D
## 타격·투구 순간의 화면 효과: 공 꼬리, 타구 불꽃, 집중선. 경기와 훈련장이 함께 쓴다.

var _ball_trail: Ribbon = null
const PITCH_TRAIL_HALF: float = FieldTracker3D.BALL_VIS_R * FieldTracker3D.BALL_PLAY_SCALE # 꼬리 굵기 = 화면 공 지름
var _hit_trail: Ribbon = null # 맞은 공 뒤의 꼬리 (투구 꼬리와 같은 모양)
var _hit_last: Vector3 = Vector3.INF
var _flash: ColorRect = null
var _last_pos: Vector3 = Vector3.INF
var _last_side: Vector3 = Vector3.UP
var _lines: Control = null
var _line_alpha: float = 0.0
var _line_color: Color = Color.WHITE
var _line_seed: int = 0


## 두 점을 잇는 선분들을 이어 붙여 서서히 사라지는 띠를 그린다 (배트 궤적, 공 꼬리).
class Ribbon extends MeshInstance3D:
	var life_sec: float = 0.16
	var color: Color = Color.WHITE
	var taper: bool = false # 오래된 쪽이 가늘어지는 혜성 꼬리
	var _pts: Array[Array] = [] # [한쪽 끝, 반대쪽 끝, 나이]

	func _init(col: Color, life: float) -> void:
		color = col
		life_sec = life
		mesh = ImmediateMesh.new()
		top_level = true
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.vertex_color_use_as_albedo = true
		material_override = mat

	func add(a: Vector3, b: Vector3) -> void:
		_pts.append([a, b, 0.0])

	func clear() -> void:
		_pts.clear()
		(mesh as ImmediateMesh).clear_surfaces()

	func _process(delta: float) -> void:
		if _pts.is_empty():
			return
		for p: Array in _pts:
			p[2] = float(p[2]) + delta
		while not _pts.is_empty() and float(_pts[0][2]) >= life_sec:
			_pts.pop_front()
		var im: ImmediateMesh = mesh as ImmediateMesh
		im.clear_surfaces()
		if _pts.size() < 2:
			return
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for p: Array in _pts:
			var fresh: float = 1.0 - float(p[2]) / life_sec
			var a: float = color.a * (sqrt(fresh) if taper else fresh)
			var mid: Vector3 = ((p[0] as Vector3) + (p[1] as Vector3)) * 0.5
			var width: float = fresh if taper else 1.0
			im.surface_set_color(Color(color, a if taper else a * 0.15))
			im.surface_add_vertex(mid.lerp(p[0] as Vector3, width))
			im.surface_set_color(Color(color, a))
			im.surface_add_vertex(mid.lerp(p[1] as Vector3, width))
		im.surface_end()


func _ready() -> void:
	_ball_trail = Ribbon.new(Color(1.0, 0.36, 0.14, 0.25), 0.55) # 옅게: 공이 먼저 보이게
	_ball_trail.taper = true
	add_child(_ball_trail)
	_hit_trail = Ribbon.new(_ball_trail.color, _ball_trail.life_sec)
	_hit_trail.taper = true
	add_child(_hit_trail)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 0 # HUD 글자 아래
	add_child(layer)
	_lines = Control.new()
	_lines.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lines.draw.connect(_draw_lines)
	layer.add_child(_lines)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	layer.add_child(_flash)


func _process(delta: float) -> void:
	if _line_alpha > 0.0:
		_line_alpha = maxf(_line_alpha - delta * 3.2, 0.0)
		_lines.queue_redraw()


## 날아가는 공 뒤에 꼬리를 남긴다. 휘는 모양이 보이도록 화면에서 움직인 방향과 수직으로 편다.
func trail_ball(pos: Vector3, cam: Camera3D) -> void:
	if _last_pos != Vector3.INF:
		var side: Vector3 = (pos - _last_pos).cross(pos - cam.global_position)
		if side.length() > 0.0001:
			_last_side = side.normalized()
	_last_pos = pos
	var half: Vector3 = _last_side * PITCH_TRAIL_HALF # 꼬리 굵기 = 투구 중 공 지름
	_ball_trail.add(pos - half, pos + half)


func clear_trail() -> void:
	_last_pos = Vector3.INF
	_ball_trail.clear()
	_hit_last = Vector3.INF
	_hit_trail.clear()


## 맞은 공의 꼬리. 투구 꼬리처럼 옅은 주황, 굵기는 화면에 그린 공 지름(radius = 지금 공 반지름)
func trail_hit(pos: Vector3, cam: Camera3D, radius: float) -> void:
	var side := Vector3.UP
	if _hit_last != Vector3.INF:
		var s: Vector3 = (pos - _hit_last).cross(pos - cam.global_position)
		if s.length() > 0.0001:
			side = s.normalized()
	_hit_last = pos
	_hit_trail.add(pos - side * radius, pos + side * radius)


## 화면 전체가 번쩍인다 (홈런 타구)
func screen_flash(col: Color, alpha: float) -> void:
	_flash.color = Color(col, alpha)
	var tw := _flash.create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.35).set_ease(Tween.EASE_OUT)


## 화면 가장자리에서 모이는 집중선. 가운데는 비워 공과 존을 가리지 않는다.
func speed_lines(strength: float, col: Color = Color.WHITE) -> void:
	_line_alpha = strength
	_line_color = col
	_line_seed += 1
	_lines.queue_redraw()


func _draw_lines() -> void:
	if _line_alpha <= 0.0:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _line_seed
	var c: Vector2 = _lines.size * 0.5
	var r: float = c.length()
	for i: int in range(44):
		var dir: Vector2 = Vector2.from_angle(TAU * (float(i) + rng.randf()) / 44.0)
		var half_w: Vector2 = dir.orthogonal() * rng.randf_range(3.0, 11.0)
		_lines.draw_colored_polygon(
			PackedVector2Array([c + dir * r * rng.randf_range(0.62, 0.86), c + dir * r * 1.1 + half_w, c + dir * r * 1.1 - half_w]),
			Color(_line_color, _line_alpha * 0.55)
		)


## 밤하늘에서 둥글게 터지는 폭죽
func firework(pos: Vector3, col: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	var dot := SphereMesh.new()
	dot.radius = 0.5
	dot.height = 1.0
	dot.radial_segments = 6
	dot.rings = 3
	dot.material = mat
	var burst := CPUParticles3D.new()
	burst.emitting = false
	burst.position = pos # 트리에 넣기 전에 정해야 그 자리에서 터진다
	burst.mesh = dot
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.amount = 60
	burst.lifetime = 1.3
	burst.spread = 180.0
	burst.gravity = Vector3(0.0, -6.0, 0.0)
	burst.initial_velocity_min = 11.0
	burst.initial_velocity_max = 15.0
	burst.damping_min = 5.0
	burst.damping_max = 7.0
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))
	burst.scale_amount_curve = shrink
	add_child(burst)
	burst.finished.connect(burst.queue_free)
	burst.emitting = true


## 배트에 맞은 자리에서 터지는 불꽃 + 퍼지는 빛. power 0~1
# 불꽃과 섬광은 처음 만든 것을 돌려 쓴다. 매번 새로 만들면 타격 순간 20ms쯤 멈춘다.
var _sparks: CPUParticles3D
var _hit_flash: MeshInstance3D
var _hit_flash_tween: Tween

func impact(pos: Vector3, power: float) -> void:
	var col: Color = Color(1.0, 0.80, 0.25) if power >= 0.7 else Color(1.0, 0.97, 0.85)
	if _sparks == null:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_sparks = CPUParticles3D.new()
		var streak: BoxMesh = BoxMesh.new()
		streak.size = Vector3(0.018, 0.16, 0.018) * FieldTracker3D.BALL_VIS_SCALE # 공 크기와 같은 비율로 작게
		streak.material = mat
		_sparks.mesh = streak
		_sparks.one_shot = true
		_sparks.explosiveness = 1.0
		_sparks.amount = 30
		_sparks.lifetime = 0.32
		_sparks.direction = Vector3(0.0, 0.4, -1.0)
		_sparks.spread = 75.0
		_sparks.particle_flag_align_y = true
		var shrink: Curve = Curve.new()
		shrink.add_point(Vector2(0.0, 1.0))
		shrink.add_point(Vector2(1.0, 0.0))
		_sparks.scale_amount_curve = shrink
		add_child(_sparks)
		_hit_flash = MeshInstance3D.new()
		var sphere: SphereMesh = SphereMesh.new()
		sphere.radius = 0.16 * FieldTracker3D.BALL_VIS_SCALE
		sphere.height = 0.32 * FieldTracker3D.BALL_VIS_SCALE
		_hit_flash.mesh = sphere
		var flash_mat: StandardMaterial3D = mat.duplicate() as StandardMaterial3D
		flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hit_flash.material_override = flash_mat
		add_child(_hit_flash)
	((_sparks.mesh as BoxMesh).material as StandardMaterial3D).albedo_color = col
	# 개수는 바꾸지 않고(바꾸면 버퍼를 다시 만든다) 세기는 속도와 크기로 낸다
	_sparks.initial_velocity_min = lerpf(2.0, 4.0, power) * FieldTracker3D.BALL_VIS_SCALE
	_sparks.initial_velocity_max = lerpf(4.0, 9.0, power) * FieldTracker3D.BALL_VIS_SCALE
	_sparks.scale_amount_min = lerpf(0.5, 1.0, power)
	_sparks.global_position = pos
	_sparks.restart()
	var flash_mat: StandardMaterial3D = _hit_flash.material_override as StandardMaterial3D
	flash_mat.albedo_color = Color(col, 0.9)
	_hit_flash.global_position = pos
	_hit_flash.scale = Vector3.ONE
	_hit_flash.visible = true
	if _hit_flash_tween != null and _hit_flash_tween.is_valid():
		_hit_flash_tween.kill()
	_hit_flash_tween = _hit_flash.create_tween().set_parallel(true)
	_hit_flash_tween.tween_property(_hit_flash, "scale", Vector3.ONE * lerpf(1.8, 3.2, power), 0.16).set_ease(Tween.EASE_OUT)
	_hit_flash_tween.tween_property(flash_mat, "albedo_color:a", 0.0, 0.16)
	_hit_flash_tween.chain().tween_callback(_hit_flash.hide)
