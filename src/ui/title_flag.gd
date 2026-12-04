class_name TitleFlag
extends Control
## The pennant on the keep's roof in the title painting, redrawn over itself with a wave
## running from the pole to its tip (shader); only the cloth is redrawn, not the sky round it.

const SHADER := """
shader_type canvas_item;
uniform float time;
void fragment() {
	vec2 local = UV;
	float reach = smoothstep(0.08, 1.0, local.x);
	float wave = sin(local.x * 8.0 - time * 4.2) + 0.4 * sin(local.x * 15.0 - time * 6.3);
	vec2 at = local + vec2(0.0, wave * 0.05 * reach);
	vec4 colour = texture(TEXTURE, mix(region.xy, region.xy + region.zw, at));
	vec4 still = texture(TEXTURE, mix(region.xy, region.xy + region.zw, local));
	float edge = smoothstep(0.0, 0.1, local.x) * smoothstep(0.0, 0.15, 1.0 - local.x)
		* smoothstep(0.0, 0.18, local.y) * smoothstep(0.0, 0.18, 1.0 - local.y);
	// Only the cloth moves: the dark sky round it stays the painting's (smoke drifts over it).
	float cloth = max(colour.r - colour.b, still.r - still.b);
	COLOR = vec4(colour.rgb, edge * smoothstep(0.12, 0.3, cloth));
}
"""

var time: float = 0.0
var texture: Texture2D
var _material := ShaderMaterial.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = SHADER.replace("void fragment", "uniform vec4 region;\nvoid fragment")
	_material.shader = shader
	material = _material


## Places the pennant over the painting drawn at [param art] (screen px).
func show_over(painting: Texture2D, art: Rect2, at: float) -> void:
	texture = painting
	time = at
	var spot := TitleLife.PENNANT
	position = art.position + spot.position * art.size
	size = spot.size * art.size
	_material.set_shader_parameter("time", time)
	_material.set_shader_parameter(
		"region", Vector4(spot.position.x, spot.position.y, spot.size.x, spot.size.y)
	)
	queue_redraw()


func _draw() -> void:
	if texture != null:
		draw_texture_rect(texture, Rect2(Vector2.ZERO, size), false)
