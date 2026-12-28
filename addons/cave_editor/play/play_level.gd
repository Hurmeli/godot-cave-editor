extends Node3D
## A small level to walk through a cave in: a sky, a sun, and somebody who walks (walker.gd says with which
## keys). A cave scene run on its own (F6) opens in it, unless the project names a level of its own
## (CaveSettings.PLAY_LEVEL). Run itself, it takes `cave`; from a command line, `-- --cave <name>`. A level made from it
## in which a cave already stands (examples/example_terrain.tscn) has that one, and begins at its Marker3D "Start".

const Walker := preload("res://addons/cave_editor/play/walker.gd")
const KEYS: String = "Mouse: look     W A S D: walk     Shift: run     Space: jump     L: lamp\nF: fly (Space: up, Ctrl: down)     R: start again     Esc: free the mouse"
## The keys are shown so long (seconds), and what is told.
const KEYS_SHOWN: float = 14.0
const TOLD: float = 6.0
## A cave without a map (one never baked, or without drawn shapes) is entered from over its middle.
const NO_MAP := Vector3(0.0, 1.0, 0.0)
## What the sky gives under a hole in a cave's roof (CaveSkylights).
const SKY_LIGHT := Color(0.66, 0.77, 0.95)
## It looks to where the passage it begins in is so far on (metres).
const LOOKS_ON: float = 12.0

@export_file("*.tscn") var cave: String = ""

var rock: CaveRock
## Null: there is no cave to walk in.
var walker: Walker

@onready var _words: Label = $Words
@onready var _sun: DirectionalLight3D = $Sun
var _until: float = 0.0


func _ready() -> void:
	for node: Node in get_children():
		if node is CaveRock:
			_walk_in(node)
			return
	var asked: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = asked.find("--cave")
	if CaveRock.play_next != "":
		cave = CaveRock.play_next
		CaveRock.play_next = ""
	elif at >= 0 and at + 1 < asked.size():
		cave = CaveFiles.path_of(asked[at + 1])
	if cave == "" or not ResourceLoader.exists(cave):
		tell("No cave here (%s). Open a cave scene and press F6." % ("none was named" if cave == "" else cave), INF)
		return
	var made: Node = (load(cave) as PackedScene).instantiate()
	rock = made as CaveRock
	if rock == null:
		made.free()
		tell("%s is no cave: its root has to be a CaveRock." % cave, INF)
		return
	if not _is_baked():
		rock.free()
		return
	_make_walker()
	_place_walker()
	add_child(walker)  # before the rock: its cells load round whoever is there
	add_child(rock)
	_begin()


## A cave that stands in this level already.
func _walk_in(cave_here: CaveRock) -> void:
	rock = cave_here
	if not _is_baked():
		return
	_make_walker()
	_place_walker()
	var here := get_node_or_null(^"Start") as Marker3D
	walker.start = here.global_position if here != null else rock.global_transform * walker.start
	walker.start_turn = here.global_rotation.y if here != null else walker.start_turn + rock.global_rotation.y
	add_child(walker)
	_begin()


func _is_baked() -> bool:
	if ResourceLoader.exists(CaveCellBaker.index_path(rock) if rock.in_cells() else rock.baked_path()):
		return true
	tell("%s has not been baked yet. Stop this (F8), select %s, press Bake at the top of the inspector, save (Ctrl+S) and run it again." % [rock.name, "it" if rock.on_terrain() else "its root"], INF)
	return false


func _make_walker() -> void:
	walker = Walker.new()
	walker.name = "Walker"
	walker.told.connect(tell)


func _begin() -> void:
	walker.restart()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	tell(KEYS, KEYS_SHOWN)


## At the cave's way in (its map says where: CaveMap, made with each bake), looking along the passage there.
func _place_walker() -> void:
	var map: Dictionary = rock.get_meta(&"cave", {})
	var starts: PackedVector3Array = rock.starts()
	walker.start = map.get("spawn", NO_MAP if starts.is_empty() else starts[0])
	var on: Vector3 = (map.get("teleport", walker.start) as Vector3) - walker.start
	var nearest: float = INF
	for passage: CavePassage in CaveMap.passages(rock):
		var place: Transform3D = CaveMap.to_rock(passage, rock)
		var far: float = passage.curve.get_baked_length()
		for end: float in [0.0, far]:
			var off: float = (place * passage.curve.sample_baked(end)).distance_to(walker.start)
			if off < nearest:
				nearest = off
				on = place * passage.curve.sample_baked(absf(end - minf(LOOKS_ON, far))) - walker.start
	if Vector2(on.x, on.z).length() > 0.5:
		walker.start_turn = atan2(-on.x, -on.z)


## Shows a line for so many seconds.
func tell(what: String, seconds: float = TOLD) -> void:
	_words.text = what
	_words.modulate.a = 1.0
	_until = seconds


func _process(delta: float) -> void:
	get_tree().call_group(CaveSkylights.GROUP, &"shine", _sun.global_basis.z, _sun.light_energy, _sun.light_color, 1.0, SKY_LIGHT, delta)
	_until -= delta
	if _until < 1.0:
		_words.modulate.a = maxf(_until, 0.0)
