@tool
extends RefCounted
## Fits passages' ends to their rooms as the mouse lets go (CaveFit), while Fit ends is on:
## the end that was dragged or added, and every end that fitted before what was done, be it to its passage or to its
## room (moved, a side pulled, a corner dragged). What did not fit is left alone but for the end dragged.
##
## Whether that is on or not, the origin of each passage that was changed goes along with it (CavePassage.go_home).
##
## Both become a part of Godot's own undo step for what was done. That tells the points of the curve by the origin as it
## was: so with it every passage of the cave is put where it stood.

const GRID: GDScript = preload("res://addons/cave_editor/cave_grid.gd")

var on: bool = true
var _undo: EditorUndoRedoManager
## As the button went down: where all passages were (CavePassage.all_states); each that may have to be fitted, [its state,
## where its ends were in the cave, which of them fitted, whether it was selected]; and what the rooms selected were like.
var _before: Array = []
var _passages: Dictionary[CavePassage, Array] = {}
var _rooms: Dictionary[CaveRoom, Array] = {}


func _init(undo: EditorUndoRedoManager) -> void:
	_undo = undo


func press(rock: CaveRock, selected: Array[Node], step: float) -> void:
	_passages.clear()
	_rooms.clear()
	_before = CavePassage.all_states(rock) if rock != null else []
	if rock == null:
		return
	for node: Node in selected:
		if node is CaveRoom and (node as CaveRoom).curve != null:
			_rooms[node as CaveRoom] = _like(node as CaveRoom)
	if not on:
		return
	for node: Node in CaveMap.shapes_of(rock, "CavePassage"):
		var passage := node as CavePassage
		if passage.curve == null or passage.curve.point_count < 2:
			continue
		var mine: bool = passage in selected
		var fit: Array[bool] = [false, false]
		for which: int in 2:
			if mine or CaveFit.room_of(rock, passage, which) in _rooms:
				var state: Array = CaveFit.fitted(rock, passage, which, step)
				fit[which] = not state.is_empty() and CaveFit.is_so(passage, state)
		if mine or fit[0] or fit[1]:
			_passages[passage] = [passage.shape_state(), _ends(rock, passage), fit, mine]


## Godot has done what the button coming up does.
func let_go(rock: CaveRock, step: float) -> void:
	var room_changed: bool = false
	for room: CaveRoom in _rooms:
		if is_instance_valid(room) and room.is_inside_tree():
			room.force_update_transform()  # its passages' ends come along
			room_changed = room_changed or _rooms[room] != _like(room)
	var done: CavePassage = null
	for passage: CavePassage in _passages:
		if rock == null or not is_instance_valid(passage) or not passage.is_inside_tree() or passage.curve.point_count < 2:
			continue
		passage.force_update_transform()
		var was: Array = _passages[passage]
		var ends: PackedVector3Array = _ends(rock, passage)
		var changed: bool = not CaveFit.is_so(passage, was[0]) or not ends[0].is_equal_approx(was[1][0]) or not ends[1].is_equal_approx(was[1][1])
		var now: Array = passage.shape_state()
		for which: int in 2:
			var moved: bool = was[3] and not ends[which].is_equal_approx(was[1][which])
			if moved or (was[2][which] and (changed or room_changed)):
				_put(passage, CaveFit.fitted(rock, passage, which, step))
		if not CaveFit.is_so(passage, now):
			done = passage
	var gone_along: CavePassage = _origins_along(rock)
	done = gone_along if done == null else done
	if done != null:
		GRID.merge(_undo, done)
		_step(CavePassage.all_states(rock), _before, _rooms.keys())
	_passages.clear()
	_rooms.clear()
	_before = []


## Takes the origin of each passage that is not as it was along with it; returns one of them, or null.
func _origins_along(rock: CaveRock) -> CavePassage:
	var one: CavePassage = null
	for entry: Array in _before:
		if rock == null or not is_instance_valid(entry[0]) or not (entry[0] as CavePassage).is_inside_tree():
			continue
		var passage: CavePassage = entry[0]
		passage.force_update_transform()
		if not passage.is_as(entry[1]) and passage.go_home():
			one = passage
	return one


## Fits both ends of a passage drawn before; returns what there is to say.
func fit(rock: CaveRock, passage: CavePassage, step: float) -> String:
	var before: Array = passage.shape_state()
	var all: Array = CavePassage.all_states(rock)
	if _fit_both(rock, passage, step) == 0:
		return "%s has no end in a room, or near one's wall" % passage.name
	if CaveFit.is_so(passage, before):
		return "%s fits already" % passage.name
	passage.go_home()
	_undo.create_action("Fit %s to its rooms" % passage.name, UndoRedo.MERGE_DISABLE, passage)
	_step(CavePassage.all_states(rock), all, [])
	return ""


## Fits both ends of a passage; returns how many are in a room.
func _fit_both(rock: CaveRock, passage: CavePassage, step: float) -> int:
	var rooms: int = 0
	for round_it: int in 2:  # the second end may have moved the point the first goes by
		rooms = 0
		for which: int in 2:
			var state: Array = CaveFit.fitted(rock, passage, which, step)
			rooms += 1 if not state.is_empty() else 0
			_put(passage, state)
	return rooms


## Has a passage that was drawn on be as one is after the mouse has let go of it: its ends fitted, if that is on, and its
## origin along with it. For undo see undo_step().
func settle(rock: CaveRock, passage: CavePassage, step: float) -> void:
	if on:
		_fit_both(rock, passage, step)
	passage.go_home()


## An undo step for what has been done to a cave's passages (CavePassage.all_states).
func undo_step(what: String, passage: CavePassage, to: Array, from: Array) -> void:
	if _undo != null:
		_undo.create_action(what, UndoRedo.MERGE_DISABLE, passage)
		_step(to, from, [])


func _put(passage: CavePassage, state: Array) -> void:
	if not state.is_empty() and not CaveFit.is_so(passage, state):
		passage.set_shape_state(state)


## Ends the undo step begun. It has been done already.
func _step(to: Array, from: Array, rooms: Array) -> void:
	_undo.add_do_method(self, &"put_back", to, rooms)
	_undo.add_undo_method(self, &"put_back", from, rooms)
	_undo.commit_action(false)


## Puts all passages where they were, after what their rooms' moving does to their ends: Godot tells of that late.
func put_back(states: Array, rooms: Array) -> void:
	for room: Variant in rooms:  # a freed one cannot be told to a typed loop
		if is_instance_valid(room) and (room as CaveRoom).is_inside_tree():
			(room as CaveRoom).force_update_transform()
	CavePassage.put_back(states)


static func _ends(rock: CaveRock, passage: CavePassage) -> PackedVector3Array:
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	return PackedVector3Array([to_rock * passage.curve.get_point_position(0), to_rock * passage.curve.get_point_position(passage.curve.point_count - 1)])


static func _like(room: CaveRoom) -> Array:
	return [room.transform, room.shape_state()]
