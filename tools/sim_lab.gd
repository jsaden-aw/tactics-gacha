extends SceneTree
## Labyrinth balance simulation (AI plays both sides).
##   godot --headless --path . -s res://tools/sim_lab.gd -- [--dives=30] [--floor=b1] [--team=4star]
## Prints: win% of a single fight at full HP, average % of team HP lost in a won fight, rounds,
## fights per trip (start full, fight until a wipe or the team drops under 50% HP, max 25), and
## the win rate vs. the floor's FOE group at full HP. "gear" equips the best common Market weapon+armor (towns reached so far). Lanterns spend their level's
## talent points automatically.

const TEAMS := {
	"starters": ["tamsin_reed", "odo_brine", "pell_harrow"],
	"starters+4star": ["brakka_stoneheart", "tamsin_reed", "odo_brine", "pell_harrow"],
	"4star team": ["brakka_stoneheart", "corvin_ashby", "mira_flint", "odo_brine"],
}
## Team levels tried per floor: relative to the floor's highest encounter level.
const LEVEL_OFFSETS := [-1, 2, 5]


func _init() -> void:
	var dives := 30
	var only := ""
	var team_only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dives="):
			dives = a.split("=")[1].to_int()
		elif a.begins_with("--team="):
			team_only = a.split("=")[1]
		elif a.begins_with("--floor="):
			only = a.split("=")[1]
	print("%-5s %-15s %4s %5s %6s %8s %7s %11s %6s" % ["floor", "team", "lvl", "gear", "win%", "HP lost", "rounds", "fights/trip", "FOE%"])
	for fid in Labyrinth.floor_order():
		if only != "" and fid != only:
			continue
		for tn in TEAMS:
			if team_only != "" and not tn.begins_with(team_only):
				continue
			var top := 1
			for g in Labyrinth.floors()[fid].encounters:
				for e in g.enemies:
					top = maxi(top, int(e.level))
			for off in LEVEL_OFFSETS:
				var lvl := maxi(1, top + off)
				for geared in [false, true]:
					var r := _trips(fid, TEAMS[tn], lvl, geared, dives)
					print("%-5s %-15s %4d %5s %5.0f%% %7.0f%% %7.1f %11.1f %5.0f%%" % [fid, tn, lvl, "yes" if geared else "-", r.win * 100, r.lost * 100, r.rounds, r.fights, r.foe * 100])
	print("\nXP per level: " + ", ".join(range(1, 16).map(func(l): return "%d:%d" % [l, PlayerProfile.xp_to_next(l)])))
	quit()


## Spends all talent points (level points, no copies) tree by tree, tier by tier.
static func auto_talents(cls: String, lvl: int) -> Dictionary:
	var t := {}
	var left := Talents.points_total(lvl)
	for b in 3:
		for tal in Talents.tree(cls).talents:
			if int(tal.branch) != b:
				continue
			while left > 0 and Talents.can_learn(cls, lvl, t, tal.id) == "":
				t[tal.id] = int(t.get(tal.id, 0)) + 1
				left -= 1
	return t


var _towns: Array = []   # towns reached when diving the floor being simulated (for Market gear)


func _party(ids: Array, lvl: int, geared: bool) -> Array:
	var out := []
	for id in ids:
		var cls: String = DataDB.unit_def(id).class
		var g := {}
		if geared:
			for item in Gear.shop_list(_towns):
				var d := Gear.item(item)
				if Gear.can_wear(cls, item) and d.slot != "charm" and (not g.has(d.slot) or int(d.price) > int(Gear.item(g[d.slot]).price)):
					g[d.slot] = item
		out.append({"id": id, "level": lvl, "echo": 0, "gear": g, "talents": auto_talents(cls, lvl)})
	return out


func _trips(fid: String, ids: Array, lvl: int, geared: bool, n: int) -> Dictionary:
	_towns = Towns.order().slice(0, Towns.order().find(Towns.of_floor(fid)) + 1)
	var lab := Labyrinth.create(fid)
	var floor: Dictionary = Labyrinth.floors()[fid]
	var mh := int(floor.arena.get("max_height", 2))
	# 1) single fights at full HP
	var wins := 0
	var lost_pct := 0.0
	var rounds := 0.0
	for i in n:
		lab.rng.seed = 100 + i
		var party := _party(ids, lvl, geared)
		var b := Battle.from_encounter(ArenaGen.generate(100 + i, mh), party, lab.roll_encounter(), 100 + i)
		var r := BattleAI.auto_battle(b, 40)
		rounds += r.rounds
		if r.winner == BattleUnit.Team.PLAYER:
			wins += 1
			var mx := 0
			var cur := 0
			for u in b.units:
				if u.team == BattleUnit.Team.PLAYER:
					mx += u.max_hp
					cur += maxi(0, u.hp)
			lost_pct += 1.0 - float(cur) / mx
	# 2) trips: keep fighting until a wipe or the team is under 50% HP (go home), max 25
	var fights := 0
	var seed := 5000
	for t in maxi(1, n / 3):
		var party := _party(ids, lvl, geared)
		var max_total := 0
		for m in party:
			m["hp"] = BattleUnit.from_def(m.id, lvl, 0, 0, m.talents, m.gear).max_hp
			max_total += int(m.hp)
		for _f in 25:
			seed += 1
			lab.rng.seed = seed
			var b := Battle.from_encounter(ArenaGen.generate(seed, mh), party, lab.roll_encounter(), seed)
			var r := BattleAI.auto_battle(b, 40)
			fights += 1
			if r.winner != BattleUnit.Team.PLAYER:
				break
			var total := 0
			for m in party:
				for bu in b.units:
					if bu.team == BattleUnit.Team.PLAYER and bu.def_id == m.id:
						m.hp = maxi(0, bu.hp)
				total += int(m.hp)
			if total < max_total * 0.5:
				break
	# 3) FOE group at full HP
	var foe_wins := 0
	var foe_n := maxi(6, n / 2)
	if not floor.get("foes", []).is_empty():
		for i in foe_n:
			var b := Battle.from_encounter(ArenaGen.generate(9000 + i, mh), _party(ids, lvl, geared), lab.foe_enemies(0), 9000 + i)
			if BattleAI.auto_battle(b, 40).winner == BattleUnit.Team.PLAYER:
				foe_wins += 1
	return {"win": float(wins) / n, "lost": lost_pct / maxi(wins, 1), "rounds": rounds / n,
		"fights": float(fights) / maxi(1, n / 3), "foe": float(foe_wins) / foe_n}
