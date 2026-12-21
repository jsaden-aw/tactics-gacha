extends TestCase
## Validates the hand-edited JSON so typos are caught by the test run.

const STATUSES := ["burn", "slow", "root", "haste", "weaken", "taunt", "shield"]
const TARGETS := ["enemy", "ally", "unit", "empty", "self", "tile"]
const EFFECTS := ["damage", "heal", "shield", "status", "push", "pull", "teleport_behind", "teleport"]


func test_units_reference_valid_skills_and_elements() -> void:
	var wheel: Dictionary = DataDB.config().elements
	for group in [DataDB.characters(), DataDB.enemies()]:
		for id in group:
			var d: Dictionary = group[id]
			assert_true(wheel.has(d.element), "%s element %s" % [id, d.element])
			assert_false(d.skills.is_empty(), "%s has skills" % id)
			for sk in d.skills:
				assert_true(DataDB.skills().has(sk), "%s skill %s exists" % [id, sk])
			for k in ["hp", "ap", "mp", "power", "defense", "initiative", "jump"]:
				assert_true(d.stats.has(k), "%s stat %s" % [id, k])


func test_skills_are_well_formed() -> void:
	for id in DataDB.skills():
		if id.begins_with("t_"):
			continue
		var s: Dictionary = DataDB.skills()[id]
		assert_true(TARGETS.has(s.get("target", "enemy")), "%s target" % id)
		assert_true(s.range.size() == 2 and s.range[0] <= s.range[1], "%s range" % id)
		assert_true(int(s.ap) > 0, "%s ap" % id)
		for e in s.effects:
			assert_true(EFFECTS.has(e.type), "%s effect %s" % [id, e.type])
			if e.type in ["damage", "heal"]:
				assert_true(e.min <= e.max, "%s min<=max" % id)
			if e.type == "status":
				assert_true(STATUSES.has(e.status), "%s status %s" % [id, e.status])


func test_banners_pools_exist() -> void:
	for bid in DataDB.banners():
		var b: Dictionary = DataDB.banners()[bid]
		for r in ["3", "4", "5"]:
			assert_false(b.pool[r].is_empty(), "%s pool %s" % [bid, r])
			for id in b.pool[r]:
				assert_true(DataDB.characters().has(id), "%s: %s exists" % [bid, id])
				assert_eq(int(DataDB.characters()[id].rarity), int(r), "%s rarity of %s" % [bid, id])
	for cls in DataDB.load_json("classes.json").classes:
		var lv := []
		for un in Classes.unlocks(cls):
			assert_false(DataDB.skill(String(un.skill)).is_empty(), "%s class skill %s exists" % [cls, un.skill])
			lv.append(int(un.level))
		assert_eq(lv, [5, 10, 15, 20], "%s learns skills at 5/10/15/20" % cls)
	for id in DataDB.characters():
		assert_false(Classes.info(String(DataDB.characters()[id]["class"])).is_empty(), "%s has a known class" % id)


func test_stages_valid() -> void:
	for sid in DataDB.stage_order():
		assert_true(DataDB.stages().has(sid), "stage %s" % sid)
	for sid in DataDB.stages():
		var st: Dictionary = DataDB.stages()[sid]
		var g := BattleGrid.from_rows(st.map)
		var used := {}
		for sp in st.player_spawns:
			var p := Vector2i(sp[0], sp[1])
			assert_true(g.is_tile(p), "%s spawn %s on tile" % [sid, p])
			assert_false(used.has(p), "%s duplicate spawn" % sid)
			used[p] = true
		assert_true(st.player_spawns.size() >= int(DataDB.config().economy.party_size), "%s enough spawns" % sid)
		for e in st.enemies:
			var p := Vector2i(e.pos[0], e.pos[1])
			assert_true(DataDB.enemies().has(e.id), "%s enemy %s" % [sid, e.id])
			assert_true(g.is_tile(p), "%s enemy at %s on tile" % [sid, p])
			assert_false(used.has(p), "%s overlapping unit at %s" % [sid, p])
			used[p] = true


func test_drops_reference_items() -> void:
	var items: Dictionary = DataDB.load_json("items.json").items
	for id in DataDB.enemies():
		for d in DataDB.enemies()[id].get("drops", []):
			assert_true(items.has(d.item), "%s drop %s exists" % [id, d.item])
	for fid in Labyrinth.floors():
		var chests: Dictionary = Labyrinth.floors()[fid].get("chests", {})
		for k in chests:
			if chests[k].has("item"):
				assert_true(items.has(chests[k].item), "%s chest item %s" % [fid, chests[k].item])
