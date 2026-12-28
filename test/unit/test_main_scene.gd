extends "res://addons/gut/test.gd"


class TestMarks:


	extends "res://addons/gut/test.gd"


	var _scene: Node


	func before_each():
		_scene = load("res://Node2D.tscn").instance()
		_scene.get_node("Gut").free()
		add_child(_scene)
		var cat_count := SpinBox.new()
		var cat_size := SpinBox.new()
		var panel := PopupPanel.new()
		for node in [cat_count, cat_size, panel]:
			_scene.add_child(node)
		cat_count.value = 3
		cat_size.value = 3
		_scene._generate_puzzle(cat_count, cat_size, panel)


	func after_each():
		_scene.free()


	func test_mark_can_be_clicked_off():
		var button: EventButton = _get_button(1, 0, 0, 0)
		_click(button, BUTTON_LEFT)
		_assert_mark(button, "X", true)
		_click(button, BUTTON_LEFT)
		_assert_mark(button, "", false)


	func test_mark_can_be_clicked_off_after_redo():
		for mouse_button in [BUTTON_LEFT, BUTTON_RIGHT]:
			var button: EventButton = _get_button(1, 0, 0, 0)
			_click(button, mouse_button)
			_scene.edit_undo()
			_assert_mark(button, "", false)
			_scene.edit_redo()
			_assert_mark(button, "X" if mouse_button == BUTTON_LEFT else "O", true)
			_click(button, BUTTON_LEFT)
			_assert_mark(button, "", false)


	func test_removed_mark_which_is_still_implied_is_locked():
		# The last one of these implies the first.
		var button: EventButton = _get_button(1, 0, 0, 0)
		_click(button, BUTTON_LEFT)
		_click(_get_button(1, 0, 0, 1), BUTTON_RIGHT)
		_click(button, BUTTON_LEFT)
		_assert_mark(button, "X", false)
		assert_true(button.disabled)
		_scene.edit_redo()
		_assert_mark(button, "X", true)
		assert_false(button.disabled)
		_scene.edit_undo()
		_assert_mark(button, "X", false)
		assert_true(button.disabled)


	func _get_button(cat1: int, elt1: int, cat2: int, elt2: int) -> EventButton:
		for button in _scene._grid_buttons:
			if [button.side_cat, button.side_elt, button.top_cat, button.top_elt] \
					== [cat1, elt1, cat2, elt2]:
				return button
		return null


	func _click(button: EventButton, button_index: int) -> void:
		var event := InputEventMouseButton.new()
		event.button_index = button_index
		event.pressed = true
		button.emit_signal("gui_input", event)


	func _assert_mark(button: EventButton, text: String, set_by_user: bool) -> void:
		assert_eq(button.text, text)
		assert_eq(button.set_by_user, set_by_user)
