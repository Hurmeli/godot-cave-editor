@tool
class_name CaveRoom
extends Path3D
## A room drawn as an outline: the curve, seen from above, is
## the room's outline (closed: the last point joins the first). It stays flat: in the
## editor its points and handles are put back on the floor whenever they are moved up or
## down, and tilt does nothing. Curve an edge with a point's in/out handles (shift-drag
## from the point).
##
## Joins: a CavePassage end inside the room (within its outline, from a metre under the
## floor to a metre over its height) is joined to it: when the room is moved or turned in
## the editor, the ends that were inside it go with it. Drag an end out to part them. The floor is at the node's origin, so moving the node (Godot's move and rotate
## tools) moves the room. Under a CaveRock like any other shape, applied in tree order.
##
## The outline's corners are rounded off `corner` metres (a sharp corner of the drawn
## curve as well as one made with handles), and so are the edges where the walls meet the
## roof. The roof is flat at `height`, or domed: `wall_height` at the walls, rising to
## `height` over the middle; or peaked: highest at one place, `top_x` and `top_z` off the middle,
## and lower the further from it; or ridged: highest along a line through that place, along the
## room's length or turned from it by `ridge_turn`, as rock breaks along a crack. Roughened by the
## rock's noise, the floor less.
##
## All of the following is off until it is set:
## - Each outline point can have its own floor height, wall height (the roof's height at the
##   wall there), lean and undercut (floor_heights, wall_heights, leans, undercuts). Click a
##   curve point and the inspector shows them for it (Point); the arrow beside one that has
##   been set takes the room's again. They run evenly along the wall from point to point and
##   smoothly over the room between, and follow their points when points are added or
##   deleted. Heights are over the node's origin, so raising the floor leaves the roof.
## - `lean`: the walls close in going up (a bell) or open out (a ravine). The outline is where
##   they meet the floor.
## - `undercut`: the wall's foot is cut back this far, `undercut_height` high.
## - `unevenness`: the drawn line is pushed out and in, in bays and noses some `bay_size` wide;
##   `outline_seed` picks which.
## - `floor_middle`: the floor rises to a mound in the middle (above 0) or sinks to a bowl.
## - `floor_swells`: it goes gently up and down all over, in rises and hollows some `swell_size`
##   wide; `floor_seed` picks which. Both ease to nothing at the walls.
## - CaveChannels under it cut beds into its floor.

enum Roof { FLAT, DOMED, PEAKED, RIDGED }

const COLOR := Color(0.3, 0.6, 1.0, 0.16)
const EDIT_COLOR := Color(0.3, 0.6, 1.0, 0.06)
const LINE_COLOR := Color(1.0, 0.85, 0.2, 0.9)
## Spacing of the lattice the outline's distance is read from, in metres.
const LATTICE: float = 0.5
## The lattice reaches this far outside the outline; further out the distance is a bound.
const REACH: float = 6.0
## Noise on the floor is this share of the walls'.
const FLOOR_NOISE: float = 0.25
## Points on each rounded corner.
const CORNER_STEPS: int = 6
## Bends gentler than this (in radians) are not corners: a curve drawn with handles is
## already round, and rounding each of its many little bends would only add edges.
const CORNER_TURN: float = deg_to_rad(20.0)
## The editor's preview reads the outline from a coarser lattice, reaching only this far
## outside it: quick enough to redraw while a point is dragged.
const PREVIEW_LATTICE: float = 1.0
const PREVIEW_REACH: float = 1.0
## The per-point values, in the order point_values() gives them, and their inspector names.
const LISTS: Array[StringName] = [&"floor_heights", &"wall_heights", &"leans", &"undercuts"]
const FIELDS: Array[String] = ["floor_height", "wall_height", "lean", "undercut"]
## What the lists hold for a point without a value of its own.
const NONE: float = -1000.0
## A shaft made by the editor's Shaft button (new_shaft) leaves this much rock over it, in metres,
## or comes out of the grass if there is no room for that; it is never narrower than SHAFT_WIDTH.
const SHAFT_COVER: float = 3.5
const SHAFT_WIDTH: float = 1.8
## Rock so near a crust's shape is crust, all of it and none (metres).
const CRUST_TO := Vector2(0.45, 0.9)
## Steepest lean, in degrees.
const MAX_LEAN: float = 60.0
## Straight pieces a curved edge is taken as when the points' values are spread.
const EDGE_STEPS: int = 6
## The points' values are worked out at every so many of the lattice's points, and read
## between them: they change slowly.
const SPREAD_STRIDE: int = 2
## Properties added after caves had been baked: while one is as here it is not stored, so it
## does not count in a cell's key (CaveCellBaker._state) and those bakes stay good.
const LATER: Dictionary[StringName, Variant] = {
	&"lean": 0.0, &"undercut": 0.0, &"undercut_height": 2.0,
	&"unevenness": 0.0, &"bay_size": 10.0, &"outline_seed": 1,
	&"floor_middle": 0.0, &"floor_swells": 0.0, &"swell_size": 7.0, &"floor_seed": 1,
	&"crust": false, &"top_x": 0.0, &"top_z": 0.0, &"ridge_turn": 0.0, &"ridge_winding": 1.5, &"ridge_seed": 1,
	&"floor_heights": [], &"wall_heights": [], &"leans": [], &"undercuts": [],
	&"form": CaveForm.Kind.NATURAL, &"wall_material": null, &"floor_material": null, &"roof_material": null,
}

## Natural: rounded, roughened walls. Built: somebody made it, with flat walls and sharp corners, however
## it is drawn; Corner, Roughness and Blend are not asked for then (CaveForm).
@export var form: CaveForm.Kind = CaveForm.Kind.NATURAL:
	set(value):
		form = value
		notify_property_list_changed()
		_update_preview()

## The clear height: everywhere for a flat roof, where it is highest for the others, in metres.
@export var height: float = 4.0:
	set(value):
		height = value
		_update_preview()
@export var roof: Roof = Roof.FLAT:
	set(value):
		roof = value
		notify_property_list_changed()  # the settings under Roof are for some of them only
		_update_preview()
## The roof's height at the walls when it is not flat, in metres.
@export var wall_height: float = 2.5:
	set(value):
		wall_height = value
		_update_preview()
## Radius the outline's corners and the roof's edges are rounded to, in metres.
@export_range(0.0, 6.0, 0.25) var corner: float = 1.5:
	set(value):
		corner = value
		_update_preview()
## How far the walls are pushed in and out by noise, in metres.
@export_range(0.0, 3.0, 0.05) var roughness: float = 0.6
## How softly this shape merges with what came before it, in metres.
@export_range(0.0, 5.0, 0.1) var blend: float = 1.0

## Puts rock back instead of carving air: a cliff or crag standing on the ground, or a pillar. A filled room is rock,
## not a room: the map, ports and layout check leave it out (CaveMap.shapes_of). Shapes after it in the
## tree carve into it.
@export var fill: bool = false:
	set(value):
		fill = value
		notify_property_list_changed()
## Of a filled one: cooled lava, black, with a glow in its cracks by its edges. Its walls'
## height is where the lava round it stands.
@export var crust: bool = false

@export_group("Materials")
## What its walls are of, in place of the cave's rock: any StandardMaterial3D (CaveDressing: its colour,
## picture, normal map, roughness, and UV1 scale, the pictures to a metre). Bake to see it.
@export var wall_material: BaseMaterial3D
## Its floor, in place of the cave's.
@export var floor_material: BaseMaterial3D
## Its roof; empty: as its walls.
@export var roof_material: BaseMaterial3D

@export_group("Walls")
## How far the walls lean, in degrees from upright, at points without their own: over the
## floor (above 0, a bell) or away from it (below 0, a ravine).
@export_range(-60.0, 60.0, 1.0) var lean: float = 0.0:
	set(value):
		lean = value
		_update_preview()
## How far the walls' foot is cut back, in metres, at points without their own.
@export_range(0.0, 6.0, 0.1) var undercut: float = 0.0:
	set(value):
		undercut = value
		_update_preview()
## How high over the floor the undercut reaches, in metres.
@export_range(0.5, 8.0, 0.1) var undercut_height: float = 2.0:
	set(value):
		undercut_height = value
		_update_preview()
## How far the drawn outline is pushed out and in, at most, in metres.
@export_range(0.0, 8.0, 0.1) var unevenness: float = 0.0:
	set(value):
		unevenness = value
		_update_preview()
## About how wide a bay or a nose in an uneven outline is, in metres.
@export_range(2.0, 40.0, 0.5) var bay_size: float = 10.0:
	set(value):
		bay_size = value
		_update_preview()
## Another number, other bays.
@export var outline_seed: int = 1:
	set(value):
		outline_seed = value
		_update_preview()

@export_group("Roof")
## How far from the outline's middle the roof is highest, along the node's x and z, in metres
## (peaked and ridged).
@export_range(-40.0, 40.0, 0.5, "or_less", "or_greater") var top_x: float = 0.0:
	set(value):
		top_x = value
		_update_preview()
@export_range(-40.0, 40.0, 0.5, "or_less", "or_greater") var top_z: float = 0.0:
	set(value):
		top_z = value
		_update_preview()
## How far the ridge is turned from the way the room is longest, in degrees.
@export_range(-90.0, 90.0, 1.0) var ridge_turn: float = 0.0:
	set(value):
		ridge_turn = value
		_update_preview()
## How far the ridge winds off its line, at most, in metres.
@export_range(0.0, 8.0, 0.1) var ridge_winding: float = 1.5:
	set(value):
		ridge_winding = value
		_update_preview()
## Another number, other bends.
@export var ridge_seed: int = 1:
	set(value):
		ridge_seed = value
		_update_preview()

@export_group("Floor")
## How much higher the floor is in the middle than at the walls (a mound), or lower (below 0, a
## bowl), in metres. Over what the points' own floor heights make of it.
@export_range(-10.0, 10.0, 0.1, "or_less", "or_greater") var floor_middle: float = 0.0:
	set(value):
		floor_middle = value
		_update_preview()
## How far up and down the floor goes in rises and hollows all over, at most, in metres.
@export_range(0.0, 3.0, 0.05, "or_greater") var floor_swells: float = 0.0:
	set(value):
		floor_swells = value
		_update_preview()
## About how wide a rise or a hollow is, in metres.
@export_range(2.0, 30.0, 0.5) var swell_size: float = 7.0:
	set(value):
		swell_size = value
		_update_preview()
## Another number, other rises and hollows.
@export var floor_seed: int = 1:
	set(value):
		floor_seed = value
		_update_preview()

## The floor's height at each curve point over the node's origin, in metres, in the curve's
## order (NONE or missing: 0). Stored, not shown: the inspector shows the clicked point's.
@export_storage var floor_heights: PackedFloat32Array = []:
	set(value):
		floor_heights = value
		_update_preview()
## The roof's height at the wall at each curve point over the node's origin, in metres (NONE
## or missing: height under a flat roof, wall_height under the others).
@export_storage var wall_heights: PackedFloat32Array = []:
	set(value):
		wall_heights = value
		_update_preview()
## The wall's lean at each curve point, in degrees (NONE or missing: lean).
@export_storage var leans: PackedFloat32Array = []:
	set(value):
		leans = value
		_update_preview()
## How far the wall's foot is cut back at each curve point, in metres (NONE or missing:
## undercut).
@export_storage var undercuts: PackedFloat32Array = []:
	set(value):
		undercuts = value
		_update_preview()

## The curve point whose values the inspector shows (-1 for none): set by the cave editor
## when a curve point is clicked, or in the inspector.
var point: int = -1:
	set(value):
		if value == point:
			return
		point = value
		notify_property_list_changed()
## Set by the cave editor while the room is selected: drawn faint, so Godot's curve
## handles show.
var editing: bool = false:
	set(value):
		if value == editing:
			return
		editing = value
		_update_preview()

## Meshed with sharp edges (DualContouring).
var crisp: bool:
	get:
		return form == CaveForm.Kind.BUILT
## Set by prepare() for a built one: its outline, which distance() then measures to exactly (the lattice
## would round its corners off).
var _exact := PackedVector2Array()

## Set by prepare(): from cave space to the room's, and the lattice of the outline's
## signed distance (negative inside) in the room's space, across x and z.
var _from_cave: Transform3D
var _origin := Vector2.ZERO
var _size := Vector2i.ZERO
var _lattice := PackedFloat32Array()
var _box := Rect2()
var _spacing: float = LATTICE
## The preview's materials, made once (by colour) rather than on every redraw.
static var _materials: Dictionary[Color, StandardMaterial3D] = {}
var _redraw_queued: bool = false
## The furthest any point is from the outline, inside it (where a dome is highest).
var _inradius: float = 1.0
## Set by prepare() for a room with any of the settings above it (is_shaped): at each of the
## lattice's points the outline's distance, the floor's height, the roof's and the lean's
## tangent, and how far the wall's foot is cut back.
var _shaped: bool = false
var _shape := PackedVector4Array()
var _cuts := PackedFloat32Array()
## How much further than it is the roof (x) and the floor (y) seem, straight up or down, for
## being steep at each of the lattice's points: the share of the height difference to count.
var _shares := PackedVector2Array()
var _any_cut: bool = false
## Where a peaked or ridged roof is highest, and which way the ridge runs.
var _top := Vector2.ZERO
var _ridge_way := Vector2.RIGHT
## How much higher than _shape says the floor is at each of the lattice's points (_floor_rises), or
## empty when it is nowhere; and its lowest and highest inside the walls.
var _rises := PackedFloat32Array()
var _floor_span := Vector2.ZERO
## How far the walls reach outside the outline at most, and the lowest floor and highest roof.
var _widening: float = 0.0
var _lowest: float = 0.0
var _highest: float = 0.0
## The outline's corners and the points' values at them (_read_frame), and the least and
## greatest of those.
var _frame := PackedVector2Array()
var _frame_values := PackedVector4Array()
var _least := Vector4.ZERO
var _greatest := Vector4.ZERO
## The curve's points when last seen, to tell where a point was added or deleted.
var _known_points := PackedVector3Array()
## What the lattice was last worked out for (_prepare_key), so preparing again for the
## same is free.
var _prepared_key: int = 0
var _preview: MeshInstance3D
## Where the room was in its CaveRock when last seen (editor), to carry joined ends along.
var _last_place: Transform3D
var _placed: bool = false
## Set while ensure_outline() fills an empty curve.
var _outlining: bool = false
## Set while flatten() puts the curve back on the floor.
var _flattening: bool = false


func _ready() -> void:
	if Engine.is_editor_hint():
		CaveMap.own_curve(self)
		ensure_outline()
		if not curve_changed.is_connected(_on_curve_changed):
			curve_changed.connect(_on_curve_changed)
		flatten()
		_known_points = _curve_points()
		_update_preview()
		set_notify_transform(true)
		_remember_place()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and is_inside_tree():
		var rock: CaveRock = _rock()
		if rock != null and _placed:
			var now: Transform3D = _place_in(rock)
			if not now.is_equal_approx(_last_place):
				carry_ends(rock, _last_place, now)
		_remember_place()


func _remember_place() -> void:
	var rock: CaveRock = _rock()
	_placed = rock != null
	if _placed:
		_last_place = _place_in(rock)


## The CaveRock above this room, if any.
func _rock() -> CaveRock:
	var node: Node = get_parent()
	while node != null and not node is CaveRock:
		node = node.get_parent()
	return node as CaveRock


## This room's transform in the rock's space (so moving the whole rock moves nothing).
func _place_in(rock: CaveRock) -> Transform3D:
	return rock.global_transform.affine_inverse() * global_transform


## Is a point in the room's own space inside it (the outline, a metre under the floor to a
## metre over the height)?
func holds(local: Vector3) -> bool:
	var low: float = 0.0
	var high: float = height
	if is_shaped():
		_read_frame()
		low = _values_at(Vector2(local.x, local.z)).x + minf(floor_middle, 0.0) - floor_swells
		for channel: CaveChannel in channels():
			low -= channel.depth
		high = maxf(_greatest.y, height if roof != Roof.FLAT else 0.0)
	if local.y < low - 1.0 or local.y > high + 1.0:
		return false
	var polygon: PackedVector2Array = outline()
	return not polygon.is_empty() and polygon_distance(Vector2(local.x, local.z), polygon) <= 0.0


## Moves the ends of the rock's passages that were inside the room placed at `before`
## (in the rock's space) to where the room is placed at `after`, turning their handles.
## Returns how many ends moved.
func carry_ends(rock: CaveRock, before: Transform3D, after: Transform3D) -> int:
	return CaveMap.carry_ends(rock, func(at: Vector3) -> bool: return holds(before.affine_inverse() * at),
			after * before.affine_inverse(), self)


func _on_curve_changed() -> void:
	if ensure_outline():
		return  # the points it added call this again
	flatten()
	follow_points()
	_update_preview()


## Gives the room the default outline (default_outline) if it has no curve or an empty
## one (Godot's path editor, or New Curve3D in the inspector, makes an empty open one).
## Returns whether it did.
func ensure_outline() -> bool:
	if curve == null:
		curve = default_outline()
		return true
	if curve.point_count > 0 or _outlining:
		return false
	# Each change below signals again (into _on_curve_changed): fill it once.
	_outlining = true
	var outline: Curve3D = default_outline()
	for n: int in outline.point_count:
		curve.add_point(outline.get_point_position(n))
	curve.closed = true
	_outlining = false
	return true


## Puts the curve's points and handles back on the floor (height 0). Returns whether
## anything moved.
func flatten() -> bool:
	if curve == null or _flattening:
		return false
	# Each set below signals changed, which calls this again: without the guard, a point
	# set before its handle is flat started it over and over (a stack overflow in the
	# editor while dragging a handle).
	_flattening = true
	var moved: bool = false
	for n: int in curve.point_count:
		var point: Vector3 = curve.get_point_position(n)
		var handle_in: Vector3 = curve.get_point_in(n)
		var handle_out: Vector3 = curve.get_point_out(n)
		if point.y != 0.0:
			curve.set_point_position(n, Vector3(point.x, 0.0, point.z))
			moved = true
		if handle_in.y != 0.0:
			curve.set_point_in(n, Vector3(handle_in.x, 0.0, handle_in.z))
			moved = true
		if handle_out.y != 0.0:
			curve.set_point_out(n, Vector3(handle_out.x, 0.0, handle_out.z))
			moved = true
	_flattening = false
	return moved


func _curve_points() -> PackedVector3Array:
	var found := PackedVector3Array()
	if curve != null:
		for n: int in curve.point_count:
			found.append(curve.get_point_position(n))
	return found


## Keeps the per-point values with their points when one is added or deleted: a new point
## takes the average of its neighbours' (none of its own if neither has one), a deleted one's
## entry goes. Call after the curve changes (the editor does).
func follow_points() -> void:
	var now: PackedVector3Array = _curve_points()
	var before: PackedVector3Array = _known_points
	_known_points = now
	if now.size() == before.size() + 1:
		var added: int = CavePassage._first_difference(before, now)
		if point >= added:
			point += 1
		for k: int in LISTS.size():
			var list: PackedFloat32Array = get(LISTS[k])
			if list.is_empty() or before.is_empty():
				continue
			# Between its neighbours' round the outline (the lists are still as before it came).
			var left: int = (added - 1 + before.size()) % before.size()
			var right: int = added % before.size()
			var value: float = NONE
			if has_own(left, k) or has_own(right, k):
				value = (point_value(left, k) + point_value(right, k)) * 0.5
			set(LISTS[k], CavePassage._with_inserted(list, added, value))
	elif now.size() == before.size() - 1:
		var removed: int = CavePassage._first_difference(now, before)
		if point == removed:
			point = -1
		elif point > removed:
			point -= 1
		for k: int in LISTS.size():
			var list: PackedFloat32Array = get(LISTS[k])
			if not list.is_empty():
				set(LISTS[k], CavePassage._with_removed(list, removed))


## Does curve point n have a value of its own for LISTS[k]?
func has_own(n: int, k: int) -> bool:
	var list: PackedFloat32Array = get(LISTS[k])
	return n >= 0 and n < list.size() and list[n] > NONE


## Value k (LISTS) at curve point n: its own, or the room's.
func point_value(n: int, k: int) -> float:
	return (get(LISTS[k]) as PackedFloat32Array)[n] if has_own(n, k) else _of_room(k)


func _of_room(k: int) -> float:
	return [0.0, height if roof == Roof.FLAT else minf(wall_height, height), lean, undercut][k]


## Sets one of a curve point's values (k: the index in LISTS), or with NONE takes it away; the
## list grows to every point, the others having none of their own.
func set_point_value(n: int, k: int, value: float) -> void:
	var list := PackedFloat32Array(get(LISTS[k]))
	while list.size() < curve.point_count:
		list.append(NONE)
	list[n] = value
	if Array(list).all(func(one: float) -> bool: return one <= NONE):
		list = PackedFloat32Array()
	set(LISTS[k], list)


## The inspector's Point fields: the clicked point's values (not stored: the lists are), named
## point_<n>/<field> so an undo goes back to the right point.
func _get_property_list() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if curve == null or curve.point_count == 0:
		return found
	found.append({"name": "Point", "type": TYPE_NIL, "usage": PROPERTY_USAGE_GROUP, "hint_string": ""})
	found.append({"name": "point", "type": TYPE_INT, "usage": PROPERTY_USAGE_EDITOR,
			"hint": PROPERTY_HINT_RANGE, "hint_string": "-1,%d,1" % (curve.point_count - 1)})
	if point < 0 or point >= curve.point_count:
		return found
	for k: int in FIELDS.size():
		found.append({"name": "point_%d/%s" % [point, FIELDS[k]], "type": TYPE_FLOAT,
				"usage": PROPERTY_USAGE_EDITOR, "hint": PROPERTY_HINT_RANGE, "hint_string": [
				"-20,20,0.1,or_less,or_greater,suffix:m", "0.5,30,0.1,or_greater,suffix:m",
				"-60,60,1,suffix:deg", "0,6,0.1,suffix:m"][k]})
	return found


func _validate_property(property: Dictionary) -> void:
	if LATER.has(property["name"]) and _is_as_before(property["name"]):
		property["usage"] &= ~PROPERTY_USAGE_STORAGE
	if property["name"] in CaveForm.SOFT and form != CaveForm.Kind.NATURAL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR
	if property["name"] == &"crust" and not fill:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR
	# Only what does something for the roof it has.
	if (property["name"] in [&"top_x", &"top_z"] and not _has_top()) \
			or (property["name"] in [&"ridge_turn", &"ridge_winding", &"ridge_seed"] and roof != Roof.RIDGED):
		property["usage"] &= ~PROPERTY_USAGE_EDITOR


func _is_as_before(what: StringName) -> bool:
	var value: Variant = get(what)
	return (value as PackedFloat32Array).is_empty() if value is PackedFloat32Array else value == LATER[what]


## [point, k] for a Point field's name, or [] if it is not one.
func _field(property: StringName) -> Array:
	var name_text := String(property)
	if not name_text.begins_with("point_") or not "/" in name_text:
		return []
	var parts: PackedStringArray = name_text.trim_prefix("point_").split("/")
	var k: int = FIELDS.find(parts[1])
	if k < 0 or not parts[0].is_valid_int() or curve == null:
		return []
	var n: int = parts[0].to_int()
	return [n, k] if n >= 0 and n < curve.point_count else []


func _get(property: StringName) -> Variant:
	var field: Array = _field(property)
	return point_value(field[0], field[1]) if not field.is_empty() else null


func _set(property: StringName, value: Variant) -> bool:
	var field: Array = _field(property)
	if field.is_empty():
		return false
	# The room's own value: the point goes with the room again (what the revert arrow gives).
	set_point_value(field[0], field[1], NONE if is_equal_approx(float(value), _of_room(field[1])) else float(value))
	return true


func _property_can_revert(property: StringName) -> bool:
	var field: Array = _field(property)
	return not field.is_empty() and has_own(field[0], field[1])


func _property_get_revert(property: StringName) -> Variant:
	var field: Array = _field(property)
	return _of_room(field[1]) if not field.is_empty() else null


## The cave editor's handles, in this node's space (CaveRoom.Handle order): the middle
## of the outline's box's four sides on the floor, the height over the box's middle (or where
## the roof is highest), and (unless flat) the wall height at the +x side.
enum Handle { EAST, WEST, SOUTH, NORTH, HEIGHT, WALL }
## The way each is pulled.
const HANDLE_WAYS: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD, Vector3.UP, Vector3.UP]


## The handles' places (by Handle), the wall height's not for a flat roof.
func handle_points() -> PackedVector3Array:
	var box: Rect2 = curve_box()
	var middle: Vector2 = box.get_center()
	var top: Vector2 = top_place() if _has_top() else middle
	var found := PackedVector3Array([
		Vector3(box.end.x, 0, middle.y), Vector3(box.position.x, 0, middle.y),
		Vector3(middle.x, 0, box.end.y), Vector3(middle.x, 0, box.position.y),
		Vector3(top.x, height, top.y),
	])
	if roof != Roof.FLAT:
		found.append(Vector3(box.end.x, minf(wall_height, height), middle.y))
	return found


## The box round the curve's points and handles, seen from above.
func curve_box() -> Rect2:
	var box := Rect2()
	for n: int in curve.point_count:
		var p: Vector3 = curve.get_point_position(n)
		for at: Vector3 in [p, p + curve.get_point_in(n), p + curve.get_point_out(n)]:
			var flat := Vector2(at.x, at.z)
			box = Rect2(flat, Vector2.ZERO) if n == 0 and at == p else box.expand(flat)
	return box


## What dragging a handle to a ray (in this node's space) does: a side handle stretches
## the outline (the other side stays), the top ones set the heights. With a `step` the side goes to a line of
## the cave's grid, and heights go by it (by a metre at most). Changes the room.
func drag_handle(which: int, ray_from: Vector3, ray_dir: Vector3, step: float = 0.0) -> void:
	var at: Vector3 = handle_points()[which]
	var axis: Vector3 = HANDLE_WAYS[which]
	var closest: PackedVector3Array = Geometry3D.get_closest_points_between_segments(
			at - axis * 1000.0, at + axis * 1000.0, ray_from, ray_from + ray_dir * 4000.0)
	var to: Vector3 = closest[0]
	var by: float = minf(step, 1.0) if step > 0.0 else 0.1
	if step > 0.0 and axis != Vector3.UP and _rock() != null:
		var to_rock: Transform3D = CaveMap.to_rock(self, _rock())
		var way: Vector3 = (to_rock.basis * axis).normalized()
		var along: int = way.abs().max_axis_index()
		if absf(way[along]) > 0.999:  # a room turned askew has no side along the grid
			var place: Vector3 = to_rock * to
			place[along] = snappedf(place[along], step)
			to = to_rock.affine_inverse() * place
	match which:
		Handle.HEIGHT:
			height = maxf(snappedf(to.y, by), 1.5)
		Handle.WALL:
			wall_height = clampf(snappedf(to.y, by), 1.0, height)
		_:
			var box: Rect2 = curve_box()
			match which:
				Handle.EAST:
					stretch(0, box.position.x, box.end.x, maxf(to.x, box.position.x + 2.0))
				Handle.WEST:
					stretch(0, box.end.x, box.position.x, minf(to.x, box.end.x - 2.0))
				Handle.SOUTH:
					stretch(2, box.position.y, box.end.y, maxf(to.z, box.position.y + 2.0))
				Handle.NORTH:
					stretch(2, box.end.y, box.position.y, minf(to.z, box.end.y - 2.0))


## Stretches the curve along x (axis 0) or z (2): what was at `edge` goes to `to`, what was
## at `anchor` stays; points and handles alike.
func stretch(axis: int, anchor: float, edge: float, to: float) -> void:
	if is_equal_approx(edge, anchor):
		return
	var factor: float = (to - anchor) / (edge - anchor)
	for n: int in curve.point_count:
		var p: Vector3 = curve.get_point_position(n)
		p[axis] = anchor + (p[axis] - anchor) * factor
		var handle_in: Vector3 = curve.get_point_in(n)
		var handle_out: Vector3 = curve.get_point_out(n)
		handle_in[axis] *= factor
		handle_out[axis] *= factor
		curve.set_point_position(n, p)
		curve.set_point_in(n, handle_in)
		curve.set_point_out(n, handle_out)


## The room's shape as a value, for undo: [positions, ins, outs, height, wall_height].
func shape_state() -> Array:
	var positions := PackedVector3Array()
	var ins := PackedVector3Array()
	var outs := PackedVector3Array()
	for n: int in curve.point_count:
		positions.append(curve.get_point_position(n))
		ins.append(curve.get_point_in(n))
		outs.append(curve.get_point_out(n))
	return [positions, ins, outs, height, wall_height]


## Puts back a shape_state() (same number of points).
func set_shape_state(state: Array) -> void:
	var positions: PackedVector3Array = state[0]
	for n: int in mini(positions.size(), curve.point_count):
		curve.set_point_position(n, positions[n])
		curve.set_point_in(n, (state[1] as PackedVector3Array)[n])
		curve.set_point_out(n, (state[2] as PackedVector3Array)[n])
	height = state[3]
	wall_height = state[4]


## A rectangle 12 by 10 m round the origin: what a new room starts as.
static func default_outline() -> Curve3D:
	var outline := Curve3D.new()
	for point: Vector3 in [Vector3(-6, 0, -5), Vector3(6, 0, -5), Vector3(6, 0, 5), Vector3(-6, 0, 5)]:
		outline.add_point(point)
	outline.closed = true
	return outline


## The outline seen from above, in the room's space, its corners rounded: the curve's
## points where it bends (straight runs as one edge), then each corner cut by an arc of
## `corner` (less where the edges beside it are short), and the whole pushed in and out by
## `unevenness`.
func outline() -> PackedVector2Array:
	var flat := PackedVector2Array()
	if curve == null or curve.point_count < 3:
		return flat
	# An open curve is closed by a straight edge from its last point to its first.
	for point: Vector3 in curve.tessellate(5, 3.0):
		var p := Vector2(point.x, point.z)
		if flat.is_empty() or not flat[flat.size() - 1].is_equal_approx(p):
			flat.append(p)
	if flat.size() > 2 and flat[0].is_equal_approx(flat[flat.size() - 1]):
		flat.remove_at(flat.size() - 1)
	if flat.size() < 3:
		return PackedVector2Array()
	return CaveOutline.pushed(round_corners(flat, 0.0 if crisp else corner), unevenness, bay_size, outline_seed)


## The channels cut into its floor: the CaveChannels under it.
func channels() -> Array[CaveChannel]:
	var found: Array[CaveChannel] = []
	for node: Node in get_children():
		if node is CaveChannel:
			found.append(node)
	return found


## What a cell's bake depends on besides what is stored in this node (CaveCellBaker._state): the
## channels. Empty without any, and then not in the key.
func bake_state() -> Array:
	return channels().map(func(channel: CaveChannel) -> Array: return channel.state())


## Is the roof highest at a place or along a line that is set (top_x, top_z)?
func _has_top() -> bool:
	return roof == Roof.PEAKED or roof == Roof.RIDGED


## Where that is, in the room's space (x, z).
func top_place() -> Vector2:
	var polygon: PackedVector2Array = outline()
	return Vector2(top_x, top_z) + (CaveRoof.middle_and_length(polygon)[0] if not polygon.is_empty() else Vector2.ZERO)


## Has the room anything a plain one (level floor, upright walls, one height at the walls, a flat
## or domed roof) has not? An uneven outline alone is still plain.
func is_shaped() -> bool:
	if _has_top() or lean != 0.0 or undercut > 0.0 or floor_middle != 0.0 or floor_swells > 0.0 or not channels().is_empty():
		return true
	for k: int in LISTS.size():
		if not (get(LISTS[k]) as PackedFloat32Array).is_empty():
			return true
	return false


## The values at curve point n, as they are spread: the floor's height, the roof's at the wall,
## the lean's tangent, how far the foot is cut back.
func _spread_values(n: int) -> Vector4:
	return Vector4(point_value(n, 0), point_value(n, 1),
			tan(deg_to_rad(clampf(point_value(n, 2), -MAX_LEAN, MAX_LEAN))), maxf(point_value(n, 3), 0.0))


## Reads the drawn outline (before its corners are rounded and it is made uneven) with the
## points' values along it, for _values_at().
func _read_frame() -> void:
	_frame = PackedVector2Array()
	_frame_values = PackedVector4Array()
	if curve == null or curve.point_count < 3:
		return
	var count: int = curve.point_count
	for n: int in count:
		var next: int = (n + 1) % count
		var a: Vector3 = curve.get_point_position(n)
		var b: Vector3 = curve.get_point_position(next)
		var a_out: Vector3 = a + curve.get_point_out(n)
		var b_in: Vector3 = b + curve.get_point_in(next)
		var here: Vector4 = _spread_values(n)
		_frame.append(Vector2(a.x, a.z))
		_frame_values.append(here)
		if (a_out == a and b_in == b) or (next == 0 and not curve.closed):
			continue  # a straight edge
		var along := PackedVector2Array([Vector2(a.x, a.z)])
		var lengths := PackedFloat32Array([0.0])
		for k: int in range(1, EDGE_STEPS + 1):
			var at: Vector3 = a.bezier_interpolate(a_out, b_in, b, float(k) / EDGE_STEPS)
			along.append(Vector2(at.x, at.z))
			lengths.append(lengths[k - 1] + along[k].distance_to(along[k - 1]))
		for k: int in range(1, EDGE_STEPS):
			_frame.append(along[k])
			_frame_values.append(here.lerp(_spread_values(next), lengths[k] / maxf(lengths[EDGE_STEPS], 1e-6)))
	_least = _frame_values[0]
	_greatest = _frame_values[0]
	for value: Vector4 in _frame_values:
		_least = _least.min(value)
		_greatest = _greatest.max(value)


## The points' values (_spread_values) at a place in the room: the heights spread over it, the
## lean and the undercut those of the walls near it. Call _read_frame() first.
func _values_at(q: Vector2) -> Vector4:
	if _frame.is_empty():
		return Vector4(0.0, height, 0.0, 0.0)
	var heights: Vector4 = _least
	if _least.x != _greatest.x or _least.y != _greatest.y:
		heights = CaveOutline.spread(q, _frame, _frame_values).clamp(_least, _greatest)
	var walls: Vector4 = _least
	if _least.z != _greatest.z or _least.w != _greatest.w:
		walls = CaveOutline.nearby(q, _frame, _frame_values)
	return Vector4(heights.x, heights.y, walls.z, walls.w)


## The polygon with each corner replaced by a curve of the given radius (where the edges
## beside it allow: at most half of each).
static func round_corners(polygon: PackedVector2Array, radius: float) -> PackedVector2Array:
	if radius <= 0.0:
		return polygon
	var rounded := PackedVector2Array()
	var count: int = polygon.size()
	for n: int in count:
		var at: Vector2 = polygon[n]
		var before: Vector2 = polygon[(n + count - 1) % count]
		var after: Vector2 = polygon[(n + 1) % count]
		var to_before: Vector2 = before - at
		var to_after: Vector2 = after - at
		var angle: float = to_before.angle_to(to_after)
		var half: float = absf(angle) * 0.5
		if half < 0.01 or PI - absf(angle) < CORNER_TURN:
			rounded.append(at)  # doubled back, or hardly a bend
			continue
		var reach: float = minf(radius / tan(half), 0.5 * minf(to_before.length(), to_after.length()))
		var start: Vector2 = at + to_before.normalized() * reach
		var end: Vector2 = at + to_after.normalized() * reach
		for k: int in CORNER_STEPS + 1:
			var t: float = float(k) / CORNER_STEPS
			# A quadratic curve with the corner as its control point: tangent to both edges.
			rounded.append(start.lerp(at, t).lerp(at.lerp(end, t), t))
	return rounded


## Signed distance in 2D from a point to a polygon's edge, negative inside.
static func polygon_distance(p: Vector2, polygon: PackedVector2Array) -> float:
	var best: float = INF
	var inside: bool = false
	var count: int = polygon.size()
	var j: int = count - 1
	for i: int in count:
		var a: Vector2 = polygon[j]
		var b: Vector2 = polygon[i]
		var ab: Vector2 = b - a
		var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		best = minf(best, p.distance_squared_to(a + ab * t))
		if (b.y > p.y) != (a.y > p.y) and p.x < a.x + (p.y - a.y) / (b.y - a.y) * ab.x:
			inside = not inside
		j = i
	return -sqrt(best) if inside else sqrt(best)


## Called by the baker before sampling, with this node's transform in the CaveRock's space.
## The lattice is `spacing` apart and reaches `reach` outside the outline.
func prepare(to_cave: Transform3D, spacing: float = LATTICE, reach: float = REACH) -> void:
	var key: int = _prepare_key(to_cave, spacing, reach)
	if key == _prepared_key:
		return  # the same as last time: the lattice is still right
	_prepared_key = key
	_spacing = spacing
	_from_cave = to_cave.affine_inverse()
	_lattice.clear()
	_shape.clear()
	_cuts.clear()
	_shares.clear()
	_rises.clear()
	_size = Vector2i.ZERO
	_shaped = is_shaped()
	_any_cut = false
	_widening = 0.0
	var polygon: PackedVector2Array = outline()
	_exact = polygon if crisp else PackedVector2Array()
	if polygon.is_empty():
		return
	if _shaped:
		_read_frame()
		for p: Vector2 in polygon:
			var values: Vector4 = _values_at(p)
			_widening = maxf(_widening, values.w - minf(values.z, 0.0) * maxf(values.y - values.x, 0.0))
		reach += _widening
	if _has_top():
		var lies: PackedVector2Array = CaveRoof.middle_and_length(polygon)
		_top = lies[0] + Vector2(top_x, top_z)
		_ridge_way = lies[1].rotated(deg_to_rad(ridge_turn))
	var low: Vector2 = polygon[0]
	var high: Vector2 = polygon[0]
	for p: Vector2 in polygon:
		low = low.min(p)
		high = high.max(p)
	_box = Rect2(low, high - low)
	_origin = ((low - Vector2.ONE * reach) / spacing).floor() * spacing
	_size = Vector2i(((high + Vector2.ONE * reach - _origin) / spacing).ceil()) + Vector2i.ONE
	_lattice.resize(_size.x * _size.y)
	_inradius = spacing
	for k: int in _size.y:
		for i: int in _size.x:
			var d: float = polygon_distance(_origin + Vector2(i, k) * spacing, polygon)
			_lattice[i + k * _size.x] = d
			_inradius = maxf(_inradius, -d)
	if _shaped:
		_spread_shape()


## Fills _shape and _cuts at the lattice's points (_lattice is worked out).
func _spread_shape() -> void:
	# The points' values, every SPREAD_STRIDE of the lattice's points.
	var coarse_size: Vector2i = Vector2i(ceili(float(_size.x - 1) / SPREAD_STRIDE), ceili(float(_size.y - 1) / SPREAD_STRIDE)) + Vector2i.ONE
	var coarse := PackedVector4Array()
	for k: int in coarse_size.y:
		for i: int in coarse_size.x:
			coarse.append(_values_at(_origin + Vector2(i, k) * _spacing * SPREAD_STRIDE))
	_any_cut = _greatest.w > 0.0
	_lowest = INF
	_highest = -INF
	_shape.resize(_lattice.size())
	if _any_cut:
		_cuts.resize(_lattice.size())
	var inside := PackedFloat32Array()  # how far inside the walls' tops, wherever leaning has brought them
	inside.resize(_lattice.size() if _has_top() else 0)
	for k: int in _size.y:
		var row: int = mini(k / SPREAD_STRIDE, coarse_size.y - 2)
		var down: float = float(k) / SPREAD_STRIDE - row
		for i: int in _size.x:
			var column: int = mini(i / SPREAD_STRIDE, coarse_size.x - 2)
			var right: float = float(i) / SPREAD_STRIDE - column
			var base: int = column + row * coarse_size.x
			var values: Vector4 = coarse[base].lerp(coarse[base + 1], right).lerp(
					coarse[base + coarse_size.x].lerp(coarse[base + coarse_size.x + 1], right), down)
			var n: int = i + k * _size.x
			var top: float = values.y
			if roof == Roof.DOMED:
				# From the walls' tops, wherever leaning has brought them.
				var moved: float = values.z * maxf(top - values.x, 0.0)
				var share: float = clampf(-(_lattice[n] + moved) / maxf(_inradius - moved, _spacing), 0.0, 1.0)
				top = lerpf(top, maxf(height, top), 1.0 - (1.0 - share) * (1.0 - share))
			elif _has_top():
				inside[n] = -(_lattice[n] + values.z * maxf(top - values.x, 0.0))
			_shape[n] = Vector4(_lattice[n], values.x, top, values.z)
			if _any_cut:
				_cuts[n] = values.w
			if _lattice[n] <= _widening:
				_lowest = minf(_lowest, values.x)
				_highest = maxf(_highest, top)
	if _has_top():
		var shares: PackedFloat32Array = CaveRoof.peak(inside, _size, _origin, _spacing, _top) if roof == Roof.PEAKED \
				else CaveRoof.ridge(inside, _size, _origin, _spacing, _top, _ridge_way, ridge_winding, ridge_seed)
		for n: int in _shape.size():
			_shape[n].z = lerpf(_shape[n].z, maxf(height, _shape[n].z), shares[n])
			if _lattice[n] <= _widening:
				_highest = maxf(_highest, _shape[n].z)
	_rises = _floor_rises()
	_floor_span = Vector2(INF, -INF)
	for n: int in _lattice.size():
		if _lattice[n] <= 0.0:
			var level: float = _shape[n].y + _rise(n)
			_floor_span = Vector2(minf(_floor_span.x, level), maxf(_floor_span.y, level))
	_lowest = minf(_lowest, _floor_span.x)
	_shares.resize(_lattice.size())
	for k: int in _size.y:
		for i: int in _size.x:
			var east: int = mini(i + 1, _size.x - 1) + k * _size.x
			var west: int = maxi(i - 1, 0) + k * _size.x
			var south: int = i + mini(k + 1, _size.y - 1) * _size.x
			var north: int = i + maxi(k - 1, 0) * _size.x
			var by_x: Vector4 = _shape[east] - _shape[west]
			var by_z: Vector4 = _shape[south] - _shape[north]
			if not _rises.is_empty():
				by_x.y += _rises[east] - _rises[west]
				by_z.y += _rises[south] - _rises[north]
			var steep := Vector2(Vector2(by_x.z, by_z.z).length(), Vector2(by_x.y, by_z.y).length()) / (2.0 * _spacing)
			_shares[i + k * _size.x] = Vector2(1.0 / sqrt(1.0 + steep.x * steep.x), 1.0 / sqrt(1.0 + steep.y * steep.y))


## How much higher than _shape says the floor is at each of the lattice's points: the mound or
## bowl, the swells and then the channels, cut into what those make. Empty for none.
func _floor_rises() -> PackedFloat32Array:
	var cuts: Array[CaveChannel] = channels()
	if floor_middle == 0.0 and floor_swells <= 0.0 and cuts.is_empty():
		return PackedFloat32Array()
	var found: PackedFloat32Array = CaveFloor.rises(_lattice, _size, _origin, _spacing, _inradius,
			floor_middle, floor_swells, swell_size, floor_seed)
	if not cuts.is_empty():
		var floors := PackedFloat32Array()
		floors.resize(found.size())
		for n: int in found.size():
			floors[n] = _shape[n].y + found[n]
		for channel: CaveChannel in cuts:
			floors = channel.cut(floors, _size, _origin, _spacing)
		for n: int in found.size():
			found[n] = floors[n] - _shape[n].y
	return found


func _rise(n: int) -> float:
	return 0.0 if _rises.is_empty() else _rises[n]


## A hash of everything the lattice depends on: the place, spacing and reach, the corners,
## the curve's points and handles, and what a shaped room's points are given.
func _prepare_key(to_cave: Transform3D, spacing: float, reach: float) -> int:
	var points: Array = []
	if curve != null:
		for n: int in curve.point_count:
			points.append([curve.get_point_position(n), curve.get_point_in(n), curve.get_point_out(n)])
	return hash([to_cave, spacing, reach, corner, curve.closed if curve != null else false, points,
			unevenness, bay_size, outline_seed, form,
			[height, wall_height, roof, lean, undercut, floor_heights, wall_heights, leans, undercuts,
			floor_middle, floor_swells, swell_size, floor_seed, bake_state(),
			top_x, top_z, ridge_turn, ridge_winding, ridge_seed] if is_shaped() else []])


## Signed distance from a point in the room's space (x, z) to the outline, negative inside.
func outline_distance(q: Vector2) -> float:
	if _lattice.is_empty():
		return INF
	var g: Vector2 = (q - _origin) / _spacing
	var at := Vector2i(g.floor())
	if at.x < 0 or at.y < 0 or at.x >= _size.x - 1 or at.y >= _size.y - 1:
		# Outside the lattice: no nearer than the lattice's edge.
		var gap: Vector2 = (_box.position - q).max(q - _box.end).max(Vector2.ZERO)
		return maxf(gap.length(), REACH)
	var t: Vector2 = g - Vector2(at)
	var base: int = at.x + at.y * _size.x
	return lerpf(lerpf(_lattice[base], _lattice[base + 1], t.x),
			lerpf(_lattice[base + _size.x], _lattice[base + _size.x + 1], t.x), t.y)


## Is a cave-space point over the room's floor (inside the outline), and how high is the
## floor there? Returns the floor's height in cave space, or NAN outside. Call prepare()
## first.
func floor_under(p: Vector3) -> float:
	var local: Vector3 = _from_cave * p
	if outline_distance(Vector2(local.x, local.z)) > 0.0:
		return NAN
	return (_from_cave.affine_inverse() * Vector3(local.x, floor_at(Vector2(local.x, local.z)), local.z)).y


## The floor's height over the node's origin at a place in the room's space (x, z). Call
## prepare() first.
func floor_at(q: Vector2) -> float:
	return _shape_at(q).y + _rise_at(q) if _shaped else 0.0


## _rises at a place in the room's space, the lattice's edge outside it.
func _rise_at(q: Vector2) -> float:
	if _rises.is_empty():
		return 0.0
	var g: Vector2 = ((q - _origin) / _spacing).clamp(Vector2.ZERO, Vector2(_size) - Vector2(1.001, 1.001))
	var at := Vector2i(g.floor())
	var t: Vector2 = g - Vector2(at)
	var base: int = at.x + at.y * _size.x
	return lerpf(lerpf(_rises[base], _rises[base + 1], t.x), lerpf(_rises[base + _size.x], _rises[base + _size.x + 1], t.x), t.y)


## The roof's height over the node's origin at a place in the room's space: under walls that
## lean in, where they close if that is lower. Call prepare() first.
func ceiling_at(q: Vector2) -> float:
	if not _shaped:
		return roof_at(outline_distance(q))
	return _ceiling_of(_shape_at(q))


## The floor's height and the roof's over the node's origin where the room is open at a place in
## its space, or NAN where it is not: under walls leaning in up to them, over walls leaning out
## down to them (an undercut does not count). Call prepare() first.
func open_span(q: Vector2) -> Vector2:
	var shape := Vector4(outline_distance(q), 0.0, 0.0, 0.0)
	if shape.x > _widening:
		return Vector2(NAN, NAN)
	if _shaped:
		shape = _shape_at(q)
	else:
		shape.z = roof_at(shape.x)
	var low: float = shape.y + (_rise_at(q) if _shaped else 0.0)
	if shape.x > 0.0:
		low = shape.y + shape.x / -shape.w if shape.w < -0.001 else INF
	var high: float = _ceiling_of(shape)
	return Vector2(low, high) if high - low > 0.3 else Vector2(NAN, NAN)


## How far a point in the room's space is outside its walls at its own height, level (negative
## inside; an undercut does not count). Call prepare() first.
func wall_distance(local: Vector3) -> float:
	var q := Vector2(local.x, local.z)
	var here: float = outline_distance(q)
	if not _shaped or here > _widening:
		return here
	var shape: Vector4 = _shape_at(q)
	return here + shape.w * clampf(local.y - shape.y, 0.0, maxf(shape.z - shape.y, 0.0))


## Where a ray (from, along; the room's space) meets the room's floor inside its outline, or a
## point of NANs: where the cave editor's Pillars button puts one. Prepares the room as the
## preview does.
func floor_hit(from: Vector3, along: Vector3) -> Vector3:
	prepare(Transform3D.IDENTITY, PREVIEW_LATTICE, PREVIEW_REACH)
	if along.y < -1e-4 and not _lattice.is_empty():
		# Down from the highest floor to the lowest, by steps of a quarter of a metre across.
		var top: float = maxf(_floor_span.y, 0.0) if _shaped else 0.0
		var bottom: float = minf(_floor_span.x, 0.0) if _shaped else 0.0
		var first: float = maxf((top - from.y) / along.y, 0.0)
		var last: float = (bottom - from.y) / along.y
		var steps: int = clampi(ceili((last - first) * along.length() / 0.25), 1, 2000)
		for k: int in steps + 1 if last >= 0.0 else 0:
			var at: Vector3 = from + along * lerpf(first, last, float(k) / steps)
			var q := Vector2(at.x, at.z)
			if at.y <= floor_at(q) + 1e-3 and outline_distance(q) <= 0.0:
				return Vector3(at.x, floor_at(q), at.z)
	return Vector3(NAN, NAN, NAN)


## Where a line (from, along; the room's space) goes through the floor inside the outline, or a point of NANs: for
## picking the room by a click (CavePick), whose preview has no level floor and a gap by its walls. Unlike floor_hit()
## it leaves what prepare() worked out alone, which the live check may be reading; swells and channels do not count.
func floor_crossed(from: Vector3, along: Vector3) -> Vector3:
	if absf(along.y) > 1e-4:
		var shaped: bool = is_shaped()
		if shaped:
			_read_frame()
		var level: float = 0.0
		var far: float = -from.y / along.y
		for k: int in 6 if shaped else 0:  # to the floor's height there, and there again
			level = _values_at(Vector2(from.x + along.x * far, from.z + along.z * far)).x
			far = (level - from.y) / along.y
		var at: Vector3 = from + along * far
		var polygon: PackedVector2Array = outline()
		if far >= 0.0 and not polygon.is_empty() and polygon_distance(Vector2(at.x, at.z), polygon) <= 0.0:
			return at
	return Vector3(NAN, NAN, NAN)


## A new pillar (not added yet) for this room at a place on its floor, in its space: of a size
## to suit the room, no two alike; in a built one a built pillar, all alike and square to its longest wall.
func new_pillar(at: Vector3, rng: RandomNumberGenerator) -> CavePillar:
	prepare(Transform3D.IDENTITY, PREVIEW_LATTICE, PREVIEW_REACH)
	var pillar: CavePillar
	if form == CaveForm.Kind.BUILT:
		var round_it: PackedVector2Array = outline()
		var longest := Vector2.ZERO
		for n: int in round_it.size():
			var wall: Vector2 = round_it[(n + 1) % round_it.size()] - round_it[n]
			longest = wall if wall.length() > longest.length() + 0.01 else longest
		pillar = CavePillar.plain(_inradius, wrapf(-longest.angle(), -PI / 4.0, PI / 4.0))
	else:
		pillar = CavePillar.rolled(rng, _inradius)
	pillar.position = at
	return pillar


## A new shaft (not added yet) going up from this room's roof over a place on its floor, in its
## space: a passage like any other, wide where it opens and narrower further up, winding a little,
## no two alike. It ends in rock or, close under the grass, out of it.
func new_shaft(at: Vector3, rng: RandomNumberGenerator) -> CavePassage:
	prepare(Transform3D.IDENTITY, PREVIEW_LATTICE, PREVIEW_REACH)
	var wide: float = clampf(_inradius * rng.randf_range(0.25, 0.4), 2.0, 5.0)
	var high: float = wide * rng.randf_range(1.0, 1.5)
	# From under the lowest of the roof round its mouth, so that its end is not seen.
	var roof_there: float = ceiling_at(Vector2(at.x, at.z))
	var from: float = roof_there
	for k: int in 8:
		var q := Vector2(at.x, at.z) + Vector2.from_angle(TAU * k / 8) * high * 0.5
		if outline_distance(q) < 0.0:
			from = minf(from, ceiling_at(q))
	from = maxf(from - 0.5, floor_at(Vector2(at.x, at.z)) + 1.0)
	var rise: float = rng.randf_range(7.0, 14.0)
	var rock: CaveRock = _rock()
	if rock != null:
		var deep: float = -(CaveMap.to_rock(self, rock) * Vector3(at.x, roof_there, at.z)).y
		rise = deep + 2.5 if deep < SHAFT_COVER * 2.0 else minf(rise, deep - SHAFT_COVER)
	var top := Vector3(at.x, roof_there + rise, at.z)
	var lean: Vector2 = Vector2.from_angle(rng.randf_range(-PI, PI)) * tan(deg_to_rad(rng.randf_range(2.0, 10.0)))
	var way := CavePassage.new()
	way.name = "Shaft"
	way.curve = Curve3D.new()
	way.widths = PackedFloat32Array()
	way.heights = PackedFloat32Array()
	var count: int = maxi(ceili((top.y - from) / 4.0), 2)
	for k: int in count + 1:
		var share: float = float(k) / count
		var up: float = lerpf(0.0, top.y - from, share)
		var aside: Vector2 = lean * up
		if k > 0:
			aside += Vector2.from_angle(rng.randf_range(-PI, PI)) * wide * rng.randf_range(0.05, 0.2)
		var handle := Vector3(lean.x, 1.0, lean.y) * (top.y - from) / count / 3.0
		way.curve.add_point(Vector3(at.x + aside.x, from + up, at.z + aside.y), -handle, handle)
		var left: float = 1.3 if k == 0 else lerpf(1.0, 0.65, share) * rng.randf_range(0.85, 1.15)
		way.widths.append(snappedf(maxf(wide * left, SHAFT_WIDTH), 0.1))
		way.heights.append(snappedf(maxf(high * left, SHAFT_WIDTH), 0.1))
	way.width = snappedf(wide, 0.1)
	way.height = snappedf(high, 0.1)
	way.roughness = roughness
	way.blend = blend
	return way


static func _ceiling_of(shape: Vector4) -> float:
	if shape.w > 0.001:
		return minf(shape.z, shape.y + maxf(-shape.x, 0.0) / shape.w)
	return shape.z


## _shape at a place in the room's space, the lattice's edge outside it.
func _shape_at(q: Vector2) -> Vector4:
	if _shape.is_empty():
		return Vector4(INF, 0.0, height, 0.0)
	var g: Vector2 = ((q - _origin) / _spacing).clamp(Vector2.ZERO, Vector2(_size) - Vector2(1.001, 1.001))
	var at := Vector2i(g.floor())
	var t: Vector2 = g - Vector2(at)
	var base: int = at.x + at.y * _size.x
	return _shape[base].lerp(_shape[base + 1], t.x).lerp(_shape[base + _size.x].lerp(_shape[base + _size.x + 1], t.x), t.y)


## The clear height over the middle (middle()), in metres. Call prepare() first.
func clear_height() -> float:
	if not _shaped:
		return height
	var local: Vector3 = _from_cave * middle()
	return ceiling_at(Vector2(local.x, local.z)) - local.y


## The clear height over a place on the room's floor (cave space), in metres. Call prepare()
## first.
func clear_height_at(at: Vector3) -> float:
	var local: Vector3 = _from_cave * at
	var q := Vector2(local.x, local.z)
	return ceiling_at(q) - floor_at(q)


## Where a shaped room is steep or low, a metre and more inside its walls, in cave space:
## {steepest: degrees, steepest_at, lowest: the least clear height, lowest_at}; empty for a
## plain room. Call prepare() first.
func extremes() -> Dictionary:
	if not _shaped or _shape.is_empty():
		return {}
	var found: Dictionary = {"steepest": 0.0, "steepest_at": middle(), "lowest": INF, "lowest_at": middle()}
	var to_cave: Transform3D = _from_cave.affine_inverse()
	for k: int in _size.y - 1:
		for i: int in _size.x - 1:
			var n: int = i + k * _size.x
			var here: Vector4 = _shape[n]
			if here.x > -1.0:
				continue
			here.y += _rise(n)
			var slope := Vector2(_shape[n + 1].y + _rise(n + 1) - here.y, _shape[n + _size.x].y + _rise(n + _size.x) - here.y) / _spacing
			var degrees: float = rad_to_deg(atan(slope.length()))
			var at: Vector3 = to_cave * Vector3(_origin.x + i * _spacing, here.y, _origin.y + k * _spacing)
			if degrees > found["steepest"]:
				found["steepest"] = degrees
				found["steepest_at"] = at
			var clear: float = here.z - here.y
			if clear < found["lowest"]:
				found["lowest"] = clear
				found["lowest_at"] = at
	return found


## The middle of the room's floor in cave space, clear of the pillars standing in it (prepared
## in the same space): middle(), or if one is within `clear` of that, the place on the floor
## furthest from walls and pillars. Call prepare() first.
func middle_among(pillars: Array[CavePillar], clear: float = 1.5) -> Vector3:
	var at: Vector3 = middle()
	var near: Array[CavePillar] = []
	for pillar: CavePillar in pillars:
		if self in pillar.holders():
			near.append(pillar)
	if near.is_empty() or _clear_of(at, near) >= clear:
		return at
	var to_cave: Transform3D = _from_cave.affine_inverse()
	var best: float = -INF
	var step: int = maxi(roundi(1.0 / _spacing), 1)
	for k: int in range(0, _size.y, step):
		for i: int in range(0, _size.x, step):
			var inside: float = -_lattice[i + k * _size.x]
			if inside <= best:
				continue
			var q: Vector2 = _origin + Vector2(i, k) * _spacing
			var here: Vector3 = to_cave * Vector3(q.x, floor_at(q), q.y)
			var room_there: float = minf(inside, _clear_of(here, near))
			if room_there > best:
				best = room_there
				at = here
	return at


static func _clear_of(at: Vector3, pillars: Array[CavePillar]) -> float:
	var least: float = INF
	for pillar: CavePillar in pillars:
		least = minf(least, pillar.distance(at + Vector3.UP, 0.0))
	return least


## The middle of the room's floor, in cave space: of the points furthest inside the
## outline (a ridge, in a long room), the one nearest their average. Call prepare() first.
func middle() -> Vector3:
	var deepest: float = 0.0
	for d: float in _lattice:
		deepest = minf(deepest, d)
	var ridge: Array[Vector2] = []
	var sum := Vector2.ZERO
	for n: int in _lattice.size():
		if _lattice[n] <= deepest + _spacing * 0.5:
			var at: Vector2 = _origin + Vector2(n % _size.x, n / _size.x) * _spacing
			ridge.append(at)
			sum += at
	var average: Vector2 = sum / maxf(ridge.size(), 1.0)
	var best: Vector2 = average
	for at: Vector2 in ridge:
		if best == average or at.distance_to(average) < best.distance_to(average):
			best = at
	return _from_cave.affine_inverse() * Vector3(best.x, floor_at(best), best.y)


## The roof's height over the floor a distance inside the outline (inside: negative), of a room
## that is not shaped (is_shaped): flat or a dome.
func roof_at(inside: float) -> float:
	if roof == Roof.FLAT:
		return height
	var share: float = clampf(-inside / _inradius, 0.0, 1.0)
	return lerpf(minf(wall_height, height), height, 1.0 - (1.0 - share) * (1.0 - share))


## Cave-space box that holds the shape (without roughness or blend). Call prepare() first.
func bounds(_to_cave: Transform3D) -> AABB:
	if _lattice.is_empty():
		return AABB()
	var local := AABB(Vector3(_box.position.x, -0.5, _box.position.y),
			Vector3(_box.size.x, height + 0.5, _box.size.y))
	if _shaped:
		local = AABB(Vector3(_box.position.x - _widening, _lowest - 0.5, _box.position.y - _widening),
				Vector3(_box.size.x + 2.0 * _widening, maxf(_highest - _lowest, 0.0) + 0.5, _box.size.y + 2.0 * _widening))
	return _from_cave.affine_inverse() * local


## Signed distance (a bound) from a cave-space point to the room's surface, negative
## inside. noise is the CaveRock's, -1..1.
func distance(p: Vector3, noise: float) -> float:
	if _lattice.is_empty():
		return INF
	var local: Vector3 = _from_cave * p
	if crisp:
		noise = 0.0
	if _shaped:
		return _shaped_distance(local, noise)
	var across: float = outline_distance(Vector2(local.x, local.z))
	if crisp and across < REACH - 1.0:
		across = polygon_distance(Vector2(local.x, local.z), _exact)
	var top: float = local.y - roof_at(across)
	if roof == Roof.DOMED:
		# The dome's steepest slope (at the walls) makes a height difference read too far.
		var rise: float = 2.0 * maxf(height - wall_height, 0.0) / _inradius
		top /= sqrt(1.0 + rise * rise)
	if crisp:
		return maxf(maxf(across, top), -local.y)
	var walls: float = CaveField.smooth_max(across, top, corner) + roughness * noise
	return CaveField.smooth_max(walls, -local.y + roughness * FLOOR_NOISE * noise, CaveField.FLOOR_BLEND)


## How much of the rock's surface at a point of the cave is this crust (0 to 1).
func crust_at(p: Vector3) -> float:
	return 1.0 - smoothstep(CRUST_TO.x, CRUST_TO.y, distance(p, 0.0)) if not _lattice.is_empty() else 0.0


## distance() for a room with floors, walls or roof of its own at its points. How far each of
## the three seems to be is made less by how steep it is there, so it stays about a distance.
func _shaped_distance(local: Vector3, noise: float) -> float:
	var g: Vector2 = (Vector2(local.x, local.z) - _origin) / _spacing
	var at := Vector2i(g.floor())
	if at.x < 0 or at.y < 0 or at.x >= _size.x - 1 or at.y >= _size.y - 1:
		return outline_distance(Vector2(local.x, local.z))  # further out than any wall leans
	var t: Vector2 = g - Vector2(at)
	var base: int = at.x + at.y * _size.x
	var below: int = base + _size.x
	var here: Vector4 = _shape[base].lerp(_shape[base + 1], t.x).lerp(_shape[below].lerp(_shape[below + 1], t.x), t.y)
	var share_of: Vector2 = _shares[base].lerp(_shares[base + 1], t.x).lerp(_shares[below].lerp(_shares[below + 1], t.x), t.y)
	if crisp:
		here.x = polygon_distance(Vector2(local.x, local.z), _exact)
	var over: float = maxf(local.y - here.y, 0.0)
	# The outline moves in by the lean going up, and out round the wall's foot: a hollow with an
	# upright back, closing to a lip.
	var across: float = here.x + here.w * over
	var rise: float = here.w
	if _any_cut:
		var cut: float = lerpf(lerpf(_cuts[base], _cuts[base + 1], t.x), lerpf(_cuts[below], _cuts[below + 1], t.x), t.y)
		var share: float = minf(over / undercut_height, 1.0)
		across -= cut * (1.0 - share * share)
		# How fast that closes going up, but let go toward the lip, or the distance would jump there.
		rise += cut * 2.0 * share * (1.0 - pow(share, 4.0)) / undercut_height
	across /= sqrt(1.0 + rise * rise)
	var top: float = (local.y - here.z) * share_of.x
	var level: float = here.y
	if not _rises.is_empty():
		level += lerpf(lerpf(_rises[base], _rises[base + 1], t.x), lerpf(_rises[below], _rises[below + 1], t.x), t.y)
	var bottom: float = (level - local.y) * share_of.y
	if crisp:
		return maxf(maxf(across, top), bottom)
	var walls: float = CaveField.smooth_max(across, top, corner) + roughness * noise
	return CaveField.smooth_max(walls, bottom + roughness * FLOOR_NOISE * noise, CaveField.FLOOR_BLEND)


## Where a point of its surface lies on what is laid on it, in metres: along the wall round the room and
## down it, or across the floor and the roof. `facing`: which way the surface there faces, in the cave's
## space; `_middle`: that of the triangle it is a corner of. For the materials of a built one (CaveDressing).
## Call prepare() first.
func picture_at(p: Vector3, facing: Vector3, _middle: Vector3) -> Vector2:
	var local: Vector3 = _from_cave * p
	if absf(facing.y) > CaveDressing.LEVEL or _exact.is_empty():
		return Vector2(local.x, local.z)
	var q := Vector2(local.x, local.z)
	var best: float = INF
	var along: float = 0.0
	var passed: float = 0.0
	for n: int in _exact.size():
		var a: Vector2 = _exact[n]
		var b: Vector2 = _exact[(n + 1) % _exact.size()]
		var on: Vector2 = Geometry2D.get_closest_point_to_segment(q, a, b)
		var off: float = q.distance_to(on)
		if off < best - 1e-4:
			best = off
			along = passed + a.distance_to(on)
		passed += a.distance_to(b)
	return Vector2(along + best, -local.y)


## The planes of a built one's walls, where a floor or a roof that goes on in a passage is to be cut before materials
## are given out: each triangle is of one of the two (CaveDressing). Call prepare() first.
func seams() -> Array[CavePassage.Seam]:
	var found: Array[CavePassage.Seam] = []
	var to_cave: Transform3D = _from_cave.affine_inverse()
	var whole: AABB = bounds(to_cave).grow(CavePassage.NEAR_SEAM)
	for n: int in _exact.size():
		var a: Vector3 = to_cave * Vector3(_exact[n].x, 0.0, _exact[n].y)
		var b: Vector3 = to_cave * Vector3(_exact[(n + 1) % _exact.size()].x, 0.0, _exact[(n + 1) % _exact.size()].y)
		var seam := CavePassage.Seam.new()
		seam.joint = n
		seam.plane = Plane((b - a).cross(to_cave.basis.y).normalized(), a)
		seam.box = AABB(a, Vector3.ZERO).expand(b).grow(0.05)
		seam.box.position.y = whole.position.y
		seam.box.size.y = whole.size.y
		found.append(seam)
	return found


## Is it to be cut here, along one of its walls?
func on_seam(seam: CavePassage.Seam, q: Vector3) -> bool:
	var local: Vector3 = _from_cave * q
	var at := Vector2(local.x, local.z)
	return seam.box.has_point(q) and at.distance_to(Geometry2D.get_closest_point_to_segment(at, _exact[seam.joint],
			_exact[(seam.joint + 1) % _exact.size()])) < 0.01


## How far it is round the walls, in metres: where picture_at() starts again from 0.
func picture_round() -> float:
	var whole: float = 0.0
	for n: int in _exact.size():
		whole += _exact[n].distance_to(_exact[(n + 1) % _exact.size()])
	return whole


## Redraws the preview once at the end of the frame, however many changes came in it.
func _update_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree() or _redraw_queued:
		return
	_redraw_queued = true
	_redraw.call_deferred()


static func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		_materials[color] = CaveField.preview_material(color)
	return _materials[color]


func _redraw() -> void:
	_redraw_queued = false
	if not is_inside_tree():
		return
	if _preview == null:
		_preview = CaveField.make_preview(self)
	_preview.mesh = null
	prepare(Transform3D.IDENTITY, PREVIEW_LATTICE, PREVIEW_REACH)
	var polygon: PackedVector2Array = outline()
	if polygon.is_empty():
		return
	var count: int = polygon.size()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The walls, in rings from the floor up (two for upright ones), and lines along the lowest
	# and the highest.
	var rings: Array[PackedVector3Array] = _wall_rings(polygon)
	for r: int in rings.size() - 1:
		for n: int in count:
			var next: int = (n + 1) % count
			for at: Vector3 in [rings[r][n], rings[r][next], rings[r + 1][next], rings[r][n], rings[r + 1][next], rings[r + 1][n]]:
				tool.add_vertex(at)
	# The roof, over the lattice's squares inside the walls' tops, and a floor that is not level.
	for k: int in _size.y - 1:
		for i: int in _size.x - 1:
			var top: Array[Vector3] = []
			var bottom: Array[Vector3] = []
			var roofed: bool = true
			var floored: bool = _shaped
			for place: Vector2i in [Vector2i(i, k), Vector2i(i + 1, k), Vector2i(i + 1, k + 1), Vector2i(i, k + 1)]:
				var n: int = place.x + place.y * _size.x
				var q: Vector2 = _origin + Vector2(place) * _spacing
				var shape: Vector4 = _shape[n] if _shaped else Vector4(_lattice[n], 0.0, roof_at(_lattice[n]), 0.0)
				roofed = roofed and shape.x + shape.w * maxf(shape.z - shape.y, 0.0) <= 0.0
				floored = floored and shape.x <= 0.0
				top.append(Vector3(q.x, shape.z, q.y))
				bottom.append(Vector3(q.x, shape.y + _rise(n), q.y))
			for m: int in [0, 1, 2, 0, 2, 3]:
				if roofed:
					tool.add_vertex(top[m])
			for m: int in [0, 1, 2, 0, 2, 3]:
				if floored:
					tool.add_vertex(bottom[m])
	var mesh: ArrayMesh = tool.commit()
	mesh.surface_set_material(0, _material(EDIT_COLOR if editing else COLOR))
	# The outline on the floor and at the top of the walls.
	var lines := SurfaceTool.new()
	lines.begin(Mesh.PRIMITIVE_LINES)
	for ring: PackedVector3Array in [rings[0], rings[rings.size() - 1]]:
		for n: int in count:
			lines.add_vertex(ring[n])
			lines.add_vertex(ring[(n + 1) % count])
	lines.commit(mesh)
	mesh.surface_set_material(1, _material(LINE_COLOR))
	_preview.mesh = mesh
	# The pillars reach from its floor to its roof.
	for pillar: Node in get_tree().get_nodes_in_group(&"cave_pillars"):
		if pillar.get_parent() == self or self in (pillar as CavePillar).holders():
			(pillar as CavePillar).refresh()


## The walls at some heights from the floor to the roof, for the preview: each ring has a point
## for each of the outline's. Call prepare() first.
func _wall_rings(polygon: PackedVector2Array) -> Array[PackedVector3Array]:
	var count: int = polygon.size()
	var ways: PackedVector2Array = CaveOutline.outward(polygon)
	var rings: Array[PackedVector3Array] = []
	var steps: Array[float] = [0.0, 1.0]  # shares of the wall's height
	if _any_cut and _shaped:
		steps = [0.0, 0.25, 0.5, 0.75, 1.0]  # of the undercut's height, and then the roof
	for r: int in steps.size() + (1 if steps.size() > 2 else 0):
		var ring := PackedVector3Array()
		for n: int in count:
			var q: Vector2 = polygon[n]
			var shape: Vector4 = _shape_at(q) if _shaped else Vector4(0.0, 0.0, roof_at(0.0), 0.0)
			var over: float = maxf(shape.z - shape.y, 0.0)
			var push: float = 0.0
			if steps.size() > 2 and r < steps.size():
				over = minf(over, steps[r] * undercut_height)
				push = _cut_at(q) * (1.0 - steps[r] * steps[r])
			elif steps.size() == 2:
				over *= steps[r]
			if _shaped:
				# Walls leaning in stop where they meet, in the middle.
				push -= minf(shape.w * over, _inradius)
				q += ways[n] * push
			ring.append(Vector3(q.x, shape.y + over + (_rise_at(polygon[n]) if r == 0 else 0.0), q.y))
		rings.append(ring)
	return rings


## How far the wall's foot is cut back at a place in the room's space.
func _cut_at(q: Vector2) -> float:
	var g: Vector2 = ((q - _origin) / _spacing).round().clamp(Vector2.ZERO, Vector2(_size - Vector2i.ONE))
	return _cuts[int(g.x) + int(g.y) * _size.x]
