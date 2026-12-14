class_name BatterIntroCard
extends PanelContainer
## 새 타자가 들어설 때 얼굴과 이번 시즌 기록을 잠깐 보여준다. 누르는 것을 막지 않는다.

const SHOW_SEC: float = 2.2
const SLOT: PackedScene = preload("res://scenes/visual_slots/character_visual_slot.tscn")

var _face: CharacterVisualSlot = null
var _view: SubViewport = null
var _name: Label = null
var _values: Array[Label] = []
var _left: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UiThemeHelper.panel_box(Color("0b1a2ef0"), Color("ffcf64")))
	hide()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	var frame := SubViewportContainer.new()
	row.add_child(frame)
	_view = SubViewport.new()
	_view.size = Vector2i(138, 138)
	_view.own_world_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	frame.add_child(_view)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("24486b")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.7
	_view.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30.0, 30.0, 0.0)
	_view.add_child(sun)
	_face = SLOT.instantiate() as CharacterVisualSlot
	_view.add_child(_face)
	var cam := Camera3D.new()
	cam.fov = 34.0
	_view.add_child(cam)
	cam.look_at_from_position(Vector3(0.5, 1.25, 2.6), Vector3(0.0, 1.22, 0.0))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)
	_name = _label(26, UiThemeHelper.COL_GOLD)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(_name)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 0)
	col.add_child(grid)
	for title: String in ["타율", "안타", "홈런", "타점", "출루율", "장타율", "OPS", "도루"]:
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		cell.custom_minimum_size.x = 74.0
		grid.add_child(cell)
		var head: Label = _label(20, Color("9fb6cf"))
		head.text = title
		cell.add_child(head)
		_values.append(_label(24, Color.WHITE))
		cell.add_child(_values.back())


func _label(px: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", px)
	lbl.add_theme_color_override("font_color", col)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return lbl


static func stat_texts(line: BattingLine) -> Array[String]:
	var out: Array[String] = []
	for v: Variant in [line.avg(), line.h, line.hr, line.rbi, line.obp(), line.slg(), line.ops(), line.sb]:
		out.append("%.3f" % v if v is float else str(v))
	return out


func show_batter(p: PlayerData, order: int, line: BattingLine, look: CharacterVisualSlot) -> void:
	_name.text = "%d번  %s" % [order, p.display_name]
	var texts: Array[String] = stat_texts(line)
	for i: int in range(texts.size()):
		_values[i].text = texts[i]
	_face.configure(CharacterVisualSlot.CharacterRole.BATTER, look.jersey_primary_color, look.jersey_accent_color, false, look.jersey_number)
	_face.play_portrait()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	reset_size.call_deferred()
	_left = SHOW_SEC
	modulate.a = 1.0
	show()


func close() -> void:
	_left = minf(_left, 0.15)


func _process(delta: float) -> void:
	if not visible:
		return
	_left -= delta
	modulate.a = clampf(_left / 0.15, 0.0, 1.0)
	if _left <= 0.0:
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		hide()
