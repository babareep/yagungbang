class_name PlayerLook
extends RefCounted
## 선수마다 다른 겉모습(선글라스, 수염, 머리, 소매, 양말, 목걸이, 얼굴형). 저장하지 않고 선수 id와 이름으로 늘 같게 정한다.

enum Eyes { NONE, SUN, SUN_ON_CAP, GLASSES }
enum Beard { NONE, STUBBLE, MUSTACHE, GOATEE, FULL }
enum Sleeve { TEAM, BARE, BLACK, WHITE }

# 모델의 피부 정점색(선형 약 0.6, 0.3, 0.1)에 곱할 값. 밝은 피부부터 어두운 피부까지
const SKIN_TONES: Array[Vector3] = [Vector3(1.25, 1.5, 2.2), Vector3(1.12, 1.25, 1.6), Vector3(1.0, 1.0, 1.0), Vector3(0.82, 0.74, 0.7), Vector3(0.55, 0.45, 0.45)]
const HAIRS: Array[Color] = [Color("15120f"), Color("5a3219"), Color("c99a4a"), Color("8c2f1c")]
const LENSES: Array[Color] = [Color("101216"), Color("1f6fd6"), Color("f07a12"), Color("c8242c"), Color("22a06b")]
const FRAMES: Array[Color] = [Color("0d0e10"), Color("f4f4f4"), Color("d8272d")]
const HEAD := Vector3(0.0, 1.58, 0.0) # 머리 뼈 자리. 아래 좌표는 모두 모델 기준이다

# 얼굴에 3mm 띄운 껍질을 씌우고 수염·눈 밑 검은 칠·머리색을 위치로 칠한다
const FACE_SHADER := """
shader_type spatial;
render_mode cull_back;
uniform int beard = 0;
uniform bool eye_black = false;
uniform vec4 hair : source_color;
uniform vec3 skin = vec3(0.6, 0.3, 0.1);
varying vec3 at;
varying float is_hair;
void vertex() {
	at = VERTEX + vec3(0.0, 1.58, 0.0);
	is_hair = COLOR.r;
}
float inside(vec2 p, vec2 c, vec2 r) { return 1.0 - length((p - c) / r); }
void fragment() {
	vec2 p = vec2(abs(at.x), at.y);
	vec3 c = hair.rgb;
	bool keep = is_hair > 0.5 && at.y < 1.745;
	bool front = is_hair < 0.5 && at.z > 0.0;
	bool lips = inside(p, vec2(0.0, 1.634), vec2(0.034, 0.0125)) > 0.0;
	bool mustache = p.x < 0.036 && at.y > 1.640 && at.y < 1.6535 - p.x * 0.15 && at.z > 0.08;
	bool goatee = p.x < 0.030 && at.y < 1.630 && at.z > 0.05;
	bool jaw = at.y < 1.628 + smoothstep(0.04, 0.095, p.x) * 0.045 && at.z > -0.01;
	if (front && !lips) {
		if (beard == 1) { keep = jaw || mustache; c = mix(skin, hair.rgb, 0.42); }
		else if (beard == 2) keep = mustache;
		else if (beard == 3) keep = mustache || goatee;
		else if (beard == 4) keep = mustache || jaw;
	}
	if (front && eye_black && p.x > 0.019 && p.x < 0.052 && abs(at.y - 1.674) < 0.0065) {
		keep = true;
		c = vec3(0.008);
	}
	if (!keep) discard;
	ALBEDO = c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}
"""

const SOCK_SHADER := """
shader_type spatial;
uniform vec4 sock : source_color;
uniform vec4 pants : source_color;
void fragment() {
	ALBEDO = COLOR.a < 0.40 ? sock.rgb : COLOR.rgb * pants.rgb;
	ROUGHNESS = 0.87;
	SPECULAR = 0.22;
}
"""

static var _socks: Dictionary = {} # 팀 색 -> 양말 재질
static var _face: ArrayMesh
static var _shader: Shader
static var _lens: ArrayMesh
static var _rim: ArrayMesh
static var _split: Dictionary = {} # 메시 이름 -> 나눈 메시. 모델 파일은 화면이 바뀔 때 다시 읽혀 메시가 새로 생기므로 이름으로 기억한다


static func of(p: PlayerData) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = (p.player_id + p.display_name).hash()
	r.randi()
	var look := {
		"tone": r.rand_weighted([1.0, 0.0, 1.5, 1.2, 1.3]) if p.is_foreign_regular() else r.rand_weighted([1.2, 2.0, 1.6, 0.3, 0.0]),
		"eyes": r.rand_weighted([58.0, 23.0, 10.0, 9.0]),
		"lens": r.randi() % LENSES.size(),
		"frame": r.randi() % FRAMES.size(),
		"beard": r.rand_weighted([48.0, 14.0, 9.0, 16.0, 13.0]),
		"hair": r.rand_weighted([68.0, 20.0, 8.0, 4.0]),
		"long_hair": r.randf() < 0.2,
		"eye_black": r.randf() < 0.15,
		"necklace": r.randf() < 0.22,
		"high_socks": r.randf() < 0.28,
		"sleeve_l": r.rand_weighted([40.0, 40.0, 12.0, 8.0]),
		"face": Vector3(r.randf_range(0.90, 1.10), r.randf_range(0.94, 1.08), r.randf_range(0.96, 1.05)),
	}
	look["sleeve_r"] = look["sleeve_l"] if r.randf() < 0.75 else (Sleeve.BARE if look["sleeve_l"] != Sleeve.BARE else Sleeve.TEAM)
	# 밋밋한 선수가 없게, 눈에 띄는 것이 하나도 없으면 하나를 준다
	if look["eyes"] == Eyes.NONE and look["beard"] <= Beard.STUBBLE and look["hair"] == 0 and not look["long_hair"] and not look["necklace"] and not look["high_socks"]:
		match r.randi() % 3:
			0: look["eyes"] = Eyes.SUN
			1: look["high_socks"] = true
			2: look["long_hair"] = true
	return look


static func skin_color(tone: int) -> Color:
	var t: Vector3 = SKIN_TONES[tone] * Vector3(0.6314, 0.2549, 0.1294)
	return Color(t.x, t.y, t.z).linear_to_srgb()


static func sock(color: Color) -> ShaderMaterial:
	if not _socks.has(color):
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = SOCK_SHADER
		m.set_shader_parameter("sock", color)
		m.set_shader_parameter("pants", Color("e1e6ed"))
		_socks[color] = m
	return _socks[color]


## 머리·목에 붙는 것들을 새로 단다. 돌려준 노드는 다음 선수로 바뀔 때 지운다.
static func wear(sk: Skeleton3D, look: Dictionary, masked: bool, far: float) -> Array[Node]:
	var head := _holder(sk, "Head")
	var worn: Array[Node] = [head]
	var hair: Color = HAIRS[look["hair"]]
	if _shader == null:
		_shader = Shader.new()
		_shader.code = FACE_SHADER
	if look["beard"] != Beard.NONE or look["eye_black"] or look["hair"] != 0:
		var paint := ShaderMaterial.new()
		paint.shader = _shader
		paint.set_shader_parameter("beard", look["beard"])
		paint.set_shader_parameter("eye_black", look["eye_black"])
		paint.set_shader_parameter("hair", hair)
		var s := skin_color(look["tone"]).srgb_to_linear()
		paint.set_shader_parameter("skin", Vector3(s.r, s.g, s.b))
		_add(head, _face, paint, far)
	if look["long_hair"]:
		var lock := SphereMesh.new()
		lock.radius = 0.5
		lock.height = 1.0
		lock.radial_segments = 16
		lock.rings = 8
		var tail := _add(head, lock, _mat(hair, 0.85), far)
		tail.scale = Vector3(0.175, 0.17, 0.075)
		tail.position = Vector3(0.0, 1.605, -0.078) - HEAD
	if look["eyes"] != Eyes.NONE and not masked:
		if _lens == null:
			_lens = _strip(false)
			_rim = _strip(true)
		var frame := _mat(FRAMES[look["frame"]], 0.4)
		if look["eyes"] == Eyes.GLASSES:
			for side: float in [-1.0, 1.0]:
				var ring := TorusMesh.new()
				ring.inner_radius = 0.0185
				ring.outer_radius = 0.0235
				ring.rings = 20
				ring.ring_segments = 6
				var eye := _add(head, ring, frame, far)
				eye.position = Vector3(0.033 * side, 1.693, 0.121) - HEAD
				eye.rotation = Vector3(PI / 2.0, 0.0, -0.22 * side)
			_add(head, _rim, frame, far).position.y = -0.012
		else:
			var glass := _mat(LENSES[look["lens"]], 0.15)
			for part: Array in [[_lens, glass], [_rim, frame]]:
				var piece := _add(head, part[0], part[1], far)
				if look["eyes"] == Eyes.SUN_ON_CAP:
					piece.position = Vector3(0.0, 0.082, 0.004)
					piece.scale = Vector3(1.06, 1.0, 1.0)
	if look["necklace"]:
		var chest := _holder(sk, "Chest")
		worn.append(chest)
		var chain := TorusMesh.new()
		chain.inner_radius = 0.094
		chain.outer_radius = 0.105
		chain.rings = 28
		chain.ring_segments = 6
		var gold := _mat(Color("f2c230"), 0.3)
		gold.metallic = 0.4
		var loop := _add(chest, chain, gold, far)
		loop.position = Vector3(0.0, 1.500, 0.032) - Vector3(0.0, 1.36, 0.0)
		loop.rotation.x = 0.42
	return worn


static func _holder(sk: Skeleton3D, bone: String) -> BoneAttachment3D:
	var holder := BoneAttachment3D.new()
	sk.add_child(holder)
	holder.bone_name = bone
	return holder


static func _add(holder: Node3D, mesh: Mesh, mat: Material, far: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.visibility_range_end = far
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(node)
	return node


static func _mat(color: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## 얼굴을 감싸는 고글 모양 띠. rim이면 위쪽 테와 다리만 만든다.
static func _strip(rim: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var out := 0.002 if rim else 0.0
	for i: int in 49:
		var t := deg_to_rad(lerpf(-100.0, 100.0, i / 48.0))
		var x := (0.108 + out) * sin(t)
		var z := 0.004 + (0.126 + out) * cos(t)
		var side := absf(x) if z > 0.0 else 0.108
		var low := 1.712 - 0.040 * smoothstep(0.004, 0.022, side) * (1.0 - smoothstep(0.058, 0.098, side)) - 0.009
		var top := 1.714
		if rim:
			low = 1.707
			top = 1.717
		for y: float in [low, top]: # 앞면이 바깥을 보는 순서
			st.set_normal(Vector3(x, (y - 1.69) * 0.8, z).normalized())
			st.add_vertex(Vector3(x, y, z) - HEAD)
	return st.commit()


## 가장 자세한 유니폼 메시에서 얼굴·머리카락 면만 떼어 살짝 띄운다. 정점색 빨강 = 머리카락.
static func _make_face(mesh: Mesh) -> void:
	var a := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f: int in range(0, index.size(), 3):
		if verts[index[f]].y < 1.575 or verts[index[f + 1]].y < 1.575 or verts[index[f + 2]].y < 1.575:
			continue
		var c := colors[index[f]]
		var hair: bool = c.r < 0.08
		if hair and verts[index[f]].z > 0.07: # 눈동자·눈썹
			continue
		if not hair and not (c.r > 0.25 and c.r > c.g * 1.4):
			continue
		for k: int in 3:
			var v := index[f + k]
			st.set_color(Color(1, 0, 0) if hair else Color(0, 0, 0))
			st.set_normal(normals[v])
			st.add_vertex(verts[v] + normals[v] * 0.003 - HEAD)
	_face = st.commit()


## 유니폼 메시에서 상의, 소매(왼쪽·오른쪽), 종아리를 따로 칠할 수 있는 면으로 나눈다. 메시마다 한 번만 한다.
static func split(node: MeshInstance3D) -> ArrayMesh:
	var src := node.mesh as ArrayMesh
	var saved := String(node.name)
	if _split.has(saved):
		return _split[saved]
	if _face == null and node.name == "Uniform":
		_make_face(src)
	var out := ArrayMesh.new()
	out.blend_shape_mode = src.blend_shape_mode
	for i: int in src.get_blend_shape_count():
		out.add_blend_shape(src.get_blend_shape_name(i))
	for s: int in src.get_surface_count():
		var mat := src.surface_get_material(s)
		var part := String(mat.resource_name)
		var a := src.surface_get_arrays(s)
		var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var groups := {part: index}
		if part in ["Club", "Cotton"]:
			groups = {part: PackedInt32Array()}
			var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var per := bones.size() / verts.size()
			if part == "Cotton": # 양말 윗선을 매끈하게 긋도록 원래 높이를 정점색 투명도에 적어 둔다
				var tint: PackedColorArray = a[Mesh.ARRAY_COLOR]
				for v: int in verts.size():
					tint[v].a = clampf(verts[v].y, 0.0, 1.0)
				a[Mesh.ARRAY_COLOR] = tint
			for f: int in range(0, index.size(), 3):
				var v := index[f]
				var top := 0
				for j: int in per:
					if weights[v * per + j] > weights[v * per + top]:
						top = j
				var bone := String(node.skin.get_bind_name(bones[v * per + top]))
				var mid_y := (verts[v].y + verts[index[f + 1]].y + verts[index[f + 2]].y) / 3.0
				var key := part
				if part == "Club" and (bone.begins_with("UpperArm") or bone.begins_with("Forearm") or bone.begins_with("Hand")):
					# 유니폼 소매 끝의 띠는 팔 바깥에 있다. 그건 팀 색으로 두고 팔만 따로 칠한다
					var from := Vector3(0.205 * signf(verts[v].x), 1.47, 0.0)
					var axis := (Vector3(0.325 * signf(verts[v].x), 1.16, 0.0) - from).normalized()
					var off := (verts[v] - from) - axis * (verts[v] - from).dot(axis)
					if not bone.begins_with("UpperArm") or off.length() < 0.068:
						if mid_y > 1.31:
							continue # 유니폼 속에 가려진 팔은 겨드랑이로 삐져나와 보인다
						key = "Sleeve" + bone.right(1)
				elif part == "Cotton" and bone.begins_with("Shin"):
					key = "Sock"
				elif bone != "Head" and mid_y > 1.03:
					key = "Shirt" if part == "Cotton" else "Piping"
				if not groups.has(key):
					groups[key] = PackedInt32Array()
				var g: PackedInt32Array = groups[key]
				g.append_array([index[f], index[f + 1], index[f + 2]])
				groups[key] = g
		for key: String in groups:
			if (groups[key] as PackedInt32Array).is_empty():
				continue
			a[Mesh.ARRAY_INDEX] = groups[key]
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, src.surface_get_blend_shape_arrays(s))
			var label := mat
			if key != part:
				label = StandardMaterial3D.new()
				label.resource_name = key
			out.surface_set_material(out.get_surface_count() - 1, label)
	_split[saved] = out
	return out
