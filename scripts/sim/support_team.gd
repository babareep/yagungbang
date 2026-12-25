class_name SupportTeam
extends RefCounted
## 전담 팀: 내 돈으로 1년 계약하는 개인 스태프. 자리는 둘뿐이라 셋 중 누구를 둘지 골라야 한다.
## 저장: progress["staff"] = {역할: {"grade": 1 일반 / 2 최고, "until": 끝나는 날(_today 값)}}

const SEATS := 2
const PRICES: Array[int] = [0, 20_000_000, 100_000_000] # 등급별 정해진 금액. 연봉을 따라 오르지 않는다
const GRADES: Array[String] = ["", "일반", "최고"]
const ROLES := {"trainer": "트레이너", "coach": "개인 코치", "analyst": "전력 분석원"}
const RECOVERY: Array[int] = [0, 2, 4]              # 트레이너: 하루 기력 회복 추가
const PUSH_KEEP: Array[float] = [DailyTraining.PUSH_MISS, DailyTraining.PUSH_MISS, 0.8] # 최고 코치: 도전에 실패해도 남는 보너스


static func _today(st: CareerState) -> int:
	return st.league.season_year * 1000 + st.league.current_day


## 0 없음, 1 일반, 2 최고
static func grade(st: CareerState, role: String) -> int:
	var row: Dictionary = (st.progress.get("staff", {}) as Dictionary).get(role, {})
	return int(row.grade) if int(row.get("until", 0)) > _today(st) else 0


static func hired(st: CareerState) -> int:
	return ROLES.keys().filter(func(role: String) -> bool: return grade(st, role) > 0).size()


## 계약이 끝나는 날. 예) 2028년 5월 3일
static func until_text(st: CareerState, role: String) -> String:
	var end := int(st.progress.staff[role].until)
	var date := KboCalendar.day_to_date(end / 1000, end % 1000)
	return "%d년 %d월 %d일" % [end / 1000, date.month, date.day]


## 지금 계약할 수 없는 까닭. 할 수 있으면 빈 글자
static func blocked(st: CareerState, role: String, to: int) -> String:
	var now := grade(st, role)
	if now >= to:
		return "계약 중" if now == to else "최고에 포함"
	if now == 0 and hired(st) >= SEATS:
		return "자리 없음"
	if st.personal_cash_krw < PRICES[to]:
		return "잔액 부족"
	return ""


## 1년 계약. 일반을 쓰는 중에 최고로 바꾸면 그날부터 새로 1년이다
static func hire(st: CareerState, role: String, to: int) -> bool:
	if blocked(st, role, to) != "":
		return false
	st.spend("%s %s 1년 계약" % [GRADES[to], ROLES[role]], PRICES[to])
	var staff: Dictionary = st.progress.get("staff", {})
	staff[role] = {"grade": to, "until": _today(st) + 1000}
	st.progress["staff"] = staff
	return true


## 하루가 지난 뒤: 끝난 계약을 정리하고 알린다
static func expire(st: CareerState) -> void:
	for role: String in (st.progress.get("staff", {}) as Dictionary).keys():
		if grade(st, role) == 0:
			st.progress.staff.erase(role)
			st.add_log("[전담 팀] %s 계약이 끝났습니다" % ROLES[role])
