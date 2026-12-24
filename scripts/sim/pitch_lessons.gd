class_name PitchLessons
extends RefCounted
## 소속팀 투수에게 구종을 배우고 구종 가치를 키우는 규칙.
## - 동료의 일정이 맞는 날에만 함께 훈련하고, 5구 미션을 성공해야 배우거나 성장한다.
## - 동료의 구종 가치가 높을수록 미션이 어렵고 성장이 느리며, 그 동료의 가치가 성장 한계다.
## - 학습을 중단하면 집중력이 돌아오고 다음 학습에서 누적 진도를 이어간다.
## - 동시에 배우는 구종 수만큼 성장량이 나뉜다.

const START_GRADE: int = 15 # 처음 배운 구종의 가치
const THROWS_PER_SESSION: int = 5
const MENTOR_CYCLE_DAYS: int = 3 # 동료마다 3일에 하루 시간이 난다


static func grade_letter(grade: int) -> String:
	if grade >= 85:
		return "S"
	if grade >= 75:
		return "A"
	if grade >= 65:
		return "B"
	if grade >= 55:
		return "C"
	return "D"


static func find_pitch(p: PlayerData, cat: PitchTypeData.PitchCategory) -> PitchTypeData:
	for pt: PitchTypeData in p.pitch_repertoire:
		if pt.category == cat:
			return pt
	return null


## 이미 던지거나, 지금 팀에 가르쳐 줄 동료가 있는 구종 (표의 순서대로)
static func available_pitches(st: CareerState) -> Array[PitchTypeData.PitchCategory]:
	var out: Array[PitchTypeData.PitchCategory] = []
	for cat: PitchTypeData.PitchCategory in PitchTypeData.TABLE:
		if own_grade(st, cat) > 0 or is_learning(st, cat) or not get_mentors(st, cat).is_empty():
			out.append(cat)
	return out


static func own_grade(st: CareerState, cat: PitchTypeData.PitchCategory) -> int:
	var pt: PitchTypeData = find_pitch(st.player, cat)
	return pt.grade if pt != null else 0


## 이 구종을 나보다 잘 던지는 소속팀 투수 (가치가 높은 순)
static func get_mentors(st: CareerState, cat: PitchTypeData.PitchCategory) -> Array[PlayerData]:
	var mine: int = own_grade(st, cat)
	var out: Array[PlayerData] = []
	for v: Variant in st.league.players.values():
		var p: PlayerData = v as PlayerData
		if p == st.player or not p.is_pitcher() or p.team_id != st.player.team_id:
			continue
		var pt: PitchTypeData = find_pitch(p, cat)
		if pt != null and pt.grade > maxi(mine, START_GRADE):
			out.append(p)
	out.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
		return find_pitch(a, cat).grade > find_pitch(b, cat).grade
	)
	return out


## 동료와 훈련할 수 있을 때까지 남은 날 (0 = 오늘 가능)
static func days_until_free(st: CareerState, mentor: PlayerData) -> int:
	var wait: int = posmod(mentor.player_id.hash() - st.league.current_day, MENTOR_CYCLE_DAYS)
	while wait < mentor.injury_days_remaining:
		wait += MENTOR_CYCLE_DAYS
	return wait


## 5구 미션: 정확도 quality 이상인 공을 hits개 던지면 성공
static func get_mission(mentor_grade: int) -> Dictionary:
	match grade_letter(mentor_grade):
		"S":
			return {"hits": 4, "quality": 0.80}
		"A":
			return {"hits": 4, "quality": 0.75}
		"B":
			return {"hits": 3, "quality": 0.70}
		"C":
			return {"hits": 2, "quality": 0.65}
	return {"hits": 1, "quality": 0.60}


## 이 구종을 끝까지 배우기로 한 동료 (없으면 null)
static func active_mentor(st: CareerState, cat: PitchTypeData.PitchCategory) -> PlayerData:
	var id: String = String((st.pitch_lessons.get(str(int(cat)), {}) as Dictionary).get("mentor", ""))
	for m: PlayerData in get_mentors(st, cat):
		if m.player_id == id:
			return m
	return null


## 가르치던 동료가 팀을 떠난 수업은 정리해 다른 동료를 고를 수 있게 한다
static func drop_ended_lessons(st: CareerState) -> void:
	for key: String in st.pitch_lessons.keys():
		if active_mentor(st, int(key) as PitchTypeData.PitchCategory) == null:
			st.pitch_lessons.erase(key)


static func start_lesson(st: CareerState, cat: PitchTypeData.PitchCategory, mentor: PlayerData) -> void:
	if active_mentor(st, cat) != null:
		return
	var key: String = str(int(cat))
	var paused: Dictionary = st.progress.get("paused_lessons", {})
	var xp: float = float(paused.get(key, (st.pitch_lessons.get(key, {}) as Dictionary).get("xp", 0.0)))
	paused.erase(key)
	st.pitch_lessons[key] = {"mentor": mentor.player_id, "xp": xp}


static func pause_lesson(st: CareerState, cat: PitchTypeData.PitchCategory) -> void:
	var key := str(int(cat))
	if not st.pitch_lessons.has(key):
		return
	var paused: Dictionary = st.progress.get("paused_lessons", {})
	paused[key] = float(st.pitch_lessons[key].get("xp", 0.0))
	st.progress["paused_lessons"] = paused
	stop_lesson(st, cat)


static func stop_lesson(st: CareerState, cat: PitchTypeData.PitchCategory) -> void:
	st.pitch_lessons.erase(str(int(cat)))


static func is_learning(st: CareerState, cat: PitchTypeData.PitchCategory) -> bool:
	return st.pitch_lessons.has(str(int(cat)))


## 미션 1회 성공 시 오르는 구종 가치 (배우는 구종 수로 나눈다)
static func gain_per_success(st: CareerState, mentor_grade: int, cat: PitchTypeData.PitchCategory = PitchTypeData.PitchCategory.CURVEBALL) -> float:
	var speed: float = lerpf(2.4, 0.9, clampf(float(mentor_grade - 50) / 45.0, 0.0, 1.0))
	return speed * PlayerTalent.pitch_growth_mult(st.player, cat, st.pitch_lessons.size())


## 미션 결과 반영. 새 구종이면 낮은 가치로 습득하고, 이미 있으면 동료의 가치까지 성장한다.
## quality(0~1)는 5구의 평균 점수. 잘 던질수록 더 오르고, 실패해도 던진 만큼 조금은 오른다.
static func finish_session(st: CareerState, cat: PitchTypeData.PitchCategory, mentor: PlayerData, success: bool, quality: float = 0.5) -> Dictionary:
	var pt: PitchTypeData = find_pitch(st.player, cat)
	if pt == null and not success:
		return {"acquired": false, "gained": 0, "xp": 0.0}
	if pt == null:
		pt = PitchTypeData.create_preset(cat, START_GRADE)
		st.player.pitch_repertoire.append(pt)
		st.add_log("[구종 습득] %s 선수에게 %s을(를) 배웠습니다!" % [mentor.display_name, pt.display_name])
		return {"acquired": true, "gained": 0, "xp": 0.0}

	var cap: int = find_pitch(mentor, cat).grade
	var lesson: Dictionary = st.pitch_lessons[str(int(cat))] as Dictionary
	var gain: float = gain_per_success(st, cap, cat) * Teammates.lesson_mult(st, mentor) * (lerpf(0.7, 1.3, quality) if success else 0.3 * quality)
	var xp: float = float(lesson["xp"]) + gain
	var gained: int = mini(int(xp), cap - pt.grade)
	lesson["xp"] = xp - float(int(xp))
	if gained > 0:
		# 구종 가치에 따라 꺾임 폭도 달라지므로 새로 만들어 교체한다
		var idx: int = st.player.pitch_repertoire.find(pt)
		st.player.pitch_repertoire[idx] = PitchTypeData.create_preset(cat, pt.grade + gained)
	if pt.grade + gained >= cap:
		var record := research_record(st, cat)
		record["trained"] = true
		record["mentor"] = mentor.display_name
		record["cap"] = cap
		st.add_log("%s 전수 완료! 개인 연구 효율 +10%%" % pt.display_name)
		stop_lesson(st, cat)
	return {"acquired": false, "gained": gained, "xp": gain}


static func research_record(st: CareerState, cat: PitchTypeData.PitchCategory) -> Dictionary:
	var records: Dictionary = st.progress.get("research", {})
	var key := str(int(cat))
	if not records.has(key):
		records[key] = {}
	st.progress["research"] = records
	return records[key]


static func check_mentor(st: CareerState, pt: PitchTypeData) -> void:
	var record := research_record(st, pt.category)
	if record.has("cap") and pt.grade > int(record.cap) and not record.has("surpassed"):
		record["surpassed"] = true
		st.add_log("청출어람! %s의 %s %d을 넘어 가치 %d 달성" % [record.mentor, pt.display_name, record.cap, pt.grade])


static func research_pitch(st: CareerState, pt: PitchTypeData, score: float) -> float:
	if st.stage != CareerState.Stage.PRO_SEASON or not st.player.pitch_repertoire.has(pt) or pt.grade >= 99 or st.stamina_energy < CareerManager.TRAIN_REP_COST or st.player.is_injured():
		return 0.0
	st.stamina_energy -= CareerManager.TRAIN_REP_COST
	var record := research_record(st, pt.category)
	var rate := 1.8
	for threshold: int in [60, 70, 80, 90, 95]:
		if pt.grade >= threshold:
			rate = {60:1.25, 70:0.8, 80:0.45, 90:0.22, 95:0.10}[threshold]
	var key := str(int(pt.category))
	var bank: Dictionary = st.progress.get("pitch_xp", {})
	var gain := rate * lerpf(0.15, 1.0, clampf(score, 0.0, 1.0)) / 5.0
	if record.get("trained", false):
		gain *= 1.1
	var xp := float(bank.get(key, 0.0)) + gain
	pt.grade = mini(99, pt.grade + floori(xp))
	bank[key] = 0.0 if pt.grade == 99 else fmod(xp, 1.0)
	st.progress["pitch_xp"] = bank
	check_mentor(st, pt)
	return gain


static func sign_pitch(st: CareerState, pt: PitchTypeData, title: String) -> bool:
	var clean := title.strip_edges().left(10)
	if clean.is_empty() or pt.grade < 99 or not st.player.pitch_repertoire.has(pt):
		return false
	var record := research_record(st, pt.category)
	var count := 0
	for item: Dictionary in st.progress.research.values():
		if item.has("signature"):
			count += 1
	if count >= 2 and not record.has("signature"):
		return false
	record["signature"] = clean
	return true
