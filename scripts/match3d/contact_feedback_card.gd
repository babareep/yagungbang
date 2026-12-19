class_name ContactFeedbackCard
extends PanelContainer
## 레퍼런스 이미지 2 좌하단 스타일: 타격 접점 & 투구 코스 & 타이밍 피드백 오버레이 카드.

class FeedbackCanvas:
	extends Control
	var ball_norm: Vector2 = Vector2.ZERO
	var pci_norm: Vector2 = Vector2.ZERO
	var timing_norm: float = 0.0 # -1(빠름) ~ 0(완벽) ~ +1(늦음)
	var is_strike: bool = true
	var timing_label: String = "GOOD"
	var contact_radius: float = 0.0
	var show_bat: bool = true
	var impact := Vector2.INF

	func _ready() -> void:
		custom_minimum_size = Vector2(236.0, 114.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var font: Font = get_theme_default_font()
		# 좌측: 미니 스트라이크 존 + 배트 접점 + 착탄 점
		var zr: Rect2 = Rect2(Vector2(24.0, 10.0), Vector2(68.0, 76.0))
		draw_rect(zr, Color(0.75, 0.82, 0.90, 0.14), true)
		var c_len: float = 10.0
		var bc: Color = Color(0.95, 0.97, 1.0, 0.85)
		# 네 모서리 L자 브래킷
		draw_line(zr.position, zr.position + Vector2(c_len, 0.0), bc, 1.6)
		draw_line(zr.position, zr.position + Vector2(0.0, c_len), bc, 1.6)
		draw_line(Vector2(zr.end.x, zr.position.y), Vector2(zr.end.x - c_len, zr.position.y), bc, 1.6)
		draw_line(Vector2(zr.end.x, zr.position.y), Vector2(zr.end.x, zr.position.y + c_len), bc, 1.6)
		draw_line(Vector2(zr.position.x, zr.end.y), Vector2(zr.position.x + c_len, zr.end.y), bc, 1.6)
		draw_line(Vector2(zr.position.x, zr.end.y), Vector2(zr.position.x, zr.end.y - c_len), bc, 1.6)
		draw_line(zr.end, zr.end - Vector2(c_len, 0.0), bc, 1.6)
		draw_line(zr.end, zr.end - Vector2(0.0, c_len), bc, 1.6)

		var zc: Vector2 = zr.get_center()
		var ball_px: Vector2 = Vector2(
			zc.x + clampf(ball_norm.x, -1.35, 1.35) * (zr.size.x * 0.5),
			zc.y - clampf(ball_norm.y, -1.35, 1.35) * (zr.size.y * 0.5)
		)
		if show_bat:
			var pci_px: Vector2 = Vector2(
				zc.x + clampf(pci_norm.x, -1.3, 1.3) * (zr.size.x * 0.5),
				zc.y - clampf(pci_norm.y, -1.3, 1.3) * (zr.size.y * 0.5)
			)
			draw_set_transform(pci_px, 0, Vector2(1, zr.size.y / zr.size.x))
			draw_arc(Vector2.ZERO, contact_radius * zr.size.x * 0.5, 0, TAU, 32, Color.GOLD, 2.0, true)
			draw_set_transform(Vector2.ZERO)
			draw_circle(pci_px, 3, Color.GOLD)
		var b_col: Color = Color(0.28, 0.96, 0.46, 0.98) if is_strike else Color(0.36, 0.76, 1.0, 0.98)
		draw_circle(ball_px, 6.5, b_col)
		draw_arc(ball_px, 6.8, 0.0, TAU, 16, Color.WHITE, 1.2, true)

		if font != null:
			draw_string(font, Vector2(18.0, 106.0), "존 안" if is_strike else "존 밖", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 17, Color(0.42, 0.96, 0.56, 1.0) if is_strike else Color(0.55, 0.82, 1.0, 1.0))

		if not show_bat:
			return
		if impact.is_finite():
			var wood := Color("edc995")
			draw_line(Vector2(119,17),Vector2(170,17),wood,6,true)
			draw_line(Vector2(119,11),Vector2(119,23),wood,5,true)
			draw_line(Vector2(156,17),Vector2(222,17),wood,16,true)
			draw_circle(Vector2(222,17),8,wood)
			draw_rect(Rect2(171,9,23,16),Color("53ba91"))
			var hit := Vector2(182+clampf(impact.x,-1,1)*42,17-clampf(impact.y,-1,1)*8)
			draw_circle(hit,7,Color("c33738"))
			draw_circle(hit,4,Color.WHITE)
		# 우측: 타이밍 바 (빠름 <-> 늦음)
		var bar_x: float = 122.0
		var bar_w: float = 104.0
		var bar_y: float = 48.0
		draw_line(Vector2(bar_x, bar_y), Vector2(bar_x + bar_w, bar_y), Color(1.0, 1.0, 1.0, 0.35), 2.5)
		draw_line(Vector2(bar_x + bar_w * 0.5, bar_y - 10.0), Vector2(bar_x + bar_w * 0.5, bar_y + 10.0), Color(1.0, 1.0, 1.0, 0.75), 1.5)
		var marker_x: float = bar_x + bar_w * clampf(0.5 + timing_norm * 0.48, 0.04, 0.96)
		draw_rect(Rect2(Vector2(marker_x - 3.5, bar_y - 9.0), Vector2(7.0, 18.0)), Color(0.32, 0.96, 0.54, 0.98), true)
		if font != null:
			draw_string(font, Vector2(bar_x - 4.0, bar_y + 22.0), "빠름", HORIZONTAL_ALIGNMENT_LEFT, 36.0, 16, Color(0.76, 0.82, 0.90, 0.85))
			draw_string(font, Vector2(bar_x + bar_w - 34.0, bar_y + 22.0), "늦음", HORIZONTAL_ALIGNMENT_RIGHT, 36.0, 16, Color(0.76, 0.82, 0.90, 0.85))
			draw_string(font, Vector2(bar_x, 106.0), timing_label, HORIZONTAL_ALIGNMENT_CENTER, bar_w, 17, Color.GOLD)


var _pitch_lbl: Label = null
var _contact_lbl: Label = null
var _canvas: FeedbackCanvas = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color(0.07, 0.10, 0.14, 0.82), Color(1.0, 1.0, 1.0, 0.22), 10, 10, 8))
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	add_child(v)

	_pitch_lbl = Label.new()
	_pitch_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pitch_lbl.add_theme_font_size_override("font_size", 18)
	_pitch_lbl.add_theme_color_override("font_color", Color.WHITE)
	_pitch_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_pitch_lbl)

	_contact_lbl = Label.new()
	_contact_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_contact_lbl.add_theme_font_size_override("font_size", 18)
	_contact_lbl.add_theme_color_override("font_color", Color(0.48, 0.96, 0.60, 1.0))
	_contact_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_contact_lbl)

	_canvas = FeedbackCanvas.new()
	v.add_child(_canvas)
	visible = false


func show_feedback(pitch_name: String, speed_kmh: float, ball_norm: Vector2, is_strike: bool, pci_norm: Vector2, timing_err_sec: float, batted_info: Dictionary) -> void:
	_pitch_lbl.text = "%s · %.1f km/h" % [pitch_name, speed_kmh]
	if batted_info.has("swing_label"):
		_pitch_lbl.text = "%s  ·  %s" % [batted_info.swing_label, pitch_name]
	_canvas.impact = batted_info.get("bat_point",Vector2.INF) if batted_info.get("barrel","")!="" else Vector2.INF
	_canvas.ball_norm = ball_norm
	_canvas.is_strike = is_strike
	_canvas.pci_norm = pci_norm
	_canvas.timing_norm = clampf(timing_err_sec / 0.18, -1.0, 1.0)
	_canvas.contact_radius = float(batted_info.get("contact_radius", 0.5))
	_canvas.show_bat = not batted_info.is_empty()

	if batted_info.is_empty():
		_contact_lbl.text = "지켜봄 · %s" % ("스트라이크" if is_strike else "볼")
		_canvas.timing_label = "지켜봄"
	else:
		var q: String = String(batted_info.get("hit_quality", "SOLID"))
		var q_kr: String = "완벽 컨택" if q == "PERFECT" else ("잘 맞음" if q == "BARREL" or q == "SOLID" else ("번트" if q == "BUNT" else "빗맞음"))
		if q == "WHIFF":
			_contact_lbl.text = "헛스윙 · " + ("타이밍 놓침" if batted_info.get("missed_timing", false) else "범위 밖")
		elif q == "FOUL":
			_contact_lbl.text = "파울"
		else:
			var kind: String = String(batted_info.get("batted_type", "")) # 접촉점에 따른 타구 유형
			_contact_lbl.text = "%s · %.0f km/h" % [kind if kind != "" and q != "BUNT" else q_kr, float(batted_info.get("exit_velocity_kmh", 0.0))]
			if q != "BUNT":
				var dy := pci_norm.y-ball_norm.y
				var spot := "공 위" if dy>0.10 else ("공 아래" if dy< -0.10 else "중앙")
				_pitch_lbl.text = "%s · %s" % [batted_info.get("swing_label",pitch_name),spot]
				if batted_info.get("barrel","")!="":
					_pitch_lbl.text = str(batted_info.get("swing_label",pitch_name))+" · "+str(batted_info.barrel)+" · "+spot
		var abs_t: float = absf(timing_err_sec)
		_canvas.timing_label = ("정확" if abs_t<0.035 else ("빠름" if timing_err_sec<0 else "늦음"))+" %dms"%roundi(abs_t*1000)

	_canvas.queue_redraw()
	visible = true
