@tool
extends RefCounted
## The cave editor's handles, drawn and dragged by the
## plugin itself over the 3D view, not as a gizmo: a gizmo of ours on a Path3D crashed
## Godot's path editor in its Select Control Points mode. On a selected CavePassage, at
## each curve point, one out to the side (its width) and one on top (its height); on a
## selected CaveRoom, one on each side of its outline's box (stretch it), one on top (its
## height) and, domed, one for the height at the walls. A press within GRAB pixels of a
## handle is ours; everything else goes on to Godot. A curve point always comes first: what would lie on one
## stands beside it, and none is shown where one looks along the way it is pulled, as heights from above (seen). A press on one of a passage's or a
## room's curve points also picks it for the inspector's Point fields (CavePassage.point,
## CaveRoom.point), ringed in white. The work is done by CavePassage and CaveRoom; one undo step a drag.

const GRAB: float = 9.0
const RADIUS: float = 6.0
## A curve point keeps the presses so near it, and our handles stand so far off it (pixels, by the editor's scale).
const POINT_GRAB: float = 10.0
const CLEAR: float = 20.0
## A handle is not shown where the view, or the line of sight to it, goes along its way more than this (the
## cosine): it cannot be pulled there.
const END_ON: float = 0.96
const WIDTH_COLOR := Color(0.3, 0.85, 1.0)
const HEIGHT_COLOR := Color(1.0, 0.85, 0.2)
const ROOM_COLOR := Color(1.0, 0.55, 0.2)
const POINT_COLOR := Color(1.0, 1.0, 1.0, 0.95)

var undo: EditorUndoRedoManager
## The editor's display scale.
var scale: float = 1.0
## The grid's step while snapping is on (metres), or 0.
var step: float = 0.0
## The passage or room whose handles are shown (null for none).
var shape: Node3D
## The handle being dragged (-1 for none) and the value it had before, for undo.
var _dragging: int = -1
var _before: Variant
## From where it was pressed to where it is without being moved aside (pixels).
var _off := Vector2.ZERO
var _hovered: int = -1
var _camera: Camera3D


func _init(undo_manager: EditorUndoRedoManager) -> void:
	undo = undo_manager


## The handles' places in global space, by id (a passage: point n's width 2n, height 2n+1;
## a room: CaveRoom.Handle).
func places() -> PackedVector3Array:
	var found := PackedVector3Array()
	if shape == null or not is_instance_valid(shape) or not shape.is_inside_tree():
		return found
	var to_global: Transform3D = shape.global_transform
	if shape is CavePassage:
		var passage := shape as CavePassage
		if passage.curve == null or passage.curve.point_count < 2:
			return found
		for n: int in passage.curve.point_count:
			var handles: Array = passage.point_handles(n)
			found.append(to_global * (handles[0] as Vector3))
			found.append(to_global * (handles[1] as Vector3))
	elif shape is CaveRoom:
		var room := shape as CaveRoom
		if room.curve == null or room.curve.point_count < 3:
			return found
		for at: Vector3 in room.handle_points():
			found.append(to_global * at)
	return found


## The curve's points in the view, and the ends of their tangents: what Godot's path editor has there to press.
func _points_seen(camera: Camera3D) -> PackedVector2Array:
	var found := PackedVector2Array()
	var path := shape as Path3D
	for n: int in path.curve.point_count:
		var point: Vector3 = path.curve.get_point_position(n)
		for off: Vector3 in [Vector3.ZERO, path.curve.get_point_in(n), path.curve.get_point_out(n)]:
			var place: Vector3 = path.global_transform * (point + off)
			if not camera.is_position_behind(place):
				found.append(camera.unproject_position(place))
	return found


## Where the handles are in the view, by id (INF: not to be seen). From straight above a passage's height lay on
## its point and took every press meant for that.
func seen(camera: Camera3D) -> PackedVector2Array:
	var found := PackedVector2Array()
	var all: PackedVector3Array = places()
	if all.is_empty():
		return found
	var points: PackedVector2Array = _points_seen(camera)
	var clear: float = CLEAR * scale
	var middle := Vector3.ZERO
	for place: Vector3 in all:
		middle += place / all.size()
	for n: int in all.size():
		var way: Vector3 = (shape.global_basis * _way(n)).normalized()
		if camera.is_position_behind(all[n]) or absf(camera.global_basis.z.dot(way)) > END_ON:
			found.append(Vector2.INF)
			continue
		var at: Vector2 = camera.unproject_position(all[n])
		if absf(camera.project_ray_normal(at).dot(way)) > END_ON:
			found.append(Vector2.INF)
			continue
		for point: Vector2 in points:
			if point.distance_to(at) < clear:
				var away: Vector2 = at - point
				if away.length() < 1.0 and not camera.is_position_behind(middle):
					away = at - camera.unproject_position(middle)
				at = point + (away.normalized() if away.length() >= 1.0 else Vector2.RIGHT) * clear
		found.append(at)
	return found


## The way a handle is pulled, in the shape's space.
func _way(id: int) -> Vector3:
	if shape is CavePassage:
		@warning_ignore("integer_division")
		return (shape as CavePassage).point_handles(id / 2)[3 + id % 2]
	return CaveRoom.HANDLE_WAYS[id]


## The handle within GRAB pixels of a point in the view, nearest first (-1 for none, or if a point of the curve
## is there).
func handle_at(camera: Camera3D, at: Vector2) -> int:
	var best: int = -1
	var best_distance: float = GRAB
	var all: PackedVector2Array = seen(camera)
	if all.is_empty():
		return -1
	for point: Vector2 in _points_seen(camera):
		if point.distance_to(at) <= POINT_GRAB * scale:
			return -1
	for n: int in all.size():
		var distance: float = all[n].distance_to(at)
		if distance <= best_distance:
			best = n
			best_distance = distance
	return best


func is_dragging() -> bool:
	return _dragging >= 0


## Handles a 3D view event; returns whether it was ours.
func input(camera: Camera3D, event: InputEvent) -> bool:
	_camera = camera
	if shape == null or not is_instance_valid(shape):
		return false
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			var picked: int = handle_at(camera, button.position)
			if picked < 0:
				_pick_point(camera, button.position)
				return false
			_dragging = picked
			_off = camera.unproject_position(places()[picked]) - button.position
			_before = _value()
			return true
		if _dragging >= 0:
			_commit()
			_dragging = -1
			return true
		return false
	var motion := event as InputEventMouseMotion
	if motion != null:
		if _dragging >= 0:
			_drag(camera, motion.position + _off)
			return true
		var hovered: int = handle_at(camera, motion.position)
		if hovered != _hovered:
			_hovered = hovered
	return false


## Draws the handles over the 3D view.
func draw(overlay: Control) -> void:
	var camera: Camera3D = _camera
	if camera == null or not is_instance_valid(camera):
		camera = EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	var path := shape as Path3D
	var chosen: int = path.get(&"point") if path != null and path.curve != null else -1
	if chosen >= 0 and chosen < path.curve.point_count:
		var place: Vector3 = path.global_transform * path.curve.get_point_position(chosen)
		if not camera.is_position_behind(place):
			overlay.draw_arc(camera.unproject_position(place), RADIUS * 2.2, 0.0, TAU, 24, POINT_COLOR, 2.0)
	var all: PackedVector2Array = seen(camera)
	for n: int in all.size():
		var at: Vector2 = all[n]
		if not at.is_finite():
			continue
		var color: Color = ROOM_COLOR if shape is CaveRoom else (WIDTH_COLOR if n % 2 == 0 else HEIGHT_COLOR)
		var radius: float = RADIUS * (1.4 if n == _hovered or n == _dragging else 1.0)
		overlay.draw_circle(at, radius + 1.5, Color(0, 0, 0, 0.8))
		overlay.draw_circle(at, radius, color)


## Picks the passage's or room's curve point within GRAB pixels for the inspector (Godot's path
## editor still gets the press, to select or drag it).
func _pick_point(camera: Camera3D, at: Vector2) -> void:
	var path := shape as Path3D
	if path == null or path.curve == null:
		return
	var best: int = -1
	var best_distance: float = GRAB * 1.5
	for n: int in path.curve.point_count:
		var place: Vector3 = path.global_transform * path.curve.get_point_position(n)
		if camera.is_position_behind(place):
			continue
		var distance: float = camera.unproject_position(place).distance_to(at)
		if distance <= best_distance:
			best = n
			best_distance = distance
	if best >= 0:
		path.set(&"point", best)


func _drag(camera: Camera3D, at: Vector2) -> void:
	var to_local: Transform3D = shape.global_transform.affine_inverse()
	var from: Vector3 = to_local * camera.project_ray_origin(at)
	var direction: Vector3 = (to_local.basis * camera.project_ray_normal(at)).normalized()
	if shape is CavePassage:
		var passage := shape as CavePassage
		var n: int = _dragging / 2
		if n < passage.curve.point_count:
			passage.set_point_size(n, passage.dragged_size(n, _dragging % 2, from, direction, step))
	elif shape is CaveRoom:
		(shape as CaveRoom).drag_handle(_dragging, from, direction, step)


func _value() -> Variant:
	if shape is CavePassage:
		var passage := shape as CavePassage
		return [PackedFloat32Array(passage.widths), PackedFloat32Array(passage.heights)]
	return (shape as CaveRoom).shape_state()


func _commit() -> void:
	if shape is CavePassage:
		var passage := shape as CavePassage
		undo.create_action("Passage size")
		undo.add_do_property(passage, &"widths", PackedFloat32Array(passage.widths))
		undo.add_do_property(passage, &"heights", PackedFloat32Array(passage.heights))
		undo.add_undo_property(passage, &"widths", _before[0])
		undo.add_undo_property(passage, &"heights", _before[1])
		undo.commit_action(false)
	elif shape is CaveRoom:
		var room := shape as CaveRoom
		undo.create_action("Room shape")
		undo.add_do_method(room, &"set_shape_state", room.shape_state())
		undo.add_undo_method(room, &"set_shape_state", _before)
		undo.commit_action(false)
