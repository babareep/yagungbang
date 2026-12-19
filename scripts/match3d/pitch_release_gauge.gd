class_name PitchReleaseGauge
extends Control
## 레퍼런스 이미지 1 스타일 곡선 아크(Arc) 구속·릴리즈 정밀 타이밍 게이지.
## 한 번 누르면 바늘이 왔다갔다하고, 다시 누르면 멈춘 자리(power)가 구속을, 빨간 존과의 거리가 정확도를 정한다.

const SPEED_NORMAL: float = 1.9 # 1초에 게이지를 훑는 횟수
const SPEED_MATCH: float = 2.25
const SPEED_HARD: float = 2.4

signal release_completed(accuracy: float, grade_label: String)

var _is_charging: bool = false
var _progress: float = 0.0
var _direction: float = 1.0
var _charge_speed: float = SPEED_NORMAL
var _target_zone: float = 0.80
var power: float = 0.80 # 마지막으로 멈춘 자리 (0 = 가장 느림, 1 = 가장 빠름)
var _last_accuracy: float = -1.0
var _last_grade: String = ""
var _display_speed_kmh: float = 148.0


func _ready() -> void:
	custom_minimum_size = Vector2(210.0, 92.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_expected_speed(kmh: float) -> void:
	_display_speed_kmh = kmh
	queue_redraw()


func start_charge(speed: float = SPEED_NORMAL) -> void:
	_charge_speed = speed
	_is_charging = true
	_progress = 0.0
	_direction = 1.0
	_last_accuracy = -1.0
	_last_grade = ""
	queue_redraw()


func release_hint() -> String:
	var ms := roundi((power-_target_zone)*_direction*1000.0/maxf(0.01,_charge_speed))
	if absf(power-_target_zone)<=0.05: return "정확"
	return ("빠름" if ms<0 else "늦음")+" %dms"%absi(ms)

func release_pitch() -> void:
	if not _is_charging:
		return
	_is_charging = false
	power = _progress
	var err: float = absf(_progress - _target_zone)
	var acc: float = clampf(1.0 - (err / 0.34), 0.05, 1.0)
	var grade: String = "너무 셈" if _progress > _target_zone else "너무 약함"
	if err <= 0.05: # 빨간 구간
		grade = "완벽"
	elif acc >= PitchAndBatPhysics.GOOD_RELEASE:
		grade = "좋음"
	_last_accuracy = acc
	_last_grade = grade
	queue_redraw()
	release_completed.emit(acc, grade)


func cancel_charge() -> void:
	_is_charging = false
	_progress = 0.0
	_last_accuracy = -1.0
	_last_grade = ""
	queue_redraw()


func is_charging() -> bool:
	return _is_charging


func _process(delta: float) -> void:
	if not _is_charging:
		return
	_progress += _direction * _charge_speed * delta
	if _progress >= 1.0:
		_progress = 1.0
		_direction = -1.0
	elif _progress <= 0.0:
		_progress = 0.0
		_direction = 1.0
	queue_redraw()


func _draw() -> void:
	var center: Vector2 = Vector2(size.x * 0.5, size.y + 34.0)
	var radius: float = 96.0
	var start_deg: float = -132.0
	var end_deg: float = -48.0

	# 검은 반투명 곡선 아크 트랙
	draw_arc(center, radius, deg_to_rad(start_deg), deg_to_rad(end_deg), 32, Color(0.06, 0.08, 0.12, 0.84), 15.0, true)
	# GOOD 구간(노랑) & PERFECT 구간(빨강)
	var g_start: float = lerpf(start_deg, end_deg, 0.68)
	var g_end: float = lerpf(start_deg, end_deg, 0.92)
	var p_start: float = lerpf(start_deg, end_deg, 0.75)
	var p_end: float = lerpf(start_deg, end_deg, 0.85)
	draw_arc(center, radius, deg_to_rad(g_start), deg_to_rad(g_end), 12, Color(0.98, 0.80, 0.16, 0.95), 13.0, true)
	draw_arc(center, radius, deg_to_rad(p_start), deg_to_rad(p_end), 8, Color(0.95, 0.22, 0.18, 0.98), 14.0, true)

	# 움직이는 흰색 타이밍 바늘
	var needle_t: float = _progress if _is_charging else (power if _last_accuracy >= 0.0 else 0.0)
	var needle_rad: float = deg_to_rad(lerpf(start_deg, end_deg, needle_t))
	var p_in: Vector2 = center + Vector2(cos(needle_rad), sin(needle_rad)) * (radius - 11.0)
	var p_out: Vector2 = center + Vector2(cos(needle_rad), sin(needle_rad)) * (radius + 11.0)
	draw_line(p_in, p_out, Color.WHITE, 3.6, true)

	# 아크 아래 구속 숫자 / 판정 텍스트
	var font: Font = get_theme_default_font()
	if font != null and _display_speed_kmh > 0.0: # 0 = 구속 표시가 필요 없는 훈련(헬스)
		var shown: float = _progress if _is_charging else (power if _last_accuracy >= 0.0 else _target_zone)
		var live_kmh: int = int(round(_display_speed_kmh + PitchAndBatPhysics.power_velocity_offset(shown)))
		var label_txt: String = str(live_kmh) if (_is_charging or _last_grade.is_empty()) else "%d %s" % [live_kmh, _last_grade]
		draw_string(font, Vector2(size.x * 0.5 - 50.0, size.y - 12.0), label_txt, HORIZONTAL_ALIGNMENT_CENTER, 100.0, 19, Color(1.0, 0.84, 0.28, 1.0))
