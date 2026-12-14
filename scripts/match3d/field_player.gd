class_name FieldPlayer
extends CharacterVisualSlot
## 타구가 살아 있는 동안 구장을 뛰어다니는 야수·주자. 움직이면 달리고, 멈추면 공을 본다.

static var focus: Vector3 = Vector3.ZERO # 공의 위치

const ACT_SEC: Dictionary = {"throw": 0.55, "catch": 0.5, "dive": 1.5, "slide": 1.3}

var is_runner: bool = false
var _last: Vector3 = Vector3.INF
var _stride: float = 0.0
var _act: String = ""
var _act_time: float = 0.0


static func create(runner: bool, primary: Color, accent: Color, number: int) -> FieldPlayer:
	var p := FieldPlayer.new()
	p.is_runner = runner
	p.configure(CharacterRole.BATTER if runner else CharacterRole.PITCHER, primary, accent, false, number)
	p.scale = Vector3.ONE * 1.55 # 멀리서도 동작이 보이게 크게 그린다
	return p


func rebuild_visual() -> void:
	super()
	_is_idling = false
	if _bat_pivot != null:
		_bat_pivot.hide()


## kind: throw, catch, dive, slide
func act(kind: String, toward: Vector3 = Vector3.INF) -> void:
	if _act == kind:
		return
	_act = kind
	_act_time = 0.0
	if toward != Vector3.INF:
		_face(toward - global_position)


func _face(dir: Vector3) -> void:
	if Vector2(dir.x, dir.z).length() > 0.05:
		rotation.y = atan2(dir.x, dir.z)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or _skeleton == null:
		_last = Vector3.INF
		return
	var step: Vector3 = global_position - _last if _last != Vector3.INF else Vector3.ZERO
	_last = global_position
	step.y = 0.0
	var tilt: float = 0.0
	if _act != "":
		_act_time += delta
		if _act_time >= ACT_SEC[_act]:
			_act = ""
	var running: bool = step.length() > 0.004 and step.length() < 3.0
	if running and _act != "throw":
		_face(step)
	match _act:
		"throw":
			_apply_pose(_throw_pose(_act_time / 0.55))
		"catch":
			_apply_pose(_make_pose(0.0, Vector3.ZERO, Vector3(-4.0, 0.0, 0.0), Vector2(0.0, -14.0), Vector3(-12.0, 0.0, 12.0), Vector3(12.0, 0.0, -12.0), Vector3(0.10, 0.36, 0.14), Vector3(-0.02, 0.30, 0.14)))
		"dive":
			tilt = 78.0 * _fall(_act_time, 1.5)
			_apply_pose(_make_pose(0.0, Vector3.ZERO, Vector3.ZERO, Vector2(0.0, -30.0), Vector3(14.0, 0.0, 10.0), Vector3(-4.0, 0.0, -10.0), Vector3(0.12, 0.42, 0.08), Vector3(-0.18, 0.30, 0.06)))
		"slide":
			tilt = -62.0 * _fall(_act_time, 1.3)
			_apply_pose(_make_pose(0.0, Vector3.ZERO, Vector3(24.0, 0.0, 0.0), Vector2(0.0, 20.0), Vector3(-34.0, 0.0, 6.0), Vector3(4.0, 0.0, -14.0), Vector3(0.24, 0.16, -0.06), Vector3(-0.22, 0.32, 0.0)))
		_:
			if running:
				_stride += step.length() * 1.55
				var s: float = sin(_stride)
				_apply_pose(_make_pose(0.0, Vector3(0.0, absf(cos(_stride)) * 0.06, 0.0), Vector3(14.0, s * 9.0, 0.0), Vector2.ZERO, Vector3(-52.0 * s, 0.0, 3.0), Vector3(52.0 * s, 0.0, -3.0), Vector3(0.15, 0.02, -0.18 * s + 0.05), Vector3(-0.15, 0.02, 0.18 * s + 0.05)))
			else:
				_face(focus - global_position)
				if is_runner:
					_apply_pose(_make_pose(0.0, Vector3.ZERO, Vector3(10.0, 0.0, 0.0), Vector2.ZERO, Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -10.0), Vector3(0.17, -0.08, 0.10), Vector3(-0.17, -0.08, 0.10)))
				else:
					_apply_pose(_make_pose(0.0, Vector3(0.0, -0.06, 0.0), Vector3(26.0, 0.0, 0.0), Vector2(0.0, -6.0), Vector3(-16.0, 0.0, 20.0), Vector3(-16.0, 0.0, -20.0), Vector3(0.10, -0.04, 0.22), Vector3(-0.10, -0.04, 0.22)))
	_visual_root.rotation_degrees.x = tilt
	_visual_root.position.y = absf(tilt) / 78.0 * 0.22


## 몸이 눕는 정도: 빨리 엎어지고 끝에 다시 일어난다
static func _fall(t: float, total: float) -> float:
	return minf(smoothstep(0.0, 0.18, t), 1.0 - smoothstep(total - 0.35, total, t))


static func _throw_pose(t: float) -> Dictionary:
	var back := _make_pose(-50.0, Vector3.ZERO, Vector3(-6.0, -20.0, 0.0), Vector2.ZERO, Vector3(-40.0, 0.0, 8.0), Vector3(6.0, 0.0, -8.0), Vector3(0.18, 0.18, 0.16), Vector3(-0.24, 0.26, -0.12))
	var front := _make_pose(20.0, Vector3(0.0, -0.05, 0.10), Vector3(26.0, 36.0, 0.0), Vector2.ZERO, Vector3(-24.0, 0.0, 8.0), Vector3(38.0, 0.0, -8.0), Vector3(0.12, 0.0, -0.10), Vector3(-0.06, 0.10, 0.28))
	var k: float = smoothstep(0.4, 0.72, t)
	var out: Dictionary = {}
	for key: String in back:
		out[key] = lerp(back[key], front[key], k)
	return out
