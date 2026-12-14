class_name PitchTypeData
extends Resource
## 투수 개별 구종 데이터 (구속 보정, 수평/수직 무브먼트, 구종 등급 0~100).

enum PitchCategory {
	FOUR_SEAM,
	TWO_SEAM,
	SLIDER,
	CURVEBALL,
	CHANGEUP,
	SPLITTER,
	CUTTER,
}

const LATE_BREAK: Dictionary = {
	PitchCategory.FOUR_SEAM: 2.0, PitchCategory.TWO_SEAM: 2.4, PitchCategory.SLIDER: 3.0, PitchCategory.CURVEBALL: 2.2,
	PitchCategory.CHANGEUP: 2.8, PitchCategory.SPLITTER: 4.0, PitchCategory.CUTTER: 4.0,
}

@export var pitch_id: String = "four_seam"
@export var display_name: String = "포심 패스트볼"
@export var category: PitchCategory = PitchCategory.FOUR_SEAM
@export_range(0, 100) var grade: int = 75
## 투수 최고 구속 대비 구속 비율 (예: 포심 1.0, 슬라이더 0.88, 커브 0.78)
@export var velocity_ratio: float = 1.0
## 홈플레이트 도달 시 수평 무브먼트 (m, 양수=우측/1루쪽, 음수=좌측/3루쪽, 우투 기준)
@export var horizontal_break_m: float = -0.06
## 홈플레이트 도달 시 추가 수직 낙차/라이징 보정 (m, 음수=낙차 증가, 양수=떠오르는 느낌)
@export var vertical_break_m: float = 0.08
## 꺾이는 시점. 2 = 처음부터 고르게 휨, 클수록 홈플레이트 앞에서 갑자기 꺾임
var late_break: float:
	get:
		return LATE_BREAK[category]


static func create_preset(cat: PitchCategory, pitch_grade: int = 75) -> PitchTypeData:
	var p: PitchTypeData = PitchTypeData.new()
	p.category = cat
	p.grade = clampi(pitch_grade, 1, 100)
	var scale: float = 0.75 + (float(p.grade) / 100.0) * 0.50
	match cat:
		PitchCategory.FOUR_SEAM:
			p.pitch_id = "four_seam"
			p.display_name = "직구"
			p.velocity_ratio = 1.00
			p.horizontal_break_m = -0.05 * scale
			p.vertical_break_m = 0.10 * scale
		PitchCategory.TWO_SEAM:
			p.pitch_id = "two_seam"
			p.display_name = "투심"
			p.velocity_ratio = 0.96
			p.horizontal_break_m = -0.24 * scale
			p.vertical_break_m = -0.10 * scale
		PitchCategory.SLIDER:
			p.pitch_id = "slider"
			p.display_name = "슬라이더"
			p.velocity_ratio = 0.87
			p.horizontal_break_m = 0.30 * scale
			p.vertical_break_m = -0.14 * scale
		PitchCategory.CURVEBALL:
			p.pitch_id = "curveball"
			p.display_name = "커브"
			p.velocity_ratio = 0.77
			p.horizontal_break_m = 0.06 * scale # 거의 수직으로 크게 떨어진다
			p.vertical_break_m = -0.44 * scale
		PitchCategory.CHANGEUP:
			p.pitch_id = "changeup"
			p.display_name = "체인지업"
			p.velocity_ratio = 0.84
			p.horizontal_break_m = -0.14 * scale
			p.vertical_break_m = -0.22 * scale
		PitchCategory.SPLITTER:
			p.pitch_id = "splitter"
			p.display_name = "포크/스플리터"
			p.velocity_ratio = 0.89
			p.horizontal_break_m = -0.04 * scale
			p.vertical_break_m = -0.30 * scale
		PitchCategory.CUTTER:
			p.pitch_id = "cutter"
			p.display_name = "커터"
			p.velocity_ratio = 0.93
			p.horizontal_break_m = 0.16 * scale
			p.vertical_break_m = -0.05 * scale
	return p
