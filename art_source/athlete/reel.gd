extends Node

# Run from review.tscn in a disposable checkout. Drive the game tweens at fixed intervals.
var out := ProjectSettings.globalize_path("res://../clay-review/")
var view := Camera3D.new()
var stage := Node3D.new()
var ink := Color("f6edda")
var gold := Color("ffbf55")

func _ready() -> void:
	call_deferred("show")

func caption(pos: Vector2, size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_color_override("font_color",color)
	label.add_theme_font_size_override("font_size",size)
	add_child(label)
	return label

func prop(at: Vector3, size: Vector3, color: Color, sphere := false) -> MeshInstance3D:
	var ob := MeshInstance3D.new()
	ob.mesh = SphereMesh.new() if sphere else BoxMesh.new()
	ob.position = at
	ob.scale = size
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	ob.material_override = m
	stage.add_child(ob)
	return ob

func show() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_viewport().msaa_3d = Viewport.MSAA_4X
	add_child(stage)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("15263d")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("dde9ff")
	world.environment.ambient_light_energy = 0.72
	add_child(world)
	for a: Vector3 in [Vector3(-48,-38,0),Vector3(-22,135,0)]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = a
		sun.light_energy = 0.88 if a.y < 0 else 0.38
		sun.shadow_enabled = a.y < 0
		sun.directional_shadow_max_distance = 20
		sun.shadow_blur = 3
		sun.light_angular_distance = 3.0
		add_child(sun)
	add_child(view)
	view.far = 25.0
	view.projection = Camera3D.PROJECTION_ORTHOGONAL
	var title := caption(Vector2(52,54),38,ink)
	var tag := caption(Vector2(54,32),15,gold)
	tag.text = "YAGUNGBANG     /     MOTION STUDY"
	var note := caption(Vector2(54,651),18,ink)
	var count := caption(Vector2(1124,44),22,gold)
	var progress := ColorRect.new()
	progress.color = gold
	progress.position = Vector2(0,715)
	add_child(progress)
	var sample := OS.get_cmdline_user_args().has("sample")
	for shot in 5:
		for child in stage.get_children():
			child.free()
		title.text = ["Pitching","Power swing","Sprint","Glove","Ballpark"][shot]
		count.text = "0%d   /   05" % (shot+1)
		note.text = ["32    /    THREE-QUARTER    /    0.5x","32    /    RIGHT-HANDED    /    SLOW MOTION","32    /    7.5 M/S    /    0.5x","H-WEB    /    POCKET","DUGOUT    /    FIELD BOUNDARY"][shot]
		var p: CharacterVisualSlot = FieldPlayer.new() if shot in [2,4] else CharacterVisualSlot.new()
		p.configure(0 if shot in [0,3,4] else 1, Color("193969"), Color("efac40"),false,32)
		stage.add_child(p)
		p.set_process(false)
		assert(p.athlete != null)
		prop(Vector3(0,-0.06,0),Vector3(80,0.12,80),Color("274058"))
		var ball := prop(Vector3.ZERO, Vector3.ONE * 0.077, Color.WHITE,true)
		var mark := prop(Vector3.ZERO,Vector3(.61,.008,.15),ink)
		var target := Vector3(.14,.96,1.02)
		var loaded := {}
		var impact := {}
		var launch := Vector3.ZERO
		if shot == 0:
			p._apply_pose(p._pitching_set())
			p.play_pitch_windup(1.2)
		elif shot == 1:
			mark.position = Vector3(0,0,.91)
			mark.scale = Vector3(.43,.008,.43)
			for z in [-.47,.47]:
				prop(Vector3(0,0,z),Vector3(1.85,.006,.022),ink)
			for x in [-.92,.92]:
				prop(Vector3(x,0,0),Vector3(.022,.006,.94),ink)
			p._apply_pose(p._batting_stance())
			p.play_bat_load(.48)
		elif shot == 3:
			p._apply_pose(p._pitching_set())
			ball.hide()
			var glove := p.athlete._glove
			glove.reparent(stage)
			p.hide()
			glove.position = Vector3.UP
		elif shot == 4:
			p.rotation.y = PI/4
			p.position = Vector3(1,0,-1).normalized()*19.0 + Vector3(1,0,1).normalized()*3
			ball.hide()
			mark.hide()
			stage.add_child(StadiumVisualSlot.new())
			await get_tree().physics_frame
			await get_tree().physics_frame
			check_field()
		else:
			ball.hide()
			prop(Vector3(.63,0,0),Vector3(.042,.007,50),ink)
		if shot < 2:
			p._active_tween.pause()
		for i in 120:
			var t := i / 119.0
			var focus := Vector3(0,.98,0)
			var angle := -1.20 + .19*t
			view.size = 2.55
			if shot == 0:
				focus.z = .54 + .43*t
				if i <= 72:
					p._active_tween.custom_step(1.0/60)
					launch = p.get_release_world_position()
				if i == 72:
					p.play_pitch_release()
					p._active_tween.pause()
				if i > 72 and p._active_tween.is_valid():
					p._active_tween.custom_step(1.0/60)
				ball.position = launch + Vector3(0,-.025,.54)*maxi(0,i-72)
			elif shot == 1:
				angle = .83 - .42*t
				view.size = 2.86
				focus.y = 1.13
				focus.z = .25
				if i < 48:
					p._active_tween.custom_step(.01)
				elif i < 60:
					# Resolve the six same-tick trail samples in slow motion.
					if i == 48:
						loaded = p._pose.duplicate()
						p.play_bat_swing("POWER",target)
						p._active_tween.kill()
						impact = p._pose.duplicate()
						p._bat_trail.hide()
					p._blend_pose(pow((i-47)/13.0,1.65),loaded,impact)
				elif i == 60:
					p.play_bat_swing("POWER",target)
					p._active_tween.pause()
					target = p.get_bat_contact_world_position()
				elif p._active_tween.is_valid():
					p._active_tween.custom_step(.01)
				ball.position = target + (Vector3(.32,.01,0)*(60-i) if i<60 else Vector3(.38,.135,.05)*(i-60))
			elif shot == 3:
				view.size = .43
				angle = -.83 + 1.85*t
				var g := p.athlete._glove
				g.rotation = Vector3(-.2,0,-.25)
				var close := smoothstep(.28,.53,t)-smoothstep(.65,.94,t)
				p.athlete._glove_fingers.rotation.x = lerpf(-.18,1.25,close)
				p.athlete._glove_thumb.rotation = Vector3(.62*close,lerpf(-.1,.50,close),0)
				focus = Vector3(.01,1.035,.02)
			elif shot == 4:
				var prev := p.position
				p.position = FieldTracker3D.inside_fence(Vector3(1,0,-1).normalized()*19 + Vector3(1,0,1).normalized()*(3+i*.10))
				if i < 79:
					p._apply_pose((p as FieldPlayer)._run_pose(p.position-prev,1.0/60))
				elif i == 79:
					p.athlete.stride_intensity = 0
					p._play_poses([[.19,(p as FieldPlayer)._ready_pose()]])
					p._active_tween.pause()
				elif p._active_tween.is_valid():
					p._active_tween.custom_step(1.0/60)
				focus = p.position+Vector3.UP*1.3
				view.size = 5.5 + t*2.5
				angle = -3.22 + t*.40
			else:
				angle = -1.67 + .91*t
				focus.z = .26
				mark.position = Vector3(.78,0,2.8-fmod(i*.125,5.6))
				p._apply_pose((p as FieldPlayer)._run_pose(Vector3.BACK*.125,1.0/60))
			view.position = focus + Vector3(6*sin(angle),1.16,6*cos(angle))
			if shot == 4:
				view.position = focus + Vector3(27*sin(angle),8,27*cos(angle))
				view.far = 130
			view.look_at(focus)
			progress.size = Vector2(1280*t,5)
			if sample and i%12 != 0:
				continue
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.save_png(out + "frame%04d.png" % (shot*120+i))
	get_tree().quit()

func check_field() -> void:
	var space := view.get_world_3d().direct_space_state
	var errors := 0
	for i in 720:
		var origin := Vector3.UP*.75
		var end := origin+Vector3.FORWARD.rotated(Vector3.UP,i*PI/360)*180
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin,end))
		var limit := FieldTracker3D.inside_fence(end)
		if hit.is_empty() or limit.length() >= (hit.position as Vector3).length() or limit.distance_to(hit.position)>6:
			errors += 1
			if errors < 4:
				print("boundary ", i, " ",limit," ",hit.get("position"))
	print("720 stadium rays: ",errors," mismatches")
	assert(errors == 0)
