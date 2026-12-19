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


func _create(root: Control, caption: String) -> SubViewport:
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
	var label := UiThemeHelper.make_b_label(caption,21,Color.WHITE)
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
	return view

func play(root: Control, wall := false) -> void:
	if frames.size()<4 or not is_instance_valid(source): return
	var view := _create(root,"홈런 강탈     × 닫기" if wall else "호수비 다시보기     × 닫기")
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
	if wall: _wall(view,origin.normalized(),origin.normalized()*0.7)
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

func _wall(view: SubViewport, normal: Vector3, pos: Vector3) -> void:
	var height := GameConfig.FENCE_HEIGHT_M
	for cap in [false,true]:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(48,0.12 if cap else height,0.22)
		var obj := MeshInstance3D.new()
		obj.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("ffda55") if cap else Color("164f60")
		obj.material_override = mat
		view.add_child(obj)
		obj.position = pos + Vector3.UP*(height if cap else height*0.5)
		obj.rotation.y = atan2(normal.x,normal.z)

func _at(points: Array, times: Array, clock: float) -> Vector3:
	var i := clampi(times.bsearch(clock),1,times.size()-1)
	var ratio := clampf((clock-float(times[i-1]))/maxf(0.0001,float(times[i])-float(times[i-1])),0,1)
	return (points[i-1] as Vector3).lerp(points[i],ratio)

func homer(root: Control, play_data: Dictionary) -> void:
	var points: Array = play_data.get("trajectory_points",[])
	var times: Array = play_data.get("trajectory_times",[])
	var crossing := float(play_data.get("home_run_time",0))
	if crossing<=0 or times.size()<2 or points.size()!=times.size(): return
	reset()
	var view := _create(root,"홈런  ·  %.1f m     × 닫기"%play_data.distance_m)
	var origin := _at(points,times,crossing)
	origin.y = 0
	var normal := origin.normalized()
	_wall(view,normal,Vector3.ZERO)
	var ball := MeshInstance3D.new()
	ball.mesh = SphereMesh.new()
	ball.scale = Vector3.ONE*0.48
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ball.material_override = mat
	view.add_child(ball)
	var cam := Camera3D.new()
	view.add_child(cam)
	var side := normal.cross(Vector3.UP)
	var run := panel.create_tween()
	var frame := func(clock: float) -> void:
		ball.position = _at(points,times,clock)-origin
		var aim := ball.position.lerp(Vector3.UP*GameConfig.FENCE_HEIGHT_M,0.32)
		cam.position = aim+side*9-normal*6+Vector3.UP*3
		cam.look_at(aim)
	run.tween_method(frame,maxf(0,crossing-0.52),minf(times.back(),crossing+0.18),1.5)
	run.tween_callback(reset).set_delay(0.35)
