class_name SfxLibrary
extends Resource

## Registry of SfxCue resources indexed by `id`.
## Combines explicitly authored cues with automatic discovery of `.tres` files
## under `res://data/audio/cues/` so dropping a new cue resource into the folder
## registers it immediately.

const DEFAULT_CUES_DIR := "res://data/audio/cues"

@export var cues: Array[SfxCue] = []

var _by_id: Dictionary[StringName, SfxCue] = {}
var _indexed: bool = false


static func create_default() -> SfxLibrary:
	var lib := SfxLibrary.new()
	lib.load_from_directory(DEFAULT_CUES_DIR)
	return lib


func load_from_directory(dir_path: String = DEFAULT_CUES_DIR) -> void:
	_scan_recursive(dir_path)
	rebuild_index()


func rebuild_index() -> void:
	_by_id.clear()
	for cue in cues:
		if cue == null:
			continue
		var key := cue.id
		if key.is_empty():
			var base := cue.resource_path.get_file().get_basename()
			if not base.is_empty():
				key = StringName(base)
		if not key.is_empty():
			_by_id[key] = cue
	_indexed = true


func register_cue(cue: SfxCue) -> void:
	if cue == null or cue.id.is_empty():
		return
	if not _indexed:
		rebuild_index()
	if not cues.has(cue):
		cues.append(cue)
	_by_id[cue.id] = cue


func get_cue(cue_id: StringName) -> SfxCue:
	if not _indexed:
		rebuild_index()
	return _by_id.get(cue_id, null) as SfxCue


func has_cue(cue_id: StringName) -> bool:
	if not _indexed:
		rebuild_index()
	return _by_id.has(cue_id)


func get_all_ids() -> Array[StringName]:
	if not _indexed:
		rebuild_index()
	var ids: Array[StringName] = []
	for k in _by_id.keys():
		ids.append(k)
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return ids


func _scan_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full := path.path_join(entry)
			if dir.current_is_dir():
				_scan_recursive(full)
			elif entry.ends_with(".tres") or entry.ends_with(".res"):
				var loaded := ResourceLoader.load(full)
				if loaded is SfxCue:
					var cue := loaded as SfxCue
					if cue.id.is_empty():
						cue.id = StringName(entry.get_basename())
					if not _has_id_in_array(cue.id):
						cues.append(cue)
		entry = dir.get_next()
	dir.list_dir_end()


func _has_id_in_array(cue_id: StringName) -> bool:
	for c in cues:
		if c != null and c.id == cue_id:
			return true
	return false
