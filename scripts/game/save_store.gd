class_name SaveStore
extends RefCounted
## Reads and writes MetaState as JSON. A missing or unreadable save starts fresh instead of crashing.


static func load_meta(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return MetaState.initial()
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveStore: %s is unreadable, starting fresh" % path)
		return MetaState.initial()
	if int(parsed.get("version", 0)) != MetaState.VERSION:
		push_warning("SaveStore: %s has version %s, expected %d; starting fresh" % [path, parsed.get("version"), MetaState.VERSION])
		return MetaState.initial()
	return MetaState.initial().merged(parsed, true)


static func save_meta(path: String, meta: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("SaveStore: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(meta, "\t"))
	return true
