extends Node
# Offline motion regression. Run in the same isolated scene as motion_check.gd.
# Distances use skeletal proxies, not a triangle/triangle mesh test.
var worst := INF
var sample_count := 0
var at := ""

func _ready() -> void:
	call_deferred("check")

func sample_pose(p: CharacterVisualSlot, tag: String) -> void:
	var rig := p.athlete
	var inv: Basis = rig.rotations.Chest.inverse()
	var head: Vector3 = inv*(rig.joints.Head-rig.joints.Chest)
	sample_count += 1
	for s in [1,-1]:
		var k := rig._suffix(s)
		var a: Vector3 = inv*(rig.joints["UpperArm"+k]-rig.joints.Chest)
		var b: Vector3 = inv*(rig.joints["Forearm"+k]-rig.joints.Chest)
		var c: Vector3 = inv*(rig.joints["Hand"+k]-rig.joints.Chest)
		for i in range(6,21):
			var v := a.lerp(b,i*.1) if i<=10 else b.lerp(c,(i-10)*.1)
			var t := clampf(-v.y/.31,0,1)
			var offset: Vector3 = v - inv*(rig.joints.Spine1-rig.joints.Chest)*t
			var torso := ((offset/Vector3(.23,.18,.191)).length()-1)*.19
			var h := v-head
			h.y = maxf(0,absf(h.y-.078)-.068)
			var gap := minf(torso,h.length()-.171)
			if gap < worst:
				worst = gap
				at = tag + k

func check() -> void:
	var p := CharacterVisualSlot.new()
	add_child(p)
	p.set_process(false)
	for left in [false,true]:
		for f in 5:
			p.configure(0,Color.BLUE,Color.WHITE,left,32,f)
			p.play_idle()
			var dur := p.get_recommended_windup_sec()
			p.play_pitch_windup(dur)
			p._active_tween.pause()
			var prev := p.get_release_world_position()
			var speeds := Vector3.ZERO
			for i in 90:
				p._active_tween.custom_step(dur/90)
				sample_pose(p,"pitch %d %d "%[f,i])
				var now := p.get_release_world_position()
				var speed := prev.distance_to(now)*90/dur
				var phase := 0 if i<44 else (1 if i<77 else 2)
				speeds[phase] = maxf(speeds[phase],speed)
				prev = now
			print("Form ", f, " left ",left," peak hand m/s (lift, drive, release) ",speeds)
			p.play_pitch_release()
			p._active_tween.pause()
			for i in 72:
				p._active_tween.custom_step(.01)
				sample_pose(p,"follow %d %d "%[f,i])
		for f in 5:
			p.configure(1,Color.BLUE,Color.WHITE,left,32,1,f)
			p.play_idle()
			p.play_bat_load(.39,.6)
			p._active_tween.pause()
			for i in 60:
				p._active_tween.custom_step(.01)
				sample_pose(p,"load %d %d "%[f,i])
			p.play_bat_swing("POWER",Vector3(.04,.94,1.02))
			p._active_tween.pause()
			for i in 62:
				sample_pose(p,"swing %d %d "%[f,i])
				p._active_tween.custom_step(.01)
	print("Samples ",sample_count," min clearance m ",worst," at ",at)
	get_tree().quit(1 if worst < 0 else 0)
