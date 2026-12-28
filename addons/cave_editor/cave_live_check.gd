@tool
extends RefCounted
## The layout check while editing: the cave editor polls the
## drawn cave being edited, and when its shapes have changed and then stayed still for
## QUIET seconds (and no mouse button is held, so not in the middle of a drag) it runs the
## quick check (CaveLayoutCheck.quick; a tenth of a second to a second) and shows the
## findings: a count in the 3D view's toolbar, the list in its tooltip, and numbered red
## rings at their places in the 3D view (orange for notes). Thin rock needs sampling, so
## it is left to the CaveRock's Check layout button.

const QUIET: float = 0.4
const RING := Color(1.0, 0.15, 0.1, 0.95)
const NOTE_RING := Color(1.0, 0.6, 0.1, 0.8)

## The cave checked and what was found, in its space.
var rock: CaveRock
var found: Array[Dictionary] = []
var _key: int = 0
var _changed_at: int = -1


## Call often. Returns true when the findings were worked out again.
func poll(cave: CaveRock) -> bool:
	if cave != rock:
		rock = cave
		_key = 0
		found = []
	if rock == null:
		return false
	var key: int = shapes_key(rock)
	var now: int = Time.get_ticks_msec()
	if key != _key:
		_key = key
		_changed_at = now
		return false
	if _changed_at < 0 or now - _changed_at < QUIET * 1000.0 \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		return false
	_changed_at = -1
	found = CaveLayoutCheck.quick(rock)
	return true


## Forget the findings (the check turned off, or no drawn cave is edited).
func clear() -> void:
	rock = null
	found = []
	_key = 0


## A hash of everything the quick check reads: each shape's place, curve, sizes and
## painting, and the Start markers. `within`: of what may reach into that box only (in the cave's space).
static func shapes_key(cave: CaveRock, within: AABB = AABB()) -> int:
	var parts: Array = []
	for node: Node in cave.find_children("*", "", true, false):
		if within.has_surface() and (node is CavePassage or node is CaveRoom) and not CaveMap.box_of(node, CaveMap.to_rock(node, cave)).intersects(within):
			continue
		if node is CavePassage:
			var passage := node as CavePassage
			parts.append([CaveMap.to_rock(passage, cave), _curve_points(passage.curve), passage.widths,
					passage.heights, passage.floors, passage.roofs, passage.width, passage.height,
					passage.floor_roundness, passage.roof_roundness, passage.joins, passage.form])
		elif node is CaveRoom:
			var room := node as CaveRoom
			parts.append([CaveMap.to_rock(room, cave), _curve_points(room.curve), room.height, room.roof,
					room.wall_height, room.corner, room.lean, room.undercut, room.undercut_height, room.unevenness,
					room.bay_size, room.outline_seed, room.floor_heights, room.wall_heights, room.leans, room.undercuts,
					room.floor_middle, room.floor_swells, room.swell_size, room.floor_seed, room.bake_state(),
					room.top_x, room.top_z, room.ridge_turn, room.ridge_winding, room.ridge_seed, room.form])
		elif node is CavePillar:
			var pillar := node as CavePillar
			parts.append([CaveMap.to_rock(pillar, cave), pillar.width, pillar.length, pillar.flare, pillar.unevenness,
					pillar.shape_seed, pillar.form, pillar.section, pillar.plinth])
		elif node is CavePaint:
			parts.append([CaveMap.to_rock(node, cave), (node as CavePaint).columns.hash()])
		elif node is Marker3D and String(node.name).begins_with("Start"):
			parts.append(CaveMap.to_rock(node, cave).origin)
	return hash(parts)


static func _curve_points(curve: Curve3D) -> Array:
	var points: Array = []
	if curve != null:
		for n: int in curve.point_count:
			points.append([curve.get_point_position(n), curve.get_point_in(n), curve.get_point_out(n)])
	return points


## The toolbar's text: how many problems and notes.
func summary() -> String:
	var notes: int = found.filter(func(finding: Dictionary) -> bool: return finding["note"]).size()
	var problems: int = found.size() - notes
	if found.is_empty():
		return "Layout ok"
	if problems == 0:
		return "Layout ok, %d note(s)" % notes
	return "Layout: %d warning(s)%s" % [problems, ", %d note(s)" % notes if notes > 0 else ""]


## The toolbar's tooltip: the findings, numbered as in the 3D view.
func details() -> String:
	if found.is_empty():
		return "The quick layout check finds nothing (thin rock: the CaveRock's Check layout button)"
	var lines := PackedStringArray()
	for n: int in found.size():
		lines.append("%d  %s%s" % [n + 1, "note: " if found[n]["note"] else "", found[n]["text"]])
	return "\n".join(lines)


## Numbered rings at the findings' places, over the 3D view.
func draw(overlay: Control, camera: Camera3D) -> void:
	if rock == null or not is_instance_valid(rock) or not rock.is_inside_tree() or camera == null:
		return
	var font: Font = ThemeDB.fallback_font
	for n: int in found.size():
		var place: Vector3 = rock.global_transform * (found[n]["position"] as Vector3)
		if camera.is_position_behind(place):
			continue
		var at: Vector2 = camera.unproject_position(place)
		var color: Color = NOTE_RING if found[n]["note"] else RING
		overlay.draw_arc(at, 14.0, 0.0, TAU, 32, Color(0, 0, 0, 0.7), 5.0)
		overlay.draw_arc(at, 14.0, 0.0, TAU, 32, color, 3.0)
		overlay.draw_string_outline(font, at + Vector2(16, 6), str(n + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 4, Color(0, 0, 0))
		overlay.draw_string(font, at + Vector2(16, 6), str(n + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, color)
