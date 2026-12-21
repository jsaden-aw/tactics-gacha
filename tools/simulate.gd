extends SceneTree
## Headless balance simulations.
##   godot --headless --path . -s res://tools/simulate.gd -- [--fights=40] [--pulls=100000] [--stage=ferry_ruins]
## For every Boss Gate and a few teams/levels (talents auto-spent), plays AI-vs-AI fights and prints win rate, rounds and
## survivors. Then simulates kindles and prints measured vs. advertised odds.

const TEAMS := {
	"starters": ["tamsin_reed", "odo_brine", "pell_harrow"],
	"starters+4star": ["brakka_stoneheart", "tamsin_reed", "odo_brine", "pell_harrow"],
	"balanced 4star": ["brakka_stoneheart", "corvin_ashby", "mira_flint", "odo_brine"],
	"lucky 5star": ["kaelo_thorne", "seren_vale", "brakka_stoneheart", "corvin_ashby"],
}


func _init() -> void:
	var fights := 40
	var pulls := 100000
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fights="):
			fights = a.split("=")[1].to_int()
		elif a.begins_with("--stage="):
			only = a.split("=")[1]
		elif a.begins_with("--pulls="):
			pulls = a.split("=")[1].to_int()
	print("== Fight simulations (%d fights each, AI controls both sides) ==" % fights)
	print("%-16s %-16s %5s %8s %7s %9s" % ["stage", "team", "lvl", "win%", "rounds", "survivors"])
	for sid in DataDB.stage_order():
		if only != "" and sid != only:
			continue
		var rec := int(DataDB.stages()[sid].recommended_level)
		for team_name in TEAMS:
			for lvl in [rec, rec + 2]:
				var r := _run(sid, TEAMS[team_name], lvl, fights)
				print("%-16s %-16s %5d %7.0f%% %7.1f %9.1f" % [sid, team_name, lvl, r.win * 100.0, r.rounds, r.alive])
	_gacha(pulls)
	quit()


func _run(sid: String, ids: Array, lvl: int, n: int) -> Dictionary:
	var wins := 0
	var rounds := 0.0
	var alive := 0.0
	for i in n:
		var party := ids.map(func(id): return {"id": id, "level": lvl, "echo": 0, "talents": Talents.auto_fill(DataDB.unit_def(id).class, lvl)})
		var b := Battle.from_stage(sid, party, 1000 + i)
		var r := BattleAI.auto_battle(b, int(DataDB.combat_cfg().get("max_rounds", 40)))
		if r.winner == BattleUnit.Team.PLAYER:
			wins += 1
			alive += r.player_alive
		rounds += r.rounds
	return {"win": float(wins) / n, "rounds": rounds / n, "alive": alive / maxi(wins, 1)}


func _gacha(n: int) -> void:
	var rules := DataDB.gacha_rules()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var state := Gacha.new_state()
	var c := {3: 0, 4: 0, 5: 0}
	var gaps: Array[int] = []
	var since := 0
	var featured_wins := 0
	for i in n:
		var r := Gacha.roll("radiant_dawn", state, rng)
		c[r.rarity] += 1
		since += 1
		if r.rarity == 5:
			gaps.append(since)
			since = 0
			if r.featured:
				featured_wins += 1
	gaps.sort()
	var avg := 0.0
	for g in gaps:
		avg += g
	avg /= maxi(gaps.size(), 1)
	print("\n== Kindle simulation (%d kindles, featured banner) ==" % n)
	print("5-star: measured %.2f%%  | advertised base %.2f%%, with pity %.2f%%" % [
		100.0 * c[5] / n, 100.0 * float(rules.base5), 100.0 * Gacha.consolidated_rate5()])
	print("4-star: measured %.2f%%  | base %.2f%% + guarantee every %d" % [100.0 * c[4] / n, 100.0 * float(rules.base4), int(rules.guarantee4)])
	print("Kindles per 5-star: avg %.1f, median %d, worst %d" % [avg, gaps[gaps.size() / 2], gaps[-1]])
	print("Featured 5-star share: %.1f%% of 5-stars" % (100.0 * featured_wins / maxi(gaps.size(), 1)))
	var glints := int(DataDB.config().economy.starting_glints)
	print("Starting Glints buy %d kindles." % (glints / int(DataDB.banners()["standard"].cost)))
