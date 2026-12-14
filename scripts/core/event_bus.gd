extends Node
## 3D 인게임, 시뮬레이터, 2D UI 간 결합도를 낮추기 위한 전역 시그널 버스.

signal pitch_released(pitch_info: Dictionary)
signal pitch_reached_plate(pitch_info: Dictionary)
signal bat_contact_made(batted_ball_info: Dictionary)
signal play_resolved(play_result: Dictionary)
signal count_updated(balls: int, strikes: int, outs: int)
signal scoreboard_updated(away_runs: int, home_runs: int, inning: int, is_top: bool)
signal broadcast_message_posted(message: String, category: String)
signal touch_debug_toggled(enabled: bool)
