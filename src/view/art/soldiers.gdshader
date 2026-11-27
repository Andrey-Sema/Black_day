shader_type canvas_item;
render_mode unshaded;

uniform sampler2D team_mask : filter_linear, repeat_disable;
uniform vec2 foot_uv;
uniform vec2 shadow_radii;
uniform vec2 atlas_grid = vec2(6.0, 7.0);
uniform vec4 cloth_blue : source_color;
uniform vec4 trim_blue : source_color;
uniform vec4 cloth_red : source_color;
uniform vec4 trim_red : source_color;
varying vec4 soldier;

void vertex() {
	soldier = INSTANCE_CUSTOM;
}

void fragment() {
	float frame = floor(soldier.x * 255.0 + 0.5);
	vec2 tile = vec2(mod(frame, atlas_grid.x), floor(frame / atlas_grid.x));
	vec2 margin = TEXTURE_PIXEL_SIZE * atlas_grid * 0.5;
	// QuadMesh uses a bottom-up V axis when drawn through MultiMeshInstance2D.
	vec2 local_uv = vec2(UV.x, 1.0 - UV.y);
	vec2 uv = (clamp(local_uv, margin, vec2(1.0) - margin) + tile) / atlas_grid;
	vec4 body = texture(TEXTURE, uv);
	vec2 mask = texture(team_mask, uv).rg;
	vec3 cloth = mix(cloth_blue.rgb, cloth_red.rgb, soldier.y);
	vec3 trim = mix(trim_blue.rgb, trim_red.rgb, soldier.y);
	float shade = clamp(dot(body.rgb, vec3(0.3, 0.6, 0.1)) * 1.5, 0.0, 1.0);
	vec3 painted = mix(body.rgb, cloth * shade, mask.r);
	painted = mix(painted, mix(trim, vec3(0.99, 0.83, 0.39), soldier.w * 0.55) * shade, mask.g);
	vec2 shadow_coord = (local_uv - foot_uv) / shadow_radii;
	float shadow = 0.43 * (1.0 - smoothstep(0.13, 1.0, dot(shadow_coord, shadow_coord)));
	shadow *= 1.0 - (step(6.0, tile.y) - step(7.0, tile.y));
	float underneath = shadow * (1.0 - body.a);
	float alpha = body.a + underneath;
	vec3 lit = mix(painted, vec3(1.0, 0.78, 0.46), soldier.z * 0.55);
	vec3 shadow_color = vec3(0.13, 0.14, 0.10);
	COLOR = vec4((lit * body.a + shadow_color * underneath) / max(alpha, 0.0001), alpha);
}
