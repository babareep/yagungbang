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
	const TITLES := ["Overhand","Three-quarter","Sidearm","Submarine","Power swing","Infield","Outfield","Diving catch","Maple bat"]
	var leather := FieldTracker3D._seam_texture()
	var frame := 0
	for cut in range(-2,TITLES.size()):
		var real_time := cut < 0
		var shot := cut+2 if real_time else cut
		for child in stage.get_children():
			child.free()
		title.text = TITLES[shot]
		count.text = "0%d   /   09" % (shot+1)
		note.text = ["DELIVERY    /    SLOW MOTION","DELIVERY    /    SLOW MOTION","DELIVERY    /    SLOW MOTION","DELIVERY    /    SLOW MOTION","BATTING    /    SLOW MOTION","GROUND BALL    /    QUICK TRANSFER","FLY BALL    /    LONG THROW","EXTENSION    /    LANDING","850 mm    /    CUPPED END"][shot]
		if real_time:
			count.text = "LIVE"
			note.text = "PITCHING    /    1x"
		var field := shot in [5,6,7]
		var p: CharacterVisualSlot = FieldPlayer.new() if field else CharacterVisualSlot.new()
		p.configure(1 if shot in [4,8] else 0,Color("193969"),Color("efac40"),false,32,mini(shot,3))
		stage.add_child(p)
		p.set_process(false)
		var fp := p as FieldPlayer
		prop(Vector3(0,-.06,0),Vector3(80,.12,80),Color("223952"))
		var ball := prop(Vector3.ZERO,Vector3.ONE*.075,Color.WHITE,true)
		ball.material_override.albedo_texture = leather
		var target := Vector3(.14,.96,1.02)
		var release := Vector3.ZERO
		var dt := 1.0/60
		if shot<4:
			prop(Vector3.ZERO,Vector3(.61,.008,.15),ink)
			p._apply_pose(p._pitching_set())
			p.play_pitch_windup(p.get_recommended_windup_sec())
		elif shot==4:
			prop(Vector3(0,0,.91),Vector3(.43,.008,.43),ink)
			for z in [-.47,.47]:
				prop(Vector3(0,0,z),Vector3(1.85,.006,.022),ink)
			for x in [-.92,.92]:
				prop(Vector3(x,0,0),Vector3(.022,.006,.94),ink)
			p._apply_pose(p._batting_stance())
			p.play_bat_load(.39,.60)
			dt = .01
		elif field:
			fp.outfield = shot!=5
			fp._apply_pose(fp._ready_pose())
			dt = .012 if shot==5 else .017
			fp.field_ball(["scoop","catch","dive"][shot-5],[.11,1.99,.36][shot-5],[.19,.90,.4][shot-5])
		else:
			p.hide()
			ball.hide()
			var bat := MeshInstance3D.new()
			bat.mesh = p._wood_bat()
			stage.add_child(bat)
			bat.position = Vector3(-.25,.92,0)
			bat.rotation.z = -1.26
		if shot<=4:
			p._active_tween.pause()
		var length := 60 if real_time else 120
		var release_frame := 31 if real_time else 72
		if real_time:
			dt = 1.0/30.0
		for i in length:
			var t := float(i)/(length-1)
			var focus := Vector3(0,1,0)
			var angle := -1.30 + .42*t
			view.size = 2.65
			if shot<4:
				focus.z = .51 + .47*t
				if shot==1:
					angle = -.70+.45*t
				if shot==2:
					angle = .34-.41*t
				if shot==3:
					focus.z += .20
					angle = -.89+.56*t
				if real_time:
					angle = -1.52+.27*t if shot==0 else -.27-.28*t
				if i<release_frame:
					if not real_time or i>=4:
						p._active_tween.custom_step(p.get_recommended_windup_sec()/(27.0 if real_time else 72.0))
				elif i==release_frame:
					p.play_pitch_release()
					p._active_tween.pause()
				elif p._active_tween.is_valid():
					p._active_tween.custom_step(dt)
				if i<=release_frame:
					release = p.get_release_world_position()
				ball.position = release + Vector3(0,-.022,.53)*maxi(0,i-release_frame)*(2 if real_time else 1)
			elif shot==4:
				angle = .97-.59*t
				view.size = 2.9
				focus = Vector3(0,1.12,.21)
				if i==60:
					p.play_bat_swing("POWER",target)
					p._active_tween.pause()
					target = p.get_bat_contact_world_position()
				elif p._active_tween.is_valid():
					p._active_tween.custom_step(dt)
				ball.position = target + (Vector3(.32,.01,0)*(60-i) if i<60 else Vector3(.38,.135,.05)*(i-60))
			elif field:
				angle = -.41-.44*t
				if shot==6:
					focus.y = 1.14
				var contact: int = [15,52,23][shot-5]
				var transfer: int = [28,65,999][shot-5]
				var fire: int = [58,101,999][shot-5]
				if i==transfer:
					fp.act("throw",Vector3.BACK,(fire-transfer)*dt)
				fp._process(dt)
				if shot==7:
					angle = -1.39
					focus.z = .14 + smoothstep(.39,.77,t)
					view.size = 2.78
				if i<contact:
					var frames := float(contact-i)
					ball.position = Vector3(.13,[.11,1.99,.36][shot-5]+frames*(.146 if shot==6 else 0.0),frames*.19+(.55 if shot==7 else 0))
				elif i<transfer:
					ball.position = fp.hand_position(true)
				elif i<fire:
					release = fp.hand_position(false)
					ball.position = fp.hand_position(true).lerp(release,smoothstep(0,7,i-transfer))
				else:
					ball.position = release+Vector3.BACK*.45*(i-fire)
			else:
				angle = .03 + .84*t
				focus = Vector3(0,1,0)
				view.size = .74

			ball.rotation.x = t*51
			if shot < 5:
				var drive := smoothstep(.32,.71,t)
				view.size -= .16*drive
				focus.y -= .085*drive
			view.position = focus+Vector3(6*sin(angle),1.15,6*cos(angle))
			view.look_at(focus)
			progress.size = Vector2(1280*t,5)
			frame += 1
			if sample and i not in [0,15,24,30,43,53,59,63,67,72,78,86,98,104,114]:
				continue
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out+"motion%04d.png" % (frame-1))
	get_tree().quit()
