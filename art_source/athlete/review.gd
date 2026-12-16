extends Node
@onready var root := get_tree().root

# Copy this file to the root of a disposable Godot checkout and run --script res://review.gd.
var stage := Node3D.new()
var view := Camera3D.new()
var slots: Array[CharacterVisualSlot] = []
var out_dir := ProjectSettings.globalize_path("res://../athlete-review/")

func _ready() -> void:
	call_deferred("showcase")

func capture(file: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out_dir + file + ".png")

func showcase() -> void:
	var args := OS.get_cmdline_user_args()
	var label := args[0] if not args.is_empty() else "after"
	AthleteRig.enabled = label != "before"
	root.add_child(stage)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("15263d")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("dae4ff")
	world.environment.ambient_light_energy = 0.65
	stage.add_child(world)
	for a: Vector3 in [Vector3(-39,30,0),Vector3(-25,-140,0)]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = a
		sun.light_energy = 1.1 if a.y>0 else 0.6
		stage.add_child(sun)
	stage.add_child(view)
	view.projection = Camera3D.PROJECTION_ORTHOGONAL
	view.size = 2.55
	view.position = Vector3(0,1.06,5)
	for i in 4:
		var p := CharacterVisualSlot.new()
		p.configure([0,0,1,2][i],Color("1a375a"),Color("cc9d49"),false,32)
		stage.add_child(p)
		p.position.x = (i - 1.5)*1.1
		p.set_process(false)
		slots.append(p)
	slots[0].play_portrait()
	slots[1].rotation.y = 2.75
	slots[2].rotation.y = -0.6
	await capture(label)
	if not AthleteRig.enabled:
		get_tree().quit()
		return
	for actor in slots:
		actor.free()
	await actions()
	await sequence()
	await pockets()
	get_tree().quit()

func actions() -> void:
	view.size = 8.58
	view.position.y = 1.24
	for group in 3:
		var actors: Array[Node] = []
		for i in 12:
			var row := i / 4
			var col := i % 4
			var p := FieldPlayer.new() if group == 1 else CharacterVisualSlot.new()
			var role := 0
			if group == 0:
				role = 1 if row > 0 else 0
			elif group == 1:
				role = 1 if row == 2 and col < 3 else 0
			elif row == 2:
				role = 2
			p.configure(role,Color("1a375a"),Color("cc9d49"),false,32)
			stage.add_child(p)
			p.set_process(false)
			actors.append(p)
			p.position = Vector3((col-1.5)*3.11,(1-row)*2.81,0)
			if group == 0:
				if row == 0:
					if col == 3:
						p.pitching_form = PlayerData.PitchingForm.UNDERHAND
					p._apply_pose(p._pitching_motion()[mini(2,col)])
					p.rotation.y = -0.18
				else:
					p.rotation.y = -0.06 if row==1 else 1.15
					if col == 0:
						p._apply_pose(p._batting_load())
					else:
						p.play_bat_swing("BUNT" if col==3 else "POWER",p.to_global(Vector3(.16,.92,1.16)))
						if col == 2:
							p._active_tween.custom_step(.297)
							p._active_tween.pause()
			elif group == 1:
				var a: FieldPlayer = p
				p.rotation.y = 1.31
				if row == 1:
					a.begin_wall({"glove":p.global_position + Vector3(.48,3.04,0.0)})
				else:
					a.act(["dive","scoop","slide"][row] if col != 3 else ["scoop","jump","tag"][row])
				a._process([[.06,.4,1.76,.07],[.12,.5,.91,.3],[.04,.85,1.56,.24]][row][col])
			else:
				if row < 2:
					var info := PlayerData.create_sample_pitcher("김태양")
					info.weight_kg = [63,85,91,108][col]
					info.height_cm = [183,183,183,183,168,177,191,203][i]
					info.power = 99 if col==2 else 60
					info.speed = 40 if col==2 else 60
					p.fit_body(info)
					p.play_portrait()
					p.rotation.y = 0 if row == 0 else PI - 0.22
				else:
					p.rotation.y = .9*col
		await capture(["hit","field","body"][group])
		for a in actors:
			a.free()

func sequence() -> void:
	var pages := [
		["overhand","side","under"],
		["power","bunt","contact"],
		["high","low","block"],
		["dive","wall","slide"],
		["throw","tag","backhand"],
		["steal","head_slide","rundown"],
		["miss","dive_miss","scoop"]
	]
	view.size = 10.26
	view.position.y = 1.26
	for page in pages:
		var group: Array[Node] = []
		for row in 3:
			var action: String = page[row]
			for col in 5:
				var role := 1 if action in ["power","bunt","contact","slide","rundown","head_slide","steal"] else 0
				if action in ["high","low","block"]:
					role = 2
				var p := CharacterVisualSlot.new() if pages.find(page)<3 else FieldPlayer.new()
				var side := action == "side" or action == "contact"
				p.configure(role,Color("274b77"),Color("ffc945"),side,32)
				stage.add_child(p)
				group.append(p)
				p.position = Vector3((col-2)*3.6,(1-row)*3.42,0)
				p.set_process(false)
				p.rotation.y = 1.05
				match pages.find(page):
					0:
						p.pitching_form = [0,2,3][row]
						p.rotation.y = -0.48
						var frames := p._pitching_motion()
						var pose := p._standing_pose() if col==0 else frames[col-1]
						p._apply_pose(p._mirror_pose(pose) if side else pose)
					1:
						p.rotation.y = -0.83 if not side else 0.83
						if col == 1:
							p._apply_pose(p._bunt_pose() if row==1 else p._batting_load())
						elif col >= 2:
							p.play_bat_swing(action.to_upper(),p.to_global(Vector3(.12,.88,1.22)))
							if p._active_tween != null and p._active_tween.is_valid():
								p._active_tween.custom_step([0,0,0,0.115,0.312][col])
								p._active_tween.pause()
					2:
						p.rotation.y = 0.33
						var aim: Vector3 = [Vector3(.24,1.44,.61),Vector3(-.27,.56,.61),Vector3(.12,.14,.61)][row]
						p.receive_pitch(p.to_global(aim),[.0,.52,.74,1,.0][col])
					_:
						var a: FieldPlayer = p
						var time: float
						if action in ["wall","miss"]:
							a.begin_wall({"glove":p.global_position + Vector3(.48,3.04,0.0),"result":"SUCCESS" if action=="wall" else "MISS"})
							time = [0.01,.185,.50,.92,1.26][col]
						else:
							a.act(action)
							time = ([.01,.5,.69,.87,.997][col] * 1.12 if action=="throw" else [.005,.14,.49,.78,.995][col]*FieldPlayer.ACT_SEC[action])
							if action in ["dive","dive_miss"]:
								time = [.0,.19,.4,1.12,1.89][col]
						a._process(time)
				var label := Label3D.new()
				label.text = action.to_upper() if col==0 else str(col+1)
				label.pixel_size = 0.0044
				label.modulate = Color("83d4f9")
				label.position = p.position + Vector3.DOWN*0.19
				stage.add_child(label)
				group.append(label)
		await capture("motion-"+page[0])
		for n in group:
			n.free()

func pockets() -> void:
	var times := {"scoop":0.18,"catch":0.90,"jump":0.30,"dive":0.4}
	var heights := [[0.06,0.4,1.1],[1.23,1.8,2.4],[1.3,2.2,2.77],[0.06,0.45,1.17]]
	view.size = 9.72
	view.position.y = 1.37
	for row in 3:
		for col in 4:
			var p := FieldPlayer.create(CharacterVisualSlot.CharacterRole.PITCHER, Color("21416b"),Color.GOLD,32)
			p.is_left_handed = row==1
			stage.add_child(p)
			p.set_process(false)
			p.rotation.y = .96
			p.position = Vector3((col-1.5)*3.9+.63,(1-row)*3.24,0)
			var height: float = heights[col][row]
			var kind: String = times.keys()[col]
			p.field_ball(kind,height,times[kind])
			p._process(times[kind])
			var ball := MeshInstance3D.new()
			var mesh := SphereMesh.new()
			mesh.radius = .065
			mesh.height = .13
			ball.mesh = mesh
			stage.add_child(ball)
			ball.position = p.position + Vector3.UP*height + Vector3.BACK*.075
			var ground := MeshInstance3D.new()
			var base := BoxMesh.new()
			base.size = Vector3(3.65,.014,.03)
			ground.mesh = base
			stage.add_child(ground)
			ground.position = p.position - Vector3(.4,.01,0)
	await capture("pockets")
