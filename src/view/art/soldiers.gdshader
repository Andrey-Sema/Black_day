shader_type canvas_item;
render_mode unshaded;

uniform vec2 atlas_grid = vec2(6.0, 7.0);
uniform vec2 foot_uv;
uniform vec2 quad_size;
uniform bool mounted;
uniform float motion_alpha = 0.0;
uniform vec4 battle_light : source_color = vec4(1.0);
uniform vec4 cloth_blue : source_color;
uniform vec4 trim_blue : source_color;
uniform vec4 cloth_red : source_color;
uniform vec4 trim_red : source_color;
uniform vec4 second_blue : source_color;
uniform vec4 second_red : source_color;
varying flat vec4 soldier;
varying flat float facing;

void vertex() {
	soldier = INSTANCE_CUSTOM;
	// Normal slots (including corpses and climbers) have a binary team.
	// Intermediate values carry three packed flags and a local step.
	if (soldier.y > 0.0 && soldier.y < 1.0) {
		int flags = int(round(soldier.y * 10.0)) - 1;
		VERTEX += soldier.zw * motion_alpha;
		soldier.yzw = vec3(float(flags & 1), float((flags >> 1) & 1), float((flags >> 2) & 1));
	}
	facing = sign(MODEL_MATRIX[0].x);
}

float foot_shadow(vec2 position, float row) {
	vec2 unit_scale = mounted ? vec2(1.62, 1.13) : vec2(1.0);
	vec2 footprint = position / unit_scale;
	float contact = 1.0 - smoothstep(0.12, 1.0, length((footprint - vec2(2.5, 0.0)) / vec2(11.5, 3.6)));
	vec2 beam = vec2(position.x - 7.0, position.y - 1.0 - position.x * 0.24);
	float cast = 1.0 - smoothstep(0.24, 1.0, length(beam / (unit_scale * vec2(18.5, 5.1))));
	float fallen = step(6.0, row) - step(7.0, row);
	return max(contact * 0.43, cast * 0.30) * battle_light.a * (1.0 - fallen * 0.4);
}

// Team cloth keeps the painted folds: the value is stretched around the cloth's middle tone
// (deeper folds, no flat clipped patches), and what lies above full strength turns into a
// lighter tone of the same dye, as velvet does, instead of clipping to one flat colour.
vec3 dyed(vec3 color, float luma) {
	float value = max(0.82 + (luma - 0.56) * 1.6, 0.18);
	return color * min(value, 1.0) + (color * 0.7 + 0.3) * max(value - 1.0, 0.0) * 0.75;
}

// Metal trim: deep in the shade, its own colour in the light, a warm glint at the top.
vec3 gilded(vec3 color, float luma) {
	float t = clamp((luma - 0.06) / 0.8, 0.0, 1.0);
	return t < 0.6 ? color * (0.3 + 1.1667 * t) : mix(color, vec3(1.0, 0.93, 0.66), (t - 0.6) / 0.4 * 0.75);
}

vec2 tile_uv(vec2 local_uv, vec2 tile, vec2 margin) {
	return (clamp(local_uv, margin, vec2(1.0) - margin) + tile) / atlas_grid;
}

void fragment() {
	// Integer arithmetic on purpose: GPUs divide floats by a reciprocal, so 12.0 / 6.0 can come
	// out as 1.9999999 and the frame lands one cell past the row's end - in the dye mask half,
	// a black figure with only its cloth coloured, on every frame 0 of a pose.
	int frame = int(soldier.x * 255.0 + 0.5);
	int columns = int(atlas_grid.x + 0.5);
	vec2 tile = vec2(float(frame % columns), float(frame / columns));
	// Left half is the body atlas, right half its dye weights: red - main cloth, blue - second
	// cloth, green - metal trim.
	vec2 atlas_pixel_size = TEXTURE_PIXEL_SIZE * vec2(2.0, 1.0);
	vec2 margin = atlas_pixel_size * atlas_grid * 0.5;
	// QuadMesh uses a bottom-up V axis when drawn through MultiMeshInstance2D.
	vec2 local_uv = vec2(UV.x, 1.0 - UV.y);
	vec2 uv = tile_uv(local_uv, tile, margin);
	vec2 body_uv = uv * vec2(0.5, 1.0);
	vec4 body = texture(TEXTURE, body_uv);
	vec3 mask = texture(TEXTURE, body_uv + vec2(0.5, 0.0)).rgb;
	vec3 cloth = mix(cloth_blue.rgb, cloth_red.rgb, soldier.y);
	vec3 trim = mix(trim_blue.rgb, trim_red.rgb, soldier.y);
	float luma = dot(body.rgb, vec3(0.3, 0.6, 0.1));
	vec3 second = mix(second_blue.rgb, second_red.rgb, soldier.y);
	vec3 painted = mix(body.rgb, dyed(cloth, luma), mask.r * 0.92);
	painted = mix(painted, dyed(second, luma), mask.b * 0.92);
	painted = mix(painted, gilded(mix(trim, vec3(0.99, 0.83, 0.39), soldier.w * 0.55), luma), mask.g * 0.95);
	// The sun stands in the north-west (upper left on screen) as for the walls and houses: the
	// silhouette's edge towards it catches the light, the edge away from it darkens, so
	// figures in a crowd separate and read as round. 2.5 atlas px is about one screen px at
	// zoom 1 (ArmySpriteCatalog.SCALE).
	vec2 toward_sun = vec2(-facing, -0.8) * atlas_pixel_size * atlas_grid * 2.5;
	float sunward = texture(TEXTURE, tile_uv(local_uv + toward_sun, tile, margin) * vec2(0.5, 1.0)).a;
	float shaded = texture(TEXTURE, tile_uv(local_uv - toward_sun, tile, margin) * vec2(0.5, 1.0)).a;
	float rim = (1.0 - sunward) * body.a;
	float edge = (1.0 - shaded) * body.a;
	painted = painted * (1.0 - edge * 0.2) + vec3(1.0, 0.9, 0.72) * rim * 0.16;
	vec2 ground = (local_uv - foot_uv) * quad_size * vec2(facing, 1.0);
	float upper = smoothstep(0.0, 32.0, -ground.y);
	painted *= mix(vec3(0.85, 0.90, 0.85), vec3(1.045, 1.035, 1.01), upper);
	// A hit still switches to the recoil sprite. Do not flash the entire body:
	// the atlas colours and lighting must stay stable under repeated hits.
	painted *= battle_light.rgb;
	float shadow = foot_shadow(ground, tile.y) * (1.0 - body.a);
	float opacity = body.a + shadow;
	vec3 olive = vec3(0.12, 0.16, 0.12) * battle_light.rgb;
	// Behind the northern wall (WallVeil): seen through the masonry, without a shadow on it.
	float veiled = step(1.5, soldier.z);
	opacity = mix(opacity, body.a * 0.5, veiled);
	shadow *= 1.0 - veiled;
	COLOR = vec4((painted * body.a + olive * shadow) / max(0.0001, body.a + shadow), opacity);
}
