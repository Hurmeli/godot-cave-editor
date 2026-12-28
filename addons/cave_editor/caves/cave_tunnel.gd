@tool
class_name CaveTunnel
extends Path3D
## A rough tube of air along a curve, carved out of a CaveRock: a tunnel, a shaft (a
## steep curve with no flat floor), a crawlspace (a narrow one). With `fill` on it adds
## rock instead. Draw the curve with the editor's path tools.
##
## The floor is cut flat `floor_below` under the curve, so it follows the curve's height
## and can be walked where the curve is not too steep (keep tunnels under about 30
## degrees). Clear height is radius * height_scale + floor_below.

const CARVE_COLOR := Color(0.3, 0.6, 1.0, 0.18)
const FILL_COLOR := Color(0.8, 0.5, 0.2, 0.25)
const PREVIEW_SIDES: int = 10
## Spacing of the points the distance is measured to, in metres.
const SEGMENT: float = 1.0

## Radius at the curve's start, in metres.
@export var radius: float = 2.0:
	set(value):
		radius = value
		_update_preview()
## Radius at the curve's end; 0 keeps the start radius all the way.
@export var end_radius: float = 0.0:
	set(value):
		end_radius = value
		_update_preview()
## The cross-section's height over its width: above 1 a tall, narrow crack (a fissure),
## radius being half its width. The floor is still cut floor_below under the curve.
@export_range(1.0, 10.0, 0.1) var height_scale: float = 1.0:
	set(value):
		height_scale = value
		_update_preview()
## Cuts a flat floor this far below the curve. Off for shafts.
@export var flat_floor: bool = true
@export var floor_below: float = 1.1
## Adds rock instead of carving air.
@export var fill: bool = false:
	set(value):
		fill = value
		_update_preview()
## How far the walls are pushed in and out by noise, in metres.
@export_range(0.0, 3.0, 0.05) var roughness: float = 0.4
## How softly this shape merges with what came before it, in metres.
@export_range(0.0, 5.0, 0.1) var blend: float = 1.0

## Set by prepare(): the curve in cave space as points, with the radius at each.
var _points := PackedVector3Array()
var _radii := PackedFloat32Array()
var _preview: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		if not curve_changed.is_connected(_update_preview):
			curve_changed.connect(_update_preview)
		_update_preview()


## Called by the baker before sampling, with this node's transform in the CaveRock's space.
func prepare(to_cave: Transform3D) -> void:
	_points = PackedVector3Array()
	_radii = PackedFloat32Array()
	if curve == null or curve.point_count < 2:
		return
	# Resampled every SEGMENT metres: the distance is a loop over the segments, and the
	# curve's own baked points (every 0.2 m) would make it five times slower for no gain.
	var length: float = curve.get_baked_length()
	var count: int = maxi(1, ceili(length / SEGMENT))
	for k: int in count + 1:
		var t: float = float(k) / count
		_points.append(to_cave * curve.sample_baked(t * length, true))
		_radii.append(radius_at(t))


## Radius at a fraction (0..1) of the way along the curve.
func radius_at(t: float) -> float:
	return lerpf(radius, end_radius if end_radius > 0.0 else radius, t)


## Cave-space box that holds the shape (without roughness or blend). Call prepare() first.
func bounds(_to_cave: Transform3D) -> AABB:
	if _points.is_empty():
		return AABB()
	var box := AABB(_points[0], Vector3.ZERO)
	for p: Vector3 in _points:
		box = box.expand(p)
	var wide: float = maxf(radius, end_radius)
	box = box.grow(wide)
	var taller: float = wide * (height_scale - 1.0)
	box.position.y -= taller
	box.size.y += 2.0 * taller
	return box


## Signed distance (approximate) from a cave-space point to the shape's surface: negative
## inside. noise is the CaveRock's, -1..1.
func distance(p: Vector3, noise: float) -> float:
	if _points.size() < 2:
		return INF
	var best: float = INF
	var best_y: float = 0.0
	for k: int in _points.size() - 1:
		var a: Vector3 = _points[k]
		var b: Vector3 = _points[k + 1]
		var ab: Vector3 = b - a
		var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var off: Vector3 = p - (a + ab * t)
		# Stretched upright: measured with the height scaled down, which is exact across
		# and underestimates up and down (safe for a distance bound).
		off.y /= height_scale
		var d: float = off.length() - lerpf(_radii[k], _radii[k + 1], t)
		if d < best:
			best = d
			best_y = lerpf(a.y, b.y, t)
	best += roughness * noise
	if flat_floor and not fill:
		best = CaveField.smooth_max(best, best_y - floor_below - p.y, CaveField.FLOOR_BLEND)
	return best


func _update_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _preview == null:
		_preview = CaveField.make_preview(self)
	_preview.material_override = CaveField.preview_material(FILL_COLOR if fill else CARVE_COLOR)
	_preview.mesh = null
	if curve == null or curve.point_count < 2:
		return
	# A low tube along the curve: a ring of PREVIEW_SIDES vertices per baked point.
	var baked: PackedVector3Array = curve.get_baked_points()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var travelled: float = 0.0
	var length: float = maxf(curve.get_baked_length(), 0.001)
	for k: int in baked.size():
		if k > 0:
			travelled += baked[k].distance_to(baked[k - 1])
		var forward: Vector3 = (baked[mini(k + 1, baked.size() - 1)] - baked[maxi(k - 1, 0)]).normalized()
		var side: Vector3 = forward.cross(Vector3.UP)
		if side.length_squared() < 1e-4:
			side = forward.cross(Vector3.RIGHT)
		side = side.normalized()
		var up: Vector3 = side.cross(forward).normalized()
		var r: float = radius_at(travelled / length)
		for s: int in PREVIEW_SIDES:
			var angle: float = TAU * s / PREVIEW_SIDES
			tool.add_vertex(baked[k] + (side * cos(angle) + up * sin(angle) * height_scale) * r)
	for k: int in baked.size() - 1:
		for s: int in PREVIEW_SIDES:
			var a: int = k * PREVIEW_SIDES + s
			var b: int = k * PREVIEW_SIDES + (s + 1) % PREVIEW_SIDES
			for i: int in [a, b, a + PREVIEW_SIDES, b, b + PREVIEW_SIDES, a + PREVIEW_SIDES]:
				tool.add_index(i)
	tool.generate_normals()
	_preview.mesh = tool.commit()
