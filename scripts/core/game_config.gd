extends Node
## 전역 게임 설정, KBO 리그 규정 상수 및 UI 한글 폰트 관리 Autoload.

# --- KBO 통일 구장 규격 (파크팩터 1.00 고정) ---
const PARK_FACTOR: float = 1.00
const MOUND_DISTANCE_M: float = 18.44
const BASE_PATH_M: float = 27.43
const FENCE_LEFT_LINE_M: float = 100.0
const FENCE_POWER_ALLEY_M: float = 115.0
const FENCE_CENTER_M: float = 125.0
const FENCE_HEIGHT_M: float = 2.7

# --- KBO 정규시즌 & 엔트리 규정 ---
const TEAM_COUNT: int = 10
const REGULAR_SEASON_GAMES: int = 144
const MAX_EXTRA_INNINGS: int = 11
const ROSTER_1ST_REGISTER_MAX: int = 29
const ROSTER_SEPTEMBER_EXTRA: int = 4 # 9월 1일부터 늘어나는 자리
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

# --- 스트라이크 존 3D 기준 치수 (미터). KBO ABS: 홈플레이트 43.18cm + 좌우 2cm, 높이는 키 183cm 기준 ---
const STRIKE_ZONE_HALF_WIDTH_M: float = 0.2359
const STRIKE_ZONE_BOTTOM_M: float = 0.506
const STRIKE_ZONE_TOP_M: float = 1.031
const STRIKE_ZONE_CENTER_Y_M: float = 0.7685
const STRIKE_ZONE_HALF_HEIGHT_M: float = 0.2627

const SETTINGS_PATH: String = "user://settings.cfg"

var ui_font: Font = preload("res://assets/fonts/NanumGothic-Bold.ttf")
var display_font: Font = preload("res://assets/fonts/DoHyeon-Regular.ttf")
var sfx_enabled: bool = true
var camera_shake_enabled: bool = true
var show_hotkey_hints: bool = true
var touch_debug_enabled: bool = false
var pitch_camera_style: int = 0 ## 0: TV 중계(기본, 좌우 대칭), 1: MLB 일직선
var button_size: int = 1 ## 0 작게, 1 보통, 2 크게 (UiThemeHelper.BUTTON_SCALES)
const PITCH_CAMERA_NAMES: Array[String] = ["TV 중계", "MLB 일직선"]
var input_mode: InputModeManager = null


func _ready() -> void:
	input_mode = InputModeManager.new()
	input_mode.name = "InputModeManager"
	add_child(input_mode)
	load_user_settings()
	call_deferred("apply_user_settings")
	var tree: SceneTree = get_tree()
	if tree != null and tree.root != null:
		ResponsiveLayout.apply_viewport_scale(tree)
		tree.root.size_changed.connect(func() -> void: ResponsiveLayout.apply_viewport_scale(tree))


func load_user_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	sfx_enabled = bool(cfg.get_value("options", "sfx_enabled", true))
	camera_shake_enabled = bool(cfg.get_value("options", "camera_shake_enabled", true))
	show_hotkey_hints = bool(cfg.get_value("options", "show_hotkey_hints", true))
	touch_debug_enabled = bool(cfg.get_value("options", "touch_debug_enabled", false))
	pitch_camera_style = clampi(int(cfg.get_value("options", "pitch_camera_style", 0)), 0, 1)
	button_size = clampi(int(cfg.get_value("options", "button_size", 1)), 0, 2)


func save_user_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("options", "sfx_enabled", sfx_enabled)
	cfg.set_value("options", "camera_shake_enabled", camera_shake_enabled)
	cfg.set_value("options", "show_hotkey_hints", show_hotkey_hints)
	cfg.set_value("options", "touch_debug_enabled", touch_debug_enabled)
	cfg.set_value("options", "pitch_camera_style", pitch_camera_style)
	cfg.set_value("options", "button_size", button_size)
	cfg.save(SETTINGS_PATH)


func apply_user_settings() -> void:
	var tree: SceneTree = get_tree()
	if tree != null and tree.root.has_node("SoundManager"):
		var sm: Node = tree.root.get_node("SoundManager")
		sm.call("set_muted", not sfx_enabled)
	if tree != null and tree.root.has_node("EventBus"):
		var eb: Node = tree.root.get_node("EventBus")
		eb.emit_signal("touch_debug_toggled", touch_debug_enabled)


func apply_korean_theme(root_control: Control) -> void:
	if root_control == null or ui_font == null:
		return
	root_control.theme = UiThemeHelper.build_broadcast_theme(ui_font)
	root_control.theme.set_font("font", "Button", display_font)


## 좌우 방향각(spray_deg: -45 좌선 ~ 0 중앙 ~ +45 우선)에 따른 지금 구장의 펜스 거리(m) 반환.
func get_fence_distance_m(spray_deg: float) -> float:
	if not Ballparks.current.is_empty():
		return Ballparks.distance_at(Ballparks.current, spray_deg)
	var abs_deg: float = clampf(absf(spray_deg), 0.0, 45.0)
	if abs_deg <= 22.5:
		var t: float = abs_deg / 22.5
		return lerpf(FENCE_CENTER_M, FENCE_POWER_ALLEY_M, t)
	var t2: float = (abs_deg - 22.5) / 22.5
	return lerpf(FENCE_POWER_ALLEY_M, FENCE_LEFT_LINE_M, t2)
