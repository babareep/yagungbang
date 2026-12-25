class_name Gear
extends RefCounted
## 장비: 자리마다 하나씩, 산 날부터 1년 동안 경기에서만 능력을 보탠다. 능력치 자체는 오르지 않는다.
## 저장: progress["gear"] = {자리: {"grade": 1 일반 / 2 고급 / 3 명품, "until": 끝나는 날}}

const GRADES: Array[String] = ["", "일반", "고급", "명품"]
const PRICES: Array[int] = [0, 3_000_000, 30_000_000, 150_000_000]
const COLORS: Array[Color] = [Color.WHITE, Color.WHITE, Color("2a2a33"), Color("e8b53a")] # 배트와 장갑 색
## 자리: [이름, 아이콘, 효과 이름, 효과 키, 등급별 값, 단위]
const BATTER := {
	"bat": ["배트", "bat", "파워", "power", [0, 1, 2, 3], ""],
	"gloves": ["배팅 장갑", "contact", "컨택", "contact", [0, 1, 2, 3], ""],
	"goggles": ["고글", "eye", "선구", "eye", [0, 1, 2, 3], ""],
	"spikes": ["스파이크", "speed", "도루 성공", "steal", [0, 4, 7, 10], "%"],
	"mitt": ["글러브", "glove", "수비", "fielding", [0, 2, 4, 6], ""],
}
const PITCHER := {
	"mitt": ["글러브", "glove", "위기", "composure", [0, 2, 4, 6], ""],
	"spikes": ["스파이크", "power", "구위", "stuff", [0, 1, 2, 3], ""],
	"rosin": ["로진백", "movement", "변화", "movement", [0, 1, 2, 3], ""],
	"pitchcom": ["피치컴", "control", "제구", "control", [0, 1, 2, 3], ""],
	"necklace": ["건강 목걸이", "stamina", "투구 체력 절약", "effort", [0, 3, 6, 10], "%"],
}


static func slots(st: CareerState) -> Dictionary:
	return PITCHER if st.player.is_pitcher() else BATTER


static func grade(st: CareerState, slot: String) -> int:
	var row: Dictionary = (st.progress.get("gear", {}) as Dictionary).get(slot, {})
	return int(row.grade) if int(row.get("until", 0)) > SupportTeam._today(st) else 0


## 지금 살 수 없는 까닭. 살 수 있으면 빈 글자
static func blocked(st: CareerState, slot: String, to: int) -> String:
	var now := grade(st, slot)
	if now >= to:
		return "사용 중" if now == to else "-"
	return "잔액 부족" if st.personal_cash_krw < PRICES[to] else ""


static func buy(st: CareerState, slot: String, to: int) -> bool:
	if not slots(st).has(slot) or blocked(st, slot, to) != "":
		return false
	st.spend("%s %s" % [GRADES[to], slots(st)[slot][0]], PRICES[to])
	var gear: Dictionary = st.progress.get("gear", {})
	gear[slot] = {"grade": to, "until": SupportTeam._today(st) + 1000}
	st.progress["gear"] = gear
	return true


static func perk(st: CareerState, slot: String, to: int) -> String:
	var row: Array = slots(st)[slot]
	return "%s +%d%s" % [row[2], row[4][to], row[5]]


## 지금 낀 장비가 보태는 값. 예) {"power": 2, "steal": 7}
static func totals(st: CareerState) -> Dictionary:
	var out := {}
	for slot: String in slots(st):
		var now := grade(st, slot)
		if now > 0:
			out[slots(st)[slot][3]] = int(slots(st)[slot][4][now])
	return out


static func expire(st: CareerState) -> void:
	for slot: String in (st.progress.get("gear", {}) as Dictionary).keys():
		if grade(st, slot) == 0:
			st.progress.gear.erase(slot)
			st.add_log("[장비] %s 수명이 다했습니다" % slots(st).get(slot, [slot])[0])
