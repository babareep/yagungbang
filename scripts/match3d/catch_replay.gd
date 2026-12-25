extends RefCounted
# Sample only the final approach, then play it back in an isolated camera.
var frames: Array = []
var source: FieldPlayer
var panel: Button

# 다시보기에 나오는 두 선수. 만드는 데 오래 걸려서 한 번 만들어 계속 쓴다
var _hitter: CharacterVisualSlot
var _actor: FieldPlayer

func warm(parent: Node) -> void:
	_hitter = (load("res://scenes/visual_slots/character_visual_slot.tscn") as PackedScene).instantiate()
	_hitter.role = CharacterVisualSlot.CharacterRole.BATTER
	_actor = FieldPlayer.create(CharacterVisualSlot.CharacterRole.PITCHER, Color.WHITE, Color.WHITE, 1)
	for slot: CharacterVisualSlot in [_hitter, _actor]:
		parent.add_child(slot)
		parent.remove_child(slot)


func _bench() -> void:
	for slot: CharacterVisualSlot in [_hitter, _actor]:
		if is_instance_valid(slot) and slot.get_parent() != null:
			slot.get_parent().remove_child(slot)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for slot: Variant in [_hitter, _actor]:
			if is_instance_valid(slot):
				slot.free()


func reset() -> void:
	frames.clear()
	source = null
	_bench()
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

func uniform() -> Dictionary:
	if not is_instance_valid(source): return {}
	return {"role":source.role,"main":source.jersey_primary_color,"accent":source.jersey_accent_color,"number":source.jersey_number,"left":source.is_left_handed}


func play(root: Control, wall := false, kit := {}) -> void:
	if kit.is_empty(): kit = uniform()
	if frames.size()<4 or kit.is_empty(): return
	var view := _create(root,"홈런 강탈     × 닫기" if wall else "호수비 다시보기     × 닫기")
	if _actor == null: warm(view)
	_bench()
	var actor := _actor
	view.add_child(actor)
	actor.configure(kit.role,kit.main,kit.accent,kit.left,kit.number)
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
	var height := Ballparks.height_at(rad_to_deg(atan2(normal.x,-normal.z)))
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

## 다시보기 첫머리에 타자가 휘두르고 배트를 놓고 뛰어나가는 모습. offset은 이 화면의 원점이 옮겨 간 만큼이다.
func _batter(view: SubViewport, kit: Dictionary, offset: Vector3) -> CharacterVisualSlot:
	if kit.is_empty(): return null
	if _hitter == null: warm(view)
	_bench()
	var slot := _hitter
	view.add_child(slot)
	slot.configure(CharacterVisualSlot.CharacterRole.BATTER, kit.main, kit.accent, kit.left, kit.number, PlayerData.PitchingForm.THREE_QUARTER, kit.form)
	slot.position = (kit.pos as Vector3) - offset
	slot.rotation = kit.rot
	slot.fit_body(kit.who)
	var dirt := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(14, 14)
	dirt.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("9b7653")
	dirt.material_override = mat
	view.add_child(dirt)
	dirt.position = -offset + Vector3.UP * 0.01
	slot.play_bat_swing("POWER")
	slot.get_tree().create_timer(0.35).timeout.connect(func() -> void:
		if is_instance_valid(slot) and slot.is_inside_tree(): slot.play_run_out())
	return slot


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
	var hitter := _batter(view, play_data.get("batter", {}), origin)
	if hitter != null:
		# 0.9초 동안 타자를 비춘 뒤 담장으로 넘어간다
		var opening := func(clock: float) -> void:
			ball.position = _at(points,times,clock)-origin
			ball.scale = Vector3.ONE * 0.12
			var aim := hitter.position + Vector3.UP * 1.0
			cam.position = aim + Vector3(2.4, 0.3, 2.0)
			cam.look_at(aim)
		run.tween_method(opening, 0.0, 0.9, 0.9)
	var frame := func(clock: float) -> void:
		ball.position = _at(points,times,clock)-origin
		ball.scale = Vector3.ONE * 0.48
		var aim := ball.position.lerp(Vector3.UP*Ballparks.height_at(rad_to_deg(atan2(normal.x,-normal.z))),0.32)
		cam.position = aim+side*9-normal*6+Vector3.UP*3
		cam.look_at(aim)
	run.tween_method(frame,maxf(0,crossing-0.52),minf(times.back(),crossing+0.18),1.5)
	run.tween_callback(reset).set_delay(0.35)


func drive(root: Control, data: Dictionary) -> void:
	var points: Array = data.trajectory_points
	var times: Array = data.trajectory_times
	if points.size()<2 or times.size()!=points.size(): return
	reset()
	var view := _create(root,"타구 궤적    × 닫기")
	var park := view.get_child(0) as MeshInstance3D
	park.scale = Vector3(4,1,4)
	var line := ImmediateMesh.new()
	var path := MeshInstance3D.new()
	path.mesh = line
	view.add_child(path)
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = Color.GOLD
	var ball := MeshInstance3D.new()
	ball.mesh = SphereMesh.new()
	ball.scale = Vector3.ONE*0.85
	view.add_child(ball)
	var cam := Camera3D.new()
	view.add_child(cam)
	var hitter := _batter(view, data.get("batter", {}), Vector3.ZERO)
	var start := 0.0
	var tween := panel.create_tween()
	if hitter != null:
		start = minf(0.7, float(times.back()))
		var opening := func(clock: float) -> void:
			ball.position = _at(points,times,clock)
			ball.scale = Vector3.ONE * 0.12 # 타자 곁에서는 실제 크기에 가깝게
			var aim := hitter.position + Vector3.UP * 1.0
			cam.position = aim + Vector3(2.4, 0.3, 2.0)
			cam.look_at(aim)
		tween.tween_method(opening, 0.0, start, 0.8)
	var frame := func(clock: float) -> void:
		ball.position = _at(points,times,clock)
		ball.scale = Vector3.ONE * 0.85
		var aim := ball.position
		cam.position = aim+Vector3(8,9,12)
		cam.look_at(aim)
		line.clear_surfaces()
		line.surface_begin(Mesh.PRIMITIVE_LINE_STRIP,ink)
		for i in 19: line.surface_add_vertex(_at(points,times,maxf(0,clock-0.45+i*0.025)))
		line.surface_end()
	tween.tween_method(frame,start,float(times.back()),2.1)
	tween.tween_callback(reset).set_delay(0.4)
