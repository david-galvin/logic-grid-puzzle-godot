extends SceneTree


# Measures how long the solver takes to respond to each move.
#
# Every game has a random answer. Random clues which fit it are entered one at a
# time until the puzzle is solved, skipping cells which are already known. Then
# the last few moves are undone, the final one of those is redone, and after that
# a few random older moves are undone. Drawing the board isn't included.
#
# The same options always give the same games, so results can be compared between
# versions. Slow moves are rare, so use many games to find the slowest ones.
#
# Usage, from the project folder:
#   Godot --no-window --path . -s test/speed/speed_test.gd [options]
#
#   -sizes=5x5,10x6   categories x elements
#   -games=10         games per size
#   -first=1          number of the first game
#   -matches=0        percentage of the matches which may be used as clues
#   -gdscript         don't use the native library
#   -limit=200        fail (exit code 1) if any of these takes more ms than this
const GridCellState = preload("res://grid_cell_state.gd")
const UNDOS_PER_GAME: int = 5

var _options: Dictionary = {
	"sizes": "5x5,8x6,10x6,12x6",
	"games": "10",
	"first": "1",
	"matches": "0",
	"limit": "0",
}
var _use_native: bool = true


func _init() -> void:
	for arg in OS.get_cmdline_args():
		var parts: PoolStringArray = arg.trim_prefix("-").split("=")
		if parts.size() == 2 and _options.has(parts[0]):
			_options[parts[0]] = parts[1]
		elif arg == "-gdscript":
			_use_native = false

	var slowest: float = 0.0
	for size in _options["sizes"].split(","):
		var parts: PoolStringArray = size.split("x")
		slowest = max(slowest, _test_size(int(parts[0]), int(parts[1])))
	var limit: float = float(_options["limit"])
	if limit > 0 and slowest > limit:
		print("FAILED: the slowest took %.1f ms, the limit is %.1f ms" % [slowest, limit])
		OS.exit_code = 1
	quit()


# Returns the slowest time in ms.
func _test_size(cat_count: int, cat_size: int) -> float:
	var move_times: Array = [] # each item is [ms, description]
	var undo_last_times: Array = []
	var redo_times: Array = []
	var undo_older_times: Array = []
	var unsolved_count: int = 0
	var is_native: bool = false
	var first_game: int = int(_options["first"])
	for game in range(first_game, first_game + int(_options["games"])):
		var rng := RandomNumberGenerator.new()
		rng.seed = game
		var lp := LogicGridPuzzle.new(cat_count, cat_size)
		if not _use_native:
			lp._solution_finder = SolutionFinder.new(cat_count, cat_size, false)
		is_native = lp._solution_finder.is_native()

		var moves: Array = []
		for clue in _get_clues(cat_count, cat_size, rng):
			if lp.read_grid_cell(clue.cat1, clue.elt1, clue.cat2, clue.elt2) \
					!= GridCellState.UNKNOWN:
				continue
			moves.append(clue)
			var start: int = OS.get_ticks_usec()
			lp.apply_move(clue)
			move_times.append([(OS.get_ticks_usec() - start) / 1000.0,
					"game %d move %d" % [game, moves.size()]])
			if lp.is_solved():
				break
		if not lp.is_solved():
			unsolved_count += 1

		var label: String = "game %d" % game
		var undo_count: int = int(min(UNDOS_PER_GAME, moves.size() / 2))
		for _i in range(undo_count):
			var start: int = OS.get_ticks_usec()
			lp.undo_last_move()
			undo_last_times.append([(OS.get_ticks_usec() - start) / 1000.0, label])
			moves.pop_back()
		var redo_start: int = OS.get_ticks_usec()
		lp.redo()
		redo_times.append([(OS.get_ticks_usec() - redo_start) / 1000.0, label])
		for _i in range(undo_count):
			var index: int = rng.randi() % moves.size()
			var start: int = OS.get_ticks_usec()
			lp.undo_move(moves[index])
			undo_older_times.append([(OS.get_ticks_usec() - start) / 1000.0, label])
			moves.remove(index)

	var label: String = "%dx%d %s" % [cat_count, cat_size, "native" if is_native else "gdscript"]
	_print_stats(label + " move", move_times)
	_print_stats(label + " undo last", undo_last_times)
	_print_stats(label + " redo", redo_times)
	_print_stats(label + " undo older", undo_older_times)
	if unsolved_count > 0:
		print("%s: %d games weren't solved by all their clues" % [label, unsolved_count])
	return [move_times[-1][0], undo_last_times[-1][0], redo_times[-1][0], \
			undo_older_times[-1][0]].max()


# Returns all clues which fit a random answer, in random order.
func _get_clues(cat_count: int, cat_size: int, rng: RandomNumberGenerator) -> Array:
	var answer: Array = []
	for _cat in range(cat_count):
		var groups: Array = range(cat_size)
		_shuffle(groups, rng)
		answer.append(groups)
	var clues: Array = []
	for cat1 in range(1, cat_count):
		for cat2 in range(cat1):
			for elt1 in range(cat_size):
				for elt2 in range(cat_size):
					var is_match: bool = answer[cat1][elt1] == answer[cat2][elt2]
					if not is_match or rng.randi_range(0, 99) < int(_options["matches"]):
						clues.append(Move.new(cat1, elt1, cat2, elt2, is_match))
	_shuffle(clues, rng)
	return clues


func _shuffle(array: Array, rng: RandomNumberGenerator) -> void:
	for i in range(array.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var item = array[i]
		array[i] = array[j]
		array[j] = item


# Sorts times.
func _print_stats(label: String, times: Array) -> void:
	times.sort_custom(self, "_is_faster")
	var total: float = 0.0
	for time in times:
		total += time[0]
	var count: int = times.size()
	print("%-26s count %6d   mean %8.1f   median %8.1f   99%% %8.1f   max %8.1f ms (%s)" % [
			label, count, total / count, times[count / 2][0], times[int(count * 0.99)][0],
			times[-1][0], times[-1][1]])


func _is_faster(time1: Array, time2: Array) -> bool:
	return time1[0] < time2[0]
