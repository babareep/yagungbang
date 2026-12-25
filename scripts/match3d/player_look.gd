class_name PlayerLook
extends RefCounted
## 선수마다 다른 겉모습(선글라스, 수염, 머리, 소매, 양말, 목걸이, 이목구비). 저장하지 않고 선수 id와 이름으로 늘 같게 정한다.

enum Eyes { NONE, SUN, SUN_ON_CAP, GLASSES }
enum Beard { NONE, STUBBLE, MUSTACHE, GOATEE, FULL, PATCH, STRAP }
enum Sleeve { TEAM, BARE, BLACK, WHITE }

# 모델의 피부 정점색(선형 약 0.6, 0.3, 0.1)에 곱할 값. 밝은 피부부터 어두운 피부까지
const SKIN_TONES: Array[Vector3] = [Vector3(1.25, 1.5, 2.2), Vector3(1.12, 1.25, 1.6), Vector3(1.0, 1.0, 1.0), Vector3(0.82, 0.74, 0.7), Vector3(0.55, 0.45, 0.45)]
const HAIRS: Array[Color] = [Color("15120f"), Color("5a3219"), Color("c99a4a"), Color("8c2f1c"), Color("9aa0a6"), Color("e8d9a8")]
const IRISES: Array[Color] = [Color("3a1d10"), Color("6b3f1d"), Color("3f6b4a"), Color("3d6fa8"), Color("6f7f8c")]
const LENSES: Array[Color] = [Color("101216"), Color("1f6fd6"), Color("f07a12"), Color("c8242c"), Color("22a06b")]
const FRAMES: Array[Color] = [Color("0d0e10"), Color("f4f4f4"), Color("d8272d")]
const HEAD := Vector3(0.0, 1.58, 0.0) # 머리 뼈 자리. 아래 좌표는 모두 모델 기준이다

# 머리는 몸에서 떼어 뼈대 좌표 그대로 그린다. 정점 위치로 눈·눈썹·코·입·턱·귀를 옮기고 수염과 주름을 칠한다.
# 목과 만나는 곳(높이 1.58)과 모자에 닿는 이마는 움직이지 않는다
const HEAD_SHADER := """
shader_type spatial;
uniform vec3 tone = vec3(1.0);
uniform vec4 base : source_color = vec4(1.0, 0.97, 0.94, 1.0);
uniform vec4 hair : source_color = vec4(0.08, 0.07, 0.06, 1.0);
uniform vec4 iris : source_color = vec4(0.2, 0.1, 0.05, 1.0);
uniform vec3 jaw = vec3(0.0); // 턱 너비, 턱 길이, 광대
uniform vec3 nose = vec3(0.0); // 너비, 높이, 길이
uniform vec4 eye = vec4(1.0, 1.0, 0.0, 0.0); // 가로, 세로, 기울기, 간격
uniform vec4 brow = vec4(1.0, 0.0, 0.0, 1.0); // 두께, 기울기, 높이, 길이
uniform vec3 mouth = vec3(1.0, 1.0, 0.0); // 너비, 두께, 입꼬리
uniform vec2 ear = vec2(1.0, 0.0); // 크기, 벌어짐
uniform vec4 lip = vec4(1.0);
uniform int beard = 0;
uniform int cut = 0; // 0 보통, 1 짧게 깎음, 2 긴 구레나룻
uniform bool eye_black = false;
uniform float age = 0.0;
uniform float freckle = 0.0;
uniform float flush = 0.0;
uniform vec2 mole = vec2(0.0);
uniform float scar = 0.0; // 부호는 왼쪽·오른쪽
uniform float fold = 1.0; // 팔자 주름과 눈 밑 그늘
uniform vec4 relief = vec4(1.0); // 눈두덩, 광대, 볼 패임, 턱 근육
varying vec3 at;
varying vec3 flat_n;
float hill(vec2 p, vec2 c, vec2 r) { vec2 d = (p - c) / r; return exp(-dot(d, d)); }
// 살의 높낮이 (m). 정점은 이만큼 실제로 움직이고, 가까이서는 빛도 이 굴곡을 따라 꺾인다
float flesh_height(vec3 v) {
	vec2 p = vec2(abs(v.x), v.y);
	float h = 0.0;
	h -= 0.0050 * relief.x * hill(p, vec2(0.031, 1.6965), vec2(0.021, 0.0115));
	h -= 0.0022 * hill(p, vec2(0.017, 1.697), vec2(0.007, 0.010));
	h += 0.0036 * relief.x * hill(p, vec2(0.036, 1.7165), vec2(0.028, 0.0075));
	h -= 0.0018 * hill(p, vec2(0.0, 1.699), vec2(0.010, 0.009));
	h += 0.0011 * hill(p, vec2(0.033, 1.6845), vec2(0.018, 0.0032));
	h -= 0.0014 * (0.5 + age) * fold * hill(p, vec2(0.033, 1.6795), vec2(0.019, 0.0028));
	h += 0.0042 * relief.y * hill(p, vec2(0.061, 1.671), vec2(0.022, 0.0115));
	h -= 0.0030 * relief.z * hill(p, vec2(0.060, 1.640), vec2(0.024, 0.020));
	h += 0.0032 * relief.w * hill(p, vec2(0.088, 1.622), vec2(0.018, 0.022));
	float run = clamp((1.660 - p.y) / 0.040, 0.0, 1.0);
	float off = p.x - (0.0215 + run * 0.0145);
	float along = smoothstep(0.0, 0.15, run) * (1.0 - smoothstep(0.75, 1.0, run));
	h += along * (0.0018 * exp(-pow((off - 0.0055) / 0.0055, 2.0)) - (0.0016 + 0.0012 * age) * fold * exp(-pow(off / 0.0026, 2.0)));
	h -= 0.0013 * hill(p, vec2(0.0, 1.6375), vec2(0.0032, 0.0075));
	h += 0.0008 * hill(p, vec2(0.0062, 1.6370), vec2(0.0026, 0.0075));
	h += 0.0016 * hill(p, vec2(0.0, 1.6255), vec2(0.021, 0.0036));
	h += 0.0022 * hill(p, vec2(0.0, 1.6172), vec2(0.017, 0.0036));
	h -= 0.0026 * hill(p, vec2(0.0, 1.6212), vec2(0.026, 0.0012));
	h -= 0.0030 * hill(p, vec2(0.0, 1.6060), vec2(0.019, 0.0040));
	h -= 0.0020 * fold * hill(p, vec2(0.0315, 1.6215), vec2(0.0050, 0.0050));
	h += 0.0040 * hill(p, vec2(0.0, 1.5940), vec2(0.017, 0.0090));
	h -= 0.0016 * hill(p, vec2(0.0195, 1.6560), vec2(0.0022, 0.0070));
	h -= 0.0026 * hill(p, vec2(0.088, 1.716), vec2(0.016, 0.018));
	return h * smoothstep(1.580, 1.590, v.y) * smoothstep(0.0, 0.03, v.z);
}
float grain(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(grain(i), grain(i + vec2(1, 0)), f.x), mix(grain(i + vec2(0, 1)), grain(i + vec2(1, 1)), f.x), f.y);
}
float near(vec2 p, vec2 c, vec2 r) { return 1.0 - smoothstep(0.35, 1.0, length((p - c) / r)); }
void vertex() {
	vec3 v = VERTEX;
	at = v;
	flat_n = NORMAL;
	float side = v.x < 0.0 ? -1.0 : 1.0;
	float free = smoothstep(1.580, 1.600, v.y);
	bool dark = COLOR.r < 0.04 && COLOR.g < 0.015;
	float front = smoothstep(0.0, 0.06, v.z);
	// 턱과 광대
	float low = 1.0 - smoothstep(1.615, 1.675, v.y);
	v.x *= 1.0 + free * low * jaw.x;
	v.y -= free * low * front * jaw.y;
	v.z += free * low * front * jaw.y * 0.45;
	float bone = near(vec2(abs(at.x), at.y), vec2(0.066, 1.665), vec2(0.05, 0.035)) * front;
	v.x += side * bone * jaw.z;
	v.z += bone * jaw.z * 0.8;
	// 코
	float n = near(at.xy, vec2(0.0, 1.664), vec2(0.036, 0.040)) * step(0.09, at.z);
	float tip = near(at.xy, vec2(0.0, 1.657), vec2(0.030, 0.022)) * step(0.10, at.z);
	v.x += at.x * tip * nose.x;
	v.z += n * nose.y;
	v.y -= tip * nose.z;
	// 눈: 흰자, 눈동자, 눈꺼풀이 함께 움직인다
	vec2 c = vec2(0.034 * side, 1.6955);
	float e = near(at.xy, c, vec2(0.036, 0.026)) * step(0.07, at.z);
	bool brows = dark && at.z > 0.07 && at.y > 1.7025 && at.y < 1.735;
	if (!brows) {
		vec2 d = at.xy - c;
		vec2 q = vec2(d.x * eye.x, d.y * eye.y + d.x * side * eye.z);
		v.xy += (q - d) * e;
		v.x += side * eye.w * e;
	} else {
		vec2 b = vec2(0.036 * side, 1.7135);
		vec2 d = at.xy - b;
		v.x = b.x + d.x * brow.w + side * eye.w;
		v.y = b.y + d.y * brow.x + d.x * side * brow.y + brow.z;
		v.z += 0.0012;
	}
	// 입
	float m = near(at.xy, vec2(0.0, 1.622), vec2(0.052, 0.024)) * step(0.07, at.z);
	v.x += at.x * (mouth.x - 1.0) * m;
	v.y += (at.y - 1.622) * (mouth.y - 1.0) * m + (abs(at.x) - 0.012) * mouth.z * m;
	// 귀
	float out_ear = smoothstep(0.088, 0.100, abs(at.x)) * smoothstep(1.64, 1.655, at.y) * (1.0 - smoothstep(1.71, 1.72, at.y));
	v.x += side * out_ear * ear.y;
	v.y += out_ear * (at.y - 1.68) * (ear.x - 1.0);
	v.z -= out_ear * ear.y * 0.4;
	v += normalize(vec3(at.x, 0.0, max(at.z, 0.01))) * flesh_height(at);
	VERTEX = v;
}
void fragment() {
	vec3 c = COLOR.rgb;
	vec2 p = vec2(abs(at.x), at.y);
	bool front = at.z > 0.0;
	bool dark = c.r < 0.04 && c.g < 0.015;
	bool in_eye = front && at.z > 0.08 && at.y > 1.686 && at.y < 1.7025;
	bool skin = c.r > 0.25 && c.r > c.g * 1.4 && c.g > c.b;
	bool close = VERTEX.z > -11.0;
	vec3 flesh = vec3(0.6314, 0.2549, 0.1294) * tone;
	float fuzz = close ? noise(at.xy * vec2(1500.0, 420.0) + at.z * 300.0) : 0.5; // 털 결
	vec3 strand = hair.rgb * (0.55 + 0.9 * fuzz);
	float h = flesh_height(at);
	float bristle = 0.0; // 털이 덮은 정도
	ROUGHNESS = 0.62;
	SPECULAR = 0.35;
	if (in_eye && !skin) {
		if (c.r < 0.12 && c.r > 0.02) c = iris.rgb;
		else if (c.r > 0.3) c *= 0.55 + 0.45 * smoothstep(1.7010, 1.6965, at.y); // 윗눈꺼풀 그늘
		ROUGHNESS = 0.12;
		SPECULAR = 0.6;
	} else if (dark) {
		bool on_brow = at.z > 0.07 && at.y < 1.735;
		c = cut == 1 && !on_brow ? mix(flesh, strand, 0.62) : (on_brow ? mix(flesh, strand, 0.72 + 0.28 * fuzz) : strand);
		ROUGHNESS = 0.8;
	} else if (skin) {
		// 얼굴 부위마다 핏기가 다르다: 코끝·볼·귀는 붉고, 이마는 노랗고, 턱은 푸르스름하다
		c = flesh * mix(vec3(1.0), c / vec3(0.6314, 0.2549, 0.1294), 0.6);
		if (close) c *= 0.94 + 0.12 * noise(at.xy * 260.0);
		if (front) {
			float red = 0.55 * hill(p, vec2(0.0, 1.655), vec2(0.018, 0.012)) + (0.30 + flush) * hill(p, vec2(0.056, 1.657), vec2(0.026, 0.018));
			c = mix(c, c * vec3(1.10, 0.74, 0.70), clamp(red, 0.0, 1.0));
			c = mix(c, c * vec3(0.90, 0.93, 1.02), 0.6 * (1.0 - smoothstep(1.605, 1.640, at.y)));
			c *= 1.0 - 0.30 * hill(p, vec2(0.031, 1.6960), vec2(0.022, 0.012)) - 0.16 * fold * hill(p, vec2(0.030, 1.6825), vec2(0.018, 0.005));
			c *= clamp(1.0 + min(h, 0.0) * 48.0, 0.7, 1.0); // 패인 곳은 어둡다
			// 입술: 테두리가 번지듯 이어진다
			float bow = 1.6264 - 0.0016 * exp(-pow(p.x / 0.0035, 2.0)) + 0.0010 * exp(-pow((p.x - 0.007) / 0.004, 2.0));
			float width = 1.0 - smoothstep(0.019, 0.029, p.x);
			float top = mix(1.6215, bow, sqrt(max(width, 0.0)));
			float under = mix(1.6215, 1.6148, sqrt(max(width, 0.0)));
			float mouth_in = smoothstep(under - 0.0012, under + 0.0012, at.y) * (1.0 - smoothstep(top - 0.0010, top + 0.0010, at.y)) * step(0.001, width);
			c = mix(c, flesh * vec3(0.74, 0.52, 0.60) * lip.rgb, 0.70 * mouth_in);
			c *= 1.0 - 0.75 * hill(p, vec2(0.0, 1.6213), vec2(0.027, 0.0009));
			ROUGHNESS = mix(0.62, 0.40, max(mouth_in, hill(p, vec2(0.0, 1.66), vec2(0.012, 0.03))));
			if (close) {
				float spots = smoothstep(0.62, 0.80, noise(at.xy * 520.0)) * hill(p, vec2(0.036, 1.666), vec2(0.036, 0.016));
				c = mix(c, c * vec3(0.66, 0.50, 0.42), freckle * spots);
				if (mole != vec2(0.0)) c = mix(c, vec3(0.05, 0.025, 0.018), 1.0 - smoothstep(0.0016, 0.0026, length(at.xy - mole)));
				if (scar != 0.0) {
					vec2 s = vec2(at.x * sign(scar), at.y);
					float cut_line = 1.0 - smoothstep(0.0006, 0.0018, abs(s.x - 0.056 - (s.y - 1.665) * 0.5));
					c = mix(c, vec3(0.70, 0.36, 0.29), 0.7 * cut_line * (1.0 - smoothstep(0.014, 0.020, abs(s.y - 1.665))));
				}
			}
			// 수염: 가장자리는 성기고 안쪽은 빽빽하다
			float rough_edge = (fuzz - 0.5) * 0.007;
			float line = 1.618 + smoothstep(0.04, 0.095, p.x) * 0.050 + rough_edge;
			float jawline = 1.0 - smoothstep(line - 0.006, line + 0.002, at.y);
			float stache = smoothstep(1.6300, 1.6325, at.y + rough_edge * 0.4) * (1.0 - smoothstep(1.6430, 1.6470, at.y + p.x * 0.15 + rough_edge * 0.4)) * (1.0 - smoothstep(0.030, 0.039, p.x)) * step(0.08, at.z);
			float goat = (1.0 - smoothstep(0.018, 0.027, p.x + rough_edge)) * (1.0 - smoothstep(1.6070, 1.6115, at.y + rough_edge * 0.5)) * step(0.05, at.z);
			float tuft = (1.0 - smoothstep(0.006, 0.011, p.x + rough_edge * 0.5)) * (1.0 - smoothstep(1.6080, 1.6115, at.y)) * smoothstep(1.594, 1.599, at.y) * step(0.08, at.z);
			if (beard == 1) bristle = 0.36 * max(jawline, stache) * (0.6 + 0.8 * fuzz);
			else if (beard == 2) bristle = stache;
			else if (beard == 3) bristle = max(stache, goat);
			else if (beard == 4) bristle = max(stache, jawline);
			else if (beard == 5) bristle = tuft;
			else if (beard == 6) bristle = jawline * smoothstep(line - 0.032, line - 0.022, at.y) * (1.0 - (1.0 - smoothstep(0.015, 0.024, p.x)) * step(1.600, at.y));
			if (cut == 2) bristle = max(bristle, smoothstep(0.078, 0.084, p.x) * step(at.y, 1.70) * smoothstep(1.630, 1.640, at.y + rough_edge) * (1.0 - smoothstep(0.034, 0.046, at.z + rough_edge)));
			bristle *= 1.0 - 0.9 * mouth_in;
			c = mix(c, strand, bristle);
			ROUGHNESS = mix(ROUGHNESS, 0.85, bristle);
			if (eye_black) c = mix(c, vec3(0.012), 0.9 * smoothstep(0.018, 0.023, p.x) * (1.0 - smoothstep(0.044, 0.051, p.x)) * (1.0 - smoothstep(0.0032, 0.0058, abs(at.y - 1.6745 + (p.x - 0.034) * 0.08))));
		}
	}
	if (close && front && !in_eye) {
		// 굴곡의 기울기만큼 면을 꺾어 빛과 그늘을 만든다
		const float d = 0.0009;
		float hx = flesh_height(at + vec3(d, 0.0, 0.0)) - flesh_height(at - vec3(d, 0.0, 0.0));
		float hy = flesh_height(at + vec3(0.0, d, 0.0)) - flesh_height(at - vec3(0.0, d, 0.0));
		vec3 g = vec3(hx, hy, 0.0) / (2.0 * d);
		g.x += (fuzz - 0.5) * 0.5 * max(bristle, dark ? 0.8 : 0.0);
		vec3 n = normalize(flat_n);
		n = normalize(n - 1.45 * (g - n * dot(g, n)));
		NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	}
	ALBEDO = c * base.rgb;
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
static var _heads: Array[ArrayMesh] = [] # 가까이, 멀리에서 쓰는 머리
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
		"beard": r.rand_weighted([44.0, 13.0, 9.0, 14.0, 11.0, 5.0, 4.0]),
		"hair": r.rand_weighted([64.0, 20.0, 7.0, 4.0, 2.0, 3.0]),
		"long_hair": r.randf() < 0.2,
		"eye_black": r.randf() < 0.08,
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
	look.merge(_features(r, p.is_foreign_regular(), p.age))
	return look


## 이목구비. 겹치는 얼굴이 없게 모두 이어지는 값으로 뽑는다
static func _features(r: RandomNumberGenerator, foreign: bool, years: int) -> Dictionary:
	# 가운데 값은 다 비슷해 보인다. 양 끝으로 밀어 특징이 드러나게 한다
	var far := func(limit: float) -> float:
		var v := r.randf_range(-1.0, 1.0)
		return signf(v) * pow(absf(v), 0.6) * limit
	var out := {
		"jaw": Vector3(far.call(0.12), maxf(-0.004, far.call(0.013)), far.call(0.007)),
		"nose": Vector3(far.call(0.55), far.call(0.011) + (0.004 if foreign else 0.0), far.call(0.006)),
		"eye": Vector4(1.0 + far.call(0.20), 1.05 + far.call(0.42), far.call(0.18), far.call(0.004)),
		"brow": Vector4(1.25 + far.call(0.65), far.call(0.20) - 0.03, far.call(0.0035), 1.0 + far.call(0.14)),
		"mouth": Vector3(1.0 + far.call(0.22), 1.05 + far.call(0.35), far.call(0.12)),
		"ear": Vector2(1.0 + far.call(0.25), maxf(-0.003, far.call(0.013))),
		"relief": Vector4(1.0 + far.call(0.5), 1.0 + far.call(0.7), 0.9 + far.call(0.8), 1.0 + far.call(0.9)),
		"lip": Color.from_hsv(0.01, r.randf_range(0.0, 0.22), r.randf_range(0.80, 1.12)),
		"iris": r.rand_weighted([30.0, 25.0, 15.0, 22.0, 8.0]) if foreign else r.rand_weighted([70.0, 28.0, 0.0, 0.0, 2.0]),
		"cut": r.rand_weighted([55.0, 25.0, 20.0]),
		"freckle": 0.8 if r.randf() < 0.12 else 0.0,
		"flush": maxf(0.0, r.randf_range(-0.6, 0.8)),
		"mole": Vector2.ZERO,
		"scar": 0.0,
		"fold": r.randf_range(0.45, 1.0),
		"age": clampf((years - 26.0) / 14.0, 0.0, 0.85),
	}
	# 절반 넘게는 이목구비가 또렷하고 턱선이 갸름한 얼굴이다. 원래 뽑은 값을 조금 남겨 서로 다르다
	if r.randf() < 0.6:
		var keep := r.randf_range(0.25, 0.45)
		out["jaw"] = Vector3(-0.115, 0.004, 0.001).lerp(out["jaw"], keep * 0.7)
		out["nose"] = Vector3(-0.30, 0.003, -0.001).lerp(out["nose"], keep)
		out["eye"] = Vector4(1.13, 1.28, 0.05, 0.0).lerp(out["eye"], keep)
		out["brow"] = Vector4(1.40, -0.10, 0.0008, 1.06).lerp(out["brow"], keep)
		out["mouth"] = Vector3(0.92, 1.12, 0.07).lerp(out["mouth"], keep)
		out["ear"] = Vector2(0.95, -0.002).lerp(out["ear"], keep)
		out["relief"] = Vector4(0.75, 0.95, 0.55, 0.45).lerp(out["relief"], keep)
		out["fold"] = r.randf_range(0.0, 0.25)
		out["flush"] = minf(out["flush"], 0.2)
	if r.randf() < 0.22:
		out["mole"] = [Vector2(0.041, 1.640), Vector2(-0.047, 1.655), Vector2(0.024, 1.607), Vector2(-0.030, 1.642), Vector2(0.058, 1.678)][r.randi() % 5]
	if r.randf() < 0.07:
		out["scar"] = [-1.0, 1.0][r.randi() % 2]
	return out


## 심판처럼 정해진 선수가 아닌 사람의 얼굴
static func anyone(id: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = id
	return {"tone": id % 3, "hair": 0, "beard": 0, "eye_black": false}.merged(_features(r, false, 40))


## 머리를 뼈에 붙인다. 가까이서 보는 것과 멀리서 보는 것 두 개가 재질 하나를 함께 쓴다
static func put_head(sk: Skeleton3D, near_end: float) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = HEAD_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	var holder := _holder(sk, "Head")
	for level: int in _heads.size():
		var node := MeshInstance3D.new()
		node.name = "Face%d" % level
		node.mesh = _heads[level]
		node.material_override = mat
		node.position = -HEAD
		node.visibility_range_begin = near_end * level
		node.visibility_range_end = near_end * (1 - level)
		holder.add_child(node)
	return mat


static func paint_head(mat: ShaderMaterial, look: Dictionary) -> void:
	mat.set_shader_parameter("tone", SKIN_TONES[look["tone"]])
	mat.set_shader_parameter("hair", HAIRS[look["hair"]])
	mat.set_shader_parameter("iris", IRISES[look["iris"]])
	for key: String in ["jaw", "nose", "eye", "brow", "mouth", "ear", "lip", "fold", "relief", "beard", "cut", "eye_black", "age", "freckle", "flush", "mole", "scar"]:
		mat.set_shader_parameter(key, look[key])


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


## 유니폼 메시의 머리(목 위) 면만 모아 따로 그릴 메시를 만든다.
static func _make_head(a: Array, faces: PackedInt32Array) -> ArrayMesh:
	var from := {}
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	for v: int in faces:
		if not from.has(v):
			from[v] = verts.size()
			verts.append(a[Mesh.ARRAY_VERTEX][v])
			normals.append(a[Mesh.ARRAY_NORMAL][v])
			colors.append(a[Mesh.ARRAY_COLOR][v])
		index.append(from[v])
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return mesh


## 유니폼 메시에서 상의, 소매(왼쪽·오른쪽), 종아리를 따로 칠할 수 있는 면으로 나눈다. 메시마다 한 번만 한다.
static func split(node: MeshInstance3D) -> ArrayMesh:
	var src := node.mesh as ArrayMesh
	var saved := String(node.name)
	if _split.has(saved):
		return _split[saved]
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
		if part == "Surface": # 머리는 선수마다 모양이 달라 따로 그린다
			var body := PackedInt32Array()
			var head := PackedInt32Array()
			for f: int in range(0, index.size(), 3):
				var high: bool = a[Mesh.ARRAY_VERTEX][index[f]].y > 1.5775 and a[Mesh.ARRAY_VERTEX][index[f + 1]].y > 1.5775 and a[Mesh.ARRAY_VERTEX][index[f + 2]].y > 1.5775
				(head if high else body).append_array([index[f], index[f + 1], index[f + 2]])
			groups = {part: body}
			if saved != "UniformDetail2" and _heads.size() < 2:
				_heads.append(_make_head(a, head))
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
