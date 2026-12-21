class_name BattleUnit
extends RefCounted
## A combatant in a battle: stats, position, facing, statuses and cooldowns.

enum Team { PLAYER = 0, ENEMY = 1 }

var uid := 0
var def_id := ""
var display_name := ""
var team := Team.PLAYER
var cls := ""
var element := "none"
var rarity := 0
var is_boss := false
var ai_profile := "default"
var color := Color.WHITE
var level := 1
var echo := 0

var max_hp := 1
var hp := 1
var base_ap := 6
var base_mp := 3
var ap := 6
var mp := 3
var power := 0
var defense := 0
var initiative := 0
var jump := 1
var crit := 0
var resist: Dictionary = {}
var skills: Array[String] = []
# talent effects (see data/talents.json)
var talents: Dictionary = {}
var gear: Dictionary = {}        # slot -> item id (data/gear.json)
var dmg_bonus := 0.0
var heal_bonus := 0.0
var back_bonus := 0.0
var lifesteal := 0.0
var range_bonus := 0
var start_shield := 0
var regen := 0
var status_dur_bonus := 0

var pos := Vector2i.ZERO
var facing := Vector2i(0, 1)
var dodge := 0                   # chance to slip away from adjacent enemies (combat.dodge)
var lock := 0                    # how hard this unit is to walk away from
var dodged_from: Array = []      # tiles this unit already slipped away from this turn
var cooldowns: Dictionary = {}   # skill_id -> turns left
var statuses: Array = []         # [{id, value, duration}]


static func from_def(id: String, p_level: int = 1, p_echo: int = 0, p_team: int = Team.PLAYER, p_talents: Dictionary = {}, p_gear: Dictionary = {}) -> BattleUnit:
	var d := DataDB.unit_def(id)
	assert(not d.is_empty(), "Unknown unit id: %s" % id)
	var growth: Dictionary = DataDB.config().get("growth", {})
	var u := BattleUnit.new()
	u.def_id = id
	u.display_name = d.get("name", id)
	u.team = p_team
	u.cls = d.get("class", "")
	u.element = d.get("element", "none")
	u.rarity = int(d.get("rarity", 0))
	u.is_boss = bool(d.get("boss", false))
	u.ai_profile = d.get("ai", "healer" if u.cls == "warden" else "default")
	u.color = Color.from_string(d.get("color", "#ffffff"), Color.WHITE)
	u.level = p_level
	u.echo = p_echo
	var per_level := float(growth.get("per_level", 0.05))
	var hp_mult := 1.0
	var pow_mult := 1.0
	var def_mult := 1.0
	# Power only nudges damage (see Rules.damage_multiplier), so levels also add damage directly.
	u.dmg_bonus = float(growth.get("damage_per_level", 0.0)) * (p_level - 1)
	if p_team == Team.ENEMY:
		# Monsters scale harder than Lanterns (config.enemy_scaling) so gear and talents matter.
		var es: Dictionary = DataDB.config().get("enemy_scaling", {})
		per_level = float(es.get("per_level", per_level))
		hp_mult = float(es.get("hp", 1.0))
		pow_mult = float(es.get("power", 1.0))
		def_mult = float(es.get("defense", 1.0))
		u.dmg_bonus += float(es.get("damage", 1.0)) - 1.0
	var mult := (1.0 + per_level * (p_level - 1)) \
		* (1.0 + float(growth.get("per_echo", 0.04)) * p_echo)
	var s: Dictionary = d.get("stats", {})
	u.max_hp = int(round(float(s.get("hp", 50)) * mult * hp_mult))
	u.hp = u.max_hp
	u.power = int(round(float(s.get("power", 10)) * mult * pow_mult))
	u.defense = int(round(float(s.get("defense", 10)) * mult * def_mult))
	u.base_ap = int(s.get("ap", 6))
	u.base_mp = int(s.get("mp", 3))
	u.ap = u.base_ap
	u.mp = u.base_mp
	u.initiative = int(s.get("initiative", 10))
	u.jump = int(s.get("jump", 1))
	u.crit = int(s.get("crit", 0))
	var dc: Dictionary = DataDB.combat_cfg().get("dodge", {})
	var ci := Classes.info(u.cls) if DataDB.characters().has(id) else {}
	u.dodge = int(s.get("dodge", ci.get("dodge", dc.get("monster_dodge", 0))))
	u.lock = int(s.get("lock", ci.get("lock", dc.get("boss_lock" if u.is_boss else "monster_lock", 0))))
	for k in d.get("resist", {}):
		u.resist[k] = float(d["resist"][k])
	for sk in d.get("skills", []):
		u.skills.append(String(sk))
	if DataDB.characters().has(id):
		for sk in Classes.skills_at(u.cls, p_level):
			if not u.skills.has(sk):
				u.skills.append(sk)
	if not p_talents.is_empty() or not p_gear.is_empty():
		u.apply_talents(p_talents, p_gear)
	return u


## Applies talent and gear bonuses (both use the same effect keys).
func apply_talents(p_talents: Dictionary, p_gear: Dictionary = {}) -> void:
	talents = p_talents.duplicate()
	gear = p_gear.duplicate()
	var e := Talents.effects(cls, talents)
	var ge := Gear.effects(gear)
	for k in ge:
		e[k] = e.get(k, 0) + ge[k]
	max_hp = int(round(max_hp * (1.0 + e.get("hp_pct", 0) / 100.0)))
	hp = max_hp
	power += int(e.get("power", 0))
	defense += int(e.get("defense", 0))
	base_mp += int(e.get("mp", 0))
	base_ap += int(e.get("ap", 0))
	mp = base_mp
	ap = base_ap
	crit += int(e.get("crit", 0))
	initiative += int(e.get("initiative", 0))
	jump += int(e.get("jump", 0))
	dmg_bonus += e.get("dmg_pct", 0) / 100.0
	heal_bonus = e.get("heal_pct", 0) / 100.0
	back_bonus = e.get("back_pct", 0) / 100.0
	lifesteal = e.get("lifesteal_pct", 0) / 100.0
	range_bonus = int(e.get("range", 0))
	start_shield = int(e.get("start_shield", 0))
	regen = int(e.get("regen", 0))
	status_dur_bonus = int(e.get("status_dur", 0))


func is_alive() -> bool:
	return hp > 0


func resist_for(el: String) -> float:
	return float(resist.get(el, 0.0)) / 100.0


func has_status(id: String) -> bool:
	for s in statuses:
		if s.id == id:
			return true
	return false


func status_value(id: String) -> int:
	var total := 0
	for s in statuses:
		if s.id == id:
			total += int(s.value)
	return total


## Re-applying a status keeps the strongest value and longest duration.
func add_status(id: String, value: int, duration: int, src: int = 0, skill: String = "") -> void:
	for s in statuses:
		if s.id == id:
			s.value = maxi(int(s.value), value)
			s.duration = maxi(int(s.duration), duration)
			if src != 0:
				s["src"] = src
				s["skill"] = skill
			return
	statuses.append({"id": id, "value": value, "duration": duration, "src": src, "skill": skill})


func remove_status(id: String) -> void:
	statuses = statuses.filter(func(s): return s.id != id)


## Damage absorbed by shields first. Returns hp actually lost.
func take_damage(amount: int) -> Dictionary:
	var absorbed := 0
	for s in statuses:
		if s.id == "shield" and amount > 0:
			var a := mini(int(s.value), amount)
			s.value = int(s.value) - a
			amount -= a
			absorbed += a
	statuses = statuses.filter(func(s): return not (s.id == "shield" and int(s.value) <= 0))
	var lost := mini(hp, amount)
	hp -= lost
	return {"hp_lost": lost, "absorbed": absorbed}


func heal(amount: int) -> int:
	var gained := mini(max_hp - hp, amount)
	hp += gained
	return gained


func cooldown_left(skill_id: String) -> int:
	return int(cooldowns.get(skill_id, 0))
