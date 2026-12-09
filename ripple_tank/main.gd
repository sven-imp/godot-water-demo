extends Node
## Ripple Tank: state, camera, input and the per-frame loop.

const RADIUS := 0.2
const STEP_DT := 1.0 / 90.0

enum Drag { NONE, BALL, WATER, ORBIT }

var _sim: WaterSim
var _screen := ColorRect.new()
var _material := ShaderMaterial.new()
var _panel := ControlPanel.new()

var _ball := Vector3(-0.4, -0.05, 0.35)
var _ball_previous := _ball
var _ball_velocity := 0.0

var _yaw := 0.55
var _pitch := 0.78
var _zoom := 1.0
var _time := 0.0
var _accumulator := 0.0
var _rain_accumulator := 0.0
var _idle := 0.0

var _drag := Drag.NONE
var _drag_pixel := Vector2.ZERO      # orbit: last pointer position
var _drag_point := Vector2.ZERO      # water: last point, ball: grab offset (xz)
var _has_point := false

# Camera basis, shared by the shader and the pointer picking.
var _eye: Vector3
var _forward: Vector3
var _right: Vector3
var _up: Vector3
var _tan_fov: Vector2
var _offset: Vector2


func _ready() -> void:
	get_window().content_scale_factor = DisplayServer.screen_get_scale()
	if RenderingServer.get_rendering_device() == null:
		var message := Label.new()
		message.text = "Ripple Tank needs the Forward+ or Mobile renderer."
		add_child(message)
		set_process(false)
		return

	_sim = WaterSim.new()
	_material.shader = load("res://shaders/scene.gdshader")
	_material.set_shader_parameter("water", _sim.water)
	_material.set_shader_parameter("caus", _sim.caustics)
	_material.set_shader_parameter("rad", RADIUS)

	_screen.material = _material
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_screen.gui_input.connect(_on_pointer)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(_screen)
	layer.add_child(_panel)

	_panel.drop_ball_pressed.connect(_drop_ball)
	_panel.calm_pressed.connect(_sim.calm)
	if _screen.get_viewport_rect().size.x <= 600:
		_panel.set_collapsed(true)

	# Opening ripples so the first frame already has motion.
	for i in 9:
		_sim.drop(randf_range(-0.85, 0.85), randf_range(-0.85, 0.85), 0.07, 0.025 if i & 1 else -0.025)


func _exit_tree() -> void:
	if _sim:
		_sim.release()


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if not _panel.pause.button_pressed:
		_time += dt
		_accumulator += dt
		_idle += dt
		if _idle > 2.5:
			_idle = 0.0
			_sim.drop(randf_range(-0.8, 0.8), randf_range(-0.8, 0.8), 0.05, 0.012)
		while _accumulator > STEP_DT:
			_physics_step()
			_accumulator -= STEP_DT

	var elevation := deg_to_rad(_panel.value("sun_el"))
	var azimuth := deg_to_rad(_panel.value("sun_az"))
	var light := Vector3(cos(elevation) * sin(azimuth), sin(elevation), cos(elevation) * cos(azimuth))
	var depth := _panel.value("depth")
	_sim.flush(light, depth)

	_panel.layout(_screen.size)
	_update_camera()
	var uniforms := {
		"eye": _eye, "fw": _forward, "rt": _right, "up": _up,
		"off": _offset, "tanF": _tan_fov, "L": light, "ball": _ball,
		"depth": depth, "tint": _panel.value("tint"), "time": _time,
		"view": _panel.view.selected,
	}
	for key in uniforms:
		_material.set_shader_parameter(key, uniforms[key])


func _physics_step() -> void:
	if _drag == Drag.BALL:
		_ball_velocity = 0.0
		_ball.y += (-0.04 - _ball.y) * 0.12
	else:
		var submerged := clampf((RADIUS - _ball.y) / (2.0 * RADIUS), 0.0, 1.0)
		_ball_velocity += (-3.0 + submerged * 7.5) * STEP_DT
		if submerged > 0.0:
			_ball_velocity *= 0.965
		_ball.y += _ball_velocity * STEP_DT
	_ball.y = maxf(_ball.y, RADIUS - _panel.value("depth"))

	var moved := (_ball - _ball_previous).abs()
	if maxf(moved.x, maxf(moved.y, moved.z)) > 1e-5:
		_sim.move_ball(_ball_previous, _ball, RADIUS)
		_ball_previous = _ball

	if _panel.rain.button_pressed:
		_rain_accumulator += STEP_DT * 14.0
		while _rain_accumulator > 1.0:
			_rain_accumulator -= 1.0
			_sim.drop(randf_range(-1, 1), randf_range(-1, 1), 0.028, 0.016)

	_sim.step(_panel.value("damp"))


func _drop_ball() -> void:
	_ball = Vector3(randf_range(-0.6, 0.6), 0.9, randf_range(-0.6, 0.6))
	_ball_previous = _ball
	_ball_velocity = 0.0


# --- camera ------------------------------------------------------------------

func _update_camera() -> void:
	var window := _screen.size
	var aspect := window.x / window.y
	var narrow := window.x <= 600
	var tan_v := tan(0.36)
	_tan_fov = Vector2(tan_v * aspect, tan_v)

	# Shift the picture so the panel does not cover the pool.
	_offset = Vector2.ZERO
	if not _panel.collapsed:
		_offset = Vector2(0, 0.36) if narrow else Vector2(-minf(0.3, 256.0 / window.x), 0)

	var available := aspect if narrow else aspect * (1.0 - absf(_offset.x))
	var distance := maxf(4.4, 1.5 / (tan_v * available)) * _zoom
	var direction := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	_eye = direction * distance + Vector3(0, -0.25, 0)
	_forward = -direction
	_right = Vector3(-_forward.z, 0, _forward.x).normalized()
	_up = _right.cross(_forward)


func _ray(pixel: Vector2) -> Vector3:
	var x := pixel.x / _screen.size.x * 2.0 - 1.0 - _offset.x
	var y := 1.0 - pixel.y / _screen.size.y * 2.0 - _offset.y
	return (_forward + _right * x * _tan_fov.x + _up * y * _tan_fov.y).normalized()


## Where a ray crosses the horizontal plane at `height`, as (x, z), or null.
func _plane_hit(ray: Vector3, height: float) -> Variant:
	if ray.y > -1e-3:
		return null
	var hit := _eye + ray * ((height - _eye.y) / ray.y)
	return Vector2(hit.x, hit.z)


func _in_pool(point: Variant) -> bool:
	return point != null and maxf(absf(point.x), absf(point.y)) < 1.0


# --- input -------------------------------------------------------------------

func _on_pointer(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pointer_down(event.position)
			else:
				_drag = Drag.NONE
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(exp(-0.1 * event.factor))
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(exp(0.1 * event.factor))
	elif event is InputEventMagnifyGesture:
		_zoom_by(1.0 / event.factor)
	elif event is InputEventPanGesture:
		_zoom_by(exp(event.delta.y * 0.05))
	elif event is InputEventMouseMotion and _drag != Drag.NONE:
		_pointer_move(event.position)


func _zoom_by(factor: float) -> void:
	_zoom = clampf(_zoom * factor, 0.6, 1.6)


func _pointer_down(pixel: Vector2) -> void:
	_update_camera()
	var ray := _ray(pixel)
	var rendering := _panel.view.selected == 0

	var q := _eye - _ball
	var b := q.dot(ray)
	var hits_ball := b * b - q.dot(q) + RADIUS * RADIUS > 0.0
	var surface: Variant = _plane_hit(ray, 0.0)

	if rendering and hits_ball:
		_drag = Drag.BALL
		var grab: Variant = _plane_hit(ray, _ball.y)
		_drag_point = Vector2(_ball.x, _ball.z) - grab if grab != null else Vector2.ZERO
	elif rendering and _in_pool(surface):
		_drag = Drag.WATER
		_drag_point = surface
		_has_point = true
		_splash(surface, 0.02)
	else:
		_drag = Drag.ORBIT
		_drag_pixel = pixel


func _pointer_move(pixel: Vector2) -> void:
	if _drag == Drag.ORBIT:
		var moved := pixel - _drag_pixel
		_yaw -= moved.x * 0.006
		_pitch = clampf(_pitch + moved.y * 0.005, 0.3, 1.45)
		_drag_pixel = pixel
		return

	var ray := _ray(pixel)
	if _drag == Drag.BALL:
		var grab: Variant = _plane_hit(ray, _ball.y)
		if grab != null:
			_ball.x = clampf(grab.x + _drag_point.x, -1.0 + RADIUS, 1.0 - RADIUS)
			_ball.z = clampf(grab.y + _drag_point.y, -1.0 + RADIUS, 1.0 - RADIUS)
		return

	var surface: Variant = _plane_hit(ray, 0.0)
	if not _in_pool(surface):
		_has_point = false
		return
	if not _has_point:
		_splash(surface, 0.01)
	else:
		var length := _drag_point.distance_to(surface)
		if length <= 0.02:
			return
		var count := mini(12, ceili(length / 0.035))
		for i in range(1, count + 1):
			_splash(_drag_point.lerp(surface, float(i) / count), 0.01)
	_drag_point = surface
	_has_point = true


func _splash(point: Vector2, strength: float) -> void:
	_sim.drop(point.x, point.y, _panel.value("brush"), strength)
	_idle = 0.0
