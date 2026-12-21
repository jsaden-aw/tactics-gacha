class_name PlayerProfile
extends RefCounted
## Save data: currency, roster, team, pity, history, campaign progress.

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 1

var glints := 0
var gold := 0                   # earned from fights / selling; buys shop items and talent resets
var consumables: Dictionary = {} # shop item id -> count
var gear: Dictionary = {}        # unequipped gear: item id -> count (data/gear.json)
var shards := 0
var fragments: Dictionary = {} # id -> copies collected toward unlocking (Epics need 5, Legendaries 10)
var owned: Dictionary = {}      # id -> {"level", "xp", "echo", "talents": {id: rank}, "gear": {slot: item}}
var team: Array = []            # ids, deploy order
var pity: Dictionary = {}       # banner type -> Gacha state
var history: Array = []         # newest last: {"id", "rarity", "banner", "n"}
var cleared: Dictionary = {}    # stage id -> best stars
var account_level := 1
var account_xp := 0
var last_daily_win := ""        # "YYYY-MM-DD"
var materials: Dictionary = {}  # item id -> count
var hp: Dictionary = {}         # id -> current HP (missing = full). Persists until the Inn.
var expedition: Dictionary = {} # active labyrinth dive (empty = in town)
var lab_maps: Dictionary = {}   # floor id -> ["x,y", ...] explored tiles (kept forever)
var lab_chests: Dictionary = {} # floor id -> ["x,y", ...] opened chests (kept forever)
var foes_beaten: Array = []     # "floor:index" of FOEs beaten at least once (first-kill bonus claimed)
var deepest := 0                # index into labyrinth order of the deepest floor reached
var towns: Array = []           # unlocked towns (data/towns.json), in the order reached
var town := ""                  # the town you're currently in


static func new_game() -> PlayerProfile:
	var p := PlayerProfile.new()
	var eco: Dictionary = DataDB.config().economy
	p.glints = int(eco.starting_glints)
	p.gold = int(eco.get("starting_gold", 0))
	p.towns = [Towns.first()]
	p.town = Towns.first()
	for id in p._town_rares(Towns.first()):
		p.owned[id] = {"level": 1, "xp": 0, "echo": 0}
		if p.team.size() < int(eco.party_size):
			p.team.append(id)
	return p


## The Rare (3-star) Lanterns of a town: owned for free once you reach it.
func _town_rares(tid: String) -> Array:
	return Towns.roster(tid).filter(func(id): return int(DataDB.unit_def(id).get("rarity", 3)) <= 3)


## Copies needed to unlock a Lantern of this rarity (economy.unlock_copies).
static func copies_to_unlock(rarity: int) -> int:
	return int(eco().get("unlock_copies", {}).get(str(rarity), 1))


static func eco() -> Dictionary:
	return DataDB.config().economy


# ---------------------------------------------------------------- roster

func party() -> Array:
	var out := []
	for id in team:
		if owned.has(id):
			out.append({"id": id, "level": int(owned[id].level), "echo": int(owned[id].echo),
				"talents": owned[id].get("talents", {}), "gear": owned[id].get("gear", {})})
	return out


func toggle_team(id: String) -> bool:
	if team.has(id):
		if team.size() > 1:
			team.erase(id)
		return false
	if not owned.has(id) or team.size() >= int(eco().party_size):
		return false
	team.append(id)
	return true


## Adds one copy of a Lantern from a kindle. Not owned yet: the copy counts toward unlocking it
## (copies_to_unlock; full = unlock right away). Owned: raises echo (+talent point), then shards.
func add_character(id: String, full: bool = false) -> Dictionary:
	var rarity := int(DataDB.unit_def(id).get("rarity", 3))
	if not owned.has(id):
		var need := copies_to_unlock(rarity)
		var have := int(fragments.get(id, 0)) + 1
		if not full and have < need:
			fragments[id] = have
			return {"new": false, "echo_up": false, "shards": 0, "progress": have, "need": need}
		fragments.erase(id)
		owned[id] = {"level": 1, "xp": 0, "echo": 0}
		if team.size() < int(eco().party_size):
			team.append(id)
		return {"new": true, "echo_up": false, "shards": 0}
	var max_echo := int(DataDB.config().growth.max_echo)
	if int(owned[id].echo) < max_echo:
		owned[id].echo = int(owned[id].echo) + 1
		return {"new": false, "echo_up": true, "shards": 0}
	var s := int(eco().shards_per_dupe.get(str(rarity), 5))
	shards += s
	return {"new": false, "echo_up": false, "shards": s}


func buy_with_shards(id: String) -> bool:
	var price := int(eco().shard_price_5star)
	if shards < price or not shard_exchange_pool().has(id):
		return false
	shards -= price
	add_character(id, true)
	return true


## 5-stars you can buy with shards: those on banners of towns you've reached.
func shard_exchange_pool() -> Array:
	var out := []
	for bid in unlocked_banners():
		for id in DataDB.banners()[bid].get("pool", {}).get("5", []):
			if not out.has(id):
				out.append(id)
	return out


# ---------------------------------------------------------------- towns

func is_banner_unlocked(banner_id: String) -> bool:
	var t := Towns.of_banner(banner_id)
	return t == "" or towns.has(t)


func unlocked_banners() -> Array:
	return DataDB.banners().keys().filter(func(b): return is_banner_unlocked(b))


## Returns true the first time the town is reached.
func unlock_town(tid: String) -> bool:
	if Towns.town(tid).is_empty():
		return false
	town = tid
	if towns.has(tid):
		return false
	towns.append(tid)
	for id in _town_rares(tid):
		if not owned.has(id):
			add_character(id, true)
	var floors: Array = Towns.town(tid).get("floors", [])
	if not floors.is_empty():
		reach_floor(floors[0])
	return true


## Shop item needed to start a dive on this floor ("" = free: the town's first floor).
func dive_item_needed(floor_id: String) -> String:
	var floors: Array = Towns.town(town).get("floors", [])
	if floors.is_empty() or floors[0] == floor_id:
		return ""
	for id in shop_items():
		if shop_items()[id].get("effect", {}).has("skip_floor"):
			return String(id)
	return ""


## Starts a dive from town, spending a Waystone for floors past the first. False if you have none.
func begin_dive_from_town(floor_id: String) -> bool:
	if not dive_floors().has(floor_id):
		return false
	var need := dive_item_needed(floor_id)
	if need != "":
		if int(consumables.get(need, 0)) <= 0:
			return false
		consumables[need] = int(consumables[need]) - 1
		if consumables[need] <= 0:
			consumables.erase(need)
	return true


## One-time Glints for beating a FOE the first time (labyrinth rewards foe_first_glints_per_level x level).
## Returns the Glints granted (0 if already claimed).
func claim_foe_first(floor_id: String, foe_index: int, level: int) -> int:
	var key := "%s:%d" % [floor_id, foe_index]
	if foes_beaten.has(key):
		return 0
	foes_beaten.append(key)
	var g := level * int(Labyrinth.rewards_cfg().get("foe_first_glints_per_level", 0))
	glints += g
	return g


## Floors you can start a dive on from the current town (reached ones only).
func dive_floors() -> Array:
	var order := Labyrinth.floor_order()
	return Towns.town(town).get("floors", []).filter(func(f): return order.find(f) <= deepest)


# ---------------------------------------------------------------- kindling

func pity_state(banner_id: String) -> Dictionary:
	var t: String = DataDB.banners()[banner_id].get("type", banner_id)
	if not pity.has(t):
		pity[t] = Gacha.new_state()
	return pity[t]


func kindle_cost(banner_id: String, count: int) -> int:
	return int(DataDB.banners()[banner_id].get("cost", 100)) * count


## Returns [] if not enough Glints. Each result: roll dict + add_character result.
func kindle(banner_id: String, count: int, rng: RandomNumberGenerator) -> Array:
	var cost := kindle_cost(banner_id, count)
	if glints < cost or not is_banner_unlocked(banner_id):
		return []
	glints -= cost
	var state := pity_state(banner_id)
	var out := []
	for _i in count:
		var r := Gacha.roll(banner_id, state, rng)
		r.merge(add_character(r.id))
		r["banner"] = banner_id
		history.append({"id": r.id, "rarity": r.rarity, "banner": banner_id, "n": r.kindle_number})
		out.append(r)
	if history.size() > 500:
		history = history.slice(history.size() - 500)
	return out


# ---------------------------------------------------------------- progression

static func xp_to_next(level: int) -> int:
	var g: Dictionary = DataDB.config().growth
	return int(g.xp_base) + int(g.xp_per_level) * level + int(g.get("xp_per_level_sq", 0)) * level * level


func give_xp(id: String, amount: int) -> int:
	var o: Dictionary = owned[id]
	var max_level := int(DataDB.config().growth.max_level)
	var gained := 0
	o.xp = int(o.xp) + amount
	while int(o.level) < max_level and int(o.xp) >= xp_to_next(int(o.level)):
		o.xp = int(o.xp) - xp_to_next(int(o.level))
		o.level = int(o.level) + 1
		gained += 1
	return gained


## Stars earned from a finished battle against the stage's objectives.
static func stars_for(stage_id: String, won: bool, rounds: int, kos: int) -> int:
	if not won:
		return 0
	var stars := 0
	for o in DataDB.stages()[stage_id].get("objectives", []):
		match String(o.type):
			"win":
				stars += 1
			"rounds_max":
				if rounds <= int(o.value):
					stars += 1
			"no_ko":
				if kos == 0:
					stars += 1
	return stars


func grant_battle_rewards(stage_id: String, won: bool, rounds: int, kos: int, deployed: Array, today: String) -> Dictionary:
	var st: Dictionary = DataDB.stages()[stage_id]
	var rw: Dictionary = st.get("rewards", {})
	var res := {"glints": 0, "xp": 0, "levels": {}, "stars": 0, "first_clear": false, "account_level_up": false}
	var xp := int(rw.get("xp", 50))
	if not won:
		xp = xp / 4
	var takers: Array = deployed.filter(func(id): return owned.has(id))
	res["xp_total"] = xp
	xp = xp / maxi(1, takers.size())   # the fight's XP is split between the Lanterns who fought
	for id in takers:
		var lv := give_xp(id, xp)
		if lv > 0:
			res.levels[id] = lv
	res.xp = xp
	if won:
		var stars := stars_for(stage_id, won, rounds, kos)
		res.stars = stars
		if not cleared.has(stage_id):
			res.first_clear = true
			res.glints += int(rw.get("first_clear_glints", 300))
			for g in rw.get("first_clear_gear", []):
				add_gear(String(g), 1)
			res["gear"] = rw.get("first_clear_gear", [])
		else:
			res.glints += int(rw.get("replay_glints", 40))
		cleared[stage_id] = maxi(int(cleared.get(stage_id, 0)), stars)
		if last_daily_win != today:
			last_daily_win = today
			res.glints += int(eco().daily_first_win)
			res["daily"] = true
		account_xp += int(eco().account_xp_per_clear)
		while account_xp >= int(eco().account_xp_to_level):
			account_xp -= int(eco().account_xp_to_level)
			account_level += 1
			res.glints += int(eco().account_level_up)
			res.account_level_up = true
	res["gold"] = int(round(xp * float(eco().get("story_gold_per_xp", 1.0))))
	gold += res.gold
	glints += res.glints
	return res


## Boss Gates open once you've reached their town, in order within the town.
func is_unlocked(stage_id: String) -> bool:
	var tid: String = DataDB.stages()[stage_id].get("town", Towns.first())
	if not towns.has(tid):
		return false
	var prev := ""
	for sid in DataDB.stage_order():
		if sid == stage_id:
			break
		if DataDB.stages()[sid].get("town", Towns.first()) == tid:
			prev = sid
	return prev == "" or cleared.has(prev)


# ---------------------------------------------------------------- labyrinth / HP / materials

func unit_of(id: String) -> BattleUnit:
	var o: Dictionary = owned[id]
	return BattleUnit.from_def(id, int(o.level), int(o.echo), BattleUnit.Team.PLAYER, o.get("talents", {}), o.get("gear", {}))


func max_hp_of(id: String) -> int:
	return unit_of(id).max_hp


func current_hp(id: String) -> int:
	return clampi(int(hp.get(id, max_hp_of(id))), 0, max_hp_of(id))


## Team with current HP, for labyrinth fights.
func party_with_hp() -> Array:
	var out := party()
	for m in out:
		m["hp"] = current_hp(m.id)
	return out


func alive_team_count() -> int:
	var n := 0
	for id in team:
		if owned.has(id) and current_hp(id) > 0:
			n += 1
	return n


## Gold to rest everyone: per Lantern who is hurt, level x inn.per_level, plus inn.revive_extra x level if fallen.
func inn_cost() -> int:
	var inn: Dictionary = eco().get("inn", {})
	var cost := 0
	for id in owned:
		var cur := current_hp(id)
		if cur >= max_hp_of(id):
			continue
		var lv := int(owned[id].level)
		cost += lv * int(inn.get("per_level", 0))
		if cur <= 0:
			cost += lv * int(inn.get("revive_extra", 0))
	return cost


## Restores everyone. Pays the Inn if you can; if you can't, the innkeeper lets it slide.
## Returns the Gold paid.
func inn_rest() -> int:
	var cost := mini(inn_cost(), gold)
	gold -= cost
	hp.clear()
	return cost


## Writes HP back from a finished battle (player units only).
func record_hp(units: Array) -> void:
	for u in units:
		if u.team == BattleUnit.Team.PLAYER and owned.has(u.def_id):
			hp[u.def_id] = maxi(0, u.hp)
			if hp[u.def_id] >= max_hp_of(u.def_id):
				hp.erase(u.def_id)


func heal_team_fraction(f: float) -> void:
	for id in team:
		if owned.has(id):
			var cur := current_hp(id)
			if cur > 0:
				hp[id] = mini(max_hp_of(id), cur + int(ceil(max_hp_of(id) * f)))


func add_material(item: String, count: int, to_haul: bool) -> void:
	if to_haul and not expedition.is_empty():
		var haul: Dictionary = expedition.get("haul", {})
		haul[item] = int(haul.get(item, 0)) + count
		expedition["haul"] = haul
	else:
		materials[item] = int(materials.get(item, 0)) + count


static func item_def(item: String) -> Dictionary:
	return DataDB.load_json("items.json").get("items", {}).get(item, {})


func sell(item: String, count: int) -> int:
	var have := int(materials.get(item, 0))
	count = mini(count, have)
	if count <= 0:
		return 0
	var g := int(item_def(item).get("price", 1)) * count
	materials[item] = have - count
	if materials[item] <= 0:
		materials.erase(item)
	gold += g
	return g


func sell_all() -> int:
	var total := 0
	for item in materials.keys():
		total += sell(item, int(materials[item]))
	return total


func start_dive(floor_id: String) -> void:
	expedition = {"floor": floor_id, "haul": {}, "haul_gear": {}, "springs": [], "foes": {}, "danger": 0}


## success: walked out (bag goes home). Otherwise the party wiped: the bag is lost and
## the rescuers take a cut of your Gold (economy.wipe_gold_loss).
## Returns {haul: {material: n}, gear: {item: n}, gold_lost: int}
func end_dive(success: bool) -> Dictionary:
	var haul: Dictionary = expedition.get("haul", {})
	var hg: Dictionary = expedition.get("haul_gear", {})
	var lost := 0
	if success:
		for item in haul:
			materials[item] = int(materials.get(item, 0)) + int(haul[item])
		for item in hg:
			add_gear(item, int(hg[item]))
	else:
		lost = int(floor(gold * float(eco().get("wipe_gold_loss", 0.0))))
		gold -= lost
	expedition = {}
	return {"haul": haul, "gear": hg, "gold_lost": lost}


func mark_explored(floor_id: String, p: Vector2i) -> void:
	var arr: Array = lab_maps.get(floor_id, [])
	var k := Labyrinth.key(p)
	if not arr.has(k):
		arr.append(k)
	lab_maps[floor_id] = arr


func reach_floor(floor_id: String) -> void:
	deepest = maxi(deepest, Labyrinth.floor_order().find(floor_id))


## Rewards for a won labyrinth fight. enemies: [{id, level}]. XP goes to Lanterns still standing.
## floor_id: rolls that floor's rare gear table (labyrinth.json rare_drops). Enemies' own
## gear_drops (FOE epics) are rolled per kill. Gear goes into the bag like materials.
func grant_encounter_rewards(enemies: Array, survivors: Array, rng: RandomNumberGenerator, floor_id: String = "") -> Dictionary:
	var cfg := Labyrinth.rewards_cfg()
	var xp := 0
	var res := {"xp": 0, "glints": 0, "gold": 0, "drops": {}, "gear": [], "levels": {}}
	for e in enemies:
		xp += int(e.get("level", 1)) * int(cfg.get("xp_per_enemy_level", 10))
		res.glints += int(cfg.get("glints_per_enemy", 4))
		res.gold += int(e.get("level", 1)) * int(cfg.get("gold_per_enemy_level", 6))
		for d in DataDB.unit_def(e.id).get("drops", []):
			if rng.randf() < float(d.get("chance", 0.5)):
				res.drops[d.item] = int(res.drops.get(d.item, 0)) + 1
		for d in DataDB.unit_def(e.id).get("gear_drops", []):
			if rng.randf() < float(d.get("chance", 0.0)):
				res.gear.append(String(d.item))
	var rare: Dictionary = Labyrinth.floors().get(floor_id, {}).get("rare_drops", {})
	if not rare.is_empty() and not rare.get("pool", []).is_empty() and rng.randf() < float(rare.get("chance", 0.0)):
		var pool: Array = rare.pool
		res.gear.append(String(pool[rng.randi_range(0, pool.size() - 1)]))
	var takers: Array = survivors.filter(func(id): return owned.has(id))
	res["xp_total"] = xp
	xp = xp / maxi(1, takers.size())   # split between the Lanterns still standing
	res.xp = xp
	for id in takers:
		var lv := give_xp(id, xp)
		if lv > 0:
			res.levels[id] = lv
	glints += res.glints
	gold += res.gold
	for item in res.drops:
		add_material(item, res.drops[item], true)
	for g in res.gear:
		if expedition.is_empty():
			add_gear(g, 1)
		else:
			var hg: Dictionary = expedition.get("haul_gear", {})
			hg[g] = int(hg.get(g, 0)) + 1
			expedition["haul_gear"] = hg
	return res


# ---------------------------------------------------------------- shop & consumables

static func shop_items() -> Dictionary:
	return DataDB.load_json("items.json").get("shop", {})


func buy(item: String, count: int = 1) -> bool:
	var d: Dictionary = shop_items().get(item, {})
	if d.is_empty() or count <= 0:
		return false
	var cost := int(d.price) * count
	if gold < cost:
		return false
	gold -= cost
	consumables[item] = int(consumables.get(item, 0)) + count
	return true


## Uses a consumable. target_id is the Lantern for single-target items.
## Returns {ok, msg, return_town?, ward_steps?}
func use_item(item: String, target_id: String = "") -> Dictionary:
	if int(consumables.get(item, 0)) <= 0:
		return {"ok": false, "msg": "You don't have any."}
	var e: Dictionary = shop_items().get(item, {}).get("effect", {})
	var res := {"ok": true, "msg": ""}
	if e.has("heal_one_pct"):
		if not owned.has(target_id) or current_hp(target_id) <= 0:
			return {"ok": false, "msg": "Choose a Lantern who is still standing."}
		if current_hp(target_id) >= max_hp_of(target_id):
			return {"ok": false, "msg": "Already at full HP."}
		hp[target_id] = mini(max_hp_of(target_id), current_hp(target_id) + int(ceil(max_hp_of(target_id) * int(e.heal_one_pct) / 100.0)))
		res.msg = "%s feels better." % DataDB.unit_def(target_id).name
	elif e.has("heal_all_pct"):
		heal_team_fraction(int(e.heal_all_pct) / 100.0)
		res.msg = "The team feels better."
	elif e.has("revive_pct"):
		if not owned.has(target_id) or current_hp(target_id) > 0:
			return {"ok": false, "msg": "Choose a fallen Lantern."}
		hp[target_id] = maxi(1, int(ceil(max_hp_of(target_id) * int(e.revive_pct) / 100.0)))
		res.msg = "%s gets back up!" % DataDB.unit_def(target_id).name
	elif e.has("ward_steps"):
		if expedition.is_empty():
			return {"ok": false, "msg": "Use it in the Labyrinth."}
		expedition["ward"] = int(expedition.get("ward", 0)) + int(e.ward_steps)
		res["ward_steps"] = int(e.ward_steps)
		res.msg = "A calming smoke spreads. Monsters keep away for a while."
	elif e.has("skip_floor"):
		return {"ok": false, "msg": "Used from the Labyrinth menu in town to start on a deeper floor."}
	elif e.has("return_town"):
		if expedition.is_empty():
			return {"ok": false, "msg": "Use it in the Labyrinth."}
		res["return_town"] = true
		res.msg = "The lantern flares and carries you home."
	consumables[item] = int(consumables[item]) - 1
	if consumables[item] <= 0:
		consumables.erase(item)
	return res


# ---------------------------------------------------------------- gear

func add_gear(item: String, count: int = 1) -> void:
	if Gear.item(item).is_empty():
		return
	gear[item] = int(gear.get(item, 0)) + count


func equipped(id: String) -> Dictionary:
	if not owned[id].has("gear"):
		owned[id]["gear"] = {}
	return owned[id].gear


## Wears an item from the bag of spare gear; whatever was in that slot goes back to the bag.
func equip(id: String, item: String) -> String:
	if not owned.has(id):
		return "not owned"
	if int(gear.get(item, 0)) <= 0:
		return "you don't have that"
	var cls: String = DataDB.unit_def(id).get("class", "")
	if not Gear.can_wear(cls, item):
		return "%s can't use that" % cls.capitalize()
	var full := current_hp(id) >= max_hp_of(id)
	var slot: String = Gear.item(item).slot
	var eq := equipped(id)
	if eq.has(slot):
		add_gear(String(eq[slot]), 1)
	eq[slot] = item
	gear[item] = int(gear[item]) - 1
	if gear[item] <= 0:
		gear.erase(item)
	_fix_hp(id, full)
	return ""


func unequip(id: String, slot: String) -> void:
	var eq := equipped(id)
	if not eq.has(slot):
		return
	var full := current_hp(id) >= max_hp_of(id)
	add_gear(String(eq[slot]), 1)
	eq.erase(slot)
	_fix_hp(id, full)


func _fix_hp(id: String, was_full: bool) -> void:
	if was_full:
		hp.erase(id)
	elif hp.has(id):
		hp[id] = mini(int(hp[id]), max_hp_of(id))


func buy_gear(item: String) -> bool:
	var d := Gear.item(item)
	if d.is_empty() or not Gear.shop_list(towns).has(item) or gold < int(d.price):
		return false
	gold -= int(d.price)
	add_gear(item, 1)
	return true


func sell_gear(item: String) -> int:
	if int(gear.get(item, 0)) <= 0 or Gear.item(item).get("slot", "") == "relic":
		return 0
	gear[item] = int(gear[item]) - 1
	if gear[item] <= 0:
		gear.erase(item)
	var g := Gear.sell_price(item)
	gold += g
	return g


# ---------------------------------------------------------------- talents

func talents_of(id: String) -> Dictionary:
	if not owned[id].has("talents"):
		owned[id]["talents"] = {}
	return owned[id].talents


func learn_talent(id: String, talent_id: String) -> String:
	if not owned.has(id):
		return "not owned"
	var cls: String = DataDB.unit_def(id).get("class", "")
	var t := talents_of(id)
	var why := Talents.can_learn(cls, int(owned[id].level), t, talent_id, int(owned[id].echo))
	if why != "":
		return why
	var full := current_hp(id) >= max_hp_of(id)
	t[talent_id] = int(t.get(talent_id, 0)) + 1
	if full:
		hp.erase(id)
	return ""


func reset_talents(id: String) -> bool:
	var t := talents_of(id)
	if t.is_empty():
		return false
	var cost := Talents.reset_cost(t)
	if gold < cost:
		return false
	gold -= cost
	owned[id]["talents"] = {}
	if hp.has(id):
		hp[id] = mini(int(hp[id]), max_hp_of(id))
	return true


# ---------------------------------------------------------------- persistence

func to_dict() -> Dictionary:
	return {"version": SAVE_VERSION, "glints": glints, "shards": shards, "fragments": fragments, "owned": owned, "team": team,
		"pity": pity, "history": history, "cleared": cleared, "account_level": account_level,
		"account_xp": account_xp, "last_daily_win": last_daily_win, "materials": materials, "hp": hp,
		"expedition": expedition, "lab_maps": lab_maps, "lab_chests": lab_chests, "deepest": deepest,
		"gold": gold, "consumables": consumables, "gear": gear, "towns": towns, "town": town, "foes_beaten": foes_beaten}


static func from_dict(d: Dictionary) -> PlayerProfile:
	var p := PlayerProfile.new()
	p.glints = int(d.get("glints", 0))
	p.shards = int(d.get("shards", 0))
	p.foes_beaten = Array(d.get("foes_beaten", []))
	for id in d.get("fragments", {}):
		if DataDB.characters().has(id):
			p.fragments[id] = int(d.fragments[id])
	for id in d.get("owned", {}):
		if DataDB.characters().has(id):   # drop ids removed from data
			var o: Dictionary = d.owned[id]
			var tal := {}
			var cls: String = DataDB.unit_def(id).get("class", "")
			for k in o.get("talents", {}):
				if not Talents.find(cls, k).is_empty():   # drop talents removed from data (refunds the points)
					tal[k] = int(o.talents[k])
			if Talents.points_spent(tal) > Talents.points_total(int(o.get("level", 1)), int(o.get("echo", 0))):
				tal = {}   # more spent than the rules now allow (e.g. old per-level points): refund all
			var eq := {}
			for slot in o.get("gear", {}):
				if not Gear.item(String(o.gear[slot])).is_empty():
					eq[slot] = String(o.gear[slot])
			p.owned[id] = {"level": int(o.get("level", 1)), "xp": int(o.get("xp", 0)), "echo": int(o.get("echo", 0)), "talents": tal, "gear": eq}
	for id in d.get("team", []):
		if p.owned.has(id):
			p.team.append(id)
	for t in d.get("pity", {}):
		var s: Dictionary = d.pity[t]
		p.pity[t] = {"pity5": int(s.get("pity5", 0)), "pity4": int(s.get("pity4", 0)), "guaranteed": bool(s.get("guaranteed", false))}
	p.history = d.get("history", [])
	for k in d.get("cleared", {}):
		p.cleared[k] = int(d.cleared[k])
	p.account_level = int(d.get("account_level", 1))
	p.account_xp = int(d.get("account_xp", 0))
	p.last_daily_win = String(d.get("last_daily_win", ""))
	for k in d.get("materials", {}):
		p.materials[k] = int(d.materials[k])
	for k in d.get("hp", {}):
		if p.owned.has(k):
			p.hp[k] = int(d.hp[k])
	p.expedition = d.get("expedition", {})
	p.lab_maps = d.get("lab_maps", {})
	p.lab_chests = d.get("lab_chests", {})
	p.deepest = int(d.get("deepest", 0))
	p.gold = int(d.get("gold", DataDB.config().economy.get("starting_gold", 0)))
	for k in d.get("consumables", {}):
		p.consumables[k] = int(d.consumables[k])
	for k in d.get("gear", {}):
		if not Gear.item(k).is_empty():
			p.gear[k] = int(d.gear[k])
	for t in d.get("towns", []):
		if not Towns.town(String(t)).is_empty() and not p.towns.has(String(t)):
			p.towns.append(String(t))
	if p.towns.is_empty():
		p.towns = [Towns.first()]
	p.town = String(d.get("town", p.towns[0]))
	if not p.towns.has(p.town):
		p.town = p.towns[0]
	if p.team.is_empty() and not p.owned.is_empty():
		p.team.append(p.owned.keys()[0])
	return p


func save(path: String = SAVE_PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict(), "  "))
	return true


static func load_or_new(path: String = SAVE_PATH) -> PlayerProfile:
	if not FileAccess.file_exists(path):
		return new_game()
	var f := FileAccess.open(path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text()) if f != null else null
	if typeof(data) != TYPE_DICTIONARY:
		return new_game()
	return from_dict(data)
