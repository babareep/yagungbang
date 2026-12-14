class_name TeamData
extends Resource
## KBO 구단 마스터 데이터 스키마.
## [v2 활성화]: reserved_public_opinion_v2 (팬 여론) 시스템이 public_opinion 프로퍼티를 통해 티켓 수익 및 UI에 반영된다.

@export var team_id: String = ""
@export var team_name: String = "서울 타이거즈"
@export var short_name: String = "SEO"
@export var primary_color: Color = Color(0.75, 0.12, 0.16, 1.0)
@export var secondary_color: Color = Color(0.12, 0.15, 0.22, 1.0)

# --- 구단 재정 (KRW 단위) ---
@export var budget_krw: int = 18_000_000_000
@export var cash_krw: int = 8_000_000_000
@export var sponsor_income_krw: int = 6_000_000_000
@export var ticket_income_season_krw: int = 0
@export var foreign_spend_krw: int = 0
@export var payroll_krw: int = 0

# --- KBO 외국인 / 아시아쿼터 시즌 트래킹 ---
@export var foreign_replacements_used: int = 0
@export var asian_quota_replacements_used: int = 0

# --- 시즌 전적 ---
@export var wins: int = 0
@export var losses: int = 0
@export var draws: int = 0
@export var streak: int = 0 # 양수=연승, 음수=연패

# --- [v2 활성화] 팬 여론(Public Opinion) 시스템 ---
@export_range(0, 100) var reserved_public_opinion_v2: int = 55

var public_opinion: int:
	get:
		return reserved_public_opinion_v2
	set(value):
		reserved_public_opinion_v2 = clampi(value, 0, 100)
