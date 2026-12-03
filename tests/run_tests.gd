extends SceneTree
## Headless test runner. Each suite exposes `run(t)` and reports through `t.check()`.
## Usage: Godot --headless --path . --script res://tests/run_tests.gd

const SUITES := [
	"res://tests/test_core.gd",
	"res://tests/test_combat.gd",
	"res://tests/test_slot.gd",
	"res://tests/test_fusion.gd",
	"res://tests/test_beam_arc.gd",
	"res://tests/test_tower_techs.gd",
	"res://tests/test_dps_bench.gd",
	"res://tests/test_stage_run.gd",
	"res://tests/test_game.gd",
	"res://tests/test_meta.gd",
	"res://tests/test_meta_edit.gd",
	"res://tests/test_app.gd",
	"res://tests/test_render.gd",
]
const CONFIG_PATH := "res://data/config.json"

var _checks := 0
var _failures := 0


func _initialize() -> void:
	for path in SUITES:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			check(false, "suite failed to compile: %s" % path)
			continue
		await script.new().run(self)
	print("%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func load_config() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
