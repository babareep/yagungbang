class_name FieldPlayer
extends CharacterVisualSlot
## 타구가 살아 있는 동안 구장을 뛰어다니는 야수·주자. 움직이면 달리고, 멈추면 공을 본다.

static var focus: Vector3 = Vector3.ZERO # 공의 위치

const FOLLOW_SEC: float = 0.62 # 공을 놓은 뒤 팔을 끝까지 휘두르고 바로 서는 시간
const ACT_SEC: Dictionary = {"catch": 0.5, "scoop": 0.5, "receive": 0.6, "hold": 60.0, "tag": 0.7, "dive": 1.5, "jump": 0.60, "slide": 1.3, "out": 1.1, "safe": 1.1}

var _last: Vector3 = Vector3.INF
var _stride: float = 0.0
var _act: String = ""
var _act_time: float = 0.0
var _wind: float = 0.5 # 송구를 시작해서 공을 놓을 때까지
var _throw_start: Dictionary = {}


static func create(kind: CharacterRole, primary: Color, accent: Color, number: int, no_mask: bool = false) -> FieldPlayer:
	var p := FieldPlayer.new()
	p.cap_only = no_mask
	p.configure(kind, primary, accent, false, number)
	p.scale = Vector3.ONE * 1.55 # 멀리서도 동작이 보이게 크게 그린다
	return p


func rebuild_visual() -> void:
	super()
	_is_idling = false
	if _bat_pivot != null:
		_bat_pivot.hide()


## kind: throw, catch(뜬공), scoop(땅볼), receive(송구 받기), hold(공을 쥐고 있기), dive, slide, out, safe
func act(kind: String, toward: Vector3 = Vector3.INF, wind: float = 0.5) -> void:
	if _act == kind and kind not in ["throw", "out", "safe"]:
		return
	_act = kind
	_act_time = 0.0
	_wind = wind
	_throw_start = _ready_pose() if _pose.is_empty() else _pose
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
		if _act_time >= (_wind + FOLLOW_SEC if _act == "throw" else ACT_SEC[_act]):
			_act = ""
	var running: bool = step.length() > 0.004 and step.length() < 3.0
	if running and _act != "throw":
		_turn(step, 900.0, delta)
		if _act == "hold" or _act == "receive":
			_act = "" # 공을 들고 뛰거나 아직 베이스로 가는 중
	var pose: Dictionary = {}
	match _act:
		"throw":
			pose = _throw_pose()
		"catch":
			pose = _make_pose(0.0, Vector3.ZERO, Vector3(-4.0, 0.0, 0.0), Vector2(0.0, -14.0), Vector3(-12.0, 0.0, 12.0), Vector3(12.0, 0.0, -12.0), Vector3(0.10, 0.36, 0.14), Vector3(-0.02, 0.30, 0.14))
		"scoop": # 무릎을 굽히고 글러브를 땅에 댔다가 일어선다
			var down: float = 1.0 - smoothstep(0.2, 0.5, _act_time)
			pose = _make_pose(0.0, Vector3(0.0, -0.12 * down, 0.0), Vector3(12.0 + 52.0 * down, 0.0, 0.0), Vector2(0.0, 20.0 * down), Vector3(-30.0 * down, 0.0, 26.0), Vector3(-10.0 * down, 0.0, -26.0), Vector3(0.05, 0.10, 0.20).lerp(Vector3(0.06, -0.06, 0.34), down), Vector3(-0.02, 0.10, 0.20).lerp(Vector3(-0.04, 0.0, 0.32), down))
		"receive": # 한 발을 내밀고 글러브를 공 쪽으로 뻗는다
			var stretch: float = minf(smoothstep(0.0, 0.2, _act_time), 1.0 - smoothstep(0.42, 0.6, _act_time))
			pose = _make_pose(0.0, Vector3(0.0, -0.06, 0.10 * stretch), Vector3(12.0 + 8.0 * stretch, -14.0 * stretch, 0.0), Vector2.ZERO, Vector3(-40.0 * stretch, 0.0, 8.0), Vector3(26.0 * stretch, 0.0, -8.0), Vector3(0.10, 0.02, 0.22).lerp(Vector3(0.10, 0.20, 0.38), stretch), Vector3(-0.14, 0.04, 0.18))
		"tag":
			var reach := smoothstep(0.0, 0.14, _act_time)
			pose = _make_pose(0.0, Vector3.DOWN * 0.18 * reach, Vector3(28.0 * reach, 0, 0), Vector2(0, 15), Vector3(-20, 0, 12), Vector3(10, 0, -12), Vector3(0.08, 0.12, 0.15).lerp(Vector3(0.02, 0.09, 0.31), reach), Vector3(-0.16, 0.10, 0.12))
		"hold": # 가슴 앞에 공을 쥐고 던질 곳을 본다
			pose = _make_pose(-20.0, Vector3(0.0, sin(_act_time * 9.0) * 0.01, 0.0), Vector3(8.0, 0.0, 0.0), Vector2.ZERO, Vector3(-10.0, 0.0, 12.0), Vector3(6.0, 0.0, -12.0), Vector3(0.05, 0.10, 0.20), Vector3(-0.02, 0.10, 0.20))
		"jump":
			var t := clampf(_act_time / 0.6, 0.0, 1.0)
			var lift := 4.0 * t * (1.0 - t)
			pose = _make_pose(0, Vector3.UP * 0.64 * lift, Vector3(-9, 0, 0), Vector2(0, -30),
				Vector3(-30 * lift, 0, 8), Vector3(22 * lift, 0, -8), Vector3(0.12, 0.44, 0.06), Vector3(-0.19, 0.07, 0.16))
		"dive":
			tilt = 78.0 * _fall(_act_time, 1.5)
			pose = _make_pose(0.0, Vector3.ZERO, Vector3.ZERO, Vector2(0.0, -30.0), Vector3(14.0, 0.0, 10.0), Vector3(-4.0, 0.0, -10.0), Vector3(0.12, 0.42, 0.08), Vector3(-0.18, 0.30, 0.06))
		"slide":
			tilt = -62.0 * _fall(_act_time, 1.3)
			pose = _make_pose(0.0, Vector3.ZERO, Vector3(24.0, 0.0, 0.0), Vector2(0.0, 20.0), Vector3(-34.0, 0.0, 6.0), Vector3(4.0, 0.0, -14.0), Vector3(0.24, 0.16, -0.06), Vector3(-0.22, 0.32, 0.0))
		"out": # 주먹을 들어 올렸다가 내리찍는다
			var punch: float = smoothstep(0.18, 0.34, _act_time)
			pose = _make_pose(0.0, Vector3.ZERO, Vector3(-6.0 + 24.0 * punch, 0.0, 0.0), Vector2.ZERO, Vector3(-20.0 * punch, 0.0, 8.0), Vector3(14.0 * punch, 0.0, -8.0), Vector3(0.16, 0.0, 0.12), Vector3(-0.14, 0.40, -0.02).lerp(Vector3(-0.08, 0.20, 0.30), punch))
		"safe": # 두 팔을 옆으로 벌린다
			var open: float = smoothstep(0.05, 0.28, _act_time)
			pose = _make_pose(0.0, Vector3(0.0, -0.04, 0.0), Vector3(16.0, 0.0, 0.0), Vector2.ZERO, Vector3(-10.0, 0.0, 18.0), Vector3(-10.0, 0.0, -18.0), Vector3(0.04, 0.10, 0.26).lerp(Vector3(0.36, 0.12, 0.06), open), Vector3(-0.04, 0.10, 0.26).lerp(Vector3(-0.36, 0.12, 0.06), open))
		_:
			if running:
				# 빨리 달릴수록 보폭과 팔치기가 커지고 몸이 앞으로 숙여진다. 두 발이 벌어진 순간 몸이 가장 높다.
				var a: float = clampf(step.length() / maxf(delta, 0.001) / 7.5, 0.35, 1.0)
				_stride += step.length() * 1.55
				var s: float = sin(_stride)
				var swing: float = 26.0 + 34.0 * a
				pose = _make_pose(0.0, Vector3(0.0, absf(s) * 0.08 * a, 0.0), Vector3(6.0 + 16.0 * a, s * 12.0 * a, 0.0), Vector2.ZERO, Vector3(-swing * s, 0.0, 3.0), Vector3(swing * s, 0.0, -3.0), Vector3(0.15, 0.02 + 0.12 * maxf(-s, 0.0) * a, 0.06 - 0.24 * s * a), Vector3(-0.15, 0.02 + 0.12 * maxf(s, 0.0) * a, 0.06 + 0.24 * s * a))
			else:
				_turn(focus - global_position, 300.0, delta)
				if role == CharacterRole.BATTER:
					pose = _make_pose(0.0, Vector3.ZERO, Vector3(10.0, 0.0, 0.0), Vector2.ZERO, Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -10.0), Vector3(0.17, -0.08, 0.10), Vector3(-0.17, -0.08, 0.10))
				else:
					pose = _ready_pose()
	if _act in ["", "catch", "scoop", "receive"]: # 공을 끝까지 본다
		pose.look = _ball_look(70.0 if running else 85.0, pose.look)
	_apply_pose(pose)
	_visual_root.rotation_degrees.x = tilt
	_visual_root.position.y = absf(tilt) / 78.0 * 0.22


## 몸은 한 번에 돌지 않고 초당 rate도씩 돈다
func _turn(dir: Vector3, rate: float, delta: float) -> void:
	if Vector2(dir.x, dir.z).length() > 0.05:
		var most: float = deg_to_rad(rate) * delta
		rotation.y += clampf(angle_difference(rotation.y, atan2(dir.x, dir.z)), -most, most)


## 공 쪽을 보는 고개 [좌우, 위아래]. 공이 등 뒤에 있으면 하던 대로 본다.
func _ball_look(limit: float, fallback: Vector2) -> Vector2:
	var d: Vector3 = focus - (global_position + Vector3.UP * 1.6)
	var local: Vector3 = d.rotated(Vector3.UP, -rotation.y)
	var yaw: float = rad_to_deg(atan2(local.x, local.z))
	if absf(yaw) > limit + 30.0:
		return fallback
	return Vector2(clampf(yaw, -limit, limit), clampf(-rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length())), -55.0, 35.0))


## 몸이 눕는 정도: 빨리 엎어지고 끝에 다시 일어난다
static func _fall(t: float, total: float) -> float:
	return minf(smoothstep(0.0, 0.18, t), 1.0 - smoothstep(total - 0.35, total, t))


## 송구 동작: 공을 꺼내며 몸을 돌리고 → 발을 구르고 → 팔을 뒤로 젖혀 → _wind초에 놓고 → 끝까지 휘두른다.
## 자세는 [시각(초), 자세] 순서이고 사이를 이어 준다. 멀리 던질수록 크게 구른다.
func _throw_pose() -> Dictionary:
	var big: float = clampf((_wind - 0.3) / 0.3, 0.0, 1.0)
	var keys: Array[Array] = [
		[0.0, _throw_start],
		[_wind * 0.25, _make_pose(-40.0, Vector3.ZERO, Vector3(10.0, 0.0, 0.0), Vector2.ZERO, Vector3(-6.0, 0.0, 8.0), Vector3(-4.0, 0.0, -8.0), Vector3(0.05, 0.10, 0.20), Vector3(-0.02, 0.10, 0.20))],
		[_wind * 0.55, _make_pose(-80.0, Vector3(0.0, 0.03 + 0.09 * big, 0.10), Vector3(-4.0, -8.0, -6.0 - 8.0 * big), Vector2.ZERO, Vector3(-34.0 - 20.0 * big, 0.0, 14.0), Vector3(4.0, 0.0, -4.0), Vector3(0.32, 0.18, 0.06), Vector3(-0.26, -0.06, -0.08))],
		[_wind * 0.84, _make_pose(-66.0, Vector3(0.0, -0.05, 0.20), Vector3(-6.0, -22.0, -8.0 * big), Vector2.ZERO, Vector3(-14.0, 0.0, 40.0), Vector3(0.0, 0.0, -24.0), Vector3(0.32, 0.14, 0.08), Vector3(-0.22, 0.34, -0.14))],
		[_wind, _make_pose(2.0, Vector3(0.0, -0.06, 0.28), Vector3(16.0, 14.0, 6.0), Vector2.ZERO, Vector3(-34.0, 0.0, 6.0), Vector3(28.0, 0.0, -8.0), Vector3(0.18, 0.04, 0.04), Vector3(-0.14, 0.36, 0.20))],
		[_wind + 0.14, _make_pose(26.0, Vector3(0.0, -0.08, 0.32), Vector3(34.0, 34.0, 0.0), Vector2.ZERO, Vector3(-24.0, 0.0, 6.0), Vector3(48.0, 0.0, -6.0), Vector3(0.18, 0.0, -0.08), Vector3(0.06, -0.04, 0.30))],
		[_wind + 0.36, _make_pose(14.0, Vector3(0.0, -0.04, 0.26), Vector3(24.0, 18.0, 0.0), Vector2.ZERO, Vector3(10.0, 0.0, 10.0), Vector3(-24.0, 0.0, -8.0), Vector3(0.18, 0.0, 0.10), Vector3(0.02, -0.06, 0.26))],
		[_wind + FOLLOW_SEC, _ready_pose()],
	]
	for i: int in range(1, keys.size()):
		if _act_time < keys[i][0]:
			var t: float = inverse_lerp(keys[i - 1][0], keys[i][0], _act_time)
			t = t * t if i == 4 else (t if i == 5 else smoothstep(0.0, 1.0, t)) # 팔은 점점 빨라져 놓는 순간 가장 빠르다
			var out: Dictionary = {}
			for key: String in keys[i][1]:
				out[key] = lerp(keys[i - 1][1][key], keys[i][1][key], t)
			return out
	return _ready_pose()


func _ready_pose() -> Dictionary:
	return _make_pose(0.0, Vector3(0.0, -0.06, 0.0), Vector3(26.0, 0.0, 0.0), Vector2(0.0, -6.0), Vector3(-16.0, 0.0, 20.0), Vector3(-16.0, 0.0, -20.0), Vector3(0.10, -0.04, 0.22), Vector3(-0.10, -0.04, 0.22))


## 공이 놓일 자리: 던지는 손 또는 글러브
func hand_position(glove: bool) -> Vector3:
	if _skeleton == null:
		return global_position + Vector3.UP * 1.5
	var bone: Transform3D = _skeleton.get_bone_global_pose(int(_bone_idx["arm-left" if glove else "arm-right"]))
	return _skeleton.to_global(bone * Vector3(HAND_REACH * (1.2 if glove else -1.25), 0.0, 0.03))
