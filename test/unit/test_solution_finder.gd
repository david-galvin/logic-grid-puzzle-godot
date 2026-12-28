extends "res://addons/gut/test.gd"


class TestSolutionFinder:


	extends "res://addons/gut/test.gd"


	const GridCellState = preload("res://grid_cell_state.gd")
	const CAT_COUNT: int = 4
	const CAT_SIZE: int = 3

	var LogicGridPuzzle = load("res://logic_grid_puzzle.gd")


	# A cell is known when it has the same value in all remaining solutions.
	# Check every cell against a list of all solutions, after each move.
	func test_cells_are_known_exactly_when_all_solutions_agree():
		var rng := RandomNumberGenerator.new()
		rng.seed = 1
		var num_wrong_cells: int = 0
		for _puzzle in range(20):
			var solutions: Array = _get_all_solutions()
			var answer: Array = solutions[rng.randi() % solutions.size()]
			var lp: LogicGridPuzzle = LogicGridPuzzle.new(CAT_COUNT, CAT_SIZE)
			num_wrong_cells += _count_wrong_cells(lp, solutions)
			while not lp.is_solved():
				var cat1: int = rng.randi_range(1, CAT_COUNT - 1)
				var cat2: int = rng.randi_range(0, cat1 - 1)
				var elt1: int = rng.randi() % CAT_SIZE
				var elt2: int = rng.randi() % CAT_SIZE
				if lp.read_grid_cell(cat1, elt1, cat2, elt2) != GridCellState.UNKNOWN:
					continue
				var is_match: bool = answer[cat1][elt1] == answer[cat2][elt2]
				lp.set_grid_cell(cat1, elt1, cat2, elt2, is_match)
				var remaining_solutions: Array = []
				for solution in solutions:
					if (solution[cat1][elt1] == solution[cat2][elt2]) == is_match:
						remaining_solutions.append(solution)
				solutions = remaining_solutions
				num_wrong_cells += _count_wrong_cells(lp, solutions)
			assert_eq(solutions.size(), 1)
		assert_eq(num_wrong_cells, 0)


	func test_undo_forgets_implied_information():
		var lp: LogicGridPuzzle = LogicGridPuzzle.new(CAT_COUNT, CAT_SIZE)
		var move1: Move = Move.new(1, 0, 0, 0, true)
		var move2: Move = Move.new(2, 0, 0, 0, true)
		lp.apply_move(move1)
		var before: String = str(lp)
		lp.apply_move(move2)
		assert_eq(lp.read_grid_cell(2, 0, 1, 0), GridCellState.TRUE)
		lp.undo_move(move2)
		assert_eq(str(lp), before)


	# After each undo or redo, compare with a new puzzle with the same moves.
	func test_undo_and_redo_match_a_new_puzzle():
		var rng := RandomNumberGenerator.new()
		rng.seed = 1
		var num_wrong: int = 0
		for _puzzle in range(10):
			var lp: LogicGridPuzzle = LogicGridPuzzle.new(CAT_COUNT, CAT_SIZE)
			var moves: Array = []
			var undone_moves: Array = []
			for _step in range(40):
				var action: int = rng.randi() % 6
				if action == 0 and not moves.empty():
					undone_moves.append(moves.pop_back())
					lp.undo_last_move()
				elif action == 1 and not moves.empty():
					var move: Move = moves[rng.randi() % moves.size()]
					moves.erase(move)
					undone_moves.append(move)
					lp.undo_move(move)
				elif action == 2:
					if not undone_moves.empty():
						moves.append(undone_moves.pop_back())
					lp.redo()
				else:
					# In this answer, elements match if they have the same number.
					var cat1: int = rng.randi_range(1, CAT_COUNT - 1)
					var cat2: int = rng.randi_range(0, cat1 - 1)
					var elt1: int = rng.randi() % CAT_SIZE
					var elt2: int = rng.randi() % CAT_SIZE
					if lp.read_grid_cell(cat1, elt1, cat2, elt2) != GridCellState.UNKNOWN:
						continue
					var move: Move = Move.new(cat1, elt1, cat2, elt2, elt1 == elt2)
					moves.append(move)
					undone_moves = []
					lp.apply_move(move)
				var new_lp: LogicGridPuzzle = LogicGridPuzzle.new(CAT_COUNT, CAT_SIZE)
				for move in moves:
					new_lp.apply_move(move)
				if str(lp) != str(new_lp) or lp.is_solved() != new_lp.is_solved():
					num_wrong += 1
		assert_eq(num_wrong, 0)


	func test_undo_of_contradiction():
		var moves: Array = [Move.new(1, 0, 0, 0, true), Move.new(2, 1, 0, 0, false), \
				Move.new(2, 0, 0, 0, true), Move.new(2, 0, 1, 0, false)]
		for undone_move in [moves[0], moves[2], moves[3]]:
			var lp: LogicGridPuzzle = LogicGridPuzzle.new(CAT_COUNT, CAT_SIZE)
			var expected_lp: LogicGridPuzzle = LogicGridPuzzle.new(CAT_COUNT, CAT_SIZE)
			for move in moves:
				lp.apply_move(move)
				if move != undone_move:
					expected_lp.apply_move(move)
			assert_false(lp.is_solvable())
			lp.undo_move(undone_move)
			assert_true(lp.is_solvable())
			assert_eq(str(lp), str(expected_lp))


	func test_contradiction_is_unsolvable():
		var lp: LogicGridPuzzle = LogicGridPuzzle.new(CAT_COUNT, CAT_SIZE)
		lp.set_grid_cell(1, 0, 0, 0, true)
		lp.set_grid_cell(2, 0, 0, 0, true)
		lp.set_grid_cell(2, 0, 1, 0, false)
		assert_false(lp.is_solvable())


	# solution[cat][elt] is the element of category 0 it is matched with.
	func _get_all_solutions() -> Array:
		var perms: Array = []
		for rank in range(Math.factorial(CAT_SIZE)):
			var perm: Permutation = Permutation.new(CAT_SIZE)
			perm.set_rank(rank)
			perms.append(perm.perm_ints)
		var solutions: Array = [[range(CAT_SIZE)]]
		for _cat in range(1, CAT_COUNT):
			var longer_solutions: Array = []
			for solution in solutions:
				for perm in perms:
					longer_solutions.append(solution + [perm])
			solutions = longer_solutions
		return solutions


	func _count_wrong_cells(lp: LogicGridPuzzle, solutions: Array) -> int:
		var num_wrong_cells: int = 0
		for cat1 in range(1, CAT_COUNT):
			for cat2 in range(cat1):
				for elt1 in range(CAT_SIZE):
					for elt2 in range(CAT_SIZE):
						var num_true: int = 0
						for solution in solutions:
							if solution[cat1][elt1] == solution[cat2][elt2]:
								num_true += 1
						var expected: int = GridCellState.UNKNOWN
						if num_true == 0:
							expected = GridCellState.FALSE
						elif num_true == solutions.size():
							expected = GridCellState.TRUE
						if lp.read_grid_cell(cat1, elt1, cat2, elt2) != expected:
							num_wrong_cells += 1
		return num_wrong_cells
