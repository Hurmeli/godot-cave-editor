class_name CaveStreamer
extends Node3D
## Loads and unloads the cells of a CellIndex around a set of positions (anchors), not one
## camera: on a server that is every player, on a client its own player. Cells load on
## background threads (the main thread when headless) and enter the tree a few per frame,
## so swapping them does not hitch.
##
## A cell loads when any anchor comes within its load radius and unloads only once every
## anchor is beyond its (larger) unload radius, so walking along the boundary does not
## make it flicker. An anchor deep underground (below the surface cell over its head)
## wants no surface cells at all, so the world above a cave can unload. A cave whose own rock
## is in surface cells (WorldSpec.CAVES) reaches down past whoever is in it, so in there
## nobody counts as deep, and its floor and the ground over it stay.
## Writes Game.debug_stats["chunks"].

## An anchor wants surface cells again once it is less than this far below the lowest
## point of the surface cells over its head...
const LOAD_DEPTH: float = 10.0
## ...and stops wanting them once it is deeper than this.
const UNLOAD_DEPTH: float = 15.0
## How many finished loads enter the tree per frame.
const ADDS_PER_FRAME: int = 2
## Seconds between recomputing which cells are wanted.
const UPDATE_INTERVAL: float = 0.1
## SDFGI is built again this long after load_now brought cells in (rebuild_gi): at startup
## and after a teleport, where the picture changes anyway. Not for cells streaming in while
## walking: there the rebuild shows as the light dimming for a second every few seconds.
const GI_REBUILD_DELAY: float = 0.3
## The two SDFGI cell sizes rebuild_gi swaps between (no visible difference).
const GI_CELL_SIZES: Array[float] = [0.2, 0.2002]

@export var index_path: String = "res://world/generated/index.tres"
@export var anchors: Array[Node3D] = []
## The cells' boxes are in this node's own space, not the world's (a cave's cells, under
## its CaveRock, wherever that is placed).
@export var local_space: bool = false
## When not empty, the anchors are the nodes in these groups, looked up at every update
## (a cave's cells follow every player, and whatever else joins "stream_anchors").
@export var anchor_groups: PackedStringArray = []
## Surface cells stay loaded for an anchor deep under them. A cave's own cells: its grass
## and the dark block round it are what stands between a deep hall and the sky, seen
## through every crack and every cell not yet loaded, and what shades it from the sun.
@export var keep_surface: bool = false
## The Game.debug_stats entry this streamer writes.
@export var stat_label: String = "chunks"

var index: CellIndex
## Cell number -> its node in the tree.
var loaded: Dictionary[int, Node] = {}
## Cell numbers whose scenes are loading (on a thread, or queued when not threaded).
var pending: Dictionary[int, bool] = {}
## Headless runs (dedicated server, tests) render with a dummy server that is not safe to
## create meshes from worker threads, so they load on the main thread, ADDS_PER_FRAME at a time.
var threaded: bool = DisplayServer.get_name() != "headless"

var _until_update: float = 0.0
## Seconds until SDFGI is built again; negative when no cell has arrived since the last time.
var _until_gi: float = -1.0
## Whether cells have streamed in that SDFGI may not have seen (scan_unseen).
var _unseen: bool = false
## The frame it was last built again in, by any streamer.
static var _rebuilt_in: int = -1
## Per anchor: how far below the surface over its head it is (negative above ground).
var _depths: PackedFloat32Array = []


func _ready() -> void:
	add_to_group("streamers")  # Game reloads around a teleported player through this group
	if index != null:  # handed one directly (tests, caves)
		load_now()
		return
	if not ResourceLoader.exists(index_path):
		push_error("CaveStreamer: %s is missing; bake the world first:\n" % index_path
				+ "  Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://src/world/world_baker.gd")
		return
	index = load(index_path)
	load_now()


## Loads every cell the anchors want, blocking. For startup and teleports, so the ground
## exists before anyone stands on it. Cells already loading on a thread are left to arrive.
func load_now() -> void:
	_find_anchors()
	_measure_depths()
	var added: bool = false
	for cell: int in index.size():
		if not loaded.has(cell) and not pending.has(cell) and _wanted(cell, true):
			_add(cell, load(index.paths[cell]))
			added = true
	if added:
		_until_gi = GI_REBUILD_DELAY  # a jump: the picture changes anyway
	_report()


func _process(delta: float) -> void:
	if index == null:
		return
	_until_update -= delta
	if _until_update <= 0.0:
		_until_update = UPDATE_INTERVAL
		_update_wanted()
	_finish_loads()
	if _until_gi >= 0.0 and pending.is_empty():
		_until_gi -= delta
		if _until_gi < 0.0:
			rebuild_gi()
	_report()


func _update_wanted() -> void:
	if _find_anchors():
		load_now()  # something new to stand on: load round it before it falls
	_measure_depths()
	for cell: int in index.size():
		if loaded.has(cell):
			if not _wanted(cell, false):
				loaded[cell].queue_free()
				loaded.erase(cell)
		elif not pending.has(cell) and _wanted(cell, true):
			if threaded:
				ResourceLoader.load_threaded_request(index.paths[cell], "PackedScene")
			pending[cell] = true


func _finish_loads() -> void:
	var added: int = 0
	for cell: int in pending.keys():
		if not threaded:
			pending.erase(cell)
			if _wanted(cell, false):
				_add(cell, load(index.paths[cell]))
				added += 1
				if added >= ADDS_PER_FRAME:
					return
			continue
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(index.paths[cell])
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		pending.erase(cell)
		if status != ResourceLoader.THREAD_LOAD_LOADED:
			push_error("CaveStreamer: failed to load %s" % index.paths[cell])
			continue
		var scene: PackedScene = ResourceLoader.load_threaded_get(index.paths[cell])
		# Still wanted (with the keep margin) now that it has arrived?
		if _wanted(cell, false):
			_add(cell, scene)
			added += 1
			if added >= ADDS_PER_FRAME:
				return


func _add(cell: int, scene: PackedScene) -> void:
	var node: Node = scene.instantiate()
	add_child(node)
	loaded[cell] = node
	_unseen = true


## Cells the anchors want loaded that are not in the tree yet (still loading or queued).
func missing() -> Array[int]:
	var cells: Array[int] = []
	for cell: int in index.size():
		if not loaded.has(cell) and _wanted(cell, true):
			cells.append(cell)
	return cells


## loading = true asks "should it be loaded?", false asks "may it stay loaded?".
func _wanted(cell: int, loading: bool) -> bool:
	var radius: float = index.load_radius[cell] if loading else index.unload_radius[cell]
	var depth: float = LOAD_DEPTH if loading else UNLOAD_DEPTH
	for a: int in anchors.size():
		if not is_instance_valid(anchors[a]):
			continue
		var underground: bool = not keep_surface and _depths[a] > depth
		if wants(index.bounds[cell], index.surface[cell], radius, underground, _anchor_position(a)):
			return true
	return false


## With anchor_groups, makes the anchors the groups' nodes. Returns whether one was added.
func _find_anchors() -> bool:
	if anchor_groups.is_empty():
		return false
	var found: Array[Node3D] = []
	for group: String in anchor_groups:
		for node: Node in get_tree().get_nodes_in_group(group):
			if node is Node3D and not found.has(node):
				found.append(node)
	var added: bool = found.any(func(node: Node3D) -> bool: return not anchors.has(node))
	anchors = found
	return added


func _measure_depths() -> void:
	_depths.resize(anchors.size())
	for a: int in anchors.size():
		_depths[a] = depth_below_surface(index, _anchor_position(a)) if is_instance_valid(anchors[a]) else 0.0


## Where anchor a is, in the cells' space.
func _anchor_position(a: int) -> Vector3:
	return to_local(anchors[a].global_position) if local_space else anchors[a].global_position


## How far a position is below the lowest point of the surface cells over its head, or
## -INF where no surface cell covers it.
static func depth_below_surface(cells: CellIndex, at: Vector3) -> float:
	var lowest: float = INF
	for cell: int in cells.size():
		var box: AABB = cells.bounds[cell]
		if cells.surface[cell] and at.x >= box.position.x and at.x <= box.end.x \
				and at.z >= box.position.z and at.z <= box.end.z:
			lowest = minf(lowest, box.position.y)
	return lowest - at.y if lowest < INF else -INF


## Whether one position wants a cell: within radius of its box (horizontally for surface
## cells, in 3D otherwise). A position that is underground wants no surface cells.
static func wants(box: AABB, is_surface: bool, radius: float, underground: bool, at: Vector3) -> bool:
	if is_surface and underground:
		return false
	var dx: float = maxf(maxf(box.position.x - at.x, 0.0), at.x - box.end.x)
	var dz: float = maxf(maxf(box.position.z - at.z, 0.0), at.z - box.end.z)
	var dy: float = 0.0 if is_surface else maxf(maxf(box.position.y - at.y, 0.0), at.y - box.end.y)
	return dx * dx + dy * dy + dz * dz <= radius * radius


## Has SDFGI built again from the geometry that is there now. SDFGI scans the world out to
## its furthest cascade (hundreds of metres) and does not notice geometry that arrives
## afterwards: a cave whose cells stream in later stays lit as if it stood in the open,
## until the camera comes near enough for a finer cascade to scan it again. The engine has no call to mark a region
## changed, but it throws SDFGI away and builds it anew when its cell size changes, so the
## size is swapped between two values too close to tell apart.
func rebuild_gi() -> void:
	_until_gi = -1.0
	_unseen = false
	if not threaded or not is_inside_tree():  # headless: nothing is drawn
		return
	var world: World3D = get_viewport().find_world_3d()
	var environment: Environment = world.environment if world != null else null
	if environment == null or not environment.sdfgi_enabled:
		return
	if _rebuilt_in == Engine.get_process_frames():
		return  # another streamer has: swapping the size back would undo it
	_rebuilt_in = Engine.get_process_frames()
	var other: bool = is_equal_approx(environment.sdfgi_min_cell_size, GI_CELL_SIZES[0])
	environment.sdfgi_min_cell_size = GI_CELL_SIZES[1 if other else 0]


## The camera has come in under a roof (DayNight): a cave streamed in on the walk up to it is
## still open air to SDFGI, and its tunnels would glow. Built again here, once, where the
## picture is changing anyway; after every load it showed as the light dimming.
func scan_unseen() -> void:
	if _unseen or not pending.is_empty():
		_until_gi = 0.0  # as soon as nothing is loading


func _report() -> void:
	# Found by path, not by its autoload name: caves (CaveRock) make streamers, and the
	# bake scripts (-s, no autoloads) must still compile.
	var game: Node = get_node_or_null(^"/root/Game")
	if game != null:
		game.debug_stats[stat_label] = "%d loaded, %d loading, %d total" % [loaded.size(), pending.size(), index.size()]
