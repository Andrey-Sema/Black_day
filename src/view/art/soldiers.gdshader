shader_type canvas_item;
render_mode unshaded;

uniform vec2 atlas_grid = vec2(6.0, 7.0);
uniform vec2 foot_uv;
uniform vec2 quad_size;
uniform bool mounted;
uniform vec4 battle_light : source_color = vec4(1.0);
uniform vec4 cloth_blue : source_color;
uniform vec4 trim_blue : source_color;
uniform vec4 cloth_red : source_color;
uniform vec4 trim_red : source_color;
varying vec4 soldier;
varying float facing;

void vertex() {
	soldier = INSTANCE_CUSTOM;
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
// pale sheen instead of clipping to one flat colour.
vec3 dyed(vec3 color, float luma) {
	float value = max(0.82 + (luma - 0.56) * 1.6, 0.18);
	vec3 lit = color * min(value, 1.0);
	return lit + vec3(1.0, 0.97, 0.9) * max(value - 1.0, 0.0) * 0.45;
}

vec2 tile_uv(vec2 local_uv, vec2 tile, vec2 margin) {
	return (clamp(local_uv, margin, vec2(1.0) - margin) + tile) / atlas_grid;
}

// TEXTURE holds the atlas on its left half and the team mask on its right half
// (ArmySpriteCatalog.sheet): one sampler, so a GPU cannot mix the two up.
vec2 body_uv(vec2 uv) {
	return vec2(uv.x * 0.5, uv.y);
}

vec2 mask_uv(vec2 uv) {
	return vec2(0.5 + uv.x * 0.5, uv.y);
}

void fragment() {
	float frame = floor(soldier.x * 255.0 + 0.5);
	vec2 tile = vec2(mod(frame, atlas_grid.x), floor(frame / atlas_grid.x));
	// One texel of the atlas half (the sheet is twice as wide as the atlas).
	vec2 texel = TEXTURE_PIXEL_SIZE * vec2(2.0, 1.0);
	vec2 margin = texel * atlas_grid * 0.5;
	// QuadMesh uses a bottom-up V axis when drawn through MultiMeshInstance2D.
	vec2 local_uv = vec2(UV.x, 1.0 - UV.y);
	vec2 uv = tile_uv(local_uv, tile, margin);
	vec4 body = texture(TEXTURE, body_uv(uv));
	vec2 mask = texture(TEXTURE, mask_uv(uv)).rg;
	vec3 cloth = mix(cloth_blue.rgb, cloth_red.rgb, soldier.y);
	vec3 trim = mix(trim_blue.rgb, trim_red.rgb, soldier.y);
	float shade = clamp(dot(body.rgb, vec3(0.3, 0.6, 0.1)) * 1.5, 0.0, 1.0);
	float luma = dot(body.rgb, vec3(0.3, 0.6, 0.1));
	vec3 painted = mix(body.rgb, dyed(cloth, luma), mask.r * 0.88);
	painted = mix(painted, mix(trim, vec3(0.99, 0.83, 0.39), soldier.w * 0.55) * shade, mask.g);
	// The sun stands in the north-west (upper left on screen) as for the walls and houses: the
	// silhouette's edge towards it catches the light, the edge away from it darkens, so
	// figures in a crowd separate and read as round. 2.5 atlas px is about one screen px at
	// zoom 1 (ArmySpriteCatalog.SCALE).
	vec2 toward_sun = vec2(-facing, -0.8) * texel * atlas_grid * 2.5;
	float sunward = texture(TEXTURE, body_uv(tile_uv(local_uv + toward_sun, tile, margin))).a;
	float shaded = texture(TEXTURE, body_uv(tile_uv(local_uv - toward_sun, tile, margin))).a;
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
	COLOR = vec4((painted * body.a + olive * shadow) / max(0.0001, opacity), opacity);
}
