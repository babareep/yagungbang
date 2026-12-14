extends Node
## 전역 게임 설정, KBO 리그 규정 상수 및 UI 한글 시스템 폰트 관리 Autoload.

# --- KBO 통일 구장 규격 (파크팩터 1.00 고정) ---
const PARK_FACTOR: float = 1.00
const MOUND_DISTANCE_M: float = 18.44
const BASE_PATH_M: float = 27.43
const FENCE_LEFT_LINE_M: float = 98.0
const FENCE_POWER_ALLEY_M: float = 115.0
const FENCE_CENTER_M: float = 122.0
const FENCE_HEIGHT_M: float = 3.0

# --- KBO 정규시즌 & 엔트리 규정 ---
const TEAM_COUNT: int = 10
const REGULAR_SEASON_GAMES: int = 144
const MAX_EXTRA_INNINGS: int = 11
const ROSTER_1ST_REGISTER_MAX: int = 29
const ROSTER_1ST_ACTIVE_MAX: int = 27
const DEMOTION_COOLDOWN_DAYS: int = 10

# --- KBO 외국인 & 아시아쿼터 규정 ---
const FOREIGN_MAX_TOTAL: int = 3
const FOREIGN_MAX_SAME_ROLE: int = 2
const FOREIGN_NEW_CAP_USD: int = 1_000_000
const FOREIGN_TEAM_SALARY_CAP_USD: int = 4_000_000
const FOREIGN_SEASON_REPLACE_MAX: int = 2
const FOREIGN_POSTSEASON_DEADLINE_MONTH: int = 8
const FOREIGN_POSTSEASON_DEADLINE_DAY: int = 15
const INJURY_TEMP_FOREIGN_MIN_WEEKS: int = 6
const INJURY_TEMP_FOREIGN_MONTHLY_CAP_USD: int = 100_000

const ASIAN_QUOTA_MAX: int = 1
const ASIAN_QUOTA_NEW_CAP_USD: int = 200_000
const ASIAN_QUOTA_RENEW_STEP_USD: int = 100_000
const ASIAN_QUOTA_SEASON_REPLACE_MAX: int = 1

# --- 스트라이크 존 3D 기준 치수 (미터) ---
const STRIKE_ZONE_HALF_WIDTH_M: float = 0.25
const STRIKE_ZONE_BOTTOM_M: float = 0.52
const STRIKE_ZONE_TOP_M: float = 1.12
const STRIKE_ZONE_CENTER_Y_M: float = 0.82
const STRIKE_ZONE_HALF_HEIGHT_M: float = 0.30

var ui_font: SystemFont = null
var touch_debug_enabled: bool = false


func _ready() -> void:
	_setup_korean_system_font()


func _setup_korean_system_font() -> void:
	ui_font = SystemFont.new()
	ui_font.font_names = PackedStringArray([
		"Malgun Gothic",
		"Apple SD Gothic Neo",
		"Noto Sans KR",
		"NanumGothic",
		"Roboto",
		"sans-serif",
	])
	ui_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY


func apply_korean_theme(root_control: Control) -> void:
	if root_control == null or ui_font == null:
		return
	root_control.theme = UiThemeHelper.build_broadcast_theme(ui_font)


## 좌우 방향각(spray_deg: -45 좌선 ~ 0 중앙 ~ +45 우선)에 따른 통일 구장 펜스 거리(m) 반환.
func get_fence_distance_m(spray_deg: float) -> float:
	var abs_deg: float = clampf(absf(spray_deg), 0.0, 45.0)
	if abs_deg <= 22.5:
		var t: float = abs_deg / 22.5
		return lerpf(FENCE_CENTER_M, FENCE_POWER_ALLEY_M, t)
	var t2: float = (abs_deg - 22.5) / 22.5
	return lerpf(FENCE_POWER_ALLEY_M, FENCE_LEFT_LINE_M, t2)
