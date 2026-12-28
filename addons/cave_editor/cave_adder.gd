@tool
extends RefCounted
## What the toolbar's Room and Passage buttons do: a room put down with a click, and a passage drawn by clicks along it.
##
## A click goes to the floor of the room under the mouse, or to the floor line of a passage there. Elsewhere it goes to a
## level: a room's floor as deep as the shape selected (level), a passage's first point on the ground, for a way in, and
## each one after it as deep as the one before, or on the way down from the ground, by a slope that is good to walk, till
## it is as deep as the cave's last room.
##
## A passage is there from its second point on. A click in a room or on a passage ends it, unless it has not left where
## it began yet. With Fit ends on its ends are fitted as they are put down (cave_fitter.gd). One undo step a click.

const GRID: GDScript = preload("res://addons/cave_editor/cave_grid.gd")
## How deep a room is when there is nothing to go by, and how high over the ground a way in begins (metres).
const DEEP: float = -10.0
const WAY_IN: float = 1.0
## A way in goes down so much for one metre across.
const SLOPE: float = 0.25
## A line flatter than this (down, for one across) meets a level too far off to say where.
const FLATTEST: float = 0.1
## In a room, a passage's floor line is only taken if it is so much nearer than the room's floor (metres).
const NEARER: float = 2.0
const LINE := Color(1.0, 0.65, 0.3)
const NOWHERE := Vector3(NAN, NAN, NAN)

var undo: EditorUndoRedoManager
var fitter: RefCounted
var grid: RefCounted
## The passage being drawn, null before its second point.
var way: CavePassage
## Its first point before that: where it begins (in the cave; NAN: not begun), in what (null: in the rock or on the ground), and
## in which cave. Whether it comes from the ground, and whether a point has been put outside what it began in.
var _first: Vector3 = NOWHERE
var _began_in: Node3D
var _cave_id: int = 0
var _from_ground: bool = false
var _left: bool = false


func _init(undo_manager: EditorUndoRedoManager, fitter_: RefCounted, grid_: RefCounted) -> void:
	undo = undo_manager
	fitter = fitter_
	grid = grid_


## How deep a new room's floor is (in the cave): as the room selected, as the end of the passage selected, as the cave's
## last room, or DEEP.
static func level(rock: CaveRock, selected: Node) -> float:
	if selected is CavePassage and rock.is_ancestor_of(selected) and (selected as CavePassage).curve != null and (selected as CavePassage).curve.point_count > 0:
		var curve: Curve3D = (selected as CavePassage).curve
		return (CaveMap.to_rock(selected, rock) * curve.get_point_position(curve.point_count - 1)).y
	if selected is CaveRoom and rock.is_ancestor_of(selected):
		return CaveMap.to_rock(selected, rock).origin.y
	var rooms: Array[Node] = CaveMap.shapes_of(rock, "CaveRoom")
	return CaveMap.to_rock(rooms[-1], rock).origin.y if not rooms.is_empty() else DEEP


## Where a line (from, along; in the world) meets a level of the cave, by the grid's step (0: none); NOWHERE if it hardly
## goes down or that is behind it.
static func on_level(rock: CaveRock, from: Vector3, along: Vector3, high: float, step: float = 0.0) -> Vector3:
	var to_cave: Transform3D = rock.global_transform.affine_inverse()
	var start: Vector3 = to_cave * from
	var down: Vector3 = (to_cave.basis * along).normalized()
	if down.y > -FLATTEST or start.y < high:
		return NOWHERE
	return _across(start + down * ((high - start.y) / down.y), step)


## On the grid, but as high as it was.
static func _across(at: Vector3, step: float) -> Vector3:
	return Vector3(snappedf(at.x, step), at.y, snappedf(at.z, step)) if step > 0.0 else at


## Where a click puts a passage's point: [the place in the cave (NOWHERE: nowhere), the room or passage it is in or null].
## `high`: how deep it is where there is neither. `own`: the passage being drawn, which is not one to end in.
static func aim(rock: CaveRock, from: Vector3, along: Vector3, high: float, own: CavePassage = null, step: float = 0.0) -> Array:
	var to_cave: Transform3D = rock.global_transform.affine_inverse()
	var start: Vector3 = to_cave * from
	var ahead: Vector3 = (to_cave.basis * along).normalized()
	var nearest: float = INF
	var met: Array = [NOWHERE, null]
	for node: Node in CaveMap.shapes_of(rock, "CaveRoom"):
		var room := node as CaveRoom
		var place: Transform3D = CaveMap.to_rock(room, rock)
		var at: Vector3 = room.floor_crossed(place.affine_inverse() * start, place.basis.inverse() * ahead)
		if is_nan(at.x) or start.distance_to(place * at) >= nearest:
			continue
		nearest = start.distance_to(place * at)
		var stepped: Vector3 = _across(place * at, step)
		var on_floor: Vector3 = room.floor_crossed(place.affine_inverse() * (stepped + Vector3.UP * 100.0), place.basis.inverse() * Vector3.DOWN)
		met = [place * (at if is_nan(on_floor.x) else on_floor), room]  # right by a wall: where it was clicked
	for node: Node in CaveMap.shapes_of(rock, "CavePassage"):
		var passage := node as CavePassage
		if passage == own or passage.curve == null or passage.curve.point_count < 2:
			continue
		var place: Transform3D = CaveMap.to_rock(passage, rock)
		var at: Vector3 = _on_line(passage, place.affine_inverse() * start, (place.basis.inverse() * ahead).normalized())
		if not is_nan(at.x) and start.distance_to(place * at) < nearest - (NEARER if met[1] is CaveRoom else 0.0):
			nearest = start.distance_to(place * at)
			met = [place * at, passage]
	return met if met[1] != null else [on_level(rock, from, along, high, step), null]


## The place on a passage's floor line that a line (in the passage's space) goes by, no further off than the passage is
## wide; NOWHERE if there is none.
static func _on_line(passage: CavePassage, from: Vector3, along: Vector3) -> Vector3:
	var long: float = passage.curve.get_baked_length()
	var best: float = INF
	var found: Vector3 = NOWHERE
	for k: int in ceili(long) + 1:
		var at: Vector3 = passage.curve.sample_baked(minf(k, long), true)
		var ahead: float = (at - from).dot(along)
		var off: float = at.distance_to(from + along * ahead)
		if ahead > 0.0 and off < best:
			best = off
			found = passage.curve.get_closest_point(from + along * ahead)
	return found if best < passage.width * 0.5 else NOWHERE


## A new room with its middle there, one undo step.
func add_room(rock: CaveRock, at: Vector3) -> CaveRoom:
	var room := CaveRoom.new()
	room.name = "Room"
	room.curve = CaveRoom.default_outline()
	room.position = at
	rock.add_child(room, true)
	_added(rock, room)
	return room


## The undo step for a shape that has been put under the cave.
func _added(rock: CaveRock, shape: Node3D) -> void:
	shape.owner = rock
	if undo == null:
		return
	undo.create_action("Add %s" % shape.name)
	undo.add_do_method(rock, &"add_child", shape, true)
	undo.add_do_method(shape, &"set_owner", rock)
	undo.add_do_reference(shape)
	undo.add_undo_method(rock, &"remove_child", shape)
	undo.commit_action(false)


## Is a passage begun in this cave, or drawn on?
func is_drawing(rock: CaveRock) -> bool:
	return is_instance_valid(rock) and rock.get_instance_id() == _cave_id and (_on() or not is_nan(_first.x))


## Is there a passage to go on with? One that was undone, or whose scene was closed, is not.
func _on() -> bool:
	return is_instance_valid(way) and way.is_inside_tree()


## Where a click (from, along; in the world) puts the next point, as aim() says it.
func next(rock: CaveRock, from: Vector3, along: Vector3) -> Array:
	if not is_drawing(rock):
		return aim(rock, from, along, WAY_IN, null, grid.now())
	var last: Vector3 = _last(rock)
	var met: Array = aim(rock, from, along, last.y, way if _on() else null, grid.now())
	if met[1] != null or not _from_ground:
		return met
	var lowest: float = minf(level(rock, null), last.y)
	for k: int in 4:  # how deep it is goes by how far off it is, and seen from aslant that goes by how deep it is
		if is_nan((met[0] as Vector3).x):
			break
		var far: float = Vector2(met[0].x - last.x, met[0].z - last.z).length()
		met[0] = on_level(rock, from, along, maxf(last.y - far * SLOPE, lowest), grid.now())
	return met


func _last(rock: CaveRock) -> Vector3:
	return CaveMap.to_rock(way, rock) * way.curve.get_point_position(way.curve.point_count - 1) if _on() else _first


## The passage's next point, there and in that (aim). Returns whether it ends the passage.
func add_point(rock: CaveRock, at: Vector3, inside: Node3D) -> bool:
	if not is_drawing(rock):
		clear()
		_cave_id = rock.get_instance_id()
		_first = at
		_began_in = inside
		_from_ground = inside == null
		return false
	if at.distance_to(_last(rock)) < 0.05:
		return false  # a double click
	_left = _left or inside != _began_in or inside == null
	grid.paused = true  # it is on the grid already
	if _on():
		var before: Array = CavePassage.all_states(rock)
		way.curve.add_point(CaveMap.to_rock(way, rock).affine_inverse() * at)
		fitter.settle(rock, way, grid.now())
		fitter.undo_step("Passage point", way, CavePassage.all_states(rock), before)
	else:
		way = CavePassage.new()
		way.name = "Passage"
		way.curve = Curve3D.new()
		way.curve.add_point(_first)
		way.curve.add_point(at)
		rock.add_child(way, true)
		fitter.settle(rock, way, grid.now())
		_added(rock, way)
		_first = NOWHERE
	grid.paused = false
	return inside != null and _left


## The passage is done, or left. Returns it, if there is one.
func clear() -> CavePassage:
	var drawn: CavePassage = way if _on() else null
	way = null
	_first = NOWHERE
	_began_in = null
	_left = false
	_cave_id = 0
	return drawn


## Where a click would put the room, over the 3D view.
func draw_room(overlay: Control, camera: Camera3D, rock: CaveRock, mouse: Vector2, high: float) -> void:
	var at: Vector3 = on_level(rock, camera.project_ray_origin(mouse), camera.project_ray_normal(mouse), high, grid.now())
	if is_nan(at.x):
		return
	var outline: Curve3D = CaveRoom.default_outline()
	for n: int in outline.point_count:
		GRID.line(overlay, camera, rock.global_transform * (at + outline.get_point_position(n)),
				rock.global_transform * (at + outline.get_point_position((n + 1) % outline.point_count)), LINE, 2.0)
	_write(overlay, mouse, "%s m" % snappedf(high, 0.1))


## The passage's points so far and where a click would take it, over the 3D view.
func draw_passage(overlay: Control, camera: Camera3D, rock: CaveRock, mouse: Vector2) -> void:
	var places := PackedVector3Array()
	if is_drawing(rock):
		if _on():
			for n: int in way.curve.point_count:
				places.append(way.global_transform * way.curve.get_point_position(n))
		else:
			places.append(rock.global_transform * _first)
	for place: Vector3 in places:
		_ring(overlay, camera, place)
	if not mouse.is_finite():
		return
	var met: Array = next(rock, camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	if is_nan((met[0] as Vector3).x):
		return
	var to: Vector3 = rock.global_transform * (met[0] as Vector3)
	_ring(overlay, camera, to)
	if not places.is_empty():
		GRID.line(overlay, camera, places[-1], to, LINE, 2.0)
	if met[1] != null:
		_write(overlay, mouse, "in %s" % (met[1] as Node).name)
	else:
		_write(overlay, mouse, "%s m" % snappedf((met[0] as Vector3).y, 0.1) if not places.is_empty() else "a way in, on the ground")


static func _ring(overlay: Control, camera: Camera3D, place: Vector3) -> void:
	if not camera.is_position_behind(place):
		overlay.draw_arc(camera.unproject_position(place), 7.0, 0.0, TAU, 20, LINE, 2.5)


static func _write(overlay: Control, mouse: Vector2, what: String) -> void:
	var font: Font = overlay.get_theme_default_font()
	var size: int = overlay.get_theme_default_font_size()
	overlay.draw_string_outline(font, mouse + Vector2(18, 6), what, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.8))
	overlay.draw_string(font, mouse + Vector2(18, 6), what, HORIZONTAL_ALIGNMENT_LEFT, -1, size, LINE)
