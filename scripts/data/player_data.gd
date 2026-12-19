class_name PlayerData
extends Resource
## KBO 선수 마스터 데이터 스키마 (타자/투수 공용, 0~100 능력치 스케일).
## [v2 활성화]: reserved_morale_v2 (사기) 시스템이 morale 프로퍼티를 통해 시뮬레이션·UI에 반영된다.

enum RoleType {
	BATTER,
	PITCHER,
}

enum RosterStatus {
	FIRST_TEAM,
	SECOND_TEAM,
	INJURED_LIST,
	FREE_AGENT,
	RETIRED,
}

enum ForeignCategory {
	DOMESTIC,
	FOREIGN_REGULAR,
	FOREIGN_INJURY_TEMP,
	ASIAN_QUOTA,
}

enum Handedness {
	RIGHT,
	LEFT,
	SWITCH,
}

enum PitcherRole {
	NONE,
	STARTER,
	CLOSER,
	SETUP,
	MIDDLE,
	LONG,
}

enum PitchingForm {
	OVERHAND,
	THREE_QUARTER,
	SIDEARM,
	UNDERHAND,
	NO_WINDUP,
}

enum BattingForm {
	STANDARD,
	OPEN_STANCE,
	CLOSED_STANCE,
	HIGH_LEG_KICK,
	CROUCHED,
}

# --- 기본 신상 ---
@export var player_id: String = ""
@export var display_name: String = "홍길동"
@export var team_id: String = ""
@export var age: int = 25
@export var role: RoleType = RoleType.BATTER
@export var position: String = "CF" # P, C, 1B, 2B, 3B, SS, LF, CF, RF, DH
@export var bats: Handedness = Handedness.RIGHT
@export var throws: Handedness = Handedness.RIGHT
@export var nationality: String = "KOR"
@export var pitcher_role: PitcherRole = PitcherRole.NONE
@export var pitching_form: PitchingForm = PitchingForm.THREE_QUARTER
@export var batting_form: BattingForm = BattingForm.STANDARD
@export var years_pro: int = 1

# --- 타고난 몸과 재능 (커리어 선수만 뽑고, 나머지는 평균값) ---
@export var height_cm: int = 183
@export var weight_kg: int = 85
@export var talents: Dictionary = {"strength": 2, "flexibility": 2, "quickness": 2, "durability": 2} # 별 1~3개
@export var innate_trait: String = "" # PlayerTalent.TRAITS의 키

# --- 로스터 / 1·2군 / KBO 외국인 규정 필드 ---
@export var roster_status: RosterStatus = RosterStatus.FIRST_TEAM
@export var demoted_day_index: int = -999 # 1군 말소일(시즌 일차). 10일 경과 전 콜업 불가.
@export var injury_days_remaining: int = 0
@export var foreign_category: ForeignCategory = ForeignCategory.DOMESTIC
@export var foreign_contract_usd: int = 0
@export var foreign_signed_month: int = 1
@export var foreign_signed_day: int = 1
@export var foreign_renewal_year: int = 1
@export var replaces_player_id: String = "" # 단기 부상 대체 외국인일 때 원소속 선수 ID
@export var temp_monthly_usd: int = 0 # 단기 부상 대체 월 급여(최대 10만 달러)
@export var futures_games: int = 0 # 2군(퓨처스리그) 출장 경기수
@export var futures_exp: float = 0.0 # 2군 육성 누적 경험치
@export var adaptation_penalty: int = 0 # KBO 적응 실패/향수병/태업 시 능력치 페널티(0~18)
@export var annual_salary_krw: int = 100_000_000
@export var fa_end_year: int = 0 # 마지막 보장 시즌 (포함)
@export var fa_years_accrued: int = 0

# --- 타자 능력치 (0~100) ---
@export_range(0, 100) var contact: int = 65
@export_range(0, 100) var power: int = 65
@export_range(0, 100) var eye: int = 65
@export_range(0, 100) var speed: int = 65
@export_range(0, 100) var fielding: int = 65
@export_range(0, 100) var clutch: int = 65

# --- 투수 능력치 (0~100) ---
@export_range(0, 100) var velocity: int = 70 # 0~100 -> 약 132~158 km/h 매핑
@export_range(0, 100) var control: int = 68
@export_range(0, 100) var stuff: int = 70
@export_range(0, 100) var movement: int = 65 # 변화: 변화구 궤적이 꺾이는 정도
@export_range(0, 100) var stamina: int = 75
@export_range(0, 100) var composure: int = 65
@export var pitch_repertoire: Array[PitchTypeData] = []

# --- 공통 히든 / 시나리오 능력치 (0~100) ---
@export_range(0, 100) var potential: int = 75
@export var peak_age: int = 28
@export_range(0, 100) var work_ethic: int = 70
@export_range(0, 100) var greed: int = 50
@export_range(0, 100) var adaptation: int = 100 # 외국인 전용 KBO 적응도 (0~100)
@export_range(0, 100) var homesickness_risk: int = 0
@export_range(0, 100) var slacking_risk: int = 0

# --- 시뮬레이션 런타임 상태 (투수 피로도/등판 이력) ---
@export var fatigue: float = 0.0 # 0(완전 휴식) ~ 100(완전 소진)
@export var last_pitch_total := 0
@export var last_pitched_day: int = -99
@export var consecutive_pitch_days: int = 0
@export var last_start_day: int = -99

# --- [v2 활성화] 사기(Morale) 시스템 ---
@export_range(0, 100) var reserved_morale_v2: int = 55

var morale: int:
	get:
		return reserved_morale_v2
	set(value):
		reserved_morale_v2 = clampi(value, 0, 100)


var last_bat_day := -99
var assigned_number := 0
func jersey_number() -> int:
	if assigned_number>0: return assigned_number
	return absi(player_id.hash()) % 69 + 1


func is_pitcher() -> bool:
	return role == RoleType.PITCHER


func is_foreign_regular() -> bool:
	return foreign_category == ForeignCategory.FOREIGN_REGULAR or foreign_category == ForeignCategory.FOREIGN_INJURY_TEMP


func is_asian_quota() -> bool:
	return foreign_category == ForeignCategory.ASIAN_QUOTA


func is_injured() -> bool:
	return injury_days_remaining > 0


## 타자 종합 타격 가치 (라인업/연봉 산정용 가중 평균)
func batting_overall() -> float:
	return contact * 0.31 + power * 0.29 + eye * 0.17 + speed * 0.08 + fielding * 0.10 + clutch * 0.05


## 투수 종합 가치
func pitching_overall() -> float:
	var base: float = velocity * 0.22 + control * 0.28 + stuff * 0.22 + movement * 0.10 + composure * 0.10
	if pitcher_role == PitcherRole.STARTER:
		return base + stamina * 0.08
	return base + 60.0 * 0.08


static func ovr_grade(ovr: float) -> String:
	if ovr >= 90: return "SS"
	if ovr >= 80: return "S"
	if ovr >= 70: return "A"
	if ovr >= 60: return "B"
	return "C"


func overall() -> float:
	return pitching_overall() if is_pitcher() else batting_overall()


func role_label() -> String:
	if not is_pitcher():
		return position
	match pitcher_role:
		PitcherRole.STARTER:
			return "SP"
		PitcherRole.CLOSER:
			return "CL"
		PitcherRole.SETUP:
			return "SU"
		PitcherRole.LONG:
			return "LR"
		_:
			return "RP"


func foreign_tag() -> String:
	match foreign_category:
		ForeignCategory.FOREIGN_REGULAR:
			return "[외]"
		ForeignCategory.FOREIGN_INJURY_TEMP:
			return "[대체외]"
		ForeignCategory.ASIAN_QUOTA:
			return "[아]"
		_:
			return ""


static func get_pitching_form_labels() -> Array[String]:
	return ["오버핸드", "쓰리쿼터", "사이드암", "언더핸드", "노와인드업"]


static func get_batting_form_labels() -> Array[String]:
	return ["스탠다드", "오픈 스탠스", "클로즈드 스탠스", "하이 레그킥", "크라우칭"]


func pitching_form_name() -> String:
	var labels: Array[String] = get_pitching_form_labels()
	var idx: int = clampi(int(pitching_form), 0, labels.size() - 1)
	return labels[idx]


func batting_form_name() -> String:
	var labels: Array[String] = get_batting_form_labels()
	var idx: int = clampi(int(batting_form), 0, labels.size() - 1)
	return labels[idx]


var match_style := "" # 경기용 복제본에만 적용


func get_max_velocity_kmh() -> float:
	# velocity 0 -> 130 km/h, 50 -> 144 km/h, 100 -> 158 km/h
	return 130.0 + (float(velocity) / 100.0) * 28.0 + (2.0 if match_style == "파이어볼러" else 0.0)


## 8월 15일 이전 계약 완료 시 포스트시즌 출전 가능 (국내 선수는 항상 가능)
func is_postseason_eligible() -> bool:
	if foreign_category == ForeignCategory.DOMESTIC:
		return true
	if foreign_signed_month < GameConfig.FOREIGN_POSTSEASON_DEADLINE_MONTH:
		return true
	return foreign_signed_month == GameConfig.FOREIGN_POSTSEASON_DEADLINE_MONTH and foreign_signed_day <= GameConfig.FOREIGN_POSTSEASON_DEADLINE_DAY


static func create_sample_batter(p_name: String = "김도영", pos: String = "3B") -> PlayerData:
	var p: PlayerData = PlayerData.new()
	p.player_id = "sample_batter_01"
	p.display_name = p_name
	p.role = RoleType.BATTER
	p.position = pos
	p.bats = Handedness.RIGHT
	p.throws = Handedness.RIGHT
	p.contact = 84
	p.power = 86
	p.eye = 78
	p.speed = 90
	p.fielding = 76
	p.clutch = 82
	return p


static func create_sample_pitcher(p_name: String = "안우진") -> PlayerData:
	var p: PlayerData = PlayerData.new()
	p.player_id = "sample_pitcher_01"
	p.display_name = p_name
	p.role = RoleType.PITCHER
	p.position = "P"
	p.bats = Handedness.RIGHT
	p.throws = Handedness.RIGHT
	p.velocity = 92
	p.control = 78
	p.stuff = 88
	p.movement = 84
	p.stamina = 86
	p.composure = 80
	p.fielding = 68
	p.pitcher_role = PitcherRole.STARTER
	p.pitch_repertoire = [
		PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, 90),
		PitchTypeData.create_preset(PitchTypeData.PitchCategory.SLIDER, 86),
		PitchTypeData.create_preset(PitchTypeData.PitchCategory.CURVEBALL, 78),
		PitchTypeData.create_preset(PitchTypeData.PitchCategory.CHANGEUP, 74),
		PitchTypeData.create_preset(PitchTypeData.PitchCategory.SPLITTER, 80),
	]
	return p


# 능력치가 비슷하면 선수 ID로 성향을 나눈다. 별도 난수나 세이브 필드가 필요 없다.
func play_profile() -> String:
	if is_pitcher():
		if movement >= maxi(control, velocity) + 4:
			return "변화형"
		if control >= velocity + 4:
			return "제구형"
		return "속구형"
	if power >= maxi(eye, contact) + 5:
		return "장타형"
	if eye >= maxi(power, contact) + 5:
		return "선구형"
	if contact >= maxi(power, eye) + 5:
		return "교타형"
	return ["초구형", "밀어치기", "당겨치기", "끈질김"][player_id.hash() % 4]


func matchup_edge(opponent: PlayerData) -> float:
	# 타자 관점. 구위와 컨택, 변화와 선구의 차이를 제한된 범위로 반영한다.
	return clampf(((contact - opponent.stuff) * 0.55 + (eye - opponent.movement) * 0.45) / 40.0, -1.0, 1.0)


func vulnerable_pitch() -> String:
	if eye + 8 < contact:
		return "변화구"
	if power + 8 < contact:
		return "속구"
	return ["속구", "변화구", "완급 조절"][(player_id + "read").hash() % 3]
