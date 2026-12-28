class_name CaveForm
extends RefCounted
## What made a drawn room or passage (CaveRoom.form, CavePassage.form): nature, or somebody. A form
## decides how its shape is read, whatever else is set on it; what it is made of is another matter
## (its materials, CaveDressing), so a hall can be cut from the bare rock and a natural room be of
## another stone.
##
## To add one: a name at the end of Kind (scenes store its number), what it makes of the corners, the
## joins and the noise here, and its cross-section in CavePassage.distance.
##
##   NATURAL  as caves are: rounded corners, soft joins, walls roughened by the rock's noise
##   BUILT    as made with tools: flat walls and floors, sharp corners and joins (crisp,
##            DualContouring), no noise; a passage is a corridor with upright walls

enum Kind { NATURAL, BUILT }

## The settings of a room or passage that a form other than NATURAL does not ask for: hidden then,
## and kept for when it is natural again.
const SOFT: Array[StringName] = [&"corner", &"roughness", &"blend"]


## The form of any shape of a cave; those that cannot have one are natural.
static func of(shape: Object) -> Kind:
	var form: Variant = shape.get(&"form")
	return form if form != null else Kind.NATURAL


## How softly a shape merges with what came before it, in metres.
static func blend_of(shape: Object) -> float:
	return 0.0 if of(shape) == Kind.BUILT else shape.blend


## How far the noise pushes its walls, in metres.
static func roughness_of(shape: Object) -> float:
	return 0.0 if of(shape) == Kind.BUILT else shape.roughness


## How far into the rock round a shape its distance counts, past the grid's cells, in metres: as far as it
## is blended and roughened, but for a built one far enough for the bake's black skin (CaveBaker.DARK_DEPTH).
static func margin_of(shape: Object) -> float:
	return 2.0 if of(shape) == Kind.BUILT else shape.blend + shape.roughness


## Signed distance from a point to a box round the origin whose corners are rounded: `half` its half
## width and height, `above` the radius of the two corners above, `below` of the two below.
static func rounded_box(at: Vector2, half: Vector2, above: float, below: float) -> float:
	var radius: float = minf(above if at.y > 0.0 else below, minf(half.x, half.y))
	var past: Vector2 = at.abs() - half + Vector2.ONE * radius
	return minf(maxf(past.x, past.y), 0.0) + past.max(Vector2.ZERO).length() - radius
