class_name KboDataStore
extends RefCounted
## 모바일(Android/iOS) 및 데스크톱 호환 대용량 시즌 기록·선수 DB 저장/조회 엔진.
## GZIP 압축 JSON 직렬화와 메모리 인덱스 캐싱을 통해 네이티브 GDExtension 없이 고속 조회를 제공.

const SAVE_ROOT_DIR: String = "user://saves"
const TABLE_ROOT_DIR: String = "user://db_tables"

var _table_cache: Dictionary = {}


func _ensure_dir(path: String) -> Error:
	return DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))


func save_slot(slot_id: String, payload: Dictionary, compress: bool = true) -> Error:
	var dir_err: Error = _ensure_dir(SAVE_ROOT_DIR)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		return dir_err

	var file_path: String = "%s/%s.kbosave" % [SAVE_ROOT_DIR, slot_id]
	var envelope: Dictionary = {
		"schema_version": 1,
		"saved_at_unix": Time.get_unix_time_from_system(),
		"slot_id": slot_id,
		"payload": payload,
	}
	var json_text: String = JSON.stringify(envelope)
	var tmp_path: String = file_path + ".tmp" # 저장 도중 앱이 꺼져도 기존 저장이 깨지지 않도록 다 쓴 뒤 바꿔치기한다
	var file: FileAccess = null
	if compress:
		file = FileAccess.open_compressed(tmp_path, FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	else:
		file = FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored: bool = file.store_string(json_text)
	file.close()
	if not stored:
		return ERR_FILE_CANT_WRITE
	return DirAccess.rename_absolute(tmp_path, file_path)


func load_slot(slot_id: String, compressed: bool = true) -> Dictionary:
	var file_path: String = "%s/%s.kbosave" % [SAVE_ROOT_DIR, slot_id]
	if not FileAccess.file_exists(file_path):
		return {}
	var file: FileAccess = null
	if compressed:
		file = FileAccess.open_compressed(file_path, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	else:
		file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return {}
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func list_slots() -> Array[String]:
	var result: Array[String] = []
	var dir: DirAccess = DirAccess.open(SAVE_ROOT_DIR)
	if dir == null:
		return result
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".kbosave"):
			result.append(fname.trim_suffix(".kbosave"))
		fname = dir.get_next()
	dir.list_dir_end()
	result.sort()
	return result


func delete_slot(slot_id: String) -> Error:
	var file_path: String = "%s/%s.kbosave" % [SAVE_ROOT_DIR, slot_id]
	if not FileAccess.file_exists(file_path):
		return ERR_FILE_NOT_FOUND
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(file_path))


func save_table(table_name: String, rows: Array[Dictionary]) -> Error:
	var dir_err: Error = _ensure_dir(TABLE_ROOT_DIR)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		return dir_err
	var file_path: String = "%s/%s.kbotbl" % [TABLE_ROOT_DIR, table_name]
	var file: FileAccess = FileAccess.open_compressed(file_path, FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(rows))
	file.close()
	_table_cache[table_name] = rows
	return OK


func query_table(table_name: String, filter_key: String = "", filter_value: Variant = null) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if _table_cache.has(table_name):
		rows = _table_cache[table_name] as Array[Dictionary]
	else:
		var file_path: String = "%s/%s.kbotbl" % [TABLE_ROOT_DIR, table_name]
		if not FileAccess.file_exists(file_path):
			return rows
		var file: FileAccess = FileAccess.open_compressed(file_path, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
		if file == null:
			return rows
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if parsed is Array:
			for item: Variant in parsed as Array:
				if item is Dictionary:
					rows.append(item as Dictionary)
		_table_cache[table_name] = rows

	if filter_key.is_empty():
		return rows.duplicate()

	var matched: Array[Dictionary] = []
	for row: Dictionary in rows:
		if row.get(filter_key) == filter_value:
			matched.append(row)
	return matched
