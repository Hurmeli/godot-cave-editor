@tool
class_name CaveRock
extends Node3D
## The root of a cave scene (world/caves/, CaveFiles): flat ground with rock below it, shaped by the
## CaveChamber, CaveTunnel, CaveWalk, CavePaint, CavePassage and CaveRoom nodes under this one.
##
## The shapes are only a description. Baking (the Bake button in the inspector, or
## addons/cave_editor/caves/bake_caves.gd for every cave) turns them into one rock mesh with collision, a
## navmesh and flat ground round it, saved to world/generated/caves/<scene name>.scn
## (regenerable, ignored by git), and checks the walls. At runtime this node loads that
## file; in the editor it shows it too, under the shapes' see-through previews.

## Grid spacing the rock is sampled at, in metres. Smaller is finer and slower to bake.
@export_range(0.25, 2.0, 0.05) var cell_size: float = 0.5
## How the rock's surfaces look (CaveField.make_noise):
##   ROUGH    bumpy, fractal noise (the trials' caves)
##   GRANITE  slick, flat slabs stepped against each other, flat shaded
##   SHARP    every shape sharp-edged (as if crisp), hardly any noise, joints unblended
##            (CaveBaker.SHARP_*); fewer triangles, slower to mesh
enum Style { ROUGH, GRANITE, SHARP }
@export var style: Style = Style.ROUGH
## The noise that roughens every shape's walls.
@export var noise_seed: int = 1
@export var noise_wavelength: float = 4.0
## The baked mesh is simplified until its surface strays this far from the sampled one,
## in metres (CaveBaker): flat ground and smooth walls end up as large triangles.
## 0 keeps every triangle.
@export_range(0.0, 1.0, 0.05) var mesh_error: float = 0.25
## The wall check fails on rock thinner than this (about 2 m).
@export var min_wall: float = 2.0
## Flat ground reaches this far out from the baked area on every side, in metres.
@export var ground_extent: float = 100.0
## Bakes the cave in cubes of rock streamed in round the players (CaveCellBaker), for
## caves too large to bake or load in one go; Bake then bakes only the cubes whose shapes
## changed. Off: one scene for the whole cave (CaveBaker). A trial.
@export var cells: bool = false
## How far off this cave's cubes are loaded, in metres (baked in cells): as far as one can see
## in its largest space, or a lit far wall is a hole (CaveCellBaker.INSIDE_RADII).
@export_range(60.0, 200.0, 5.0) var sight: float = 60.0
@export_group("Materials")
## What the whole cave is of, where a room or passage has none of its own: any StandardMaterial3D
## (CaveDressing). Seen at once, without a bake. Empty: the plain rock.
@export var rock_material: BaseMaterial3D:
	set(value):
		rock_material = value
		_dress()
## Its floors. Empty: as its rock, with loose ground in their low parts.
@export var floor_material: BaseMaterial3D:
	set(value):
		floor_material = value
		_dress()
## The open ground over it and round it. Empty: grass.
@export var ground_material: BaseMaterial3D:
	set(value):
		ground_material = value
		_dress()
@export_group("")
@export_tool_button("Bake", "Bake") var bake_button: Callable = bake
## Checks a drawn cave's layout without baking (CaveLayoutCheck, a second or two): prints
## its findings to the Output panel.
@export_tool_button("Check layout", "Search") var check_button: Callable = check_layout
## Shows the shapes' see-through previews (editor only).
@export var show_shapes: bool = true:
	set(value):
		show_shapes = value
		if is_inside_tree():
			for preview: Node in get_tree().get_nodes_in_group(&"cave_shape_previews"):
				if is_ancestor_of(preview):
					(preview as Node3D).visible = value
## Shows the baked rock in the editor; off to see and edit the shapes inside it. Always
## shown in the game.
@export var show_bake: bool = true:
	set(value):
		show_bake = value
		_show_bake()
## Hides the baked rock in the editor for now, without changing show_bake (the cave
## editor sets it while painting).
var hide_bake_for_editing: bool = false:
	set(value):
		hide_bake_for_editing = value
		_show_bake()

var _baked: Node3D
## The ground's height at (x, z) in this cave's space, when it is baked into a place in
## the world (WorldBaker sets it from the terrain): the rock starts from it instead of
## flat ground at y = 0, so a shape breaking through it opens there. Not stored.
var ground: Callable = Callable()
## With a ground, the part of it (x, z in this cave's space) the cave owns: the bake reaches
## out to it on every side, its mesh is the ground there, and the terrain leaves it out.
## Not stored.
var ground_rect: Rect2 = Rect2()

## A cave scene run on its own (F6 in the editor) opens the level CaveSettings.PLAY_LEVEL names, if any;
## this is the cave that is to load (it reads this once).
static var play_next: String = ""


func _ready() -> void:
	var level: String = CaveSettings.of(CaveSettings.PLAY_LEVEL)
	if not Engine.is_editor_hint() and get_tree().current_scene == self and scene_file_path != "" and level != "":
		# Run on its own: play it in the cave level, with a player and the sky.
		play_next = scene_file_path
		get_tree().change_scene_to_file.call_deferred(level)
		return
	if is_part():
		return  # the CaveRock it is placed in bakes it with the rest
	_load_baked()


## Is this cave placed inside another CaveRock (joined to other caves, "Join cave")? Its
## shapes are then baked with the outer one's, and it shows no bake of its own.
func is_part() -> bool:
	var node: Node = get_parent()
	while node != null:
		if node is CaveRock:
			return true
		node = node.get_parent()
	return false


## Where to place a cave (its root, in the joining CaveRock's space) so that its port
## `port` (in its own space, ports()) meets `target` (a port of the joining cave, in its
## space): the same point, facing each other, turned round the vertical axis only.
static func port_placement(target: Dictionary, port: Dictionary) -> Transform3D:
	var want: Vector3 = -(target["direction"] as Vector3)
	var have: Vector3 = port["direction"]
	var turn: float = atan2(-want.z, want.x) - atan2(-have.z, have.x)
	var basis := Basis(Vector3.UP, turn)
	return Transform3D(basis, (target["position"] as Vector3) - basis * (port["position"] as Vector3))


## Where this cave's bake is saved.
func baked_path() -> String:
	var source: String = scene_file_path if scene_file_path != "" else String(name)
	return "%s/%s.scn" % [CaveSettings.of(CaveSettings.BAKES), source.get_file().get_basename()]


## Every shape under this node in tree order, with its transform in this node's space:
## [[shape, Transform3D], ...]. Ruin pieces that carve count as shapes, and a CaveWalk
## gives one shape per sphere (CaveWalk.Stamp, already in this node's space). A CavePillar
## comes right after the last room it stands in, and is left out if it stands in none. Built
## rooms and passages come after natural ones (_built_last). Works
## out of the tree too.
func shapes() -> Array:
	var found: Array = []
	var pillars: Array[CavePillar] = []
	for node: Node in find_children("*", "", true, false):
		if node is CavePassage and (node as CavePassage).bridge != CavePassage.Bridge.OFF:
			# A bridge: its rock first, then (unless it is only a bridge) the tunnel.
			found.append([(node as CavePassage).deck(), _to_cave(node)])
			if (node as CavePassage).bridge == CavePassage.Bridge.THROUGH:
				found.append([node, _to_cave(node)])
		elif node is CaveChamber or node is CaveTunnel or node is CavePaint or node is CavePassage or node is CaveRoom \
				or (node is RuinPiece and (node as RuinPiece).carve):
			found.append([node, _to_cave(node)])
		elif node is CaveWalk:
			for stamp: CaveWalk.Stamp in (node as CaveWalk).stamps(_to_cave(node)):
				found.append([stamp, Transform3D.IDENTITY])
		elif node is CavePillar:
			pillars.append(node)
	found = _built_last(found)
	return found if pillars.is_empty() else _with_pillars(found, pillars)


## What was built (CaveForm) comes after the natural rooms and passages it is listed among: cut sharply into them,
## where they would blend into it, which sinks its level floor by a quarter of the blend and rounds its walls.
## Nothing is moved past rock that is put back, nor past other kinds of shapes.
static func _built_last(found: Array) -> Array:
	var sorted: Array = []
	var built: Array = []
	for entry: Array in found:
		var carves: bool = (entry[0] is CaveRoom or entry[0] is CavePassage) and not entry[0].fill
		if carves and CaveForm.of(entry[0]) == CaveForm.Kind.BUILT:
			built.append(entry)
			continue
		if not carves:
			sorted.append_array(built)
			built.clear()
		sorted.append(entry)
	sorted.append_array(built)
	return sorted


## The shapes with the pillars among them: each after the last room it stands in, so that no
## room cuts it away and every passage listed after its room still cuts through it.
func _with_pillars(found: Array, pillars: Array[CavePillar]) -> Array:
	var all_rooms: Array = found.filter(func(entry: Array) -> bool:
			return entry[0] is CaveRoom and not (entry[0] as CaveRoom).fill)
	var after: Dictionary[int, Array] = {}  # place in found -> the pillars after it
	for pillar: CavePillar in pillars:
		pillar.rooms = all_rooms
		pillar.prepare(_to_cave(pillar))
		if not pillar.stands() or pillar.is_built():  # a built one stands in the bake by itself (CaveFrame.all)
			continue
		var last: int = 0
		for n: int in found.size():
			if found[n][0] is CaveRoom and found[n][0] in pillar.holders():
				last = n
		after.get_or_add(last, []).append([pillar, _to_cave(pillar)])
	var whole: Array = []
	for n: int in found.size():
		whole.append(found[n])
		whole.append_array(after.get(n, []))
	return whole


## Where a cave with no way in of its own is entered, for testing it (it will join other
## caves), in this node's space: every Marker3D under this node whose name starts with
## "Start", then a point just inside each port (ports()). The air reached from them counts
## as open (CaveField.starts). Empty for a cave entered only from the grass.
func starts() -> PackedVector3Array:
	var found: PackedVector3Array = start_markers()
	for port: Dictionary in ports():
		found.append((port["position"] as Vector3) - (port["direction"] as Vector3) * 1.5 + Vector3.UP)
	return found


## The Marker3Ds under this node named Start..., in this node's space. The map of a drawn
## cave starts at the first (CaveMap).
func start_markers() -> PackedVector3Array:
	var found := PackedVector3Array()
	for node: Node in find_children("Start*", "Marker3D", true, false):
		found.append(_to_cave(node).origin)
	return found


## Where this cave can be joined to another: every CavePassage
## end that is open, not in a room, painted air or another passage, and not at the grass.
## Each {"position": the end of its floor line, "direction": outward, level, "width",
## "height", "passage": its name, "end": 0 or its last point}, in this node's space.
func ports() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var all_passages: Array[CavePassage] = CaveMap.passages(self)
	var all_rooms: Array[CaveRoom] = []  # holds() needs only the outline, not prepare()
	all_rooms.assign(CaveMap.shapes_of(self, "CaveRoom"))
	var paints: Array[Node] = CaveMap.shapes_of(self, "CavePaint")
	for passage: CavePassage in all_passages:
		passage.prepare(_to_cave(passage))
	for passage: CavePassage in all_passages:
		var curve: Curve3D = passage.curve
		var to_cave: Transform3D = _to_cave(passage)
		var length: float = curve.get_baked_length()
		for end: int in [0, curve.point_count - 1]:
			var offset: float = 0.0 if end == 0 else length
			var at: Vector3 = to_cave * curve.sample_baked(offset, true)
			if at.y >= CaveMap.GRASS or _joins_something(at, passage, all_passages, all_rooms, paints):
				continue
			if passage.ends_as_shaft(0 if end == 0 else 1):
				continue  # it ends in the dark over one's head, or drops: no way on
			var inward: Vector3 = to_cave * curve.sample_baked(clampf(offset + (1.0 if end == 0 else -1.0), 0.0, length), true)
			var outward: Vector3 = ((at - inward) * Vector3(1, 0, 1)).normalized()
			var size: Vector2 = passage.size_at(offset)
			found.append({"position": at, "direction": outward, "width": size.x, "height": size.y,
					"passage": String(passage.name), "end": end})
	return found


## Is a passage end inside a room, painted air or another passage?
func _joins_something(at: Vector3, own: CavePassage, all_passages: Array[CavePassage],
		all_rooms: Array[CaveRoom], paints: Array[Node]) -> bool:
	for room: CaveRoom in all_rooms:
		if room.holds(_to_cave(room).affine_inverse() * at):
			return true
	for paint: Node in paints:
		if (paint as CavePaint).has_air_at(at - _to_cave(paint).origin):
			return true
	for other: CavePassage in all_passages:
		if other != own and other.distance(at + Vector3.UP, 0.0) < 0.0:
			return true
	return false


## Can the cave be walked into from the grass: painted air, a passage end or a room
## reaching it?
func has_way_in() -> bool:
	for paint: Node in CaveMap.shapes_of(self, "CavePaint"):
		if (paint as CavePaint).has_way_in():
			return true
	for passage: CavePassage in CaveMap.passages(self):
		var to_cave: Transform3D = _to_cave(passage)
		for end: int in [0, passage.curve.point_count - 1]:
			if (to_cave * passage.curve.get_point_position(end)).y >= CaveMap.GRASS \
					and not passage.ends_as_shaft(0 if end == 0 else 1):
				return true
	for room: CaveRoom in CaveMap.rooms(self):
		if room.middle().y + room.clear_height() >= 0.0:
			return true
	return false


## Is this a drawn cave (made in the cave editor: CavePaint, CaveRoom or CavePassage
## shapes), whose map comes from CaveMap rather than a generator?
func is_drawn() -> bool:
	for type: String in ["CavePaint", "CaveRoom", "CavePassage"]:
		if not find_children("*", type, true, false).is_empty():
			return true
	return false


## Every ruin piece under this node, carving or not: [[RuinPiece, Transform3D], ...].
func ruins() -> Array:
	var found: Array = []
	for node: Node in find_children("*", "", true, false):
		if node is RuinPiece:
			found.append([node, _to_cave(node)])
	return found


func _to_cave(node: Node) -> Transform3D:
	var to_cave: Transform3D = Transform3D.IDENTITY
	var walk: Node = node
	while walk != self and walk != null:
		if walk is Node3D:
			to_cave = (walk as Node3D).transform * to_cave
		walk = walk.get_parent()
	return to_cave


## Bakes the shapes (see CaveBaker) and shows the result. Returns the bake's stats. A
## drawn cave (with CavePaint, CaveRoom or CavePassage shapes) gets its map written again
## first (CaveMap; its "cave" metadata), so it is never older than the shapes, and its
## layout's quick checks are printed as warnings (CaveLayoutCheck.quick; Check layout
## adds the thin rock check, which the bake's own wall check stands for here).
func bake() -> Dictionary:
	if is_drawn():
		_report_layout(CaveLayoutCheck.quick(self))
		set_meta(&"cave", CaveMap.build(self))
	var stats: Dictionary = CaveCellBaker.bake(self) if cells else CaveBaker.bake(self)
	_load_baked()
	return stats


## Checks the layout of a drawn cave (CaveLayoutCheck.run) and prints what it finds:
## problems as warnings, notes (open ports) as plain lines. Returns the findings.
func check_layout() -> Array[Dictionary]:
	var started: int = Time.get_ticks_msec()
	var found: Array[Dictionary] = CaveLayoutCheck.run(self)
	print("[cave check] %s: %s (%.1f s)" % [name, "ok" if found.is_empty() else "%d finding(s)" % found.size(),
			(Time.get_ticks_msec() - started) / 1000.0])
	_report_layout(found)
	return found


func _report_layout(found: Array[Dictionary]) -> void:
	for finding: Dictionary in found:
		if finding["note"]:
			print("[cave check] %s: note: %s" % [name, finding["text"]])
		else:
			push_warning("[cave check] %s: %s" % [name, finding["text"]])


## The loaded bake's numbers (CaveBaker.bake), or {} if it is not baked.
func bake_stats() -> Dictionary:
	if _baked is CaveStreamer:
		return ((_baked as CaveStreamer).index as CaveCellIndex).stats
	return _baked.get_meta(&"bake", {}) if _baked != null else {}


## The CaveStreamer loading the cave's cells at runtime (cells on), or null.
func cell_streamer() -> CaveStreamer:
	return _baked as CaveStreamer


func _load_baked() -> void:
	if _baked != null:
		_baked.queue_free()
		_baked = null
	var path: String = CaveCellBaker.index_path(self) if cells else baked_path()
	if not ResourceLoader.exists(path):
		if not Engine.is_editor_hint():
			push_error("CaveRock %s: %s is missing; bake it (the Bake button at the top of its inspector, or bake_caves.gd)" % [name, path])
		return
	var index: CaveCellIndex = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as CaveCellIndex \
			if cells else null
	# Read anew, and not into what was loaded before: a MultiMesh in use does not take that (the stones').
	if cells and Engine.is_editor_hint():
		# The editor shows every cell (the CaveStreamer does not run in the editor).
		_baked = Node3D.new()
		_baked.name = "Cells"
		_baked.set_meta(&"bake", index.stats)
		for cell_path: String in index.paths:
			var cell: PackedScene = ResourceLoader.load(cell_path, "", ResourceLoader.CACHE_MODE_IGNORE)
			_baked.add_child(cell.instantiate())
	elif cells:
		# The cells round the players, and round anything in "stream_anchors".
		var streamer := CaveStreamer.new()
		streamer.name = "Cells"
		streamer.index = index
		streamer.local_space = true
		streamer.anchor_groups = ["players", "stream_anchors"]
		streamer.stat_label = "cave cells"
		streamer.keep_surface = true
		_baked = streamer
		_add_gi(streamer, index)
	else:
		var packed: PackedScene = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		_baked = packed.instantiate()
	if _baked is CaveStreamer:  # each cell as it comes
		_baked.child_entered_tree.connect(func(cell: Node) -> void: CaveDressing.dress(cell, self))
	add_child(_baked, false, Node.INTERNAL_MODE_BACK)
	_dress()
	_show_bake()
	if Engine.is_editor_hint():
		_show_poured()


## Hands each CaveWater what the bake poured of it, for the editor to show (CaveWaterView).
func _show_poured() -> void:
	for node: Node in find_children("*", "CaveWater", true, false):
		(node as CaveWater).view().bake = {}
	for part: Node in _baked.find_children("*", "Node3D", true, false):
		var said: Dictionary = part.get_meta(CaveWater.POURED, {})
		var water: CaveWater = get_node_or_null(said["of"]) as CaveWater if said.has("of") else null
		if water == null:
			continue
		said = said.duplicate()
		var fall: Node3D = part.get_node_or_null(^"Fall")
		said["mesh"] = part.get(&"surface") if fall == null else CaveWaterView.with_fall(part.get(&"surface"), fall)
		said["place"] = (part as Node3D).position
		water.view().bake = said
		water.view().look(water)


## Gives what is loaded of the bake the materials as they are now.
func _dress() -> void:
	if _baked != null:
		for part: Node in ([_baked] if not (_baked is CaveStreamer or cells) else _baked.get_children()):
			CaveDressing.dress(part, self)


## Bounce light and darkness for the cells (CaveGi), where VoxelGI boxes are baked for
## them (bake_cave_gi.gd) and something is drawn.
func _add_gi(streamer: CaveStreamer, cells: CaveCellIndex) -> void:
	var path: String = CaveGiBaker.index_path(self)
	if DisplayServer.get_name() == "headless" or not ResourceLoader.exists(path):
		return
	var gi := CaveGi.new()
	gi.name = "Gi"
	gi.index = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as CaveGiIndex
	gi.fresh = CaveGi.fresh_boxes(gi.index, cells)
	if gi.fresh.size() < gi.index.size():
		push_warning("CaveRock %s: %d of %d VoxelGI boxes are older than the cells and are not shown; bake them (bake_cave_gi.gd -- %s)" % [
				name, gi.index.size() - gi.fresh.size(), gi.index.size(), name])
	streamer.add_child(gi)


func _show_bake() -> void:
	if _baked != null:
		_baked.visible = not Engine.is_editor_hint() or (show_bake and not hide_bake_for_editing)
