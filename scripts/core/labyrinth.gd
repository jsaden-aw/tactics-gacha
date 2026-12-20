class_name Labyrinth
extends RefCounted
## First-person grid dungeon floor (Etrian Odyssey style). Pure logic, no nodes.
## Facing: 0 = north (-y), 1 = east (+x), 2 = south (+y), 3 = west (-x).

const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const STAIRS := ["S", "<", ">"]

var floor_id := ""
var data: Dictionary
var rows: Array = []
var width := 0
var height := 0
var pos := Vector2i.ZERO
var facing := 2
var danger := 0
var ward := 0                 # steps left with no random encounters (Ward Incense)
var foes: Array = []          # [{index, id, level, pos, path, target_i, dir, chase, alive}]
var rng := RandomNumberGenerator.new()


static func floors() -> Dictionary:
	return DataDB.load_json("labyrinth.json").get("floors", {})


static func floor_order() -> Array:
	return DataDB.load_json("labyrinth.json").get("order", [])


static func rewards_cfg() -> Dictionary:
	return DataDB.load_json("labyrinth.json").get("rewards", {})


static func create(p_floor_id: String, p_seed: int = 0) -> Labyrinth:
	var l := Labyrinth.new()
	l.floor_id = p_floor_id
	l.data = floors()[p_floor_id]
	l.rows = l.data["map"]
	l.height = l.rows.size()
	for r in l.rows:
		l.width = maxi(l.width, String(r).length())
	if p_seed != 0:
		l.rng.seed = p_seed
	else:
		l.rng.randomize()
	var start := l.find_tile("S")
	if start.x < 0:
		start = l.find_tile("<")
	l.pos = start
	l.facing = l.first_open_facing(start)
	var i := 0
	for f in l.data.get("foes", []):
		var path: Array[Vector2i] = []
		for w in f.get("path", []):
			path.append(Vector2i(int(w[0]), int(w[1])))
		l.foes.append({"index": i, "id": f.id, "level": int(f.get("level", 1)), "pos": path[0], "path": path,
			"target_i": 1 if path.size() > 1 else 0, "dir": 1, "chase": int(f.get("chase", 3)), "alive": true})
		i += 1
	return l


func tile(p: Vector2i) -> String:
	if p.x < 0 or p.y < 0 or p.y >= height or p.x >= String(rows[p.y]).length():
		return "#"
	return String(rows[p.y])[p.x]


func is_open(p: Vector2i) -> bool:
	return tile(p) != "#"


func find_tile(c: String) -> Vector2i:
	for y in height:
		var x := String(rows[y]).find(c)
		if x >= 0:
			return Vector2i(x, y)
	return Vector2i(-1, -1)


func first_open_facing(p: Vector2i) -> int:
	for f in [2, 1, 0, 3]:
		if is_open(p + DIRS[f]):
			return f
	return 2


func turn(delta: int) -> void:
	facing = (facing + delta + 4) % 4


func ahead(steps: int = 1) -> Vector2i:
	return pos + DIRS[facing] * steps


func foe_at(p: Vector2i) -> Dictionary:
	for f in foes:
		if f.alive and f.pos == p:
			return f
	return {}


## Move forward (dir = 1) or backward (dir = -1). Returns what happened:
## {moved, bump, foe (index or -1), encounter, tile}
func step(dir: int = 1) -> Dictionary:
	var res := {"moved": false, "bump": false, "foe": -1, "encounter": false, "tile": tile(pos)}
	var target: Vector2i = pos + DIRS[facing] * dir
	if not is_open(target):
		res.bump = true
		return res
	var hit := foe_at(target)
	if not hit.is_empty():
		res.foe = hit.index
		return res
	pos = target
	res.moved = true
	res.tile = tile(pos)
	_move_foes()
	var caught := foe_at(pos)
	if not caught.is_empty():
		res.foe = caught.index
		return res
	if ward > 0:
		ward -= 1
	elif not STAIRS.has(res.tile):
		var d: Array = data.get("danger", [5, 12])
		danger += rng.randi_range(int(d[0]), int(d[1]))
		if danger >= 100:
			danger = 0
			res.encounter = true
	return res


## 0 = safe (blue), 1 = getting close (yellow), 2 = imminent (red)
func danger_level() -> int:
	if danger >= 75:
		return 2
	if danger >= 40:
		return 1
	return 0


## The enemy group for FOE i: the FOE itself first, then its escort (labyrinth.json foes[].escort).
func foe_enemies(i: int) -> Array:
	var f: Dictionary = foes[i]
	var out := [{"id": f.id, "level": int(f.level)}]
	var defs: Array = data.get("foes", [])
	if i < defs.size():
		for e in defs[i].get("escort", []):
			out.append({"id": e.id, "level": int(e.level)})
	return out


func roll_encounter() -> Array:
	var groups: Array = data.get("encounters", [])
	var total := 0
	for g in groups:
		total += int(g.get("weight", 1))
	var r := rng.randi_range(1, maxi(total, 1))
	for g in groups:
		r -= int(g.get("weight", 1))
		if r <= 0:
			return g.enemies
	return groups[0].enemies if not groups.is_empty() else []


# ---------------------------------------------------------------- FOEs

func can_see(from: Vector2i, to: Vector2i, max_dist: int) -> bool:
	if from.x != to.x and from.y != to.y:
		return false
	var dist := absi(from.x - to.x) + absi(from.y - to.y)
	if dist > max_dist or dist == 0:
		return dist == 0
	var d := Vector2i(signi(to.x - from.x), signi(to.y - from.y))
	var p := from + d
	while p != to:
		if not is_open(p):
			return false
		p += d
	return true


func _next_step_toward(from: Vector2i, to: Vector2i) -> Vector2i:
	# BFS on open tiles; returns the first step of a shortest path (or from if none)
	var prev := {from: from}
	var q: Array[Vector2i] = [from]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		if c == to:
			break
		for d in DIRS:
			var n: Vector2i = c + d
			if is_open(n) and not prev.has(n) and (n == to or foe_at(n).is_empty()):
				prev[n] = c
				q.append(n)
	if not prev.has(to):
		return from
	var cur := to
	while prev[cur] != from:
		cur = prev[cur]
	return cur


func _move_foes() -> void:
	for f in foes:
		if not f.alive:
			continue
		var nxt: Vector2i = f.pos
		if can_see(f.pos, pos, int(f.chase)):
			f["chasing"] = true
			nxt = _next_step_toward(f.pos, pos)
		else:
			f["chasing"] = false
			var path: Array = f.path
			if path.size() > 1:
				var goal: Vector2i = path[f.target_i]
				if f.pos == goal:
					var ni: int = f.target_i + f.dir
					if ni < 0 or ni >= path.size():
						f.dir = -f.dir
						ni = f.target_i + f.dir
					f.target_i = ni
					goal = path[f.target_i]
				nxt = _next_step_toward(f.pos, goal)
		if nxt != f.pos and (nxt == pos or foe_at(nxt).is_empty()):
			f.pos = nxt


# ---------------------------------------------------------------- persistence

func foe_state() -> Array:
	var out := []
	for f in foes:
		out.append({"pos": [f.pos.x, f.pos.y], "target_i": f.target_i, "dir": f.dir, "alive": f.alive})
	return out


func load_foe_state(st: Array) -> void:
	for i in mini(st.size(), foes.size()):
		var s: Dictionary = st[i]
		foes[i].pos = Vector2i(int(s.pos[0]), int(s.pos[1]))
		foes[i].target_i = int(s.get("target_i", 0))
		foes[i].dir = int(s.get("dir", 1))
		foes[i].alive = bool(s.get("alive", true))


static func key(p: Vector2i) -> String:
	return "%d,%d" % [p.x, p.y]
