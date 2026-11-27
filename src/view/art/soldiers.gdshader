shader_type canvas_item;
render_mode unshaded;

uniform sampler2D team_mask : filter_linear, repeat_disable;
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
	vec3 painted = mix(body.rgb, cloth * shade, mask.r * 0.88);
	painted = mix(painted, mix(trim, vec3(0.99, 0.83, 0.39), soldier.w * 0.55) * shade, mask.g);
	vec2 ground = (local_uv - foot_uv) * quad_size * vec2(facing, 1.0);
	float upper = smoothstep(0.0, 32.0, -ground.y);
	painted *= mix(vec3(0.85, 0.90, 0.85), vec3(1.045, 1.035, 1.01), upper);
	painted = mix(painted, vec3(1.0, 0.78, 0.46), soldier.z * 0.55) * battle_light.rgb;
	float shadow = foot_shadow(ground, tile.y) * (1.0 - body.a);
	float opacity = body.a + shadow;
	vec3 olive = vec3(0.12, 0.16, 0.12) * battle_light.rgb;
	COLOR = vec4((painted * body.a + olive * shadow) / max(0.0001, opacity), opacity);
}
