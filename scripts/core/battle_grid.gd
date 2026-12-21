class_name BattleGrid
extends RefCounted
## Square grid where every tile has a height. VOID tiles don't exist (holes / sky).

const VOID := -1
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var width := 0
var depth := 0
var heights := PackedInt32Array()
var features: Dictionary = {}   # Vector2i -> special tile id (data/terrain.json)


func feature_at(p: Vector2i) -> String:
	return String(features.get(p, ""))


static func from_rows(rows: Array) -> BattleGrid:
	var g := BattleGrid.new()
	g.depth = rows.size()
	for r in rows:
		g.width = maxi(g.width, String(r).length())
	g.heights.resize(g.width * g.depth)
	g.heights.fill(VOID)
	for y in g.depth:
		var row := String(rows[y])
		for x in row.length():
			var c := row[x]
			if c.is_valid_int():
				g.heights[y * g.width + x] = c.to_int()
	return g


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < depth


func height_at(p: Vector2i) -> int:
	if not in_bounds(p):
		return VOID
	return heights[p.y * width + p.x]


func is_tile(p: Vector2i) -> bool:
	return height_at(p) != VOID


func all_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in depth:
		for x in width:
			var p := Vector2i(x, y)
			if is_tile(p):
				out.append(p)
	return out


static func manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


## Cardinal direction from a toward b (dominant axis). Zero if a == b.
static func dir_toward(a: Vector2i, b: Vector2i) -> Vector2i:
	var d := b - a
	if d == Vector2i.ZERO:
		return Vector2i.ZERO
	if absi(d.x) >= absi(d.y):
		return Vector2i(signi(d.x), 0)
	return Vector2i(0, signi(d.y))
