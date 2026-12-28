class_name EventButton
extends Button

signal left_click
signal right_click
signal undo_left_click
signal undo_right_click

var side_cat: int
var side_elt: int
var top_cat: int
var top_elt: int
var x_move: Move
var o_move: Move
var set_by_user: bool # updated by the main scene

func _init(my_side_cat: int, my_side_elt: int, my_top_cat: int, my_top_elt: int):
	side_cat = my_side_cat
	side_elt = my_side_elt
	top_cat = my_top_cat
	top_elt = my_top_elt
	x_move = Move.new(side_cat, side_elt, top_cat, top_elt, false)
	o_move = Move.new(side_cat, side_elt, top_cat, top_elt, true)
	set_by_user = false

func _ready():
# warning-ignore:return_value_discarded
	connect("gui_input", self, "_on_Button_gui_input")

func _on_Button_gui_input(event):
	if event is InputEventMouseButton and event.pressed and not disabled:
		if self.text == "":
			match event.button_index:
				BUTTON_LEFT:
					self.text = "X"
					emit_signal("left_click")
				BUTTON_RIGHT:
					self.text = "O"
					emit_signal("right_click")
		elif self.text == "X":
			self.text = ""
			emit_signal("undo_left_click")
		elif self.text == "O":
			self.text = ""
			emit_signal("undo_right_click")
