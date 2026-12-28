@tool
extends RefCounted
## The waters of the cave being edited: has what the editor shows of each
## (CaveWaterView) found anew when it is moved or set otherwise, at once, and when the shapes round it have changed and
## stayed still for a moment, as the live check waits. And drags a water's height: a CaveRoom's Water button puts one
## where the floor is pressed (press), pulled up and down till the mouse lets go; a press on one that is there pulls
## that. One undo step.

const LIVE: GDScript = preload("res://addons/cave_editor/cave_live_check.gd")
const QUIET: int = 400
## After finding one anew nothing is found for so many times as long as that took: the editor stays quick.
const RESTS: int = 2
## A new water stands so high over the floor (metres), if the room is twice that; its height goes by this without a grid.
const DEEP: float = 1.0
const FINE: float = 0.05
## Pulled, it stays so far under the roof over it (metres): one right under it is found in patches, or not at all. A
## room full to its roof is made by moving the water itself, to where the cave has air at that height.
const UNDER_ROOF: float = 0.4
## The mouse moves the height by what it goes along the upright through the water; where one looks along that, from
## above, by this share of what a metre across is in the view.
const UPRIGHT: float = 0.35

var undo: EditorUndoRedoManager
## The water whose height is being dragged, null for none.
var dragged: CaveWater
## Of each water: what it was, and the shapes round it, when it was last found (_own, LIVE.shapes_key). By its instance
## id: a scene that is closed frees its waters, and a freed node can neither be erased here nor be told to a typed loop.
var _own_were: Dictionary[int, Array] = {}
var _keys: Dictionary[int, int] = {}
## The ones whose shapes have changed since: to what key, and when.
var _changed: Dictionary[int, Array] = {}
var _next: int = 0
var _is_new: bool = false
## Between these it is pulled (heights in the cave).
var _lowest: float = -INF
var _highest: float = INF
var _from := Transform3D()
var _pressed_at := Vector2.ZERO
var _pixels := Vector2.ZERO


func _init(undo_manager: EditorUndoRedoManager) -> void:
	undo = undo_manager


static func of(rock: CaveRock) -> Array[Node]:
	return rock.find_children("*", "CaveWater", true, false) if rock != null else [] as Array[Node]


## What of a water itself decides how far it reaches.
static func _own(water: CaveWater, rock: CaveRock) -> Array:
	var said: Array = [CaveMap.to_rock(water, rock), water.lava, water.reach]
	if water is CaveRiver:
		var river := water as CaveRiver
		said.append_array([river.bed, river.depth, river.levels.duplicate(), river.carries])
	return said


## Before each picture: those that were moved or set otherwise. Returns whether any was found anew.
func follow(rock: CaveRock) -> bool:
	var now: int = Time.get_ticks_msec()
	if now < _next:
		return false
	for water: CaveWater in of(rock):
		var id: int = water.get_instance_id()
		if not _own_were.has(id) or _own_were[id] == _own(water, rock):
			continue
		_look(water, rock, Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
		_next = Time.get_ticks_msec() + (Time.get_ticks_msec() - now) * RESTS
		return true
	return false


## Now and then: new ones, and those round which the shapes have changed. One at a time.
func poll(rock: CaveRock) -> bool:
	var now: int = Time.get_ticks_msec()
	if not is_instance_valid(dragged):
		dragged = null  # its scene was closed meanwhile
	for id: int in _own_were.keys():
		if not is_instance_id_valid(id) or not (instance_from_id(id) as CaveWater).is_inside_tree():
			for list: Dictionary in [_own_were, _keys, _changed]:
				list.erase(id)
	var held: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	for water: CaveWater in of(rock):
		var view: CaveWaterView = water.view()
		var id: int = water.get_instance_id()
		if not _own_were.has(id) or view.fresh:
			_look(water, rock)
			return true
		if view.found_dragged and not held:
			_look(water, rock)
			return true
		var key: int = LIVE.shapes_key(rock, view.region)
		if key == _keys[id]:
			_changed.erase(id)
		elif not _changed.has(id) or _changed[id][0] != key:
			_changed[id] = [key, now]
		elif now - int(_changed[id][1]) >= QUIET and not held:
			view.bake = {}  # that was poured into other rock
			_look(water, rock)
			return true
	return false


func _look(water: CaveWater, rock: CaveRock, moving: bool = false) -> void:
	water.view().look(water, moving)
	water.view().fresh = false
	var id: int = water.get_instance_id()
	_own_were[id] = _own(water, rock)
	_keys[id] = LIVE.shapes_key(rock, water.view().region)
	_changed.erase(id)


## The water standing at a place of the cave's, a hand's breadth over or under it or deeper; null if there is none.
static func at_place(rock: CaveRock, at: Vector3) -> CaveWater:
	for water: CaveWater in of(rock):
		if water is CaveRiver or water.view().area <= 0.0:
			continue
		var from: Vector3 = CaveMap.to_rock(water, rock).origin
		if at.y < from.y and at.y > from.y - WaterPool.DEEPEST and _covers(water, rock, at):
			return water
	return null


static func _covers(water: CaveWater, rock: CaveRock, at: Vector3) -> bool:
	var view: CaveWaterView = water.view()
	var to_view: Transform3D = (CaveMap.to_rock(water, rock) * view.transform).affine_inverse()
	var triangles: TriangleMesh = view.mesh.generate_triangle_mesh() if view.mesh != null else null
	return triangles != null and not triangles.intersect_ray(to_view * Vector3(at.x, at.y - 0.1, at.z), Vector3.UP).is_empty()


## The mouse is pressed on a room's floor at `place` (in the room's space): the water there is dragged from now on, or a
## new one put there. `owner_`: the scene's root.
func press(camera: Camera3D, at: Vector2, room: CaveRoom, place: Vector3, step: float, owner_: Node) -> void:
	var rock: CaveRock = room._rock()
	if rock == null:
		return
	var there: Vector3 = CaveMap.to_rock(room, rock) * place
	dragged = at_place(rock, there)
	_is_new = dragged == null
	if _is_new:
		dragged = CaveWater.new()
		dragged.name = "Water"
		var up: float = minf(DEEP, (room.ceiling_at(Vector2(place.x, place.z)) - place.y) * 0.5)
		dragged.position = place + Vector3.UP * up
		room.add_child(dragged, true)
		dragged.owner = owner_
		_set_height(_stepped(there.y + up, step))
		_look(dragged, rock)
	_limit(room, rock)
	_from = dragged.transform
	_pressed_at = at
	var foot: Vector3 = rock.global_transform * there
	var middle: Vector2 = camera.unproject_position(foot)
	_pixels = camera.unproject_position(foot + Vector3.UP) - middle
	var across: float = camera.unproject_position(foot + camera.global_basis.x).distance_to(middle)
	if _pixels.length() < across * UPRIGHT:
		_pixels = Vector2(0.0, -across)


func drag(at: Vector2, step: float) -> void:
	if dragged == null or not is_instance_valid(dragged):
		dragged = null
		return
	var rock: CaveRock = dragged._cave()
	var up: float = (at - _pressed_at).dot(_pixels) / _pixels.length_squared()
	if absf(up * _pixels.length()) < 3.0:
		dragged.transform = _from
		return
	var was: float = (CaveMap.to_rock(dragged.get_parent(), rock) * _from.origin).y
	_set_height(clampf(_stepped(was + up, step), minf(_lowest, was), maxf(_highest, was)))


## How far it may be pulled: from just over the floor to a little under the roof, where it is in this room; freely if it
## is in another (it reaches here through a passage).
func _limit(room: CaveRoom, rock: CaveRock) -> void:
	_lowest = -INF
	_highest = INF
	var to_room: Transform3D = CaveMap.to_rock(room, rock).affine_inverse()
	var at: Vector3 = to_room * CaveMap.to_rock(dragged, rock).origin
	if not room.holds(at):
		return
	var q := Vector2(at.x, at.z)
	_lowest = (to_room.affine_inverse() * Vector3(at.x, room.floor_at(q) + FINE, at.z)).y
	_highest = maxf((to_room.affine_inverse() * Vector3(at.x, room.ceiling_at(q) - UNDER_ROOF, at.z)).y, _lowest)


static func _stepped(height: float, step: float) -> float:
	return snappedf(height, step if step > 0.0 else FINE)


## Its height in the cave.
func _set_height(height: float) -> void:
	var above: Transform3D = CaveMap.to_rock(dragged.get_parent(), dragged._cave())
	var at: Vector3 = above * dragged.position
	dragged.position = above.affine_inverse() * Vector3(at.x, height, at.z)


## The mouse lets go: one undo step. Returns the water if it was there before and was not moved: it was only clicked.
func let_go(owner_: Node) -> CaveWater:
	var water: CaveWater = dragged
	dragged = null
	if water == null or not is_instance_valid(water):
		return null
	if _is_new:
		var room: Node = water.get_parent()
		undo.create_action("%s in %s" % [water.name, room.name])
		undo.add_do_method(room, &"add_child", water, true)
		undo.add_do_method(water, &"set_owner", owner_)
		undo.add_do_reference(water)
		undo.add_undo_method(room, &"remove_child", water)
		undo.commit_action(false)
	elif water.transform != _from:
		undo.create_action("Water's height")
		undo.add_do_property(water, &"transform", water.transform)
		undo.add_undo_property(water, &"transform", _from)
		undo.commit_action(false)
	else:
		return water
	return null


## Esc: as it was before the press.
func give_up() -> void:
	if dragged != null and is_instance_valid(dragged):
		if _is_new:
			dragged.queue_free()
		else:
			dragged.transform = _from
	dragged = null
