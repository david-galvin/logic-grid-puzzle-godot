// A fast version of SolutionFinder._search() in solution_finder.gd. See there for
// what this does, and for the format of the masks. The two must stay equivalent,
// except that they may find different solutions.
//
// This is optional: without this library, the game uses the GDScript version.

#include <gdnative_api_struct.gen.h>
#include <stdint.h>
#include <string.h>

#define MAX_WORDS 4
#define MAX_COLORS 8
#define MAX_ELTS (MAX_WORDS * 64)

typedef struct {
	uint64_t colors[MAX_WORDS][MAX_COLORS];
	uint64_t settled[MAX_WORDS];
} State;

typedef struct {
	int word_count, cat_size, elts_per_word, elt_count, first_color;
	uint64_t all_elts[MAX_WORDS], first_elts[MAX_WORDS], last_elts[MAX_WORDS];
	uint64_t compatible[MAX_ELTS][MAX_WORDS];
	double dead_end_counts[MAX_ELTS];
} Search;

static const godot_gdnative_core_api_struct *api;
static const godot_gdnative_ext_nativescript_api_struct *nativescript_api;

static int lowest_elt(const Search *s, int word, uint64_t mask) {
	return word * s->elts_per_word + __builtin_ctzll(mask);
}

static int propagate(Search *s, State *state) {
	int has_changed = 1;
	while (has_changed) {
		has_changed = 0;
		for (int word = 0; word < s->word_count; word++) {
			uint64_t *colors = state->colors[word];
			uint64_t last_elts = s->last_elts[word];
			uint64_t other_elts = s->all_elts[word] ^ last_elts;

			uint64_t seen_once = 0, seen_twice = 0;
			for (int i = 0; i < s->cat_size; i++) {
				seen_twice |= seen_once & colors[i];
				seen_once |= colors[i];
			}
			if (seen_once != s->all_elts[word]) {
				s->dead_end_counts[lowest_elt(s, word, s->all_elts[word] & ~seen_once)] += 2;
				return 0;
			}

			for (int i = 0; i < s->cat_size; i++) {
				uint64_t mask = colors[i];
				uint64_t cats = (((mask & other_elts) + other_elts) | mask) & last_elts;
				if (cats != last_elts) {
					int last_elt = lowest_elt(s, word, cats ^ last_elts);
					for (int elt = last_elt - s->cat_size + 1; elt <= last_elt; elt++)
						s->dead_end_counts[elt] += 1;
					return 0;
				}
				uint64_t rest = mask & (mask - s->first_elts[word]);
				cats = last_elts & ~(((rest & other_elts) + other_elts) | rest);
				cats |= cats - (cats >> (s->cat_size - 1));
				uint64_t to_settle = mask & (cats | ~seen_twice) & ~state->settled[word];
				if (!to_settle)
					continue;
				has_changed = 1;
				state->settled[word] |= to_settle;
				for (int j = 0; j < s->cat_size; j++)
					colors[j] &= ~to_settle;
				colors[i] = mask;
				for (uint64_t left = to_settle; left; left &= left - 1) {
					const uint64_t *compatible = s->compatible[lowest_elt(s, word, left)];
					for (int w = 0; w < s->word_count; w++)
						state->colors[w][i] &= compatible[w];
				}
				to_settle &= ~colors[i];
				if (to_settle) {
					s->dead_end_counts[lowest_elt(s, word, to_settle)] += 2;
					return 0;
				}
			}
		}
	}
	return 1;
}

static int search(Search *s, State *state) {
	if (!propagate(s, state))
		return 0;

	int best_word = 0, best_bit = -1;
	double best_score = 0;
	for (int word = 0; word < s->word_count; word++) {
		for (uint64_t left = s->all_elts[word] & ~state->settled[word]; left; left &= left - 1) {
			int bit = __builtin_ctzll(left), num_colors = 0;
			for (int i = 0; i < s->cat_size; i++)
				num_colors += state->colors[word][i] >> bit & 1;
			double score = s->dead_end_counts[word * s->elts_per_word + bit] / num_colors;
			if (score > best_score) {
				best_word = word;
				best_bit = bit;
				best_score = score;
			}
		}
	}
	if (best_bit == -1)
		return 1;

	State original = *state;
	uint64_t mask = (uint64_t)1 << best_bit;
	for (int i = 0; i < s->cat_size; i++) {
		int color = (i + s->first_color + best_bit) % s->cat_size;
		if (!(original.colors[best_word][color] & mask))
			continue;
		*state = original;
		for (int j = 0; j < s->cat_size; j++)
			state->colors[best_word][j] &= ~mask;
		state->colors[best_word][color] |= mask;
		if (search(s, state))
			return 1;
	}
	return 0;
}

static uint64_t get_int(const godot_array *array, int index) {
	godot_variant value = api->godot_array_get(array, index);
	uint64_t result = (uint64_t)api->godot_variant_as_int(&value);
	api->godot_variant_destroy(&value);
	return result;
}

static double get_real(const godot_array *array, int index) {
	godot_variant value = api->godot_array_get(array, index);
	double result = api->godot_variant_as_real(&value);
	api->godot_variant_destroy(&value);
	return result;
}

// search(state: Array, compatible: Array, dead_end_counts: Array, cat_size: int,
//		elts_per_word: int, first_color: int) -> Array
// Returns the solved state, or [] if there's no solution. Updates dead_end_counts.
static godot_variant search_method(godot_object *instance, void *method_data,
		void *user_data, int num_args, godot_variant **args) {
	godot_variant result;
	godot_array solution;
	api->godot_array_new(&solution);
	if (num_args == 6) {
		godot_array state_array = api->godot_variant_as_array(args[0]);
		godot_array compatible = api->godot_variant_as_array(args[1]);
		godot_array dead_end_counts = api->godot_variant_as_array(args[2]);
		Search s;
		State state;
		memset(&s, 0, sizeof(s));
		memset(&state, 0, sizeof(state));
		s.cat_size = (int)api->godot_variant_as_int(args[3]);
		s.elts_per_word = (int)api->godot_variant_as_int(args[4]);
		s.first_color = (int)api->godot_variant_as_int(args[5]);
		s.elt_count = api->godot_array_size(&compatible);
		s.word_count = api->godot_array_size(&state_array) / (s.cat_size + 1);

		if (s.cat_size <= MAX_COLORS && s.word_count <= MAX_WORDS && s.elt_count <= MAX_ELTS) {
			for (int elt = 0; elt < s.elt_count; elt++) {
				godot_variant row_variant = api->godot_array_get(&compatible, elt);
				godot_array row = api->godot_variant_as_array(&row_variant);
				for (int word = 0; word < s.word_count; word++)
					s.compatible[elt][word] = get_int(&row, word);
				api->godot_array_destroy(&row);
				api->godot_variant_destroy(&row_variant);
				s.dead_end_counts[elt] = get_real(&dead_end_counts, elt);
				uint64_t bit = (uint64_t)1 << elt % s.elts_per_word;
				int word = elt / s.elts_per_word;
				s.all_elts[word] |= bit;
				if (elt % s.cat_size == 0)
					s.first_elts[word] |= bit;
				if (elt % s.cat_size == s.cat_size - 1)
					s.last_elts[word] |= bit;
			}
			for (int word = 0; word < s.word_count; word++)
				for (int i = 0; i < s.cat_size; i++)
					state.colors[word][i] = get_int(&state_array, word * (s.cat_size + 1) + i);

			int is_solved = search(&s, &state);

			for (int elt = 0; elt < s.elt_count; elt++) {
				godot_variant value;
				api->godot_variant_new_real(&value, s.dead_end_counts[elt]);
				api->godot_array_set(&dead_end_counts, elt, &value);
				api->godot_variant_destroy(&value);
			}
			for (int word = 0; is_solved && word < s.word_count; word++) {
				for (int i = 0; i <= s.cat_size; i++) {
					godot_variant value;
					api->godot_variant_new_int(&value,
							(int64_t)(i < s.cat_size ? state.colors[word][i] : state.settled[word]));
					api->godot_array_append(&solution, &value);
					api->godot_variant_destroy(&value);
				}
			}
		}
		api->godot_array_destroy(&state_array);
		api->godot_array_destroy(&compatible);
		api->godot_array_destroy(&dead_end_counts);
	}
	api->godot_variant_new_array(&result, &solution);
	api->godot_array_destroy(&solution);
	return result;
}

static void *create_instance(godot_object *instance, void *method_data) {
	return NULL;
}

static void destroy_instance(godot_object *instance, void *method_data, void *user_data) {
}

void GDN_EXPORT godot_gdnative_init(godot_gdnative_init_options *options) {
	api = options->api_struct;
	for (unsigned int i = 0; i < api->num_extensions; i++) {
		if (api->extensions[i]->type == GDNATIVE_EXT_NATIVESCRIPT)
			nativescript_api = (const godot_gdnative_ext_nativescript_api_struct *)api->extensions[i];
	}
}

void GDN_EXPORT godot_gdnative_terminate(godot_gdnative_terminate_options *options) {
	api = NULL;
	nativescript_api = NULL;
}

void GDN_EXPORT godot_nativescript_init(void *handle) {
	godot_instance_create_func create = { &create_instance, NULL, NULL };
	godot_instance_destroy_func destroy = { &destroy_instance, NULL, NULL };
	godot_method_attributes attributes = { GODOT_METHOD_RPC_MODE_DISABLED };
	godot_instance_method method = { &search_method, NULL, NULL };
	nativescript_api->godot_nativescript_register_class(handle, "SolutionSearch", "Reference",
			create, destroy);
	nativescript_api->godot_nativescript_register_method(handle, "SolutionSearch", "search",
			attributes, method);
}
