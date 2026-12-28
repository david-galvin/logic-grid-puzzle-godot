class_name SolutionFinder
extends Reference


# Works out exactly which pairs of elements can still be matched.
#
# A solution sorts all elements into _cat_size groups, where each group has one
# element from every category. If we give each group a color, then a solution is
# a graph coloring: elements which can't be matched, including elements of the
# same category, must have different colors.
#
# A pair can be matched if and only if there is a solution which gives both
# elements the same color. One solution answers this for many pairs, so we keep
# the solutions we find. For a pair which isn't matched in any of them, we first
# try to adapt a known solution, and then search for a new one.
#
# Elements are identified by: category * _cat_size + element
# Sets of elements are stored as bit masks, so that one operation can handle many
# elements. If they don't all fit in one integer, the categories are split over
# several, called words.
#
# For each word, a state has one mask per color, with the elements which could
# have that color, and then a mask with the elements whose color is settled.
#
# Searching is slow for large puzzles, so there's a native version of _search().
# It is about 100 times as fast, but it isn't available on all platforms.
const _NATIVE_SEARCH_PATH: String = "res://native/solution_search.gdns"
const _BITS_PER_WORD: int = 62
const _MAX_SOLUTIONS_TO_ADAPT: int = 20
const _BITS_PER_NAT: float = 1.4426950408889634 # 1 / log(2)

var _cat_size: int
var _elt_count: int
var _word_count: int
var _stride: int # the number of masks per word in a state

# Constant masks. The first three have one item per word.
var _all_elts: Array = []
var _first_elts: Array = [] # the first element of each category
var _last_elts: Array = [] # the last element of each category
var _elt_to_word: Array = []
var _elt_to_bit: Array = []
var _elt_to_cat_mask: Array = []

var _can_match: Array = [] # as of the last call
var _compatible: Array = [] # for each element, a mask per word of possible matches
var _confirmed: Array # like _compatible, but only pairs matched in _solutions
var _solutions: Array = [] # solved states
var _search_count: int = 0
# How often each element led to a dead end. Branching on the worst ones first
# avoids repeating the same dead ends, which makes hard searches much faster.
var _dead_end_counts: Array = []
var _elts_by_dead_ends: Array
var _native_search: Reference = null


func _init(my_cat_count: int, my_cat_size: int, use_native_search: bool = true) -> void:
	if use_native_search:
		_native_search = _get_native_search()
	_cat_size = my_cat_size
	_elt_count = my_cat_count * _cat_size
	_stride = _cat_size + 1
	var cats_per_word: int = _BITS_PER_WORD / _cat_size
	_word_count = (my_cat_count + cats_per_word - 1) / cats_per_word
	for _word in range(_word_count):
		_all_elts.append(0)
		_first_elts.append(0)
		_last_elts.append(0)
	for elt in range(_elt_count):
		var cat: int = elt / _cat_size
		var word: int = cat / cats_per_word
		var first_bit: int = 1 << (cat % cats_per_word * _cat_size)
		var bit: int = first_bit << (elt % _cat_size)
		_elt_to_word.append(word)
		_elt_to_bit.append(bit)
		_elt_to_cat_mask.append(first_bit * ((1 << _cat_size) - 1))
		_all_elts[word] |= bit
		if elt % _cat_size == 0:
			_first_elts[word] |= bit
		if elt % _cat_size == _cat_size - 1:
			_last_elts[word] |= bit
		_dead_end_counts.append(1.0)
	for elt in range(_elt_count):
		_compatible.append(_all_elts.duplicate())
		_compatible[elt][_elt_to_word[elt]] &= ~_elt_to_cat_mask[elt] | _elt_to_bit[elt]
		var row: Array = []
		for _elt2 in range(elt - elt % _cat_size):
			row.append(true)
		_can_match.append(row)


func is_native() -> bool:
	return _native_search != null


# Returns null if there is no native library for this platform.
func _get_native_search() -> Reference:
	if not ResourceLoader.exists(_NATIVE_SEARCH_PATH):
		return null
	var script: NativeScript = load(_NATIVE_SEARCH_PATH) as NativeScript
	if script == null or script.library == null:
		return null
	if script.library.get_current_library_path().empty():
		return null
	var native_search: Reference = script.new()
	if native_search == null or not native_search.has_method("search"):
		return null
	return native_search


# can_match[elt1][elt2] says whether two elements of different categories might
# match, for elt1 > elt2. Returns the pairs [elt1, elt2] for which can_match is
# true, but which aren't matched in any solution.
func get_impossible_matches(can_match: Array) -> Array:
	var broken_solutions: Array = _update_compatible(can_match)
	_reset_confirmed()
	_adapt_broken_solutions(broken_solutions)
	_elts_by_dead_ends = range(_elt_count)
	_elts_by_dead_ends.sort_custom(self, "_has_more_dead_ends")

	if _solutions.empty():
		var solution: Array = _find_solution(0, 0, 0)
		if not solution.empty():
			_add_solution(solution)
	var is_solvable: bool = not _solutions.empty()

	var impossible_matches: Array = []
	for elt1 in range(_cat_size, _elt_count):
		for elt2 in range(elt1 - elt1 % _cat_size):
			var word: int = _elt_to_word[elt2]
			var bit: int = _elt_to_bit[elt2]
			while _compatible[elt1][word] & bit and not _confirmed[elt1][word] & bit:
				if is_solvable and _adapt_any_solution(elt1, elt2):
					continue
				# Check all undecided elements of this category at once.
				var candidates: int = _elt_to_cat_mask[elt2] & _compatible[elt1][word] \
						& ~_confirmed[elt1][word]
				var solution: Array = []
				if is_solvable:
					solution = _find_solution(elt1, elt2, candidates)
				if not solution.empty():
					_add_solution(solution)
					continue
				var first_elt: int = elt2 - elt2 % _cat_size
				for other_elt in range(first_elt, first_elt + _cat_size):
					if candidates & _elt_to_bit[other_elt]:
						impossible_matches.append([elt1, other_elt])
						_set_can_match(elt1, other_elt, false)
	return impossible_matches


# The result must not be modified.
func get_solutions() -> Array:
	return _solutions.duplicate()


# Go back to an earlier situation. can_match is as it was after a call to
# get_impossible_matches(), and all solutions must be valid for it.
func restore(can_match: Array, solutions: Array) -> void:
	var _broken_solutions: Array = _update_compatible(can_match)
	_solutions = solutions.duplicate()


# Returns the solutions which aren't valid any more, each with the pair that
# broke it: [solution, elt1, elt2]
func _update_compatible(can_match: Array) -> Array:
	var broken_solutions: Array = []
	for elt1 in range(_cat_size, _elt_count):
		var old_row: Array = _can_match[elt1]
		var new_row: Array = can_match[elt1]
		for elt2 in range(old_row.size()):
			if old_row[elt2] == new_row[elt2]:
				continue
			_set_can_match(elt1, elt2, new_row[elt2])
			if new_row[elt2]:
				continue
			var valid_solutions: Array = []
			for solution in _solutions:
				if _get_color(solution, elt1) == _get_color(solution, elt2):
					broken_solutions.append([solution, elt1, elt2])
				else:
					valid_solutions.append(solution)
			_solutions = valid_solutions
	return broken_solutions


func _set_can_match(elt1: int, elt2: int, value: bool) -> void:
	_can_match[elt1][elt2] = value
	if value:
		_compatible[elt1][_elt_to_word[elt2]] |= _elt_to_bit[elt2]
		_compatible[elt2][_elt_to_word[elt1]] |= _elt_to_bit[elt1]
	else:
		_compatible[elt1][_elt_to_word[elt2]] &= ~_elt_to_bit[elt2]
		_compatible[elt2][_elt_to_word[elt1]] &= ~_elt_to_bit[elt1]


func _has_more_dead_ends(elt1: int, elt2: int) -> bool:
	return _dead_end_counts[elt1] > _dead_end_counts[elt2]


func _get_color(solution: Array, elt: int) -> int:
	var first_mask: int = _elt_to_word[elt] * _stride
	var bit: int = _elt_to_bit[elt]
	var color: int = 0
	while not solution[first_mask + color] & bit:
		color += 1
	return color


func _reset_confirmed() -> void:
	_confirmed = []
	for _elt in range(_elt_count):
		var masks: Array = []
		for _word in range(_word_count):
			masks.append(0)
		_confirmed.append(masks)
	var solutions: Array = _solutions
	_solutions = []
	for solution in solutions:
		_add_solution(solution)


# Solutions which don't confirm any new pairs are ignored.
func _add_solution(solution: Array) -> void:
	var is_useful: bool = false
	for elt in range(_elt_count):
		var first_mask: int = _elt_to_word[elt] * _stride
		var bit: int = _elt_to_bit[elt]
		var color: int = 0
		while not solution[first_mask + color] & bit:
			color += 1
		var confirmed: Array = _confirmed[elt]
		for word in range(_word_count):
			var group: int = solution[word * _stride + color]
			if group & ~confirmed[word]:
				confirmed[word] |= group
				is_useful = true
	if is_useful:
		_solutions.append(solution)


# Try to repair solutions by moving one element of the broken pair to a new group.
func _adapt_broken_solutions(broken_solutions: Array) -> void:
	for item in broken_solutions:
		var color: int = _get_color(item[0], item[1])
		for other_color in range(_cat_size):
			if other_color == color:
				continue
			var solution: Array = _swap_colors(item[0], item[1], item[2], color, other_color)
			if not solution.empty() and _is_valid_solution(solution):
				_add_solution(solution)


# Try to find a solution in which two elements match, by changing a known one.
func _adapt_any_solution(elt1: int, elt2: int) -> bool:
	var stop: int = int(max(-1, _solutions.size() - 1 - _MAX_SOLUTIONS_TO_ADAPT))
	for i in range(_solutions.size() - 1, stop, -1):
		var solution: Array = _swap_colors(_solutions[i], elt1, elt2, \
				_get_color(_solutions[i], elt1), _get_color(_solutions[i], elt2))
		if not solution.empty():
			_add_solution(solution)
			return true
	return false


# Swap two colors in the category of elt1, and in all other categories where that
# makes it necessary. The result is a solution, if the original was one. Returns
# [] if the colors would also have to be swapped in the category of fixed_elt.
func _swap_colors(solution: Array, elt1: int, fixed_elt: int, color1: int, color2: int) -> Array:
	var swapped: Array = []
	for _word in range(_word_count):
		swapped.append(0)
	var fixed_word: int = _elt_to_word[fixed_elt]
	var fixed_bit: int = _elt_to_bit[fixed_elt]
	var first_elts: Array = [elt1 - elt1 % _cat_size]
	swapped[_elt_to_word[elt1]] = _elt_to_cat_mask[elt1]
	while not first_elts.empty():
		var first_elt: int = first_elts.pop_back()
		var first_mask: int = _elt_to_word[first_elt] * _stride
		for elt in range(first_elt, first_elt + _cat_size):
			var bit: int = _elt_to_bit[elt]
			var new_color: int
			if solution[first_mask + color1] & bit:
				new_color = color2
			elif solution[first_mask + color2] & bit:
				new_color = color1
			else:
				continue
			for word in range(_word_count):
				var conflicts: int = solution[word * _stride + new_color] \
						& ~_compatible[elt][word] & ~swapped[word]
				while conflicts:
					var conflict: int = conflicts & -conflicts
					var other_elt: int = _get_elt(word, conflict)
					var cat_mask: int = _elt_to_cat_mask[other_elt]
					swapped[word] |= cat_mask
					conflicts &= ~cat_mask
					first_elts.append(other_elt - other_elt % _cat_size)
			if swapped[fixed_word] & fixed_bit:
				return []
	var new_solution: Array = solution.duplicate()
	for word in range(_word_count):
		var i1: int = word * _stride + color1
		var i2: int = word * _stride + color2
		var changes: int = (solution[i1] ^ solution[i2]) & swapped[word]
		new_solution[i1] ^= changes
		new_solution[i2] ^= changes
	return new_solution


func _is_valid_solution(solution: Array) -> bool:
	for elt in range(_elt_count):
		var color: int = _get_color(solution, elt)
		for word in range(_word_count):
			if solution[word * _stride + color] & ~_compatible[elt][word]:
				return false
	return true


func _get_elt(word: int, bit: int) -> int:
	return int(log(bit) * _BITS_PER_NAT + 0.5) + word * (_BITS_PER_WORD / _cat_size) * _cat_size


# Find a solution in which elt1 is matched with one of the candidates, which are
# elements of the same category as elt2. If elt1 and elt2 are the same, find any
# solution. Returns [] if there isn't one.
func _find_solution(elt1: int, elt2: int, candidates: int) -> Array:
	_search_count += 1
	# Colors are interchangeable, so we can choose those of one category.
	var state: Array = []
	var first_elt: int = elt1 - elt1 % _cat_size
	for word in range(_word_count):
		for color in range(_cat_size):
			var mask: int = _all_elts[word]
			if word == _elt_to_word[elt1]:
				mask &= ~_elt_to_cat_mask[elt1] | _elt_to_bit[first_elt + color]
			if first_elt + color == elt1 and elt1 != elt2 and word == _elt_to_word[elt2]:
				mask &= ~_elt_to_cat_mask[elt2] | candidates
			state.append(mask)
		state.append(0)
	if _native_search != null:
		return _native_search.search(state, _compatible, _dead_end_counts, _cat_size, \
				_BITS_PER_WORD / _cat_size * _cat_size, _search_count)
	return _search(state)


# Returns [] if there's no solution. The state gets modified.
func _search(state: Array) -> Array:
	if not _propagate(state):
		return []

	# Branch on an element with few colors left which often leads to dead ends.
	var best_elt: int = -1
	var best_score: float = 0.0
	for elt in _elts_by_dead_ends:
		var weight: float = _dead_end_counts[elt]
		if weight * 0.5 <= best_score:
			break
		var first_mask: int = _elt_to_word[elt] * _stride
		var bit: int = _elt_to_bit[elt]
		if state[first_mask + _cat_size] & bit:
			continue
		var num_colors: int = 0
		for i in range(first_mask, first_mask + _cat_size):
			if state[i] & bit:
				num_colors += 1
		if weight / num_colors > best_score:
			best_elt = elt
			best_score = weight / num_colors
	if best_elt == -1:
		return state

	# Vary which color is tried first so that solutions differ.
	var best_first_mask: int = _elt_to_word[best_elt] * _stride
	var best_bit: int = _elt_to_bit[best_elt]
	for i in range(_cat_size):
		var color: int = (i + best_elt + _search_count) % _cat_size
		if state[best_first_mask + color] & best_bit:
			var new_state: Array = state.duplicate()
			for j in range(best_first_mask, best_first_mask + _cat_size):
				new_state[j] &= ~best_bit
			new_state[best_first_mask + color] |= best_bit
			var solution: Array = _search(new_state)
			if not solution.empty():
				return solution
	return []


# Settle elements which can only have one color, and colors which only one element
# of a category can have, until there are none left. Returns false if that leaves
# no solution.
func _propagate(state: Array) -> bool:
	var has_changed: bool = true
	while has_changed:
		has_changed = false
		for word in range(_word_count):
			var first_mask: int = word * _stride
			var first_elt: int = _get_elt(word, 1)
			var all_elts: int = _all_elts[word]
			var first_elts: int = _first_elts[word]
			var last_elts: int = _last_elts[word]
			var other_elts: int = all_elts ^ last_elts
			var settled: int = state[first_mask + _cat_size]

			var seen_once: int = 0
			var seen_twice: int = 0
			for i in range(first_mask, first_mask + _cat_size):
				var mask: int = state[i]
				seen_twice |= seen_once & mask
				seen_once |= mask
			if seen_once != all_elts:
				var colorless: int = all_elts & ~seen_once
				_dead_end_counts[_get_elt(word, colorless & -colorless)] += 2.0
				return false

			for i in range(first_mask, first_mask + _cat_size):
				var mask: int = state[i]
				# If a category has any elements in the mask, then this addition
				# sets the bit of its last element. Bits never carry over from
				# one category to the next.
				var cats: int = ((mask & other_elts) + other_elts | mask) & last_elts
				if cats != last_elts:
					cats ^= last_elts
					_count_dead_end_in_category(_get_elt(word, cats & -cats))
					return false
				# Subtracting 1 from each category removes its lowest element. If
				# that leaves nothing, it was the only element with this color.
				var rest: int = mask & (mask - first_elts)
				cats = last_elts & ~((rest & other_elts) + other_elts | rest)
				cats |= cats - (cats >> (_cat_size - 1))
				var to_settle: int = mask & (cats | ~seen_twice) & ~settled
				if to_settle == 0:
					continue
				has_changed = true
				settled |= to_settle
				var not_to_settle: int = ~to_settle
				for j in range(first_mask, first_mask + _cat_size):
					state[j] &= not_to_settle
				state[i] = mask
				var remaining: int = to_settle
				while remaining:
					var bit: int = remaining & -remaining
					remaining ^= bit
					var j: int = i - first_mask
					# This is _get_elt(), but calling a function here is slow.
					for compatible in _compatible[int(log(bit) * _BITS_PER_NAT + 0.5) + first_elt]:
						state[j] &= compatible
						j += _stride
				# These elements may conflict with each other.
				to_settle &= ~state[i]
				if to_settle:
					_dead_end_counts[_get_elt(word, to_settle & -to_settle)] += 2.0
					return false
			state[first_mask + _cat_size] = settled
	return true


func _count_dead_end_in_category(last_elt: int) -> void:
	for elt in range(last_elt - _cat_size + 1, last_elt + 1):
		_dead_end_counts[elt] += 1.0
