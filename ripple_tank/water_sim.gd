class_name WaterSim
extends RefCounted
## GPU water simulation and caustics on Godot's RenderingDevice.
##
## Queue work with drop() / move_ball() / step() / calm(), then call flush()
## once per frame. `water` and `caustics` are textures any shader can sample.

const SIZE := 256
const CAUSTICS_SIZE := 1024
const GRID := 220

enum { DROP, BALL, STEP, NORMALS }

var water := Texture2DRD.new()
var caustics := Texture2DRD.new()

var _ops: Array[PackedByteArray] = []
var _clear := false

# Render-thread resources.
var _rd: RenderingDevice
var _sampler: RID
var _state: Array[RID] = []   # ping-pong pair
var _display: RID             # current state plus normals
var _caustics_tex: RID
var _sim_shader: RID
var _sim_pipeline: RID
var _sim_sets: Array[RID] = [] # [0->1, 1->0, 0->display, 1->display]
var _caustics_shader: RID
var _caustics_pipeline: RID
var _caustics_set: RID
var _framebuffer: RID
var _current := 0


func _init() -> void:
	RenderingServer.call_on_render_thread(_setup)


func drop(x: float, z: float, radius: float, strength: float) -> void:
	_ops.append(_params(DROP, Vector4(x, z, radius, strength)))


func move_ball(from: Vector3, to: Vector3, radius: float) -> void:
	_ops.append(_params(BALL, Vector4(from.x, from.y, from.z, radius), Vector4(to.x, to.y, to.z, 0)))


func step(damping: float) -> void:
	_ops.append(_params(STEP, Vector4(damping, 0, 0, 0)))


func calm() -> void:
	_ops.clear()
	_clear = true


func flush(light: Vector3, depth: float) -> void:
	var push := PackedFloat32Array([light.x, light.y, light.z, depth]).to_byte_array()
	push.append_array(PackedInt32Array([GRID, 0, 0, 0]).to_byte_array())
	RenderingServer.call_on_render_thread(_run.bind(_ops.duplicate(), _clear, push))
	_ops.clear()
	_clear = false


func release() -> void:
	water.texture_rd_rid = RID()
	caustics.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_free_resources)


func _params(mode: int, a := Vector4.ZERO, b := Vector4.ZERO) -> PackedByteArray:
	var bytes := PackedFloat32Array([a.x, a.y, a.z, a.w, b.x, b.y, b.z, b.w]).to_byte_array()
	bytes.append_array(PackedInt32Array([mode, 0, 0, 0]).to_byte_array())
	return bytes


# --- render thread -----------------------------------------------------------

func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()

	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	sampler_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler = _rd.sampler_create(sampler_state)

	var storage := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_state = [_make_texture(SIZE, storage), _make_texture(SIZE, storage)]
	_display = _make_texture(SIZE, storage)
	_caustics_tex = _make_texture(CAUSTICS_SIZE, RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT)

	var sim_file: RDShaderFile = load("res://shaders/sim.glsl")
	_sim_shader = _rd.shader_create_from_spirv(sim_file.get_spirv())
	_sim_pipeline = _rd.compute_pipeline_create(_sim_shader)
	for pair in [[_state[0], _state[1]], [_state[1], _state[0]], [_state[0], _display], [_state[1], _display]]:
		var output := RDUniform.new()
		output.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		output.binding = 1
		output.add_id(pair[1])
		_sim_sets.append(_rd.uniform_set_create([_sampled(pair[0]), output], _sim_shader, 0))

	var caustics_file: RDShaderFile = load("res://shaders/caustics.glsl")
	_caustics_shader = _rd.shader_create_from_spirv(caustics_file.get_spirv())
	_framebuffer = _rd.framebuffer_create([_caustics_tex])
	var blend := RDPipelineColorBlendStateAttachment.new()
	blend.enable_blend = true
	blend.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
	blend.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
	blend.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
	blend.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
	var blend_state := RDPipelineColorBlendState.new()
	blend_state.attachments = [blend]
	_caustics_pipeline = _rd.render_pipeline_create(
			_caustics_shader,
			_rd.framebuffer_get_format(_framebuffer),
			RenderingDevice.INVALID_FORMAT_ID, # vertices are generated in the shader
			RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,
			RDPipelineRasterizationState.new(),
			RDPipelineMultisampleState.new(),
			RDPipelineDepthStencilState.new(),
			blend_state)
	_caustics_set = _rd.uniform_set_create([_sampled(_display)], _caustics_shader, 0)

	for texture in [_state[0], _state[1], _display, _caustics_tex]:
		_rd.texture_clear(texture, Color(0, 0, 0, 0), 0, 1, 0, 1)
	water.texture_rd_rid = _display
	caustics.texture_rd_rid = _caustics_tex


func _make_texture(size: int, usage: int) -> RID:
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.width = size
	format.height = size
	format.usage_bits = usage
	return _rd.texture_create(format, RDTextureView.new())


func _sampled(texture: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	uniform.binding = 0
	uniform.add_id(_sampler)
	uniform.add_id(texture)
	return uniform


func _run(ops: Array[PackedByteArray], clear: bool, caustics_push: PackedByteArray) -> void:
	if clear:
		for texture in _state:
			_rd.texture_clear(texture, Color(0, 0, 0, 0), 0, 1, 0, 1)

	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _sim_pipeline)
	for op in ops:
		_dispatch(list, _current, op)
		_current = 1 - _current
	_dispatch(list, 2 + _current, _params(NORMALS))
	_rd.compute_list_end()

	var draw := _rd.draw_list_begin(_framebuffer, RenderingDevice.DRAW_CLEAR_COLOR_0,
			PackedColorArray([Color(0, 0, 0, 1)]))
	_rd.draw_list_bind_render_pipeline(draw, _caustics_pipeline)
	_rd.draw_list_bind_uniform_set(draw, _caustics_set, 0)
	_rd.draw_list_set_push_constant(draw, caustics_push, caustics_push.size())
	_rd.draw_list_draw(draw, false, 1, GRID * GRID * 6)
	_rd.draw_list_end()


func _dispatch(list: int, set_index: int, push: PackedByteArray) -> void:
	var groups := ceili(SIZE / 8.0)
	_rd.compute_list_bind_uniform_set(list, _sim_sets[set_index], 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, groups, groups, 1)
	_rd.compute_list_add_barrier(list)


func _free_resources() -> void:
	# Uniform sets, pipelines and the framebuffer go with what they depend on.
	for rid in [_state[0], _state[1], _display, _caustics_tex, _sim_shader, _caustics_shader, _sampler]:
		_rd.free_rid(rid)
