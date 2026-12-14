class_name KboCalendar
extends RefCounted
## KBO 시즌 달력 유틸리티. 시즌 진행은 "개막일 기준 달력 일차(day index)"로 관리한다.
## (1·2군 말소 10일 제한, 외국인 8월 15일 포스트시즌 등록 마감 등 날짜 기반 규정에 사용)

const OPENING_MONTH: int = 3
const OPENING_DAY: int = 28
const SECONDS_PER_DAY: int = 86400
const WEEKDAY_KO: PackedStringArray = ["일", "월", "화", "수", "목", "금", "토"]


static func opening_unix(year: int) -> int:
	return Time.get_unix_time_from_datetime_dict({
		"year": year, "month": OPENING_MONTH, "day": OPENING_DAY,
		"hour": 12, "minute": 0, "second": 0,
	})


static func day_to_date(year: int, day_index: int) -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(opening_unix(year) + day_index * SECONDS_PER_DAY)


static func is_monday(year: int, day_index: int) -> bool:
	return int(day_to_date(year, day_index)["weekday"]) == 1


static func format_date(year: int, day_index: int) -> String:
	var d: Dictionary = day_to_date(year, day_index)
	return "%04d-%02d-%02d (%s)" % [int(d["year"]), int(d["month"]), int(d["day"]), WEEKDAY_KO[int(d["weekday"])]]


static func day_index_of(year: int, month: int, day: int) -> int:
	var target: int = Time.get_unix_time_from_datetime_dict({
		"year": year, "month": month, "day": day, "hour": 12, "minute": 0, "second": 0,
	})
	return int(round(float(target - opening_unix(year)) / float(SECONDS_PER_DAY)))


static func is_on_or_before(year: int, day_index: int, month: int, day: int) -> bool:
	return day_index <= day_index_of(year, month, day)
