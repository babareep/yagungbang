class_name FieldPlayer
extends CharacterVisualSlot
## 타구가 살아 있는 동안 구장을 뛰어다니는 야수·주자. 움직이면 달리고, 멈추면 공을 본다.

static var focus: Vector3 = Vector3.ZERO # 공의 위치

const FOLLOW_SEC: float = 0.62 # 공을 놓은 뒤 팔을 끝까지 휘두르고 바로 서는 시간
const ACT_SEC: Dictionary = {
	"lead": 1.1, "steal": 0.9, "brake": 0.44, "pivot": 0.65, "rundown": 1.6,
	"backhand": 0.68, "head_slide": SLIDE_LEAD + 0.9, "dive_miss": DIVE_LEAD + 1.5,
	"walk": 1.6, "jog": 1.4, "sprint": 1.0,
	"catch": CATCH_LEAD + 0.4, "scoop": 0.5, "receive": 0.6, "hold": 60.0, "tag": 0.7, "dive": DIVE_LEAD + 1.5, "jump": 0.60, "wall": 1.5, "slide": SLIDE_LEAD + 0.9, "out": 1.1, "safe": 1.1}
const CATCH_LEAD: float = 0.9 # 뜬공: 공이 닿기 이만큼 전부터 글러브를 들어 올린다
const SLIDE_LEAD: float = 0.85 # 주자: 베이스에 닿기 이만큼 전부터 미끄러져 들어간다
const DIVE_LEAD: float = 0.4 # 다이빙: 공이 닿기 이만큼 전에 몸을 날려 공중에서 잡는다
const FIELD_SIZE: float = 1.25 # 야수·주자를 실제 키보다 이만큼 크게 그린다 (판정은 그대로)
const WALL_PRE: float = 0.5 # 펜스 점프: 글러브 접촉 0.5초 전에 동작을 시작한다 (접촉 뒤 0.4초에 착지)

var _last: Vector3 = Vector3.INF
var _stride: float = 0.0
var _paused_time := 0.0
var _wall_won := false
var _receive_height := -1.0
var _reach_time := 0.0
var _catch_offset := Vector3.ZERO
var _last_speed := 0.0
var _brake_left := 0.0
var _act: String = ""
var _act_time: float = 0.0
var _wind: float = 0.5 # 송구를 시작해서 공을 놓을 때까지
var outfield := false
var _throw_start: Dictionary = {}
var _wall_lift: float = 0.0 # 펜스 점프 정점에서 글러브가 공 높이에 닿도록 몸을 올리는 높이(모델 단위)
var _wall_arm: float = 1.0 # 정점에서 글러브 팔을 들어 올리는 정도 (낮은 공은 팔을 덜 든다)
var _wall_off: Vector3 = Vector3.ZERO # 정점에서 글러브를 공 자리로 옮기는 몸 이동(모델 단위)
var _wall_reach: Vector3 = Vector3.ZERO # 몸이 담장을 뚫지 않게 멈춘 만큼 글러브 팔을 더 뻗는다(손 좌표)
var _wall_step: float = -1.0 # 담장 앞면까지 앞쪽 거리(모델 단위). 음수면 담장 정보 없음
const WALL_BODY_GAP: float = 0.30 # 정점에서 몸 가운데가 담장 앞면에서 떨어지는 거리(m)
const WALL_MIN_LIFT: float = 0.22 # 낮은 공도 펜스를 딛고 이만큼은 뛰어오른다


static func create(kind: CharacterRole, primary: Color, accent: Color, number: int, no_mask: bool = false) -> FieldPlayer:
	var p := FieldPlayer.new()
	p.cap_only = no_mask
	p.configure(kind, primary, accent, false, number)
	p.size_boost = FIELD_SIZE if AthleteRig.enabled else 1.55 # 멀리서도 동작이 보이게 크게 그린다
	p.scale = Vector3.ONE * p.size_boost
	return p


func rebuild_visual() -> void:
	super()
	_is_idling = false
	if athlete != null:
		_apply_pose(_ready_pose())
	if _bat_pivot != null:
		_bat_pivot.hide()


## kind: throw, catch(뜬공), scoop(땅볼), receive(송구 받기), hold(공을 쥐고 있기), dive, slide, out, safe
func act(kind: String, toward: Vector3 = Vector3.INF, wind: float = 0.5) -> void:
	if _act == kind and kind not in ["throw", "out", "safe"]:
		return
	_receive_height = -1.0
	_reach_time = 0.0
	_act = kind
	if kind in ["slide","head_slide"]:
		StadiumVisualSlot.dust(self)
		StadiumVisualSlot.slide_mark(self)
	_act_time = 0.0
	_wind = wind
	_throw_start = _ready_pose() if _pose.is_empty() else _pose
	if athlete != null and is_left_handed:
		_throw_start = _mirror_pose(_throw_start)
	if toward != Vector3.INF:
		_face(toward - global_position)


## 펜스 점프: wall은 시뮬레이션의 wall_attempt. 접촉 시각이 동작 시작 후 WALL_PRE초가 되게 맞춘다.
func begin_wall(wall: Dictionary) -> void:
	if athlete != null:
		athlete.stride_intensity = 0.0
	_wall_won = wall.get("result","SUCCESS") == "SUCCESS"
	_act_time = 0.0
	# 공이 펜스 선을 넘는 자리는 담장 박스 가운데다. 글러브는 눈에 보이는 담장 앞면 위에서 공을 낚아챈다
	var normal: Vector3 = wall.get("normal", Vector3.ZERO)
	var glove: Vector3 = (wall["glove"] as Vector3) - normal * PitchAndBatPhysics.WALL_FACE_M
	act("wall", glove)
	var want: float = minf(glove.y, float(wall.get("max_h", 99.0))) # 닿지 못하는 높이는 글러브가 그만큼만 오른다
	_wall_lift = 0.0
	_wall_off = Vector3.ZERO
	_wall_reach = Vector3.ZERO
	_wall_step = -1.0
	if _skeleton != null and is_inside_tree():
		# 정점 자세에서 글러브 높이를 재어 공 높이에 맞춘다: 먼저 팔 높이를, 그래도 모자라면 몸을 더 올린다
		_wall_lift = WALL_MIN_LIFT
		_wall_arm = 1.0
		_apply_pose(_wall_pose(0.0))
		var h_up: float = hand_position(true).y
		if want >= h_up:
			_wall_lift = WALL_MIN_LIFT + 0.5
			_apply_pose(_wall_pose(0.0))
			var slope: float = (hand_position(true).y - h_up) / 0.5
			_wall_lift = clampf(WALL_MIN_LIFT + (want - h_up) / (slope if slope > 0.1 else maxf(scale.y, 0.1)), WALL_MIN_LIFT, 1.4)
		else:
			_wall_arm = 0.0
			_apply_pose(_wall_pose(0.0))
			var h_low: float = hand_position(true).y
			_wall_arm = clampf((want - h_low) / maxf(h_up - h_low, 0.01), 0.0, 1.0)
			for i: int in 4: # 팔 높이는 곧게 바뀌지 않아서 몇 번 맞춰 본다
				_apply_pose(_wall_pose(0.0))
				_wall_arm = clampf(_wall_arm + (want - hand_position(true).y) / maxf(h_up - h_low, 0.01), 0.0, 1.0)
			if want < h_low: # 팔을 내려도 높으면(큰 선수) 덜 뛴다
				_wall_lift = maxf(0.0, WALL_MIN_LIFT - (h_low - want) / maxf(scale.y, 0.1))
		# 좌우·앞뒤: 펜스 발디딤 자리에 섰을 때 글러브가 공 자리에 오도록 몸을 옮긴다 (루트는 움직이지 않는다)
		_apply_pose(_wall_pose(0.0))
		var foot: Vector3 = wall.get("foot", global_position) as Vector3
		var miss: Vector3 = (glove - foot) - (hand_position(true) - global_position)
		miss.y = 0.0
		_wall_off = global_transform.basis.inverse() * miss.limit_length(0.8)
		if normal != Vector3.ZERO and athlete != null:
			# 몸은 담장 앞면 WALL_BODY_GAP 앞에서 멈추고, 디딤발은 담장 앞면을 딛는다. 모자란 만큼은 팔을 뻗는다
			var fwd: float = global_transform.basis.z.normalized().dot(normal)
			var face: float = ((wall["glove"] as Vector3) - normal * PitchAndBatPhysics.WALL_FACE_M - global_position).dot(normal) / maxf(fwd, 0.3)
			_wall_step = face / maxf(scale.z, 0.1)
			_wall_off.z = minf(_wall_off.z, (face - WALL_BODY_GAP) / maxf(scale.z, 0.1))
			for i: int in 4:
				_apply_pose(_wall_pose(0.0))
				var gap: Vector3 = glove - hand_position(true)
				# 높이가 모자라면 더 뛰어오르고(최대 1.4), 앞뒤·좌우는 팔을 뻗는다
				_wall_lift = clampf(_wall_lift + maxf(gap.y, 0.0) / maxf(scale.y, 0.1), WALL_MIN_LIFT, 1.4)
				gap.y = minf(gap.y, 0.0)
				var left: Vector3 = global_transform.basis.inverse() * gap / 2.27
				if is_left_handed:
					left.x = -left.x
				_wall_reach += left
		if athlete != null:
			_apply_pose(_wall_pose(-WALL_PRE))


# The tracker already moves its marker to the contact XZ. Place the pocket there,
# keeping the player's simulation position and the throw/runner clocks untouched.
func field_ball(kind: String, height: float, lead: float) -> void:
	act(kind)
	if athlete != null:
		_receive_height = maxf(0.055,height)/maxf(scale.y,0.5)
		_reach_time = lead
		_act_time = 0.0


func cancel_act() -> void:
	_receive_height = -1.0
	_catch_offset = Vector3.ZERO
	_act = ""
	_wall_lift = 0.0
	_wall_arm = 1.0
	_wall_off = Vector3.ZERO
	_wall_reach = Vector3.ZERO
	_wall_step = -1.0


## t: 글러브 접촉을 0으로 한 상대 시간(초). 웅크리고 → 펜스를 딛고 밀어 올라 → 정점에서 접촉 → 무릎을 굽혀 착지한다.
func _wall_pose(t: float) -> Dictionary:
	var crouch: float = smoothstep(-0.5, -0.32, t) * (1.0 - smoothstep(-0.32, -0.24, t))
	var u: float = clampf((t + 0.3) / 0.3, 0.0, 1.0)
	var air: float = (1.0 - (1.0 - u) * (1.0 - u)) if t < 0.0 else maxf(1.0 - pow(t / 0.4, 2.0), 0.0)
	var plant: float = smoothstep(-0.30, -0.12, t) * (1.0 - smoothstep(-0.02, 0.10, t))
	var land: float = smoothstep(0.30, 0.42, t) * (1.0 - smoothstep(0.42, 0.80, t))
	var reach: float = smoothstep(-0.38, -0.05, t) * (1.0 - smoothstep(0.10, 0.45, t))
	var ready := _ready_pose()
	var pose := _make_pose(0.0,
		Vector3(_wall_off.x * air, -0.12 * crouch + _wall_lift * air - 0.14 * land, 0.10 * plant + _wall_off.z * air),
		Vector3(26.0 + 12.0 * crouch - 38.0 * air + 8.0 * land, 0.0, 0.0),
		Vector2(0.0, -26.0 * reach),
		Vector3(-18.0 - 50.0 * plant, 0.0, 10.0), Vector3(-16.0 + 30.0 * air, 0.0, -10.0),
		(ready["hand_l"] as Vector3).lerp(Vector3(0.12, 0.46, 0.06).lerp(Vector3(0.12, 0.16, 0.30), 1.0 - _wall_arm) + _wall_reach, reach), (ready["hand_r"] as Vector3).lerp(Vector3(-0.19, 0.10, 0.16), reach))
	if _wall_step > 0.0: # 디딤발은 담장 앞면에 붙여 밀어 올린다 (담장 속으로 들어가지 않는다)
		_planted(pose, Vector3(0.10, 0.45, _wall_step - 0.10), Vector3.ZERO, Vector2(plant, 0.0))
	return pose


func _apply_pose(p: Dictionary) -> void:
	super(_mirror_pose(p) if athlete != null and is_left_handed and not _is_idling else p)


func _face(dir: Vector3) -> void:
	if Vector2(dir.x, dir.z).length() > 0.05:
		rotation.y = atan2(dir.x, dir.z)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or _skeleton == null:
		_last = Vector3.INF
		return
	# Ball contact, relay and tags always update on the gameplay clock.
	if athlete != null and _act.is_empty() and is_processing() and _last.is_finite():
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var far := cam.global_position.distance_squared_to(global_position) > 31.0 * 31.0
			var off := not cam.is_position_in_frustum(global_position + Vector3.UP)
			_paused_time += delta
			if _paused_time < (0.16 if off else (0.05 if far else 0.0)):
				return
			delta = _paused_time
	_paused_time = 0.0
	var step: Vector3 = global_position - _last if _last != Vector3.INF else Vector3.ZERO
	_last = global_position
	step.y = 0.0
	var tilt: float = 0.0
	var dive_lift: float = 0.0
	var dive_slide: float = 0.0
	if _act != "":
		_act_time += delta
		if _act_time >= (_wind + FOLLOW_SEC if _act == "throw" else (maxf(_reach_time, CATCH_LEAD) + 0.4 if _act == "catch" else ACT_SEC[_act])):
			_act = ""
	var running: bool = step.length() > 0.004 and step.length() < 3.0
	if running and _act != "throw":
		_turn(step, 900.0, delta)
		if _act == "hold" or _act == "receive":
			_act = "" # 공을 들고 뛰거나 아직 베이스로 가는 중
	if _last_speed > 4.0 and not running and _act == "":
		_brake_left = 0.26
	_last_speed = step.length()/maxf(delta,0.001) if running else 0.0
	_brake_left = maxf(_brake_left-delta,0.0)
	if athlete != null:
		athlete.stride_intensity = 0.0
	var pose: Dictionary = {}
	match _act:
		"lead", "brake":
			var load := 1.0 if _act == "lead" else 1.0-smoothstep(0,0.44,_act_time)
			pose = _ready_pose()
			pose.shift += Vector3(0.05*sin(8.0*_act_time),-0.10,0)*load
			pose.torso.x += 12.0*load
			pose.leg_l.z += 11.0*load
			pose.leg_r.z -= 11.0*load
		"steal", "pivot", "rundown", "walk", "jog", "sprint":
			var speed := 1.6 if _act == "walk" else (3.9 if _act == "jog" else 7.4)
			pose = _run_pose(Vector3.BACK*speed*delta,delta)
			if _act == "pivot":
				pose.yaw = 90.0*smoothstep(0.12,0.58,_act_time)
				pose.torso.z = -16.0*sin(PI*_act_time/0.65)
			elif _act == "rundown":
				pose.yaw = 180.0*smoothstep(0.51,0.90,_act_time)
				pose.shift.y -= 0.15*exp(-pow((_act_time-0.71)/0.15,2))
			elif _act == "steal":
				pose.torso.x += 20*(1-smoothstep(0.04,0.46,_act_time))
		"backhand":
			var load := smoothstep(0,0.23,_act_time)*(1.0-smoothstep(0.33,0.68,_act_time))
			pose = _ready_pose()
			pose.torso = Vector3(26+26*load,-38*load,12*load)
			pose.shift += Vector3(-0.19,-0.19,0.1)*load
			pose.hand_l = pose.hand_l.lerp(Vector3(-0.19,0.02,0.29),load)
			pose.hand_r = Vector3(-0.24,0.10,-0.05)
		"throw":
			pose = _throw_pose()
		"catch": # 뜬공: 달려가면서 글러브를 머리 위로 들어 공을 맞이하고, 잡은 뒤 가슴으로 가져온다
			var lead: float = maxf(_reach_time, CATCH_LEAD) # 높은 뜬공은 1~2초 전부터 자리 잡고 글러브를 든다
			var up: float = smoothstep(0.0, minf(lead * 0.8, 0.75), _act_time) * (1.0 - smoothstep(lead + 0.05, lead + 0.4, _act_time))
			pose = _run_pose(step, delta) if running else _make_pose(0.0, Vector3.ZERO, Vector3(-4.0 * up, 0.0, 0.0), Vector2.ZERO, Vector3(-12.0, 0.0, 12.0), Vector3(12.0, 0.0, -12.0), Vector3.ZERO, Vector3.ZERO)
			pose.look = Vector2(0.0, -30.0 * up)
			pose.hand_l = Vector3(0.06, 0.12, 0.20).lerp(Vector3(0.10, 0.52, 0.18), up)
			pose.hand_r = Vector3(-0.02, 0.10, 0.20).lerp(Vector3(0.03, 0.42, 0.24), up) # 맨손은 글러브 옆에 붙여 덮을 준비
			if outfield:
				pose.torso.z = -9.0*up
				pose.hand_r = Vector3(-.245,.022,.105).lerp(Vector3(-.056,.22,.244),smoothstep(lead-.16,lead+.12,_act_time))
				pose.leg_r.x += 16.0*up
		"scoop": # 무릎을 굽히고 글러브를 땅에 댔다가 일어선다
			var down: float = 1.0 - smoothstep(0.2, 0.5, _act_time)
			pose = _make_pose(0.0, Vector3(0.0, -0.12 * down, 0.0), Vector3(12.0 + 52.0 * down, 0.0, 0.0), Vector2(0.0, 20.0 * down), Vector3(-30.0 * down, 0.0, 26.0 + 10.0 * down), Vector3(-10.0 * down, 0.0, -26.0 - 10.0 * down), Vector3(0.05, 0.10, 0.20).lerp(Vector3(0.06, -0.06, 0.34), down), Vector3(-0.02, 0.10, 0.20).lerp(Vector3(-0.04, 0.0, 0.32), down))
			# Wide base, hips back, bare palm above the pocket.
			pose.shift.z = -0.105*down
			pose.hand_r = Vector3(-.023,.069,.255)
			_planted(pose,Vector3(.405,0,.14),Vector3(-.405,0,-.08))
		"receive": # 한 발을 내밀고 글러브를 공 쪽으로 뻗는다
			var stretch: float = minf(smoothstep(0.0, 0.2, _act_time), 1.0 - smoothstep(0.42, 0.6, _act_time))
			pose = _make_pose(0.0, Vector3(0.0, -0.06, 0.10 * stretch), Vector3(12.0 + 8.0 * stretch, -14.0 * stretch, 0.0), Vector2.ZERO, Vector3(-40.0 * stretch, 0.0, 8.0), Vector3(26.0 * stretch, 0.0, -8.0), Vector3(0.10, 0.02, 0.22).lerp(Vector3(0.10, 0.20, 0.38), stretch), Vector3(-0.14, 0.04, 0.18))
			_planted(pose,Vector3(.19,0,.14+.44*stretch),Vector3(-.18,0,-.33))
		"tag":
			var reach := smoothstep(0.0, 0.14, _act_time)
			pose = _make_pose(0.0, Vector3.DOWN * 0.18 * reach, Vector3(28.0 * reach, 0, 0), Vector2(0, 15), Vector3(-20, 0, 12), Vector3(10, 0, -12), Vector3(0.08, 0.12, 0.15).lerp(Vector3(0.02, 0.09, 0.31), reach), Vector3(-0.16, 0.10, 0.12))
		"hold": # 가슴 앞에 공을 쥐고 던질 곳을 본다
			pose = _make_pose(-20.0, Vector3(0.0, sin(_act_time * 9.0) * 0.01, 0.0), Vector3(8.0, 0.0, 0.0), Vector2.ZERO, Vector3(-10.0, 0.0, 12.0), Vector3(6.0, 0.0, -12.0), Vector3(0.05, 0.10, 0.20), Vector3(-0.02, 0.10, 0.20))
		"wall":
			pose = _wall_pose(_act_time - WALL_PRE)
			var settle := smoothstep(0.9,1.18,_act_time)
			if _wall_won:
				pose.hand_l = pose.hand_l.lerp(Vector3(0.17,0.34,0.14),settle)
			else:
				pose.look = Vector2(70,-30)*settle
				pose.torso.y = 32.0*settle
		"jump":
			var t := clampf(_act_time / 0.6, 0.0, 1.0)
			var lift := 4.0 * t * (1.0 - t)
			pose = _make_pose(0, Vector3.UP * 0.64 * lift, Vector3(-9, 0, 0), Vector2(0, -30),
				Vector3(-30 * lift, 0, 8), Vector3(22 * lift, 0, -8), Vector3(0.12, 0.44, 0.06), Vector3(-0.19, 0.07, 0.16))
			pose.torso.z = -10.0*lift
			pose.hand_r = Vector3(-.29,.034,.039)
			pose.leg_l.x = -53*lift
			pose.leg_r.x = 33*lift
		"dive", "dive_miss", "head_slide": # 몸을 쭉 펴고 앞으로 날아올라 공중에서 잡고, 배로 떨어져 미끄러진 뒤 일어난다
			var total: float = ACT_SEC[_act]
			tilt = 84.0 * minf(smoothstep(0.0, 0.3, _act_time), 1.0 - smoothstep(total - 0.35, total, _act_time))
			var fly: float = clampf(_act_time / (DIVE_LEAD + 0.15), 0.0, 1.0)
			dive_lift = 0.30 * sin(PI * fly)
			dive_slide = 0.45 * smoothstep(DIVE_LEAD, DIVE_LEAD + 0.5, _act_time) * (1.0 - smoothstep(total - 0.35, total, _act_time))
			pose = _make_pose(0.0, Vector3.ZERO, Vector3.ZERO, Vector2(0.0, -30.0), Vector3(20.0, 0.0, 8.0), Vector3(-10.0, 0.0, -8.0), Vector3(0.10, 0.55, 0.10), Vector3(-0.14, 0.46, 0.08))
			if _act != "head_slide":
				pose.hand_r = Vector3(-.275,.25,.126).lerp(Vector3(-.167,.322,.109),smoothstep(.36,.62,_act_time))
				pose.leg_r.x = -26*sin(PI*fly)
				pose.torso.z = -7*sin(PI*fly)
				pose.hand_l.z -= .042*smoothstep(.45,.72,_act_time)
			if _act == "head_slide":
				var ground := smoothstep(0.18,SLIDE_LEAD,_act_time)
				dive_lift *= 0.37
				dive_slide -= 1.92*ground*(1-smoothstep(total-0.35,total,_act_time))
				pose.hand_r = Vector3(-0.08,0.54,0.08)
			elif _act == "dive_miss":
				pose.hand_l.x += 0.24*smoothstep(0.2,0.54,_act_time)
				pose.look.x = 56.0*smoothstep(0.32,0.75,_act_time)
		"slide":
			tilt = -62.0 * _fall(_act_time, ACT_SEC["slide"])
			if athlete != null:
				tilt *= 1.24
			pose = _make_pose(0.0, Vector3.ZERO, Vector3(24.0, 0.0, 0.0), Vector2(0.0, 20.0), Vector3(-34.0, 0.0, 6.0), Vector3(4.0, 0.0, -14.0), Vector3(0.24, 0.16, -0.06), Vector3(-0.22, 0.32, 0.0))
		"out": # 주먹을 들어 올렸다가 내리찍는다
			var punch: float = smoothstep(0.18, 0.34, _act_time)
			pose = _make_pose(0.0, Vector3.ZERO, Vector3(-6.0 + 24.0 * punch, 0.0, 0.0), Vector2.ZERO, Vector3(-20.0 * punch, 0.0, 8.0), Vector3(14.0 * punch, 0.0, -8.0), Vector3(0.16, 0.0, 0.12), Vector3(-0.14, 0.40, -0.02).lerp(Vector3(-0.08, 0.20, 0.30), punch))
		"safe": # 두 팔을 옆으로 벌린다
			var open: float = smoothstep(0.05, 0.28, _act_time)
			pose = _make_pose(0.0, Vector3(0.0, -0.04, 0.0), Vector3(16.0, 0.0, 0.0), Vector2.ZERO, Vector3(-10.0, 0.0, 18.0), Vector3(-10.0, 0.0, -18.0), Vector3(0.04, 0.10, 0.26).lerp(Vector3(0.36, 0.12, 0.06), open), Vector3(-0.04, 0.10, 0.26).lerp(Vector3(-0.36, 0.12, 0.06), open))
		_:
			if running:
				pose = _run_pose(step, delta)
			else:
				var to_ball: Vector3 = focus - global_position
				if Vector2(to_ball.x, to_ball.z).length() > 1.5: # 자기 손에 든 공을 보며 돌면 공도 같이 돌아 끝없이 돈다
					_turn(to_ball, 300.0, delta)
				if role == CharacterRole.BATTER:
					pose = _make_pose(0.0, Vector3.ZERO, Vector3(10.0, 0.0, 0.0), Vector2.ZERO, Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -10.0), Vector3(0.17, -0.08, 0.10), Vector3(-0.17, -0.08, 0.10))
				else:
					pose = _ready_pose()
	if _act == "catch": # 뜬공은 고개를 젖혀서, 등 뒤로 넘어가는 공은 어깨 너머로 끝까지 본다
		pose.look = _ball_look(100.0, pose.look, true)
		var twist: float = maxf(absf(pose.look.x) - 70.0, 0.0) * signf(pose.look.x)
		pose.torso.y += twist * 0.8
	elif _act in ["", "scoop", "receive"] or (_act == "wall" and _act_time < 0.9): # 공을 끝까지 본다
		pose.look = _ball_look(70.0 if running else 85.0, pose.look)
	if _act.is_empty() and _brake_left > 0 and not running:
		pose.shift.y -= 0.12 * sin(PI * _brake_left/0.26)
		pose.torso.x -= 16.0 * _brake_left/0.26
	if athlete != null and not _throw_start.is_empty() and _act in ["head_slide","dive","dive_miss","slide","scoop","receive","tag","jump","hold"]:
		var ease := smoothstep(0,0.09 if _act in ["scoop","receive","tag","hold"] else 0.20,_act_time)
		if ease < 1.0:
			for key: String in pose:
				pose[key] = lerp(_throw_start[key],pose[key],ease)
	if athlete != null and _act in ["head_slide","dive","dive_miss","slide"]:
		# Settle through a crouch before returning control to the normal stride.
		var rise := smoothstep(float(ACT_SEC[_act])-0.42,float(ACT_SEC[_act]),_act_time)
		var ready := _ready_pose()
		for key: String in pose:
			pose[key] = lerp(pose[key],ready[key],rise)
		pose.shift.y -= 0.21 * sin(PI*rise)
	var at_ball := 0.0
	if athlete != null:
		athlete.receive = 0.0
		athlete.mitt_target = Vector3.INF
		if _act == "":
			athlete.glove_open = 0.35
		if _receive_height >= 0 and _act in ["catch","jump","scoop","dive"]:
			at_ball = smoothstep(0,_reach_time,_act_time) * (1-smoothstep(_reach_time+0.04,_reach_time+0.36,_act_time))
			athlete.receive = at_ball
			# 공이 오는 동안 글러브를 활짝 벌리고, 들어오면 닫아 쥔다
			athlete.glove_open = lerpf(0.35, 1.0, smoothstep(0.0, minf(_reach_time, 0.4), _act_time)) if _act_time < _reach_time else lerpf(1.0, 0.0, smoothstep(_reach_time, _reach_time + 0.12, _act_time))
			var glove_x := -0.13 if is_left_handed else 0.13
			athlete.mitt_target = Vector3(glove_x,_receive_height,0.48)
			if _act == "dive":
				athlete.mitt_target = Vector3(glove_x,2.17,clampf(0.64-_receive_height,-0.46,0.57))
			elif _act == "jump":
				pose.shift.y *= clampf((_receive_height-1.96)/0.64,0.27,1.3)
			elif _act == "scoop":
				pose.torso.x -= 40.0*smoothstep(0.28,1.2,_receive_height)*at_ball
				pose.shift.y -= maxf(0.0,0.35-_receive_height)*at_ball
				athlete.mitt_target.z = 0.60
			else:
				pose.shift.y += maxf(_receive_height-2.04,0)*at_ball
				if _act == "catch" and not outfield: # 맨손은 글러브 높이에 붙여 공을 덮는다
					pose.hand_r = (pose.hand_r as Vector3).lerp(Vector3(0.02, clampf(_receive_height - 1.25, 0.0, 0.5), 0.26), at_ball)
	_apply_pose(pose)
	_visual_root.rotation_degrees.x = tilt
	_visual_root.position.x = 0.0
	_visual_root.position.y = absf(tilt) / 78.0 * 0.22 + dive_lift
	_visual_root.position.z = dive_slide
	if athlete != null and _act == "slide":
		var down := _fall(_act_time, ACT_SEC["slide"])
		_visual_root.position.y = 0.008*down
		_visual_root.position.z = -0.13*down
	if at_ball > 0.0:
		var pocket := to_local(hand_position(true))
		var adjust := Vector3(-pocket.x,clampf(_receive_height-pocket.y,-0.23,0.28),-pocket.z)
		if _act in ["scoop","catch"]:
			adjust.y = clampf(adjust.y,-0.012,0.018)
		_catch_offset = global_basis * adjust * at_ball
	elif not _catch_offset.is_zero_approx():
		_catch_offset = _catch_offset.move_toward(Vector3.ZERO,delta*4.5)
	if not _catch_offset.is_zero_approx():
		_visual_root.position += global_basis.inverse()*_catch_offset
	# A dive or catch offset can cross the wall even with a legal root.
	if _act != "wall" and (_visual_root.position.x != 0.0 or _visual_root.position.z != 0.0):
		_visual_root.global_position = StadiumVisualSlot.playable(_visual_root.global_position)


## 빨리 달릴수록 보폭과 팔치기가 커지고 몸이 앞으로 숙여진다. 두 발이 벌어진 순간 몸이 가장 높다.
func _run_pose(step: Vector3, delta: float) -> Dictionary:
	var a: float = clampf(step.length() / maxf(delta, 0.001) / 7.5, 0.18, 1.0)
	_stride += step.length() / maxf(scale.y,0.5) * lerpf(3.92,1.55,a)
	if athlete != null:
		athlete.stride_angle = _stride
		athlete.stride_intensity = a
	var s: float = sin(_stride)
	var swing: float = 12.0 + 48.0 * a
	return _make_pose(0.0, Vector3(0.0, absf(s) * 0.08 * a, 0.0), Vector3(6.0 + 16.0 * a, s * 12.0 * a, 0.0), Vector2.ZERO, Vector3(-swing * s, 0.0, 3.0), Vector3(swing * s, 0.0, -3.0), Vector3(0.15, 0.02 + 0.12 * maxf(-s, 0.0) * a, 0.06 - 0.24 * s * a), Vector3(-0.15, 0.02 + 0.12 * maxf(s, 0.0) * a, 0.06 + 0.24 * s * a))


## 몸은 한 번에 돌지 않고 초당 rate도씩 돈다
func _turn(dir: Vector3, rate: float, delta: float) -> void:
	if Vector2(dir.x, dir.z).length() > 0.05:
		var most: float = deg_to_rad(rate) * delta
		rotation.y += clampf(angle_difference(rotation.y, atan2(dir.x, dir.z)), -most, most)


## 공 쪽을 보는 고개 [좌우, 위아래]. 공이 등 뒤에 있으면 하던 대로 본다.
func _ball_look(limit: float, fallback: Vector2, always := false) -> Vector2:
	var d: Vector3 = focus - (global_position + Vector3.UP * 1.6)
	var local: Vector3 = d.rotated(Vector3.UP, -rotation.y)
	var yaw: float = rad_to_deg(atan2(local.x, local.z))
	if absf(yaw) > limit + 30.0 and not always:
		return fallback
	return Vector2(clampf(yaw, -limit, limit), clampf(-rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length())), -80.0 if always else -55.0, 35.0))


## 몸이 눕는 정도: 빨리 엎어지고 끝에 다시 일어난다
static func _fall(t: float, total: float) -> float:
	return minf(smoothstep(0.0, 0.18, t), 1.0 - smoothstep(total - 0.35, total, t))


## 송구 동작: 공을 꺼내며 몸을 돌리고 → 발을 구르고 → 팔을 뒤로 젖혀 → _wind초에 놓고 → 끝까지 휘두른다.
## 자세는 [시각(초), 자세] 순서이고 사이를 이어 준다. 멀리 던질수록 크게 구른다.
func _throw_pose() -> Dictionary:
	var big: float = 1.0 if outfield else 0.28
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
	if athlete != null:
		# Compact transfer in the infield. Outfielders carry momentum
		# through a longer stride before the front foot braces.
		var lead := Vector3(.025,0,.45+.22*big)
		var push := Vector3(-.04,0,-.27)
		var load_pose: Dictionary = keys[2][1]
		load_pose.hand_r = Vector3(-.264,.042,-.036)
		_planted(load_pose,Vector3(.06,.10+.15*big,.17),push)
		var cock: Dictionary = keys[3][1]
		cock.yaw = -45.0
		cock.torso.y = -28.0
		cock.hand_r = Vector3(-.215,.205+.045*big,-.088)
		cock.hand_l = Vector3(.21,.082,.131)
		_planted(cock,lead,push)
		var fire: Dictionary = keys[4][1]
		fire.hand_r = Vector3(-.255+.09*big,.213+.131*big,.28)
		fire.hand_l = Vector3(.196,.056,.115)
		_planted(fire,lead,Vector3(-.07,.06,-.13))
		var follow: Dictionary = keys[5][1]
		follow.torso.x += 11*big
		follow.hand_l = Vector3(.232,.045,.109)
		follow.hand_r = Vector3(.036,-.021,.32)
		_planted(follow,lead,Vector3(.13,.21+.31*big,-.04))
		_planted(keys[6][1],lead,Vector3(-.17,.035,.29))
	for i: int in range(1, keys.size()):
		if _act_time < keys[i][0]:
			var t: float = inverse_lerp(keys[i - 1][0], keys[i][0], _act_time)
			t = t * (0.55 + 0.45*t) if i == 4 else (t*(1.6-0.6*t) if i == 5 else lerpf(t,smoothstep(0,1,t),.65)) # 팔은 점점 빨라져 놓는 순간 가장 빠르다
			var out: Dictionary = {}
			for key: String in keys[i][1]:
				out[key] = lerp(keys[i - 1][1][key], keys[i][1][key], t)
			return out
	return _ready_pose()


func _ready_pose() -> Dictionary:
	return _make_pose(0.0, Vector3(0.0, -0.06, 0.0), Vector3(26.0, 0.0, 0.0), Vector2(0.0, -6.0), Vector3(-16.0, 0.0, 20.0), Vector3(-16.0, 0.0, -20.0), Vector3(0.10, -0.04, 0.22), Vector3(-0.10, -0.04, 0.22))


## 공이 놓일 자리: 던지는 손 또는 글러브
func hand_position(glove: bool) -> Vector3:
	if athlete != null:
		return athlete.hand_world(glove)
	if _skeleton == null:
		return global_position + Vector3.UP * 1.5
	var bone: Transform3D = _skeleton.get_bone_global_pose(int(_bone_idx["arm-left" if glove else "arm-right"]))
	return _skeleton.to_global(bone * Vector3(HAND_REACH * (1.2 if glove else -1.25), 0.0, 0.03))
