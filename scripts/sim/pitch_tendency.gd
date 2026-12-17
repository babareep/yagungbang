class_name PitchTendency
extends RefCounted
## 선수마다 정해진 투구 성향. 선수 번호로 정해지므로 저장하지 않아도 언제나 같다.
## 칸 번호는 StrikeZoneWidget.heat_cell 순서(높은 줄부터, x가 작은 쪽부터)다.

const CHASE_EVEN: float = 0.40 # 볼카운트가 비슷할 때 존 밖으로 빼는 비율
const CHASE_AHEAD: float = 0.62 # 투수가 유리할 때(2스트라이크)
const CHASE_BEHIND: float = 0.30 # 투수가 불리할 때(볼이 많을 때)
const REVEAL_ZONES: int = 5 # 이만큼 상대하면 자주 던지는 코스가 보인다
const REVEAL_COUNT: int = 10 # 이만큼 상대하면 카운트별 성향이 보인다
const AVOID_HOT: float = 0.6 # 위기관리 100인 투수는 콜드 존에 1.6배, 핫 존에 0.4배로 던진다


static func _rng(p: PlayerData, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash((p.player_id if not p.player_id.is_empty() else p.display_name) + str(salt))
	return rng


## 9칸마다 좋아하는 정도. 제구가 좋으면 구석, 구속·구위가 좋으면 높은 공, 아니면 낮은 공을 좋아하고, 습관처럼 자꾸 가는 칸이 두 개 있다.
static func zone_weights(p: PlayerData) -> PackedFloat32Array:
	var rng := _rng(p, 1)
	var edge: float = clampf((p.control - 50.0) / 50.0, 0.0, 1.0)
	var high: float = clampf((p.velocity + p.stuff - 120.0) / 60.0, 0.0, 1.0)
	var w := PackedFloat32Array()
	for i: int in range(9):
		var corner: float = 1.0 if i in [0, 2, 6, 8] else (0.0 if i == 4 else 0.5)
		w.append(0.6 + edge * corner * 1.2 + (high * 0.9 if i < 3 else 0.0) + ((1.0 - high) * 0.6 if i >= 6 else 0.0) + rng.randf() * 0.4)
	for _k: int in range(2):
		w[rng.randi_range(0, 8)] += 1.4
	return w


## 가장 자주 던지는 칸 세 개
static func favorite_cells(p: PlayerData) -> Array[int]:
	var w := zone_weights(p)
	var cells: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8]
	cells.sort_custom(func(a: int, b: int) -> bool: return w[a] > w[b])
	return cells.slice(0, 3)


## 초구에 스트라이크를 넣는 정도 (0~1)
static func first_strike(p: PlayerData) -> float:
	return clampf(0.45 + (p.control - 50.0) * 0.004 + _rng(p, 2).randf_range(-0.15, 0.15), 0.3, 0.85)


## 결정구: 가장 좋은 변화구 (없으면 첫 구종)
static func out_pitch(p: PlayerData) -> int:
	var best: int = 0
	for i: int in range(1, p.pitch_repertoire.size()):
		if best == 0 or p.pitch_repertoire[i].grade > p.pitch_repertoire[best].grade:
			best = i
	return best


static func chase_rate(p: PlayerData, balls: int, strikes: int) -> float:
	if balls == 0 and strikes == 0:
		return 1.0 - first_strike(p)
	if strikes == 2 and balls < 3:
		return CHASE_AHEAD
	if balls >= 2 and balls > strikes:
		return CHASE_BEHIND
	return CHASE_EVEN


## 볼카운트에 맞춰 구종을 고른다: 유리하면 결정구, 불리하면 직구, 나머지는 섞는다
static func choose_pitch(p: PlayerData, balls: int, strikes: int, rng: RandomNumberGenerator) -> int:
	var n: int = p.pitch_repertoire.size()
	if n <= 1:
		return 0
	var style := p.play_profile()
	if strikes == 2 and balls < 3 and rng.randf() < (0.67 if style == "변화형" else 0.55):
		return out_pitch(p)
	if balls >= 2 and balls > strikes and rng.randf() < (0.80 if style == "속구형" else 0.68):
		return 0
	return rng.randi_range(0, n - 1)


## 좋아하는 칸을 골라 던진다. 유인구는 그 칸에서 존 밖으로 뺀다
static func choose_target(p: PlayerData, balls: int, strikes: int, rng: RandomNumberGenerator, batter: PlayerData = null) -> Vector2:
	var cell: int = target_cell(p, batter, rng)
	var c: Vector2 = StrikeZoneWidget.heat_cell_center(cell)
	if rng.randf() < chase_rate(p, balls, strikes):
		var out: Vector2 = c.normalized() if c.length() > 0.1 else Vector2.from_angle(rng.randf() * TAU)
		return c + out * rng.randf_range(0.65, 1.1)
	return c + Vector2(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.22, 0.22))


## 던질 칸. 타자의 핫·콜드 존을 아는 투수(위기관리가 높을수록)는 콜드 존으로 더, 핫 존으로 덜 던진다
static func target_cell(p: PlayerData, batter: PlayerData, rng: RandomNumberGenerator) -> int:
	var w := zone_weights(p)
	if batter != null:
		var z := HotColdZones.zones(batter)
		var know: float = clampf(float(p.composure) / 100.0, 0.0, 1.0) * AVOID_HOT
		for i: int in range(9):
			w[i] *= 1.0 - know * float(z[i])
	var total: float = 0.0
	for v: float in w:
		total += v
	var pick: float = rng.randf() * total
	var cell: int = 0
	while cell < 8 and pick > w[cell]:
		pick -= w[cell]
		cell += 1
	return cell


## 타자가 보는 성향 한 줄
static func summary(p: PlayerData) -> String:
	var parts: PackedStringArray = []
	var fs: float = first_strike(p)
	if fs >= 0.55:
		parts.append("초구 스트라이크 많음")
	elif fs <= 0.4:
		parts.append("초구는 유인구")
	if p.pitch_repertoire.size() > 1:
		parts.append("유리하면 %s" % p.pitch_repertoire[out_pitch(p)].display_name)
	parts.append("불리하면 직구")
	return " · ".join(parts)
