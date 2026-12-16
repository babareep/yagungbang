extends TextureRect
## 홈에서는 드래그할 때만 다시 그린다.
var _pivot := Node3D.new()
var _pointer := -2
var _last_x := 0.0


func enable_rotation() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	var hint := Label.new()
	hint.text = "↔ 360°"
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", Color("abc3e0"))
	add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
			return
		var id: int = event.index if event is InputEventScreenTouch else -1
		if event.pressed and _pointer == -2:
			_pointer = id
			_last_x = event.position.x
		elif not event.pressed and id == _pointer:
			_pointer = -2
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		var id: int = event.index if event is InputEventScreenDrag else -1
		if id != _pointer:
			return
		_pivot.rotation.y = wrapf(_pivot.rotation.y + (event.position.x - _last_x) * TAU / maxf(size.x * 0.85, 1), -PI, PI)
		_last_x = event.position.x
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_pointer = -2

var _view := SubViewport.new()
var _face: CharacterVisualSlot
var _cam := Camera3D.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_view.own_world_3d = true
	_view.size = Vector2i(400, 500)
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	texture = _view.get_texture()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	_view.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18,-126,0)
	fill.light_energy = 0.45
	_view.add_child(fill)
	_view.msaa_3d = Viewport.MSAA_2X
	var cam := _cam
	cam.fov = 34
	_view.add_child(cam)
	cam.look_at_from_position(Vector3(-0.28, 1.15, 3.72), Vector3(0, 0.85, 0))
	_face = Match3DController.CHARACTER_SLOT_SCENE.instantiate()
	_view.add_child(_pivot)
	_pivot.add_child(_face)


func display(p: PlayerData, team: TeamData) -> void:
	var role := CharacterVisualSlot.CharacterRole.PITCHER if p.is_pitcher() else CharacterVisualSlot.CharacterRole.BATTER
	var number := p.jersey_number()
	var left := (p.throws if p.is_pitcher() else p.bats) == PlayerData.Handedness.LEFT
	if _face.is_left_handed != left or _face.jersey_accent_color != team.secondary_color or _face.jersey_number != number or _face.jersey_primary_color != team.primary_color or _face.role != role:
		_face.configure(role, team.primary_color, team.secondary_color, left, number, p.pitching_form, p.batting_form)
	_face.fit_body(p)
	_face.play_portrait()
	if _face.athlete != null:
		var height := float(p.height_cm) / 100.0
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.size = maxf(2.04, height * 1.12)
		_cam.look_at_from_position(Vector3(-0.35,height * 0.6,3.7),Vector3(0,height * 0.495,0))
	await RenderingServer.frame_post_draw
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
