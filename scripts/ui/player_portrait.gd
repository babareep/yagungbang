extends TextureRect
## 홈과 동료 선택에서 공유하는 정지 초상. 자세가 반영된 프레임만 유지한다.

var _view := SubViewport.new()
var _face: CharacterVisualSlot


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
	var cam := Camera3D.new()
	cam.fov = 34
	_view.add_child(cam)
	cam.look_at_from_position(Vector3(-0.28, 1.15, 3.72), Vector3(0, 0.85, 0))
	_face = Match3DController.CHARACTER_SLOT_SCENE.instantiate()
	_view.add_child(_face)


func display(p: PlayerData, team: TeamData) -> void:
	var role := CharacterVisualSlot.CharacterRole.PITCHER if p.is_pitcher() else CharacterVisualSlot.CharacterRole.BATTER
	var number := p.jersey_number()
	if _face.jersey_number != number or _face.jersey_primary_color != team.primary_color or _face.role != role:
		_face.configure(role, team.primary_color, team.secondary_color, p.throws == PlayerData.Handedness.LEFT, number, p.pitching_form, p.batting_form)
	_face.fit_body(p)
	_face.play_portrait()
	await RenderingServer.frame_post_draw
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
