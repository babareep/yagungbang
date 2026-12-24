class_name Teammates
extends RefCounted
## 동료 합동 훈련과 친밀도. 하루 한 번 동료 한 명의 능력치 하나를 함께 키운다.
## 저장: progress["mates"] = {선수 ID: {"bond": 0~100, "year": 연도, "up": 그해 올린 수, "xp": {능력치: 0~100}}}

const COST := 10 # 기력
const BOND_PER_DAY := 5
const SEASON_CAP := 10 # 동료 한 명을 한 시즌에 올릴 수 있는 능력치 합
const LEVELS := [[70, "단짝"], [30, "친한 사이"], [0, "동료"]]


static func record(st: CareerState, mate: PlayerData) -> Dictionary:
	return (st.progress.get("mates", {}) as Dictionary).get(mate.player_id, {})


static func bond(st: CareerState, mate: PlayerData) -> int:
	return int(record(st, mate).get("bond", 0))


## 0 동료, 1 친한 사이, 2 단짝
static func level(st: CareerState, mate: PlayerData) -> int:
	return int(bond(st, mate) >= 30) + int(bond(st, mate) >= 70)


static func level_name(st: CareerState, mate: PlayerData) -> String:
	return LEVELS[2 - level(st, mate)][1]


## 친한 동료에게는 구종을 더 빨리 배운다
static func lesson_mult(st: CareerState, mate: PlayerData) -> float:
	return [1.0, 1.15, 1.3][level(st, mate)]


static func raised(st: CareerState, mate: PlayerData) -> int:
	var row := record(st, mate)
	return int(row.get("up", 0)) if int(row.get("year", 0)) == st.league.season_year else 0


## 한 번 훈련할 때 동료의 막대가 차는 양. 70까지는 이틀에 1, 그 위로는 점점 느리다.
static func mate_gain(mate: PlayerData, key: String) -> float:
	return 50.0 / (1.0 + maxf(0.0, float(mate.get(key)) - 70.0) * 0.06)


## 지금 함께 훈련할 수 없는 까닭. 할 수 있으면 빈 글자
static func blocked(st: CareerState, mate: PlayerData) -> String:
	if st.stage != CareerState.Stage.PRO_SEASON:
		return "시즌 중에만 할 수 있어요"
	if mate == st.player or mate.team_id != st.player.team_id:
		return "같은 팀 동료만 할 수 있어요"
	if st.player.is_injured() or mate.is_injured():
		return "부상 중에는 쉬어야 해요"
	if st.progress.get("mate_day", "") == st.service_day():
		return "오늘 합동 훈련을 마쳤어요"
	if raised(st, mate) >= SEASON_CAP:
		return "이번 시즌에는 더 올릴 수 없어요"
	if st.stamina_energy < COST:
		return "기력이 %d 필요해요" % COST
	return ""


## 동료에게 반영하고 결과를 돌려준다. 내 성장은 CareerManager.joint_training이 더한다.
static func train(st: CareerState, mate: PlayerData, key: String) -> Dictionary:
	if blocked(st, mate) != "" or key not in PlayerTalent.role_stats(mate) or int(mate.get(key)) >= 99:
		return {"ok": false}
	st.stamina_energy -= COST
	st.progress["mate_day"] = st.service_day()
	var all: Dictionary = st.progress.get("mates", {})
	var row: Dictionary = all.get(mate.player_id, {"bond": 0, "xp": {}})
	if int(row.get("year", 0)) != st.league.season_year:
		row["year"] = st.league.season_year
		row["up"] = 0
	var before := level(st, mate)
	row["bond"] = mini(100, int(row.bond) + BOND_PER_DAY)
	var xp := float(row.xp.get(key, 0.0)) + mate_gain(mate, key)
	var leveled := xp >= 100.0
	if leveled:
		xp -= 100.0
		mate.set(key, int(mate.get(key)) + 1)
		row["up"] = int(row.up) + 1
	row.xp[key] = xp
	all[mate.player_id] = row
	st.progress["mates"] = all
	var closer := level(st, mate) > before
	if closer:
		st.add_log("[동료] %s 선수와 %s이(가) 되었습니다" % [mate.display_name, level_name(st, mate)])
	return {"ok": true, "leveled": leveled, "closer": closer}
