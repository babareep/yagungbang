class_name HotColdZones
extends RefCounted
## 타자마다 정해진 강한 칸(핫)과 약한 칸(콜드). 선수 번호로 정해지므로 저장하지 않는다.
## 칸 번호는 StrikeZoneWidget.heat_cell 순서(높은 줄부터, x가 작은 쪽부터)다.

const EFFECT: float = 0.10 # 핫 존은 컨택 점수 +10%, 콜드 존은 -10%
const SWING_EFFECT: float = 0.15 # 상대 타자는 핫 존 공에 15% 더 자주 휘두른다


## 9칸마다 1(핫), 0(보통), -1(콜드). 파워 타자는 낮은 공, 컨택이 좋으면 약한 칸이 적다
static func zones(b: PlayerData) -> PackedInt32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash((b.player_id if not b.player_id.is_empty() else b.display_name) + "hotcold")
	var low_bias: float = clampf((b.power - 50.0) / 50.0, 0.0, 1.0)
	var score := PackedFloat32Array()
	for i: int in range(9):
		score.append(rng.randf() + (low_bias * 0.6 if i >= 6 else 0.0) + (0.3 if i == 4 else 0.0))
	var order: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8]
	order.sort_custom(func(a: int, c: int) -> bool: return score[a] > score[c])
	var cold_n: int = 3 if b.contact < 60 else (2 if b.contact < 80 else 1)
	var z := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0])
	for k: int in range(3 if b.power >= 70 else 2):
		z[order[k]] = 1
	for k: int in range(cold_n):
		z[order[8 - k]] = -1
	return z


## 공이 들어온 칸의 값 (존 밖이면 0)
static func value_at(b: PlayerData, ball_norm: Vector2) -> int:
	var i: int = StrikeZoneWidget.heat_cell(ball_norm)
	return zones(b)[i] if i >= 0 else 0
