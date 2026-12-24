class_name SeasonCap
extends RefCounted
## What the season lays on top of painted things (0.24.0): in winter snow settles on roofs,
## crowns and every upward edge of a sprite; over a burnt field ash greys them. A canvas
## material for nodes that draw scenery (houses, trees, props, the castle's buildings): a
## pixel is capped when the sprite is open (transparent) a little above it, more the nearer
## the opening, so roofs and ridges carry a ragged blanket and walls under them stay clear.

## Per season: the cover's colour, how much of it lies (0 none) and how deep it reaches down
## from an open edge (texture px of a sheet at OUT_DENSITY; scaled by the sheet's density).
const CAPS: Dictionary[String, Color] = {
	"winter": Color(0.93, 0.95, 0.99, 0.74),
	"ash": Color(0.46, 0.44, 0.42, 0.45),
}
const REACH: Dictionary[String, float] = {"winter": 110.0, "ash": 60.0}

const SHADER := """
shader_type canvas_item;
uniform vec4 cap = vec4(1.0, 1.0, 1.0, 0.0);
uniform float reach = 20.0;

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	n = (n ^ (n >> 15u)) * 2246822519u;
	return float((n ^ (n >> 13u)) >> 8u) / 16777216.0;
}

float grain(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec4 c = COLOR;  // the texture times the modulate already
	if (cap.a > 0.0 && c.a > 0.4) {
		vec2 px = TEXTURE_PIXEL_SIZE;
		// How open the sprite is above this pixel, nearer openings counting more; a little
		// sideways too, so a slope's edge holds snow and not only a flat top.
		float open = 0.0;
		for (int k = 1; k <= 10; k++) {
			float d = reach * float(k) / 10.0;
			float w = 1.0 - 0.3 * float(k - 1) / 9.0;
			float up = 1.0 - texture(TEXTURE, UV - vec2(0.0, px.y * d)).a;
			float left = 1.0 - texture(TEXTURE, UV - vec2(px.x * d * 0.5, px.y * d)).a;
			float right = 1.0 - texture(TEXTURE, UV + vec2(px.x * d * 0.5, -px.y * d)).a;
			open = max(open, max(up, min(left, right)) * w);
		}
		// A low thing (a fence, a stone row) is open just below too: it takes a dusting only.
		float below = 0.0;
		for (int k = 1; k <= 3; k++) {
			below = max(below, 1.0 - texture(TEXTURE, UV + vec2(0.0, px.y * reach * 0.09 * float(k))).a);
		}
		open *= 1.0 - 0.55 * below;
		vec2 cell = UV / px;
		float ragged = grain(cell / 7.0) * 0.3 + grain(cell / 23.0 + 7.0) * 0.45;
		float luma = dot(c.rgb, vec3(0.3, 0.59, 0.11));
		// Snow keeps off the darkest crevices (windows, doorways, undersides).
		float lie = smoothstep(0.3, 0.7, open + ragged * 0.5 - 0.25);
		// Foliage holds it in clumps, not as a blanket.
		float green = smoothstep(0.02, 0.08, c.g - max(c.r, c.b));
		lie *= 1.0 - green * (0.55 - 0.4 * step(0.6, ragged));
		lie *= cap.a * smoothstep(0.03, 0.3, luma);
		vec3 lit = cap.rgb * (0.8 + 0.3 * luma);
		c.rgb = mix(c.rgb, lit, lie);
	}
	COLOR = c;
}
"""

static var _shader: Shader


## A material laying [param season]'s cover on a node's sprites; null when the season lays
## none. [param density] is the texture px per field px of the sheets it mostly draws.
static func material(season: String, density: float = 4.0) -> ShaderMaterial:
	if not CAPS.has(season):
		return null
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var made := ShaderMaterial.new()
	made.shader = _shader
	var colour: Color = CAPS[season]
	made.set_shader_parameter("cap", Vector4(colour.r, colour.g, colour.b, colour.a))
	made.set_shader_parameter("reach", REACH[season] * density / 4.0)
	return made
