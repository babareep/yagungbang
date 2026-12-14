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


func _ready() -> void:
	title = "다중 슬롯 세이브 / 로드 (압축 저장)"
	min_size = Vector2i(620, 390)
	get_ok_button().text = "닫기"
	_build_ui()


func _build_ui() -> void:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)

	_status_lbl = Label.new()
	_status_lbl.text = "슬롯을 선택한 뒤 저장, 불러오기 또는 삭제를 누르세요."
	_status_lbl.add_theme_color_override("font_color", Color(0.55, 0.94, 0.75, 1.0))
	v.add_child(_status_lbl)

	_slot_list = ItemList.new()
	_slot_list.custom_minimum_size = Vector2(580.0, 230.0)
	_slot_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_slot_list.add_theme_font_size_override("font_size", 14)
	v.add_child(_slot_list)

	var btns: HBoxContainer = HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	v.add_child(btns)

	_save_btn = UiThemeHelper.make_button("선택 슬롯에 저장", Color(0.16, 0.56, 0.40, 0.96), Vector2(180.0, 44.0))
	_save_btn.pressed.connect(_on_save_pressed)
	btns.add_child(_save_btn)

	_load_btn = UiThemeHelper.make_button("선택 슬롯 불러오기", Color(0.18, 0.48, 0.80, 0.96), Vector2(180.0, 44.0))
	_load_btn.pressed.connect(_on_load_pressed)
	btns.add_child(_load_btn)

	_del_btn = UiThemeHelper.make_button("슬롯 삭제", Color(0.66, 0.18, 0.20, 0.96), Vector2(120.0, 44.0))
	_del_btn.pressed.connect(_on_delete_pressed)
	btns.add_child(_del_btn)


func open_for_context(mode: String) -> void:
	_context_mode = mode
	_save_btn.visible = (mode == "GM" or mode == "CAREER")
	refresh_slots()
	popup_centered()


func refresh_slots() -> void:
	_summaries = _save_mgr.get_slot_summaries()
	_slot_list.clear()
	for i: int in range(_summaries.size()):
		var s: Dictionary = _summaries[i]
		if String(s["slot_id"]).ends_with(SaveManager.PREV_SUFFIX):
			_slot_list.add_item("이전 자동 저장 — %s | %s (%s)" % [String(s["title"]), String(s["subtitle"]), String(s["saved_at_str"])])
		elif bool(s["empty"]):
			_slot_list.add_item("슬롯 %d — [비어 있음]" % (i + 1))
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
	var err: Error = ERR_CANT_CREATE
	if _context_mode == "GM":
		err = _save_mgr.save_gm_slot(sid, GameSession.league, GameSession.season_sim)
	elif _context_mode == "CAREER":
		err = _save_mgr.save_career_slot(sid, GameSession.career_mgr)
	if err == OK:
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
