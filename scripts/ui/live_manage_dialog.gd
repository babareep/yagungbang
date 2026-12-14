class_name LiveManageDialog
extends AcceptDialog
## 감독 작전 지시(시뮬 관전) 팝업 다이얼로그.
## 이닝 단위로 경기를 관전하며 강공/작전야구/불펜 조기 투입 지시를 내릴 수 있다.

signal match_finished(summary_text: String)

var _league: LeagueState = null
var _season_sim: SeasonSimulator = null
var _game_dict: Dictionary = {}
var _current_inning: int = 1
var _away_runs: int = 0
var _home_runs: int = 0
var _user_is_home: bool = true
var _bullpen_boost_used: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _score_lbl: Label = null
var _log_box: RichTextLabel = null
var _btn_swing: Button = null
var _btn_smallball: Button = null
var _btn_bullpen: Button = null
var _btn_sim_rest: Button = null


func _ready() -> void:
	title = "감독 작전 지시 (실시간 시뮬 관전)"
	min_size = Vector2i(620, 420)
	get_ok_button().text = "닫기"
	_rng.randomize()
	_build_ui()


func _build_ui() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	add_child(vbox)

	_score_lbl = UiThemeHelper.make_section_title("1회초 | 원정 0 : 0 홈", Color(1.0, 0.90, 0.28, 1.0))
	_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_score_lbl)

	_log_box = RichTextLabel.new()
	_log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_box.custom_minimum_size = Vector2(580.0, 230.0)
	_log_box.scroll_following = true
	vbox.add_child(_log_box)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	_btn_swing = UiThemeHelper.make_button("강공 지시 (장타)", Color(0.72, 0.22, 0.20, 0.95), Vector2(130.0, 40.0))
	_btn_swing.pressed.connect(func() -> void: _step_inning("POWER"))
	btn_row.add_child(_btn_swing)

	_btn_smallball = UiThemeHelper.make_button("작전 야구 (번트/도루)", Color(0.18, 0.54, 0.38, 0.95), Vector2(150.0, 40.0))
	_btn_smallball.pressed.connect(func() -> void: _step_inning("SMALLBALL"))
	btn_row.add_child(_btn_smallball)

	_btn_bullpen = UiThemeHelper.make_button("필승조 투수 교체", Color(0.18, 0.44, 0.78, 0.95), Vector2(140.0, 40.0))
	_btn_bullpen.pressed.connect(_on_call_bullpen)
	btn_row.add_child(_btn_bullpen)

	_btn_sim_rest = UiThemeHelper.make_button("잔여 이닝 스킵", Color(0.32, 0.36, 0.46, 0.95), Vector2(120.0, 40.0))
	_btn_sim_rest.pressed.connect(_on_sim_rest)
	btn_row.add_child(_btn_sim_rest)


func start_live_game(league: LeagueState, season_sim: SeasonSimulator, game_dict: Dictionary) -> void:
	_league = league
	_season_sim = season_sim
	_game_dict = game_dict
	_current_inning = 1
	_away_runs = 0
	_home_runs = 0
	_bullpen_boost_used = false
	_user_is_home = (String(game_dict["home"]) == league.user_team_id)
	_log_box.clear()
	_btn_swing.disabled = false
	_btn_smallball.disabled = false
	_btn_bullpen.disabled = false
	_btn_sim_rest.disabled = false
	_update_header()
	var away_t: TeamData = league.get_team(String(game_dict["away"]))
	var home_t: TeamData = league.get_team(String(game_dict["home"]))
	_log_box.append_text("[경기 개시] %s vs %s — 이닝별 작전을 지시하세요!\n" % [
		away_t.team_name if away_t != null else "",
		home_t.team_name if home_t != null else "",
	])
	popup_centered()


func _update_header() -> void:
	var away_t: TeamData = _league.get_team(String(_game_dict["away"]))
	var home_t: TeamData = _league.get_team(String(_game_dict["home"]))
	_score_lbl.text = "%d회 | %s %d : %d %s" % [
		mini(_current_inning, GameConfig.MAX_EXTRA_INNINGS),
		away_t.short_name if away_t != null else "원정",
		_away_runs,
		_home_runs,
		home_t.short_name if home_t != null else "홈",
	]


func _on_call_bullpen() -> void:
	_bullpen_boost_used = true
	_btn_bullpen.disabled = true
	_log_box.append_text("  ▶ [투수 교체] 필승조 구원투수를 마운드에 올렸습니다! (이번 경기 실점 억제력 상승)\n")


func _step_inning(tactic: String) -> void:
	if bool(_game_dict.get("played", false)):
		return
	var user_off_bonus: float = 0.22 if tactic == "POWER" else 0.14
	var user_def_cut: float = 0.24 if _bullpen_boost_used else 0.0

	var away_scored: int = _roll_half_runs(user_off_bonus if not _user_is_home else -user_def_cut, tactic == "POWER" and not _user_is_home)
	_away_runs += away_scored

	var home_scored: int = 0
	if not (_current_inning >= 9 and _home_runs > _away_runs):
		home_scored = _roll_half_runs(user_off_bonus if _user_is_home else -user_def_cut, tactic == "POWER" and _user_is_home)
		_home_runs += home_scored

	var tactic_kr: String = "강공" if tactic == "POWER" else "작전야구"
	_log_box.append_text("[%d회 | %s] 원정 +%d점 / 홈 +%d점  (누적 %d:%d)\n" % [
		_current_inning, tactic_kr, away_scored, home_scored, _away_runs, _home_runs,
	])

	if (_current_inning >= 9 and _away_runs != _home_runs) or _current_inning >= GameConfig.MAX_EXTRA_INNINGS:
		_finish_game()
	else:
		_current_inning += 1
		_update_header()


func _roll_half_runs(mod: float, high_variance: bool) -> int:
	var r: float = _rng.randf() + mod * 0.16
	if r < 0.66:
		return 0
	if r < 0.86:
		return 1
	if r < 0.95:
		return 2
	return _rng.randi_range(3, 4) if high_variance else 3


func _on_sim_rest() -> void:
	while not bool(_game_dict.get("played", false)):
		_step_inning("SMALLBALL")


func _finish_game() -> void:
	_game_dict["played"] = true
	_game_dict["away_runs"] = _away_runs
	_game_dict["home_runs"] = _home_runs
	_game_dict["innings"] = _current_inning

	var away_t: TeamData = _league.get_team(String(_game_dict["away"]))
	var home_t: TeamData = _league.get_team(String(_game_dict["home"]))
	_league.team_runs_scored[away_t.team_id] = int(_league.team_runs_scored[away_t.team_id]) + _away_runs
	_league.team_runs_allowed[away_t.team_id] = int(_league.team_runs_allowed[away_t.team_id]) + _home_runs
	_league.team_runs_scored[home_t.team_id] = int(_league.team_runs_scored[home_t.team_id]) + _home_runs
	_league.team_runs_allowed[home_t.team_id] = int(_league.team_runs_allowed[home_t.team_id]) + _away_runs
	if _away_runs > _home_runs:
		away_t.wins += 1
		home_t.losses += 1
	elif _home_runs > _away_runs:
		home_t.wins += 1
		away_t.losses += 1
	else:
		away_t.draws += 1
		home_t.draws += 1
	FuturesAndFinanceManager.record_home_game_ticket_revenue(_league, home_t.team_id)

	_btn_swing.disabled = true
	_btn_smallball.disabled = true
	_btn_bullpen.disabled = true
	_btn_sim_rest.disabled = true
	_update_header()
	var summary: String = "[작전 관전 종료] %s %d : %d %s (%d회)" % [away_t.short_name, _away_runs, _home_runs, home_t.short_name, _current_inning]
	_log_box.append_text("\n" + summary + "\n")
	# 같은 날 다른 4경기는 고속 시뮬레이션 완료
	_season_sim.simulate_day()
	match_finished.emit(summary)
