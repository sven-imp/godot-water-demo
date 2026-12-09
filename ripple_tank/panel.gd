class_name ControlPanel
extends PanelContainer
## The floating settings panel (a bottom sheet on narrow windows).

signal drop_ball_pressed
signal calm_pressed

const INK := Color("07141a")
const FG := Color("e6f6f7")
const MUTE := Color("98bcc2")
const AQUA := Color("5fd6d0")
const LINE := Color(0.682, 0.886, 0.91, 0.18)
const BUTTON := Color("0e2a35")

var rain: Button
var pause: Button
var view: OptionButton
var sliders := {}
var collapsed := false

var _scroll := ScrollContainer.new()
var _column := VBoxContainer.new()
var _body := VBoxContainer.new()
var _toggle: Button


func _ready() -> void:
	theme = _make_theme()
	add_child(_scroll)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(_column)
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var header := HBoxContainer.new()
	_column.add_child(header)
	var title := _label("Ripple Tank", FG)
	title.add_theme_font_size_override("font_size", 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_toggle = _button("Hide")
	_toggle.pressed.connect(func() -> void: set_collapsed(not collapsed))
	header.add_child(_toggle)

	_column.add_child(_body)
	_body.add_theme_constant_override("separation", 10)
	var help := _label("Drag the water to make waves. Drag the ball to push it around. Drag the deck to orbit, scroll to zoom.", MUTE)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(help)

	var grid := GridContainer.new()
	grid.columns = 2
	_body.add_child(grid)
	rain = _button("Rain", true)
	var drop_ball := _button("Drop ball")
	pause = _button("Pause", true)
	var calm := _button("Calm water")
	drop_ball.pressed.connect(drop_ball_pressed.emit)
	calm.pressed.connect(calm_pressed.emit)
	for button: Button in [rain, drop_ball, pause, calm]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(button)

	_slider("sun_el", "Sun height", 20, 85, 1, 55)
	_slider("sun_az", "Sun direction", 0, 360, 1, 215)
	_slider("depth", "Water depth", 0.35, 1.5, 0.01, 0.9)
	_slider("tint", "Water tint", 0, 2, 0.01, 0.8)
	_slider("damp", "Wave persistence", 0.97, 0.999, 0.001, 0.993)
	_slider("brush", "Brush size", 0.02, 0.12, 0.005, 0.045)

	var group := _group("View")
	view = OptionButton.new()
	for item in ["Final render", "Surface normals", "Height field", "Caustics map"]:
		view.add_item(item)
	group.add_child(view)


func value(key: String) -> float:
	return sliders[key].value


func set_collapsed(on: bool) -> void:
	collapsed = on
	_body.visible = not on
	_toggle.text = "Show" if on else "Hide"


## Position the panel for a window of the given size.
func layout(window: Vector2) -> void:
	var narrow := window.x <= 600
	var width := window.x - 32 if narrow else 240.0
	var max_height := window.y * 0.5 if narrow else window.y - 32
	var padding := get_theme_stylebox("panel").get_minimum_size().y
	var height := minf(_column.get_combined_minimum_size().y + padding, max_height)
	size = Vector2(width, height)
	position = Vector2(16, window.y - height - 12) if narrow else Vector2(window.x - width - 16, 16)


func _label(text: String, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	return label


func _button(text: String, toggles := false) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = toggles
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return button


func _group(title: String) -> VBoxContainer:
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation", 2)
	group.add_child(_label(title, FG))
	_body.add_child(group)
	return group


func _slider(key: String, title: String, low: float, high: float, step: float, start: float) -> void:
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = start
	slider.scrollable = false
	_group(title).add_child(slider)
	sliders[key] = slider


func _box(color: Color, radius: int, pad_x: int, pad_y: int, border := LINE) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.content_margin_left = pad_x
	box.content_margin_right = pad_x
	box.content_margin_top = pad_y
	box.content_margin_bottom = pad_y
	return box


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 13
	t.set_stylebox("panel", "PanelContainer", _box(Color(0.027, 0.086, 0.114, 0.82), 10, 16, 14))
	var focus := _box(Color.TRANSPARENT, 6, 0, 0, AQUA)
	focus.draw_center = false
	focus.set_border_width_all(2)
	for type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, _box(BUTTON, 6, 8, 6))
		t.set_stylebox("hover", type, _box(BUTTON.lightened(0.08), 6, 8, 6))
		t.set_stylebox("pressed", type, _box(AQUA, 6, 8, 6))
		t.set_stylebox("hover_pressed", type, _box(AQUA.lightened(0.15), 6, 8, 6))
		t.set_stylebox("focus", type, focus)
		for item in ["font_color", "font_hover_color", "font_focus_color"]:
			t.set_color(item, type, FG)
		for item in ["font_pressed_color", "font_hover_pressed_color"]:
			t.set_color(item, type, INK)
	var track := _box(BUTTON, 3, 0, 2)
	var fill := _box(AQUA, 3, 0, 2, AQUA)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	return t
