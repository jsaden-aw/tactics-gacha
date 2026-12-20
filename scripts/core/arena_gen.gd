class_name ArenaGen
extends RefCounted
## Generates small random height-map arenas for labyrinth encounters.
## Returns {"rows": [...], "player_spawns": [[x,y]...], "enemy_spawns": [[x,y]...]}

const W := 9
const D := 8


static func generate(seed: int, max_height: int = 2) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var h := []
	for y in D:
		var row := []
		for x in W:
			row.append(rng.randi_range(0, max_height))
		h.append(row)
	# smooth so neighbours differ by at most 1 (keeps arenas walkable)
	for _pass in 1:
		for y in D:
			for x in W:
				var s := 0.0
				var n := 0
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var yy: int = y + dy
						var xx: int = x + dx
						if yy >= 0 and yy < D and xx >= 0 and xx < W:
							s += h[yy][xx]
							n += 1
				h[y][x] = int(round(s / n))
	# a few pillars / rubble for cover, away from spawn rows
	for _i in rng.randi_range(2, 4):
		var px := rng.randi_range(1, W - 2)
		var py := rng.randi_range(2, D - 3)
		h[py][px] = mini(9, h[py][px] + 2)
	var rows := []
	for y in D:
		var s := ""
		for x in W:
			s += str(h[y][x])
		rows.append(s)
	var player := [[2, D - 1], [4, D - 1], [6, D - 1], [3, D - 2], [5, D - 2], [1, D - 2], [7, D - 2], [0, D - 1]]
	var enemy := [[4, 0], [2, 0], [6, 0], [3, 1], [5, 1], [1, 1], [7, 1], [0, 0]]
	return {"rows": rows, "player_spawns": player, "enemy_spawns": enemy}
