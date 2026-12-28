@tool
extends RefCounted
## Snap to grid:
## while it is on, what the mouse drags or puts down goes by steps of so many metres in the cave's space, whatever
## way its room is turned: a room's and a passage's points, dragged or added with Godot's path tools; rooms,
## passages, pillars and waters moved with its move tool, by their first point; and through cave_editor.gd our own handles
## and what is clicked into a room. An axis along which nothing was moved stays as it is, so a passage dragged from
## above keeps its height. What was drawn before is moved by nothing else.
##
## Godot does the dragging and its undo steps; they read where a thing is when it is let go of, so it only has to be
## on the grid by then. A point added is told to Godot's step after (_keep), for a redo to put it there too.

const STEPS: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0]
## Widths and heights go by the grid's step, but by no more than this.
const SIZES: float = 1.0
const MOVED: float = 0.001
const COLOR := Color(0.65, 0.85, 1.0, 0.28)
## So many lines each way are drawn at most, so far round the shape (metres).
const LINES: int = 60
const ROUND: float = 3.0

var on: bool = false
var step: float = 1.0
## Our own handles are being dragged: they go by the grid themselves.
var paused: bool = false
var _undo: EditorUndoRedoManager
## The points of the rooms and passages watched, as last seen, in their space.
var _seen: Dictionary[Path3D, PackedVector3Array] = {}
## What was selected when the button went down, and where it was.
var _held: Dictionary[Node3D, Transform3D] = {}
var _busy: bool = false


func _init(undo: EditorUndoRedoManager) -> void:
	_undo = undo


## The step (metres), 0 while it is off.
func now() -> float:
	return step if on else 0.0


## A place on the grid, by the axes along which it is elsewhere than it was.
static func placed(was: Vector3, at: Vector3, by: float) -> Vector3:
	for axis: int in 3:
		if absf(at[axis] - was[axis]) > MOVED:
			at[axis] = snappedf(at[axis], by)
	return at


## Looks after the points of these, and of no others.
func watch(paths: Array[Node]) -> void:
	for path: Path3D in _seen:
		if is_instance_valid(path) and path.curve_changed.is_connected(_on_curve_changed.bind(path)):
			path.curve_changed.disconnect(_on_curve_changed.bind(path))
	_seen.clear()
	for node: Node in paths:
		if node is CaveRoom or node is CavePassage:
			_seen[node as Path3D] = _points(node as Path3D)
			(node as Path3D).curve_changed.connect(_on_curve_changed.bind(node))


## The button went down with these selected.
func press(nodes: Array[Node]) -> void:
	_held.clear()
	for node: Node in nodes:
		if node is CaveRoom or node is CavePassage or node is CavePillar or node is CaveWater:
			_held[node as Node3D] = (node as Node3D).transform


## Before each picture.
func follow() -> void:
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_settle()
	else:
		_held.clear()


## The button comes up.
func let_go() -> void:
	_settle()
	_held.clear()


## Puts what the move tool has moved since the button went down on the grid.
func _settle() -> void:
	if not on:
		return
	for node: Node3D in _held:
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue
		var was: Transform3D = _held[node]
		if node.transform == was or not node.transform.basis.is_equal_approx(was.basis):
			continue  # not moved, or turned
		var rock: CaveRock = _rock_of(node)
		if rock == null:
			continue
		var above: Transform3D = CaveMap.to_rock(node.get_parent(), rock)
		var first: Vector3 = (node as Path3D).curve.get_point_position(0) if node is Path3D and (node as Path3D).curve != null \
				and (node as Path3D).curve.point_count > 0 else Vector3.ZERO
		var at: Vector3 = above * (node.transform * first)
		var to: Vector3 = placed(above * (was * first), at, step)
		if not to.is_equal_approx(at):
			node.position += above.basis.inverse() * (to - at)


func _on_curve_changed(path: Path3D) -> void:
	if _busy or not _seen.has(path):
		return
	var before: PackedVector3Array = _seen[path]
	var points: PackedVector3Array = _points(path)
	_seen[path] = points
	var rock: CaveRock = _rock_of(path)
	if not on or paused or rock == null or CaveMap.carrying > 0 or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	var to_rock: Transform3D = CaveMap.to_rock(path, rock)
	_busy = true
	if points.size() == before.size() + 1:
		var added: int = CavePassage._first_difference(before, points)
		var place: Vector3 = to_rock.affine_inverse() * _on_grid(path, Vector3.INF, to_rock * points[added])
		path.curve.set_point_position(added, place)
		_keep.call_deferred(path, added, place)
	elif points.size() == before.size():
		for n: int in points.size():
			if points[n] != before[n]:
				path.curve.set_point_position(n, to_rock.affine_inverse() * _on_grid(path, to_rock * before[n], to_rock * points[n]))
	_busy = false
	_seen[path] = _points(path)


## A room's points are all at its floor, wherever that is.
func _on_grid(path: Path3D, was: Vector3, at: Vector3) -> Vector3:
	var to: Vector3 = placed(was, at, step)
	return Vector3(to.x, at.y, to.z) if path is CaveRoom else to


## Has Godot's undo step that added a point put it on the grid as well.
func _keep(path: Path3D, n: int, place: Vector3) -> void:
	if _undo == null or not is_instance_valid(path):
		return
	merge(_undo, path)
	_undo.add_do_method(path.curve, &"set_point_position", n, place)
	_undo.commit_action()


## Begins an action that becomes a part of the last one done to a node's scene, for one undo of both. What is undone in
## it is undone after that one's.
static func merge(undo: EditorUndoRedoManager, node: Node) -> void:
	var history: UndoRedo = undo.get_history_undo_redo(undo.get_object_history_id(node))
	undo.create_action(history.get_current_action_name(), UndoRedo.MERGE_ALL, node)


static func _points(path: Path3D) -> PackedVector3Array:
	var found := PackedVector3Array()
	if path.curve != null:
		for n: int in path.curve.point_count:
			found.append(path.curve.get_point_position(n))
	return found


static func _rock_of(node: Node) -> CaveRock:
	while node != null and not node is CaveRock:
		node = node.get_parent()
	return node as CaveRock


## Draws the grid round a room or passage, at its floor, or at the height of the point picked.
func draw(overlay: Control, camera: Camera3D, path: Path3D) -> void:
	var rock: CaveRock = _rock_of(path) if path != null and is_instance_valid(path) else null
	if not on or rock == null or path.curve == null or path.curve.point_count == 0:
		return
	var to_rock: Transform3D = CaveMap.to_rock(path, rock)
	var box := AABB(to_rock * path.curve.get_point_position(0), Vector3.ZERO)
	for at: Vector3 in _points(path):
		box = box.expand(to_rock * at)
	var picked: int = path.get(&"point")
	var high: float = (to_rock * path.curve.get_point_position(picked if picked >= 0 and picked < path.curve.point_count else 0)).y
	box = box.grow(maxf(ROUND, step * 2.0))
	for axis: int in [0, 2]:
		var other: int = 2 - axis
		var first: int = floori(box.position[axis] / step)
		var last: int = ceili(box.end[axis] / step)
		var every: int = ceili(float(last - first) / LINES)
		for k: int in range(first, last + 1):
			if k % every != 0:
				continue
			var from := Vector3(0, high, 0)
			from[axis] = k * step
			from[other] = floorf(box.position[other] / step) * step
			var to: Vector3 = from
			to[other] = ceilf(box.end[other] / step) * step
			line(overlay, camera, rock.global_transform * from, rock.global_transform * to, COLOR, 1.0)


## A line in the world, as far as it is before the camera.
static func line(overlay: Control, camera: Camera3D, from: Vector3, to: Vector3, color: Color, wide: float) -> void:
	var near := Plane(-camera.global_basis.z, camera.global_position - camera.global_basis.z * (camera.near + 0.05))
	var off := Vector2(near.distance_to(from), near.distance_to(to))
	if maxf(off.x, off.y) <= 0.0:
		return
	if minf(off.x, off.y) < 0.0:
		var cut: Vector3 = from.lerp(to, off.x / (off.x - off.y))
		if off.x < 0.0:
			from = cut
		else:
			to = cut
	overlay.draw_line(camera.unproject_position(from), camera.unproject_position(to), color, wide)
