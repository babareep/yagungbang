class_name DailyTraining
extends RefCounted
## 오늘의 훈련: 하루 한 번, 카드 3장 중 1장. 하루치 반복 훈련을 5번에 몰아서 한다.
## 새 성장 규칙은 없다. 한 번이 평소 훈련 여러 번(bundle)으로 계산될 뿐이다.

const REPS := 5
const PUSH_BONUS: Array[float] = [1.0, 1.3, 1.7, 2.2] # 연속 성공 도전에 성공한 횟수별 미션 보너스 배율
const PUSH_MISS := 0.5                                 # 도전에 실패하면 보너스는 절반
const PUSH_GOAL: Array[int] = [70, 80, 90]             # 도전마다 넘겨야 하는 점수
const PUSH_ZONE: Array[float] = [0.8, 0.65, 0.5]       # 도전마다 좁아지는 미트


static func done(mgr: CareerManager) -> bool:
	return int(mgr.state.progress.get("daily_training", -1)) == mgr._day_key()


static func mark(mgr: CareerManager) -> void:
	mgr.state.progress["daily_training"] = mgr._day_key()


## 한 번에 몰아서 하는 횟수. 자동 훈련이 남겨 두는 기력(등판 전 휴식 포함)은 똑같이 남긴다. 0이면 기력 부족
static func bundle(mgr: CareerManager) -> int:
	var cost := REPS * CareerManager.TRAIN_REP_COST
	if mgr.state.stamina_energy < cost:
		return 0
	return maxi(1, (mgr.state.stamina_energy - mgr.training_reserve()) / cost)


static func energy_cost(mgr: CareerManager) -> int:
	return bundle(mgr) * REPS * CareerManager.TRAIN_REP_COST


## 오늘의 카드 3장(개인 코치가 있으면 4장). 같은 날에는 늘 같다. 집중 능력치를 골랐으면 첫 장은 그중 하나다. 헬스장은 한 장까지만.
## 카드: {stat, label, place, drill}
static func menu(mgr: CareerManager) -> Array[Dictionary]:
	var p := mgr.state.player
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s%d" % [p.player_id, mgr._day_key()])
	var pool: Array[Dictionary] = []
	for place: String in ["FIELD", "GYM"]:
		for pair: Array in CareerManager.get_training_stats(p.is_pitcher(), place):
			if int(p.get(String(pair[1]))) >= 99:
				continue
			var drills := 1 if place == "GYM" else (5 if p.is_pitcher() else 3)
			pool.append({"stat": String(pair[1]), "label": String(pair[0]), "place": place, "drill": rng.randi_range(0, drills - 1)})
	for i: int in range(pool.size() - 1, 0, -1): # shuffle()은 씨앗을 줄 수 없다
		var j := rng.randi_range(0, i)
		var swap := pool[i]
		pool[i] = pool[j]
		pool[j] = swap
	var focus := mgr.focus_stats()
	for i: int in range(pool.size()):
		if pool[i].stat in focus:
			pool.push_front(pool.pop_at(i))
			break
	var count := 3 + int(SupportTeam.grade(mgr.state, "coach") > 0)
	var out: Array[Dictionary] = []
	var used := []
	var gym := false
	for card: Dictionary in pool:
		if out.size() < count and card.stat not in used and not (gym and card.place == "GYM"):
			out.append(card)
			used.append(card.stat)
			gym = gym or card.place == "GYM"
	return out
