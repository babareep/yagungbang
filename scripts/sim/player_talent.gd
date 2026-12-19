class_name PlayerTalent
extends RefCounted
## 타고난 몸·재능·특성 규칙.
## - 재능(별 1~3개)은 한계가 아니라 성장 속도만 바꾼다. 위기·선구·클러치는 재능과 무관하다.
## - 별 합계는 7~9개(숨긴 재능을 합계로 맞히지 못하게 ±1), 드물게 11개인 천재가 나온다.
## - 특성은 1개만 고르고, 대가는 장점의 1/3 정도로 작다.

const TALENTS: Dictionary = {"strength": "근력", "flexibility": "유연성", "quickness": "순발력", "durability": "내구성"}
const STAR_GROWTH: Array[float] = [1.0, 0.8, 1.0, 1.3] # 별 개수 -> 성장 배율 (0은 쓰지 않음)
const GENIUS_CHANCE: float = 0.02
const MAX_REROLLS: int = 3
const REVEAL_REPS: int = 30 # 숨은 재능과 관련된 훈련을 이만큼 하면 밝혀진다

const STAT_TALENTS: Dictionary = {
	"velocity": ["strength", "quickness"], "stuff": ["strength"], "power": ["strength"],
	"movement": ["flexibility"], "control": ["flexibility"], "contact": ["flexibility"],
	"speed": ["quickness"], "fielding": ["quickness"],
	"stamina": ["durability"],
}
const PITCHER_STATS: Array[String] = ["velocity", "control", "stuff", "movement", "stamina", "composure"]
const BATTER_STATS: Array[String] = ["contact", "power", "eye", "speed", "fielding", "clutch"]

## id -> [이름, 장점, 대가]
const TRAITS: Dictionary = {
	"ONE_TOOL": ["원툴", "가장 높은 스탯 성장 +30%", "나머지 성장 -5%"],
	"COLLECTOR": ["구종 수집가", "여러 구종을 같이 배워도 덜 나뉨", "직구 가치 성장 -10%"],
	"GRINDER": ["연습벌레", "하루 기력 회복 +10", "기력 20 아래로 훈련하면 부상 위험"],
	"CLUTCH": ["승부사", "득점권에서 스탯 +6", "주자 없을 때 -1"],
	"LATE_BLOOMER": ["대기만성", "25세부터 성장 +25%", "24세까지 성장 -8%"],
	"EARLY_BLOOMER": ["조기 완성", "시작 스탯 전부 +5", "25세부터 성장 -8%"],
}


static func get_trait_ids(is_pitcher: bool) -> Array[String]:
	var ids: Array[String] = []
	ids.assign(TRAITS.keys())
	if not is_pitcher:
		ids.erase("COLLECTOR") # 타자는 구종을 배우지 않는다
	return ids


static func role_stats(p: PlayerData) -> Array[String]:
	return PITCHER_STATS if p.is_pitcher() else BATTER_STATS


## 키·몸무게·재능을 한꺼번에 뽑는다. 몸은 재능이 나올 확률만 살짝 기울인다.
static func roll_body(rng: RandomNumberGenerator) -> Dictionary:
	var height: int = clampi(int(round(rng.randfn(183.0, 6.0))), 168, 200)
	var weight: int = clampi(int(round(float(height) - 98.0 + rng.randfn(0.0, 7.0))), 62, 120)
	var short: float = float(183 - height)
	var light: float = float(85 - weight)
	var odds: Dictionary = {
		"strength": 1.0 + clampf(-light / 15.0, -0.6, 1.2),
		"flexibility": 1.0 + clampf(short / 12.0, -0.5, 1.0),
		"quickness": 1.0 + clampf(short / 16.0, -0.4, 0.8) + clampf(light / 20.0, -0.4, 0.8),
		"durability": 1.0,
	}
	var genius: bool = rng.randf() < GENIUS_CHANCE
	var stars: Dictionary = {"strength": 1, "flexibility": 1, "quickness": 1, "durability": 1}
	for _i: int in range(7 if genius else [3, 4, 4, 5][rng.randi_range(0, 3)]):
		var open: Array = stars.keys().filter(func(k: String) -> bool: return int(stars[k]) < 3)
		var pick: float = rng.randf() * open.reduce(func(sum: float, k: String) -> float: return sum + float(odds[k]), 0.0)
		for k: String in open:
			pick -= float(odds[k])
			if pick <= 0.0 or k == open[-1]:
				stars[k] = int(stars[k]) + 1
				break
	return {"height": height, "weight": weight, "stars": stars, "genius": genius, "hidden": TALENTS.keys()[rng.randi_range(0, 3)]}


## 몸·재능·특성을 선수에게 적용한다. 숨은 재능은 커리어 상태가 기억한다.
static func apply_origin(st: CareerState, origin: Dictionary) -> void:
	var p: PlayerData = st.player
	p.height_cm = int(origin["height"])
	p.weight_kg = int(origin["weight"])
	p.talents = (origin["stars"] as Dictionary).duplicate()
	p.innate_trait = String(origin.get("trait", ""))
	st.hidden_talent = String(origin["hidden"])
	st.hidden_reps = 0
	if p.innate_trait == "EARLY_BLOOMER":
		for key: String in role_stats(p):
			p.set(key, mini(99, int(p.get(key)) + 5))


static func talent_mult(p: PlayerData, stat_key: String) -> float:
	var linked: Array = STAT_TALENTS.get(stat_key, []) as Array
	if linked.is_empty():
		return 1.0
	var sum: float = 0.0
	for t: String in linked:
		sum += STAR_GROWTH[int(p.talents.get(t, 2))]
	return sum / float(linked.size())


## 성장 곡선: -1 조기 성장, 0 균형, 1 대기만성. 특성이 없으면 전성기 나이(27~30)로 정한다.
static func curve(p: PlayerData) -> int:
	if p.innate_trait == "LATE_BLOOMER" or (p.innate_trait.is_empty() and p.peak_age >= 30): return 1
	if p.innate_trait == "EARLY_BLOOMER" or (p.innate_trait.is_empty() and p.peak_age <= 27): return -1
	return 0


## 나이에 따른 성장 배율. 잠재력·전성기 이후 둔화는 호출하는 쪽이 이미 반영하므로 여기서는 시기만 나눈다.
static func development(p: PlayerData) -> float:
	var c := curve(p)
	if not p.innate_trait.is_empty():
		return [0.92 if p.age >= 25 else 1.0, 1.0, 1.25 if p.age >= 25 else 0.92][c + 1]
	return 1.0 + 0.1 * c * (1.0 if p.age >= 24 else -1.0)


static func curve_name(p: PlayerData) -> String:
	return ["조기 성장", "균형 성장", "대기만성"][curve(p) + 1]

## 훈련으로 오르는 속도 배율 (재능 x 특성)
static func growth_mult(p: PlayerData, stat_key: String) -> float:
	var mult: float = talent_mult(p, stat_key)
	match p.innate_trait:
		"ONE_TOOL":
			var top: bool = role_stats(p).all(func(k: String) -> bool: return int(p.get(k)) <= int(p.get(stat_key)))
			mult *= 1.30 if top else 0.95
	return mult * development(p)


## 구종 성장 배율. lessons = 동시에 배우는 구종 수
static func pitch_growth_mult(p: PlayerData, cat: PitchTypeData.PitchCategory, lessons: int) -> float:
	var share: float = 1.0 / float(maxi(1, lessons))
	if p.innate_trait == "COLLECTOR":
		share = minf(1.0, share * 1.5)
		if cat == PitchTypeData.PitchCategory.FOUR_SEAM:
			share *= 0.9
	return share * development(p) * STAR_GROWTH[int(p.talents.get("quickness", 2))]


static func daily_recovery(p: PlayerData) -> int:
	var amount: int = CareerManager.DAILY_RECOVERY + [0, -4, 0, 5][int(p.talents.get("durability", 2))]
	if p.weight_kg >= 105:
		amount -= 2
	if p.innate_trait == "GRINDER":
		amount += 10
	return amount


## 승부사: 득점권 +6, 주자가 없으면 -1
static func clutch_delta(p: PlayerData, scoring_position: bool, bases_empty: bool) -> int:
	if p.innate_trait != "CLUTCH":
		return 0
	return 6 if scoring_position else (-1 if bases_empty else 0)


## 직접 던지고 칠 때 쓰는 능력치. 구속은 게이지 숫자와 어긋나지 않게 그대로 둔다.
static func in_moment(p: PlayerData, scoring_position: bool, bases_empty: bool, condition: int = 0) -> PlayerData:
	var d: int = clutch_delta(p, scoring_position, bases_empty)
	if d == 0 and condition == 0:
		return p
	var q: PlayerData = p.duplicate() as PlayerData
	for key: String in role_stats(p):
		if key != "stamina":
			q.set(key, clampi(int(p.get(key)) + condition + (0 if key == "velocity" else d), 0, 100))
	return q


## 관련 훈련을 쌓으면 숨은 재능이 밝혀진다. 밝혀진 순간에만 문구를 돌려준다.
static func note_training(st: CareerState, stat_key: String, place: String) -> String:
	if st.hidden_talent.is_empty():
		return ""
	var linked: Array = STAT_TALENTS.get(stat_key, []) as Array
	if not linked.has(st.hidden_talent) and not (st.hidden_talent == "durability" and place == "GYM"):
		return ""
	st.hidden_reps += 1
	if st.hidden_reps < REVEAL_REPS:
		return ""
	var found: String = "%s %s" % [TALENTS[st.hidden_talent], stars_text(int(st.player.talents[st.hidden_talent]))]
	st.hidden_talent = ""
	st.add_log("[재능 발견] " + found)
	return found


static func stars_text(stars: int) -> String:
	return "★".repeat(stars) + "☆".repeat(3 - stars)


static func trait_name(p: PlayerData) -> String:
	return String((TRAITS[p.innate_trait] as Array)[0]) if TRAITS.has(p.innate_trait) else "특성 없음"


static func summary(st: CareerState) -> String:
	var p: PlayerData = st.player
	var parts: PackedStringArray = PackedStringArray()
	for t: String in TALENTS.keys():
		parts.append("%s %s" % [TALENTS[t], "?" if t == st.hidden_talent else stars_text(int(p.talents.get(t, 2)))])
	return "%dcm %dkg · %s\n%s" % [p.height_cm, p.weight_kg, trait_name(p), "  ".join(parts)]
