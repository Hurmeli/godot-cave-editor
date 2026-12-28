@tool
class_name CaveChamber
extends Node3D
## A rough ellipsoid of air carved out of a CaveRock (a chamber), or with `fill` on, of
## rock added back (a pillar, a rockfall, a hill over the entrance). Place it with its
## position and rotation; set its extents with `size`, not with scale.
##
## The floor is cut flat at `floor_offset` below the centre (world height, whatever the
## rotation), so it can be walked; the walls and roof keep their roughness.
##
## With `block` on it is a box with rounded edges instead of an ellipsoid: a fallen block
## or a slab of rock, usually with fill on (a breakdown's blocks, CaveBreakdown). With an
## `outline` the block is a prism of that polygon instead: flat top and bottom, uneven sides.

const CARVE_COLOR := Color(0.3, 0.6, 1.0, 0.18)
const FILL_COLOR := Color(0.8, 0.5, 0.2, 0.25)

## Full extents of the ellipsoid, in metres.
@export var size: Vector3 = Vector3(12, 6, 10):
	set(value):
		size = value
		_update_preview()
## Height of the flat floor relative to the centre. At or below -size.y / 2 there is no
## flat floor. Ignored for fills.
@export var floor_offset: float = -1.5:
	set(value):
		floor_offset = value
		_update_preview()
## Adds rock instead of carving air.
@export var fill: bool = false:
	set(value):
		fill = value
		_update_preview()
## A box (size its full extents) with edges rounded by `corner` metres, not an ellipsoid.
@export var block: bool = false:
	set(value):
		block = value
		_update_preview()
@export_range(0.0, 3.0, 0.05) var corner: float = 0.5
## For a block: its outline seen from above, a polygon in local x/z (any that does not
## cross itself: it may have bays and noses), each point a share of the half extents
## (-1..1). Empty for a plain box. Top and bottom stay flat.
@export var outline: PackedVector2Array = PackedVector2Array():
	set(value):
		outline = value
		_update_preview()
## For a block with an outline: its top cut by a sloping plane, which rises by this much
## a metre along local x and z and passes `top_drop` under the flat top at the block's
## middle. The flat top still caps it (where the plane is higher): a ledge whose top
## leans, or one that slopes up to a level part. Zero for a flat top.
@export var top_slope: Vector2 = Vector2.ZERO
@export var top_drop: float = 0.0
## How far the walls are pushed in and out by noise, in metres.
@export_range(0.0, 3.0, 0.05) var roughness: float = 0.5
## How softly this shape merges with what came before it, in metres.
@export_range(0.0, 5.0, 0.1) var blend: float = 1.5
## Meshed with sharp edges where it makes the surface (DualContouring): a ledge, a
## broken face. For a true corner set corner and blend to 0 and keep roughness low.
@export var crisp: bool = false

## Set by prepare(): cave-space to local, the radii, the floor height in cave space.
var _to_local: Transform3D
var _radii: Vector3
var _floor_y: float
var _has_floor: bool
## The outline's corners in metres (local x/z), no corner twice.
var _sides := PackedVector2Array()
var _preview: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		_update_preview()


## Called by the baker before sampling, with this node's transform in the CaveRock's space.
func prepare(to_cave: Transform3D) -> void:
	_to_local = to_cave.orthonormalized().affine_inverse()
	_radii = size * 0.5
	_floor_y = to_cave.origin.y + floor_offset
	_has_floor = not fill and floor_offset > -_radii.y
	_sides.clear()
	if block and outline.size() >= 3:
		for point: Vector2 in outline:
			var corner_at: Vector2 = point * Vector2(_radii.x, _radii.z)
			if _sides.is_empty() or corner_at.distance_to(_sides[_sides.size() - 1]) > 1e-4:
				_sides.append(corner_at)
		if _sides.size() > 1 and _sides[0].distance_to(_sides[_sides.size() - 1]) <= 1e-4:
			_sides.remove_at(_sides.size() - 1)
		if _sides.size() < 3:
			_sides.clear()


## Cave-space box that holds the shape (without roughness or blend).
func bounds(to_cave: Transform3D) -> AABB:
	var basis: Basis = to_cave.basis.orthonormalized()
	var half := Vector3(
		absf(basis.x.x) * _r().x + absf(basis.y.x) * _r().y + absf(basis.z.x) * _r().z,
		absf(basis.x.y) * _r().x + absf(basis.y.y) * _r().y + absf(basis.z.y) * _r().z,
		absf(basis.x.z) * _r().x + absf(basis.y.z) * _r().y + absf(basis.z.z) * _r().z)
	return AABB(to_cave.origin - half, half * 2.0)


## Signed distance (approximate) from a cave-space point to the shape's surface: negative
## inside. noise is the CaveRock's, -1..1.
func distance(p: Vector3, noise: float) -> float:
	var local: Vector3 = _to_local * p
	if block:
		# Rounded box (Inigo Quilez), exact.
		var r: float = minf(corner, minf(_radii.x, minf(_radii.y, _radii.z)))
		var box: float
		if _sides.is_empty():
			var q: Vector3 = local.abs() - (_radii - Vector3.ONE * r)
			box = q.max(Vector3.ZERO).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0) - r
		else:
			# A prism: the exact distance to the polygon (Inigo Quilez: the nearest side,
			# inside if a ray from the point crosses the outline an odd number of times),
			# moved in by r, then as the box with y.
			var at := Vector2(local.x, local.z)
			var nearest: float = INF
			var inside: bool = false
			var count: int = _sides.size()
			var a: Vector2 = _sides[count - 1]
			for n: int in count:
				var b: Vector2 = _sides[n]
				var edge: Vector2 = a - b
				var to: Vector2 = at - b
				nearest = minf(nearest, (to - edge * clampf(to.dot(edge) / edge.length_squared(), 0.0, 1.0)).length_squared())
				var above: bool = at.y >= b.y
				var below: bool = at.y < a.y
				var left: bool = edge.x * to.y > edge.y * to.x
				if (above and below and left) or (not above and not below and not left):
					inside = not inside
				a = b
			var across: float = sqrt(nearest) * (-1.0 if inside else 1.0) + r
			var upright: float = absf(local.y) - _radii.y
			if top_slope != Vector2.ZERO:
				upright = maxf(upright, (local.y - (_radii.y - top_drop) - top_slope.x * local.x - top_slope.y * local.z)
						/ sqrt(1.0 + top_slope.length_squared()))
			var q2 := Vector2(across, upright + r)
			box = q2.max(Vector2.ZERO).length() + minf(maxf(q2.x, q2.y), 0.0) - r
		box += roughness * noise
		if _has_floor:
			box = CaveField.smooth_max(box, _floor_y - p.y, CaveField.FLOOR_BLEND)
		return box
	# Ellipsoid bound (Inigo Quilez): exact on the surface, close to it nearby.
	var k0: float = (local / _radii).length()
	var k1: float = (local / (_radii * _radii)).length()
	var d: float
	if k0 >= 1.0:
		d = k0 * (k0 - 1.0) / k1
	else:
		# Inside, the bound is right near the wall but falls to 0 at the centre, and
		# (k0 - 1) * the smallest radius is right at the centre but far too shallow near
		# the long walls of a flat shape (a hall), where the noise would then push the
		# wall metres in and out. Take the deeper of the two, never deeper than the
		# smallest radius (no point is further than that from the surface).
		var smallest: float = minf(_radii.x, minf(_radii.y, _radii.z))
		d = (k0 - 1.0) * smallest
		if k1 > 1e-6:
			d = minf(d, k0 * (k0 - 1.0) / k1)
		d = maxf(d, -smallest)
	d += roughness * noise
	if _has_floor:
		d = CaveField.smooth_max(d, _floor_y - p.y, CaveField.FLOOR_BLEND)
	return d


func _r() -> Vector3:
	return size * 0.5


func _update_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _preview == null:
		_preview = CaveField.make_preview(self)
	if block:
		_preview.mesh = BoxMesh.new()  # 1 m, scaled to size
	else:
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 24
		sphere.rings = 12
		_preview.mesh = sphere
	_preview.scale = size
	_preview.material_override = CaveField.preview_material(FILL_COLOR if fill else CARVE_COLOR)
