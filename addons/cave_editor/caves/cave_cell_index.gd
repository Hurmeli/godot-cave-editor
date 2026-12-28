@tool
class_name CaveCellIndex
extends CellIndex
## The cells a CaveRock is baked into by CaveCellBaker,
## streamed by a CaveStreamer under the CaveRock: one cell per cube of rock (its mesh,
## collision, dark skin and stones), one per column of cubes (its navmesh) and one for the
## flat ground round the cave. Saved as world/generated/caves/<cave>_cells/index.tres.

## What each cube's and column's bake was made from (CaveCellBaker.cube_key): a cell whose
## key is the same at the next bake is not baked again. Keyed by the cell's file name.
@export var keys: Dictionary[String, int] = {}
## The cubes that had no surface (all rock or all air), so no cell.
@export var empty: PackedStringArray = []
## The wall check's rays (CaveWallCheck.find_thin_candidates) of cubes with no cell (air
## over the grass beside a thin roof), by file name.
@export var empty_candidates: Dictionary[String, Array] = {}
## Each column's navmesh polygons, for the stats when it is kept.
@export var nav_polygons: Dictionary[String, int] = {}
## The bake's numbers (CaveCellBaker.bake), as CaveBaker.bake gives them for a whole cave,
## plus per-cell times.
@export var stats: Dictionary = {}
