class_name HomeRunCeremony
extends Node3D
## 우리 팀 홈런 세리머니: 폭죽 아래 베이스를 돌고, 홈에서 동료들이 맞이한다. 화면을 누르면 넘어간다.

signal finished

const CUT1: Array[Vector3] = [Vector3(13.0, 0.0, -25.6), Vector3(5.0, 0.0, -33.6)] # 1루를 돌아 2루로
const TROT_SEC: float = 2.6
const HOME_SEC: float = 1.7
const TOTAL_SEC: float = 6.6
const SLOT: PackedScene = preload("res://scenes/visual_slots/character_visual_slot.tscn")

var _rig: MatchCameraRig = null
var _hero: CharacterVisualSlot = null
var _mates: Array[CharacterVisualSlot] = []
var _time: float = 0.0
var _next_firework: float = 0.1
var _at_home: bool = false
var _done: bool = false


func start(rig: MatchCameraRig, batter: PlayerData, look: CharacterVisualSlot, walkoff := false) -> void:
	_rig = rig
	_hero = _spawn(look, look.jersey_number, batter.bats == PlayerData.Handedness.LEFT)
	_hero.fit_body(batter)
	for i: int in range(3):
		var mate: CharacterVisualSlot = _spawn(look, look.jersey_number + 7 * (i + 1), false)
		mate.position = [Vector3(1.2, 0.0, -1.5), Vector3(-1.5, 0.0, 1.2), Vector3(-2.9, 0.0, -0.1)][i]
		mate.rotation.y = atan2(-0.2 - mate.position.x, -0.2 - mate.position.z)
		mate.hide()
		_mates.append(mate)
	if walkoff:
		_time = TROT_SEC
		_hero.position = Vector3(-6.5,0,-6.5)
	_hero.play_trot()
	if not walkoff: _run(CUT1[0], CUT1[1], 0.0)
	_rig.set_fixed_view(Vector3(0.6, 1.3, -31.0), _hero.position + Vector3.UP * 1.6, 36.0)


func _spawn(look: CharacterVisualSlot, number: int, left: bool) -> CharacterVisualSlot:
	var slot: CharacterVisualSlot = SLOT.instantiate() as CharacterVisualSlot
	slot.configure(CharacterVisualSlot.CharacterRole.BATTER, look.jersey_primary_color, look.jersey_accent_color, left, number)
	add_child(slot)
	return slot


func _process(delta: float) -> void:
	if _done or _rig == null:
		return
	_time += delta
	if _time >= TOTAL_SEC:
		finish()
		return
	_next_firework -= delta
	if _next_firework <= 0.0:
		_next_firework = 0.45
		var view: Vector3 = -_rig.camera.global_basis.z # 카메라가 보는 쪽 하늘에서 터진다
		view.y = 0.0
		view = view.normalized().rotated(Vector3.UP, randf_range(-0.32, 0.32))
		_rig.fx.firework(_rig.camera.global_position + view * 95.0 + Vector3.UP * randf_range(20.0, 34.0), Color.from_hsv(randf(), 0.65, 1.0))
	if _time < TROT_SEC:
		_run(CUT1[0], CUT1[1], _time / TROT_SEC)
		var dolly := smoothstep(0.0,TROT_SEC,_time) if StadiumVisualSlot.detail else 0.0
		_rig.set_fixed_view(Vector3(0.6+dolly, 1.3, -31.0), _hero.position + Vector3.UP * 1.6, 36.0-3.0*dolly)
		return
	if not _at_home:
		_at_home = true
		for mate in _mates:
			var target := mate.position
			mate.position += target.normalized()*3.5
			mate.show()
			mate.play_trot()
			var arrival := mate.create_tween()
			arrival.tween_property(mate,"position",target,1.05+0.13*_mates.find(mate))
			arrival.tween_callback(mate.play_celebrate)
	var run: float = (_time - TROT_SEC) / HOME_SEC
	if run < 1.0:
		_run(Vector3(-6.5, 0.0, -6.5), Vector3(-0.3, 0.0, -0.3), run)
	elif _hero.is_trotting:
		_hero.position = Vector3(-0.3,0,-0.3)
		_hero.play_celebrate()
		SoundManager.play("crowd_cheer")
	_rig.set_fixed_view(Vector3(3.6, 1.35, 4.2), _hero.position + Vector3.UP * 1.18, 34.0)


func _run(from: Vector3, to: Vector3, t: float) -> void:
	_hero.position = from.lerp(to, t)
	_hero.rotation.y = atan2(to.x - from.x, to.z - from.z)


func _input(event: InputEvent) -> void:
	if _time > 0.6 and (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		get_viewport().set_input_as_handled() # 건너뛰는 손가락이 아래 버튼까지 누르지 않게
		finish()


func finish() -> void:
	if _done:
		return
	_done = true
	finished.emit()
	queue_free()
