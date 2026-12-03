extends RefCounted
## Slot machine (3×3 grid, 8 lines, joker) and the towers it hands out (TowerBuild.with_tower, special attacks).

const JOKER := "joker"
const TOWERS := ["gun", "missile", "laser"]

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_lines()
	_test_winning_lines()
	_test_spin()
	_test_nudge_grid()
	_test_reels()
	_test_tower_ranges()
	_test_with_tower()
	_test_melee_tower()
	_test_pull_tower()


func _rng(seed_value := 1) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _test_lines() -> void:
	t.check(SlotMachine.LINES.size() == 8, "3 rows + 3 columns + 2 diagonals")
	t.check(SlotMachine.LINES.all(func(line): return line.size() == 3), "every line has 3 cells")


func _test_winning_lines() -> void:
	var all_gun: Array = []
	all_gun.resize(9)
	all_gun.fill("gun")
	var wins := SlotMachine.winning_lines(all_gun, JOKER, TOWERS)
	t.check(wins.size() == 8 and wins.all(func(w): return w.symbol == "gun"), "9 identical cells win all 8 lines")
	var row := ["gun", JOKER, "gun", "laser", "missile", "laser", "missile", "laser", "missile"]
	var row_wins := SlotMachine.winning_lines(row, JOKER, TOWERS)
	t.check(row_wins.size() == 1 and row_wins[0].symbol == "gun" and row_wins[0].line == 0, "the joker counts as any symbol")
	var diagonal := ["laser", "gun", "missile", "gun", "laser", "missile", "missile", "gun", "laser"]
	var diagonal_wins := SlotMachine.winning_lines(diagonal, JOKER, TOWERS)
	t.check(diagonal_wins.size() == 1 and diagonal_wins[0].symbol == "laser" and diagonal_wins[0].line == 6, "a diagonal wins")
	var mixed := ["gun", "laser", "missile", "laser", "missile", "gun", "gun", "gun", "laser"]
	t.check(SlotMachine.winning_lines(mixed, JOKER, TOWERS).is_empty(), "no line of three -> no win")
	var jokers := [JOKER, JOKER, JOKER, "gun", "laser", "missile", "missile", "gun", "gun"]
	var joker_wins := SlotMachine.winning_lines(jokers, JOKER, TOWERS)
	t.check(joker_wins.map(func(w): return w.symbol) == TOWERS and joker_wins.all(func(w): return w.line == 0), "a line of jokers pays one of every stage tower")
	var blocked := ["laser", JOKER, "laser", "gun", "missile", "gun", "missile", "gun", "missile"]
	t.check(SlotMachine.winning_lines(blocked, JOKER, ["gun", "missile"]).is_empty(), "symbols outside the stage's towers never win, even with a joker")


func _test_spin() -> void:
	var weights := {"gun": 1.0, "laser": 1.0, "missile": 0.0, JOKER: 0.5}
	var grid := SlotMachine.spin(weights, _rng(3))
	t.check(grid.size() == 9 and grid.all(func(s): return s in weights), "spin fills 9 cells from the symbols")
	t.check(grid == SlotMachine.spin(weights, _rng(3)), "spin is seeded")
	var many: Array = []
	for i in 50:
		many.append_array(SlotMachine.spin(weights, _rng(i)))
	t.check(not ("missile" in many), "zero-weight symbols never appear")


func _test_nudge_grid() -> void:
	var grid := ["a", "b", "c", "d", "e", "f", "g", "h", "i"]
	var nudged := SlotMachine.nudge(grid, 1, {"z": 1.0}, _rng())
	t.check(nudged == ["a", "z", "c", "d", "b", "f", "g", "e", "i"], "nudge drops a column one cell and draws its new top")
	t.check(grid[1] == "b", "nudge returns a new grid")
	t.check(SlotMachine.nudged(grid, 1, "z") == nudged, "nudged drops a column with a given new top")
	var left_won := ["gun", "a", "b", "gun", "c", "d", "gun", "e", "f"]  # column 1 (cells 1, 4, 7) wins
	t.check(SlotMachine.nudge_wins(left_won, 1, JOKER, TOWERS).is_empty(), "nudging another column does not pay the unmoved winning column again")
	var nudged_in := SlotMachine.nudged(["gun", "x", "y", "gun", "z", "w", "q", "v", "u"], 0, "gun")
	var paid := SlotMachine.nudge_wins(nudged_in, 0, JOKER, TOWERS)
	t.check(paid.size() == 1 and paid[0].line == 3, "nudging a column into a winning line pays it")
	t.check(SlotMachine.lines_through(0) == [0, 1, 2, 3, 6, 7] and SlotMachine.lines_through(1) == [0, 1, 2, 4, 6, 7], "a column's lines: every row, the column itself and both diagonals")


func _test_reels() -> void:
	var slot: Dictionary = t.load_config().slot
	t.check(float(slot.towers.mine.weight) == 0.0, "the gold mine is off the reels for now")
	var all := SlotMachine.reel_weights(slot, slot.towers.keys())
	var gun_cell := float(all.gun) / _sum(all)
	t.check(gun_cell > 0.14 and gun_cell < 0.17, "with every tower playable a cell shows the gun about 1 in 6 (got %.3f)" % gun_cell)
	var any_joker := 1.0 - pow(1.0 - float(all[slot.joker]) / _sum(all), SlotMachine.CELLS)
	t.check(any_joker > 0.23 and any_joker < 0.27, "a spin shows at least one joker about 1 in 4 (got %.3f)" % any_joker)
	var cap := float(slot.max_x_weight)
	var gun_only := SlotMachine.reel_weights(slot, ["gun"])
	t.check(is_equal_approx(_sum(gun_only) - float(gun_only.gun) - float(gun_only[slot.joker]), cap), "towers that cannot win (X) weigh %s together at most" % cap)
	t.check(float(gun_only.gun) == float(slot.towers.gun.weight) and float(gun_only[slot.joker]) == float(slot.joker_weight), "playable towers and the joker keep their weights")
	t.check(float(gun_only.mine) == 0.0 and gun_only.has("missile"), "X cells still show the locked kinds; zero weights stay zero")
	var two := SlotMachine.reel_weights(slot, ["gun", "missile"])
	t.check(is_equal_approx(_sum(two) - 2.0 - float(slot.joker_weight), cap), "unlocking a tower adds its weight; X stays at the cap")
	var many: Array = slot.towers.keys().filter(func(k): return k != "laser")
	var one_x := SlotMachine.reel_weights(slot, many)
	t.check(float(one_x.laser) == float(slot.towers.laser.weight), "X under the cap keeps its weight")


func _sum(weights: Dictionary) -> float:
	return weights.values().reduce(func(sum, w): return sum + float(w), 0.0)


func _test_tower_ranges() -> void:
	var towers: Dictionary = t.load_config().slot.towers
	t.check(float(towers.crusher.range) < float(towers.gun.range) and float(towers.gun.range) < float(towers.laser.range), "ranges split roles: crusher near, gun mid, laser far")
	var orbit_b := float(t.load_config().orbit.b)
	t.check(float(towers.gun.range) > orbit_b, "the gun reaches full-hp enemies near the minor axis")
	t.check(float(towers.crusher.range) < orbit_b * 0.5, "the crusher only reaches enemies worn far inward")
	t.check("homing" in towers.missile.abilities and towers.gauss.attack == "pull", "missile and gauss reach anywhere")


func _test_with_tower() -> void:
	var cfg: Dictionary = t.load_config()
	var build := TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true))
	var laser: Dictionary = cfg.slot.towers.laser
	var one := TowerBuild.with_tower(build, "laser", laser, cfg.muzzle)
	t.check(one.muzzles.size() == 1 and one.muzzles[0].kind == "laser" and one.muzzles[0].abilities == laser.abilities, "with_tower adds a muzzle of that kind")
	t.check(build.muzzles.is_empty(), "with_tower returns a new build")
	var full := one
	for i in 10:
		full = TowerBuild.with_tower(full, "gun", cfg.slot.towers.gun, cfg.muzzle)
	t.check(full.muzzles.size() == 11, "towers can exceed the muzzle cap (the slot locks instead)")
	var crusher := TowerBuild.with_tower(build, "crusher", cfg.slot.towers.crusher, cfg.muzzle)
	var stats := TowerBuild.muzzle_stats(crusher, 0, cfg.towers.gun, cfg.abilities)
	t.check(stats.range == float(cfg.slot.towers.crusher.range), "a tower kind can set its own range")


func _swarm_with(positions: Array) -> EnemySwarm:
	var orbit := Orbit.new(300.0, 160.0)
	var swarm := EnemySwarm.new(orbit)
	for at: Vector2 in positions:
		var enemy := EnemyFactory.create("normal", {"hp": 100.0, "speed": 0.0, "radius": 8.0, "color": "#ffffff"}, orbit)
		enemy.position = at
		swarm.add(enemy)
	return swarm


func _test_melee_tower() -> void:
	var cfg: Dictionary = t.load_config()
	var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), "crusher", cfg.slot.towers.crusher, cfg.muzzle)
	var reach := float(cfg.slot.towers.crusher.range)
	var swarm := _swarm_with([Vector2(reach * 0.5, 0), Vector2(0, -reach * 0.5), Vector2(reach * 3.0, 0)])
	var towers := TowerSystem.new()
	towers.update(0.01, build, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(swarm.enemy_at(0).hp < 100.0 and swarm.enemy_at(1).hp < 100.0, "the crusher hits every enemy near the base")
	t.check(swarm.enemy_at(2).hp == 100.0, "the crusher does not reach far enemies")


func _test_pull_tower() -> void:
	var cfg: Dictionary = t.load_config()
	var gauss: Dictionary = cfg.slot.towers.gauss.merged({"floor": 0.25}, true)
	var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), "gauss", gauss, cfg.muzzle)
	var swarm := _swarm_with([Vector2(300, 0)])
	var towers := TowerSystem.new()
	towers.update(0.01, build, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	var target := swarm.enemy_at(0)
	t.check(is_equal_approx(target.orbit_scale, 1.0 - float(gauss.pull)) and target.hp == 100.0, "the gauss pulls its target inward without damage")
	for i in 20:
		towers.update(10.0, build, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(is_equal_approx(target.orbit_scale, 0.25), "pulls stop at the orbit floor")
