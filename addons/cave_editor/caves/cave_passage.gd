@tool
class_name CavePassage
extends Path3D
## A passage drawn as a curve: the curve is the passage's
## floor line, so it slopes up and down with it and needs no stairs. Draw and edit it with
## Godot's own path tools, under a CaveRock like any other shape (shapes apply in tree
## order, so a passage after a CavePaint cuts through its blocks).
##
## Each curve point has a width, a height and how round its floor and roof are (widths,
## heights, floors, roofs; a point without its own takes the passage's), blended smoothly
## from point to point. In the editor, width and height are set with the cave editor's
## handles (one out to the side, one on top, at each point); click a curve point and the
## inspector shows all four for it (Point). They follow their points when points are
## added or deleted. The cross-section: an upright ellipse `width` wide, its middle a
## share 1 - ARCH of `height` over the floor, with `height` of clear air over the floor's
## middle. Floor roundness 0 cuts it flat at the floor (wide floor), 1 leaves the round
## bottom (a trough); roof roundness 1 is the round arch, 0 a taller ellipse cut flat at
## `height` (a flat roof with rounded edges). Roughened by the rock's noise, the floor
## less.
##
## Shafts: where the curve is steeper than about 50 degrees nobody walks, so the passage has
## no floor there but is a tube round the curve, `width` across and `height` the other way,
## and may go straight up or down: a shaft between two floors, a chimney up from a room's
## roof (start it a little under the roof), a hole in the grass. In between, the curve goes
## over from the floor's middle to the tube's. The tube is cut level at its lower end, on the
## floor it stands on. A step lower than half the passage's height is not a shaft.
##
## Built (`form`): a corridor somebody made. Its walls stand upright, `width` apart, with sharp corners
## where the curve has one (a point without handles), and no noise. Roof roundness 0 is a flat ceiling,
## 1 a vault as round as the corridor is wide; floor roundness 0 a flat floor, 1 a drain's. A shaft is
## square.
##
## An end left open (not in a room, painted air or another passage, and under the grass)
## is a port, where another cave can be joined (CaveRock.ports): drawn with a green ring
## and an arrow pointing out. An end inside a room goes with it when the room is moved.
## Branches: another passage's end inside this one's tube, anywhere along it but near
## its ends, is joined there (a side passage, any size): when this passage's curve
## changes or it is moved, the end keeps its place along it, across and up from the
## floor line (carry_branches). Ends meeting ends are not tied; drag an end out to part
## a branch.
##
## Bridges (`bridge`): with Through, rock is put back under the floor line before the
## passage carves (a deck as wide as the passage, `bridge_thickness` deep, round
## underneath), so where the passage crosses a room's air it goes on as a natural bridge
## and is a tunnel again in the far wall; in rock the deck changes nothing. With Only
## there is no tunnel, just the deck: an arching bridge, or, where the curve stands
## steeper than about 45 degrees, a round bar as thick as the width (a column). Place the
## passage after the rooms it crosses (shapes apply in tree order).
##
## What each end is joined to is recorded when the end is placed in the editor (joins):
## dragging the end, or the whole passage, joins it to what it is then in. A shape moving
## carries only the ends joined to it, so another room or a duplicate passing over an end
## does not take it, and a carried end does not join anything new on its own.

const COLOR := Color(0.3, 0.6, 1.0, 0.18)
const EDIT_COLOR := Color(0.3, 0.6, 1.0, 0.07)
const RING_COLOR := Color(1.0, 0.85, 0.2, 0.9)
const PORT_COLOR := Color(0.2, 1.0, 0.4, 0.95)
const FRAME_COLOR := Color(0.75, 0.85, 1.0, 0.3)
const PREVIEW_SIDES: int = 16
## Spacing of the points the distance is measured to, in metres.
const SEGMENT: float = 1.0
## The ellipse's half height as a share of the clear height: the rest is under its middle,
## so the floor (where the ellipse is cut) is this wide a share of the width:
## sqrt(1 - ((1 - ARCH) / ARCH)^2), 0.84 of it.
const ARCH: float = 0.65
## Noise on the floor is this share of the walls'.
const FLOOR_NOISE: float = 0.25
## The flat floor's share of the width with a floor roundness of 0 (where the ellipse is
## cut): 0.84, sqrt(1 - ((1 - ARCH) / ARCH)^2).
const FLOOR_SHARE: float = 0.8426500
## The flat roof's share of the width with a roof roundness of 0.
const ROOF_SHARE: float = 0.9
## How softly a flat roof meets the walls, in metres (none for a round arch).
const ROOF_BLEND: float = 0.8
## The slope (the rise's share of a piece's length) from which a piece is a shaft, 50 degrees,
## and at which the curve is its middle rather than its floor, 70 degrees.
const SHAFT_FROM: float = 0.766
const SHAFT_FULL: float = 0.94
## A stretch that is nowhere this steep is told of as a passage too steep to walk, not as a shaft.
const SHAFT_MEANT: float = 0.866  # 60 degrees
## A steep stretch that rises less than this share of the height there is a step, not a shaft.
const SHAFT_LEAST: float = 0.5
## distance() looks only at the pieces listed for the cube of this size a point is in.
const BUCKET: float = 4.0
## distance() is the same as from every piece wherever it is under this, in metres, and
## at least this elsewhere (_fill_buckets).
const EXACT: float = 3.0
## The per-point values, the first four in the order shape_at() gives them, and their inspector names.
const LISTS: Array[StringName] = [&"widths", &"heights", &"floors", &"roofs", &"framed"]
const FIELDS: Array[String] = ["width", "height", "floor_roundness", "roof_roundness", "frame"]
## The last of them is a yes or no: does a frame stand there (CaveFrame)?
const FRAMED: int = 4
## A built one's outer corner is filled out to a point, but no further than this many half widths (a
## right angle's is 1).
const MITRE: float = 1.5
## Landings at its corners do not make it steeper than this between them (the rise's share of the way).
const STEEP: float = 0.8
## The rock of its surface is within this of it, as meshed and simplified (metres).
const NEAR_SEAM: float = 0.35
## Properties added after caves had been baked, not stored while they are as here (see CaveRoom.LATER).
const LATER: Dictionary[StringName, Variant] = {
	&"form": CaveForm.Kind.NATURAL, &"wall_material": null, &"floor_material": null, &"roof_material": null,
	&"framed": [], &"doorways": false, &"frame_every": 0.0, &"frame_top": CaveFrame.Top.AS_PASSAGE,
	&"frame_inset": 0.25, &"frame_depth": 0.6, &"frame_material": null,
}

## Natural: a round, rough tunnel. Built: somebody made it, a corridor with upright walls and sharp
## corners; Roughness and Blend are not asked for then (CaveForm).
@export var form: CaveForm.Kind = CaveForm.Kind.NATURAL:
	set(value):
		form = value
		notify_property_list_changed()
		_update_preview()

## Width of points without their own, in metres.
@export var width: float = 3.0:
	set(value):
		width = value
		_update_preview()
## Clear height over the floor's middle at points without their own, in metres.
@export var height: float = 3.0:
	set(value):
		height = value
		_update_preview()
## How round the floor is at points without their own: 0 flat, 1 a round trough (narrow
## to walk: a creature needs about 1.3 m of floor).
@export_range(0.0, 1.0, 0.05) var floor_roundness: float = 0.0:
	set(value):
		floor_roundness = value
		_update_preview()
## How round the roof is at points without their own: 1 a round arch, 0 flat with
## rounded edges.
@export_range(0.0, 1.0, 0.05) var roof_roundness: float = 1.0:
	set(value):
		roof_roundness = value
		_update_preview()
## Width at each curve point, in metres, in the curve's order (0 or missing: width).
## Stored, not shown: the inspector shows the clicked point's (Point).
@export_storage var widths: PackedFloat32Array = []:
	set(value):
		widths = value
		_update_preview()
## Clear height at each curve point, in metres (0 or missing: height).
@export_storage var heights: PackedFloat32Array = []:
	set(value):
		heights = value
		_update_preview()
## Floor roundness at each curve point (negative or missing: floor_roundness).
@export_storage var floors: PackedFloat32Array = []:
	set(value):
		floors = value
		_update_preview()
## Roof roundness at each curve point (negative or missing: roof_roundness).
@export_storage var roofs: PackedFloat32Array = []:
	set(value):
		roofs = value
		_update_preview()
## Whether a frame stands at each curve point (1) or not (0 or missing).
@export_storage var framed: PackedFloat32Array = []:
	set(value):
		framed = value
		_update_preview()
## How far the walls are pushed in and out by noise, in metres.
enum Bridge { OFF, THROUGH, ONLY }
## Off: a tunnel. Through: a tunnel, and a natural bridge where it crosses open air.
## Only: no tunnel, just the bridge (or a column where the curve stands upright).
@export var bridge: Bridge = Bridge.OFF:
	set(value):
		bridge = value
		_update_preview()
## How deep the bridge's rock is under the floor line at its middle.
@export_range(1.0, 8.0, 0.25) var bridge_thickness: float = 2.0
@export_range(0.0, 3.0, 0.05) var roughness: float = 0.4
## How softly this shape merges with what came before it, in metres.
@export_range(0.0, 5.0, 0.1) var blend: float = 1.0

@export_group("Materials")
## What its walls are of, in place of the cave's rock: any StandardMaterial3D (CaveDressing: its colour,
## picture, normal map, roughness, and UV1 scale, the pictures to a metre). Bake to see it.
@export var wall_material: BaseMaterial3D
## Its floor, in place of the cave's.
@export var floor_material: BaseMaterial3D
## Its roof; empty: as its walls.
@export var roof_material: BaseMaterial3D

@export_group("Frames")
## A doorway, without a door, at each end that goes into a room or another passage: a frame of masonry in the
## wall there, which covers where the two meet (CaveFrame). Bake to see it as it is.
@export var doorways: bool = false:
	set(value):
		doorways = value
		_update_preview()
## Pillars with a top over them stand along it, about so far apart (0: none). For one at a point of the curve, click
## that and tick Frame under Point.
@export_range(0.0, 30.0, 0.5, "or_greater", "suffix:m") var frame_every: float = 0.0:
	set(value):
		frame_every = value
		_update_preview()
## What is over the pillars: as the passage's own roof, straight across, an arch, or nothing.
@export var frame_top: CaveFrame.Top = CaveFrame.Top.AS_PASSAGE:
	set(value):
		frame_top = value
		_update_preview()
## How far they stand out from the walls and the roof.
@export_range(0.05, 1.0, 0.05, "or_greater", "suffix:m") var frame_inset: float = 0.25:
	set(value):
		frame_inset = value
		_update_preview()
## How thick they are along the passage.
@export_range(0.1, 3.0, 0.05, "or_greater", "suffix:m") var frame_depth: float = 0.6:
	set(value):
		frame_depth = value
		_update_preview()
## What they are of; empty: as the walls.
@export var frame_material: BaseMaterial3D

## Carves air (the baker asks every shape).
var fill: bool = false
## Meshed with sharp edges (DualContouring).
var crisp: bool:
	get:
		return form == CaveForm.Kind.BUILT
## Set by the cave editor while the passage is selected: the tube is drawn faint, with
## a ring at each curve point, so Godot's curve handles show.
var editing: bool = false:
	set(value):
		if value == editing:
			return
		editing = value
		_update_preview()

## The curve point whose values the inspector shows (-1 for none): set by the cave
## editor when a curve point is clicked, or in the inspector.
var point: int = -1:
	set(value):
		if value == point:
			return
		point = value
		notify_property_list_changed()

## Set by prepare(): the floor line in cave space, with the shape (shape_at) at each point.
var _points := PackedVector3Array()
var _shapes: Array[Vector4] = []
## How far along the curve each point is; and of a built one how much further than its two ends each
## piece goes on, for the outer corners.
var _offsets := PackedFloat64Array()
var _mitres := PackedVector2Array()
## How the pieces of a built one meet, and pictures are laid on them (null: natural).
var _laying: Laying
## Set by prepare(): where the passage is a shaft (null: nowhere).
var _shafts: Shafts
## The shafts in this node's space, for its preview, handles and checks, and what they were
## made from (_here).
var _here_shafts: Shafts
var _here_key: int = 0
var _here_pieces: int = 1
var _here_spans := PackedVector2Array()
## Set by prepare(): the pieces (from point k to k + 1) near each BUCKET cube (_fill_buckets).
var _buckets: Dictionary[Vector3i, PackedInt32Array] = {}
var _preview: MeshInstance3D
## The curve's points when last seen, to tell where a point was added or deleted.
var _known_points := PackedVector3Array()
## What the first and last end are joined to (paths from this node to a CaveRoom,
## CavePaint or CavePassage, empty for nothing), recorded in the editor when an end is
## placed (rejoin). An empty list: not recorded yet (then where an end is decides).
@export_storage var joins: Array[NodePath] = []
## The curve and the node's place in its CaveRock when last seen (editor), to carry the
## branches joined to it along.
var _last_curve: Curve3D
var _last_place: Transform3D
## The passages carrying their branches right now, so two joined to each other do not
## carry each other round and round.
static var _carrying: Array[CavePassage] = []
var _redraw_queued: bool = false
## Its origin goes by steps of so many metres (home).
const HOME: float = 0.25
## Its points are being put in place (set_shape_state): nobody goes by them till they are.
var _changing: bool = false
## The preview's materials, made once (by colour) rather than on every redraw.
static var _materials: Dictionary[Color, StandardMaterial3D] = {}


func _ready() -> void:
	if Engine.is_editor_hint():
		CaveMap.own_curve(self)
		if not curve_changed.is_connected(_on_curve_changed):
			curve_changed.connect(_on_curve_changed)
		_known_points = _curve_points()
		if not has_joins():
			rejoin(true, true)
		_remember_shape()
		set_notify_transform(true)
		_update_preview()


func _on_curve_changed() -> void:
	if _changing:
		return
	follow_points()
	if CaveMap.carrying == 0 and curve != null and curve.point_count >= 2:
		# An end was placed by hand: join it to what it is in now.
		var first_moved: bool = _last_curve == null or _last_curve.point_count < 2 \
				or not _last_curve.get_point_position(0).is_equal_approx(curve.get_point_position(0))
		var last_moved: bool = _last_curve == null or _last_curve.point_count != curve.point_count \
				or not _last_curve.get_point_position(_last_curve.point_count - 1).is_equal_approx(
						curve.get_point_position(curve.point_count - 1))
		if first_moved or last_moved:
			rejoin(first_moved, last_moved)
	_carry_since_last()
	_update_preview()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and is_inside_tree():
		if CaveMap.carrying == 0:
			rejoin(true, true)  # the whole passage was moved
		_carry_since_last()


## Are this passage's joins recorded?
func has_joins() -> bool:
	return joins.size() == 2


## What an end (0 the first, 1 the last) is joined to, or null.
func joined_to(which: int) -> Node:
	if not has_joins() or joins[which].is_empty():
		return null
	return get_node_or_null(joins[which])


## Was an end joined to a node that is no longer at its path (renamed or deleted)? Then
## where the end is decides, as if not recorded.
func join_lost(which: int) -> bool:
	return has_joins() and not joins[which].is_empty() and get_node_or_null(joins[which]) == null


## Joins the chosen ends to what each is in now (CaveMap.holder_at), or to nothing.
func rejoin(first: bool, last: bool) -> void:
	var rock: CaveRock = _rock()
	if rock == null or curve == null or curve.point_count < 2:
		return
	var now: Array[NodePath] = [NodePath(), NodePath()]
	if has_joins():
		now = joins.duplicate()
	var to_rock: Transform3D = CaveMap.to_rock(self, rock)
	for which: int in 2:
		if (which == 0 and not first) or (which == 1 and not last):
			continue
		var at: Vector3 = to_rock * curve.get_point_position(0 if which == 0 else curve.point_count - 1)
		var holder: Node = CaveMap.holder_at(rock, at, self)
		now[which] = get_path_to(holder) if holder != null else NodePath()
	joins = now


## Is a point (in this node's space) where another passage's end joins this one: inside
## the tube, along it but not within its width of either end?
func holds_branch(local: Vector3) -> bool:
	return not _branch_place(curve, local).is_empty()


## Where a point (in the curve's space) is held along a curve as a branch: [offset, the
## point in the floor line's frame there], or [] if it is not.
func _branch_place(of: Curve3D, local: Vector3) -> Array:
	if of == null or of.point_count < 2:
		return []
	var offset: float = of.get_closest_offset(local)
	var shape: Vector4 = shape_at(offset)
	if offset < shape.x or offset > of.get_baked_length() - shape.x:
		return []  # at an end: ends meeting ends are not tied
	var held: Vector3 = _frame(of, offset).affine_inverse() * local
	if absf(_ahead(of, offset).y) > SHAFT_FROM:  # all round it
		return [offset, held] if held.length() <= maxf(shape.x, shape.y) * 0.5 + 1.0 else []
	if absf(held.x) > shape.x * 0.5 or held.y < -1.0 or held.y > shape.y + 1.0:
		return []
	return [offset, held]


## Carries the branches from the curve and place last seen to the ones now (editor).
func _carry_since_last() -> void:
	var rock: CaveRock = _rock()
	if rock != null and _last_curve != null and curve != null and not _carrying.has(self):
		carry_branches(rock, _last_curve, _last_place, curve, CaveMap.to_rock(self, rock))
	_remember_shape()


func _remember_shape() -> void:
	var rock: CaveRock = _rock()
	_last_curve = curve.duplicate() as Curve3D if curve != null else null
	_last_place = CaveMap.to_rock(self, rock) if rock != null else transform


func _rock() -> CaveRock:
	var node: Node = get_parent()
	while node != null and not node is CaveRock:
		node = node.get_parent()
	return node as CaveRock


## Moves the ends of the rock's other passages that were branches of this one, with its
## curve `before` placed at `before_place` (in the rock's space), to the same place along
## it as `after` at `after_place`: the same segment and share of it (the nearest point
## when points were added or deleted), and the same distance across and up from the floor
## line; their handles turn with it. An end is a branch if it was inside the tube (half
## the width across, a metre under the floor to a metre over the height), and not within
## its width of either end. Returns how many ends moved.
func carry_branches(rock: CaveRock, before: Curve3D, before_place: Transform3D, after: Curve3D,
		after_place: Transform3D) -> int:
	if before.point_count < 2 or after.point_count < 2:
		return 0
	var moved: int = 0
	var before_offsets: PackedFloat32Array = _point_offsets(before)
	var after_offsets: PackedFloat32Array = _point_offsets(after)
	var same_points: bool = before.point_count == after.point_count
	var to_before: Transform3D = before_place.affine_inverse()
	_carrying.append(self)
	CaveMap.carrying += 1
	for node: Node in rock.find_children("*", "CavePassage", true, false):
		var other := node as CavePassage
		if other == self or other.curve == null or other.curve.point_count < 2 or _carrying.has(other):
			continue
		var to_rock: Transform3D = CaveMap.to_rock(other, rock)
		var from_rock: Transform3D = to_rock.affine_inverse()
		for end: int in [0, other.curve.point_count - 1]:
			var which: int = 0 if end == 0 else 1
			if other.has_joins() and not other.join_lost(which) and other.joined_to(which) != self:
				continue  # joined to something else, or to nothing
			var at: Vector3 = to_rock * other.curve.get_point_position(end)
			var local: Vector3 = to_before * at
			var place: Array = _branch_place(before, local)
			if place.is_empty():
				continue
			var offset: float = place[0]
			var frame: Transform3D = _frame(before, offset)
			var held: Vector3 = place[1]
			# The same place along the curve now.
			var now_offset: float
			if same_points:
				var segment: int = _segment_of(before_offsets, offset)
				var span: float = before_offsets[segment + 1] - before_offsets[segment]
				var share: float = 0.0 if span <= 0.0 else (offset - before_offsets[segment]) / span
				now_offset = lerpf(after_offsets[segment], after_offsets[segment + 1], share)
			else:
				now_offset = after.get_closest_offset(local)
			var now_frame: Transform3D = _frame(after, now_offset)
			var was_ahead: Vector3 = _ahead(before, offset)
			var now_ahead: Vector3 = _ahead(after, now_offset)
			if maxf(absf(was_ahead.y), absf(now_ahead.y)) > SHAFT_FROM and was_ahead.dot(now_ahead) > -0.9:
				# A shaft has no level frame to go by: turned as little as the curve there was.
				now_frame.basis = Basis(Quaternion(was_ahead, now_ahead)) * frame.basis
			now_frame = after_place * now_frame
			var turn: Basis = from_rock.basis * (now_frame.basis * (before_place * frame).basis.inverse()) * to_rock.basis
			other.curve.set_point_position(end, from_rock * (now_frame * held))
			other.curve.set_point_in(end, turn * other.curve.get_point_in(end))
			other.curve.set_point_out(end, turn * other.curve.get_point_out(end))
			moved += 1
	_carrying.erase(self)
	CaveMap.carrying -= 1
	return moved


## Where each point of a curve is along it.
static func _point_offsets(of: Curve3D) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	for n: int in of.point_count:
		found.append(of.get_closest_offset(of.get_point_position(n)))
	return found


## The segment (from point n to n + 1) an offset is on.
static func _segment_of(offsets: PackedFloat32Array, offset: float) -> int:
	for n: int in offsets.size() - 1:
		if offset <= offsets[n + 1]:
			return n
	return offsets.size() - 2


## Which way a curve goes a distance along it (one metre of it).
static func _ahead(of: Curve3D, offset: float) -> Vector3:
	return (of.sample_baked(minf(offset + 0.5, of.get_baked_length()), true) \
			- of.sample_baked(maxf(offset - 0.5, 0.0), true)).normalized()


## The floor line's frame a distance along a curve: x across (to the right), y up, z
## along, at the floor point.
static func _frame(of: Curve3D, offset: float) -> Transform3D:
	var length: float = of.get_baked_length()
	var floor_at: Vector3 = of.sample_baked(offset, true)
	var ahead: Vector3 = of.sample_baked(minf(offset + 0.5, length), true) - of.sample_baked(maxf(offset - 0.5, 0.0), true)
	ahead.y = 0.0
	if ahead.length() < 1e-4:
		ahead = Vector3.FORWARD
	ahead = ahead.normalized()
	var side := Vector3(-ahead.z, 0.0, ahead.x)
	return Transform3D(Basis(side, Vector3.UP, ahead), floor_at)


func _curve_points() -> PackedVector3Array:
	var found := PackedVector3Array()
	if curve != null:
		for n: int in curve.point_count:
			found.append(curve.get_point_position(n))
	return found


## Keeps the per-point values with their points when one is added or deleted: a new
## point takes the average of its neighbours' (none of its own if neither has one), a
## deleted one's entry goes. Call after the curve changes (the editor does).
func follow_points() -> void:
	var now: PackedVector3Array = _curve_points()
	var before: PackedVector3Array = _known_points
	_known_points = now
	if now.size() == before.size() + 1:
		var added: int = _first_difference(before, now)
		if point >= added:
			point += 1
		for k: int in LISTS.size():
			var list: PackedFloat32Array = get(LISTS[k])
			if list.is_empty():
				continue
			# Between its neighbours' (the lists are still indexed as before it came).
			var left: int = added - 1 if added > 0 else added
			var right: int = added if added < before.size() else left
			var value: float = _unset(k)
			if k != FRAMED and (_has_own(k, left) or _has_own(k, right)):
				value = (_value(k, left) + _value(k, right)) * 0.5
			set(LISTS[k], _with_inserted(list, added, value))
	elif now.size() == before.size() - 1:
		var removed: int = _first_difference(now, before)
		if point == removed:
			point = -1
		elif point > removed:
			point -= 1
		for k: int in LISTS.size():
			var list: PackedFloat32Array = get(LISTS[k])
			if not list.is_empty():
				set(LISTS[k], _with_removed(list, removed))


## Where its origin belongs: on its floor line, half way along, by quarter metres. Midway between two of the curve's
## points and not on one, as Godot's move tool stands at the origin.
func home() -> Vector3:
	var offsets: PackedFloat32Array = _point_offsets(curve)
	return (transform * curve.sample(_segment_of(offsets, curve.get_baked_length() * 0.5), 0.5)).snappedf(HOME)


## Takes its origin along to where it belongs: Godot's box
## round what is selected goes round the origin too. The passage and what hangs under it stay where they are. Returns
## whether it was elsewhere.
func go_home() -> bool:
	if curve == null or curve.point_count < 2:
		return false
	var to: Vector3 = home()
	if to.distance_to(position) < 0.001:
		return false
	var state: Array = whole_state()
	var by: Vector3 = transform.basis.inverse() * (to - position)
	state[0] = Transform3D(transform.basis, to)
	for n: int in (state[1][0] as PackedVector3Array).size():
		state[1][0][n] -= by
	for hung: Array in state[3]:
		hung[1] = Transform3D((hung[1] as Transform3D).basis, (hung[1] as Transform3D).origin - by)
	put_back([[self, state]])
	return true


## All that says where it is, to put back: [its transform, its shape_state(), its joins, and [node, transform] of what
## hangs under it].
func whole_state() -> Array:
	var hung: Array = []
	for node: Node in get_children():
		if node is Node3D:
			hung.append([node, (node as Node3D).transform])
	return [transform, shape_state(), joins.duplicate(), hung]


## The whole_state() of each passage in a cave: [[passage, state]].
static func all_states(rock: CaveRock) -> Array:
	var found: Array = []
	for node: Node in rock.find_children("*", "CavePassage", true, false):
		if (node as CavePassage).curve != null:
			found.append([node, (node as CavePassage).whole_state()])
	return found


## Is it as a whole_state() says?
func is_as(state: Array) -> bool:
	return transform.is_equal_approx(state[0]) and CaveFit.is_so(self, state[1])


## Puts passages where all_states() had them, all at once: none takes another's ends along, and what their ends are
## joined to is as it was.
static func put_back(states: Array) -> void:
	var there: Array = states.filter(func(entry: Array) -> bool:
			return is_instance_valid(entry[0]) and (entry[0] as CavePassage).is_inside_tree())
	CaveMap.carrying += 1
	for entry: Array in there:
		_carrying.append(entry[0] as CavePassage)
	for entry: Array in there:
		var passage: CavePassage = entry[0]
		var state: Array = entry[1]
		if not passage.is_as(state):
			passage._changing = true
			passage.transform = state[0]
			for hung: Array in state[3]:
				if is_instance_valid(hung[0]):
					(hung[0] as Node3D).transform = hung[1]
			passage.set_shape_state(state[1])
		passage.joins.assign(state[2])
		passage.force_update_transform()  # Godot tells of it now, and not when others are carried again
	for entry: Array in there:
		_carrying.erase(entry[0])
	CaveMap.carrying -= 1


## Its curve and its points' values, to put back: [positions, ins, outs, then each of LISTS].
func shape_state() -> Array:
	var state: Array = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
	for n: int in curve.point_count:
		state[0].append(curve.get_point_position(n))
		state[1].append(curve.get_point_in(n))
		state[2].append(curve.get_point_out(n))
	for list: StringName in LISTS:
		state.append(PackedFloat32Array(get(list)))
	return state


## Gives it a shape_state(), of as many points as that has. The curve stays the same one: Godot's undo steps name it.
func set_shape_state(state: Array) -> void:
	var places: PackedVector3Array = state[0]
	_changing = true
	while curve.point_count > places.size():
		curve.remove_point(curve.point_count - 1)
	for n: int in places.size():
		if n == curve.point_count:
			curve.add_point(places[n])
		curve.set_point_position(n, places[n])
		curve.set_point_in(n, (state[1] as PackedVector3Array)[n])
		curve.set_point_out(n, (state[2] as PackedVector3Array)[n])
	_changing = false
	_known_points = _curve_points()
	point = mini(point, curve.point_count - 1)
	for k: int in LISTS.size():
		set(LISTS[k], PackedFloat32Array(state[3 + k]))
	_on_curve_changed()


## The first index where the longer list differs from the shorter one.
static func _first_difference(shorter: PackedVector3Array, longer: PackedVector3Array) -> int:
	for n: int in shorter.size():
		if not shorter[n].is_equal_approx(longer[n]):
			return n
	return shorter.size()


static func _with_inserted(values: PackedFloat32Array, at: int, value: float) -> PackedFloat32Array:
	var copy := PackedFloat32Array(values)
	if at <= copy.size():
		copy.insert(at, value)
	return copy


static func _with_removed(values: PackedFloat32Array, at: int) -> PackedFloat32Array:
	var copy := PackedFloat32Array(values)
	if at < copy.size():
		copy.remove_at(at)
	return copy


## Sets a curve point's width and height (the lists grow to every point, the others
## keeping what they had).
func set_point_size(n: int, size: Vector2) -> void:
	set_point_value(n, 0, size.x)
	set_point_value(n, 1, size.y)


## Sets one of a curve point's values (k: the index in LISTS); the list grows to every
## point, the others having none of their own.
func set_point_value(n: int, k: int, value: float) -> void:
	var list := PackedFloat32Array(get(LISTS[k]))
	while list.size() < curve.point_count:
		list.append(_unset(k))
	list[n] = value
	if k == FRAMED and not list.has(1.0):
		list.clear()  # as if there had never been any
	set(LISTS[k], list)


## What a list holds for "none of its own": 0 for sizes (as the scenes have it), -1 for
## roundness (where 0 is a value).
static func _unset(k: int) -> float:
	return 0.0 if k < 2 or k == FRAMED else -1.0


func _has_own(k: int, n: int) -> bool:
	var list: PackedFloat32Array = get(LISTS[k])
	return n >= 0 and n < list.size() and (list[n] > 0.0 if k < 2 or k == FRAMED else list[n] >= 0.0)


## Value k (LISTS) at curve point n: its own, or the passage's.
func _value(k: int, n: int) -> float:
	if _has_own(k, n):
		return (get(LISTS[k]) as PackedFloat32Array)[n]
	return [width, height, floor_roundness, roof_roundness, 0.0][k]


## Does a frame stand at a curve point?
func has_frame(n: int) -> bool:
	return _has_own(FRAMED, n)


func _validate_property(property: Dictionary) -> void:
	if LATER.has(property["name"]) and (framed.is_empty() if property["name"] == "framed" else get(property["name"]) == LATER[property["name"]]):
		property["usage"] &= ~PROPERTY_USAGE_STORAGE
	if property["name"] in CaveForm.SOFT and form != CaveForm.Kind.NATURAL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR


## The inspector's Point fields: the clicked point's values (not stored: the lists
## are), named point_<n>/<field> so an undo goes back to the right point.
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
		if k == FRAMED:
			found.append({"name": "point_%d/%s" % [point, FIELDS[k]], "type": TYPE_BOOL, "usage": PROPERTY_USAGE_EDITOR})
			continue
		found.append({"name": "point_%d/%s" % [point, FIELDS[k]], "type": TYPE_FLOAT,
				"usage": PROPERTY_USAGE_EDITOR, "hint": PROPERTY_HINT_RANGE,
				"hint_string": "1,30,0.1,or_greater,suffix:m" if k < 2 else "0,1,0.05"})
	return found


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
	if field.is_empty():
		return null
	return has_frame(field[0]) if field[1] == FRAMED else _value(field[1], field[0])


func _set(property: StringName, value: Variant) -> bool:
	var field: Array = _field(property)
	if field.is_empty():
		return false
	set_point_value(field[0], field[1], float(value))
	return true


## The handles at curve point n, in this node's space: [width handle (out to the right
## side at the arch's middle), height handle (on top), the floor point, the side
## direction, the height's direction]. In a shaft both lie across the curve.
func point_handles(n: int) -> Array:
	var offset: float = curve.get_closest_offset(curve.get_point_position(n))
	var length: float = curve.get_baked_length()
	var floor_at: Vector3 = curve.sample_baked(offset, true)
	var ahead: Vector3 = curve.sample_baked(minf(offset + 0.5, length), true) \
			- curve.sample_baked(maxf(offset - 0.5, 0.0), true)
	var side := Vector3(-ahead.z, 0.0, ahead.x).normalized()
	if side == Vector3.ZERO:
		side = Vector3.RIGHT
	var size: Vector2 = _point_size(n)
	var place: Vector2 = _shaft_place(offset)
	if place.x >= 0.0:
		var ring: PackedVector3Array = _here().ring(int(place.x), place.y, 4)  # side, up, other side, down
		var center: Vector3 = (ring[0] + ring[2]) * 0.5
		var top: Vector3 = ring[1] if ring[1].y >= ring[3].y else ring[3]
		return [ring[0], top, floor_at, (ring[0] - center).normalized(), (top - center).normalized()]
	var middle: Vector3 = floor_at + Vector3.UP * size.y * (1.0 - ARCH)
	return [middle + side * size.x * 0.5, floor_at + Vector3.UP * size.y, floor_at, side, Vector3.UP]


## The size a handle drag at point n gives: the width handle (which 0) along the side
## direction, the height handle (1) along the height's; `ray_from` and `ray_dir` in this node's
## space. Each at least a metre, and that one by steps of `step` metres (a metre at most) if there is one.
func dragged_size(n: int, which: int, ray_from: Vector3, ray_dir: Vector3, step: float = 0.0) -> Vector2:
	var handles: Array = point_handles(n)
	var size: Vector2 = _point_size(n)
	var floor_at: Vector3 = handles[2]
	var axis: Vector3 = handles[3] if which == 0 else handles[4]
	var origin: Vector3 = (handles[0] as Vector3) - axis * size.x * 0.5 if which == 0 else floor_at
	var closest: PackedVector3Array = Geometry3D.get_closest_points_between_segments(
			origin - axis * 1000.0, origin + axis * 1000.0, ray_from, ray_from + ray_dir * 4000.0)
	var along: float = (closest[0] - origin).dot(axis)
	if which == 0:
		size.x = maxf(absf(along) * 2.0, 1.0)
	else:
		# In a shaft the curve is not the bottom: the handle is a share of the height away from it.
		var share: float = ((handles[1] as Vector3) - floor_at).dot(axis) / size.y
		size.y = maxf(along / share, 1.0)
	size = Vector2(snappedf(size.x, 0.1), snappedf(size.y, 0.1))
	if step > 0.0:
		size[which] = snappedf(size[which], minf(step, 1.0))
	return size


## Width and height (Vector2) a distance along the curve.
func size_at(offset: float) -> Vector2:
	var shape: Vector4 = shape_at(offset)
	return Vector2(shape.x, shape.y)


## Width, height, floor and roof roundness (Vector4) a distance along the curve: the
## points' values, blended with a smoothstep between neighbouring points.
func shape_at(offset: float) -> Vector4:
	if curve == null or curve.point_count == 0:
		return Vector4(width, height, floor_roundness, roof_roundness)
	var last: int = curve.point_count - 1
	var before: int = 0
	var start: float = 0.0
	for n: int in range(1, last + 1):
		var at: float = curve.get_closest_offset(curve.get_point_position(n))
		if at >= offset or n == last:
			var u: float = 0.0 if at <= start else clampf((offset - start) / (at - start), 0.0, 1.0)
			return _point_shape(before).lerp(_point_shape(n), smoothstep(0.0, 1.0, u))
		before = n
		start = at
	return _point_shape(last)


## The width and height a curve point has (its own, or the passage's).
func _point_size(n: int) -> Vector2:
	return Vector2(_value(0, n), _value(1, n))


func _point_shape(n: int) -> Vector4:
	return Vector4(_value(0, n), _value(1, n), _value(2, n), _value(3, n))


## The cross-section of a shape (shape_at): [the ellipse middle's height over the floor,
## half width, half height above the middle, half height below it].
static func section(shape: Vector4) -> PackedFloat32Array:
	var middle: float = shape.y * (1.0 - ARCH)
	var floor_share: float = FLOOR_SHARE * (1.0 - clampf(shape.z, 0.0, 1.0))
	var roof_share: float = ROOF_SHARE * (1.0 - clampf(shape.w, 0.0, 1.0))
	return PackedFloat32Array([middle, shape.x * 0.5,
			(shape.y - middle) / sqrt(1.0 - roof_share * roof_share),
			middle / sqrt(1.0 - floor_share * floor_share)])


## Called by the baker before sampling, with this node's transform in the CaveRock's space.
func prepare(to_cave: Transform3D) -> void:
	_points = PackedVector3Array()
	_shapes = []
	_shafts = null
	_buckets.clear()
	if curve == null or curve.point_count < 2:
		return
	var length: float = curve.get_baked_length()
	var count: int = maxi(1, ceili(length / SEGMENT))
	_offsets = PackedFloat64Array([0.0])
	if crisp:  # its corners are where the curve's points are, not cut across
		for n: int in range(1, curve.point_count):
			var from: float = _offsets[-1]
			var to: float = length if n == curve.point_count - 1 else curve.get_closest_offset(curve.get_point_position(n))
			var parts: int = maxi(1, ceili((to - from) / SEGMENT))
			for k: int in parts if to - from > 0.05 else 0:
				_offsets.append(lerpf(from, to, float(k + 1) / parts))
	else:
		for k: int in count:
			_offsets.append(length * (k + 1) / count)
	for offset: float in _offsets:
		_points.append(to_cave * curve.sample_baked(offset, true))
		_shapes.append(shape_at(offset))
	if bridge != Bridge.ONLY:
		_shafts = Shafts.of(_points, _shapes, crisp)
	_laying = null
	_mitres = _find_mitres() if crisp else PackedVector2Array()
	_laying = _lay() if crisp else null
	if crisp and _land():
		_laying = _lay()
	_fill_buckets()


## How far past its two ends each piece of a corridor goes on: at a corner the walls on the outside meet
## in a point.
func _find_mitres() -> PackedVector2Array:
	var found := PackedVector2Array()
	found.resize(_points.size() - 1)
	for n: int in range(1, _points.size() - 1):
		var into: Vector3 = (_points[n] - _points[n - 1]) * Vector3(1, 0, 1)
		var out: Vector3 = (_points[n + 1] - _points[n]) * Vector3(1, 0, 1)
		if into.length() < 0.01 or out.length() < 0.01:
			continue
		var further: float = minf(tan(into.angle_to(out) * 0.5), MITRE) * _shapes[n].x * 0.5
		found[n - 1].y = further
		found[n].x = further
	return found


## The shafts in this node's space (null: none), made again when the curve or a size has changed.
func _here() -> Shafts:
	if bridge == Bridge.ONLY or curve == null or curve.point_count < 2:
		return null
	var key: int = hash([curve.get_baked_points(), widths, heights, width, height, form])
	if key != _here_key:
		_here_key = key
		var length: float = curve.get_baked_length()
		_here_pieces = maxi(1, ceili(length / SEGMENT))
		var points := PackedVector3Array()
		var shapes: Array[Vector4] = []
		for k: int in _here_pieces + 1:
			points.append(curve.sample_baked(length * k / _here_pieces, true))
			shapes.append(shape_at(length * k / _here_pieces))
		_here_shafts = Shafts.of(points, shapes, crisp)
		_here_spans.clear()
		var from: int = -1  # the first piece of the stretch under way
		var steepest: float = 0.0
		for piece: int in _here_pieces + 1:
			if piece < _here_pieces and _here_shafts != null and _here_shafts.is_shaft(piece):
				if from < 0:
					from = piece
					steepest = 0.0
				steepest = maxf(steepest, absf((points[piece + 1] - points[piece]).normalized().y))
			elif from >= 0:
				if steepest >= SHAFT_MEANT:
					_here_spans.append(Vector2(from, piece) * length / _here_pieces)
				from = -1
	return _here_shafts


## Where the passage is a shaft (see the top): from and to, in metres along the curve, in order.
func shaft_spans() -> PackedVector2Array:
	return PackedVector2Array() if _here() == null else _here_spans


## Is an end (0 the first, 1 the last) a shaft's: nobody walks out of it?
func ends_as_shaft(which: int) -> bool:
	return is_shaft_at(0.0 if which == 0 else curve.get_baked_length())


## Is it a shaft there, a distance along the curve?
func is_shaft_at(offset: float) -> bool:
	for span: Vector2 in shaft_spans():
		if offset >= span.x - 1e-3 and offset <= span.y + 1e-3:
			return true
	return false


## The piece of a shaft a distance along the curve, and how far along that piece (0 to 1): (-1, 0)
## where it is no shaft.
func _shaft_place(offset: float) -> Vector2:
	var shafts: Shafts = _here()
	if shafts == null:
		return Vector2(-1, 0)
	var at: float = clampf(offset / curve.get_baked_length(), 0.0, 1.0) * _here_pieces
	var piece: int = mini(floori(at), _here_pieces - 1)
	if not shafts.is_shaft(piece):
		if piece == 0 or not shafts.is_shaft(piece - 1) or at - piece > 1e-3:
			return Vector2(-1, 0)
		piece -= 1  # right at the shaft's end
	return Vector2(piece, at - piece)


## Sorts the pieces into BUCKET cubes for distance(): each piece goes into every cube
## within its reach, so a point looks only at the pieces near it.
##
## The reach is wide enough that distance() gives the same as looking at every piece
## wherever the answer is under EXACT (the mesh, the dark skin, the wall check and the
## joins only read values under 2 m): a piece's distance is its scaled ellipse's (an
## underestimate by up to its longest half axis over its shortest), so a point further
## than (EXACT + roughness + r) * longest / r from the ellipse's middle line reads EXACT
## or more from it; and the floor comes from the nearest floor line, which is then no
## further than that plus the ellipse's height over it. That line may be another piece's,
## at most twice as far from this one: it is given this one's reach, so it is in the same
## cube's list.
func _fill_buckets() -> void:
	var stretched := PackedFloat32Array()  # longest / r at each point
	var longest := PackedFloat32Array()
	var middle := PackedFloat32Array()
	for shape: Vector4 in _shapes:
		var cut: PackedFloat32Array = section(shape)
		longest.append(maxf(cut[1], maxf(cut[2], cut[3])))
		stretched.append(longest[-1] / minf(cut[1], minf(cut[2], cut[3])))
		middle.append(cut[0])
		if _shafts != null:  # a shaft's half axes are half the width and half the height
			longest[-1] = maxf(longest[-1], shape.y * 0.5)
			stretched[-1] = maxf(stretched[-1], maxf(shape.x, shape.y) / minf(shape.x, shape.y))
			middle[-1] = maxf(middle[-1], shape.y * 0.5)
	var own := PackedFloat32Array()  # each piece's reach for itself
	for k: int in _points.size() - 1:
		own.append((EXACT + roughness) * maxf(stretched[k], stretched[k + 1]) + maxf(longest[k], longest[k + 1]) + maxf(middle[k], middle[k + 1]))
	for k: int in own.size():
		var reach: float = own[k]
		for n: int in own.size():
			if own[n] > reach and _points[n].distance_to(_points[k]) < 2.0 * own[n] + 2.0 * SEGMENT:
				reach = own[n]
		var box := AABB(_points[k], Vector3.ZERO).expand(_points[k + 1]).grow(reach)
		var low := Vector3i((box.position / BUCKET).floor())
		var high := Vector3i((box.end / BUCKET).floor())
		for x: int in range(low.x, high.x + 1):
			for y: int in range(low.y, high.y + 1):
				for z: int in range(low.z, high.z + 1):
					var at := Vector3i(x, y, z)
					if not _buckets.has(at):
						_buckets[at] = PackedInt32Array()
					_buckets[at].append(k)


## Cave-space box that holds the shape (without roughness or blend). Call prepare() first.
func bounds(_to_cave: Transform3D) -> AABB:
	if _points.is_empty():
		return AABB()
	var box := AABB(_points[0], Vector3.ZERO)
	var wide: float = 0.0
	var high: float = 0.0
	for k: int in _points.size():
		box = box.expand(_points[k])
		wide = maxf(wide, _shapes[k].x * (1.0 if crisp else 0.5))  # a corner's point is further out
		high = maxf(high, _shapes[k].y)
	box.position -= Vector3(wide, 0.5, wide)
	box.size += Vector3(2.0 * wide, high + 0.5, 2.0 * wide)
	if _shafts != null:
		box = box.merge(_shafts.bounds())
	return box


## Signed distance (a bound, exact on the floor) from a cave-space point to the
## passage's surface, negative inside. noise is the CaveRock's, -1..1.
func distance(p: Vector3, noise: float) -> float:
	if _points.size() < 2:
		return INF
	var pieces: PackedInt32Array = _buckets.get(Vector3i((p / BUCKET).floor()), PackedInt32Array())
	if pieces.is_empty():
		return EXACT  # out of every piece's reach: at least that (_fill_buckets)
	if _shafts != null:
		return _with_shafts(p, noise, pieces)
	return _corridor(p, pieces) if crisp else _tunnel(p, noise, pieces)


## distance() of a passage with shafts: the nearest of them and of the pieces that are walked.
func _with_shafts(p: Vector3, noise: float, pieces: PackedInt32Array) -> float:
	var walked := PackedInt32Array()
	var best: float = INF
	for k: int in pieces:
		if _shafts.is_shaft(k):
			best = minf(best, _shafts.distance(k, p, noise, roughness))
		else:
			walked.append(k)
	return best if walked.is_empty() else minf(best, _corridor(p, walked) if crisp else _tunnel(p, noise, walked))


## distance() from the pieces of a built one that are walked: each a straight piece of corridor, level
## where it goes on past its ends to fill a corner.
func _corridor(p: Vector3, pieces: PackedInt32Array) -> float:
	var best: float = INF
	for k: int in pieces:
		var at: Vector4 = _in_piece(k, p)
		var shape: Vector4 = _shapes[k].lerp(_shapes[k + 1], at.w)
		var level: float = _levelness(k)
		var half := Vector2(shape.x, shape.y * level) * 0.5
		var wall: float = CaveForm.rounded_box(Vector2(at.x, at.y * level - half.y), half,
				clampf(shape.w, 0.0, 1.0) * half.x, clampf(shape.z, 0.0, 1.0) * half.x)
		var past: float = at.z if at.z > 0.0 else _to_end(k, p)
		best = minf(best, minf(maxf(wall, past), 0.0) + Vector2(maxf(wall, 0.0), maxf(past, 0.0)).length())
	return best


## How far a point between piece k's ends is from the nearer of them that is a wall (below 0): where the
## corridor goes on, straight or in a gentle bend, there is none.
func _to_end(k: int, p: Vector3) -> float:
	var found: float = -EXACT
	var way: Vector3 = ((_points[k + 1] - _points[k]) * Vector3(1, 0, 1)).normalized()
	if k == 0 or not _goes_on(k - 1):
		found = maxf(found, (_points[k] - p).dot(way) - _mitres[k].x)
	if k == _points.size() - 2 or not _goes_on(k):
		found = maxf(found, (p - _points[k + 1]).dot(way) - _mitres[k].y)
	return found


## Does a corridor go on from piece k to the next, straight or round a corner?
func _goes_on(k: int) -> bool:
	return _laying.open(k + 1)


## Where a point is in piece k of a corridor: across it, over its floor, how far past its ends (below 0:
## between them), and how far along it, 0 to 1.
func _in_piece(k: int, p: Vector3) -> Vector4:
	var a: Vector3 = _points[k]
	var ab: Vector3 = _points[k + 1] - a
	var flat := Vector2(ab.x, ab.z)
	var length: float = flat.length()
	var way: Vector2 = flat / length if length > 1e-4 else Vector2.RIGHT
	var off := Vector2(p.x - a.x, p.z - a.z)
	var along: float = off.dot(way)
	var across: float = off.dot(way.orthogonal())
	var before: float = -along - _mitres[k].x
	var after: float = along - length - _mitres[k].y
	var share: float
	if _laying == null:
		share = clampf(along / maxf(length, 1e-4), 0.0, 1.0)
	else:  # from one plane to the next, or a floor that slopes would have a step where it bends
		var inside: float = clampf(across, -_shapes[k].x * 0.5, _shapes[k].x * 0.5)
		var starts: float = _laying.starts(k, inside)
		share = clampf((along - starts) / maxf(_laying.ends(k, inside) - starts, maxf(length * 0.05, 1e-4)), 0.0, 1.0)
		# It ends there too: going on level, it would dig into the next one's slope, and up into its vault.
		if _laying.open(k):
			before = (a - p).dot(_laying.planes[k])
		if _laying.open(k + 1):
			after = (p - _points[k + 1]).dot(_laying.planes[k + 1])
	return Vector4(across, p.y - a.y - ab.y * share, maxf(before, after), share)


## The cosine of a piece's slope: what is so high over a sloping floor is so much nearer to it.
func _levelness(k: int) -> float:
	var ab: Vector3 = _points[k + 1] - _points[k]
	return Vector2(ab.x, ab.z).length() / maxf(ab.length(), 1e-6)


## The middle of the floor so far along it, x across, y up and z on along it: across a corner its plane. Of the
## passage as it was prepared, like the next two.
func floor_frame(off: float) -> Transform3D:
	var k: int = _piece_at(off)
	var share: float = clampf((off - _offsets[k]) / maxf(_offsets[k + 1] - _offsets[k], 1e-6), 0.0, 1.0)
	var way: Vector3 = _points[k + 1] - _points[k]
	var joint: int = k + roundi(share)
	if absf(_offsets[joint] - off) < 0.05 and joint > 0 and joint < _points.size() - 1:
		way = _laying.planes[joint] if _laying != null else _points[joint + 1] - _points[joint - 1]
	way = (way * Vector3(1, 0, 1)).normalized()
	if way == Vector3.ZERO:
		way = Vector3.BACK
	return Transform3D(Basis(Vector3.UP.cross(way), Vector3.UP, way), _points[k].lerp(_points[k + 1], share))


## How sharply a built one turns there: the tangent of half the angle, 0 between its corners.
func turn_at(off: float) -> float:
	var k: int = _piece_at(off)
	for joint: int in [k, k + 1]:
		if _laying != null and absf(_offsets[joint] - off) < 0.05 and joint > 0 and joint < _points.size() - 1:
			return minf(absf(_laying.turns[joint]), MITRE)
	return 0.0


## How steep it is there, the rise's share of the way.
func slope_at(off: float) -> float:
	var on: Vector3 = _points[_piece_at(off) + 1] - _points[_piece_at(off)]
	return absf(on.y) / maxf(Vector2(on.x, on.z).length(), 0.01)


func _piece_at(off: float) -> int:
	return clampi(_offsets.bsearch(off) - 1, 0, _offsets.size() - 2)


## Works out how pictures are laid in a built one, from its pieces: see Laying.
func _lay() -> Laying:
	var laying := Laying.new()
	var count: int = _points.size() - 1
	for k: int in count:
		var ab: Vector3 = _points[k + 1] - _points[k]
		var flat: float = Vector2(ab.x, ab.z).length()
		laying.ways.append(Vector3(ab.x, 0.0, ab.z) / flat if flat > 1e-4 else Vector3.ZERO)
		laying.lengths.append(flat)
		laying.steep.append(ab.length() / maxf(flat, 1e-4))
	laying.turns.resize(count + 1)
	laying.breaks.resize(count + 1)
	laying.breaks[0] = 2
	laying.breaks[count] = 2
	for n: int in range(1, count):
		var into: Vector3 = laying.ways[n - 1]
		var out: Vector3 = laying.ways[n]
		if into == Vector3.ZERO or out == Vector3.ZERO or (_shafts != null and (_shafts.is_shaft(n - 1) or _shafts.is_shaft(n))):
			laying.breaks[n] = 2
			continue
		laying.turns[n] = Laying.side(into).dot(out) / maxf(1.0 + into.dot(out), 0.2)
		if absf(laying.turns[n]) * _shapes[n].x * 0.5 > Laying.TIGHT * minf(laying.lengths[n - 1], laying.lengths[n]):
			laying.breaks[n] = 1
	for n: int in count + 1:
		laying.planes.append(laying.plane_way(n))
	var from: int = 0
	for n: int in range(1, count + 1):
		if laying.breaks[n] > 0:
			for k: int in range(from, n):
				laying.legs.append(Vector2i(from, n))
			from = n
	for which: int in 2:
		var along := PackedFloat64Array([0.0])
		for n: int in range(1, count):
			var longer: float = laying.turns[n] * _shapes[n].x * 0.5 * (-1.0 if which == 0 else 1.0)
			along.append(along[-1] + (laying.lengths[n - 1] + longer) * laying.steep[n - 1] + longer * laying.steep[n])
		laying.walls.append(along)
	_lay_rows(laying)
	return laying


## Makes the floor of a built one level where it turns too sharply to slope round the corner (Laying.breaks), a
## landing as wide as the corner, and the way between two such as much steeper. True if that changed anything.
func _land() -> bool:
	var count: int = _points.size() - 1
	var at := PackedFloat32Array([0.0])  # how far along each joint is, level
	for k: int in count:
		at.append(at[-1] + _laying.lengths[k])
	var stays: Array[Vector4] = []  # [its first joint, its last, how far along its middle is, how high]
	for n: int in count + 1:
		var here := Vector4(n, n, at[n], _points[n].y)
		if _laying.breaks[n] == 1:
			var reach: float = minf(absf(_laying.turns[n]), MITRE) * _shapes[n].x * 0.5
			while here.x > 0.0 and at[int(here.x)] > at[n] - reach + 0.05:
				here.x -= 1.0
			while here.y < count and at[int(here.y)] < at[n] + reach - 0.05:
				here.y += 1.0
		elif _laying.breaks[n] == 0:
			continue
		if not stays.is_empty() and here.x < stays[-1].y:
			if _laying.breaks[n] == 2:
				if stays[-1].x == 0.0:
					return false  # all of it is one corner
				here.x = stays[-1].x
				stays[-1] = here
			elif stays[-1].z == at[0] or _laying.breaks[int(stays[-1].y)] == 2 and stays[-1].x == stays[-1].y:
				stays[-1].y = here.y
			else:  # corners close together share a landing
				stays[-1] = Vector4(minf(stays[-1].x, here.x), here.y, (stays[-1].z + here.z) * 0.5, (stays[-1].w + here.w) * 0.5)
		else:
			stays.append(here)
	var made := PackedVector3Array(_points)
	for s: int in stays.size():
		for n: int in range(int(stays[s].x), int(stays[s].y) + 1):
			made[n].y = stays[s].w
		if s + 1 == stays.size():
			break
		var from: float = at[int(stays[s].y)]
		var to: float = at[int(stays[s + 1].x)]
		if absf(stays[s + 1].w - stays[s].w) > maxf(to - from, 0.0) * STEEP:
			return false
		for n: int in range(int(stays[s].y) + 1, int(stays[s + 1].x)):
			var was: float = lerpf(stays[s].z, stays[s + 1].z, (at[n] - from) / maxf(to - from, 0.01))
			var k: int = clampi(at.bsearch(was) - 1, 0, count - 1)
			made[n].y = lerpf(_points[k].y, _points[k + 1].y, clampf((was - at[k]) / maxf(_laying.lengths[k], 1e-4), 0.0, 1.0))
	var changed: bool = false
	for n: int in count + 1:
		changed = changed or absf(made[n].y - _points[n].y) > 0.001
	_points = made
	return changed


## Where wall and vault part, and how the vault's rows come out even on the other wall: by the rows of the
## picture on them, which are taken to begin at its edge and halfway up it (a bond has them in pairs).
func _lay_rows(laying: Laying) -> void:
	var on_walls := wall_material as BaseMaterial3D
	if on_walls == null or on_walls.uv1_scale.x <= 0.0:
		return
	var step: float = 0.5 / on_walls.uv1_scale.x
	var spring: float = 0.0
	var round_it: float = 0.0
	for shape: Vector4 in _shapes:
		if _spring(shape) >= shape.y:
			return
		spring += _spring(shape) / _shapes.size()
		round_it += _round(shape) / _shapes.size()
	var part: float = roundf(spring / step) * step
	var whole: float = roundf(round_it / step) * step
	for shape: Vector4 in _shapes:
		if part <= 0.0 or part - _spring(shape) > shape.y - _spring(shape):
			return
		var share: float = (whole - 2.0 * part) / maxf(_round(shape) - 2.0 * part, 0.01)
		if share < 0.65 or share > 1.5:
			whole = 0.0
	laying.part = part
	laying.whole = whole


## How far it is from the floor up a wall, over the vault and down the other one.
func _round(shape: Vector4) -> float:
	var spring: float = _spring(shape)
	var arch: float = shape.y - spring
	return 2.0 * spring + PI * arch + 2.0 * maxf(shape.x * 0.5 - arch, 0.0)


## How far over the floor wall and vault part.
func _parts_at(shape: Vector4) -> float:
	var spring: float = _spring(shape)
	if _laying.part <= spring:
		return _laying.part if _laying.part > 0.0 else spring
	var arch: float = shape.y - spring
	return spring + arch * sin((_laying.part - spring) / arch)


## How pictures are laid in a built corridor that bends.
## Its pieces meet in upright planes that halve the angle between them. The bake cuts the triangles there
## (seams), so that each is of one piece, and lays
## - the walls by how long each of the two really is, so that no brick is stretched, on through every corner;
## - the floor, the vault and a flat ceiling by the middle line, drawn out on the outside of a bend and in
##   on its inside; where it bends too tightly for that they break along the plane, as slabs cut to a corner do.
## A corridor's walls and its vault part about where the vault begins, between two rows of the picture.
class Laying:
	extends RefCounted
	## A bend is too tight from where its inside would be drawn in by more than twice this share of a piece.
	const TIGHT: float = 0.45
	## From this turn on (the tangent of half of it) pieces are cut apart, and from the second lengthwise too.
	const TURNS: float = 0.004
	const BENDS: float = 0.04

	## Of each piece: which way it goes, level; how long that is; how much longer it is by its slope; the first
	## and last joint of the stretch without a break it is in.
	var ways := PackedVector3Array()
	var lengths := PackedFloat32Array()
	var steep := PackedFloat32Array()
	var legs: Array[Vector2i] = []
	## Of each joint: the tangent of half the turn there, above 0 towards side(); is it a break (1), or where the
	## corridor ends or a shaft begins (2)?
	var turns := PackedFloat32Array()
	var breaks := PackedByteArray()
	var planes := PackedVector3Array()  # which way the plane between the pieces faces: on along the corridor
	## How far along the wall each piece begins, for the wall on side() and the other.
	var walls: Array[PackedFloat64Array] = []
	## How far up from the floor wall and vault part (0: where the vault begins), and how far it is laid to be
	## up, over and down again (0: as far as it is; its rows then meet only one of the walls'): _lay_rows().
	var part: float = 0.0
	var whole: float = 0.0

	## Do the two pieces at a joint meet in its plane? Not where one ends or a shaft begins, nor where it turns
	## back so far that the corner would be a spike.
	func open(n: int) -> bool:
		return breaks[n] < 2 and absf(turns[n]) <= CavePassage.MITRE

	## Where a piece begins and ends so far across it, measured along it from its first joint: at the planes, or
	## straight across at a break.
	func starts(k: int, across: float) -> float:
		return across * turns[k] if breaks[k] == 0 else 0.0

	func ends(k: int, across: float) -> float:
		return lengths[k] - (across * turns[k + 1] if breaks[k + 1] == 0 else 0.0)

	## The side of a piece that is counted above 0.
	static func side(way: Vector3) -> Vector3:
		return Vector3(way.z, 0.0, -way.x)

	func plane_way(n: int) -> Vector3:
		if n == 0:
			return ways[0]
		if n == ways.size() or ways[n] == Vector3.ZERO:
			return ways[n - 1]
		return (ways[n - 1] + ways[n]).normalized()


## A plane the triangles are cut along (CaveDressing), and where: joint n (piece -1), or something along a
## piece at so far across it or, `high`, over its floor.
class Seam:
	var plane: Plane
	var box: AABB
	var joint: int = -1
	var piece: int = -1
	var high: bool = false


## Where the triangles of a built one's surface are to be cut before pictures are laid on them.
func seams() -> Array[Seam]:
	var found: Array[Seam] = []
	if _laying == null:
		return found
	for n: int in range(1, _points.size() - 1):
		if _laying.breaks[n] == 2 or (absf(_laying.turns[n]) < Laying.TURNS and not _changes(n)):
			continue
		var seam := Seam.new()
		seam.joint = n
		seam.plane = Plane(_laying.planes[n], _points[n])
		seam.box = AABB(_points[n], Vector3.ZERO).grow(_joint_reach(n)).expand(_points[n] + Vector3.UP * (_shapes[n].y + NEAR_SEAM))
		found.append(seam)
	for k: int in _points.size() - 1:
		var way: Vector3 = _laying.ways[k]
		if way == Vector3.ZERO or (_shafts != null and _shafts.is_shaft(k)):
			continue
		var side: Vector3 = Laying.side(way)
		var around := AABB(_points[k], Vector3.ZERO).expand(_points[k + 1]).grow(maxf(_joint_reach(k), _joint_reach(k + 1)))
		around = around.expand(around.get_center() + Vector3.UP * (maxf(_shapes[k].y, _shapes[k + 1].y) + absf(_points[k].y - _points[k + 1].y) + NEAR_SEAM))
		if _spring(_shapes[k]) < _shapes[k].y and _spring(_shapes[k + 1]) < _shapes[k + 1].y:
			var seam := Seam.new()
			seam.piece = k
			seam.high = true
			seam.box = around
			var from: Vector3 = _points[k] + Vector3.UP * _parts_at(_shapes[k])
			seam.plane = Plane((_points[k + 1] + Vector3.UP * _parts_at(_shapes[k + 1]) - from).cross(side).normalized(), from)
			found.append(seam)
		if (_laying.breaks[k] == 0 and absf(_laying.turns[k]) > Laying.BENDS) \
				or (_laying.breaks[k + 1] == 0 and absf(_laying.turns[k + 1]) > Laying.BENDS):
			for part: int in range(-1, 2):
				var seam := Seam.new()
				seam.piece = k
				seam.box = around
				seam.plane = Plane(side, _points[k] + side * part * _shapes[k].x * 0.25)
				found.append(seam)
	return found


## Do its slope or its shape go on otherwise from a joint than up to it?
func _changes(n: int) -> bool:
	var before := Vector3(_shapes[n].x - _shapes[n - 1].x, _shapes[n].y - _shapes[n - 1].y, _points[n].y - _points[n - 1].y) / maxf(_laying.lengths[n - 1], 0.05)
	var after := Vector3(_shapes[n + 1].x - _shapes[n].x, _shapes[n + 1].y - _shapes[n].y, _points[n + 1].y - _points[n].y) / maxf(_laying.lengths[n], 0.05)
	return before.distance_to(after) > Laying.TURNS or absf(_shapes[n + 1].w - 2.0 * _shapes[n].w + _shapes[n - 1].w) > Laying.TURNS


## How far from a joint its plane still runs through the corridor.
func _joint_reach(n: int) -> float:
	return _shapes[n].x * 0.5 * sqrt(1.0 + minf(_laying.turns[n] * _laying.turns[n], MITRE * MITRE)) + NEAR_SEAM


## Is a seam to cut the surface here? It goes by the point alone, so that triangles that share an edge agree.
func on_seam(seam: Seam, q: Vector3) -> bool:
	if seam.piece < 0:
		var from: Vector3 = q - _points[seam.joint]
		return Vector2(from.x, from.z).length() < _joint_reach(seam.joint) \
				and from.y > -_joint_reach(seam.joint) and from.y < _shapes[seam.joint].y + NEAR_SEAM
	if _beyond(seam.piece, q) > 0.01:
		return false
	var at: Vector4 = _in_piece(seam.piece, q)
	var shape: Vector4 = _shapes[seam.piece].lerp(_shapes[seam.piece + 1], at.w)
	if seam.high:
		return absf(absf(at.x) - shape.x * 0.5) < NEAR_SEAM
	return absf(at.y) < NEAR_SEAM or (absf(at.y - shape.y) < NEAR_SEAM and _spring(shape) >= shape.y)


## How far over the floor a vault begins; its height, if it has none.
func _spring(shape: Vector4) -> float:
	var arch: float = minf(clampf(shape.w, 0.0, 1.0) * shape.x * 0.5, shape.y * 0.5)
	return shape.y - arch if arch >= 0.3 else shape.y


## How far a point is outside the planes that part a piece from the next and its stretch from the others (0:
## between them).
func _beyond(k: int, p: Vector3) -> float:
	var leg: Vector2i = _laying.legs[k]
	var found: float = maxf(0.0, maxf((_points[k] - p).dot(_laying.planes[k]), (p - _points[k + 1]).dot(_laying.planes[k + 1])))
	for n: int in [leg.x, leg.y]:
		if n > 0 and n < _points.size() - 1 and Vector2(p.x - _points[n].x, p.z - _points[n].z).length() < _shapes[n].x * 1.5:
			found = maxf(found, (_points[n] - p if n == leg.x else p - _points[n]).dot(_laying.planes[n]))
	return found


## Where a point of its surface lies on what is laid on it, in metres (see CaveRoom.picture_at): along
## the corridor and down its walls, over a vault from one side to the other; or across and along it, on
## the floor and a flat ceiling. In a shaft, or on the wall it ends at, across each side and down. For a
## built one; `middle` is that of the triangle, which is all of one piece (seams, Laying).
func picture_at(p: Vector3, facing: Vector3, middle: Vector3) -> Vector2:
	var k: int = _piece_of(middle, facing) if _laying != null else -1
	if k < 0:
		return Vector2(p.x, p.z)
	if _shafts != null and _shafts.is_shaft(k):
		var from: Vector3 = p - _shafts.middles[k]
		return Vector2(from.dot(_shafts.sides[k] if absf(facing.dot(_shafts.sides[k])) < 0.7 else _shafts.ups[k]), -p.y)
	var at: Vector4 = _in_piece(k, p)
	var way: Vector3 = _laying.ways[k]
	if absf(facing.dot(way)) > 0.7:
		return Vector2(at.x, -at.y)
	var straight: float = (p - _points[k]).dot(way)
	# By the middle line, from the plane at the piece's one end to that at its other.
	var starts: float = _laying.starts(k, at.x)
	var share: float = (straight - starts) / maxf(_laying.ends(k, at.x) - starts, 0.02)
	var along: float = _offsets[k] + (_offsets[k + 1] - _offsets[k]) * share
	# Triangles are not cut where it goes on as before, so all of this one goes by this piece, past its end too.
	at.y = p.y - lerpf(_points[k].y, _points[k + 1].y, share)
	var shape: Vector4 = _shapes[k].lerp(_shapes[k + 1], clampf(share, -2.0, 3.0))
	var half: float = shape.x * 0.5
	var spring: float = _spring(shape)
	if facing.y > CaveDressing.LEVEL or (facing.y < -CaveDressing.LEVEL and spring >= shape.y):
		return Vector2(at.x, along)
	var up: float = at.y
	var over: Vector4 = _in_piece(k, middle)
	var on_wall: bool = over.y <= _parts_at(_shapes[k].lerp(_shapes[k + 1], over.w))
	if on_wall:
		# The same by the wall's own line: the wall as meshed is not quite on it where it bends.
		var wall: float = half * signf(over.x)
		along = _laying.walls[0 if over.x > 0.0 else 1][k] \
				+ lerpf(_laying.starts(k, wall), _laying.ends(k, wall), share) * _laying.steep[k]
	if spring < shape.y:
		var arch: float = shape.y - spring
		if at.y > spring:
			up = spring + arch * atan2(at.y - spring, maxf(absf(at.x) - half + arch, 0.0)) + maxf(half - arch - absf(at.x), 0.0)
		if on_wall:
			return Vector2(along, -up)
		var part: float = _laying.part
		if _laying.whole > 0.0:
			up = part + (up - part) * (_laying.whole - 2.0 * part) / (_round(shape) - 2.0 * part)
		if at.x < 0.0:
			up = (_laying.whole if _laying.whole > 0.0 else _round(shape)) - up
	return Vector2(along, -up)


## The piece a point of the surface is of, by where it is and which way the surface there faces: not along
## the corridor. -1: none near.
func _piece_of(p: Vector3, facing: Vector3) -> int:
	var found: int = -1
	var best: float = INF
	for k: int in _buckets.get(Vector3i((p / BUCKET).floor()), PackedInt32Array()) as PackedInt32Array:
		var off: float
		if _shafts != null and _shafts.is_shaft(k):
			off = absf(_shafts.distance(k, p, 0.0, 0.0))
		else:
			var at: Vector4 = _in_piece(k, p)
			var shape: Vector4 = _shapes[k].lerp(_shapes[k + 1], at.w)
			off = maxf(absf(at.x) - shape.x * 0.5, 0.0) + 4.0 * _beyond(k, p) + 0.1 * absf(facing.dot(_laying.ways[k])) \
					+ maxf(absf(at.y - shape.y * 0.5) - shape.y * 0.5, 0.0)
		if off < best:
			best = off
			found = k
	return found


## picture_at() never starts again (CaveRoom.picture_round).
func picture_round() -> float:
	return 0.0


## distance() from the pieces that are walked, with a floor.
func _tunnel(p: Vector3, noise: float, pieces: PackedInt32Array) -> float:
	var best: float = INF
	var floor_y: float = 0.0
	var best_shape := Vector4()
	# The floor (and the roof cut) come from the piece the point lies along, the nearest
	# to it; the walls from the nearest tube. Taking the floor from the nearest tube gave
	# steps on slopes: a floor point counted as nearer the next piece's tube, before that
	# piece starts, and took its lower start's height.
	var nearest_line: float = INF
	for k: int in pieces:
		var a: Vector3 = _points[k]
		var b: Vector3 = _points[k + 1]
		var ab: Vector3 = b - a
		var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var shape: Vector4 = _shapes[k].lerp(_shapes[k + 1], t)
		var cut: PackedFloat32Array = section(shape)
		var on: Vector3 = a + ab * t
		# From the ellipse's middle (its upper and lower halves have their own half
		# heights), scaled so it is a circle of the smallest half axis: exact along that
		# axis, an underestimate along the others (safe for a bound).
		var off: Vector3 = p - (on + Vector3.UP * cut[0])
		var half_height: float = cut[2] if off.y >= 0.0 else cut[3]
		var r: float = minf(cut[1], minf(cut[2], cut[3]))
		off.x *= r / cut[1]
		off.z *= r / cut[1]
		off.y *= r / half_height
		var d: float = off.length() - r
		best = minf(best, d)
		var along: float = p.distance_squared_to(on)
		if along < nearest_line:
			nearest_line = along
			floor_y = on.y
			best_shape = shape
	var walls: float = best + roughness * noise
	# A flat roof: the taller ellipse cut at the height, its edges softened (a round
	# arch, roundness 1, is not cut).
	var roof_blend: float = ROOF_BLEND * (1.0 - clampf(best_shape.w, 0.0, 1.0))
	if roof_blend > 0.0:
		walls = CaveField.smooth_max(walls, p.y - floor_y - best_shape.y + roughness * noise, roof_blend)
	# The floor cut, softened less as the floor rounds (a round bottom just touches it,
	# and a soft join would lift it off the floor line).
	return CaveField.smooth_max(walls, floor_y - p.y + roughness * FLOOR_NOISE * noise,
			CaveField.FLOOR_BLEND * (1.0 - clampf(best_shape.z, 0.0, 1.0)))


## The steep stretches of a passage, where it is a tube round its curve (see the top): made from
## the floor line's points, about SEGMENT apart, and the shapes there.
class Shafts:
	extends RefCounted

	## At each point: the tube's middle, half its width and half its height (across the curve),
	## the way its width goes and the way its height goes. Only for points of shafts.
	var middles := PackedVector3Array()
	var halves := PackedVector2Array()
	var sides := PackedVector3Array()
	var ups := PackedVector3Array()
	## How round the floor at the lower end is, at each point.
	var rounds := PackedFloat32Array()
	## Of each piece: how high the lower end of its shaft is, INF where it is no shaft.
	var feet := PackedFloat32Array()
	## Square, and sharp at its foot: a built one's.
	var square: bool = false


	## The shafts of a floor line, or null if it has none.
	static func of(points: PackedVector3Array, shapes: Array[Vector4], built: bool = false) -> Shafts:
		var count: int = points.size() - 1
		var made: Shafts = null
		var k: int = 0
		while k < count:
			var way: float = _steep(points[k], points[k + 1])
			var past: int = k + 1
			if way != 0.0:
				while past < count and _steep(points[past], points[past + 1]) * way > 0.0:
					past += 1
				if absf(points[past].y - points[k].y) >= SHAFT_LEAST * minf(shapes[k].y, shapes[past].y):
					if made == null:
						made = Shafts.new()
						made.square = built
						made._size_to(points.size())
					made._add(points, shapes, k, past)
			k = past
		return made


	## How far from a floor (0) to a shaft (1) a piece is, below 0 if it goes down.
	static func _steep(a: Vector3, b: Vector3) -> float:
		var rise: float = (b.y - a.y) / maxf(a.distance_to(b), 1e-6)
		return signf(rise) * smoothstep(SHAFT_FROM, SHAFT_FULL, absf(rise))


	func _size_to(count: int) -> void:
		middles.resize(count)
		halves.resize(count)
		sides.resize(count)
		ups.resize(count)
		rounds.resize(count)
		feet.resize(count - 1)
		feet.fill(INF)


	## Adds the shaft from one point to another.
	func _add(points: PackedVector3Array, shapes: Array[Vector4], from: int, to: int) -> void:
		# Its width goes the way it does in the passage before and after it, turning evenly from
		# one to the other: straight up, the curve itself does not tell.
		var before: Vector3 = _across(points[from] - points[from - 1]) if from > 0 else Vector3.ZERO
		var after: Vector3 = _across(points[to + 1] - points[to]) if to < points.size() - 1 else Vector3.ZERO
		if before == Vector3.ZERO and after == Vector3.ZERO:
			before = _across(points[to] - points[from])
		if before == Vector3.ZERO:
			before = after if after != Vector3.ZERO else Vector3.RIGHT
		if after == Vector3.ZERO:
			after = before
		if after.dot(before) < 0.0:
			after = -after  # the same width, seen from the other side
		var turn: float = before.signed_angle_to(after, Vector3.UP)
		for n: int in range(from, to + 1):
			var ahead: Vector3 = (points[mini(n + 1, to)] - points[maxi(n - 1, from)]).normalized()
			var steep: float = smoothstep(SHAFT_FROM, SHAFT_FULL, absf(ahead.y))
			var level: float = Vector2(ahead.x, ahead.z).length()
			var side: Vector3 = before.rotated(Vector3.UP, turn * (n - from) / (to - from))
			var own: Vector3 = _across(ahead)
			if own != Vector3.ZERO:  # less steep, the curve does tell
				side = (own if own.dot(side) >= 0.0 else -own).lerp(side, steep)
			side = (side - ahead * side.dot(ahead)).normalized()
			var up: Vector3 = side.cross(ahead)
			if up.y < 0.0:
				up = -up
			var high: float = shapes[n].y * 0.5
			sides[n] = side
			ups[n] = up
			# Where it is hardly steep yet, as much as the passage has across its floor line.
			middles[n] = points[n] + up * high * level
			halves[n] = Vector2(shapes[n].x * 0.5, high * lerpf(level, 1.0, steep))
			rounds[n] = clampf(shapes[n].z, 0.0, 1.0)
		for k: int in range(from, to):
			feet[k] = minf(points[from].y, points[to].y)


	## The way the width of a passage going `ahead` is, level, or ZERO if it goes straight up.
	static func _across(ahead: Vector3) -> Vector3:
		var flat := Vector3(-ahead.z, 0.0, ahead.x)
		return flat.normalized() if flat.length() > 0.02 * ahead.length() else Vector3.ZERO


	func is_shaft(piece: int) -> bool:
		return feet[piece] != INF


	## Signed distance (a bound) from a point to a piece's tube, cut at the shaft's lower end.
	func distance(piece: int, p: Vector3, noise: float, roughness: float) -> float:
		var a: Vector3 = middles[piece]
		var ab: Vector3 = middles[piece + 1] - a
		var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var off: Vector3 = p - (a + ab * t)
		var half: Vector2 = halves[piece].lerp(halves[piece + 1], t)
		var side: Vector3 = sides[piece].lerp(sides[piece + 1], t).normalized()
		var up: Vector3 = ups[piece].lerp(ups[piece + 1], t)
		up = (up - side * up.dot(side)).normalized()
		# Scaled so the tube is a circle of its smaller half axis, as in _tunnel().
		var r: float = minf(half.x, half.y)
		var x: float = off.dot(side)
		var y: float = off.dot(up)
		var along: float = (off - side * x - up * y).length_squared()
		if square:
			var wall: float = CaveForm.rounded_box(Vector2(x, y), half, 0.0, 0.0)
			return maxf(wall if along < 1e-6 else sqrt(maxf(wall, 0.0) * maxf(wall, 0.0) + along), feet[piece] - p.y)
		x *= r / half.x
		y *= r / half.y
		var walls: float = sqrt(x * x + y * y + along) - r + roughness * noise
		return CaveField.smooth_max(walls, feet[piece] - p.y + roughness * FLOOR_NOISE * noise,
				CaveField.FLOOR_BLEND * (1.0 - lerpf(rounds[piece], rounds[piece + 1], t)))


	## A box round the shafts.
	func bounds() -> AABB:
		var box := AABB()
		var first: bool = true
		for piece: int in feet.size():
			if not is_shaft(piece):
				continue
			for n: int in [piece, piece + 1]:
				var around := AABB(middles[n], Vector3.ZERO).grow(maxf(halves[n].x, halves[n].y))
				box = around if first else box.merge(around)
				first = false
		return box


	## The ring round the tube somewhere along a piece.
	func ring(piece: int, t: float, corners: int) -> PackedVector3Array:
		var half: Vector2 = halves[piece].lerp(halves[piece + 1], t)
		var middle: Vector3 = middles[piece].lerp(middles[piece + 1], t)
		var side: Vector3 = sides[piece].lerp(sides[piece + 1], t).normalized()
		var up: Vector3 = ups[piece].lerp(ups[piece + 1], t).normalized()
		var round_it := PackedVector3Array()
		if square:
			for at: Vector2 in CavePassage.box_ring(half, 0.0, 0.0, corners):
				round_it.append(middle + side * at.x + up * at.y)
			return round_it
		for s: int in corners:
			var angle: float = TAU * s / corners
			round_it.append(middle + side * cos(angle) * half.x + up * sin(angle) * half.y)
		return round_it


## The rock of this passage's bridge, as a shape for the baker (CaveRock.shapes puts it
## before the passage itself): see the top.
func deck() -> Deck:
	var made := Deck.new()
	made.passage = self
	made.roughness = CaveForm.roughness_of(self)
	made.blend = CaveForm.blend_of(self)
	return made


class Deck:
	extends RefCounted
	## The slope (the rise's share of a piece's length) from which the deck turns into a
	## round bar, and at which it is one.
	const BAR_FROM: float = 0.5
	const BAR_FULL: float = 0.9
	## How softly the flat top meets the round underside.
	const TOP_BLEND: float = 0.3

	var passage: CavePassage
	var fill: bool = true
	var roughness: float
	var blend: float
	## Of a built passage: a slab with sharp edges.
	var crisp: bool:
		get:
			return passage.crisp

	func prepare(to_cave: Transform3D) -> void:
		passage.prepare(to_cave)

	func bounds(to_cave: Transform3D) -> AABB:
		var box: AABB = passage.bounds(to_cave)
		if box.size == Vector3.ZERO:
			return box
		box.position.y -= passage.bridge_thickness
		box.size.y += passage.bridge_thickness
		return box

	## What the deck is made from, for the cell bake's keys (CaveCellBaker._state).
	func bake_state() -> Array:
		return [var_to_str(passage.curve), passage.width, passage.height, passage.widths, passage.heights,
				passage.bridge_thickness, roughness, blend] + ([true] if crisp else [])

	func picture_at(p: Vector3, facing: Vector3, middle: Vector3) -> Vector2:
		return passage.picture_at(p, facing, middle)

	func picture_round() -> float:
		return 0.0

	func seams() -> Array[Seam]:
		return passage.seams()

	func on_seam(seam: Seam, q: Vector3) -> bool:
		return passage.on_seam(seam, q)

	## Signed distance (a bound) from a cave-space point to the deck's surface, negative
	## inside. Flat on top at the floor line, a half ellipse underneath; a round bar where
	## the curve is steep.
	func distance(p: Vector3, noise: float) -> float:
		var points: PackedVector3Array = passage._points
		if points.size() < 2:
			return INF
		var pieces: PackedInt32Array = passage._buckets.get(Vector3i((p / CavePassage.BUCKET).floor()), PackedInt32Array())
		if pieces.is_empty():
			return CavePassage.EXACT
		var deep: float = passage.bridge_thickness
		if crisp:
			var slab: float = INF
			for k: int in pieces:
				var at: Vector4 = passage._in_piece(k, p)
				var half_slab := Vector2(lerpf(passage._shapes[k].x, passage._shapes[k + 1].x, at.w), deep) * 0.5
				var side: float = CaveForm.rounded_box(Vector2(at.x, at.y * passage._levelness(k) + half_slab.y), half_slab, 0.0, 0.0)
				slab = minf(slab, minf(maxf(side, at.z), 0.0) + Vector2(maxf(side, 0.0), maxf(at.z, 0.0)).length())
			return slab
		var best: float = INF
		var floor_y: float = 0.0
		var bar: float = 0.0
		var nearest_line: float = INF
		for k: int in pieces:
			var a: Vector3 = points[k]
			var b: Vector3 = points[k + 1]
			var ab: Vector3 = b - a
			var length: float = maxf(ab.length(), 1e-6)
			var t: float = clampf((p - a).dot(ab) / (length * length), 0.0, 1.0)
			var half: float = lerpf(passage._shapes[k].x, passage._shapes[k + 1].x, t) * 0.5
			var on: Vector3 = a + ab * t
			var off: Vector3 = p - on
			var steep: float = smoothstep(BAR_FROM, BAR_FULL, absf(ab.y) / length)
			var round_bar: float = off.length() - half
			var r: float = minf(half, deep)
			var squashed := Vector3(off.x * r / half, off.y * r / deep, off.z * r / half)
			var d: float = lerpf(squashed.length() - r, round_bar, steep)
			best = minf(best, d)
			var along: float = off.length_squared()
			if along < nearest_line:
				nearest_line = along
				floor_y = on.y
				bar = steep
		var rock: float = best + roughness * noise
		if bar >= 1.0:
			return rock
		var top: float = CaveField.smooth_max(rock, p.y - floor_y + roughness * CavePassage.FLOOR_NOISE * noise, TOP_BLEND)
		return lerpf(top, rock, bar)


## Draws the preview again (its ports change when other shapes move).
func refresh() -> void:
	_update_preview()


## A ring round the passage's cross-section a distance along the curve, in this node's
## space: the arch over the floor, its bottom cut flat; in a shaft the tube round the curve.
func _ring(offset: float) -> PackedVector3Array:
	var place: Vector2 = _shaft_place(offset)
	if place.x >= 0.0:
		return _here().ring(int(place.x), place.y, PREVIEW_SIDES)
	var length: float = curve.get_baked_length()
	var floor_at: Vector3 = curve.sample_baked(offset, true)
	var ahead: Vector3 = curve.sample_baked(minf(offset + 0.5, length), true) \
			- curve.sample_baked(maxf(offset - 0.5, 0.0), true)
	var side := Vector3(-ahead.z, 0.0, ahead.x).normalized()
	if side == Vector3.ZERO:
		side = Vector3.RIGHT
	var shape: Vector4 = shape_at(offset)
	var ring := PackedVector3Array()
	if crisp:
		var half := Vector2(shape.x, shape.y) * 0.5
		for at: Vector2 in box_ring(half, clampf(shape.w, 0.0, 1.0) * half.x, clampf(shape.z, 0.0, 1.0) * half.x, PREVIEW_SIDES):
			ring.append(floor_at + side * at.x + Vector3.UP * (at.y + half.y))
		return ring
	var cut: PackedFloat32Array = section(shape)
	for s: int in PREVIEW_SIDES:
		var angle: float = TAU * s / PREVIEW_SIDES
		var up: float = cut[0] + sin(angle) * (cut[2] if sin(angle) >= 0.0 else cut[3])
		var across: float = cos(angle) * cut[1]
		# Cut at the floor and the roof: as wide as the ellipse is there.
		var level: float = clampf(up, 0.0, shape.y)
		if not is_equal_approx(level, up):
			var share: float = (level - cut[0]) / (cut[2] if level >= cut[0] else cut[3])
			across = signf(cos(angle)) * cut[1] * sqrt(maxf(1.0 - share * share, 0.0))
		ring.append(floor_at + side * across + Vector3.UP * level)
	return ring


## `count` points (a multiple of 4) round the edge of CaveForm.rounded_box().
static func box_ring(half: Vector2, above: float, below: float, count: int) -> PackedVector2Array:
	var found := PackedVector2Array()
	var each: int = count / 4
	for n: int in each * 4:
		var quarter: int = n / each
		var radius: float = minf(above if quarter < 2 else below, minf(half.x, half.y))
		var middle := Vector2(half.x - radius, half.y - radius) * Vector2(1.0 if quarter % 3 == 0 else -1.0, 1.0 if quarter < 2 else -1.0)
		found.append(middle + Vector2.from_angle((quarter + float(n % each) / (each - 1)) * PI * 0.5) * radius)
	return found


## Redraws the preview once at the end of the frame, however many changes came in it (not
## inside Godot's own handle drag).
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
	if curve == null or curve.point_count < 2:
		return
	var length: float = curve.get_baked_length()
	var count: int = maxi(1, ceili(length / 0.5))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k: int in count + 1:
		for point: Vector3 in _ring(length * k / count):
			tool.add_vertex(point)
	for k: int in count:
		for s: int in PREVIEW_SIDES:
			var a: int = k * PREVIEW_SIDES + s
			var b: int = k * PREVIEW_SIDES + (s + 1) % PREVIEW_SIDES
			for i: int in [a, b, a + PREVIEW_SIDES, b, b + PREVIEW_SIDES, a + PREVIEW_SIDES]:
				tool.add_index(i)
	var mesh: ArrayMesh = tool.commit()
	mesh.surface_set_material(0, _material(EDIT_COLOR if editing else COLOR))
	if editing:
		# A ring at each curve point, the size set there.
		var lines := SurfaceTool.new()
		lines.begin(Mesh.PRIMITIVE_LINES)
		for n: int in curve.point_count:
			var ring: PackedVector3Array = _ring(curve.get_closest_offset(curve.get_point_position(n)))
			for s: int in PREVIEW_SIDES:
				lines.add_vertex(ring[s])
				lines.add_vertex(ring[(s + 1) % PREVIEW_SIDES])
		lines.commit(mesh)
		mesh.surface_set_material(1, _material(RING_COLOR))
	var rock: CaveRock = _rock()
	if rock != null and CaveFrame.has_any(self):
		var from_rock: Transform3D = CaveMap.to_rock(self, rock).affine_inverse()
		var frames := SurfaceTool.new()
		frames.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any: bool = false
		for frame: CaveFrame.Frame in CaveFrame.of(rock, self):
			for corner: Vector3 in CaveFrame.stuff(frame, self).vertices:
				frames.add_vertex(from_rock * corner)
				any = true
		if any:
			frames.commit(mesh)
			mesh.surface_set_material(mesh.get_surface_count() - 1, _material(FRAME_COLOR))
	var port_lines: PackedVector3Array = _port_lines()
	if not port_lines.is_empty():
		var ports := SurfaceTool.new()
		ports.begin(Mesh.PRIMITIVE_LINES)
		for point: Vector3 in port_lines:
			ports.add_vertex(point)
		ports.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material(PORT_COLOR))
	_preview.mesh = mesh


## Lines in this node's space marking its open ends (ports): the ring, a cross on the
## floor and an arrow out.
func _port_lines() -> PackedVector3Array:
	var lines := PackedVector3Array()
	var node: Node = get_parent()
	while node != null and not node is CaveRock:
		node = node.get_parent()
	if node == null:
		return lines
	var rock := node as CaveRock
	var from_cave: Transform3D = CaveMap.to_rock(self, rock).affine_inverse()
	for port: Dictionary in rock.ports():
		if port["passage"] != String(name):
			continue
		var length: float = curve.get_baked_length()
		var ring: PackedVector3Array = _ring(0.0 if port["end"] == 0 else length)
		for s: int in PREVIEW_SIDES:
			lines.append(ring[s])
			lines.append(ring[(s + 1) % PREVIEW_SIDES])
		var at: Vector3 = from_cave * (port["position"] as Vector3)
		var out: Vector3 = from_cave.basis * (port["direction"] as Vector3)
		var tip: Vector3 = at + Vector3.UP * 1.0 + out * 2.5
		var side: Vector3 = out.cross(Vector3.UP).normalized() * 0.5
		lines.append_array([at + Vector3.UP * 1.0, tip, tip, tip - out * 0.7 + side, tip, tip - out * 0.7 - side])
	return lines
