extends Control
## The sky over the field (Game Design 4.8.5): drifting clouds and their shade
## (shaders/clouds.gdshader), above the land and the armies, under the interface. No living
## things are drawn: the birds were removed (your decision, 5 Dec 2026).

var _clouds: ColorRect
var _mat: ShaderMaterial


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/clouds.gdshader")
	_mat.set_shader_parameter("noise_tex", tex)
	_clouds = ColorRect.new()
	_clouds.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clouds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clouds.material = _mat
	_clouds.show_behind_parent = true
	add_child(_clouds)


func _process(delta: float) -> void:
	var ct := get_viewport().get_canvas_transform()
	var vp := get_viewport().get_visible_rect().size
	_mat.set_shader_parameter("vp_size", vp)
	_mat.set_shader_parameter("cam_center", ct.affine_inverse() * (vp * 0.5))
	_mat.set_shader_parameter("zoom", ct.get_scale().x)
	_mat.set_shader_parameter("turn", signf(ct.x.x))
