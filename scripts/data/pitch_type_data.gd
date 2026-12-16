class_name PitchTypeData
extends Resource
## 투수 개별 구종 데이터 (구속 비율, 수평/수직 무브먼트, 구종 가치 0~100).

# 저장 파일이 번호로 기억하므로 새 구종은 맨 뒤에만 더한다
enum PitchCategory {
	FOUR_SEAM,
	TWO_SEAM,
	SLIDER,
	CURVEBALL,
	CHANGEUP,
	SPLITTER,
	CUTTER,
	SINKER,
	GYRO_SLIDER,
	SWEEPER,
	TWELVE_SIX,
	KNUCKLE_CURVE,
	SLURVE,
	CIRCLE_CHANGE,
	FORKBALL,
	PALMBALL,
	SPLINKER,
	SCREWBALL,
	KNUCKLEBALL,
	EEPHUS,
}

const FASTBALL_KMH: float = 151.0
const FASTBALL_IVB_CM: float = 41.0
const FASTBALL_HB_CM: float = 20.0

## [id, 이름, 구속 km/h, 수직 무브먼트(IVB) cm, 수평 무브먼트(HB) cm, 제구 난이도, 투수가 던질 확률 비중, 계열]
## IVB는 위가 +, HB는 던지는 팔 쪽이 +. 같은 계열은 한 투수가 하나만 갖고 시작한다.
const TABLE: Dictionary = {
	PitchCategory.FOUR_SEAM: ["four_seam", "직구", 151.0, 41.0, 20.0, 1.0, 0.0, "four_seam"],
	PitchCategory.TWO_SEAM: ["two_seam", "투심", 149.0, 28.0, 36.0, 1.0, 12.0, "sinker"],
	PitchCategory.SINKER: ["sinker", "싱커", 149.0, 18.0, 41.0, 1.0, 8.0, "sinker"],
	PitchCategory.CUTTER: ["cutter", "커터", 143.0, 20.0, -8.0, 1.0, 10.0, "cutter"],
	PitchCategory.SLIDER: ["slider", "슬라이더", 137.0, 5.0, -15.0, 1.2, 20.0, "slider"],
	PitchCategory.GYRO_SLIDER: ["gyro_slider", "자이로", 140.0, 3.0, -5.0, 1.2, 4.0, "slider"],
	PitchCategory.SWEEPER: ["sweeper", "스위퍼", 132.0, 3.0, -38.0, 1.2, 8.0, "sweeper"],
	PitchCategory.CURVEBALL: ["curveball", "커브", 127.0, -25.0, -23.0, 1.2, 14.0, "curve"],
	PitchCategory.TWELVE_SIX: ["twelve_six", "12-6 커브", 124.0, -38.0, -3.0, 1.2, 4.0, "curve"],
	PitchCategory.KNUCKLE_CURVE: ["knuckle_curve", "너클커브", 132.0, -23.0, -15.0, 1.2, 5.0, "curve"],
	PitchCategory.SLURVE: ["slurve", "슬러브", 130.0, -13.0, -30.0, 1.2, 4.0, "curve"],
	PitchCategory.CHANGEUP: ["changeup", "체인지업", 138.0, 18.0, 36.0, 1.2, 14.0, "change"],
	PitchCategory.CIRCLE_CHANGE: ["circle_change", "서클체인지", 135.0, 13.0, 41.0, 1.2, 6.0, "change"],
	PitchCategory.SPLITTER: ["splitter", "스플리터", 138.0, 8.0, 25.0, 1.2, 8.0, "split"],
	PitchCategory.FORKBALL: ["forkball", "포크볼", 132.0, 3.0, 15.0, 1.2, 8.0, "split"],
	PitchCategory.PALMBALL: ["palmball", "팜볼", 122.0, 10.0, 20.0, 1.2, 1.0, "change"],
	PitchCategory.SPLINKER: ["splinker", "스플링커", 151.0, 10.0, 43.0, 1.2, 1.0, "sinker"],
	PitchCategory.SCREWBALL: ["screwball", "스크루볼", 119.0, -15.0, 30.0, 1.0, 0.7, "screwball"],
	PitchCategory.KNUCKLEBALL: ["knuckleball", "너클볼", 121.0, 0.0, 0.0, 1.0, 0.7, "knuckleball"],
	PitchCategory.EEPHUS: ["eephus", "이퓨스", 89.0, 5.0, 0.0, 1.3, 0.7, "eephus"],
}
## 곧게 오다가 끝에서 꺾이는 공. 나머지는 2 (포물선)
const LATE_PITCHES: Array[PitchCategory] = [PitchCategory.CUTTER, PitchCategory.SPLITTER, PitchCategory.FORKBALL, PitchCategory.GYRO_SLIDER]

@export var pitch_id: String = "four_seam"
@export var display_name: String = "직구"
@export var category: PitchCategory = PitchCategory.FOUR_SEAM
@export_range(0, 100) var grade: int = 75
## 직구 대비 구속 비율
@export var velocity_ratio: float = 1.0
## 회전이 만드는 좌우 이동 (m, 양수=1루 쪽, 우투 기준)
@export var horizontal_break_m: float = -0.20
## 회전이 만드는 상하 이동 (m, 양수=덜 떨어짐). 중력은 빼고 잰 값
@export var vertical_break_m: float = 0.41
## 꺾이는 시점. 2 = 포물선, 클수록 홈플레이트 앞에서 갑자기 꺾임
var late_break: float:
	get:
		return 2.6 if LATE_PITCHES.has(category) else 2.0
var command_mult: float:
	get:
		return TABLE[category][5]


## 화면에서 공이 도는 빠르기(rpm). 계열로 정한다: 포크·스플리터는 적게, 너클볼은 거의 안 돈다
static func spin_rpm(cat: PitchCategory) -> float:
	match String(TABLE[cat][7]):
		"split":
			return 1300.0
		"knuckleball":
			return 60.0
		"eephus", "change", "screwball":
			return 1700.0
		"curve":
			return 2600.0
	return 2300.0


## 구종 이름 (선수가 던지지 않아도 알 수 있다)
static func name_of(cat: PitchCategory) -> String:
	return TABLE[cat][1]


static func create_preset(cat: PitchCategory, pitch_grade: int = 75) -> PitchTypeData:
	var row: Array = TABLE[cat]
	var p: PitchTypeData = PitchTypeData.new()
	p.category = cat
	p.grade = clampi(pitch_grade, 1, 100)
	p.pitch_id = row[0]
	p.display_name = row[1]
	p.velocity_ratio = float(row[2]) / FASTBALL_KMH
	p.vertical_break_m = float(row[3]) / 100.0
	p.horizontal_break_m = -float(row[4]) / 100.0
	return p
