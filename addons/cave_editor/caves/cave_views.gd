class_name CaveViews
extends RefCounted
## Pictures of a cave drawn from its sampled rock, without rendering, so its shape can be judged before anyone walks it.
## addons/cave_editor/caves/view_caves.gd makes them from the command line. Every picture has north (-z) up and +x to
## the right.
##
##   plan.png     the floor seen from above, coloured by height (contours every metre,
##                darker every 5 m). Where there is more than one floor, the highest is
##                shown, dotted white. Floors with under CRAWL of headroom are darker; grass
##                under open sky is green, solid rock dark grey. Red rings are rock thinner
##                than the cave's minimum (CaveWallCheck, only when asked for), the white
##                line the route below, numbers the chambers of a generated cave (its
##                "cave" metadata).
##   slice_<y>.png  the cave cut level at height y (and slices.png, all of them at half
##                size): rock grey, darker deeper in; air blue where a floor is within
##                STAND below (standing room at that level), beige above.
##   section.png  the cave cut upright along its longest walk from the grass, unrolled,
##                ROW metres a row: rock and air with a red 1.8 m figure on the floor every
##                FIGURE metres. Under each row, a strip of the same walk from above at head
##                height, STRIP metres either side: the passage's width, the route its
##                centre line.

## The plan and the slices are scaled so their longer side is about SIZE pixels, at
## least 2 and at most 8 pixels per grid point; the section so a row is about SIZE
## pixels wide, 4 to 12 pixels per metre.
const SIZE: int = 1400

## Pixels per grid point in the plan and slices, and per metre in the section, for the
## cave being drawn (draw sets them).
static var _px: int = 2
static var _section_px: float = 4.0
## Slices are this far apart, from just over the lowest floor up.
const SLICE_STEP: float = 3.0
## A slice shows air as standing room where a floor is at most this far below.
const STAND: float = 2.0
## Headroom (metres) the route needs, and under which a floor is drawn darker.
const CLEAR: float = 1.5
const CRAWL: float = 1.8
## Grid points the route may step up or down between neighbouring columns.
const STEP: int = 2
## Section: metres of walk per row, a figure every FIGURE metres, the strip reaches STRIP
## metres either side at HEAD over the floor, the section stops TOP metres over the grass.
const ROW: float = 200.0
const FIGURE: float = 20.0
const STRIP: float = 15.0
const HEAD: float = 1.5
const TOP: float = 8.0
## Grass counts as surface above this height.
const GRASS: float = -0.75

const ROCK := Color(0.17, 0.17, 0.18)
const AIR := Color(0.93, 0.9, 0.84)
const STANDING := Color(0.62, 0.78, 0.92)
const GRASS_COLOR := Color(0.47, 0.6, 0.4)
const THIN := Color(0.95, 0.1, 0.1)
const ROUTE := Color(1, 1, 1)
const FIGURE_COLOR := Color(0.85, 0.1, 0.1)
const LABEL := Color(0, 0, 0)
const LABEL_BACK := Color(1, 1, 1)
## Height colours, deepest first.
const RAMP: Array[Color] = [
	Color(0.18, 0.2, 0.55), Color(0.15, 0.5, 0.8), Color(0.2, 0.7, 0.6),
	Color(0.55, 0.8, 0.3), Color(0.95, 0.85, 0.25), Color(0.95, 0.5, 0.2),
]
## A 3 x 5 pixel font for labels.
const GLYPHS: Dictionary = {
	"0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"],
	"2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
	"4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
	"6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."],
	"8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
	"-": ["...", "...", "###", "...", "..."], ".": ["...", "...", "...", "...", ".#."],
	"m": ["...", "...", "###", "###", "#.#"], " ": ["...", "...", "...", "...", "..."],
}


## Draws every picture of the cave into out_dir (a res:// or absolute folder, made if
## missing). Returns {seconds: {field, floors, route, walls, draw}, grid (Vector3i),
## floor_area (m², cave floor under rock), levels (most floors over one spot), lowest,
## highest (cave floor heights), route (metres), thin (CaveWallCheck findings), files}.
## The wall check (thin rock, red rings) only with walls: it takes as long as sampling.
static func draw(rock: CaveRock, out_dir: String, walls: bool = false) -> Dictionary:
	var seconds: Dictionary = {}
	var lap: int = Time.get_ticks_usec()
	var field: CaveField = CaveBaker.sample(rock)
	lap = _lap(seconds, "field", lap)
	var floors: Dictionary = _floors(field)
	lap = _lap(seconds, "floors", lap)
	var route: PackedVector3Array = _route(field, floors)
	lap = _lap(seconds, "route", lap)
	var thin: Array[Dictionary] = []
	if walls:
		thin = CaveWallCheck.find_thin_rock(field, rock.min_wall)
	lap = _lap(seconds, "walls", lap)
	_px = clampi(SIZE / maxi(field.size.x, field.size.z), 2, 8)
	_section_px = clampf(SIZE / clampf(_length(route), 1.0, ROW), 4.0, 12.0)

	var folder: String = ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(folder)
	var files: Array[String] = []
	var meta: Dictionary = rock.get_meta(&"cave", {})
	var plan: Image = _plan(field, floors, route, thin, meta.get("rooms", []))
	files.append(_save(plan, folder, "plan"))
	var slices: Array[Image] = []
	var y: float = floors["lowest"] + 1.0
	var top: float = minf(-0.5, field.region().end.y)
	while y <= top:
		var slice: Image = _slice(field, y, thin)
		slices.append(slice)
		files.append(_save(slice, folder, "slice_%s" % _height_name(y)))
		y += SLICE_STEP
	if not slices.is_empty():
		files.append(_save(_tile(slices), folder, "slices"))
	if route.size() > 1:
		files.append(_save(_section(field, route), folder, "section"))
	_lap(seconds, "draw", lap)
	return {
		"seconds": seconds, "grid": field.size, "floor_area": floors["area"], "levels": floors["levels"],
		"lowest": floors["lowest"], "highest": floors["highest"], "route": _length(route),
		"thin": thin if walls else null, "files": files,
	}


## One line for the log.
static func summary(cave_name: String, stats: Dictionary) -> String:
	var seconds: Dictionary = stats["seconds"]
	return "[cave views] %s: %.1f s (field %.1f, floors %.1f, route %.1f, walls %.1f, draw %.1f), grid %s, floor %.0f m² from %.1f to %.1f m, up to %d floors over one spot, longest walk %.0f m, %s, %d pictures" % [
		cave_name, _total(seconds), seconds["field"], seconds["floors"], seconds["route"], seconds["walls"], seconds["draw"],
		stats["grid"], stats["floor_area"], stats["lowest"], stats["highest"], stats["levels"], stats["route"],
		"walls not checked" if stats["thin"] == null else "%d thin place(s)" % (stats["thin"] as Array).size(), (stats["files"] as Array).size()]


## Every floor of every column of the grid: an air point with rock right under it. The
## surface is grass under open sky above GRASS (the hill over a cave too); every other
## floor is the cave's. Returns {walk: PackedByteArray over the grid, 1 at floors with
## CLEAR headroom; per column: surface_y (PackedFloat32Array, NAN without), top_y and
## top_head (the highest cave floor's height and headroom, NAN without), count
## (PackedByteArray: cave floors); area, levels, lowest, highest (of cave floors)}.
static func _floors(field: CaveField) -> Dictionary:
	var sx: int = field.size.x
	var sy: int = field.size.y
	var sz: int = field.size.z
	var values: PackedFloat32Array = field.values
	var walk := PackedByteArray()
	walk.resize(values.size())
	var columns: int = sx * sz
	var top_y := PackedFloat32Array()
	top_y.resize(columns)
	top_y.fill(NAN)
	var top_head := PackedFloat32Array()
	top_head.resize(columns)
	var surface_y := PackedFloat32Array()
	surface_y.resize(columns)
	surface_y.fill(NAN)
	var count := PackedByteArray()
	count.resize(columns)
	var need: int = ceili(CLEAR / field.cell)
	var area: int = 0
	var levels: int = 0
	var lowest: float = INF
	var highest: float = -INF
	for k: int in sz:
		for i: int in sx:
			var column: int = i + sx * k
			var run: int = 0  # air points over this one, this one included
			var sky: bool = true  # no rock yet over this point
			var found: int = 0
			for j: int in range(sy - 1, 0, -1):
				var at: int = i + sx * (j + sy * k)
				var here: float = values[at]
				if here >= 0.0:
					run = 0
					sky = false
					continue
				run += 1
				var under: float = values[at - sx]
				if under < 0.0:
					continue
				var y: float = field.origin.y + field.cell * (j - 1 + under / (under - here))
				if run >= need:
					walk[at] = 1
				if sky and y > GRASS:
					surface_y[column] = y
					continue
				found += 1
				if found == 1:
					top_y[column] = y
					top_head[column] = run * field.cell
				lowest = minf(lowest, y)
				highest = maxf(highest, y)
			count[column] = mini(found, 255)
			levels = maxi(levels, found)
			if found > 0:
				area += 1
	if lowest == INF:
		lowest = 0.0
		highest = 0.0
	return {
		"walk": walk, "surface_y": surface_y, "top_y": top_y, "top_head": top_head, "count": count,
		"area": area * field.cell * field.cell, "levels": levels, "lowest": lowest, "highest": highest,
	}


## The longest walk into the cave: from all the grass under open sky (and the floor under
## each of the cave's Start markers, CaveField.starts) at once, a search
## over floors with CLEAR headroom, stepping at most STEP grid points up or down between
## neighbouring columns, to the floor furthest from any grass. Returns its floor points
## from the grass in, grid point by grid point (empty if the cave has no floor to walk).
static func _route(field: CaveField, floors: Dictionary) -> PackedVector3Array:
	var sx: int = field.size.x
	var sy: int = field.size.y
	var sz: int = field.size.z
	var walk: PackedByteArray = floors["walk"]
	var surface_y: PackedFloat32Array = floors["surface_y"]
	var seen := PackedByteArray()
	seen.resize(walk.size())
	var from: Dictionary[int, int] = {}
	var queue := PackedInt32Array()
	for k: int in sz:
		for i: int in sx:
			var column: int = i + sx * k
			if is_nan(surface_y[column]):
				continue
			var j: int = int(floor((surface_y[column] - field.origin.y) / field.cell)) + 1
			var at: int = i + sx * (j + sy * k)
			if j < sy and walk[at] == 1:
				seen[at] = 1
				from[at] = -1
				queue.append(at)
	for start: int in field.start_points():  # and from the floor under each Start marker
		var at: int = start
		while at - sx >= 0 and field.values[at - sx] <= 0.0:
			at -= sx
		if walk[at] == 1 and seen[at] == 0:
			seen[at] = 1
			from[at] = -1
			queue.append(at)
	var head: int = 0
	var last: int = -1
	while head < queue.size():
		var at: int = queue[head]
		head += 1
		last = at
		var i: int = at % sx
		var j: int = (at / sx) % sy
		var k: int = at / (sx * sy)
		for dk: int in range(-1, 2):
			var nk: int = k + dk
			if nk < 0 or nk >= sz:
				continue
			for di: int in range(-1, 2):
				var ni: int = i + di
				if (di == 0 and dk == 0) or ni < 0 or ni >= sx:
					continue
				for dj: int in range(-STEP, STEP + 1):
					var nj: int = j + dj
					if nj < 1 or nj >= sy:
						continue
					var next: int = ni + sx * (nj + sy * nk)
					if walk[next] == 1 and seen[next] == 0:
						seen[next] = 1
						from[next] = at
						queue.append(next)
	var points := PackedVector3Array()
	var at: int = last
	while at >= 0:
		var j: int = (at / sx) % sy
		points.append(field.position_of(at % sx, j, at / (sx * sy)))
		at = from[at]
	points.reverse()
	return points


## Each point the average of its neighbours up to reach either side.
static func _smooth(points: PackedVector3Array, reach: int) -> PackedVector3Array:
	var smoothed := PackedVector3Array()
	for n: int in points.size():
		var sum := Vector3.ZERO
		var used: int = 0
		for m: int in range(maxi(0, n - reach), mini(points.size(), n + reach + 1)):
			sum += points[m]
			used += 1
		smoothed.append(sum / used)
	return smoothed


static func _plan(field: CaveField, floors: Dictionary, route: PackedVector3Array, thin: Array[Dictionary],
		rooms: Array) -> Image:
	var sx: int = field.size.x
	var sz: int = field.size.z
	var top_y: PackedFloat32Array = floors["top_y"]
	var top_head: PackedFloat32Array = floors["top_head"]
	var surface_y: PackedFloat32Array = floors["surface_y"]
	var count: PackedByteArray = floors["count"]
	var lowest: float = floors["lowest"]
	var highest: float = floors["highest"]
	var legend: int = 34
	var image := Image.create_empty(sx * _px, sz * _px + legend, false, Image.FORMAT_RGB8)
	image.fill(Color.WHITE)
	for k: int in sz:
		for i: int in sx:
			var column: int = i + sx * k
			var y: float = top_y[column]
			var color: Color = ROCK
			var cave: bool = false
			if is_nan(y):
				color = ROCK if is_nan(surface_y[column]) else GRASS_COLOR
			else:
				cave = true
				color = _ramp(y, lowest, highest)
				if top_head[column] < CRAWL:
					color = color.darkened(0.45)
				# Contours: where this column's metre (or 5 m) differs from a neighbour's.
				for other: int in [column + 1 if i + 1 < sx else -1, column + sx if k + 1 < sz else -1]:
					if other < 0 or is_nan(top_y[other]):
						continue
					if floori(y / 5.0) != floori(top_y[other] / 5.0):
						color = color.darkened(0.6)
						break
					if floori(y) != floori(top_y[other]):
						color = color.darkened(0.25)
			for py: int in _px:
				for px: int in _px:
					var c: Color = color
					if cave and count[column] > 1 and (px + i) % 2 == 0 and (py + k) % 2 == 0:
						c = c.lerp(Color.WHITE, 0.7)
					image.set_pixel(i * _px + px, k * _px + py, c)
	_grid(image, field, sz * _px)
	var path: PackedVector3Array = _smooth(route, 3)
	for outline: bool in [true, false]:
		for n: int in path.size() - 1:
			var a: Vector2i = _to_plan(field, path[n])
			var b: Vector2i = _to_plan(field, path[n + 1])
			if outline:
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					_line(image, a + d, b + d, LABEL)
			else:
				_line(image, a, b, ROUTE)
	for place: Dictionary in thin:
		_ring(image, _to_plan(field, place["position"]), 7, THIN)
	for n: int in rooms.size():
		var room: Dictionary = rooms[n]
		_label(image, _to_plan(field, room["floor"]), str(n), true)
	# Legend: the height ramp with its ends and every 5 m labelled.
	var bar_y: int = sz * _px + 4
	var bar_w: int = mini(image.get_width() - 20, 400)
	for x: int in bar_w:
		var c: Color = _ramp(lerpf(lowest, highest, float(x) / (bar_w - 1)), lowest, highest)
		for yy: int in 10:
			image.set_pixel(10 + x, bar_y + yy, c)
	for metre: int in range(ceili(lowest / 5.0) * 5, floori(highest) + 1, 5):
		var x: int = 10 + roundi((metre - lowest) / maxf(highest - lowest, 0.01) * (bar_w - 1))
		_label(image, Vector2i(x, bar_y + 18), "%dm" % metre, false)
	return image


## The cave cut level at the grid layer nearest height y.
static func _slice(field: CaveField, y: float, thin: Array[Dictionary]) -> Image:
	var sx: int = field.size.x
	var sy: int = field.size.y
	var sz: int = field.size.z
	var j: int = clampi(roundi((y - field.origin.y) / field.cell), 1, sy - 1)
	var stand: int = ceili(STAND / field.cell)
	var image := Image.create_empty(sx * _px, sz * _px, false, Image.FORMAT_RGB8)
	for k: int in sz:
		for i: int in sx:
			var at: int = i + sx * (j + sy * k)
			var value: float = field.values[at]
			var color: Color
			if value >= 0.0:
				color = ROCK.lightened(0.25 * (1.0 - clampf(value / 3.0, 0.0, 1.0)))
			else:
				color = AIR
				for down: int in range(1, stand + 1):
					if j - down < 0:
						break
					if field.values[at - down * sx] >= 0.0:
						color = STANDING
						break
			image.fill_rect(Rect2i(i * _px, k * _px, _px, _px), color)
	_grid(image, field, sz * _px)
	var height: float = field.origin.y + j * field.cell
	for place: Dictionary in thin:
		var at: Vector3 = place["position"]
		if absf(at.y - height) <= 2.0:
			_ring(image, _to_plan(field, at), 7, THIN)
	_label(image, Vector2i(6, 6), "%sm" % _height_name(height), true, 5)
	return image


## The walk unrolled: rows of ROW metres, each a section (rock and air from the bottom of
## the grid up to TOP over the grass) over a strip seen from above at head height.
static func _section(field: CaveField, route: PackedVector3Array) -> Image:
	var step: float = 1.0 / _section_px
	# The route's grid steps zigzag: the cut follows them (it stays in the air), the strip
	# runs square to the smoothed route.
	var smoothed: PackedVector3Array = _smooth(route, 6)
	var walked := PackedVector3Array()  # route resampled every step metres
	var tangents := PackedVector3Array()
	var carry: float = 0.0
	for n: int in route.size() - 1:
		var a: Vector3 = route[n]
		var b: Vector3 = route[n + 1]
		var span: float = a.distance_to(b)
		var heading: Vector3 = smoothed[mini(n + 1, smoothed.size() - 1)] - smoothed[maxi(n - 1, 0)]
		var t: float = carry
		while t < span:
			walked.append(a.lerp(b, t / span))
			tangents.append((heading * Vector3(1, 0, 1)).normalized())
			t += step
		carry = t - span
	var bottom: float = field.origin.y
	var top: float = TOP
	var high: int = ceili((top - bottom) * _section_px)
	var strip: int = ceili(STRIP * 2.0 * _section_px)
	var row_w: int = ceili(ROW * _section_px)
	var rows: int = ceili(float(walked.size()) / row_w)
	var gap: int = 16
	var row_h: int = high + strip + gap + 12
	var image := Image.create_empty(mini(row_w, walked.size()) + 2, rows * row_h, false, Image.FORMAT_RGB8)
	image.fill(Color.WHITE)
	for n: int in walked.size():
		var p: Vector3 = walked[n]
		var x: int = n % row_w + 1
		var y0: int = (n / row_w) * row_h + 12
		for py: int in high:
			var y: float = top - (py + 0.5) / _section_px
			image.set_pixel(x, y0 + py, ROCK if field.value_at(Vector3(p.x, y, p.z)) >= 0.0 else AIR)
		var floor_y: float = field.floor_under(p + Vector3.UP * 1.0, 3.0)
		if is_nan(floor_y):
			floor_y = p.y
		var across: Vector3 = Vector3(-tangents[n].z, 0, tangents[n].x)
		for py: int in strip:
			var off: float = (py + 0.5) / _section_px - STRIP
			var q: Vector3 = p + across * off
			q.y = floor_y + HEAD
			var c: Color = ROCK if field.value_at(q) >= 0.0 else AIR
			if py == strip / 2:
				c = c.lerp(FIGURE_COLOR, 0.5)
			image.set_pixel(x, y0 + high + gap / 2 + py, c)
		var metre: float = n * step
		# Ruler, and a figure standing on the floor.
		if fmod(metre, 10.0) < step * 0.5:
			image.fill_rect(Rect2i(x, y0 - 4, 1, 4), LABEL)
		if fmod(metre, 50.0) < step * 0.5:
			_label(image, Vector2i(x + 2, y0 - 11), "%dm" % roundi(metre), false)
		if fmod(metre + FIGURE * 0.5, FIGURE) < step * 0.5:
			var foot: int = y0 + roundi((top - floor_y) * _section_px)
			image.fill_rect(Rect2i(x - 1, foot - roundi(1.8 * _section_px), 3, roundi(1.8 * _section_px)), FIGURE_COLOR)
	return image


## Slices side by side at half size, three to a row, in order from the lowest.
static func _tile(slices: Array[Image]) -> Image:
	var w: int = slices[0].get_width() / 2
	var h: int = slices[0].get_height() / 2
	var across: int = mini(3, slices.size())
	var rows: int = ceili(float(slices.size()) / across)
	var image := Image.create_empty(across * (w + 6), rows * (h + 6), false, Image.FORMAT_RGB8)
	image.fill(Color.WHITE)
	for n: int in slices.size():
		var small: Image = slices[n].duplicate()
		small.resize(w, h, Image.INTERPOLATE_BILINEAR)
		image.blit_rect(small, Rect2i(0, 0, w, h), Vector2i((n % across) * (w + 6), (n / across) * (h + 6)))
	return image


## Darkens the image along every 10 m of x and z, more every 50 m.
static func _grid(image: Image, field: CaveField, height: int) -> void:
	var scale: float = _px / field.cell
	for axis: int in 2:
		var start: float = field.origin.x if axis == 0 else field.origin.z
		var extent: int = image.get_width() if axis == 0 else height
		var other: int = height if axis == 0 else image.get_width()
		for metre: int in range(ceili(start / 10.0) * 10, floori(start + extent / scale) + 1, 10):
			var at: int = roundi((metre - start) * scale)
			if at < 0 or at >= extent:
				continue
			var amount: float = 0.35 if metre % 50 == 0 else 0.15
			for s: int in other:
				var p := Vector2i(at, s) if axis == 0 else Vector2i(s, at)
				image.set_pixelv(p, image.get_pixelv(p).darkened(amount))


static func _to_plan(field: CaveField, p: Vector3) -> Vector2i:
	return Vector2i(roundi((p.x - field.origin.x) / field.cell * _px), roundi((p.z - field.origin.z) / field.cell * _px))


static func _ramp(y: float, lowest: float, highest: float) -> Color:
	var t: float = clampf((y - lowest) / maxf(highest - lowest, 0.01), 0.0, 1.0) * (RAMP.size() - 1)
	var n: int = mini(floori(t), RAMP.size() - 2)
	return RAMP[n].lerp(RAMP[n + 1], t - n)


static func _line(image: Image, a: Vector2i, b: Vector2i, color: Color) -> void:
	var steps: int = maxi(absi(b.x - a.x), absi(b.y - a.y))
	for s: int in steps + 1:
		var p: Vector2i = Vector2i(Vector2(a).lerp(Vector2(b), float(s) / maxf(steps, 1)).round())
		_put(image, p, color)


static func _ring(image: Image, center: Vector2i, radius: int, color: Color) -> void:
	for s: int in 64:
		var angle: float = TAU * s / 64.0
		for r: int in [radius, radius + 1]:
			_put(image, center + Vector2i(roundi(cos(angle) * r), roundi(sin(angle) * r)), color)


## Text in the 3 x 5 font, scale pixels to a font pixel, on a white box when boxed.
static func _label(image: Image, at: Vector2i, text: String, boxed: bool, scale: int = 2) -> void:
	if boxed:
		image.fill_rect(Rect2i(at - Vector2i(2, 2), Vector2i(text.length() * 4 * scale + 3, 5 * scale + 4)), LABEL_BACK)
	for n: int in text.length():
		var glyph: Array = GLYPHS.get(text[n], GLYPHS[" "])
		for row: int in 5:
			for col: int in 3:
				if (glyph[row] as String)[col] == "#":
					for sy: int in scale:
						for sx: int in scale:
							_put(image, at + Vector2i((n * 4 + col) * scale + sx, row * scale + sy), LABEL)


static func _put(image: Image, p: Vector2i, color: Color) -> void:
	if p.x >= 0 and p.y >= 0 and p.x < image.get_width() and p.y < image.get_height():
		image.set_pixelv(p, color)


static func _height_name(y: float) -> String:
	return "%d" % roundi(y)


static func _length(points: PackedVector3Array) -> float:
	var total: float = 0.0
	for n: int in points.size() - 1:
		total += points[n].distance_to(points[n + 1])
	return total


static func _save(image: Image, folder: String, file: String) -> String:
	var path: String = "%s/%s.png" % [folder, file]
	image.save_png(path)
	return path


static func _lap(seconds: Dictionary, label: String, since: int) -> int:
	var now: int = Time.get_ticks_usec()
	seconds[label] = (now - since) / 1_000_000.0
	return now


static func _total(seconds: Dictionary) -> float:
	var total: float = 0.0
	for value: float in seconds.values():
		total += value
	return total
