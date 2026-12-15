class_name InputModeManager
extends Node
## 키보드+마우스(KBM)와 터치(TOUCH) 입력 모드를 실시간으로 감지하고 자동 전환하는 관리자.
## - KBM 상태에서 실제 터치 입력이 들어오면 즉시 TOUCH 모드로 전환
## - TOUCH 상태에서 키보드 입력 또는 실제 마우스 이동/클릭이 들어오면 즉시 KBM 모드로 전환
## - Godot의 마우스<->터치 에뮬레이션 이벤트(device == DEVICE_ID_EMULATION)는 무시하여 오작동을 방지한다.

enum Mode {
	KBM,
	TOUCH,
}

signal mode_changed(new_mode: int)

const MOUSE_MOVE_THRESHOLD_SQ: float = 4.0

static var _instance: InputModeManager = null
var current_mode: int = Mode.KBM


func _ready() -> void:
	_instance = self
	# 모바일 환경(실제 터치 전용 OS)에서는 터치 모드로 시작, PC에서는 키마로 시작
	if OS.has_feature("android") or OS.has_feature("ios"):
		current_mode = Mode.TOUCH
	else:
		current_mode = Mode.KBM


func _input(event: InputEvent) -> void:
	process_input(event)


## 입력 이벤트를 판별해 필요 시 모드를 전환한다. (테스트 가능하도록 public 메서드로 분리)
func process_input(event: InputEvent) -> bool:
	if event == null:
		return false
	# Godot 내부 에뮬레이션(pointing/emulate_touch_from_mouse 등)이 만든 가짜 이벤트는 무시
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return false

	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		return set_mode(Mode.TOUCH)

	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			return set_mode(Mode.KBM)
		return false

	if event is InputEventMouseButton:
		var mb_ev: InputEventMouseButton = event as InputEventMouseButton
		if mb_ev.pressed:
			return set_mode(Mode.KBM)
		return false

	if event is InputEventMouseMotion:
		var mm_ev: InputEventMouseMotion = event as InputEventMouseMotion
		if mm_ev.relative.length_squared() >= MOUSE_MOVE_THRESHOLD_SQ:
			return set_mode(Mode.KBM)
		return false

	return false


func set_mode(new_mode: int) -> bool:
	if current_mode == new_mode:
		return false
	current_mode = new_mode
	mode_changed.emit(current_mode)
	return true


static func is_touch() -> bool:
	if _instance == null:
		return OS.has_feature("android") or OS.has_feature("ios")
	return _instance.current_mode == Mode.TOUCH


static func is_kbm() -> bool:
	return not is_touch()


static func mode_label() -> String:
	return "터치" if is_touch() else "키보드+마우스"


static func short_label() -> String:
	return "터치" if is_touch() else "키마"


static func instance() -> InputModeManager:
	return _instance
