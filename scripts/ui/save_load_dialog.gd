class_name SaveLoadDialog
extends AcceptDialog
## 다중 슬롯(5슬롯) 세이브 / 로드 / 삭제 공용 팝업 다이얼로그.

signal slot_loaded(mode: String)
signal slot_saved(slot_id: String)

var _save_mgr: SaveManager = SaveManager.new()
var _context_mode: String = "LOBBY" # "LOBBY" (로드 전용), "GM", "CAREER"
var _summaries: Array[Dictionary] = []

var _slot_list: ItemList = null
var _status_lbl: Label = null
var _save_btn: Button = null
var _load_btn: Button = null
var _del_btn: Button = null
var _saved_note: AcceptDialog = null

# 한 번 저장하거나 불러온 슬롯은 같은 게임(같은 리그·커리어)이면 기억해 두고 바로 저장한다. 모드 → [게임 instance id, 슬롯]
static var _remembered: Dictionary = {}


func _ready() -> void:
	title = "저장 슬롯"
	min_size = Vector2i(860, 540)
	get_ok_button().text = "닫기"
	add_theme_constant_override("buttons_min_width", 160)
	add_theme_constant_override("buttons_min_height", 64)
	get_ok_button().add_theme_font_size_override("font_size", 20)
	_build_ui()


func _build_ui() -> void:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	add_child(v)
	UiThemeHelper.montage(v,1,0.15)

	_status_lbl = Label.new()
	_status_lbl.text = "슬롯을 고른 뒤 아래 버튼을 누르세요."
	_status_lbl.add_theme_font_size_override("font_size", 20)
	_status_lbl.add_theme_color_override("font_color", UiThemeHelper.ICE)
	# 첫 배치 전에는 폭이 0이라 자동 줄바꿈이 글자마다 한 줄씩 창 높이를 늘린다.
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_status_lbl)

	_slot_list = ItemList.new()
	_slot_list.custom_minimum_size = Vector2(800.0, 300.0)
	_slot_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_slot_list.add_theme_font_size_override("font_size", 21)
	_slot_list.add_theme_constant_override("v_separation", 16) # 손가락으로 고르기 쉽게
	v.add_child(_slot_list)

	var btns: HBoxContainer = HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	v.add_child(btns)

	_save_btn = UiThemeHelper.make_button("여기에 저장", UiThemeHelper.COBALT, Vector2(220.0, 72.0))
	_save_btn.add_theme_font_size_override("font_size", 20)
	_save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_btn.pressed.connect(_on_save_pressed)
	btns.add_child(_save_btn)

	_load_btn = UiThemeHelper.make_button("불러오기", Color(0.18, 0.48, 0.80, 0.96), Vector2(220.0, 72.0))
	_load_btn.add_theme_font_size_override("font_size", 20)
	_load_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_load_btn.pressed.connect(_on_load_pressed)
	btns.add_child(_load_btn)

	_del_btn = UiThemeHelper.make_button("삭제", Color(0.66, 0.18, 0.20, 0.96), Vector2(140.0, 72.0))
	_del_btn.add_theme_font_size_override("font_size", 20)
	_del_btn.pressed.connect(_on_delete_pressed)
	btns.add_child(_del_btn)

	_saved_note = AcceptDialog.new()
	_saved_note.title = "저장"
	_saved_note.min_size = Vector2i(460, 180)
	_saved_note.get_label().add_theme_font_size_override("font_size", 26)
	_saved_note.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_saved_note.get_ok_button().text = "확인"
	var other: Button = _saved_note.add_button("다른 슬롯에 저장", true, "other")
	_saved_note.add_theme_constant_override("buttons_min_width", 220)
	_saved_note.add_theme_constant_override("buttons_min_height", 64)
	for b: Button in [_saved_note.get_ok_button(), other]:
		b.add_theme_font_size_override("font_size", 22)
	_saved_note.custom_action.connect(func(_a: StringName) -> void:
		_saved_note.hide()
		open_for_context(_context_mode)
	)
	add_child(_saved_note)


static func _game_of(mode: String) -> Object:
	if mode == "GM":
		return GameSession.league
	return GameSession.career_mgr.state if mode == "CAREER" and GameSession.career_mgr != null else null


static func remember_slot(mode: String, sid: String) -> void:
	var game: Object = _game_of(mode)
	if game != null and not sid.ends_with(SaveManager.PREV_SUFFIX):
		_remembered[mode] = [game.get_instance_id(), sid]


## 이 게임을 저장했던 슬롯. 없으면 빈 문자열.
static func known_slot(mode: String) -> String:
	var game: Object = _game_of(mode)
	var r: Array = _remembered.get(mode, [])
	return String(r[1]) if game != null and not r.is_empty() and int(r[0]) == game.get_instance_id() else ""


## 저장 버튼: 저장했던 슬롯이 있으면 묻지 않고 거기에 저장하고, 없으면 슬롯을 고르게 한다
func save_or_choose(mode: String) -> void:
	_context_mode = mode
	var sid: String = known_slot(mode)
	if sid.is_empty() or _write(sid) != OK:
		open_for_context(mode)
		return
	_saved_note.dialog_text = "%s에 저장했어요." % _slot_name(sid)
	_saved_note.popup_centered()


func _slot_name(sid: String) -> String:
	var all: Array[Dictionary] = _save_mgr.get_slot_summaries()
	for i: int in range(all.size()):
		if String(all[i]["slot_id"]) == sid:
			return "슬롯 %d" % (i + 1)
	return sid


func _write(sid: String) -> Error:
	_save_mgr.set_aside_if_broken(sid)
	if _context_mode == "GM":
		return _save_mgr.save_gm_slot(sid, GameSession.league, GameSession.season_sim)
	if _context_mode == "CAREER":
		return _save_mgr.save_career_slot(sid, GameSession.career_mgr)
	return ERR_CANT_CREATE


func open_for_context(mode: String) -> void:
	_context_mode = mode
	_save_btn.visible = (mode == "GM" or mode == "CAREER")
	refresh_slots()
	popup_centered(min_size)


func refresh_slots() -> void:
	_summaries = _save_mgr.get_slot_summaries()
	_slot_list.clear()
	for i: int in range(_summaries.size()):
		var s: Dictionary = _summaries[i]
		if String(s["slot_id"]).ends_with(SaveManager.PREV_SUFFIX):
			_slot_list.add_item("이전 자동 저장 — %s | %s (%s)" % [String(s["title"]), String(s["subtitle"]), String(s["saved_at_str"])])
		elif bool(s["empty"]):
			_slot_list.add_item("슬롯 %d — [비어 있음]" % (i + 1))
		elif bool(s.get("broken", false)):
			_slot_list.add_item("슬롯 %d — [읽을 수 없음] 저장하면 이 파일은 따로 남겨 둡니다" % (i + 1))
		else:
			_slot_list.add_item("슬롯 %d — %s | %s (%s)" % [
				i + 1, String(s["title"]), String(s["subtitle"]), String(s["saved_at_str"]),
			])
	if _summaries.size() > 0:
		_slot_list.select(0)


func _selected_slot_id() -> String:
	var sel: PackedInt32Array = _slot_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _summaries.size():
		return ""
	return String(_summaries[sel[0]]["slot_id"])


func _on_save_pressed() -> void:
	var sid: String = _selected_slot_id()
	if sid.is_empty():
		return
	var err: Error = _write(sid)
	if err == OK:
		remember_slot(_context_mode, sid)
		_status_lbl.text = "%s에 성공적으로 저장되었습니다!" % sid
		refresh_slots()
		slot_saved.emit(sid)
	else:
		_status_lbl.text = "저장 실패 (코드: %d)" % int(err)


func _on_load_pressed() -> void:
	var sid: String = _selected_slot_id()
	if sid.is_empty():
		return
	var res: Dictionary = _save_mgr.load_slot_into_objects(sid)
	if not bool(res.get("ok", false)):
		_status_lbl.text = String(res.get("reason", "불러오기 실패"))
		return
	var mode: String = String(res["mode"])
	GameSession.keep_previous_autosave("gm" if mode == "GM" else "career")
	if mode == "GM":
		GameSession.league = res["league"] as LeagueState
		GameSession.season_sim = res["season_sim"] as SeasonSimulator
		GameSession.is_career_3d_mode = false
	elif mode == "CAREER":
		GameSession.career_mgr = res["career_mgr"] as CareerManager
		GameSession.is_career_3d_mode = false
	remember_slot(mode, sid)
	_status_lbl.text = String(res["reason"])
	hide()
	slot_loaded.emit(mode)


func _on_delete_pressed() -> void:
	var sid: String = _selected_slot_id()
	if sid.is_empty():
		return
	var err: Error = _save_mgr.delete_slot(sid)
	_status_lbl.text = "슬롯 삭제 완료!" if err == OK else "비어 있는 슬롯입니다."
	refresh_slots()
