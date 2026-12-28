class_name LogicGridPuzzle
extends Reference


# A number of terms are abbreviated to avoid long, confusing statements. 
# cat: category, e.g. 'job'
# elt: element, a member of a category, e.g. 'accountant'
#
# Some definitions:
# grid: a pair of categories.
const GridCellState = preload("res://grid_cell_state.gd")
const MIN_CATEGORY_COUNT: int = 2
const MAX_CATEGORY_COUNT: int = 12
const MIN_CATEGORY_SIZE: int = 2
const MAX_CATEGORY_SIZE: int = 6

var _cat_count: int
var _cat_size: int
var _grids: Array
var _unsolved_grids: Array
var _moves: Array
var _undone_moves: Array
# For each move, the state of the puzzle just before it, including everything
# which was implied by then. It's null if an earlier move has been undone since.
var _states: Array
var _solution_finder: SolutionFinder
var _timer = TimerDict.new()


func _init(my_cat_count: int, my_cat_size: int) -> void:
	_cat_count = my_cat_count
	_cat_size = my_cat_size
	_unsolved_grids = []
	_moves = []
	_undone_moves = []
	_states = []
	randomize()
	_grids = _build_grids()
	_solution_finder = SolutionFinder.new(_cat_count, _cat_size)


func is_solved() -> bool:
	for grid in _grids:
		if grid.is_solved() == false:
			return false
	return true


func is_solvable() -> bool:
	for grid in _grids:
		if not grid.is_solvable():
			return false
	return true


func read_grid_cell(cat1: int, elt1: int, cat2: int, elt2: int):
	return _get_grid(cat1, cat2).read_cell(elt1, elt2)


func set_grid_cell(cat1: int, elt1: int, \
		cat2: int, elt2: int, target_state: bool) -> void:
	var grid: Grid = _get_grid(cat1, cat2)
	if grid.is_solved():
		push_error("Entering a move in a solved grid!")
	if not grid.is_solvable():
		push_error("Puzzle is unsolvable")
	grid.set_cell(elt1, elt2, target_state)
	_apply_implied_information()


func print_grid_solutions_bitset(cat1: int, cat2: int) -> void:
	print(str(_grids[_get_grid_index(cat1, cat2)].solutions_bitset))


func apply_move(move: Move) -> void:
	_undone_moves = []
	_states.append(_get_state())
	_moves.append(move)
	set_grid_cell(move.cat1, move.elt1, move.cat2, move.elt2, move.target_state)


func get_moves() -> Array:
	return _moves.duplicate()


func undo_last_move() -> void:
	if not _moves.empty():
		var move_to_undo: Move = _moves[-1]
		undo_move(move_to_undo)


func undo_move(move_to_undo) -> void:
	var index: int = _moves.find(move_to_undo)
	if index == -1:
		push_error("Can't undo a move which hasn't been made")
		return
	# Go back to the last known state before the move. The first one is always
	# known. If there are later moves, then enter those again.
	var state_index: int = index
	while _states[state_index] == null:
		state_index -= 1
	_restore_state(_states[state_index])
	_moves.remove(index)
	_states.remove(index + 1 if index + 1 < _states.size() else index)
	for i in range(index + 1, _states.size()):
		_states[i] = null
	if state_index < _moves.size():
		_enter_moves(_moves.slice(state_index, _moves.size() - 1))
		_apply_implied_information()
	_undone_moves.append(move_to_undo)


func redo() -> void:
	if not _undone_moves.empty():
		var undone_moves_copy: Array = _undone_moves.duplicate()
		apply_move(undone_moves_copy.pop_back())
		_undone_moves = undone_moves_copy

# This is only used for testing.
func get_random_unsolved_grid() -> Grid:
	if _unsolved_grids.size() == 0:
		push_error("There are no unsolved grids")
		print(self)
		return null
	var rand_index: int = randi() % _unsolved_grids.size()
	var rand_grid: Grid = _unsolved_grids[rand_index]
	if rand_grid.is_solved():
		_unsolved_grids.remove(rand_index)
		return get_random_unsolved_grid()
	else:
		return rand_grid


func get_times():
	return str(_timer)


func _get_state() -> Array:
	var grid_states: Array = []
	for grid in _grids:
		grid_states.append(grid.get_state())
	return [grid_states, _solution_finder.get_solutions()]


func _restore_state(state: Array) -> void:
	for grid in _grids:
		grid.set_state(state[0][grid.id])
	_unsolved_grids = _grids.duplicate()
	_solution_finder.restore(_get_can_match(), state[1])


# Doesn't work out what the moves imply.
func _enter_moves(moves: Array) -> void:
	var grid_id_to_cells: Dictionary = {}
	for move in moves:
		var grid_id: int = _get_grid_index(move.cat1, move.cat2)
		if not grid_id_to_cells.has(grid_id):
			grid_id_to_cells[grid_id] = []
		grid_id_to_cells[grid_id].append([move.elt1, move.elt2, move.target_state])
	for grid_id in grid_id_to_cells:
		_grids[grid_id].set_cells(grid_id_to_cells[grid_id])


# Says for each pair of elements whether the grids allow them to be matched, in
# the format of SolutionFinder.
func _get_can_match() -> Array:
	var can_match: Array = []
	for elt1 in range(_cat_count * _cat_size):
		var row: Array = []
		row.resize(elt1)
		can_match.append(row)
	for grid in _grids:
		for row in range(_cat_size):
			for col in range(_cat_size):
				var cell: int = grid.read_cell(row, col)
				can_match[grid.cat1 * _cat_size + row][grid.cat2 * _cat_size + col] = \
						cell == GridCellState.TRUE or cell == GridCellState.UNKNOWN
	return can_match


# Rule out every match which isn't part of any solution to the whole puzzle.
func _apply_implied_information() -> void:
	var grid_id_to_impossible_cells: Dictionary = {}
	for pair in _solution_finder.get_impossible_matches(_get_can_match()):
		var grid_id: int = _get_grid_index(pair[0] / _cat_size, pair[1] / _cat_size)
		if not grid_id_to_impossible_cells.has(grid_id):
			grid_id_to_impossible_cells[grid_id] = []
		grid_id_to_impossible_cells[grid_id].append([pair[0] % _cat_size, pair[1] % _cat_size])
	for grid_id in grid_id_to_impossible_cells:
		_grids[grid_id].rule_out_cells(grid_id_to_impossible_cells[grid_id])


func _is_valid_cat(cat: int) -> bool:
	return cat in range(_cat_count)


func _is_valid_elt(elt: int) -> bool:
	return elt in range(_cat_size)


func _to_string() -> String:
	var print_str: String = ""
	for row_cat in range(_cat_count - 1, 0, -1):
		print_str += _get_repeated_string("-", (row_cat) * (_cat_size + 1)) + "\n"
		for row_grid in range(_cat_size):
			for col_cat in range(row_cat):
				print_str += "|" + _get_grid(row_cat, col_cat).get_row_str(row_grid)
			print_str += "\n"
	return print_str


func _get_grid(cat1: int, cat2: int) -> Grid:
	return _grids[_get_grid_index(cat1, cat2)]


func _get_grid_index(cat1: int, cat2: int) -> int:
	if cat1 < cat2:
		return _get_grid_index(cat2, cat1)
	return cat1 * (cat1 - 1) / 2 + cat2


func _get_repeated_string(c: String, num_times: int) -> String:
	return c.repeat(num_times)


func _build_grids() -> Array:
	var bit_mask: BitMask = BitMask.new(_cat_size)
	var num_grids: int = (_cat_count - 1) * _cat_count / 2
	_grids.resize(num_grids)
	_unsolved_grids.resize(num_grids)
	for cat1 in range(1, _cat_count):
		for cat2 in range(0, cat1):
			var index: int = _get_grid_index(cat1, cat2)
			_grids[index] = Grid.new(_cat_size, bit_mask, cat1, cat2, index)
			_unsolved_grids[index] = _grids[index]
	return _grids
