class_name PlayerProfile
extends RefCounted
## Save data: currency, roster, team, pity, history, campaign progress.

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 1

var glints := 0
var shards := 0
var owned: Dictionary = {}      # id -> {"level": int, "xp": int, "echo": int}
var team: Array = []            # ids, deploy order
var pity: Dictionary = {}       # banner type -> Gacha state
var history: Array = []         # newest last: {"id", "rarity", "banner", "n"}
var cleared: Dictionary = {}    # stage id -> best stars
var account_level := 1
var account_xp := 0
var last_daily_win := ""        # "YYYY-MM-DD"


static func new_game() -> PlayerProfile:
	var p := PlayerProfile.new()
	var eco: Dictionary = DataDB.config().economy
	p.glints = int(eco.starting_glints)
	for id in eco.starting_roster:
		p.owned[id] = {"level": 1, "xp": 0, "echo": 0}
		p.team.append(id)
	return p


static func eco() -> Dictionary:
	return DataDB.config().economy


# ---------------------------------------------------------------- roster

func party() -> Array:
	var out := []
	for id in team:
		if owned.has(id):
			out.append({"id": id, "level": int(owned[id].level), "echo": int(owned[id].echo)})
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


## Adds a Lantern from a kindle. Duplicates raise echo, then convert to shards.
func add_character(id: String) -> Dictionary:
	var rarity := int(DataDB.unit_def(id).get("rarity", 3))
	if not owned.has(id):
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
	var pool: Array = DataDB.banners()["standard"]["pool"]["5"]
	if shards < price or not pool.has(id):
		return false
	shards -= price
	add_character(id)
	return true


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
	if glints < cost:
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
	return int(g.xp_base) + int(g.xp_per_level) * level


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
	for id in deployed:
		if owned.has(id):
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
	glints += res.glints
	return res


func is_unlocked(stage_id: String) -> bool:
	var order := DataDB.stage_order()
	var i := order.find(stage_id)
	return i <= 0 or cleared.has(order[i - 1])


# ---------------------------------------------------------------- persistence

func to_dict() -> Dictionary:
	return {"version": SAVE_VERSION, "glints": glints, "shards": shards, "owned": owned, "team": team,
		"pity": pity, "history": history, "cleared": cleared, "account_level": account_level,
		"account_xp": account_xp, "last_daily_win": last_daily_win}


static func from_dict(d: Dictionary) -> PlayerProfile:
	var p := PlayerProfile.new()
	p.glints = int(d.get("glints", 0))
	p.shards = int(d.get("shards", 0))
	for id in d.get("owned", {}):
		if DataDB.characters().has(id):   # drop ids removed from data
			var o: Dictionary = d.owned[id]
			p.owned[id] = {"level": int(o.get("level", 1)), "xp": int(o.get("xp", 0)), "echo": int(o.get("echo", 0))}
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
