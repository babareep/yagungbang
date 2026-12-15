extends Control
## 세 자리만 그린다. 앞에 오는 선수와 뒤로 가는 선수는 기존 초상을 그대로 쓴다.

signal stepped(direction: int)
const Portrait = preload("res://scripts/ui/player_portrait.gd")
const CENTER := Vector2(328, 220)
const SLOT := Vector2(320, 400)
var _slots: Array[Control] = []
var _motion: Tween


func _ready() -> void:
	custom_minimum_size = Vector2(656, 536)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in 3:
		var slot := Control.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.size = SLOT
		slot.pivot_offset = SLOT / 2
		add_child(slot)
		_slots.append(slot)
		var face := Portrait.new()
		slot.add_child(face)
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var label := Label.new()
		label.position = Vector2(0, 398)
		label.size = Vector2(320, 44)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_font_override("font", GameConfig.display_font)
		label.add_theme_font_size_override("font_size", 34)
		label.add_theme_constant_override("outline_size", 6)
		label.add_theme_color_override("font_outline_color", Color("091324"))
		slot.add_child(label)
		var grade := label.duplicate() as Label
		grade.position.y = 446
		slot.add_child(grade)
	for direction: int in [-1, 1]:
		var arrow := UiThemeHelper.make_button("<" if direction < 0 else ">", Color("213853"), Vector2(100, 82))
		arrow.position = Vector2(278 + direction * 211, 432)
		arrow.add_theme_font_size_override("font_size", 44)
		arrow.pressed.connect(stepped.emit.bind(direction))
		add_child(arrow)


func _draw() -> void:
	draw_set_transform(Vector2(328, 314), 0, Vector2(1, 0.25))
	draw_arc(Vector2.ZERO, 278, 0, TAU, 96, Color("355073"), 5, true)
	draw_circle(Vector2(0, 250), 115, Color("254466"))
	draw_arc(Vector2(0, 250), 115, 0, TAU, 72, UiThemeHelper.COL_GOLD, 6, true)


func display(players: Array[PlayerData], index: int, team: TeamData, step: int) -> void:
	if _motion != null:
		_motion.kill()
	if step > 0:
		_slots.append(_slots.pop_front())
	elif step < 0:
		_slots.push_front(_slots.pop_back())
	for i in 3:
		var offset := i - 1
		var slot := _slots[i]
		slot.visible = players.size() > 1 or offset == 0
		slot.z_index = 1 if offset == 0 else 0
		if slot.visible and (step == 0 or offset == step):
			var p := players[posmod(index + offset, players.size())]
			(slot.get_child(0) as Portrait).display(p, team)
			(slot.get_child(1) as Label).text = "#%d  %s" % [p.jersey_number(), p.display_name]
			var badge := slot.get_child(2) as Label
			var grade := PlayerData.ovr_grade(p.overall())
			badge.text = "OVR %d · %s급" % [floori(p.overall()), grade] if offset == 0 else "%s급" % grade
			badge.add_theme_color_override("font_color", UiThemeHelper.GRADE_COLORS[grade])
	for child in get_children():
		if child is Button:
			child.disabled = players.size() < 2
	if step == 0:
		_position_slots(1.0, 0)
		return
	_position_slots(0.0, step)
	_motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_method(_position_slots.bind(step), 0.0, 1.0, 0.26)


func _position_slots(progress: float, step: int) -> void:
	for i in 3:
		var slot := _slots[i]
		var angle := (i - 1 + step * (1.0 - progress)) * TAU / 3.0
		var depth := (cos(angle) + 0.5) / 1.5
		slot.position = CENTER - SLOT / 2 + Vector2(sin(angle) * 255, (depth - 1.0) * 58)
		slot.scale = Vector2.ONE * (0.56 + 0.44 * depth)
		slot.modulate.a = clampf(0.38 + 0.62 * depth, 0.0, 1.0)
