class_name CaveFiles
extends RefCounted
## Where cave scenes live: world/caves/, a folder per kind, so the folder is quick to
## find things in. A cave's name (its file's, without .tscn) says its folder:
##   hand/       made by hand: hole_in_the_ground (Test 1), trial1, trial2
##   warren/     generated (CaveSystem), warrens only: cave trial 3's gen_small_1 ...
##   fissure/, hall/, tube/, breakdown/, stream/
##               generated, by the first other type in the name (gen_warren_fissure_2,
##               gen_fissures_2_granite_v1, gen_warren_tube_round_2, ...)
##   big/        the sizing systems (gen_big_<n>_<seed>)
##   walk/       random-walk caves (CaveWalk): walk_<preset>_<seed>
##   piece/      test pieces, one cave type on its own (CaveSystem.generate_piece):
##               piece_<type>_<size>_<seed>
## Names are unique across the folders (the bake is saved under the name alone,
## CaveRock.baked_path). Code finds caves through here, never by folder.

## Generated cave types with their own folder, in the order a name is matched.
const TYPE_FOLDERS: Array[String] = ["big", "breakdown","fissure", "hall", "tube", "stream"]
## The plugin's own two, found by name like the project's (path_of) but in none of its lists.
const EXAMPLES: String = "res://addons/cave_editor/examples"
## Ports whose width and height are each this close fit each other, in metres.
const JOIN_SIZE: float = 1.0


## The folder all of them are in, or in folders of it (CaveSettings.CAVES).
static func root() -> String:
	return CaveSettings.of(CaveSettings.CAVES)


## The folder a cave of this name belongs in.
static func folder_for(cave_name: String) -> String:
	if cave_name.begins_with("walk_"):
		return "%s/walk" % root()
	if cave_name.begins_with("piece_"):
		return "%s/piece" % root()
	if cave_name.begins_with("gen_"):
		for type: String in TYPE_FOLDERS:
			if cave_name.contains(type):
				return "%s/%s" % [root(), type]
		return "%s/warren" % root()
	return "%s/hand" % root()


## Where a cave of this name is (or is written): its folder's file, or, if it is
## somewhere else under root(), there; or the plugin's example of that name.
static func path_of(cave_name: String) -> String:
	var path: String = "%s/%s.tscn" % [folder_for(cave_name), cave_name]
	if ResourceLoader.exists(path):
		return path
	for found: String in all():
		if found.get_file().get_basename() == cave_name:
			return found
	var example: String = "%s/%s.tscn" % [EXAMPLES, cave_name]
	return example if ResourceLoader.exists(example) else path


## Ports of other caves that fit a port `width` by `height` (each within JOIN_SIZE):
## [{"path", "name", "port"}] (CaveRock.ports, in that cave's space), leaving out the cave
## at `exclude`. Only drawn caves have ports; the files are opened only if they use
## CavePassage.
static func joinable(width: float, height: float, exclude: String = "") -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for path: String in all():
		if path == exclude or not FileAccess.get_file_as_string(path).contains("cave_passage.gd"):
			continue
		var rock := (load(path) as PackedScene).instantiate() as CaveRock
		if rock == null:
			continue
		for port: Dictionary in rock.ports():
			if width <= 0.0 or (absf(port["width"] - width) <= JOIN_SIZE and absf(port["height"] - height) <= JOIN_SIZE):
				found.append({"path": path, "name": path.get_file().get_basename(), "port": port})
		rock.free()
	return found


## Every drawn cave scene (using CavePaint, CaveRoom or CavePassage), but `exclude`.
static func drawn(exclude: String = "") -> Array[String]:
	var found: Array[String] = []
	for path: String in all():
		var text: String = FileAccess.get_file_as_string(path)
		if path != exclude and (text.contains("cave_paint.gd") or text.contains("cave_room.gd") or text.contains("cave_passage.gd")):
			found.append(path)
	return found


## Every cave scene under root() whose name starts with prefix ("" for all), sorted by name.
static func all(prefix: String = "") -> Array[String]:
	var found: Array[String] = []
	_collect(root(), prefix, found)
	found.sort_custom(func(a: String, b: String) -> bool: return a.get_file() < b.get_file())
	return found


static func _collect(folder: String, prefix: String, found: Array[String]) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return  # a project that has none yet
	for file: String in DirAccess.get_files_at(folder):
		if file.get_extension() == "tscn" and file.begins_with(prefix):
			found.append("%s/%s" % [folder, file])
	for sub: String in DirAccess.get_directories_at(folder):
		_collect("%s/%s" % [folder, sub], prefix, found)
