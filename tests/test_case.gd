class_name TestCase
extends RefCounted
## Minimal assertion helpers. Each test file extends this and defines test_* methods.

var failures: Array[String] = []
var _current := ""


func fail(msg: String) -> void:
	failures.append("%s: %s" % [_current, msg])


func assert_true(cond: bool, msg: String = "expected true") -> void:
	if not cond:
		fail(msg)


func assert_false(cond: bool, msg: String = "expected false") -> void:
	if cond:
		fail(msg)


func assert_eq(a, b, msg: String = "") -> void:
	if typeof(a) != typeof(b) and not (typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]):
		fail("%s expected %s (%s) == %s (%s)" % [msg, str(a), type_string(typeof(a)), str(b), type_string(typeof(b))])
	elif a != b:
		fail("%s expected %s == %s" % [msg, str(a), str(b)])


func assert_ne_str(a: String, b: String, msg: String = "") -> void:
	if a == b:
		fail("%s expected '%s' != '%s'" % [msg, a, b])


func assert_near(a: float, b: float, eps: float, msg: String = "") -> void:
	if absf(a - b) > eps:
		fail("%s expected %f ~= %f (±%f)" % [msg, a, b, eps])


## Helper: flat test arena of given size and height, every tile walkable.
static func flat_battle(w: int = 8, d: int = 8, h: int = 1, seed: int = 1) -> Battle:
	var rows := []
	for y in d:
		rows.append(str(h).repeat(w))
	return Battle.new(BattleGrid.from_rows(rows), seed)


static func rows_battle(rows: Array, seed: int = 1) -> Battle:
	return Battle.new(BattleGrid.from_rows(rows), seed)
