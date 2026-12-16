extends Node
@onready var size := get_window().size
var out := ProjectSettings.globalize_path("res://../athlete-review/")

func snap(key: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	print(key," ",img.get_size())
	img.save_png(out+key+str(size.x)+".png")

func _ready() -> void:
	if not ProjectSettings.get_setting("application/config/name").ends_with("AthleteLab"):
		get_tree().quit(1)
		return
	seed(7101)
	GameSession.career_mgr = null
	var dash := preload("res://scenes/ui/career_dashboard_scene.tscn").instantiate()
	add_child(dash)
	await get_tree().process_frame
	dash._show_create_step(1)
	await snap("create")
	dash._on_create_and_draft()
	if dash._mgr.state.draft_round == 0:
		dash._mgr.state.draft_round = 3
		dash._mgr.state.draft_team_id = dash._mgr.state.league.teams[0].team_id
	dash._mgr.accept_draft_offer()
	dash._refresh_view()
	dash._show_pro_page(CareerDashboardController.PAGE_HOME)
	await snap("home")
	dash._portrait._pivot.rotation.y = PI
	dash._portrait._view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await snap("back")
	GameSession.career_mgr = dash._mgr
	dash.queue_free()
	await get_tree().process_frame
	var training := preload("res://scenes/ui/training_scene.tscn").instantiate()
	add_child(training)
	await get_tree().process_frame
	training.show_pitches()
	var lessons := PitchLessons.available_pitches(GameSession.career_mgr.state)
	if not lessons.is_empty():
		training.show_mentors(lessons[0])
		await snap("lesson")
	training._show_teammates()
	await snap("picker")
	training._start_bullpen(training._candidates[0])
	var mc: Match3DController = training._bullpen
	await snap("pitch")
	mc._enter_windup()
	await get_tree().create_timer(.45).timeout
	await snap("kick")
	mc.set_process(false)
	mc.field_tracker.hide_ball()
	mc.camera_rig.set_camera_mode(MatchCameraRig.CameraMode.BATTER_VIEW,0)
	mc.is_user_batting = true
	mc.hud.set_batting_mode(true)
	mc.batter_slot.play_idle()
	mc.hud.update_matchup(mc.current_pitcher,mc.current_batter)
	mc.pitcher_slot.play_idle()
	mc.catcher_slot.hide()
	if mc.umpire_slot: mc.umpire_slot.hide()
	mc._fit_batting_zone()
	await snap("batter")
	for left: bool in [true,false]:
		var rival: PlayerData = mc.current_batter.duplicate()
		rival.bats = PlayerData.Handedness.LEFT if left else PlayerData.Handedness.RIGHT
		rival.height_cm = 201
		mc.current_batter = rival
		mc._apply_active_matchup_visuals(Color("294575"),Color.GOLD,Color("254078"),Color.WHITE)
		mc.hud.update_matchup(mc.current_pitcher,rival)
		await snap("left" if left else "right")
	mc._show_wide_field()
	mc.pitcher_slot.hide()
	mc.batter_slot.play_bat_swing("CONTACT",mc.batter_slot.to_global(Vector3(0.05,.95,1.17)))
	mc.batter_slot.play_run_out()
	mc.batter_slot.hide()
	await snap("wide")
	mc.field_tracker.show_live_runner(0,0.15,mc.current_batter.display_name,mc.current_batter)
	mc.field_tracker.act("SS","throw",mc.field_tracker._get_base_world_pos(1),0.54)
	mc.field_tracker.act("1B","receive",mc.field_tracker._get_base_world_pos(2))
	await snap("relay")
	for i in 24:
		await get_tree().process_frame
	var start := Time.get_ticks_usec()
	for i in 120:
		mc.field_tracker.show_live_runner(0,0.15+i*0.0063,"")
		await get_tree().process_frame
	mc.field_tracker.clear_live_runners()
	var elapsed := Time.get_ticks_usec()-start
	print("Wide PC 120 frames ",elapsed," us. fps=",120000000.0/elapsed," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," tris=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	mc.hud.set_controls_for_tracking(true)
	mc.field_tracker.set_tracking_visible(false)
	mc._start_ceremony(mc.current_batter)
	await get_tree().create_timer(.33).timeout
	await snap("run")
	mc._ceremony._time = HomeRunCeremony.TROT_SEC + HomeRunCeremony.HOME_SEC + .1
	await snap("hr")
	mc._ceremony.finish()
	var record := {"away_runs":3,"away_hits":8,"away_errors":1,"home_runs":1,"home_hits":5,"home_errors":0,"away_line":[0,2,0,1,0,0,0,0,0],"home_line":[0,0,0,0,0,1,0,0,0]}
	var box := mc.hud.build_box_score(record,"원정","홈")
	mc._show_career_result("원정  3  :  1  홈","경기 종료",[["상세 기록",func(): pass],["확인",func(): pass]], box,mc.current_pitcher,mc.bullpen_team)
	await snap("score")
	training.queue_free()
	await get_tree().process_frame
	training = preload("res://scenes/ui/training_scene.tscn").instantiate()
	add_child(training)
	await get_tree().process_frame
	training.show_stats("GYM")
	var pair: Array = CareerManager.get_training_stats(true,"GYM")[0]
	training.start_training(pair[1],pair[0])
	training.set_process(false)
	training._set_lift(0.0)
	await snap("gym")
	training._set_lift(1.0)
	await snap("lift")
	get_tree().quit()
