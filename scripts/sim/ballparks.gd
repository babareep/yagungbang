class_name Ballparks
extends RefCounted
## 구단별 홈구장. 담장은 왼쪽 폴(-45도)부터 오른쪽 폴(+45도)까지 15도 간격의 거리 7개와,
## 그 사이 담장 높이 6개다. 점 사이는 곧은 담장이고, 야수 이동 계산 때문에 바깥으로 볼록해야 한다(테스트가 확인).
## carry: 공이 더 뻗는 정도(공기). wind: 바람이 먹히는 배율.
## auto: 자동 경기에 곱하는 비율 [우타 홈런, 좌타 홈런, 2루타, 3루타]. 홈런은 직접 경기 타구 7천 개를 돌려 잰 값(carry 제외), 2·3루타는 어림값이다.

const TABLE := {
	"SEO": {"name": "한강 대구장", "note": "좌우 100m, 넓은 좌우중간. 홈런이 적은 투수 구장",
		"walls": [100, 114, 122, 125, 122, 114, 100], "heights": [2.7, 2.7, 2.7, 2.7, 2.7, 2.7], "carry": -0.05, "auto": [0.98, 0.96, 0.97, 1.1]},
	"SNK": {"name": "남산 구장", "note": "오른쪽이 91m. 당겨 치는 좌타자에게 좋다",
		"walls": [98, 113, 121, 124, 115, 101, 91], "heights": [2.7, 2.7, 2.7, 2.7, 2.4, 2.4], "carry": -0.02, "auto": [1.06, 1.13, 0.9, 0.9]},
	"ICH": {"name": "항구 구장", "note": "어디로 쳐도 가까운 작은 구장. 홈런이 많다",
		"walls": [95, 107, 116, 120, 116, 107, 95], "heights": [2.4, 2.4, 2.4, 2.4, 2.4, 2.4], "carry": 0.02, "auto": [1.13, 1.15, 0.96, 0.7]},
	"SUW": {"name": "담쟁이 구장", "note": "담쟁이 벽과 센 바람. 바람 방향에 따라 딴 구장이 된다",
		"walls": [106, 112, 118, 122, 118, 112, 106], "heights": [3.4, 3.4, 3.4, 3.4, 3.4, 3.4], "carry": 0.0, "wind": 2.0, "look": "ivy", "auto": [1.02, 1.03, 1.04, 1.0]},
	"DJN": {"name": "고지대 구장", "note": "공기가 옅어 타구가 멀리 간다. 외야도 그만큼 넓다",
		"walls": [106, 117, 124, 127, 124, 117, 106], "heights": [2.7, 2.7, 2.7, 2.7, 2.7, 2.7], "carry": 0.12, "auto": [0.85, 0.85, 1.06, 1.2]},
	"GWJ": {"name": "들판 구장", "note": "중앙 130m. 홈런이 가장 적고 공이 외야를 가른다",
		"walls": [101, 117, 127, 130, 127, 117, 101], "heights": [2.4, 2.4, 2.4, 2.4, 2.4, 2.4], "carry": 0.0, "auto": [0.84, 0.83, 1.1, 1.5]},
	"DGU": {"name": "팔각 구장", "note": "곧은 담장 때문에 좌우중간이 짧다. 갭 파워가 홈런이 된다",
		"walls": [100, 107, 119, 124, 119, 107, 100], "heights": [3.4, 3.4, 3.4, 3.4, 3.4, 3.4], "carry": 0.03, "auto": [1.01, 1.02, 1.02, 0.9]},
	"BSN": {"name": "바다 구장", "note": "오른쪽은 94m지만 담장이 7m. 넘기면 바다에 빠진다",
		"walls": [103, 114, 120, 122, 121, 111, 94], "heights": [2.7, 2.7, 2.7, 2.7, 7.0, 7.0], "carry": -0.04, "look": "sea", "auto": [0.99, 0.97, 0.99, 1.0]},
	"CWN": {"name": "낮은 담장 구장", "note": "담장이 1.5m뿐이다. 낮고 빠른 타구도 홈런이 된다",
		"walls": [101, 113, 120, 123, 120, 113, 101], "heights": [1.5, 1.5, 1.5, 1.5, 1.5, 1.5], "carry": 0.0, "auto": [1.07, 1.07, 0.9, 0.9]},
	"GOY": {"name": "그린월 구장", "note": "왼쪽 96m에 11m 초록 벽. 낮은 타구는 벽에 막힌다",
		"walls": [96, 105, 118, 121, 123, 116, 95], "heights": [11.0, 11.0, 2.7, 2.7, 1.8, 1.8], "carry": 0.0, "look": "wall", "auto": [0.94, 0.97, 1.1, 0.8]},
}

static var current := {} # 지금 직접 뛰는 경기의 구장. 비어 있으면 훈련장(표준 구장)


static func use(team_id: String) -> void:
	current = TABLE.get(team_id, {})


static func of(team_id: String) -> Dictionary:
	return TABLE.get(team_id, {})


## 방향각(-45 왼쪽 ~ +45 오른쪽)의 담장까지 거리(m). 두 점을 잇는 곧은 담장과 만나는 곳이다.
static func distance_at(park: Dictionary, spray_deg: float) -> float:
	var at := clampf((spray_deg + 45.0) / 15.0, 0.0, 6.0)
	var i := mini(int(at), 5)
	var a: float = park.walls[i]
	var b: float = park.walls[i + 1]
	var t := deg_to_rad((at - i) * 15.0)
	var step := deg_to_rad(15.0)
	return a * b * sin(step) / (a * sin(t) + b * sin(step - t))


static func height_at(spray_deg: float) -> float:
	if current.is_empty():
		return GameConfig.FENCE_HEIGHT_M
	return current.heights[clampi(int((spray_deg + 45.0) / 15.0), 0, 5)]


## 자동 경기에서 이 타자에게 곱할 비율. 스위치 타자는 투수 반대 손으로 친다.
static func auto_rate(team_id: String, index: int) -> float:
	var park := of(team_id)
	return 1.0 if park.is_empty() else float(park.auto[index])
