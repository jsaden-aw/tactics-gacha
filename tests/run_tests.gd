extends SceneTree
## Headless test runner: godot --headless --path . -s res://tests/run_tests.gd
## Runs every test_*.gd in res://tests, exits with code 1 on any failure.


func _init() -> void:
	var total := 0
	var failed := 0
	var dir := DirAccess.open("res://tests")
	var files := Array(dir.get_files()).filter(func(f): return f.begins_with("test_") and f.ends_with(".gd") and f != "test_case.gd")
	files.sort()
	for f in files:
		var script: GDScript = load("res://tests/" + f)
		var inst = script.new()
		for m in script.get_script_method_list():
			var name: String = m.name
			if not name.begins_with("test_"):
				continue
			total += 1
			inst._current = "%s::%s" % [f, name]
			var before: int = inst.failures.size()
			inst.call(name)
			if inst.failures.size() > before:
				failed += 1
				for msg in inst.failures.slice(before):
					printerr("  FAIL ", msg)
			else:
				print("  ok   ", inst._current)
	print("\n%d tests, %d failed" % [total, failed])
	quit(1 if failed > 0 else 0)
