class_name AthleteRig
extends RefCounted
## Metric rig. Transforms below are rotations relative to bind space.
## The animation clock and world-space path stay on CharacterVisualSlot.

const PATH := "res://assets/models/athlete/clay183.glb"
const LEFT := 1
const RIGHT := -1
const SIDES := [LEFT, RIGHT]
const SPINE := ["Pelvis", "Spine1", "Spine2", "Spine3", "Chest"]
const FLEX := [0.13, 0.33, 0.58, 0.82, 1.0]
const ANGLE := PI / 180.0
static var enabled := true
static var _colors: Dictionary = {}
static var _folds: ImageTexture
static var _surface: StandardMaterial3D
static var _skins: Dictionary = {} # 피부색 번호 -> 재질
const SKIN_SHADER := """
shader_type spatial;
uniform vec3 tone = vec3(1.0);
uniform vec4 base : source_color;
void fragment() {
	vec3 c = COLOR.rgb;
	float skin = step(0.25, c.r) * step(c.g * 1.4, c.r) * step(c.b, c.g);
	ALBEDO = mix(c, c * tone, skin) * base.rgb;
	ROUGHNESS = 0.78;
	SPECULAR = 0.26;
}
"""
var _parts: Array = [] # [메시, 면 번호, 재질 이름] 선수마다 바꿔 칠할 곳
var _worn: Array[Node] = [] # 선글라스·수염·목걸이 등 지금 달고 있는 것
var _worn_by := ""
var _head: ShaderMaterial # 선수마다 다른 얼굴
var _club: Color
var _accent: Color
var _swatches: Dictionary = {}

var sk: Skeleton3D
var idx: Dictionary
var rest: Dictionary = {}
var rotations: Dictionary = {}
var joints: Dictionary = {}
var palms: Dictionary = {}
var uniforms: Array[MeshInstance3D] = []
var bat: Node3D
var shirt_name: Label3D
var shirt_no: Label3D
var throwing: int
var arm_elbow := Vector3.ZERO # 투구 자세의 위팔 방향 (오른손 기준, 길이 = 적용 정도)
var keeper: bool
var barrel_distance := 0.57
var target := Vector3.INF
var bar := Vector3.INF
var mitt_target := Vector3.INF
var mass := 0.0
var strength := 0.0
var wearer: int
var on_field := false
var stride_angle := 0.0
var stride_intensity := 0.0
var stance := false
var receive := 0.0
var block := 0.0
var glove_open := 0.35 # 0 = 꽉 닫음(공을 쥠), 1 = 활짝 벌림(공을 받을 준비)
var _glove: Node3D # 손바닥 주머니 + 손가락 덮개 + 엄지. 원래 통짜 미트 대신 쓴다
var _glove_fingers: Node3D
var _glove_thumb: Node3D
const GLOVE_POCKET := Vector3(0.0, 0.01, 0.0) # 공이 들어앉는 자리 (글러브 좌표)

# dyed: 모델에 칠해진 남색·주황을 무시하고 팀 색을 그대로 쓴다
static func _fabric(color: Color, dyed := false) -> StandardMaterial3D:
	var key := [color, dyed]
	if not _colors.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.87
		if StadiumVisualSlot.detail and not StadiumVisualSlot.medium:
			if _folds == null: # 천 무늬는 모든 색이 함께 쓴다. 색마다 만들면 타자가 나올 때 멈칫한다
				var weave := FastNoiseLite.new()
				weave.frequency = 0.09
				var folds := weave.get_seamless_image(128,128)
				folds.bump_map_to_normal_map(1.5)
				folds.generate_mipmaps()
				_folds = ImageTexture.create_from_image(folds)
			m.normal_enabled = true
			m.normal_scale = 0.5
			m.normal_texture = _folds
			m.uv1_scale = Vector3(3,6,1)
		m.vertex_color_use_as_albedo = not dyed
		m.metallic_specular = 0.22
		m.rim_enabled = true
		m.rim = 0.16
		_colors[key] = m
	return _colors[key]

func setup(slot: CharacterVisualSlot) -> void:
	on_field = slot is FieldPlayer
	sk = slot._skeleton
	idx = slot._bone_idx
	for key: String in idx:
		rest[key] = sk.get_bone_global_rest(idx[key])
	rotations["Root"] = Basis.IDENTITY
	joints["Root"] = Vector3.ZERO
	throwing = LEFT if slot.is_left_handed else RIGHT
	wearer = slot.role
	var hitter := slot.role == CharacterVisualSlot.CharacterRole.BATTER
	var ump := slot.role == CharacterVisualSlot.CharacterRole.UMPIRE
	keeper = slot.role == CharacterVisualSlot.CharacterRole.CATCHER
	var on := ["Uniform", "Helmet" if hitter or keeper else "Cap"]
	if slot.gym_kit:
		on = ["Uniform","Cap","BatGloveL","BatGloveR"]
	elif hitter:
		on.append_array(["BatGloveL", "BatGloveR", "LegGuard" + _suffix(-throwing), "Elbow" + _suffix(-throwing)])
	elif ump:
		on.append_array(["PalmL", "PalmR"])
	else:
		on.append_array(["Palm" + _suffix(throwing)]) # 글러브는 _build_glove가 따로 만든다
	if keeper or (ump and not slot.cap_only):
		on.append_array(["Protector", "Mask", "LegGuardL", "LegGuardR"])
	if _surface == null:
		_surface = StandardMaterial3D.new()
		_surface.vertex_color_use_as_albedo = true
		_surface.vertex_color_is_srgb = false
		_surface.roughness = 0.78
		_surface.albedo_color = Color("fff7ef")
		_surface.metallic_specular = 0.26
	for node: Node in sk.get_parent().find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.skin == null:
			continue
		var section := String(mesh.name).split("Detail")
		if section[0] not in on:
			mesh.free()
			continue
		var level := int(section[1]) if section.size() > 1 else 0
		mesh.visibility_range_begin = ([0.0, 9.0, 31.0] if on_field else [0.0, 41.0, 66.0])[level]
		mesh.visibility_range_end = ([9.0, 31.0, 0.0] if on_field else [41.0, 66.0, 0.0])[level]
		mesh.custom_aabb = AABB(Vector3(-1.15, -0.2, -1.15), Vector3(2.3, 3.0, 2.4))
		if section[0] == "Uniform":
			mesh.mesh = PlayerLook.split(mesh)
			uniforms.append(mesh)
		for i in mesh.mesh.get_surface_count():
			var m := mesh.mesh.surface_get_material(i)
			if m != null:
				_parts.append([mesh, i, m.resource_name])
	_head = PlayerLook.put_head(sk, 9.0 if on_field else 41.0)
	if not ump:
		shirt_name = _print("", 0.055, Color.WHITE, "Chest")
		shirt_no = _print("", 0.17, Color.WHITE, "Spine3")
		_numbers()
	recolor(slot)
	bat = slot._bat_pivot
	if not hitter and not ump and not slot.gym_kit:
		_build_glove()


## 몸은 그대로 두고 유니폼 색과 등번호를 바꾼다. 얼굴과 장신구는 다음 fit에서 입힌다
func recolor(slot: CharacterVisualSlot) -> void:
	var primary := slot.jersey_primary_color
	var accent := slot.jersey_accent_color
	var ump := wearer == CharacterVisualSlot.CharacterRole.UMPIRE
	if primary != _club or accent != _accent or _swatches.is_empty():
		_club = primary
		_accent = accent
		var cotton := _fabric(primary if ump else Color("e1e6ed"))
		_swatches = {"Surface": _surface, "Club": _fabric(primary, true), "Trim": _fabric(accent, true), "Cotton": cotton,
			"Shirt": _fabric(primary), "Piping": _fabric(primary if ump else accent, true),
			"SleeveL": _fabric(_undershirt(), true), "SleeveR": _fabric(_undershirt(), true), "Sock": cotton}
		for part: Array in _parts:
			if _swatches.has(part[2]):
				(part[0] as MeshInstance3D).set_surface_override_material(part[1], _swatches[part[2]])
		_paint("Surface", _skin(absi(slot._look_id) % 3))
		PlayerLook.paint_head(_head, PlayerLook.anyone(absi(slot._look_id)))
		_worn_by = "" # 소매와 양말 색도 새 팀에 맞춰 다시 입힌다
	if shirt_no != null:
		shirt_no.text = str(slot.jersey_number)
		for label: Label3D in [shirt_name, shirt_no]:
			label.modulate = Color.WHITE if primary.get_luminance() < 0.5 else Color("14181f")
			label.outline_modulate = primary


## 벌리고 닫히는 글러브(참고 모델: 오목한 주머니, 납작한 손가락 칸 4개, 큰 엄지 칸, 사다리 웹, 끈 묶은 테두리).
## 글러브 좌표: y = 손가락 끝 쪽, z = 주머니가 보는 쪽, 엄지는 x = -s 쪽
const LeatherGlove := preload("res://scripts/match3d/leather_glove.gd")

func _build_glove() -> void:
	LeatherGlove.new().build()
	_glove = Node3D.new()
	sk.add_child(_glove)
	var g := Node3D.new()
	g.scale = Vector3(-throwing,1,1)
	_glove.add_child(g)
	var pieces: Array[MeshInstance3D] = []
	for mesh in LeatherGlove.parts:
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		g.add_child(piece)
		pieces.append(piece)
	_glove_fingers = pieces[1]
	_glove_fingers.position.y = 0.02
	_glove_thumb = pieces[2]
	_glove_thumb.position = Vector3(-0.07,-0.06,0)


## 글러브를 손에 붙이고 벌린 정도만큼 손가락과 엄지를 접는다
## 위팔·팔뚝 방향(가슴 기준, x는 던지는 팔 바깥쪽)으로 오른손 자세의 손 값을 만든다. 좌투는 _mirror_pose가 뒤집는다
func arm_pose(upper: Vector3, fore: Vector3) -> Vector3:
	var k := _suffix(RIGHT)
	var lu: float = rest["Forearm"+k].origin.distance_to(rest["UpperArm"+k].origin)
	var ll: float = rest["Hand"+k].origin.distance_to(rest["Forearm"+k].origin) + 0.096
	var v := (upper.normalized() * lu + fore.normalized() * ll) * Vector3(RIGHT, 1, 1)
	return Vector3(RIGHT * 0.0999, 0.1115, 0.0115) + v.normalized() * ((minf(v.length(), 0.69) - 0.034) / 2.27)


func _place_glove(s: int, hand_basis: Basis) -> void:
	# 손가락은 팔뚝을 따르고, 주머니는 공이 오는 앞쪽을 본다. 높이 든 글러브는 위쪽(뜬공)을 본다
	var fingers: Vector3 = (hand_basis * Vector3(0.02 * s, -0.09, 0.02)).normalized()
	var chest_y: float = (joints.get("Chest", Vector3(0.0, 1.4, 0.0)) as Vector3).y
	var lift: float = clampf(((palms[s] as Vector3).y - chest_y + 0.2) / 0.7, 0.0, 1.0)
	var face := Vector3(0.0, lerpf(0.3, 1.6, lift), 1.0).normalized().slide(fingers)
	if face.length() < 0.2: # 손가락이 바로 앞을 가리키면 주머니는 위를 본다
		face = Vector3.UP.slide(fingers)
	face = face.normalized()
	_glove.transform = Transform3D(Basis(fingers.cross(face), fingers, face), palms[s])
	var close := 1.0 - clampf(glove_open, 0.0, 1.0)
	_glove_fingers.rotation.x = lerpf(-0.18, 1.25, close) # 닫으면 손가락 덮개가 주머니 쪽으로 접힌다
	_glove_thumb.rotation = Vector3(0.62*close,lerpf(-0.1,0.50,close),0)

func _print(words: String, size: float, ink: Color, joint: String) -> Label3D:
	var holder := BoneAttachment3D.new()
	sk.add_child(holder)
	holder.bone_name = joint
	var label := Label3D.new()
	holder.add_child(label)
	label.font = GameConfig.display_font
	label.font_size = 84
	label.pixel_size = size / 84.0
	label.outline_size = 2
	label.outline_modulate = _club
	label.modulate = ink
	label.text = words
	label.visibility_range_end = 17.0 if on_field else 62.0
	label.double_sided = false
	return label

func _numbers() -> void:
	if shirt_name == null:
		return
	for label in [shirt_name, shirt_no]:
		var upper: bool = label == shirt_name
		var z := -0.14 - 0.01 * mass - 0.014 * strength
		var loc := Vector3(0, 1.42 if upper else 1.29, z)
		var bind: Transform3D = rest["Chest" if upper else "Spine3"]
		label.transform = bind.affine_inverse() * Transform3D(Basis(Vector3.UP, PI), loc)

## 팀 색 언더셔츠는 같은 색 상의와 구분되게 조금 어둡다.
func _undershirt() -> Color:
	return _club.darkened(0.45)


static func _skin(tone: int) -> ShaderMaterial:
	if not _skins.has(tone):
		var m := ShaderMaterial.new()
		if _skins.is_empty():
			m.shader = Shader.new()
			m.shader.code = SKIN_SHADER
		else:
			m.shader = (_skins.values()[0] as ShaderMaterial).shader
		m.set_shader_parameter("tone", PlayerLook.SKIN_TONES[tone])
		m.set_shader_parameter("base", Color("fff7ef"))
		_skins[tone] = m
	return _skins[tone]


func _paint(part_name: String, mat: Material) -> void:
	for part: Array in _parts:
		if part[2] == part_name and is_instance_valid(part[0]):
			(part[0] as MeshInstance3D).set_surface_override_material(part[1], mat)


## 선수마다 정해진 겉모습을 입힌다. 같은 선수면 다시 만들지 않는다.
func dress(p: PlayerData) -> void:
	var who := p.player_id + p.display_name
	if who == _worn_by:
		return
	_worn_by = who
	for node in _worn:
		node.queue_free()
	var look := PlayerLook.of(p)
	_paint("Surface", _skin(look["tone"]))
	PlayerLook.paint_head(_head, look)
	for s: String in ["L", "R"]:
		var color: Color = [_undershirt(), PlayerLook.skin_color(look["tone"]), Color("17191d"), Color("eef1f4")][look["sleeve_" + s.to_lower()]]
		_paint("Sleeve" + s, _fabric(color, true))
	_paint("Sock", PlayerLook.sock(_club) if look["high_socks"] else _fabric(Color("e1e6ed")))
	sk.set_bone_pose_scale(idx["Head"], look["face"])
	_worn = PlayerLook.wear(sk, look, keeper, 34.0 if on_field else 66.0)


func fit(p: PlayerData, bias: float) -> void:
	dress(p)
	var bmi := float(p.weight_kg) / pow(float(p.height_cm) / 183.0, 2.0)
	mass = clampf((bmi - 85.0) / 21.0 - bias * 0.22, -0.85, 1.0)
	strength = clampf(bias + (bmi - 85.0) / 45.0, 0.0, 1.0)
	for mesh in uniforms:
		if mesh.get_blend_shape_count() >= 2:
			mesh.set_blend_shape_value(0, mass)
			mesh.set_blend_shape_value(1, strength)
	if shirt_name != null:
		shirt_name.text = p.display_name
		shirt_name.pixel_size = 0.00063 * minf(1.0, 4.0 / maxf(1.0, p.display_name.length()))
		shirt_no.text = str(p.jersey_number())
		_numbers()

static func _suffix(s: int) -> String:
	return "L" if s == LEFT else "R"

func _joint(key: String, parent: String) -> Vector3:
	var from: Transform3D = rest[parent]
	var to: Transform3D = rest[key]
	return joints[parent] + rotations[parent] * (to.origin - from.origin)

func _rotate(key: String, parent: String, delta: Basis) -> void:
	var from: Transform3D = rest[parent]
	var to: Transform3D = rest[key]
	joints[key] = _joint(key, parent)
	rotations[key] = delta
	var local: Basis = (rotations[parent] * from.basis).transposed() * delta * to.basis
	sk.set_bone_pose_rotation(idx[key], local.get_rotation_quaternion())

# Triangle solution with a signed pole. No bone scale changes even when the target is far away.
func _chain(a: String, b: String, c: String, parent: String, end: Vector3, pole: Vector3, base: Basis) -> Basis:
	var origin := _joint(a, parent)
	var ab: Vector3 = rest[b].origin - rest[a].origin
	var bc: Vector3 = rest[c].origin - rest[b].origin
	var aim := end - origin
	var axis := aim.normalized() if aim.length_squared() > 0.00001 else Vector3.DOWN
	var side := pole.slide(axis)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT.slide(axis)
	var d := clampf(aim.length(), absf(ab.length() - bc.length()) + 0.055, ab.length() + bc.length() - 0.001)
	var along := (d*d + ab.length_squared() - bc.length_squared()) / (2.0*d)
	var first := axis*along + side.normalized()*sqrt(maxf(0, ab.length_squared() - along*along))
	var upper := Basis(Quaternion((base*ab).normalized(), first.normalized())) * base
	var lower := Basis(Quaternion((upper*bc).normalized(), (axis*d - first).normalized())) * upper
	_rotate(a, parent, upper)
	_rotate(b, a, lower)
	return lower

func _leg(s: int, angles: Vector3, height: float, air: float, running: bool, plant := 0.0, foot := Vector3.ZERO) -> void:
	var k := _suffix(s)
	var spread := clampf(absf(angles.z) * 0.008, 0.02, 0.30)
	var lead := -sin(angles.x * ANGLE)
	var ankle := Vector3(s * (0.119 + spread), 0.1 - height + air, 0.50 * lead)
	if stride_intensity > 0.0:
		# Distance drives phase. The planted foot moves back at the root's speed.
		var phase := wrapf(stride_angle - (PI if s == LEFT else 0.0), -PI, PI)
		var rate := lerpf(3.92,1.55,stride_intensity)
		var edge := rate * lerpf(0.24,0.40,stride_intensity)
		ankle.z = -clampf(phase,-edge,edge)/rate
		ankle.y -= air
		if absf(phase) > edge:
			# Heel folds up behind the hip before the knee leads forward.
			var u := fposmod(phase - edge, TAU) / (TAU - 2.0 * edge)
			var wave := sin(u * TAU)
			ankle.z = -edge / rate * cos(PI * u) - 0.19 * wave * stride_intensity
			ankle.y += sin(PI * u) * (0.08 + stride_intensity * (0.30 + 0.19 * wave))
	elif keeper and stance:
		ankle = Vector3(s * 0.305, 0.1 - height, 0.19)
	elif not running and absf(angles.z) < 11 and angles.x < -60:
		var rise := smoothstep(60.0, 96.0, -angles.x)
		ankle.z = lerpf(ankle.z, 0.19, rise)
		ankle.y += rise * 0.6
	elif running:
		ankle.y += absf(lead) * (0.19 if lead > 0 else 0.32)
	elif angles.x < -26 and absf(angles.z) >= 12:
		ankle.y += 0.15 * smoothstep(26, 45, -angles.x)
	if plant > 0.0:
		ankle = ankle.lerp(Vector3(foot.x, 0.1 - height + foot.y, foot.z), plant)
	var pole := Vector3(s * spread * (3.4 if keeper else 1.4), 0.16, 1)
	if plant > .9 and s == throwing and angles.x > 0.0 and wearer == CharacterVisualSlot.CharacterRole.PITCHER:
		# Fold the trailing heel above the knee after release.
		var kick := smoothstep(.40,.96,foot.y)
		pole = pole.lerp(Vector3(s*.29,-1.0,.0),kick)
		pole.x += s*.64*sin(kick*PI)
	_chain("Thigh"+k,"Shin"+k,"Foot"+k,"Pelvis",ankle,pole,rotations.Pelvis)
	var flex := clampf((ankle.y + height - air - 0.1) * 1.75, 0, 0.85)
	_rotate("Foot"+k,"Shin"+k,Basis.from_euler(Vector3(flex,s*spread*1.7,0)))

func _arm(s: int, goal: Vector3, chest: Basis, gripping: bool) -> void:
	var k := _suffix(s)
	var shoulder := _joint("UpperArm"+k,"Clavicle"+k)
	var reach := goal - shoulder
	var axis := reach.normalized()
	var mitt := s != throwing and bat == null and wearer != CharacterVisualSlot.CharacterRole.UMPIRE
	var palm_length := 0.15 if mitt else 0.096
	var wrist := goal - axis * palm_length
	var pole := chest * Vector3(s * 0.83, -0.91, -0.86)
	if axis.y > 0.12:
		pole = pole.lerp(chest * Vector3(s, -0.3, -1.25), smoothstep(0.12, 0.68, axis.y))
	# Treat the palm as a continuation of the forearm for the initial pole solve.
	# This keeps the wrist nearly neutral rather than folding back at short reaches.
	var upper_len: float = rest["Forearm"+k].origin.distance_to(rest["UpperArm"+k].origin)
	var lower_len: float = rest["Hand"+k].origin.distance_to(rest["Forearm"+k].origin) + palm_length
	var d := clampf(reach.length(),absf(lower_len-upper_len)+0.04,upper_len+lower_len-0.002)
	var along := (upper_len*upper_len-lower_len*lower_len+d*d)/(2.0*d)
	# A cross-body reach needs the elbow in front of the ribs, even when
	# the hand is already beyond the opposite shoulder.
	var local_goal: Vector3 = chest.transposed() * (goal - joints.Chest)
	var cross_body := 1.0 - smoothstep(-0.09,0.19,s*local_goal.x)
	if gripping or (wearer == CharacterVisualSlot.CharacterRole.PITCHER and not mitt):
		var bend := Vector3(0.69*s,-0.73,1.66)
		bend.y += 0.35*smoothstep(0.12,0.34,local_goal.y)
		if gripping:
			# Flare the lead elbow past the ribs for low/inside contact.
			bend.y += .55*(1.0-smoothstep(-.08,.20,local_goal.y))
		pole = pole.lerp(chest*bend,cross_body)
		if not gripping:
			# External rotation during arm cocking. Keep the upper arm out
			# while the ball passes behind the ear.
			var cock := smoothstep(0.22,0.46,s*local_goal.x)*(1.0-smoothstep(0.08,0.52,local_goal.z))
			pole = pole.lerp(chest*Vector3(s,0.10,0.59),cock)
	if not mitt and not gripping and not arm_elbow.is_zero_approx():
		# 투구 자세가 정한 위팔 방향 쪽에 팔꿈치를 둔다 (어깨를 사람처럼 쓰게)
		pole = pole.lerp(chest * (arm_elbow.normalized() * Vector3(s, 1, 1)), minf(arm_elbow.length(), 1.0))
	var elbow := shoulder+axis*along+pole.slide(axis).normalized()*sqrt(maxf(0,upper_len*upper_len-along*along))
	var palm_axis := (goal-elbow).normalized()
	if gripping:
		# Flex the wrist around the handle instead of extending the forearm
		# along the wood and through the other hand at the top of the swing.
		var shaft := bat.basis.y
		var radial := palm_axis.slide(shaft)
		var slack := 1.0-smoothstep(.573,.66,reach.length())
		if radial.length_squared() > .015:
			var approach := (radial.normalized()-shaft*(.39 if s==throwing else -.32)).normalized()
			palm_axis = palm_axis.slerp(approach,slack)
	wrist = goal - palm_axis * palm_length
	var fore := _chain("UpperArm"+k, "Forearm"+k, "Hand"+k, "Clavicle"+k, wrist, elbow-shoulder, chest)
	var at := _joint("Hand"+k,"Forearm"+k)
	var local := Vector3(0.02*s,-0.09,0.02).normalized()
	var tip := (goal - at).normalized()
	var hand_basis := Basis(Quaternion((fore * local).normalized(),tip)) * fore
	if gripping:
		# Align knuckle row with the handle, keeping the thumb on the barrel side.
		var handle := bat.basis.y.slide(tip).normalized()
		var knuckles := (hand_basis * Vector3.BACK).slide(tip).normalized()
		var turn := knuckles.signed_angle_to(handle,tip)
		hand_basis = Basis(tip,clampf(turn,-1.32,1.32)) * hand_basis
	_rotate("Hand"+k,"Forearm"+k,hand_basis)
	palms[s] = at + hand_basis * local * palm_length
	if mitt and _glove != null:
		_place_glove(s, hand_basis)

func _grip(p: Dictionary, chest: Basis) -> void:
	var midpoint: Vector3 = (p.hand_l + p.hand_r) * 0.5
	var grip: Vector3 = joints.Chest + chest * (midpoint - Vector3(0,0.12,0)) * 1.88
	if not target.is_finite():
		grip += chest * Vector3(-midpoint.x * .45,0.04,-.084) * smoothstep(.20,.68,absf(p.bat.y))
	# Leave an arm's thickness in front of the jersey and helmet.
	var local_grip := chest.transposed() * (grip - Vector3(joints.Chest))
	var high := smoothstep(0.21,0.36,local_grip.y)
	local_grip.x *= 1.0 - 0.32*high
	local_grip.z = maxf(local_grip.z,0.31 + 0.055*smoothstep(0.05,0.24,absf(local_grip.x)) + 0.055*high)
	grip = joints.Chest + chest*local_grip
	var axis: Vector3 = (chest * p.bat).normalized()
	var spread := clampf(((p.hand_l as Vector3).distance_to(p.hand_r) - 0.07) * 1.75, 0, 0.28)
	var offset := 0.046 + spread
	if target.is_finite():
		var away := target - grip
		axis = away.normalized()
		grip = target - axis * clampf(away.length(), 0.45, 0.685)
	for i in 3:
		for s: int in SIDES:
			var k := _suffix(s)
			var root := _joint("UpperArm"+k,"Clavicle"+k)
			var anchor := root - axis * (offset if s == throwing else -0.046)
			grip = anchor + (grip - anchor).limit_length(0.686)
		if target.is_finite():
			axis = (target-grip).normalized()
	bat.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis)),grip)
	for s: int in SIDES:
		_arm(s, grip + axis * (offset if s == throwing else -0.046), chest, true)

# Exhaust reach with the two shoulders first. Only an unreachable barrel calls for a step.
func align_contact(holder: Node3D, p: Dictionary, world: Vector3) -> void:
	for i in 4:
		target = sk.to_local(world)
		pose(holder,p,0.0,false)
		var excess := target - bat.position
		if excess.length() <= 0.697:
			break
		var delta := holder.basis * (excess - excess.normalized()*0.676)
		delta.y = minf(delta.y,0.0)
		p.shift += delta
		p.shift.y = maxf(p.shift.y,-0.32)
		p.shift.z = minf(p.shift.z,0.40) # 크게 빠진 바깥쪽 공만 홈플레이트 쪽으로 몸을 뻗는다
		pose(holder,p,0.0,false)
	target = sk.to_local(world)
	pose(holder,p,0.0,false)
	barrel_distance = clampf(bat.to_local(world).y,0,0.71)
	var inv: Basis = rotations.Chest.inverse()
	p.bat = inv * bat.basis.y
	var midpoint: Vector3 = inv * (bat.position - joints.Chest) / 1.88 + Vector3(0,0.12,0)
	var half: Vector3 = (p.hand_l-p.hand_r)*0.5
	p.hand_l = midpoint+half
	p.hand_r = midpoint-half
	target = Vector3.INF


func pose(holder: Node3D, p: Dictionary, breath: float, field: bool) -> void:
	var body: Vector3 = p.torso * ANGLE
	var shift: Vector3 = p.shift
	var look: Vector2 = p.look
	var ll: Vector3 = p.leg_l
	var rr: Vector3 = p.leg_r
	var running := (ll.x * rr.x < -300 and absf(ll.z) <= 5.0)
	var air := maxf(0, shift.y)
	shift.y += breath
	if keeper and stance:
		shift.y -= 0.51 + block*0.13
		shift.x += clampf(mitt_target.x if mitt_target.is_finite() else 0.0,-0.22,0.22)*receive
	elif field and body.x > 0.85:
		shift.y -= (body.x-0.85)*0.55
	# Move the hips down to respect the reach of the planted leg.
	var spread := maxf(absf(ll.z), absf(rr.z)) * 0.008
	var stride := maxf(sin(rr.x*ANGLE), sin(ll.x*ANGLE)) * 0.50
	if not running:
		var lift_angle := -minf(ll.x,rr.x)
		# The raised foot no longer limits hip height. Fade this term out
		# before the knee comes up, rather than snapping at sixty degrees.
		stride = maxf(stride,sin(lift_angle*ANGLE)*.5*(1.0-smoothstep(18,54,lift_angle)))
	shift.y = minf(shift.y, air - 0.017 - 0.67 * (spread*spread + stride*stride))
	# 붙인 발: 슬롯 기준 발 자리를 몸 기준으로 바꾸고, 다리가 닿도록 엉덩이를 낮춘다
	var plant: Vector2 = p.get("plant", Vector2.ZERO)
	var feet := {}
	var inv := Basis(Vector3.UP, float(p.yaw)*ANGLE).inverse()
	for s: int in SIDES:
		var w: float = plant.x if s == LEFT else plant.y
		if w > 0.0:
			var k := _suffix(s)
			var f: Vector3 = p.foot_l if s == LEFT else p.foot_r
			var loc: Vector3 = inv * (Vector3(f.x, 0, f.z) - Vector3(shift.x, 0, shift.z))
			loc.y = f.y
			feet[s] = loc
			var hip: Vector3 = rest["Thigh"+k].origin
			var reach: float = (rest["Shin"+k].origin.distance_to(hip) + rest["Foot"+k].origin.distance_to(rest["Shin"+k].origin)) * 0.975
			var d := Vector2(loc.x - hip.x, loc.z - hip.z).length()
			shift.y = minf(shift.y, lerpf(shift.y, sqrt(maxf(reach*reach - d*d, 0.04)) - hip.y + 0.1 + f.y, w))
	if stride_intensity > 0.0:
		shift.y = -0.093 + 0.084 * stride_intensity * sin(stride_angle)*sin(stride_angle)
	holder.rotation.y = float(p.yaw)*ANGLE
	holder.position = shift
	var parent := "Root"
	for i in SPINE.size():
		var bone: String = SPINE[i]
		var bend: Vector3 = body * float(FLEX[i])
		bend.x = body.x * (0.56 + 0.44 * float(FLEX[i]))
		if i == 0:
			bend.x *= 0.28
		_rotate(bone,parent,Basis.from_euler(bend))
		parent = bone
	var chest: Basis = rotations.Chest
	var yaw := clampf(wrapf(look.x - float(p.yaw) - p.torso.y,-180,180), -85,85)
	var head := Basis.from_euler(Vector3(clampf(look.y*ANGLE,body.x-1.25,body.x+0.68),body.y+yaw*ANGLE,body.z*0.27)) # 뜬공을 볼 때 고개를 70도까지 젖힌다
	_rotate("Neck","Chest",chest.slerp(head,0.42))
	_rotate("Head","Neck",head)
	_leg(LEFT,ll,shift.y,air,running,plant.x,feet.get(LEFT,Vector3.ZERO))
	_leg(RIGHT,rr,shift.y,air,running,plant.y,feet.get(RIGHT,Vector3.ZERO))
	for s: int in SIDES:
		var hand: Vector3 = p.hand_l if s == LEFT else p.hand_r
		var lift := smoothstep(0.15,0.38,hand.y)
		_rotate("Clavicle"+_suffix(s),"Chest",chest * Basis(Vector3.BACK, s*0.24*lift))
	if bat != null and bat.visible:
		_grip(p,chest)
		return
	arm_elbow = p.get("elbow", Vector3.ZERO)
	for s: int in SIDES:
		var hand: Vector3 = p.hand_l if s == LEFT else p.hand_r
		var base := Vector3(s * 0.0999,0.1115,0.0115)
		var shoulder := _joint("UpperArm"+_suffix(s),"Clavicle"+_suffix(s))
		var dir := chest * (hand - base)
		var reach := dir.length()
		var goal := shoulder + dir.normalized() * minf(0.76, reach * 2.27 + 0.034)
		if s == throwing:
			goal = shoulder + dir.normalized() * minf(0.696, reach * 2.27 + 0.034)
		if not field and plant.is_zero_approx() and hand.y < -0.08 and hand.z < 0.05 and absf(hand.x) > 0.18:
			goal = Vector3(s * (0.326+mass*.035),0.793,0.085)
		if stride_intensity > 0.0:
			var swing := -s * sin(stride_angle - 0.16) * stride_intensity
			goal = shoulder + chest * Vector3(s * (0.045 - 0.095 * swing), -0.33 + 0.26 * swing, 0.21 + 0.34 * swing)
		if bar.is_finite():
			goal = Vector3(s*0.38,bar.y,bar.z) - shift
		elif s != throwing and mitt_target.is_finite():
			goal = goal.lerp(mitt_target - shift,receive)
		_arm(s,goal,chest,false)

func hand_world(glove: bool) -> Vector3:
	if glove and _glove != null and palms.has(-throwing):
		return sk.to_global(palms[-throwing] + _glove.basis * GLOVE_POCKET) # 공은 주머니 안에 앉는다
	return sk.to_global(palms[-throwing if glove else throwing])
