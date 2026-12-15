class_name CareerState
extends RefCounted
## 선수 커리어 모드 전체 런타임 상태 (드래프트/대학/프로 1·2군/징계/재산/구단관계/우승 이력).

enum Stage {
	CREATE,
	DRAFT_OFFER,
	COLLEGE,
	PRO_SEASON,
	OFFSEASON,
}

var stage: Stage = Stage.CREATE
var player: PlayerData = null
var league: LeagueState = null
var season_sim: SeasonSimulator = null

# 드래프트 / 대학 진학 분기
var draft_team_id: String = ""
var draft_round: int = 0 # 0 = 미지명, 1~10 = 지명 라운드
var went_to_college: bool = false
var college_year: int = 1 # 1~4학년
var college_semester: int = 1 # 1=봄, 2=가을
var college_mvps: int = 0

# 커리어 운영 지표 (프로스피 스피리츠 스타일 육성 파라미터 포함)
var career_season_no: int = 1
var club_relation: int = 65 # 0~100
var personal_cash_krw: int = 30_000_000
var suspension_games: int = 0
var fa_value_mult: float = 1.00
var training_points: int = 5 # 보유한 만큼 훈련 1회당 성장량 2배
var training_xp: Dictionary = {} # 능력치 이름 -> 다음 +1까지의 진행도(0~100)
var faced_pitchers: Dictionary = {} # 내 타자가 상대한 투수: 선수 ID -> 타석 수 (많이 상대할수록 투구 성향이 보인다)
var pitch_lessons: Dictionary = {} # 배우는 중인 구종: 구종 번호 -> {"mentor": 선수 ID, "xp": 0~1}
var hidden_talent: String = "" # 아직 밝혀지지 않은 재능 (비어 있으면 모두 공개)
var hidden_reps: int = 0 # 숨은 재능과 관련된 훈련을 한 횟수
var championships_won: int = 0
var is_starter_lineup: bool = false

# 프로스피 스피리츠 스타일 육성 상태
var condition_level: int = 3 # 1=절부진, 2=부진, 3=보통, 4=호조, 5=절호조
var stamina_energy: int = 88 # 0~100 (연습 시 소모, 휴식 시 회복)
var spirits_pts: Dictionary = {"power": 25, "agility": 25, "tech": 25, "mental": 25}
var acquired_traits: Array[String] = []
var active_mission: Dictionary = {"code": "HIT_1", "desc": "안타 1개 이상 기록", "reward_pts": 25}
var missions_completed: int = 0

# 직접 플레이 경기
var match_token: int = 0 # 진행 중인 경기의 번호 (0 = 없음). 같은 번호의 경기 저장만 이어할 수 있다
var match_speed: int = 4 # 마지막에 고른 우리 팀 공격 배속 (0 = 자동)

var pending_fa_offers: Array[Dictionary] = []
var pending_salary_offer_krw: int = 0
var history_log: Array[String] = []


func condition_label() -> String:
	match condition_level:
		5:
			return "★ 절호조"
		4:
			return "▲ 호조"
		3:
			return "● 보통"
		2:
			return "▼ 부진"
		_:
			return "✕ 절부진"


func add_log(msg: String) -> void:
	history_log.append(msg)
	if history_log.size() > 120:
		history_log = history_log.slice(history_log.size() - 120)
