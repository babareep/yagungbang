class_name SeasonScheduler
extends RefCounted
## KBO 144경기 정규시즌 스케줄러.
## - 10개 구단 원형(circle) 라운드로빈 9라운드 x 상대별 16경기 = 팀당 144경기, 리그 총 720경기
## - KBO식 시리즈 편성: 라운드별 3연전 x4 + 2연전 x2 = 16경기, 홈/원정 8:8 균등
## - 월요일 휴식일 적용 (화~일 경기)

const SERIES_LENGTHS: Array[int] = [3, 3, 3, 3, 2, 2]


## 원형 알고리즘으로 9개 라운드(각 5경기 페어) 생성. 반환: Array[Array[Vector2i]] (x=팀 인덱스 A, y=팀 인덱스 B)
static func build_round_robin(team_count: int) -> Array:
	var idx: Array[int] = []
	for i: int in range(team_count):
		idx.append(i)
	var rounds: Array = []
	for r: int in range(team_count - 1):
		var pairs: Array[Vector2i] = []
		for k: int in range(team_count / 2):
			var a: int = idx[k]
			var b: int = idx[team_count - 1 - k]
			# 라운드마다 기준 홈팀을 교차시켜 초기 편향 완화
			if (r + k) % 2 == 0:
				pairs.append(Vector2i(a, b))
			else:
				pairs.append(Vector2i(b, a))
		rounds.append(pairs)
		# 첫 원소 고정, 나머지 회전
		var last: int = idx.pop_back()
		idx.insert(1, last)
	return rounds


static func build_schedule(league: LeagueState) -> void:
	league.schedule.clear()
	league.schedule_by_day.clear()
	var ids: Array[String] = []
	for t: TeamData in league.teams:
		ids.append(t.team_id)
	var rounds: Array = build_round_robin(ids.size())

	var cal_day: int = 0
	var game_id: int = 0
	var game_day_no: int = 0
	for block: int in range(SERIES_LENGTHS.size()):
		var series_len: int = SERIES_LENGTHS[block]
		var flip: bool = (block % 2 == 1)
		for r: int in range(rounds.size()):
			var pairs: Array[Vector2i] = rounds[r] as Array[Vector2i]
			for _g: int in range(series_len):
				while KboCalendar.is_monday(league.season_year, cal_day):
					cal_day += 1
				game_day_no += 1
				var today: Array[int] = []
				for pair: Vector2i in pairs:
					var home_i: int = pair.y if flip else pair.x
					var away_i: int = pair.x if flip else pair.y
					league.schedule.append({
						"game_id": game_id,
						"day": cal_day,
						"game_day_no": game_day_no,
						"away": ids[away_i],
						"home": ids[home_i],
						"played": false,
						"away_runs": 0,
						"home_runs": 0,
						"innings": 0,
					})
					today.append(league.schedule.size() - 1)
					game_id += 1
				league.schedule_by_day[cal_day] = today
				cal_day += 1


static func last_game_day(league: LeagueState) -> int:
	var last: int = 0
	for g: Dictionary in league.schedule:
		last = maxi(last, int(g["day"]))
	return last
