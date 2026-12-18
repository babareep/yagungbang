extends RefCounted
# Sample only the final approach, then play it back in an isolated camera.
var frames: Array = []
var source: FieldPlayer
var panel: Button

func reset() -> void:
	frames.clear()
	source = null
	if is_instance_valid(panel): panel.queue_free()
	panel = null


func sample(actor: FieldPlayer, ball: Vector3, time: float) -> void:
	if actor == null or actor.athlete == null or actor._pose.is_empty(): return
	if not frames.is_empty() and time-frames.back()[0]<0.026: return
	source = actor
	frames.append([time,actor.global_transform,actor._visual_root.transform,actor._pose.duplicate(),actor.athlete.mitt_target,ball])


func play(root: Control) -> void:
	if frames.size()<4 or not is_instance_valid(source): return
	panel = Button.new()
	root.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.position = Vector2(root.size.x-404,108)
	panel.size = Vector2(384,252)
	panel.pressed.connect(reset)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(384,208)
	panel.add_child(view)
	var image := TextureRect.new()
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.position = Vector2(0,42)
	image.texture = view.get_texture()
	panel.add_child(image)
	var label := UiThemeHelper.make_b_label("호수비 다시보기     × 닫기",21,Color.WHITE)
	label.position = Vector2(16,8)
	panel.add_child(label)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80,80)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("476745")
	ground.material_override = material
	view.add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-54,24,0)
	sun.shadow_enabled = true
	view.add_child(sun)
	var actor := FieldPlayer.create(source.role,source.jersey_primary_color,source.jersey_accent_color,source.jersey_number)
	actor.is_left_handed = source.is_left_handed
	view.add_child(actor)
	actor.set_process(false)
	actor._is_idling = false
	var ball := MeshInstance3D.new()
	ball.mesh = SphereMesh.new()
	ball.scale = Vector3.ONE*0.2
	view.add_child(ball)
	var cam := Camera3D.new()
	cam.fov = 38
	view.add_child(cam)
	var origin: Vector3 = frames.back()[1].origin
	origin.y = 0
	var run := panel.create_tween()
	var start: float = frames.front()[0]
	var stop: float = frames.back()[0]
	var show_frame := func(clock: float) -> void:
		var f: Array = frames[0]
		for item: Array in frames:
			if item[0] > clock: break
			f = item
		actor.transform = f[1]
		actor.position -= origin
		actor._visual_root.transform = f[2]
		actor.athlete.mitt_target = f[4]
		actor._apply_pose(actor._mirror_pose(f[3]) if actor.is_left_handed else f[3])
		ball.position = f[5]-origin
		var center := actor.position+Vector3.UP*1.35
		cam.position = center+Vector3(4,1.8,5)
		cam.look_at(center)
	run.tween_method(show_frame,start,stop,1.45)
	run.tween_callback(reset).set_delay(0.35)
