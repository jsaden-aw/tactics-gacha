extends TestCase


func test_element_wheel() -> void:
	assert_eq(Rules.element_mult("tide", "flame"), 1.25, "tide>flame")
	assert_eq(Rules.element_mult("flame", "tide"), 0.75, "flame<tide")
	assert_eq(Rules.element_mult("flame", "gale"), 1.25)
	assert_eq(Rules.element_mult("gale", "stone"), 1.25)
	assert_eq(Rules.element_mult("stone", "tide"), 1.25)
	assert_eq(Rules.element_mult("radiant", "umbral"), 1.25)
	assert_eq(Rules.element_mult("umbral", "radiant"), 1.25)
	assert_eq(Rules.element_mult("tide", "gale"), 1.0, "neutral")
	assert_eq(Rules.element_mult("none", "tide"), 1.0)


func test_height_mult_capped() -> void:
	assert_near(Rules.height_mult(2, 0), 1.2, 0.001)
	assert_near(Rules.height_mult(0, 1), 0.9, 0.001)
	assert_near(Rules.height_mult(9, 0), 1.3, 0.001, "cap up")
	assert_near(Rules.height_mult(0, 9), 0.7, 0.001, "cap down")


func test_flank_sides() -> void:
	# target at (5,5) facing +y (south). Attacker south of it = front.
	var t := Vector2i(5, 5)
	var f := Vector2i(0, 1)
	assert_eq(Rules.flank_side(Vector2i(5, 6), t, f), "front")
	assert_eq(Rules.flank_side(Vector2i(5, 4), t, f), "back")
	assert_eq(Rules.flank_side(Vector2i(6, 5), t, f), "side")
	assert_eq(Rules.flank_side(Vector2i(4, 5), t, f), "side")
	assert_eq(Rules.flank_mult("back"), 1.3)
	assert_eq(Rules.flank_mult("side"), 1.15)
